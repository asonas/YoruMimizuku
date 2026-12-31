import SwiftUI
import YoruMimizukuKit

struct NewPostsButton: View {
    enum Style { case pill, bar }
    @ObservedObject var reading: ReadingState
    var style: Style = .pill
    let accept: () -> Void
    @EnvironmentObject private var theme: ThemeStore

    private var label: String {
        if reading.returnPosition != nil {
            return reading.newCount > 0 ? "読んでいた位置へ（新着 \(reading.newCount) 件）" : "読んでいた位置へ"
        }
        return "新着 \(reading.newCount) 件"
    }

    var body: some View {
        if reading.newCount > 0 || reading.returnPosition != nil {
            if style == .pill {
                helpedButton {
                    HStack(spacing: 5) {
                        if reading.returnPosition == nil { Icon(.arrowUp, size: 15) }
                        ViewThatFits(in: .horizontal) {
                            Text(label).fixedSize()
                            if reading.returnPosition != nil { Text("読んでいた位置へ").fixedSize() }
                        }
                        .font(.appSize(13, weight: .bold)).lineLimit(1)
                    }
                    .foregroundStyle(theme.link)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(theme.navSelection, in: Capsule()).contentShape(Capsule())
                }
                .layoutPriority(1)
                .accessibilityLabel(label)
            } else {
                button {
                    HStack(spacing: 6) {
                        if reading.returnPosition == nil { Icon(.arrowUp, size: 13.75) }
                        Text(label).font(.appSize(12, weight: .semibold)).lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.accentTint).contentShape(Rectangle())
                }
                .overlay(alignment: .bottom) { Rectangle().fill(theme.divider).frame(height: 1) }
            }
        }
    }

    @ViewBuilder private func helpedButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        if reading.returnPosition == nil { button(label: label).help("新着の投稿へ移動") }
        else { button(label: label) }
    }

    private func button<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        Button {
            if reading.returnPosition != nil { reading.returnToPosition() } else { accept() }
        } label: { label() }
        .buttonStyle(.plain)
    }
}

/// A named detail-pane header with optional accent glyph and contextual controls.
struct DetailHeader<Trailing: View>: View {
    @EnvironmentObject private var theme: ThemeStore
    private let title: String?
    private let icon: AppIcon?
    private let trailing: () -> Trailing

    /// Omit the title or glyph when only contextual controls are needed.
    init(_ title: String? = nil, icon: AppIcon? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.icon = icon
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Icon(icon, size: 17.5)
                    .foregroundStyle(theme.accent)
            }
            if let title {
                Text(title)
                    .font(.appSize(14, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.hairline).frame(height: 1)
        }
    }
}

/// A compact icon button styled to match the window chrome (rounded, recessed).
/// Used for refresh / settings / close affordances in headers and the sidebar.
struct ChromeIconButton: View {
    @EnvironmentObject private var theme: ThemeStore
    let icon: AppIcon
    var help: String = ""
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 16)
                .foregroundStyle(theme.secondaryText)
                .frame(width: 30, height: 26)
                .background(theme.surfaceElevated.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The design's 68pt head of the timeline column: the page's name in bold on
/// the left, the page's controls on the right. `leading` replaces the name,
/// as the search field does on 検索.
struct PaneHead<Leading: View, Trailing: View>: View {
    @EnvironmentObject private var theme: ThemeStore
    private let leading: () -> Leading
    private let trailing: () -> Trailing

    init(@ViewBuilder leading: @escaping () -> Leading, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.leading = leading
        self.trailing = trailing
    }

    @Environment(\.paneHeadSidebarToggle) private var sidebarToggle

    var body: some View {
        HStack(spacing: 20) {
            if let sidebarToggle {
                // Room for the traffic lights, which sit over this head while
                // the sidebar is collapsed.
                Spacer().frame(width: 52)
                SidebarToggleButton(action: sidebarToggle)
            }
            leading()
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 24)
        .frame(height: 68)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }
}

extension PaneHead where Leading == PaneTitle {
    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(leading: { PaneTitle(title) }, trailing: trailing)
    }
}

/// A pane head's name.
struct PaneTitle: View {
    @EnvironmentObject private var theme: ThemeStore
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.appSize(20, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .lineLimit(1)
            .truncationMode(.tail)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The design's pen at the right end of the timeline head, which opens the
/// composer for a new post.
struct ComposePenButton: View {
    @EnvironmentObject private var theme: ThemeStore
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(.squarePen, size: 21)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.link)
        .help("新規投稿 (⌘N)")
        .accessibilityLabel("新規投稿")
    }
}

/// The search field that takes the name's place in the head of 検索.
struct PaneSearchField: View {
    @EnvironmentObject private var theme: ThemeStore
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Icon(.search, size: 16)
                .foregroundStyle(theme.tertiaryText)
            TextField("検索", text: $text)
                .textFieldStyle(.plain)
                .font(.appSize(15))
                .foregroundStyle(theme.primaryText)
                .focused(isFocused)
                .onSubmit(onSubmit)
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.divider))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("検索")
    }
}

extension EnvironmentValues {
    /// Set on the timeline column while the sidebar is collapsed: its head
    /// then leaves room for the traffic lights and shows the sidebar toggle.
    @Entry var paneHeadSidebarToggle: (() -> Void)? = nil
}

/// The design's sidebar toggle beside the traffic lights.
struct SidebarToggleButton: View {
    @EnvironmentObject private var theme: ThemeStore
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(.panelLeft, size: 18)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.secondaryText)
        .help("サイドバーを切り替え (⌃⌘S)")
        .accessibilityLabel("サイドバーを切り替え")
    }
}

/// The design's post action row: reply, repost, like and link in equal
/// columns from the left, and the … menu at the right end.
struct PostActionRow<Reply: View, Repost: View, Like: View, Link: View, More: View>: View {
    @ViewBuilder var reply: Reply
    @ViewBuilder var repost: Repost
    @ViewBuilder var like: Like
    @ViewBuilder var link: Link
    @ViewBuilder var more: More

    var body: some View {
        HStack(spacing: 0) {
            reply.frame(maxWidth: .infinity, alignment: .leading)
            repost.frame(maxWidth: .infinity, alignment: .leading)
            like.frame(maxWidth: .infinity, alignment: .leading)
            link.frame(maxWidth: .infinity, alignment: .leading)
            more
        }
    }
}

/// The … at the end of a post's action row: the same commands as the post's
/// right-click menu.
struct PostMoreMenu<Content: View>: View {
    @EnvironmentObject private var theme: ThemeStore
    @ViewBuilder var content: Content

    var body: some View {
        Menu { content } label: {
            Icon(.ellipsis, size: 16)
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(theme.tertiaryText)
        .help("その他の操作")
        .accessibilityLabel("その他の操作")
    }
}
