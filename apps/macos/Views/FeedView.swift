import SwiftUI
import AppKit
import BlueskyCore
import YoruMimizukuKit

/// A scrollable post feed backed by a `TimelineViewModel`. Reused by the home tab
/// and every filter tab: it loads on appear, refreshes on an interval while
/// visible, appends older posts on scroll, and supports j/k focus movement.
/// Owning its own `focusedPostID` keeps each tab's focus independent.
struct FeedView: View {
    @ObservedObject var model: TimelineViewModel
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var displaySettings: DisplaySettingsStore
    @EnvironmentObject private var toastCenter: ToastCenter
    @Environment(\.listMembership) private var listMembership
    @Environment(\.displayScale) private var displayScale

    let now: Date
    /// フォロー中 keeps the fetched order; other sources group self-threads.
    /// Drawing, the first focus, j/k and scroll restore all read this order.
    var order: FeedThreading.Order = .threaded
    var onImageTap: ([URL], Int) -> Void
    var onOpenConversation: (PostDisplay) -> Void
    /// Optional n-key new-post handler; when nil the shortcut is omitted.
    var onCompose: (() -> Void)? = nil
    /// Opens the reply composer for the tapped post.
    var onReply: (PostDisplay) -> Void = { _ in }
    /// Opens the quote composer for a post (from the repost menu).
    var onQuote: (PostDisplay) -> Void = { _ in }
    /// Opens the author tab for a tapped avatar.
    var onOpenAuthor: (PostDisplay) -> Void = { _ in }
    /// Opens the conversation of a tapped quote card's quoted post.
    var onOpenQuote: (QuotedPost) -> Void = { _ in }
    /// The signed-in account's DID. Rows whose author DID matches gain a "削除"
    /// context-menu action. Nil disables delete everywhere (e.g. previews).
    var currentDID: String? = nil
    /// Mutes the post's author ("この人をミュート").
    var onMute: (PostDisplay) -> Void = { _ in }
    /// Shows the post's record in the detail pane ("レコードを表示").
    var onOpenRecord: (PostDisplay) -> Void = { _ in }
    /// Uncovers or covers the post's labeled media in the detail pane (the s key).
    var onRevealMedia: (PostDisplay) -> Void = { _ in }
    /// The plain-key shortcuts are window-wide, so only the timeline
    /// column registers them; a feed embedded in the detail pane (an author page)
    /// turns them off to avoid a second binding for the same keys, and the window
    /// turns them off while the lightbox covers the posts they would act on.
    var registersKeyboardShortcuts: Bool = true
    /// Extra controls at the right end of the header (e.g. a pinned feed's info).
    var headerAccessory: AnyView? = nil
    /// The page's name for the design's head. With a title (or a search field)
    /// the feed draws the head itself, so the 新着 pill and the pen sit in it;
    /// without one (the author page) only the 新着 bar shows.
    var title: String? = nil
    /// Takes the title's place in the head (検索's field).
    var searchField: AnyView? = nil
    /// What an empty loaded feed says (検索: no match).
    var emptyMessage: String = "まだ投稿がありません"
    /// The color behind the posts; the timeline's canvas unless the feed sits
    /// in the side-colored detail pane.
    var background: Color? = nil

    @State private var focusedPostID: String?
    /// The image prefetch for the latest j/k move; a newer move replaces it.
    @State private var prefetchTask: Task<Void, Never>?
    /// Bumped on every j/k move to scroll the focused post into view. Only keyboard
    /// navigation increments it; a click sets `focusedPostID` (for the highlight)
    /// without touching it, so tapping a post focuses it in place rather than
    /// yanking the feed. A counter (not the id) guarantees the scroll fires even
    /// when navigation lands back on a post a click had already focused.
    @State private var scrollTick = 0
    /// The own-post the viewer asked to delete, pending confirmation. Set by a
    /// row's context menu; cleared when the dialog is dismissed or the delete runs.
    @State private var pendingDelete: PostDisplay?
    /// The post whose repost the viewer asked to undo from the keyboard or the
    /// 投稿 menu, pending confirmation.
    @State private var pendingUnrepost: PostDisplay?
    /// Row ids currently laid out on screen, gathered from each row's
    /// appear/disappear. Their top-most (in display order) is the scroll anchor.
    /// A reference type mutated in place so recording the anchor on every scroll
    /// crossing never invalidates the body — the same per-scroll churn the
    /// `.equatable()` rows and the non-`@Published` `scrollAnchorID` avoid. Held in
    /// `@State` so it is recreated empty each time the tab (and thus this view) is.
    @State private var visibleRows = VisibleRows()
    /// Guards the one-shot scroll restore. The `FeedView` is torn down and rebuilt
    /// on every tab switch, so this starts false again each time the tab is shown;
    /// restore runs once, then live scroll tracking takes over.
    @State private var hasRestored = false

    /// Mutable set of on-screen row ids. A class (not a `@State Set`) so inserting
    /// or removing an id does not trigger a view update.
    private final class VisibleRows { var ids: Set<String> = [] }

    @ViewBuilder private var backgroundFill: some View {
        if let background { background } else { theme.canvas }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !hasHead, let headerAccessory {
                DetailHeader { headerAccessory }
            }
            timeline
        }
        .background(backgroundFill)
        .background { if registersKeyboardShortcuts { postNavShortcuts } }
        .onChange(of: model.state) { _, _ in
            guard registersKeyboardShortcuts, focusedPostID == nil else { return }
            focusedPostID = FeedThreading.items(model.posts, order: order).first?.id
        }
        .focusedSceneValue(\.postActions, registersKeyboardShortcuts ? focusedPost.map(actions(for:)) : nil)
        // A post arriving while the top is still on screen fires no new onAppear,
        // so check the head again whenever the count grows.
        .onChange(of: model.newArrivals) { _, count in
            if count > 0 { recordScrollAnchor() }
        }
        // Prefetch the focused author's list membership for the right-click
        // "リストに追加" checks, once focus has rested on the post for a moment.
        .task(id: focusedPostID) {
            guard let listMembership, let id = focusedPostID, let authorDID = ATURI.repo(id) else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await listMembership.model.refreshIfStale(actorDID: authorDID)
        }
        .confirmationDialog(
            "この投稿を削除しますか？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { post in
            Button("削除", role: .destructive) {
                pendingDelete = nil
                Task { await model.deletePost(post) }
            }
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("削除した投稿は元に戻せません。")
        }
        .confirmationDialog(
            "リポストを取り消しますか？",
            isPresented: Binding(get: { pendingUnrepost != nil }, set: { if !$0 { pendingUnrepost = nil } }),
            presenting: pendingUnrepost
        ) { post in
            Button("取り消す", role: .destructive) {
                pendingUnrepost = nil
                Task { await model.setRepost(post, on: false) }
            }
            Button("キャンセル", role: .cancel) { pendingUnrepost = nil }
        }
    }

    /// Repost `post`, or ask before undoing an existing repost. Nothing happens
    /// while a repost change for it is still being sent.
    private func repostOrConfirmUndo(_ post: PostDisplay) {
        // The 投稿 menu holds the post as it was when focus last changed.
        guard let post = model.posts.first(where: { $0.id == post.id }), !model.isSendingRepost(post) else { return }
        if post.isReposted {
            pendingUnrepost = post
        } else {
            Task { await model.setRepost(post, on: true) }
        }
    }

    /// Open the post's links in the default browser, at most
    /// `PostDisplay.linkOpenLimit` of them.
    private func openLinks(of post: PostDisplay) {
        let links = post.linksToOpen
        guard !links.isEmpty else {
            toastCenter.show("リンクがありません")
            return
        }
        links.forEach { NSWorkspace.shared.open($0) }
        if post.webLinks.count > links.count {
            toastCenter.show("リンクは最初の\(PostDisplay.linkOpenLimit)件まで開きます")
        }
    }

    /// Whether `post` is one of the signed-in account's own posts: its author DID
    /// (the repo authority in the post URI) equals `currentDID`. Only own posts may
    /// be deleted.
    private func isOwnPost(_ post: PostDisplay) -> Bool {
        guard let currentDID, let repo = ATURI.repo(post.id) else { return false }
        return repo == currentDID
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                if hasHead { head(proxy) } else { newPostsBar(proxy) }
                Group {
                    switch model.state {
                    case .idle, .loading:
                        ScrollView { loadingState }
                    case let .failed(failure):
                        ScrollView { failedState(failure) }
                    case let .loaded(posts):
                        if posts.isEmpty {
                            ScrollView { emptyState }
                        } else {
                            postList(posts, proxy: proxy)
                        }
                    }
                }
            }
            .onChange(of: scrollTick) { _, _ in
                guard let id = focusedPostID else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// Restore the saved scroll position once, when the recreated list first lays
    /// out. Driven from `onGeometryChange` rather than `onAppear` because a
    /// `scrollTo` issued before the list has laid out silently no-ops; a geometry
    /// callback fires after layout. Runs at most once per `FeedView` lifetime, and
    /// only unlocks live anchor tracking afterward so the initial top-down layout
    /// (rows a, b, c appearing first) cannot overwrite the saved anchor before we
    /// scroll to it.
    private func restoreScrollIfNeeded(_ proxy: ScrollViewProxy) {
        guard !hasRestored else { return }
        hasRestored = true
        guard let id = model.scrollAnchorID else { return }
        proxy.scrollTo(id, anchor: .top)
        // The pre-restore top-down layout registered the first rows (a, b, c…) as
        // visible; drop them so the onAppears fired by the jump rebuild the set from
        // the actual restored viewport instead of leaving stale top rows to win the
        // next `topVisibleID`.
        visibleRows.ids.removeAll()
    }

    private var hasHead: Bool { title != nil || searchField != nil }

    /// The design's head: the name, then the 新着 pill, the page's own
    /// controls and the pen.
    private func head(_ proxy: ScrollViewProxy) -> some View {
        PaneHead {
            if let searchField { searchField } else { PaneTitle(title ?? "") }
        } trailing: {
            newPostsPill(proxy)
            if let headerAccessory { headerAccessory }
            if let onCompose { ComposePenButton(action: onCompose) }
        }
    }

    /// The design's "新着 n 件" pill in the head; clicking scrolls up to them.
    @ViewBuilder
    private func newPostsPill(_ proxy: ScrollViewProxy) -> some View {
        let count = model.newArrivals
        if count > 0 {
            Button { showNewPosts(proxy) } label: {
                HStack(spacing: 5) {
                    Icon(.arrowUp, size: 15)
                    Text("新着 \(count) 件").font(.appSize(13, weight: .bold))
                }
                .foregroundStyle(theme.link)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.navSelection, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("新着の投稿へ移動")
        }
    }

    private func showNewPosts(_ proxy: ScrollViewProxy) {
        if let first = FeedThreading.items(model.posts, order: order).first?.id {
            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(first, anchor: .top) }
        }
        model.markHeadSeen()
    }

    /// The prototype's "新着 n 件" bar: shown while posts arrived above what the
    /// viewer last saw at the top (`TimelineViewModel.newArrivals`); clicking
    /// scrolls up to them.
    @ViewBuilder
    private func newPostsBar(_ proxy: ScrollViewProxy) -> some View {
        let count = model.newArrivals
        if count > 0 {
            Button { showNewPosts(proxy) } label: {
                HStack(spacing: 6) {
                    Icon(.arrowUp, size: 13.75)
                    Text("新着 \(count) 件").font(.appSize(12, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.accentTint)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 1) }
        }
    }

    /// Record the top-most visible row as the scroll anchor. Called only from row
    /// `onAppear` (never `onDisappear`): a tab switch tears the list down with a
    /// burst of `onDisappear`s, and recomputing there would rewrite the anchor from
    /// a draining set — down to `nil` once empty — corrupting the value the very
    /// moment it is needed. No-op until the one-shot restore has run, so the saved
    /// anchor survives the rebuild; and never overwrites a good anchor with `nil`.
    private func recordScrollAnchor() {
        guard hasRestored else { return }
        let order = FeedThreading.items(model.posts, order: order).map(\.id)
        if let top = FeedScrollAnchor.topVisibleID(order: order, visible: visibleRows.ids) {
            model.scrollAnchorID = top
        }
        if model.newArrivals > 0, let head = order.first, visibleRows.ids.contains(head) {
            model.markHeadSeen()
        }
    }

    /// The loaded feed. Uses `List` rather than `ScrollView { LazyVStack }`: with a
    /// LazyVStack, rows whose height was first estimated (before the row was actually
    /// measured) keep that stale slot height until a full re-layout — a normal body
    /// re-render (e.g. the per-second `now` tick) does not revisit it — leaving a
    /// blank gap below the row that only collapses on scroll or scene-phase change.
    /// `List` recycles rows. `FeedRowLayout` handles text wrapping onto an
    /// extra line before the table has updated its row height.
    private func postList(_ posts: [PostDisplay], proxy: ScrollViewProxy) -> some View {
        // Same-thread posts are regrouped the way Bluesky's web feed shows them
        // (oldest first within the block, connector line, no divider inside).
        let items = FeedThreading.items(posts, order: order)
        // Each row's predecessor, so a separator can hide next to the selection
        // and a reply right under its parent can drop its "@x への返信".
        let previousByID = Dictionary(
            zip(items.dropFirst().map(\.id), items.map(\.id)), uniquingKeysWith: { first, _ in first }
        )
        return List {
            ForEach(items) { item in
                let post = item.post
                TimelineRowView(
                    post: post, now: now,
                    showsCounts: displaySettings.showsReactionCounts,
                    canDelete: isOwnPost(post),
                    // Only a grouped self-thread may drop the line; in the fetched
                    // order a reply always names its parent.
                    parentIsAbove: order == .threaded
                        && post.replyParent.map { previousByID[item.id] == $0.post.id } ?? false,
                    onImageTap: { urls, index in onImageTap(urls, index) },
                    onSelect: {
                        focusedPostID = post.id
                    },
                    onActivate: { select(post) },
                    onReply: { onReply(post) },
                    onRepost: { Task { await model.toggleRepost(post) } },
                    onQuote: { onQuote(post) },
                    onLike: { Task { await model.toggleLike(post) } },
                    onAvatarTap: {
                        onOpenAuthor(post)
                    },
                    onQuoteTap: { onOpenQuote($0) },
                    onCopyLink: { copyPermalink(post) },
                    onCopyBody: { copyBody(post) },
                    onMute: { onMute(post) },
                    onDelete: { pendingDelete = post }
                )
                // Unchanged rows skip re-rendering: the closures are recreated on
                // every parent update and deliberately left out of `==`.
                .equatable()
                // Clicking a row selects it and shows it in the detail pane, as
                // in the prototype. The tap target sits behind the row so its
                // buttons and links keep their own clicks.
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { select(post) }
                }
                .rowHoverHighlight(isFocused: post.id == focusedPostID)
                .background { FeedRowLayout() }
                .overlay(alignment: .top) {
                    // The design's full-width separator, hidden around the selection.
                    if let previous = previousByID[item.id], post.id != focusedPostID, previous != focusedPostID {
                        Rectangle().fill(theme.divider).frame(height: 1)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .id(post.id)
                .onAppear {
                    visibleRows.ids.insert(post.id)
                    recordScrollAnchor()
                    if post.id == items.last?.id {
                        Task { await model.loadMore() }
                    }
                }
                .onDisappear {
                    visibleRows.ids.remove(post.id)
                }
            }
            if model.isLoadingMore {
                loadMoreFooter
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { _ in
            restoreScrollIfNeeded(proxy)
        }
    }

    private var loadMoreFooter: some View {
        HStack {
            Spacer()
            ProgressView().controlSize(.small)
            Spacer()
        }
        .padding(.vertical, 14)
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text("夜空を眺めています…")
                .font(.app(.callout))
                .foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func failedState(_ failure: LoadFailure) -> some View {
        VStack(spacing: 10) {
            Icon(Self.icon(for: failure.kind), size: 32)
                .foregroundStyle(theme.star)
            Text(failure.title)
                .font(.app(.callout)).foregroundStyle(theme.secondaryText)
            Text(failure.message)
                .font(.app(.caption)).foregroundStyle(theme.tertiaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button("再試行") { Task { await model.load() } }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    /// The icon that best signals each failure kind.
    private static func icon(for kind: LoadFailure.Kind) -> AppIcon {
        switch kind {
        case .offline: return .wifiOff
        case .rateLimited: return .hourglass
        case .server: return .cloudExclamationPoint
        case .unknown: return .triangleExclamationPoint
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Icon(.moonStar, size: 35)
                .foregroundStyle(theme.tertiaryText)
            Text(emptyMessage)
                .font(.app(.callout)).foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func focusAdjacentPost(_ offset: Int) {
        // Navigate the displayed (thread-grouped) order, not the raw page order.
        let ids = FeedThreading.items(model.posts, order: order).map(\.id)
        guard !ids.isEmpty else { return }
        if let id = focusedPostID, let index = ids.firstIndex(of: id) {
            let target = max(0, min(ids.count - 1, index + offset))
            focusedPostID = ids[target]
        } else {
            focusedPostID = ids.first
        }
        // Keyboard movement scrolls the focused post into view; a click does not.
        scrollTick += 1
        if let post = focusedPost {
            onOpenConversation(post)
        }
        if let id = focusedPostID, let index = ids.firstIndex(of: id) {
            prefetchMedia(ofPostsAfter: index, in: ids, step: offset < 0 ? -1 : 1)
        }
        if focusedPostID == ids.last {
            Task { await model.loadMore() }
        }
    }

    /// Decode the next posts' images, in the direction of travel, at the size the
    /// detail pane shows them, so j/k lands on images already in the cache.
    private func prefetchMedia(ofPostsAfter index: Int, in ids: [String], step: Int) {
        prefetchTask?.cancel()
        let upcoming = (1...2).map { index + $0 * step }.filter { ids.indices.contains($0) }.map { ids[$0] }
        let postsByID = Dictionary(model.posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let urls = upcoming.compactMap { postsByID[$0] }.flatMap { $0.images.compactMap(\.fullsizeURL) }
        guard !urls.isEmpty else { return }
        let maxPixel = ConversationView.mediaMaxPointSize * displayScale
        prefetchTask = Task(priority: .utility) {
            // Holding j or k replaces this task before it starts, so passing
            // rows never begin downloads that nothing will show.
            try? await Task.sleep(for: .milliseconds(150))
            for url in urls {
                guard !Task.isCancelled else { return }
                _ = try? await ImageDownsampler.shared.image(for: url, maxPixel: maxPixel)
            }
        }
    }

    /// Select a row and show it in the detail pane (the prototype's single click).
    private func select(_ post: PostDisplay) {
        focusedPostID = post.id
        onOpenConversation(post)
    }

    private func copyPermalink(_ post: PostDisplay) {
        guard let url = PostPermalink.url(for: post) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url.absoluteString, forType: .string)
        toastCenter.show("リンクをコピーしました")
    }

    private func copyBody(_ post: PostDisplay) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(post.copyableBody, forType: .string)
        toastCenter.show("本文をコピーしました")
    }

    private func actions(for post: PostDisplay) -> PostActions {
        PostActions(
            isLiked: post.viewerLikeURI != nil,
            isReposted: post.viewerRepostURI != nil,
            authorDID: ATURI.repo(post.id),
            authorHandle: post.authorHandle,
            listMembership: listMembership,
            isOwn: isOwnPost(post),
            hasBody: !post.body.isEmpty,
            reply: { onReply(post) },
            repost: { repostOrConfirmUndo(post) },
            quote: { onQuote(post) },
            like: { Task { await model.toggleLike(post) } },
            copyLink: { copyPermalink(post) },
            copyBody: { copyBody(post) },
            mute: { onMute(post) },
            openRecord: {
                focusedPostID = post.id
                onOpenRecord(post)
            },
            openInBrowser: {
                if let url = PostPermalink.url(for: post) { NSWorkspace.shared.open(url) }
            }
        )
    }

    /// The post j/k focus currently sits on, if any.
    private var focusedPost: PostDisplay? {
        model.posts.first { $0.id == focusedPostID }
    }

    private var postNavShortcuts: some View {
        ZStack {
            Button("") { focusAdjacentPost(1) }
                .keyboardShortcut("j", modifiers: [])
            Button("") { focusAdjacentPost(-1) }
                .keyboardShortcut("k", modifiers: [])
            Button("") {
                if let post = focusedPost { Task { await model.toggleLike(post) } }
            }
            .keyboardShortcut("f", modifiers: [])
            Button("") { if let post = focusedPost { repostOrConfirmUndo(post) } }
                .keyboardShortcut("r", modifiers: [])
            Button("") { if let post = focusedPost { onQuote(post) } }
                .keyboardShortcut("r", modifiers: .shift)
            Button("") { if let post = focusedPost { openLinks(of: post) } }
                .keyboardShortcut("l", modifiers: [])
            Button("") {
                if let post = focusedPost, post.mediaWarning != nil, post.hasMedia { onRevealMedia(post) }
            }
            .keyboardShortcut("s", modifiers: [])
            Button("") {
                if let post = focusedPost, let url = PostPermalink.url(for: post) {
                    NSWorkspace.shared.open(url)
                }
            }
            .keyboardShortcut("o", modifiers: [])
            if let onCompose {
                Button("") { onCompose() }
                    .keyboardShortcut("n", modifiers: [])
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

/// Tracks the full size SwiftUI lays out for a post, including its actions.
/// Also lets a row span the whole column. SwiftUI's `List` is an `NSTableView`
/// whose single column sits inside half of `intercellSpacing.width` (17pt) on each
/// side, so a row's content, and the selection and hover fill drawn in it, stop
/// 8pt short of the column edges. No `listStyle` removes it (plain keeps 8pt,
/// bordered 6, inset and sidebar 16) and `listRowInsets` only moves content inside
/// the cell. The first row to attach removes that spacing for the whole table.
private struct FeedRowLayout: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Anchor() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Anchor: NSView {
        private weak var row: NSTableRowView?

        override func layout() {
            super.layout()
            // The text may already wrap at the new width while the table
            // still reserves the old height. Only ask AppKit to size the
            // row again when its content has actually outgrown the slot.
            guard let row else { return }
            let available = row.bounds.height
            // Ignore rounding. Reading fittingSize can lay out the cell,
            // so avoid it on the common path where the post already fits.
            guard bounds.height > available + 1, row.fittingSize.height > available + 1 else { return }
            row.invalidateIntrinsicContentSize()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            row = nil
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is NSTableView) {
                if let rowView = view as? NSTableRowView { row = rowView }
                ancestor = view.superview
            }
            guard let table = ancestor as? NSTableView, table.intercellSpacing.width != 0 else { return }
            // Deferred: the table is still inserting this row.
            DispatchQueue.main.async {
                guard table.intercellSpacing.width != 0 else { return }
                table.intercellSpacing.width = 0
                table.sizeLastColumnToFit()
            }
        }
    }
}
