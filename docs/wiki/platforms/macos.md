---
title: Platform — macOS
type: platform
updated: 2027-01-02
sources:
  - docs/adr/0002-overall-design.md
  - apps/macos/Persistence/FilterFileStore.swift
  - apps/macos/Views/RootView.swift
  - apps/macos/Views/FeedView.swift
  - apps/macosTests/FeedRowLayoutTests.swift
  - apps/macos/Views/TimelineRowView.swift
  - apps/macos/Views/ConversationView.swift
  - apps/macos/Views/WorkspaceCommands.swift
  - core/Sources/YoruMimizukuKit/PostDisplay.swift
  - docs/adr/0004-windows-multiplatform-structure.md
  - docs/adr/0027-windows-csharp-core.md
  - docs/adr/0008-ipados.md
  - docs/adr/0009-sparkle-auto-update.md
  - docs/adr/0028-macos-drafts.md
  - docs/adr/0029-hold-token-renewals.md
  - docs/adr/0030-retry-unsaved-renewals.md
  - docs/adr/0003-app-icon.md
  - design/app-icon/generate-appicon.py
  - apps/macos/Views/SidebarView.swift
  - apps/macos/Views/PostRowView.swift
  - apps/macos/Views/NotificationsView.swift
  - apps/macos/Views/NewPostCommand.swift
  - apps/macos/Views/MainWindowView.swift
  - apps/macos/YoruMimizukuApp.swift
  - apps/macos/AppDelegate.swift
  - mise.toml
  - core/Sources/YoruMimizukuKit/WindowTitle.swift
  - core/Sources/YoruMimizukuKit/WorkspaceModel.swift
---

# Platform — macOS

macOS is the first target (SwiftUI / Swift 6). Windows is implemented as a C#/WinUI 3 app with its own C# core ([[windows]]), and iPadOS is implemented as a separate SwiftUI target over the same Swift core ([[ipados]]). The macOS app depends on `YoruMimizukuKit` directly.

## Build

For interactive development, `mise run build:macos` generates the project, builds with an Apple Development certificate, and verifies the app signature. The app is written to `build/development.noindex/Build/Products/Debug/YoruMimizuku.app` (directories holding a built app end in `.noindex`, so Spotlight and launchers such as Alfred do not list them next to the installed app). A valid development certificate for the configured team is required. Do not disable signing for builds that access the real Keychain: ad-hoc builds can trigger authorization prompts after rebuilding. Changing between development and distribution signing may still require an initial authorization (`mise.toml`, [Apple code-signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)).

The project uses **XcodeGen**; `YoruMimizuku.xcodeproj` and `apps/macos/Info.plist` are generated artifacts and are gitignored, so generate them first.

```bash
brew install xcodegen          # once
xcodegen generate              # regenerate after editing project.yml
mise run test:core             # fast core tests (with Xcode, not the Command Line Tools) — run most of the time
mise run build:macos           # Debug build signed with Apple Development
```

The package lives at `core/` (an earlier note about an `BlueskyCore/` path in AGENTS.md is obsolete; AGENTS.md now uses `core/`) ([[overview]]).

## Apple-only implementations

OS touchpoints from the core's ports are implemented in `core/Sources/PlatformApple`, with files gated by `#if os(macOS)`:

- **Secure storage**: Keychain via `import Security`. Holds OAuth access/refresh tokens and the DPoP P-256 private key, per-DID ([[oauth-flow]]).
- **Random bytes**: `SecRandomCopyBytes` (`import Security`).
- **Crypto (DPoP)**: now `swift-crypto` (`import Crypto`), a single shared implementation across macOS and Windows (`0004-windows-multiplatform-structure.md`). The concrete `CryptoKitDPoPProvider` lives in `BlueskyCore/Adapters`, not in `PlatformApple`.
- **HTTP**: `URLSession` with a `#if canImport(FoundationNetworking)` guard, shared with Windows (`URLSessionHTTPClient` in `BlueskyCore/Adapters`).
- **Browser authorization**: `ASWebAuthenticationSession` (wired in `apps/macos/Auth`), opening the OAuth authorize endpoint and catching the `as.ason:/callback` redirect.
- **Dock badge**. The app polls Bluesky for each account with an open window and displays the combined unread count on its Dock tile. Users can toggle it in notification settings. Notification Center banners remain planned. See [[notifications]].

## Persistence

Tokens, the DPoP key and the account index (`accounts.index`) go to the Keychain ([[accounts]]). Settings (theme, display density, font, notifications, update channel) are in `UserDefaults`. Application Support holds the saved filters, one `filters-<DID>.json` per account (`apps/macos/Persistence/FilterFileStore.swift`), and the unsent posts, one folder per draft under `drafts/<DID>` (`0028-macos-drafts.md`, [[compose-post]]). The image disk cache is under Caches ([[architecture]]). The window frame comes back through SwiftUI scene restoration. Nothing else is stored: no tab layout or selection (see "What a window restores" in [[app-shell]]), and no timeline cursor or snapshot. The design put the account index, window/tab layout, display settings, a Jetstream cursor and optional timeline snapshots in Application Support files (`0002-overall-design.md` §10); the account index and the settings live elsewhere as above, and the rest does not ship. SwiftData is not used, to keep persistence reusable across all Swift platforms (`0002-overall-design.md` §10).

## Timeline rendering: `List`, not `LazyVStack`

The feed (`apps/macos/Views/FeedView.swift`) renders its rows with a SwiftUI `List` (`.listStyle(.plain)`), not the more obvious `ScrollView { LazyVStack }`. This is deliberate, and the reasoning matters because the obvious choice has a real bug.

`LazyVStack` lays rows out from an *estimated* height before each row is actually measured. On the first layout pass a row can be assigned a slot taller than its content, and a normal body re-render — including the per-second relative-time (`now`) tick that the window already drives ([[app-shell]]) — does **not** revisit that estimate. The result is a blank gap below the row that only collapses when a full re-layout is forced (scrolling the row off and back, or a scene-phase change such as backgrounding the app). The gap was reproducible at launch, independent of the row's text length, width, `AttributedString` rich-text vs plain text, `.fixedSize`, and `.textSelection` — i.e. it is a `LazyVStack` slot-estimation artifact, not a content-measurement one.

A plain `VStack` measures every row eagerly, which cost about 98% CPU and 1 GB of memory on a long timeline. `List` recycles rows and measures their individual heights. The feed removes the default insets, separators and background so each post can draw its own full-width highlight and separator. j/k focus scrolls via `ScrollViewReader.scrollTo`. The loading, failed and empty states render in a separate `ScrollView` ([[timeline-streaming]]).

When a post wraps onto another line, the next post must start below the full row of actions, even before a scroll or a like updates the list. On macOS the underlying `NSTableView` can still reserve the previous height after SwiftUI has wrapped the text. If the post outgrows that space, `FeedRowLayout` checks the row’s fitting height and asks AppKit to recalculate it (`apps/macos/Views/FeedView.swift`, `apps/macosTests/FeedRowLayoutTests.swift`).

In long sessions, rows with media in the right-hand rail sometimes kept the table height of the stacked layout and showed a blank gap under the post (for example 414pt for a row whose rail layout needs 247pt). Switching tabs, which rebuilds the `List`, cleared it. The action that leaves the stale height was not identified. Rows now decide stacked vs media-rail layout from the width their layout pass is offered instead of a width stored in `FeedView` state, so a row can lay out stacked only when the table offers it a narrow width ([[timeline-media-layout]]).

### Text size and contrast

The default base text size is one point above the system body size (14pt with the 13pt system body), and every text style keeps its ratio to it. SwiftUI adds no font leading for Hiragino Sans, so post body lines get explicit spacing of `DesignMetrics.bodyLineSpacingRatio` times the body size (0.5em comfortable, 0.25em compact), which grows with the user's chosen size. `tertiaryText` (handles, timestamps, counts) is a 0.38 blend from the text color toward the background, about 4.9:1 on the default palette (`apps/macos/Typography.swift`, `apps/macos/Theme.swift`).

### Scroll performance

Because `List` hosts each row in an `NSHostingView` and re-lays it out on scroll, per-row body work shows up directly as scroll cost. A Time Profiler capture of vigorous scrolling put most main-thread time in the framework layout / AttributeGraph machinery (inherent to hosting SwiftUI rows in `List`), but the top *self-weight* leaf we own was `s_strFromUTF8WithSub` (ICU UTF-8 conversion) followed by `NSAttributedString` metrics — both from building the body text. Two changes target that:

- **Precompute the body `AttributedString`.** `PostRowView` used to rebuild `Text`'s `AttributedString` from the post's rich-text segments on every render. The expensive part — the character build (`s_strFromUTF8WithSub`) — is now done once in `PostDisplay.bodyAttributedString` (at mapping time, theme-independent: link spans carry only the `.link` attribute). The row's `bodyAttributed` then re-applies the accent color to link runs per render, which only mutates run attributes (no re-conversion), so the hot leaf stays eliminated while link color stays theme-derived (`PostDisplay.swift`, `apps/macos/Views/PostRowView.swift`).
- **Coarsen the `now` tick.** The window refreshes `now` to advance relative timestamps; the timer was 1s but the displayed string is minutes/hours for all but the newest posts, so it re-rendered every visible row ~15x more often than needed. It is now 15s; only sub-minute ages ("30s") update in coarser steps (`apps/macos/Views/MainWindowView.swift`, see also [[app-shell]]).

The remaining cost (NSTableView row layout, `AG::Graph` updates) is structural to `List` + SwiftUI hosting and is not separately optimized.

### Body links are not selectable text

The post body `Text` does **not** use `.textSelection(.enabled)`. On macOS, a selectable `Text` and tappable `.link` runs are mutually incompatible: with both, the link spans render blank the moment the row re-lays-out (e.g. when j/k focus toggles the row background), so URLs vanish on focus and become unclickable. Tappable links win over body selection — sharing a post is covered by the copy-link action ([[timeline-streaming]]) (`apps/macos/Views/PostRowView.swift`). The timeline row and the conversation pane do the same (`TimelineRowView.swift`, `ConversationView.swift`). To copy a post's text, the timeline row menu, the 投稿 menu and the conversation pane's right-click menu offer 本文をコピー, which also puts each shortened link back as its full URL ([[app-shell]]).

### Inline images respect their aspect ratio

A lone attached image is laid out at its true aspect ratio rather than a fixed-height center crop, so a wide image shows in full (no left/right crop and no horizontal overflow) and a tall image fills the column width with only a slight crop. The source ratio comes from the embed's `aspectRatio` (`app.bsky.embed.images#view`), which the core now decodes onto `EmbedImage` and carries to the view as `PostImage.aspectRatio` (width / height; nil when the embed omits it). The view clamps that ratio to `[0.7, 5.0]` so an extreme panorama or portrait can't make the row absurdly short or tall — within the clamp the image fills its box exactly (cover equals contain, so a crop only ever touches the clamped extreme), and the decode size follows the box's longer edge to stay sharp. Two or more images keep the fixed-height cover-cropped grid, where uniform tiles read better than mismatched proportions (`apps/macos/Views/PostRowView.swift`, `PostDisplay.swift`, `Timeline.swift`).

## Accessibility

The sidebar's per-row close/edit affordances (`SidebarRow` in [[app-shell]]) were originally hover-only, with no keyboard or VoiceOver path. `SidebarRow` now also exposes a `.contextMenu` (right-click / Control-click) and `.accessibilityActions` mirroring the same "フィルターを編集" / "タブを閉じる" actions, plus a combined `.accessibilityElement` label (title + subtitle) so VoiceOver reads one row instead of fragments (plan `2026-07-24-apple-hig-remediation` (git history) P0-2, `apps/macos/Views/SidebarView.swift`).

Post row and notification avatars used `.onTapGesture` (no keyboard/VoiceOver path, no pointer affordances like Space-to-activate); both are now `Button`s (`.buttonStyle(.plain)`, `.accessibilityLabel("@handle のプロフィール")`) with unchanged visual appearance — a structural, behavior-preserving change (plan `2026-07-24-apple-hig-remediation` (git history) S3, `apps/macos/Views/PostRowView.swift`, `apps/macos/Views/NotificationsView.swift`).

VoiceOver / Accessibility Inspector verification of the sidebar's context menu and custom actions is still pending on a real macOS session — see [[manual-verification]] "P0-2".

## New windows and window titles

The `WindowGroup` carries an explicit `id: "main"` (`apps/macos/YoruMimizukuApp.swift`) so the File menu can open more instances of it: **新規ウィンドウ** (⇧⌘N, matching the Windows build's Ctrl+Shift+N) calls `openWindow(id: "main")` via `@Environment(\.openWindow)`. This was previously removed with a comment claiming a timeline client has no use for extra windows, which contradicted the design spec's per-window account viewing (`0002-overall-design.md` §8); the path is restored and the comment corrected. ⌘N is unchanged and stays 新規投稿, the client's established convention (plan `2026-07-24-apple-hig-remediation` (git history) S4, `apps/macos/Views/NewPostCommand.swift`).

The window's title is the selected source (e.g. "フォロー中"), via `.navigationTitle` on `MainWindowView`'s `NavigationSplitView`; Mission Control and the Window menu show it. Since 2026-12-21 the window again hides its title bar and draws no title, as in the desktop design ([[app-shell]]). From 2026-11-20 a unified toolbar showed the title, until 2026-12-08 with `@handle` as a `.navigationSubtitle`. Before that, under `.windowStyle(.hiddenTitleBar)`, the title was "ホーム — @asonas.bsky.social" from `WindowTitle.compose(tabTitle:accountHandle:)`. `WorkspaceModel.selectionTitle` derives the tab half (pinned ホーム/通知 labels, a pinned feed's or list's name, or a filter's title; conversations and authors open in the detail pane on macOS and do not change the title) and `WindowTitle.compose` joins it to the handle, dropping the handle segment when empty and avoiding a doubled "@" (`core/Sources/YoruMimizukuKit/WindowTitle.swift`, `WorkspaceModel.swift`).

Multiple open windows on the same account now live-sync per-window UI settings (theme / display density / font / notification polling): the four settings stores were lifted from `RootView`'s per-window `@StateObject`s to app-level `@StateObject`s owned by `YoruMimizukuApp`, injected via `.environmentObject` into every `WindowGroup(id: "main")` window and the `Settings` scene alike. A change made in one window — or in the Settings window itself — is visible everywhere immediately, since every consumer reads the same `@Published` state rather than independently re-reading `UserDefaults` at its own init; this resolves the cross-window staleness this page previously documented here (plan `2026-07-24-apple-hig-remediation` (git history) S7, `apps/macos/YoruMimizukuApp.swift`, `apps/macos/Views/RootView.swift`). See [[app-shell]] for the cross-platform multi-window matrix entry and for how ⌘, and the sidebar gear now open the settings screen.

Real-window verification of ⇧⌘N, window titles in Mission Control/Window menu/Dock, and per-window account viewing is still pending — see [[manual-verification]] "S4".

## Quitting with a sheet open

AppKit ignores a quit request while a window has a sheet. `AppDelegate` handles the quit event itself (the Dock, log-out and Sparkle send it): it lets every window be terminated while modal and then terminates, and `applicationShouldTerminate` waits, first for a token renewal that is out or not saved yet ([[oauth-flow]]) and then for unsaved drafts. Nothing may be awaited between saving the drafts and the reply, or text typed there would be lost. Another quit event during the wait is ignored, because a second `terminate` ends the app without the answer. Ending the sheet first does not work, because SwiftUI attaches it again before the next run-loop turn. ⌘Q does not go through this handler and still does nothing while a sheet is open (`apps/macos/AppDelegate.swift`, `0028-macos-drafts.md`, `0029-hold-token-renewals.md`).

## App icon

The AppIcon shows a horned owl peeking out against a cream moon crossed by
mist. The artwork is centered from the top of the moon to the tip of the beak.
The macOS exports include a transparent margin and rounded corners. The same
artwork appears on [[ipados]] and [[windows]] (`0003-app-icon.md`,
`design/app-icon/generate-appicon.py`).

## Auto updates

macOS is the only platform covered by the Sparkle auto-update design. Sparkle 2
is wired into `apps/macos`, the settings gear can show a non-modal update dot, and
the settings screen (now a native `Settings` scene rather than a per-window
sheet, see [[app-shell]]) has an **アップデート** tab with release/development
channel selection. Development updates are served from `appcast-dev.xml` on the
repository's `gh-pages` branch, and a development-channel update test has passed.
The stable `v0.7.0` production release has also shipped with a GitHub Release,
DMG/ZIP artifacts, and `appcast.xml`. Details live in [[auto-updates]]
(`0009-sparkle-auto-update.md`).

## Windows / iPadOS / Android

- The iPadOS target has its own touch-first
  SwiftUI views under `apps/ipados` while sharing `BlueskyCore`,
  `YoruMimizukuKit`, and `PlatformApple` ([[ipados]]).
- The earlier purity leak (`YoruMimizukuKit` importing `os`) is resolved: the
  signpost dependency is abstracted behind a `SignpostTracing` port, with the
  `os.signpost` implementation in `PlatformApple` and a no-op elsewhere, so the
  view-model layer is platform-pure ([[windows]]).
