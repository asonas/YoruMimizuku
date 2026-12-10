import AVKit
import SwiftUI
import YoruMimizukuKit

/// A video the window should play: the embed's HLS playlist, and the post's
/// permalink to fall back to when playback fails.
struct VideoPlayback: Identifiable {
    let id = UUID()
    let playlistURL: URL
    let permalink: URL?
}

extension EnvironmentValues {
    /// Plays a post's video over the window. Nil outside the main window, where
    /// a video poster falls back to opening the post in the browser.
    @Entry var playVideo: ((VideoPlayback) -> Void)?
}

/// Full-window overlay that plays a video as soon as it opens, like the image
/// lightbox: Esc, a background click, or the close button dismisses it and stops
/// playback. When the playlist fails to play, it offers the post in the browser.
struct VideoPlayerOverlay: View {
    let playback: VideoPlayback
    let onClose: () -> Void

    @State private var player: AVPlayer
    @State private var failed = false

    init(playback: VideoPlayback, onClose: @escaping () -> Void) {
        self.playback = playback
        self.onClose = onClose
        _player = State(initialValue: AVPlayer(url: playback.playlistURL))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.9)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            PlayerView(player: player)
                .padding(40)
                .overlay { if failed { failureMessage } }

            closeButton
        }
        .onAppear { player.play() }
        .onDisappear { player.pause() }
        .onReceive(player.publisher(for: \.currentItem?.status)) { status in
            if status == .failed { failed = true }
        }
        .onExitCommand { onClose() }
        .transition(.opacity)
    }

    private var failureMessage: some View {
        VStack(spacing: 12) {
            Text("動画を再生できませんでした")
                .font(.appSize(14, weight: .semibold))
                .foregroundStyle(.white)
            if let permalink = playback.permalink {
                Button("ブラウザで開く") {
                    NSWorkspace.shared.open(permalink)
                    onClose()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.75))
    }

    private var closeButton: some View {
        VStack {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Icon(.circleX, size: 28)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(12)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("閉じる")
            }
            Spacer()
        }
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

/// Play `video` over the window, or open `permalink` in the browser when there
/// is no player to hand it to or the embed has no playlist.
@MainActor
func openVideo(_ video: PostVideo, permalink: URL?, using playVideo: ((VideoPlayback) -> Void)?) {
    if let playVideo, let playlistURL = video.playlistURL {
        playVideo(VideoPlayback(playlistURL: playlistURL, permalink: permalink))
    } else if let permalink {
        NSWorkspace.shared.open(permalink)
    }
}
