import AppKit
import SwiftUI
import XCTest
import YoruMimizukuKit

@MainActor
final class ComposerDraftEscapeTests: XCTestCase {
    func testExternalAltUpdatesInactiveField() async throws {
        let (draft, _, window, _, host) = try editingFixture(alt: true)
        defer { window.close(); draft.abandon() }
        window.makeFirstResponder(nil)
        let field = try XCTUnwrap(DraftFixtures.descendants(host, of: AltTextField.Field.self).first)
        draft.composer.images[0].alt = "外から更新"
        try await waitForAltUpdate(host) { field.currentEditor() == nil && field.stringValue == "外から更新" }
        XCTAssertFalse(window.isVisible)
    }

    func testExternalAltUpdatesActiveEditorWithoutIntermediateBindingWrites() async throws {
        let (draft, _, window, editor, host) = try editingFixture(alt: true)
        defer { window.close(); draft.abandon() }
        var values: [String] = []
        let observation = draft.composer.$images.sink { values.append($0[0].alt) }
        defer { observation.cancel() }
        draft.composer.images[0].alt = "外から更新"
        try await waitForAltUpdate(host) { editor.string == "外から更新" }
        XCTAssertEqual(draft.composer.images[0].alt, "外から更新")
        XCTAssertTrue(values.dropFirst().allSatisfy { $0 == "外から更新" }, "Unexpected binding writes: \(values)")
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.insertText("続き", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitForAltUpdate(host) { draft.composer.images[0].alt == "外から更新続き" }
    }

    func testExternalAltUpdatePreservesMarkedTextUntilCommit() async throws {
        let (draft, _, window, editor, host) = try editingFixture(alt: true)
        defer { window.close(); draft.abandon() }
        editor.setMarkedText("変換中", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        let field = try XCTUnwrap(DraftFixtures.descendants(host, of: AltTextField.Field.self).first)
        let coordinator = try XCTUnwrap(field.delegate as? AltTextField.Coordinator)
        // A sentinel on the coordinator's value proves updateNSView refreshed it.
        coordinator.parent.font = .systemFont(ofSize: 1)
        draft.composer.images[0].alt = "外から更新"
        try await waitForAltUpdate(host) { coordinator.parent.font.pointSize == AppTypography.pointSize(.body) }
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.string, "変換中")
        editor.insertText("確定", replacementRange: editor.markedRange())
        try await waitForAltUpdate(host) { draft.composer.images[0].alt == "確定" }
        XCTAssertEqual(editor.string, "確定")
    }

    func testEditingSecondImageAltSurvivesRemovingFirstImage() async throws {
        let (draft, _, window, _, host) = try editingFixture(alt: true)
        defer { window.close(); draft.abandon() }
        let fields = DraftFixtures.descendants(host, of: AltTextField.Field.self)
        let second = try XCTUnwrap(fields.dropFirst().first)
        let id = draft.composer.images[1].id
        window.makeFirstResponder(second)
        second.selectText(nil)
        let editor = try XCTUnwrap(second.currentEditor() as? NSTextView)
        editor.insertText("残る画像", replacementRange: NSRange(location: NSNotFound, length: 0))
        let coordinator = try XCTUnwrap(second.delegate as? AltTextField.Coordinator)
        coordinator.parent.font = .systemFont(ofSize: 1)
        draft.composer.images.removeFirst()
        try await waitForAltUpdate(host) {
            let remaining = DraftFixtures.descendants(host, of: AltTextField.Field.self)
            guard remaining.count == 1, remaining[0] === second,
                  let coordinator = second.delegate as? AltTextField.Coordinator else { return false }
            return coordinator.parent.font.pointSize == AppTypography.pointSize(.body) && draft.composer.images.first?.id == id
        }
        XCTAssertTrue(second.currentEditor() === editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.insertText("続き", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await waitForAltUpdate(host) { draft.composer.images.first?.alt == "残る画像続き" }
        XCTAssertEqual(draft.composer.images.count, 1)
    }

    private func waitForAltUpdate(_ host: NSView, until condition: () -> Bool) async throws {
        for _ in 0..<10_000 {
            host.layoutSubtreeIfNeeded()
            host.window?.displayIfNeeded()
            CATransaction.flush()
            if condition() { return }
            await Task.yield()
        }
        XCTFail("AltTextField did not reach the expected state")
        throw CocoaError(.userCancelled)
    }

    func testUndoRedoBodyAndAltMatchVisibleAndSavedText() async throws {
        for alt in [false, true] {
            let (draft, store, window, editor, _) = try editingFixture(alt: alt)
            defer { window.close(); draft.abandon() }
            XCTAssertEqual(editor.inlinePredictionType, .no)
            let undo = try XCTUnwrap(editor.undoManager)
            // Otherwise everything typed in one event is one step.
            undo.groupsByEvent = false
            for text in ["一", "二"] {
                editor.breakUndoCoalescing()
                undo.beginUndoGrouping()
                editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                undo.endUndoGrouping()
            }
            let value: (SavedDraft) -> String = { alt ? ($0.images.first?.alt ?? "") : $0.text }
            _ = try await savedIMERecord(draft, store: store) { value($0) == "一二" }
            undo.undo()
            XCTAssertEqual(editor.string, "一")
            XCTAssertEqual(alt ? draft.composer.images[0].alt : draft.composer.text, editor.string)
            _ = try await savedIMERecord(draft, store: store) { value($0) == "一" }
            undo.redo()
            XCTAssertEqual(editor.string, "一二")
            XCTAssertEqual(alt ? draft.composer.images[0].alt : draft.composer.text, editor.string)
            _ = try await savedIMERecord(draft, store: store) { value($0) == "一二" }
        }
    }

    func testMarkedAltSubmissionFailureKeepsCompositionAndSendsVisibleAlt() async throws {
        let submitter = FailingAltSubmitter()
        let (draft, _, window, editor, _) = try editingFixture(alt: true, submitter: submitter)
        defer { window.close(); draft.abandon() }
        editor.setMarkedText("変換中", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        await draft.submit()
        let sent = await submitter.sent
        XCTAssertEqual(sent?.images.first?.alt, "変換中")
        XCTAssertTrue(editor.hasMarkedText())
        editor.setMarkedText("続き", selectedRange: NSRange(location: 2, length: 0), replacementRange: editor.markedRange())
        XCTAssertEqual(editor.string, "続き")
        XCTAssertEqual(draft.composer.images[0].alt, "続き")
    }

    func testAltEscapeReturnAndFocusTransferPreserveText() async throws {
        let (draft, store, window, editor, host) = try editingFixture(alt: true)
        defer { window.close(); draft.abandon() }
        let fields = DraftFixtures.descendants(host, of: AltTextField.Field.self)
        let first = try XCTUnwrap(fields.first)
        let coordinator = try XCTUnwrap(first.delegate as? AltTextField.Coordinator)
        var closes = 0
        coordinator.parent.onCancel = { closes += 1 }
        editor.setMarkedText("変換中", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(closes, 0)
        XCTAssertTrue(editor.hasMarkedText())
        let second = try XCTUnwrap(fields.dropFirst().first)
        window.makeFirstResponder(second)
        second.selectText(nil)
        _ = try await savedIMERecord(draft, store: store) { $0.images[0].alt == "変換中" }
        window.makeFirstResponder(first)
        first.selectText(nil)
        let current = try XCTUnwrap(first.currentEditor() as? NSTextView)
        current.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        // Return selects the whole text.
        current.setSelectedRange(NSRange(location: current.string.utf16.count, length: 0))
        current.insertText("後", replacementRange: NSRange(location: NSNotFound, length: 0))
        _ = try await savedIMERecord(draft, store: store) { $0.images[0].alt == "変換中後" }
        // A new SwiftUI update may replace the coordinator's parent value.
        let activeCoordinator = try XCTUnwrap(first.delegate as? AltTextField.Coordinator)
        activeCoordinator.parent.onCancel = { closes += 1 }
        current.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(closes, 1)
    }

    private func editingFixture(alt: Bool, submitter: any PostSubmitting = DraftFixtureSubmitter()) throws
        -> (ComposerDraft, DraftFixtureStore, NSWindow, NSTextView, NSHostingView<AnyView>) {
        let store = DraftFixtureStore()
        let center = DraftCenter(store: store, wait: { _ in }, makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: DraftFixtures.account).compose()
        if alt {
            draft.composer.images = [ComposeImage(data: Data([1]), mimeType: "image/png"), ComposeImage(data: Data([2]), mimeType: "image/png")]
        }
        let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460)
        let editor: NSTextView
        if alt {
            let field = try XCTUnwrap(DraftFixtures.descendants(host, of: AltTextField.Field.self).first)
            window.makeFirstResponder(field)
            field.selectText(nil)
            editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        } else {
            editor = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
        }
        return (draft, store, window, editor, host)
    }

    func testMarkedBodyAutosavesVisibleTextAndCommitsWithoutDuplication() async throws {
        for initial in ["前の文", ""] {
            let store = DraftFixtureStore()
            let center = DraftCenter(store: store, wait: { _ in }, makeSubmitter: { _ in DraftFixtureSubmitter() })
            let draft = center.drafts(for: DraftFixtures.account).compose(text: initial)
            let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460)
            defer { window.close(); draft.abandon() }
            let editor = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            editor.setMarkedText("未確定", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            _ = try await savedIMERecord(draft, store: store) { $0.text == initial + "未確定" }
            XCTAssertTrue(editor.hasMarkedText())
            XCTAssertEqual(editor.inlinePredictionType, .no)
            editor.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: editor.markedRange())
            XCTAssertEqual(draft.composer.text, initial)
            editor.setMarkedText("未確定", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            editor.insertText("確定", replacementRange: editor.markedRange())
            _ = try await savedIMERecord(draft, store: store) { $0.text == initial + "確定" }
            XCTAssertFalse(editor.hasMarkedText())
            XCTAssertFalse(window.isVisible)
        }
    }

    func testMarkedAltAutosavesWithoutInterruptingFieldEditorOrOtherImage() async throws {
        for video in [false, true] {
            let store = DraftFixtureStore()
            let center = DraftCenter(store: store, wait: { _ in }, makeSubmitter: { _ in DraftFixtureSubmitter() })
            let draft = center.drafts(for: DraftFixtures.account).compose()
            if video { draft.composer.video = ComposeVideo(data: Data([1]), mimeType: "video/mp4", filename: "clip.mp4") }
            else {
                draft.composer.images = [ComposeImage(data: Data([1]), mimeType: "image/png"),
                                         ComposeImage(data: Data([2]), mimeType: "image/png", alt: "別の画像")]
            }
            let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460)
            defer { window.close(); draft.abandon() }
            let fields = DraftFixtures.descendants(host, of: NSTextField.self).filter(\.isEditable)
            let field = try XCTUnwrap(fields.first)
            XCTAssertEqual(field.font?.pointSize, AppTypography.pointSize(.body))
            window.makeFirstResponder(field)
            field.selectText(nil)
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            XCTAssertTrue(editor.isFieldEditor)
            editor.setMarkedText("未確定", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            let marked = try await savedIMERecord(draft, store: store) { (video ? $0.video?.alt : $0.images.first?.alt) == "未確定" }
            XCTAssertTrue(editor.hasMarkedText())
            XCTAssertEqual(editor.inlinePredictionType, .no)
            XCTAssertEqual(video ? draft.composer.video?.alt : draft.composer.images.first?.alt, "未確定")
            if !video { XCTAssertEqual(marked.images[1].alt, "別の画像") }
            editor.insertText("確定", replacementRange: editor.markedRange())
            let committed = try await savedIMERecord(draft, store: store) { (video ? $0.video?.alt : $0.images.first?.alt) == "確定" }
            XCTAssertFalse(editor.hasMarkedText())
            if !video { XCTAssertEqual(committed.images[1].alt, "別の画像") }
            XCTAssertFalse(window.isVisible)
            XCTAssertFalse(window.isKeyWindow)
        }
    }

    private func savedIMERecord(_ draft: ComposerDraft, store: DraftFixtureStore,
                                matching predicate: (SavedDraft) -> Bool) async throws -> SavedDraft {
        for _ in 0..<10_000 {
            if let record = await store.records[draft.id], predicate(record), draft.status == .saved { return record }
            await Task.yield()
        }
        XCTFail("Visible marked text was not autosaved")
        throw CocoaError(.userCancelled)
    }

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
        let (window, host) = DraftFixtures.window(ComposerView(draft: draft) { closed = true }, width: 460, outsideDisplays: true)
        defer {
            for sheet in window.sheets { window.endSheet(sheet) }
            window.close()
        }
        let editor = try XCTUnwrap(DraftFixtures.descendants(host, of: AttachingTextView.self).first)
        window.makeFirstResponder(editor)
        editor.cancelOperation(nil)
        for _ in 0..<50 {
            if closed || draft.status == .failed { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(closed, !fails)
        if fails {
            for _ in 0..<250 {
                if !window.sheets.isEmpty { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(window.sheets.isEmpty)
        }
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertFalse(window.sheets.contains { $0.isKeyWindow })
        for testWindow in [window] + window.sheets {
            XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(testWindow.frame) })
        }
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

private actor FailingAltSubmitter: PostSubmitting {
    private(set) var sent: PostDraft?
    func submit(_ draft: PostDraft) async throws -> PostResult {
        sent = draft
        throw CocoaError(.fileWriteUnknown)
    }
}
