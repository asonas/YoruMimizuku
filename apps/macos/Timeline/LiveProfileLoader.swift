import Foundation
import BlueskyCore

/// Fetches the signed-in account's profile via `ProfileService` so the sidebar can
/// show the real avatar and display name instead of a placeholder and the bare
/// handle. Both are cosmetic, so the caller treats failures as "not loaded yet"
/// rather than surfacing an error.
struct LiveProfileLoader {
    let accountManager: AccountManager
    let config: OAuthClientConfig

    init(accountManager: AccountManager, config: OAuthClientConfig = .yoruMimizuku) {
        self.accountManager = accountManager
        self.config = config
    }

    /// The avatar and display name of the account `did` (a window's account);
    /// each is nil when the profile has none (or the avatar URL cannot be
    /// parsed). Throws when the account is no longer stored.
    func loadFace(of did: String) async throws -> (avatarURL: URL?, displayName: String?) {
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: did)
        let service = ProfileService(
            sender: context.sender, metadataResolver: context.metadataResolver, config: context.config, refreshGate: context.refreshGate
        )

        let result = try await service.getProfile(
            pds: context.account.pds,
            issuer: context.issuer,
            accessToken: context.account.accessToken,
            refreshToken: context.account.refreshToken,
            actor: context.account.did
        )

        try context.persist(result.refreshed)

        let name = result.response.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (result.response.avatar.flatMap(URL.init(string:)), name?.isEmpty == false ? name : nil)
    }
}
