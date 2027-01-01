import AppKit
import SwiftUI
import XCTest
import YoruMimizukuKit

@MainActor
final class ComposerDraftEscapeTests: XCTestCase {
    func testHostedEditorUsesUpdatedCancelCallback() async throws {
        var first = 0
        var second = 0
        func view(_ cancel: @escaping () -> Void) -> AnyView {
            AnyView(ComposerTextView(text: .constant("本文"), isDropTargeted: .constant(false),
                                     font: .systemFont(ofSize: 15), onAttachImages: { _ in }, onCancel: cancel)
                .frame(width: 300, height: 120))
        }
        let host = NSHostingView(rootView: view { first += 1 })
        host.frame = NSRect(x: 0, y: 0, width: 300, height: 120)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
        editor.cancelOperation(nil)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(second, 0)
        host.rootView = view { second += 1 }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        // Let the representable receive SwiftUI's update without replacing its native view.
        for _ in 0..<10 { await Task.yield(); host.layoutSubtreeIfNeeded() }
        let updated = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
        XCTAssertTrue(updated === editor)
        updated.cancelOperation(nil)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(second, 1)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
    }

    func testEscapeSavesAndCloses() async throws {
        try await escape(fails: false)
    }

    func testEscapeKeepsEditorOnSaveFailure() async throws {
        try await escape(fails: true)
    }

    private func escape(fails: Bool) async throws {
        let store = DraftFixtureStore()
        await store.setFails(fails)
        let center = DraftFixtures.center(store)
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "書きかけ")
        var closed = false
        let (window, host) = DraftFixtures.window(ComposerView(draft: draft) { closed = true }, width: 460)
        defer { window.close() }
        let editor = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
        window.makeFirstResponder(editor)
        editor.cancelOperation(nil)
        for _ in 0..<50 {
            if closed || draft.status == .failed { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(closed, !fails)
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertFalse(window.sheets.contains { $0.isKeyWindow })
        if fails { XCTAssertEqual(draft.status, .failed) }
        else {
            let saves = await store.saveCount()
            XCTAssertEqual(saves, 1)
        }
    }

    func testMarkedTextEscapeDoesNotClose() {
        let editor = AttachingTextView()
        var closes = 0
        editor.onCancel = { closes += 1 }
        editor.setMarkedText("入力", selectedRange: NSRange(location: 2, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.cancelOperation(nil)
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(closes, 0)
        editor.unmarkText()
        editor.cancelOperation(nil)
        XCTAssertEqual(closes, 1)
    }
}
