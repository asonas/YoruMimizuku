import Foundation
import BlueskyCore
import YoruMimizukuKit

/// Live `AuthorProfileLoading`: resolves a user's profile via the existing
/// `ProfileService` for the author tab header. Maps
/// `ProfileViewDetailed` into `AuthorProfile`, bio and counts included.
struct LiveAuthorProfileLoader: AuthorProfileLoading {
    let accountManager: AccountManager
    let config: OAuthClientConfig
    /// The window's account, which this reads and writes as.
    let accountDID: String

    init(accountManager: AccountManager, config: OAuthClientConfig = .yoruMimizuku, accountDID: String) {
        self.accountManager = accountManager
        self.config = config
        self.accountDID = accountDID
    }

    func loadProfile(actor: String) async throws -> AuthorProfile {
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: accountDID)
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
            postsCount: profile.postsCount
        )
    }
}
