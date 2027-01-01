import XCTest
import UIKit
import BlueskyCore
import PlatformApple

@MainActor
final class SessionGuardTests: XCTestCase {
    func testGuardedAccountsHoldsIdleRenewalOnDefaultCenterUntilForeground() async {
        let accounts = GuardedAccounts(storage: BackgroundMemoryStorage())
        let center = NotificationCenter.default
        defer {
            center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
            withExtendedLifetime(accounts) {}
        }
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        let sent = BackgroundSignal()
        let request = renewal(accounts.manager.refreshGate, token: "old", sent: sent)
        let earlySend = await sent.waitAsync(upTo: 0.03)
        XCTAssertFalse(earlySend)
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        await finish(request)
        XCTAssertTrue(sent.isSignalled)
    }

    func testBackgroundWorkWaitsForSaveAndHeldRenewalSendsAfterForeground() async {
        let center = NotificationCenter()
        let saved = BackgroundSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let sent = BackgroundSignal()
        let answer = BackgroundSignal()
        let request = renewal(gate, token: "old", sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.background) }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        guard started else { return }
        let workStarted = BackgroundSignal()
        let workEnded = BackgroundSignal()
        var calls = 0
        let guarder = SessionGuard(gate: gate, center: center, limit: 2, finishInBackground: { work in
            calls += 1
            DispatchQueue.global().async {
                workStarted.signal()
                work()
                XCTAssertTrue(saved.isSignalled)
                workEnded.signal()
            }
        })
        defer { withExtendedLifetime(guarder) {} }
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(calls, 1)
        let working = await workStarted.waitAsync()
        XCTAssertTrue(working)
        let earlyEnd = await workEnded.waitAsync(upTo: 0.03)
        XCTAssertFalse(earlyEnd)
        let nextSent = BackgroundSignal()
        let next = renewal(gate, token: "other", sent: nextSent)
        let earlySend = await nextSent.waitAsync(upTo: 0.03)
        XCTAssertFalse(earlySend)
        answer.signal()
        let ended = await workEnded.waitAsync()
        XCTAssertTrue(ended)
        await finish(request)
        XCTAssertFalse(nextSent.isSignalled)
        XCTAssertEqual(calls, 1)
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        await finish(next)
        XCTAssertTrue(nextSent.isSignalled)
    }

    func testIdleBackgroundDoesNotStartWorkButHoldsRenewalUntilForeground() async {
        let center = NotificationCenter()
        let gate = RefreshGate()
        var calls = 0
        let guarder = SessionGuard(gate: gate, center: center, finishInBackground: { _ in calls += 1 })
        defer { gate.release(.background); withExtendedLifetime(guarder) {} }
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertEqual(calls, 0)
        let sent = BackgroundSignal()
        let request = renewal(gate, token: "old", sent: sent)
        let earlySend = await sent.waitAsync(upTo: 0.03)
        XCTAssertFalse(earlySend)
        XCTAssertEqual(calls, 0)
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        await finish(request)
        XCTAssertTrue(sent.isSignalled)
    }

    func testBackgroundWorkReturnsAtLimitWithoutAnAnswer() async {
        let center = NotificationCenter()
        let gate = RefreshGate()
        let sent = BackgroundSignal()
        let answer = BackgroundSignal()
        let request = renewal(gate, token: "old", sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.background) }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        guard started else { return }
        let ended = BackgroundSignal()
        let guarder = SessionGuard(gate: gate, center: center, limit: 0.05, finishInBackground: { work in
            DispatchQueue.global().async {
                let start = Date()
                work()
                XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.04)
                XCTAssertLessThan(Date().timeIntervalSince(start), 1)
                ended.signal()
            }
        })
        defer { withExtendedLifetime(guarder) {} }
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        let returned = await ended.waitAsync(upTo: 1)
        XCTAssertTrue(returned)
        XCTAssertFalse(gate.waitForAnswers(upTo: 0))
        answer.signal()
        await finish(request)
    }

    func testBackgroundHandlerReturnsImmediatelyWithOutstandingRequest() async {
        let center = NotificationCenter()
        let gate = RefreshGate()
        let sent = BackgroundSignal()
        let answer = BackgroundSignal()
        let request = renewal(gate, token: "old", sent: sent, answer: answer)
        defer { answer.signal(); gate.release(.background) }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        guard started else { return }
        var work: (@Sendable () -> Void)?
        let guarder = SessionGuard(gate: gate, center: center, limit: 1, finishInBackground: { work = $0 })
        defer { withExtendedLifetime(guarder) {} }
        let start = Date()
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        XCTAssertNotNil(work)
        XCTAssertFalse(gate.waitForAnswers(upTo: 0))
        answer.signal()
        await finish(request)
        if let work {
            let ended = BackgroundSignal()
            DispatchQueue.global().async { work(); ended.signal() }
            let returned = await ended.waitAsync()
            XCTAssertTrue(returned)
        }
    }

    private func renewal(_ gate: RefreshGate, token: String, sent: BackgroundSignal,
                         answer: BackgroundSignal? = nil) -> Task<TokenResponse, Error> {
        Task.detached {
            try await gate.refresh(using: token) {
                sent.signal()
                if let answer {
                    guard await answer.waitAsync() else { throw URLError(.timedOut) }
                }
                return try JSONDecoder().decode(TokenResponse.self, from: Data(
                    #"{"access_token":"new","token_type":"DPoP","refresh_token":"next","sub":"did:plc:test"}"#.utf8
                ))
            }
        }
    }

    private func finish(_ task: Task<TokenResponse, Error>) async {
        let ended = BackgroundSignal()
        Task.detached {
            do { _ = try await task.value } catch { XCTFail("Renewal failed: \(error)") }
            ended.signal()
        }
        let completed = await ended.waitAsync()
        XCTAssertTrue(completed)
    }
}

private final class BackgroundMemoryStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func data(for key: String) throws -> Data? { lock.withLock { values[key] } }
    func set(_ data: Data, for key: String) throws { lock.withLock { values[key] = data } }
    func remove(for key: String) throws { lock.withLock { values[key] = nil } }
}

private final class BackgroundSignal: @unchecked Sendable {
    private let condition = NSCondition()
    private var signalled = false
    var isSignalled: Bool { condition.withLock { signalled } }

    func signal() {
        condition.withLock { signalled = true; condition.broadcast() }
    }

    func waitAsync(upTo limit: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let deadline = Date().addingTimeInterval(limit)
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
