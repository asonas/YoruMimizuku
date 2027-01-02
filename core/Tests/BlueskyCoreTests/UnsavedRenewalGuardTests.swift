#if os(macOS)
import AppKit
import XCTest
import BlueskyCore
import PlatformApple

@MainActor
final class UnsavedRenewalGuardTests: XCTestCase {
    func testClosingThePasswordPromptDoesNotAskAgainAtOnce() async throws {
        for retry in [false, true] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            let app = NotificationCenter()
            let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
                workspace: NotificationCenter(), app: app)
            defer { guarder.cancelQuit() }
            if retry { try await world.failRenewal() }
            world.storage.failWrites()
            let entered = RenewalSignal()
            let release = RenewalSignal()
            defer { release.signal() }
            world.storage.blockWrites(until: release, entered: entered)
            let before = world.storage.writeAttempts
            let write = Task.detached {
                if retry {
                    XCTAssertFalse(world.manager.unsavedRenewals.retry(upTo: 10))
                } else {
                    try await world.renew()
                }
            }
            let began = await entered.waitAsync()
            XCTAssertTrue(began)
            XCTAssertTrue(world.manager.unsavedRenewals.isWriting)
            app.post(name: NSApplication.didResignActiveNotification, object: nil)
            release.signal()
            try await write.value
            try await eventually {
                !world.manager.unsavedRenewals.isWriting && !world.manager.unsavedRenewals.isEmpty
            }
            XCTAssertEqual(world.storage.writeAttempts, before + 1)

            app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            // Lets a wrong retry start; one that is still queued would be merged with the next.
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertFalse(world.manager.unsavedRenewals.retry(upTo: 10))
            XCTAssertEqual(world.storage.writeAttempts, before + 2)

            app.post(name: NSApplication.didResignActiveNotification, object: nil)
            app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            try await eventually {
                world.storage.writeAttempts == before + 3 && !world.manager.unsavedRenewals.isWriting
            }
            XCTAssertEqual(world.storage.writeAttempts, before + 3)
        }
    }

    func testSleepWakeActivationAndTerminationRetrySaving() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: workspace, app: app)
        defer { guarder.cancelQuit() }
        try await world.failRenewal()
        world.storage.failWrites(false)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)

        world.storage.failWrites()
        try await world.renew("R1", to: "R2")
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        let entered = RenewalSignal()
        let release = RenewalSignal()
        defer { release.signal() }
        world.storage.blockWrites(until: release, entered: entered)
        let before = world.storage.writeAttempts
        let start = Date()
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let began = await entered.waitAsync()
        XCTAssertTrue(began)
        release.signal()
        XCTAssertFalse(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertEqual(world.storage.writeAttempts, before + 2)

        let activeBefore = world.storage.writeAttempts
        app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try await eventually { world.storage.writeAttempts == activeBefore + 1 }
        world.storage.failWrites(false)
        app.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R2")
    }

    func testPrepareToQuitSavesAndImmediateFailuresReturnPromptly() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter(), quitLimit: 10)
        defer { guarder.cancelQuit() }
        try await world.failRenewal()
        let start = Date()
        await guarder.prepareToQuit()
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertFalse(world.manager.unsavedRenewals.isEmpty)
        guarder.cancelQuit()
        world.storage.failWrites(false)
        await guarder.prepareToQuit()
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
    }

    func testBlockedWriteBoundsQuitAndSleepWaits() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let release = RenewalSignal()
        defer { release.signal() }
        world.storage.blockWrites(until: release, entered: RenewalSignal())
        let workspace = NotificationCenter()
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: workspace, app: NotificationCenter(), sleepLimit: 0.05, quitLimit: 0.05)
        defer { guarder.cancelQuit() }
        let quit = Date()
        await guarder.prepareToQuit()
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(quit), 0.04)
        XCTAssertLessThan(Date().timeIntervalSince(quit), 5)
        let sleep = Date()
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(sleep), 0.04)
        XCTAssertLessThan(Date().timeIntervalSince(sleep), 5)
        release.signal()
        world.storage.failWrites(false)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
    }

    func testUnansweredRequestAndStuckSaveShareOneLimit() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let release = RenewalSignal()
        let entered = RenewalSignal()
        defer { release.signal() }
        world.storage.blockWrites(until: release, entered: entered)
        world.manager.unsavedRenewals.retry()
        XCTAssertTrue(entered.wait(upTo: 10))
        let sent = RenewalSignal()
        let (answer, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        _ = Task.detached { [manager = world.manager] in
            try await manager.refreshGate.refresh(using: "Y0") {
                sent.signal()
                for await _ in answer {}
                return UnsavedWorld.tokens("Y1", did: "did:plc:y")
            }
        }
        XCTAssertTrue(sent.wait(upTo: 10))

        for way in ["prepareToQuit", "willTerminate", "willSleep"] {
            var passed = false
            // Two full waits never end before twice the limit, but load can slow a correct one,
            // so one quick try is proof and a slow try is repeated with a longer limit.
            for limit in [0.2, 0.5, 1, 2] {
                let app = NotificationCenter()
                let workspace = NotificationCenter()
                let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
                    workspace: workspace, app: app, sleepLimit: limit, quitLimit: limit)
                defer {
                    guarder.cancelQuit()
                    workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
                }
                let start = ProcessInfo.processInfo.systemUptime
                switch way {
                case "prepareToQuit": await guarder.prepareToQuit()
                case "willTerminate": app.post(name: NSApplication.willTerminateNotification, object: nil)
                default: workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                XCTAssertTrue(guarder.awaitsAnswer, "\(way), limit \(limit)")
                XCTAssertTrue(world.manager.unsavedRenewals.isWriting, "\(way), limit \(limit)")
                if elapsed < limit * 1.8 {
                    passed = true
                    break
                }
            }
            XCTAssertTrue(passed, "\(way) did not finish within one shared limit")
        }
    }

    func testAnswerDuringQuitRetriesItsFirstFailedSave() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        // The failure callback recovers storage before the answer is marked complete.
        let storage = UnreliableStorage()
        let store = AccountStore(storage: storage)
        try store.save(try XCTUnwrap(world.store.account(did: UnsavedWorld.did)))
        let manager = AccountManager(store: store, wait: world.clock.wait, onEvent: { event in
            if event == .renewalNotSaved { storage.failWrites(false) }
        })
        storage.failWrites()
        let sent2 = RenewalSignal()
        let answer2 = RenewalSignal()
        defer { answer2.signal() }
        let request2 = Task.detached {
            try await manager.refreshGate.refresh(using: "R0") {
                sent2.signal()
                guard await answer2.waitAsync() else { throw URLError(.timedOut) }
                return UnsavedWorld.tokens("R1")
            }
        }
        let began2 = await sent2.waitAsync()
        XCTAssertTrue(began2)
        let retryGuard = SessionGuard(gate: manager.refreshGate, unsaved: manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter(), quitLimit: 10)
        defer { retryGuard.cancelQuit() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { answer2.signal() }
        await retryGuard.prepareToQuit()
        XCTAssertEqual(try store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        _ = try await request2.renewalValue()
    }

    func testOtherAccountsUnansweredRequestDoesNotDelaySaving() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let sent = RenewalSignal()
        let answer = RenewalSignal()
        defer { answer.signal() }
        let request = Task.detached { [manager = world.manager] in
            try await manager.refreshGate.refresh(using: "Y0") {
                sent.signal()
                guard await answer.waitAsync() else { throw URLError(.timedOut) }
                return UnsavedWorld.tokens("Y1", did: "did:plc:y")
            }
        }
        let began = await sent.waitAsync()
        XCTAssertTrue(began)
        world.storage.failWrites(false)
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter(), quitLimit: 0.1)
        defer { guarder.cancelQuit() }
        await guarder.prepareToQuit()
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        XCTAssertTrue(guarder.awaitsAnswer)
        answer.signal()
        _ = try await request.renewalValue()
    }

    func testWouldLoseTokensIncludesUnsavedTokensAlone() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter())
        XCTAssertFalse(guarder.wouldLoseTokens)
        try await world.failRenewal()
        XCTAssertFalse(guarder.awaitsAnswer)
        XCTAssertTrue(guarder.wouldLoseTokens)
        world.storage.failWrites(false)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertFalse(guarder.wouldLoseTokens)
    }

    func testCancelQuitLeavesPeriodicRetryRunning() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter())
        await guarder.prepareToQuit()
        guarder.cancelQuit()
        world.storage.failWrites(false)
        try await world.clock.tick()
        try await eventually { world.manager.unsavedRenewals.isEmpty }
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
    }

    func testGuardedAccountsConnectsSleepToUnsavedRenewals() async throws {
        let storage = UnreliableStorage()
        let accounts = GuardedAccounts(storage: storage)
        let login = OAuthLoginResult(did: UnsavedWorld.did, pds: URL(string: "https://pds.example")!,
            authorizationServerIssuer: "https://issuer.example", tokens: UnsavedWorld.tokens("R0"))
        try accounts.manager.add(loginResult: login, handle: nil, dpopPrivateKeyRaw: Data([1]))
        storage.failWrites()
        _ = try await accounts.manager.refreshGate.refresh(using: "R0") { UnsavedWorld.tokens("R1") }
        storage.failWrites(false)
        let workspace = NSWorkspace.shared.notificationCenter
        defer {
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            withExtendedLifetime(accounts) {}
        }
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        XCTAssertEqual(try AccountStore(storage: storage).account(did: UnsavedWorld.did)?.refreshToken, "R1")
    }
}
#endif
