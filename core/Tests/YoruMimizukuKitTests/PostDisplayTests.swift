import XCTest
@testable import YoruMimizukuKit

final class PostDisplayTests: XCTestCase {
    func test_initStoresAllFields() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let post = PostDisplay(
            id: "p1",
            authorDisplayName: "あそなす",
            authorHandle: "asonas.bsky.social",
            body: "hello",
            createdAt: date,
            contextLabel: "Reposted by you",
            replyCount: 1,
            repostCount: 2,
            likeCount: 3
        )

        XCTAssertEqual(post.id, "p1")
        XCTAssertEqual(post.authorDisplayName, "あそなす")
        XCTAssertEqual(post.authorHandle, "asonas.bsky.social")
        XCTAssertEqual(post.body, "hello")
        XCTAssertEqual(post.createdAt, date)
        XCTAssertEqual(post.contextLabel, "Reposted by you")
        XCTAssertEqual(post.replyCount, 1)
        XCTAssertEqual(post.repostCount, 2)
        XCTAssertEqual(post.likeCount, 3)
    }

    func test_applyOptimisticLike_setsLikedAndIncrementsCount() {
        var post = PostDisplay(id: "p", authorDisplayName: "a", authorHandle: "a", body: "b", createdAt: Date(), likeCount: 3)

        post.applyOptimisticLike()

        XCTAssertTrue(post.isLiked)
        XCTAssertNotNil(post.viewerLikeURI)
        XCTAssertEqual(post.likeCount, 4)
    }

    func test_applyOptimisticLike_isNoOpWhenAlreadyLiked() {
        var post = PostDisplay(id: "p", authorDisplayName: "a", authorHandle: "a", body: "b", createdAt: Date(),
                               likeCount: 4, viewerLikeURI: "at://did/app.bsky.feed.like/x")

        post.applyOptimisticLike()

        XCTAssertEqual(post.likeCount, 4)
        XCTAssertEqual(post.viewerLikeURI, "at://did/app.bsky.feed.like/x")
    }

    func test_applyOptimisticUnlike_clearsAndDecrementsCount() {
        var post = PostDisplay(id: "p", authorDisplayName: "a", authorHandle: "a", body: "b", createdAt: Date(),
                               likeCount: 5, viewerLikeURI: "at://did/app.bsky.feed.like/x")

        post.applyOptimisticUnlike()

        XCTAssertFalse(post.isLiked)
        XCTAssertNil(post.viewerLikeURI)
        XCTAssertEqual(post.likeCount, 4)
    }

    func test_applyOptimisticUnlike_doesNotGoBelowZero() {
        var post = PostDisplay(id: "p", authorDisplayName: "a", authorHandle: "a", body: "b", createdAt: Date(),
                               likeCount: 0, viewerLikeURI: "at://did/app.bsky.feed.like/x")

        post.applyOptimisticUnlike()

        XCTAssertEqual(post.likeCount, 0)
    }

    func test_applyOptimisticRepost_andUnrepost() {
        var post = PostDisplay(id: "p", authorDisplayName: "a", authorHandle: "a", body: "b", createdAt: Date(), repostCount: 1)

        post.applyOptimisticRepost()
        XCTAssertTrue(post.isReposted)
        XCTAssertEqual(post.repostCount, 2)

        post.applyOptimisticUnrepost()
        XCTAssertFalse(post.isReposted)
        XCTAssertEqual(post.repostCount, 1)
    }

    func test_bodyAttributedString_concatenatesSegmentsAndCarriesLinks() {
        let url = URL(string: "https://example.com")!
        let segments = [
            RichTextSegment(id: 0, kind: .text, text: "hello ", url: nil),
            RichTextSegment(id: 1, kind: .link, text: "example.com", url: url),
        ]
        let post = PostDisplay(
            id: "p", authorDisplayName: "a", authorHandle: "a",
            body: "hello example.com", bodySegments: segments, createdAt: Date()
        )

        let attributed = post.bodyAttributedString

        XCTAssertEqual(String(attributed.characters), "hello example.com")
        let linkRuns = attributed.runs.filter { $0.link != nil }
        XCTAssertEqual(linkRuns.count, 1)
        XCTAssertEqual(linkRuns.first?.link, url)
    }

    func test_copyableBody_restoresShortenedLinksToTheirFullURL() {
        let segments = [
            RichTextSegment(id: 0, kind: .text, text: "watch ", url: nil),
            RichTextSegment(id: 1, kind: .link, text: "example.com/film/ng-inte...",
                            url: URL(string: "https://example.com/film/ng-interview?ref=bsky")),
            RichTextSegment(id: 2, kind: .text, text: " with ", url: nil),
            RichTextSegment(id: 3, kind: .mention, text: "@bob", url: URL(string: "https://bsky.app/profile/did:plc:bob")),
            RichTextSegment(id: 4, kind: .text, text: " ", url: nil),
            RichTextSegment(id: 5, kind: .tag, text: "#film", url: URL(string: "https://bsky.app/hashtag/film")),
        ]
        let post = PostDisplay(
            id: "p", authorDisplayName: "a", authorHandle: "a",
            body: "watch example.com/film/ng-inte... with @bob #film", bodySegments: segments, createdAt: Date()
        )

        XCTAssertEqual(post.copyableBody, "watch https://example.com/film/ng-interview?ref=bsky with @bob #film")
    }

    func test_copyableBody_isTheBodyWhenItHasNoLinks() {
        let post = PostDisplay(
            id: "p", authorDisplayName: "a", authorHandle: "a",
            body: "改行も\nそのまま", createdAt: Date()
        )

        XCTAssertEqual(post.copyableBody, "改行も\nそのまま")
    }

    func test_firstLinkURL_returnsFirstLinkSegmentURL() {
        let segments = [
            RichTextSegment(id: 0, kind: .text, text: "see ", url: nil),
            RichTextSegment(id: 1, kind: .tag, text: "#swift", url: URL(string: "https://bsky.app/hashtag/swift")),
            RichTextSegment(id: 2, kind: .mention, text: "@bob", url: URL(string: "https://bsky.app/profile/did:plc:bob")),
            RichTextSegment(id: 3, kind: .link, text: "example.com", url: URL(string: "https://example.com/a")),
            RichTextSegment(id: 4, kind: .link, text: "second.com", url: URL(string: "https://second.com")),
        ]
        let post = PostDisplay(
            id: "p", authorDisplayName: "a", authorHandle: "a",
            body: "see #swift @bob example.com second.com", bodySegments: segments, createdAt: Date()
        )

        XCTAssertEqual(post.firstLinkURL, URL(string: "https://example.com/a"))
    }

    func test_firstLinkURL_isNilWithoutLinkSegments() {
        let post = PostDisplay(
            id: "p", authorDisplayName: "a", authorHandle: "a",
            body: "plain text only", createdAt: Date()
        )

        XCTAssertNil(post.firstLinkURL)
    }

    func test_samples_returnNonEmptyDeterministicData() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = PostDisplay.samples(now: now)

        XCTAssertGreaterThanOrEqual(samples.count, 3)
        XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
        XCTAssertTrue(samples.allSatisfy { $0.createdAt <= now })
        XCTAssertEqual(samples, samples.sorted { $0.createdAt > $1.createdAt })
    }

    // MARK: - Links the l key opens

    private func linkPost(_ urls: [String], kinds: [RichTextSegment.Kind]? = nil, card: String? = nil) -> PostDisplay {
        let segments = urls.enumerated().map { index, url in
            RichTextSegment(id: index, kind: kinds?[index] ?? .link, text: url, url: URL(string: url))
        }
        return PostDisplay(
            id: "at://a/1", authorDisplayName: "a", authorHandle: "a",
            body: urls.joined(separator: " "), bodySegments: segments, createdAt: Date(),
            linkCard: card.map { LinkCard(url: URL(string: $0)!, title: "t", description: "d") }
        )
    }

    func test_webLinks_listsBodyLinksThenTheLinkCard() {
        let post = linkPost(["https://a.example/", "https://b.example/"], card: "https://c.example/")
        XCTAssertEqual(post.webLinks.map(\.absoluteString),
                       ["https://a.example/", "https://b.example/", "https://c.example/"])
    }

    func test_webLinks_listsEachURLOnce() {
        let post = linkPost(["https://a.example/", "https://a.example/"], card: "https://a.example/")
        XCTAssertEqual(post.webLinks.map(\.absoluteString), ["https://a.example/"])
    }

    func test_webLinks_leavesOutMentionsTagsAndNonWebSchemes() {
        let post = linkPost(
            ["https://bsky.app/profile/did:plc:x", "https://bsky.app/hashtag/x", "file:///etc/passwd", "https://a.example/"],
            kinds: [.mention, .tag, .link, .link]
        )
        XCTAssertEqual(post.webLinks.map(\.absoluteString), ["https://a.example/"])
    }

    func test_linksToOpen_stopsAtTheLimit() {
        let urls = (1...7).map { "https://\($0).example/" }
        let post = linkPost(urls)
        XCTAssertEqual(PostDisplay.linkOpenLimit, 5)
        XCTAssertEqual(post.linksToOpen.map(\.absoluteString), Array(urls.prefix(5)))
    }
}
