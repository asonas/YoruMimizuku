import AppKit

@MainActor
enum SnapshotRendering {
    private static let renderScale: CGFloat = 2
    /// Draws `view` into an `NSBitmapImageRep` whose pixel dimensions are exactly
    /// `renderScale` times the view's point size, so the captured bitmap is @2x
    /// regardless of the machine's screen backing scale. `NSView`'s own
    /// `bitmapImageRepForCachingDisplay(in:)` would pick up the current screen
    /// scale, which is precisely the environment dependency we are eliminating.
    static func pinnedScaleImage(of view: NSView) -> NSImage? {
        let pointSize = view.bounds.size
        let pixelWidth = Int((pointSize.width * renderScale).rounded())
        let pixelHeight = Int((pointSize.height * renderScale).rounded())
        guard pixelWidth > 0, pixelHeight > 0,
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelWidth,
                pixelsHigh: pixelHeight,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0)
        else { return nil }
        // Setting the rep's point size while its pixel dimensions are 2x makes
        // `cacheDisplay` draw the view at 2x scale into the buffer.
        rep.size = pointSize
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: pointSize)
        image.addRepresentation(rep)
        return image
    }
}
