import SwiftUI
import BlueskyCore
import YoruMimizukuKit

/// The notifications tab: a list of likes, reposts, follows, mentions, replies and
/// quotes pulled from `app.bsky.notification.listNotifications`. Each row shows the
/// actor's avatar, what they did (icon + verb), an optional post snippet, and the
/// relative time. Mirrors the home feed's load/empty/failure states.
struct NotificationsView: View {
    @ObservedObject var model: NotificationsViewModel
    @EnvironmentObject private var theme: ThemeStore
    let now: Date
    var onOpenAuthor: (NotificationGroup.Actor) -> Void = { _ in }
    /// Shows a post in the detail pane: the liked or reposted post, or an incoming
    /// reply, mention or quote, given by its URI.
    var onOpenPost: (NotificationGroup, String) -> Void = { _, _ in }
    var onDisplayUnread: (Date) -> Void = { _ in }
    /// Off while the lightbox covers the window, as for `FeedView`: j/k are
    /// window-wide plain-key shortcuts.
    var registersKeyboardShortcuts: Bool = true
    @Environment(\.controlActiveState) private var windowState
    @Environment(\.scenePhase) private var scenePhase

    @State private var scroller = ReadingScroller()
    @State private var focusedID: String?
    /// Bumped only by j/k, so a keyboard move scrolls the row into view and a click does not.
    @State private var scrollTick = 0

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .onAppear {
            model.holdNewItems()
            focusedID = model.reading.focusedID
        }
        .onChange(of: focusedID) { _, id in model.reading.focusedID = id }
        .background(theme.canvas)
        .background { if registersKeyboardShortcuts { navShortcuts } }
    }

    @ViewBuilder
    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                switch model.state {
                case .idle, .loading:
                    loadingState
                case let .failed(message):
                    failedState(message)
                case let .loaded(items):
                    if items.isEmpty { emptyState } else { list(items) }
                }
            }
            .keepsReadingPosition(scroller, reading: model.reading, rowIDs: model.items.map(\.id),
                                  currentRowIDs: { model.items.map(\.id) }, proxy: proxy)
            .onChange(of: scrollTick) { _, _ in
                guard let id = focusedID else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func list(_ items: [NotificationGroup]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                NotificationRowView(
                    item: item, now: now, isFocused: item.id == focusedID,
                    onOpenAuthor: onOpenAuthor,
                    onOpen: { open(item) }
                )
                .readingRow(item.id, in: scroller)
                .id(item.id)
                Divider().overlay(theme.divider)
            }
        }
        .onChange(of: displayedBoundary(items), initial: true) { _, date in
            if let date { onDisplayUnread(date) }
        }
    }

    private func displayedBoundary(_ items: [NotificationGroup]) -> Date? {
        guard scenePhase == .active, windowState == .key, items.contains(where: { !$0.isRead }) else { return nil }
        return items.map(\.latestCreatedAt).max()
    }

    private var navShortcuts: some View {
        ZStack {
            Button("") { focusAdjacent(1) }
                .keyboardShortcut("j", modifiers: [])
            Button("") { focusAdjacent(-1) }
                .keyboardShortcut("k", modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// Move the focus one row and open it, as j/k does in the feed.
    private func focusAdjacent(_ offset: Int) {
        guard case let .loaded(items) = model.state, !items.isEmpty else { return }
        let index = focusedID.flatMap { id in items.firstIndex { $0.id == id } }
        let item = index.map { items[max(0, min(items.count - 1, $0 + offset))] } ?? items[0]
        scrollTick += 1
        open(item)
    }

    /// Focus the row and show its `openTarget` in the detail pane.
    private func open(_ item: NotificationGroup) {
        focusedID = item.id
        switch item.openTarget {
        case let .post(uri): onOpenPost(item, uri)
        case let .author(actor): onOpenAuthor(actor)
        case nil: break
        }
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            Text("通知を読み込んでいます…")
                .font(.app(.callout)).foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }

    private func failedState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Icon(.triangleExclamationPoint, size: 32.5).foregroundStyle(theme.star)
            Text("通知を読み込めませんでした")
                .font(.app(.callout)).foregroundStyle(theme.secondaryText)
            Text(message)
                .font(.app(.caption)).foregroundStyle(theme.tertiaryText)
                .multilineTextAlignment(.center).frame(maxWidth: 320)
            Button("再試行") { Task { await model.load() } }
                .buttonStyle(.borderedProminent).tint(theme.accent).padding(.top, 4)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Icon(.bellOff, size: 35).foregroundStyle(theme.tertiaryText)
            Text("通知はまだありません")
                .font(.app(.callout)).foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }
}

/// One notification row, styled after the Bluesky app. A reason icon leads, followed
/// by a row of the actors' avatars (collapsed) that can expand into a per-actor list
/// with handles via a chevron. Below sits a single summary sentence ("Aliceおよび他2人が
/// あなたの投稿をいいねしました · 1分") and, for likes/reposts, the target post shown as
/// plain grey text. Replies/mentions/quotes show the incoming body. Unread rows carry
/// a faint accent tint. Clicking anywhere outside the avatars and the chevron opens
/// the row.
private struct NotificationRowView: View {
    let item: NotificationGroup
    let now: Date
    /// Whether this row holds the j/k focus.
    var isFocused = false
    var onOpenAuthor: (NotificationGroup.Actor) -> Void = { _ in }
    var onOpen: () -> Void = {}
    @EnvironmentObject private var theme: ThemeStore
    @State private var isExpanded = false
    @State private var isHovered = false

    private let timeFormatter = RelativeTimeFormatter(style: .japanese)

    private var leadName: String {
        guard let actor = item.actors.first else { return "" }
        return actor.displayName.isEmpty ? actor.handle : actor.displayName
    }

    /// Only aggregated groups (more than one actor) offer the expand/collapse toggle.
    private var canExpand: Bool { item.actors.count > 1 }

    private var displayedActors: ArraySlice<NotificationGroup.Actor> { item.actors.prefix(12) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Icon(icon, size: 19)
                .foregroundStyle(iconColor)
                .frame(width: 20)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    if isExpanded { actorList } else { avatarRow }
                    Spacer(minLength: 4)
                    if canExpand { expandToggle }
                }
                summaryLine
                context
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 9)
        .padding(.horizontal, 16)
        // The tap target sits behind the row so the avatars and the chevron keep
        // their own clicks.
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpen)
        }
        .background(background)
        .onHover { isHovered = $0 }
        .accessibilityAction(named: "開く", onOpen)
    }

    /// The focus and hover fills replace the unread tint rather than stacking on it,
    /// so a focused row looks the same whether it is read or not.
    private var background: Color {
        if isFocused { return theme.selection }
        if isHovered { return theme.rowHover }
        return item.isRead ? Color.clear : theme.accent.opacity(0.06)
    }

    /// The Bluesky-style sentence with the lead name in bold and the relative time
    /// folded in as a trailing " · 1分".
    private var summaryLine: some View {
        let summary = item.actionSummary
        let remainder = summary.hasPrefix(leadName) ? String(summary.dropFirst(leadName.count)) : summary
        let time = timeFormatter.string(for: item.latestCreatedAt, now: now)
        return (
            Text(leadName).fontWeight(.semibold).foregroundColor(theme.primaryText)
            + Text(remainder).foregroundColor(theme.primaryText)
            + Text("  ·  \(time)").foregroundColor(theme.tertiaryText)
        )
        .font(.app(.subheadline))
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Collapsed state: a horizontal row of the actors' avatars.
    private var avatarRow: some View {
        HStack(spacing: 3) {
            ForEach(Array(displayedActors.enumerated()), id: \.offset) { _, actor in
                avatarCircle(actor, size: 26)
            }
        }
    }

    /// Expanded state: one row per actor with avatar, display name and handle.
    private var actorList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(item.actors.enumerated()), id: \.offset) { _, actor in
                HStack(spacing: 8) {
                    avatarCircle(actor, size: 24)
                    let name = actor.displayName.isEmpty ? actor.handle : actor.displayName
                    Text(name)
                        .font(.app(.caption, weight: .semibold))
                        .foregroundStyle(theme.primaryText).lineLimit(1)
                    if let handle = handleCaption(name: name, handle: actor.handle) {
                        Text(handle)
                            .font(.app(.caption2)).foregroundStyle(theme.tertiaryText)
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
            }
        }
    }

    private var expandToggle: some View {
        Button { withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() } } label: {
            Icon(isExpanded ? .chevronUp : .chevronDown, size: 15)
                .foregroundStyle(theme.tertiaryText)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isExpanded ? "たたむ" : "すべて表示")
        .accessibilityLabel(isExpanded ? "通知した人を折りたたむ" : "通知した人をすべて表示")
    }

    /// The post this notification is about: a plain grey snippet of the target post for
    /// likes/reposts, or the incoming body for replies/mentions/quotes.
    @ViewBuilder
    private var context: some View {
        switch item.reason {
        case .like, .repost:
            if let text = item.subjectText, !text.isEmpty {
                subjectSnippet(text)
            } else if item.subjectImageURL != nil {
                subjectSnippet("")
            }
        default:
            if let text = item.text, !text.isEmpty {
                Text(text)
                    .font(.app(.callout)).foregroundStyle(theme.secondaryText)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The liked/reposted post, rendered as plain grey text (no bordered box) to mirror
    /// the Bluesky app. An image-only post falls back to a small thumbnail.
    private func subjectSnippet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let imageURL = item.subjectImageURL {
                RemoteImage(url: imageURL, maxPointSize: 32) { phase in
                    if case let .success(image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        theme.avatarPlaceholder
                    }
                }
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            if !text.isEmpty {
                Text(text)
                    .font(.app(.subheadline)).foregroundStyle(theme.tertiaryText)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The thumbnail alone has no text for VoiceOver to read.
        .accessibilityLabel(text.isEmpty ? "画像" : text)
    }

    private func avatarCircle(_ actor: NotificationGroup.Actor, size: CGFloat) -> some View {
        Button {
            onOpenAuthor(actor)
        } label: {
            RemoteImage(url: actor.avatarURL, maxPointSize: size) { phase in
                if case let .success(image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    theme.avatarPlaceholder
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("@\(actor.handle) のプロフィール")
        .help("@\(actor.handle) のページを開く")
    }

    private var icon: AppIcon {
        switch item.reason {
        case .like: return .heartFilled
        case .repost: return .`repeat`
        case .follow: return .userPlus
        case .mention: return .atSign
        case .reply: return .reply
        case .quote: return .messageQuote
        case .other: return .bell
        }
    }

    private var iconColor: Color {
        switch item.reason {
        case .like: return theme.like
        case .repost: return theme.repost
        default: return theme.secondaryText
        }
    }
}
