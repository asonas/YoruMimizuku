import AppKit
import SnapshotTesting
import SwiftUI
import XCTest
import YoruMimizukuKit

@MainActor
final class ComposerDraftSnapshotTests: XCTestCase {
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
