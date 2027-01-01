import Foundation

/// Injectable atomic writes, directory creation, and removal for failure recovery tests.
public struct DraftFiles: Sendable {
    public var createDirectory: @Sendable (URL) throws -> Void
    public var write: @Sendable (Data, URL) throws -> Void
    public var remove: @Sendable (URL) throws -> Void

    public init(createDirectory: @escaping @Sendable (URL) throws -> Void,
                write: @escaping @Sendable (Data, URL) throws -> Void,
                remove: @escaping @Sendable (URL) throws -> Void) {
        self.createDirectory = createDirectory
        self.write = write
        self.remove = remove
    }

    public static let live = DraftFiles(
        createDirectory: { try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true,
                                                                  attributes: [.posixPermissions: 0o700]) },
        write: { try $0.write(to: $1, options: .atomic) },
        remove: { try FileManager.default.removeItem(at: $0) }
    )
}

/// Stores account/UUID/draft.json beside its attachments. Atomic JSON replacement commits
/// a save; removing that JSON commits deletion. Attachment cleanup is best effort.
public actor DraftFileStore: DraftStoring {
    private let root: URL
    private let files: DraftFiles
    private let now: @Sendable () -> Date
    private let manager = FileManager.default

    public init(root: URL, files: DraftFiles = .live, now: @escaping @Sendable () -> Date = Date.init) {
        self.root = root
        self.files = files
        self.now = now
    }

    private func isMissing(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileReadNoSuchFile.rawValue
    }

    private func exists(_ url: URL) throws -> Bool {
        do { _ = try manager.attributesOfItem(atPath: url.path); return true }
        catch { if isMissing(error) { return false }; throw error }
    }

    private func accountURL(_ account: String) -> URL {
        let name = account.utf8.map { byte -> String in
            if (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 46 {
                return String(UnicodeScalar(byte))
            }
            return String(format: "%%%02x", byte)
        }.joined()
        // A DID has a colon; protect non-DID input too, without permitting path traversal.
        return root.appendingPathComponent(name.isEmpty || name == "." || name == ".." ? "%" + name : name, isDirectory: true)
    }

    private func directory(_ id: UUID, _ account: String) -> URL {
        accountURL(account).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func document(_ id: UUID, _ account: String) throws -> DraftDocument {
        let url = directory(id, account).appendingPathComponent("draft.json")
        let document = try JSONDecoder().decode(DraftDocument.self, from: Data(contentsOf: url))
        guard document.version == 1, document.id == id, document.account == account else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return document
    }

    private func attachmentPath(_ attachment: DraftAttachment, in directory: URL) -> URL? {
        guard let file = attachment.file, let id = attachment.id,
              !file.contains("/"),
              UUID(uuidString: (file as NSString).deletingPathExtension) == id,
              (file as NSString).pathExtension == Self.extensionFor(attachment.mimeType ?? "") else { return nil }
        return directory.appendingPathComponent(file)
    }

    private func attachmentURL(_ attachment: DraftAttachment, in directory: URL) -> URL? {
        guard let url = attachmentPath(attachment, in: directory) else { return nil }
        guard let attributes = try? manager.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let bytes = attributes[.size] as? NSNumber, bytes.intValue == attachment.bytes else { return nil }
        return url
    }

    private func readAttachment(_ attachment: DraftAttachment, in directory: URL) throws -> (url: URL, data: Data)? {
        guard let url = attachmentPath(attachment, in: directory) else { return nil }
        do {
            let attributes = try manager.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let size = attributes[.size] as? NSNumber, size.intValue == attachment.bytes else { return nil }
            let data = try Data(contentsOf: url)
            guard data.count == attachment.bytes else { return nil }
            return (url, data)
        } catch {
            if isMissing(error) { return nil }
            throw error
        }
    }

    public func read(_ id: UUID, account: String) throws -> OpenedDraft {
        let doc = try document(id, account)
        let directory = directory(id, account)
        var missing = 0
        let images: [ComposeImage] = try (doc.images ?? []).compactMap { attachment in
            guard let loaded = try readAttachment(attachment, in: directory), let id = attachment.id else { missing += 1; return nil }
            return ComposeImage(id: id, data: loaded.data, mimeType: attachment.mimeType ?? "", alt: attachment.alt ?? "")
        }
        var video: ComposeVideo?
        var videoURL: URL?
        if let attachment = doc.video {
            if let loaded = try readAttachment(attachment, in: directory), let id = attachment.id {
                video = ComposeVideo(id: id, data: loaded.data, mimeType: attachment.mimeType ?? "", alt: attachment.alt ?? "",
                                     filename: attachment.filename ?? "video.mp4", width: attachment.width, height: attachment.height)
                videoURL = loaded.url
            } else { missing += 1 }
        }
        return OpenedDraft(draft: SavedDraft(id: id, account: account,
                           savedAt: Date(timeIntervalSince1970: doc.savedAt ?? 0), text: doc.text ?? "",
                           images: images, video: video, replyParent: doc.replyParent?.post,
                           quotedPost: doc.quotedPost?.post), videoURL: videoURL, missingAttachments: missing)
    }

    public func list(account: String) throws -> DraftListing {
        let accountDirectory = accountURL(account)
        let directories: [URL]
        do {
            directories = try manager.contentsOfDirectory(at: accountDirectory, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey])
        } catch {
            if isMissing(error) { return DraftListing() }
            throw error
        }
        var result = DraftListing()
        for directory in directories {
            guard let id = UUID(uuidString: directory.lastPathComponent),
                  (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            do {
                let doc = try document(id, account)
                let kind: DraftSummary.Kind
                if let reply = doc.replyParent { kind = .reply(handle: reply.author?.handle ?? "") }
                else if let quote = doc.quotedPost { kind = .quote(handle: quote.author?.handle ?? "") }
                else { kind = .post }
                let thumbnail = (doc.images ?? []).lazy.compactMap { self.attachmentURL($0, in: directory) }.first
                result.drafts.append(DraftSummary(id: id, savedAt: Date(timeIntervalSince1970: doc.savedAt ?? 0),
                                     kind: kind, text: doc.text ?? "", imageCount: doc.images?.count ?? 0,
                                     hasVideo: doc.video != nil, thumbnailURL: thumbnail))
            } catch {
                if isMissing(error) {
                    if let modified = try? directory.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                       now().timeIntervalSince(modified) >= 3600 { try? files.remove(directory) }
                } else { result.unreadable.append(directory) }
            }
        }
        result.drafts.sort { $0.savedAt == $1.savedAt ? $0.id.uuidString < $1.id.uuidString : $0.savedAt > $1.savedAt }
        result.unreadable.sort { $0.path < $1.path }
        return result
    }

    public func save(_ draft: SavedDraft) throws {
        let directory = directory(draft.id, draft.account)
        let existed = try exists(directory)
        do { _ = try document(draft.id, draft.account) }
        catch { if !isMissing(error) { throw error } }
        let doc = DraftDocument(draft)
        var written: [URL] = []
        do {
            try files.createDirectory(root)
            try files.createDirectory(accountURL(draft.account))
            try files.createDirectory(directory)
            let attachments = zip(doc.images ?? [], draft.images.map(\.data)).map { ($0, $1) }
                + (doc.video.flatMap { attachment in draft.video.map { [(attachment, $0.data)] } } ?? [])
            for (attachment, data) in attachments {
                let url = directory.appendingPathComponent(attachment.file!)
                if attachmentURL(attachment, in: directory) != nil { continue }
                // Repaired files already belong to the prior version and must survive rollback.
                if try !exists(url) { written.append(url) }
                try files.write(data, url)
            }
            try files.write(JSONEncoder().encode(doc), directory.appendingPathComponent("draft.json"))
        } catch {
            for url in written { try? files.remove(url) }
            if !existed { try? files.remove(directory) }
            throw error
        }
        let used = Set((doc.images ?? []).compactMap(\.file) + [doc.video?.file, "draft.json"].compactMap { $0 })
        if let entries = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for entry in entries where !used.contains(entry.lastPathComponent) { try? files.remove(entry) }
        }
    }

    public func delete(_ id: UUID, account: String) throws {
        let directory = directory(id, account)
        let json = directory.appendingPathComponent("draft.json")
        do { _ = try document(id, account) }
        catch { if isMissing(error) { return }; throw error }
        try files.remove(json)
        try? files.remove(directory)
    }

    fileprivate static func extensionFor(_ mime: String) -> String {
        switch mime {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/gif": "gif"
        case "image/webp": "webp"
        case "image/heic": "heic"
        case "video/mp4": "mp4"
        case "video/quicktime": "mov"
        default: "bin"
        }
    }
}

private struct DraftDocument: Codable {
    var version: Int
    var id: UUID
    var account: String
    var savedAt: Double?
    var text: String?
    var images: [DraftAttachment]?
    var video: DraftAttachment?
    var replyParent: DraftPost?
    var quotedPost: DraftPost?

    init(_ draft: SavedDraft) {
        version = 1
        id = draft.id
        account = draft.account
        savedAt = draft.savedAt.timeIntervalSince1970
        text = draft.text
        images = draft.images.map { DraftAttachment(id: $0.id, data: $0.data, mimeType: $0.mimeType, alt: $0.alt) }
        video = draft.video.map { DraftAttachment(id: $0.id, data: $0.data, mimeType: $0.mimeType, alt: $0.alt,
                                                 filename: $0.filename, width: $0.width, height: $0.height) }
        replyParent = draft.replyParent.map(DraftPost.init)
        quotedPost = draft.quotedPost.map(DraftPost.init)
    }
}

private struct DraftAttachment: Codable {
    var id: UUID?
    var file: String?
    var bytes: Int?
    var mimeType: String?
    var alt: String?
    var filename: String?
    var width: Int?
    var height: Int?

    init(id: UUID, data: Data, mimeType: String, alt: String, filename: String? = nil, width: Int? = nil, height: Int? = nil) {
        self.id = id
        file = id.uuidString + "." + DraftFileStore.extensionFor(mimeType)
        bytes = data.count
        self.mimeType = mimeType
        self.alt = alt
        self.filename = filename
        self.width = width
        self.height = height
    }
}

private struct DraftAuthor: Codable {
    var did: String?
    var handle: String?
    var displayName: String?
    var avatar: URL?
    var verified: Bool?
}

private struct DraftSegment: Codable {
    var kind: String?
    var text: String?
    var url: URL?

    init(_ segment: RichTextSegment) {
        kind = switch segment.kind {
        case .text: "text"
        case .link: "link"
        case .tag: "tag"
        case .mention: "mention"
        }
        text = segment.text
        url = segment.url
    }

    func segment(_ index: Int) -> RichTextSegment {
        let kind: RichTextSegment.Kind = switch kind {
        case "link": .link
        case "tag": .tag
        case "mention": .mention
        default: .text
        }
        return RichTextSegment(id: index, kind: kind, text: text ?? "", url: kind == .text ? nil : url)
    }
}

private struct DraftPostImage: Codable {
    var thumb: URL?
    var fullsize: URL?
    var alt: String?
    var aspectRatio: Double?

    init(_ image: PostImage) {
        thumb = image.thumbURL
        fullsize = image.fullsizeURL
        alt = image.alt
        aspectRatio = image.aspectRatio
    }

    var image: PostImage { PostImage(thumbURL: thumb, fullsizeURL: fullsize, alt: alt ?? "", aspectRatio: aspectRatio) }
}

private struct DraftPostVideo: Codable {
    var thumb: URL?
    var playlist: URL?
    var alt: String?
    var aspectRatio: Double?

    init(_ video: PostVideo) {
        thumb = video.thumbURL
        playlist = video.playlistURL
        alt = video.alt
        aspectRatio = video.aspectRatio
    }

    var video: PostVideo { PostVideo(thumbURL: thumb, playlistURL: playlist, alt: alt, aspectRatio: aspectRatio) }
}

private struct DraftLinkCard: Codable {
    var url: URL?
    var title: String?
    var description: String?
    var thumb: URL?

    init(_ card: LinkCard) {
        url = card.url
        title = card.title
        description = card.description
        thumb = card.thumbURL
    }

    var card: LinkCard? { url.map { LinkCard(url: $0, title: title ?? "", description: description ?? "", thumbURL: thumb) } }
}

private struct DraftPost: Codable {
    var uri: String?
    var cid: String?
    var createdAt: Double?
    var text: String?
    var segments: [DraftSegment]?
    var author: DraftAuthor?
    var mediaWarning: String?
    var images: [DraftPostImage]?
    var video: DraftPostVideo?
    var linkCard: DraftLinkCard?
    var quote: DraftQuote?

    init(_ post: PostDisplay) {
        uri = post.id
        cid = post.cid
        createdAt = post.createdAt.timeIntervalSince1970
        text = post.body
        segments = post.bodySegments.map(DraftSegment.init)
        author = DraftAuthor(did: post.authorDID, handle: post.authorHandle, displayName: post.authorDisplayName,
                             avatar: post.avatarURL, verified: post.authorIsVerified)
        mediaWarning = post.mediaWarning.map(warningValue)
        images = post.images.map(DraftPostImage.init)
        video = post.video.map(DraftPostVideo.init)
        linkCard = post.linkCard.map(DraftLinkCard.init)
        quote = post.quote.map(DraftQuote.init)
    }

    var post: PostDisplay {
        PostDisplay(id: uri ?? "", cid: cid ?? "", authorDisplayName: author?.displayName ?? "",
                    authorHandle: author?.handle ?? "", authorDID: author?.did, avatarURL: author?.avatar,
                    authorIsVerified: author?.verified ?? false, body: text ?? "",
                    bodySegments: segments?.enumerated().map { $0.element.segment($0.offset) },
                    createdAt: Date(timeIntervalSince1970: createdAt ?? 0), mediaWarning: warning(mediaWarning),
                    images: (images ?? []).map(\.image), linkCard: linkCard?.card, video: video?.video,
                    quote: quote?.post, hasCounts: false)
    }
}

private struct DraftQuote: Codable {
    var uri: String?
    var cid: String?
    var createdAt: Double?
    var text: String?
    var author: DraftAuthor?
    var images: [DraftPostImage]?
    var video: DraftPostVideo?
    var mediaWarning: String?

    init(_ post: QuotedPost) {
        uri = post.id
        cid = post.cid
        createdAt = post.createdAt.timeIntervalSince1970
        text = post.body
        author = DraftAuthor(handle: post.authorHandle, displayName: post.authorDisplayName, avatar: post.avatarURL)
        images = post.images.map(DraftPostImage.init)
        video = post.video.map(DraftPostVideo.init)
        mediaWarning = post.mediaWarning.map(warningValue)
    }

    var post: QuotedPost {
        QuotedPost(id: uri ?? "", cid: cid ?? "", authorDisplayName: author?.displayName ?? "",
                   authorHandle: author?.handle ?? "", avatarURL: author?.avatar, body: text ?? "",
                   createdAt: Date(timeIntervalSince1970: createdAt ?? 0), images: (images ?? []).map(\.image),
                   video: video?.video, mediaWarning: warning(mediaWarning))
    }
}

private func warning(_ value: String?) -> MediaWarning? {
    switch value {
    case "adult": .adult
    case "graphic": .graphic
    default: nil
    }
}

private func warningValue(_ warning: MediaWarning) -> String {
    switch warning {
    case .adult: "adult"
    case .graphic: "graphic"
    }
}
