import Foundation
import Crypto
import XCTest
@testable import BlueskyCore

enum RenewalEvent: String, CaseIterable, Sendable {
    case renew, answer, lose, quit, quitAtLimit, sleep, wake, networkDown, networkUp
    case storageFails, storageWorks, expire, tick, logout, stuckLogout, signIn
}

final class RenewalAuthServer: @unchecked Sendable {
    struct Pending {
        let process: Int
        let session: Int
        let token: String
        let continuation: CheckedContinuation<HTTPResponse, Error>
        let answer: HTTPResponse
    }
    struct State {
        var generation = 0
        var sessionStartGeneration = 0
        var session = 0
        var accepted = true
        var alive = true
        var networkUp = true
        var asleep = false
        var quitting = false
        var pending: [Pending] = []
        var used: Set<String> = []
        var excused: Set<String> = []
        var violations: [String] = []
        var tokenRequests = 0
        var earlierRequests = 0
        var challenges = 0
        var replayed = false
        var refreshToken: String { "rtk\(generation)" }
        var accessToken: String { "atk\(generation)" }
    }
    private let lock = NSLock()
    private var state = State()
    private var deadProcesses: Set<Int> = []
    func read() -> State { lock.withLock { state } }
    func change(_ body: (inout State) -> Void) { lock.withLock { body(&state) } }

    static func response(_ status: Int, _ json: String, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(statusCode: status, headers: headers, body: Data(json.utf8))
    }

    func send(_ request: HTTPRequest, process: Int) async throws -> HTTPResponse {
        try await withCheckedThrowingContinuation { continuation in
            let immediate: Result<HTTPResponse, Error>? = lock.withLock {
                guard !deadProcesses.contains(process) else { return .failure(URLError(.cancelled)) }
                guard state.networkUp else { return .failure(URLError(.notConnectedToInternet)) }
                if request.url.path.contains("well-known") {
                    return .success(Self.response(200, """
                    {"issuer":"https://sequence.example","authorization_endpoint":"https://sequence.example/authorize","token_endpoint":"https://sequence.example/token"}
                    """))
                }
                if request.url.path.contains("getTimeline") {
                    let authorization = request.headers.first { $0.key.lowercased() == "authorization" }?.value
                    let valid = state.alive && state.accepted && authorization == "DPoP \(state.accessToken)"
                    return .success(Self.response(valid ? 200 : 401, valid ? "{\"feed\":[]}" : "{\"error\":\"ExpiredToken\"}"))
                }
                guard request.url.path == "/token" else {
                    state.violations.append("unexpected endpoint: \(request.url)")
                    return .failure(URLError(.badURL))
                }
                guard Self.hasNonce(request) else {
                    state.challenges += 1
                    return .success(Self.response(400, "{\"error\":\"use_dpop_nonce\"}", headers: ["DPoP-Nonce": "sequence-nonce"]))
                }
                let body = String(data: request.body ?? Data(), encoding: .utf8) ?? ""
                var components = URLComponents()
                components.percentEncodedQuery = body
                let token = components.queryItems?.first { $0.name == "refresh_token" }?.value ?? "missing"
                if state.asleep || state.quitting { state.violations.append("token request during lifecycle hold") }
                if token.hasPrefix("rtk"), let generation = Int(token.dropFirst(3)),
                   generation < state.sessionStartGeneration {
                    state.earlierRequests += 1
                    if state.used.contains(token) && !state.excused.contains(token) {
                        state.violations.append("unexcused replay: \(token)")
                    }
                    return .success(Self.response(400, "{\"error\":\"invalid_grant\",\"error_description\":\"Invalid refresh token\"}"))
                }
                state.tokenRequests += 1
                if state.pending.contains(where: { $0.session == state.session }) { state.violations.append("overlapping token requests") }
                if state.used.contains(token) {
                    if !state.excused.contains(token) { state.violations.append("unexcused replay: \(token)") }
                    state.alive = false
                    state.replayed = true
                    return .success(Self.response(400, "{\"error\":\"invalid_grant\",\"error_description\":\"Refresh token replayed\"}"))
                }
                guard state.alive, token == state.refreshToken else {
                    state.alive = false
                    return .success(Self.response(400, "{\"error\":\"invalid_grant\",\"error_description\":\"Invalid refresh token\"}"))
                }
                state.used.insert(token)
                state.generation += 1
                state.accepted = true
                let answer = Self.response(200, """
                {"access_token":"\(state.accessToken)","refresh_token":"\(state.refreshToken)","token_type":"DPoP","sub":"did:plc:sequence"}
                """)
                state.pending.append(Pending(process: process, session: state.session, token: token, continuation: continuation, answer: answer))
                return nil
            }
            if let immediate { continuation.resume(with: immediate) }
        }
    }

    private static func hasNonce(_ request: HTTPRequest) -> Bool {
        guard let proof = request.headers.first(where: { $0.key.lowercased() == "dpop" })?.value else { return false }
        let parts = proof.split(separator: ".")
        guard parts.count == 3 else { return false }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return json["nonce"] as? String == "sequence-nonce"
    }

    func resolve(lost: Bool, process: Int? = nil) {
        let ready: [Pending] = lock.withLock {
            let ready = state.pending.filter { process == nil || $0.process == process }
            state.pending.removeAll { process == nil || $0.process == process }
            if lost { state.excused.formUnion(ready.map(\.token)) }
            return ready
        }
        for request in ready {
            if lost { request.continuation.resume(throwing: URLError(.networkConnectionLost)) }
            else { request.continuation.resume(returning: request.answer) }
        }
    }

    func kill(process: Int) {
        lock.withLock { _ = deadProcesses.insert(process) }
        resolve(lost: true, process: process)
    }
}

// The same lock covers death and writes, so a dead launch cannot overwrite a new launch.
final class RenewalProcessStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var dead = false
    private let shared: RenewalSequenceStorage
    init(_ shared: RenewalSequenceStorage) { self.shared = shared }
    func kill() { lock.withLock { dead = true } }
    func checkAlive() throws {
        try lock.withLock { if dead { throw URLError(.cancelled) } }
    }
    func set(_ data: Data, for key: String) throws {
        try lock.withLock { if !dead { try shared.set(data, for: key) } }
    }
    func data(for key: String) throws -> Data? {
        try lock.withLock {
            if dead { throw URLError(.cancelled) }
            return try shared.data(for: key)
        }
    }
    func remove(for key: String) throws {
        try lock.withLock { if !dead { try shared.remove(for: key) } }
    }
}

struct RenewalProcessHTTP: HTTPClient {
    let server: RenewalAuthServer
    let storage: RenewalProcessStorage
    let id: Int
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        try storage.checkAlive()
        let answer = try await server.send(request, process: id)
        try storage.checkAlive()
        return answer
    }
}

final class RenewalAppProcess: @unchecked Sendable {
    struct Job: Sendable {
        let id: Int
        let session: Int
        let timeline: Bool
        var result: Result<Void, Error>?
    }
    let manager: AccountManager
    let clock = RenewalSequenceClock()
    let storage: RenewalProcessStorage
    let http: RenewalProcessHTTP
    let id: Int
    private let lock = NSLock()
    private var jobs: [Job] = []
    private var tasks: [Task<Void, Never>] = []
    static let issuer = URL(string: "https://sequence.example")!
    static let initialKey = P256.Signing.PrivateKey().rawRepresentation

    init(id: Int, server: RenewalAuthServer, shared: RenewalSequenceStorage, events: SessionEventRecorder) {
        self.id = id
        storage = RenewalProcessStorage(shared)
        http = RenewalProcessHTTP(server: server, storage: storage, id: id)
        manager = AccountManager(store: AccountStore(storage: storage), wait: clock.wait, onEvent: { events.record($0) })
    }

    func snapshot() -> [Job] { lock.withLock { jobs } }

    @discardableResult
    func start(timeline: Bool, report: Bool = true) throws -> Int {
        let account = try XCTUnwrap(manager.account(did: "did:plc:sequence"))
        let token = try XCTUnwrap(account.refreshToken)
        let session = http.server.read().session
        let job = lock.withLock {
            let id = jobs.count
            jobs.append(Job(id: id, session: session, timeline: timeline))
            return id
        }
        let task = Task { [self] in
            let result: Result<Void, Error>
            do {
                let key = try P256.Signing.PrivateKey(rawRepresentation: account.dpopPrivateKeyRaw)
                let sender = DPoPRequestSender(http: http,
                    proofBuilder: DPoPProofBuilder(crypto: CryptoKitDPoPProvider(privateKey: key)))
                let resolver = OAuthMetadataResolver(http: http)
                let refreshed: TokenResponse?
                if timeline {
                    let service = TimelineService(sender: sender, metadataResolver: resolver, config: .yoruMimizuku, refreshGate: manager.refreshGate)
                    refreshed = try await service.getTimeline(pds: account.pds, issuer: Self.issuer,
                        accessToken: account.accessToken, refreshToken: token).refreshed
                } else {
                    refreshed = try await SessionRefresher(sender: sender, metadataResolver: resolver,
                        config: .yoruMimizuku, refreshGate: manager.refreshGate).refresh(issuer: Self.issuer, refreshToken: token)
                }
                if let refreshed, report {
                    try manager.updateTokens(did: account.did, session: account.dpopPrivateKeyRaw,
                        accessToken: refreshed.accessToken, refreshToken: refreshed.refreshToken, scope: refreshed.scope)
                }
                result = .success(())
            } catch { result = .failure(error) }
            lock.withLock { jobs[job].result = result }
        }
        lock.withLock { tasks.append(task) }
        return job
    }

    func kill(server: RenewalAuthServer) {
        manager.unsavedRenewals.logOut("did:plc:sequence")
        clock.finish()
        storage.kill()
        server.kill(process: id)
        manager.refreshGate.release(.sleep)
        manager.refreshGate.release(.quit)
        manager.refreshGate.release(.background)
        lock.withLock { for task in tasks { task.cancel() } }
    }
}

final class RenewalSequenceStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private var failing = false
    var refusesRemoval = false
    private(set) var records: [String] = []
    var writtenTokens: [String] { lock.withLock { records } }
    var fails: Bool { lock.withLock { failing } }
    func fail(_ value: Bool) { lock.withLock { failing = value } }
    func set(_ data: Data, for key: String) throws {
        try lock.withLock {
            if failing { throw URLError(.cannotWriteToFile) }
            items[key] = data
            if key.hasPrefix("account."), let record = try? JSONDecoder().decode(PersistedAccount.self, from: data),
               let token = record.refreshToken { records.append(token) }
        }
    }
    func data(for key: String) throws -> Data? { lock.withLock { items[key] } }
    func remove(for key: String) throws {
        try lock.withLock {
            if refusesRemoval { throw URLError(.cannotRemoveFile) }
            items.removeValue(forKey: key)
        }
    }
}

final class RenewalSequenceClock: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var ended = false
    var waiting: Bool { lock.withLock { continuation != nil } }
    func wait(_ duration: Duration) async {
        XCTAssertEqual(duration, .seconds(30))
        await withCheckedContinuation { next in
            let done = lock.withLock {
                if ended { return true }
                continuation = next
                return false
            }
            if done { next.resume() }
        }
    }
    func fire() {
        let next = lock.withLock { let next = continuation; continuation = nil; return next }
        next?.resume()
    }
    func finish() { lock.withLock { ended = true }; fire() }
}
