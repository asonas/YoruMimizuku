#if os(macOS)
import AppKit
import XCTest
import BlueskyCore
import PlatformApple

@MainActor
final class SessionGuardTests: XCTestCase {
    func testGuardedAccountsHoldsRenewalsOnDefaultWorkspaceUntilWake() async throws {
        let accounts = GuardedAccounts(storage: InMemorySecureStorage())
        let workspace = NSWorkspace.shared.notificationCenter
        defer {
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            withExtendedLifetime(accounts) {}
        }
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        let gate = accounts.manager.refreshGate
        let sent = RenewalSignal()
        let request = Task.detached {
            try await gate.refresh(using: "old") { sent.signal(); return try Self.token() }
        }
        let premature = await Task.detached { sent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        _ = try await request.renewalValue()
        XCTAssertTrue(sent.wait(upTo: 0))
    }

    func testPrepareToQuitWaitsForSaveWithoutBlockingMainActorAndHoldsRenewals() async throws {
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let saved = RenewalSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let guarder = SessionGuard(gate: gate, workspace: NotificationCenter(), app: NotificationCenter(), quitLimit: 1)
        defer { answer.signal(); guarder.cancelQuit() }
        let request = Task.detached {
            try await gate.refresh(using: "old") {
                sent.signal()
                let answered = await answer.waitAsync()
                XCTAssertTrue(answered)
                return try Self.token()
            }
        }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        XCTAssertTrue(guarder.awaitsAnswer)
        let start = Date()
        var finished = false
        let preparation = Task { await guarder.prepareToQuit(); finished = true }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(finished)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.8)
        answer.signal()
        let deadline = Date().addingTimeInterval(2)
        while !finished && Date() < deadline { await Task.yield() }
        XCTAssertTrue(finished)
        if finished { await preparation.value }
        XCTAssertTrue(saved.wait(upTo: 0))
        XCTAssertFalse(guarder.awaitsAnswer)
        _ = try await request.renewalValue()

        let nextSent = RenewalSignal()
        let next = Task.detached {
            try await gate.refresh(using: "another") { nextSent.signal(); return try Self.token() }
        }
        let premature = await Task.detached { nextSent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        guarder.cancelQuit()
        _ = try await next.renewalValue()
        XCTAssertTrue(nextSent.wait(upTo: 0))
    }

    func testPrepareTimeoutIsNotRepeatedAtTerminationAndCancelRestoresFullWait() async throws {
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let gate = RefreshGate()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: gate, workspace: NotificationCenter(), app: app, quitLimit: 0.4)
        defer { answer.signal(); guarder.cancelQuit() }
        let request = Task.detached {
            try await gate.refresh(using: "old") {
                sent.signal()
                let answered = await answer.waitAsync()
                XCTAssertTrue(answered)
                return try Self.token()
            }
        }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        let start = Date()
        var finished = false
        let preparation = Task { await guarder.prepareToQuit(); finished = true }
        let deadline = Date().addingTimeInterval(5)
        while !finished && Date() < deadline { await Task.yield() }
        guard finished else { return XCTFail("Quit preparation did not return at its limit") }
        await preparation.value
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.3)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let termination = Date()
        app.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertLessThan(Date().timeIntervalSince(termination), 0.3)
        guarder.cancelQuit()
        let retry = Date()
        app.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(retry), 0.3)
        XCTAssertLessThan(Date().timeIntervalSince(retry), 5)
        answer.signal()
        _ = try await request.renewalValue()
        guarder.cancelQuit()
    }

    nonisolated private static func token() throws -> TokenResponse {
        try JSONDecoder().decode(TokenResponse.self, from: Data(
            #"{"access_token":"new","token_type":"DPoP","refresh_token":"next","sub":"did:plc:x"}"#.utf8
        ))
    }

    private func checkWaitsForSave(termination: Bool) async throws {
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let saved = RenewalSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: gate, workspace: workspace, app: app, sleepLimit: 1, quitLimit: 1)
        let task = Task.detached {
            try await gate.refresh(using: "old") {
                sent.signal()
                let allowed = await answer.waitAsync()
                XCTAssertTrue(allowed)
                return try Self.token()
            }
        }
        let arrived = await sent.waitAsync()
        XCTAssertTrue(arrived)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { answer.signal() }
        if termination {
            app.post(name: NSApplication.willTerminateNotification, object: nil)
        } else {
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        }
        XCTAssertTrue(saved.wait(upTo: 0))
        _ = try await task.renewalValue()
        withExtendedLifetime(guarder) {}
    }

    func testWillSleepWaitsForOutstandingAnswerToBeSaved() async throws {
        try await checkWaitsForSave(termination: false)
    }

    func testWillTerminateWaitsForOutstandingAnswerToBeSaved() async throws {
        try await checkWaitsForSave(termination: true)
    }

    private func checkTimeout(termination: Bool) async throws {
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let saved = RenewalSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: gate, workspace: workspace, app: app, sleepLimit: 0.02, quitLimit: 0.02)
        let task = Task.detached {
            try await gate.refresh(using: "old") {
                sent.signal()
                let allowed = await answer.waitAsync()
                XCTAssertTrue(allowed)
                return try Self.token()
            }
        }
        let arrived = await sent.waitAsync()
        XCTAssertTrue(arrived)
        let start = Date()
        if termination {
            app.post(name: NSApplication.willTerminateNotification, object: nil)
        } else {
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.015)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        XCTAssertFalse(saved.wait(upTo: 0))
        answer.signal()
        _ = try await task.renewalValue()
        withExtendedLifetime(guarder) {}
    }

    func testWillSleepReturnsAtItsLimitWithoutAnAnswer() async throws {
        try await checkTimeout(termination: false)
    }

    func testWillTerminateReturnsAtItsLimitWithoutAnAnswer() async throws {
        try await checkTimeout(termination: true)
    }

    func testWillSleepHoldsNewRenewalsUntilWake() async throws {
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let gate = RefreshGate()
        let guarder = SessionGuard(gate: gate, workspace: workspace, app: app)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        let sent = RenewalSignal()
        let sends = RenewalCount()
        let task = Task.detached {
            try await gate.refresh(using: "old") {
                sends.increment()
                sent.signal()
                return try Self.token()
            }
        }
        let premature = await Task.detached { sent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        _ = try await task.renewalValue()
        XCTAssertEqual(sends.value, 1)
        withExtendedLifetime(guarder) {}
    }

    func testEitherWakeNoticePostsOnceAndUnpairedWakePostsNothing() {
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: RefreshGate(), workspace: workspace, app: app)
        let wakes = RenewalCount()
        let observer = app.addObserver(forName: SessionGuard.didWake, object: nil, queue: nil) { _ in wakes.increment() }
        defer { app.removeObserver(observer) }
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        XCTAssertEqual(wakes.value, 0)
        for (earlier, first) in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification].enumerated() {
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
            workspace.post(name: first, object: nil)
            XCTAssertEqual(wakes.value, earlier + 1, "\(first.rawValue) alone ends the sleep")
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        }
        XCTAssertEqual(wakes.value, 2)
        withExtendedLifetime(guarder) {}
    }

    func testWakeDoesNotReleaseQuitHoldOrSendNewRenewals() async throws {
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let gate = RefreshGate()
        let guarder = SessionGuard(gate: gate, workspace: workspace, app: app)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        app.post(name: NSApplication.willTerminateNotification, object: nil)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        let sent = RenewalSignal()
        let task = Task.detached {
            try await gate.refresh(using: "old") { sent.signal(); return try Self.token() }
        }
        let premature = await Task.detached { sent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        gate.release(.quit)
        _ = try await task.renewalValue()
        withExtendedLifetime(guarder) {}
    }
}
#endif
