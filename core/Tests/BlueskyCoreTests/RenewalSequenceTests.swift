import Foundation
import XCTest
@testable import BlueskyCore

final class RenewalSequenceTests: XCTestCase {
    func testEveryShortOrder() async throws {
        let length = ProcessInfo.processInfo.environment["YM_SEQUENCE_LENGTH"].flatMap(Int.init) ?? 4
        var frontier: [[RenewalEvent]] = [[]]
        var count = 0
        for depth in 0...length {
            var next: [[RenewalEvent]] = []
            for order in frontier {
                let applicable = try await run(order, seed: 0)
                count += 1
                if depth < length { next.append(contentsOf: applicable.map { order + [$0] }) }
            }
            frontier = next
        }
        print("RenewalSequenceTests exhaustive length=\(length) sequences=\(count)")
    }

    func testLongOrders() async throws {
        let environment = ProcessInfo.processInfo.environment
        let seed = environment["YM_SEQUENCE_SEED"].flatMap(UInt64.init) ?? 0x594D_2027
        let count = environment["YM_SEQUENCE_COUNT"].flatMap(Int.init) ?? 200
        guard count > 0 else { return XCTFail("YM_SEQUENCE_COUNT must be positive") }
        var random = RenewalSplitMix64(state: seed)
        var applied = 0
        for index in 0..<count {
            let sequenceSeed = index == 0 ? seed : random.next()
            try await run([], seed: sequenceSeed, randomLength: 40) { applied += $0 }
        }
        print("RenewalSequenceTests random seed=\(seed) sequences=\(count) events=\(applied)")
    }

    func testAnswerLostAfterRotationEndsSessionWithReplayReason() async throws {
        _ = try await run([.renew, .lose, .renew], seed: 1, expectReplay: true)
    }

    func testNetworkFailureBeforeServerDoesNotConsumeRefreshToken() async throws {
        _ = try await run([.networkDown, .renew, .networkUp], seed: 2, expectReplay: false)
    }

    /// The access token issued before the sleep has expired after it, so the first caller fails and polls again.
    func testSleepDuringRenewalDeliversAnswerAfterWake() async throws {
        _ = try await run([.renew, .sleep, .wake, .answer], seed: 3, expectReplay: false)
    }

    func testThreeSleepingPollersShareOneRequestAfterWake() async throws {
        _ = try await run([.sleep, .renew, .renew, .renew, .wake, .answer], seed: 4, expectReplay: false,
                          everyCallerSucceeds: true)
    }

    @discardableResult
    private func run(_ order: [RenewalEvent], seed: UInt64, randomLength: Int? = nil,
                     expectReplay: Bool? = nil, everyCallerSucceeds: Bool = false,
                     applied: (Int) -> Void = { _ in }) async throws -> [RenewalEvent] {
        let world = try RenewalSequenceDriver(seed: seed)
        do {
            var random = RenewalSplitMix64(state: seed)
            if let randomLength {
                for _ in 0..<randomLength {
                    // A lost answer soon ends the session and the sequence with it, so half the seeds lose none.
                    let choices = world.applicable.filter { seed % 2 == 1 || ($0 != .lose && $0 != .quitAtLimit) }
                    guard !choices.isEmpty else { break }
                    try await world.apply(choices[Int(random.next() % UInt64(choices.count))])
                }
            } else {
                for event in order {
                    guard world.server.read().alive else { break }
                    guard world.applicable.contains(event) else {
                        XCTFail("inapplicable event \(event): \(world.trace)")
                        try await world.cleanup()
                        return []
                    }
                    try await world.apply(event)
                }
            }
            let children = world.applicable
            applied(world.order.count)
            try await world.finish()
            if let expectReplay {
                XCTAssertEqual(world.server.read().replayed, expectReplay, world.trace)
                if !expectReplay { XCTAssertTrue(world.events.events.isEmpty, world.trace) }
            }
            if everyCallerSucceeds { world.checkAllJobsSucceeded() }
            try await world.cleanup()
            return children
        } catch {
            XCTFail("\(world.trace): \(error)")
            try await world.cleanup()
            throw error
        }
    }
}

private struct RenewalSplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}

private final class RenewalSequenceDriver {
    enum Failure: Error { case timeout(String) }
    let server = RenewalAuthServer()
    let shared = SessionEventStorage()
    let events = SessionEventRecorder()
    private let seed: UInt64
    private(set) var order: [RenewalEvent] = []
    private var launches: [RenewalAppProcess] = []
    private var process: RenewalAppProcess { launches.last! }
    private var wakeCheck: Int?
    var trace: String { "seed=\(seed) events=\(order.map(\.rawValue).joined(separator: " "))" }

    init(seed: UInt64) throws {
        self.seed = seed
        let store = AccountStore(storage: shared)
        try store.save(PersistedAccount(did: "did:plc:sequence", handle: "sequence.example",
            pds: RenewalAppProcess.issuer, issuer: RenewalAppProcess.issuer.absoluteString,
            accessToken: "atk0", refreshToken: "rtk0", scope: nil,
            dpopPrivateKeyRaw: RenewalAppProcess.initialKey))
        try store.setCurrent(did: "did:plc:sequence")
        launch()
    }

    private func launch() {
        launches.append(RenewalAppProcess(id: launches.count, server: server, shared: shared, events: events))
    }

    var applicable: [RenewalEvent] {
        let state = server.read()
        guard state.alive else { return [] }
        var choices: [RenewalEvent] = [.renew, .quit]
        if !state.pending.isEmpty { choices += [.answer, .lose, .quitAtLimit] }
        choices.append(state.asleep ? .wake : .sleep)
        choices.append(state.networkUp ? .networkDown : .networkUp)
        return choices
    }

    func apply(_ event: RenewalEvent) async throws {
        order.append(event)
        let before = server.read()
        switch event {
        case .renew:
            server.change { $0.accepted = false }
            try process.start(timeline: true)
        case .answer, .lose:
            server.resolve(lost: event == .lose)
        case .sleep:
            process.manager.refreshGate.hold(.sleep)
            server.change { $0.asleep = true }
            _ = process.manager.refreshGate.waitForAnswers(upTo: 0)
        case .wake:
            server.change { $0.asleep = false; $0.accepted = false }
            process.manager.refreshGate.release(.sleep)
            if before.networkUp && before.pending.isEmpty {
                wakeCheck = before.tokenRequests
            }
            try process.start(timeline: false)
        case .networkDown:
            server.change { $0.networkUp = false }
        case .networkUp:
            server.change { $0.networkUp = true }
        case .quit, .quitAtLimit:
            process.manager.refreshGate.hold(.quit)
            server.change { $0.quitting = true }
            if event == .quit {
                let server = self.server
                // The notification thread blocks while another thread delivers the answer.
                if !before.pending.isEmpty { DispatchQueue.global().async { server.resolve(lost: false) } }
                XCTAssertTrue(process.manager.refreshGate.waitForAnswers(upTo: 5), trace)
                if server.read().excused.isEmpty {
                    XCTAssertEqual(try storedToken(), server.read().refreshToken, trace)
                }
            } else {
                XCTAssertFalse(process.manager.refreshGate.waitForAnswers(upTo: 0), trace)
            }
            process.kill(server: server)
            server.change { $0.asleep = false; $0.quitting = false }
            wakeCheck = nil
            launch()
        }
        try await settle()
        try check()
    }

    private func storedToken() throws -> String? {
        try AccountStore(storage: shared).account(did: "did:plc:sequence")?.refreshToken
    }

    private func check() throws {
        let state = server.read()
        XCTAssertTrue(state.violations.isEmpty, "\(trace): \(state.violations)")
        XCTAssertLessThanOrEqual(state.pending.count, 1, trace)
        if state.pending.isEmpty && state.excused.isEmpty {
            XCTAssertEqual(try storedToken(), state.refreshToken, trace)
        }
        if let wakeCheck, state.pending.isEmpty,
           process.snapshot().allSatisfy({ $0.result != nil }) {
            // After a lost answer, each later caller sends the same token again.
            if state.excused.isEmpty { XCTAssertEqual(state.tokenRequests - wakeCheck, 1, trace) }
            self.wakeCheck = nil
        }
        if state.replayed {
            XCTAssertEqual(events.events.first, .ended(.refreshTokenReplayed, daysSinceSignIn: nil), trace)
            XCTAssertEqual(events.events.count, 1, trace)
        }
    }

    private func settle(requireFinished: Bool = false) async throws {
        let deadline = Date().addingTimeInterval(10)
        var quiet = 0
        var previous = ""
        while Date() < deadline {
            let state = server.read()
            let jobs = process.snapshot()
            if jobs.allSatisfy({ $0.result != nil }) { return }
            // Held/coalesced tasks have no public suspension hook. Require a quiet
            // scheduling window as well as the observable gate/server boundary.
            let fingerprint = "\(state.tokenRequests)/\(state.challenges)/\(jobs.filter { $0.result != nil }.count)/\(state.pending.count)"
            let heldAndAnswered = state.asleep && process.manager.refreshGate.waitForAnswers(upTo: 0)
            if !requireFinished && (heldAndAnswered || !state.pending.isEmpty) {
                quiet = fingerprint == previous ? quiet + 1 : 0
                if quiet >= 128 { return }
            } else { quiet = 0 }
            previous = fingerprint
            await Task.yield()
        }
        throw Failure.timeout(trace)
    }

    func finish() async throws {
        if !server.read().alive {
            try await settle(requireFinished: true)
            try check()
            return
        }
        if server.read().asleep { try await apply(.wake) }
        if !server.read().networkUp { try await apply(.networkUp) }
        try await drain()
        if server.read().alive {
            try await apply(.renew)
            let finalJob = process.snapshot().last!.id
            try await drain()
            if server.read().excused.isEmpty {
                guard case .success? = process.snapshot()[finalJob].result else {
                    return XCTFail("final timeline failed: \(trace)")
                }
                XCTAssertTrue(server.read().alive, trace)
            }
        }
        XCTAssertTrue(process.snapshot().allSatisfy { $0.result != nil }, trace)
        try check()
    }

    private func drain() async throws {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if !server.read().pending.isEmpty { try await apply(.answer) }
            if process.snapshot().allSatisfy({ $0.result != nil }) { return }
            await Task.yield()
        }
        throw Failure.timeout(trace)
    }

    func cleanup() async throws {
        for launch in launches { launch.kill(server: server) }
        let deadline = Date().addingTimeInterval(10)
        while launches.contains(where: { $0.snapshot().contains { $0.result == nil } }) {
            server.resolve(lost: true)
            guard Date() < deadline else { throw Failure.timeout("cleanup: \(trace)") }
            await Task.yield()
        }
    }

    func checkAllJobsSucceeded() {
        for launch in launches {
            for job in launch.snapshot() {
                guard case .success? = job.result else {
                    XCTFail("caller \(job.id) did not succeed: \(trace)")
                    continue
                }
            }
        }
    }
}
