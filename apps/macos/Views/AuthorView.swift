import SwiftUI
import YoruMimizukuKit

/// An author page in the detail pane: a profile header (avatar / display name /
/// @handle with a copy menu / bio / counts) above the user's posts. The feed reuses `FeedView`, so infinite
/// scroll and the post action affordances come along unchanged; its j/k keys stay
/// with the timeline column. The follow button sits in the name row; unfollowing asks first. The
/// header loads on appear; the feed is polled only while this page is shown.
struct AuthorView: View {
    let tab: AuthorTab
    @ObservedObject var header: ProfileHeaderViewModel
    @EnvironmentObject private var theme: ThemeStore

    let now: Date
    var onImageTap: ([URL], Int) -> Void
    var onOpenConversation: (PostDisplay) -> Void
    var onOpenAuthor: (PostDisplay) -> Void
    var onReply: (PostDisplay) -> Void = { _ in }
    var onQuote: (PostDisplay) -> Void = { _ in }
    var onOpenQuote: (QuotedPost) -> Void = { _ in }
    var onMute: (PostDisplay) -> Void
    /// The signed-in account's DID, forwarded to the feed so the viewer's own posts
    /// (visible when this is the viewer's own author tab) offer a delete action.
    var currentDID: String? = nil
    /// 投稿 first; each tab keeps its own scroll while the other is shown.
    @State private var showsMedia = false
    @State private var confirmsUnfollow = false

    init(
        tab: AuthorTab,
        now: Date,
        onImageTap: @escaping ([URL], Int) -> Void,
        onOpenConversation: @escaping (PostDisplay) -> Void,
        onOpenAuthor: @escaping (PostDisplay) -> Void,
        onReply: @escaping (PostDisplay) -> Void = { _ in },
        onQuote: @escaping (PostDisplay) -> Void = { _ in },
        onOpenQuote: @escaping (QuotedPost) -> Void = { _ in },
        onMute: @escaping (PostDisplay) -> Void,
        currentDID: String? = nil
    ) {
        self.tab = tab
        self.header = tab.header
        self.now = now
        self.onImageTap = onImageTap
        self.onOpenConversation = onOpenConversation
        self.onOpenAuthor = onOpenAuthor
        self.onReply = onReply
        self.onQuote = onQuote
        self.onOpenQuote = onOpenQuote
        self.onMute = onMute
        self.currentDID = currentDID
    }

    var body: some View {
        VStack(spacing: 0) {
            profileHeader
                // The window's minimum size is measured at a near-zero width,
                // where a long bio wraps per character and grows thousands of
                // points tall; give the header no minimum height so that
                // never sizes the window. It still takes its full height
                // first, being less flexible than the feed.
                .frame(minHeight: 0)
                .layoutPriority(1)
            if let mediaModel = tab.mediaModel {
                tabBar
                ZStack {
                    postsFeed
                        .opacity(showsMedia ? 0 : 1)
                        .allowsHitTesting(!showsMedia)
                        .accessibilityHidden(showsMedia)
                    if showsMedia {
                        AuthorMediaGrid(
                            // A page opened from a mention may carry a handle; the
                            // loaded profile names the DID.
                            model: mediaModel, authorDID: header.profile?.did ?? tab.did,
                            onImageTap: onImageTap, onOpenConversation: onOpenConversation
                        )
                        .background(theme.sidebar)
                    }
                }
            } else {
                postsFeed
            }
        }
        .task { await header.load() }
        .confirmationDialog("フォローを解除しますか？", isPresented: $confirmsUnfollow) {
            Button("解除する", role: .destructive) {
                Task { await header.setFollowing(false) }
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private var postsFeed: some View {
        FeedView(
            model: tab.model, now: now,
            onImageTap: onImageTap,
            onOpenConversation: onOpenConversation,
            onReply: onReply,
            onQuote: onQuote,
            onOpenAuthor: onOpenAuthor,
            onOpenQuote: onOpenQuote,
            currentDID: currentDID,
            onMute: onMute,
            registersKeyboardShortcuts: false,
            background: theme.sidebar
        )
    }

    /// 投稿 and メディア in two halves, the shown one in the accent color over
    /// a line.
    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton("投稿", selected: !showsMedia) { showsMedia = false }
            tabButton("メディア", selected: showsMedia) { showsMedia = true }
        }
        .frame(height: 44)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }

    private func tabButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.appSize(14, weight: .semibold))
                .foregroundStyle(selected ? theme.accent : theme.secondaryText)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if selected { Rectangle().fill(theme.accent).frame(height: 2) }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    /// The desktop design's profile: face, name, handle with the copy menu,
    /// bio, and the follower / following / post counts.
    private var profileHeader: some View {
        let profile = header.profile
        let trimmedName = profile?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedName.flatMap { $0.isEmpty ? nil : $0 }
        let handle = profile?.handle ?? tab.handle
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 14) {
                RemoteImage(url: profile?.avatarURL ?? tab.avatarURL, maxPointSize: 56) { phase in
                    if case let .success(image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        theme.avatarPlaceholder
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text(name ?? "@\(handle)")
                            .font(.appSize(20, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 10)
                        if let following = header.isFollowing {
                            FollowButton(isFollowing: following, isSending: header.isSendingFollow) {
                                if following {
                                    confirmsUnfollow = true
                                } else {
                                    Task { await header.setFollowing(true) }
                                }
                            }
                        }
                    }
                    HStack(spacing: 3) {
                        if let name, let caption = handleCaption(name: name, handle: handle) {
                            Text(caption)
                                .font(.appSize(14))
                                .foregroundStyle(theme.tertiaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        ProfileCopyMenu(profile: profile ?? snapshot)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let bio = profile?.bio, !bio.isEmpty {
                Text(bio)
                    .font(.appSize(14))
                    .lineSpacing(14 * 0.55)
                    .foregroundStyle(theme.bodyText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 23) {
                stat(profile?.followersCount, "フォロワー")
                stat(profile?.followsCount, "フォロー中")
                stat(profile?.postsCount, "投稿")
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }

    /// What the tapped avatar already told us, until the profile loads.
    private var snapshot: AuthorProfile {
        AuthorProfile(did: tab.did, handle: tab.handle, displayName: tab.displayName, avatarURL: tab.avatarURL, bio: nil)
    }

    private func stat(_ count: Int?, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(AuthorProfile.countText(count))
                .font(.appSize(14, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .monospacedDigit()
            Text(label)
                .font(.appSize(12))
                .foregroundStyle(theme.tertiaryText)
        }
    }
}

/// The stacked-pages button beside the handle: a native menu that copies the
/// handle or the DID as plain text. An item whose value is
/// unknown is disabled, so nothing made up is ever copied.
private struct ProfileCopyMenu: View {
    let profile: AuthorProfile
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var toastCenter: ToastCenter

    var body: some View {
        Menu {
            item("ハンドル", value: profile.copyableHandle)
            item("DID", value: profile.did)
        } label: {
            Icon(.copy, size: 15)
                .padding(7)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(theme.tertiaryText)
        .help("コピーする項目を選択")
        .accessibilityLabel("コピーする項目を選択")
    }

    private func item(_ title: String, value: String?) -> some View {
        // Japanese text puts a space after a Latin word such as DID.
        let noun = title.allSatisfy(\.isASCII) ? "\(title) " : title
        return Button {
            guard let value else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            toastCenter.show("\(noun)をコピーしました")
        } label: {
            // One line: a second Text becomes a subtitle line, which leaves
            // the title at the top of a taller item.
            Text(title)
        }
        .disabled(value == nil)
        .accessibilityLabel("\(noun)をコピー")
    }
}
