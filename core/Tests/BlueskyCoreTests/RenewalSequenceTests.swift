import Foundation
import Crypto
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
                let applicable = try await run(order, seed: 0).filter { Self.original.contains($0) }
                count += 1
                if depth < length { next.append(contentsOf: applicable.map { order + [$0] }) }
            }
            frontier = next
        }
        print("RenewalSequenceTests exhaustive length=\(length) sequences=\(count)")
    }

    private static let original: [RenewalEvent] = [.renew, .answer, .lose, .quit, .quitAtLimit, .sleep, .wake, .networkDown, .networkUp]

    func testEveryExtendedShortOrder() async throws {
        try await exhaustive(prefix: [], events: RenewalEvent.allCases, shorterBy: 1)
    }

    func testEveryUnsavedOrder() async throws {
        try await exhaustive(prefix: [.storageFails, .renew, .answer], events:
            [.renew, .answer, .storageFails, .storageWorks, .expire, .tick, .logout, .stuckLogout, .signIn, .quit])
    }

    private func exhaustive(prefix: [RenewalEvent], events: [RenewalEvent], shorterBy: Int = 0) async throws {
        let length = (ProcessInfo.processInfo.environment["YM_SEQUENCE_LENGTH"].flatMap(Int.init) ?? 4) - shorterBy
        var frontier = [prefix]
        var count = 0
        for depth in 0...length {
            var next: [[RenewalEvent]] = []
            for order in frontier {
                let children = try await run(order, seed: 0)
                count += 1
                if depth < length { next += children.filter { events.contains($0) }.map { order + [$0] } }
            }
            frontier = next
        }
        print("RenewalSequenceTests extended prefix=\(prefix) length=\(length) sequences=\(count)")
    }

    func testStorageRecovery() async throws {
        try await run([.storageFails, .renew, .answer, .storageWorks, .tick], seed: 10)
    }
    func testExpiredUnsavedRecovery() async throws {
        try await run([.storageFails, .renew, .answer, .expire, .storageWorks, .tick, .renew, .answer], seed: 11)
    }
    func testLogoutDiscardsUnsaved() async throws {
        try await run([.storageFails, .renew, .answer, .logout, .storageWorks, .tick], seed: 12)
    }
    func testStuckLogoutPreservesRecord() async throws {
        try await run([.storageFails, .renew, .answer, .stuckLogout, .storageWorks, .tick], seed: 13)
    }
    func testSignInReplacesUnsaved() async throws {
        try await run([.storageFails, .renew, .answer, .storageWorks, .signIn, .tick], seed: 14)
    }
    func testRequestsOfTwoSignInsReachTheServerBeforeTheNextEvent() async throws {
        try await run([.tick, .renew, .signIn, .tick, .sleep, .wake, .tick], seed: 21)
        try await run([.storageFails, .renew, .answer, .storageWorks, .renew, .signIn, .renew, .quit], seed: 22)
    }
    func testQuitSavesRecovery() async throws {
        try await run([.storageFails, .renew, .answer, .storageWorks, .quit, .renew], seed: 15, expectReplay: false)
    }
    func testQuitLosesUnsaved() async throws {
        try await run([.storageFails, .renew, .answer, .quit, .storageWorks, .renew], seed: 16, expectReplay: true)
    }
    func testRecoveryWithoutCallerReportingTokens() async throws {
        try await run([.storageFails, .renew, .answer, .storageWorks, .renew, .answer], seed: 17,
                      reportRenewals: false)
    }
    func testTwoUnsavedRotationsStoreOnlyNewest() async throws {
        try await run([.storageFails, .renew, .answer, .renew, .answer, .storageWorks, .tick], seed: 18,
                      neverWritten: "rtk1")
    }
    func testFailedSignInKeepsUnsavedRenewal() async throws {
        let world = try RenewalSequenceDriver(seed: 19)
        do {
            for event in [RenewalEvent.storageFails, .renew, .answer] { try await world.apply(event) }
            try world.failedSignIn()
            world.shared.fail(false)
            try await world.apply(.signIn)
            try await world.finish()
            try await world.cleanup()
        } catch {
            XCTFail("\(world.trace): \(error)")
            try await world.cleanup()
            throw error
        }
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

    func testRequestOfEarlierSessionAfterWakeLeavesNewSignInAlone() async throws {
        for storageFails in [false, true] {
            let world = try RenewalSequenceDriver(seed: 20)
            do {
                var order: [RenewalEvent] = [.sleep, .renew, .signIn]
                if storageFails { order.append(.storageFails) }
                order.append(.wake)
                for event in order { try await world.apply(event) }
                try await world.finish()
                XCTAssertEqual(world.server.read().earlierRequests, 1, world.trace)
                try await world.cleanup()
            } catch {
                XCTFail("\(world.trace): \(error)")
                try await world.cleanup()
                throw error
            }
        }
    }

    @discardableResult
    private func run(_ order: [RenewalEvent], seed: UInt64, randomLength: Int? = nil,
                     expectReplay: Bool? = nil, everyCallerSucceeds: Bool = false,
                     reportRenewals: Bool = true, neverWritten: String? = nil,
                     applied: (Int) -> Void = { _ in }) async throws -> [RenewalEvent] {
        let world = try RenewalSequenceDriver(seed: seed)
        world.reportRenewals = reportRenewals
        do {
            var random = RenewalSplitMix64(state: seed)
            if let randomLength {
                for _ in 0..<randomLength {
                    // A lost answer soon ends the session and the sequence with it, so half the seeds lose none.
                    let choices = world.applicable.filter { seed % 2 == 1 || !world.excuses($0) }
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
            if let neverWritten { XCTAssertFalse(world.shared.writtenTokens.contains(neverWritten), world.trace) }
            applied(world.order.count)
            try await world.finish()
            if let expectReplay {
                XCTAssertEqual(world.server.read().replayed, expectReplay, world.trace)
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
    let shared = RenewalSequenceStorage()
    let events = SessionEventRecorder()
    private let seed: UInt64
    private(set) var order: [RenewalEvent] = []
    private var launches: [RenewalAppProcess] = []
    private var process: RenewalAppProcess { launches.last! }
    private var signedIn = true
    private var deleted = false
    private var frozen: Data?
    private var sessionKey = RenewalAppProcess.initialKey
    var reportRenewals = true
    private var failedSaves = 0
    private var recoveredSaves = 0
    private var recoveryAvailable = false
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
        var choices: [RenewalEvent] = [.quit, .tick, .expire, .storageFails, .storageWorks]
        if signedIn { choices += [.renew, .logout, .stuckLogout] }
        if !shared.fails { choices.append(.signIn) }
        if !state.pending.isEmpty { choices += [.answer, .lose, .quitAtLimit] }
        choices.append(state.asleep ? .wake : .sleep)
        choices.append(state.networkUp ? .networkDown : .networkUp)
        return choices
    }

    func excuses(_ event: RenewalEvent) -> Bool {
        event == .lose || event == .quitAtLimit || event == .stuckLogout || (event == .quit && shared.fails)
    }

    func failedSignIn() throws {
        let account = try XCTUnwrap(process.manager.account(did: "did:plc:sequence"))
        server.change {
            $0.generation += 1; $0.session += 1; $0.accepted = true
            $0.sessionStartGeneration = $0.generation
        }
        let state = server.read()
        let tokens = try JSONDecoder().decode(TokenResponse.self, from: Data("""
        {"access_token":"\(state.accessToken)","refresh_token":"\(state.refreshToken)","token_type":"DPoP","sub":"did:plc:sequence"}
        """.utf8))
        XCTAssertThrowsError(try process.manager.add(loginResult: OAuthLoginResult(did: account.did,
            pds: account.pds, authorizationServerIssuer: RenewalAppProcess.issuer.absoluteString, tokens: tokens),
            handle: nil, dpopPrivateKeyRaw: P256.Signing.PrivateKey().rawRepresentation), trace)
        XCTAssertEqual(try process.manager.account(did: account.did)?.refreshToken, account.refreshToken, trace)
    }

    func apply(_ event: RenewalEvent) async throws {
        order.append(event)
        let before = server.read()
        switch event {
        case .storageFails: shared.fail(true)
        case .storageWorks: shared.fail(false)
        case .expire: server.change { $0.accepted = false }
        case .tick:
            if !process.manager.unsavedRenewals.isEmpty {
                let deadline = Date().addingTimeInterval(10)
                while !process.clock.waiting {
                    guard Date() < deadline else { throw Failure.timeout(trace) }
                    await Task.yield()
                }
                process.clock.fire()
                let attemptDeadline = Date().addingTimeInterval(10)
                while !process.clock.waiting {
                    guard Date() < attemptDeadline else { throw Failure.timeout(trace) }
                    await Task.yield()
                }
            }
        case .logout, .stuckLogout:
            shared.refusesRemoval = event == .stuckLogout
            do { try process.manager.removeAndAdvance(did: "did:plc:sequence") }
            catch { if event == .stuckLogout || shared.fails {} else { throw error } }
            shared.refusesRemoval = false
            signedIn = false
            deleted = event == .logout
            frozen = try shared.data(for: "account.did:plc:sequence")
            if event == .stuckLogout, let token = try storedToken(), server.read().used.contains(token) {
                server.change { $0.excused.insert(token) }
            }
        case .signIn:
            server.change {
                $0.generation += 1; $0.session += 1; $0.accepted = true
                $0.sessionStartGeneration = $0.generation
            }
            let state = server.read()
            let tokens = try JSONDecoder().decode(TokenResponse.self, from: Data("""
            {"access_token":"\(state.accessToken)","refresh_token":"\(state.refreshToken)","token_type":"DPoP","sub":"did:plc:sequence"}
            """.utf8))
            sessionKey = P256.Signing.PrivateKey().rawRepresentation
            try process.manager.add(loginResult: OAuthLoginResult(did: "did:plc:sequence", pds: RenewalAppProcess.issuer,
                authorizationServerIssuer: RenewalAppProcess.issuer.absoluteString, tokens: tokens),
                handle: nil, dpopPrivateKeyRaw: sessionKey)
            signedIn = true
            deleted = false
            frozen = nil
        case .renew:
            server.change { $0.accepted = false }
            try process.start(timeline: true, report: reportRenewals)
        case .answer, .lose:
            server.resolve(lost: event == .lose)
        case .sleep:
            process.manager.refreshGate.hold(.sleep)
            server.change { $0.asleep = true }
            process.manager.refreshGate.settle(upTo: 0, saving: process.manager.unsavedRenewals)
        case .wake:
            server.change { $0.asleep = false; $0.accepted = false }
            process.manager.refreshGate.release(.sleep)
            process.manager.unsavedRenewals.retry()
            if signedIn { try process.start(timeline: false) }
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
                process.manager.refreshGate.settle(upTo: 10, saving: process.manager.unsavedRenewals)
                if signedIn && !shared.fails && server.read().excused.isEmpty {
                    XCTAssertEqual(try storedToken(), server.read().refreshToken, trace)
                }
            } else {
                XCTAssertFalse(process.manager.refreshGate.waitForAnswers(upTo: 0), trace)
            }
            if shared.fails, let token = try storedToken(), server.read().used.contains(token) {
                server.change { $0.excused.insert(token) }
            }
            process.kill(server: server)
            server.change { $0.asleep = false; $0.quitting = false }
            launch()
        }
        try await settle()
        if [.tick, .wake, .quit].contains(event), signedIn, !shared.fails,
           server.read().pending.isEmpty, server.read().excused.isEmpty {
            let deadline = Date().addingTimeInterval(10)
            while !process.manager.unsavedRenewals.isEmpty && Date() < deadline { await Task.yield() }
            XCTAssertEqual(try storedToken(), server.read().refreshToken, trace)
            XCTAssertTrue(process.manager.unsavedRenewals.isEmpty, trace)
        }
        if [.tick, .storageWorks, .storageFails, .logout].contains(event) {
            XCTAssertEqual(server.read().tokenRequests, before.tokenRequests, trace)
        }
        if event == .wake, signedIn, before.networkUp, before.pending.isEmpty,
           server.read().excused.isEmpty {
            XCTAssertEqual(server.read().tokenRequests - before.tokenRequests, 1, trace)
        }
        try check()
    }

    private func storedToken() throws -> String? {
        try AccountStore(storage: shared).account(did: "did:plc:sequence")?.refreshToken
    }

    private func check() throws {
        let state = server.read()
        XCTAssertTrue(state.violations.isEmpty, "\(trace): \(state.violations)")
        XCTAssertLessThanOrEqual(state.pending.filter { $0.session == state.session }.count, 1, trace)
        let logged = events.events
        let failures = logged.filter { $0 == .renewalNotSaved }.count
        let recoveries = logged.filter { $0 == .renewalSaved }.count
        if failures > failedSaves {
            XCTAssertTrue(shared.fails, trace)
            XCTAssertEqual(failures - failedSaves, 1, trace)
            recoveryAvailable = true
        }
        if recoveries > recoveredSaves {
            XCTAssertTrue(recoveryAvailable, trace)
            XCTAssertEqual(recoveries - recoveredSaves, 1, trace)
            recoveryAvailable = false
        }
        failedSaves = failures
        recoveredSaves = recoveries
        if process.manager.unsavedRenewals.isEmpty { recoveryAvailable = false }
        if logged.contains(where: { if case .ended(.refreshTokenReplayed, _) = $0 { return true }; return false }) {
            XCTAssertFalse(state.excused.isEmpty, trace)
        }
        if deleted { XCTAssertNil(try storedToken(), trace) }
        if let frozen {
            XCTAssertEqual(try shared.data(for: "account.did:plc:sequence"), frozen, trace)
            XCTAssertEqual(try AccountManager(store: AccountStore(storage: shared)).account(did: "did:plc:sequence")?.dpopPrivateKeyRaw, sessionKey, trace)
        }
        if signedIn { XCTAssertEqual(try AccountStore(storage: shared).account(did: "did:plc:sequence")?.dpopPrivateKeyRaw, sessionKey, trace) }
        if signedIn && state.pending.isEmpty {
            let effective = try process.manager.account(did: "did:plc:sequence")?.refreshToken
            if effective != state.refreshToken {
                XCTAssertTrue(effective.map { state.excused.contains($0) } ?? false, trace)
            }
        }
        if state.replayed {
            XCTAssertTrue(events.events.contains { if case .ended(.refreshTokenReplayed, _) = $0 { return true }; return false }, trace)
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
            let fingerprint = "\(state.tokenRequests)/\(state.challenges)/\(jobs.filter { $0.result != nil }.count)/\(state.pending.count)"
            let heldAndAnswered = state.asleep && process.manager.refreshGate.waitForAnswers(upTo: 0)
            // An earlier sign-in's pending request cannot account for a newer job.
            let allJobsAccountedFor = jobs.allSatisfy { job in
                job.result != nil || state.asleep || state.pending.contains { $0.session == job.session }
            }
            if !requireFinished && allJobsAccountedFor && (heldAndAnswered || !state.pending.isEmpty) {
                quiet = fingerprint == previous ? quiet + 1 : 0
                if quiet >= 128 { return }
            } else { quiet = 0 }
            previous = fingerprint
            await Task.yield()
        }
        throw Failure.timeout(trace)
    }

    func finish() async throws {
        shared.fail(false)
        if !server.read().alive {
            try await settle(requireFinished: true)
            try check()
            return
        }
        if server.read().asleep { try await apply(.wake) }
        if !server.read().networkUp { try await apply(.networkUp) }
        try await drain()
        try await apply(.tick)
        if server.read().alive && signedIn {
            try await apply(.renew)
            let finalJob = process.snapshot().last!.id
            try await drain()
            if server.read().excused.isEmpty {
                guard case .success? = process.snapshot()[finalJob].result else {
                    return XCTFail("final timeline failed: \(trace)")
                }
                XCTAssertTrue(server.read().alive, trace)
            }
            if server.read().alive && server.read().excused.isEmpty {
                try await apply(.quit)
                try await apply(.renew)
                let relaunchedJob = process.snapshot().last!.id
                try await drain()
                guard case .success? = process.snapshot()[relaunchedJob].result else {
                    return XCTFail("relaunched timeline failed: \(trace)")
                }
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
