import Foundation

/// One unsent post as the store keeps it.
public struct SavedDraft: Equatable, Sendable {
    public let id: UUID
    public let account: String
    public var savedAt: Date
    public var text: String
    public var images: [ComposeImage]
    public var video: ComposeVideo?
    public var replyParent: PostDisplay?
    public var quotedPost: PostDisplay?

    public init(id: UUID = UUID(), account: String, savedAt: Date, text: String = "",
                images: [ComposeImage] = [], video: ComposeVideo? = nil,
                replyParent: PostDisplay? = nil, quotedPost: PostDisplay? = nil) {
        self.id = id
        self.account = account
        self.savedAt = savedAt
        self.text = text
        self.images = images
        self.video = video
        self.replyParent = replyParent
        self.quotedPost = quotedPost
    }
}

/// A draft read back for editing.
public struct OpenedDraft: Equatable, Sendable {
    public let draft: SavedDraft
    public let videoURL: URL?
    public let missingAttachments: Int

    public init(draft: SavedDraft, videoURL: URL? = nil, missingAttachments: Int = 0) {
        self.draft = draft
        self.videoURL = videoURL
        self.missingAttachments = missingAttachments
    }
}

public struct DraftSummary: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case post, reply(handle: String), quote(handle: String) }
    public let id: UUID
    public let savedAt: Date
    public let kind: Kind
    public let text: String
    public let imageCount: Int
    public let hasVideo: Bool
    public let thumbnailURL: URL?

    public init(id: UUID, savedAt: Date, kind: Kind, text: String, imageCount: Int,
                hasVideo: Bool, thumbnailURL: URL?) {
        self.id = id
        self.savedAt = savedAt
        self.kind = kind
        self.text = text
        self.imageCount = imageCount
        self.hasVideo = hasVideo
        self.thumbnailURL = thumbnailURL
    }

    public var kindLabel: String {
        switch kind {
        case .post: "新規投稿"
        case .reply(let handle): "@\(handle) への返信"
        case .quote(let handle): "@\(handle) の投稿を引用"
        }
    }

    public var preview: String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\R+"#, with: " ", options: .regularExpression)
        return text.isEmpty ? nil : text
    }

    public func detail(now: Date, calendar: Calendar = .current) -> String {
        let elapsed = now.timeIntervalSince(savedAt)
        let time: String
        if elapsed < 60 {
            time = "たった今"
        } else if elapsed < 3600 {
            time = "\(Int(elapsed / 60))分前"
        } else if calendar.isDate(savedAt, inSameDayAs: now) {
            time = "\(Int(elapsed / 3600))時間前"
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                  calendar.isDate(savedAt, inSameDayAs: yesterday) {
            time = "昨日 \(calendar.component(.hour, from: savedAt)):\(String(format: "%02d", calendar.component(.minute, from: savedAt)))"
        } else {
            let date = calendar.dateComponents([.year, .month, .day], from: savedAt)
            let year = date.year == calendar.component(.year, from: now) ? "" : "\(date.year!)年"
            time = "\(year)\(date.month!)月\(date.day!)日"
        }
        if hasVideo { return time + " ・ 動画" }
        if imageCount > 0 { return time + " ・ 画像 \(imageCount)枚" }
        return time
    }
}

public struct DraftListing: Equatable, Sendable {
    public var drafts: [DraftSummary]
    public var unreadable: [URL]

    public init(drafts: [DraftSummary] = [], unreadable: [URL] = []) {
        self.drafts = drafts
        self.unreadable = unreadable
    }
}

/// Persists unsent posts within an account; failed operations preserve the committed version.
public protocol DraftStoring: Sendable {
    func list(account: String) async throws -> DraftListing
    func read(_ id: UUID, account: String) async throws -> OpenedDraft
    func save(_ draft: SavedDraft) async throws
    func delete(_ id: UUID, account: String) async throws
}
