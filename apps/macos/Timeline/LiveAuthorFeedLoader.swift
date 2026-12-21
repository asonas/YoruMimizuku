import Foundation
import os
import BlueskyCore
import YoruMimizukuKit
import PlatformApple

/// Live `TimelineLoading` for one user's feed: wires the real `AuthorFeedService`
/// through a `LiveServiceContext`, fetches a page of `actor`'s posts (passing the
/// cursor for infinite scroll), persists any refreshed tokens, and maps the feed
/// into `PostDisplay` rows. `actor` is the user's DID.
struct LiveAuthorFeedLoader: TimelineLoading {
    let accountManager: AccountManager
    let config: OAuthClientConfig
    let actor: String
    /// The window's account, which this reads and writes as.
    let accountDID: String
    /// `getAuthorFeed`'s filter: the 投稿 tab's default, or
    /// `posts_with_media` for メディア.
    var filter: String = "posts_and_author_threads"

    init(
        accountManager: AccountManager, config: OAuthClientConfig = .yoruMimizuku, actor: String, accountDID: String,
        filter: String = "posts_and_author_threads"
    ) {
        self.accountManager = accountManager
        self.config = config
        self.actor = actor
        self.accountDID = accountDID
        self.filter = filter
    }

    func loadPage(cursor: String?) async throws -> TimelinePage {
        let context = try LiveServiceContext(accountManager: accountManager, config: config, accountDID: accountDID)
        let service = AuthorFeedService(
            sender: context.sender, metadataResolver: context.metadataResolver,
            config: context.config, refreshGate: context.refreshGate
        )

        let result = try await service.getAuthorFeed(
            pds: context.account.pds,
            issuer: context.issuer,
            accessToken: context.account.accessToken,
            refreshToken: context.account.refreshToken,
            actor: actor,
            cursor: cursor,
            filter: filter
        )

        try context.persist(result.refreshed)

        let posts = result.response.feed.map(PostDisplay.init)
        return TimelinePage(posts: posts, cursor: result.response.cursor)
    }
}
