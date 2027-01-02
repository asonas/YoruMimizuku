import Foundation
import CryptoKit
import XCTest
import BlueskyCore
import YoruMimizukuKit

final class PostingSignal: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var fired = false
    init() { group.enter() }
    var isSet: Bool { lock.withLock { fired } }
    func signal() {
        lock.withLock {
            if !fired { fired = true; group.leave() }
        }
    }
    func wait(upTo limit: TimeInterval = 60) -> Bool { group.wait(timeout: .now() + limit) == .success }
    func waitAsync() async throws {
        try await postingEventually { self.isSet }
    }
}

func postingEventually(_ condition: @escaping @Sendable () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(15)
    while !condition() {
        if Date() >= deadline { throw URLError(.timedOut) }
        await Task.yield()
    }
}

final class PostingStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private var fails = false
    private var unreadable = false
    private var removesFail = false
    private var block: (PostingSignal, PostingSignal)?
    private var failuresRemaining = 0
    func failWrites(_ value: Bool = true) { lock.withLock { fails = value } }
    func failReads(_ value: Bool = true) { lock.withLock { unreadable = value } }
    func failRemoves(_ value: Bool = true) { lock.withLock { removesFail = value } }
    func failOnce() { lock.withLock { failuresRemaining = 1 } }
    func blockWrites(release: PostingSignal, entered: PostingSignal) {
        lock.withLock { block = (release, entered) }
    }
    func set(_ data: Data, for key: String) throws {
        let pending = lock.withLock { key.hasPrefix("account.") ? block : nil }
        pending?.1.signal()
        if let pending, !pending.0.wait() { throw URLError(.timedOut) }
        try lock.withLock {
            if fails { throw CocoaError(.fileWriteNoPermission) }
            if failuresRemaining > 0 { failuresRemaining -= 1; throw CocoaError(.fileWriteNoPermission) }
            values[key] = data
        }
    }
    func data(for key: String) throws -> Data? {
        try lock.withLock {
            if unreadable { throw CocoaError(.fileReadNoPermission) }
            return values[key]
        }
    }
    func remove(for key: String) throws {
        try lock.withLock {
            if removesFail { throw CocoaError(.fileWriteNoPermission) }
            values[key] = nil
        }
    }
}

final class PostingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var finished = false
    var pending: Bool { lock.withLock { !continuations.isEmpty } }
    func wait(_ duration: Duration) async {
        await withCheckedContinuation { continuation in
            let resume = lock.withLock {
                if finished { return true }
                continuations.append(continuation)
                return false
            }
            if resume { continuation.resume() }
        }
    }
    func tick() async throws {
        try await postingEventually { self.pending }
        lock.withLock { continuations.removeFirst() }.resume()
    }
    func finish() {
        let pending = lock.withLock {
            finished = true
            let pending = continuations
            continuations = []
            return pending
        }
        pending.forEach { $0.resume() }
    }
}

enum PostingResult: String, CaseIterable, Sendable {
    case accepted, badRequest, tooLarge, limited, disconnected, lostAnswer, unreadable
    var publishes: Bool { self == .accepted || self == .lostAnswer || self == .unreadable }
}

actor PostingServer: HTTPClient {
    static let create = "com.atproto.repo.createRecord"
    static let auth = "com.atproto.server.getServiceAuth"
    static let blob = "com.atproto.repo.uploadBlob"
    static let parent = "com.atproto.repo.getRecord"
    static let profile = "app.bsky.actor.getProfile"
    private var expiries: Set<String>
    private var expired = false
    private var ended = false
    private(set) var generation = 0
    private(set) var tokenRequests = 0
    private(set) var violations: [String] = []
    private(set) var published: [Data] = []
    private(set) var requests: [String: Int] = [:]
    private var hooks: [String: @Sendable () async throws -> Void] = [:]
    let result: PostingResult
    init(expiries: Set<String> = [], result: PostingResult = .accepted) {
        self.expiries = expiries
        self.result = result
    }
    func hook(_ endpoint: String, _ action: @escaping @Sendable () async throws -> Void) { hooks[endpoint] = action }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let endpoint = request.url.lastPathComponent
        requests[endpoint, default: 0] += 1
        if endpoint == "oauth-authorization-server" {
            return try response(["issuer": "https://issuer.example", "authorization_endpoint": "https://issuer.example/authorize",
                                 "token_endpoint": "https://issuer.example/token"])
        }
        if endpoint == "token" {
            tokenRequests += 1
            let body = String(data: request.body ?? Data(), encoding: .utf8) ?? ""
            let fields = URLComponents(string: "https://issuer.example/?" + body)?.queryItems ?? []
            guard !ended, fields.first(where: { $0.name == "refresh_token" })?.value == "rtk\(generation)" else {
                violations.append(body)
                ended = true
                return try response(["error": "invalid_grant"], status: 400)
            }
            generation += 1
            expired = false
            let answer = try response(["access_token": "atk\(generation)", "refresh_token": "rtk\(generation)",
                                       "token_type": "DPoP", "sub": PostingWorld.did])
            if let action = hooks.removeValue(forKey: endpoint) { try await action() }
            return answer
        }
        let video = request.url.host == "video.bsky.app"
        if expiries.remove(endpoint) != nil { expired = true }
        let valid = !ended && (video ? request.headers["Authorization"] == "Bearer service-token"
            : request.headers["Authorization"] == "DPoP atk\(generation)" && !expired)
        guard valid else { return try response(["error": "invalid_token"], status: 401) }
        if let action = hooks.removeValue(forKey: endpoint) { try await action() }
        switch endpoint {
        case Self.auth: return try response(["token": "service-token"])
        case Self.blob:
            var image = blob
            image["mimeType"] = request.headers["Content-Type"] ?? "image/png"
            return try response(["blob": image])
        case Self.profile: return try response(["did": "did:plc:parent"])
        case Self.parent:
            return try response(["uri": PostingWorld.parentURI, "cid": "parent-cid", "value": ["text": "parent"]])
        case "app.bsky.video.uploadVideo", "app.bsky.video.getJobStatus":
            return try response(["jobId": "job", "state": "JOB_STATE_COMPLETED", "blob": blob])
        case Self.create:
            switch result {
            case .badRequest: return try response(["error": "InvalidRequest"], status: 400)
            case .tooLarge: return try response(["error": "TooLarge"], status: 413)
            case .limited: return try response(["error": "RateLimitExceeded"], status: 429)
            case .disconnected: throw URLError(.cannotConnectToHost)
            default: break
            }
            guard let body = request.body else { throw CocoaError(.fileReadCorruptFile) }
            published.append(body)
            if result == .lostAnswer { throw URLError(.networkConnectionLost) }
            if result == .unreadable { return HTTPResponse(statusCode: 200, body: Data("?".utf8)) }
            return try response(["uri": "at://\(PostingWorld.did)/app.bsky.feed.post/new", "cid": "new-cid"])
        default:
            violations.append(request.url.absoluteString)
            return HTTPResponse(statusCode: 404)
        }
    }
    private var blob: [String: Any] {
        ["$type": "blob", "ref": ["$link": "blob-cid"], "mimeType": "video/mp4", "size": 3]
    }
    private func response(_ object: [String: Any], status: Int = 200) throws -> HTTPResponse {
        HTTPResponse(statusCode: status, body: try JSONSerialization.data(withJSONObject: object))
    }
}

final class PostingWorld: @unchecked Sendable {
    static let did = "did:plc:posting"
    static let parentURI = "at://did:plc:parent/app.bsky.feed.post/parent"
    let storage = PostingStorage()
    let clock = PostingClock()
    let store: AccountStore
    let manager: AccountManager
    init() throws {
        store = AccountStore(storage: storage)
        manager = AccountManager(store: store, wait: clock.wait)
        try store.save(PersistedAccount(did: Self.did, handle: "posting.example", pds: URL(string: "https://pds.example")!,
            issuer: "https://issuer.example", accessToken: "atk0", refreshToken: "rtk0", scope: nil,
            dpopPrivateKeyRaw: P256.Signing.PrivateKey().rawRepresentation))
        try store.setCurrent(did: Self.did)
    }
    static func tokens(_ n: Int) throws -> TokenResponse {
        try JSONDecoder().decode(TokenResponse.self, from: JSONSerialization.data(withJSONObject:
            ["access_token": "atk\(n)", "refresh_token": "rtk\(n)", "token_type": "DPoP", "sub": did]))
    }
    func renew(_ n: Int = 1) async throws {
        let done = PostingSignal()
        let task = Task { [manager] in
            defer { done.signal() }
            return try await manager.refreshGate.refresh(using: "rtk\(n - 1)") { try Self.tokens(n) }
        }
        try await done.waitAsync()
        _ = try await task.value
    }
    func finish() {
        storage.failWrites(false)
        _ = manager.unsavedRenewals.retry(upTo: 0)
        clock.finish()
    }
    @MainActor func center(_ store: any DraftStoring, server: PostingServer) -> DraftCenter {
        DraftCenter(store: store, wait: { _ in throw CancellationError() }, makeSubmitter: { [manager] did in
            LiveComposer(accountManager: manager, accountDID: did, http: server)
        })
    }
    @MainActor static var parent: PostDisplay {
        PostDisplay(id: parentURI, cid: "parent-cid", authorDisplayName: "Parent", authorHandle: "parent.example",
                    body: "parent", createdAt: Date(timeIntervalSince1970: 0))
    }
}
