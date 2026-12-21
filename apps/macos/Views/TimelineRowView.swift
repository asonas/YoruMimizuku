import SwiftUI
import BlueskyCore
import YoruMimizukuKit

/// A post in a timeline list, as in the desktop design: a 42pt avatar beside
/// one column of why-line (repost / reply), header (name, verification check,
/// handle, time), body clamped to four lines, small media thumbnails, tags
/// (sensitive media, quote) and the reaction counts. Full media, link cards and
/// quoted posts are read in the detail pane.
struct TimelineRowView: View, @MainActor Equatable {
    let post: PostDisplay
    let now: Date
    var showsCounts: Bool = true
    var canDelete: Bool = false
    /// The parent is the row right above, so "@x への返信" would repeat it.
    var parentIsAbove: Bool = false
    var onImageTap: ([URL], Int) -> Void = { _, _ in }
    var onSelect: () -> Void = {}
    /// Selects the row and opens it in the detail pane (a click on its text).
    var onActivate: () -> Void = {}
    var onReply: () -> Void = {}
    var onRepost: () -> Void = {}
    var onQuote: () -> Void = {}
    var onLike: () -> Void = {}
    var onAvatarTap: () -> Void = {}
    var onQuoteTap: (QuotedPost) -> Void = { _ in }
    var onCopyLink: () -> Void = {}
    var onCopyBody: () -> Void = {}
    var onMute: () -> Void = {}
    var onDelete: () -> Void = {}

    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.openURL) private var openURL
    /// When a link in the row's text was last followed: the text's tap then
    /// only selects the row, so it does not also open the post over the link.
    @Environment(\.listMembership) private var listMembership
    @Environment(\.videoAutoplay) private var videoAutoplay
    @State private var showRepostOptions = false
    @State private var linkFollowedAt: Date?

    private static let avatarSize = CGFloat(DesignMetrics.desktopAvatarSize)
    private static let timeFormatter = RelativeTimeFormatter(style: .japanese)

    /// Compares the value inputs that change what is drawn (see `PostRowView`):
    /// a post's id keys its immutable content, so only the mutable counts and
    /// viewer state are compared; closures are excluded on purpose.
    static func == (lhs: TimelineRowView, rhs: TimelineRowView) -> Bool {
        lhs.post.id == rhs.post.id
            && lhs.post.replyCount == rhs.post.replyCount
            && lhs.post.repostCount == rhs.post.repostCount
            && lhs.post.likeCount == rhs.post.likeCount
            && lhs.post.viewerLikeURI == rhs.post.viewerLikeURI
            && lhs.post.viewerRepostURI == rhs.post.viewerRepostURI
            && lhs.post.mediaWarning == rhs.post.mediaWarning
            && lhs.post.authorIsVerified == rhs.post.authorIsVerified
            && lhs.post.contextLabel == rhs.post.contextLabel
            && lhs.now == rhs.now
            && lhs.showsCounts == rhs.showsCounts
            && lhs.canDelete == rhs.canDelete
            && lhs.parentIsAbove == rhs.parentIsAbove
    }

    var body: some View {
        HStack(alignment: .top, spacing: CGFloat(DesignMetrics.desktopAvatarGap)) {
            avatar
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    whyLine
                    header
                }
                .simultaneousGesture(TapGesture().onEnded { onActivate() })
                if post.isImageOnly, post.mediaWarning == nil {
                    // Nothing to read beside them: the images take the
                    // row's width under the name.
                    imageStrip
                        .padding(.vertical, 5)
                    reactions
                } else {
                    // Media sits to the right of the text, so a post with an
                    // image takes no more lines than one without.
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            bodyText
                            tags
                            reactions
                        }
                        thumbnails
                    }
                }
            }
        }
        .padding(.horizontal, CGFloat(DesignMetrics.desktopPostHorizontalPadding))
        .padding(.top, 12)
        .padding(.bottom, 10)
        .contextMenu { contextMenu }
        .modifier(ListMembershipPrefetch(context: listMembership, authorDID: ATURI.repo(post.id)))
    }

    private var bodyText: some View {
        Text(post.bodyAttributedString)
            .font(.app(.body))
            .lineSpacing(AppTypography.pointSize(.body) * CGFloat(DesignMetrics.bodyLineSpacingRatio(.comfortable)))
            .foregroundStyle(theme.bodyText)
            .tint(theme.link)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(post.body.isEmpty ? 0 : 1)
            .frame(height: post.body.isEmpty ? 0 : nil)
            // Text takes the click before the row's background does; a
            // simultaneous tap keeps link clicks working and still selects.
            .simultaneousGesture(TapGesture().onEnded { activateUnlessLink() })
            .environment(\.openURL, OpenURLAction { url in
                linkFollowedAt = Date()
                openURL(url)
                return .handled
            })
    }

    /// Wait a turn so a link followed by the same click is recorded first.
    private func activateUnlessLink() {
        DispatchQueue.main.async {
            if let followed = linkFollowedAt, Date().timeIntervalSince(followed) < 0.5 {
                onSelect()
            } else {
                onActivate()
            }
        }
    }

    // MARK: - Parts

    private var avatar: some View {
        Button(action: onAvatarTap) {
            RemoteImage(url: post.avatarURL, maxPointSize: Self.avatarSize) { phase in
                if case let .success(image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    theme.avatarPlaceholder
                }
            }
            .frame(width: Self.avatarSize, height: Self.avatarSize)
            .clipShape(Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(AuthorDragSource(post: post))
        .accessibilityLabel("@\(post.authorHandle) のプロフィール")
        .help("@\(post.authorHandle) のページを開く")
    }

    /// "〜がリポスト" from the feed, then whom a reply answers (a reposted
    /// reply shows both, the repost first).
    @ViewBuilder
    private var whyLine: some View {
        if let context = post.contextLabel {
            whyLabel(context, icon: .`repeat`)
        }
        if !parentIsAbove, let reply = post.replyContext {
            replyLabel(reply)
        }
    }

    /// The design's reply line: read with the row, not a control of its own.
    private func replyLabel(_ reply: ReplyContext) -> some View {
        HStack(spacing: 6) {
            Icon(.cornerUpLeft, size: 14)
                .accessibilityHidden(true)
            Text(reply.text)
                .font(.appSize(12))
                // A long handle gives way first, keeping 「への返信」.
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(theme.tertiaryText)
        .frame(minHeight: 16)
        .padding(.bottom, 1)
    }

    private func whyLabel(_ text: String, icon: AppIcon) -> some View {
        Label { Text(text) } icon: { Icon(icon, size: 13) }
            .font(.appSize(11))
            .foregroundStyle(theme.tertiaryText)
            .lineLimit(1)
            .labelStyle(.titleAndIcon)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(post.authorDisplayName)
                .font(.appSize(13, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            if post.authorIsVerified {
                Icon(.badgeCheck, size: 13.75, label: "認証済み")
                    .foregroundStyle(theme.proto)
            }
            if let handle = handleCaption(name: post.authorDisplayName, handle: post.authorHandle) {
                Text(handle)
                    .font(.appSize(12))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 4)
            Text(Self.timeFormatter.string(for: post.createdAt, now: now))
                .font(.appSize(12).monospacedDigit())
                .foregroundStyle(theme.tertiaryText)
                .help(post.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
    }

    /// Small thumbnails, two to a row; sensitive media is not shown here (its
    /// tag says why).
    @ViewBuilder
    private var thumbnails: some View {
        if post.mediaWarning == nil, !thumbnailTiles.isEmpty {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Array(stride(from: 0, to: thumbnailTiles.count, by: 2)), id: \.self) { start in
                    GridRow {
                        ForEach(thumbnailTiles[start..<min(start + 2, thumbnailTiles.count)], id: \.self) { tile in
                            thumbnailButton(tile)
                        }
                    }
                }
            }
            .padding(.top, 3)
        }
    }

    private enum ThumbnailTile: Hashable {
        case image(Int)
        case video
    }

    /// The images the row shows, then the video.
    private var thumbnailTiles: [ThumbnailTile] {
        post.images.prefix(Self.thumbnailLimit).indices.map(ThumbnailTile.image)
            + (post.video == nil ? [] : [.video])
    }

    @ViewBuilder
    private func thumbnailButton(_ tile: ThumbnailTile) -> some View {
        switch tile {
        case let .image(index):
            let image = post.images[index]
            let hiddenCount = index == Self.thumbnailLimit - 1 ? post.images.count - Self.thumbnailLimit : 0
            Button {
                openImage(at: index)
            } label: {
                thumbnail(image.thumbURL, alt: image.alt.isEmpty ? nil : "ALT")
                    .overlay {
                        if hiddenCount > 0 { moreImagesBadge(hiddenCount) }
                    }
            }
            .buttonStyle(.plain)
            .help(image.alt.isEmpty ? "画像" : image.alt)
            .accessibilityLabel(
                (image.alt.isEmpty ? "画像 \(index + 1)" : image.alt)
                    + (hiddenCount > 0 ? "、ほか \(hiddenCount) 枚" : "")
            )
        case .video:
            if let video = post.video {
                Button {
                    if video.playlistURL != nil { videoAutoplay?.request(post.id) }
                    onActivate()
                } label: {
                    thumbnail(video.thumbURL, alt: nil)
                        .overlay {
                            Icon(.play, size: 15)
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                        }
                }
                .buttonStyle(.plain)
                .help("動画を再生")
                .accessibilityLabel(video.alt?.isEmpty == false ? "動画: \(video.alt ?? "")" : "動画")
            }
        }
    }

    private func openImage(at index: Int) {
        onSelect()
        // Position among the images actually handed over (those with a
        // full-size URL), so a missing or repeated URL does not shift the start.
        let urls = post.images.compactMap(\.fullsizeURL)
        if post.images[index].fullsizeURL != nil {
            let start = post.images.prefix(index).filter { $0.fullsizeURL != nil }.count
            onImageTap(urls, start)
        }
    }

    /// An image-only post's images in one row: up to four in equal widths,
    /// the fourth counting the rest.
    private var imageStrip: some View {
        let shown = Array(post.images.prefix(Self.thumbnailLimit).enumerated())
        return HStack(spacing: 5) {
            ForEach(shown, id: \.offset) { index, image in
                let hiddenCount = index == Self.thumbnailLimit - 1 ? post.images.count - Self.thumbnailLimit : 0
                Button {
                    openImage(at: index)
                } label: {
                    RemoteImage(url: image.thumbURL, maxPointSize: 520) { phase in
                        if case let .success(image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            theme.avatarPlaceholder
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.stripHeight(count: shown.count))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.hairline, lineWidth: 0.5))
                    .overlay {
                        if hiddenCount > 0 {
                            ZStack {
                                Color.black.opacity(0.4)
                                Text("+\(hiddenCount)")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if !image.alt.isEmpty { altBadge }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(image.alt.isEmpty ? "画像" : image.alt)
                .accessibilityLabel(
                    (image.alt.isEmpty ? "画像 \(index + 1)" : image.alt)
                        + (hiddenCount > 0 ? "、ほか \(hiddenCount) 枚" : "")
                )
            }
        }
    }

    /// Fewer images get a little more height, as in the design.
    private static func stripHeight(count: Int) -> CGFloat {
        switch count {
        case 1: 128
        case 2: 120
        case 3: 116
        default: 100
        }
    }

    private var altBadge: some View {
        Text("ALT")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
            .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
            .padding(5)
    }

    /// The row shows this many thumbnails; the last one counts the rest, which
    /// the detail pane and the lightbox show in full.
    private static let thumbnailLimit = 4

    private func moreImagesBadge(_ count: Int) -> some View {
        ZStack {
            Color.black.opacity(0.5)
            Text("+\(count)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .allowsHitTesting(false)
    }

    private func thumbnail(_ url: URL?, alt: String?) -> some View {
        RemoteImage(url: url, maxPointSize: 64) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFill()
            } else {
                theme.avatarPlaceholder
            }
        }
        .frame(width: 64, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(theme.hairline, lineWidth: 0.5))
        .overlay(alignment: .bottomLeading) {
            if let alt {
                Text(alt)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3)
                    .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
                    .padding(3)
            }
        }
    }

    @ViewBuilder
    private var tags: some View {
        if post.mediaWarning != nil || post.quote != nil {
            HStack(spacing: 6) {
                if let warning = post.mediaWarning {
                    tag(warning == .graphic ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）",
                        foreground: theme.warn, background: theme.warnTint)
                        .help("ラベルが付いたメディアです。右の欄で表示できます。")
                }
                if let quote = post.quote {
                    Button {
                        onSelect()
                        onQuoteTap(quote)
                    } label: {
                        HStack(spacing: 4) {
                            Icon(.quote, size: 11.25)
                            Text(quote.authorDisplayName).lineLimit(1)
                        }
                        .font(.appSize(11.5))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 6)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(theme.divider, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("引用元を開く")
                }
            }
            .padding(.top, 3)
        }
    }

    private func tag(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.appSize(11.5))
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
            .background(background, in: RoundedRectangle(cornerRadius: 4))
    }

    private var reactions: some View {
        PostActionRow {
            Button { onSelect(); onReply() } label: {
                reaction(.messageCircle, count: post.replyCount, color: nil)
            }
            .help("返信")
            .accessibilityLabel(spoken("返信", post.replyCount))
        } repost: {
            Button { onSelect(); showRepostOptions = true } label: {
                reaction(.`repeat`, count: post.repostCount, color: post.isReposted ? theme.repost : nil)
            }
            .help(post.isReposted ? "リポストを取り消す / 引用" : "リポスト / 引用")
            .accessibilityLabel(spoken(post.isReposted ? "リポスト済み" : "リポスト", post.repostCount))
            .popover(isPresented: $showRepostOptions, arrowEdge: .bottom) { repostOptions }
        } like: {
            Button { onSelect(); onLike() } label: {
                reaction(post.isLiked ? .heartFilled : .heart, count: post.likeCount, color: post.isLiked ? theme.like : nil)
            }
            .help(post.isLiked ? "いいねを取り消す" : "いいね")
            .accessibilityLabel(spoken(post.isLiked ? "いいね済み" : "いいね", post.likeCount))
        } link: {
            Button { onSelect(); onCopyLink() } label: {
                Icon(.link, size: 14)
                    .foregroundStyle(theme.tertiaryText)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
            }
            .help("リンクをコピー")
            .accessibilityLabel("リンクをコピー")
        } more: {
            PostMoreMenu { contextMenu }
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    /// Counts show when they came with the post, 0 included; a missing count
    /// leaves only the icon. The display setting can hide them all.
    private var showsNumbers: Bool { showsCounts && post.hasCounts }

    /// VoiceOver names the count only where the row shows it.
    private func spoken(_ name: String, _ count: Int) -> String {
        showsNumbers ? "\(name) \(count)件" : name
    }

    private func reaction(_ icon: AppIcon, count: Int, color: Color?) -> some View {
        HStack(spacing: 5) {
            Icon(icon, size: 14)
            if showsNumbers {
                Text("\(count)").font(.appSize(12).monospacedDigit())
            }
        }
        .foregroundStyle(color ?? theme.tertiaryText)
        .frame(minHeight: 28)
        .contentShape(Rectangle())
    }

    private var repostOptions: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                showRepostOptions = false
                onRepost()
            } label: {
                Label { Text(post.isReposted ? "リポストを取り消す" : "リポスト") } icon: { Image.icon(.`repeat`) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            Button {
                showRepostOptions = false
                onQuote()
            } label: {
                Label { Text("引用して投稿") } icon: { Image.icon(.messageQuote) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
        .font(.app(.callout))
        .labelStyle(.titleAndIcon)
        .buttonStyle(.plain)
        .padding(8)
        .frame(width: 200)
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button("返信") { onSelect(); onReply() }
        Button(post.isReposted ? "リポストを取り消す" : "リポスト") { onSelect(); onRepost() }
        Button("引用して投稿") { onSelect(); onQuote() }
        Button(post.isLiked ? "いいねを取り消す" : "いいね") { onSelect(); onLike() }
        Divider()
        if !post.body.isEmpty {
            Button("本文をコピー") { onSelect(); onCopyBody() }
        }
        Button("リンクをコピー") { onSelect(); onCopyLink() }
        Button("ブラウザで開く") {
            onSelect()
            if let url = PostPermalink.url(for: post) { openURL(url) }
        }
        if let listMembership, let authorDID = ATURI.repo(post.id) {
            Divider()
            ListMembershipMenu(context: listMembership, actorDID: authorDID, handle: post.authorHandle)
        }
        if canDelete {
            Divider()
            Button("削除", role: .destructive) { onSelect(); onDelete() }
        } else {
            Button("この人をミュート") { onSelect(); onMute() }
        }
    }
}
