import SwiftUI
import BlueskyCore
import YoruMimizukuKit

/// The window's right-hand column, as in the desktop design: a 68pt head with
/// the page's name, the conversation's 会話 / レコード switch or the profile's
/// menu, and close;
/// the page; and for a conversation a reply field at the bottom. Empty until
/// something is opened.
struct DetailPaneView: View {
    @ObservedObject var pane: DetailPaneModel
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.listMembership) private var listMembership

    let now: Date
    var onImageTap: ([URL], Int) -> Void
    var onOpenConversation: (PostDisplay) -> Void
    var onOpenAuthor: (PostDisplay) -> Void
    var onOpenQuote: (QuotedPost) -> Void
    var onReply: (PostDisplay, TimelineViewModel) -> Void
    var onQuote: (PostDisplay, TimelineViewModel) -> Void
    var onMute: (PostDisplay) -> Void
    /// Mutes a profile's account, by DID and handle, from the profile's menu.
    var onMuteAuthor: (String, String) -> Void
    /// Opens the reply composer for a conversation's anchor, seeded with `text`.
    var onComposeReply: (PostDisplay, String, ThreadViewModel) -> Void
    /// Sends `text` as a reply to the anchor; returns whether it was posted.
    var sendReply: (PostDisplay, String) async -> Bool
    /// Fetches a post's record as stored (`com.atproto.repo.getRecord`).
    var loadRecord: (String) async throws -> RecordResponse
    var currentDID: String?

    var body: some View {
        VStack(spacing: 0) {
            if let entry = pane.current {
                bar(for: entry)
                Rectangle().fill(theme.divider).frame(height: 1)
                page(for: entry)
                    .frame(maxHeight: .infinity)
                if case let .conversation(conversation) = entry {
                    ReplyField(
                        model: conversation.model,
                        send: { await sendReply($0, $1) },
                        expand: { onComposeReply($0, $1, conversation.model) }
                    )
                    .id(conversation.id)
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.sidebar.ignoresSafeArea())
    }

    private func anchorPost(_ conversation: ConversationTab) -> PostDisplay? {
        conversation.model.focus
    }

    /// The design's pane head: the page's name in bold, then the switch to the
    /// conversation's other tab as plain text or the profile's menu, and close
    /// on the right.
    private func bar(for entry: DetailEntry) -> some View {
        HStack(spacing: 16) {
            Text(title(for: entry))
                .font(.appSize(18, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)

            if case .conversation = entry {
                let other: DetailPaneModel.Tab = pane.tab == .thread ? .record : .thread
                Button { pane.tab = other } label: {
                    Text(other == .thread ? "会話" : "レコード")
                        .font(.app(.callout))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryText)
                .help(other == .thread ? "会話を表示" : "レコードを表示")
            }

            if case let .author(tab) = entry {
                profileMenu(tab)
            }

            Button { pane.close() } label: {
                Icon(.x, size: 20)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryText)
            .help("閉じる")
            .accessibilityLabel("閉じる")
        }
        .padding(.leading, 21)
        .padding(.trailing, 17)
        .frame(height: 68)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    private func title(for entry: DetailEntry) -> String {
        switch entry {
        case .conversation: pane.tab == .thread ? "会話" : "レコード"
        case .author: "プロフィール"
        }
    }

    /// The profile's actions that already exist on its posts: list membership
    /// and, for someone else, mute.
    private func profileMenu(_ tab: AuthorTab) -> some View {
        Menu {
            if let listMembership {
                ListMembershipMenu(context: listMembership, actorDID: tab.did, handle: tab.handle)
            }
            if tab.did != currentDID {
                Divider()
                Button("この人をミュート") { onMuteAuthor(tab.did, tab.handle) }
            }
        } label: {
            Icon(.ellipsis, size: 20)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(theme.secondaryText)
        .help("その他の操作")
        .accessibilityLabel("その他の操作")
        .modifier(ListMembershipPrefetch(context: listMembership, authorDID: tab.did))
    }

    @ViewBuilder
    private func page(for entry: DetailEntry) -> some View {
        switch entry {
        case let .conversation(conversation):
            switch pane.tab {
            case .thread:
                ConversationView(
                    model: conversation.model,
                    now: now,
                    onImageTap: onImageTap,
                    onOpenConversation: onOpenConversation,
                    onOpenAuthor: onOpenAuthor,
                    onOpenQuote: onOpenQuote,
                    onReply: { onComposeReply($0, "", conversation.model) }
                )
                .id(conversation.id)
            case .record:
                RecordView(model: conversation.model, uri: conversation.anchorID, load: loadRecord)
                    .id(conversation.id)
            }
        case let .author(tab):
            AuthorView(
                tab: tab,
                now: now,
                onImageTap: onImageTap,
                onOpenConversation: onOpenConversation,
                onOpenAuthor: onOpenAuthor,
                onReply: { onReply($0, tab.model) },
                onQuote: { onQuote($0, tab.model) },
                onOpenQuote: onOpenQuote,
                onMute: onMute,
                currentDID: currentDID
            )
            .id(tab.id)
        }
    }
}

/// The prototype's レコード tab: who wrote the post and where it lives, then the
/// record exactly as stored in the author's repo.
private struct RecordView: View {
    @ObservedObject var model: ThreadViewModel
    let uri: String
    let load: (String) async throws -> RecordResponse

    private var anchor: PostDisplay? { model.focus }
    @EnvironmentObject private var theme: ThemeStore

    private enum State { case loading, loaded(String), failed }
    @SwiftUI.State private var state: State = .loading

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                    if let handle = anchor?.authorHandle {
                        row("Handle", handle)
                    }
                    if let did = ATURI.repo(uri) {
                        row("DID", did)
                    }
                    row("URI", uri)
                    if let warning = anchor?.mediaWarning {
                        row("Label", warning == .graphic ? "閲覧注意（過激なメディア）" : "閲覧注意（センシティブ）")
                    }
                }
                switch state {
                case .loading:
                    ProgressView().controlSize(.small)
                case let .loaded(json):
                    Text(json)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(theme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                case .failed:
                    Text("レコードを読み込めませんでした")
                        .font(.app(.callout))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .task {
            do {
                state = .loaded(try await load(uri).prettyValue)
            } catch {
                state = .failed
            }
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        GridRow {
            Text(key)
                .font(.appSize(12.5))
                .foregroundStyle(theme.tertiaryText)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .textSelection(.enabled)
        }
    }
}

/// The prototype's reply field under a conversation: return sends a short
/// reply; the button opens the full composer with what was typed. Shown once
/// the thread has loaded, since the reply targets its anchor post.
private struct ReplyField: View {
    @ObservedObject var model: ThreadViewModel
    let send: (PostDisplay, String) async -> Bool
    let expand: (PostDisplay, String) -> Void
    @EnvironmentObject private var theme: ThemeStore
    @State private var text = ""
    @State private var isSending = false

    private var anchor: PostDisplay? { model.focus }

    var body: some View {
        if let anchor { field(anchor) }
    }

    private func field(_ anchor: PostDisplay) -> some View {
        HStack(spacing: 8) {
            TextField("返信", text: $text)
                .textFieldStyle(.roundedBorder)
                .disabled(isSending)
                .onSubmit { submit(anchor) }
                .accessibilityLabel("@\(anchor.authorHandle) に返信")
            Button { expand(anchor, text); text = "" } label: {
                Icon(.expand, size: 15)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(theme.secondaryText)
            .disabled(isSending)
            .help("投稿画面で書く")
            .accessibilityLabel("投稿画面で書く")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(theme.divider).frame(height: 1) }
    }

    private func submit(_ anchor: PostDisplay) {
        // Sent as typed, like the composer; trimming only decides emptiness.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isSending else { return }
        let draft = text
        isSending = true
        Task {
            if await send(anchor, draft) { text = "" }
            isSending = false
        }
    }
}

