import SwiftUI
import YoruMimizukuKit

/// A profile's メディア tab: the author's posts with an image or a video, one
/// tile per post in three columns. A tile opens its images in the viewer, or
/// its post when it holds a video or labeled media.
struct AuthorMediaGrid: View {
    @ObservedObject var model: TimelineViewModel
    let authorDID: String
    var onImageTap: ([URL], Int) -> Void
    var onOpenConversation: (PostDisplay) -> Void
    @EnvironmentObject private var theme: ThemeStore

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        Group {
            switch model.state {
            case .idle, .loading:
                message { ProgressView().controlSize(.regular) }
            case let .failed(failure):
                message {
                    Text(failure.title).font(.app(.callout)).foregroundStyle(theme.secondaryText)
                    Button("再試行") { Task { await model.load() } }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
                }
            case let .loaded(posts):
                let tiles = AuthorMedia.posts(posts, authorDID: authorDID)
                if tiles.isEmpty {
                    message {
                        Text("表示できるメディアはありません")
                            .font(.app(.callout)).foregroundStyle(theme.tertiaryText)
                    }
                } else {
                    grid(tiles)
                }
            }
        }
        .task {
            if case .idle = model.state { _ = await model.load() }
        }
    }

    private func grid(_ tiles: [PostDisplay]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(tiles) { post in
                    tile(post)
                        .onAppear {
                            if post.id == tiles.last?.id { Task { await model.loadMore() } }
                        }
                }
            }
            .padding(20)
        }
    }

    private func tile(_ post: PostDisplay) -> some View {
        Button { open(post) } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    // The square decides the size; a filled image must not.
                    face(post)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .clipped()
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topTrailing) { mark(post) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(post.mediaWarning == nil ? "開く" : "閲覧注意のメディアです。投稿を開きます。")
        .accessibilityLabel(spoken(post))
    }

    @ViewBuilder
    private func face(_ post: PostDisplay) -> some View {
        if post.mediaWarning != nil {
            // Labeled media stays covered until revealed in the post.
            ZStack {
                theme.avatarPlaceholder
                Text("閲覧注意")
                    .font(.appSize(11))
                    .foregroundStyle(theme.warn)
            }
        } else {
            RemoteImage(url: post.images.first?.thumbURL ?? post.video?.thumbURL, maxPointSize: 200) { phase in
                if case let .success(image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    theme.avatarPlaceholder
                }
            }
        }
    }

    /// Decoration only: what it marks is in the spoken label.
    @ViewBuilder
    private func mark(_ post: PostDisplay) -> some View {
        if post.mediaWarning == nil {
            if post.video != nil {
                badge(.play)
            } else if post.images.count > 1 {
                badge(.copy)
            }
        }
    }

    private func badge(_ icon: AppIcon) -> some View {
        Icon(icon, size: 13)
            .foregroundStyle(.white)
            .padding(4)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
            .padding(6)
            .accessibilityHidden(true)
    }

    private func open(_ post: PostDisplay) {
        let urls = post.images.compactMap(\.fullsizeURL)
        if post.mediaWarning == nil, post.video == nil, !urls.isEmpty {
            onImageTap(urls, 0)
        } else {
            onOpenConversation(post)
        }
    }

    private func spoken(_ post: PostDisplay) -> String {
        if post.mediaWarning != nil { return "閲覧注意のメディア" }
        if let video = post.video {
            return video.alt.map { $0.isEmpty ? "動画" : "動画: \($0)" } ?? "動画"
        }
        let count = post.images.count == 1 ? "画像" : "画像 \(post.images.count) 枚"
        let alt = post.images.first?.alt ?? ""
        return alt.isEmpty ? count : "\(count): \(alt)"
    }

    private func message<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 10) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 60)
    }
}
