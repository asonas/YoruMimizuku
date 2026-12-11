import Foundation

/// One rendition listed in an HLS master playlist. AVPlayer starts on the first
/// rendition listed, which video.bsky.app makes the lowest, and a short video
/// often ends before it switches up; picking the rendition for the view's size
/// up front plays it sharp from the start.
public struct HLSVariant: Equatable, Sendable {
    public let width: Int
    public let url: URL

    public init(width: Int, url: URL) {
        self.width = width
        self.url = url
    }

    /// The renditions of a master playlist that state a resolution, with their
    /// URIs resolved against `master`. Empty for a media playlist.
    public static func parse(_ text: String, relativeTo master: URL) -> [HLSVariant] {
        var variants: [HLSVariant] = []
        var pendingWidth: Int?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pendingWidth = width(inStreamInf: line)
            } else if !line.isEmpty, !line.hasPrefix("#"), let width = pendingWidth {
                if let url = URL(string: line, relativeTo: master)?.absoluteURL {
                    variants.append(HLSVariant(width: width, url: url))
                }
                pendingWidth = nil
            }
        }
        return variants
    }

    /// The narrowest rendition at least `pixelWidth` wide, or the widest when
    /// none is wide enough.
    public static func best(in variants: [HLSVariant], forPixelWidth pixelWidth: Int) -> HLSVariant? {
        let byWidth = variants.sorted { $0.width < $1.width }
        return byWidth.first { $0.width >= pixelWidth } ?? byWidth.last
    }

    private static func width(inStreamInf line: String) -> Int? {
        guard let range = line.range(of: "RESOLUTION=") else { return nil }
        let value = line[range.upperBound...].prefix { $0 != "," }
        return value.split(separator: "x").first.flatMap { Int($0) }
    }
}
