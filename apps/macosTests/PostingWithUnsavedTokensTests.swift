import XCTest
import AppKit
import PlatformApple
import BlueskyCore
import YoruMimizukuKit

@MainActor
final class PostingWithUnsavedTokensTests: XCTestCase {
    nonisolated(unsafe) private var roots: [URL] = []
    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots = []
        super.tearDown()
    }
    private func folder() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        roots.append(root)
        return root
    }
    enum Kind: String, CaseIterable {
        case text, image, video, reply, quote, quoteImage, quoteVideo, mention, replyField
        var image: Bool { self == .image || self == .quoteImage }
        var video: Bool { self == .video || self == .quoteVideo }
        var quote: Bool { self == .quote || self == .quoteImage || self == .quoteVideo }
        var reply: Bool { self == .reply || self == .replyField }
        var text: String { self == .mention ? "hello @parent.example" : "hello" }
        var calls: [String] {
            (image ? [PostingServer.blob] : []) + (video ? [PostingServer.auth, "app.bsky.video.uploadVideo", "app.bsky.video.getJobStatus"] : [])
                + (self == .mention ? [PostingServer.profile] : [])
                + (reply ? [PostingServer.parent] : []) + [PostingServer.create]
        }
    }
    enum Saving: String, CaseIterable { case works, fails, logoutAfterRenewal, logoutAtAnswer }

    func testEveryCombination() async throws {
        let start = Date()
        var combinations = 0
        for kind in Kind.allCases {
            for expiry in ["none"] + kind.calls {
                for saving in Saving.allCases {
                    for result in PostingResult.allCases {
                        let label = "kind=\(kind) expiry=\(expiry) saving=\(saving) result=\(result)"
                        do { try await combination(kind, expiry: expiry, saving: saving, result: result, label: label) }
                        catch { XCTFail("\(label): \(error)") }
                        combinations += 1
                    }
                }
            }
        }
        print("Posting combinations: \(combinations), \(Date().timeIntervalSince(start)) seconds")
    }

    func testPostHeldBySleepIsPublishedOnceAfterWake() async throws {
        for refuses in [false, true] {
            let label = "refuses=\(refuses)"
            let world = try PostingWorld()
            defer { world.finish(); world.manager.refreshGate.release(.sleep) }
            let workspace = NotificationCenter()
            let app = NotificationCenter()
            let guarder = SessionGuard(gate: world.manager.refreshGate, unsaved: world.manager.unsavedRenewals,
                                       workspace: workspace, app: app)
            let server = PostingServer(expiries: [PostingServer.create])
            let root = folder()
            let files = DraftFileStore(root: root)
            let center = world.center(files, server: server)
            let draft = center.drafts(for: PostingWorld.did).compose(text: "held during sleep")
            defer { draft.abandon() }
            let saved = await draft.save()
            XCTAssertTrue(saved, label)
            world.storage.failWrites(refuses)
            var posted = 0
            draft.onPosted = { posted += 1 }
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
            let done = PostingSignal()
            let task = Task { await draft.submit(); done.signal() }
            let deadline = Date().addingTimeInterval(15)
            while await server.requests[PostingServer.create, default: 0] == 0 && Date() < deadline {
                await Task.yield()
            }
            for _ in 0..<40 { await Task.yield() }
            let requests = await server.requests
            let tokens = await server.tokenRequests
            let published = await server.published
            XCTAssertEqual(requests[PostingServer.create], 1, label)
            XCTAssertEqual(tokens, 0, label)
            XCTAssertTrue(published.isEmpty, label)
            XCTAssertEqual(posted, 0, label)
            let disk = try await files.read(draft.id, account: PostingWorld.did)
            XCTAssertEqual(disk.draft.text, "held during sleep", label)
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            try await done.waitAsync()
            await task.value
            let final = await server.published
            XCTAssertEqual(final.count, 1, label)
            XCTAssertEqual(posted, 1, label)
            XCTAssertNil(draft.composer.errorMessage, label)
            try await assertGone(files, root: root, label: label)
            withExtendedLifetime(guarder) {}
        }
    }

    private func combination(_ kind: Kind, expiry: String, saving: Saving, result: PostingResult, label: String) async throws {
        let world = try PostingWorld()
        defer { world.finish() }
        let server = PostingServer(expiries: expiry == "none" ? [] : [expiry], result: result)
        let root = folder()
        let files = DraftFileStore(root: root)
        let center = world.center(files, server: server)
        let draft = kind == .replyField ? nil : center.drafts(for: PostingWorld.did).compose(
            replyTo: kind.reply ? PostingWorld.parent : nil, quoting: kind.quote ? PostingWorld.parent : nil, text: kind.text)
        defer { draft?.abandon() }
        let vm = draft?.composer ?? ComposerViewModel(
            submitter: LiveComposer(accountManager: world.manager, accountDID: PostingWorld.did, http: server),
            replyParent: PostingWorld.parent)
        vm.text = kind.text
        if kind.image { vm.images = [ComposeImage(data: Data([1, 2, 3]), mimeType: "image/png", alt: "image alt")] }
        if kind.video { vm.video = ComposeVideo(data: Data([3, 2, 1]), mimeType: "video/mp4", alt: "video alt", filename: "clip.mp4") }
        if let draft { let saved = await draft.save(); XCTAssertTrue(saved, label) }
        let images = vm.images
        let video = vm.video
        var posted = 0
        if let draft { draft.onPosted = { posted += 1 } } else { vm.onPosted = { posted += 1 } }
        if saving == .fails { world.storage.failWrites() }
        if saving == .logoutAfterRenewal {
            // A token answer is saved before the retried endpoint is reached.
            let renewedCall = expiry == "none" || expiry.hasPrefix("app.bsky.video.") ? PostingServer.create : expiry
            await server.hook(renewedCall) {
                _ = try world.manager.removeAndAdvance(did: PostingWorld.did)
            }
        }
        if saving == .logoutAtAnswer {
            await server.hook(PostingServer.create) { _ = try world.manager.removeAndAdvance(did: PostingWorld.did) }
        }
        try await submit(draft, vm: vm, label: label)
        let published = await server.published
        let serverRequests = await server.requests
        XCTAssertEqual(serverRequests[PostingServer.create],
                       expiry == PostingServer.create || expiry.hasPrefix("app.bsky.video.") ? 2 : 1, label)
        XCTAssertEqual(published.count, result.publishes ? 1 : 0, label)
        XCTAssertEqual(posted, result == .accepted ? 1 : 0, label)
        if result == .accepted {
            XCTAssertNil(vm.errorMessage, label)
            if let record = published.first { try checkRecord(record, kind: kind, label: label) }
            try await assertGone(files, root: root, label: label)
        } else {
            XCTAssertNotNil(vm.errorMessage, label)
            if let draft {
                let saved = await draft.save()
                XCTAssertTrue(saved, label)
                let disk = try await files.read(draft.id, account: PostingWorld.did).draft
                XCTAssertEqual(disk.text, kind.text, label)
                XCTAssertEqual(disk.images, images, label)
                XCTAssertEqual(disk.video, video, label)
                XCTAssertEqual(disk.replyParent?.id, kind.reply ? PostingWorld.parentURI : nil, label)
                XCTAssertEqual(disk.quotedPost?.id, kind.quote ? PostingWorld.parentURI : nil, label)
            } else { XCTAssertEqual(vm.text, kind.text, label) }
        }
        let requests = await server.tokenRequests
        world.storage.failWrites(false)
        if saving == .fails && expiry != "none" {
            try await world.clock.tick()
            try await postingEventually { world.manager.unsavedRenewals.isEmpty }
            let newest = await server.generation
            XCTAssertEqual(try world.store.account(did: PostingWorld.did)?.refreshToken, "rtk\(newest)", label)
            let next = AccountManager(store: world.store)
            XCTAssertEqual(try next.current()?.refreshToken, "rtk\(newest)", label)
        }
        if saving == .logoutAfterRenewal || saving == .logoutAtAnswer {
            world.manager.unsavedRenewals.retry()
            XCTAssertNil(try world.store.account(did: PostingWorld.did), label)
        }
        let finalRequests = await server.tokenRequests
        let violations = await server.violations
        XCTAssertEqual(finalRequests, requests, label)
        XCTAssertTrue(violations.isEmpty, "\(label): \(violations)")
        if result == .accepted {
            XCTAssertEqual(posted, 1, label)
            XCTAssertNil(vm.errorMessage, label)
            try await assertGone(files, root: root, label: label)
        }
    }

    private func submit(_ draft: ComposerDraft?, vm: ComposerViewModel, label: String = "") async throws {
        let done = PostingSignal()
        let task = Task { if let draft { await draft.submit() } else { await vm.submit() }; done.signal() }
        do { try await done.waitAsync() }
        catch { task.cancel(); XCTFail("Submission timed out: \(label)"); throw error }
        await task.value
    }
    private func assertGone(_ files: DraftFileStore, root: URL, label: String) async throws {
        let listing = try await files.list(account: PostingWorld.did)
        XCTAssertTrue(listing.drafts.isEmpty, label)
        let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        XCTAssertFalse(entries.contains { $0.lastPathComponent == "draft.json" || UUID(uuidString: $0.lastPathComponent) != nil }, label)
    }
    private func checkRecord(_ data: Data, kind: Kind, label: String) throws {
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any], label)
        let record = try XCTUnwrap(body["record"] as? [String: Any], label)
        XCTAssertEqual(record["text"] as? String, kind.text, label)
        let reply = record["reply"] as? [String: [String: String]]
        XCTAssertEqual(reply?["parent"]?["uri"], kind.reply ? PostingWorld.parentURI : nil, label)
        XCTAssertEqual(reply?["root"]?["uri"], kind.reply ? PostingWorld.parentURI : nil, label)
        let embed = record["embed"] as? [String: Any]
        let type: String? = kind.quote ? (kind.image || kind.video ? "app.bsky.embed.recordWithMedia" : "app.bsky.embed.record")
            : kind.image ? "app.bsky.embed.images" : kind.video ? "app.bsky.embed.video" : nil
        XCTAssertEqual(embed?["$type"] as? String, type, label)
        if kind.quote {
            let quoted = kind.image || kind.video ? (embed?["record"] as? [String: Any])?["record"] : embed?["record"]
            XCTAssertEqual((quoted as? [String: String])?["uri"], PostingWorld.parentURI, label)
        }
        let media = kind.quote ? embed?["media"] as? [String: Any] : embed
        if kind.image {
            let images = media?["images"] as? [[String: Any]]
            XCTAssertEqual(images?.count, 1, label)
            XCTAssertEqual(images?.first?["alt"] as? String, "image alt", label)
        }
        if kind.video {
            XCTAssertEqual(media?["$type"] as? String, "app.bsky.embed.video", label)
            XCTAssertEqual(media?["alt"] as? String, "video alt", label)
            XCTAssertNotNil(media?["video"], label)
        }
        if kind == .mention { XCTAssertEqual((record["facets"] as? [Any])?.count, 1, label) }
    }

    func testTwoVideoRenewals() async throws {
        for secondFails in [false, true] {
            let world = try PostingWorld()
            defer { world.finish() }
            world.storage.failWrites()
            let server = PostingServer(expiries: [PostingServer.auth, PostingServer.create])
            await server.hook(PostingServer.auth) { world.storage.failWrites(secondFails) }
            let files = DraftFileStore(root: folder())
            let center = world.center(files, server: server)
            let draft = center.drafts(for: PostingWorld.did).compose(text: "video")
            defer { draft.abandon() }
            draft.composer.video = ComposeVideo(data: Data([1]), mimeType: "video/mp4", filename: "clip.mp4")
            let saved = await draft.save()
            XCTAssertTrue(saved)
            var posted = 0
            draft.onPosted = { posted += 1 }
            try await submit(draft, vm: draft.composer)
            XCTAssertEqual(posted, 1)
            XCTAssertNil(draft.composer.errorMessage)
            if secondFails {
                world.storage.failWrites(false)
                try await world.clock.tick()
                try await postingEventually { world.manager.unsavedRenewals.isEmpty }
            }
            XCTAssertEqual(try AccountManager(store: world.store).current()?.refreshToken, "rtk2")
            let published = await server.published
            let requests = await server.tokenRequests
            let violations = await server.violations
            XCTAssertEqual(published.count, 1)
            XCTAssertEqual(requests, 2)
            XCTAssertTrue(violations.isEmpty)
            let listing = try await files.list(account: PostingWorld.did)
            XCTAssertTrue(listing.drafts.isEmpty)
            let nextLaunch = AccountManager(store: world.store)
            try await LiveServiceContext(accountManager: nextLaunch, config: .yoruMimizuku, http: server).refreshSession()
            XCTAssertEqual(try nextLaunch.current()?.refreshToken, "rtk3")
            let nextViolations = await server.violations
            XCTAssertTrue(nextViolations.isEmpty)
        }
    }

    func testEditsWhileSending() async throws {
        for empty in [false, true] {
            let world = try PostingWorld()
            defer { world.finish() }
            let root = folder()
            let files = DraftFileStore(root: root)
            let server = PostingServer(expiries: [PostingServer.create])
            let center = world.center(files, server: server)
            let draft = center.drafts(for: PostingWorld.did).compose(text: "original")
            defer { draft.abandon() }
            let saved = await draft.save()
            XCTAssertTrue(saved)
            world.storage.failWrites()
            var closed = 0
            var earlier = 0
            draft.onPosted = { closed += 1 }
            draft.onPostedEarlierVersion = { earlier += 1 }
            await server.hook(PostingServer.create) { await MainActor.run { draft.composer.text = empty ? "" : "original appended" } }
            try await submit(draft, vm: draft.composer)
            let published = await server.published
            XCTAssertEqual(published.count, 1)
            XCTAssertNil(draft.composer.errorMessage)
            XCTAssertEqual(draft.hasSentEarlierVersion, !empty)
            XCTAssertEqual(earlier, empty ? 0 : 1)
            XCTAssertEqual(closed, empty ? 1 : 0)
            if empty { try await assertGone(files, root: root, label: "empty") }
            else {
                let saved = await draft.save()
                XCTAssertTrue(saved)
                let disk = try await files.read(draft.id, account: PostingWorld.did)
                XCTAssertEqual(disk.draft.text, "original appended")
            }
        }
    }

    func testUnreadableStorageDoesNotSend() async throws {
        let world = try PostingWorld()
        defer { world.finish() }
        let server = PostingServer()
        let files = DraftFileStore(root: folder())
        let center = world.center(files, server: server)
        let draft = center.drafts(for: PostingWorld.did).compose(text: "kept")
        defer { draft.abandon() }
        world.storage.failReads()
        try await submit(draft, vm: draft.composer)
        XCTAssertNotNil(draft.composer.errorMessage)
        XCTAssertEqual(draft.composer.text, "kept")
        let published = await server.published
        XCTAssertTrue(published.isEmpty)
        world.storage.failReads(false)
    }

    func testLogoutDuringVideoUpload() async throws {
        for expiry in [false, true] {
            for result in [PostingResult.accepted, .badRequest] {
                let world = try PostingWorld()
                defer { world.finish() }
                let server = PostingServer(expiries: expiry ? [PostingServer.create] : [], result: result)
                await server.hook("app.bsky.video.getJobStatus") { _ = try world.manager.removeAndAdvance(did: PostingWorld.did) }
                let files = DraftFileStore(root: folder())
                let center = world.center(files, server: server)
                let draft = center.drafts(for: PostingWorld.did).compose(text: "video")
                defer { draft.abandon() }
                draft.composer.video = ComposeVideo(data: Data([1]), mimeType: "video/mp4", filename: "clip.mp4")
                let saved = await draft.save()
                XCTAssertTrue(saved)
                var posted = 0
                draft.onPosted = { posted += 1 }
                try await submit(draft, vm: draft.composer)
                XCTAssertEqual(posted, result == .accepted ? 1 : 0)
                let published = await server.published
                let violations = await server.violations
                XCTAssertEqual(published.count, result == .accepted ? 1 : 0)
                XCTAssertTrue(violations.isEmpty)
                if result == .accepted { XCTAssertNil(draft.composer.errorMessage) }
                else { XCTAssertNotNil(draft.composer.errorMessage) }
                let listing = try await files.list(account: PostingWorld.did)
                XCTAssertEqual(listing.drafts.map(\.id), result == .accepted ? [] : [draft.id])
                XCTAssertNil(try world.store.account(did: PostingWorld.did))
            }
        }
    }

    func testBlockedRetryDoesNotDelayAcceptedPost() async throws {
        let world = try PostingWorld()
        defer { world.finish() }
        let server = PostingServer()
        world.storage.failWrites()
        try await LiveServiceContext(accountManager: world.manager, config: .yoruMimizuku, http: server).refreshSession()
        world.storage.failWrites(false)
        let release = PostingSignal()
        let entered = PostingSignal()
        defer { release.signal() }
        world.storage.blockWrites(release: release, entered: entered)
        try await world.clock.tick()
        try await entered.waitAsync()
        let root = folder()
        let files = DraftFileStore(root: root)
        let center = world.center(files, server: server)
        let draft = center.drafts(for: PostingWorld.did).compose(text: "post")
        defer { draft.abandon() }
        let saved = await draft.save()
        XCTAssertTrue(saved)
        var posted = false
        draft.onPosted = { posted = true }
        let start = Date()
        try await submit(draft, vm: draft.composer)
        XCTAssertFalse(release.isSet)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertTrue(posted)
        try await assertGone(files, root: root, label: "blocked retry")
        release.signal()
        try await postingEventually { world.manager.unsavedRenewals.isEmpty }
    }

    func testBlockedRenewalSaveWaitsBeforePublishingAndAllowsDraftSave() async throws {
        for mode in 0..<3 {
            let world = try PostingWorld()
            defer { world.finish() }
            let release = PostingSignal()
            let entered = PostingSignal()
            defer { release.signal() }
            world.storage.blockWrites(release: release, entered: entered)
            let server = PostingServer(expiries: [PostingServer.create])
            let files = DraftFileStore(root: folder())
            let center = world.center(files, server: server)
            let draft = center.drafts(for: PostingWorld.did).compose(text: "kept while blocked")
            defer { draft.abandon() }
            var posted = 0
            draft.onPosted = { posted += 1 }
            let done = PostingSignal()
            let task = Task { await draft.submit(); done.signal() }
            try await entered.waitAsync()
            let published = await server.published
            XCTAssertTrue(published.isEmpty, "mode=\(mode)")
            XCTAssertFalse(done.isSet, "mode=\(mode)")
            if mode == 2 {
                let start = Date()
                let saved = await draft.save()
                XCTAssertFalse(release.isSet)
                XCTAssertTrue(saved)
                XCTAssertLessThan(Date().timeIntervalSince(start), 5)
                let disk = try await files.read(draft.id, account: PostingWorld.did)
                XCTAssertEqual(disk.draft.text, "kept while blocked")
            }
            let beforeRelease = await server.published
            XCTAssertTrue(beforeRelease.isEmpty, "mode=\(mode)")
            if mode == 1 { world.storage.failWrites() }
            release.signal()
            try await done.waitAsync()
            await task.value
            XCTAssertNil(draft.composer.errorMessage, "mode=\(mode)")
            XCTAssertEqual(posted, 1, "mode=\(mode)")
            let final = await server.published
            XCTAssertEqual(final.count, 1, "mode=\(mode)")
        }
    }
}
