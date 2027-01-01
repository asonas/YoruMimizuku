import XCTest
import SwiftUI
import BlueskyCore
import YoruMimizukuKit

final class LinkCardRenderTests: XCTestCase {
    @MainActor
    func testLongFlagsRenderPromptlyThroughBothSources() throws {
        let suiteName = "as.ason.YoruMimizuku.link-card-render-tests"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let theme = ThemeStore(defaults: defaults)
        theme.reset()
        let text = String(repeating: "\u{1F1EF}", count: 30_000)
        let url = URL(string: "https://example.com/post")!
        let html = "<meta property=\"og:title\" content=\"\(text)\"><meta property=\"og:description\" content=\"\(text)\">"
        let ogp = try XCTUnwrap(OGP.parse(html: html, url: url))
        let external = try XCTUnwrap(LinkCard(EmbedExternal(
            uri: url.absoluteString, title: text, description: text, thumb: nil)))
        for (source, card) in [("OGP", ogp), ("external", external)] {
            let start = ProcessInfo.processInfo.systemUptime
            let host = NSHostingView(rootView: LinkCardView(card: card, density: .comfortable)
                .environmentObject(theme)
                .frame(width: 440)
                .fixedSize(horizontal: false, vertical: true)
                .background(theme.background))
            host.frame = NSRect(x: 0, y: 0, width: 440, height: host.fittingSize.height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            var image: NSImage?
            window.appearance?.performAsCurrentDrawingAppearance {
                image = SnapshotRendering.pinnedScaleImage(of: host)
            }
            XCTAssertNotNil(image, source)
            XCTAssertGreaterThan(host.bounds.height, 0, source)
            XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 2, source)
            window.contentView = nil
        }
    }
}
