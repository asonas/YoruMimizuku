/// Whether the viewer follows a profile; unfollowing deletes the record at its URI.
public enum ViewerFollow: Equatable, Sendable {
    case notFollowing
    case following(recordURI: String)
}

/// Writes follow relationships for the viewing account.
public protocol AccountFollowing: Sendable {
    /// Follows the DID and returns the new record's AT-URI.
    func follow(did: String) async throws -> String
    /// Deletes the follow record at the given AT-URI.
    func unfollow(recordURI: String) async throws
}
