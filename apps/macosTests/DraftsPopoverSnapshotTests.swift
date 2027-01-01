import AppKit
import SnapshotTesting
import SwiftUI
import XCTest
import YoruMimizukuKit

@MainActor
final class DraftsPopoverSnapshotTests: XCTestCase {
    func testDraftLists() async throws {
        let imageURL = CatalogFixtures.imageURL("sample-wide")
        let image = try await ImageDownsampler.shared.image(for: imageURL, maxPixel: 2048).cgImage
        let ids = (1...3).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }
        let summaries = [
            DraftSummary(id: ids[0], savedAt: DraftFixtures.now.addingTimeInterval(-120), kind: .reply(handle: "mio.photo"),
                         text: "水面が鏡みたい。何時ごろに撮ったんですか？", imageCount: 1, hasVideo: false, thumbnailURL: imageURL),
            DraftSummary(id: ids[1], savedAt: DraftFixtures.now.addingTimeInterval(-3600), kind: .quote(handle: "sora.test"),
                         text: "このフィード、写真の並びがとても良い。", imageCount: 0, hasVideo: false, thumbnailURL: nil),
            DraftSummary(id: ids[2], savedAt: DraftFixtures.now.addingTimeInterval(-172800), kind: .post,
                         text: "週末の写真を整理中。霧の朝がいちばん良かった。", imageCount: 2, hasVideo: false, thumbnailURL: imageURL)
        ]
        for scenario in ["three", "empty", "unreadable-open", "video"] {
            let video = DraftSummary(id: ids[0], savedAt: DraftFixtures.now, kind: .post, text: "", imageCount: 0, hasVideo: true, thumbnailURL: nil)
            let listing = DraftListing(drafts: scenario == "video" ? [video] : scenario == "empty" ? [] : scenario == "three" ? summaries : [summaries[0]],
                                       unreadable: scenario == "unreadable-open" ? [URL(fileURLWithPath: "/fake/a"), URL(fileURLWithPath: "/fake/b")] : [])
            let record = SavedDraft(id: ids[0], account: DraftFixtures.account, savedAt: DraftFixtures.now, text: "本文")
            let store = DraftFixtureStore(records: [record], listing: listing)
            let center = DraftFixtures.center(store)
            let drafts = center.drafts(for: DraftFixtures.account)
            await drafts.reload()
            if scenario == "unreadable-open" { _ = try await drafts.open(ids[0]) }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let (window, host) = DraftFixtures.window(
                    DraftsPopover(drafts: drafts, now: DraftFixtures.now, onOpen: { _ in }, onFailure: { _ in })
                        .environment(\.catalogPreloadedImages, [imageURL: image]), width: 392, appearance: appearance)
                defer { window.close() }
                var rendered: NSImage?
                window.appearance!.performAsCurrentDrawingAppearance {
                    rendered = SnapshotRendering.pinnedScaleImage(of: host)
                }
                assertSnapshot(of: try XCTUnwrap(rendered), as: .image(perceptualPrecision: 0.98),
                               named: scenario + (appearance == .darkAqua ? "-dark" : ""))
            }
        }
    }
}
