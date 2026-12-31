import XCTest
@testable import YoruMimizukuKit

@MainActor
final class TimelineViewModelTests: XCTestCase {
    /// Returns a queued page per call so a test can script the initial load and
    /// subsequent loadMore/refresh fetches independently.
    private final class StubLoader: TimelineLoading, @unchecked Sendable {
        var pages: [Result<TimelinePage, Error>]
        private(set) var requestedCursors: [String?] = []
        init(pages: [Result<TimelinePage, Error>]) { self.pages = pages }

        convenience init(result: Result<[PostDisplay], Error>, cursor: String? = nil) {
            self.init(pages: [result.map { TimelinePage(posts: $0, cursor: cursor) }])
        }

        func loadPage(cursor: String?) async throws -> TimelinePage {
            requestedCursors.append(cursor)
            guard !pages.isEmpty else { return TimelinePage(posts: [], cursor: nil) }
            return try pages.removeFirst().get()
        }
    }

    private struct StubError: Error {}

    private final class FakeInteractor: PostInteracting, @unchecked Sendable {
        var likeResult: Result<String, Error> = .success("at://me/app.bsky.feed.like/new")
        var repostResult: Result<String, Error> = .success("at://me/app.bsky.feed.repost/new")
        var removeShouldFail = false
        var deleteShouldFail = false
        private(set) var likeCalls = 0
        private(set) var removeLikeCalls = 0
        private(set) var repostCalls = 0
        private(set) var removeRepostCalls = 0
        private(set) var deletePostCalls = 0
        private(set) var lastLikeUri: String?
        private(set) var lastLikeCid: String?
        private(set) var lastRemovedLikeURI: String?
        private(set) var lastDeletedPostURI: String?

        func like(uri: String, cid: String) async throws -> String {
            likeCalls += 1; lastLikeUri = uri; lastLikeCid = cid
            return try likeResult.get()
        }
        func removeLike(recordURI: String) async throws {
            removeLikeCalls += 1; lastRemovedLikeURI = recordURI
            if removeShouldFail { throw StubError() }
        }
        func repost(uri: String, cid: String) async throws -> String {
            repostCalls += 1
            return try repostResult.get()
        }
        func removeRepost(recordURI: String) async throws {
            removeRepostCalls += 1
            if removeShouldFail { throw StubError() }
        }
        func deletePost(uri: String) async throws {
            deletePostCalls += 1; lastDeletedPostURI = uri
            if deleteShouldFail { throw StubError() }
        }
    }

    private func sample(
        id: String, cid: String = "cid", likeCount: Int = 0, viewerLikeURI: String? = nil
    ) -> PostDisplay {
        PostDisplay(
            id: id, cid: cid, authorDisplayName: "Alice", authorHandle: "alice.bsky.social",
            body: "hi", createdAt: Date(timeIntervalSince1970: 1_780_574_400),
            likeCount: likeCount, viewerLikeURI: viewerLikeURI
        )
    }

    func testToggleLikeOptimisticallyLikesThenConfirmsRecordURI() async {
        let interactor = FakeInteractor()
        let post = sample(id: "p1", cid: "c1", likeCount: 3)
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()

        await vm.toggleLike(post)

        XCTAssertTrue(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 4)
        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/new")
        XCTAssertEqual(interactor.likeCalls, 1)
        XCTAssertEqual(interactor.lastLikeUri, "p1")
        XCTAssertEqual(interactor.lastLikeCid, "c1")
    }

    func testToggleLikeOnLikedPostUnlikesAndDeletesRecord() async {
        let interactor = FakeInteractor()
        let post = sample(id: "p1", likeCount: 5, viewerLikeURI: "at://me/app.bsky.feed.like/existing")
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()

        await vm.toggleLike(post)

        XCTAssertFalse(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 4)
        XCTAssertEqual(interactor.removeLikeCalls, 1)
        XCTAssertEqual(interactor.lastRemovedLikeURI, "at://me/app.bsky.feed.like/existing")
    }

    func testToggleLikeRollsBackWhenLikeFails() async {
        let interactor = FakeInteractor()
        interactor.likeResult = .failure(StubError())
        let post = sample(id: "p1", likeCount: 3)
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()

        await vm.toggleLike(post)

        XCTAssertFalse(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 3)
    }

    func testToggleRepostOptimisticallyRepostsThenConfirms() async {
        let interactor = FakeInteractor()
        let post = sample(id: "p1")
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()

        await vm.toggleRepost(post)

        XCTAssertTrue(vm.posts[0].isReposted)
        XCTAssertEqual(vm.posts[0].repostCount, 1)
        XCTAssertEqual(vm.posts[0].viewerRepostURI, "at://me/app.bsky.feed.repost/new")
        XCTAssertEqual(interactor.repostCalls, 1)
    }

    /// An interactor whose like and repost requests wait until the test answers
    /// them, so a test can act while one is being sent.
    private final class GatedInteractor: PostInteracting, @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [CheckedContinuation<String, Error>] = []
        private var calls: [String] = []

        var pendingCount: Int { lock.withLock { waiting.count } }
        var callLog: [String] { lock.withLock { calls } }

        private func hold(_ call: String) async throws -> String {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    calls.append(call)
                    waiting.append(continuation)
                }
            }
        }

        func answer(with result: Result<String, Error>) {
            let continuation = lock.withLock { waiting.isEmpty ? nil : waiting.removeFirst() }
            continuation?.resume(with: result)
        }

        func like(uri: String, cid: String) async throws -> String { try await hold("like") }
        func removeLike(recordURI: String) async throws { lock.withLock { calls.append("removeLike") } }
        func repost(uri: String, cid: String) async throws -> String { try await hold("repost") }
        func removeRepost(recordURI: String) async throws { lock.withLock { calls.append("removeRepost") } }
        func deletePost(uri: String) async throws {}
    }

    /// Pressing repost again while the first repost is being sent must neither
    /// send a second one nor try to delete a record that does not exist yet.
    func testRepostingAgainWhileARepostIsBeingSentDoesNothing() async throws {
        let interactor = GatedInteractor()
        let post = sample(id: "p1")
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()

        let first = Task { await vm.toggleRepost(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        await vm.toggleRepost(vm.posts[0])
        interactor.answer(with: .success("at://me/app.bsky.feed.repost/new"))
        await first.value

        XCTAssertEqual(interactor.callLog, ["repost"])
        XCTAssertEqual(vm.posts[0].viewerRepostURI, "at://me/app.bsky.feed.repost/new")
        XCTAssertEqual(vm.posts[0].repostCount, 1)
    }

    /// A refresh that lands while a like is being sent carries the server's copy
    /// from before the like; the row must stay liked.
    func testARefreshWhileALikeIsBeingSentKeepsThePostLiked() async throws {
        let interactor = GatedInteractor()
        let post = sample(id: "p1", likeCount: 3)
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [post], cursor: nil)),
            .success(TimelinePage(posts: [sample(id: "p1", likeCount: 3)], cursor: nil))
        ])
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        await vm.load()

        let like = Task { await vm.toggleLike(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        await vm.refresh()

        XCTAssertTrue(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 4)

        interactor.answer(with: .success("at://me/app.bsky.feed.like/new"))
        await like.value
        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/new")
    }

    /// A like that fails after a refresh undoes only the like, keeping the
    /// refreshed counts rather than the copy from before the like.
    func testALikeThatFailsAfterARefreshKeepsTheRefreshedCounts() async throws {
        let interactor = GatedInteractor()
        let post = sample(id: "p1", likeCount: 3)
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [post], cursor: nil)),
            .success(TimelinePage(posts: [sample(id: "p1", likeCount: 10)], cursor: nil))
        ])
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        await vm.load()

        let like = Task { await vm.toggleLike(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        await vm.refresh()
        interactor.answer(with: .failure(StubError()))
        await like.value

        XCTAssertFalse(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 10)
    }

    /// A refresh that started before a like succeeded and returns after it still
    /// carries the copy from before the like; the row must stay liked.
    func testARefreshThatStartedBeforeALikeSucceededKeepsThePostLiked() async throws {
        let interactor = GatedInteractor()
        let loader = GatedLoader()
        let post = sample(id: "p1", likeCount: 3)
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        let load = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [post], cursor: nil)))
        await load.value

        let like = Task { await vm.toggleLike(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        let refresh = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        interactor.answer(with: .success("at://me/app.bsky.feed.like/new"))
        await like.value
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "p1", likeCount: 3)], cursor: nil)))
        await refresh.value

        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/new")
        XCTAssertEqual(vm.posts[0].likeCount, 4)
    }

    /// The undo confirmation holds the post as it was when asked; if a refresh
    /// removed the repost meanwhile, confirming sends nothing.
    func testUndoingARepostThatIsAlreadyGoneDoesNothing() async {
        let interactor = FakeInteractor()
        let post = sample(id: "p1")
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])), interactor: interactor)
        await vm.load()
        var asked = post
        asked.viewerRepostURI = "at://me/app.bsky.feed.repost/old"

        await vm.setRepost(asked, on: false)

        XCTAssertFalse(vm.posts[0].isReposted)
        XCTAssertEqual(interactor.repostCalls, 0)
        XCTAssertEqual(interactor.removeRepostCalls, 0)
    }

    /// An older-page fetch that finishes first must not make a head refresh
    /// that started before the like forget it.
    func testAnOlderPageFinishingFirstDoesNotDropALikeAnEarlierRefreshMisses() async throws {
        let interactor = GatedInteractor()
        let loader = GatedLoader()
        let post = sample(id: "p1", likeCount: 3)
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        let load = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [post], cursor: "c1")))
        await load.value

        let refresh = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        let like = Task { await vm.toggleLike(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        interactor.answer(with: .success("at://me/app.bsky.feed.like/new"))
        await like.value
        let older = Task { await vm.loadMore() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: "c1", with: .success(TimelinePage(posts: [sample(id: "p1", likeCount: 4, viewerLikeURI: "at://me/app.bsky.feed.like/new")], cursor: nil)))
        await older.value
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "p1", likeCount: 3)], cursor: "c1")))
        await refresh.value

        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/new")
        XCTAssertEqual(vm.posts[0].likeCount, 4)
    }

    /// A like that succeeded, then an unlike the server rejected: a fetch that
    /// started before both still shows the post liked.
    func testARejectedUnlikeKeepsTheLikeBeforeIt() async throws {
        let interactor = FakeInteractor()
        interactor.removeShouldFail = true
        let loader = GatedLoader()
        let post = sample(id: "p1", likeCount: 3)
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        let load = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [post], cursor: nil)))
        await load.value

        let refresh = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        await vm.toggleLike(post)
        await vm.toggleLike(vm.posts[0])
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "p1", likeCount: 3)], cursor: nil)))
        await refresh.value

        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/new")
        XCTAssertEqual(vm.posts[0].likeCount, 4)
    }

    /// A refresh that shows the post already liked (from another device) keeps
    /// that like when this device's like is rejected.
    func testARejectedLikeKeepsALikeTheServerAlreadyShows() async throws {
        let interactor = GatedInteractor()
        let post = sample(id: "p1", likeCount: 3)
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [post], cursor: nil)),
            .success(TimelinePage(posts: [sample(id: "p1", likeCount: 10, viewerLikeURI: "at://me/app.bsky.feed.like/other")], cursor: nil))
        ])
        let vm = TimelineViewModel(loader: loader, interactor: interactor)
        await vm.load()

        let like = Task { await vm.toggleLike(post) }
        try await waitUntil { interactor.pendingCount == 1 }
        await vm.refresh()
        interactor.answer(with: .failure(StubError()))
        await like.value

        XCTAssertEqual(vm.posts[0].viewerLikeURI, "at://me/app.bsky.feed.like/other")
        XCTAssertEqual(vm.posts[0].likeCount, 10)
    }

    func testDeletePostRemovesRowAndCallsInteractor() async {
        let interactor = FakeInteractor()
        let posts = [sample(id: "at://me/app.bsky.feed.post/a"), sample(id: "at://me/app.bsky.feed.post/b")]
        let vm = TimelineViewModel(loader: StubLoader(result: .success(posts)), interactor: interactor)
        await vm.load()

        await vm.deletePost(posts[0])

        XCTAssertEqual(vm.posts.map(\.id), ["at://me/app.bsky.feed.post/b"])
        XCTAssertEqual(interactor.deletePostCalls, 1)
        XCTAssertEqual(interactor.lastDeletedPostURI, "at://me/app.bsky.feed.post/a")
    }

    func testDeletePostRestoresRowOnFailure() async {
        let interactor = FakeInteractor()
        interactor.deleteShouldFail = true
        let posts = [sample(id: "p1"), sample(id: "p2")]
        let vm = TimelineViewModel(loader: StubLoader(result: .success(posts)), interactor: interactor)
        await vm.load()

        await vm.deletePost(posts[0])

        XCTAssertEqual(vm.posts.map(\.id), ["p1", "p2"])
    }

    func testDeletePostIsNoOpWithoutInteractor() async {
        let posts = [sample(id: "p1")]
        let vm = TimelineViewModel(loader: StubLoader(result: .success(posts)))
        await vm.load()

        await vm.deletePost(posts[0])

        XCTAssertEqual(vm.posts.map(\.id), ["p1"])
    }

    func testToggleLikeIsNoOpWithoutInteractor() async {
        let post = sample(id: "p1", likeCount: 3)
        let vm = TimelineViewModel(loader: StubLoader(result: .success([post])))
        await vm.load()

        await vm.toggleLike(post)

        XCTAssertFalse(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 3)
    }

    func testInitialStateIsIdle() {
        let vm = TimelineViewModel(loader: StubLoader(result: .success([])))
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.posts, [])
        XCTAssertFalse(vm.canLoadMore)
    }

    func testSuccessfulLoadReachesLoaded() async {
        let posts = [sample(id: "p1"), sample(id: "p2")]
        let loader = StubLoader(result: .success(posts), cursor: "c1")
        let vm = TimelineViewModel(loader: loader)

        await vm.load()

        XCTAssertEqual(vm.state, .loaded(posts))
        XCTAssertEqual(vm.posts, posts)
        XCTAssertEqual(loader.requestedCursors, [nil])
        XCTAssertTrue(vm.canLoadMore)
    }

    func testFailedLoadReachesFailed() async {
        let vm = TimelineViewModel(loader: StubLoader(result: .failure(StubError())))

        await vm.load()

        guard case .failed = vm.state else {
            return XCTFail("expected failed state, got \(vm.state)")
        }
        XCTAssertEqual(vm.posts, [])
    }

    func testLoadMoreAppendsOlderPageUsingCursor() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p3"), sample(id: "p4")], cursor: "c2"))
        ])
        let vm = TimelineViewModel(loader: loader)

        await vm.load()
        await vm.loadMore()

        XCTAssertEqual(vm.posts.map(\.id), ["p1", "p2", "p3", "p4"])
        XCTAssertEqual(loader.requestedCursors, [nil, "c1"])
        XCTAssertFalse(vm.isLoadingMore)
    }

    func testLoadMoreIsNoOpWhenCursorExhausted() async {
        let loader = StubLoader(result: .success([sample(id: "p1")]), cursor: nil)
        let vm = TimelineViewModel(loader: loader)

        await vm.load()
        await vm.loadMore()

        XCTAssertEqual(loader.requestedCursors, [nil])
        XCTAssertFalse(vm.canLoadMore)
    }

    func testLoadMoreDropsDuplicatePosts() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p2"), sample(id: "p3")], cursor: "c2"))
        ])
        let vm = TimelineViewModel(loader: loader)

        await vm.load()
        await vm.loadMore()

        XCTAssertEqual(vm.posts.map(\.id), ["p1", "p2", "p3"])
    }

    /// A loader whose responses the test releases one by one, in any order, so a
    /// test can finish requests out of the order they started.
    private final class GatedLoader: TimelineLoading, @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [(cursor: String?, resume: CheckedContinuation<TimelinePage, Error>)] = []
        private var cursors: [String?] = []

        var requestedCursors: [String?] { lock.withLock { cursors } }
        var pendingCount: Int { lock.withLock { waiting.count } }

        func loadPage(cursor: String?) async throws -> TimelinePage {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    cursors.append(cursor)
                    waiting.append((cursor, continuation))
                }
            }
        }

        /// Finish the oldest (or, with `newest`, the latest) pending request made
        /// with `cursor`.
        func release(cursor: String?, newest: Bool = false, with result: Result<TimelinePage, Error>) {
            let continuation: CheckedContinuation<TimelinePage, Error>? = lock.withLock {
                let matches = waiting.indices.filter { waiting[$0].cursor == cursor }
                guard let index = newest ? matches.last : matches.first else { return nil }
                return waiting.remove(at: index).resume
            }
            continuation?.resume(with: result)
        }

        /// Finish whatever request is pending, so a failing assertion never leaves
        /// the test awaiting a request it did not expect.
        func releaseAll(with result: Result<TimelinePage, Error>) {
            let pending = lock.withLock { () -> [CheckedContinuation<TimelinePage, Error>] in
                defer { waiting.removeAll() }
                return waiting.map(\.resume)
            }
            pending.forEach { $0.resume(with: result) }
        }
    }

    private struct TimedOut: Error {}

    /// Waits up to about a second; on timeout the test fails instead of going on
    /// to await a request that never started.
    private func waitUntil(_ condition: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        guard condition() else {
            XCTFail("timed out waiting for the condition", file: file, line: line)
            throw TimedOut()
        }
    }

    // Two head refreshes in flight (polling plus the refresh after posting): the
    // one started first must not land after the newer one and push it down.
    func testEarlierRefreshFinishingLastIsDropped() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "a")], cursor: "c1")))
        await initial.value

        let older = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        let newer = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: nil, newest: true, with: .success(TimelinePage(posts: [sample(id: "c"), sample(id: "b"), sample(id: "a")], cursor: "x")))
        await newer.value
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "b"), sample(id: "a")], cursor: "y")))
        await older.value

        XCTAssertEqual(vm.posts.map(\.id), ["c", "b", "a"])
    }

    // Coming back to an author page after more than a page of new posts: the
    // fresh page does not touch the rows held, so it replaces them and its cursor
    // continues from there instead of skipping the posts in between.
    func testRefreshWithNoOverlapReplacesRowsAndCursor() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "old1"), sample(id: "old2")], cursor: "c-old")),
            .success(TimelinePage(posts: [sample(id: "new1"), sample(id: "new2")], cursor: "c-new"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()

        await vm.refresh()
        await vm.loadMore()

        XCTAssertEqual(vm.posts.map(\.id), ["new1", "new2"])
        XCTAssertEqual(loader.requestedCursors.last, "c-new")
    }

    // An older-page fetch started before such a replacement belongs to the rows
    // that were dropped, so its late page must not be appended.
    func testOlderPageStartedBeforeAReplacementIsDropped() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "old1")], cursor: "c-old")))
        await initial.value

        let tail = Task { await vm.loadMore() }
        try await waitUntil { loader.pendingCount == 1 }
        let head = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "new1")], cursor: "c-new")))
        await head.value
        loader.release(cursor: "c-old", with: .success(TimelinePage(posts: [sample(id: "old2")], cursor: "c-older")))
        await tail.value

        XCTAssertEqual(vm.posts.map(\.id), ["new1"])
        let next = Task { await vm.loadMore() }
        try await waitUntil { loader.pendingCount == 1 }
        XCTAssertEqual(loader.requestedCursors.last, "c-new")
        loader.releaseAll(with: .success(TimelinePage(posts: [], cursor: nil)))
        await next.value
    }

    // A replacement applied by an earlier refresh must not drop a later refresh
    // that finishes afterwards.
    func testLaterRefreshAfterAReplacementIsStillApplied() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "a")], cursor: "c-a")))
        await initial.value

        let earlier = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        let later = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "b")], cursor: "c-b")))
        await earlier.value
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "c"), sample(id: "b")], cursor: "c-c")))
        await later.value

        XCTAssertEqual(vm.posts.map(\.id), ["c", "b"])
    }

    // After a replacement the new tail can fetch its next page at once, even
    // while the dropped fetch for the old rows has not come back yet.
    func testLoadMoreCanStartRightAfterAReplacement() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "old1")], cursor: "c-old")))
        await initial.value

        let staleTail = Task { await vm.loadMore() }
        try await waitUntil { loader.pendingCount == 1 }
        let head = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "new1")], cursor: "c-new")))
        await head.value

        let freshTail = Task { await vm.loadMore() }
        try await waitUntil { loader.requestedCursors.contains("c-new") }
        loader.release(cursor: "c-old", with: .success(TimelinePage(posts: [sample(id: "old2")], cursor: "c-older")))
        await staleTail.value
        loader.release(cursor: "c-new", with: .success(TimelinePage(posts: [sample(id: "new2")], cursor: nil)))
        await freshTail.value

        XCTAssertEqual(vm.posts.map(\.id), ["new1", "new2"])
        XCTAssertFalse(vm.isLoadingMore)
        loader.releaseAll(with: .success(TimelinePage(posts: [], cursor: nil)))
    }

    // A feed that was empty adopts the first non-empty page's cursor, so its
    // second page can be reached.
    func testRefreshOfAnEmptyFeedAdoptsTheCursor() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [], cursor: nil)),
            .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p1")], cursor: "c1"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()

        await vm.refresh()

        XCTAssertEqual(vm.posts.map(\.id), ["p1"])
        XCTAssertTrue(vm.canLoadMore)
    }

    // Returning to an author page in the detail pane restarts its polling; the
    // pages already read further down must survive that restart.
    func testRestartingPollingKeepsPagesAlreadyLoaded() async throws {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p3"), sample(id: "p4")], cursor: "c2")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        await vm.loadMore()

        vm.startPolling(every: .seconds(3600))
        try await waitUntil { vm.posts.count == 5 }
        vm.stopPolling()
        await vm.loadMore()

        XCTAssertEqual(vm.posts.map(\.id), ["p0", "p1", "p2", "p3", "p4"])
        XCTAssertEqual(loader.requestedCursors.last, "c2")
    }

    // Scrolling to the bottom of an author page right after returning to it can
    // finish an older-page fetch while the head refresh is still in flight.
    func testRefreshAndLoadMoreFinishingOutOfOrderKeepBothResults() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p2")], cursor: "c1")))
        await initial.value

        let head = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        let tail = Task { await vm.loadMore() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: "c1", with: .success(TimelinePage(posts: [sample(id: "p3")], cursor: "c2")))
        await tail.value
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1")], cursor: "c0")))
        await head.value

        XCTAssertEqual(vm.posts.map(\.id), ["p0", "p1", "p2", "p3"])
    }

    // Restarting polling while the first load is still in flight starts a second
    // load; the first one's late failure must not replace the newer result.
    func testLateResultOfAnEarlierLoadIsIgnored() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let first = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        let second = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 2 }

        loader.release(cursor: nil, newest: true, with: .success(TimelinePage(posts: [sample(id: "p1")], cursor: "c1")))
        await second.value
        loader.release(cursor: nil, with: .failure(StubError()))
        await first.value

        XCTAssertEqual(vm.posts.map(\.id), ["p1"])
    }

    func testRefreshMergesFreshPostsOnTop() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p2"), sample(id: "p3")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p1"), sample(id: "p2")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)

        await vm.load()
        await vm.refresh()

        XCTAssertEqual(vm.posts.map(\.id), ["p1", "p2", "p3"])
    }

    func testRefreshKeepsCurrentFeedOnFailure() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p1")], cursor: "c1")),
            .failure(StubError())
        ])
        let vm = TimelineViewModel(loader: loader)

        await vm.load()
        await vm.refresh()

        XCTAssertEqual(vm.posts.map(\.id), ["p1"])
    }

    func testLoadReportsSuccessAndFailure() async {
        let ok = TimelineViewModel(loader: StubLoader(result: .success([sample(id: "p1")])))
        let okResult = await ok.load()
        XCTAssertTrue(okResult)

        let bad = TimelineViewModel(loader: StubLoader(result: .failure(StubError())))
        let badResult = await bad.load()
        XCTAssertFalse(badResult)
    }

    func testRefreshReportsSuccessAndFailure() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p1")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1")], cursor: "c0")),
            .failure(StubError())
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()

        let okResult = await vm.refresh()
        XCTAssertTrue(okResult)

        let badResult = await vm.refresh()
        XCTAssertFalse(badResult)
    }

    func testInitialUnreadCountIsZero() {
        let vm = TimelineViewModel(loader: StubLoader(result: .success([])))
        XCTAssertEqual(vm.unreadCount, 0)
    }

    func testFirstLoadTreatsExistingPostsAsSeen() async {
        let vm = TimelineViewModel(loader: StubLoader(result: .success([sample(id: "p1"), sample(id: "p2")])))
        await vm.load()
        XCTAssertEqual(vm.unreadCount, 0)
    }

    func testRefreshAddsToUnreadWhenInactive() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p2"), sample(id: "p3")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()      // baseline: head is p2
        await vm.refresh()   // p0, p1 land above p2
        XCTAssertEqual(vm.unreadCount, 2)
    }

    func testMarkSeenResetsUnread() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        await vm.refresh()
        XCTAssertEqual(vm.unreadCount, 2)
        vm.markSeen()
        XCTAssertEqual(vm.unreadCount, 0)
    }

    func testActiveTabStaysAtZeroOnRefresh() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1"), sample(id: "p2")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        vm.setActive(true)
        await vm.refresh()
        XCTAssertEqual(vm.unreadCount, 0)
    }

    func testDeactivatedTabAccumulatesUnread() async {
        let loader = StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "p2")], cursor: "c1")),
            .success(TimelinePage(posts: [sample(id: "p0"), sample(id: "p1"), sample(id: "p2")], cursor: "c0"))
        ])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        vm.setActive(true)    // marks seen at p2
        vm.setActive(false)   // now inactive; fresh posts should accumulate
        await vm.refresh()    // p0, p1 land above the seen head p2
        XCTAssertEqual(vm.unreadCount, 2)
    }

    // MARK: - Holding

    private func page(_ ids: [String]) -> Result<TimelinePage, Error> {
        .success(TimelinePage(posts: ids.map { sample(id: $0) }, cursor: nil))
    }

    func testHoldingAccumulatesAndAcceptsWithoutMovingVisibleRows() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]), page(["x", "a"]), page(["y", "x"])]))
        await vm.load()
        vm.holdNewPosts()
        let position = ReadingPosition(rowIDs: ["a", "b"], index: 1, offset: -4)
        vm.reading.position = position
        var moves: [ReadingPosition?] = []
        let subscription = vm.reading.moves.sink { moves.append($0) }
        await vm.refresh()
        await vm.refresh()
        XCTAssertEqual(vm.posts.map(\.id), ["a", "b"])
        XCTAssertEqual(vm.reading.newCount, 2)
        XCTAssertEqual(vm.unreadCount, 2)
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["y", "x", "a", "b"])
        XCTAssertEqual(vm.reading.newCount, 0)
        XCTAssertEqual(vm.reading.returnPosition, position)
        XCTAssertEqual(moves.count, 1)
        XCTAssertNil(moves[0])
        withExtendedLifetime(subscription) {}
    }

    func testAcceptWithoutNewPostsDoesNotMove() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]), page(["a"])]))
        await vm.load()
        vm.holdNewPosts()
        var moved = false
        let subscription = vm.reading.moves.sink { _ in moved = true }
        await vm.acceptNewPosts()
        XCTAssertFalse(moved)
        XCTAssertNil(vm.reading.returnPosition)
        XCTAssertEqual(vm.posts.map(\.id), ["a"])
        withExtendedLifetime(subscription) {}
    }

    func testGapKeepsOldRowsAndMovesUntilConnected() async {
        let loader = StubLoader(pages: [page(["a", "b"]),
            .success(TimelinePage(posts: [sample(id: "z")], cursor: "gap1")),
            .failure(StubError()),
            .success(TimelinePage(posts: [sample(id: "y")], cursor: "gap2")),
            page(["x", "a"])])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        XCTAssertEqual(vm.posts.map(\.id), ["a", "b"])
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["z", "a", "b"])
        await vm.fillGap(after: "z")
        XCTAssertTrue(vm.hasGap(after: "z"))
        await vm.fillGap(after: "z")
        XCTAssertFalse(vm.hasGap(after: "z"))
        XCTAssertTrue(vm.hasGap(after: "y"))
        await vm.fillGap(after: "y")
        XCTAssertFalse(vm.hasGap(after: "y"))
        XCTAssertEqual(vm.posts.map(\.id), ["z", "y", "x", "a", "b"])
    }

    func testHoldingCopiesOnlyInteractionFieldsAndSkipsMovedReturnRow() async {
        let original = sample(id: "a")
        let repost = PostDisplay(id: "a", authorDisplayName: "Changed", authorHandle: "other",
            body: "a much longer body", createdAt: original.createdAt, contextLabel: "Reposted by Bob",
            replyCount: 3, repostCount: 4, likeCount: 5, viewerLikeURI: "like", viewerRepostURI: "repost")
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]),
            .success(TimelinePage(posts: [sample(id: "x"), repost], cursor: "gap"))]))
        await vm.load()
        vm.holdNewPosts()
        vm.reading.position = ReadingPosition(rowIDs: ["a", "b"], index: 0, offset: -9)
        await vm.refresh()
        XCTAssertFalse(vm.hasGap(after: "a"))
        XCTAssertNil(vm.posts[0].contextLabel)
        XCTAssertEqual(vm.posts[0].body, original.body)
        XCTAssertEqual(vm.posts[0].replyCount, 3)
        XCTAssertEqual(vm.posts[0].repostCount, 4)
        XCTAssertEqual(vm.posts[0].likeCount, 5)
        XCTAssertEqual(vm.posts[0].viewerLikeURI, "like")
        XCTAssertEqual(vm.posts[0].viewerRepostURI, "repost")
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["x", "a", "b"])
        XCTAssertTrue(vm.hasGap(after: "a"))
        XCTAssertEqual(vm.posts[1].contextLabel, "Reposted by Bob")
        XCTAssertEqual(vm.reading.returnPosition, ReadingPosition(rowIDs: ["b"], index: 0, offset: -9))
    }

    func testMutingRemovesHeldRowsAndReducesNewCount() async {
        let bob = "at://did:plc:bob/app.bsky.feed.post/1"
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]), page([bob, "x", "a"])]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        vm.removePosts(byAuthor: "did:plc:bob")
        XCTAssertEqual(vm.reading.newCount, 1)
        XCTAssertEqual(vm.unreadCount, 1)
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["x", "a"])
    }

    func testLikeOnHeldPostSurvivesAcceptance() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]), page(["x", "a"])]),
                                   interactor: FakeInteractor())
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.toggleLike(sample(id: "x"))
        await vm.acceptNewPosts()
        XCTAssertTrue(vm.posts[0].isLiked)
        XCTAssertEqual(vm.posts[0].likeCount, 1)
    }

    func testHoldingMatchesImmediateRefreshOrderAndUnreadCount() async {
        let pages = [page(["a", "b"]), page(["x", "a"]), page(["y", "x"])]
        let held = TimelineViewModel(loader: StubLoader(pages: pages))
        let immediate = TimelineViewModel(loader: StubLoader(pages: pages))
        await held.load()
        await immediate.load()
        held.holdNewPosts()
        await held.refresh()
        await immediate.refresh()
        XCTAssertEqual(held.unreadCount, immediate.unreadCount)
        await held.refresh()
        await immediate.refresh()
        XCTAssertEqual(held.unreadCount, immediate.unreadCount)
        await held.acceptNewPosts()
        XCTAssertEqual(held.posts, immediate.posts)
    }

    func testLoadMoreUpdatesBothListsWithoutCountingOlderRowsAsNew() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            .success(TimelinePage(posts: [sample(id: "a")], cursor: "older")),
            page(["x", "a"]), page(["b", "c"])]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.loadMore()
        XCTAssertEqual(vm.posts.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(vm.reading.newCount, 1)
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["x", "a", "b", "c"])
    }

    func testFailedDeleteRestoresBothOriginalPositions() async {
        let interactor = FakeInteractor()
        interactor.deleteShouldFail = true
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]), page(["x", "a", "b"])]),
                                   interactor: interactor)
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.deletePost(sample(id: "a"))
        XCTAssertEqual(vm.posts.map(\.id), ["a", "b"])
        await vm.deletePost(sample(id: "x"))
        XCTAssertEqual(vm.reading.newCount, 1)
        await vm.acceptNewPosts()
        XCTAssertEqual(vm.posts.map(\.id), ["x", "a", "b"])
    }

    func testGapSkipsHiddenPageAndRelocatesWhenAnchorIsMuted() async {
        let bob = "at://did:plc:bob/app.bsky.feed.post/1"
        let hidden = "at://did:plc:hidden/app.bsky.feed.post/1"
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]),
            .success(TimelinePage(posts: [sample(id: "z"), sample(id: bob)], cursor: "gap1")),
            .success(TimelinePage(posts: [sample(id: hidden)], cursor: "gap2")), page(["y", "a"])]))
        await vm.load()
        vm.holdNewPosts()
        vm.removePosts(byAuthor: "did:plc:hidden")
        await vm.refresh()
        vm.removePosts(byAuthor: "did:plc:bob")
        XCTAssertFalse(vm.hasGap(after: "z"))
        await vm.acceptNewPosts()
        XCTAssertTrue(vm.hasGap(after: "z"))
        XCTAssertFalse(vm.hasGap(after: bob))
        await vm.fillGap(after: "z")
        XCTAssertFalse(vm.hasGap(after: "z"))
        XCTAssertEqual(vm.posts.map(\.id), ["z", "y", "a"])
    }

    func testSuccessfulReloadDiscardsHeldRowsAndGaps() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]),
            .success(TimelinePage(posts: [sample(id: "z")], cursor: "gap")), page(["b"])]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.load()
        XCTAssertEqual(vm.reading.newCount, 0)
        XCTAssertFalse(vm.hasGap(after: "z"))
        XCTAssertEqual(vm.posts.map(\.id), ["b"])
    }

    func testGapCoalescesRequestsAndDiscardsResponseAfterReload() async throws {
        let loader = GatedLoader()
        let vm = TimelineViewModel(loader: loader)
        let initial = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: page(["a"]))
        await initial.value
        vm.holdNewPosts()
        let refresh = Task { await vm.refresh() }
        try await waitUntil { loader.pendingCount == 1 }
        loader.release(cursor: nil, with: .success(TimelinePage(posts: [sample(id: "z")], cursor: "gap")))
        await refresh.value
        await vm.acceptNewPosts()
        let filling = Task { await vm.fillGap(after: "z") }
        try await waitUntil { loader.pendingCount == 1 }
        await vm.fillGap(after: "z")
        XCTAssertEqual(loader.requestedCursors.filter { $0 == "gap" }.count, 1)
        let reload = Task { await vm.load() }
        try await waitUntil { loader.pendingCount == 2 }
        loader.release(cursor: nil, with: page(["fresh"]))
        await reload.value
        loader.release(cursor: "gap", with: page(["stale", "a"]))
        await filling.value
        XCTAssertEqual(vm.posts.map(\.id), ["fresh"])
        XCTAssertFalse(vm.hasGap(after: "z"))
    }

    func testHoldingDoesNotPublishUnchangedVisibleRows() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a"]), page(["x", "a"])]))
        await vm.load()
        vm.holdNewPosts()
        var updates = 0
        let subscription = vm.$state.dropFirst().sink { _ in updates += 1 }
        await vm.refresh()
        XCTAssertEqual(updates, 0)
        XCTAssertEqual(vm.reading.newCount, 1)
        withExtendedLifetime(subscription) {}
    }

    func testEmptyHeldTimelineUsesFreshCursorAfterAcceptance() async {
        let loader = StubLoader(pages: [page([]),
            .success(TimelinePage(posts: [sample(id: "x")], cursor: "older")), page(["a"])])
        let vm = TimelineViewModel(loader: loader)
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        XCTAssertTrue(vm.posts.isEmpty)
        XCTAssertFalse(vm.hasGap(after: "x"))
        await vm.acceptNewPosts()
        await vm.loadMore()
        XCTAssertEqual(loader.requestedCursors.last!, "older")
        XCTAssertEqual(vm.posts.map(\.id), ["x", "a"])
    }

    private func repost(_ id: String, key: String) -> PostDisplay {
        var post = PostDisplay(id: id, authorDisplayName: "Author", authorHandle: "author.test",
                               body: id, createdAt: Date(timeIntervalSince1970: 0), contextLabel: "Same name reposted")
        post.repostKey = key
        return post
    }

    func testGapAfterPageContainingRepostAndOriginal() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]),
            .success(TimelinePage(posts: [sample(id: "z"), repost("x", key: "first"), sample(id: "y"), sample(id: "x")], cursor: "gap")),
            page(["w", "a"])]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.acceptNewPosts()
        await vm.fillGap(after: "y")
        XCTAssertEqual(vm.posts.map(\.id), ["z", "x", "y", "w", "a", "b"])
        XCTAssertFalse(vm.hasGap(after: "y"))
    }

    func testRepostedGapAnchorDoesNotMoveGap() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]),
            .success(TimelinePage(posts: [sample(id: "z"), sample(id: "y")], cursor: "gap")),
            .success(TimelinePage(posts: [repost("y", key: "new"), sample(id: "z")], cursor: "unused")),
            page(["w", "a"])]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.refresh()
        await vm.acceptNewPosts()
        XCTAssertTrue(vm.hasGap(after: "z"))
        await vm.fillGap(after: "z")
        XCTAssertEqual(vm.posts.map(\.id), ["y", "z", "w", "a", "b"])
    }

    func testDeletedHeadAndOverlappingGapPagesKeepPageOrder() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page(["a", "b"]),
            .success(TimelinePage(posts: [sample(id: "z"), sample(id: "y")], cursor: "gap1")),
            .success(TimelinePage(posts: [sample(id: "y"), sample(id: "x")], cursor: "gap2")),
            .success(TimelinePage(posts: [sample(id: "x"), sample(id: "w")], cursor: "gap3")),
            page(["v", "a"])]), interactor: FakeInteractor())
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        await vm.acceptNewPosts()
        await vm.deletePost(sample(id: "z"))
        await vm.refresh()
        await vm.acceptNewPosts()
        await vm.fillGap(after: "x")
        await vm.fillGap(after: "w")
        XCTAssertEqual(vm.posts.map(\.id), ["y", "x", "w", "v", "a", "b"])
        XCTAssertFalse(vm.hasGap(after: "w"))
    }

    func testRepostKeyDistinguishesIdenticalContextLabels() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            .success(TimelinePage(posts: [repost("a", key: "did:first|1"), sample(id: "b")], cursor: nil)),
            .success(TimelinePage(posts: [sample(id: "z"), repost("a", key: "did:second|2")], cursor: "gap"))]))
        await vm.load()
        vm.holdNewPosts()
        await vm.refresh()
        XCTAssertFalse(vm.hasGap(after: "a"))
        await vm.acceptNewPosts()
        XCTAssertTrue(vm.hasGap(after: "a"))
    }

    // MARK: - Muting

    func testRemovingAnAuthorDropsTheirPostsOnly() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [page([
            "at://did:plc:bob/app.bsky.feed.post/1",
            "at://did:plc:alice/app.bsky.feed.post/2",
            "at://did:plc:bob/app.bsky.feed.post/3"
        ])]))
        await vm.load()

        vm.removePosts(byAuthor: "did:plc:bob")

        XCTAssertEqual(vm.posts.map(\.id), ["at://did:plc:alice/app.bsky.feed.post/2"])
    }

    /// A fetch that was already out when the author was muted must not bring
    /// their posts back.
    func testAMutedAuthorStaysOutOfLaterFetches() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            page(["at://did:plc:alice/app.bsky.feed.post/1"]),
            page(["at://did:plc:bob/app.bsky.feed.post/9", "at://did:plc:alice/app.bsky.feed.post/1"])
        ]))
        await vm.load()
        vm.removePosts(byAuthor: "did:plc:bob")

        _ = await vm.refresh()

        XCTAssertEqual(vm.posts.map(\.id), ["at://did:plc:alice/app.bsky.feed.post/1"])
    }

    /// Muting the author of the post the unread boundary sits on moves the
    /// boundary to the next post instead of making everything unread.
    func testMutingTheSeenHeadsAuthorKeepsTheUnreadBoundary() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            page(["at://did:plc:bob/app.bsky.feed.post/1", "at://did:plc:alice/app.bsky.feed.post/2"]),
            page([
                "at://did:plc:carol/app.bsky.feed.post/3",
                "at://did:plc:bob/app.bsky.feed.post/1",
                "at://did:plc:alice/app.bsky.feed.post/2"
            ])
        ]))
        await vm.load()
        vm.removePosts(byAuthor: "did:plc:bob")

        _ = await vm.refresh()

        XCTAssertEqual(vm.unreadCount, 1)
    }

    /// Muting the author of the last seen post, with nothing seen after it,
    /// keeps the newer posts above it unread.
    func testMutingTheLastSeenPostKeepsNewerPostsUnread() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            page(["at://did:plc:bob/app.bsky.feed.post/1"]),
            page(["at://did:plc:carol/app.bsky.feed.post/2", "at://did:plc:bob/app.bsky.feed.post/1"])
        ]))
        await vm.load()
        _ = await vm.refresh()
        XCTAssertEqual(vm.unreadCount, 1)

        vm.removePosts(byAuthor: "did:plc:bob")

        XCTAssertEqual(vm.unreadCount, 1)
    }

    /// A first page made only of muted posts must not strand the reader: the
    /// next page is fetched.
    func testAFirstPageOfOnlyMutedPostsFetchesTheNextPage() async {
        let vm = TimelineViewModel(loader: StubLoader(pages: [
            page(["at://did:plc:alice/app.bsky.feed.post/0"]),
            .success(TimelinePage(posts: [sample(id: "at://did:plc:bob/app.bsky.feed.post/1")], cursor: "c1")),
            page(["at://did:plc:alice/app.bsky.feed.post/2"])
        ]))
        await vm.load()
        vm.removePosts(byAuthor: "did:plc:bob")

        await vm.load()

        XCTAssertEqual(vm.posts.map(\.id), ["at://did:plc:alice/app.bsky.feed.post/2"])
    }
}
