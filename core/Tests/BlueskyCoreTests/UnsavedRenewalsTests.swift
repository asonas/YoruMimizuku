import XCTest
@testable import BlueskyCore

final class UnsavedRenewalsTests: XCTestCase {
    func testTimerStoresNewestTokensWithoutAnotherRequest() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        world.storage.failWrites(false)
        try await world.clock.tick()
        try await eventually { world.manager.unsavedRenewals.isEmpty }
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.accessToken, "AR1")
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.scope, "SR1")
        XCTAssertEqual(world.clock.durations.first, .seconds(30))
        XCTAssertEqual(world.requests.value, 1)
        try await eventually { world.events.events.count == 2 }
        XCTAssertEqual(world.events.events, [.renewalNotSaved, .renewalSaved])
    }

    func testFailedTicksKeepTokensAndLoopRestartsAfterItEnds() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        for _ in 0..<3 {
            let before = world.storage.writeAttempts
            try await world.clock.tick()
            try await eventually { world.clock.pending == 1 }
            XCTAssertEqual(world.storage.writeAttempts, before + 1)
            XCTAssertFalse(world.manager.unsavedRenewals.isEmpty)
            XCTAssertEqual(world.events.events, [.renewalNotSaved])
        }
        world.storage.failWrites(false)
        try await world.clock.tick()
        try await eventually { world.manager.unsavedRenewals.isEmpty && world.clock.pending == 1 }
        try await world.clock.tick()
        try await eventually { world.clock.pending == 0 }
        world.storage.failWrites()
        try await world.renew("R1", to: "R2")
        try await eventually { world.clock.pending == 1 }
    }

    func testSecondRenewalSavesBothRotationsWithoutUpdateTokens() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        world.storage.failWrites(false)
        try await world.renew("R1", to: "R2")
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R2")
        XCTAssertTrue(world.manager.unsavedRenewals.isEmpty)
        XCTAssertEqual(world.events.events, [.renewalNotSaved, .renewalSaved])
    }

    func testTwoFailedRotationsOnlyWriteNewestTokensOnRecovery() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        try await world.renew("R1", to: "R2")
        world.storage.failWrites(false)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertEqual(world.storage.writtenRecords.compactMap(\.refreshToken), ["R0", "R2"])
    }

    func testReadsReturnNewestTokensAndLoggedOutAccountIsMissing() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.accessToken, "AR1")
        XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.scope, "SR1")
        XCTAssertEqual(try world.manager.current()?.refreshToken, "R1")
        XCTAssertEqual(try world.manager.current()?.accessToken, "AR1")
        XCTAssertEqual(try world.manager.current()?.scope, "SR1")
        world.storage.failWrites(false)
        try world.manager.remove(did: UnsavedWorld.did)
        XCTAssertNil(try world.manager.account(did: UnsavedWorld.did))
    }

    func testLogoutDropsRenewalsWithoutWritingAgain() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        world.storage.failWrites(false)
        try world.manager.remove(did: UnsavedWorld.did)
        XCTAssertTrue(world.manager.unsavedRenewals.isEmpty)
        let before = world.storage.writeAttempts
        try await world.clock.tick()
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertNil(try world.store.account(did: UnsavedWorld.did))
        XCTAssertEqual(world.storage.writeAttempts, before)
    }

    func testFailedLogoutNeverWritesTokensUntilNewSignIn() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let before = try world.storage.data(for: "account.\(UnsavedWorld.did)")
        world.storage.failRemoves()
        XCTAssertThrowsError(try world.manager.remove(did: UnsavedWorld.did))
        XCTAssertThrowsError(try world.signIn(token: "failed-sign-in"))
        world.storage.failWrites(false)
        try await world.clock.tick()
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        let stored = try world.store.account(did: UnsavedWorld.did)
        XCTAssertEqual(try world.manager.updateTokens(did: UnsavedWorld.did, session: Data([1]),
            accessToken: "AR1", refreshToken: "R1", scope: nil), stored)
        XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did), stored)
        XCTAssertEqual(try world.manager.current(), stored)
        XCTAssertEqual(try world.storage.data(for: "account.\(UnsavedWorld.did)"), before)
        try world.signIn(token: "new-session")
        try await world.renew("new-session", to: "new-renewal")
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "new-renewal")
    }

    func testLogoutDuringTokenUpdateLeavesTheRemainingRecordAlone() throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        let key = "account.\(UnsavedWorld.did)"
        let before = try world.storage.data(for: key)
        world.storage.failRemoves()
        let removalFailed = RenewalSignal()
        // The first read is after the first logout check and before the turn to write.
        world.storage.beforeNextRead(of: key) {
            do { try world.manager.remove(did: UnsavedWorld.did) } catch { removalFailed.signal() }
        }
        let account = try world.manager.updateTokens(did: UnsavedWorld.did, session: Data([1]),
            accessToken: "AX", refreshToken: "RX", scope: "SX")
        XCTAssertTrue(removalFailed.wait(upTo: 0))
        XCTAssertEqual(try world.storage.data(for: key), before)
        XCTAssertEqual(account, try world.store.account(did: UnsavedWorld.did))
    }

    func testLateAnswerAfterLogoutIgnoresUnreadableOtherAccount() async throws {
        let world = try UnsavedWorld()
        try world.signIn(did: "did:plc:y", token: "Y0")
        let request = Task.detached {
            try await world.manager.refreshGate.refresh(using: "R0") {
                try world.manager.remove(did: UnsavedWorld.did)
                world.storage.failReads(for: "account.did:plc:y")
                return UnsavedWorld.tokens("R1")
            }
        }
        _ = try await request.renewalValue()
        XCTAssertTrue(world.manager.unsavedRenewals.isEmpty)
        XCTAssertEqual(world.events.events, [])
    }

    func testSignInReplacesUnsavedTokensOnlyAfterSuccessfulSave() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        XCTAssertThrowsError(try world.signIn(token: "failed-sign-in"))
        XCTAssertFalse(world.manager.unsavedRenewals.isEmpty)
        world.storage.failWrites(false)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertEqual(try world.manager.current()?.refreshToken, "R1")
        world.storage.failWrites()
        try await world.renew("R1", to: "R2")
        world.storage.failWrites(false)
        try world.signIn(token: "new-session")
        XCTAssertTrue(world.manager.unsavedRenewals.isEmpty)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertEqual(try world.manager.current()?.refreshToken, "new-session")
    }

    func testAccountChangesWaitForARetryThatIsWriting() async throws {
        for change in ["remove", "removeAndAdvance", "signIn", "updateTokens"] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            try world.signIn(did: "did:plc:y", token: "Y0")
            try await world.failRenewal()
            world.storage.failWrites(false)
            let entered = RenewalSignal()
            let release = RenewalSignal()
            defer { release.signal() }
            world.storage.blockNextWrite(until: release, entered: entered)
            world.manager.unsavedRenewals.retry()
            XCTAssertTrue(entered.wait(upTo: 10), change)
            let started = RenewalSignal()
            let finished = RenewalSignal()
            DispatchQueue.global().async {
                defer { finished.signal() }
                started.signal()
                do {
                    switch change {
                    case "remove": try world.manager.remove(did: UnsavedWorld.did)
                    case "removeAndAdvance": _ = try world.manager.removeAndAdvance(did: UnsavedWorld.did)
                    case "signIn": try world.signIn(token: "new-session")
                    default:
                        try world.manager.updateTokens(did: UnsavedWorld.did, session: Data([1]),
                            accessToken: "AX", refreshToken: "RX", scope: nil)
                    }
                } catch { XCTFail("\(change): \(error)") }
            }
            XCTAssertTrue(started.wait(upTo: 10), change)
            XCTAssertFalse(finished.wait(upTo: 0.2), change)
            // Release even if an index-lock regression blocks this test's thread.
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { release.signal() }
            let start = Date()
            try world.manager.switchTo(did: "did:plc:y")
            XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.refreshToken, "R1", change)
            XCTAssertEqual(try world.manager.account(did: "did:plc:y")?.refreshToken, "Y0")
            XCTAssertLessThan(Date().timeIntervalSince(start), 5, change)
            release.signal()
            XCTAssertTrue(finished.wait(upTo: 10), change)
            if change == "remove" || change == "removeAndAdvance" {
                XCTAssertNil(try world.store.account(did: UnsavedWorld.did), change)
                XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10), change)
                XCTAssertNil(try world.store.account(did: UnsavedWorld.did), change)
            } else {
                let account = try XCTUnwrap(world.store.account(did: UnsavedWorld.did))
                XCTAssertEqual(account.refreshToken, change == "signIn" ? "new-session" : "RX", change)
                XCTAssertEqual(account.accessToken, change == "signIn" ? "Anew-session" : "AX", change)
            }
            XCTAssertEqual(try world.store.account(did: "did:plc:y")?.refreshToken, "Y0")
        }
    }

    func testOtherAccountsKeepTheirUnsavedRenewals() async throws {
        for change in ["remove", "signIn", "thirdAccount"] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            try world.signIn(did: "did:plc:y", token: "Y0")
            try await world.failRenewal()
            world.storage.failWrites(false)
            switch change {
            case "remove": try world.manager.remove(did: "did:plc:y")
            case "signIn": try world.signIn(did: "did:plc:y", token: "Y1")
            default: try world.signIn(did: "did:plc:z", token: "Z0")
            }
            XCTAssertFalse(world.manager.unsavedRenewals.isEmpty, change)
            XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.refreshToken, "R1", change)
            XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R0", change)
            XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10), change)
            XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1", change)
        }
    }

    func testOnlyOneRetryClockRuns() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try world.signIn(did: "did:plc:y", token: "Y0")
        try await world.failRenewal()
        try await world.renew("R1", to: "R2")
        try await world.renew("Y0", to: "Y1", did: "did:plc:y")
        try await eventually { world.clock.pending > 0 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(world.clock.pending, 1)
        XCTAssertEqual(world.clock.durations.count, 1)
        try await world.clock.tick()
        try await eventually { world.clock.pending > 0 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(world.clock.pending, 1)
        XCTAssertEqual(world.clock.durations.count, 2)
    }

    func testAlreadySavedOrNewerStoredTokensNeedNoRetryWrite() async throws {
        for token in ["R1", "R2"] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            try await world.failRenewal()
            world.storage.failWrites(false)
            var account = try XCTUnwrap(world.store.account(did: UnsavedWorld.did))
            account.refreshToken = token
            account.accessToken = "A\(token)"
            try world.store.save(account)
            let before = world.storage.writeAttempts
            XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
            XCTAssertEqual(world.storage.writeAttempts, before)
        }
    }

    func testGateCacheEvictionDoesNotLoseUnsavedTokens() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        for i in 0..<10 { try await world.renew("other-\(i)", to: "next-\(i)", did: "did:plc:other") }
        world.storage.failWrites(false)
        try await world.clock.tick()
        try await eventually { world.manager.unsavedRenewals.isEmpty }
        XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
    }

    func testOmittedRefreshTokenKeepsOldTokenForFollowingRenewal() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        world.storage.failWrites()
        try await world.renew(to: nil)
        world.storage.failWrites(false)
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        XCTAssertEqual(try world.manager.current()?.refreshToken, "R0")
        XCTAssertEqual(try world.manager.current()?.accessToken, "Anil")
        // The gate caches unrotated answers too; evict that answer before renewing again.
        for i in 0..<9 { try await world.renew("other-\(i)", to: "next-\(i)") }
        try await world.renew("R0", to: "R2")
        XCTAssertEqual(try world.manager.current()?.refreshToken, "R2")
    }

    func testTwoAccountsSaveIndependentlyEvenWhenOnlyOtherAccountIsRead() async throws {
        for secondFails in [false, true] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            try world.signIn(did: "did:plc:y", token: "Y0")
            try await world.failRenewal()
            world.storage.failWrites(secondFails)
            try await world.renew("Y0", to: "Y1", did: "did:plc:y")
            XCTAssertEqual(try world.manager.account(did: "did:plc:y")?.refreshToken, "Y1")
            world.storage.failWrites(false)
            try await world.clock.tick()
            try await eventually { world.manager.unsavedRenewals.isEmpty }
            XCTAssertEqual(try world.store.account(did: UnsavedWorld.did)?.refreshToken, "R1")
            XCTAssertEqual(try world.store.account(did: "did:plc:y")?.refreshToken, "Y1")
        }
    }

    @MainActor func testBlockedWriteDoesNotBlockMainActorAndRetriesCoalesce() async throws {
        let world = try UnsavedWorld()
        defer { world.finish() }
        try await world.failRenewal()
        let entered = RenewalSignal()
        let release = RenewalSignal()
        defer { release.signal() }
        world.storage.blockWrites(until: release, entered: entered)
        world.manager.unsavedRenewals.retry()
        let began = await entered.waitAsync()
        XCTAssertTrue(began)
        world.storage.failWrites(false)
        let start = Date()
        XCTAssertEqual(try world.manager.account(did: UnsavedWorld.did)?.refreshToken, "R1")
        XCTAssertEqual(try world.manager.current()?.refreshToken, "R1")
        XCTAssertEqual(try world.manager.summaries().count, 1)
        XCTAssertEqual(try world.manager.allDIDs().count, 1)
        try world.manager.switchTo(did: UnsavedWorld.did)
        try world.manager.updateTokens(did: UnsavedWorld.did, session: Data([1]), accessToken: "AR1", refreshToken: "R1", scope: nil)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let timeout = Date()
        XCTAssertFalse(world.manager.unsavedRenewals.retry(upTo: 0.05))
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(timeout), 0.04)
        XCTAssertLessThan(Date().timeIntervalSince(timeout), 5)
        for _ in 0..<100 { world.manager.unsavedRenewals.retry() }
        let firstWaiter = RenewalSignal()
        let secondWaiter = RenewalSignal()
        DispatchQueue.global().async {
            XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
            firstWaiter.signal()
        }
        DispatchQueue.global().async {
            XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
            secondWaiter.signal()
        }
        let attempts = world.storage.writeAttempts
        release.signal()
        try await eventually { world.manager.unsavedRenewals.isEmpty }
        XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
        let firstFinished = await firstWaiter.waitAsync()
        let secondFinished = await secondWaiter.waitAsync()
        XCTAssertTrue(firstFinished)
        XCTAssertTrue(secondFinished)
        XCTAssertLessThanOrEqual(world.storage.writeAttempts, attempts + 1)
    }

    func testUnreadableIndexOrRecordKeepsTokensUntilRecovery() async throws {
        for key in ["accounts.index", "account.\(UnsavedWorld.did)"] {
            let world = try UnsavedWorld()
            defer { world.finish() }
            world.storage.failReads(for: key)
            try await world.renew()
            XCTAssertFalse(world.manager.unsavedRenewals.isEmpty)
            world.storage.failReads(for: key, false)
            XCTAssertTrue(world.manager.unsavedRenewals.retry(upTo: 10))
            XCTAssertEqual(try world.manager.current()?.refreshToken, "R1")
        }
    }

    func testAddStillThrowsWhenSaveFails() throws {
        let world = try UnsavedWorld()
        world.storage.failWrites()
        XCTAssertThrowsError(try world.signIn())
    }
}
