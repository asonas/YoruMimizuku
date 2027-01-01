import SwiftUI
import BlueskyCore
import YoruMimizukuKit

/// The sidebar of the desktop design. The new-post button and the home and
/// notifications rows stay at the top and the account bar at the foot; only the
/// pinned feeds, lists and filters between them scroll. When the setting is on
/// and the list leaves room, a night scenery fills the foot of that area.
/// Conversations and authors open in the detail pane.
struct SidebarView: View {
    @ObservedObject var workspace: WorkspaceModel
    var drafts: AccountDrafts
    var onOpenDraft: (UUID) -> Void
    var onDraftFailure: (String) -> Void
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var updateController: UpdateController
    /// Opens the app's native `Settings { }` scene (⌘,'s target); the gear
    /// button below calls this directly instead of toggling a per-window sheet.
    @Environment(\.openSettings) private var openSettings
    @Environment(\.listMembership) private var listMembership
    var accountHandle: String
    var accountAvatarURL: URL?
    /// Shown above the handle at the foot; nil shows the handle alone.
    var accountDisplayName: String? = nil
    /// The active account's DID, used to mark the current row in the switcher.
    var accountDID: String = ""
    /// All stored accounts shown in the switcher menu.
    var accounts: [AccountSummary] = []
    /// Switch the active account to the given DID.
    var onSwitchAccount: (String) -> Void = { _ in }
    /// Start the add-account login flow.
    var onAddAccount: () -> Void = {}
    /// Log out of the current account.
    var onLogout: () -> Void = {}
    /// Whether unread/new badges are shown at all (a notification setting). When
    /// false, every tab badge is suppressed regardless of its count.
    var showsBadges: Bool = true
    /// Unread counts for the pinned tabs, supplied by the owner.
    var homeUnread: Int = 0
    var notificationsUnread: Int = 0
    /// Opens 検索 with its field focused (⌘F).
    var onSearch: () -> Void = {}
    /// Opens the account's own page in the detail pane (the foot's avatar).
    var onOpenOwnProfile: () -> Void = {}
    /// Collapses the sidebar (the button beside the traffic lights).
    var onToggleSidebar: () -> Void = {}
    /// サイドバーに夜景を表示, before checking for room.
    var showsScenery: Bool = false

    /// Drives the create/edit sheet. `.new` opens a blank editor; `.edit` prefills
    /// from an existing filter and preserves its id/createdAt on save.
    private enum EditorRequest: Identifiable {
        case new
        case edit(SavedFilter)

        var id: String {
            switch self {
            case .new: return "new"
            case let .edit(filter): return filter.id.uuidString
            }
        }
    }

    @State private var editorRequest: EditorRequest?
    /// The scrolling list's visible height and its items' natural height, for
    /// `SidebarScenery`.
    @State private var libraryViewportHeight: CGFloat = 0
    @State private var libraryContentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            windowBand
            fixedItems
            library
            accountFooter
        }
        .background {
            theme.sidebar.ignoresSafeArea(.container, edges: .top)
        }
        .sheet(item: $editorRequest) { request in
            editor(for: request).environmentObject(theme)
        }
    }

    @ViewBuilder
    private func editor(for request: EditorRequest) -> some View {
        switch request {
        case .new:
            FilterEditorView(name: "", terms: [], combinator: .and, isEditing: false) { name, terms, combinator in
                workspace.addFilter(name: name, terms: terms, combinator: combinator)
            }
        case let .edit(filter):
            FilterEditorView(name: filter.name, terms: filter.terms, combinator: filter.combinator, isEditing: true) { name, terms, combinator in
                var edited = SavedFilter(id: filter.id, name: name, terms: terms, combinator: combinator, createdAt: filter.createdAt)
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                edited.name = trimmed.isEmpty ? edited.fallbackName : trimmed
                workspace.updateFilter(edited)
            }
        }
    }

    /// The 44pt band the traffic lights sit in, with the sidebar toggle on its
    /// right. Its empty part moves the window.
    private var windowBand: some View {
        HStack {
            Spacer(minLength: 0)
            SidebarToggleButton(action: onToggleSidebar)
        }
        .padding(.trailing, 14)
        .frame(height: 44)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    /// Home, notifications and search. These never scroll. New posts start from
    /// the pen in the timeline's head, as in the design.
    private var fixedItems: some View {
        VStack(alignment: .leading, spacing: 2) {
            SidebarRow(
                icon: .house,
                title: WorkspaceModel.homeTitle,
                isSelected: workspace.selection == .home,
                shortcut: shortcut(for: .home),
                badge: showsBadges ? homeUnread : 0
            ) { workspace.selection = .home }
            SidebarRow(
                icon: .bell,
                title: "通知",
                isSelected: workspace.selection == .notifications,
                shortcut: shortcut(for: .notifications),
                badge: showsBadges ? notificationsUnread : 0
            ) { workspace.selection = .notifications }
            SidebarRow(
                icon: .search,
                title: "検索",
                isSelected: workspace.selection == .search,
                shortcut: "⌘F",
                action: onSearch
            )
            DraftsSidebarRow(drafts: drafts, onOpen: onOpenDraft, onFailure: onDraftFailure)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    /// The pinned feeds, lists and filters: the only part that scrolls. The
    /// scenery is drawn behind it, at its foot, only while the items leave
    /// `SidebarScenery.minimumSpare` free; it takes no room, clicks or focus.
    private var library: some View {
        ScrollView {
            libraryItems
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { libraryContentHeight = $0 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { libraryViewportHeight = $0 }
        .frame(maxHeight: .infinity)
        .background(alignment: .bottom) {
            if SidebarScenery.isVisible(
                enabled: showsScenery,
                viewportHeight: Double(libraryViewportHeight),
                contentHeight: Double(libraryContentHeight)
            ) {
                SidebarSceneryView()
            }
        }
    }

    /// The design's groups: フィード (pinned feeds), リスト (pinned lists) and
    /// フィルター.
    private var libraryItems: some View {
        VStack(alignment: .leading, spacing: 0) {
            if workspace.savedFeeds.contains(where: { $0.kind == .feed }) {
                sectionLabel("フィード")
                savedRows(kind: .feed, icon: .rss)
            }
            if workspace.savedFeeds.contains(where: { $0.kind == .list }) {
                sectionLabel("リスト")
                savedRows(kind: .list, icon: .list)
            }
            filterSection
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    /// "⌘1"… for the tabs the View menu numbers, nil past the ninth.
    private func shortcut(for tab: WorkspaceTab) -> String? {
        workspace.shortcutTabs.firstIndex(of: tab).map { "⌘\($0 + 1)" }
    }

    /// The account's pinned feeds or lists, in pin order. Pins are managed on
    /// the server, so there is no add button here.
    @ViewBuilder
    private func savedRows(kind: SavedFeedSource.Kind, icon: AppIcon) -> some View {
        let sources = workspace.savedFeeds.filter { $0.kind == kind }
        if !sources.isEmpty {
            ForEach(sources) { source in
                SidebarRow(
                    icon: icon,
                    title: source.title,
                    isSelected: workspace.selection == .savedFeed(source.id),
                    shortcut: shortcut(for: .savedFeed(source.id))
                ) { workspace.selection = .savedFeed(source.id) }
                // Only the window account's own curated lists take people.
                .modifier(AuthorDropTarget(isEnabled: source.isCuratedList && source.creatorDID == accountDID) { author in
                    addToList(author, source)
                })
            }
        }
    }

    /// The "フィルター" section: a header with an add button, then one row per
    /// saved filter. Always shown so the user can add the first filter.
    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                sectionLabel("フィルター")
                Spacer(minLength: 0)
                Button { editorRequest = .new } label: {
                    Icon(.plus, size: 15)
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("フィルターを追加")
                .accessibilityLabel("フィルターを追加")
                .padding(.trailing, 6)
            }

            ForEach(workspace.filters) { tab in
                FilterSidebarRow(
                    model: tab.model,
                    title: tab.title,
                    meta: tab.summary,
                    isSelected: workspace.selection == .filter(tab.id),
                    shortcut: shortcut(for: .filter(tab.id)),
                    showsBadges: showsBadges,
                    onClose: { workspace.removeFilter(id: tab.id) },
                    onEdit: {
                        if let saved = workspace.savedFilter(id: tab.id) {
                            editorRequest = .edit(saved)
                        }
                    },
                    onSelect: { workspace.selection = .filter(tab.id) }
                )
                .modifier(AuthorDropTarget(isEnabled: true) { author in addToFilter(author, tab) })
            }
        }
    }

    private func addToList(_ author: DraggedAuthor, _ list: SavedFeedSource) {
        guard let listMembership else { return }
        Task {
            do {
                let wrote = try await listMembership.model.setMembership(author.did, of: list.id, to: true)
                listMembership.notify(wrote
                    ? "@\(author.handle) を「\(list.title)」に追加しました"
                    : "@\(author.handle) はすでに「\(list.title)」にいます")
            } catch {
                listMembership.notify("リストを更新できませんでした")
            }
        }
    }

    private func addToFilter(_ author: DraggedAuthor, _ tab: FilterTab) {
        let message: String
        switch workspace.addAuthor(handle: author.handle, toFilter: tab.id) {
        case .added: message = "@\(author.handle) を「\(tab.title)」に追加しました"
        case .alreadyIncluded: message = "@\(author.handle) はすでに「\(tab.title)」にいます"
        case .wouldMatchNothing: message = "「\(tab.title)」は条件を AND でつなぐため、2 人目は追加できません"
        case nil: return
        }
        listMembership?.notify(message)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.appSize(12, weight: .bold))
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 13)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private var accountFooter: some View {
        HStack(spacing: 10) {
            // Outside the menu: a menu label is drawn flat, which drops the
            // circular clip. The avatar opens the account's own page; the
            // name beside it keeps the account menu.
            Button(action: onOpenOwnProfile) { accountAvatar }
                .buttonStyle(.plain)
                .help("自分のページを開く")
                .accessibilityLabel("自分のページを開く")
            accountMenu
            Spacer(minLength: 4)
            Button { openSettings() } label: {
                Icon(.cog, size: 18)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryText)
            .help("設定")
            .accessibilityLabel("設定")
                .overlay(alignment: .topTrailing) {
                    if updateController.updateAvailable {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 6, height: 6)
                            .offset(x: 2, y: -2)
                    }
                }
        }
        .padding(.horizontal, 17)
        .frame(height: CGFloat(DesignMetrics.desktopAccountBarHeight))
        .overlay(alignment: .top) {
            Rectangle().fill(theme.hairline).frame(height: 1)
        }
    }

    /// The account switcher: the current avatar + handle open a menu listing every
    /// stored account (a checkmark marks the active one), plus "add account" and
    /// "log out". Rendered as a borderless menu so it reads like the old footer.
    private var accountMenu: some View {
        Menu {
            Section("アカウント") {
                ForEach(accounts, id: \.did) { account in
                    Button {
                        onSwitchAccount(account.did)
                    } label: {
                        if account.did == accountDID {
                            Label { Text(accountLabel(account)) } icon: { Image.icon(.check) }
                        } else {
                            Text(accountLabel(account))
                        }
                    }
                }
            }
            Divider()
            Button {
                onAddAccount()
            } label: {
                Label { Text("アカウントを追加…") } icon: { Image.icon(.userPlus) }
            }
            Button(role: .destructive) {
                onLogout()
            } label: {
                Label { Text("ログアウト") } icon: { Image.icon(.logOut) }
            }
        } label: {
            // The design's name over handle, then the switch mark. A profile
            // without a display name shows the handle once, in the name's place.
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    if let name = accountDisplayName {
                        Text(name)
                            .font(.appSize(15, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text("@\(accountHandle)")
                            .font(.appSize(12))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text("@\(accountHandle)")
                            .font(.appSize(14, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 0)
                Icon(.chevronsUpDown, size: 15)
                    .foregroundStyle(theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        // The button style keeps the label's two lines and the switch mark; a
        // borderless menu flattens a label to one line.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("アカウントを切り替え")
        .accessibilityLabel("アカウントを切り替え、\(accountDisplayName.map { "\($0)、" } ?? "")@\(accountHandle)")
    }

    /// The display string for one account row: its handle, or its DID when the
    /// handle is missing.
    private func accountLabel(_ account: AccountSummary) -> String {
        if let handle = account.handle, !handle.isEmpty { return "@\(handle)" }
        return account.did
    }

    private var accountAvatar: some View {
        RemoteImage(url: accountAvatarURL, maxPointSize: 36) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFill()
            } else {
                theme.avatarPlaceholder
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 1))
    }
}

/// The night ridge at the foot of the sidebar, in the version for the current
/// appearance. Decoration only: no clicks, focus or VoiceOver.
private struct SidebarSceneryView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(nsImage: SceneryImages.image(dark: colorScheme == .dark))
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity)
            .frame(height: CGFloat(DesignMetrics.desktopSceneryHeight), alignment: .bottom)
            .clipped()
            // Filling a sidebar wider than the art's 236pt crops the sky's top, so it
            // would start mid-gradient with a visible edge; fade it into the sidebar.
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.4)], startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Loads the bundled scenery SVGs (`design/scenery`) once.
@MainActor
private enum SceneryImages {
    private static var cache: [Bool: NSImage] = [:]
    private final class BundleToken {}

    static func image(dark: Bool) -> NSImage {
        if let cached = cache[dark] { return cached }
        let name = dark ? "ridge-dark" : "ridge-light"
        let url = Bundle(for: BundleToken.self).url(forResource: name, withExtension: "svg", subdirectory: "scenery")
        let image = url.flatMap(NSImage.init(contentsOf:)) ?? NSImage(size: NSSize(width: 236, height: 204))
        cache[dark] = image
        return image
    }
}

/// A sidebar row as in the desktop design: an icon and one line of title, its
/// shortcut on the right, and an unread count in its place when there is one.
/// The selected row has a tinted fill and a bold link-colored title and icon, and
/// is announced as selected. Filter rows add `meta` (the query, as a tooltip) and
/// the edit/delete controls shown on hover.
private struct SidebarRow: View {
    @EnvironmentObject private var theme: ThemeStore
    @State private var isHovered = false

    var icon: AppIcon? = nil
    let title: String
    /// Shown as the row's tooltip (a filter's query).
    var meta: String? = nil
    let isSelected: Bool
    /// "⌘1"…, shown when there is no unread count.
    var shortcut: String? = nil
    var onClose: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    /// Unread/new count, hidden when 0 and while hover shows the edit controls.
    var badge: Int = 0
    var draftCount: Int? = nil
    var isPopoverOpen = false
    let action: () -> Void

    private static let cornerRadius: CGFloat = 9

    private var showsEditControls: Bool { isHovered && (onEdit != nil || onClose != nil) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon {
                    Icon(icon, size: 18)
                        .foregroundStyle(isSelected ? theme.link : theme.secondaryText)
                }

                Text(title)
                    .font(.appSize(15, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(isSelected ? theme.link : theme.bodyText)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                if !showsEditControls {
                    if let draftCount, draftCount > 0 {
                        Text(draftCount > 99 ? "99+" : "\(draftCount)")
                            .font(.appSize(13).monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                    } else if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.appSize(13, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.repost)
                    } else if let shortcut {
                        // Sized to a wide key so the ⌘ lines up down the
                        // column whatever the proportional key's width.
                        ZStack(alignment: .leading) {
                            Text("⌘M").hidden()
                            Text(shortcut)
                        }
                        .font(.appSize(13))
                        .foregroundStyle(theme.secondaryText)
                        .accessibilityHidden(true)
                    }
                }
                trailingControls
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Self.cornerRadius).fill(rowBackground)
            )
            .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .help(meta ?? "")
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.1), value: isHovered)
        .contextMenu {
            if let onEdit {
                Button("編集…") { onEdit() }
            }
            if let onClose {
                Button("削除", role: .destructive) { onClose() }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityRowLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityActions {
            if let onEdit {
                Button("編集") { onEdit() }
            }
            if let onClose {
                Button("削除") { onClose() }
            }
        }
    }

    private var accessibilityRowLabel: String {
        if let draftCount { return draftCount > 0 ? "\(title)、\(draftCount) 件" : title }
        return badge > 0 ? "\(title)、未読 \(badge) 件" : title
    }

    @ViewBuilder
    private var trailingControls: some View {
        if showsEditControls {
            HStack(spacing: 2) {
                if let onEdit {
                    iconButton(.pencil, help: "編集", action: onEdit)
                }
                if let onClose {
                    iconButton(.x, help: "削除", action: onClose)
                }
            }
        }
    }

    private func iconButton(_ icon: AppIcon, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Icon(icon, size: 11)
                .foregroundStyle(theme.secondaryText)
                .padding(4)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var rowBackground: Color {
        if isSelected { return theme.navSelection }
        return isHovered || isPopoverOpen ? theme.rowHover : .clear
    }
}

struct DraftsSidebarRow: View {
    @ObservedObject var drafts: AccountDrafts
    var onOpen: (UUID) -> Void
    var onFailure: (String) -> Void
    @State private var isShown = false
    @State private var now = Date()

    var body: some View {
        SidebarRow(icon: .filePen, title: "下書き", isSelected: false,
                   draftCount: drafts.listing.drafts.count, isPopoverOpen: isShown) {
            if !isShown {
                now = Date()
                Task { await drafts.reload() }
            }
            isShown.toggle()
        }
        .popover(isPresented: $isShown, arrowEdge: .trailing) {
            DraftsPopover(drafts: drafts, now: now, onOpen: { id in
                isShown = false
                onOpen(id)
            }, onFailure: onFailure)
        }
    }
}

/// One filter row that observes its own `TimelineViewModel` so the unread badge
/// updates as the backing feed polls in the background.
private struct FilterSidebarRow: View {
    @ObservedObject var model: TimelineViewModel
    let title: String
    let meta: String
    let isSelected: Bool
    var shortcut: String? = nil
    var showsBadges: Bool = true
    let onClose: () -> Void
    let onEdit: () -> Void
    let onSelect: () -> Void

    var body: some View {
        SidebarRow(
            icon: .listFilter,
            title: title,
            meta: meta,
            isSelected: isSelected,
            shortcut: shortcut,
            onClose: onClose,
            onEdit: onEdit,
            badge: showsBadges ? model.unreadCount : 0,
            action: onSelect
        )
    }
}

/// Accepts a post author dropped on a sidebar row and outlines the row while a
/// drag hovers over it. Disabled rows ignore the drop.
private struct AuthorDropTarget: ViewModifier {
    let isEnabled: Bool
    let onDrop: (DraggedAuthor) -> Void
    @EnvironmentObject private var theme: ThemeStore
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(theme.accent, lineWidth: 2)
                    }
                }
                .dropDestination(for: DraggedAuthor.self) { authors, _ in
                    guard let author = authors.first else { return false }
                    onDrop(author)
                    return true
                } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
