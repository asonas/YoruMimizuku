import AppKit
import XCTest
import YoruMimizukuKit

@MainActor
final class QuitGuardTests: XCTestCase {
    func testModalWindowsAllowTerminationWithoutEndingSheet() {
        let parent = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        let sheet = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        sheet.isReleasedWhenClosed = false
        parent.beginSheet(sheet)
        defer { parent.endSheet(sheet); sheet.close(); parent.close() }
        allowTerminationWithSheets([parent, sheet])
        XCTAssertFalse(parent.preventsApplicationTerminationWhenModal)
        XCTAssertFalse(sheet.preventsApplicationTerminationWhenModal)
        XCTAssertNotNil(parent.attachedSheet)
    }

    func testSavedWithoutAsking() async {
        let store = DraftFixtureStore()
        let center = DraftFixtures.center(store)
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "本文")
        var asks = 0
        let guarder = QuitGuard(drafts: center) { _ in asks += 1; return false }
        let allowed = await guarder.mayQuit()
        XCTAssertTrue(allowed)
        XCTAssertEqual(asks, 0)
        XCTAssertEqual(draft.status, .saved)
    }

    func testContinueEditingAsksAgain() async {
        let store = DraftFixtureStore()
        await store.setFails(true)
        let center = DraftFixtures.center(store)
        _ = center.drafts(for: DraftFixtures.account).compose(text: "本文")
        var asks = 0
        let guarder = QuitGuard(drafts: center) { remaining in
            asks += 1
            XCTAssertEqual(remaining.count, 1)
            return false
        }
        let first = await guarder.mayQuit()
        let second = await guarder.mayQuit()
        XCTAssertFalse(first)
        XCTAssertFalse(second)
        XCTAssertEqual(asks, 2)
    }

    func testAbandonDoesNotCachePermission() async {
        let store = DraftFixtureStore()
        await store.setFails(true)
        let center = DraftFixtures.center(store)
        _ = center.drafts(for: DraftFixtures.account).compose(text: "本文")
        var asks = 0
        let guarder = QuitGuard(drafts: center) { _ in asks += 1; return true }
        let first = await guarder.mayQuit()
        let second = await guarder.mayQuit()
        XCTAssertTrue(first)
        XCTAssertTrue(second)
        XCTAssertTrue(guarder.needsSettling)
        XCTAssertEqual(asks, 2)
    }

    func testReentrantQuitDoesNotAskTwice() async {
        let store = DraftFixtureStore()
        await store.setFails(true)
        let center = DraftFixtures.center(store)
        _ = center.drafts(for: DraftFixtures.account).compose(text: "本文")
        var asks = 0
        var continuation: CheckedContinuation<Bool, Never>?
        let guarder = QuitGuard(drafts: center) { _ in
            asks += 1
            return await withCheckedContinuation { continuation = $0 }
        }
        let first = Task { await guarder.mayQuit() }
        while continuation == nil { await Task.yield() }
        let second = await guarder.mayQuit()
        XCTAssertFalse(second)
        XCTAssertEqual(asks, 1)
        continuation?.resume(returning: false)
        let result = await first.value
        XCTAssertFalse(result)
    }
}
