import XCTest
@testable import YoruMimizukuKit

final class DraftFileStoreTests: XCTestCase {
    func testRandomFailuresKeepTheLastSavedVersion() async throws {
        // Widen this range when the drafts code changes.
        let seeds: ClosedRange<UInt64> = 1...30
        for seed in seeds {
            var random = DraftTestRandom(seed: seed)
            let folder = root()
            defer { try? FileManager.default.removeItem(at: folder) }
            var committed: [UUID: SavedDraft] = [:]
            var editing = (0..<3).map {
                SavedDraft(account: $0 == 2 ? "b" : "a", savedAt: Date(timeIntervalSince1970: 0))
            }
            var log: [String] = []
            for step in 1...25 {
                let index = Int.random(in: editing.indices, using: &random)
                let failAt = Bool.random(using: &random) ? Int.random(in: 1...9, using: &random) : nil
                let permanent = Bool.random(using: &random)
                let fault = DraftFileFault(failAt: failAt, permanent: permanent)
                let store = DraftFileStore(root: folder, files: fault.files)
                let deleting = Int.random(in: 0..<6, using: &random) == 0
                var succeeded = false
                if deleting {
                    do {
                        try await store.delete(editing[index].id, account: editing[index].account)
                        committed[editing[index].id] = nil
                        succeeded = true
                    } catch {}
                } else {
                    randomlyEdit(&editing[index], step: step, random: &random)
                    do {
                        try await store.save(editing[index])
                        committed[editing[index].id] = editing[index]
                        succeeded = true
                    } catch {}
                }
                log.append("\(deleting ? "delete" : "save") draft=\(index) images=\(editing[index].images.count) failAt=\(failAt.map(String.init) ?? "none") permanent=\(permanent) succeeded=\(succeeded)")
                let context = "seed=\(seed) step=\(step)\n\(log.suffix(6).joined(separator: "\n"))"
                var problems: [String] = []
                let fresh = DraftFileStore(root: folder)
                for account in ["a", "b"] {
                    do {
                        let listing = try await fresh.list(account: account)
                        let expected = Set(committed.values.filter { $0.account == account }.map(\.id))
                        if Set(listing.drafts.map(\.id)) != expected { problems.append("Wrong listing for account=\(account)") }
                        if !listing.unreadable.isEmpty { problems.append("Unreadable drafts for account=\(account)") }
                    } catch {
                        problems.append("Could not list account=\(account): \(error)")
                    }
                }
                for draft in editing {
                    let opened = try? await fresh.read(draft.id, account: draft.account)
                    if opened?.draft != committed[draft.id] { problems.append("Wrong version for draft=\(draft.id)") }
                    if committed[draft.id] != nil {
                        if opened?.missingAttachments != 0 { problems.append("Missing attachments for draft=\(draft.id)") }
                    }
                }
                if !problems.isEmpty {
                    XCTFail("\(context)\n\(problems.joined(separator: " | "))")
                    return
                }
            }
        }
    }

    private func randomlyEdit(_ draft: inout SavedDraft, step: Int, random: inout DraftTestRandom) {
        draft.text = "t\(step)"
        draft.savedAt = Date(timeIntervalSince1970: Double(step))
        switch Int.random(in: 0..<5, using: &random) {
        case 0 where draft.images.count < 4:
            let count = Int.random(in: 1...40, using: &random)
            let data = Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &random) })
            let mimeType = ["image/png", "image/jpeg", "image/heic"].randomElement(using: &random)!
            draft.images.append(ComposeImage(data: data, mimeType: mimeType, alt: "a\(step)"))
        case 1 where !draft.images.isEmpty:
            draft.images.removeFirst()
        case 2 where !draft.images.isEmpty:
            draft.images[0].alt = "alt\(step)"
        case 3:
            draft.images.shuffle(using: &random)
        default:
            break
        }
    }

    func testUnreadableAttachmentFailsOpenWithoutChangingFiles() async throws {
        for hasVideo in [false, true] {
            let root = root()
            defer { try? FileManager.default.removeItem(at: root) }
            let image = ComposeImage(data: Data([1, 2]), mimeType: "image/png", alt: "image")
            let video = ComposeVideo(data: Data([3, 4]), mimeType: "video/mp4", alt: "video", filename: "clip.mp4")
            let draft = SavedDraft(account: account, savedAt: .distantPast, text: "A", images: hasVideo ? [] : [image], video: hasVideo ? video : nil)
            let store = DraftFileStore(root: root)
            try await store.save(draft)
            let folder = directory(root, draft.id)
            let json = folder.appendingPathComponent("draft.json")
            let originalJSON = try Data(contentsOf: json)
            let file = folder.appendingPathComponent(hasVideo ? video.id.uuidString + ".mp4" : image.id.uuidString + ".png")
            let originalFile = try Data(contentsOf: file)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
            do { _ = try await store.read(draft.id, account: account); XCTFail("Opened unreadable attachment") } catch {}
            XCTAssertEqual(try Data(contentsOf: json), originalJSON)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            XCTAssertEqual(try Data(contentsOf: file), originalFile)
            let opened = try await store.read(draft.id, account: account)
            XCTAssertEqual(opened.draft, draft)
        }
    }

    func testMissingAccountFolderListsAsEmpty() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftFileStore(root: root)
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing, DraftListing())
    }

    func testMissingDraftJSONCanBeListedDeletedAndSavedAgain() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftFileStore(root: root)
        let draft = SavedDraft(account: account, savedAt: .distantPast, text: "Restored")
        try await store.save(draft)
        try FileManager.default.removeItem(at: directory(root, draft.id).appendingPathComponent("draft.json"))
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing, DraftListing())
        try await store.delete(draft.id, account: account)
        try await store.save(draft)
        let restored = try await store.read(draft.id, account: account)
        XCTAssertEqual(restored.draft, draft)
    }

    func testDeleteRemovesDirectoryAndAttachmentsButCleanupFailureIsCommitted() async throws {
        for cleanupFails in [false, true] {
            let root = root()
            defer { try? FileManager.default.removeItem(at: root) }
            let draft = SavedDraft(account: account, savedAt: .distantPast, text: "Delete", images: [ComposeImage(data: Data([1]), mimeType: "image/png")])
            let store = DraftFileStore(root: root)
            try await store.save(draft)
            let folder = directory(root, draft.id)
            var files = DraftFiles.live
            if cleanupFails {
                files.remove = { url in
                    if url.lastPathComponent == draft.id.uuidString { throw CocoaError(.fileWriteNoPermission) }
                    try FileManager.default.removeItem(at: url)
                }
            }
            try await DraftFileStore(root: root, files: files).delete(draft.id, account: account)
            let listing = try await store.list(account: account)
            XCTAssertTrue(listing.drafts.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("draft.json").path))
            if !cleanupFails { XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path)) }
        }
    }

    func testInaccessibleAccountListingThrows() async throws {
        let root = root()
        let store = DraftFileStore(root: root)
        let draft = SavedDraft(account: account, savedAt: .distantPast, text: "preserved")
        try await store.save(draft)
        let folder = directory(root, draft.id).deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: root)
        }
        do { _ = try await store.list(account: account); XCTFail("Unreadable account appeared empty") } catch {}
    }

    func testInaccessibleDraftIsNotMissing() async throws {
        let root = root()
        let store = DraftFileStore(root: root)
        let draft = SavedDraft(account: account, savedAt: .distantPast, text: "preserved")
        try await store.save(draft)
        let folder = directory(root, draft.id)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: root)
        }
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.unreadable.map(\.lastPathComponent), [draft.id.uuidString])
        do { try await store.save(draft); XCTFail("Saved unreadable draft") } catch {}
        do { try await store.delete(draft.id, account: account); XCTFail("Deleted unreadable draft") } catch {}
    }

    func testReplyDraftWithLongLinkTitleOpensAndSavesUnchanged() async throws {
        let titles = [
            ("characters", String(repeating: "あ", count: 700)),
            ("scalars", String(repeating: "e" + String(repeating: "\u{0301}", count: 9), count: 600)),
            ("empty after clipping", "e" + String(repeating: "\u{0301}", count: 9_000))
        ]
        let url = URL(string: "https://example.com/page")!
        let thumbURL = URL(string: "https://example.com/thumb")!
        for (name, title) in titles {
            let root = root()
            defer { try? FileManager.default.removeItem(at: root) }
            let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
            let json = """
            {"version":1,"id":"\(id.uuidString)","account":"did:plc:test","savedAt":123.5,"text":"Draft reply","images":[],
             "replyParent":{"uri":"at://reply","cid":"reply-cid","createdAt":101,"text":"Parent text","author":{"handle":"author.test"},
             "linkCard":{"url":"\(url.absoluteString)","title":"\(title)","description":"\(title)","thumb":"\(thumbURL.absoluteString)"}}}
            """
            _ = try fixture(root, id: id, json: json)
            let store = DraftFileStore(root: root)
            let opened = try await store.read(id, account: account)
            XCTAssertEqual(opened.draft.text, "Draft reply", name)
            let reply = try XCTUnwrap(opened.draft.replyParent, name)
            XCTAssertEqual(reply.id, "at://reply", name)
            XCTAssertEqual(reply.cid, "reply-cid", name)
            let card = try XCTUnwrap(reply.linkCard, name)
            XCTAssertEqual(card.url, url, name)
            XCTAssertEqual(card, LinkCard(url: url, title: title, description: title, thumbURL: thumbURL), name)
            XCTAssertEqual(opened.missingAttachments, 0, name)
            try await store.save(opened.draft)
            let reopened = try await store.read(id, account: account)
            XCTAssertEqual(reopened.draft, opened.draft, name)
            XCTAssertEqual(reopened.missingAttachments, 0, name)
        }
    }

    func testCompleteVersionOneWireFixtures() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let imageJSON = #"{"id":"00000000-0000-0000-0000-000000000002","file":"00000000-0000-0000-0000-000000000002.png","bytes":3,"mimeType":"image/png","alt":"image alt"}"#
        let videoJSON = #"{"id":"00000000-0000-0000-0000-000000000003","file":"00000000-0000-0000-0000-000000000003.mp4","bytes":3,"mimeType":"video/mp4","alt":"video alt","filename":"clip.mp4","width":1920,"height":1080}"#
        let postJSON = #"""
        {"uri":"at://post","cid":"cid","createdAt":101,"text":"text link tag mention",
         "segments":[{"kind":"text","text":"text "},{"kind":"link","text":"link","url":"https://example.com/link"},{"kind":"tag","text":"tag","url":"https://example.com/tag"},{"kind":"mention","text":"mention","url":"https://example.com/mention"}],
         "author":{"did":"did:plc:author","handle":"author.test","displayName":"Author","avatar":"https://example.com/avatar","verified":true},
         "mediaWarning":"adult","images":[{"thumb":"https://example.com/thumb","fullsize":"https://example.com/full","alt":"post image","aspectRatio":1.5}],
         "video":{"thumb":"https://example.com/thumb","playlist":"https://example.com/playlist","alt":"post video","aspectRatio":2},
         "linkCard":{"url":"https://example.com/link","title":"Title","description":"Description","thumb":"https://example.com/thumb"},
         "quote":{"uri":"at://nested","cid":"nested","createdAt":100,"text":"Nested","author":{"handle":"nested.test","displayName":"Nested author","avatar":"https://example.com/avatar"},"images":[{"thumb":"https://example.com/thumb","fullsize":"https://example.com/full","alt":"post image","aspectRatio":1.5}],"video":{"thumb":"https://example.com/thumb","playlist":"https://example.com/playlist","alt":"post video","aspectRatio":2},"mediaWarning":"graphic"}}
        """#
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        func url(_ path: String) -> URL { URL(string: "https://example.com/" + path)! }
        let image = PostImage(thumbURL: url("thumb"), fullsizeURL: url("full"), alt: "post image", aspectRatio: 1.5)
        let video = PostVideo(thumbURL: url("thumb"), playlistURL: url("playlist"), alt: "post video", aspectRatio: 2)
        let nested = QuotedPost(id: "at://nested", cid: "nested", authorDisplayName: "Nested author", authorHandle: "nested.test",
            avatarURL: url("avatar"), body: "Nested", createdAt: Date(timeIntervalSince1970: 100), images: [image], video: video, mediaWarning: .graphic)
        let post = PostDisplay(id: "at://post", cid: "cid", authorDisplayName: "Author", authorHandle: "author.test", authorDID: "did:plc:author",
            avatarURL: url("avatar"), authorIsVerified: true, body: "text link tag mention",
            bodySegments: [RichTextSegment(id: 0, kind: .text, text: "text ", url: nil), RichTextSegment(id: 1, kind: .link, text: "link", url: url("link")),
                           RichTextSegment(id: 2, kind: .tag, text: "tag", url: url("tag")), RichTextSegment(id: 3, kind: .mention, text: "mention", url: url("mention"))],
            createdAt: Date(timeIntervalSince1970: 101), mediaWarning: .adult, images: [image],
            linkCard: LinkCard(url: url("link"), title: "Title", description: "Description", thumbURL: url("thumb")), video: video, quote: nested, hasCounts: false)
        for isVideo in [false, true] {
            let json = """
            {"version":1,"id":"00000000-0000-0000-0000-000000000001","account":"did:plc:test","savedAt":123.5,"text":"Draft","images":\(isVideo ? "[]" : "[" + imageJSON + "]")\(isVideo ? ",\"video\":" + videoJSON : ""),"replyParent":\(postJSON),"quotedPost":\(postJSON)}
            """
            let manifest = try fixture(root, id: id, json: json)
            let file = isVideo ? "00000000-0000-0000-0000-000000000003.mp4" : "00000000-0000-0000-0000-000000000002.png"
            try Data([1, 2, 3]).write(to: manifest.deletingLastPathComponent().appendingPathComponent(file))
            let expected = SavedDraft(id: id, account: account, savedAt: Date(timeIntervalSince1970: 123.5), text: "Draft",
                images: isVideo ? [] : [ComposeImage(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, data: Data([1, 2, 3]), mimeType: "image/png", alt: "image alt")],
                video: isVideo ? ComposeVideo(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, data: Data([1, 2, 3]), mimeType: "video/mp4", alt: "video alt", filename: "clip.mp4", width: 1920, height: 1080) : nil,
                replyParent: post, quotedPost: post)
            let store = DraftFileStore(root: root)
            let opened = try await store.read(id, account: account)
            XCTAssertEqual(opened.draft, expected)
            XCTAssertEqual(opened.missingAttachments, 0)
            try await store.save(opened.draft)
            let actual = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as! NSDictionary
            let original = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! NSDictionary
            XCTAssertEqual(actual, original)
        }
    }

    func testTruncatedExistingAttachmentIsRepaired() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let image = ComposeImage(data: Data([1, 2, 3]), mimeType: "image/png")
        let draft = SavedDraft(account: account, savedAt: .distantPast, images: [image])
        let store = DraftFileStore(root: root)
        try await store.save(draft)
        let url = directory(root, draft.id).appendingPathComponent(image.id.uuidString + ".png")
        try Data([1]).write(to: url)
        try await store.save(draft)
        XCTAssertEqual(try Data(contentsOf: url), image.data)
        try Data([1]).write(to: url)
        let live = DraftFiles.live
        let failing = DraftFiles(createDirectory: live.createDirectory, write: { data, target in
            if target.lastPathComponent == "draft.json" { throw CocoaError(.fileWriteUnknown) }
            try live.write(data, target)
        }, remove: live.remove)
        do { try await DraftFileStore(root: root, files: failing).save(draft); XCTFail("Expected manifest failure") } catch {}
        let restored = try await DraftFileStore(root: root).read(draft.id, account: account)
        XCTAssertEqual(restored.draft, draft)
        XCTAssertEqual(restored.missingAttachments, 0)
    }
    private let account = "did:plc:test"

    private func root() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func directory(_ root: URL, _ id: UUID, account: String = "did%3aplc%3atest") -> URL {
        root.appendingPathComponent(account).appendingPathComponent(id.uuidString)
    }

    private func fixture(_ root: URL, id: UUID, json: String) throws -> URL {
        let directory = directory(root, id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("draft.json")
        try Data(json.utf8).write(to: url)
        return url
    }

    func testRoundTrip() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let draft = SavedDraft(account: "did:plc:test", savedAt: Date(timeIntervalSince1970: 123),
                               text: "hello", images: [ComposeImage(data: Data([1, 2]), mimeType: "image/png", alt: "image")])
        try await DraftFileStore(root: root).save(draft)
        let opened = try await DraftFileStore(root: root).read(draft.id, account: draft.account)
        XCTAssertEqual(opened.draft, draft)
        XCTAssertEqual(opened.missingAttachments, 0)
    }

    func testPostSnapshotsAndVideoRoundTrip() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = URL(string: "https://example.com/image")!
        let image = PostImage(thumbURL: url, fullsizeURL: url, alt: "alt", aspectRatio: 1.5)
        let quote = QuotedPost(id: "at://nested", cid: "nested", authorDisplayName: "Nested", authorHandle: "nested.test",
                               avatarURL: url, body: "nested", createdAt: Date(timeIntervalSince1970: 100),
                               images: [image], video: PostVideo(thumbURL: url, playlistURL: url, alt: "v", aspectRatio: 2), mediaWarning: .graphic)
        let post = PostDisplay(id: "at://post", cid: "cid", authorDisplayName: "Name", authorHandle: "h.test",
                               authorDID: "did:plc:author", avatarURL: url, authorIsVerified: true, body: "a link",
                               bodySegments: [RichTextSegment(id: 0, kind: .text, text: "a ", url: nil),
                                              RichTextSegment(id: 1, kind: .link, text: "link", url: url)],
                               createdAt: Date(timeIntervalSince1970: 101), mediaWarning: .adult,
                               images: [image], linkCard: LinkCard(url: url, title: "title", description: "description", thumbURL: url),
                               video: PostVideo(thumbURL: url, playlistURL: url), quote: quote, hasCounts: false)
        let images = [ComposeImage(data: Data([1, 2]), mimeType: "image/jpeg", alt: "first"),
                      ComposeImage(data: Data([3, 4]), mimeType: "image/webp", alt: "second")]
        let draft = SavedDraft(account: account, savedAt: Date(timeIntervalSince1970: 222), text: "hello",
                               images: images, replyParent: post, quotedPost: post)
        try await DraftFileStore(root: root).save(draft)
        let opened = try await DraftFileStore(root: root).read(draft.id, account: account)
        XCTAssertEqual(opened.draft, draft)
        let video = ComposeVideo(data: Data([9, 8, 7]), mimeType: "video/quicktime", alt: "clip", filename: "clip.mov", width: 1920, height: 1080)
        let videoDraft = SavedDraft(account: account, savedAt: draft.savedAt, video: video)
        try await DraftFileStore(root: root).save(videoDraft)
        let videoOpened = try await DraftFileStore(root: root).read(videoDraft.id, account: account)
        XCTAssertEqual(videoOpened.draft, videoDraft)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(videoOpened.videoURL)), video.data)
        let permissions = try FileManager.default.attributesOfItem(atPath: directory(root, draft.id).path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o700)
    }

    func testLiteralVersionOneFixturesAndUnknownFields() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        _ = try fixture(root, id: id, json: """
        {"version":1,"id":"\(id)","account":"did:plc:test","savedAt":123.5,"text":"fixture",
        "images":[],"replyParent":{"uri":"at://reply","cid":"c","text":"text",
        "author":{"did":"did:plc:h","handle":"h","verified":true},
        "segments":[{"kind":"future-kind","text":"text","url":"https://example.com"}],
        "mediaWarning":"future-warning","futurePostField":true},"futureField":[1,2,3]}
        """)
        let store = DraftFileStore(root: root)
        let opened = try await store.read(id, account: account)
        XCTAssertEqual(opened.draft.text, "fixture")
        XCTAssertEqual(opened.draft.savedAt.timeIntervalSince1970, 123.5)
        XCTAssertEqual(opened.draft.replyParent?.bodySegments.first?.kind, .text)
        XCTAssertNil(opened.draft.replyParent?.bodySegments.first?.url)
        XCTAssertNil(opened.draft.replyParent?.mediaWarning)
        XCTAssertEqual(opened.draft.replyParent?.hasCounts, false)
        let minimal = UUID()
        _ = try fixture(root, id: minimal, json: """
        {"version":1,"id":"\(minimal)","account":"did:plc:test"}
        """)
        let empty = try await store.read(minimal, account: account)
        XCTAssertEqual(empty.draft.text, "")
        XCTAssertEqual(empty.draft.images, [])
        XCTAssertNil(empty.draft.video)
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.drafts.count, 2)
    }

    func testUnreadableDocumentsArePreserved() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let valid = SavedDraft(account: account, savedAt: .distantPast, text: "valid")
        let store = DraftFileStore(root: root)
        try await store.save(valid)
        let ids = (0..<4).map { _ in UUID() }
        let documents = [
            "{\"version\":2,\"id\":\"\(ids[0])\",\"account\":\"\(account)\"}", "broken json",
            "{\"version\":1,\"id\":\"\(ids[2])\",\"account\":\"did:plc:other\"}",
            "{\"version\":1,\"id\":\"\(UUID())\",\"account\":\"\(account)\"}"
        ]
        for (id, json) in zip(ids, documents) { _ = try fixture(root, id: id, json: json) }
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.unreadable.map(\.lastPathComponent), ids.map(\.uuidString).sorted())
        for url in listing.unreadable {
            let id = try XCTUnwrap(UUID(uuidString: url.lastPathComponent))
            XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent("draft.json")),
                           try Data(contentsOf: directory(root, id).appendingPathComponent("draft.json")))
        }
        XCTAssertEqual(listing.drafts.map(\.id), [valid.id])
        for (id, json) in zip(ids, documents) {
            do { _ = try await store.read(id, account: account); XCTFail("Read corrupt document") } catch {}
            do { try await store.save(SavedDraft(id: id, account: account, savedAt: .distantPast)); XCTFail("Overwrote corrupt document") } catch {}
            do { try await store.delete(id, account: account); XCTFail("Deleted corrupt document") } catch {}
            XCTAssertEqual(try Data(contentsOf: directory(root, id).appendingPathComponent("draft.json")), Data(json.utf8))
        }
        let opened = try await store.read(valid.id, account: account)
        XCTAssertEqual(opened.draft, valid)
    }

    func testMissingAndShortAttachments() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let images = (0..<3).map { ComposeImage(data: Data([UInt8($0), 1]), mimeType: "image/png") }
        let video = ComposeVideo(data: Data([7, 8]), mimeType: "video/mp4")
        let draft = SavedDraft(account: account, savedAt: .distantPast, images: images, video: video)
        let store = DraftFileStore(root: root)
        try await store.save(draft)
        let directory = directory(root, draft.id)
        try FileManager.default.removeItem(at: directory.appendingPathComponent(images[0].id.uuidString + ".png"))
        try Data([1]).write(to: directory.appendingPathComponent(images[1].id.uuidString + ".png"))
        try FileManager.default.removeItem(at: directory.appendingPathComponent(video.id.uuidString + ".mp4"))
        let opened = try await store.read(draft.id, account: account)
        XCTAssertEqual(opened.missingAttachments, 3)
        XCTAssertEqual(opened.draft.images, [images[2]])
        XCTAssertNil(opened.videoURL)
        XCTAssertNil(opened.draft.video)
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.drafts.first?.thumbnailURL?.lastPathComponent, images[2].id.uuidString + ".png")
    }

    func testAccountsRemainSeparate() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let accounts = ["did:plc:test", "did:plc:Test", "did_plc_test"]
        let id = UUID()
        let store = DraftFileStore(root: root)
        for account in accounts {
            try await store.save(SavedDraft(id: id, account: account, savedAt: .distantPast, text: account))
        }
        for account in accounts {
            let opened = try await store.read(id, account: account)
            XCTAssertEqual(opened.draft.text, account)
            let listing = try await store.list(account: account)
            XCTAssertEqual(listing.drafts.map(\.text), [account])
        }
        let other = "did:plc:missing"
        do { _ = try await store.read(id, account: other); XCTFail("Cross-account read") } catch {}
        try await store.delete(id, account: other)
        try await store.delete(id, account: accounts[0])
        for account in accounts.dropFirst() {
            let opened = try await store.read(id, account: account)
            XCTAssertEqual(opened.draft.text, account)
        }
    }

    func testOrphanCleanupBoundaryAndUnrecognizedNames() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = DraftFileStore(root: root, now: { now })
        let valid = SavedDraft(account: account, savedAt: .distantPast, text: "valid")
        try await store.save(valid)
        let accountDirectory = directory(root, valid.id).deletingLastPathComponent()
        let ages: [(String, TimeInterval, Bool)] = [(UUID().uuidString, 3601, false), (UUID().uuidString, 3600, false),
                                                 (UUID().uuidString, 3599, true), ("unknown", 7200, true)]
        for (name, age, _) in ages {
            let url = accountDirectory.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
        }
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-7200)],
                                              ofItemAtPath: directory(root, valid.id).path)
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.drafts.map(\.id), [valid.id])
        for (name, _, remains) in ages {
            XCTAssertEqual(FileManager.default.fileExists(atPath: accountDirectory.appendingPathComponent(name).path), remains)
        }
    }

    func testUnchangedAttachmentsAreNotRewritten() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let draft = SavedDraft(account: account, savedAt: .distantPast, text: "text",
                               images: [ComposeImage(data: Data([1]), mimeType: "image/jpeg")])
        try await DraftFileStore(root: root).save(draft)
        let counter = DraftFileFault()
        try await DraftFileStore(root: root, files: counter.files).save(draft)
        XCTAssertEqual(counter.writes, ["draft.json"])
    }

    func testEverySaveFailurePreservesCommittedVersion() async throws {
        for overwrite in [false, true] {
            let probeRoot = root()
            let old = SavedDraft(account: account, savedAt: .distantPast, text: "old",
                images: [ComposeImage(data: Data([1, 2]), mimeType: "image/png"), ComposeImage(data: Data([3]), mimeType: "image/jpeg")])
            var new = old
            new.text = "new"
            new.images.removeFirst()
            new.images.append(ComposeImage(data: Data([9, 8, 7]), mimeType: "image/webp"))
            if overwrite { try await DraftFileStore(root: probeRoot).save(old) }
            let probe = DraftFileFault()
            try await DraftFileStore(root: probeRoot, files: probe.files).save(new)
            let count = probe.count
            try FileManager.default.removeItem(at: probeRoot)
            for permanent in [false, true] {
                for failAt in 1...count {
                    let root = root()
                    if overwrite { try await DraftFileStore(root: root).save(old) }
                    let fault = DraftFileFault(failAt: failAt, permanent: permanent)
                    var threw = false
                    do { try await DraftFileStore(root: root, files: fault.files).save(new) } catch { threw = true }
                    let fresh = DraftFileStore(root: root)
                    if threw && !overwrite {
                        let listing = try await fresh.list(account: account)
                        XCTAssertTrue(listing.drafts.isEmpty, "\(failAt), \(permanent)")
                    } else {
                        let opened = try await fresh.read(new.id, account: account)
                        XCTAssertEqual(opened.draft, threw ? old : new, "\(failAt), \(permanent), overwrite=\(overwrite)")
                        XCTAssertEqual(opened.missingAttachments, 0)
                    }
                    try? FileManager.default.removeItem(at: root)
                }
            }
        }
    }

    func testEveryDeleteFailureHasSingleCommitPoint() async throws {
        for permanent in [false, true] {
            for failAt in 1...2 {
                let root = root()
                defer { try? FileManager.default.removeItem(at: root) }
                let draft = SavedDraft(account: account, savedAt: .distantPast, text: "delete",
                                       images: [ComposeImage(data: Data([1]), mimeType: "image/png")])
                let other = SavedDraft(account: account, savedAt: .distantPast, text: "other")
                let store = DraftFileStore(root: root)
                try await store.save(draft)
                try await store.save(other)
                let fault = DraftFileFault(failAt: failAt, permanent: permanent)
                var threw = false
                do { try await DraftFileStore(root: root, files: fault.files).delete(draft.id, account: account) } catch { threw = true }
                let fresh = DraftFileStore(root: root)
                let listing = try await fresh.list(account: account)
                XCTAssertEqual(listing.drafts.contains { $0.id == draft.id }, threw)
                if threw {
                    let opened = try await fresh.read(draft.id, account: account)
                    XCTAssertEqual(opened.draft, draft)
                    XCTAssertEqual(opened.missingAttachments, 0)
                }
                let untouched = try await fresh.read(other.id, account: account)
                XCTAssertEqual(untouched.draft, other)
            }
        }
    }

    func testListErrorsAndSortingAndReplyPrecedence() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DraftFileStore(root: root)
        let empty = try await store.list(account: account)
        XCTAssertEqual(empty, DraftListing())
        let parent = PostDisplay(id: "at://reply", authorDisplayName: "Reply", authorHandle: "reply", body: "", createdAt: .distantPast)
        let quote = PostDisplay(id: "at://quote", authorDisplayName: "Quote", authorHandle: "quote", body: "", createdAt: .distantPast)
        let first = SavedDraft(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, account: account,
                               savedAt: Date(timeIntervalSince1970: 200), text: "first", replyParent: parent, quotedPost: quote)
        let second = SavedDraft(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, account: account,
                                savedAt: first.savedAt, text: "second", quotedPost: quote)
        let older = SavedDraft(account: account, savedAt: .distantPast, text: "older")
        for draft in [older, second, first] { try await store.save(draft) }
        let listing = try await store.list(account: account)
        XCTAssertEqual(listing.drafts.map(\.id), [first.id, second.id, older.id])
        XCTAssertEqual(listing.drafts.map(\.kind), [.reply(handle: "reply"), .quote(handle: "quote"), .post])
        let invalid = root.appendingPathComponent("not-a-directory")
        try Data([1]).write(to: invalid)
        do { _ = try await DraftFileStore(root: root).list(account: "not-a-directory"); XCTFail("Listing error hidden") } catch {}
    }

    func testSnapshotDropsTransientViewerAndReplyState() async throws {
        let root = root()
        defer { try? FileManager.default.removeItem(at: root) }
        let parent = PostDisplay(id: "at://grandparent", authorDisplayName: "P", authorHandle: "p", body: "parent", createdAt: .distantPast)
        var post = PostDisplay(id: "at://post", authorDisplayName: "A", authorHandle: "a", body: "post", createdAt: .distantPast,
                               contextLabel: "Reposted by B", replyParent: ReplyParent(parent), replyCount: 2, repostCount: 3,
                               likeCount: 4, viewerLikeURI: "at://like", viewerRepostURI: "at://repost")
        post.repostKey = "reposter"
        let draft = SavedDraft(account: account, savedAt: .distantPast, text: "reply", replyParent: post)
        let store = DraftFileStore(root: root)
        try await store.save(draft)
        let read = try await store.read(draft.id, account: account)
        let restored = try XCTUnwrap(read.draft.replyParent)
        XCTAssertFalse(restored.hasCounts)
        XCTAssertEqual(restored.replyCount, 0)
        XCTAssertEqual(restored.repostCount, 0)
        XCTAssertEqual(restored.likeCount, 0)
        XCTAssertNil(restored.viewerLikeURI)
        XCTAssertNil(restored.viewerRepostURI)
        XCTAssertNil(restored.replyParent)
        XCTAssertNil(restored.contextLabel)
        XCTAssertNil(restored.repostKey)
    }
}

private final class DraftFileFault: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var written: [String] = []
    private let failAt: Int?
    private let permanent: Bool

    init(failAt: Int? = nil, permanent: Bool = false) {
        self.failAt = failAt
        self.permanent = permanent
    }

    var count: Int { lock.withLock { calls } }
    var writes: [String] { lock.withLock { written } }

    private func step(write: String? = nil) throws {
        try lock.withLock {
            calls += 1
            if let write { written.append(write) }
            if let failAt, calls == failAt || (permanent && calls >= failAt) { throw CocoaError(.fileWriteUnknown) }
        }
    }

    var files: DraftFiles {
        DraftFiles(createDirectory: { try self.step(); try DraftFiles.live.createDirectory($0) },
                   write: { try self.step(write: $1.lastPathComponent); try DraftFiles.live.write($0, $1) },
                   remove: { try self.step(); try DraftFiles.live.remove($0) })
    }
}
