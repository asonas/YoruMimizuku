---
title: Author (User) Tab
type: behavior
updated: 2026-12-21
sources:
  - docs/adr/0026-macos-three-pane.md
  - docs/adr/0002-overall-design.md
  - docs/adr/0008-ipados.md
  - docs/adr/0027-windows-csharp-core.md
  - apps/windows/Interop/CoreAccountClient.cs
  - apps/windows/Core/FeedService.cs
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
---

# Author (User) Tab

The author tab is a view-only window onto a single user: a profile header above that user's posts. It is opened by tapping a user's avatar anywhere the avatar appears, and it reuses the existing feed machinery rather than introducing a new list view. It is one of the tab kinds hosted by the [[app-shell]], and the posts it shows come from the same rendering path as [[timeline-streaming]] (plan `2026-06-08-phase-c-author-tab` (git history)).

## Opening an author tab

Tapping an author's avatar in the home feed, a filter feed, a notification row, a conversation, or an author feed opens (or re-selects) that user's tab. The avatar is made tappable on `PostRowView` (threaded through `FeedView` as `onOpenAuthor`), on notification rows (`NotificationsView`), and on conversation rows (`ConversationView`); each calls back to `WorkspaceModel.openAuthor(...)` (plan `2026-06-08-phase-c-author-tab` (git history) Task 10). On macOS the same callbacks call `DetailPaneModel.openAuthor(...)` instead, so the author page opens in the window's detail pane next to the timeline and "back" returns to the page that led there (`docs/adr/0026-macos-three-pane.md`). On [[windows]] `WorkspaceViewModel.OpenAuthor` opens the page in the detail pane too, keyed by the actor string, and opening the shown author again keeps the page ([[app-shell]]).

Because `PostDisplay` carries no DID field, the author's DID is derived from the post's AT-URI via `ATURI.repo(_:)`, which returns the authority segment of `at://<authority>/<collection>/<rkey>`. This helper was added as part of this work. When the URI is not a well-formed AT-URI the open is a no-op, so a malformed post never opens an empty tab (plan `2026-06-08-phase-c-author-tab` (git history) Task 10 Step 3).

## What the tab shows

The tab is a profile header (avatar, display name, `@handle`, and bio when available) above the user's `app.bsky.feed.getAuthorFeed` posts, fetched with `filter=posts_and_author_threads`. The header captures the tapped avatar's basics so it renders instantly, then loads the full profile in the background; a failed profile load keeps the initial snapshot rather than surfacing an error, because the header is cosmetic. The feed reuses `FeedView`, so infinite scroll and the post action affordances come along unchanged; on macOS its j/k keys stay with the timeline column. The tab is strictly view-only — there is no follow or edit control (plan `2026-06-08-phase-c-author-tab` (git history) Tasks 1, 2, 7).

On macOS the page follows the desktop design (2026-12-20): the detail pane's head names it プロフィール, with a … menu holding リストに追加 and, for someone other than the viewer, この人をミュート (the same actions a post's menu offers), and close. Below it the header shows a 56pt face, the name, the handle with a copy button whose native menu copies the handle (without @; disabled for `handle.invalid`) or the DID (the follower count until 2026-12-21), the bio, and the followers / following / posts counts from `app.bsky.actor.getProfile`. A count the response leaves out shows as 「—」, never 0. The page uses the pane's side color, and the header keeps its full height above the feed (`apps/macos/Views/AuthorView.swift`, `apps/macos/Views/DetailPaneView.swift`). Since 2026-12-21 投稿 and メディア tabs sit under the header, 投稿 first; each keeps its scroll while the other is shown. メディア loads `getAuthorFeed` with `filter=posts_with_media` when first shown and lays the author's own posts with an image or a video (`AuthorMedia.posts`, matched on the loaded profile's DID) one per square tile in three columns, with a stacked mark for several images and a play mark for video (decorations; the tile's spoken label names the kind, count and alt text). A tile opens its images in the lightbox, or its post for a video or labeled media, which stays covered. Loading, failure with 再試行, and 「表示できるメディアはありません」 are told apart (`apps/macos/Views/AuthorMediaGrid.swift`).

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

- **Bio and counts on macOS only.** `ProfileService` decodes `ProfileViewDetailed` (bio and the three counts) since 2026-12-20, and the macOS loader maps them into `AuthorProfile`. The iPadOS loader still passes no bio or counts, so its header shows name, handle, and avatar as before.
- **Notification actors have no DID.** `NotificationGroup.Actor` exposes only `displayName` / `handle` / `avatarURL`, so author tabs opened from a notification dedupe by **handle** (passed as both the `actor` query value and the dedupe key), whereas tabs opened from a post dedupe by **DID**. Opening the same user from both a post and a notification can briefly create two tabs for that user.
