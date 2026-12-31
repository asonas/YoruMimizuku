---
title: Author (User) Tab
type: behavior
updated: 2026-12-31
sources:
  - docs/adr/0026-macos-three-pane.md
  - docs/adr/0002-overall-design.md
  - docs/adr/0008-ipados.md
  - docs/adr/0027-windows-csharp-core.md
  - apps/windows/Interop/CoreAccountClient.cs
  - apps/macos/Views/AuthorView.swift
  - apps/macos/Views/AuthorMediaGrid.swift
  - core/Sources/YoruMimizukuKit/AuthorMedia.swift
  - core/Sources/YoruMimizukuKit/ProfileHeaderViewModel.swift
  - apps/macos/Views/FollowButton.swift
  - apps/macos/Timeline/LiveAccountFollower.swift
  - design/elyx/screens/desktop.md
  - apps/windows/Core/FeedService.cs
  - apps/windows/Core/AuthorMedia.cs
  - apps/windows/Interop/Dtos.cs
  - apps/windows/App/ViewModels/AuthorMediaViewModel.cs
  - apps/windows/App/Views/AuthorView.xaml
  - apps/windows/App/ViewModels/AuthorViewModel.cs
  - apps/windows/App/ViewModels/WorkspaceViewModel.cs
  - apps/windows/App/Views/AuthorView.xaml.cs
  - apps/windows/App/Views/FeedView.xaml.cs
features:
  - name: Author (user) tab
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Profile media grid
    macos: full
    windows: full
    ios: planned
    android: planned
  - name: Copy a profile's handle or DID
    macos: full
    windows: full
    ios: planned
    android: planned
  - name: Follow and unfollow from a profile
    macos: full
    windows: none
    ios: none
    android: planned
    note: "Deliberate: the button was designed for and added to macOS first, so Windows and iPadOS profiles stay view-only (design/elyx/screens/desktop.md, [[author-tab]])."
---

# Author (User) Tab

The author tab shows a single user: a profile header above that user's posts. On macOS the header can also follow and unfollow them; on Windows and iPadOS it is view-only. It is opened by tapping a user's avatar anywhere the avatar appears, and it reuses the existing feed machinery rather than introducing a new list view. It is one of the tab kinds hosted by the [[app-shell]], and the posts it shows come from the same rendering path as [[timeline-streaming]] (plan `2026-06-08-phase-c-author-tab` (git history)).

## Opening an author tab

Tapping an author's avatar in the home feed, a filter feed, a notification row, a conversation, or an author feed opens (or re-selects) that user's tab. The avatar is made tappable on `PostRowView` (threaded through `FeedView` as `onOpenAuthor`), on notification rows (`NotificationsView`), and on conversation rows (`ConversationView`); each calls back to `WorkspaceModel.openAuthor(...)` (plan `2026-06-08-phase-c-author-tab` (git history) Task 10). On macOS the same callbacks call `DetailPaneModel.openAuthor(...)` instead, so the author page opens in the window's detail pane next to the timeline and "back" returns to the page that led there (`docs/adr/0026-macos-three-pane.md`). On [[windows]] `WorkspaceViewModel.OpenAuthor` opens the page in the detail pane too, keyed by the actor string, and opening the shown author again keeps the page ([[app-shell]]).

Because `PostDisplay` carries no DID field, the author's DID is derived from the post's AT-URI via `ATURI.repo(_:)`, which returns the authority segment of `at://<authority>/<collection>/<rkey>`. This helper was added as part of this work. When the URI is not a well-formed AT-URI the open is a no-op, so a malformed post never opens an empty tab (plan `2026-06-08-phase-c-author-tab` (git history) Task 10 Step 3).

## What the tab shows

The tab is a profile header (avatar, display name, `@handle`, and bio when available) above the user's `app.bsky.feed.getAuthorFeed` posts, fetched with `filter=posts_and_author_threads`. The header captures the tapped avatar's basics so it renders instantly, then loads the full profile in the background; a failed profile load keeps the initial snapshot rather than surfacing an error, because the header is cosmetic. The feed reuses `FeedView`, so infinite scroll and the post action affordances come along unchanged; on macOS its j/k keys stay with the timeline column. No platform can edit a profile, and only macOS can follow from it (see "Following") (plan `2026-06-08-phase-c-author-tab` (git history) Tasks 1, 2, 7).

On both desktops the page opens with プロフィール, a … menu for リストに追加 and, for another user, この人をミュート, and a close button. The sidebar account avatar opens your own page. The adjacent name opens the account menu. The copy menu beside the profile handle contains exactly two values, the handle without @ and the DID. An unavailable value is disabled, including `handle.invalid` and a DID still awaiting resolution from a notification handle (`apps/macos/Views/AuthorView.swift`, `apps/windows/Interop/Dtos.cs`, `apps/windows/App/Views/AuthorView.xaml.cs`).

### Following

Since 2026-12-31 a macOS profile has a button at the right end of the name's row. 「フォロー」 is filled with the accent color; 「フォロー中」 is outlined with a check. It keeps one size in every state, and a long name truncates instead of the button (`apps/macos/Views/FollowButton.swift`, `design/elyx/screens/desktop.md`).

- **State.** `viewer.following` in the `getProfile` response is the AT-URI of the viewer's own `app.bsky.graph.follow` record. The button is absent while the state is unknown (until the profile has loaded once, or without a `viewer`) and on the viewer's own page, which is recognized by the loaded profile's DID because a page can be opened by handle.
- **Following** creates the record at once. **Unfollowing** deletes it after 「フォローを解除しますか？」, the same confirmation as undoing a repost.
- **While sending** the button already shows the new state, with a spinner, and ignores presses, so a second press never creates a second record. A failure puts the previous state back. A profile fetched before the change finished does not undo it (`ProfileHeaderViewModel.swift`).
- The record is written as the window's account, not the app's current one (`apps/macos/Timeline/LiveAccountFollower.swift`, [[accounts]]).
- The follower count in the header stays as fetched until the profile loads again.

Windows and iPadOS have no follow control. This is deliberate for now: the button was designed for and added to macOS first (`design/elyx/screens/desktop.md`).

### 投稿 and メディア

Both desktop apps open on 投稿 and keep each tab's scroll position while the other is visible. The first visit to メディア requests `getAuthorFeed` with `filter=posts_with_media`. Match the post author's DID to the profile and keep one square per post with images or video. This excludes other people's reposted media. The three-column grid uses a stacked mark for several images and a play mark for video. The spoken label includes the kind, count and available alt text. An image opens the viewer. A video or a covered tile opens the post, keeping sensitive media covered ([[sensitive-media]]). Loading, failure with 再試行 and 「表示できるメディアはありません」 are distinct (`AuthorMedia.swift`, `AuthorMediaGrid.swift`, `apps/windows/Core/AuthorMedia.cs`, `AuthorView.xaml`).

On Windows the grid requests the next cursor when the last tile comes into view. It skips empty or overlapping pages, stops on a repeated cursor, and retries a failed page without dropping the tiles already shown. Closing the page discards late responses (`AuthorMediaViewModel.cs`, `AuthorView.xaml.cs`).

On [[windows]], the window's `IAccountClient` loads the feed with `AuthorFeedLoadAsync` (the C# core's `FeedService.GetAuthorFeedAsync`) and the header with `ProfileAsync` (`ProfileService.GetProfileAsync`). `AuthorViewModel` owns the profile snapshot plus a reused `TimelineViewModel` over `AuthorFeedLoadAsync`, and `AuthorView` renders the profile header above a nested `FeedView`. Feed and conversation avatars derive the DID from the post AT-URI; notification actors still open by handle because the grouped notification actor DTO has no DID, matching the accepted limitation below (`apps/windows/Interop/CoreAccountClient.cs`, `apps/windows/Core/FeedService.cs`, `apps/windows/App/ViewModels/AuthorViewModel.cs`, `apps/windows/App/Views/AuthorView.xaml.cs`).

On [[ipados]], post rows use the same AT-URI DID derivation and call
`WorkspaceModel.openAuthor(...)`; the author tab renders a small SwiftUI profile
header above a reused `TimelineListView` (`apps/ipados/Views/PostRowView.swift`,
`apps/ipados/Views/RootView.swift`).

## Architecture and lifecycle

A new `WorkspaceTab.author(UUID)` kind is backed by an ephemeral `AuthorTab`, which owns a reused `TimelineViewModel` (fed by `LiveAuthorFeedLoader` over the new `AuthorFeedService`) plus a small `ProfileHeaderViewModel` (fed by `LiveAuthorProfileLoader` over the existing `ProfileService`). `AuthorFeedService` mirrors `TimelineService`'s auth handling exactly — the `use_dpop_nonce` retry lives in the sender, and a 401 that is not a nonce challenge refreshes the access token once and retries — decoding into the existing `TimelineResponse` (plan `2026-06-08-phase-c-author-tab` (git history) Tasks 2–5).

`WorkspaceModel` de-duplicates author tabs by DID: re-tapping the same user re-selects the existing tab instead of opening a second one. Author tabs carry no unread badge and are not persisted across launches. An author feed polls only while it is on screen (plan `2026-06-08-phase-c-author-tab` (git history) Tasks 3, 9). On iPadOS that is while its tab is selected. On macOS `MainWindowView.pollShownAuthor()` starts polling for the author page shown in the detail pane, `DetailPaneModel` stops the feed of any author page it leaves, and closing the window stops the shown one. Restarting polling on an already loaded feed merges fresh posts on top rather than reloading, so returning to an author page keeps the older pages already read (`docs/adr/0026-macos-three-pane.md`). On iPadOS the sidebar lists open author tabs under a "ユーザー" section with no badge, mirroring the conversation section (Task 8). On macOS there is no author section; `DetailPaneModel` keeps the page in its history and the window polls only the shown author. Windows has no author section either: the author's `FeedView` polls only while it is on screen, and a page replaced before its first load finishes never starts polling (`apps/windows/App/Views/FeedView.xaml.cs`).

## Known limitations

Two limitations are accepted in this version:

- **Bio and counts on macOS only.** macOS maps the bio and followers / following / posts counts from `ProfileViewDetailed` into `AuthorProfile`, showing 「—」 for an absent count. Windows retains the basic profile snapshot used throughout the C# client (`apps/windows/Core/ProfileService.cs`, `apps/windows/Interop/CoreDtos.cs`). Its copy menu and media query use this snapshot's identifiers. iPadOS also shows only the name, handle and avatar.
- **Notification actors have no DID.** `NotificationGroup.Actor` exposes only `displayName` / `handle` / `avatarURL`, so author tabs opened from a notification dedupe by **handle** (passed as both the `actor` query value and the dedupe key), whereas tabs opened from a post dedupe by **DID**. Opening the same user from both a post and a notification can briefly create two tabs for that user.
