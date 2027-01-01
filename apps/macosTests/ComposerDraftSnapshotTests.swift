import AppKit
import SnapshotTesting
import SwiftUI
import XCTest
import YoruMimizukuKit

@MainActor
final class ComposerDraftSnapshotTests: XCTestCase {
    func testPostingAndClosing() async throws {
        for scenario in ["posting", "closing"] {
            let store = DraftFixtureStore()
            let submitter = EarlierVersionSnapshotSubmitter()
            let center = DraftCenter(store: store, now: { Date(timeIntervalSince1970: 1_798_800_000) },
                                     wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
            let draft = center.drafts(for: DraftFixtures.account).compose(text: "書きかけの文章")
            if scenario == "closing" { await store.holdSave() }
            let operation = Task {
                if scenario == "posting" { await draft.submit() }
                else { _ = await draft.close() }
            }
            // Cleanup also runs if rendering or an assertion throws.
            do {
                for _ in 0..<10_000 {
                    let ready: Bool
                    if scenario == "posting" { ready = await submitter.isWaiting }
                    else { ready = await store.isSaving }
                    if ready { break }
                    await Task.yield()
                }
                if scenario == "posting" { XCTAssertTrue(draft.composer.isSubmitting) }
                else { XCTAssertTrue(draft.isClosing) }
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460, appearance: appearance)
                    defer { window.close() }
                    var rendered: NSImage?
                    window.appearance!.performAsCurrentDrawingAppearance {
                        rendered = SnapshotRendering.pinnedScaleImage(of: host)
                    }
                    assertSnapshot(of: try XCTUnwrap(rendered), as: .image(perceptualPrecision: 0.98),
                                   named: scenario + (appearance == .darkAqua ? "-dark" : ""))
                }
            } catch {
                await store.releaseSave()
                await submitter.release()
                await operation.value
                throw error
            }
            await store.releaseSave()
            await submitter.release()
            await operation.value
        }
    }

    func testPostedEarlierVersion() async throws {
        let store = DraftFixtureStore()
        let submitter = EarlierVersionSnapshotSubmitter()
        let center = DraftCenter(store: store, now: { Date(timeIntervalSince1970: 1_798_800_000) },
                                 wait: { _ in throw CancellationError() }, makeSubmitter: { _ in submitter })
        let draft = center.drafts(for: DraftFixtures.account).compose(text: "投稿した文章")
        let posting = Task { await draft.submit() }
        while !(await submitter.isWaiting) { await Task.yield() }
        draft.composer.text += "。送信中に書き足した文章です。"
        await submitter.release()
        await posting.value
        XCTAssertTrue(draft.hasSentEarlierVersion)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460, appearance: appearance)
            defer { window.close() }
            var rendered: NSImage?
            window.appearance!.performAsCurrentDrawingAppearance {
                rendered = SnapshotRendering.pinnedScaleImage(of: host)
            }
            assertSnapshot(of: try XCTUnwrap(rendered), as: .image(perceptualPrecision: 0.98),
                           named: "earlier" + (appearance == .darkAqua ? "-dark" : ""))
        }
    }

    func testSavedAndFailed() async throws {
        let url = CatalogFixtures.imageURL("sample-wide")
        let data = try Data(contentsOf: url)
        let parent = PostDisplay(id: "at://fixture/post", cid: "fixture", authorDisplayName: "澪 / Mio",
                                 authorHandle: "mio.photo", body: "朝の湖。霧が晴れるまで、桟橋でコーヒーを一杯。",
                                 createdAt: DraftFixtures.now)
        let record = SavedDraft(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                                account: DraftFixtures.account, savedAt: DraftFixtures.now,
                                text: "水面が鏡みたい。何時ごろに撮ったんですか？ 来月そちらへ行くので、同じ場所から見てみたいです。",
                                images: [ComposeImage(data: data, mimeType: "image/png", alt: "去年の秋に撮った湖")], replyParent: parent)
        for failed in [false, true] {
            let store = DraftFixtureStore(records: [record])
            let center = DraftFixtures.center(store)
            let opened = try await center.drafts(for: DraftFixtures.account).open(record.id)
            let draft = try XCTUnwrap(opened)
            if failed {
                await store.setFails(true)
                draft.composer.text += " "
                _ = await draft.save()
            }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let (window, host) = DraftFixtures.window(ComposerView(draft: draft) {}, width: 460, appearance: appearance)
                defer { window.close() }
                var rendered: NSImage?
                window.appearance!.performAsCurrentDrawingAppearance {
                    rendered = SnapshotRendering.pinnedScaleImage(of: host)
                }
                assertSnapshot(of: try XCTUnwrap(rendered), as: .image(perceptualPrecision: 0.98),
                               named: (failed ? "failed" : "saved") + (appearance == .darkAqua ? "-dark" : ""))
            }
        }
    }
}

private actor EarlierVersionSnapshotSubmitter: PostSubmitting {
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    var isWaiting: Bool { continuation != nil }
    func release() { released = true; continuation?.resume(); continuation = nil }
    func submit(_ draft: PostDraft) async throws -> PostResult {
        if !released { await withCheckedContinuation { continuation = $0 } }
        return PostResult(uri: "at://snapshot/post", cid: "snapshot")
    }
}
