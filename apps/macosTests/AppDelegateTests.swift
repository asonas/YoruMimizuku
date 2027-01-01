import AppKit
import XCTest
import YoruMimizukuKit
import BlueskyCore
import PlatformApple

@MainActor
final class AppDelegateTests: XCTestCase {
    func testPlainDelegateWaitsForItsAccountsRequestBeforeReplying() async {
        let delegate = AppDelegate()
        let gate = delegate.accounts.manager.refreshGate
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = Task.detached {
            try await gate.refresh(using: "cancelled-test") {
                sent.signal()
                guard await answer.wait() else { throw URLError(.timedOut) }
                throw URLError(.cancelled)
            }
        }
        defer { answer.signal(); gate.release(.quit) }
        let started = await sent.wait()
        XCTAssertTrue(started)
        guard started else { return }
        var replies: [Bool] = []
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(gate.waitForAnswers(upTo: 0))
            replies.append(allowed)
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(replies.isEmpty)
        answer.signal()
        let replied = await until { !replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [true])
        let ended = QuitTestSignal()
        Task.detached {
            do { _ = try await request.value; XCTFail("Expected cancellation") }
            catch let error as URLError { XCTAssertEqual(error.code, .cancelled) }
            catch { XCTFail("Unexpected error: \(error)") }
            ended.signal()
        }
        let completed = await ended.wait()
        XCTAssertTrue(completed)
    }

    private func until(_ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline { await Task.yield() }
        return condition()
    }

    private func pendingRequest(_ gate: RefreshGate, token: String = "old",
                                sent: QuitTestSignal, answer: QuitTestSignal) -> Task<TokenResponse, Error> {
        Task.detached {
            try await gate.refresh(using: token) {
                sent.signal()
                guard await answer.wait() else { throw URLError(.timedOut) }
                return try quitTestTokens()
            }
        }
    }

    private func finish(_ task: Task<TokenResponse, Error>) async throws {
        let done = QuitTestSignal()
        Task.detached { _ = await task.result; done.signal() }
        let completed = await done.wait()
        XCTAssertTrue(completed)
        if completed { _ = try await task.value }
    }

    func testQuitWaitsForSavedAnswerWithoutDraftsAndIgnoresSecondRequest() async throws {
        let saved = QuitTestSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = pendingRequest(gate, sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.quit) }
        let started = await sent.wait()
        XCTAssertTrue(started)
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter())
        delegate.quitGuard = QuitGuard(drafts: DraftFixtures.center(DraftFixtureStore())) { _ in
            XCTFail("No draft needs confirmation"); return false
        }
        var replies: [Bool] = []
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(saved.isSignalled)
            replies.append(allowed)
        }
        delegate.terminate = { XCTFail("Second quit must be ignored") }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        delegate.requestQuit()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(replies.isEmpty)
        answer.signal()
        let replied = await until { !replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [true])
        try await finish(request)
    }

    func testQuitWithoutQuitGuardRepliesTrueAfterOutstandingAnswerIsSaved() async throws {
        let saved = QuitTestSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = pendingRequest(gate, sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.quit) }
        let started = await sent.wait()
        XCTAssertTrue(started)
        guard started else { return }
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter())
        XCTAssertNil(delegate.quitGuard)
        var replies: [Bool] = []
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(saved.isSignalled)
            replies.append(allowed)
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(replies.isEmpty)
        answer.signal()
        let replied = await until { !replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [true])
        try await finish(request)
    }

    func testTextTypedWhileWaitingForAnswerIsSavedBeforeReply() async throws {
        try await checkTypedText(turn: 0, timeout: false)
    }

    func testTextTypedAtEveryMainActorTurnIsSavedAtReply() async throws {
        for turn in 0..<40 { try await checkTypedText(turn: turn, timeout: false) }
    }

    func testUnansweredRenewalStillRepliesAndSavesTypedTextAtLimit() async throws {
        try await checkTypedText(turn: 0, timeout: true)
    }

    private func checkTypedText(turn: Int, timeout: Bool) async throws {
        // Mirror committed records synchronously so the assertion runs inside the reply, without an await gap.
        let store = QuitSnapshotStore()
        let center = DraftCenter(store: store, autosaveDelay: .seconds(3600),
                                 makeSubmitter: { _ in DraftFixtureSubmitter() })
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "saved")
        let initiallySaved = await draft.save()
        XCTAssertTrue(initiallySaved)
        let gate = RefreshGate()
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = pendingRequest(gate, sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.quit); draft.abandon() }
        let started = await sent.wait()
        XCTAssertTrue(started)
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter(),
                                            quitLimit: timeout ? 0.03 : 5)
        delegate.quitGuard = QuitGuard(drafts: center) { _ in XCTFail("Save should succeed"); return false }
        var replies: [Bool] = []
        let quitStarted = Date()
        let guarder = delegate.sessionGuard
        delegate.replyToTermination = { _, allowed in
            XCTAssertEqual(store.text(draft.id), draft.composer.text, "turn=\(turn)")
            if timeout {
                XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(quitStarted), 0.02)
                XCTAssertTrue(guarder.awaitsAnswer)
            }
            replies.append(allowed)
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        var typed = false
        let typing = Task { @MainActor in
            for _ in 0..<turn { await Task.yield() }
            draft.composer.text.append(" typed")
            typed = true
        }
        if !timeout {
            for _ in 0..<10 { await Task.yield() }
            answer.signal()
        }
        let replied = await until { !replies.isEmpty && typed }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [true])
        if typed { await typing.value }
        answer.signal()
        try await finish(request)
    }

    func testContinueEditingAfterSaveFailureReleasesRenewals() async throws {
        let store = DraftFixtureStore()
        await store.setFails(true)
        let center = DraftFixtures.center(store)
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "unsaved")
        defer { draft.abandon() }
        let gate = RefreshGate()
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = pendingRequest(gate, sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.quit) }
        let started = await sent.wait()
        XCTAssertTrue(started)
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter())
        delegate.quitGuard = QuitGuard(drafts: center) { _ in false }
        var replies: [Bool] = []
        delegate.replyToTermination = { _, allowed in replies.append(allowed) }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        answer.signal()
        let replied = await until { !replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [false])
        try await finish(request)
        let nextSent = QuitTestSignal()
        let nextAnswer = QuitTestSignal()
        nextAnswer.signal()
        let next = pendingRequest(gate, token: "another", sent: nextSent, answer: nextAnswer)
        try await finish(next)
        XCTAssertTrue(nextSent.isSignalled)
    }

    func testNoAnswerAndNoDraftToSaveTerminatesImmediately() {
        let delegate = AppDelegate()
        let gate = RefreshGate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter())
        delegate.quitGuard = QuitGuard(drafts: DraftFixtures.center(DraftFixtureStore()))
        delegate.replyToTermination = { _, _ in XCTFail("No deferred reply expected") }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateNow)
    }

    func testPostingThatNeedsHeldRenewalDoesNotPreventQuitAndDraftIsSaved() async throws {
        let gate = RefreshGate()
        let sent = QuitTestSignal()
        let answer = QuitTestSignal()
        let request = pendingRequest(gate, sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.quit) }
        let started = await sent.wait()
        XCTAssertTrue(started)
        let submitter = QuitRenewingSubmitter(gate: gate)
        let store = QuitSnapshotStore()
        let center = DraftCenter(store: store, autosaveDelay: .seconds(3600), makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "posting")
        defer { draft.abandon() }
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter())
        delegate.quitGuard = QuitGuard(drafts: center)
        var replies: [Bool] = []
        delegate.replyToTermination = { _, allowed in
            XCTAssertEqual(store.text(draft.id), draft.composer.text)
            replies.append(allowed)
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        let holding = await until { delegate.sessionGuard.awaitsAnswer }
        XCTAssertTrue(holding)
        // prepareToQuit must have taken its hold before the post reaches the gate.
        for _ in 0..<20 { await Task.yield() }
        var posted = false
        let posting = Task { await draft.submit(); posted = true }
        let submitting = await submitter.started.wait()
        XCTAssertTrue(submitting)
        XCTAssertFalse(submitter.sent.isSignalled)
        answer.signal()
        let replied = await until { !replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(replies, [true])
        XCTAssertFalse(submitter.sent.isSignalled)
        XCTAssertFalse(posted)
        try await finish(request)
        gate.release(.quit)
        let finished = await until { posted }
        XCTAssertTrue(finished)
        if finished { await posting.value }
    }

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

private func quitTestTokens() throws -> TokenResponse {
    try JSONDecoder().decode(TokenResponse.self, from: Data(
        #"{"access_token":"new","token_type":"DPoP","refresh_token":"next","sub":"did:plc:quit-test"}"#.utf8
    ))
}

private final class QuitTestSignal: @unchecked Sendable {
    private let condition = NSCondition()
    private var signalled = false
    var isSignalled: Bool { condition.withLock { signalled } }
    func signal() {
        condition.withLock { signalled = true; condition.broadcast() }
    }
    func wait() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let deadline = Date().addingTimeInterval(10)
                let result = self.condition.withLock {
                    while !self.signalled {
                        if !self.condition.wait(until: deadline) { return self.signalled }
                    }
                    return true
                }
                continuation.resume(returning: result)
            }
        }
    }
}

/// Exposes only committed text to a synchronous termination reply assertion.
private final class QuitSnapshotStore: DraftStoring, @unchecked Sendable {
    private let backing = DraftFixtureStore()
    private let lock = NSLock()
    private var texts: [UUID: String] = [:]
    func text(_ id: UUID) -> String? { lock.withLock { texts[id] } }
    func list(account: String) async throws -> DraftListing { await backing.list(account: account) }
    func read(_ id: UUID, account: String) async throws -> OpenedDraft { try await backing.read(id, account: account) }
    func save(_ draft: SavedDraft) async throws {
        try await backing.save(draft)
        lock.withLock { texts[draft.id] = draft.text }
    }
    func delete(_ id: UUID, account: String) async throws {
        try await backing.delete(id, account: account)
        lock.withLock { texts[id] = nil }
    }
}

private struct QuitRenewingSubmitter: PostSubmitting {
    let gate: RefreshGate
    let started = QuitTestSignal()
    let sent = QuitTestSignal()
    func submit(_ draft: PostDraft) async throws -> PostResult {
        started.signal()
        _ = try await gate.refresh(using: "post-token") {
            sent.signal()
            return try quitTestTokens()
        }
        // Preserve the unsent draft after the test releases the quit hold.
        throw URLError(.cancelled)
    }
}
