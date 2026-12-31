import Foundation

/// A user's profile as the author tab header renders it. Everything but the DID
/// and handle is optional: the actor may not have set it, the counts may be
/// missing from the response, and the snapshot taken from a tapped avatar has
/// neither bio nor counts.
public struct AuthorProfile: Equatable, Sendable {
    public let did: String
    public let handle: String
    public let displayName: String?
    public let avatarURL: URL?
    public let bio: String?
    public let followersCount: Int?
    public let followsCount: Int?
    public let postsCount: Int?
    /// The viewer's relationship to this profile; nil means unknown.
    public let viewerFollow: ViewerFollow?

    public init(
        did: String, handle: String, displayName: String?, avatarURL: URL?, bio: String?,
        followersCount: Int? = nil, followsCount: Int? = nil, postsCount: Int? = nil,
        viewerFollow: ViewerFollow? = nil
    ) {
        self.did = did
        self.handle = handle
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.bio = bio
        self.followersCount = followersCount
        self.followsCount = followsCount
        self.postsCount = postsCount
        self.viewerFollow = viewerFollow
    }

    /// The handle to copy, without the @; nil when it did not resolve.
    public var copyableHandle: String? {
        handle == "handle.invalid" ? nil : handle
    }

    /// A count as the header shows it: grouped (`1,284`), or `—` when unknown,
    /// so an unknown count never reads as zero.
    public static func countText(_ count: Int?) -> String {
        guard let count else { return "—" }
        return count.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}

/// Resolves an actor's profile for the author tab header. The app provides the live
/// implementation (authenticated XRPC + mapping); tests inject a stub.
public protocol AuthorProfileLoading: Sendable {
    func loadProfile(actor: String) async throws -> AuthorProfile
}

/// Drives the author tab's profile header. Holds the loaded profile (or an initial
/// snapshot captured from the tapped avatar so the header renders before the fetch
/// completes). A failed load keeps the current header and flips `failed`.
@MainActor
public final class ProfileHeaderViewModel: ObservableObject {
    @Published public private(set) var profile: AuthorProfile?
    @Published public private(set) var failed = false

    /// Nil offers no button: no follower, no loaded profile, unknown relationship,
    /// or the loaded profile belongs to the viewer.
    @Published public private(set) var isFollowing: Bool?
    /// A follow or unfollow request is in flight.
    @Published public private(set) var isSendingFollow = false

    private let loader: AuthorProfileLoading
    private let actor: String
    private let follower: (any AccountFollowing)?
    private let viewerDID: String?
    private var followState: ViewerFollow?
    private var followGeneration = 0

    public init(loader: AuthorProfileLoading, actor: String, initial: AuthorProfile? = nil,
                follower: (any AccountFollowing)? = nil, viewerDID: String? = nil) {
        self.loader = loader
        self.actor = actor
        self.profile = initial
        self.follower = follower
        self.viewerDID = viewerDID
    }

    /// Fetch the full profile. On success replaces `profile`; on failure keeps the
    /// initial snapshot (if any) and sets `failed`.
    public func load() async {
        // Loads overlapping a write may carry a stale viewer relationship.
        let generation = followGeneration
        let startedWhileSending = isSendingFollow
        do {
            let loaded = try await loader.loadProfile(actor: actor)
            profile = loaded
            if !startedWhileSending, generation == followGeneration {
                followState = loaded.viewerFollow
                if follower == nil || loaded.did == viewerDID {
                    isFollowing = nil
                } else {
                    switch followState {
                    case .following: isFollowing = true
                    case .notFollowing: isFollowing = false
                    case nil: isFollowing = nil
                    }
                }
            }
            failed = false
        } catch {
            failed = true
        }
    }

    /// Updates optimistically, ignores duplicate presses, and rolls back on failure.
    public func setFollowing(_ on: Bool) async {
        guard let previous = isFollowing, previous != on, !isSendingFollow,
              let follower, let profile else { return }
        let previousState = followState
        followGeneration += 1
        isSendingFollow = true
        isFollowing = on
        defer { isSendingFollow = false }
        do {
            if on {
                let uri = try await follower.follow(did: profile.did)
                followState = .following(recordURI: uri)
            } else if case .following(let uri) = previousState {
                try await follower.unfollow(recordURI: uri)
                followState = .notFollowing
            }
        } catch {
            followState = previousState
            isFollowing = previous
        }
    }
}
