import XCTest
@testable import YoruMimizukuKit

@MainActor
final class ProfileHeaderViewModelTests: XCTestCase {
    private final class StubLoader: AuthorProfileLoading, @unchecked Sendable {
        let result: Result<AuthorProfile, Error>
        init(_ result: Result<AuthorProfile, Error>) { self.result = result }
        func loadProfile(actor: String) async throws -> AuthorProfile {
            try result.get()
        }
    }

    private struct LoadError: Error {}

    private func profile(did: String = "did:plc:alice") -> AuthorProfile {
        AuthorProfile(
            did: did, handle: "alice.bsky.social", displayName: "Alice",
            avatarURL: URL(string: "https://cdn.example/alice.jpg"), bio: "hello"
        )
    }

    func testLoadSuccessSetsProfile() async {
        let loaded = profile()
        let vm = ProfileHeaderViewModel(loader: StubLoader(.success(loaded)), actor: "did:plc:alice")

        await vm.load()

        XCTAssertEqual(vm.profile, loaded)
        XCTAssertFalse(vm.failed)
    }

    func testLoadFailureKeepsInitialAndMarksFailed() async {
        let initial = profile()
        let vm = ProfileHeaderViewModel(
            loader: StubLoader(.failure(LoadError())), actor: "did:plc:alice", initial: initial
        )

        await vm.load()

        XCTAssertEqual(vm.profile, initial)
        XCTAssertTrue(vm.failed)
    }

    func testCountTextGroupsKnownCountsAndMarksUnknownOnes() {
        XCTAssertEqual(AuthorProfile.countText(1284), "1,284")
        XCTAssertEqual(AuthorProfile.countText(0), "0")
        XCTAssertEqual(AuthorProfile.countText(nil), "—")
    }

    func testUnresolvedHandleIsNotCopyable() {
        let invalid = AuthorProfile(did: "did:plc:x", handle: "handle.invalid", displayName: nil, avatarURL: nil, bio: nil)
        XCTAssertNil(invalid.copyableHandle)
        XCTAssertEqual(profile().copyableHandle, "alice.bsky.social")
    }
}

private actor HeldProfileLoader: AuthorProfileLoading {
    private var pending: CheckedContinuation<AuthorProfile, Error>?
    private var requestID = UUID()
    private var waitID = UUID()
    private var arrived: CheckedContinuation<Void, Never>?

    func loadProfile(actor: String) async throws -> AuthorProfile {
        try await withCheckedThrowingContinuation {
            pending?.resume(throwing: RequestTimeout())
            pending = $0
            let id = UUID()
            requestID = id
            Task {
                try? await Task.sleep(for: .seconds(5))
                guard requestID == id, pending != nil else { return }
                XCTFail("Held profile load was not released")
                pending?.resume(throwing: RequestTimeout())
                pending = nil
            }
            arrived?.resume()
            arrived = nil
        }
    }

    func waitForRequest(file: StaticString = #filePath, line: UInt = #line) async {
        if pending != nil { return }
        let id = UUID()
        waitID = id
        await withCheckedContinuation {
            arrived = $0
            Task {
                try? await Task.sleep(for: .seconds(5))
                guard waitID == id, let waiting = arrived else { return }
                arrived = nil
                XCTFail("Expected profile load did not arrive", file: file, line: line)
                waiting.resume()
            }
        }
    }

    func finish(_ profile: AuthorProfile) {
        pending?.resume(returning: profile)
        pending = nil
    }

    func fail() {
        pending?.resume(throwing: Failure())
        pending = nil
    }

    private struct Failure: Error {}
    private struct RequestTimeout: Error {}
}

private actor HeldFollower: AccountFollowing {
    private(set) var followed: [String] = []
    private(set) var unfollowed: [String] = []
    private var pending: CheckedContinuation<String, Error>?
    private var requestID = UUID()
    private var waitID = UUID()
    private var arrived: CheckedContinuation<Void, Never>?

    func follow(did: String) async throws -> String {
        followed.append(did)
        return try await hold()
    }

    func unfollow(recordURI: String) async throws {
        unfollowed.append(recordURI)
        _ = try await hold()
    }

    private func hold() async throws -> String {
        try await withCheckedThrowingContinuation {
            pending?.resume(throwing: RequestTimeout())
            pending = $0
            let id = UUID()
            requestID = id
            Task {
                try? await Task.sleep(for: .seconds(5))
                guard requestID == id, pending != nil else { return }
                XCTFail("Held follow or unfollow request was not released")
                pending?.resume(throwing: RequestTimeout())
                pending = nil
            }
            arrived?.resume()
            arrived = nil
        }
    }

    func waitForRequest(file: StaticString = #filePath, line: UInt = #line) async {
        if pending != nil { return }
        let id = UUID()
        waitID = id
        await withCheckedContinuation {
            arrived = $0
            Task {
                try? await Task.sleep(for: .seconds(5))
                guard waitID == id, let waiting = arrived else { return }
                arrived = nil
                XCTFail("Expected follow or unfollow request did not arrive", file: file, line: line)
                waiting.resume()
            }
        }
    }

    func finish(_ result: Result<String, Error>) {
        pending?.resume(with: result)
        pending = nil
    }

    private struct RequestTimeout: Error {}
}

private actor RecordingFollower: AccountFollowing {
    private(set) var followed: [String] = []
    private(set) var unfollowed: [String] = []

    func follow(did: String) async throws -> String {
        followed.append(did)
        return "at://did:plc:viewer/app.bsky.graph.follow/unexpected"
    }

    func unfollow(recordURI: String) async throws {
        unfollowed.append(recordURI)
    }
}

extension ProfileHeaderViewModelTests {
    private func followProfile(_ state: ViewerFollow? = .notFollowing, bio: String? = nil) -> AuthorProfile {
        AuthorProfile(did: "did:plc:person", handle: "person.example", displayName: nil,
                      avatarURL: nil, bio: bio, viewerFollow: state)
    }

    func testFollowThenUnfollowUsesReturnedRecordAndIgnoresSecondPress() async {
        let follower = HeldFollower()
        let vm = ProfileHeaderViewModel(loader: StubLoader(.success(followProfile())), actor: "person.example", follower: follower)
        await vm.load()
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        XCTAssertEqual(vm.isFollowing, true)
        XCTAssertTrue(vm.isSendingFollow)
        await vm.setFollowing(true)
        await vm.setFollowing(false)
        let follows = await follower.followed
        XCTAssertEqual(follows, ["did:plc:person"])
        await follower.finish(.success("at://did:plc:viewer/app.bsky.graph.follow/new"))
        await follow.value
        let unfollow = Task { await vm.setFollowing(false) }
        await follower.waitForRequest()
        let removals = await follower.unfollowed
        XCTAssertEqual(removals, ["at://did:plc:viewer/app.bsky.graph.follow/new"])
        await follower.finish(.success(""))
        await unfollow.value
        XCTAssertEqual(vm.isFollowing, false)
        XCTAssertFalse(vm.isSendingFollow)
    }

    func testFailedFollowRollsBackAndFailedUnfollowRetriesSameRecord() async {
        let follower = HeldFollower()
        let vm = ProfileHeaderViewModel(loader: StubLoader(.success(followProfile())), actor: "person.example", follower: follower)
        await vm.load()
        let failedFollow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        await follower.finish(.failure(LoadError()))
        await failedFollow.value
        XCTAssertEqual(vm.isFollowing, false)
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        await follower.finish(.success("returned-record"))
        await follow.value
        let failedUnfollow = Task { await vm.setFollowing(false) }
        await follower.waitForRequest()
        await follower.finish(.failure(LoadError()))
        await failedUnfollow.value
        XCTAssertEqual(vm.isFollowing, true)
        let retry = Task { await vm.setFollowing(false) }
        await follower.waitForRequest()
        let removals = await follower.unfollowed
        XCTAssertEqual(removals, ["returned-record", "returned-record"])
        await follower.finish(.success(""))
        await retry.value
        XCTAssertEqual(vm.isFollowing, false)
    }

    func testNoButtonOrWritesBeforeLoadForOwnHandleUnknownStateOrFailedLoad() async {
        let follower = RecordingFollower()
        let cases: [(Result<AuthorProfile, Error>, String?)] = [
            (.success(followProfile()), "did:plc:person"),
            (.success(followProfile(nil)), nil),
            (.failure(LoadError()), nil)
        ]
        for (result, viewer) in cases {
            let vm = ProfileHeaderViewModel(loader: StubLoader(result), actor: "person.example",
                                            follower: follower, viewerDID: viewer)
            XCTAssertNil(vm.isFollowing)
            await vm.setFollowing(true)
            await vm.setFollowing(false)
            await vm.load()
            XCTAssertNil(vm.isFollowing)
            await vm.setFollowing(true)
            await vm.setFollowing(false)
        }
        let noFollower = ProfileHeaderViewModel(loader: StubLoader(.success(followProfile())), actor: "person.example")
        await noFollower.load()
        XCTAssertNil(noFollower.isFollowing)
        await noFollower.setFollowing(false)
        await noFollower.setFollowing(true)
        let requests = await follower.followed
        XCTAssertTrue(requests.isEmpty)
        let removals = await follower.unfollowed
        XCTAssertTrue(removals.isEmpty)
    }

    private func loadedHeader(_ loader: HeldProfileLoader, _ follower: HeldFollower) async -> ProfileHeaderViewModel {
        let vm = ProfileHeaderViewModel(loader: loader, actor: "person.example", follower: follower)
        let load = Task { await vm.load() }
        await loader.waitForRequest()
        await loader.finish(followProfile())
        await load.value
        return vm
    }

    func testLoadStartedBeforeChangeUpdatesBioWithoutUndoingFollow() async {
        let loader = HeldProfileLoader()
        let follower = HeldFollower()
        let vm = await loadedHeader(loader, follower)
        let load = Task { await vm.load() }
        await loader.waitForRequest()
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        await follower.finish(.success("returned-record"))
        await follow.value
        await loader.finish(followProfile(bio: "Updated bio"))
        await load.value
        XCTAssertEqual(vm.isFollowing, true)
        XCTAssertEqual(vm.profile?.bio, "Updated bio")
    }

    func testLoadStartedDuringChangeUpdatesBioWithoutUndoingFollow() async {
        let loader = HeldProfileLoader()
        let follower = HeldFollower()
        let vm = await loadedHeader(loader, follower)
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        let load = Task { await vm.load() }
        await loader.waitForRequest()
        await follower.finish(.success("returned-record"))
        await follow.value
        await loader.finish(followProfile(bio: "Updated during write"))
        await load.value
        XCTAssertEqual(vm.isFollowing, true)
        XCTAssertEqual(vm.profile?.bio, "Updated during write")
    }

    func testLaterLoadUsesServerFollowStateAndRecord() async {
        let loader = HeldProfileLoader()
        let follower = HeldFollower()
        let vm = await loadedHeader(loader, follower)
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        await follower.finish(.success("returned-record"))
        await follow.value
        let noLongerFollowing = Task { await vm.load() }
        await loader.waitForRequest()
        await loader.finish(followProfile())
        await noLongerFollowing.value
        XCTAssertEqual(vm.isFollowing, false)
        let load = Task { await vm.load() }
        await loader.waitForRequest()
        await loader.finish(followProfile(.following(recordURI: "server-record")))
        await load.value
        XCTAssertEqual(vm.isFollowing, true)
        let remove = Task { await vm.setFollowing(false) }
        await follower.waitForRequest()
        let removals = await follower.unfollowed
        XCTAssertEqual(removals, ["server-record"])
        await follower.finish(.success(""))
        await remove.value
        XCTAssertEqual(vm.isFollowing, false)
    }

    func testFailedReloadKeepsFollowState() async {
        let loader = HeldProfileLoader()
        let follower = HeldFollower()
        let vm = await loadedHeader(loader, follower)
        let follow = Task { await vm.setFollowing(true) }
        await follower.waitForRequest()
        await follower.finish(.success("returned-record"))
        await follow.value
        let reload = Task { await vm.load() }
        await loader.waitForRequest()
        await loader.fail()
        await reload.value
        XCTAssertEqual(vm.isFollowing, true)
        XCTAssertTrue(vm.failed)
    }
}
