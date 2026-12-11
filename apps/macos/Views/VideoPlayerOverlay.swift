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

            PlayerView(player: player, onCancel: onClose)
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
    let onCancel: () -> Void

    func makeNSView(context: Context) -> CancellablePlayerView {
        let view = CancellablePlayerView()
        view.player = player
        view.onCancel = onCancel
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: CancellablePlayerView, context: Context) {
        view.player = player
        view.onCancel = onCancel
    }
}

/// The overlay's player. It holds the keyboard while open, and AVPlayerView
/// would take Esc before SwiftUI sees it, so Esc is handled here: outside
/// full screen it closes the overlay, in full screen AVKit leaves full screen.
final class CancellablePlayerView: AVPlayerView, @MainActor AVPlayerViewDelegate {
    var onCancel: (() -> Void)?

    /// Whether AVKit's own full-screen player is showing this view.
    private var isFullScreen = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delegate = self
    }

    func playerViewWillEnterFullScreen(_ playerView: AVPlayerView) { isFullScreen = true }
    func playerViewDidExitFullScreen(_ playerView: AVPlayerView) { isFullScreen = false }

    override var acceptsFirstResponder: Bool { true }

    /// Take the keyboard on opening, so Esc and Space reach the player rather
    /// than a search field or list that had focus before.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if !isFullScreen { window?.makeFirstResponder(self) }
    }

    override func cancelOperation(_ sender: Any?) {
        if isFullScreen { super.cancelOperation(sender) } else { onCancel?() }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, !isFullScreen { onCancel?() } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53, !isFullScreen {
            onCancel?()
            return true
        }
        return super.performKeyEquivalent(with: event)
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
