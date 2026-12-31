import Foundation
import BlueskyCore
import YoruMimizukuKit

/// Live `AuthorProfileLoading`: resolves a user's profile via the existing
/// `ProfileService` for the author tab header. Maps
/// `ProfileViewDetailed` into `AuthorProfile`, bio and counts included.
struct LiveAuthorProfileLoader: AuthorProfileLoading {
    let accountManager: AccountManager
    let config: OAuthClientConfig
    let http: any HTTPClient
    /// The window's account, which this reads and writes as.
    let accountDID: String

    init(accountManager: AccountManager, config: OAuthClientConfig = .yoruMimizuku, accountDID: String,
         http: any HTTPClient = URLSessionHTTPClient()) {
        self.accountManager = accountManager
        self.config = config
        self.accountDID = accountDID
        self.http = http
    }

    func loadProfile(actor: String) async throws -> AuthorProfile {
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: accountDID, http: http)
        let service = ProfileService(
            sender: context.sender, metadataResolver: context.metadataResolver,
            config: context.config, refreshGate: context.refreshGate
        )

        let result = try await service.getProfile(
            pds: context.account.pds,
            issuer: context.issuer,
            accessToken: context.account.accessToken,
            refreshToken: context.account.refreshToken,
            actor: actor
        )

        try context.persist(result.refreshed)

        let profile = result.response
        return AuthorProfile(
            did: profile.did,
            handle: profile.handle,
            displayName: profile.displayName,
            avatarURL: profile.avatar.flatMap(URL.init(string:)),
            bio: profile.description,
            followersCount: profile.followersCount,
            followsCount: profile.followsCount,
            postsCount: profile.postsCount,
            viewerFollow: profile.viewer.map { viewer in
                viewer.following.map { .following(recordURI: $0) } ?? .notFollowing
            }
        )
    }
}
