import XCTest
import SwiftUI
import BlueskyCore
import YoruMimizukuKit

final class LinkCardRenderTests: XCTestCase {
    @MainActor
    func testLongFlagsRenderPromptlyThroughBothSources() throws {
        let (theme, suiteName) = makeTheme()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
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

    @MainActor
    func testCardWithEmptyTitleOpensItsPage() throws {
        let (theme, suiteName) = makeTheme()
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let url = URL(string: "https://example.com/post")!
        let titles = [
            ("empty", ""),
            ("empty after clipping", "e" + String(repeating: "\u{0301}", count: 20_000))
        ]
        for (name, title) in titles {
            let card = try XCTUnwrap(LinkCard(EmbedExternal(
                uri: url.absoluteString, title: title, description: "", thumb: nil)), name)
            var opened: [URL] = []
            let host = NSHostingView(rootView: LinkCardView(card: card, density: .comfortable)
                .environmentObject(theme)
                .environment(\.openURL, OpenURLAction { opened.append($0); return .handled })
                .frame(width: 440)
                .fixedSize(horizontal: false, vertical: true)
                .background(theme.background))
            host.frame = NSRect(x: 0, y: 0, width: 440, height: host.fittingSize.height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
            guard !NSScreen.screens.contains(where: { window.frame.intersects($0.frame) }) else {
                XCTFail("Test window intersects a screen: \(name)")
                return
            }
            // SwiftUI receives clicks only after the window is ordered in.
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            let points = [
                ("title", NSPoint(x: 16, y: host.isFlipped ? 10 : host.bounds.height - 10)),
                ("middle", NSPoint(x: host.bounds.midX, y: host.bounds.midY))
            ]
            for (position, point) in points {
                opened.removeAll()
                let context = "\(name), \(position)"
                let location = host.convert(point, to: nil)
                let deadline = ProcessInfo.processInfo.systemUptime + 5
                var nextPress = ProcessInfo.processInfo.systemUptime
                while opened.isEmpty && ProcessInfo.processInfo.systemUptime < deadline {
                    if ProcessInfo.processInfo.systemUptime >= nextPress {
                        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                            let event = try XCTUnwrap(NSEvent.mouseEvent(
                                with: type, location: location, modifierFlags: [],
                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0), context)
                            window.sendEvent(event)
                        }
                        nextPress = ProcessInfo.processInfo.systemUptime + 0.5
                    }
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                }
                XCTAssertFalse(opened.isEmpty, context)
                XCTAssertTrue(opened.allSatisfy { $0 == card.url }, context)
            }
        }
    }

    @MainActor
    private func makeTheme() -> (ThemeStore, String) {
        let suiteName = "as.ason.YoruMimizuku.link-card-render-tests"
        let defaults = UserDefaults(suiteName: suiteName)!
        let theme = ThemeStore(defaults: defaults)
        theme.reset()
        return (theme, suiteName)
    }
}
