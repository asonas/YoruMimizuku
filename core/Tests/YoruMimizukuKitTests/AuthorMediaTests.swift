import XCTest
@testable import YoruMimizukuKit

final class AuthorMediaTests: XCTestCase {
    private let image = PostImage(thumbURL: URL(string: "https://x/t.jpg"), fullsizeURL: URL(string: "https://x/f.jpg"), alt: "")

    private func post(
        _ id: String, body: String = "", by did: String? = "did:plc:mio",
        images: Int = 0, video: Bool = false, quote: Bool = false, card: Bool = false
    ) -> PostDisplay {
        PostDisplay(
            id: id, authorDisplayName: "Mio", authorHandle: "mio.photo", authorDID: did,
            body: body, createdAt: Date(),
            images: Array(repeating: image, count: images),
            linkCard: card ? LinkCard(url: URL(string: "https://x")!, title: "t", description: "", thumbURL: nil) : nil,
            video: video ? PostVideo(thumbURL: nil) : nil,
            quote: quote ? QuotedPost(id: "at://q", cid: "c", authorDisplayName: "q", authorHandle: "q", body: "q", createdAt: Date()) : nil
        )
    }

    // The design puts a post's images under its name when nothing else
    // would share the row.
    func testImageOnlyIsImagesWithoutTextOrOtherEmbeds() {
        XCTAssertTrue(post("1", images: 2).isImageOnly)
        XCTAssertTrue(post("2", body: "  \n ", images: 1).isImageOnly)
        XCTAssertFalse(post("3", body: "hi", images: 1).isImageOnly)
        XCTAssertFalse(post("4").isImageOnly)
        XCTAssertFalse(post("5", images: 1, video: true).isImageOnly)
        XCTAssertFalse(post("6", images: 1, quote: true).isImageOnly)
        XCTAssertFalse(post("7", images: 1, card: true).isImageOnly)
    }

    // メディア holds the author's own posts with an image or a video, one each.
    func testMediaTilesKeepTheAuthorsOwnPostsWithMedia() {
        let posts = [
            post("a", images: 3),
            post("b", body: "text only"),
            post("c", video: true),
            post("d", by: "did:plc:other", images: 1),
            post("e", by: nil, images: 1),
            post("a", images: 3),
        ]

        XCTAssertEqual(AuthorMedia.posts(posts, authorDID: "did:plc:mio").map(\.id), ["a", "c"])
    }
}
