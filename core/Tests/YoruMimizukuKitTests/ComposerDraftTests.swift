import XCTest
import Combine
@testable import YoruMimizukuKit

/// SplitMix64: the same seed gives the same sequence.
struct DraftTestRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Unlike DraftTestStore, this stays on the main actor so tests decide the order of every step.
@MainActor
final class DraftTestDisk: DraftStoring {
    enum Operation: String { case list, read, save, delete }
    var drafts: [UUID: SavedDraft] = [:]
    private let step: @MainActor (Operation) async throws -> Void

    init(step: @escaping @MainActor (Operation) async throws -> Void) {
        self.step = step
    }

    func list(account: String) async throws -> DraftListing {
        try await step(.list)
        let records = drafts.values.filter { $0.account == account }.sorted {
            if $0.savedAt != $1.savedAt { return $0.savedAt > $1.savedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        return DraftListing(drafts: records.map {
            DraftSummary(id: $0.id, savedAt: $0.savedAt, kind: .post, text: $0.text,
                         imageCount: $0.images.count, hasVideo: $0.video != nil, thumbnailURL: nil)
        })
    }

    func read(_ id: UUID, account: String) async throws -> OpenedDraft {
        try await step(.read)
        guard let draft = drafts[id], draft.account == account else { throw CocoaError(.fileReadNoSuchFile) }
        return OpenedDraft(draft: draft)
    }

    func save(_ draft: SavedDraft) async throws {
        try await step(.save)
        drafts[draft.id] = draft
    }

    func delete(_ id: UUID, account: String) async throws {
        try await step(.delete)
        if drafts[id]?.account == account { drafts[id] = nil }
    }
}

actor DraftTestStore: DraftStoring {
    var drafts: [UUID: SavedDraft] = [:]
    var broken = false
    var brokenAccounts: Set<String> = []
    var saves = 0
    var brokenIDs: Set<UUID> = []
    func breakSave(_ id: UUID) { brokenIDs.insert(id) }
    func repairSave(_ id: UUID) { brokenIDs.remove(id) }
    private var pauseSave = false
    private var saveContinuation: CheckedContinuation<Void, Never>?
    private var pauseDelete = false
    private var deleteContinuation: CheckedContinuation<Void, Never>?
    private var pauseRead = false
    private var readContinuation: CheckedContinuation<Void, Never>?
    private var pauseLists = false
    private var listContinuations: [CheckedContinuation<DraftListing, Error>] = []

    func holdSave() { pauseSave = true }
    func isSaving() -> Bool { saveContinuation != nil }
    func releaseSave() { saveContinuation?.resume(); saveContinuation = nil }
    func holdDelete() { pauseDelete = true }
    func isDeleting() -> Bool { deleteContinuation != nil }
    func releaseDelete() { deleteContinuation?.resume(); deleteContinuation = nil }
    func holdRead() { pauseRead = true }
    func isReading() -> Bool { readContinuation != nil }
    func releaseRead() { readContinuation?.resume(); readContinuation = nil }
    func holdLists() { pauseLists = true }
    func pendingLists() -> Int { listContinuations.count }
    func releaseList(_ index: Int, result: DraftListing) { listContinuations.remove(at: index).resume(returning: result) }

    func setBroken(_ value: Bool) { broken = value }
    func setBroken(account: String, value: Bool) {
        if value { brokenAccounts.insert(account) } else { brokenAccounts.remove(account) }
    }
    func snapshot() -> [UUID: SavedDraft] { drafts }
    func saveCount() -> Int { saves }
    func list(account: String) async throws -> DraftListing {
        if pauseLists { return try await withCheckedThrowingContinuation { listContinuations.append($0) } }
        if broken || brokenAccounts.contains(account) { throw CocoaError(.fileReadUnknown) }
        return DraftListing(drafts: drafts.values.filter { $0.account == account }.map {
            DraftSummary(id: $0.id, savedAt: $0.savedAt, kind: .post, text: $0.text,
                         imageCount: $0.images.count, hasVideo: $0.video != nil, thumbnailURL: nil)
        }.sorted { $0.id.uuidString < $1.id.uuidString })
    }
    func read(_ id: UUID, account: String) async throws -> OpenedDraft {
        if pauseRead { pauseRead = false; await withCheckedContinuation { readContinuation = $0 } }
        guard let draft = drafts[id], draft.account == account else { throw CocoaError(.fileReadNoSuchFile) }
        return OpenedDraft(draft: draft)
    }
    func save(_ draft: SavedDraft) async throws {
        if pauseSave { pauseSave = false; await withCheckedContinuation { saveContinuation = $0 } }
        if broken || brokenAccounts.contains(draft.account) || brokenIDs.contains(draft.id) { throw CocoaError(.fileWriteUnknown) }
        drafts[draft.id] = draft
        saves += 1
    }
    func delete(_ id: UUID, account: String) async throws {
        if pauseDelete { pauseDelete = false; await withCheckedContinuation { deleteContinuation = $0 } }
        if broken || brokenAccounts.contains(account) { throw CocoaError(.fileWriteUnknown) }
        if drafts[id]?.account == account { drafts[id] = nil }
    }
}

actor DraftTestClock {
    private var continuations: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var cancelled: Set<UUID> = []

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if cancelled.remove(id) != nil || Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else { continuations[id] = continuation }
            }
        } onCancel: { Task { await self.cancel(id) } }
    }

    private func cancel(_ id: UUID) {
        if let continuation = continuations.removeValue(forKey: id) { continuation.resume(throwing: CancellationError()) }
        else { cancelled.insert(id) }
    }

    func count() -> Int { continuations.count }
    func advance() {
        let waiting = continuations
        continuations.removeAll()
        for continuation in waiting.values { continuation.resume() }
    }
}

@MainActor
func draftEventually(_ predicate: @MainActor () async -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
    for _ in 0..<10_000 {
        if await predicate() { return }
        await Task.yield()
    }
    XCTFail("Condition did not become true", file: file, line: line)
    throw CocoaError(.userCancelled)
}

actor DraftTestSubmitter: PostSubmitting {
    var fails = false
    var received: [PostDraft] = []
    private var held = false
    private var continuation: CheckedContinuation<Void, Never>?
    func hold() { held = true }
    func isSubmitting() -> Bool { continuation != nil }
    func release() { continuation?.resume(); continuation = nil }
    func setFails(_ value: Bool) { fails = value }
    func submissions() -> [PostDraft] { received }
    func submit(_ draft: PostDraft) async throws -> PostResult {
        received.append(draft)
        if held { held = false; await withCheckedContinuation { continuation = $0 } }
        if fails { throw CocoaError(.fileWriteUnknown) }
        return PostResult(uri: "at://posted", cid: "cid")
    }
}

@MainActor
final class ComposerDraftTests: XCTestCase {
    func testTextTypedAtAnyMomentOfACloseIsKept() async {
        // Turns usually visit successive close gaps, but shared-thread scheduling can delay each await.
        // A second letter after every pause catches a close that looks again only once.
        for state in ["empty", "unsaved", "saved"] {
            var typedAfterSave = false
            var pauseReachedEnd = false
            for pause in 0..<100 {
                var secondArrivedAfterEnd = false
                var reachedEnd = false
                for moment in 0..<100 {
                    let context = "state=\(state) pause=\(pause) moment=\(moment)"
                    let store = DraftTestDisk { _ in
                        for _ in 0..<3 { await Task.yield() }
                    }
                    let center = DraftCenter(store: store, wait: { _ in throw CancellationError() },
                                             makeSubmitter: { _ in DraftTestSubmitter() })
                    let account = center.drafts(for: "a")
                    let draft = account.compose(text: state == "empty" ? "" : "a")
                    if state == "saved" {
                        let saved = await draft.save()
                        XCTAssertTrue(saved, context)
                    }
                    var lastText = draft.composer.text
                    var firstArrivedWhileOpen = false
                    var secondArrivedWhileOpen = false
                    let typing = Task { @MainActor in
                        for _ in 0..<moment { await Task.yield() }
                        if account.openIDs.contains(draft.id) {
                            firstArrivedWhileOpen = true
                            if draft.isClosing && draft.status == .saved { typedAfterSave = true }
                            draft.composer.text.append("x")
                            lastText = draft.composer.text
                        }
                        for _ in 0..<pause { await Task.yield() }
                        if account.openIDs.contains(draft.id) {
                            secondArrivedWhileOpen = true
                            if draft.isClosing && draft.status == .saved { typedAfterSave = true }
                            draft.composer.text.append("y")
                            lastText = draft.composer.text
                        }
                    }
                    let closed = await draft.close()
                    await typing.value
                    XCTAssertTrue(closed, context)
                    XCTAssertEqual(store.drafts[draft.id]?.text, lastText.isEmpty ? nil : lastText, context)
                    if moment == 0 { secondArrivedAfterEnd = !secondArrivedWhileOpen }
                    if !firstArrivedWhileOpen {
                        reachedEnd = true
                        break
                    }
                }
                XCTAssertTrue(reachedEnd, "Sweep reached its cap: state=\(state) pause=\(pause)")
                if pause >= 19 && secondArrivedAfterEnd {
                    pauseReachedEnd = true
                    break
                }
            }
            XCTAssertTrue(pauseReachedEnd, "Pause sweep reached its cap: state=\(state)")
            if state == "unsaved" {
                XCTAssertTrue(typedAfterSave, "No input reached the saved close gap: state=\(state)")
            }
        }
    }

    func testFailedPostRestoresClearedSubmissionAndKeepsSavedVersion() async throws {
        for previouslySaved in [false, true] {
            for video in [false, true] {
                let store = DraftTestStore()
                let submitter = DraftTestSubmitter()
                let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
                let draft = center.drafts(for: "a").compose(text: "A")
                let images = video ? [] : [ComposeImage(data: Data([1]), mimeType: "image/png", alt: "image alt")]
                let clip = video ? ComposeVideo(data: Data([2]), mimeType: "video/mp4", alt: "video alt", filename: "clip.mp4", width: 320, height: 240) : nil
                draft.composer.images = images
                draft.composer.video = clip
                if previouslySaved { _ = await draft.save() }
                await submitter.hold()
                await submitter.setFails(true)
                let posting = Task { await draft.submit() }
                try await draftEventually { await submitter.isSubmitting() }
                draft.composer.text = ""
                draft.composer.images = []
                draft.composer.video = nil
                _ = await draft.save()
                _ = await center.settle()
                let during = await store.snapshot()
                if previouslySaved { XCTAssertEqual(during[draft.id]?.text, "A") }
                await submitter.release()
                await posting.value
                XCTAssertEqual(draft.composer.text, "A")
                XCTAssertEqual(draft.composer.images, images)
                XCTAssertEqual(draft.composer.video, clip)
                _ = await draft.save()
                let after = await store.snapshot()
                XCTAssertEqual(after[draft.id]?.text, "A")
                draft.abandon()
            }
        }
    }

    func testSubmissionSnapshotMatchesInnerTaskStart() async throws {
        for editedBack in [false, true] {
            let store = DraftTestStore()
            let submitter = DraftTestSubmitter()
            let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
            let draft = center.drafts(for: "a").compose(text: "A")
            var queued = false
            let observation = draft.objectWillChange.sink {
                MainActor.assumeIsolated {
                    if !queued {
                        queued = true
                        Task { @MainActor in draft.composer.text = "B" }
                    }
                }
            }
            await submitter.hold()
            let posting = Task { await draft.submit() }
            try await draftEventually { await submitter.isSubmitting() }
            let sent = await submitter.submissions()
            XCTAssertEqual(sent.first?.text, "B")
            if editedBack { draft.composer.text = "A" }
            await submitter.release()
            await posting.value
            XCTAssertEqual(draft.hasSentEarlierVersion, editedBack)
            XCTAssertEqual(center.drafts(for: "a").openIDs.contains(draft.id), editedBack)
            observation.cancel()
            draft.abandon()
        }
    }

    func testFileStoreRestoresAndSubmitsEveryAttachmentAndContext() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftFileStore(root: root)
        let post = PostDisplay(id: "at://parent", cid: "cid", authorDisplayName: "Parent", authorHandle: "parent.test", body: "Context", createdAt: .distantPast, hasCounts: false)
        let video = ComposeVideo(data: Data([1, 2, 3]), mimeType: "video/mp4", alt: "Video alt", filename: "clip.mp4", width: 320, height: 240)
        for hasVideo in [true, false] {
            let images = hasVideo ? [] : [ComposeImage(data: Data([4, 5]), mimeType: "image/png", alt: "Image alt")]
            let writer = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
            let original = writer.drafts(for: "a").compose(replyTo: post, quoting: post, text: "Restored")
            original.composer.images = images
            original.composer.video = hasVideo ? video : nil
            let record = SavedDraft(id: original.id, account: "a", savedAt: .distantPast, text: "Restored", images: images, video: hasVideo ? video : nil, replyParent: post, quotedPost: post)
            let closed = await original.close()
            XCTAssertTrue(closed)
            let submitter = DraftTestSubmitter()
            let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
            let opened = try await center.drafts(for: "a").open(record.id)
            let draft = try XCTUnwrap(opened)
            XCTAssertEqual(draft.composer.video, record.video)
            XCTAssertEqual(draft.composer.images, record.images)
            XCTAssertEqual(draft.composer.replyParent, post)
            XCTAssertEqual(draft.composer.quotedPost, post)
            await draft.submit()
            let sent = await submitter.submissions()
            XCTAssertEqual(sent.first?.video, record.video)
            XCTAssertEqual(sent.first?.images, record.images)
            XCTAssertEqual(sent.first?.replyParentURI, post.id)
            XCTAssertEqual(sent.first?.quote?.uri, post.id)
            XCTAssertEqual(sent.first?.quote?.cid, post.cid)
        }
    }

    func testPostDeletionRefreshesListingBeforeSubmitReturns() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "Post")
        _ = await draft.save()
        await store.holdDelete()
        let posting = Task { await draft.submit() }
        try await draftEventually { await store.isDeleting() }
        // Drain the finished callback's earlier reload while the record still exists.
        await account.reload()
        XCTAssertEqual(account.listing.drafts.map(\.id), [draft.id])
        await store.releaseDelete()
        await posting.value
        XCTAssertTrue(account.listing.drafts.isEmpty)
    }

    func testPostedDeletionRemainsPendingUntilSettled() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "Post")
        _ = await draft.save()
        await store.holdDelete()
        let posting = Task { await draft.submit() }
        try await draftEventually { await store.isDeleting() }
        XCTAssertTrue(draft.needsSettling)
        XCTAssertTrue(center.needsSettling)
        var returned = false
        let settling = Task { _ = await center.settle(); returned = true }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(returned)
        await store.releaseDelete()
        await posting.value
        await settling.value
        XCTAssertTrue(returned)
    }

    func testFinishedEditorsAreReleased() async throws {
        for action in ["close", "post", "discard", "abandon"] {
            let store = DraftTestStore()
            let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
            var draft: ComposerDraft? = center.drafts(for: "a").compose(text: "Content")
            weak var reference = draft
            switch action {
            case "close": _ = await draft!.close()
            case "post": await draft!.submit()
            case "discard": _ = await draft!.discard()
            default: draft!.abandon()
            }
            draft = nil
            try await draftEventually { reference == nil }
            XCTAssertNil(reference, action)
            _ = center.drafts(for: "a")
        }
    }

    func testAbandonedPendingSaveAndCloseSucceed() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "Content")
        await store.holdSave()
        let saving = Task { await draft.save() }
        try await draftEventually { await store.isSaving() }
        let closing = Task { await draft.close() }
        try await draftEventually { draft.isClosing }
        draft.abandon()
        await store.releaseSave()
        let saved = await saving.value
        let closed = await closing.value
        XCTAssertTrue(saved)
        XCTAssertTrue(closed)
    }

    func testClosingRejectsSubmission() async throws {
        let store = DraftTestStore()
        let submitter = DraftTestSubmitter()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: "a").compose(text: "saved")
        await store.holdSave()
        let closing = Task { await draft.close() }
        try await draftEventually { await store.isSaving() }
        let posting = Task { await draft.submit() }
        for _ in 0..<20 { await Task.yield() }
        let submissions = await submitter.submissions()
        XCTAssertTrue(submissions.isEmpty)
        await store.releaseSave()
        _ = await closing.value
        await posting.value
    }

    func testEditsDuringSuccessfulPostRemainOpen() async throws {
        let store = DraftTestStore()
        let submitter = DraftTestSubmitter()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "sent")
        await submitter.hold()
        let posting = Task { await draft.submit() }
        try await draftEventually { await submitter.isSubmitting() }
        draft.composer.text = "retained"
        _ = await draft.save()
        await submitter.release()
        await posting.value
        let saved = await store.snapshot()
        XCTAssertEqual(saved[draft.id]?.text, "retained")
        XCTAssertTrue(account.openIDs.contains(draft.id))
        draft.abandon()
    }

    func testFailedDiscardReschedulesAutosave() async throws {
        let store = DraftTestStore()
        let clock = DraftTestClock()
        let center = DraftCenter(store: store, wait: { try await clock.sleep($0) }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "old")
        _ = await draft.save()
        await store.holdDelete()
        await store.setBroken(true)
        let discarding = Task { await draft.discard() }
        try await draftEventually { await store.isDeleting() }
        draft.composer.text = "new"
        await store.releaseDelete()
        _ = await discarding.value
        XCTAssertEqual(draft.status, .none)
        await store.setBroken(false)
        try await draftEventually { await clock.count() == 1 }
        await clock.advance()
        try await draftEventually { draft.status == .saved }
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[draft.id]?.text, "new")
        draft.abandon()
    }

    func testSettleDoesNotWaitForNetworkSubmission() async throws {
        let store = DraftTestStore()
        let submitter = DraftTestSubmitter()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: "a").compose(text: "text")
        _ = await draft.save()
        await submitter.hold()
        let posting = Task { await draft.submit() }
        try await draftEventually { await submitter.isSubmitting() }
        XCTAssertFalse(center.needsSettling)
        var done = false
        let settling = Task { _ = await center.settle(); done = true }
        for _ in 0..<100 { await Task.yield() }
        XCTAssertTrue(done)
        await submitter.release()
        await posting.value
        await settling.value
    }

    func testUntouchedEmptyRecoveredDraftIsNotDeleted() async throws {
        let store = DraftTestStore()
        let saved = SavedDraft(account: "a", savedAt: .distantPast)
        try await store.save(saved)
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let opened = try await center.drafts(for: "a").open(saved.id)
        let closed = await opened?.close()
        XCTAssertEqual(closed, true)
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[saved.id], saved)
    }

    func testDiscardFailureDoesNotReportSaveFailure() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "text")
        _ = await draft.save()
        await store.setBroken(true)
        _ = await draft.discard()
        XCTAssertEqual(draft.status, .saved)
        draft.abandon()
    }

    func testFailedCloseCanRetryAndEmptyDeletes() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "hello")
        await store.setBroken(true)
        let failed = await draft.close()
        XCTAssertFalse(failed)
        XCTAssertEqual(draft.status, .failed)
        await store.setBroken(false)
        let saved = await draft.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(draft.status, .saved)
        draft.composer.text = ""
        XCTAssertEqual(draft.status, .none)
        let closed = await draft.close()
        XCTAssertTrue(closed)
        let snapshot = await store.snapshot()
        XCTAssertTrue(snapshot.isEmpty)
    }

    func testDebounceSavesOnceAndTracksAltWithoutComparingBytes() async throws {
        let store = DraftTestStore()
        let clock = DraftTestClock()
        let center = DraftCenter(store: store, wait: { try await clock.sleep($0) }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose()
        draft.composer.text = "h"
        draft.composer.text = "hello"
        try await draftEventually { await clock.count() == 1 }
        await clock.advance()
        try await draftEventually { draft.status == .saved }
        let count = await store.saveCount()
        XCTAssertEqual(count, 1)
        let image = ComposeImage(data: Data([1]), mimeType: "image/png")
        draft.composer.images = [image]
        _ = await draft.save()
        draft.composer.images[0].data = Data([2])
        XCTAssertEqual(draft.status, .saved)
        draft.composer.images[0].alt = "new alt"
        XCTAssertEqual(draft.status, .none)
        draft.abandon()
    }

    func testConcurrentSaveIncludesEditsAndCloseNotifiesOnce() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "first")
        await store.holdSave()
        let first = Task { await draft.save() }
        try await draftEventually { await store.isSaving() }
        draft.composer.text = "second"
        let second = Task { await draft.close() }
        await store.releaseSave()
        let firstOK = await first.value
        let secondOK = await second.value
        XCTAssertTrue(firstOK)
        XCTAssertTrue(secondOK)
        XCTAssertTrue(account.openIDs.isEmpty)
        let saved = await store.snapshot()
        XCTAssertEqual(saved[draft.id]?.text, "second")
        draft.composer.text = "after close"
        let after = await draft.save()
        XCTAssertTrue(after)
        let unchanged = await store.snapshot()
        XCTAssertEqual(unchanged[draft.id]?.text, "second")
    }

    func testReplyOrQuoteWithoutContentDoesNotSave() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let post = PostDisplay(id: "at://parent", authorDisplayName: "A", authorHandle: "h", body: "text", createdAt: .distantPast)
        let draft = center.drafts(for: "a").compose(replyTo: post, quoting: post)
        let closed = await draft.close()
        XCTAssertTrue(closed)
        let snapshot = await store.snapshot()
        XCTAssertTrue(snapshot.isEmpty)
    }

    func testPostSuccessDeletesAndFailureKeepsDraft() async throws {
        let store = DraftTestStore()
        let submitter = DraftTestSubmitter()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: "a").compose(text: "hello")
        _ = await draft.save()
        await submitter.setFails(true)
        await draft.submit()
        let retained = await store.snapshot()
        XCTAssertEqual(retained[draft.id]?.text, "hello")
        XCTAssertTrue(center.drafts(for: "a").openIDs.contains(draft.id))
        await submitter.setFails(false)
        var posted = 0
        draft.onPosted = { posted += 1 }
        await draft.submit()
        let deleted = await store.snapshot()
        XCTAssertNil(deleted[draft.id])
        XCTAssertEqual(posted, 1)
        let finalSave = await draft.save()
        XCTAssertTrue(finalSave)
        let stillDeleted = await store.snapshot()
        XCTAssertNil(stillDeleted[draft.id])
    }

    func testSuccessfulPostWaitsForWriteBeforeDelete() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "hello")
        await store.holdSave()
        let saving = Task { await draft.save() }
        try await draftEventually { await store.isSaving() }
        var posted = false
        draft.onPosted = { posted = true }
        let submitting = Task { await draft.submit() }
        try await draftEventually { posted }
        XCTAssertTrue(center.drafts(for: "a").openIDs.isEmpty)
        await store.releaseSave()
        _ = await saving.value
        await submitting.value
        let snapshot = await store.snapshot()
        XCTAssertNil(snapshot[draft.id])
    }

    func testPostDeletionFailureIsReported() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "hello")
        _ = await draft.save()
        await store.setBroken(true)
        var left = false
        draft.onDraftLeftBehind = { left = true }
        await draft.submit()
        XCTAssertTrue(left)
        let snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[draft.id]?.text, "hello")
    }

    func testDiscardWaitsForSaveAndFailureKeepsEditing() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "hello")
        await store.holdSave()
        let saving = Task { await draft.save() }
        try await draftEventually { await store.isSaving() }
        let discarding = Task { await draft.discard() }
        await Task.yield()
        draft.composer.text = "edit during discard"
        await store.releaseSave()
        _ = await saving.value
        let discarded = await discarding.value
        XCTAssertTrue(discarded)
        let snapshot = await store.snapshot()
        XCTAssertNil(snapshot[draft.id])
        let another = center.drafts(for: "a").compose(text: "kept")
        _ = await another.save()
        await store.setBroken(true)
        let failed = await another.discard()
        XCTAssertFalse(failed)
        XCTAssertEqual(another.composer.text, "kept")
        XCTAssertTrue(center.drafts(for: "a").openIDs.contains(another.id))
        await store.setBroken(false)
        another.composer.text = "continued"
        _ = await another.save()
        let kept = await store.snapshot()
        XCTAssertEqual(kept[another.id]?.text, "continued")
    }

    func testLeaveWaitsForSubmissionAndSavesAfterFailedPost() async throws {
        for fails in [false, true] {
            let store = DraftTestStore()
            let submitter = DraftTestSubmitter()
            let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
            let draft = center.drafts(for: "a").compose(text: "hello")
            await submitter.setFails(fails)
            await submitter.hold()
            let posting = Task { await draft.submit() }
            try await draftEventually { await submitter.isSubmitting() }
            var left = false
            let leaving = Task { await draft.leave(); left = true }
            await Task.yield()
            XCTAssertFalse(left)
            await submitter.release()
            await posting.value
            await leaving.value
            let saved = await store.snapshot()
            XCTAssertEqual(saved[draft.id]?.text, fails ? "hello" : nil)
        }
    }
}
