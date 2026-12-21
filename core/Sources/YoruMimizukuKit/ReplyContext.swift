import Foundation

/// What a reply row says above its author: whom the reply answers, read only
/// from the reply and its direct parent. Nothing is guessed from the thread's
/// root or from the row above.
public enum ReplyContext: Equatable, Sendable {
    /// The reply's author also wrote the parent.
    case ownPost
    /// Another author's parent, with a handle that can be shown.
    case to(handle: String)
    /// A reply whose parent cannot be read or named.
    case unknown

    public var text: String {
        switch self {
        case .ownPost: "自分の投稿への返信"
        case let .to(handle): "@\(handle) への返信"
        case .unknown: "返信"
        }
    }
}

extension PostDisplay {
    /// nil for a post that is not a reply.
    public var replyContext: ReplyContext? {
        guard isReply else { return nil }
        guard let parent = replyParent?.post else { return .unknown }
        // Missing DIDs never match each other.
        if let mine = authorDID, !mine.isEmpty, mine == parent.authorDID {
            return .ownPost
        }
        let handle = parent.authorHandle
        guard !handle.isEmpty, handle != "handle.invalid" else { return .unknown }
        return .to(handle: handle)
    }
}
