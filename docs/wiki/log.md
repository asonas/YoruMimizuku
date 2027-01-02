---
type: log
---

# Wiki Log

Append-only operation log for wiki maintenance. New entries go at the **top**.
Each entry is a `## YYYY-MM-DD <op>` heading followed by a short bullet body
(`sources` / `updated` / `created` / `note` as appropriate).
Recent activity: `grep "^## " log.md | head -5`.

## 2027-01-02 update (renewed tokens that could not be saved)

- sources: `docs/adr/0030-retry-unsaved-renewals.md`, `core/Sources/BlueskyCore/Account/UnsavedRenewals.swift`, `apps/macos/Compose/LiveComposer.swift`
- updated: [[oauth-flow]], [[compose-post]], [[accounts]], [[macos]]
- note: macOS no longer shows a post that the server accepted as failed when the Keychain refuses the renewed tokens. They are kept in memory and retried; iPadOS gets the 30-second retry through the shared core. Windows does not retry yet.

## 2027-01-02 update (metadata before a renewal, accounts of the apps)

- sources: `docs/adr/0029-hold-token-renewals.md`, `core/Sources/BlueskyCore/OAuth/SessionRefresher.swift`, `core/Sources/PlatformApple/GuardedAccounts.swift`
- updated: [[oauth-flow]], [[ipados]]
- note: The metadata fetch before a renewal ignores the URL cache, so a wake without a network no longer sends the token. Both apps make their accounts through `GuardedAccounts`. Recorded what happens when no wake notice comes.

## 2027-01-01 update (renewals held around sleep and quitting)

- sources: `docs/adr/0029-hold-token-renewals.md`, `core/Sources/BlueskyCore/OAuth/RefreshGate.swift`, `core/Sources/PlatformApple/SessionGuard.swift`, `core/Sources/PlatformApple/SessionLog.swift`
- updated: [[oauth-flow]], [[accounts]], [[macos]]
- note: macOS and iPadOS no longer lose a renewal's answer to sleep, quitting or the background, and log why a session ended. Windows does neither yet.

## 2027-01-01 update (long titles in link cards)

- sources: `core/Sources/YoruMimizukuKit/LinkCard.swift`
- updated: [[timeline-streaming]]
- note: The Swift core clips a link card's title and description, so a title of thousands of flag emoji no longer freezes the timeline on macOS and iPadOS.

## 2027-01-01 update (macOS drafts)

- sources: `docs/adr/0028-macos-drafts.md`, `core/Sources/YoruMimizukuKit/Drafts/`, `apps/macos/Views/DraftsPopover.swift`, `apps/macos/QuitGuard.swift`, `apps/macos/AppDelegate.swift`
- updated: [[compose-post]], [[app-shell]], [[macos]], [[ipados]], [[manual-verification]], [[design-system]]
- note: macOS keeps unsent posts per account and lists them from the sidebar. Quitting from the Dock now works while the composer is open. The popover list and the unencrypted files are recorded as deliberate differences from Windows.

## 2026-12-31 update (macOS gaps and scrolling)

- sources: `core/Sources/YoruMimizukuKit/FeedRows.swift`, `apps/macos/Views/ReadingScroller.swift`
- updated: [[timeline-streaming]]
- note: A gap in the held timeline keeps its own place when posts next to it are reposted or deleted, and rows that change during a scroll no longer stop it.

## 2026-12-31 update (macOS holds new rows)

- sources: `core/Sources/YoruMimizukuKit/ReadingState.swift`, `core/Sources/YoruMimizukuKit/TimelineViewModel.swift`, `core/Sources/YoruMimizukuKit/NotificationsViewModel.swift`, `apps/macos/Views/ReadingScroller.swift`, `design/elyx/IMPLEMENTATION.md`
- updated: [[timeline-streaming]], [[notifications]], [[app-shell]]
- note: macOS now holds new posts and notifications behind a count and returns to the reading position, as Windows does. iPadOS keeps the immediate merge, recorded as a deliberate difference.

## 2026-12-31 update (macOS follow and unfollow from a profile)

- sources: `core/Sources/YoruMimizukuKit/ProfileHeaderViewModel.swift`, `apps/macos/Views/FollowButton.swift`, `apps/macos/Timeline/LiveAccountFollower.swift`, `design/elyx/screens/desktop.md`
- updated: [[author-tab]], [[design-system]]
- note: The macOS profile gained a follow button. Windows and iPadOS stay view-only, recorded as a deliberate difference.

## 2026-12-25 update (iPadOS footer avatar after a re-login)

- sources: `core/Sources/PlatformApple/SignedInSession.swift`, `apps/ipados/Views/RootView.swift`
- updated: [[accounts]], [[architecture]], [[oauth-flow]]
- note: iPadOS had the same bug as macOS and now uses the same modifier, which moved to `PlatformApple`. Windows was never affected: it reloads the footer whenever it enters the shell.

## 2026-12-25 update (macOS footer avatar after a re-login)

- sources: `apps/macos/Views/SignedInSession.swift`, `apps/macos/Views/RootView.swift`
- updated: [[accounts]]
- note: The avatar and display name are fetched again after signing in to the same account. Before, they stayed empty until a relaunch or an account switch.

## 2026-12-22 update (Windows relative timestamps)

- sources: `apps/windows/App/Services/RelativeTime.cs`, `apps/windows/Interop.Tests/RelativeTimeTests.cs`, `core/Sources/YoruMimizukuKit/RelativeTimeFormatter.swift`
- updated: [[windows]]
- note: Windows posts and conversations use the same Japanese time units as the macOS desktop.

## 2026-12-22 update (Windows repost and reply context)

- sources: `apps/windows/App/Views/FeedView.xaml`, `apps/windows/App/ViewModels/PostItem.cs`, `apps/windows/Interop.Tests/FeedMappingTests.cs`
- updated: [[timeline-streaming]], [[timeline-media-layout]], [[windows]], [[app-shell]]
- note: Repost and reply labels align with the author’s name in a shared area above it. A connected reply keeps any repost attribution.

## 2026-12-22 update (one context line for replies and reposts)

- sources: `TimelineRowView.swift`, `design/elyx/IMPLEMENTATION-REPLIES.md`
- updated: [[timeline-streaming]]
- note: The reply label goes back above the name line and shares one context slot with 「〜がリポスト」: text at the name's left edge, glyph hanging into the avatar column, avatar aligned with the name line. Windows was asked to follow.

## 2026-12-22 update (reply label under the name line)

- sources: `TimelineRowView.swift`, `design/elyx/IMPLEMENTATION-REPLIES.md`
- updated: [[timeline-streaming]]
- note: macOS and the Elyx design move a reply row's 「〜への返信」 line from above the author to under the name line, above the body. Windows was asked to follow.

## 2026-12-21 update (Windows desktop navigation, replies and media)

- sources: `design/elyx/IMPLEMENTATION-GAPS.md`, `design/elyx/IMPLEMENTATION-REPLIES.md`, `MainWindow.xaml`, `TimelineViewModel.cs`, `FeedView.xaml.cs`, `AuthorView.xaml.cs`, `ConversationView.xaml.cs`
- updated: [[windows]], [[app-shell]], [[author-tab]], [[compose-post]], [[timeline-streaming]], [[timeline-media-layout]], [[sensitive-media]], [[support-matrix]]
- note: Following keeps fetched order. Both desktops share reply labels, image strips and a paged profile gallery. Windows retains title-bar search for the compact rail.

## 2026-12-21 update (macOS timeline row height)

- sources: `FeedView.swift`, `FeedRowLayoutTests.swift`
- updated: [[macos]]
- note: Documented how the timeline keeps reactions visible when a post wraps onto another line.

## 2026-12-20 update (Windows desktop posting and recovery)

- sources: `MainWindow.Composer.cs`, `ComposerPane.xaml.cs`, `ComposerViewModel.cs`, `DraftStore.cs`, `PostService.cs`, `ComposerTests.cs`
- updated: [[compose-post]], [[app-shell]], [[oauth-flow]], [[windows]]
- note: Documented fixed senders and targets, device-local draft retention on logout, and explicit recovery after a lost response.

## 2026-12-20 update (Windows desktop reading and reactions)

- sources: `FeedReading.cs`, `ReadingList.cs`, `PostReactions.cs`, `PostActions.xaml.cs`, `NotificationGroup.cs`
- updated: [[timeline-streaming]], [[notifications]], [[app-shell]], [[windows]]
- note: Windows holds new rows until requested and restores the reader's position. Documented shared reactions, menu commands and notification navigation.

## 2026-12-21 update (media on conversation replies)

- updated: [[timeline-streaming]]
- sources: `apps/macos/Views/ConversationView.swift`, `apps/macos/Views/PostImageStrip.swift`
- note: macOS conversation replies and ancestors show their images, video poster or media warning; before, a reply's images were not shown.

## 2026-12-21 update (image-only posts and the メディア tab)

- updated: [[timeline-media-layout]], [[author-tab]]
- sources: `core/Sources/YoruMimizukuKit/AuthorMedia.swift`, `apps/macos/Views/TimelineRowView.swift`, `apps/macos/Views/AuthorMediaGrid.swift`, `apps/macos/Views/AuthorView.swift`
- note: On macOS a post of images alone lays them in one row under the name, and the author page gains 投稿 / メディア tabs with a three-column media grid. Windows is not changed.

## 2026-12-21 update (フォロー中 in fetched order)

- updated: [[timeline-streaming]]
- sources: `core/Sources/YoruMimizukuKit/ReplyContext.swift`, `core/Sources/YoruMimizukuKit/FeedThreading.swift`, `apps/macos/Views/FeedView.swift`, `apps/macos/Views/TimelineRowView.swift`
- note: macOS shows フォロー中 in the fetched order with a reply line naming the direct parent's author (own post, @handle or just 返信). Windows is pending.

## 2026-12-21 update (profile copy menu)

- updated: [[author-tab]]
- sources: `apps/macos/Views/AuthorView.swift`
- note: The macOS profile copy menu no longer offers the follower count, and its items are one line so the title sits centered.

## 2026-12-21 update (own page from the sidebar foot)

- updated: [[app-shell]]
- sources: `apps/macos/Views/SidebarView.swift`, `apps/macos/Views/MainWindowView.swift`
- note: On macOS the avatar at the sidebar foot opens the account's own page in the detail pane. Windows is not changed.

## 2026-12-21 update (desktop design, decided gaps)

- updated: [[app-shell]], [[timeline-streaming]], [[macos]]
- sources: `apps/macos/YoruMimizukuApp.swift`, `apps/macos/Views/SidebarView.swift`, `apps/macos/Views/TimelineRowView.swift`, `apps/macos/Views/ConversationView.swift`, `core/Sources/YoruMimizukuKit/PostDisplay.swift`
- note: macOS follows the design decisions in `design/elyx/IMPLEMENTATION-GAPS.md`: no title row (traffic lights over the sidebar, heads at the top edge), display name and switch mark at the sidebar foot, house icon, spread post actions with a … menu and fetched-0 counts, the selected post's 3pt line, reply-tree lines in conversations, and 検索's states. Windows is not changed.

## 2026-12-21 update (desktop design, title bar and timeline head)

- updated: [[app-shell]], [[filters]]
- sources: `apps/macos/Views/MainWindowView.swift`, `apps/macos/Views/SidebarView.swift`, `apps/macos/Views/FeedView.swift`, `apps/macos/Views/DetailChrome.swift`
- note: macOS drops the toolbar's search field and compose button. The title bar shows only the account; the timeline gets the design's 68pt head with the 新着 pill and the pen; search moves to a sidebar row (⌘F); the sidebar's 新規投稿 button is gone. Windows is not changed.

## 2026-12-20 update (Windows desktop appearance)

- updated: [[app-shell]], [[design-system]], [[windows]]
- sources: `apps/windows/Core/DesignTokens.cs`, `apps/windows/Core/SidebarScenery.cs`, `apps/windows/App/MainWindow.xaml.cs`, `apps/windows/App/Services/ThemeService.cs`
- note: Windows adopts the desktop colors, appearance and scenery settings, fixed and scrolling sidebar areas, pane proportions and timeline metrics.

## 2026-12-20 update (desktop design, author page)
- updated: behaviors/author-tab.md, behaviors/app-shell.md
- note: macOS author page takes the design's head (プロフィール, … menu, close), copy menu, bio and counts; getProfile now decodes ProfileViewDetailed

## 2026-12-20 update (desktop design, detail pane and composer)

- updated: [[app-shell]]
- sources: `apps/macos/Views/DetailPaneView.swift`, `apps/macos/Views/ConversationView.swift`, `apps/macos/Views/ComposerView.swift`
- note: macOS takes the design's pane head (tab name, the other tab as text, close on the right), the side color for the pane, one post layout for the anchor and replies with a 「返信 N」 heading, and the design's compose look in the composer sheet. Behavior is unchanged; actions on replies (B) and the in-pane composer (C) are not done. Windows is not changed.

## 2026-12-20 update (desktop design, appearance and sidebar)

- updated: [[design-system]], [[app-shell]]
- sources: `core/Sources/YoruMimizukuKit/DesignTokens.swift`, `core/Sources/YoruMimizukuKit/SidebarScenery.swift`, `core/Sources/YoruMimizukuKit/AppearanceMode.swift`, `apps/macos/Views/SidebarView.swift`
- note: macOS takes the Elyx desktop design's palette, a system/light/dark setting, the sidebar scenery rule (204pt), the fixed/scrolling sidebar split and the design's pane widths and post metrics. Windows is not changed yet.

## 2026-12-20 update (app icon)

- sources: docs/adr/0003-app-icon.md, design/app-icon/generate-appicon.py
- updated: [[macos]], [[ipados]], [[windows]]
- note: All three apps and the iPad login screen use the centered moon and owl artwork.

## 2026-12-11 update (build output hidden from Spotlight)

- sources: mise.toml
- updated: [[macos]]
- note: at the user's request the debug and release builds no longer show up in Alfred next to the installed app. The directories that hold a built app (`development`, `archive`, `export`, `dmg-staging` under `build/`) now end in `.noindex`, which Spotlight skips.

## 2026-12-11 ingest (timeline thumbnails on the right)

- sources: apps/macos/Views/TimelineRowView.swift
- updated: [[timeline-media-layout]]
- note: at the user's request a macOS timeline row puts its thumbnails to the right of the text, two to a row, instead of under it, so a row with an image is as short as its text allows. The body text and the reaction bar keep the rest of the width.

## 2026-12-10 ingest (macOS video playback)

- sources: apps/macos/Views/InlineVideoView.swift, apps/macos/Views/TimelineRowView.swift, apps/macos/Views/ConversationView.swift, apps/macos/Views/MainWindowView.swift, apps/macos/Views/VideoPosterView.swift
- updated: [[timeline-streaming]], [[timeline-media-layout]], [[ipados]], [[manual-verification]]
- note: at the user's request macOS plays a post's video in the app. The detail pane plays the video where its poster was, and a timeline thumbnail click opens the post there and starts it at once, instead of showing the poster and then opening the browser. The user asked for playback in the detail pane rather than over the window. The player picks the rendition that fits the poster's pixel width (`HLSVariant`), since AVPlayer started short videos at 360p. Windows still opens the browser, filed as bug #43, so the "Video embed playback" row now marks Windows none.

## 2026-12-09 ingest (open notification rows)

- sources: core/Sources/YoruMimizukuKit/NotificationGroup.swift, core/Sources/YoruMimizukuKit/NotificationDisplay.swift, apps/macos/Views/NotificationsView.swift, apps/macos/Views/MainWindowView.swift
- updated: [[notifications]]
- note: at the user's request a macOS notification row opens on a click anywhere and on j/k. Replies, mentions and quotes now open the incoming post through the new `recordURI`, decided by `NotificationGroup.openTarget`. Windows opens no notification post (bug: #42); iPadOS still opens only a like's or repost's snippet.

## 2026-12-08 ingest (notifications j/k and filled heart)

- sources: apps/macos/Views/NotificationsView.swift, apps/macos/Views/MainWindowView.swift
- updated: [[notifications]], [[design-system]]
- note: at the user's request the macOS notifications tab moves its focus with j/k and shows each like with `heart-filled`. A move highlights the row, scrolls it into view, and opens the liked or reposted post or the follower's profile in the detail pane. Windows has no j/k there (bug: #41).

## 2026-12-08 ingest (macOS UI text review)

- sources: apps/macos/Views/DetailPaneView.swift, apps/macos/Views/TimelineRowView.swift, apps/macos/Views/ConversationView.swift, apps/macos/Views/AuthorView.swift, apps/macos/Views/NotificationsView.swift, apps/macos/Views/SettingsView.swift, apps/macos/Views/UpdateSettingsView.swift, core/Sources/YoruMimizukuKit/HandleCaption.swift, core/Sources/YoruMimizukuKit/LoadFailure.swift, core/Sources/YoruMimizukuKit/WorkspaceModel.swift
- updated: [[app-shell]]
- note: at the user's request the macOS UI text was reviewed for repeats. The detail bar no longer names the author shown just below; an author without a display name shows the handle once (`handleCaption`); a threaded reply drops "@x への返信" when its parent is right above; settings pages drop the heading that repeats the selected category; the search title is 「検索」; load-failure messages no longer tell the viewer to retry above the 再試行 button; the detail switch reads 会話 / レコード; and several tooltips and labels were aligned. The toolbar `@handle` subtitle returns only while the sidebar is hidden, and "@x への返信" is dropped only when the row right above is the parent (a later reply to the same parent keeps it). Windows keeps the older wording (LoadFailure.cs, the 「検索: 」 title, the detail bar title); not changed in this pass.

## 2026-12-08 ingest (filled heart for liked posts)

- sources: design/icons/heart-filled.svg, tools/icons/lint.py, apps/macos/Views/AppIcon.swift, apps/macos/Views/TimelineRowView.swift, apps/macos/Views/ConversationView.swift, apps/macos/Views/PostRowView.swift, docs/adr/0025-macos-svg-icons.md
- updated: [[design-system]]
- note: at the user's request a liked post shows a filled heart (`heart-filled`, Lucide's heart with its outline filled) in the like color on macOS, in the timeline row, the conversation pane and PostRowView. Reposts keep the colored outline. The icon lint now allows `fill="currentColor"` on a path.

## 2026-12-08 ingest (macOS drops repeated timeline names)

- sources: apps/macos/Views/FeedView.swift, apps/macos/Views/NotificationsView.swift, apps/macos/Views/MainWindowView.swift, apps/macos/Views/AuthorView.swift
- updated: [[app-shell]], [[macos]]
- note: at the user's request the macOS window names a timeline once in the sidebar and once in the toolbar title. The timeline column's name header is gone (a header row stays only for a pinned feed's ⓘ and a search's フィルターとして保存), and the toolbar drops the `@handle` subtitle the sidebar's foot already shows. Windows timelines never had a name header.

## 2026-12-08 ingest (labeled media in quote cards and notification thumbnails)

- sources: core/Sources/BlueskyCore/Models/Timeline.swift, core/Sources/YoruMimizukuKit/PostDisplay.swift, core/Sources/YoruMimizukuKit/NotificationGroup.swift, apps/macos/Views/QuoteCardView.swift, apps/ipados/Views/QuoteCardView.swift, apps/windows/Core/PostDisplay.cs, apps/windows/Core/NotificationSubjects.cs, apps/windows/App/Views/FeedView.xaml.cs
- updated: [[sensitive-media]], [[timeline-streaming]]
- note: quote cards and like/repost notification thumbnails ignored labels, which gallery support would have extended to five-plus-image posts. Both cores now read a quoted post's labels; a labeled quote card names its media in text instead of drawing it, and a labeled notification subject shows no thumbnail (「閲覧注意の画像」 when it has no text but has images). Same on macOS, iPadOS and Windows; the Windows notification row never drew the thumbnail. iPadOS quote cards now open the quoted post (the tap was never wired). One malformed label no longer empties a post's or quote's labels.

## 2026-12-08 ingest (gallery embeds, 本文をコピー, what a relaunch restores)

- sources: core/Sources/BlueskyCore/Models/Timeline.swift, apps/windows/Core/Timeline.cs, apps/macos/Views/TimelineRowView.swift, core/Sources/YoruMimizukuKit/PostDisplay.swift, apps/macos/Views/WorkspaceCommands.swift, apps/macos/Views/ConversationView.swift, apps/windows/App/Views/FeedView.xaml, apps/windows/App/Views/ConversationView.xaml, apps/windows/App/Views/PostBody.cs, apps/ipados/Views/PostRowView.swift, core/Sources/YoruMimizukuKit/WorkspaceModel.swift, apps/ipados/Views/RootView.swift, apps/windows/App/Services/AppSettings.cs, https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/feed/defs.json
- updated: [[timeline-streaming]], [[timeline-media-layout]], [[app-shell]], [[compose-post]], [[macos]], [[windows]], [[ipados]]
- note: both cores read `app.bsky.embed.gallery` items typed `#viewImage` as images; the macOS timeline row shows +N on its fourth thumbnail. macOS adds 本文をコピー (links as full URLs) to the row menu, the 投稿 menu and the conversation pane. New row "Copy post text": Windows `limited` (copies from a selection; bug: links copy as shortened text, conversation parent and reply rows cannot be copied), iPadOS `none` (bug: no way to copy the text); issues not filed yet. app-shell no longer claims tab composition persists per window: macOS and Windows restore no tabs, iPadOS restores conversation tabs per account. macos.md's persistence list now matches the code. compose-post no longer says atproto has no edit; the lexicon has `postView.editedAt`.

## 2026-12-08 ingest (full post body in macOS timeline rows)

- sources: apps/macos/Views/TimelineRowView.swift, docs/adr/0023-macos-prototype-rows.md
- updated: [[app-shell]]
- note: the macOS timeline row no longer clamps the body to four lines, at the user's request, so the full post shows in the list as it already did on Windows. ADR 0023's Row decision carries a dated supersede note.

## 2026-11-21 ingest (likes shared between the timeline and the conversation)

- sources: core/Sources/YoruMimizukuKit/PostInteractionController.swift, core/Sources/YoruMimizukuKit/TimelineViewModel.swift, core/Sources/YoruMimizukuKit/ThreadViewModel.swift, apps/macos/Views/RootView.swift, apps/ipados/Views/RootView.swift
- updated: [[timeline-streaming]]
- note: a like or repost made in the timeline now shows in the detail pane's conversation and the other way round, through one `SharedPostInteractions` per window.

## 2026-11-21 ingest (Windows timeline post keys)

- sources: apps/windows/Core/PostDisplay.cs, apps/windows/App/ViewModels/PostItem.cs, apps/windows/App/ViewModels/WorkspaceViewModel.cs, apps/windows/App/Views/FeedView.xaml.cs, apps/windows/App/Views/ConversationView.xaml.cs
- updated: [[timeline-streaming]], [[app-shell]], [[sensitive-media]], [[windows]]
- note: closes issue #39. Windows takes f (like), r (repost, undo asks first), ⇧R (quote), l (open up to five links) and s (labeled media in the conversation), and the conversation view now shows the anchor's images and video poster behind a 閲覧注意 bar. `PostItem` ignores a repeat like or repost while one is out and undoes a failed removal; the Windows refresh never replaces shown rows, so it needs no ledger like the Swift `PendingInteractions`. Both keyboard rows are now `full` for Windows. The conversation's images do not open the lightbox on Windows.

## 2026-11-21 ingest (macOS timeline post keys)

- sources: apps/macos/Views/FeedView.swift, apps/macos/Views/WorkspaceCommands.swift, core/Sources/YoruMimizukuKit/PostDisplay.swift, core/Sources/YoruMimizukuKit/DetailPaneModel.swift, core/Sources/YoruMimizukuKit/PostInteractionController.swift
- updated: [[timeline-streaming]], [[app-shell]]
- note: f likes again (l moves to opening the post's links, at most five), r reposts (undo asks first), ⇧R quotes, s uncovers labeled media in the detail pane. Likes and reposts in flight survive refreshes and ignore repeat toggles. Windows lacks r/⇧R/s and likes with l, where macOS opens links: bug note (#39).

## 2026-11-21 ingest (Windows record and mute)

- sources: apps/windows/Core/DetailPaneModel.cs, apps/windows/Core/MutedAuthors.cs, apps/windows/Core/PostService.cs, apps/windows/App/Views/RecordView.cs, apps/windows/App/Views/FeedView.xaml, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[windows]]
- note: closes issue #38. Windows adds レコードを表示 (Ctrl+Alt+I and the post menu) with the detail pane's スレッド / レコード switch, and この人をミュート, which mutes the author for the window's account and drops their posts from every timeline in the window. The `bug:` part of the "Menu bar commands" note is gone; the row stays `differs` for Windows because there is no menu bar.

## 2026-11-21 ingest (Windows filter drop)

- sources: apps/windows/Core/SavedFilter.cs, apps/windows/App/ViewModels/WorkspaceViewModel.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[filters]], [[windows]]
- note: closes issue #37. Windows adds a dropped avatar's author to a saved filter as a `from:` condition, except on an AND filter that already names a person, with the macOS toasts. The rule is a port of `WorkspaceModel.addAuthor(handle:toFilter:)` with its Swift tests. The `bug:` part of the "Add a person to a curated list (menu / drag)" note is gone; the row stays `differs` for Windows for its menu differences only.

## 2026-11-21 ingest (Windows commands)

- sources: apps/windows/App/MainWindow.xaml.cs, apps/windows/App/Views/FeedView.xaml, apps/windows/App/Views/FeedView.xaml.cs, apps/windows/App/Views/ConversationView.xaml.cs
- updated: [[app-shell]], [[timeline-streaming]], [[windows]]
- note: closes issue #26. Windows selects the first nine sidebar rows with Ctrl+1…Ctrl+9, reloads with Ctrl+R, and acts on the selected post with Ctrl+Enter, Ctrl+Shift+R, Ctrl+Shift+C and L; the post's right-click menu carries the same commands. "Menu bar commands" is `differs` for Windows: there is no menu bar, so nothing shows a disabled state and the keys do nothing until a post is selected. Like moved from f to l, as on macOS.

## 2026-11-21 ingest (Windows list membership)

- sources: apps/windows/Core/ListMembershipModel.cs, apps/windows/Core/ListMembershipService.cs, apps/windows/App/Views/ListMembershipMenu.cs, apps/windows/App/Views/FeedView.xaml.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[windows]]
- note: closes issue #28. Windows adds people to the window account's curated lists from a timeline post's "リストに追加" menu and by dropping an avatar on an own pinned curated list. "Add a person to a curated list (menu / drag)" is `differs` for Windows: the menu reads membership when it opens instead of prefetching on pointer rest, because a WinUI menu can change while open, and the selectable post body keeps its text menu. Dropping an avatar on a filter is left out as a filter edit outside this row.

## 2026-11-21 ingest (Windows toolbar search)

- sources: apps/windows/Core/SavedFilter.cs, apps/windows/App/ViewModels/WorkspaceViewModel.cs, apps/windows/App/MainWindow.xaml, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[windows]]
- note: closes issue #27. Windows searches from the sidebar's AutoSuggestBox (Ctrl+F), shows the results in the timeline column without saving, keeps them with "フィルターとして保存" and discards them when any sidebar row is chosen. "Toolbar search (transient results)" is `differs` for Windows: the field is in the sidebar and the save button in the timeline's command bar, because Windows has no unified toolbar and its timelines have no header.

## 2026-11-21 ingest (Windows pinned feeds and lists)

- sources: apps/windows/Core/SavedFeedsService.cs, apps/windows/Core/SavedFeedsModel.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[windows]]
- note: closes issue #25. The Windows sidebar lists the account's pinned feeds and lists and opens a pin's timeline; "Pinned feeds and lists in the sidebar" is `full` for Windows. The info popover becomes the row tooltip and the window title stays fixed, because Windows timelines have no header and never retitle the window.

## 2026-11-21 ingest (Windows refresh locked across processes)

- sources: apps/windows/Core/Accounts/AccountState.cs, apps/windows/Core/Accounts/DpapiFileStorage.cs
- updated: platforms/windows.md
- note: closes issue #20 for copies at other exe paths. A refresh locks the account through the storage (a `.lock` file for DPAPI) and adopts tokens another process already rotated instead of replaying a spent refresh token.

## 2026-11-21 ingest (Windows conversation view links and timestamps)

- sources: apps/windows/App/Views/PostBody.cs, apps/windows/App/Views/ConversationView.xaml.cs, apps/windows/App/Views/FeedView.xaml.cs
- updated: behaviors/timeline-streaming.md
- note: The Windows conversation view renders bodies with links, hashtags and in-app @mentions through the feed's `PostBody.Fill`, and shows each post's time; body @mentions are now full on Windows (#36). The timestamp row is `differs`: a click anywhere on a Windows row opens the conversation, the timestamp included (#34).

## 2026-11-21 ingest (Windows detail pane shows one page)

- sources: docs/adr/0022-macos-prototype-detail-pane.md, apps/windows/Core/DetailPaneModel.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[author-tab]], [[windows]]
- note: the Windows detail pane drops the back / forward history (and Alt+← / Alt+→, the browser keys and the mouse side buttons) to match macOS under ADR 0022. A parent or reply in a conversation re-anchors the pane as on macOS. The "Three-pane window" row is `full` for Windows; iPadOS stays `differs` for its tabs.

## 2026-11-21 ingest (Windows three-pane window)

- sources: docs/adr/0026-macos-three-pane.md, docs/adr/0027-windows-csharp-core.md, apps/windows/Core/DetailPaneModel.cs, apps/windows/App/MainWindow.xaml, apps/windows/App/MainWindow.xaml.cs
- updated: [[app-shell]], [[author-tab]], [[windows]]
- note: Phase 7's first unit. Windows now has the sidebar, the selected timeline and a detail pane; conversations and author pages open in the pane and the sidebar's conversation and author tabs are gone. New matrix row "Three-pane window": Windows `differs` because it keeps ADR 0026's back / forward (Alt+← / Alt+→, mouse buttons), which macOS dropped with ADR 0022.

## 2026-11-21 ingest (Windows single instance)

- sources: apps/windows/App/Program.cs, apps/windows/App/App.xaml.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[windows]]
- note: fixes issue #20. A second launch of the Windows app redirects to the running instance through `AppInstance`, which brings its window to the front, so only one process uses the account store. The key is scoped to the exe's path, so a copy at another path still runs on its own.

## 2026-11-21 ingest (Windows session re-auth, #31)

- sources: docs/adr/0018-session-reauth.md, apps/windows/Interop/CoreClient.cs, apps/windows/App/MainWindow.xaml.cs
- updated: [[oauth-flow]], [[accounts]], [[windows]]
- note: Windows now keeps an expired account and prompts re-auth, as macOS does. Any account call that hits invalid_grant reaches the window, not only the avatar load. Token refresh & session recovery is back to `full` for Windows, and the #31 bug note is gone.

## 2026-11-21 ingest (Windows parity follow-ups on the C# core)

- sources: apps/windows/Core/VideoUploadService.cs, apps/windows/Core/PostService.cs, apps/windows/Core/TimelineLayout.cs, apps/windows/App/Services/ToastCenter.cs, apps/windows/App/Views/FeedView.xaml.cs, apps/windows/App/Views/ComposerDialog.xaml.cs
- updated: [[compose-post]], [[timeline-streaming]], [[timeline-media-layout]], [[windows]]
- note: re-implemented the set-aside bridge commit 98897fe on the C# core. Windows gains video posts (combined status text: differs), draft discard confirmation (Esc asks instead of being blocked: differs), the copy-link toast, feed @mention links (conversation bodies still plain text: limited), the 5:4 tall-image crop and the 680-wide media reflow. Drops the bug notes for #29, #30, #32, #33 and #35; #36 stays for the conversation view.

## 2026-11-21 audit (Windows platform differences)

- updated: [[app-shell]], [[compose-post]], [[oauth-flow]], [[timeline-media-layout]], [[timeline-streaming]]
- note: Checked every non-`full` Windows cell against "Platform differences". The twelve differences with no reason are now `bug:` notes linking GitHub issues #25-#36. Browser authorization and Jetstream gained the ADR citations behind their deliberate differences.

## 2026-11-21 restructure (design documents)

- note: Moved the design specs to `docs/adr/` as ADRs 0002-0027 and deleted the landed plans. Re-pointed every page's `sources` to the ADRs; inline plan citations now name the plan in git history. Lint rejects a source under `docs/plans/`.

## 2026-11-21 ingest (Windows C# core, Phases 0-6)

- sources: docs/adr/0027-windows-csharp-core.md, apps/windows/README.md, scripts/windows
- updated: [[windows]], [[architecture]], [[overview]], [[macos]], [[ipados]], [[accounts]], [[oauth-flow]], [[filters]], [[author-tab]], [[timeline-streaming]], [[compose-post]], [[sensitive-media]], [[timeline-media-layout]], [[app-shell]]
- note: Windows runs its own C# core; removed the claims that it uses the Swift bridge, PlatformWindows or the Swift toolchain. Recorded the remaining differences: the one-time sign-in again after the switch, and session expiry signing the account out on Windows (Token refresh row now differs).

## 2026-11-21 ingest (macOS window accounts, #19)

- sources: apps/macos/Timeline/LiveServiceContext.swift
- updated: [[accounts]]
- note: the home timeline, author pages, the account avatar and the wake refresh now read and write as the window's account, like the rest.

## 2026-11-21 ingest (Swift core fixes from the Windows port, #9 to #16)

- sources: core/Sources/BlueskyCore/OAuth/OAuthCallback.swift, core/Sources/BlueskyCore/Account/AccountManager.swift
- updated: [[oauth-flow]], [[timeline-streaming]]
- note: OAuth login checks iss, sub and the atproto scope; renewed tokens are saved as they are issued and a used refresh token or a replaced session is never saved; self-threads group by author DID; also link parens, + in queries, OR filter cursors, blank notification names, Windows notification subjects.

## 2026-11-21 ingest (instant detail pane on j/k)

- sources: core/Sources/YoruMimizukuKit/ThreadViewModel.swift, apps/macos/Views/FeedView.swift
- updated: [[app-shell]]
- note: j/k and clicks show the row's post in the detail pane at once; the thread loads after it, and the next posts' images are prefetched.

## 2026-11-21 ingest (Windows C# core handoff)

- sources: docs/adr/0027-windows-csharp-core.md
- updated: [[windows]]
- note: approved replacing the Swift core and C ABI bridge on Windows with a C# core; handoff for the agent on the Windows machine.

## 2026-11-20 ingest (release tooling)

- sources: docs/adr/0009-sparkle-auto-update.md, mise.toml, .claude/skills/releasing/SKILL.md
- updated: [[auto-updates]]
- note: generate_appcast now comes from the Sparkle package the archive clones into build/SourcePackages (the Homebrew cask is disabled); stable releases also refresh appcast-dev.xml when newer.

## 2026-11-20 ingest (macOS SVG icons)

- sources: docs/adr/0025-macos-svg-icons.md, design/icons/README.md, apps/macos/Views/AppIcon.swift
- updated: [[design-system]]
- note: macOS replaces every SF Symbol with 53 SVG icons in design/icons (51 Lucide originals and 1 modified Lucide icon under ISC with the license kept, 1 drawn here; `mise run icons:lint`); catalog snapshots are re-recorded in light and dark.

## 2026-11-20 ingest (macOS prototype detail pane)

- sources: docs/adr/0022-macos-prototype-detail-pane.md, apps/macos/Views/DetailPaneView.swift, apps/macos/Views/ConversationView.swift
- updated: [[app-shell]]
- note: The macOS detail pane shows one page at a time (no back/forward), with the prototype's thread (anchor at full size, folding reply tree), a レコード tab with the stored record, and a reply field.

## 2026-11-20 ingest (macOS prototype timeline rows)

- sources: docs/adr/0023-macos-prototype-rows.md, apps/macos/Views/TimelineRowView.swift
- updated: [[app-shell]], [[timeline-media-layout]]
- note: macOS timeline lists use the prototype's compact row with thumbnails, tags and reaction counts; selecting a row shows it in the detail pane; authors can be muted.

## 2026-11-20 ingest (macOS prototype toolbar, sidebar and menus)

- sources: docs/adr/0020-macos-prototype-chrome.md, apps/macos/Views/SidebarView.swift, apps/macos/Views/WorkspaceCommands.swift
- updated: [[app-shell]], [[macos]]
- note: The macOS window takes the prototype's unified toolbar, sidebar groups and rows (home renamed フォロー中), a header with a "新着 n 件" bar on every timeline, and the prototype's menu shortcuts (reply ⌘↩, reload ⌘R, search ⌘F, like L).

## 2026-11-20 ingest (macOS prototype colors and dark mode)

- sources: docs/adr/0021-macos-prototype-colors.md, core/Sources/YoruMimizukuKit/DesignTokens.swift, apps/macos/Theme.swift
- updated: [[design-system]]
- note: The macOS window takes the desktop prototype's light/dark color tokens and follows the system appearance; randoma11y now overrides only the background/text pair, and the default font is the system font.

## 2026-11-20 ingest (macOS commands, search and lists)

- sources: docs/adr/0019-macos-commands-and-lists.md, apps/macos/Views/WorkspaceCommands.swift, core/Sources/YoruMimizukuKit/ListMembershipModel.swift
- updated: [[app-shell]], [[filters]]
- note: macOS gains ⌘1…⌘9 and a 投稿 menu, a toolbar search with transient results, and adding people to curated lists from the post menu or by dragging an avatar onto a pinned list or a filter.

## 2026-11-20 ingest (macOS pinned feeds and lists)

- sources: docs/adr/0024-macos-saved-feeds-sidebar.md, core/Sources/YoruMimizukuKit/SavedFeedsModel.swift, apps/macos/Timeline/LiveSavedFeedsLoaders.swift
- updated: [[app-shell]], [[macos]]
- note: The macOS sidebar lists the account's pinned feeds and lists (read-only) between 通知 and フィルター; only the selected one polls, and an ⓘ popover shows the feed's description, creator and AT-URI.

## 2026-11-20 ingest (macOS three-pane window)

- sources: docs/adr/0026-macos-three-pane.md, core/Sources/YoruMimizukuKit/DetailPaneModel.swift, apps/macos/Views/DetailPaneView.swift
- updated: [[app-shell]], [[author-tab]], [[notifications]], [[manual-verification]]
- note: macOS opens conversations and author pages in a detail pane with back/forward history; the sidebar no longer lists or persists conversation and author tabs on macOS. iPadOS keeps tabs.

## 2026-11-20 ingest (macOS timeline gap and readability)

- sources: apps/macos/Views/PostRowView.swift, apps/macos/Views/FeedView.swift, apps/macos/Typography.swift, apps/macos/Theme.swift, core/Sources/YoruMimizukuKit/DesignMetrics.swift
- updated: [[timeline-media-layout]], [[design-system]], [[macos]]
- note: macOS rows now pick stacked vs media-rail layout from the offered width (`MediaReflowLayout`), removing the blank gap under rail posts. Default text size is 14pt, body line spacing is a ratio of the font size, and tertiaryText meets 4.5:1 on the default palette.

## 2026-11-18 ingest (macOS Dock badge)

- Updated [[notifications]] and [[macos]] with account-scoped server counts, visible-page read boundaries, and the independent Dock preference from `0001-notification-read-state.md`.

## 2026-10-08 ingest (signed macOS development builds)

- sources: `mise.toml`
- updated: [[macos]] (use `mise run build:macos` for certificate-signed interactive development)
- note: The task requires Apple Development signing and verifies the resulting app signature.

## 2026-10-08 ingest (macOS title-bar safe area)

- sources: `apps/macos/Views/SidebarView.swift`; `apps/macos/Views/FeedView.swift`; `apps/macos/Views/NotificationsView.swift`
- updated: [[app-shell]] (sidebar controls follow the system's top safe area; feed and notification content use the upper detail area without empty headers)
- note: Removes the fixed traffic-light inset while preserving the native sidebar toggle and existing row styling.

## 2026-07-26 ingest (macOS composer IME synchronization)

- sources: `apps/macos/Views/ComposerTextView.swift`; `apps/macosTests/ComposerTextViewTests.swift`
- updated: [[compose-post]] (the macOS editor now defers binding-to-view text replacement while AppKit reports marked text)
- note: Prevents SwiftUI updates from invalidating the `NSTextView` marked/selection ranges during IME conversion while preserving normal external text synchronization. No support-matrix change because this corrects the existing macOS composer behavior rather than adding a platform capability.

## 2026-07-25 ingest (P2 inventory and consolidated manual-verification checklist, S8)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S8 section, "実機・シミュレータ検証項目"); `apps/ipados/Views/ComposerView.swift`, `RootView.swift`, `ConversationView.swift`, `NotificationsListView.swift`, `PostRowView.swift`; `apps/macos/Views/ComposerView.swift`, `Update/UpdateBadgeState.swift`, `Views/PostRowView.swift`
- created: [[manual-verification]] (`docs/wiki/manual-verification.md`, `type: reference`) — consolidates every still-pending device/simulator-only verification item from the whole apple-hig-remediation plan (P0-1, P0-2, P0-3's full matrix, P0-4, S2, S4, S5, and the cross-cutting P2 items: Reduce Motion, max Dynamic Type AX5, VoiceOver toast announcements, iPad floating/hardware keyboard + Composer interference), each marked as an unchecked pending item. No prior per-page "manual verification" section existed anywhere in the wiki (checked); the plan's own commit-log notes recorded pending-verification callouts inline per subproject (see the S7/S4/P0-3 entries below), but nothing consolidated them, which is exactly what S8 is for.
- updated: [[app-shell]] (P0-1, P0-2, S4 paragraphs each gained a one-line pointer to [[manual-verification]]); [[macos]] (Accessibility and "New windows and window titles" sections gained pointers); [[ipados]] (Multi-scene, Tap targets, and Inline video sections gained pointers); [[compose-post]] (Draft discard protection section gained a pointer); `index.md` regenerated via `mise run wiki:index` (no `features:` blocks changed, so `wiki:matrix` was not re-run)
- note: Four commits landed before this one, covering S8's own inventory-and-fix Steps 1-2 (all behavioral): (1)+(2) translated genuine untranslated English UI strings to Japanese, as two separate commits — first the plan's cited example (iPad `RootView.swift` "Author not found"/"Filter not found"/"Conversation not found" plus the Composer's English "Post"/"alt text"), then a broader sweep (beyond the plan's literal grep patterns) that additionally found the entire iPad sidebar still in English (Section headers "Filters"/"Conversations"/"Authors", row titles "Home"/"Notifications"), the conversation view's "Ancestors"/"Replies" section headers, and an "Unknown" fallback string in `UpdateBadgeState.versionDisplay`; matched macOS's own existing Japanese wording (`SidebarView.swift`'s `sectionLabel("会話")`/`("フィルター")`/`("ユーザー")`) where a macOS precedent existed. (3) converted genuine hardcoded colors to `ThemeStore` semantic colors on iPad: `RootView.swift`'s unread badge (`Color.blue` → `theme.accent`, matching macOS's `SidebarRow` badge exactly) and its sidebar row-selection tint (`Color.blue.opacity(0.12)` → `theme.accent.opacity(0.12)`, matching an existing iPad-internal precedent in `NotificationsListView.swift`), and `NotificationsListView.swift`'s `iconColor` (`.pink`/`.blue`/`.secondary` → `theme.star`/`theme.accent`/`theme.secondaryText`, an exact copy of macOS's `NotificationsView.swift iconColor`). Deliberately left unconverted: white-on-black text/icon overlays on video posters, sensitive-media curtains, the video-failure overlay, the image lightbox, and the debug FPS overlay (all fixed-contrast media chrome independent of theme, on both platforms), and white text on the sidebar's accent-filled selected row (contrast text against a fixed monochrome brand color, an existing intentional macOS pattern). The row-selection tint change is a real, small visual change not verified by screenshot — flagged in its commit body for human review. (4) added `accessibilityLabel` (e.g. "返信 3件") to the shared `actionLabel` helper in both platforms' `PostRowView.swift`, covering every reply/repost/like count in both the interactive `actionBar` and the static (conversation-ancestor) `actionBar`, since a bare `Label(text, systemImage:)` gives VoiceOver no more than the raw digit today; the bare icon-only copy-link/open-in-browser buttons in the same action bar were deliberately left alone as out of S8's stated "icon+number pair" scope. `xcodebuild test` passed after each of the four commits (macOS 30/30, iPad 8/8, zero snapshot diffs throughout, as expected since none of the four changes alter rendered pixels). This wiki commit is the fifth and final S8 commit.

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S7 Steps 1-2); `apps/macos/YoruMimizukuApp.swift`, `Views/RootView.swift`, `Views/SettingsView.swift`, `Views/NewPostCommand.swift`, `Views/SidebarView.swift`, `Views/MainWindowView.swift`
- updated: [[macos]] ("New windows and window titles" cross-window settings paragraph rewritten from "known limitation" to "resolved"; "Auto updates" section's "existing settings sheet" wording corrected to "settings screen ... now a native `Settings` scene"); [[app-shell]] (Multiple windows feature note's S4-documented known limitation rewritten as resolved; the ⌘, paragraph rewritten to describe the native `Settings` scene instead of `SettingsCommands`/`OpenSettingsAction`; the sidebar-footer gear-button sentence updated to `@Environment(\.openSettings)`; `apps/macos/Views/SettingsView.swift` added to `sources`); `support-matrix.md` regenerated via `mise run wiki:matrix`
- note: Two commits (full store-lift + Settings-scene migration described in the plan's S7 section). (1) Structural: lifted the 4 settings stores (`ThemeStore`/`DisplaySettingsStore`/`FontSettingsStore`/`NotificationSettingsStore`) from per-window `@StateObject`s in `RootView` to app-level `@StateObject`s in `YoruMimizukuApp`, injected via `.environmentObject` into the `WindowGroup` content; `RootView` now reads them via `@EnvironmentObject`. `xcodebuild test` passed in full (30/30, including `CatalogSnapshotTests` with zero diffs), confirming pure behavior preservation. (2) Behavioral: added a `Settings { SettingsView() }` scene injecting the same 4 stores plus `updateController` (needed by the settings screen's アップデート tab, not one of the "4 stores" the plan names but already app-level) and the app's font/typesetting modifiers; removed `SettingsCommands`/`OpenSettingsAction`/`FocusedValues.openSettings` (SwiftUI now wires ⌘, to the `Settings` scene automatically); replaced the sidebar gear button's `onOpenSettings` closure with `@Environment(\.openSettings)`; removed the dead `showSettings` sheet/state/`focusedSceneValue` plumbing from `MainWindowView`; stripped `SettingsView`'s custom title bar and "閉じる" button (the `Settings` scene supplies native window chrome, so keeping it would have doubled the title and left a "閉じる" button that likely no-ops since `@Environment(\.dismiss)` isn't reliably wired to close a `Settings` scene window). `xcodebuild test` passed in full again after this commit (30/30, zero snapshot diffs). Manual verification (⌘, opens the settings window; a theme change in one window/the settings window live-reflects in another already-open window) is pending human verification — not exercised by the agent, since it requires driving multiple interactive windows.

## 2026-07-25 ingest (macOS new window and window titles, S4)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S4 Tasks 1-2); `core/Sources/YoruMimizukuKit/WindowTitle.swift`, `WorkspaceModel.swift`; `apps/macos/YoruMimizukuApp.swift`, `Views/NewPostCommand.swift`, `Views/MainWindowView.swift`, `Views/RootView.swift`
- updated: [[app-shell]] (Multiple windows feature note rewritten for ⇧⌘N + window titles + the per-window-settings-not-live-syncing limitation; ⌘N/⇧⌘N prose in "Window layout" corrected — the old text claimed a timeline client has no use for extra windows, contradicting the design spec's per-window account viewing); [[macos]] (new "New windows and window titles" section); `support-matrix.md` regenerated via `mise run wiki:matrix`
- note: Two commits. (1) Kit/TDD: added `WindowTitle.compose(tabTitle:accountHandle:)` (built up incrementally: plain concat → empty-handle guard → `@`-dedup, each Red confirmed via compile error or assertion failure before Green) and `WorkspaceModel.selectionTitle` (6 tests, each branch driven in from a real Red against a minimal hardcoded impl — the last test, falling back to ホーム for a closed tab, passed without a new Red since the `?? "ホーム"` fallback was already forced by the filter/conversation/author tests). Full `swift test --package-path core` regression: 493/493. (2) View: `WindowGroup(id: "main")`, restored **新規ウィンドウ** on ⇧⌘N via `openWindow(id:)` alongside the unchanged ⌘N=新規投稿, rewrote the stale NewPostCommand.swift header comment to cite the spec, and wired `.navigationTitle(WindowTitle.compose(...))` on `MainWindowView`'s `NavigationSplitView`. `xcodebuild test -scheme YoruMimizuku` passed in full including `CatalogSnapshotTests` (zero snapshot diffs, as expected since window chrome isn't in the catalog). Manual verification (⇧⌘N opening a window, Mission Control/Window-menu/Dock title text, title tracking tab switches, real per-window account viewing) is pending human verification — not exercised by the agent.

## 2026-07-25 ingest (iPad tap targets, S2)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S2 Tasks 1-3); `core/Sources/YoruMimizukuKit/DesignMetrics.swift`; `apps/ipados/Views/PostRowView.swift`, `RootView.swift`, `NotificationsListView.swift`
- updated: [[ipados]] (new "Tap targets and tap accessibility (S2)" section); [[design-system]] (new `minimumTouchTarget` row in the DesignMetrics reference table; new "Density coverage gap" note under "Snapshot operations")
- note: Three commits. (1) TDD-added `DesignMetrics.minimumTouchTarget = 44` (Red: compile error on the undefined member; Green: full `swift test --package-path core` regression, 484/484). (2) Structural: converted 4 `onTapGesture` sites in `PostRowView.swift` (row-wide tap, avatar, sensitive-media curtain, `ThumbnailChrome`) to `Button`/accessibility semantics with no hit-area change — `CatalogSnapshotTests` (iPad) passed with zero diffs, confirming true no-op on rendering. (3) Behavioral: gave the sidebar close xmark, notification expand chevron, and PostRow avatar Button a 44pt minimum frame while keeping their glyph visual size in an inner frame; also widened the avatar *column* (`avatarColumnWidth = max(avatarSize, 44)`) and updated `leadingInset`/the reflow region-width calc to match, so alignment holds. Re-recorded 10 `PostRow`-family snapshot references after visually inspecting each diff (reference vs. failure vs. difference images, via `xcresulttool export attachments`): all showed only the expected ~2pt column-width/margin increase at `.comfortable` density, no overlap/clipping/broken layout. Sidebar xmark and notification chevron are outside `CatalogSnapshotTests` coverage (not `PostRowView`); `.compact`-density avatar (24pt glyph) is also outside coverage since the suite always renders `.comfortable` (newly documented in [[design-system]]) — all three verified by code reasoning only, plus a manual Accessibility Inspector Hit Target check left as pending human verification (S2 Task 3 Step 3).

## 2026-07-25 ingest (iPad video playback failure fallback)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S5 Task 2); `apps/ipados/Views/PostRowView.swift`
- updated: [[ipados]] (new "Playback-failure fallback" paragraph under "Inline video playback")
- note: `VideoPlayerScreen` now builds its `AVPlayerItem` eagerly in `init` (previously created inside `onAppear`) so `.onReceive(item.publisher(for: \.status))` can observe a `.failed` status from the first frame; on failure an overlay shows 「動画を再生できませんでした」 + 「ブラウザで開く」 (dismisses and calls the row's existing `onOpenPermalink`), close button unaffected. No automated test — AVPlayerItem failure is not deterministically reproducible in XCTest (network/CDN-dependent); added a manual checklist item instead (機内モードで HLS 再生 → エラー表示と「ブラウザで開く」の動作), pending human verification.

## 2026-07-25 ingest (iPad notifications empty state)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S5 Task 1); `apps/ipados/Views/NotificationsListView.swift`, `apps/ipadosTests/NotificationsEmptySnapshotTests.swift`
- updated: [[notifications]] (new "Empty state (iPadOS)" subsection under the iPadOS badge section)
- note: Confirmed the defect with a pixel-diff Red before implementing: recorded a reference PNG against the unmodified `.loaded([])` branch and visually inspected it — a blank themed-canvas gradient with no text, icon, or list rows. After adding the `ContentUnavailableView("通知はまだありません", systemImage: "bell.slash")` branch, the same test failed against that reference (0.994 pixel match, below the 1.0/0.98 threshold), which is the genuine Red. Re-recorded and visually confirmed the new reference shows the bell.slash icon and copy before committing it. Also noted for future re-recording: `xcodebuild test` on the iOS Simulator does not forward a bare `SNAPSHOT_TESTING_RECORD=all` shell env var to the test process (unlike the macOS suite) — it must be prefixed `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=all` for Xcode's test runner to pass it through.

## 2026-07-24 ingest (macOS pointer buttons)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S3); `apps/macos/Views/PostRowView.swift`, `apps/macos/Views/NotificationsView.swift`
- updated: [[macos]] (new one-line note under "Accessibility" describing the avatar `Button` conversion)
- note: Converted the post-row and notification avatar `.onTapGesture` handlers to `Button { ... } label: { ... }.buttonStyle(.plain)` with an added `.accessibilityLabel`, restoring a keyboard/VoiceOver/pointer-standard activation path (Space, VoiceOver double-tap) that a bare `.onTapGesture` never offered. Purely structural: the existing avatar rendering is unchanged inside the label, `.buttonStyle(.plain)` keeps the visual output identical, and no 44pt minimum-frame sizing was added since macOS is a pointer environment (that's an iPad-only concern handled by a separate subproject). `xcodebuild test` (including `CatalogSnapshotTests`) passed with zero snapshot diffs.

## 2026-07-24 ingest (open-in-browser context menu)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (S6)
- updated: [[app-shell]] (new "Post row action paths" section describing the unified リンクをコピー / ブラウザで開く / 削除 context-menu inventory on both platforms; `sources` extended with `apps/macos/Views/PostRowView.swift` and `apps/ipados/Views/PostRowView.swift`)
- note: iPad's `rowContextMenu` gained a `ブラウザで開く` entry reusing the existing `onOpenPermalink` closure (already wired to the action bar's visible Safari button); macOS's `rowContextMenu` gained the same label reusing the existing private `openInBrowser()` + `onSelect()`. No visible macOS action-bar Safari button was added (left open per the plan's unresolved item 5). No feature-matrix change (existing "Copy post permalink" row's platform status is unaffected).

## 2026-07-24 ingest (iPad multi-scene)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (P0-3); commits `69323ac` (project.yml: drop `UIRequiresFullScreen`, declare `UIApplicationSupportsMultipleScenes`, add `PortraitUpsideDown`), `8aa74f6` (`apps/ipados/Views/RootView.swift`: compact-width nav bar)
- updated: [[ipados]] (new "Multi-scene and Stage Manager" section; added a "Known limitation" bullet to "Known differences"; `sources` extended with the P0-3 plan); [[app-shell]] ("Multiple windows" feature row's `ios` note rewritten to describe real OS-level multi-scening and the shared-persistence caveat); `support-matrix.md` regenerated from the updated note
- note: Dropped `UIRequiresFullScreen` and declared `UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes: true` so the OS can run more than one scene (Split View / Slide Over / Stage Manager / App Exposé); added the missing `PortraitUpsideDown` orientation Apple requires of multitasking-capable apps. `MainShellView` now keeps the detail navigation bar visible at compact width (`horizontalSizeClass == .compact`) since it is otherwise the only way back to the sidebar once `NavigationSplitView` collapses to one column; `columnVisibility = .all` is left unconditioned since SwiftUI ignores it once already collapsed. Two scenes on the same account are not crash-prone but share `UserDefaults`-backed conversation-tab/filter persistence with last-writer-wins semantics — documented as a known limitation, not fixed here. No automated test was added (a size-class conditional would only produce a tautological test); coverage is a manual verification matrix in the plan, marked pending human/device verification.

## 2026-07-24 ingest (thread reply rows)

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (P0-1); `apps/macos/Views/ConversationView.swift`, `core/Sources/YoruMimizukuKit/ThreadViewModel.swift`
- updated: [[app-shell]] (new "Conversation tab (thread view)" section documenting that only the focused post is interactive and ancestor/reply rows are static-action-bar re-anchor buttons; `sources` frontmatter extended with `ConversationView.swift` and `ThreadViewModel.swift`)
- note: macOS's reply-tree rows (`replyRow`) previously passed `onLike`/`onRepost` through to a fully interactive `PostRowView`, but `ThreadViewModel.post(id:)` only ever resolves the focused post's id, so those taps were silent no-ops. Degraded `replyRow` to `interactiveActions: false` (matching the existing `parentBlock` ancestor rows) and wrapped the whole row in a re-anchor button, since `interactiveActions: false` also disables the timestamp-tap-to-open-conversation affordance the row relied on. iPadOS already had both ancestor and reply rows non-interactive, so this is a macOS-only fix.

## 2026-07-24 review fixup

- sources: review of commits `1c8e959`/`c776a69` (P0-4); `docs/wiki/behaviors/compose-post.md`, `docs/wiki/platforms/ipados.md`
- updated: [[compose-post]] (reworded "Draft discard protection" — swipe/Esc dismissal is silently blocked, not routed through the confirmation dialog; only the Cancel button shows the dialog); [[ipados]] (added the missing platform note for swipe-down-dismiss blocking, which the task brief named as a required file that the original commit missed)
- note: A task-review pass caught two documentation defects in the first pass of this ingest: compose-post.md implied "closing the sheet" triggers the confirmation dialog (it doesn't — interactive dismiss is just blocked with no dialog), and ipados.md — explicitly named in the P0-4 plan's file list — was never touched. Both fixed without any Swift code changes.

## 2026-07-24 ingest

- sources: the landed plan `2026-07-24-apple-hig-remediation` (removed; see git history) (P0-4); commits `d1c6985` (`hasUnsavedContent` detection, 8 tests), `1c8e959` (confirmation dialog + submit-time lock); `core/Sources/YoruMimizukuKit/ComposerViewModel.swift` (hasUnsavedContent logic); `apps/macos/Views/ComposerView.swift`, `apps/ipados/Views/ComposerView.swift` (confirmation dialog, dismissal guards, disabled submit during flight)
- updated: [[compose-post]] (features table: added "Draft discard confirmation" row macos/ios: full; new "Draft discard protection" section documenting unsaved-content definition, confirmation UX, submit-time locking, and the in-flight-cancel limitation)
- note: Composer now confirms before discarding unsaved drafts (text / images / video, excluding reply/quote targets). While a post is submitting, Cancel is disabled and interactive dismissal is blocked (Esc on macOS, swipe-down on iPad), forcing users to wait for completion or failure. Both behaviors apply uniformly to macOS and iPadOS; Windows planned for later (spec is in P0-4 but implementation depends on the per-platform View wiring). This is part of the P0 HIG remediation for "no-op operations" and "breakage without warning" (design.md §6, feature/hig-composer-draft-protection).

## 2026-07-13 ingest

- sources: `docs/adr/0018-session-reauth.md`, the landed plan `2026-07-13-session-reauth` (removed; see git history); `core/Sources/YoruMimizukuKit/SessionReauth.swift`, `apps/macos/Views/RootView.swift`, `apps/ipados/Views/RootView.swift`
- updated: [[oauth-flow]] (`SessionExpiry` recovery bullet and the wake-path paragraph rewritten for the new keep-and-re-auth handling and its two log lines), [[accounts]] (macOS and iPad switcher sections corrected — only user-initiated logout goes through `removeAndAdvance`; session expiry no longer does)
- note: Behavior change on `feature/session-reauth`: on OAuth session expiry the app no longer deletes the account (`AccountManager.removeAndAdvance`) — it keeps the DID/handle/DPoP key, sets in-memory re-auth state (`SessionReauth.onExpiry`, a pure/unit-tested helper), auto-presents a handle-pre-filled re-auth login sheet, and falls back to a persistent "セッションが期限切れです" / "再ログイン" banner over the still-visible timeline if the user cancels. Both the reactive and wake expiry paths now log under the `Session` os.Logger category (the wake line reworded from "...dropping the account" to "...prompting re-auth"; the reactive path is newly logged). Switching accounts or logging out clears the re-auth state; core (`SessionExpiry`, `RefreshGate`, `AccountManager`) is unchanged — this is app-state wiring only (Approach A, no `PersistedAccount` schema change). Applies uniformly to macOS and iPadOS (shared `SessionReauth` helper + per-app `RootView` wiring); no support-matrix change since it is uniform across those platforms and Windows is out of scope for this spec (Windows keeps its existing drop-and-advance expiry behavior, unchanged).

## 2026-07-12 ingest

- sources: commit `c0c1307` (URL scheme allowlist), `core/Sources/YoruMimizukuKit/WebURL.swift`, `RichText.swift`, `LinkCard.swift` — from a 1.0.0 pre-release security review, not a spec/plan
- updated: [[architecture]] (added an "Untrusted server content" section: RichText facet byte-offset bounds-checking as a trust boundary, and the new `http`/`https` allowlist that stops a hostile post's facet-link / external-embed URL from reaching the system opener via a non-web scheme)
- note: Behavior change with no originating spec/plan. No support-matrix change — the guard lives in shared `YoruMimizukuKit`, so it applies uniformly across Apple platforms and the Windows bridge (no platform divergence).

## 2026-07-03 ingest

- sources: `docs/adr/0016-design-catalog.md` (§背景と問題), the landed plan `2026-07-03-design-catalog` (removed; see git history); post-branch commits `9561ec8`, `4426a11`
- updated: [[design-system]] (parity finding 2 marked resolved — macOS `staticActionBar` now uses `actionBarItemSpacing`, only the intentional internal 3pt literal remains; documented the macOS snapshot render-scale pin — explicit 2x `NSBitmapImageRep` drawing, screen-configuration-independent, after the v1.0.0-dev.14 release gate caught all PostRow references failing on a 1x display)
- note: The 2026-07-03 timeline fixes shipped in v1.0.0-dev.14 (two-image grid overlap fix, +6pt `actionBarTopGap`) needed no behavior-page prose changes: the grid fix restores the documented behavior (equal non-overlapping tiles) and the new gap value is already the one recorded in the DesignMetrics reference table.

## 2026-07-03 ingest

- sources: `docs/adr/0017-feed-self-thread-grouping.md`, the landed plan `2026-07-03-feed-self-thread-grouping` (removed; see git history)
- updated: [[timeline-streaming]] (Thread grouping in the feed: restricted to single-author self-threads; matrix note + support-matrix bullet), `support-matrix.md`
- note: Ingested the feed self-thread-only grouping change (merged to main as `81f3034`). `FeedThreading.arrange` now climbs `replyParent` only while the parent shares the post's `authorHandle`, so a multi-author/branching conversation no longer collapses into one flat chronological block — each foreign-author reply stays an independent row with its "@X への返信" marker (the reported symptom: a whole DDJ-FLX4 reply tree rendered as one time-sorted column in the macOS feed). Root cause was diagnosed against live `getPostThread` data: the conversation tab (`ConversationView` + `ThreadNode.childTree`) already renders a correct depth-indented tree; only the feed's `FeedThreading` over-grouped by topmost ancestor regardless of author. Behavior applies to macOS and iPadOS (both call `FeedThreading.arrange` with real `PostDisplay` handles). Windows is the exception and its matrix note/prose now say so: the `yoru_feed_arrange` bridge (`BridgeOperations.swift`) passes an empty `authorHandle` (the `ArrangeItem` DTO carries no author), so the same-author check is always trivially true and Windows keeps full-chain grouping — carrying the author through the bridge is a tracked follow-up (no regression: Windows behavior is unchanged pre/post branch). This clears the feed-self-thread-grouping spec/plan pair from the lint "uncited source" warning.
- deferred (follow-up, not wiki): thread `authorHandle` through `yoru_feed_arrange` so Windows gets the fix; consider gitignoring `core/Package.resolved` (running `swift test` in `core/` strips Sparkle from it).

## 2026-07-03 ingest

- sources: `docs/adr/0016-design-catalog.md`, the landed plan `2026-07-03-design-catalog` (removed; see git history)
- created: [[design-system]]
- updated: [[overview]] (added link to [[design-system]]), `AGENTS.md` (Coding Conventions pointer)
- note: Ingested the design catalog work on `feature/design-catalog` (Tasks 1–10 complete). Documented the naming rule (component = view type name minus `View`; slots = existing computed-property names; spacing/radius = `DesignMetrics` identifiers) with a full reference table of all 8 `DesignMetrics` members and their values/call sites. Documented the DEBUG-only in-app gallery on both platforms (macOS: ヘルプ > デザインカタログ window; iPadOS: sidebar row → sheet, no theme menu) and its toolbar controls (density, theme [macOS only], width slider crossing the 680pt reflow boundary, caption toggle). Documented snapshot-test operations: `YoruMimizukuTests`/`YoruMimizukuPadTests`, the iPad Pro 13-inch (M5) / iOS 26.5 simulator pin, the `EnvironmentValues.catalogPreloadedImages` determinism mechanism, and the actual re-record procedure verified against the resolved `swift-snapshot-testing` source (`SNAPSHOT_TESTING_RECORD=all|missing` env var, since neither test file passes an explicit `record:` argument). Recorded two verified parity findings between the macOS and iPad `PostRowView` implementations as drift candidates, not yet fixed: (1) iPad's `actionBarSection` is missing the external `actionBarTopGap` (6pt) wrap that macOS applies around `actionBar`/`staticActionBar` — both platforms share an identical internal `.padding(.top, 3)` inside those views, so this is a missing 6pt wrap on iPad, not a 3-vs-6 value mismatch; (2) macOS's `staticActionBar` still uses raw literals (`HStack(spacing: 26)`, `.padding(.top, 3)`) while macOS's own `actionBar` and iPad's `staticActionBar` already use the `DesignMetrics` constants. This clears the 2026-07-03 design-catalog spec/plan pair from the lint "uncited source" warning. Regenerated index (no `features:` block on this page — it is a `concept` page, not a `behavior` page, so the support matrix is unaffected).

## 2026-07-03 fix

- sources: `apps/ipados/Views/PostRowView.swift` (commit cb5d8e1 "Play post videos inline on iPad instead of opening Bluesky"), `core/Sources/YoruMimizukuKit/PostDisplay.swift`, `core/Sources/YoruMimizukuKit/PostDisplay+Mapping.swift`
- updated: [[timeline-streaming]], [[ipados]]
- note: Fixed a documentation/reality mismatch: the wiki still said video "inline playback is post-1.0 everywhere", but iPadOS (commit cb5d8e1, 2026-06-25) now plays a top-level post's video inline via a full-screen AVKit player (`PostRowView.VideoPlayerScreen`) using the new `PostVideo.playlistURL` field, falling back to the browser only when the embed has no playlist. Renamed the [[timeline-streaming]] matrix row from "Video embed poster (no inline playback)" to "Video embed playback" and flipped iOS to `differs`; rewrote the video-poster prose and added an "Inline video playback" section plus a known-differences bullet to [[ipados]]. Also corrected a stale claim in the same paragraph ("Both renderings are macOS-only today") that predated the Windows/iPadOS quote-card and video-poster support already reflected elsewhere on the page — quote cards and video posters render on macOS, Windows, and iPadOS alike; only iPadOS plays inline. Noted that a quoted post's video (inside `QuoteCardView`) stays a non-interactive poster on every platform, since the quote card's own tap opens the quoted conversation instead. Regenerated support-matrix and index.

## 2026-07-03 ingest

- sources: `docs/adr/0015-post-interaction-affordances.md`, the landed plan `2026-07-02-post-interaction-affordances` (removed; see git history)
- updated: [[timeline-streaming]], [[ipados]]
- note: Ingested the 2026-07-02 post-interaction affordances (macOS-only, implementation complete). Timestamp tap opens/re-anchors the conversation view (`PostRowView.timestampView`, hover cursor + underline, wired through `FeedView`/`ConversationView`); a copy-link toast via the new shared `YoruMimizukuKit.ToastCenter` (monotonic-token auto-dismiss) + `ToastView`/`MainWindowView` bottom overlay, fired from `FeedView.copyPermalink`/`ConversationView.copyPermalink`; and in-app author-tab routing for body `@mention` taps via `RichText.mentionDID(from:)` checked in `MainWindowView.openURL` right after the hashtag branch. Added three new [[timeline-streaming]] matrix rows (macOS full; Windows none, not addressed; iOS/Android planned, iPad parity tracked as a dedicated follow-up plan per the spec's non-goals) and a new "Post-row interaction affordances" prose section. Added the same follow-up as a known-differences bullet on [[ipados]]. This clears the two lint "uncited source" warnings for the spec/plan pair. Regenerated support-matrix and index.

## 2026-06-24 ingest

- sources: `docs/adr/0012-ipados-parity.md`, the landed plan `2026-06-24-yorumimizuku-ipados-parity` (removed; see git history)
- updated: [[ipados]], [[timeline-media-layout]], [[timeline-streaming]], [[sensitive-media]]
- note: Ingested the iPadOS timeline parity work on `feature/ipados-parity`. The iPad timeline now renders like macOS: the AppKit-free presentation foundation (ThemeStore, density store, RemoteImage/ImageDownsampler) was duplicated into `apps/ipados`, with a new UIFont-based `Typography`; the link/quote/video cards were ported; `PostRowView` was rewritten to match macOS (themed type/colors, density, 5:4 tall-image crop + 全体表示 hint, RemoteImage grid, video poster, OGP link card + lazy fallback, quote card, sensitive-media blur, reply marker, repost/quote popover, delete context menu, wide-column reflow); `TimelineListView` now does FeedThreading.arrange grouping with the connector line, themed canvas/divider, classified load-failure states, themed empty/loading states, delete confirmation, and scene-width reflow. Flipped the iOS status to `full` on [[timeline-media-layout]] (both rows), [[sensitive-media]], and [[timeline-streaming]] (delete own post, load error states, OGP cards, quote cards, video poster, thread grouping). Also fixed a latent build break: the iPad target did not compile because `TimelineListView` still treated `TimelineViewModel.state` `.failed` as a String. Remaining iPad gaps are settings surfaces only (density/theme/font pickers, structured filter editor, notification settings) — Phase 3, not yet done. Visual confirmation on device by the author is still pending.

## 2026-06-23 ingest

- sources: `docs/adr/0011-timeline-image-reflow.md`, the landed plan `2026-06-23-timeline-image-reflow` (removed; see git history)
- created: [[timeline-media-layout]]
- updated: [[overview]] (added link to [[timeline-media-layout]])
- note: Ingested the timeline image reflow feature landed on `feature/timeline-image-reflow`. New `TimelineLayout` helper (platform-neutral, `YoruMimizukuKit`) supplies the 5:4 crop threshold, reflow threshold (680 pt), media rail width (300 pt), column gap (16 pt), and text column cap (620 pt). macOS `PostRowView` now crops tall single images to 5:4 with a top-anchor + `tallCropHint` fade overlay; wide feed columns (≥ 680 pt region width) reflow to body-left / media-right two-column layout measured once in `FeedView.onGeometryChange`. Quote cards stay in the left (text) column in both layouts. Windows and iOS are `none`/`planned` — the helper constants land in the shared core but the SwiftUI view changes are macOS-only.

## 2026-06-20 ingest

- sources: `apps/windows/App/**`, `core/Sources/YoruMimizukuBridge/{BridgeOperations,CABI}.swift`
- updated: [[windows]], [[timeline-streaming]], [[sensitive-media]], [[notifications]]
- note: Brought the Windows app to macOS 1.0.0-dev.8 feature parity. The bridge `PostDisplayDTO` now carries the quoted record, video poster, and `mediaWarning`; a new `yoru_post_delete` deletes own posts; and the error envelope carries the shared `LoadFailure` (kind/title/message). Windows feed rows now render quote cards, video posters (poster + browser open), and a tap-to-reveal sensitive-media curtain (an opaque cover, not a Gaussian blur — WinUI has no cheap subtree blur, so the matrix marks Windows `differs`). Added own-post delete (confirm + optimistic prune via `yoru_post_delete`), classified load-failure states with a 再試行 button, and a 通知 settings section (poll interval 15/30/60/300s + unread-badge toggle, applied live). Remaining macOS-implemented gaps: none in this scope. See `docs/HANDOFF-windows-parity.md` for the blur deviation and other deferrals.

## 2026-06-17 ingest

- sources: `core/Sources/BlueskyCore/Models/Timeline.swift`, `core/Sources/YoruMimizukuKit/{PostDisplay,PostDisplay+Mapping}.swift`, `apps/macos/Views/PostRowView.swift`, `docs/adr/0002-overall-design.md`, the landed plan `2026-06-11-yorumimizuku-v1.0.0-roadmap` (removed; see git history)
- created: [[sensitive-media]]
- updated: [[overview]] (linked the new page), `docs/adr/0002-overall-design.md` §14 (NSFW media blur minimal now in v1.0.0)
- note: Ingested the minimal NSFW/sensitive-media blur landed on `feature/nsfw-media-blur` (commit 5437d01). New `Label` decode on `PostView.labels`, `MediaWarning.from(labels:)` mapping (adult = porn/sexual/nudity, graphic = graphic-media/gore, honoring `neg`), and a tap-to-reveal blur curtain in the macOS `PostRowView`. New "Sensitive media blur (content labels)" matrix row: macOS full; Windows/iPadOS none (label decode shared in core, but only macOS gates the UI); Android planned. Per-user moderation preferences (getPreferences, subscribed labelers, per-label hide/warn/show, account-level labels) remain deferred. Regenerated support-matrix and index.

## 2026-06-15 ingest

- sources: the landed plan `2026-06-11-yorumimizuku-v1.0.0-roadmap` (removed; see git history), `core/Sources/BlueskyCore/Account/AccountManager.swift`, `core/Sources/YoruMimizukuKit/{PostInteracting,TimelineViewModel,LoadFailure}.swift`, `apps/macos/{NotificationSettings.swift,Views/{SidebarView,FeedView,PostRowView,SettingsView,MainWindowView,RootView,NewPostCommand}.swift}`
- updated: [[timeline-streaming]], [[accounts]], [[notifications]], [[app-shell]]
- note: Ingested four v1.0.0 finishing features landed on `feature/v1.0.0-finishing` (commits ece0f37, de381ce, cf17589, 07d028d). B-3 delete-own-post: new "Delete own post" feature row (macOS full; iPadOS/Windows none — the PostInteracting.deletePost capability is shared but no delete UI is wired off macOS) + prose on the host-decided `canDelete` ownership, confirmation dialog, and the optimistic-with-restore `TimelineViewModel.deletePost` over `PostInteracting.deletePost`. B-5 error UX: new "Load error states (offline / 429 / 5xx) with retry" row (macOS full; iPadOS/Windows unknown, not yet audited) + prose on the tested `LoadFailure` classifier and `FeedView.failedState`'s 再試行 button; refresh/loadMore swallow failures; no separate 429 backoff (poll interval is the limiter). A-5 account selector: documented the macOS sidebar-footer account `Menu` and `AccountManager.summaries()` / `removeAndAdvance(did:)` in [[accounts]], and noted the switcher lives in the sidebar footer (not the design's top-right) in [[app-shell]]. B-4 notification settings: documented the 通知 settings tab (poll interval 15/30/60/300s, badge toggle) backed by `NotificationSettingsStore` and the ⌘, settings command in [[notifications]] and [[app-shell]]. Regenerated support-matrix and index.

## 2026-06-11 ingest

- sources: `apps/windows/App/**`, `core/Sources/YoruMimizukuBridge/**`, `core/Sources/YoruMimizukuKit/PostText.swift` (Windows 0.8.0 parity; no new spec)
- updated: [[windows]], [[timeline-streaming]], [[compose-post]], [[notifications]], [[app-shell]]
- note: Brought the Windows app to macOS 0.8.0 parity (bumped to 0.8.0). New: external link preview cards (embed card + lazy OGP via `yoru_ogp_load`), web-style feed thread grouping (`yoru_feed_arrange` over the tested `FeedThreading`), the conversation descendant reply tree (`yoru_thread_load` now returns a `ConversationThread` from `ThreadNode.childTree`), a composer alt-text editor + WIC downsampling, OS toast + taskbar flash for new notifications, and multiple windows (`Ctrl+Shift+N`). Post submission now trims trailing blank lines via the shared `PostText`. Rebased onto the v1.0.0-roadmap merge, which independently reached the same Jetstream finding and deferred it past v1.0.0; this branch keeps that framing (Jetstream row stays none everywhere) and notes Windows interval polling is at parity. Windows is now the one platform with OS-level notification surfacing (toast + taskbar flash), ahead of the roadmap's deferred macOS OS-banner path; the numeric taskbar badge still awaits MSIX.

## 2026-06-11 ingest

- sources: `apps/macos/Views/LinkCardView.swift` (link card restyle; no new spec)
- updated: [[timeline-streaming]]
- note: The link card moved from the title-chip-overlay style to X's full large card: hero image, bold title, grey description, and a link-icon host line stacked in one bordered container; thumbnail-less links render the text section alone.

## 2026-06-11 ingest

- sources: `FeedThreading.swift`, `apps/macos/Views/FeedView.swift`, `apps/macos/Views/PostRowView.swift` (feed thread grouping; no new spec)
- updated: [[timeline-streaming]]
- note: The macOS feed now groups same-thread posts the way Bluesky web does: `FeedThreading.arrange` resolves each post to its topmost on-page ancestor and emits the chain oldest-first at the newest member's position, with a connector line between avatars, the in-block reply marker hidden, and the in-block divider dropped. New "Thread grouping in the feed (web-style)" matrix row (macOS full, Windows/iPadOS none).

## 2026-06-11 ingest

- sources: `NewPostCommand.swift`, `AppDelegate.swift`, `LinkCardView.swift` (macOS UX fixes; no new spec)
- updated: [[app-shell]], [[auto-updates]], [[timeline-streaming]]
- note: Three macOS changes. (1) ⌘N now opens the new-post composer instead of the WindowGroup default New Window, via a FocusedValues-published action. (2) Sparkle "Install and Restart" works again: a custom quit-Apple-event handler ends presented sheets and re-enters terminate, because AppKit cancels the quit event with userCanceledErr while any sheet is up (the update UI lives in the settings sheet). (3) The external link card is restyled after X's large summary card: 1.91:1 hero image, title chip overlay, "hostから" line; thumbnail-less links use a bordered text card.

## 2026-06-11 ingest

- sources: `ComposerViewModel.swift`, `NotificationsService.swift`, `LinkPreviewLoader.swift`, `LinkCardView.swift` (v0.8.0-dev.2 behavior changes; no new spec)
- updated: [[compose-post]], [[notifications]], [[timeline-streaming]]
- note: Three shipped changes. (1) Submission now trims trailing whitespace/blank lines from the post body, preserving interior line breaks. (2) `listNotifications` always sends `priority=false` so an account-level priority setting can no longer silently drop reply notifications from non-followed accounts. (3) macOS post rows render external link preview cards: directly from `app.bsky.embed.external#view`, or via a cached client-side OGP fetch for a bare link facet in text-only posts; the card sits between body/images and the action bar. New "External link preview cards (OGP)" matrix row (macOS full, Windows/iPadOS none).

## 2026-06-09 ingest

- updated: [[auto-updates]], [[windows]]
- note: Added the Windows auto-update path. The WinUI app now has WinSparkle wiring and an Update settings section, guarded behind a placeholder Windows EdDSA public key. `release.ps1 -Installer` can build an Inno Setup installer EXE while preserving the ZIP artifact, and `-WinSparklePrivateKey` can sign that installer and generate `appcast-windows.xml` / `appcast-windows-dev.xml` for GitHub Pages and GitHub Releases hosting. The support matrix marks Windows updates limited until a real key and appcast are published.

## 2026-06-08 ingest

- sources: `2026-06-08-macos-compose-notification-followups.md`
- updated: [[compose-post]], [[notifications]]
- note: Implemented the macOS compose/notification follow-ups. Reply composers now carry the parent `PostDisplay` for a compact reply preview while still submitting only the parent URI; the Post button shows its own progress indicator; `Command-Return` / `Control-Return` submit drafts; notification subject snippets with `subjectURI` open or re-select a conversation tab through a URI-based `WorkspaceModel.openConversation(...)` path.

## 2026-06-08 ingest

- updated: [[auto-updates]], [[macos]]
- note: Marked macOS Sparkle auto-update as fully shipped after publishing the stable `v0.7.0` GitHub Release with DMG/ZIP artifacts and updating `appcast.xml` on `gh-pages`. The support matrix now marks Sparkle auto-update full on macOS; other platforms remain unsupported because they need separate updater mechanisms.

## 2026-06-08 ingest

- updated: [[auto-updates]], [[macos]]
- note: Reconciled Sparkle auto-update docs and plans with implementation status. The Sparkle app wiring, update settings tab, stable/development channel picker, EdDSA public key, GitHub Pages appcasts, development prerelease ZIP, and development-channel update test are complete. The support matrix now marks macOS auto-update as limited rather than planned because the stable production release path remains to be exercised.

## 2026-06-08 ingest

- sources: `2026-06-09-yorumimizuku-sparkle-auto-update.md`
- updated: [[auto-updates]]
- note: Added the GitHub-backed stable/development channel design to Sparkle auto-updates. The macOS updater now treats `appcast.xml` as the stable feed and `appcast-dev.xml` as the development feed, selected from the update settings tab and persisted in UserDefaults. Development builds use prerelease tags such as `v0.7.0-dev.1`; Sparkle does not downgrade when switching back to stable, so a later stable build must have a greater build number or the user reinstalls manually.

## 2026-06-08 ingest

- sources: `0009-sparkle-auto-update.md`, `2026-06-09-yorumimizuku-sparkle-auto-update.md`
- created: [[auto-updates]]
- updated: [[overview]], [[macos]]
- note: Ingested the approved Sparkle auto-update design and added an implementation plan. The wiki now records the macOS-only Sparkle 2 scope, gentle settings-gear reminder, update settings tab, GitHub Pages appcast, GitHub Release ZIP/DMG split, app-first notarization, EdDSA key handling, and release task changes. The support matrix marks Sparkle auto-update as planned for macOS and unsupported on Windows/iPadOS/Android.

## 2026-06-08 ingest

- updated: [[ipados]], [[timeline-streaming]]
- note: iPadOS closed several macOS parity gaps. Timeline rows now show relative timestamps, support hidden j/k/f/o keyboard actions, open a full-screen image lightbox, and intercept hashtag links into saved-search tabs. Conversation tabs now include ancestors and a 「さらに表示」 re-anchor cue for capped reply branches. Notifications gained reason icons, relative timestamps, actor taps, and unread tint. Remaining iPadOS gaps are settings/theme/font/density UI, Jetstream live updates, OS-level notifications, full structured-filter editing, and some composer affordances.

## 2026-06-08 ingest

- updated: [[ipados]], [[app-shell]], [[timeline-streaming]]
- note: Corrected the iPadOS/macOS parity story after comparing the current SwiftUI implementations. The iPad app is functional but thinner than macOS: no settings/theme/font/density UI, no j/k focused-row navigation or f/o focused-post shortcuts, no timeline lightbox/relative-time/focus layer, simplified notifications, and a simpler conversation view without ancestors/connectors/show-more re-anchor. The support matrix now marks iOS display density as none, keyboard/post shortcuts as limited, and conversation child tree as limited.

## 2026-06-08 ingest

- sources: `2026-06-08-macos-compose-notification-followups.md`
- updated: [[compose-post]], [[notifications]]
- note: Added planned macOS follow-ups requested from the product backlog: reply composers should preview the replied-to post (avatar, user name, body start), submit loading should replace the Post button instead of resizing the sheet, `Command-Return` / `Control-Return` should submit, and target-post snippets in notifications (notably likes) should open the post's conversation tab.

## 2026-06-08 ingest

- sources: `0008-ipados.md`
- created: [[ipados]]
- updated: [[overview]], [[architecture]], [[macos]], [[accounts]], [[app-shell]], [[author-tab]], [[compose-post]], [[filters]], [[notifications]], [[oauth-flow]], [[timeline-streaming]]
- note: Added the dedicated iPadOS target to the wiki. iPadOS imports `BlueskyCore` / `YoruMimizukuKit` / `PlatformApple` directly (no bridge), with touch-first SwiftUI views under `apps/ipados`. Marked iOS support full for OAuth, accounts, core timeline loading, compose, author tabs, copy permalink, keyboard/post actions, and conversation reply trees; limited/differs for shell mechanics, structured filters, notifications, and rich image rendering; none for Jetstream live updates until the iPad app wires foreground live streams.

## 2026-06-08 ingest

- updated: [[architecture]]
- note: Documented the macOS image loading & caching pipeline (code-derived, no spec) — `RemoteImage` over the `ImageDownsampler` actor: thumbnail downsample sized to the view, in-memory decoded `NSCache`, request coalescing, and an on-disk `URLCache`. Prompted by a scroll-performance pass that fixed the disk cache (the legacy `URLCache(diskPath:)` resolved to the filesystem root, failed to open, and disabled disk caching while spamming SQLite errors); now created with the `directory:` initializer. The other changes in that pass (cached ISO8601 formatters, lazy font-family enumeration, hover-highlight extracted into an isolated layer so scrolling skips row re-typeset, `PostRowView: Equatable`) are internal performance work with no user-facing behavior change and are not separately ingested.

## 2026-06-08 ingest

- updated: [[filters]], [[windows]]
- note: Windows structured filters reached parity with macOS for OR pagination. `yoru_search_load` now decodes/returns `CompositeCursor` for multi-subquery OR filters, skips exhausted subqueries on follow-up pages, merges each page newest-first, and preserves infinite scroll. The support matrix now marks Windows saved-search filters full.

## 2026-06-08 ingest

- updated: [[timeline-streaming]]
- sources: `0010-timeline-ux-enhancements.md` §5.6, `2026-06-08-phase-d-conversation-child-tree.md`
- note: Phase D landed — the macOS conversation view now renders the descendant reply tree below the anchor. Added a "Conversation view (ancestors + reply tree)" section (tolerant `replies` decode skipping notFound/blocked, `depth=6` fetch, `ThreadNode.childTree(maxDepth:3)`, `ConversationThread`, indented render + 「さらに表示」 re-anchor) and a "Conversation child reply tree" feature row (macos full / windows none — Windows shows ancestors + re-anchor only). Documented that reply-node like/repost stay inert until re-anchored.

## 2026-06-08 ingest

- updated: [[macos]]
- note: Inline images now respect their aspect ratio. A single attached image was center-cropped to a fixed height (`scaledToFill` at 240pt), so wide images overflowed/protruded to the left and tall images were heavily clipped. The core now decodes the embed's `aspectRatio` (`app.bsky.embed.images#view`) onto `EmbedImage`/`ImageAspectRatio` and carries it to the view as `PostImage.aspectRatio` (width/height; nil when absent). `PostRowView` lays a lone image out at that ratio, clamped to `[0.7, 5.0]`, so wide images show in full and tall ones fill width with only a slight crop; multi-image posts keep the fixed-height grid. Added an "Inline images respect their aspect ratio" subsection.

## 2026-06-08 ingest

- updated: [[author-tab]], [[filters]], [[timeline-streaming]], [[notifications]], [[windows]]
- note: Documented Windows parity work for the support matrix gaps. Windows now has author tabs via `yoru_author_feed_load` / `yoru_profile_load`, feed/conversation f/o shortcuts, copy-permalink through shared `PostPermalink`, a multi-row AND/OR filter editor with per-account JSON persistence, and a local Notifications navigation unread badge. Remaining Windows limitations: OR filter pagination still lacks CompositeCursor parity, and notification OS toast/taskbar badge surfacing is not implemented yet.

## 2026-06-08 ingest

- updated: [[compose-post]], [[filters]], [[windows]]
- note: Resolved the remaining Windows `?` cells in [[support-matrix]]. The WinUI composer does send up to 4 PNG/JPEG image attachments through `yoru_post_create`, but image posting is marked limited because the dialog has no alt-text editor, drag/drop attach, WIC downsampling, or upload re-encode yet. Structured filters are also marked limited: `SavedFilterModel` serializes `terms` + `combinator` to `yoru_search_load`, while the current visible entry point creates single hashtag filter tabs from tapped tags rather than a full multi-row AND/OR editor.

## 2026-06-08 ingest

- updated: [[macos]]
- note: Fixed post-body links vanishing on focus. Root cause: `.textSelection(.enabled)` and tappable `.link` runs are mutually incompatible on macOS SwiftUI — the link spans render blank when the row re-lays-out (focus toggling its background), so URLs disappeared and could not be clicked. Removed `.textSelection(.enabled)` from the body `Text` (links win; copy-link covers sharing). Also corrected the precompute note: link color is re-applied per render on the row's `bodyAttributed` (run-attribute mutation only, no UTF-8 re-conversion), not left to `.tint`. Added a "Body links are not selectable text" subsection.

## 2026-06-08 feature

- created: [[support-matrix]] (generated)
- updated: [[conventions]], [[overview]], [[accounts]], [[app-shell]], [[author-tab]], [[compose-post]], [[filters]], [[notifications]], [[oauth-flow]], [[timeline-streaming]]
- note: Added a generated platform support matrix (star chart). Each behavior page now carries a `features:` frontmatter block (per-feature, four platforms macos/windows/ios/android, status full/differs/limited/none/planned/unknown → ○/△/×/−/?), and `support-matrix.md` (type `matrix`) is generated from those blocks by the wiki tool (`wiki matrix`), grouped per source page with a closing Notes section. The wiki CLI gained `matrix` / `matrix --check`; lint now requires every behavior page to declare complete feature statuses and a `note` for any differs/limited/none/unknown cell, so adding or changing a behavior forces a matrix update. Wired `wiki:matrix` into mise, `wiki check`, and the pre-commit hook. Recorded the known Windows gaps from the current wiki: Jetstream live, multiple windows, OS notification banner/badge, copy-permalink, and the author tab are macOS-only (×); browser authorization differs (WebView2 vs ASWebAuthenticationSession, △); f/o keyboard shortcuts are macOS-only (△); image attachment and structured-filter parity on Windows are unverified (?).

## 2026-06-08 ingest

- sources: [[2026-06-08-phase-c-author-tab]] (plan)
- created: [[author-tab]]
- updated: [[app-shell]]
- note: Ingested Phase C — the author (user) tab. Tapping a user's avatar in the home feed, a filter feed, a notification row, a conversation, or an author feed opens a view-only tab: a profile header (avatar / display name / @handle / bio-when-available) over that user's `app.bsky.feed.getAuthorFeed` posts (`filter=posts_and_author_threads`). New `WorkspaceTab.author(UUID)` backed by an ephemeral `AuthorTab` (reused `TimelineViewModel` via `LiveAuthorFeedLoader`/`AuthorFeedService`, plus `ProfileHeaderViewModel` via `LiveAuthorProfileLoader`/`ProfileService`). Deduped by DID, no unread badge, not persisted; polled only while the active selection. Documented two accepted limitations: bio is nil (ProfileViewBasic has no description), and notification-opened tabs dedupe by handle (no DID on `NotificationGroup.Actor`) while post-opened tabs dedupe by DID. Also noted `ATURI.repo(_:)` was added to derive the author DID from a post's AT-URI (Phase B was not merged). Cross-linked from [[app-shell]].

## 2026-06-08 ingest

- updated: [[macos]]
- note: Added a "Scroll performance" subsection to the timeline rendering page. Time Profiler of scrolling showed most main-thread time in framework layout / AttributeGraph (inherent to hosting SwiftUI rows in List), with `s_strFromUTF8WithSub` (ICU UTF-8) as the top self-weight leaf we own. Two fixes recorded: the body `AttributedString` is now precomputed once on `PostDisplay.bodyAttributedString` (links carry only `.link`; color via the view's `.tint`) instead of rebuilt per render, and the `now` refresh tick was coarsened 1s -> 15s.

## 2026-06-08 ingest

- updated: [[macos]]
- note: Documented the timeline rendering decision — the feed uses SwiftUI `List` rather than `ScrollView { LazyVStack }`. A blank gap appeared below rows because LazyVStack keeps a stale estimated slot height that normal body re-renders (the per-second `now` tick) never revisit; it only collapses on a forced re-layout (scroll / scene-phase change). The gap was independent of text length, width, AttributedString vs plain text, `.fixedSize`, and `.textSelection`. A plain VStack was rejected (~98% CPU, ~1 GB memory); `List` measures variable heights correctly and recycles rows. Recorded the neutralizing modifiers and the j/k scroll path. Implementation in `apps/macos/Views/FeedView.swift`.

## 2026-06-08 ingest

- created: [[app-shell]], [[accounts]], [[architecture]], [[notifications]], [[glossary]]
- updated: [[overview]], [[timeline-streaming]], [[oauth-flow]], [[filters]], [[macos]], [[conventions]]
- note: Structural pass to fill wiki gaps. Added behavior pages for the app shell (window/tabs/sidebar/density — the cmux-sidebar content moved here out of timeline-streaming), multi-account persistence, and notifications; a `concept` page for the ports-and-adapters architecture (was only a paragraph in overview); and a `reference` glossary of AT Protocol/OAuth terms. Tightened citations: oauth-flow now cites the granular oauth/dpop/login plans, filters cites the filter-tabs/structured-filters plans, and macos cites the app-icon design+plan. Extended the wiki tool's `typeOrder`/`sourcedTypes` with `concept` and `reference` so the new page types order and validate correctly; updated conventions accordingly.

## 2026-06-08 format

- updated: [[conventions]]
- note: Reformatted log.md to the Obsidian wiki/log.md style — frontmatter, newest-first entries, and a `## YYYY-MM-DD <op>` heading with a bullet body instead of a single crammed heading line. Updated the conventions ingest step to match.

## 2026-06-07 ingest

- updated: [[windows]]
- note: Windows distribution switched to a framework-dependent ZIP (~40 MB) to fit the Tangled tag-artifact size limit (~50 MB atproto blob; a 60 MB self-contained build was rejected). Bumped to .NET 10 + Windows App SDK 2.1.3 and set `SelfContained=false` + `WindowsAppSDKSelfContained=false`; the user installs the .NET 10 Desktop and Windows App 2.1 runtimes once, and the app prompts on first run if missing (.NET apphost dialog + `WindowsAppSDKBootstrapAutoInitializeOptions_OnNoMatch_ShowUI`). `release.ps1` strips the WASDK 2.x Windows ML stack (`onnxruntime`/`DirectML`/`AI.MachineLearning`, ~16 MB zipped; no opt-out per WindowsAppSDK#5969) and resolves the publish dir TFM-agnostically. The launcher + `app/` ZIP layout is retained.

## 2026-06-07 ingest

- updated: [[windows]]
- note: Windows release ZIP layout now uses a top-level `YoruMimizuku.exe` launcher with the self-contained WinUI payload under `app/`, keeping dependency DLLs and satellite resource folders out of the extracted root.

## 2026-06-07 ingest

- updated: [[compose-post]], [[windows]]
- note: Reply composer wiring landed on macOS and Windows: timeline reply buttons now open the existing composer with `replyParentURI`, matching the compose-post page; reply facets continue through `PostService.createPost`.

## 2026-06-07 ingest

- updated: [[compose-post]], [[windows]]
- note: Quote posts — added a repost/quote MenuFlyout to the Windows feed (引用 opens ComposerDialog with the post's uri+cid and a preview), matching the macOS popover. compose-post updated (quote moved into scope, record/recordWithMedia embeds, repost-menu entry).

## 2026-06-07 ingest

- updated: [[windows]]
- note: Documented Windows distribution — `scripts/windows/release.ps1` builds a self-contained ZIP, signing is decoupled/optional (deferred), MSIX is the eventual installable form.

## 2026-06-06 ingest

- updated: [[windows]]
- note: Recorded the C ABI JSON date convention — the request decoder is `deferredToDate`, so C# must not send ISO8601 Date fields. This was the root cause of saved-filter searches returning nothing.

## 2026-06-06 ingest

- updated: [[oauth-flow]]
- note: Documented token-refresh coalescing (RefreshGate) and session-expiry re-login (SessionExpiry), after fixing the concurrent-refresh `invalid_grant` bug.

## 2026-06-06 tooling

- note: Fixed the wiki CLI to normalize CRLF so lint/index work on Windows checkouts.

## 2026-06-06 ingest

- updated: [[windows]], [[macos]]
- note: Windows follow-up — documented `build-app.ps1` / `make-appicon.ps1` and the `RelativeTime.cs` / `AppIcon.cs` services (RelativeTime mirrors the Swift formatter) on the windows page. macos.md notes swift-crypto + the SignpostTracing port are landed.

## 2026-06-06 ingest

- sources: apps/windows/README.md, core/Package.swift
- updated: [[windows]], [[overview]]
- note: Windows support shipped (PlatformWindows, YoruMimizukuBridge DLL, apps/windows WinUI 3). Updated the windows page from planned to implemented, refreshed the overview structure, and reconciled AGENTS.md.

## 2026-06-06 bootstrap

- created: [[overview]], [[oauth-flow]], [[timeline-streaming]], [[compose-post]], [[filters]], [[macos]], [[windows]], [[conventions]]
- note: Initial ingest of the design specs and plans (now `docs/adr/`) into the LLM-wiki layer. Added the wiki tool, pre-commit hook, and shared Claude/Cursor commands.
