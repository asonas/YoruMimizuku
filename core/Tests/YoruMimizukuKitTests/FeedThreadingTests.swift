import XCTest
@testable import YoruMimizukuKit

final class FeedThreadingTests: XCTestCase {
    /// Build a post; `author` sets both display name and handle (defaults keep
    /// existing single-author tests unchanged); `parent` links it as reply parent.
    private func post(
        _ id: String,
        createdAt: TimeInterval,
        author: String = "a.example",
        authorDID: String? = nil,
        parent: PostDisplay? = nil
    ) -> PostDisplay {
        PostDisplay(
            id: id,
            authorDisplayName: author,
            authorHandle: author,
            authorDID: authorDID,
            body: "body \(id)",
            createdAt: Date(timeIntervalSince1970: createdAt),
            replyParent: parent.map(ReplyParent.init)
        )
    }

    // #12: accounts whose handles do not resolve all show "handle.invalid", so
    // the author is told apart by the DID in the post URI.
    func testRepliesBetweenDifferentAccountsWithTheSameHandleAreNotGrouped() {
        let parent = post("at://did:plc:alice/app.bsky.feed.post/1", createdAt: 100, author: "handle.invalid")
        let reply = post("at://did:plc:bob/app.bsky.feed.post/2", createdAt: 200, author: "handle.invalid", parent: parent)

        let items = FeedThreading.arrange([reply, parent])

        XCTAssertEqual(items.map(\.post.id), [reply.id, parent.id])
        XCTAssertEqual(items.map(\.connectsToNext), [false, false])
    }

    // An AT-URI may name its repo by handle; the post's author DID decides.
    func testSameAuthorDIDGroupsEvenWhenAURINamesTheRepoByHandle() {
        let parent = post("at://alice.example/app.bsky.feed.post/1", createdAt: 100, authorDID: "did:plc:alice")
        let reply = post("at://did:plc:alice/app.bsky.feed.post/2", createdAt: 200, authorDID: "did:plc:alice", parent: parent)

        let items = FeedThreading.arrange([reply, parent])

        XCTAssertEqual(items.map(\.post.id), [parent.id, reply.id])
        XCTAssertEqual(items.map(\.connectsToNext), [true, false])
    }

    func testPlainPostsKeepOrderWithoutConnections() {
        let posts = [post("b", createdAt: 200), post("a", createdAt: 100)]

        let items = FeedThreading.arrange(posts)

        XCTAssertEqual(items.map(\.post.id), ["b", "a"])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, false])
        XCTAssertEqual(items.map(\.connectsToNext), [false, false])
    }

    func testSelfThreadIsGroupedOldestFirst() {
        let c1 = post("c1", createdAt: 100)
        let c2 = post("c2", createdAt: 200, parent: c1)
        let c3 = post("c3", createdAt: 300, parent: c2)

        let items = FeedThreading.arrange([c3, c2, c1])

        XCTAssertEqual(items.map(\.post.id), ["c1", "c2", "c3"])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, true, true])
        XCTAssertEqual(items.map(\.connectsToNext), [true, true, false])
    }

    func testGroupIsEmittedAtItsNewestMemberPosition() {
        let c1 = post("c1", createdAt: 100)
        let c2 = post("c2", createdAt: 200, parent: c1)
        let c3 = post("c3", createdAt: 300, parent: c2)
        let x = post("x", createdAt: 400)
        let y = post("y", createdAt: 150)

        let items = FeedThreading.arrange([x, c3, c2, y, c1])

        XCTAssertEqual(items.map(\.post.id), ["x", "c1", "c2", "c3", "y"])
    }

    func testReplyWhoseParentIsNotInThePageStaysSingle() {
        let absentParent = post("absent", createdAt: 50)
        let reply = post("r", createdAt: 100, parent: absentParent)
        let other = post("o", createdAt: 200)

        let items = FeedThreading.arrange([other, reply])

        XCTAssertEqual(items.map(\.post.id), ["o", "r"])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, false])
        XCTAssertEqual(items.map(\.connectsToNext), [false, false])
    }

    func testParentAndReplyPairConnects() {
        let parent = post("p", createdAt: 100)
        let reply = post("r", createdAt: 200, parent: parent)

        let items = FeedThreading.arrange([reply, parent])

        XCTAssertEqual(items.map(\.post.id), ["p", "r"])
        XCTAssertEqual(items[0].connectsToNext, true)
        XCTAssertEqual(items[1].connectsToPrevious, true)
    }

    func testDuplicatePostIDsAreEmittedOnce() {
        let a = post("a", createdAt: 100)
        let duplicate = post("a", createdAt: 100)
        let b = post("b", createdAt: 200)

        let items = FeedThreading.arrange([b, a, duplicate])

        XCTAssertEqual(items.map(\.post.id), ["b", "a"])
    }

    func testParentCycleDoesNotHang() {
        // Defensive: two posts that (impossibly) name each other as parents must
        // not loop forever; both still render.
        let seedA = post("a", createdAt: 100)
        let seedB = post("b", createdAt: 200, parent: seedA)
        let a = post("a", createdAt: 100, parent: seedB)

        let items = FeedThreading.arrange([seedB, a])

        XCTAssertEqual(Set(items.map(\.post.id)), ["a", "b"])
        XCTAssertEqual(items.count, 2)
    }

    func testMultiAuthorRepliesDoNotMergeIntoOneBlock() {
        // root by A; two replies to root by different authors B and C. The old
        // behavior merged all three into one chronological block; now each reply
        // is an independent row (parent author != reply author).
        let root = post("root", createdAt: 100, author: "a.example")
        let b = post("b", createdAt: 200, author: "b.example", parent: root)
        let c = post("c", createdAt: 300, author: "c.example", parent: root)

        // Realistic newest-first page order.
        let items = FeedThreading.arrange([c, b, root])

        XCTAssertEqual(items.map(\.post.id), ["c", "b", "root"])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, false, false])
        XCTAssertEqual(items.map(\.connectsToNext), [false, false, false])
    }

    func testSelfThreadGroupsWhileForeignReplySplitsOff() {
        // A's self-thread root -> a2 (same author) stays one block; B's reply to
        // a2 (different author) splits into its own row.
        let root = post("root", createdAt: 100, author: "a.example")
        let a2 = post("a2", createdAt: 200, author: "a.example", parent: root)
        let b = post("b", createdAt: 300, author: "b.example", parent: a2)

        // Newest-first page order.
        let items = FeedThreading.arrange([b, a2, root])

        // b is emitted first (its group is encountered first in page order); the
        // {root, a2} self-thread block is emitted oldest-first at a2's position.
        XCTAssertEqual(items.map(\.post.id), ["b", "root", "a2"])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, false, true])
        XCTAssertEqual(items.map(\.connectsToNext), [false, true, false])
    }

    // フォロー中 keeps the fetched order: a self-reply fetched first stays
    // first, and its parent is not pulled up above it.
    func testFetchedOrderKeepsASelfReplyWhereItCame() {
        let parent = post("at://did:plc:a/app.bsky.feed.post/p", createdAt: 100, authorDID: "did:plc:a")
        let b = post("at://did:plc:b/app.bsky.feed.post/b", createdAt: 300, authorDID: "did:plc:b")
        let a = post("at://did:plc:c/app.bsky.feed.post/a", createdAt: 400, authorDID: "did:plc:c")
        let reply = post("at://did:plc:a/app.bsky.feed.post/r", createdAt: 500, authorDID: "did:plc:a", parent: parent)

        let items = FeedThreading.items([reply, a, b, parent], order: .fetched)

        XCTAssertEqual(items.map(\.post.id), [reply.id, a.id, b.id, parent.id])
        XCTAssertEqual(items.map(\.connectsToPrevious), [false, false, false, false])
        XCTAssertEqual(items.map(\.connectsToNext), [false, false, false, false])
    }

    func testThreadedOrderStillGroupsTheSelfThread() {
        let parent = post("at://did:plc:a/app.bsky.feed.post/p", createdAt: 100, authorDID: "did:plc:a")
        let reply = post("at://did:plc:a/app.bsky.feed.post/r", createdAt: 500, authorDID: "did:plc:a", parent: parent)

        XCTAssertEqual(FeedThreading.items([reply, parent], order: .threaded).map(\.post.id), [parent.id, reply.id])
    }
}
