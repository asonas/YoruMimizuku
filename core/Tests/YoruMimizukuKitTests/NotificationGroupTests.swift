import XCTest
import BlueskyCore
@testable import YoruMimizukuKit

final class NotificationGroupTests: XCTestCase {
    private func display(
        id: String,
        reason: NotificationReason,
        handle: String,
        subjectURI: String?,
        recordURI: String? = nil,
        text: String? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 0),
        isRead: Bool = false
    ) -> NotificationDisplay {
        NotificationDisplay(
            id: id,
            reason: reason,
            authorDisplayName: handle,
            authorHandle: handle,
            avatarURL: nil,
            text: text,
            createdAt: createdAt,
            isRead: isRead,
            subjectURI: subjectURI,
            recordURI: recordURI
        )
    }

    // A like or repost opens the post it targets.
    func testALikeOpensItsSubjectPost() {
        let group = NotificationGroup.group([
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://mine", recordURI: "at://like")
        ])[0]
        XCTAssertEqual(group.openTarget, .post(uri: "at://mine"))
    }

    // A reply, mention or quote opens the incoming post, not the post it answers.
    func testRepliesMentionsAndQuotesOpenTheIncomingPost() {
        for reason in [NotificationReason.reply, .mention, .quote] {
            let group = NotificationGroup.group([
                display(id: "1", reason: reason, handle: "a", subjectURI: "at://mine", recordURI: "at://theirs")
            ])[0]
            XCTAssertEqual(group.openTarget, .post(uri: "at://theirs"), "\(reason)")
        }
    }

    func testAFollowOpensTheFollowersProfile() {
        let group = NotificationGroup.group([
            display(id: "1", reason: .follow, handle: "a", subjectURI: nil, recordURI: "at://follow")
        ])[0]
        XCTAssertEqual(group.openTarget, .author(group.actors[0]))
    }

    func testANotificationWithoutAPostOpensNothing() {
        let group = NotificationGroup.group([
            display(id: "1", reason: .like, handle: "a", subjectURI: nil)
        ])[0]
        XCTAssertNil(group.openTarget)
    }

    func testGroupsLikesOnSameSubjectIntoOneGroupWithMultipleActors() {
        let items = [
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1"),
            display(id: "2", reason: .like, handle: "b", subjectURI: "at://post/1")
        ]
        let groups = NotificationGroup.group(items)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].reason, .like)
        XCTAssertEqual(groups[0].actors.map(\.handle), ["a", "b"])
        XCTAssertEqual(groups[0].subjectURI, "at://post/1")
    }

    func testLikeAndRepostOnSameSubjectAreSeparateGroups() {
        let items = [
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1"),
            display(id: "2", reason: .repost, handle: "a", subjectURI: "at://post/1")
        ]
        let groups = NotificationGroup.group(items)
        XCTAssertEqual(groups.count, 2)
    }

    func testRepliesAreNotGrouped() {
        let items = [
            display(id: "1", reason: .reply, handle: "a", subjectURI: "at://post/1", text: "hi"),
            display(id: "2", reason: .reply, handle: "b", subjectURI: "at://post/1", text: "yo")
        ]
        let groups = NotificationGroup.group(items)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].actors.count, 1)
    }

    func testPreservesFirstOccurrenceOrder() {
        let items = [
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1"),
            display(id: "2", reason: .follow, handle: "b", subjectURI: nil),
            display(id: "3", reason: .like, handle: "c", subjectURI: "at://post/1")
        ]
        let groups = NotificationGroup.group(items)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].reason, .like)
        XCTAssertEqual(groups[0].actors.map(\.handle), ["a", "c"])
        XCTAssertEqual(groups[1].reason, .follow)
    }

    func testGroupIsReadOnlyWhenAllItemsRead() {
        let items = [
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1", isRead: true),
            display(id: "2", reason: .like, handle: "b", subjectURI: "at://post/1", isRead: false)
        ]
        let groups = NotificationGroup.group(items)
        XCTAssertFalse(groups[0].isRead)
    }

    func testLatestCreatedAtIsMaxOfGroup() {
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)
        let items = [
            display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1", createdAt: newer),
            display(id: "2", reason: .like, handle: "b", subjectURI: "at://post/1", createdAt: older)
        ]
        let groups = NotificationGroup.group(items)
        XCTAssertEqual(groups[0].latestCreatedAt, newer)
    }

    func testWithSubjectAttachesSnippet() {
        let items = [display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1")]
        let group = NotificationGroup.group(items)[0]
        let url = URL(string: "https://cdn.example/thumb.jpg")
        let updated = group.withSubject(text: "hello", imageURL: url)
        XCTAssertEqual(updated.subjectText, "hello")
        XCTAssertEqual(updated.subjectImageURL, url)
    }

    private func subjectPost(text: String, labels: [Label]) -> PostView {
        PostView(
            uri: "at://post/1", cid: "cid",
            author: ProfileViewBasic(did: "did:plc:me", handle: "me.bsky.social", displayName: nil, avatar: nil),
            record: PostRecord(text: text, createdAt: "2026-06-04T12:00:00.000Z"),
            replyCount: nil, repostCount: nil, likeCount: nil,
            indexedAt: "2026-06-04T12:00:01.000Z",
            embed: PostEmbed(images: [EmbedImage(thumb: "https://cdn.example/thumb.jpg", fullsize: "https://cdn.example/full.jpg", alt: "")]),
            labels: labels
        )
    }

    func testWithSubjectPostShowsTheFirstThumbnail() {
        let group = NotificationGroup.group([display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1")])[0]
        let updated = group.withSubject(subjectPost(text: "hello", labels: []))
        XCTAssertEqual(updated.subjectText, "hello")
        XCTAssertEqual(updated.subjectImageURL, URL(string: "https://cdn.example/thumb.jpg"))
    }

    func testWithSubjectPostHidesALabeledPostsThumbnail() {
        let group = NotificationGroup.group([display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1")])[0]

        let withText = group.withSubject(subjectPost(text: "hello", labels: [Label(val: "graphic-media")]))
        XCTAssertNil(withText.subjectImageURL)
        XCTAssertEqual(withText.subjectText, "hello")

        let imageOnly = group.withSubject(subjectPost(text: "", labels: [Label(val: "sexual")]))
        XCTAssertNil(imageOnly.subjectImageURL)
        XCTAssertEqual(imageOnly.subjectText, "閲覧注意の画像")
    }

    func testWithSubjectPostNamesALabeledImageEvenWhenItsThumbnailIsUnreadable() {
        let group = NotificationGroup.group([display(id: "1", reason: .like, handle: "a", subjectURI: "at://post/1")])[0]
        let post = PostView(
            uri: "at://post/1", cid: "cid",
            author: ProfileViewBasic(did: "did:plc:me", handle: "me.bsky.social", displayName: nil, avatar: nil),
            record: PostRecord(text: "", createdAt: "2026-06-04T12:00:00.000Z"),
            replyCount: nil, repostCount: nil, likeCount: nil,
            indexedAt: "2026-06-04T12:00:01.000Z",
            embed: PostEmbed(images: [EmbedImage(thumb: "", fullsize: "", alt: "")]),
            labels: [Label(val: "porn")]
        )

        XCTAssertEqual(group.withSubject(post).subjectText, "閲覧注意の画像")
    }

    func testActionSummarySingleLikeReadsBlueskyStyle() {
        let items = [display(id: "1", reason: .like, handle: "joker1007", subjectURI: "at://post/1")]
        let group = NotificationGroup.group(items)[0]
        XCTAssertEqual(group.actionSummary, "joker1007があなたの投稿をいいねしました")
    }

    func testActionSummaryAggregatedLikeMentionsOthersCount() {
        let items = [
            display(id: "1", reason: .like, handle: "joker1007", subjectURI: "at://post/1"),
            display(id: "2", reason: .like, handle: "kiryuanzu", subjectURI: "at://post/1"),
            display(id: "3", reason: .like, handle: "kakutani", subjectURI: "at://post/1")
        ]
        let group = NotificationGroup.group(items)[0]
        XCTAssertEqual(group.actionSummary, "joker1007および他2人があなたの投稿をいいねしました")
    }

    func testActionSummaryFollowHasNoSubjectPhrase() {
        let items = [display(id: "1", reason: .follow, handle: "kokko", subjectURI: nil)]
        let group = NotificationGroup.group(items)[0]
        XCTAssertEqual(group.actionSummary, "kokkoがあなたをフォローしました")
    }

    func testActionSummaryRepostUsesRepostVerb() {
        let items = [
            display(id: "1", reason: .repost, handle: "alice", subjectURI: "at://post/1"),
            display(id: "2", reason: .repost, handle: "bob", subjectURI: "at://post/1")
        ]
        let group = NotificationGroup.group(items)[0]
        XCTAssertEqual(group.actionSummary, "aliceおよび他1人があなたの投稿をリポストしました")
    }
}
