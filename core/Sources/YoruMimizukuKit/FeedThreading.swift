import Foundation
import BlueskyCore

/// One feed row after thread grouping, with the visual-connector flags the row
/// needs to draw the Bluesky-web-style thread line between grouped posts.
public struct ThreadedFeedItem: Equatable, Sendable, Identifiable {
    public let post: PostDisplay
    /// A grouped predecessor (its parent in the same group) sits directly above.
    public let connectsToPrevious: Bool
    /// A grouped successor (a reply in the same group) sits directly below.
    public let connectsToNext: Bool

    public var id: String { post.id }

    public init(post: PostDisplay, connectsToPrevious: Bool = false, connectsToNext: Bool = false) {
        self.post = post
        self.connectsToPrevious = connectsToPrevious
        self.connectsToNext = connectsToNext
    }
}

/// Rearranges a newest-first feed page the way Bluesky's web client shows
/// threads: posts that belong to the same reply chain (typically an author's
/// self-thread, "1/3 … 3/3") are emitted as one block, oldest first, at the
/// feed position of the block's newest member. Posts whose parents are not on
/// the page are left where they are.
public enum FeedThreading {
    /// How a feed lays out its rows: grouped into self-threads, or as fetched.
    public enum Order: Sendable {
        case threaded
        /// The order the feed returned, each post once and unconnected
        /// (フォロー中).
        case fetched
    }

    public static func items(_ posts: [PostDisplay], order: Order) -> [ThreadedFeedItem] {
        switch order {
        case .threaded:
            return arrange(posts)
        case .fetched:
            var seen = Set<String>()
            return posts.filter { seen.insert($0.id).inserted }.map { ThreadedFeedItem(post: $0) }
        }
    }

    public static func arrange(_ posts: [PostDisplay]) -> [ThreadedFeedItem] {
        let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Resolve each post to the topmost ancestor on this page that is still part
        // of the same author's self-thread: climb replyParent links only while the
        // parent shares the current post's author. The climb stops where the author
        // changes, so multi-author / branching replies do not collapse into one
        // chronological block. A visited set guards against (malformed) parent cycles.
        // The author's DID, else the repo in the post URI (normally a DID); handles
        // are not unique (unresolved ones are all "handle.invalid"), so the handle
        // is the last resort, for ids that are not AT-URIs.
        func author(of post: PostDisplay) -> String {
            post.authorDID ?? ATURI.repo(post.id) ?? post.authorHandle
        }

        func groupKey(for post: PostDisplay) -> String {
            var current = post
            var visited: Set<String> = [post.id]
            while let parentID = current.replyParent?.post.id,
                  let parent = byID[parentID],
                  !visited.contains(parentID),
                  author(of: parent) == author(of: current) {
                visited.insert(parentID)
                current = parent
            }
            return current.id
        }

        var members: [String: [PostDisplay]] = [:]
        var emittedPostIDs = Set<String>()
        for post in posts where emittedPostIDs.insert(post.id).inserted {
            members[groupKey(for: post), default: []].append(post)
        }

        var items: [ThreadedFeedItem] = []
        var emittedGroups = Set<String>()
        for post in posts {
            let key = groupKey(for: post)
            guard emittedGroups.insert(key).inserted, let group = members[key] else { continue }
            let ordered = group.sorted {
                ($0.createdAt, $0.id) < ($1.createdAt, $1.id)
            }
            for (index, member) in ordered.enumerated() {
                items.append(ThreadedFeedItem(
                    post: member,
                    connectsToPrevious: index > 0,
                    connectsToNext: index < ordered.count - 1
                ))
            }
        }
        return items
    }
}

private func < (lhs: (Date, String), rhs: (Date, String)) -> Bool {
    lhs.0 != rhs.0 ? lhs.0 < rhs.0 : lhs.1 < rhs.1
}
