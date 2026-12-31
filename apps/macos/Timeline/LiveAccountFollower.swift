import Foundation
import BlueskyCore
import YoruMimizukuKit

/// Writes follows as the window account and persists refreshed tokens.
struct LiveAccountFollower: AccountFollowing {
    let accountManager: AccountManager
    let config: OAuthClientConfig
    /// The window account to write as.
    let accountDID: String
    let http: any HTTPClient

    init(accountManager: AccountManager, config: OAuthClientConfig = .yoruMimizuku, accountDID: String,
         http: any HTTPClient = URLSessionHTTPClient()) {
        self.accountManager = accountManager
        self.config = config
        self.accountDID = accountDID
        self.http = http
    }

    private enum InteractionError: Error { case malformedRecordURI(String) }

    func follow(did: String) async throws -> String {
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: accountDID, http: http)
        let result = try await service(context).follow(
            pds: context.account.pds, issuer: context.issuer,
            accessToken: context.account.accessToken, refreshToken: context.account.refreshToken,
            repo: context.account.did, subject: did
        )
        try context.persist(result.refreshed)
        return result.response.uri
    }

    func unfollow(recordURI: String) async throws {
        guard let rkey = ATURI.rkey(recordURI) else {
            throw InteractionError.malformedRecordURI(recordURI)
        }
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: accountDID, http: http)
        let refreshed = try await service(context).deleteRecord(
            pds: context.account.pds, issuer: context.issuer,
            accessToken: context.account.accessToken, refreshToken: context.account.refreshToken,
            repo: context.account.did, collection: "app.bsky.graph.follow", rkey: rkey
        )
        try context.persist(refreshed)
    }

    private func service(_ context: LiveServiceContext) -> PostService {
        PostService(sender: context.sender, metadataResolver: context.metadataResolver, config: context.config, refreshGate: context.refreshGate)
    }
}
