import AppKit
import XCTest
import YoruMimizukuKit

@MainActor
final class QuitGuardTests: XCTestCase {
    func testConfirmationButtonsAndResponsesMatchTheirTitles() {
        let alert = QuitGuard.alert(for: [])
        XCTAssertEqual(alert.messageText, "下書きを保存できませんでした")
        XCTAssertEqual(alert.buttons.map(\.title), ["編集を続ける", "保存せずに終了"])
        XCTAssertEqual(alert.buttons.first?.keyEquivalent, "\r")
        XCTAssertFalse(alert.buttons[0].hasDestructiveAction)
        XCTAssertTrue(alert.buttons[1].hasDestructiveAction)
        for (index, button) in alert.buttons.enumerated() {
            let response = NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + index)
            XCTAssertEqual(QuitGuard.quits(response), button.title == "保存せずに終了", button.title)
        }
        XCTAssertFalse(QuitGuard.quits(.abort))
        XCTAssertFalse(QuitGuard.quits(.cancel))
        XCTAssertFalse(QuitGuard.quits(NSApplication.ModalResponse(rawValue: 1002)))
    }

    func testConfirmationExplainsWhetherAllDraftsHaveSavedVersions() async {
        let center = DraftFixtures.center(DraftFixtureStore())
        let account = center.drafts(for: DraftFixtures.account)
        let saved = account.compose(text: "保存済み")
        _ = await saved.save()
        let unsaved = account.compose(text: "未保存")
        defer { saved.abandon(); unsaved.abandon() }
        XCTAssertEqual(QuitGuard.alert(for: [saved, unsaved]).informativeText,
                       "終了すると、書きかけの投稿は残りません。")
        _ = await unsaved.save()
        XCTAssertEqual(QuitGuard.alert(for: [saved, unsaved]).informativeText,
                       "終了すると、最後に保存した後の変更は残りません。")
    }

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
