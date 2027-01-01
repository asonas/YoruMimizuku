---
title: Timeline Fetching and Streaming
type: behavior
updated: 2027-01-01
sources:
  - apps/windows/Core/FeedReading.cs
  - apps/windows/Core/PostReactions.cs
  - apps/windows/Core/PostDisplay.cs
  - apps/windows/App/ViewModels/TimelineViewModel.cs
  - apps/windows/App/ViewModels/PostItem.cs
  - apps/windows/Interop.Tests/FeedMappingTests.cs
  - apps/windows/App/ViewModels/ReadingState.cs
  - apps/windows/App/Views/ReadingList.cs
  - apps/windows/App/Views/PostActions.xaml.cs
  - apps/windows/App/MainWindow.xaml.cs
  - docs/adr/0026-macos-three-pane.md
  - docs/adr/0002-overall-design.md
  - docs/adr/0012-ipados-parity.md
  - docs/adr/0015-post-interaction-affordances.md
  - docs/adr/0017-feed-self-thread-grouping.md
  - apps/ipados/Views/PostRowView.swift
  - apps/ipados/Views/TimelineListView.swift
  - apps/ipados/Views/RootView.swift
  - apps/ipados/Views/LinkCardView.swift
  - apps/ipados/Views/QuoteCardView.swift
  - apps/ipados/Views/VideoPosterView.swift
  - core/Sources/YoruMimizukuKit/LinkCard.swift
  - core/Sources/YoruMimizukuKit/LinkPreviewLoader.swift
  - core/Sources/YoruMimizukuKit/FeedThreading.swift
  - core/Sources/YoruMimizukuKit/ReplyContext.swift
  - apps/windows/App/Views/PostImageStrip.cs
  - core/Sources/YoruMimizukuKit/ToastCenter.swift
  - apps/windows/App/Services/ToastCenter.cs
  - apps/windows/App/Views/ToastView.xaml.cs
  - core/Sources/YoruMimizukuKit/RichText.swift
  - core/Sources/YoruMimizukuKit/PostDisplay.swift
  - core/Sources/YoruMimizukuKit/PostDisplay+Mapping.swift
  - apps/macos/Views/LinkCardView.swift
  - docs/adr/0010-timeline-ux-enhancements.md
  - docs/adr/0008-ipados.md
  - core/Sources/YoruMimizukuKit/PostInteracting.swift
  - core/Sources/YoruMimizukuKit/TimelineViewModel.swift
  - core/Sources/YoruMimizukuKit/ReadingState.swift
  - core/Sources/YoruMimizukuKit/FeedRows.swift
  - apps/macos/Views/ReadingScroller.swift
  - apps/macosTests/ReadingPositionTests.swift
  - design/elyx/IMPLEMENTATION.md
  - core/Sources/YoruMimizukuKit/LoadFailure.swift
  - apps/macos/Views/PostRowView.swift
  - apps/macos/Views/FeedView.swift
  - apps/macos/Views/ConversationView.swift
  - apps/macos/Views/MainWindowView.swift
  - apps/macos/Views/ToastView.swift
  - core/Sources/BlueskyCore/Models/Timeline.swift
  - apps/macos/Views/QuoteCardView.swift
  - apps/macos/Views/VideoPosterView.swift
  - apps/macos/Views/InlineVideoView.swift
  - core/Sources/YoruMimizukuKit/HLSVariant.swift
  - apps/windows/Core/FeedThreading.cs
  - apps/windows/App/Views/FeedView.xaml
  - apps/windows/App/Views/FeedView.xaml.cs
  - design/elyx/IMPLEMENTATION-REPLIES.md
  - design/elyx/resources/assets/repeat-2.svg
  - design/elyx/resources/assets/corner-up-left.svg
  - apps/windows/App/Views/ConversationView.xaml
  - apps/windows/App/Views/ConversationView.xaml.cs
  - apps/windows/Core/Timeline.cs
  - apps/windows/App/Views/PostBody.cs
  - apps/macos/Views/TimelineRowView.swift
  - apps/macos/Views/WorkspaceCommands.swift
features:
  - name: Timeline load / refresh / infinite scroll
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Hold new rows and return to the reading position
    macos: full
    windows: full
    ios: none
    android: planned
    note: "Holding belongs to the desktop reading design, which covers macOS and Windows only (`design/elyx/IMPLEMENTATION.md` B). iPadOS deliberately keeps merging each poll at once: the shared view models hold only after a view asks them to (`TimelineViewModel.holdNewPosts`), and the iPad views do not ([[ipados]])."
  - name: Jetstream live updates (home / list)
    macos: none
    windows: none
    ios: none
    android: planned
    note: "Designed in the v1 spec but deferred by decision on 2026-06-11 (`0002-overall-design.md` §14): interval polling is the permanent supported mode for v1.0.0 on macOS and Windows alike (the Windows 30s poll holds the new rows for the reader). No WebSocket port, Jetstream decoder, or watchdog exists in core ([[macos]], [[windows]], [[ipados]])."
  - name: Rich text + image grid / lightbox rendering
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Gallery embeds (app.bsky.embed.gallery) shown as images
    macos: full
    windows: full
    ios: full
    android: planned
    note: "Both cores read a gallery's `app.bsky.embed.gallery#viewImage` items as images, also inside recordWithMedia and quoted posts (`Timeline.swift` for macOS and iPadOS, `apps/windows/Core/Timeline.cs`). On both desktops an image-only row shows up to four thumbnails with +N on the fourth. iPadOS keeps its full grid ([[timeline-media-layout]])."
  - name: Keyboard navigation & post actions (j/k, n, f, o)
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Timeline keys for repost, quote, links and labeled media (r, ⇧R, l, s)
    macos: full
    windows: full
    ios: planned
    android: planned
    note: "iPadOS keeps the earlier keys ([[ipados]]). Windows binds the same keys in FeedView, focus-scoped like its other plain keys ([[windows]])."
  - name: Likes and reposts shared between the timeline and the conversation
    macos: full
    windows: full
    ios: full
    android: planned
    note: "Windows shares live counts and pending requests across windows for the same viewer DID and post URI (`PostReactions.cs`). Apple shares changes within each workspace ([[macos]], [[ipados]])."
  - name: Copy post permalink
    macos: full
    windows: full
    ios: full
    android: planned
  - name: Copy post text (本文をコピー, links as full URLs)
    macos: full
    windows: full
    ios: none
    android: planned
    note: "Windows keeps native text selection and offers the full-URL command in the row and conversation menus (`PostDisplay.cs`, `PostActions.xaml.cs`, [[app-shell]]). iPadOS still lacks a copy-text command ([[ipados]])."
  - name: Delete own post
    macos: full
    windows: full
    ios: full
    android: planned
    note: "macOS, iPadOS, and Windows offer a 「削除」 action on the viewer's own rows (post AT-URI repo DID == account DID), confirm, then prune the row (Windows via IAccountClient.DeletePostAsync; restores on failure). iPadOS uses a SwiftUI confirmationDialog ([[windows]], [[ipados]])."
  - name: Load error states (offline / 429 / 5xx) with retry
    macos: full
    windows: full
    ios: full
    android: planned
    note: "macOS, iPadOS, and Windows classify a failed first load into offline / rate-limited / server / unknown and show a titled message with a 「再試行」 button. Windows carries its core's LoadFailure on CoreException (kind/title/message) ([[windows]], [[ipados]])."
  - name: External link preview cards (OGP)
    macos: full
    windows: full
    ios: full
    android: planned
    note: "macOS, iPadOS, and Windows render app.bsky.embed.external cards and fall back to a client-side OGP fetch for bare links (Windows via ICoreClient.OgpLoadAsync; iPadOS via the ported LinkCardView + LazyLinkCardView) ([[windows]], [[ipados]])."
  - name: Quote post (record embed) cards
    macos: full
    windows: full
    ios: full
    android: planned
    note: "macOS, iPadOS, and Windows render app.bsky.embed.record / recordWithMedia quotes as a bordered card (author, body, thumbnails / video poster) that opens the quoted post's conversation ([[windows]], [[ipados]])."
  - name: Video embed playback
    macos: full
    windows: none
    ios: differs
    android: planned
    note: "bug: https://github.com/asonas/YoruMimizuku/issues/43 (Windows still opens the post in the browser). macOS plays the HLS playlist in the detail pane, in place of the poster, also straight from a timeline thumbnail click; iPadOS plays it in a full-screen AVKit player from the poster ([[ipados]])."
  - name: Conversation child reply tree
    macos: full
    windows: full
    ios: full
    android: planned
    note: "macOS, iPadOS, and Windows render the descendant reply tree below the anchor; Windows builds it with its core's ThreadNode.ChildTree and indents each reply with a left connector, tappable to re-anchor ([[ipados]], [[windows]])."
  - name: Thread grouping in the feed (web-style)
    macos: full
    windows: full
    ios: full
    android: planned
    note: "Search, filters, feeds, lists and author posts group a single author's self-thread into an oldest-first block. Both desktop apps keep フォロー中 in fetched order. iPadOS still groups its home feed ([[ipados]])."
  - name: Following in fetched order with reply labels
    macos: full
    windows: full
    ios: planned
    android: planned
  - name: Conversation reply images and video posters
    macos: full
    windows: full
    ios: planned
    android: planned
  - name: Timestamp tap opens the conversation
    macos: full
    windows: differs
    ios: planned
    android: planned
    note: "macOS's relative-time label in the author line is tappable and opens that post's conversation in the window's detail pane, independent of the reply-count button and reply marker; documented as an iPadOS parity follow-up (whole-row tap already opens the thread there) ([[ipados]]). Windows opens the conversation from a click anywhere on the row, the timestamp included, in the feed (FeedView.OnRowTapped) and in the conversation view's reply rows, so the timestamp has no handler of its own and no hover underline ([[windows]])."
  - name: Copy-link toast confirmation
    macos: full
    windows: full
    ios: planned
    android: planned
    note: "A bottom-overlay pill reads 「リンクをコピーしました」 after FeedView/ConversationView copy a permalink, on macOS (YoruMimizukuKit ToastCenter) and Windows (the app's own ToastCenter, shown only in the window that copied). Wiring it into iPadOS is a tracked follow-up ([[ipados]], [[windows]])."
  - name: In-app author tab for body @mentions
    macos: full
    windows: full
    ios: planned
    android: planned
    note: "macOS routes @mention taps in a post body to the in-app author page via RichText.mentionDID(from:); Windows does the same in the feed and the conversation view through the C# RichText.MentionDid ([[windows]]). iPadOS's own openURL handler (RootView.swift) still only intercepts hashtags, so mentions there fall through to the browser ([[ipados]])."
---

# Timeline Fetching and Streaming

Each tab's data source is abstracted behind the `TimelineSource` protocol (`loadLatest()` / `loadOlder(cursor:)`, with an optional `liveUpdates`). Implementations are the Home / Feed / List / Author / Search / Notification / Thread sources. Networking, streams, and stores are kept thread-safe with an `actor`-based design (`0002-overall-design.md` §4.4).

On the display side, the state machine (idle / loading / loaded / failed), polling, merging at the top (held back on macOS, see "Holding new rows"), and infinite scroll are centralized in `TimelineViewModel` (`YoruMimizukuKit`). Different sources are reused by swapping in a loader that satisfies the thin boundary `TimelineLoading.loadPage(cursor:) async throws -> TimelinePage`. Filter search rides on the same mechanism ([[filters]]).

## Thread grouping in the feed

In grouped feeds, several posts of the same author's self-thread ("1/3 … 3/3") form one block (`0017-feed-self-thread-grouping.md`). The pure `FeedThreading.arrange` (`YoruMimizukuKit`, unit-tested) climbs each post's `replyParent` links **only while the parent shares the post's author**, resolving it to the topmost same-author ancestor present on the page and emitting that self-thread as one block, oldest first, at the feed position of the block's newest member. The climb stops where the author changes, so a multi-author, branching conversation is **not** collapsed into one flat chronological block: each reply to (or from) another account stays an independent row and keeps its "@x への返信" context marker. Posts whose parents are not on the page stay where they were, and duplicate post IDs are emitted once. The macOS `FeedView` renders a grouped self-thread block with a thread connector line between the grouped rows' avatars, hides the now-redundant reply marker inside a block, and drops the divider between grouped rows; j/k focus movement and the infinite-scroll trigger follow the displayed order (`FeedThreading.swift`, `apps/macos/Views/FeedView.swift`, `apps/macos/Views/PostRowView.swift`). iPadOS shares this path with real post handles, so it groups identically. Authors are compared by DID: the post's `authorDID` (the API's `author.did`), else the repo in the post URI, never the handle, which unresolved accounts share as `handle.invalid` (#12). Windows groups the same way in its C# core (`apps/windows/Core/FeedThreading.cs`).

### Following and reply labels

Since 2026-12-21 macOS and [[windows]] keep フォロー中 in the order returned by `getTimeline` after muting, de-duplication and acceptance of held arrivals. The first focus, j/k and scroll restoration use that same order. There are no connectors. A self-reply fetched before its parent stays above it even if the parent arrives on another page. The conversation pane shows the parent when available. Search, filters, lists, custom feeds and author pages still group (`FeedThreading.items(_:order: .fetched)`, `apps/windows/Core/FeedThreading.cs`, `TimelineViewModel.cs`, `design/elyx/IMPLEMENTATION-REPLIES.md`).

The reply label describes the **direct parent**. 「自分の投稿への返信」 means the same nonempty DID wrote both posts. 「@handle への返信」 names another author with a usable handle. 「返信」 covers deleted, blocked, missing or unnameable parents. The feed item's `reply` or the record's `reply` establishes that a post is a reply, independent of the number of replies it has received. Clicking the label opens the row's own conversation (`ReplyContext.swift`, `apps/windows/Core/PostDisplay.cs`, `FeedView.xaml.cs`).

On both desktops, repost and reply context share the area **above the author line**. A reposted reply shows 「〜がリポスト」 first and the reply label on the next line. When a grouped reply's parent appears directly above it, only the reply label disappears, even if the parent arrived on a later page. With neither line visible the area takes no space (`TimelineRowView.swift`, `PostItem.cs`, `FeedMappingTests.cs`).

The 2026-12-22 design revision reversed a brief move below the name. Both labels align with the author's name and body. Their icons hang into the avatar column to distinguish the context from a second name. The top of the avatar aligns with the author line. A long handle truncates before 「への返信」 so the suffix stays visible (`design/elyx/IMPLEMENTATION-REPLIES.md`, `TimelineRowView.contextLines`, `FeedView.xaml`).

At the reference Windows size, the 14-DIP icons (`repeat-2.svg` for reposts and `corner-up-left.svg` for replies) start 60 DIPs from the row's left edge. A 6-DIP gap puts the text at 80. Each line is 16 DIPs high at the default text scale, with regular 12-DIP text. Icons and text use the timestamp color. The full reply label remains available to assistive technology. The body or image strip follows the author line (`apps/windows/App/Views/FeedView.xaml`, [[timeline-media-layout]]).

## Home / List (Jetstream live) — designed, deferred

The original v1 design (§6.1) called for Jetstream live updates on home and list tabs: after the first XRPC page, subscribe Jetstream filtered on the target DIDs (home = follows, list = members) plus `app.bsky.feed.post`, batch-hydrate new posts via `getPosts`, and merge them at the top — with cursor persistence, backfill on resume, and a **watchdog that detects a stall and forces reconnection** (the typical failure after macOS sleep/wake), all carried over from tempest.

**On 2026-06-11 Jetstream was deferred out of the v1.0.0 scope entirely** (design spec §14 addendum, the landed plan `2026-06-11-yorumimizuku-v1.0.0-roadmap` (removed; see git history)): nothing of it exists in the codebase — no WebSocket port, no Jetstream decoder, no watchdog in `BlueskyCore` — and interval polling, originally specified as the fallback for users whose follow count exceeds Jetstream's `wantedDids` limit (§6.2), is now the permanent supported mode for every source including home. Revisiting Jetstream would start from a new dedicated design spec; it is not scheduled.

## Holding new rows on macOS and Windows

The desktop design separates receiving a page from inserting it so reading stays uninterrupted (`design/elyx/IMPLEMENTATION.md` B; Windows since 2026-12-20, macOS since 2026-12-31). Each poll updates 新着 N 件 without moving the shown rows or changing the older-page cursor. The count button or ⌘R / Ctrl+R (on Windows also 更新) accepts the held rows, regroups self-threads and shows the head. The same button then reads 読んでいた位置へ and restores the previous viewport; if more rows arrive first it reads 読んでいた位置へ（新着 N 件）and still returns, while the key accepts. [[notifications]] uses the same interaction.

The reading position is the first visible row and how far its top is from the top of the list, kept separately for each tab while the app runs. If that row is gone, for example after muting its author, the closest surviving row takes its place, the following one on a tie. It does not survive a relaunch, and on macOS an account switch also starts the timelines over (`apps/windows/Core/FeedReading.cs`, `core/Sources/YoruMimizukuKit/ReadingState.swift`).

On macOS:

- A tab holds from the first time it is shown. A filter that has only been polled in the background still opens on its newest posts (`TimelineViewModel.holdNewPosts`).
- While rows are held, the shown ones take only new counts and like / repost state from a poll, so their heights do not change.
- When more than one page arrives between polls, for example after the Mac slept, the rows already loaded stay. The posts in between are fetched when the last post above the gap scrolls into view (`TimelineViewModel.fillGap`), so the count covers only what has been fetched. The gap has its own place between the rows and is not tied to a post, so a repost or a deletion next to it does not move it, and the filled posts follow the server's order (`core/Sources/YoruMimizukuKit/FeedRows.swift`).
- Rows are de-duplicated by post, not by repost as on [[windows]]. A shown post that is reposted again moves to the top when the rows are accepted, and 読んでいた位置へ then uses its neighbour.
- `ReadingScroller` measures and restores the position in points through AppKit, because SwiftUI's `List` exposes neither. When rows change above the reader during a scroll, for example when a gap is filled, it adds only the distance the visible row moved, so the scroll goes on (`apps/macos/Views/ReadingScroller.swift`).

On Windows the selected feed polls every 30 seconds. Each window keeps the first visible row, its top offset and the displayed order per account and timeline, including a repeated search. A repost adds the reposter DID and indexing time to the post URI for reading, while reactions use the original URI. The virtualized list measures after layout, including after late media loads and narrow-pane navigation. This state lasts for the window session (`MainWindow.xaml.cs`, `ReadingList.cs`, `PostDisplay.cs`).

## Other sources (polling)

Custom feed / search / author / notifications are server-computed or target non-follows, so they use interval polling + backoff + pull-to-refresh. Notifications additionally use `getUnreadCount` for the badge (§6.3); the in-app tab, OS banner, and Dock badge are described in [[notifications]].

## Keyboard actions and permalinks

The feed acts on the *focused* post — the row that `j` / `k` navigation currently sits on. Pressing **f** toggles the like on the focused post (through the same optimistic `TimelineViewModel.toggleLike` used by the action bar), and **o** opens it in the default browser; both are no-ops when no post is focused.

On macOS the timeline column also binds (2026-11-21):

- **r** reposts the focused post. On a post already reposted it asks 「リポストを取り消しますか？」 first, and does nothing while the repost is still being sent; 投稿 > リポスト (⇧⌘R) goes through the same path. Undoing a like with f does not ask.
- **⇧R** opens the quote composer for it.
- **l** opens the post's web links in the default browser: the body's link facets, then the link card, each URL once, mentions and hashtags left out. At most five open (`PostDisplay.linkOpenLimit`); a toast says when more were skipped or when the post has none (`PostDisplay.webLinks` / `linksToOpen`).
- **s** uncovers the focused post's labeled media in the detail pane, opening its conversation if another page is shown, and covers it again on a second press (`DetailPaneModel.toggleMediaReveal`, `ThreadViewModel.revealsMedia`). Posts without labeled media ignore it. Bluesky has no standard spoiler label, so only adult and graphic media labels are covered.

The 投稿 menu titles name these keys. While the image lightbox is open, neither the keys nor the 投稿 menu act on the timeline (`apps/macos/Views/FeedView.swift`, `apps/macos/Views/WorkspaceCommands.swift`). The conversation view used to bind the same `f` / `o` shortcuts to its anchor post (`0010-timeline-ux-enhancements.md` §5.3). On macOS the conversation now sits in the detail pane next to the timeline, so those keys belong to the timeline column only and act on its focused row; the conversation's anchor is liked or opened through its action bar and context menu (`docs/adr/0026-macos-three-pane.md`).

While a like or repost is being sent, the Swift core (macOS and iPadOS) ignores another toggle of the same kind on that post, and a refresh or thread reload whose copy may predate the change (it is still being sent, or the fetch started before it succeeded) shows the viewer's change on top. If the request fails, only that change is undone on the post as it is by then, so counts from a refresh in between are kept, a like or repost a newer copy already shows stays, and the result of an earlier successful request is not lost (`PendingInteractions` in `core/Sources/YoruMimizukuKit/PostInteractionController.swift`, 2026-11-21). A window's timelines and its conversation share one `SharedPostInteractions`, so a like or repost made in the timeline shows on the conversation's anchor in the detail pane (or on its preview until the thread loads) and the other way round, a change being sent from one is not sent again from the other, and a conversation opened while it is being sent shows it; each step leaves a copy already in its target state alone, and a failed unlike or unrepost is undone only on the copies it changed (`apps/macos/Views/RootView.swift`, `apps/ipados/Views/RootView.swift`). On Windows the same viewer DID and post URI share like and repost state across live windows, including the thread's replies. A request already in flight blocks a second toggle of its kind. The count is an optimistic change over the latest received baseline. Failure drops that change, while a response begun before a successful write cannot reverse it (`apps/windows/Core/PostReactions.cs`, `apps/windows/App/Views/PostActions.xaml.cs`).

On macOS since 2026-12-21 a post's actions spread over the row as in the desktop design: reply, repost, like and link in equal columns and a … menu with the right-click commands at the end. Counts that came with the post show, 0 included; a post view without them shows only the icons (`PostDisplay.hasCounts`), and the display setting can still hide all counts. The selected post also has the design's 3pt line on its left edge, drawn over the row so the text stays put. Every interactive post row also carries a copy-link action: a `link` icon in the action bar copies the post's public permalink to the clipboard. The permalink is `https://bsky.app/profile/{handle-or-did}/post/{rkey}`, assembled by the pure, unit-tested `PostPermalink.url(for:)` helper in `YoruMimizukuKit` (backed by `ATURI.repo` / `ATURI.rkey` in `BlueskyCore`); it prefers the author handle and falls back to the author DID when the handle is empty or the sentinel `handle.invalid`. The icon appears only on interactive rows, so the non-interactive ancestor rows in the conversation view do not show it (`0010-timeline-ux-enhancements.md` §5.4). Since 2026-12-08 the macOS menus also offer 本文をコピー, which copies the post's text with each link as its full URL; Windows offers this command alongside native selection and iPadOS has no way to copy the text yet ([[app-shell]]).

On [[windows]], `FeedView` binds the macOS keys on the selected row: `j` / `k` / `n` / `f` / `r` / `⇧R` / `l` / `s` / `o`. `f` toggles the like through the optimistic `PostItem.ToggleLikeAsync`; `r` asks 「リポストを取り消しますか？」 before undoing a repost and does nothing while one is being sent, and Ctrl+Shift+R and the post menus' リポスト go through the same path; `l` opens the links from the core's `PostDisplay.WebLinks` (at most `LinkOpenLimit`, with the same two toasts); `s` toggles the labeled media in the detail pane's conversation (`WorkspaceViewModel.ToggleMediaReveal`, `ConversationPage.RevealsMedia`); and `o` opens the post's permalink in the default browser. While the lightbox is open only its own keys (Esc, ←, →) work. The keys are focus-scoped, so they act in the timeline that has focus; the conversation pane takes `f` (like) and `o` for its anchor post (2026-11-21, #39). Feed rows, conversation anchors and replies show the copy-link action; it calls `ICoreClient.PostPermalinkAsync` (the core's port of `PostPermalink.url(id:authorHandle:)`), then writes the URL to the WinUI clipboard (`apps/windows/App/Views/FeedView.xaml.cs`, `apps/windows/App/Views/ConversationView.xaml.cs`).

On [[ipados]], rows expose visible touch actions for reply, repost, like, quote,
copy permalink, and open permalink. The hardware-keyboard path is wired without
toolbar-only controls: `j` / `k` move focus, `f` likes the focused post, `o` opens
its permalink, and `n` opens compose. Copy uses `UIPasteboard`, browser opening
uses SwiftUI `openURL`, and hashtag links are intercepted into saved-search tabs
(`apps/ipados/Views/PostRowView.swift`, `apps/ipados/Views/TimelineListView.swift`,
`apps/ipados/Views/RootView.swift`).

## Post-row interaction affordances (macOS, 2026-07-02)

Three further affordances close gaps in how a post row connects to secondary views and feedback (`0015-post-interaction-affordances.md`, plan `2026-07-02-post-interaction-affordances` (git history)). First, the relative-time label in `PostRowView.authorLine` is tappable: clicking it opens that post's conversation in the window's detail pane through `DetailPaneModel.openConversation(_:)` (macOS only; on iPadOS the whole row opens the thread instead), independent of the existing reply-count button and "@X への返信" marker (their own behavior is unchanged); hovering shows a pointing-hand cursor and underlines the timestamp so the affordance is discoverable without an always-on link color. The same closure is wired into the conversation view's focus row and reply rows, so a timestamp tap there opens that post's conversation in place (`apps/macos/Views/PostRowView.swift`, `apps/macos/Views/FeedView.swift`, `apps/macos/Views/ConversationView.swift`).

Second, `FeedView.copyPermalink` and `ConversationView.copyPermalink` now call the new `YoruMimizukuKit.ToastCenter` right after writing the pasteboard: a `@MainActor` observable class holding one `ToastMessage`, replaced (not queued) by each `show(_:)` call and auto-dismissed after a configurable duration (1.8s in the app) via a monotonic-token check that ignores a stale expiry from a toast a newer `show` already superseded. `MainWindowView` renders the current toast as a bottom-aligned fading pill (`ToastView`) reading 「リンクをコピーしました」; tapping it calls `dismiss()` immediately. This is the first use of a reusable transient-message mechanism intended for future feedback such as delete confirmation or failure (`core/Sources/YoruMimizukuKit/ToastCenter.swift`, `apps/macos/Views/ToastView.swift`, `apps/macos/Views/MainWindowView.swift`).

Third, `RichText.mentionDID(from:)` — the inverse of the mention-URL builder used when rendering facets — extracts the actor identifier (DID or handle) from a bare `https://bsky.app/profile/<id>` URL, returning nil for post permalinks, hashtag URLs, and non-`bsky.app` hosts. `MainWindowView`'s `openURL` action checks it right after the existing hashtag branch: a match calls `workspace.openAuthor(did:handle:displayName:avatarURL:)` with an empty handle/display name (filled in once the author profile resolves) instead of falling through to `.systemAction` and the browser (`core/Sources/YoruMimizukuKit/RichText.swift`, `apps/macos/Views/MainWindowView.swift`).

All three affordances are macOS-only for now. [[ipados]] keeps its existing whole-row-tap-opens-thread behavior and its own `openURL` handler (which still intercepts only hashtags, not mentions) unchanged; parity — including bringing the already-shared `ToastCenter` to the iPad UI — is tracked as a dedicated follow-up plan rather than part of this change. On [[windows]] the toast and the mention link came later (2026-11-21): `FeedView` and `ConversationView` call the app's `Services/ToastCenter` after the clipboard write, and `ToastView`, mounted over the whole shell in `MainWindow.xaml`, shows the pill for 1.8 s (a newer copy restarts the timer; a tap dismisses it). Because the Windows shell is multi-window and the center is process-wide, each message carries the `XamlRoot` it was raised in and only that window shows it. A post body's `@mention` segment becomes a `Hyperlink` that opens the account in the detail pane (`WorkspaceViewModel.OpenAuthor`) when `Core.RichText.MentionDid` recognizes its `bsky.app/profile/<did>` URL. The feed and the conversation view (focused post, parent and replies) build their bodies through the same `PostBody.Fill`. The conversation view's parent and reply rows are `Border`s with a `Tapped` handler, not `Button`s: a `Button` captures the pointer, so the links in its body would not get their clicks. A click on the timestamp opens the conversation because the whole row does; the timestamp has no handler of its own (`apps/windows/App/Views/PostBody.cs`, `apps/windows/App/Views/ConversationView.xaml.cs`, `apps/windows/App/Services/ToastCenter.cs`, `apps/windows/App/Views/ToastView.xaml.cs`).

## Deleting your own posts

A row whose author is the signed-in account carries a destructive **「削除」** action in its context menu. Ownership is decided by the host, not the row: `FeedView` compares the post URI's repo authority (`ATURI.repo(post.id)`) against the window's `currentDID` and only sets the row's `canDelete` flag for a match, so the action never appears on other people's posts (and is disabled entirely in previews where `currentDID` is nil). Choosing it raises a confirmation dialog (「この投稿を削除しますか？」); confirming calls the shared `TimelineViewModel.deletePost(_:)`, which **optimistically** removes the row from the loaded list, asks the injected `PostInteracting.deletePost(uri:)` to delete the record, and — if that throws — reinserts the post at its original index so a transient failure never silently drops a post the server still holds. The delete capability flows down the view hierarchy as `currentDID` (RootView → MainWindowView → FeedView / AuthorView). The pure prune/restore logic is unit-tested in `TimelineViewModelTests` (success, failure, and no-op when the post is absent). The delete capability is shared (`PostInteracting.deletePost`, `TimelineViewModel.deletePost`), but the Windows menu also checks ownership, confirms deletion and restores an optimistically removed feed row on failure (`PostActions.xaml.cs`, `MainWindow.xaml.cs`, `TimelineViewModel.cs`).

## Error states and retry

When a tab's *first* load fails, the feed shows a tailored error screen rather than a raw Swift error string. `TimelineViewModel`'s failed state carries a `LoadFailure` (`YoruMimizukuKit`), a small value built from any thrown `Error` that classifies it into one of four kinds — `offline` (URLSession connectivity codes such as `notConnectedToInternet` / `timedOut` / `dnsLookupFailed`), `rateLimited` (`XRPCError.requestFailed` with HTTP 429), `server` (HTTP 5xx), or `unknown` (decoding, other 4xx, anything else) — and exposes a Japanese `title` and `message` per kind plus a `detail` debug string. macOS `FeedView.failedState` renders a kind-specific SF Symbol, the title and message, and a **「再試行」** button that re-runs `model.load()`. The classification is unit-tested in `LoadFailureTests`. Only the initial load surfaces this screen: `refresh()` (periodic poll) and `loadMore()` (infinite scroll) swallow their failures so a blip never replaces already-loaded content with an error page — the next poll or scroll simply retries. There is no separate exponential backoff for 429; the poll interval (a notification setting, see [[notifications]]) is the effective rate limiter, and the user can retry on demand. `NotificationsViewModel` and `ThreadViewModel` reuse `LoadFailure` for its `message` text but keep a plain-string failed state without the icon/retry chrome. How [[ipados]] and [[windows]] surface these failures has not been audited against this classification (`LoadFailure.swift`, `TimelineViewModel.swift`, `apps/macos/Views/FeedView.swift`).

## External link preview cards

A post row can carry a link card styled after X's full large summary card: one bordered, rounded container stacking a wide 1.91:1 hero image, the page title in bold (2 lines), the description in grey (2 lines, comfortable density only), and a link-icon host line; links without a thumbnail render the same text section alone. The card sits between the body / image grid and the action bar; clicking it opens the URL in the default browser. Two sources feed the card. When the post's embed is `app.bsky.embed.external#view`, the card renders directly from the hydrated data the posting client captured (`PostEmbed.external` → `PostDisplay.linkCard`, `Timeline.swift`, `PostDisplay+Mapping.swift`). When a text-only post has no embed but its body contains a link facet, the first link's OGP metadata is fetched on demand and the same card is built client-side: `LinkPreviewLoader` (an actor) caches one result per URL — including misses — and deduplicates concurrent fetches, and the pure `OGP` parser extracts `og:title` / `og:description` / `og:image` with `<title>` / `meta description` fallbacks (`LinkPreviewLoader.swift`, `OGP.swift`, `apps/macos/Views/LinkCardView.swift`).

The Swift core (macOS and iPadOS) keeps at most 500 characters and 4,000 Unicode scalars of a card's title and description, from either source, and never cuts inside a character (`LinkCard.swift`). This is more than the two lines can show. Without the limit, a title of many thousand flag emoji froze the timeline while it was laid out. VoiceOver reads the same clipped title.

The fallback is intentionally skipped for posts that already attach images, keeping rows tight, and a page that yields no usable title renders nothing rather than an empty card. Note the privacy trade-off of the fallback path: resolving a bare link's preview fetches that page from the viewer's machine, so linked sites can observe the viewer's IP (the embed-provided path has no such fetch — its thumbnail comes from the Bluesky CDN). Windows also renders these cards in the feed (`FeedView.xaml.cs`).

## Gallery embeds

The official app writes a post with five or more images as `app.bsky.embed.gallery`. Its view lists the images under `items`, each typed `app.bsky.embed.gallery#viewImage` with `thumbnail`, `fullsize`, `alt` and `aspectRatio` (all four required by the lexicon; both cores still show an image that lacks `aspectRatio`), where an images view has `images` and `thumb`. Until 2026-12-08 only `images` was read, so these posts showed no images. `PostEmbed` now reads the gallery's image items into the same images list, so a gallery shows wherever images do: the row, the detail pane, the lightbox, and the media of a `recordWithMedia` post or a quoted post. Only items whose `$type` is `app.bsky.embed.gallery#viewImage` are read. Any other item is dropped on its own, even one with image-like fields, so a kind added to the union later neither hides the other images nor shows up as one (`core/Sources/BlueskyCore/Models/Timeline.swift`, for macOS and iPadOS). The Windows core reads galleries the same way (`apps/windows/Core/Timeline.cs`). A quoted post's images are not laid out in full: the iPadOS and Windows quote cards draw at most two thumbnails (none when the quoted post is labeled, [[sensitive-media]]), and the macOS conversation pane's quote box shows 「画像 N 枚」 instead, with the images seen by opening the quoted post (`apps/macos/Views/ConversationView.swift`). How many images a timeline row shows is in [[timeline-media-layout]].

## Quote post cards and video posters

A post whose embed is `app.bsky.embed.record#view` (or `recordWithMedia#view`) renders the quoted post inside the row as a bordered, rounded card: a compact author line (small avatar, display name, handle, relative time), the quoted body capped at six lines, and the quoted post's own media — up to two small image thumbnails, or a video poster. Clicking the card opens the quoted post's conversation through the same URI-based `openConversation(anchorID:)` entry point notifications use (`DetailPaneModel` on macOS, `WorkspaceModel` on iPadOS). Decoding is tolerant by shape, not `$type`: `PostEmbed` probes the `record` key both as the bare `viewRecord` (record#view) and as the one-level-deeper wrapper (recordWithMedia#view), and a `viewNotFound` / `viewBlocked` / `viewDetached` variant or a non-post record (a quoted list or feed generator) simply yields no card. A recordWithMedia post's `media` is decoded as a nested `PostEmbed` and merged, so its images / external / video render through the existing paths alongside the quote card (`Timeline.swift`, `PostDisplay+Mapping.swift`, `apps/macos/Views/QuoteCardView.swift`).

A post with `app.bsky.embed.video#view` renders the video's poster frame at its reported aspect ratio (16:9 when omitted) with a centered play badge. On [[windows]] playback is not inline — clicking the poster opens the post's public permalink in the default browser (plan `2026-06-11-quote-and-video-embeds` (git history)); this is a bug, issue #43. **On [[macos]] since 2026-12-10**, a video plays in the detail pane, where its poster was: clicking the poster swaps it for an AVKit `AVPlayerView` (inline controls and a full-screen button) streaming the embed's HLS playlist. Clicking the video thumbnail in a timeline row opens the post in the detail pane and starts the video there without a second click; the row hands the post's URI to the detail pane through `VideoAutoplay`, which the matching `InlineVideoView` consumes. Moving to another post stops playback. Before playing, the player reads the master playlist and picks the narrowest rendition at least as wide as the poster's pixel width, or the widest when none is (`HLSVariant`, `HLSVariantTests`): AVPlayer would start on the first rendition listed, which video.bsky.app makes the lowest (360p), and a short video ended before it switched up, so it looked blurry next to the web app. Playing one rendition gives up switching quality with the network; an unreadable master playlist is played as is. If the playlist fails to play, the player says 「動画を再生できませんでした」 and offers 「ブラウザで開く」; an embed with no playlist opens the permalink instead (`apps/macos/Views/InlineVideoView.swift`, `apps/macos/Views/TimelineRowView.swift`, `apps/macos/Views/ConversationView.swift`). The user chose the detail pane over a player covering the window. **On [[ipados]] this changed on 2026-06-25**: tapping the poster now plays the embed's HLS playlist inline in a full-screen AVKit `VideoPlayerScreen` (autoplays, routes audio through the `.playback` session category so it is audible even with the hardware mute switch on, pauses on dismiss) instead of leaving the app; the fallback to opening the post's permalink is kept only for the rare embed with no usable `playlist` URL. The playlist URL is carried end-to-end as `EmbedVideo.playlist` → the new `PostVideo.playlistURL` field populated in `PostDisplay+Mapping.swift` (unit-tested in `PostDisplayMappingTests`), which macOS has used since 2026-12-10 and Windows can use when it adds a player. This change is scoped to a top-level post's own video only: `QuoteCardView` (on every platform) still calls `VideoPosterView` without an `onTap` handler for a quoted post's video, so the poster inside a quote card stays non-interactive and the card's own tap keeps opening the quoted post's conversation rather than playing that video, even on iPadOS. The OGP fallback card for bare links is skipped for posts that already carry images, video, or a quote, keeping rows tight. Quote cards render on [[macos]], [[windows]], and [[ipados]] alike; top-level video posters render everywhere too, and macOS and iPadOS play them in the app.

## Conversation view (ancestors + reply tree)

A conversation tab loads one post's thread through `app.bsky.feed.getPostThread` and renders three bands top-to-bottom: the focused post's **ancestor chain** (oldest first, each tappable to re-anchor the tab on it), the **focused anchor** itself (left-marked as current, fully interactive), and the focused post's **descendant reply tree**. The ancestor chain follows the recursive `replyParent` links the fetch hydrates; the reply tree comes from the post's descendants in the same response (`0010-timeline-ux-enhancements.md` §5.6).

To populate the tree, `getPostThread` is asked for descendants (`depth=6`, deeper than the rendered cap so there is headroom for future depth and for the re-anchor cue). `ThreadViewPost` decodes its `replies` array tolerantly: a `notFoundPost` / `blockedPost` element has no `post`, so it is dropped (via the `ReplyNodeBox` wrapper, mirroring the `FacetFeatureBox` idiom) while the server's order is preserved. A pure, unit-tested `ThreadNode.childTree(of:maxDepth:)` in `YoruMimizukuKit` maps those descendants into a depth-tagged tree capped at `maxDepth: 3`; the loader hands the view both the focus and the tree as a single `ConversationThread` value. `ConversationView` renders each reply node as an indented `PostRowView` (inset by depth, with a left connector line); a node whose subtree was cut at the cap but still reports replies shows a **「さらに表示」** button that re-anchors the tab on it (reusing the same re-anchor path as an ancestor tap).

Only the anchor post is mutable: `ThreadViewModel.toggleLike` / `toggleRepost` act on the focus alone, so on macOS a reply shows no reactions until it is re-anchored as a new focus (a deliberate Phase D scope choice; syncing reactions across views is work unit B). Each macOS reply has a … menu with 本文をコピー and リンクをコピー. Since 2026-12-21 both desktops show media on replies and the immediate parent. Images share the image-only timeline strip and viewer. Labeled attachments show only a warning tag. Videos show a poster. Windows opens the post in the browser for playback, as in a feed (issue [#43](https://github.com/asonas/YoruMimizuku/issues/43), `apps/windows/App/Views/ConversationView.xaml.cs`). Lines follow the reply tree, never authorship: a reply hangs off its parent's rail, which runs on past every row of the parent's replies until the last one, so siblings never read as parent and child (2026-12-21, `apps/macos/Views/ConversationView.swift`). Re-anchoring by tapping an arbitrary reply row is not wired yet — re-anchoring is available on ancestors and on the 「さらに表示」 cue (plan `2026-06-08-phase-d-conversation-child-tree` (git history)).

The iPadOS conversation view reuses the shared `ThreadViewModel` and
`ConversationThread` shape, rendering the focus post and descendant reply tree in
a `List` under `apps/ipados/Views/ConversationView.swift`. It now includes the
focused post's ancestor chain and a 「さらに表示」 re-anchor cue for reply nodes whose
subtree was capped, matching the macOS conversation-navigation behavior.

The window, tabs, and the vertical-tab sidebar that host these sources are described in [[app-shell]].
