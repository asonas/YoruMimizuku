import Foundation

/// `app.bsky.actor.defs#profileViewDetailed`, as `app.bsky.actor.getProfile`
/// returns it, keeping the fields the app shows. Every count is optional in the
/// lexicon, so a missing one stays nil rather than reading as zero.
public struct ProfileViewDetailed: Decodable, Equatable, Sendable {
    public let did: String
    public let handle: String
    public let displayName: String?
    public let avatar: String?
    public let description: String?
    public let followersCount: Int?
    public let followsCount: Int?
    public let postsCount: Int?
    public let viewer: ProfileViewerState?

    public init(
        did: String, handle: String, displayName: String? = nil, avatar: String? = nil,
        description: String? = nil, followersCount: Int? = nil, followsCount: Int? = nil, postsCount: Int? = nil,
        viewer: ProfileViewerState? = nil
    ) {
        self.did = did
        self.handle = handle
        self.displayName = displayName
        self.avatar = avatar
        self.description = description
        self.followersCount = followersCount
        self.followsCount = followsCount
        self.postsCount = postsCount
        self.viewer = viewer
    }
}

/// The authenticated viewer's relationship to a profile.
public struct ProfileViewerState: Decodable, Equatable, Sendable {
    /// The viewer's follow record AT-URI, or nil when not following.
    public let following: String?

    public init(following: String? = nil) {
        self.following = following
    }
}
