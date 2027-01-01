import XCTest
@testable import BlueskyCore

final class RefreshGateTests: XCTestCase {
    private actor Counter {
        private(set) var value = 0
        func increment() { value += 1 }
    }

    private static func token(access: String, refresh: String) -> TokenResponse {
        let json = ##"""
        {"access_token":"\##(access)","token_type":"DPoP","refresh_token":"\##(refresh)","sub":"did:plc:x"}
        """##
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(TokenResponse.self, from: Data(json.utf8))
    }

    func testConcurrentRefreshesWithSameTokenRunOnce() async throws {
        let gate = RefreshGate()
        let counter = Counter()
        let perform: @Sendable () async throws -> TokenResponse = {
            await counter.increment()
            try? await Task.sleep(for: .milliseconds(20))
            return Self.token(access: "atk2", refresh: "rtk2")
        }

        async let a = gate.refresh(using: "rtk1", perform: perform)
        async let b = gate.refresh(using: "rtk1", perform: perform)
        let results = try await [a, b]

        let calls = await counter.value
        XCTAssertEqual(calls, 1, "the network refresh must run once for a shared token")
        XCTAssertEqual(results[0].accessToken, "atk2")
        XCTAssertEqual(results[1].accessToken, "atk2")
    }

    func testCachedResultIsReusedForAConsumedToken() async throws {
        let gate = RefreshGate()
        let counter = Counter()
        let perform: @Sendable () async throws -> TokenResponse = {
            await counter.increment()
            return Self.token(access: "atk2", refresh: "rtk2")
        }

        _ = try await gate.refresh(using: "rtk1", perform: perform)
        // A straggler still holding the now-consumed rtk1 must reuse the result
        // rather than replay the consumed token (which would be invalid_grant).
        let again = try await gate.refresh(using: "rtk1") {
            await counter.increment()
            return Self.token(access: "should-not-run", refresh: "x")
        }

        let calls = await counter.value
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(again.accessToken, "atk2")
    }

    func testDifferentTokensRefreshIndependently() async throws {
        let gate = RefreshGate()
        let counter = Counter()
        _ = try await gate.refresh(using: "rtk1") {
            await counter.increment(); return Self.token(access: "a1", refresh: "r1")
        }
        _ = try await gate.refresh(using: "rtk2") {
            await counter.increment(); return Self.token(access: "a2", refresh: "r2")
        }
        let calls = await counter.value
        XCTAssertEqual(calls, 2)
    }

    func testFailureIsNotCached() async {
        let gate = RefreshGate()
        struct Boom: Error {}
        do {
            _ = try await gate.refresh(using: "rtk1") { throw Boom() }
            XCTFail("expected throw")
        } catch {}
        // A later attempt with the same token must be allowed to run again
        // (a failed refresh is never cached as if it succeeded).
        do {
            let result = try await gate.refresh(using: "rtk1") { Self.token(access: "ok", refresh: "r") }
            XCTAssertEqual(result.accessToken, "ok")
        } catch {
            XCTFail("second attempt should run after a failure: \(error)")
        }
    }

    // #16: a caller that joined an in-flight renewal must see its token as used
    // as soon as it gets the result, before the caller that started it resumes.
    func testAJoiningCallerSeesTheTokenUsedWhenItGetsTheResult() async throws {
        let gate = RefreshGate()
        let started = Counter()
        let release = AsyncStream<Void>.makeStream()
        let first = Task {
            try await gate.refresh(using: "rtk1") {
                await started.increment()
                for await _ in release.stream { break }
                return Self.token(access: "atk2", refresh: "rtk2")
            }
        }
        while await started.value == 0 { await Task.yield() }
        let joining = Task { () -> Bool in
            _ = try await gate.refresh(using: "rtk1") { XCTFail("must join the in-flight renewal"); throw CancellationError() }
            return gate.hasUsed("rtk1")
        }
        release.continuation.yield()
        let sawUsed = try await joining.value
        _ = try await first.value
        XCTAssertTrue(sawUsed)
    }

    func testReportsEachRenewalToItsObserver() async throws {
        let reports = Reports()
        let gate = RefreshGate(onRenewed: { used, tokens in reports.add(used, tokens.refreshToken) })
        _ = try await gate.refresh(using: "rtk1") { Self.token(access: "atk2", refresh: "rtk2") }
        _ = try await gate.refresh(using: "rtk1") { XCTFail("cached"); throw CancellationError() }

        XCTAssertEqual(reports.all, ["rtk1->rtk2"], "reported once, when the renewal happened")
    }

    private final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func add(_ used: String, _ issued: String?) { lock.lock(); items.append("\(used)->\(issued ?? "nil")"); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
    }
}

extension RefreshGateTests {
    func testAnswerWaitReturnsPromptlyAfterTokensAreSaved() async throws {
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let saved = RenewalSignal()
        let gate = RefreshGate(onRenewed: { _, _ in saved.signal() })
        let request = Task {
            try await gate.refresh(using: "old") {
                sent.signal()
                guard await answer.waitAsync() else { throw URLError(.timedOut) }
                return Self.token(access: "new", refresh: "next")
            }
        }
        defer { answer.signal() }
        let started = await sent.waitAsync()
        XCTAssertTrue(started)
        guard started else { return }
        let waiting = RenewalSignal()
        let returned = expectation(description: "answer wait returns promptly")
        DispatchQueue.global().async {
            let start = Date()
            waiting.signal()
            XCTAssertTrue(gate.waitForAnswers(upTo: 30))
            XCTAssertLessThan(Date().timeIntervalSince(start), 10)
            XCTAssertTrue(saved.wait(upTo: 0))
            returned.fulfill()
        }
        let waiterStarted = await waiting.waitAsync()
        XCTAssertTrue(waiterStarted)
        // Give the waiter time to enter the condition wait before delivering the answer.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { answer.signal() }
        await fulfillment(of: [returned], timeout: 5)
        _ = try await request.renewalValue()
    }

    func testHeldRenewalsCoalesceAfterRelease() async throws {
        let gate = RefreshGate()
        let sends = RenewalCount()
        gate.hold(.sleep)
        let started = expectation(description: "callers started")
        started.expectedFulfillmentCount = 2
        let perform: @Sendable () async throws -> TokenResponse = {
            sends.increment()
            return Self.token(access: "new", refresh: "next")
        }
        let first = Task { started.fulfill(); return try await gate.refresh(using: "old", perform: perform) }
        let second = Task { started.fulfill(); return try await gate.refresh(using: "old", perform: perform) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertEqual(sends.value, 0)
        gate.release(.sleep)
        let a = try await first.renewalValue()
        let b = try await second.renewalValue()
        XCTAssertEqual(a.accessToken, b.accessToken)
        XCTAssertEqual(sends.value, 1)
    }

    func testReleasingOneOfTwoHoldsDoesNotAllowPreparation() async throws {
        let gate = RefreshGate()
        let prepared = RenewalSignal()
        gate.hold(.sleep)
        gate.hold(.quit)
        let task = Task {
            try await gate.refresh(using: "old", prepare: { prepared.signal() }, send: { _ in
                Self.token(access: "new", refresh: "next")
            })
        }
        gate.release(.sleep)
        let premature = await Task.detached { prepared.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        gate.release(.quit)
        _ = try await task.renewalValue()
        XCTAssertTrue(prepared.wait(upTo: 0))
    }

    func testHoldDuringPreparationRepeatsPreparationBeforeSending() async throws {
        let gate = RefreshGate()
        let preparations = RenewalCount()
        let sends = RenewalCount()
        let sent = RenewalSignal()
        let prepared = RenewalSignal()
        let finishPreparation = RenewalSignal()
        let task = Task {
            try await gate.refresh(using: "old", prepare: {
                preparations.increment()
                if preparations.value == 1 {
                    prepared.signal()
                    let allowed = await finishPreparation.waitAsync()
                    XCTAssertTrue(allowed)
                }
                return preparations.value
            }, send: { value in
                XCTAssertEqual(value, 2)
                sends.increment()
                sent.signal()
                return Self.token(access: "new", refresh: "next")
            })
        }
        let arrived = await prepared.waitAsync()
        XCTAssertTrue(arrived)
        gate.hold(.sleep)
        finishPreparation.signal()
        XCTAssertEqual(sends.value, 0)
        let premature = await Task.detached { sent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        gate.release(.sleep)
        _ = try await task.renewalValue()
        XCTAssertEqual(preparations.value, 2)
        XCTAssertEqual(sends.value, 1)
    }

    func testAnswersWaitUntilRenewedTokensAreSaved() async throws {
        let saving = RenewalSignal()
        let allowSave = RenewalSignal()
        let saved = RenewalSignal()
        let gate = RefreshGate(onRenewed: { _, _ in
            saving.signal()
            XCTAssertTrue(allowSave.wait())
            saved.signal()
        })
        let task = Task { try await gate.refresh(using: "old") { Self.token(access: "new", refresh: "next") } }
        let arrived = await saving.waitAsync()
        XCTAssertTrue(arrived)
        XCTAssertFalse(gate.waitForAnswers(upTo: 0))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { allowSave.signal() }
        XCTAssertTrue(gate.waitForAnswers(upTo: 1))
        XCTAssertTrue(saved.wait(upTo: 0))
        _ = try await task.renewalValue()
    }

    func testAnswerTimeoutLeavesNewRenewalsHeld() async throws {
        let gate = RefreshGate()
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        let first = Task {
            try await gate.refresh(using: "old") {
                sent.signal()
                let allowed = await answer.waitAsync()
                XCTAssertTrue(allowed)
                return Self.token(access: "new", refresh: "next")
            }
        }
        let arrived = await sent.waitAsync()
        XCTAssertTrue(arrived)
        gate.hold(.sleep)
        XCTAssertFalse(gate.waitForAnswers(upTo: 0.02))
        let otherSent = RenewalSignal()
        let other = Task {
            try await gate.refresh(using: "other") {
                otherSent.signal()
                return Self.token(access: "other-new", refresh: "other-next")
            }
        }
        let premature = await Task.detached { otherSent.wait(upTo: 0.03) }.value
        XCTAssertFalse(premature)
        answer.signal()
        _ = try await first.renewalValue()
        gate.release(.sleep)
        _ = try await other.renewalValue()
    }

    func testEvictedUsedTokenIsRejectedWithoutSending() async throws {
        let gate = RefreshGate(capacity: 1)
        _ = try await gate.refresh(using: "old") { Self.token(access: "new", refresh: "next") }
        _ = try await gate.refresh(using: "next") { Self.token(access: "newer", refresh: "last") }
        do {
            _ = try await gate.refresh(using: "old") {
                XCTFail("consumed token must never be sent")
                throw CancellationError()
            }
            XCTFail("expected TokenAlreadyUsed")
        } catch is RefreshGate.TokenAlreadyUsed {}
    }

    func testEvictedUnrotatedTokenCanBeSentAgain() async throws {
        let gate = RefreshGate(capacity: 1)
        _ = try await gate.refresh(using: "old") { Self.token(access: "new", refresh: "old") }
        _ = try await gate.refresh(using: "other") { Self.token(access: "other-new", refresh: "other-next") }
        XCTAssertFalse(gate.hasUsed("old"))
        let result = try await gate.refresh(using: "old") { Self.token(access: "again", refresh: "old") }
        XCTAssertEqual(result.accessToken, "again")
    }

    func testFailedSendAlsoCountsAsAnswered() async {
        let gate = RefreshGate()
        do {
            _ = try await gate.refresh(using: "old") { throw URLError(.timedOut) }
            XCTFail("expected failure")
        } catch {}
        XCTAssertTrue(gate.waitForAnswers(upTo: 0))
    }
}
