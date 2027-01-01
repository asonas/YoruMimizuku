import AppKit
import XCTest
import YoruMimizukuKit

@MainActor
final class AppDelegateTests: XCTestCase {
    func testRequestQuitAllowsParentAndSheetBeforeTerminate() {
        let parent = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        let sheet = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        sheet.isReleasedWhenClosed = false
        parent.beginSheet(sheet)
        defer { parent.endSheet(sheet); sheet.close(); parent.close() }
        XCTAssertTrue(NSApplication.shared.windows.contains { $0 === parent })
        XCTAssertTrue(NSApplication.shared.windows.contains { $0 === sheet })
        parent.preventsApplicationTerminationWhenModal = true
        sheet.preventsApplicationTerminationWhenModal = true
        let delegate = AppDelegate()
        var calls = 0
        delegate.terminate = {
            calls += 1
            XCTAssertFalse(parent.preventsApplicationTerminationWhenModal)
            XCTAssertFalse(sheet.preventsApplicationTerminationWhenModal)
        }
        delegate.requestQuit()
        XCTAssertEqual(calls, 1)
        XCTAssertFalse(parent.preventsApplicationTerminationWhenModal)
        XCTAssertFalse(sheet.preventsApplicationTerminationWhenModal)
    }

    func testRequestQuitCallsTerminateOnceWithoutPendingSave() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        let center = DraftFixtures.center(DraftFixtureStore())
        delegate.quitGuard = QuitGuard(drafts: center)
        var terminations = 0
        delegate.terminate = { terminations += 1 }
        delegate.replyToTermination = { _, _ in XCTFail("No deferred reply expected") }

        XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateNow)
        delegate.requestQuit()
        XCTAssertEqual(terminations, 1)
    }

    func testRequestQuitIsSuppressedUntilContinueEditingReply() async throws {
        let store = DraftFixtureStore()
        await store.setFails(true)
        let center = DraftFixtures.center(store)
        _ = center.drafts(for: DraftFixtures.account).compose(text: "保存できない文章")
        let delegate = AppDelegate()
        var answer: CheckedContinuation<Bool, Never>?
        var questions = 0
        delegate.quitGuard = QuitGuard(drafts: center) { _ in
            questions += 1
            return await withCheckedContinuation { answer = $0 }
        }
        var terminations = 0
        var replies: [Bool] = []
        delegate.terminate = { terminations += 1 }
        delegate.replyToTermination = { _, allowed in replies.append(allowed) }
        let app = NSApplication.shared

        XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateLater)
        // Suppression starts before the asynchronous save or confirmation has run.
        delegate.requestQuit()
        XCTAssertEqual(terminations, 0)
        for _ in 0..<10_000 {
            if answer != nil { break }
            await Task.yield()
        }
        guard let answer else { return XCTFail("Confirmation did not start") }
        for _ in 0..<3 { delegate.requestQuit() }
        XCTAssertEqual(delegate.applicationShouldTerminate(app), .terminateLater)
        XCTAssertEqual(terminations, 0)
        XCTAssertEqual(questions, 1)
        XCTAssertTrue(replies.isEmpty)

        answer.resume(returning: false)
        for _ in 0..<10_000 {
            if !replies.isEmpty { break }
            await Task.yield()
        }
        XCTAssertEqual(replies, [false])
        delegate.requestQuit()
        XCTAssertEqual(terminations, 1)
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(replies, [false])
    }
}
