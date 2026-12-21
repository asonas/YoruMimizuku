import AppKit
import SwiftUI
import XCTest
import YoruMimizukuKit

final class FeedRowLayoutTests: XCTestCase {
    private struct Loader: TimelineLoading {
        let posts: [PostDisplay]
        func loadPage(cursor: String?) async throws -> TimelinePage {
            TimelinePage(posts: posts, cursor: nil)
        }
    }

    @MainActor
    private func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for child in view.subviews {
            if let table = table(in: child) { return table }
        }
        return nil
    }

    @MainActor
    func testWrappingOneMoreLineKeepsTheActionsAboveTheNextPost() async throws {
        let now = CatalogFixtures.now
        let posts = [String(repeating: "あ", count: 37), "短文"].enumerated().map { index, text in
            PostDisplay(id: "post\(index)", authorDisplayName: "空", authorHandle: "example.test",
                        body: text, createdAt: now)
        }
        let model = TimelineViewModel(loader: Loader(posts: posts))
        await model.load()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "as.ason.YoruMimizuku.feed-layout-tests"))
        let host = NSHostingView(rootView:
            FeedView(model: model, now: now, order: .fetched, onImageTap: { _, _ in }, onOpenConversation: { _ in })
                .environmentObject(ThemeStore(defaults: defaults))
                .environmentObject(DisplaySettingsStore(defaults: defaults))
                .environmentObject(ToastCenter()))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 450),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let list = try XCTUnwrap(table(in: host))
        // Let the list finish removing its default column insets.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        host.layoutSubtreeIfNeeded()
        let wideHeight = list.rect(ofRow: 0).height

        window.setContentSize(NSSize(width: 480, height: 450))
        host.layoutSubtreeIfNeeded()

        // Check the first layout, before scrolling or a post update can remeasure the cell.
        let spaceBeforeNextPost = list.rect(ofRow: 1).minY - list.rect(ofRow: 0).minY
        let cell = try XCTUnwrap(list.view(atColumn: 0, row: 0, makeIfNecessary: false))
        let required = cell.fittingSize.height
        XCTAssertGreaterThan(required, wideHeight)
        XCTAssertGreaterThanOrEqual(spaceBeforeNextPost, required)
    }
}
