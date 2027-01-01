---
title: Platform — iPadOS
type: platform
updated: 2027-01-02
sources:
  - docs/adr/0003-app-icon.md
  - design/app-icon/generate-appicon.py
  - apps/ipados/Views/LoginView.swift
  - docs/adr/0008-ipados.md
  - core/Sources/PlatformApple/GuardedAccounts.swift
  - core/Sources/BlueskyCore/Models/Timeline.swift
  - apps/ipados/Workspace/UserDefaultsConversationStore.swift
  - docs/adr/0012-ipados-parity.md
  - docs/adr/0015-post-interaction-affordances.md
  - project.yml
  - apps/ipados/YoruMimizukuPadApp.swift
  - apps/ipados/Views/RootView.swift
  - apps/ipados/Views/PostRowView.swift
  - apps/ipados/Views/TimelineListView.swift
  - apps/ipados/Views/NotificationsListView.swift
  - apps/ipados/Views/VideoPosterView.swift
  - apps/ipados/Views/QuoteCardView.swift
  - apps/ipados/Views/ComposerView.swift
  - apps/ipados/Views/SettingsView.swift
  - apps/ipados/Views/FilterEditorView.swift
  - apps/ipados/Views/ToastView.swift
  - apps/ipados/Theme.swift
  - apps/ipados/Typography.swift
  - apps/ipados/DisplaySettings.swift
  - apps/ipados/NotificationSettings.swift
  - apps/ipados/Auth/ASWebAuthBrowserSession.swift
  - core/Sources/YoruMimizukuKit/PostDisplay.swift
  - core/Sources/YoruMimizukuKit/PostDisplay+Mapping.swift
  - core/Sources/YoruMimizukuKit/ToastCenter.swift
---

# Platform — iPadOS

Status: **implemented as a dedicated iPadOS target**. The app is not Mac Catalyst
and does not share the AppKit-bound macOS view files directly. It reuses
`BlueskyCore`, `YoruMimizukuKit`, and `PlatformApple`, with iPad-specific SwiftUI
and UIKit edges under `apps/ipados` (`0008-ipados.md`).

The app uses the same moon and owl as [[macos]]. iPadOS masks the opaque
square icon. The login screen rounds the same full-bleed artwork from
`AppMark` in the view (`0003-app-icon.md`, `design/app-icon/generate-appicon.py`,
`Views/LoginView.swift`).

## Build

`project.yml` defines a separate `YoruMimizukuPad` application target with iOS
17.0 deployment, bundle id `as.ason.YoruMimizukuPad`, and the same OAuth callback
scheme (`as.ason`) as the macOS app. Regenerate the project before building:

```bash
xcodegen generate
xcodebuild build -scheme YoruMimizukuPad -project YoruMimizuku.xcodeproj -destination 'generic/platform=iOS Simulator'
```

## Architecture

The iPadOS app attaches directly to the Swift packages, matching the macOS shape. `RootView` builds the shared `AccountManager` through `GuardedAccounts`
over `KeychainStorage`, wires `LoginViewModel` to an iPadOS
`ASWebAuthenticationSession`, and creates scene-local `TimelineViewModel`,
`NotificationsViewModel`, and `WorkspaceModel` instances. Each iPad scene owns its
active account and tab set, while secure account data and the shared
`RefreshGate` remain in the core account layer (`apps/ipados/Views/RootView.swift`,
`0008-ipados.md` §5).

The shell uses `NavigationSplitView` with a touch-first sidebar. Home,
notifications, saved search tabs, author tabs, and conversation tabs are available.
Rows expose visible reply, repost, like, quote, copy-link, and open-in-browser
actions. Hardware-keyboard parity is also wired without visible toolbar clutter:
`j` / `k` move timeline focus, `f` likes the focused post, `o` opens it in the
browser, and `n` opens compose. Copying uses `UIPasteboard` and now raises a
transient "リンクをコピーしました" toast (`ToastCenter` + an iPad `ToastView`,
mirroring macOS); opening a permalink uses SwiftUI's `openURL`. Body links are
routed by the shell's `OpenURLAction`: hashtag links open saved-search tabs and
`@mention` links open the author's tab in-app (via `RichText.mentionDID` →
`WorkspaceModel.openAuthor`), matching macOS; every other link falls through to
the browser (`apps/ipados/Views/PostRowView.swift`, `apps/ipados/Views/RootView.swift`,
`apps/ipados/Views/TimelineListView.swift`, `apps/ipados/Views/ToastView.swift`,
plan `2026-07-10-yorumimizuku-ipados-parity-phase3` (git history)).

## Multi-scene and Stage Manager

As of plan `2026-07-24-apple-hig-remediation` (git history) (P0-3), the app declares
`UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes: true` and no
longer sets `UIRequiresFullScreen`, so the OS is free to run more than one
scene of the app (Split View, Slide Over, Stage Manager, and App Exposé's
"add another window"). `UISupportedInterfaceOrientations` also lists all four
orientations now (portrait, portrait-upside-down, and both landscapes),
which Apple requires of any multitasking-capable iPad app. `WorkspaceModel`
was already a per-scene `@StateObject` (`AuthenticatedRootView`, see
"Architecture" above), so each scene keeps an independent account and tab
set with no further wiring needed for that part.

`MainShellView`'s `NavigationSplitView` collapses to a single column at
compact width (Split View 1/3, Slide Over, or a narrow Stage Manager scene).
The detail pane's navigation bar — normally hidden (`.toolbar(.hidden, for:
.navigationBar)`) so the themed canvas runs chromeless to the top edge — is
kept visible in that case (`horizontalSizeClass == .compact`), since it is
otherwise the only way to reach the sidebar toggle in a collapsed split view.
At regular width the bar stays hidden as before, and `columnVisibility`
remains pinned to `.all` unconditionally: SwiftUI ignores that pinning once
`NavigationSplitView` has already collapsed to one column, so it does not
need to be conditioned on size class too (`apps/ipados/Views/RootView.swift`).

**Known limitation:** running two scenes signed into the *same* account is
not crash-prone, but their persistence is last-writer-wins with no merge.
Conversation-tab state (`ConversationPersisting`, `UserDefaults`-backed) and
saved filters are keyed per account, not per scene, so whichever scene saves
last overwrites the other's tab/filter changes on the next launch or scene
restore. This is an accepted v1 gap, not a regression introduced by this
change — multi-scening simply makes an existing shared-storage design
reachable through a new OS entry point. What a relaunch restores on each
platform is listed under "What a window restores" in [[app-shell]].

The full device/simulator verification matrix for Split View, Slide Over, Stage Manager, two simultaneous scenes, rotation, and composer-sheet resizing is still pending — see [[manual-verification]] "P0-3".

## Tap targets and tap accessibility (S2)

As of plan `2026-07-24-apple-hig-remediation` (git history) (S2), every small iPad control
reaches the Apple HIG 44×44pt minimum tappable area, named as
`DesignMetrics.minimumTouchTarget` (`core/Sources/YoruMimizukuKit/DesignMetrics.swift`).
Two changes landed together:

1. **`onTapGesture` → `Button`/accessibility, hit area unchanged.** In
   `apps/ipados/Views/PostRowView.swift`, the row-wide tap (opens the
   conversation) keeps its `onTapGesture` — wrapping the whole `List` row in a
   `Button` would nest a button inside the row's own action-bar buttons — but
   gained `.accessibilityAddTraits(.isButton)` and an
   `.accessibilityAction(named: "スレッドを開く")` so VoiceOver exposes it as
   activatable. The avatar tap and the sensitive-media reveal curtain became
   real `Button`s (`.buttonStyle(.plain)` + an accessibility label), and the
   shared `ThumbnailChrome` view modifier (image thumbnails) moved from
   `.onTapGesture(perform:)` to `Button(action:)`. This step was purely
   structural — no hit-area or rendered-pixel change, confirmed by a clean run
   of the `CatalogSnapshotTests` suite with zero diffs.
2. **44pt frame expansion, a real (small) layout change.** The sidebar's
   conversation-close xmark (`RootView.swift`, `SidebarButton`), the
   notification actor-list expand/collapse chevron
   (`NotificationsListView.swift`, `expandToggle`), and the PostRow avatar
   button (`PostRowView.swift`) each keep their visual glyph size (22pt icons,
   the avatar's density-driven 24pt/42pt circle) inside an inner `.frame`, then
   add an outer `.frame(minWidth: DesignMetrics.minimumTouchTarget, minHeight:
   ...)` plus `.contentShape(Rectangle())` so the tappable area grows to 44pt
   without changing what is drawn. The avatar's *column* width
   (`avatarColumnWidth = max(avatarSize, minimumTouchTarget)`) grows along with
   it — not just the button — so the enlarged hit area sits inside the row's
   own layout rather than overflowing into the text column; `leadingInset` and
   the reflow region-width calculation were updated to match, so the reply
   marker / context header stay aligned with the body text and the
   vertical/reflow layout decision is unaffected. The net visible effect on
   `CatalogSnapshotTests` (recorded at `.comfortable` density, avatar 42pt) is
   a uniform ~2pt widening of the avatar column and everything after it — no
   overlap, clipping, or broken layout in any of the 10 affected `PostRow`
   variants. The sidebar xmark and notification chevron are not covered by
   `CatalogSnapshotTests` (that suite only exercises `PostRowView` and a few
   standalone components, see [[design-system]]); their 44pt frames were
   verified by code reasoning only, plus a manual Accessibility Inspector Hit
   Target check (the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history)
   S2 Task 3, pending human verification). The `.compact` density avatar
   (24pt glyph) is likewise not exercised by the automated suite (it always
   renders at `.comfortable`, see [[design-system]] "Snapshot operations" §
   Density coverage gap), so its 44pt hit area is also reasoned rather than
   snapshot-verified. See [[manual-verification]] "S2" for the consolidated pending checklist.

## Settings, filters, and notifications parity (Phase 3)

As of plan `2026-07-10-yorumimizuku-ipados-parity-phase3` (git history), the iPad gained the
surfaces that were previously macOS-only:

- **Settings sheet.** A `gearshape` toolbar button opens `SettingsView`, an
  iPad-native `NavigationStack` + `Form` with four sections: 配色 (paste a
  randoma11y URL to recolor via the shared `ThemeStore`), 表示 (timeline
  `DisplayDensity`), フォント (UI font family via `UIFont.familyNames`, driven by an
  iPad `FontSettingsStore`), and 通知 (poll interval + unread-badge toggle via an
  iPad `NotificationSettingsStore` copied from macOS). Changing the font family
  re-ids the split view so every `.font(.app(...))` re-renders. There is **no
  update tab** — the iPad ships via TestFlight, not Sparkle
  (`apps/ipados/Views/SettingsView.swift`, `apps/ipados/DisplaySettings.swift`,
  `apps/ipados/NotificationSettings.swift`).
- **Structured filter editor.** Alongside the inline single-keyword quick-add, a
  `slider.horizontal.3` button opens `FilterEditorView` (multi-row typed terms —
  keyword / user / hashtag / mention — with an AND/OR combinator), and each filter
  row's context menu offers 編集 / 削除. It reuses the shared `SavedFilter` /
  `WorkspaceModel` filter APIs, so a blank name falls back to the generated
  `fallbackName` exactly as on macOS (`apps/ipados/Views/FilterEditorView.swift`).
- **Notification actor expansion.** Grouped like/repost rows with more than one
  actor show a chevron toggle that expands the collapsed avatar strip into a
  per-actor list (avatar + display name + `@handle`), mirroring macOS
  (`apps/ipados/Views/NotificationsListView.swift`).
- **Notification polling is now settings-driven.** The shell starts and restarts
  home / notifications / filter polling at the user's chosen interval and gates
  the sidebar badges on the "show unread badges" preference, replacing the
  previously hardcoded 30-second cadence.

## Timeline rendering parity

As of `0012-ipados-parity.md`, the iPad timeline renders
the same way macOS does. The presentation foundation was duplicated into
`apps/ipados` (decision §5 in that spec — duplicate now, extract a shared module
later): the framework-agnostic `ThemeStore` (`apps/ipados/Theme.swift`), the density
store, the downsampling `RemoteImage` / `ImageDownsampler` (`apps/ipados/Media/`),
and a `UIFont`-based `Typography` (`apps/ipados/Typography.swift`) that mirrors the
macOS `Font.app(...)` helpers. The link, quote, and video cards were ported verbatim
at the time (they depend only on `ThemeStore`, `RemoteImage`, and `.app(...)`). The
video poster has since diverged from that verbatim port: see "Inline video
playback" below.

`apps/ipados/Views/PostRowView.swift` is now a structural copy of the macOS row:
themed typography and colors, the shared `DisplayDensity`, the single-image 5:4
top-anchored crop with the 「全体表示」 hint (via `TimelineLayout`), the `RemoteImage`
image grid, the video poster, the external-link (OGP) card with a lazy fallback, the
quote-post card, the sensitive-media blur curtain, the reply marker, a repost/quote
popover, and a copy-link / delete context menu. `TimelineListView` applies
`FeedThreading.arrange` thread grouping with the avatar connector line, a themed
canvas and divider, classified load-failure states (offline / 429 / 5xx) with retry,
themed empty and loading states, a delete confirmation dialog, and a scene-width
measurement that drives the wide-column reflow (body-left / media-right). The macOS
hover-performance layer (`.equatable()` rows, hover highlight) is intentionally
absent — iPad has no pointer hover and uses tap-to-focus.

Gallery posts (`app.bsky.embed.gallery`, the official app's shape for five or
more images) show their images on iPad too, since the shared `PostEmbed` reads
them (2026-12-08, `core/Sources/BlueskyCore/Models/Timeline.swift`). The iPad
row's grid lays out every image, so it needs no "+N" like the macOS timeline
row ([[timeline-streaming]], [[timeline-media-layout]]).

A post's text cannot be copied on iPad. The body `Text` is not selectable and
the row's long-press menu offers only リンクをコピー, ブラウザで開く and 削除
(`apps/ipados/Views/PostRowView.swift`), while macOS now has 本文をコピー. No
reason is recorded for the gap, so the wiki treats it as a bug ([[app-shell]]).

Compose is presented as a sheet. It supports top-level posts, replies, quote
posts, up to four image attachments through `PhotosPicker`, and a single video
attachment (mutually exclusive with images). Images are compressed to JPEG on the
app side before the shared `PostService` uploads them; a picked video is loaded
through `VideoAttachment` with an upload/processing status line, matching macOS
(`apps/ipados/Views/ComposerView.swift`, `apps/ipados/Media/ImageEncoder.swift`,
`apps/ipados/Media/VideoAttachment.swift`). Video upload landed on iPad and macOS
together (`Add video upload to composer`); the remaining compose gap is macOS-only
file import / drag-and-drop attach. Swiping the sheet down to dismiss is blocked
whenever the draft has unsaved content or a post is submitting — the composer's
sheet dismiss gesture is the platform-specific HIG fix this protection targets,
since iPad has no title-bar close button to gate. iPadOS does not save drafts,
unlike macOS since 2027-01-01; see [[compose-post]].

## Inline video playback

Tapping a top-level post's video poster on iPadOS plays it inline instead of
leaving the app: a full-screen `AVKit` `VideoPlayer` (`VideoPlayerScreen` in
`apps/ipados/Views/PostRowView.swift`) loads the embed's HLS playlist, autoplays
on appear, routes audio through the `.playback` `AVAudioSession` category so
it is heard even with the hardware mute switch on, and pauses when dismissed
via a close button in the top-leading corner. The tap falls back to opening
the post's public permalink only when the video embed carries no usable
`playlist` URL.

**Playback-failure fallback** (plan `2026-07-24-apple-hig-remediation` (git history), S5 Task 2):
the `AVPlayerItem` is built eagerly in `VideoPlayerScreen.init` (rather than
inside `onAppear`) so its `status` KVO can be observed via `.onReceive(item
.publisher(for: \.status))` from the very first frame. If playback fails
(offline, an unplayable HLS playlist, a dead poster CDN URL, etc.), a
semi-opaque overlay replaces the otherwise-stuck black player with
「動画を再生できませんでした」 and a 「ブラウザで開く」 button that dismisses
the player and forwards to the same `onOpenPermalink` callback the row's
context menu uses; the existing close button keeps working throughout. There is
no automated test for this path — `AVPlayerItem` failure is not deterministically
reproducible in XCTest (it depends on real network/CDN conditions) — so it is
covered only by a manual checklist item (機内モードで HLS 再生 → エラー表示と
「ブラウザで開く」の動作), still pending — see [[manual-verification]] "S5".

The playlist itself is core data, not iPad-specific: it flows
from `EmbedVideo.playlist` through the new `PostVideo.playlistURL` field added
in `core/Sources/YoruMimizukuKit/PostDisplay.swift` /
`PostDisplay+Mapping.swift`. [[macos]] has played it in the detail pane since
2026-12-10 ([[timeline-streaming]]); [[windows]] still shows the poster and
opens the browser (issue #43). This applies to a post's own video only: a
**quoted** post's video (rendered inside `QuoteCardView`) stays a
non-interactive poster on every platform, since the quote card's own tap opens
the quoted post's conversation instead of forwarding to video playback.

## Known differences

Timeline rendering, the settings surface, the structured filter editor, the
mention-tap / copy-link-toast affordances, notification actor expansion, and video
upload have all reached parity (see the sections above). The remaining differences
are narrow:

- **Font settings are family-only.** The iPad font tab picks a UI font family but
  has no body-size stepper: the iPad `AppTypography` deliberately pins its size
  ratio to 1, and reviving the `baseSize` machinery macOS drives is out of scope
  for now (user decision, plan `2026-07-10-yorumimizuku-ipados-parity-phase3` (git history)). This
  is the one settings control macOS has that the iPad does not.
- **Jetstream live updates are not wired** on iPadOS. The shell polls (now at the
  user-chosen interval, default 30s) for home, notifications, and filters. This
  matches the v1 decision (interval polling is the supported mode everywhere)
  rather than being an iPad-specific gap (see [[timeline-streaming]]).
- **Timestamp-tap re-anchor is not narrowed on iPad — by design.** macOS narrows
  the conversation re-anchor gesture to the timestamp because a pointer UI keeps
  the row otherwise inert; the iPad already re-anchors on the **whole row tap**
  (`apps/ipados/Views/PostRowView.swift`), which is equal-or-broader on touch, so
  no timestamp-only tap was added (plan `2026-07-10-yorumimizuku-ipados-parity-phase3` (git history)).
- **OS notification banners and the app badge** are still limited on iPadOS,
  because background polling is not a reliable OS-notification strategy. Only the
  in-app poll interval and sidebar unread badges are configurable.
- **Compose** does not yet mirror macOS file import / drag-and-drop attach (image
  and video attach via `PhotosPicker` is at parity).
- **A post's text cannot be copied** (no selection, no 本文をコピー); a bug, see
  "Timeline rendering parity" above and [[app-shell]].
- **Two scenes on the same account race on persistence.** See "Multi-scene and
  Stage Manager" above — conversation-tab and filter state is last-writer-wins
  across scenes, with no cross-scene merge or live sync.
