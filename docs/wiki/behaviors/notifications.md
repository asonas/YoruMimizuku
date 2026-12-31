---
title: Notifications
type: behavior
updated: 2026-12-31
sources:
  - apps/windows/App/Views/NotificationsView.xaml.cs
  - apps/windows/Core/NotificationGroup.cs
  - docs/adr/0002-overall-design.md
  - core/Sources/BlueskyCore/XRPC/NotificationsService.swift
  - docs/adr/0008-ipados.md
  - docs/adr/0001-notification-read-state.md
  - core/Sources/YoruMimizukuKit/NotificationUnreadStore.swift
  - apps/macos/NotificationSettings.swift
  - apps/macos/Views/SettingsView.swift
  - apps/macos/Views/MainWindowView.swift
  - apps/macos/Views/NotificationsView.swift
  - core/Sources/YoruMimizukuKit/NotificationGroup.swift
  - core/Sources/YoruMimizukuKit/NotificationsViewModel.swift
  - apps/windows/App/ViewModels/NotificationsViewModel.cs
  - apps/windows/App/MainWindow.xaml.cs
  - apps/ipados/Views/NotificationsListView.swift
  - apps/ipadosTests/NotificationsEmptySnapshotTests.swift
features:
  - name: In-app notifications tab
    macos: full
    windows: full
    ios: full
    android: planned
  - name: OS banner + unread badge
    macos: limited
    windows: differs
    ios: limited
    android: planned
    note: "macOS supports the numeric Dock badge. Banners are pending. iPadOS has an in-app badge. Windows displays a toast and flashes the taskbar ([[macos]], [[ipados]], [[windows]])."
  - name: In-app notification settings (interval / badges)
    macos: full
    windows: full
    ios: none
    android: planned
    note: "macOS and Windows expose a 通知 settings section to choose the poll interval (15/30/60/300s) and toggle the unread badge, persisted under the same keys (Windows in AppSettings, applied live to the notifications timer and tab badge); iPadOS has no such settings UI yet ([[windows]], [[ipados]])."
  - name: Open a notification row
    macos: full
    windows: full
    ios: limited
    android: planned
    note: "Windows routes the row by reason and the avatar by DID (`NotificationGroup.cs`). iPadOS opens a like's or repost's post from its snippet only; `NotificationsListView.swift` does not use `openTarget` yet ([[ipados]])."
  - name: Keyboard navigation (j/k)
    macos: full
    windows: full
    ios: none
    android: planned
    note: "Windows uses j/k in the focused list (`NotificationsView.xaml.cs`). iPadOS: `NotificationsListView.swift` handles no keys yet; a feature not built, like its other keyboard gaps ([[ipados]])."
---

# Notifications

Notifications reach the user through two channels: an in-app "Notifications" tab and OS-level surfacing (a banner plus a Dock badge). Both are fed by polling the same endpoints (`0002-overall-design.md` §9).

## In-app tab

The Notifications tab fetches `listNotifications` and groups items by kind (like / repost / follow / reply / mention / quote). Read state is advanced with `updateSeen`. As a polled, server-computed source it shares the timeline machinery — interval polling + backoff + pull-to-refresh — described in [[timeline-streaming]] (§6.3), and it additionally calls `getUnreadCount` to drive the badge.

On macOS and [[windows]], notifications that arrive after the tab was first shown are held behind the same count button as posts, and the list keeps its position ([[timeline-streaming]]). A group that gains a newer reaction counts as new and moves up when accepted. On macOS a held notification has not been shown, so it stays unread and keeps the badge until it is accepted (`docs/adr/0001-notification-read-state.md`, `NotificationsViewModel.acceptNewItems`).

The `listNotifications` request always carries an explicit `priority=false`. When the parameter is omitted, the AppView falls back to the account-level "priority notifications" preference, which silently drops notifications (such as replies) from accounts the viewer does not follow. The app has no priority-only mode of its own, so it always requests the full stream (`NotificationsService.swift` `notificationsURL`).

## Dock badge on macOS

The Dock shows the sum of Bluesky's unread counts across accounts with open windows. Two windows for the same account share one count and poller. Closing the last window for an account removes its contribution. A positive total appears on the Dock icon when the Dock preference is enabled. Zero clears the badge.

The notifications sidebar uses the same server count for its account. When the key window displays the notification list in the active app, it sends `updateSeen` through the newest notification timestamp in that page. A failed write retains that boundary for retry. Each successful `getUnreadCount` reconciles the display with other clients. A failed fetch retains the last known count, and an account with no successful fetch contributes nothing. See `0001-notification-read-state.md`. Notification Center banners remain planned.

## Notification settings (macOS)

macOS exposes the in-app notification behavior in a **「通知」** tab in Settings (the fifth tab alongside appearance / font / display / updates), reachable with ⌘, (see [[app-shell]]). Its preferences are persisted in `NotificationSettingsStore` (`@MainActor ObservableObject`, backed by `UserDefaults`):

- **Polling interval** — `pollIntervalSeconds`, chosen from a fixed set (`15 / 30 / 60 / 300`, default 30; a stored value off the set is snapped to the nearest choice on load). Exposed as a `Duration` (`pollInterval`). `MainWindowView` starts every poller — the home timeline, the notifications source, and each filter tab — at this interval, and re-applies it the moment it changes by restarting all pollers, so a setting change takes effect without a relaunch (key `notifications.pollIntervalSeconds`).
- **Badge visibility** — `showsUnreadBadges` (default on). When off, the sidebar suppresses every unread/new badge while polling continues unchanged, so counts are still tracked but never shown (key `notifications.showsUnreadBadges`).

- **Dock visibility** — `showsDockBadge` inherits the sidebar badge preference once and is stored separately under `notifications.showsDockBadge`. Changes apply immediately.

## Sidebar / navigation unread badge

The app also has an in-app unread badge path. On Windows, `NotificationsViewModel` keeps a local `UnreadCount` using the same "items above the last seen top item" rule as `UnreadCounter`, and `MainWindow` refreshes notifications every 30 seconds while the shell is open. Selecting the Notifications tab calls `SetActive(true)` / `MarkSeen()` and clears the badge; leaving the tab lets the next poll accumulate a count on the sidebar row. When that poll raises the unread count, `MainWindow` also fires an OS toast through the Windows App SDK `AppNotificationManager` and flashes the taskbar with `FlashWindowEx` (`Services/NotificationAlerts.cs`), so Windows — unlike macOS — does surface notifications at the OS level; only a persistent numeric taskbar badge is still missing, pending packaged (MSIX) identity (`apps/windows/App/ViewModels/NotificationsViewModel.cs`, `apps/windows/App/MainWindow.xaml.cs`).

On [[ipados]], `NotificationsViewModel` drives the in-app tab and sidebar badge
through foreground polling. The MVP intentionally does not promise background
polling-based banners; push notifications would need a separate design
(`0008-ipados.md` §9).

### Empty state (iPadOS)

As of plan `2026-07-24-apple-hig-remediation` (git history) (S5), an empty `.loaded([])` state in
`NotificationsListView` shows a `ContentUnavailableView("通知はまだありません",
systemImage: "bell.slash")` inside a `ScrollView` with `.refreshable`, instead of a
bare, un-refreshable blank `List`. This matches the copy and icon macOS has used
since `NotificationsView.swift`'s `emptyState` (§"Opening a notification row"
above references the same file). A snapshot regression test
(`apps/ipadosTests/NotificationsEmptySnapshotTests.swift`) pins this against a
recorded reference PNG.

## Opening a notification row

`NotificationGroup.openTarget` decides what a row opens: a like or repost opens the post it targets (`subjectURI`, the API's `reasonSubject`); a reply, mention or quote opens the incoming post itself (`recordURI`, the notification's own `uri`), not the post it answers; a follow opens the first follower's profile. Other reasons open nothing (`core/Sources/YoruMimizukuKit/NotificationGroup.swift`, unit-tested).

On macOS, clicking anywhere on a row opens its target in the window's detail pane (`docs/adr/0026-macos-three-pane.md`). The avatars keep their own click, which opens that actor's profile, and the chevron of a grouped row only expands it. A hovered row takes the row hover fill. Posts open through the URI-based `openConversation(anchorID:title:handle:subtitle:)` of `DetailPaneModel` (and `WorkspaceModel`, for iPadOS), because notification groups carry a URI and a snippet, not a full `PostDisplay` (`apps/macos/Views/NotificationsView.swift`, `apps/macos/Views/MainWindowView.swift`).

On [[windows]], the avatar opens the actor by DID and the rest of the row uses the same reason-specific targets. New groups and updates to grouped activity wait behind the count button until requested. The unread badge remains independent of this count. Ctrl+R also accepts them. The first visible group and its offset are kept for each account ([[timeline-streaming]], `apps/windows/Core/NotificationGroup.cs`, `apps/windows/App/Views/NotificationsView.xaml.cs`).

## Keyboard navigation (macOS and Windows)

Windows handles j/k in the focused list, in displayed group order, and opens the selected target (`NotificationsView.xaml.cs`).

j and k move a focus through the notifications tab, as they do in a feed ([[timeline-streaming]]). The focused row takes the selection fill in place of the unread tint and scrolls into view. Each move opens the row as a click does (see above). The shortcuts are off while the image lightbox is open. Clicking a row also moves the focus to it (`apps/macos/Views/NotificationsView.swift`).

A like row's icon is `heart-filled` in the like color, matching a liked post in the feed ([[design-system]]).
