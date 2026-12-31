import XCTest
import CryptoKit
import BlueskyCore
import YoruMimizukuKit

private final class FollowMemoryStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func set(_ data: Data, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        values[key] = data
    }

    func data(for key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return values[key]
    }

    func remove(for key: String) {
        lock.lock()
        defer { lock.unlock() }
        values.removeValue(forKey: key)
    }
}

private actor FollowServer: HTTPClient {
    private(set) var writes: [HTTPRequest] = []
    private(set) var records: [String: String] = [:]
    private var failsNextWrite = false
    private var holdsNextWrite = false
    private var held: CheckedContinuation<Void, Never>?
    private var waitID = UUID()
    private var heldID = UUID()
    private var arrived: CheckedContinuation<Void, Never>?
    private var serial = 0

    func failNextWrite() { failsNextWrite = true }
    func holdNextWrite() { holdsNextWrite = true }

    func waitForHeldWrite(file: StaticString = #filePath, line: UInt = #line) async {
        if held != nil { return }
        let id = UUID()
        waitID = id
        await withCheckedContinuation {
            arrived = $0
            Task {
                try? await Task.sleep(for: .seconds(5))
                guard waitID == id, let waiting = arrived else { return }
                arrived = nil
                XCTFail("Expected held server write did not arrive", file: file, line: line)
                waiting.resume()
            }
        }
    }

    func releaseWrite() {
        held?.resume()
        held = nil
    }

    func seedFollow() {
        records["at://did:plc:window/app.bsky.graph.follow/existing"] = "did:plc:person"
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let account: String
        switch (request.url.host, request.headers["Authorization"]) {
        case ("window.example", "DPoP window-token"): account = "did:plc:window"
        case ("current.example", "DPoP current-token"): account = "did:plc:current"
        default: return HTTPResponse(statusCode: 403)
        }
        if request.url.path.hasSuffix("app.bsky.actor.getProfile") {
            let uri = records.keys.sorted().first { $0.hasPrefix("at://\(account)/") }
            let viewer: [String: String] = uri.map { ["following": $0] } ?? [:]
            return try response([
                "did": "did:plc:person", "handle": "person.example", "viewer": viewer
            ])
        }
        writes.append(request)
        if holdsNextWrite {
            holdsNextWrite = false
            await withCheckedContinuation {
                held?.resume()
                held = $0
                let id = UUID()
                heldID = id
                Task {
                    try? await Task.sleep(for: .seconds(5))
                    guard heldID == id, held != nil else { return }
                    XCTFail("Held server write was not released")
                    releaseWrite()
                }
                arrived?.resume()
                arrived = nil
            }
        }
        if failsNextWrite {
            failsNextWrite = false
            return HTTPResponse(statusCode: 500)
        }
        let body = try XCTUnwrap(request.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        guard json["repo"] as? String == account,
              json["collection"] as? String == "app.bsky.graph.follow" else {
            return HTTPResponse(statusCode: 400)
        }
        if request.url.path.hasSuffix("com.atproto.repo.createRecord") {
            let record = try XCTUnwrap(json["record"] as? [String: String])
            guard record["$type"] == "app.bsky.graph.follow" else { return HTTPResponse(statusCode: 400) }
            serial += 1
            let uri = "at://\(account)/app.bsky.graph.follow/\(serial)"
            records[uri] = try XCTUnwrap(record["subject"])
            return try response(["uri": uri, "cid": "fakecid"])
        }
        if request.url.path.hasSuffix("com.atproto.repo.deleteRecord") {
            let rkey = try XCTUnwrap(json["rkey"] as? String)
            records.removeValue(forKey: "at://\(account)/app.bsky.graph.follow/\(rkey)")
            return HTTPResponse(statusCode: 200)
        }
        return HTTPResponse(statusCode: 404)
    }

    private func response(_ json: [String: Any]) throws -> HTTPResponse {
        HTTPResponse(statusCode: 200, body: try JSONSerialization.data(withJSONObject: json))
    }
}

@MainActor
final class ProfileFollowTests: XCTestCase {
    private func fixture(_ server: FollowServer) throws -> ProfileHeaderViewModel {
        let store = AccountStore(storage: FollowMemoryStorage())
        for name in ["window", "current"] {
            try store.save(PersistedAccount(
                did: "did:plc:\(name)", handle: "\(name).example",
                pds: URL(string: "https://\(name).example")!, issuer: "https://issuer.example",
                accessToken: "\(name)-token", refreshToken: nil, scope: nil,
                dpopPrivateKeyRaw: P256.Signing.PrivateKey().rawRepresentation
            ))
        }
        try store.setCurrent(did: "did:plc:current")
        let manager = AccountManager(store: store)
        return ProfileHeaderViewModel(
            loader: LiveAuthorProfileLoader(accountManager: manager, accountDID: "did:plc:window", http: server),
            actor: "person.example",
            follower: LiveAccountFollower(accountManager: manager, accountDID: "did:plc:window", http: server),
            viewerDID: "did:plc:window"
        )
    }

    func testFollowAndUnfollowWriteOnlyAsWindowAccount() async throws {
        let server = FollowServer()
        let vm = try fixture(server)
        await vm.load()
        XCTAssertEqual(vm.isFollowing, false)
        await vm.setFollowing(true)
        XCTAssertEqual(vm.isFollowing, true)
        let followed = await server.records
        XCTAssertEqual(followed.count, 1)
        XCTAssertEqual(followed.values.first, "did:plc:person")
        await vm.setFollowing(false)
        XCTAssertEqual(vm.isFollowing, false)
        let remaining = await server.records
        XCTAssertTrue(remaining.isEmpty)
        let writes = await server.writes
        XCTAssertEqual(writes.count, 2)
        for request in writes {
            XCTAssertEqual(request.url.host, "window.example")
            XCTAssertEqual(request.headers["Authorization"], "DPoP window-token")
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.body)) as? [String: Any])
            XCTAssertEqual(json["repo"] as? String, "did:plc:window")
        }
    }

    func testExistingFollowAppearsImmediatelyAfterLoad() async throws {
        let server = FollowServer()
        await server.seedFollow()
        let vm = try fixture(server)
        await vm.load()
        XCTAssertEqual(vm.isFollowing, true)
        await vm.setFollowing(false)
        let records = await server.records
        XCTAssertTrue(records.isEmpty)
    }

    func testServerErrorsRestoreButtonInBothDirections() async throws {
        let server = FollowServer()
        let vm = try fixture(server)
        await vm.load()
        await server.failNextWrite()
        await vm.setFollowing(true)
        XCTAssertEqual(vm.isFollowing, false)
        let failedRecords = await server.records
        XCTAssertTrue(failedRecords.isEmpty)
        await vm.setFollowing(true)
        await server.failNextWrite()
        await vm.setFollowing(false)
        XCTAssertEqual(vm.isFollowing, true)
        let records = await server.records
        XCTAssertEqual(records.count, 1)
        await vm.setFollowing(false)
        let retriedRecords = await server.records
        XCTAssertTrue(retriedRecords.isEmpty)
    }

    func testSecondPressWhileServerHoldsWriteCreatesOneRecord() async throws {
        let server = FollowServer()
        let vm = try fixture(server)
        await vm.load()
        await server.holdNextWrite()
        let first = Task { await vm.setFollowing(true) }
        await server.waitForHeldWrite()
        XCTAssertTrue(vm.isSendingFollow)
        XCTAssertEqual(vm.isFollowing, true)
        await vm.setFollowing(true)
        await vm.setFollowing(false)
        await server.releaseWrite()
        await first.value
        XCTAssertEqual(vm.isFollowing, true)
        let records = await server.records
        let writes = await server.writes
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(writes.count, 1)
    }

}
