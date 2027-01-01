import XCTest
@testable import YoruMimizukuKit

@MainActor
final class DraftSequenceTests: XCTestCase {
    private enum Event: Int, CaseIterable, CustomStringConvertible {
        case type, clear, breakStore, repairStore, autosave, close, quit
        case postSuccess, postFailure, discard, openFirst, switchAccount
        case clearDuringFailedPost

        var description: String {
            ["type", "clear", "breakStore", "repairStore", "autosave", "close", "quit",
             "postSuccess", "postFailure", "discard", "openFirst", "switchAccount", "clearDuringFailedPost"][rawValue]
        }
    }

    func testEverySequenceThroughLengthFour() async throws {
        let events = Event.allCases
        let combinations = events.count * events.count * events.count * events.count
        XCTAssertEqual(combinations, 28_561)
        let completed = try await withThrowingTaskGroup(of: Int.self) { group in
            var next = 0
            var total = 0
            for first in 0..<min(4, events.count) {
                group.addTask { try await Self.runSequences(first: first) }
                next += 1
            }
            while let count = try await group.next() {
                total += count
                if next < events.count {
                    let first = next
                    group.addTask { try await Self.runSequences(first: first) }
                    next += 1
                }
            }
            return total
        }
        XCTAssertEqual(completed, combinations)
    }

    private static func runSequences(first: Int) async throws -> Int {
        let events = Event.allCases
        let suffixes = events.count * events.count * events.count
        var completed = 0
        for suffix in 0..<suffixes {
            let scenario = Scenario()
            var digits = suffix
            var sequence = [events[first]]
            for _ in 0..<3 {
                sequence.append(events[digits % events.count])
                digits /= events.count
            }
            var prefix: [Event] = []
            let context = "Sequence: \(sequence)"
            for event in sequence {
                prefix.append(event)
                do {
                    try await scenario.step(event, context: "\(context), step: \(prefix.count)")
                } catch {
                    XCTFail("Sequence: \(sequence), prefix: \(prefix), error: \(error)")
                    throw error
                }
            }
            await scenario.finish()
            completed += 1
        }
        return completed
    }

    @MainActor
    private final class Scenario {
        private struct Retained {
            var account: String
            var text: String
        }

        let store = DraftTestStore()
        let a = DraftTestSubmitter()
        let b = DraftTestSubmitter()
        let clock = DraftTestClock()
        var center: DraftCenter!
        var account = "a"
        var screens: [String: ComposerDraft] = [:]
        private var expected: [UUID: Retained] = [:]
        var posted: Set<UUID> = []
        var leftBehind: Set<UUID> = []
        var discarded: Set<UUID> = []
        var broken = false
        var serial = 0

        init() { rebuild() }

        func rebuild() {
            let a = a
            let b = b
            let clock = clock
            center = DraftCenter(store: store, now: { Date(timeIntervalSince1970: 123) },
                                 wait: { try await clock.sleep($0) },
                                 makeSubmitter: { $0 == "a" ? a : b })
        }

        func screen() -> ComposerDraft {
            if let draft = screens[account] { return draft }
            let draft = center.drafts(for: account).compose()
            screens[account] = draft
            return draft
        }

        func step(_ event: Event, context: String) async throws {
            switch event {
            case .clearDuringFailedPost:
                if let draft = screens[account], draft.composer.canSubmit {
                    let before = draft.composer.text
                    let submitter = account == "a" ? a : b
                    await submitter.setFails(true)
                    await submitter.hold()
                    let posting = Task { await draft.submit() }
                    do {
                        try await draftEventually { await submitter.isSubmitting() }
                    } catch {
                        await submitter.release()
                        await posting.value
                        throw error
                    }
                    draft.composer.text = ""
                    _ = await draft.save()
                    await submitter.release()
                    await posting.value
                    XCTAssertEqual(draft.composer.text, before, context)
                }
            case .type:
                let draft = screen()
                serial += 1
                draft.composer.text += "\(account):\(serial);"
                expected[draft.id] = Retained(account: account, text: draft.composer.text)
            case .clear:
                let draft = screen()
                draft.composer.text = ""
                expected[draft.id] = Retained(account: account, text: "")
            case .breakStore:
                broken = true
                await store.setBroken(true)
            case .repairStore:
                broken = false
                await store.setBroken(false)
            case .autosave:
                // Let the scheduled debounce tasks reach the injected clock, then release them.
                for _ in 0..<4 { await Task.yield() }
                await clock.advance()
                for _ in 0..<4 { await Task.yield() }
            case .close:
                if let draft = screens[account] {
                    let before = draft.composer.text
                    if await draft.close() {
                        let saved = await store.snapshot()
                        if !before.isEmpty { XCTAssertEqual(saved[draft.id]?.text, before, context) }
                        screens[account] = nil
                    } else {
                        XCTAssertEqual(draft.composer.text, before, context)
                        XCTAssertTrue(center.drafts(for: account).openIDs.contains(draft.id), context)
                    }
                }
            case .quit:
                let before = screens.mapValues { $0.composer.text }
                if await center.settle().isEmpty {
                    let saved = await store.snapshot()
                    for draft in screens.values where !draft.composer.text.isEmpty {
                        XCTAssertEqual(saved[draft.id]?.text, draft.composer.text, context)
                    }
                    for draft in screens.values { draft.abandon() }
                    screens.removeAll()
                    center = nil
                    rebuild()
                } else {
                    XCTAssertEqual(screens.mapValues { $0.composer.text }, before, context)
                    for draft in screens.values {
                        XCTAssertTrue(center.drafts(for: draft.account).openIDs.contains(draft.id), context)
                    }
                }
            case .postSuccess, .postFailure:
                if let draft = screens[account], draft.composer.canSubmit {
                    let submitter = account == "a" ? a : b
                    await submitter.setFails(event == .postFailure)
                    await draft.submit()
                    if event == .postSuccess {
                        posted.insert(draft.id)
                        let saved = await store.snapshot()
                        if saved[draft.id] != nil { leftBehind.insert(draft.id) }
                        screens[account] = nil
                    } else {
                        XCTAssertEqual(draft.composer.text, expected[draft.id]?.text, context)
                    }
                }
            case .discard:
                if let draft = screens[account] {
                    let before = draft.composer.text
                    if await draft.discard() {
                        discarded.insert(draft.id)
                        screens[account] = nil
                    } else { XCTAssertEqual(draft.composer.text, before, context) }
                }
            case .openFirst:
                if screens[account] == nil {
                    do {
                        let listing = try await store.list(account: account)
                        if let id = listing.drafts.first?.id { screens[account] = try await center.drafts(for: account).open(id) }
                    } catch { XCTAssertTrue(broken, context) }
                }
            case .switchAccount:
                account = account == "a" ? "b" : "a"
            }
            await check(context)
        }

        func check(_ context: String) async {
            let savedScreens = screens.values.filter { $0.status == .saved }
            let saved = await store.snapshot()
            for draft in savedScreens {
                XCTAssertEqual(saved[draft.id]?.text, draft.composer.text, context)
                XCTAssertEqual(saved[draft.id]?.account, draft.account, context)
            }
            for (id, retained) in expected where !discarded.contains(id) && !posted.contains(id) && !retained.text.isEmpty {
                let visible = screens[retained.account]
                let inScreen = visible?.id == id && visible?.composer.text == retained.text
                let onDisk = saved[id]?.account == retained.account && saved[id]?.text == retained.text
                XCTAssertTrue(inScreen || onDisk, "Lost draft: \(context)")
            }
            // A failed deletion after successful posting intentionally leaves a recoverable draft.
            if !broken {
                for id in posted.subtracting(leftBehind) { XCTAssertNil(saved[id], context) }
            }
            for id in discarded { XCTAssertNil(saved[id], context) }
            if !broken {
                for account in ["a", "b"] {
                    await center.drafts(for: account).reload()
                    let listing = center.drafts(for: account).listing
                    let listedRecords = await store.snapshot()
                    for summary in listing.drafts { XCTAssertEqual(listedRecords[summary.id]?.account, account, context) }
                }
            }
            let aPosts = await a.submissions()
            let bPosts = await b.submissions()
            XCTAssertTrue(aPosts.allSatisfy { $0.text.hasPrefix("a:") }, context)
            XCTAssertTrue(bPosts.allSatisfy { $0.text.hasPrefix("b:") }, context)
        }

        func finish() async {
            for draft in screens.values { draft.abandon() }
            _ = await center.settle()
            await clock.advance()
        }
    }
}
