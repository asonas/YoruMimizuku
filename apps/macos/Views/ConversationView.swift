import SwiftUI
import AppKit
import YoruMimizukuKit

/// The detail pane's 会話 tab, as in the desktop prototype: the ancestors as
/// compact rows (each re-anchors the pane), the anchor post at full size with its
/// media, link card, quote and counts, then the reply tree indented 20pt per
/// level with a connector line and a fold control on replies that have replies.
struct ConversationView: View {
    @ObservedObject var model: ThreadViewModel
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var toastCenter: ToastCenter

    let now: Date
    var onImageTap: ([URL], Int) -> Void
    var onOpenConversation: (PostDisplay) -> Void
    var onOpenAuthor: (PostDisplay) -> Void = { _ in }
    /// Opens the conversation of a tapped quoted post.
    var onOpenQuote: (QuotedPost) -> Void = { _ in }
    /// Opens the reply composer for the anchor.
    var onReply: (PostDisplay) -> Void = { _ in }

    /// Replies whose subtree the reader folded.
    @State private var folded: Set<String> = []

    private static let timeFormatter = RelativeTimeFormatter(style: .japanese)

    /// Images in the anchor decode at this size; the timeline prefetches the
    /// next posts' images at the same size so they come from the cache.
    static let mediaMaxPointSize: CGFloat = 900

    private static let anchorScrollID = "conversation-anchor"

    /// How long a page that already shows its post waits before fetching the
    /// thread, so moving through posts with j/k does not start a fetch per post.
    private static let threadFetchDelay: Duration = .milliseconds(250)

    var body: some View {
        content
            .background(theme.sidebar.ignoresSafeArea())
            // A page shown again while its previous load is still winding down
            // (the pane was left mid-load) starts a fresh load; the model drops
            // the older one's late result.
            .task {
                switch model.state {
                case .idle, .loading:
                    if model.preview != nil {
                        try? await Task.sleep(for: Self.threadFetchDelay)
                        guard !Task.isCancelled else { return }
                        switch model.state {
                        case .idle, .loading: break
                        case .loaded, .failed: return
                        }
                    }
                    await model.load()
                case .loaded, .failed: break
                }
            }
    }

    /// One scroll view for as long as there is a post to show, so the replies
    /// arriving do not rebuild it and lose the reader's place.
    @ViewBuilder
    private var content: some View {
        if let focus = model.focus {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ancestors(of: focus)) { ancestor in
                        compactRow(ancestor, depth: 0, hasReplies: true, help: "この投稿から会話を開く")
                    }
                    anchor(focus).id(Self.anchorScrollID)
                    repliesCaption(focus.replyCount)
                    if case let .loaded(thread) = model.state {
                        replies(thread.replies)
                    } else {
                        repliesStatus
                    }
                }
                .padding(.bottom, 12)
            }
            // A row knows only the direct parent; a deep reply's thread adds the
            // older ancestors above the anchor, which would push the post being
            // read down, so bring the anchor back to the top.
            .onChange(of: ancestors(of: focus).count) { before, after in
                if after > before { proxy.scrollTo(Self.anchorScrollID, anchor: .top) }
            }
            }
        } else {
            stateOnly
        }
    }

    /// Where the replies go while the thread loads, or why they did not.
    @ViewBuilder
    private var repliesStatus: some View {
        if case let .failed(message) = model.state {
            VStack(alignment: .leading, spacing: 6) {
                Text("返信を読み込めませんでした")
                    .font(.app(.callout)).foregroundStyle(theme.secondaryText)
                Text(message)
                    .font(.app(.caption)).foregroundStyle(theme.tertiaryText)
                Button("再試行") { Task { await model.load() } }
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("返信を読み込んでいます…")
                    .font(.app(.caption)).foregroundStyle(theme.tertiaryText)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    /// A page opened without the post in hand (a notification subject, a quoted
    /// post) has nothing to show until the thread arrives.
    @ViewBuilder
    private var stateOnly: some View {
        switch model.state {
        case .idle, .loading, .loaded:
            stateMessage {
                ProgressView().controlSize(.regular)
                Text("会話を読み込んでいます…")
                    .font(.app(.callout)).foregroundStyle(theme.tertiaryText)
            }
        case let .failed(message):
            stateMessage {
                Icon(.triangleExclamationPoint, size: 32.5).foregroundStyle(theme.star)
                Text("会話を読み込めませんでした")
                    .font(.app(.callout)).foregroundStyle(theme.secondaryText)
                Text(message)
                    .font(.app(.caption)).foregroundStyle(theme.tertiaryText)
                    .multilineTextAlignment(.center).frame(maxWidth: 320)
                Button("再試行") { Task { await model.load() } }
                    .buttonStyle(.borderedProminent).tint(theme.accent).padding(.top, 4)
            }
        }
    }

    /// Oldest (thread root) first, so they read down to the anchor.
    private func ancestors(of focus: PostDisplay) -> [PostDisplay] {
        var chain: [PostDisplay] = []
        var current = focus.replyParent?.post
        while let post = current {
            chain.append(post)
            current = post.replyParent?.post
        }
        return chain.reversed()
    }

    // MARK: - Anchor

    private func anchor(_ post: PostDisplay) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button { onOpenAuthor(post) } label: { avatar(post.avatarURL, size: 34) }
                .buttonStyle(.plain)
                .help("@\(post.authorHandle) のページを開く")
            VStack(alignment: .leading, spacing: 8) {
                authorLine(post)
                if !post.body.isEmpty {
                    Text(post.bodyAttributedString)
                        .font(.appSize(14))
                        .lineSpacing(14 * 0.5)
                        .foregroundStyle(theme.bodyText)
                        .tint(theme.link)
                        // No .textSelection here: with link attributes it blanks
                        // links after a relayout (see PostRowView).
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let warning = post.mediaWarning, post.hasMedia {
                    contentWarning(warning)
                }
                if post.mediaWarning == nil || model.revealsMedia {
                    media(post)
                }
                if let card = post.linkCard {
                    LinkCardView(card: card, density: .comfortable)
                } else if !post.hasMedia, post.quote == nil, let url = post.firstLinkURL {
                    LazyLinkCardView(url: url, density: .comfortable)
                }
                if let quote = post.quote {
                    quoteBox(quote)
                }
                stats(post)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 21)
        .padding(.bottom, 14)
        .contextMenu { copyMenu(post) }
    }

    /// Name, handle and time on one line, as on every post in the design.
    private func authorLine(_ post: PostDisplay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(post.authorDisplayName)
                .font(.appSize(15, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            verifiedMark(post)
            if let handle = handleCaption(name: post.authorDisplayName, handle: post.authorHandle) {
                Text(handle)
                    .font(.appSize(13))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(Self.timeFormatter.string(for: post.createdAt, now: now))
                .font(.appSize(13).monospacedDigit())
                .foregroundStyle(theme.tertiaryText)
        }
    }

    /// The design's 「返信 N」 heading between the post and its replies.
    private func repliesCaption(_ count: Int) -> some View {
        HStack(spacing: 12) {
            Text("返信  \(count)")
                .font(.appSize(13, weight: .bold).monospacedDigit())
                .foregroundStyle(theme.tertiaryText)
                .accessibilityLabel("返信 \(count)件")
                .accessibilityAddTraits(.isHeader)
            Rectangle().fill(theme.divider).frame(height: 1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
    }

    private func contentWarning(_ warning: MediaWarning) -> some View {
        HStack(spacing: 8) {
            Text(warning == .graphic ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）")
                .font(.appSize(12.5, weight: .bold))
            Spacer(minLength: 0)
            Button(model.revealsMedia ? "隠す" : "表示する") { model.revealsMedia.toggle() }
        }
        .foregroundStyle(theme.warn)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.warnTint, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func media(_ post: PostDisplay) -> some View {
        let urls = post.images.compactMap(\.fullsizeURL)
        ForEach(Array(post.images.enumerated()), id: \.offset) { index, image in
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    if image.fullsizeURL != nil {
                        onImageTap(urls, post.images.prefix(index).filter { $0.fullsizeURL != nil }.count)
                    }
                } label: {
                    RemoteImage(url: image.fullsizeURL ?? image.thumbURL, maxPointSize: Self.mediaMaxPointSize) { phase in
                        if case let .success(loaded) = phase {
                            loaded.resizable().scaledToFit()
                        } else {
                            theme.avatarPlaceholder.aspectRatio(CGFloat(image.aspectRatio ?? 1.6), contentMode: .fit)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(DesignMetrics.desktopMediaCornerRadius)))
                    .overlay(RoundedRectangle(cornerRadius: CGFloat(DesignMetrics.desktopMediaCornerRadius)).strokeBorder(theme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(image.alt.isEmpty ? "画像 \(index + 1)" : image.alt)
                if !image.alt.isEmpty {
                    Text(image.alt)
                        .font(.appSize(12.5))
                        .foregroundStyle(theme.secondaryText)
                        .textSelection(.enabled)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Rectangle().fill(theme.divider).frame(width: 2) }
                }
            }
        }
        if let video = post.video {
            InlineVideoView(video: video, postID: post.id, maxWidth: 600) {
                if let url = PostPermalink.url(for: post) { NSWorkspace.shared.open(url) }
            }
            .id(post.id)
        }
    }

    /// The prototype's quote box. The media stays behind the quote's own page;
    /// the box only says it has some, and names the warning when it is labeled.
    private func quoteBox(_ quote: QuotedPost) -> some View {
        Button { onOpenQuote(quote) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(quote.authorDisplayName).font(.appSize(13, weight: .semibold)).foregroundStyle(theme.primaryText)
                    if let handle = handleCaption(name: quote.authorDisplayName, handle: quote.authorHandle) {
                        Text(handle).font(.appSize(12)).foregroundStyle(theme.tertiaryText)
                    }
                }
                if !quote.body.isEmpty {
                    Text(quote.body)
                        .font(.appSize(13.5))
                        .foregroundStyle(theme.primaryText)
                        .multilineTextAlignment(.leading)
                }
                if !quote.images.isEmpty || quote.video != nil {
                    Label { Text(quote.heldBackMediaSummary ?? (quote.video != nil ? "動画あり" : "画像 \(quote.images.count) 枚")) } icon: { Image.icon(.image) }
                        .font(.appSize(11.5))
                        .foregroundStyle(theme.tertiaryText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.divider, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("引用元を開く")
    }

    /// The prototype's counts row; the counts double as the actions.
    /// Likes and reposts act on the loaded thread, not the row's copy.
    private var isThreadLoaded: Bool {
        if case .loaded = model.state { return true }
        return false
    }

    private func stats(_ post: PostDisplay) -> some View {
        PostActionRow {
            Button { onReply(post) } label: { stat(.messageCircle, post.replyCount, color: nil, known: post.hasCounts) }
                .help("返信")
                .accessibilityLabel(spoken("返信", post.replyCount, post.hasCounts))
        } repost: {
            Button { Task { await model.toggleRepost(post) } } label: {
                stat(.`repeat`, post.repostCount, color: post.isReposted ? theme.repost : nil, known: post.hasCounts)
            }
            .help(post.isReposted ? "リポストを取り消す" : "リポスト")
            .accessibilityLabel(spoken(post.isReposted ? "リポスト済み" : "リポスト", post.repostCount, post.hasCounts))
            .disabled(!isThreadLoaded)
        } like: {
            Button { Task { await model.toggleLike(post) } } label: {
                stat(post.isLiked ? .heartFilled : .heart, post.likeCount, color: post.isLiked ? theme.like : nil, known: post.hasCounts)
            }
            .help(post.isLiked ? "いいねを取り消す" : "いいね")
            .accessibilityLabel(spoken(post.isLiked ? "いいね済み" : "いいね", post.likeCount, post.hasCounts))
            .disabled(!isThreadLoaded)
        } link: {
            Button { copyPermalink(post) } label: {
                Icon(.link, size: 15).frame(minHeight: 28).contentShape(Rectangle())
            }
            .foregroundStyle(theme.tertiaryText)
            .help("リンクをコピー")
            .accessibilityLabel("リンクをコピー")
        } more: {
            PostMoreMenu { copyMenu(post) }
        }
        .buttonStyle(.plain)
    }

    /// A count shows when it came with the post, 0 included.
    private func stat(_ icon: AppIcon, _ count: Int, color: Color?, known: Bool) -> some View {
        HStack(spacing: 5) {
            Icon(icon, size: 15).foregroundStyle(color ?? theme.tertiaryText)
            if known {
                Text("\(count)").font(.appSize(12, weight: .bold).monospacedDigit()).foregroundStyle(color ?? theme.primaryText)
            }
        }
        .frame(minHeight: 28)
        .contentShape(Rectangle())
    }

    private func spoken(_ name: String, _ count: Int, _ known: Bool) -> String {
        known ? "\(name) \(count)件" : name
    }

    // MARK: - Replies

    /// Returns `AnyView` to break the recursive opaque-type cycle of a
    /// self-calling view builder.
    ///
    /// The lines follow the reply tree, never authorship: a reply hangs off
    /// its parent's rail, which runs down past every row of the parent's
    /// replies until the last one, so siblings never read as parent and
    /// child. `rails` are the levels whose rail passes through these rows.
    private func replies(_ nodes: [ThreadNode], rails: Set<Int> = []) -> AnyView {
        AnyView(
            ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                let isLast = index == nodes.count - 1
                // Level depth-1 is the parent's rail: it goes on below this
                // reply while a later sibling still needs it.
                let through = node.depth > 0 && !isLast ? rails.union([node.depth - 1]) : rails
                compactRow(
                    node.post, depth: node.depth, hasReplies: !node.replies.isEmpty && !folded.contains(node.id),
                    help: "この返信から会話を開く", fold: node.replies.isEmpty ? nil : foldControl(node),
                    rails: through, hangsOffParent: node.depth > 0
                )
                if node.replies.isEmpty, node.post.replyCount > 0 {
                    // Cut at the depth limit: re-anchoring loads the rest.
                    Button("さらに表示") { onOpenConversation(node.post) }
                        .buttonStyle(.plain)
                        .font(.appSize(11.5))
                        .foregroundStyle(theme.accent)
                        .padding(.leading, 20 + CGFloat(node.depth + 1) * 20 + 46)
                        .padding(.bottom, 6)
                } else if !folded.contains(node.id) {
                    replies(node.replies, rails: through)
                }
            }
        )
    }

    private func foldControl(_ node: ThreadNode) -> AnyView {
        let isFolded = folded.contains(node.id)
        return AnyView(
            Button {
                if isFolded { folded.remove(node.id) } else { folded.insert(node.id) }
            } label: {
                HStack(spacing: 3) {
                    Icon(.chevronRight, size: 11.25)
                        .rotationEffect(.degrees(isFolded ? 0 : 90))
                    if isFolded { Text("\(count(node))") }
                }
                .font(.appSize(11.5))
                .foregroundStyle(theme.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFolded ? "返信を表示" : "返信をたたむ")
        )
    }

    private func count(_ node: ThreadNode) -> Int {
        node.replies.reduce(0) { $0 + 1 + count($1) }
    }

    /// A reply (or ancestor) row in the design's shape: a 34pt avatar, then name,
    /// handle and time on one line over the text, inset by depth, with the
    /// connector line running down when it has visible replies.
    private func compactRow(
        _ post: PostDisplay, depth: Int, hasReplies: Bool, help: String, fold: AnyView? = nil,
        rails: Set<Int> = [], hangsOffParent: Bool = false
    ) -> some View {
        Button { onOpenConversation(post) } label: {
            HStack(alignment: .top, spacing: 12) {
                Button { onOpenAuthor(post) } label: { avatar(post.avatarURL, size: 34) }
                    .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 5) {
                    authorLine(post)
                    if !post.body.isEmpty {
                        Text(post.bodyAttributedString)
                            .font(.appSize(14))
                            .foregroundStyle(theme.bodyText)
                            .tint(theme.link)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    compactMedia(post)
                    HStack {
                        if let fold { fold }
                        Spacer(minLength: 0)
                        // Replies are re-anchor targets, so their reactions
                        // wait for the conversation; the … still copies.
                        PostMoreMenu { copyMenu(post) }
                    }
                }
            }
            .padding(.vertical, 14)
            .padding(.trailing, 20)
            .padding(.leading, 20 + CGFloat(depth) * 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                if hasReplies {
                    Rectangle()
                        .fill(theme.divider)
                        .frame(width: 2)
                        .padding(.top, 14 + 34 + 4)
                        .padding(.leading, Self.railX(depth))
                }
                ForEach(rails.sorted(), id: \.self) { level in
                    Rectangle()
                        .fill(theme.divider)
                        .frame(width: 2)
                        .padding(.leading, Self.railX(level))
                }
                if hangsOffParent {
                    // From the parent's rail to this reply's avatar.
                    Path { path in
                        let x = Self.railX(depth - 1) + 1
                        let mid: CGFloat = 14 + 17
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: mid))
                        path.addLine(to: CGPoint(x: 20 + CGFloat(depth) * 20, y: mid))
                    }
                    .stroke(theme.divider, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .rowHoverHighlight()
        .contextMenu { copyMenu(post) }
    }

    /// A reply's (or ancestor's) media in the row: its images in one row, a
    /// video poster, or the warning for labeled media, which the post itself
    /// reveals.
    @ViewBuilder
    private func compactMedia(_ post: PostDisplay) -> some View {
        if let warning = post.mediaWarning, post.hasMedia {
            Text(warning == .graphic ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）")
                .font(.appSize(11.5))
                .foregroundStyle(theme.warn)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.warnTint, in: RoundedRectangle(cornerRadius: 4))
        } else if !post.images.isEmpty {
            PostImageStrip(images: post.images) { index in
                if let open = post.lightboxStart(at: index) { onImageTap(open.urls, open.start) }
            }
            .padding(.vertical, 3)
        } else if let video = post.video {
            Button { onOpenConversation(post) } label: {
                RemoteImage(url: video.thumbURL, maxPointSize: 520) { phase in
                    if case let .success(image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        theme.avatarPlaceholder
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 128)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    Icon(.play, size: 20).foregroundStyle(.white).shadow(radius: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("動画を再生")
            .accessibilityLabel(video.alt?.isEmpty == false ? "動画: \(video.alt ?? "")" : "動画")
            .padding(.vertical, 3)
        }
    }

    /// The x of the rail under a row's avatar at `depth` (its center).
    private static func railX(_ depth: Int) -> CGFloat { 20 + CGFloat(depth) * 20 + 16 }

    // MARK: - Shared parts

    private func avatar(_ url: URL?, size: CGFloat) -> some View {
        RemoteImage(url: url, maxPointSize: size) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFill()
            } else {
                theme.avatarPlaceholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    @ViewBuilder
    private func verifiedMark(_ post: PostDisplay) -> some View {
        if post.authorIsVerified {
            Icon(.badgeCheck, size: 13.75, label: "認証済み")
                .foregroundStyle(theme.proto)
        }
    }

    @ViewBuilder
    private func copyMenu(_ post: PostDisplay) -> some View {
        if !post.body.isEmpty {
            Button("本文をコピー") { copyBody(post) }
        }
        Button("リンクをコピー") { copyPermalink(post) }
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

    private func stateMessage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 10) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 60)
    }
}

