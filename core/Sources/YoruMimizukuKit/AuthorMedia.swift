import Foundation

/// A profile's メディア tab: one tile per post.
public enum AuthorMedia {
    /// The author's own posts with an image or a video, each once, in feed
    /// order. A post whose author DID is unknown or someone else's (a repost)
    /// is left out.
    public static func posts(_ posts: [PostDisplay], authorDID: String) -> [PostDisplay] {
        var seen = Set<String>()
        return posts.filter { post in
            post.authorDID == authorDID && post.hasMedia && seen.insert(post.id).inserted
        }
    }
}
