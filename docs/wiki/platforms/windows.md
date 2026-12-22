---
title: Platform — Windows
type: platform
updated: 2026-12-22
sources:
  - apps/windows/App/MainWindow.Composer.cs
  - apps/windows/App/MainWindow.Images.cs
  - apps/windows/App/Views/PostImageStrip.cs
  - apps/windows/Core/AuthorMedia.cs
  - apps/windows/App/ViewModels/AuthorMediaViewModel.cs
  - apps/windows/Core/PostService.cs
  - apps/windows/Core/DraftStore.cs
  - apps/windows/Core/Accounts/DpapiFileStorage.cs
  - apps/windows/Interop/CoreAccountClient.cs
  - apps/windows/App/Views/PostActions.xaml.cs
  - apps/windows/App/Views/ReadingList.cs
  - apps/windows/Core/PostReactions.cs
  - apps/windows/Core/FeedReading.cs
  - apps/windows/Core/FeedThreading.cs
  - apps/windows/App/ViewModels/TimelineViewModel.cs
  - apps/windows/App/MainWindow.xaml
  - apps/windows/App/Services/ThemeService.cs
  - docs/adr/0003-app-icon.md
  - scripts/windows/make-appicon.ps1
  - docs/adr/0027-windows-csharp-core.md
  - apps/windows/Core/Timeline.cs
  - apps/windows/App/Views/FeedView.xaml
  - apps/windows/App/Views/ConversationView.xaml
  - apps/windows/App/Views/PostBody.cs
  - apps/windows/App/Services/SavedFilterStore.cs
  - docs/adr/0004-windows-multiplatform-structure.md
  - apps/windows/README.md
  - core/Package.swift
  - apps/windows/App/Services/RelativeTime.cs
  - apps/windows/Interop.Tests/RelativeTimeTests.cs
  - core/Sources/YoruMimizukuKit/RelativeTimeFormatter.swift
  - apps/windows/App/ViewModels/ComposerViewModel.cs
  - apps/windows/App/Views/ComposerPane.xaml
  - apps/windows/App/Views/ComposerPane.xaml.cs
  - apps/windows/App/ViewModels/SavedFilterModel.cs
  - apps/windows/Core/SavedFilter.cs
  - apps/windows/App/ViewModels/WorkspaceViewModel.cs
  - apps/windows/App/ViewModels/AuthorViewModel.cs
  - apps/windows/App/ViewModels/NotificationsViewModel.cs
  - apps/windows/App/Views/AuthorView.xaml.cs
  - apps/windows/App/Views/FilterEditorDialog.xaml.cs
  - apps/windows/App/Views/FeedView.xaml.cs
  - apps/windows/App/Services/ToastCenter.cs
  - apps/windows/App/Services/VideoAttachment.cs
  - apps/windows/Core/VideoUploadService.cs
  - apps/windows/Core/TimelineLayout.cs
  - apps/windows/App/Views/ConversationView.xaml.cs
  - apps/windows/App/MainWindow.xaml.cs
  - apps/windows/Core/DetailPaneModel.cs
  - apps/windows/Core/SavedFeedsService.cs
  - apps/windows/Core/SavedFeedsModel.cs
  - apps/windows/Core/ListMembershipModel.cs
  - apps/windows/Core/ListMembershipService.cs
  - apps/windows/App/Views/ListMembershipMenu.cs
  - docs/adr/0026-macos-three-pane.md
  - scripts/windows/build-app.ps1
  - scripts/windows/release.ps1
  - apps/windows/App/Services/ImageProcessing.cs
  - apps/windows/App/Services/NotificationAlerts.cs
  - apps/windows/App/Services/WindowPlacement.cs
  - apps/windows/App/Services/AppSettings.cs
  - apps/windows/Interop/CoreClients.cs
  - apps/windows/Core/Accounts/LegacySwiftAccountStore.cs
  - apps/windows/App/App.xaml.cs
  - apps/windows/App/Program.cs
  - scripts/windows/test.ps1
  - scripts/windows/ci.ps1
  - scripts/windows/installer.iss
  - README.md
---

# Platform — Windows

Status: **implemented and running**. A WinUI 3 (C#/.NET 10) app with its own C#
core under `apps/windows`; no Swift toolchain, bridge DLL or P/Invoke into a core
(`0027-windows-csharp-core.md`, `apps/windows/README.md`).

This page matters for cross-machine context: the Windows build runs on a
different machine / agent, so it reconstructs the same picture from this wiki.

The C# core replaced the earlier Swift core + C ABI bridge (`YoruMimizukuBridge`,
`PlatformWindows`) in Phases 0-6 of the handoff spec; those Swift targets are
deleted. Phase 7, bringing the 2026-11-20 macOS redesign to Windows, is next.

## Architecture

```
apps/windows
├── Core/ (+ Core.Tests/)        C# port of the BlueskyCore / YoruMimizukuKit logic
├── Interop/ (+ Interop.Tests/)  ICoreClient / IAccountClient over Core, DTOs, CoreException
└── App/                         WinUI views, view models, services
```

Each window holds an `IAccountClient` for its own account (DID), so its reads and
writes do not follow another window's account switch.

**Difference: one-time sign-in again.** The C# core stores accounts with DPAPI under
`%LOCALAPPDATA%\YoruMimizuku\accounts` and never reads the Swift core's old store;
the first launch after the switch deletes it and tells the user once to sign in
again ([[accounts]]). On an expired session Windows keeps the account and asks
the user to sign in to it again, as macOS does ([[oauth-flow]]).

## apps/windows (WinUI 3)

- The app reaches the core only through `ICoreClient` / `IAccountClient`.
- C# MVVM view models mirror `YoruMimizukuKit`: Timeline / Thread / Notifications /
  Login / Composer / Workspace / SavedFilter (+ `PostItem` with optimistic like/repost).
- Views: WebView2 OAuth login, a feed (facet-aware rich text, image grid + lightbox,
  external link preview cards, web-style thread grouping, relative timestamps,
  like/repost/reply icons, infinite scroll, 30s polling with held arrivals, j/k, n-to-compose,
  per-post separators), conversation (ancestor + descendant reply tree),
  notifications, composer, settings; a three-pane shell (ADR 0026): the
  sidebar with fixed フォロー中, 通知 and 下書き, a scrolling library with filter
  menus and an account footer, `Ctrl+Shift+J/K`
  cycling, the selected timeline, and a detail pane that
  shows one conversation or author page at a time, as on macOS (the tested
  `Core/DetailPaneModel.cs`); `Ctrl+Shift+N` opens a new window ([[app-shell]]).
- The desktop palette, system/light/dark setting and optional scenery follow
  [[design-system]] and [[app-shell]]. `MainWindow.xaml` keeps native caption buttons
  and a draggable split. The 会話 / レコード / プロフィール heading, actions and close
  share the caption row. Settings and narrow detail keep the current timeline alive.
- The sidebar measures Ctrl+M once per rebuild and left-aligns Ctrl+1…9 in that
  space. An unread count uses monospaced digits. The account bar shows the name
  and handle. The avatar opens your profile and the name opens the account menu.
  The compact rail keeps both actions. Ctrl+N starts a post. Neither the sidebar
  nor the timeline command bar contains a new-post button (`MainWindow.xaml.cs`).
- Search stays in the title bar (`AutoSuggestBox`, Ctrl+F) so it is reachable
  even with the sidebar collapsed. The timeline distinguishes idle, searching,
  no matches and failure with retry. Only a successful nonempty result can be
  saved as a filter and the field must still match. Selecting a sidebar row
  discards the results (`FeedView.xaml.cs`, [[app-shell]]).
- The sidebar lists the account's pinned feeds and lists (`savedFeedsPrefV2`)
  read-only, as on macOS: `Core/SavedFeedsService.cs` reads the pins and names them
  (`getPreferences`, one `getFeedGenerators`, `getList` per list, skipping a list the
  appview answers InvalidRequest for), and a pin's timeline pages through
  `getFeed` / `getListFeed` (`IAccountClient.PinnedFeedsLoadAsync` /
  `SavedFeedLoadAsync`). `Core/SavedFeedsModel.cs` keeps the rows shown when a reload
  fails and drops a load that a newer one or an account change overtook. Pins reload
  when the window comes forward and when its account changes; the row tooltip carries
  the description, creator and AT-URI that macOS shows in an ⓘ popover ([[app-shell]]).
- A timeline post's right-click menu has "リストに追加": the window account's
  curated lists with a check where the author is on them, ending with the note
  that lists are public. Dragging a post's avatar onto one of the account's own
  pinned curated lists adds the author. `Core/ListMembershipService.cs` reads
  `getListsWithMembership` (`purposes=curatelist`) and creates or deletes
  `app.bsky.graph.listitem` records; `Core/ListMembershipModel.cs` ports the Swift
  model (changes one at a time, a re-read before every write because the PDS
  accepts duplicate list items, 30 s trust in an unindexed change). One model per
  account is shared by its windows (`IAccountClient.ListMembership`). The menu
  reads membership when it opens and redraws when the answer arrives
  (`App/Views/ListMembershipMenu.cs`) ([[app-shell]]). Dropping the avatar on a
  saved filter adds a `from:` condition for the author and saves the filter, except
  on an AND filter that already names a person; the rule is the macOS one, ported to
  `SavedFilter.AddingAuthor` in `Core/SavedFilter.cs` ([[filters]]).
- The composer can post text, replies, quotes, and up to 4 PNG/JPEG image
  attachments through `PreparePostAsync` and `PublishPostAsync`. Each attachment shows a thumbnail
  with a per-image alt-text editor and a remove button, and oversized images are
  scaled to a 2000px longest edge and re-encoded as JPEG via WIC before upload
  (`Services/ImageProcessing.cs`). The core also trims trailing blank
  lines via its `PostText` helper, matching the macOS submission boundary
  ([[compose-post]]).
- Saved-filter tabs call `SearchLoadAsync` with the structured
  `terms` + `combinator` JSON shape used by the Swift core. The WinUI shell has
  a multi-row AND/OR editor, edit/remove affordances, hashtag-link creation, and
  per-account JSON persistence. OR filters page with the same `CompositeCursor`
  shape as macOS: the core carries one cursor per subquery, skips exhausted
  subqueries, and merges each page newest-first ([[filters]]).
- Author pages open in the detail pane: avatar taps in feeds and conversations
  derive the actor DID from the post AT-URI, notification actors open by handle,
  and `AuthorView` renders a profile header over a reused feed loaded through
  `AuthorFeedLoadAsync` / `ProfileAsync`. The handle's copy menu contains only
  the handle and DID. 投稿 and メディア retain their own scroll positions.
  メディア pages through `getAuthorFeed(filter=posts_with_media)`, keeping the
  profile's own image and video posts in three square columns. It marks albums
  and videos and covers sensitive tiles (`AuthorMedia.cs`, [[author-tab]]).
- Timeline rows take the macOS keys: j/k focus, n compose, f toggles like, r
  reposts (asking before an undo), ⇧R quotes, l opens the post's links (at most
  five), s uncovers labeled media in the detail pane's conversation, and o opens
  the bsky.app permalink; the link action copies that permalink to the clipboard.
  A repeated like or repost is ignored while one is being sent. The conversation
  focus row takes f/o/copy and shows the anchor's images and video poster behind
  the 閲覧注意 bar ([[timeline-streaming]], [[sensitive-media]]).
- The macOS menu bar commands are keys and the post's right-click menu, with Ctrl
  for ⌘: Ctrl+1…Ctrl+9 select the first nine sidebar rows, Ctrl+R accepts new rows in the
  timeline, and on the selected post Ctrl+Enter replies, Ctrl+Shift+R reposts and
  Ctrl+Shift+C copies its link. The right-click menu selects its post and lists
  返信, リポスト, 引用して投稿, いいね, リンクをコピー, レコードを表示 (Ctrl+Alt+I),
  本文をコピー, ブラウザで開く, リストに追加 and the applicable mute or delete action
  (`App/MainWindow.xaml.cs`, `App/Views/PostActions.xaml.cs`) ([[app-shell]]).
- The window remembers the reading position per account and tab. A poll updates the
  count until the reader accepts the rows and can return to the prior position.
  Likes and reposts share pending state and rollback by viewer DID and post URI
  across the feed and conversation ([[timeline-streaming]], `ReadingList.cs`, `PostReactions.cs`).
- レコードを表示 opens the record view. The heading switches between
  会話 and レコード. この人をミュート mutes
  the author for the window's account and the window's `MutedAuthors` drops their
  posts from every timeline it shows (`App/Views/RecordView.cs`,
  `Core/MutedAuthors.cs`) ([[app-shell]]).
- Feed rows render external link preview cards in the X-style large layout (hero
  image, bold title, grey description, host line). A post's own
  `app.bsky.embed.external` card comes through `PostDisplayDTO.linkCard`; a bare
  link in a text-only post resolves its OGP preview lazily via `OgpLoadAsync`
  (the core's `LinkPreviewLoader` / `Ogp`), cached per URL ([[timeline-streaming]]).
- Only フォロー中 uses `FeedThreading.Order.Fetched`. A reply stays in its
  fetched position even when its parent arrives later. Search, filters,
  lists, feeds and the author's 投稿 tab retain self-thread grouping.
  Repost and reply labels share the area above the author and avatar.
  The labels align with the author’s name, with icons to their left.
  A reposted reply shows the repost first, then 自分の投稿への返信,
  @handle への返信 or 返信. A connected reply immediately below its parent
  omits only the reply line (`FeedView.xaml`, [[timeline-streaming]]).
- An image-only row shows up to four pictures in one strip, with +N on
  the last one for overflow. The viewer can step through the entire set
  (`PostImageStrip.cs`, `MainWindow.Images.cs`, [[timeline-media-layout]]).
- The conversation view renders the focused post's descendant reply tree:
  `ThreadLoadAsync` returns the focus + tree from the core's
  `ThreadNode.ChildTree(maxDepth: 3)`, and each reply is indented by depth
  with a left connector; the parent and each reply re-anchor the detail pane on
  that post. The parent and replies show an image strip, a video poster or a
  warning tag. The focused post has a reply button, since the feed's
  reply count opens the conversation ([[timeline-streaming]], [[app-shell]]).
- The shell is multi-window: `Ctrl+Shift+N` opens another independent workspace
  window, the analogue of a macOS `WindowGroup` window. Only the primary window
  owns the updater, notification polling and OS toasts; every window keeps its
  own tabs, detail pane and account client ([[app-shell]]).
- The app runs as a single process (issue #20). `App/Program.cs` replaces the
  XAML-generated `Main` (`DISABLE_XAML_GENERATED_MAIN`) and registers the Windows
  App SDK `AppInstance` key `main`. A second launch, direct or through the
  `YoruMimizuku.exe` launcher, redirects its activation to the running instance and
  exits before it touches the store; the running instance brings its last active
  window to the front, restoring it if minimized (`MainWindow.BringToFront`).
  `Ctrl+Shift+N` windows stay in the one process. The Windows App SDK scopes the key
  to the exe's path in the user's session, so a copy at another path (a second
  unzipped build, or a Debug build beside the installed app) still starts its own
  process on the same DPAPI account store. A refresh therefore locks the account
  across processes: `DpapiFileStorage.LockAsync` holds the account's `.lock` file
  open with no sharing, which Windows releases when the process ends. Under that
  lock the refresh re-reads the store, and when another process has already rotated
  the tokens it takes those instead of spending the refresh token it holds, which
  the server would refuse with `invalid_grant` (`Core/Accounts/AccountState.cs`).
- v1 embed parity in feed rows (the core's `PostDisplay` maps these into
  `PostDisplayDTO`): a **quote card** for
  `app.bsky.embed.record` / `recordWithMedia` (author line, body, thumbnails /
  video poster) that opens the quoted conversation; a **video poster** with a
  play badge that opens the post in the browser; and a **sensitive-media curtain**
  that covers (not blurs — no cheap WinUI subtree blur) labelled adult/graphic
  media until tapped ([[timeline-streaming]], [[sensitive-media]]).
- **Delete own post**: rows whose post AT-URI repo DID equals the account DID show
  a 削除 action that confirms, optimistically prunes, and calls `DeletePostAsync`
  (restoring on failure) ([[timeline-streaming]]).
- **Classified load failures**: `CoreException` carries the core's
  `LoadFailure` kind + friendly title/message, so a failed first load shows a
  titled offline / rate-limited / server / unknown message with a 再試行 button
  ([[timeline-streaming]]).
- **Notification settings**: a 通知 settings section picks the poll interval
  (15/30/60/300s) and toggles the unread badge, persisted in `AppSettings` under
  the same keys as the macOS store and applied live to the timer and tab badge
  ([[notifications]]).
- The notifications navigation row has a local unread badge driven by 30-second
  polling and cleared when the tab becomes active. When that poll raises the
  unread count, the app now also shows an OS toast via the Windows App SDK
  `AppNotificationManager` and flashes the taskbar with `FlashWindowEx`
  (`Services/NotificationAlerts.cs`). A persistent numeric taskbar badge still
  needs packaged (MSIX) identity, so the in-app tab badge carries the count
  meanwhile ([[notifications]]).
- Windows update checks use WinSparkle in the WinUI app layer, not the macOS
  Sparkle framework. The settings view exposes version/channel/automatic-check
  controls and a manual check button; the service stays disabled while the
  Windows EdDSA public key placeholder is present. `release.ps1 -Installer` can
  build an Inno Setup installer EXE and, when given the WinSparkle private key,
  generate `appcast-windows*.xml` for GitHub Pages / GitHub Releases hosting
  ([[auto-updates]]).
- **Timeline media layout**: a single image is capped at 5:4 with a top-anchored
  crop and a 全体表示 badge, and a row 680 wide or more moves its images, video
  and link card into a 300-wide rail on the right, using the C# port of
  `TimelineLayout` ([[timeline-media-layout]]).
- **Copy-link toast and mention links**: copying a permalink shows a
  「リンクをコピーしました」 pill in that window only (`Services/ToastCenter.cs`
  tags each message with its `XamlRoot`, since the shell is multi-window), and a
  body's `@mention` opens the account in the detail pane; the feed and the
  conversation view build their bodies through the same `Views/PostBody.cs`
  ([[timeline-streaming]]).
- **Gallery posts** (2026-12-08): the core reads an `app.bsky.embed.gallery` view's
  `items` typed `app.bsky.embed.gallery#viewImage` as images and drops any other
  item, as the Swift core does (`Core/Timeline.cs`). The feed row already lays out
  every image, so it needs no "+N" like the macOS row ([[timeline-media-layout]]).
- **Copying a post's text**: there is no 本文をコピー. The feed body and the
  conversation anchor are selectable `RichTextBlock`s (`Views/FeedView.xaml`,
  `Views/ConversationView.xaml`; the anchor keeps the control's default, which is
  selectable), so text is copied from a selection. Unlike macOS, a link copies as
  its displayed, possibly shortened text, and the conversation's parent and reply
  rows turn selection off so a tap re-anchors, which leaves their text uncopyable;
  both are bugs ([[app-shell]]).
- **What a relaunch restores**: each window starts on フォロー中 with an empty detail
  pane. `AppSettings` keeps the primary window's placement and the app settings,
  and saved filters are a per-account `filters-<DID>.json` written by
  `Services/SavedFilterStore.cs` ([[app-shell]]).
- The Windows desktop editor deliberately uses the right pane, keeping the
  timeline readable during composition. The repost menu opens 引用して投稿
  with a fixed URI and CID. Reply opens the conversation and fixes both
  reply references. A video (`.mp4` / `.m4v` / `.mov`, with ALT) excludes
  images. Windows retains the existing upload through the video service.
- Windows protects drafts per DID with DPAPI under
  `%LOCALAPPDATA%\YoruMimizuku\drafts`, separate from the account store.
  They survive logout. Only explicit discard or a confirmed post removes
  a draft. This editor saves the record key and
  checks an uncertain result before enabling manual retry, to avoid a
  duplicate post (`MainWindow.Composer.cs`, `DraftStore.cs`, [[compose-post]]).
- **OAuth via WebView2** (the Windows counterpart to macOS's
  `ASWebAuthenticationSession`, [[oauth-flow]]): `LoginBeginAsync` returns the
  authorize URL, the app loads it in an embedded `WebView2`, intercepts the
  `as.ason:` redirect, and calls `LoginCompleteAsync` to finish the token
  exchange — no custom URI-scheme registration needed.
- **Relative timestamps** in the timeline and conversations use the Japanese
  style of the macOS desktop (`RelativeTimeFormatter.swift`). Posts less than
  five seconds old show 今. Older posts use whole units such as 30秒, 2分,
  3時間 and 2日 (`Services/RelativeTime.cs`, `RelativeTimeTests.cs`,
  [[timeline-streaming]]).
- The window / taskbar icon is set by `Services/AppIcon.cs` from a bundled `.ico`
  that embeds the 256 px [[macos]] moon and owl PNG
  (`0003-app-icon.md`, `scripts/windows/make-appicon.ps1`).
- Theme (randoma11y / monochrome), display density, and font size persist to a JSON
  file (not `ApplicationData.Current`, which is unavailable to an unpackaged app).
- **Window size/placement persistence**: macOS restores the window frame for free via
  SwiftUI `WindowGroup` scene restoration; WinUI 3 has no equivalent. `Services/WindowPlacement.cs`
  P/Invokes Win32 `GetWindowPlacement` / `SetWindowPlacement` to capture the normal
  position, size, and maximized state on window close (stored in `AppSettings` under
  `windowPlacement` as `"showCmd,left,top,right,bottom"`) and reapply it on the next
  launch. The earlier width-only `AppWindow.Resize` never stuck because the first
  `Activate` applies WinUI's default size and overwrites a pre-Activate resize (and it
  mixed DPI units — `AppWindow.Size` is physical px, `WindowSizeChanged` is DIPs), so
  the placement is reapplied **after** `Activate`; capture and restore share the
  `WINDOWPLACEMENT` coordinate space, making the round-trip DPI-consistent ([[app-shell]]).
- Targets **.NET 10** + **Windows App SDK 2.1.3**, framework-dependent
  (`SelfContained=false` + `WindowsAppSDKSelfContained=false`): the .NET 10 Desktop
  and Windows App SDK runtimes are kept out of the build (the user installs both
  once). On a missing runtime the app prompts on first run — the .NET apphost shows
  a download dialog, and `WindowsAppSDKBootstrapAutoInitializeOptions_OnNoMatch_ShowUI`
  makes the Windows App SDK bootstrapper prompt for the Windows App Runtime. This
  was chosen over self-contained to fit the distribution under the Tangled artifact
  size limit (see Distribution).

## Build (Windows)

.NET 10 SDK + Visual Studio with the Windows App SDK / WinUI 3 component (the C++
workload only for `release.ps1`'s launcher). Helpers under `scripts/windows/`
(`apps/windows/README.md`):

```powershell
scripts\windows\build-app.ps1        # stop running instance, build framework-dependent x64, print the exe
scripts\windows\test.ps1             # dotnet test Core.Tests and Interop.Tests
scripts\windows\make-appicon.ps1     # regenerate App/Assets/AppIcon.ico from the shared macOS owl PNG
scripts\windows\ci.ps1               # test.ps1, then dotnet build
```

## Distribution

`scripts\windows\release.ps1` publishes the app (**.NET 10** + **Windows App SDK
2.1.3**) **framework-dependent** for `win-x64` (neither the .NET 10 Desktop runtime
nor the Windows App SDK runtime is bundled), lays out a small top-level
`YoruMimizuku.exe` launcher plus an `app/` payload directory (the app, `YoruMimizuku.Core.dll`,
`YoruMimizuku.App.Interop.dll`, and the remaining dependency DLLs), and zips it into
`build/`. It also strips the Windows ML / AI stack that Windows App SDK 2.x bundles
by default (`onnxruntime.dll`, `DirectML.dll`, the `AI.MachineLearning` projection —
~16 MB zipped) since the app uses no ML APIs and there is no supported opt-out
(microsoft/WindowsAppSDK#5969). Dropping the two bundled runtimes, the ML stack and the
former Swift runtime brings the ZIP to **~12 MB** (`release.ps1`), so it fits as a
Tangled tag artifact, which is stored as an atproto blob (default PDS
blob limit ~50 MB; a 60 MB self-contained build was rejected). The trade-off is that
the user installs the **.NET 10 Desktop Runtime** and the **Windows App Runtime 2.1**
once (plus the Edge WebView2 runtime for OAuth); the app prompts and links to the
downloads on first run if any is missing. The macOS side ships a
signed + notarized DMG; the Windows analogue is this ZIP today, with MSIX as the
eventual installable form. Code signing is decoupled (optional `-Thumbprint` /
`-CertPath` on `release.ps1`): the launcher + app binaries are signed before
zipping; unsigned builds get a one-time SmartScreen prompt, and Windows has no
free notarization equivalent to macOS — a trusted signature needs a paid (or
free-for-OSS) Authenticode cert, deferred for now. For auto-updates, the same
script can additionally build and sign an installer EXE (`-Installer`) and emit a
WinSparkle appcast (`-WinSparklePrivateKey`, `-Channel stable|development`) whose
enclosure URL targets GitHub Releases. The installer removes the Swift DLLs that
builds up to 0.8.x installed (`scripts/windows/installer.iss`).

## Resolved / open questions

- **MSIX packaging** for distribution remains future work; development runs unpackaged.
