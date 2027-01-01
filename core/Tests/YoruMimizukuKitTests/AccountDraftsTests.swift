import XCTest
@testable import YoruMimizukuKit

@MainActor
final class AccountDraftsTests: XCTestCase {
    func testOpenRejectsRetiringPostedDraftDuringDeletion() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "post")
        _ = await draft.save()
        await store.holdDelete()
        let posting = Task { await draft.submit() }
        try await draftEventually { await store.isDeleting() }
        XCTAssertFalse(account.openIDs.contains(draft.id))
        let opened = try await account.open(draft.id)
        XCTAssertNil(opened)
        await store.releaseDelete()
        await posting.value
        if let opened { _ = await opened.close() }
    }

    func testListingDeletionKeepsCenterPendingUntilRemovalCompletes() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "delete")
        _ = await draft.close()
        let summary = try await store.list(account: "a").drafts[0]
        await store.holdDelete()
        let deleting = Task { try await account.discard(summary) }
        try await draftEventually { await store.isDeleting() }
        XCTAssertTrue(center.needsSettling)
        var settled = false
        let settling = Task { _ = await center.settle(); settled = true }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(settled)
        await store.releaseDelete()
        _ = try await deleting.value
        await settling.value
        XCTAssertTrue(settled)
        XCTAssertFalse(center.needsSettling)
    }

    func testFailedDraftIsRetriedWhenEditedWhileSettling() async throws {
        for acrossAccounts in [false, true] {
            for repaired in [false, true] {
                let store = DraftTestStore()
                let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
                let account = center.drafts(for: "a")
                let deleted = account.compose(text: "delete")
                _ = await deleted.close()
                let summary = try await store.list(account: "a").drafts[0]
                let bad = account.compose(text: "old")
                let good = center.drafts(for: acrossAccounts ? "b" : "a").compose(text: "good")
                _ = await good.save()
                await store.breakSave(bad.id)
                await store.holdDelete()
                let deletion = Task { try await account.discard(summary) }
                try await draftEventually { await store.isDeleting() }
                let settling = Task { await center.settle() }
                try await draftEventually { bad.status == .failed }
                if repaired {
                    bad.composer.text = "new"
                    await store.repairSave(bad.id)
                }
                await store.releaseDelete()
                _ = try await deletion.value
                let failures = await settling.value
                let saved = await store.snapshot()
                XCTAssertEqual(Set(failures.map(\.id)), repaired ? [] : [bad.id])
                if repaired { XCTAssertEqual(saved[bad.id]?.text, "new") }
                bad.abandon(); good.abandon()
            }
        }
    }

    func testDiscardProtectsOnlyTheMatchingStrandedDraft() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let recovery = account.compose(text: "saved recovery")
        _ = await recovery.save()
        let other = account.compose(text: "other")
        _ = await other.close()
        let summaries = try await store.list(account: "a").drafts
        let recoverySummary = try XCTUnwrap(summaries.first { $0.id == recovery.id })
        let otherSummary = try XCTUnwrap(summaries.first { $0.id == other.id })
        recovery.composer.text = "pending recovery"
        await store.setBroken(true)
        await recovery.leave()
        await store.setBroken(false)
        XCTAssertFalse(account.openIDs.contains(recovery.id))
        XCTAssertFalse(account.openIDs.contains(other.id))
        XCTAssertTrue(account.stranded === recovery)

        let rejected = try await account.discard(recoverySummary)
        XCTAssertFalse(rejected)
        let retained = await store.snapshot()
        XCTAssertEqual(retained[recovery.id]?.text, "saved recovery")
        XCTAssertTrue(account.stranded === recovery)

        // A different recovery must not block deleting a closed, unrelated editor.
        let deleted = try await account.discard(otherSummary)
        XCTAssertTrue(deleted)
        let remaining = await store.snapshot()
        XCTAssertNil(remaining[other.id])
        XCTAssertNotNil(remaining[recovery.id])
        XCTAssertTrue(account.takeStranded() === recovery)
        XCTAssertNil(account.takeStranded())
        _ = await recovery.close()
    }

    func testDiscardKeepsNewerSavedVersion() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let saved = SavedDraft(account: "a", savedAt: .distantPast, text: "old")
        try await store.save(saved)
        let summary = try await store.list(account: "a").drafts[0]
        var newer = saved
        newer.savedAt = .distantFuture
        newer.text = "new"
        try await store.save(newer)
        try await center.drafts(for: "a").discard(summary)
        let records = await store.snapshot()
        XCTAssertEqual(records[saved.id]?.text, "new")
    }

    func testFailureStillSettlesOtherLateEdits() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let deleted = account.compose(text: "delete")
        _ = await deleted.close()
        let good = account.compose(text: "first")
        let bad = account.compose(text: "fails")
        await store.breakSave(bad.id)
        await store.holdDelete()
        let deletion = Task { try await account.discard(try await store.list(account: "a").drafts.first { $0.id == deleted.id }!) }
        try await draftEventually { await store.isDeleting() }
        let settling = Task { await center.settle() }
        try await draftEventually { good.status == .saved && !good.needsSettling }
        good.composer.text = "late"
        await store.releaseDelete()
        try await deletion.value
        let failures = await settling.value
        let saved = await store.snapshot()
        XCTAssertEqual(saved[good.id]?.text, "late")
        XCTAssertEqual(failures.map(\.id), [bad.id])
        good.abandon(); bad.abandon()
    }

    func testFailedListingDeletionDoesNotBecomeFailedSave() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "text")
        _ = await draft.close()
        await store.holdDelete()
        let deleting = Task { try? await account.discard(try await store.list(account: "a").drafts.first { $0.id == draft.id }!) }
        try await draftEventually { await store.isDeleting() }
        await store.setBroken(true)
        let settling = Task { await center.settle() }
        await store.releaseDelete()
        await deleting.value
        let failures = await settling.value
        XCTAssertTrue(failures.isEmpty)
        let snapshot = await store.snapshot()
        XCTAssertNotNil(snapshot[draft.id])
    }

    func testSettleReportsFailedModelsAndExposesPendingState() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let draft = center.drafts(for: "a").compose(text: "text")
        XCTAssertTrue(center.needsSettling)
        await store.setBroken(true)
        let failures = await center.settle()
        XCTAssertEqual(failures.map(\.id), [draft.id])
    }

    func testSameAccountIdentityAndDuplicateOpenReservation() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        XCTAssertTrue(account === center.drafts(for: "a"))
        let image = ComposeImage(data: Data([1]), mimeType: "image/png")
        let saved = SavedDraft(account: "a", savedAt: .distantPast, text: "text", images: [image])
        try await store.save(saved)
        await store.holdRead()
        let first = Task { try await account.open(saved.id) }
        try await draftEventually { await store.isReading() }
        let duplicate = try await account.open(saved.id)
        XCTAssertNil(duplicate)
        await store.releaseRead()
        let firstResult = try await first.value
        let opened = try XCTUnwrap(firstResult)
        XCTAssertEqual(opened.composer.images.first?.id, image.id)
        let secondWindow = try await account.open(saved.id)
        XCTAssertNil(secondWindow)
        let failedID = UUID()
        do { _ = try await account.open(failedID); XCTFail("Missing draft opened") } catch {}
        XCTAssertFalse(account.openIDs.contains(failedID))
        let closed = await opened.close()
        XCTAssertTrue(closed)
    }

    func testSubmissionAlwaysUsesDraftAccount() async throws {
        let store = DraftTestStore()
        let a = DraftTestSubmitter()
        let b = DraftTestSubmitter()
        var accounts: [String] = []
        let center = DraftCenter(store: store, makeSubmitter: { account in
            accounts.append(account)
            return account == "a" ? a : b
        })
        let draft = center.drafts(for: "a").compose(text: "written by a")
        _ = center.drafts(for: "b")
        await draft.submit()
        let aPosts = await a.submissions()
        let bPosts = await b.submissions()
        XCTAssertEqual(accounts, ["a"])
        XCTAssertEqual(aPosts.map(\.text), ["written by a"])
        XCTAssertTrue(bPosts.isEmpty)
    }

    func testOlderReloadCannotOverwriteNewerResult() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        await store.holdLists()
        let first = Task { await account.reload() }
        try await draftEventually { await store.pendingLists() == 1 }
        let second = Task { await account.reload() }
        try await draftEventually { await store.pendingLists() == 2 }
        let latest = DraftListing(drafts: [DraftSummary(id: UUID(), savedAt: .distantPast, kind: .post,
                                                       text: "latest", imageCount: 0, hasVideo: false, thumbnailURL: nil)])
        await store.releaseList(1, result: latest)
        await second.value
        await store.releaseList(0, result: DraftListing())
        await first.value
        XCTAssertEqual(account.listing, latest)
        XCTAssertFalse(account.isListUnavailable)
    }

    func testLeaveFailureRetainsExactModelAndCanBeTakenOnce() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "unsaved")
        let image = ComposeImage(data: Data([1, 2]), mimeType: "image/png", alt: "alt")
        draft.composer.images = [image]
        await store.setBroken(true)
        await draft.leave()
        XCTAssertTrue(account.stranded === draft)
        XCTAssertFalse(account.openIDs.contains(draft.id))
        let taken = account.takeStranded()
        XCTAssertTrue(taken === draft)
        XCTAssertEqual(taken?.composer.text, "unsaved")
        XCTAssertEqual(taken?.composer.images, [image])
        XCTAssertNil(account.takeStranded())
        XCTAssertTrue(account.openIDs.contains(draft.id))
        await store.setBroken(false)
        let closed = await taken?.close()
        XCTAssertEqual(closed, true)
    }

    func testMultipleStrandedDraftsAreRetained() async {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let first = account.compose(text: "one")
        let second = account.compose(text: "two")
        await store.setBroken(true)
        await first.leave()
        await second.leave()
        XCTAssertTrue(account.takeStranded() === first)
        XCTAssertTrue(account.takeStranded() === second)
        XCTAssertNil(account.takeStranded())
        await store.setBroken(false)
        _ = await center.settle()
    }

    func testSettleSavesOtherDraftsAfterFailureAndWaitsForPostDeletion() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let first = center.drafts(for: "a").compose(text: "a")
        let second = center.drafts(for: "b").compose(text: "b")
        let ready = await center.settle()
        XCTAssertTrue(ready.isEmpty)
        var snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[first.id]?.text, "a")
        XCTAssertEqual(snapshot[second.id]?.text, "b")
        first.composer.text = "new a"
        second.composer.text = "new b"
        await store.setBroken(account: "a", value: true)
        let failed = await center.settle()
        XCTAssertEqual(failed.map(\.id), [first.id])
        snapshot = await store.snapshot()
        XCTAssertEqual(snapshot[second.id]?.text, "new b")
        XCTAssertEqual(first.composer.text, "new a")
        await store.setBroken(account: "a", value: false)
        await store.holdDelete()
        var posted = false
        first.onPosted = { posted = true }
        let submitting = Task { await first.submit() }
        try await draftEventually {
            let deleting = await store.isDeleting()
            return posted && deleting
        }
        var settled = false
        let settling = Task { let result = await center.settle(); settled = true; return result }
        await Task.yield()
        XCTAssertFalse(settled)
        await store.releaseDelete()
        await submitting.value
        let result = await settling.value
        XCTAssertTrue(result.isEmpty)
        snapshot = await store.snapshot()
        XCTAssertNil(snapshot[first.id])
    }

    func testAccountDiscardIgnoresOpenDraftAndSettleWaitsForDeletion() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "a")
        _ = await draft.save()
        try await account.discard(try await store.list(account: "a").drafts.first { $0.id == draft.id }!)
        var snapshot = await store.snapshot()
        XCTAssertNotNil(snapshot[draft.id])
        _ = await draft.close()
        await store.holdDelete()
        let deleting = Task { try await account.discard(try await store.list(account: "a").drafts.first { $0.id == draft.id }!) }
        try await draftEventually { await store.isDeleting() }
        var done = false
        let settling = Task { let result = await center.settle(); done = true; return result }
        await Task.yield()
        XCTAssertFalse(done)
        await store.releaseDelete()
        try await deleting.value
        let settled = await settling.value
        XCTAssertTrue(settled.isEmpty)
        snapshot = await store.snapshot()
        XCTAssertNil(snapshot[draft.id])
    }

    func testSettleIncludesEditsWhileAnotherAccountIsSaving() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { _ in DraftTestSubmitter() })
        let first = center.drafts(for: "a").compose(text: "a")
        let second = center.drafts(for: "b").compose(text: "b")
        _ = await center.settle()
        second.composer.text = "new b"
        await store.holdSave()
        let settling = Task { await center.settle() }
        try await draftEventually { await store.isSaving() }
        first.composer.text = "new a"
        await store.releaseSave()
        let result = await settling.value
        XCTAssertTrue(result.isEmpty)
        let saved = await store.snapshot()
        XCTAssertEqual(saved[first.id]?.text, "new a")
        XCTAssertEqual(saved[second.id]?.text, "new b")
    }

    func testUnavailableListingRetainsLastGoodResultAndRecovers() async throws {
        let store = DraftTestStore()
        let center = DraftCenter(store: store, makeSubmitter: { _ in DraftTestSubmitter() })
        let account = center.drafts(for: "a")
        let draft = account.compose(text: "a")
        _ = await draft.save()
        let listing = account.listing
        await store.setBroken(true)
        await account.reload()
        XCTAssertTrue(account.isListUnavailable)
        XCTAssertEqual(account.listing, listing)
        await store.setBroken(false)
        await account.reload()
        XCTAssertFalse(account.isListUnavailable)
        _ = await draft.close()
    }
}
