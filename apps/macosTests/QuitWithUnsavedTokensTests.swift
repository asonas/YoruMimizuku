import AppKit
import XCTest
import BlueskyCore
import YoruMimizukuKit
import PlatformApple

@MainActor
final class QuitWithUnsavedTokensTests: XCTestCase {
    private func delegate(_ world: PostingWorld, limit: TimeInterval = 10) -> AppDelegate {
        let delegate = AppDelegate()
        delegate.sessionGuard = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
            workspace: NotificationCenter(), app: NotificationCenter(), quitLimit: limit)
        return delegate
    }

    func testOnlyUnsavedTokensAreStoredBeforeReply() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        world.storage.failWrites()
        try await world.renew()
        world.storage.failWrites(false)
        let delegate = delegate(world)
        let replied = PostingSignal()
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(allowed)
            XCTAssertEqual(try? world.store.account(did: PostingWorld.did)?.refreshToken, "rtk1")
            XCTAssertEqual(try? AccountManager(store: world.store).current()?.refreshToken, "rtk1")
            replied.signal()
        }
        XCTAssertFalse(delegate.sessionGuard.awaitsAnswer)
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        try await replied.waitAsync()
    }

    func testRefusedStorageRepliesWithoutQuestionBeforeLimit() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        world.storage.failWrites()
        try await world.renew()
        let delegate = delegate(world, limit: 60)
        let center = world.center(QuitUnsavedStore(), server: PostingServer())
        delegate.quitGuard = QuitGuard(drafts: center) { _ in XCTFail("No question expected"); return false }
        let replied = PostingSignal()
        let start = Date()
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(allowed)
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
            replied.signal()
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        try await replied.waitAsync()
    }

    func testBlockedWriteRepliesAtLimit() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        world.storage.failWrites()
        try await world.renew()
        world.storage.failWrites(false)
        let release = PostingSignal()
        let entered = PostingSignal()
        defer { release.signal() }
        world.storage.blockWrites(release: release, entered: entered)
        let delegate = delegate(world, limit: 0.2)
        let replied = PostingSignal()
        let start = Date()
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(allowed)
            XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.2)
            XCTAssertLessThan(Date().timeIntervalSince(start), 5)
            XCTAssertFalse(release.isSet)
            replied.signal()
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        try await entered.waitAsync()
        try await replied.waitAsync()
        release.signal()
        try await postingEventually { world.manager.unsavedRenewals.isEmpty }
    }

    func testAnswerWhileQuittingIsRetriedAfterOneFailedSave() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        let answer = PostingSignal()
        let sent = PostingSignal()
        defer { answer.signal() }
        world.storage.failOnce()
        let request = Task.detached {
            try await world.manager.refreshGate.refresh(using: "rtk0") {
                sent.signal()
                try await answer.waitAsync()
                return try PostingWorld.tokens(1)
            }
        }
        try await sent.waitAsync()
        let delegate = delegate(world)
        let replied = PostingSignal()
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(allowed)
            XCTAssertEqual(try? world.store.account(did: PostingWorld.did)?.refreshToken, "rtk1")
            replied.signal()
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        answer.signal()
        try await replied.waitAsync()
        _ = try await request.value
    }

    func testTextTypedAtEveryMainActorTurnIsSavedAtReply() async throws {
        for turn in 0..<40 {
            let world = try PostingWorld()
            defer { world.finish(); world.manager.refreshGate.release(.quit) }
            world.storage.failWrites()
            try await world.renew()
            world.storage.failWrites(false)
            let release = PostingSignal()
            let entered = PostingSignal()
            defer { release.signal() }
            world.storage.blockWrites(release: release, entered: entered)
            let store = QuitUnsavedStore()
            let center = world.center(store, server: PostingServer())
            let draft = center.drafts(for: PostingWorld.did).compose(text: "initial")
            defer { draft.abandon() }
            let saved = await draft.save()
            XCTAssertTrue(saved, "turn=\(turn)")
            store.beforeSave = {
                XCTAssertEqual(try? world.store.account(did: PostingWorld.did)?.refreshToken, "rtk1", "turn=\(turn)")
            }
            let delegate = delegate(world)
            delegate.quitGuard = QuitGuard(drafts: center) { _ in XCTFail("turn=\(turn)"); return false }
            let replied = PostingSignal()
            var typed = false
            delegate.replyToTermination = { _, allowed in
                XCTAssertTrue(allowed, "turn=\(turn)")
                XCTAssertEqual(store.text(draft.id), draft.composer.text, "turn=\(turn)")
                replied.signal()
            }
            XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater, "turn=\(turn)")
            let typing = Task { @MainActor in
                for _ in 0..<turn { await Task.yield() }
                draft.composer.text.append(" typed")
                typed = true
            }
            try await entered.waitAsync()
            for _ in 0..<10 { await Task.yield() }
            release.signal()
            try await replied.waitAsync()
            let deadline = Date().addingTimeInterval(15)
            while !typed && Date() < deadline { await Task.yield() }
            XCTAssertTrue(typed, "turn=\(turn)")
            guard typed else { typing.cancel(); continue }
            await typing.value
        }
    }

    func testContinueEditingKeepsRetryAndReleasesNewRenewals() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        world.storage.failWrites()
        try await world.renew()
        let store = QuitUnsavedStore()
        store.fails = true
        let center = world.center(store, server: PostingServer())
        let draft = center.drafts(for: PostingWorld.did).compose(text: "keep editing")
        defer { draft.abandon() }
        let delegate = delegate(world)
        var questions = 0
        delegate.quitGuard = QuitGuard(drafts: center) { _ in questions += 1; return false }
        let replied = PostingSignal()
        delegate.replyToTermination = { _, allowed in XCTAssertFalse(allowed); replied.signal() }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        try await replied.waitAsync()
        XCTAssertEqual(questions, 1)
        world.storage.failWrites(false)
        try await world.clock.tick()
        try await postingEventually { world.manager.unsavedRenewals.isEmpty }
        XCTAssertEqual(try world.store.account(did: PostingWorld.did)?.refreshToken, "rtk1")
        let renewed = PostingSignal()
        let task = Task { try await world.renew(2); renewed.signal() }
        try await renewed.waitAsync()
        try await task.value
        XCTAssertEqual(try world.store.account(did: PostingWorld.did)?.refreshToken, "rtk2")
    }

    func testQuitWaitsForAcceptedDraftDeletion() async throws {
        let world = try PostingWorld()
        defer { world.finish(); world.manager.refreshGate.release(.quit) }
        let store = QuitUnsavedStore()
        let release = PostingSignal()
        let entered = PostingSignal()
        defer { release.signal() }
        store.deletion = (release, entered)
        let server = PostingServer(expiries: [PostingServer.create])
        let center = world.center(store, server: server)
        let draft = center.drafts(for: PostingWorld.did).compose(text: "accepted")
        defer { draft.abandon() }
        let saved = await draft.save()
        XCTAssertTrue(saved)
        world.storage.failWrites()
        let sent = PostingSignal()
        let posting = Task { await draft.submit(); sent.signal() }
        try await entered.waitAsync()
        let delegate = delegate(world)
        delegate.quitGuard = QuitGuard(drafts: center) { _ in XCTFail("No question expected"); return false }
        let replied = PostingSignal()
        delegate.replyToTermination = { _, allowed in
            XCTAssertTrue(allowed)
            XCTAssertNil(store.text(draft.id))
            replied.signal()
        }
        XCTAssertEqual(delegate.applicationShouldTerminate(.shared), .terminateLater)
        for _ in 0..<40 { await Task.yield() }
        XCTAssertFalse(replied.isSet)
        release.signal()
        try await replied.waitAsync()
        try await sent.waitAsync()
        await posting.value
        let published = await server.published
        XCTAssertEqual(published.count, 1)
    }
}

private final class QuitUnsavedStore: DraftStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [UUID: SavedDraft] = [:]
    var fails = false
    var beforeSave: (@Sendable () -> Void)?
    var deletion: (PostingSignal, PostingSignal)?
    func text(_ id: UUID) -> String? { lock.withLock { records[id]?.text } }
    func list(account: String) async throws -> DraftListing { DraftListing() }
    func read(_ id: UUID, account: String) async throws -> OpenedDraft {
        try lock.withLock { OpenedDraft(draft: try XCTUnwrap(records[id])) }
    }
    func save(_ draft: SavedDraft) async throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        beforeSave?()
        lock.withLock { records[draft.id] = draft }
    }
    func delete(_ id: UUID, account: String) async throws {
        if let deletion { deletion.1.signal(); try await deletion.0.waitAsync() }
        lock.withLock { records[id] = nil }
    }
}
