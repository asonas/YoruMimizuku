import AVKit
import Combine
import SwiftUI
import YoruMimizukuKit

/// Carries a timeline click on a video thumbnail to the detail pane, which
/// opens the post and starts its video where the poster was.
@MainActor
final class VideoAutoplay: ObservableObject {
    @Published private(set) var postID: String?

    func request(_ postID: String) { self.postID = postID }

    /// Whether `postID` was asked to play; clears the request when it was.
    func consume(_ postID: String) -> Bool {
        guard self.postID == postID else { return false }
        self.postID = nil
        return true
    }
}

extension EnvironmentValues {
    /// The main window's autoplay channel. Nil outside it, where a video
    /// thumbnail only selects its row.
    @Entry var videoAutoplay: VideoAutoplay?
}

/// A post's video in the detail pane: the poster until clicked, then an AVKit
/// player streaming the embed's HLS playlist in the same place. A timeline
/// click on the video's thumbnail starts it without a second click. An embed
/// without a playlist, or one that fails to play, falls back to
/// `onOpenExternally`.
struct InlineVideoView: View {
    let video: PostVideo
    let postID: String
    let maxWidth: CGFloat
    let onOpenExternally: () -> Void

    @Environment(\.videoAutoplay) private var autoplay
    @State private var player: AVPlayer?
    @State private var failed = false
    /// Reads the master playlist before the player starts; cancelled when the
    /// view goes away, so no player starts unseen.
    @State private var starting: Task<Void, Never>?
    /// The poster's width on screen, which picks the rendition to play.
    @State private var displayWidth: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    private var aspectRatio: CGFloat { CGFloat(video.aspectRatio ?? 16.0 / 9.0) }

    var body: some View {
        content
            .onReceive(autoplay?.$postID.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { _ in
                if autoplay?.consume(postID) == true { play() }
            }
            .onDisappear {
                starting?.cancel()
                player?.pause()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let player {
            PlayerView(player: player)
                .overlay { if failed { failureMessage } }
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onReceive(player.publisher(for: \.currentItem?.status)) { status in
                    if status == .failed { failed = true }
                }
                .accessibilityLabel(video.alt?.isEmpty == false ? "動画: \(video.alt ?? "")" : "動画")
        } else {
            VideoPosterView(video: video, maxWidth: maxWidth, help: "動画を再生", onTap: play)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { displayWidth = $0 }
        }
    }

    private func play() {
        if let player {
            player.play()
            return
        }
        guard let master = video.playlistURL else {
            onOpenExternally()
            return
        }
        guard starting == nil else { return }
        let pixelWidth = Int((displayWidth > 0 ? displayWidth : maxWidth) * displayScale)
        starting = Task {
            let url = await Self.rendition(of: master, forPixelWidth: pixelWidth)
            guard !Task.isCancelled else { return }
            let player = AVPlayer(url: url)
            player.play()
            self.player = player
        }
    }

    /// The rendition that fits `pixelWidth`, or the master playlist itself when
    /// it cannot be read, so AVPlayer picks as it would on its own. Playing one
    /// rendition gives up switching quality with the network, in exchange for
    /// a sharp picture from the first frame.
    private static func rendition(of master: URL, forPixelWidth pixelWidth: Int) async -> URL {
        guard let (data, _) = try? await URLSession.shared.data(from: master),
              let text = String(data: data, encoding: .utf8),
              let variant = HLSVariant.best(in: HLSVariant.parse(text, relativeTo: master), forPixelWidth: pixelWidth)
        else { return master }
        return variant.url
    }

    private var failureMessage: some View {
        VStack(spacing: 12) {
            Text("動画を再生できませんでした")
                .font(.appSize(14, weight: .semibold))
                .foregroundStyle(.white)
            Button("ブラウザで開く", action: onOpenExternally)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.75))
    }
}

private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        view.player = player
    }
}
