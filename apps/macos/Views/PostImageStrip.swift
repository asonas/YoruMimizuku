import SwiftUI
import YoruMimizukuKit

/// A post's images in one row: up to four in equal widths, the fourth
/// counting the rest. Used for an image-only timeline row and for a reply in
/// a conversation.
struct PostImageStrip: View {
    let images: [PostImage]
    /// Called with the tapped image's index in `images`.
    var onOpen: (Int) -> Void
    @EnvironmentObject private var theme: ThemeStore

    private static let limit = 4

    var body: some View {
        let shown = Array(images.prefix(Self.limit).enumerated())
        HStack(spacing: 5) {
            ForEach(shown, id: \.offset) { index, image in
                let hiddenCount = index == Self.limit - 1 ? images.count - Self.limit : 0
                Button {
                    onOpen(index)
                } label: {
                    RemoteImage(url: image.thumbURL, maxPointSize: 520) { phase in
                        if case let .success(image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            theme.avatarPlaceholder
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.height(count: shown.count))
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
    private static func height(count: Int) -> CGFloat {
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
}

extension PostDisplay {
    /// Where image `index` starts among the images the lightbox gets (those
    /// with a full-size URL), or nil when that image has none.
    func lightboxStart(at index: Int) -> (urls: [URL], start: Int)? {
        guard images.indices.contains(index), images[index].fullsizeURL != nil else { return nil }
        let urls = images.compactMap(\.fullsizeURL)
        return (urls, images.prefix(index).filter { $0.fullsizeURL != nil }.count)
    }
}
