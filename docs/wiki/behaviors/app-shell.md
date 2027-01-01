---
title: App Shell (Window, Tabs, Sidebar)
type: behavior
updated: 2026-12-31
sources:
  - apps/windows/App/MainWindow.Composer.cs
  - apps/windows/App/Views/ComposerPane.xaml.cs
  - apps/windows/App/Views/PostActions.xaml.cs
  - apps/windows/App/Views/AuthorView.xaml.cs
  - apps/windows/Core/PostDisplay.cs
  - apps/windows/Core/SidebarScenery.cs
  - apps/windows/Core/DesignMetrics.cs
  - apps/windows/App/Views/SettingsView.xaml
  - apps/windows/App/Services/ThemeService.cs
  - core/Sources/YoruMimizukuKit/SidebarScenery.swift
  - design/scenery/README.md
  - core/Sources/YoruMimizukuKit/ThreadViewModel.swift
  - core/Sources/YoruMimizukuKit/ConversationPersisting.swift
  - core/Sources/YoruMimizukuKit/PostDisplay.swift
  - apps/macos/Views/TimelineRowView.swift
  - apps/macos/Persistence/FilterFileStore.swift
  - apps/ipados/Views/RootView.swift
  - apps/ipados/Workspace/UserDefaultsConversationStore.swift
  - apps/ipados/Persistence/FilterFileStore.swift
  - apps/windows/App/App.xaml.cs
  - apps/windows/App/Services/SavedFilterStore.cs
  - apps/windows/App/Views/ConversationView.xaml
  - apps/windows/App/Views/ConversationView.xaml.cs
  - apps/windows/App/Views/PostBody.cs
  - apps/macos/Views/FeedView.swift
  - docs/adr/0022-macos-prototype-detail-pane.md
  - core/Sources/BlueskyCore/Models/Record.swift
  - docs/adr/0023-macos-prototype-rows.md
  - docs/adr/0020-macos-prototype-chrome.md
  - docs/adr/0019-macos-commands-and-lists.md
  - apps/macos/Views/WorkspaceCommands.swift
  - apps/macos/Views/ListMembershipMenu.swift
  - apps/macos/Views/DraggedAuthor.swift
  - apps/macos/Timeline/LiveListMembershipEditor.swift
  - core/Sources/YoruMimizukuKit/ListMembershipModel.swift
  - docs/adr/0024-macos-saved-feeds-sidebar.md
  - core/Sources/YoruMimizukuKit/SavedFeedsModel.swift
  - apps/macos/Timeline/LiveSavedFeedsLoaders.swift
  - apps/windows/Core/ListMembershipModel.cs
  - apps/windows/Core/ListMembershipService.cs
  - apps/windows/App/Views/ListMembershipMenu.cs
  - apps/windows/App/Views/FeedView.xaml
  - apps/windows/App/Views/FeedView.xaml.cs
  - apps/windows/Core/SavedFeedsService.cs
  - apps/windows/Core/SavedFeedsModel.cs
  - apps/macos/Views/SavedFeedInfoButton.swift
  - docs/adr/0026-macos-three-pane.md
  - apps/macos/Views/DetailPaneView.swift
  - core/Sources/YoruMimizukuKit/DetailPaneModel.swift
  - docs/adr/0002-overall-design.md
  - docs/adr/0008-ipados.md
  - apps/macos/Views/NewPostCommand.swift
  - apps/macos/Views/SidebarView.swift
  - apps/macos/Views/FeedView.swift
  - apps/macos/Views/NotificationsView.swift
  - apps/macos/Views/ConversationView.swift
  - apps/macos/Views/PostRowView.swift
  - apps/macos/Views/MainWindowView.swift
  - apps/macos/Views/RootView.swift
  - apps/macos/Views/SettingsView.swift
  - apps/macos/YoruMimizukuApp.swift
  - apps/ipados/Views/PostRowView.swift
  - core/Sources/YoruMimizukuKit/ThreadViewModel.swift
  - core/Sources/YoruMimizukuKit/WorkspaceModel.swift
  - core/Sources/YoruMimizukuKit/WindowTitle.swift
  - apps/windows/App/MainWindow.xaml.cs
  - apps/windows/App/MainWindow.xaml
  - apps/windows/Core/DetailPaneModel.cs
  - apps/windows/Core/SavedFilter.cs
  - apps/windows/App/ViewModels/WorkspaceViewModel.cs
  - apps/windows/App/Services/WindowPlacement.cs
  - apps/windows/App/Services/AppSettings.cs
  - apps/windows/App/Views/RecordView.cs
  - apps/windows/Core/MutedAuthors.cs
  - apps/windows/Core/PostService.cs
features:
  - name: Desktop appearance and sidebar scenery
    macos: full
    windows: differs
    ios: planned
    android: planned
    note: "Both desktops use the same colors and 204-unit threshold. Windows hides scenery in its compact icon rail and in high contrast for legibility (MainWindow.xaml.cs, [[design-system]])."
  - name: Three-pane window (sidebar / timeline / detail pane)
    macos: full
    windows: differs
    ios: differs
    android: planned
    note: "Windows uses an icon rail and overlays detail at narrow widths for readability. An editor shares the pane to keep the timeline accessible while writing (MainWindow.Composer.cs, [[compose-post]]). iPadOS keeps conversation and author tabs in its sidebar instead of a detail pane ([[ipados]])."
  - name: Tabbed single-column shell (sidebar / tabs)
    macos: full
    windows: full
    ios: differs
    android: planned
    note: "iPadOS uses a dedicated touch-first `NavigationSplitView` shell under `apps/ipados`, not the macOS AppKit-chrome view ([[ipados]])."
  - name: Pinned feeds and lists in the sidebar
    macos: full
    windows: differs
    ios: none
    android: planned
    note: "macOS and Windows list the account's pinned feeds and lists (`savedFeedsPrefV2`) read-only; only the selected one polls ([[macos]], [[windows]]). Windows timelines have no header and its window title never names a tab, so a pin's description, creator and AT-URI are the sidebar row's tooltip instead of an ⓘ popover, and selecting a pin does not retitle the window (MainWindow.xaml.cs). The shared `WorkspaceTab.savedFeed` exists, but the iPad app does not show pins yet."
  - name: Menu bar commands (⌘1…⌘9, 投稿 menu)
    macos: full
    windows: differs
    ios: none
    android: planned
    note: "macOS View menu ⌘1…⌘9 select the first nine sidebar rows; the 投稿 menu acts on the focused timeline post ([[macos]]). Windows has no menu bar, so the same commands are keys with Ctrl for ⌘ and Alt for ⌥ (Ctrl+1…9, Ctrl+R, Ctrl+Enter, Ctrl+Shift+R/C, Ctrl+Alt+I, L) and the post's right-click menu, which selects its post and shows the keys; with no menu to disable, the keys do nothing until a post is selected, and they act in whichever pane has focus. The menu's この人をミュート is hidden on the viewer's own posts, as in the macOS row menu (MainWindow.xaml.cs, FeedView.xaml)."
  - name: Search (transient results)
    macos: full
    windows: differs
    ios: none
    android: planned
    note: "Both show a submitted search in the timeline column without saving; 'フィルターとして保存' turns it into a filter and choosing another timeline discards it ([[filters]]). macOS opens search from the sidebar's 検索 row (⌘F) with the field in the timeline's head, as in the desktop design. Windows keeps search (Ctrl+F) in the title bar so it stays available with the sidebar collapsed to an icon rail. Its command bar carries 'フィルターとして保存' beside 更新 (MainWindow.xaml, FeedView.xaml.cs)."
  - name: Add a person to a curated list (menu / drag)
    macos: full
    windows: differs
    ios: none
    android: planned
    note: "Both offer 'リストに追加' in a timeline post's right-click menu and add a dragged avatar's author to an own pinned curated list, writing app.bsky.graph.listitem records on the window account after re-reading the server ([[macos]], [[windows]]). A WinUI menu can change while it is open, so Windows reads the author's membership when the menu opens and redraws it when the answer arrives, instead of prefetching on pointer rest; and the Windows post body is selectable text, so right-clicking the body itself shows the text commands (FeedView.xaml, ListMembershipMenu.cs). Both also take a dropped avatar on a saved filter, adding a `from:` condition unless the filter is AND and already names a person, with the same toasts; the Windows rule is a port of `WorkspaceModel.addAuthor(handle:toFilter:)` in `Core/SavedFilter.cs` ([[filters]])."
  - name: Multiple windows
    macos: full
    windows: full
    ios: differs
    android: planned
    note: "macOS opens additional windows of the same `WindowGroup(id: \"main\")` via ⇧⌘N (`apps/macos/Views/NewPostCommand.swift`), matching Windows' Ctrl+Shift+N (only the primary owns the updater / notification polling); each macOS window shows the selected tab as its title (`WorkspaceModel.selectionTitle`) in Mission Control, the Window menu and the Dock, and the title bar shows the window's `@handle` in its middle (2026-12-21; from 2026-12-08 the toolbar showed the tab as its title and the handle only while the sidebar was hidden). Settings (theme/display-density/font/notification) now live-sync across every open window and the `Settings` scene: the four stores are app-level `@StateObject`s owned by `YoruMimizukuApp` and shared by reference rather than independent per-window instances reading `UserDefaults` at their own init, resolving the cross-window settings staleness previously noted here (plan `2026-07-24-apple-hig-remediation` (git history) S7, `apps/macos/YoruMimizukuApp.swift`). iPadOS now permits real OS-level multi-scening (Split View / Slide Over / Stage Manager / App Exposé) since `UIRequiresFullScreen` was dropped, mapping the per-window model to a per-scene `WorkspaceModel` — but two scenes signed into the same account still race on the per-account conversation-tab state (`UserDefaults`) and saved-filter file (last-writer-wins, no merge) ([[ipados]], [[windows]])."
  - name: Window size persistence
    macos: full
    windows: full
    ios: none
    android: planned
    note: "macOS restores the window frame automatically via SwiftUI WindowGroup scene restoration; Windows persists the Win32 WINDOWPLACEMENT (position, size, maximized state) to AppSettings and reapplies it after Activate ([[windows]]). iPad scene sizing is OS-managed, so nothing is persisted."
  - name: Display density A / B
    macos: full
    windows: differs
    ios: none
    android: planned
    note: "Windows adjusts conversation spacing and keeps media and actions available at both densities (ConversationView.xaml). iPadOS has no density setting ([[ipados]])."
---

# App Shell (Window, Tabs, Sidebar)

The app shell is the Yorufukurou-style frame that hosts every timeline: one window, a vertical-tab sidebar, a single content column, and a bottom composer. It is the navigation and layout layer; what fills the column is described in [[timeline-streaming]], and the account the shell operates under is described in [[accounts]].

## Window layout

A window carries an account switcher (the design's §7.1 slot is the title bar's top-right; the macOS build places it in the **sidebar footer** instead — see below), a top tab area whose right-edge `+` opens a source picker for a new tab, a single-column feed in the center, and a composer at the bottom (text box + Post). Clicking a post opens its thread (conversation tree). The app is multi-window: it uses SwiftUI `WindowGroup` with per-window state, so each window keeps its own tab set and active account (`0002-overall-design.md` §7.1, §8). The design also persisted each window's tab composition (§7.3); no platform ships that, and what a relaunch brings back is under "What a window restores" below.

The macOS build hides the title bar and has no toolbar (`.windowStyle(.hiddenTitleBar)`, again since 2026-12-21; from 2026-11-20 it used the unified toolbar) and three columns: the sidebar, the selected timeline, and a detail pane where conversations and author pages open (see "Detail pane" below). The default size is 1240×800 and the minimum width 900 (`docs/adr/0026-macos-three-pane.md`). The columns' ideal widths follow the desktop design's 1264 × 944 reference: sidebar 236, timeline 600, detail pane 428 (`DesignMetrics.desktopSidebarWidth` / `desktopTimelineWidth` / `desktopDetailWidth`, 2026-12-20); they stay resizable and collapsible as native split-view columns. As in the desktop design (2026-12-21), there is no row above the panes: the traffic lights sit in a 44pt band at the top of the sidebar, with the design's sidebar toggle (⌃⌘S also works) on its right, and each pane's head starts at the top edge. The account is named only at the sidebar's foot. The heads and the band move the window (`WindowDragGesture`); their controls stay clickable. With the sidebar collapsed, the timeline's head leaves room for the traffic lights and shows the toggle. The selected source stays the window's title for VoiceOver and the Window menu but is not drawn. Earlier the same day the title bar showed the account's `@handle`; before then the toolbar showed the source as its title, with search and compose on the right. Each timeline column opens with the design's 68pt head: the source's name in 20pt bold, then a "↑ 新着 n 件" pill while new posts are held, which turns into 読んでいた位置へ after they are accepted (2026-12-31, [[timeline-streaming]]; in a narrow column it leaves out the count of further arrivals), the timeline's own controls (a pinned feed's ⓘ, a search's 「フィルターとして保存」) and the pen that opens the composer (新規投稿, ⌘N). On 検索 the search field takes the name's place. The detail pane's head therefore sits directly under the title bar. The 通知 head has the same pill. The author page's feed has no head and shows the pill's text in an accent-tinted bar (`docs/adr/0020-macos-prototype-chrome.md` (`apps/macos/Views/SidebarView.swift`, `FeedView.swift`, `NotificationsView.swift`). Apple-specific window wiring lives on the [[macos]] page.

**Window size is remembered across launches.** macOS gets this from SwiftUI `WindowGroup` scene restoration automatically (the 1240×800 is only the first-run default). Windows has no equivalent built in — WinUI 3 / `AppWindow` exposes no placement persistence, and a width-only `AppWindow.Resize` mixes DPI units and is overwritten by the default size the first `Activate` applies — so it captures the Win32 `WINDOWPLACEMENT` (normal position, size, and maximized state) on window close into `AppSettings` and reapplies it *after* `Activate` on the next launch. Capture and restore both go through `GetWindowPlacement` / `SetWindowPlacement`, so the round-trip is DPI-consistent. Details are on the [[windows]] page.

On macOS the File menu's ⌘N is **新規投稿**: it opens the composer sheet over the focused window's current tab, matching what timeline clients conventionally bind to ⌘N. The command reaches the window through a `FocusedValues` entry published by `MainWindowView`, is disabled before login, and is a no-op while another sheet is already presented (`apps/macos/Views/NewPostCommand.swift`). The unmodified `n` shortcut inside a feed keeps opening the composer as before ([[timeline-streaming]]). The spec requires multi-window support (per-window account viewing, `0002-overall-design.md` §8), so the File menu also keeps a **新規ウィンドウ** command on **⇧⌘N** (matching the Windows build's Ctrl+Shift+N) that opens another `WindowGroup(id: "main")` window via `openWindow(id:)`; ⌘N itself was deliberately left on 新規投稿 rather than reverted to New Window, since that is this client's established convention (plan `2026-07-24-apple-hig-remediation` (git history) S4). Real multi-window verification (Mission Control / Window menu / Dock titles, ⇧⌘N, per-window account viewing) is pending — see [[manual-verification]] "S4".

The standard **⌘, (設定…)** command now opens a native SwiftUI `Settings { }` scene (`apps/macos/YoruMimizukuApp.swift`) rather than a per-window sheet: once an app declares a `Settings` scene, SwiftUI wires ⌘, to it automatically, so the custom `SettingsCommands` `CommandGroup` and the `FocusedValue`-published `OpenSettingsAction` that used to route the shortcut to the focused window's sheet were removed. The scene injects the same app-level settings-store instances (theme / display density / font / notifications) described on [[macos]] as `.environmentObject`s, so the settings window and every open timeline window always agree. Its tabs include the 通知 tab described in [[notifications]] (`apps/macos/Views/SettingsView.swift`, plan `2026-07-24-apple-hig-remediation` (git history) S7).

## What a window restores

The original design persisted each window's tab composition (`0002-overall-design.md` §7.3). That is the design intent, not what ships: no platform restores a window's tabs or selection, except the iPadOS conversation tabs.

- **macOS** builds the window's `WorkspaceModel` without a `persistence` argument, because conversations and author pages open in the detail pane (`apps/macos/Views/RootView.swift`, `docs/adr/0026-macos-three-pane.md`). The default `EphemeralConversationStore` loads nothing (`core/Sources/YoruMimizukuKit/ConversationPersisting.swift`), so `WorkspaceModel.restore()` selects home: every window opens on フォロー中 with an empty detail pane. Only the window frame comes back, through SwiftUI scene restoration.
- **iPadOS** still lists conversation tabs in its sidebar, so it passes `UserDefaultsConversationStore(key: "workspace.conversations.v1.<did>")` (`apps/ipados/Views/RootView.swift`, `apps/ipados/Workspace/UserDefaultsConversationStore.swift`). Per account, it saves the open conversation tabs and which of them is selected. On launch the conversation tabs come back and a saved conversation selection is selected again; any other selection (通知, a filter, an author tab) comes back as ホーム, and author tabs are not saved. The state is per account, not per scene ([[ipados]]).
- **Windows** builds each window's `WorkspaceViewModel` with フォロー中 selected, and `EnterShell` empties the detail pane (`apps/windows/App/ViewModels/WorkspaceViewModel.cs`, `apps/windows/App/MainWindow.xaml.cs`). `AppSettings` (`%LOCALAPPDATA%\YoruMimizuku\settings.json`) keeps the theme, density, font size, notification and update settings, and the window placement, which only the primary window saves when it closes; the next launch applies it to the window it opens (`apps/windows/App/Services/AppSettings.cs`, `apps/windows/App/Services/WindowPlacement.cs`, `apps/windows/App/App.xaml.cs`).

macOS and Windows match: neither has conversation tabs to restore. iPadOS differs on purpose, because it keeps the tabbed model (ADR 0026).

Saved filters persist on their own, as one JSON file per account, `filters-<DID>.json`: on macOS and iPadOS under Application Support in each app's folder (`apps/macos/Persistence/FilterFileStore.swift`, `apps/ipados/Persistence/FilterFileStore.swift`), on Windows under `%LOCALAPPDATA%\YoruMimizuku` (`apps/windows/App/Services/SavedFilterStore.cs`); see [[filters]]. On macOS and Windows, pinned feeds and lists are read from the server each time, not stored; iPadOS does not show pinned feeds. A window opens on the account the account store marks current ([[accounts]]).

## Display density (A / B)

Post rows render at one of two densities, selectable in settings, defaulting to **B** (`0002-overall-design.md` §7.2). On macOS since 2026-11-20 this applies only to conversations in the detail pane; timeline and author-page lists use the desktop prototype's fixed row (see "Timeline rows (macOS)"):

- **A (ultra-compact)**: small avatar, 1–2 lines, minimal padding; repost/reply context is a small single line. Optimizes scan-ability — the plain Yorufukurou look.
- **B (comfortable)**: large avatar, thumbnails, and per-post reply/repost/like actions with counts.

Windows preserves the existing compact default. The setting changes the vertical spacing of conversation content, while the fixed timeline row uses the same desktop measurements at either density (`AppSettings.cs`, `ConversationView.xaml`). The WinUI detail pane keeps full-size images and actions at both densities to keep replies and media accessible.

The density model is UI-framework-agnostic so it can be unit-tested: `DisplayDensity` (`.compact` / `.comfortable`, default `.comfortable`), `RelativeTimeFormatter` (deterministic short timestamps — "now", "30s", "2m", "3h", "2d"), and `PostDisplay` (the timeline-row view model) all live in `YoruMimizukuKit` and are verified with `swift test`. The SwiftUI `PostRowView` branches on the density value, and the bootstrap app shell was built against mock data (`PostDisplay.samples`) before real fetching landed (plan `2026-06-04-yorumimizuku-app-shell` (git history)). Thumbnail and action visibility may become independently toggleable from density (decided at implementation time, §7.2).

## Tabs (sources)

A tab is one of the seven v1 sources (home / notifications / custom feed / list / author / search / thread). Every tab runs under the window's active account. The design persisted the tab composition per window (`0002-overall-design.md` §7.3); what ships is under "What a window restores". The data behind each tab is abstracted by the `TimelineSource` protocol — see [[timeline-streaming]]. Tapping a user's avatar opens a view-only author tab for that user, deduplicated by DID and not persisted — see [[author-tab]].

## Conversation tab (thread view)

Opening a post's conversation anchors the thread on that post: ancestors render above it and replies render below, but only the focused post is interactive — `ThreadViewModel.post(id:)` (`core/Sources/YoruMimizukuKit/ThreadViewModel.swift`) resolves a post only when its id matches the current focus, so like/repost/quote never reach anything else in the tree. Ancestor rows and reply rows are accordingly rendered with `PostRowView(interactiveActions: false)`, which turns their action bar into static labels, and each row is wrapped in a plain button that re-anchors the tab on that post when tapped; this also stands in for the timestamp tap that `interactiveActions: false` otherwise disables (`apps/macos/Views/ConversationView.swift`, `parentBlock` / `replyRow`). [[ipados]] already renders both ancestor and reply rows this way; on macOS the reply rows previously left the action bar live even though it had no effect, until the row was brought in line with the ancestor rows. Manual verification of this behavior on a real macOS session is pending — see [[manual-verification]] "P0-1".

## Detail pane

On macOS a conversation or author page opens in the window's third column instead of replacing the timeline, so the timeline keeps its scroll position. The pane shows one page at a time, as in the desktop prototype (the back/forward history and ⌘[ / ⌘] of the first version were dropped on 2026-11-20): opening another page replaces it and close (×) empties it. Its 68pt head follows the desktop design (2026-12-20): for a conversation it shows the shown tab's name (会話 or レコード) in bold, the other tab as plain text that switches to it, and close on the right (the switch was a segmented control before, and was named スレッド until 2026-12-08). An author page's head reads プロフィール with a … menu before close ([[author-tab]]). The head never names the author, because the anchor post and the author page both open with the name (2026-12-08; before then the bar repeated the author’s display name). The pane uses the side color, like the sidebar; the conversation lays every post out the same way (34pt avatar, name, handle and time on one line) with a 「返信 N」 heading over the replies. 会話 shows the ancestors as compact rows, the anchor at full size (media with alt text, a warn box for labeled media, link card, quote box, counts that also act) and the replies as a tree indented 20pt per level with fold controls; レコード shows Handle / DID / URI and the record as stored (`com.atproto.repo.getRecord`), also reachable with 投稿 > レコードを表示 (⌥⌘I). If the thread fails to load, the anchor stays and the replies area shows the error with 再試行. A reply field under the conversation (available as soon as the anchor shows) sends a short reply with return or opens the composer with what was typed (`docs/adr/0022-macos-prototype-detail-pane.md`). `DetailPaneModel` holds the shown page and reuses `ConversationTab` / `AuthorTab`; an author feed polls only while its page is shown. Conversation tabs and author tabs are no longer listed in the macOS sidebar or persisted. The plain-key shortcuts (j/k/f/r/⇧R/l/s/o/n since 2026-11-21, [[timeline-streaming]]) belong to the timeline column only, so the feed inside an author page does not register them and the conversation view binds none of them. [[ipados]] keeps the tabbed model unchanged (`docs/adr/0026-macos-three-pane.md`, `apps/macos/Views/DetailPaneView.swift`, `core/Sources/YoruMimizukuKit/DetailPaneModel.swift`).

On [[windows]] the window has the same three panes (ADR 0026, Phase 7 of `docs/adr/0027-windows-csharp-core.md`): the 236-wide sidebar and a draggable 600 : 428 timeline/detail split at the reference width (`apps/windows/Core/DesignMetrics.cs`). A 44-DIP title bar keeps the OS caption buttons, the sidebar toggle and search. The WinUI window retains its accessible name and taskbar icon. Windows deliberately allows a smaller window (500 × 540 minimum) for side-by-side use. Below 916 DIPs the sidebar automatically switches to a 72-DIP icon rail unless the user has toggled it. Below 596 DIPs the rail stays compact to leave the timeline at least 360. With less than 680 DIPs left for the two panes (360 for the timeline and 320 for detail), detail covers the timeline until closed. The timeline still grows to 960 for wide media ([[timeline-media-layout]]). Clicking a post or its reply count opens that post's conversation. The reply label belongs to the row and never redirects to its parent. A quote opens the quoted conversation. An avatar, author name or `@mention` opens the author page. A hashtag opens a filter in the timeline column. The sidebar no longer lists conversation or author tabs. The Windows-only 下書き row opens saved drafts for this DID. It stays below notifications, outside the numbered rows and Ctrl+Shift+J/K traversal, preserving the existing timeline order (`MainWindow.Composer.cs`, [[compose-post]]). As on macOS, the pane shows one page at a time with no back / forward history (`docs/adr/0022-macos-prototype-detail-pane.md`): `DetailPaneModel` (`apps/windows/Core/DetailPaneModel.cs`, a port of the Swift model) keeps the shown page when it is opened again and replaces it when another is opened. The top row shares the native caption area. It shows 会話, レコード or プロフィール, the page actions and close (×), leaving space for the system buttons and a drag region. There is no second title row, including when detail covers the timeline. An author feed polls only while its view is on screen. In a conversation the parent and each reply re-anchor the pane, opening that post's conversation in place of the shown one, as macOS's ancestor and reply rows do; the reply button opens the conversation and composer together. Settings cover both columns and keep the existing views alive. Clicking the gear again or choosing a sidebar row returns to the workspace. Switching accounts or signing in again clears conversation and author pages built with the previous client. The editor stays open when the same DID signs back in. The empty pane is plain. The plain-key shortcuts stay focus-scoped as before: they act on whichever pane has keyboard focus, so nothing needs to be unregistered as on macOS (`apps/windows/App/MainWindow.xaml`, `apps/windows/App/MainWindow.xaml.cs`).

## Post row action paths

Every post row's right-click (macOS) or long-press (iPadOS) context menu offers the same three paths regardless of platform: 「リンクをコピー」(copy the public permalink), 「ブラウザで開く」(open that permalink in the default browser), and — only on the viewer's own posts — 「削除」(destructive), which still goes through the existing `confirmationDialog` unchanged (`apps/macos/Views/FeedView.swift`, `apps/ipados/Views/TimelineListView.swift`). On iPadOS the action bar already carries a visible `safari` button wired to the same `onOpenPermalink` closure, so the context-menu entry is a second, more discoverable route to an action that already existed; on macOS there is no visible action-bar Safari button, so the context menu is the only browser-open path for now — adding a visible macOS action-bar button was deliberately left open for later reconsideration (`apps/macos/Views/PostRowView.swift`, `apps/ipados/Views/PostRowView.swift`, plan `2026-07-24-apple-hig-remediation` (git history) S6).

### Copying a post's text (本文をコピー)

Since 2026-12-08 macOS offers **本文をコピー**, which copies a post's text. Posting clients often shorten a link's visible text, so the copy puts each web (HTTP or HTTPS) link back as its full URL; a link facet to another scheme, such as `mailto:`, is already plain text in the body and is copied as shown. Mentions and hashtags stay as shown (`PostDisplay.copyableBody` in `core/Sources/YoruMimizukuKit/PostDisplay.swift`). It sits just above リンクをコピー in three places: the timeline row's right-click menu, the 投稿 menu (no shortcut), and a right-click menu on the conversation pane's anchor and on its ancestor and reply rows, which also carries リンクをコピー. The menus leave it out, and the 投稿 menu disables it, when the post has no text. A toast reads 「本文をコピーしました」 (`apps/macos/Views/TimelineRowView.swift`, `apps/macos/Views/WorkspaceCommands.swift`, `apps/macos/Views/ConversationView.swift`). The body itself stays non-selectable so its links keep working ([[macos]]).

[[windows]] offers 本文をコピー in the row and conversation menus, including on the immediate parent and replies. It expands web links and keeps tags and mentions intact (`PostDisplay.CopyText`, `PostActions.xaml.cs`, `ConversationView.xaml.cs`). WinUI also supports selecting a portion of a feed or anchor body alongside clickable links. That native selection copies only the displayed characters.

On [[ipados]] the body `Text` is not selectable and the long-press menu offers only リンクをコピー, ブラウザで開く and 削除 (`apps/ipados/Views/PostRowView.swift`), so a post's text cannot be copied. No reason is recorded for this either, so it is a bug.

## Timeline rows (macOS)

The compact timeline row (`TimelineRowView`) shows the name with a check for verified authors, @handle, Japanese relative time, the full body (no line clamp, as on Windows), thumbnails, tags and reactions (counts only above zero, hidden by 表示 > 反応の数を隠す). Repost attribution and reply context can appear together ([[timeline-streaming]]). Clicking a row, or moving to it with j/k, shows it in the detail pane at once: the pane draws the anchor from the row's own post (`ThreadViewModel.preview`), fetches the thread 0.25 s after the page appears so a run of j/k does not start a fetch per post, and shows the ancestors and replies when it arrives, keeping the anchor in view when a deep reply's older ancestors are added above it. The row's copy is for reading only: its like and repost buttons work once the thread arrives, since the copy may predate the viewer's last change. Each j/k also decodes the full-size images of the next two posts in the direction of travel at the pane's size, so they come from the image cache. この人をミュート (post menu and right-click) mutes the author for the window's account and drops their posts from every timeline in the window ([[timeline-media-layout]], `docs/adr/0023-macos-prototype-rows.md`).

## Commands, search and lists (macOS)

The View menu's ⌘1…⌘9 select the first nine sidebar rows of the key window, in the order ⌘⇧J/K cycles (`WorkspaceModel.shortcutTabs`). A 投稿 menu acts on the post focused in the timeline column: reply ⌘↩, repost ⇧⌘R (the plain R key; undoing asks first), 引用して投稿 (⇧R), like (the plain F key), 本文をコピー (no shortcut, disabled for a post with no text), copy link ⇧⌘C and リストに追加, following the desktop prototype; it is disabled until a post is focused, and the plain keys stay with the timeline column. The View menu also has 新着を読み込む ⌘R, which accepts held rows or, when there are none, polls for new ones, and the Edit menu 検索 ⌘F, which opens 検索 and focuses its field (`apps/macos/Views/WorkspaceCommands.swift`).

[[windows]] has no menu bar, so the same commands are keys, with Ctrl for ⌘, and a timeline post's right-click menu. Ctrl+1…Ctrl+9 select the first nine timeline rows in the sidebar in the order Ctrl+Shift+J/K cycles (home, 通知, pinned feeds, pinned lists, filters; the フィルターを追加 row is not counted), and Ctrl+R accepts held rows or polls for new ones as the 更新 button does (`apps/windows/App/MainWindow.xaml.cs`). The right-click menu reads 返信 (Ctrl+Enter), リポスト or リポストを取り消す (Ctrl+Shift+R), 引用して投稿, いいね or いいねを取り消す (F), リンクをコピー (Ctrl+Shift+C), レコードを表示 (Ctrl+Alt+I, the macOS ⌥⌘I), 本文をコピー, ブラウザで開く, リストに追加 and この人をミュート (削除 on the viewer's own post), and opening it selects the post, as the macOS row menu does. The keys act on the post j/k or the menu last selected and do nothing before one is: there is no menu to show as disabled. 返信 opens the reply composer, as ⌘↩ does, and the row's reply button also opens the conversation. Like is f on both, in the timeline and in the conversation pane, and l opens the post's links; 引用して投稿 shows Shift+R, the timeline's ⇧R. リポスト and Ctrl+Shift+R ask 「リポストを取り消しますか？」 before undoing a repost, as the timeline's r does ([[timeline-streaming]]). The keys are focus-scoped like the plain keys, so they also act on an author page's feed in the detail pane when it has focus; the plain keys now ignore Ctrl and Alt, which leaves Ctrl+Shift+J/K and Ctrl+Shift+N to the window while a timeline has focus. The commands reuse the action bar's handlers (`apps/windows/App/Views/FeedView.xaml`, `apps/windows/App/Views/FeedView.xaml.cs`).

On Windows レコードを表示 opens the conversation's レコード view. The button in the heading switches between 会話 and レコード. The tab shows Handle, DID, URI and, for labeled media, Label, then the record as stored (`com.atproto.repo.getRecord`), indented with sorted keys, or "レコードを読み込めませんでした". Opening the shown post again from a row returns it to its thread, and any other page opens on its thread (`DetailPaneModel.OpenRecord` in `apps/windows/Core/DetailPaneModel.cs`, ported with the Swift tests). Windows reads the record the first time the tab shows and keeps it while the switch moves between the tabs, where macOS reads it again each time (`apps/windows/App/Views/RecordView.cs`).

この人をミュート mutes the author for the window's account (`app.bsky.graph.muteActor`), with no confirmation and the macOS toasts, "@handle をミュートしました" or "ミュートできませんでした". Windows keeps muted authors per account in each window. Active timelines drop the author's posts immediately. A cached timeline drops them when reopened, including held rows. A first page consisting only of muted posts automatically fetches the next page. The profile menu also offers list membership and mute actions (`apps/windows/Core/MutedAuthors.cs`, `apps/windows/App/Views/AuthorView.xaml.cs`, `PostActions.xaml.cs`).

The sidebar's 検索 row (⌘F) opens `WorkspaceTab.search` in the timeline column with only the search field in its head, focused, and a hint below it until a query is submitted. A blank query does nothing. A submitted search shows its results there as a temporary timeline, with the feed's loading and failure (再試行) states and 「一致する投稿はありません」 when nothing matches. 「フィルターとして保存」 keeps the shown query and is disabled once the field says something else. The header’s 「フィルターとして保存」 saves it as a filter. Choosing another timeline discards the temporary results ([[filters]]).

On [[windows]] the title-bar `AutoSuggestBox` keeps search accessible with the sidebar collapsed. Clicking the field, typing or pressing Ctrl+F opens search in the timeline column. Automatic focus changes when resizing do not start a search. The idle hint asks for a keyword and Enter. Blank input and IME conversion confirmation do not run a query. A submitted query is trimmed and becomes one keyword term (`SavedFilter.ForSearch`). The view distinguishes 検索中…, 「一致する投稿はありません」, an error with 再試行, and results. Only results offer 「フィルターとして保存」 beside 更新. Editing the query disables saving the previous results until the field matches again. Saving adds and selects the filter. Choosing a sidebar row discards the transient results and switching accounts also clears the text (`WorkspaceViewModel.cs`, `MainWindow.xaml.cs`, `FeedView.xaml.cs`, [[filters]]).

A post's right-click menu offers "リストに追加": the window account's curated lists (`app.bsky.graph.getListsWithMembership`, `purposes=curatelist`), checked where the author is on them, ending with a note that lists are public. Because a menu is built synchronously, membership comes from a cache that is filled once focus rests on a post; every change re-reads the server before writing, since the PDS accepts duplicate list items. Dragging a post's avatar onto one of the window account's own pinned curated lists adds the author to it; dropping it on a filter adds a `from:` condition, except on an AND filter that already names a person (`docs/adr/0019-macos-commands-and-lists.md`, `core/Sources/YoruMimizukuKit/ListMembershipModel.swift`, `apps/macos/Views/DraggedAuthor.swift`).

On [[windows]] a timeline post's right-click menu has the same "リストに追加" submenu, with the same empty and loading states, checks and public-list note, and the same toasts after a change. The cache, the one-change-at-a-time rule, the re-read before writing and the 30 s trust in a change the appview has not indexed are a port of the Swift model (`apps/windows/Core/ListMembershipModel.cs`, reads and writes in `apps/windows/Core/ListMembershipService.cs`); each account has one model, shared by its windows (`IAccountClient.ListMembership`). Windows reads an author's membership when the menu opens, at most once a minute per author, and redraws the open submenu when the answer arrives, because a WinUI `MenuFlyout` can change while it is open; macOS cannot, so it prefetches when the pointer rests. The post body is selectable text on Windows, so right-clicking the body shows the text commands and the rest of the row shows the post menu. A post's avatar drags its author (the app format `as.ason.YoruMimizuku.author`, and `@handle` text for other apps); one of the account's own pinned curated lists in the sidebar accepts the drop, outlines itself while the drag is over it, and adds the author. A saved filter row accepts the same drop and, as on macOS, adds a `from:` condition for the author's handle and saves the filter, unless the filter is AND and already names a person; the toasts are the macOS ones (`SavedFilter.AddingAuthor` in `apps/windows/Core/SavedFilter.cs`, `apps/windows/App/Views/ListMembershipMenu.cs`, `apps/windows/App/Views/FeedView.xaml.cs`, `apps/windows/App/MainWindow.xaml.cs`).

## Sidebar / tab UI

### Pinned feeds and lists (macOS, Windows)

The macOS sidebar follows the desktop design (since 2026-12-20; before then the Lenses prototype). At the top, and never scrolling, are the フォロー中 (the home timeline, renamed via `WorkspaceModel.homeTitle`, with the design's house icon), 通知 and 検索 (⌘F) rows. There is no new-post button: new posts start from the pen in the timeline's head (2026-12-21; before then an accent-filled 新規投稿 button sat above the rows). Since 2027-01-01 a 下書き row follows 検索, with the number of saved drafts in the shortcut's muted style and nothing at zero. It opens the draft list as a popover to its right and is never the selected row, because the middle column keeps its timeline (`docs/adr/0028-macos-drafts.md`, [[compose-post]]). フィード and リスト have no ＋, since pins are read-only; only フィルター has one. The foot shows the account's display name over its handle (the handle alone when the profile has no display name, from `getProfile` with the avatar) and the switch mark; it opens the account menu, and the gear beside it is a separate control (2026-12-21). The avatar beside them opens the account's own page in the detail pane, as an author's avatar does. Below them only the groups フィード (pinned feeds), リスト and フィルター scroll, and the account bar (78pt) stays at the foot. Rows are one line with a muted icon and body-colored title; the selected row has the `navSelection` fill, a bold link-colored title and icon, and the VoiceOver selected trait. A row shows its View-menu shortcut (⌘1…⌘9) on the right, or its unread count in the repost green in its place. Settings → 表示 →「サイドバーに夜景を表示」 draws a night ridge (a pale moonlit one in the light appearance) at the foot of the scrolling area, only while the items leave at least 204pt free under the last one (`SidebarScenery`, `DesignMetrics.desktopSceneryHeight`); the scenery's own height is not counted, a hidden scenery reserves no room, running out of room hides it without changing the setting, and it takes no clicks, focus or VoiceOver. It is off by default until the default is decided. The window shows no app name or logo anywhere, the login screen included; the Dock carries the icon (`apps/macos/Views/SidebarView.swift`, `core/Sources/YoruMimizukuKit/SidebarScenery.swift`, `design/scenery/README.md`). Filter rows show only their name, with the query as tooltip and 編集… / 削除 on right-click. フィード and リスト list the feeds and lists the account pinned in Bluesky (`app.bsky.actor.getPreferences`, `savedFeedsPrefV2`), in pin order; a section with no pins is hidden, and the pinned following timeline is the home row rather than a second entry. Selecting one shows its timeline (`app.bsky.feed.getFeed` / `app.bsky.feed.getListFeed`) in the middle column, titles the window, and gives the header an ⓘ popover with the description, the creator's handle and the AT-URI. Pins are read-only in the app and are re-read whenever the app becomes active: a reload replaces them, a feed unpinned elsewhere stops polling, and if it was selected the window falls back to home. Only the selected pinned feed polls and pinned feeds carry no unread badge. Deleted feeds and unresolvable lists are skipped (`docs/adr/0024-macos-saved-feeds-sidebar.md`, `core/Sources/YoruMimizukuKit/SavedFeedsModel.swift`, `apps/macos/Timeline/LiveSavedFeedsLoaders.swift`, `apps/macos/Views/SavedFeedInfoButton.swift`).

Windows fixes フォロー中, 通知 and 下書き above the scrolling フィード / リスト / フィルター area. Zero drafts show no count. Ctrl+N opens the editor without a compose button in the sidebar or timeline command bar. The first nine timelines show Ctrl+1…9 left-aligned in a column measured with Ctrl+M. A nonzero notification badge uses monospaced digits in place of the shortcut. The fixed 78-DIP account bar shows the display name and @handle. Its avatar opens the viewer's [[author-tab]] and its name opens the account menu. The icon rail keeps a separate account-menu button below the avatar. Filter editing and deletion live in the context menu. The settings gear opens the Windows settings surface in the same window. The scenery switch defaults to off (`display.sidebarScenery`). The full list's natural height excludes the image, so showing it never changes the 204-DIP test (`apps/windows/Core/SidebarScenery.cs`, `MainWindow.xaml`). Windows deliberately hides the 236-wide illustration on the icon rail and in high contrast, keeping the setting. The shared SVGs are in `design/scenery/`. See [[design-system]] for appearance and high contrast.

Windows shows the same pins in the same order as macOS. It reads them with the same calls and skips the same items (`apps/windows/Core/SavedFeedsService.cs`, `apps/windows/Core/SavedFeedsModel.cs`), re-reads them whenever the window comes forward and when its account changes, falls back to home when the selected pin is gone, and opens a pin's timeline in the timeline column; only the selected pin polls, because a feed view polls only while it is on screen. Two details differ on purpose because Windows timelines have no header and the window title never names a tab: the description, creator handle and AT-URI are the sidebar row's tooltip instead of an ⓘ popover, and selecting a pin does not retitle the window (`apps/windows/App/MainWindow.xaml.cs`).

The vertical-tab sidebar (home / notifications / filters; on macOS also pinned feeds and lists; on iPadOS also conversations and authors) keeps its tab state in `WorkspaceModel` (`@MainActor ObservableObject`), rendered by the `NavigationSplitView` in `MainWindowView`. The `SidebarRow` component is display-only and receives theme colors from `ThemeStore`. Its look and density follow the reference app cmux (plan `2026-06-05-yorumimizuku-cmux-sidebar` (git history)):

- (Superseded on macOS: the selection is now the design's tinted `navSelection` fill described above.) Selection was a **solid fill** (`RoundedRectangle(cornerRadius: 6)` in the accent color) with the foreground forced to white, not a faint tint or a left bar.
- Navigation rows (home / notifications) are icon + title; a conversation row is display name (12.5 semibold) + body snippet (11, up to 2 lines) + `@handle` (10 monospaced). A close `xmark` appears top-right on hover only.
- The accent color is left to `ThemeStore` (cmux's `#0091FF` is not forced); only the selected row fixes "accent fill + white text".

Open questions carried in the plan: whether navigation rows show an unread badge (tied to [[notifications]]), and how much metadata a conversation row should carry.

The sidebar ends in a **footer** (78pt, a 36pt avatar beside the bold `@handle`) that doubles as the macOS account switcher: the `@handle` opens a borderless menu of stored accounts plus add-account / log-out, and a gear button (carrying the update-available dot) opens the native `Settings` scene via `@Environment(\.openSettings)` (previously a per-window sheet — see above). This is where the design's top-right switcher actually lives on macOS; the menu's behavior and the `summaries()` / `removeAndAdvance(did:)` plumbing are in [[accounts]] (`apps/macos/Views/SidebarView.swift`).

Close/edit are not hover-only: `SidebarRow` also exposes a `.contextMenu` (Control-click or right-click) with the same "フィルターを編集" / "タブを閉じる" actions, and VoiceOver users reach them through `.accessibilityActions` (the row is one combined element labeled with title + subtitle, so a rotor/VO+Command+Space custom-actions sweep surfaces both without needing the hover-revealed icon buttons at all) (plan `2026-07-24-apple-hig-remediation` (git history) P0-2). Real VoiceOver / Accessibility Inspector verification of this is pending — see [[manual-verification]] "P0-2".

On [[ipados]], the shell is a separate SwiftUI implementation under
`apps/ipados`. It uses `NavigationSplitView`, visible touch actions, and a simple
search-field path to create saved-search tabs. Hover-only affordances are not
used, and the macOS settings surface (theme / font / display density) is not
replicated yet (`0008-ipados.md` §6, [[ipados]]).
