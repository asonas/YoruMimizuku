import AppKit
import XCTest
import CryptoKit
import BlueskyCore
import PlatformApple

private final class WakeMemoryStorage: SecureStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func set(_ data: Data, for key: String) { lock.withLock { values[key] = data } }
    func data(for key: String) -> Data? { lock.withLock { values[key] } }
    func remove(for key: String) { lock.withLock { _ = values.removeValue(forKey: key) } }
}

private actor WakeServer: HTTPClient {
    private(set) var tokenRequests = 0
    private var offline = false
    let oldRequest = XCTestExpectation(description: "old access token requested")

    func setOffline(_ value: Bool) { offline = value }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        if request.url.path == "/.well-known/oauth-authorization-server" {
            if offline { throw URLError(.notConnectedToInternet) }
            return HTTPResponse(statusCode: 200, body: Data(#"{"issuer":"https://issuer.example","authorization_endpoint":"https://issuer.example/authorize","token_endpoint":"https://issuer.example/token"}"#.utf8))
        }
        if request.url.path == "/token" {
            tokenRequests += 1
            return HTTPResponse(statusCode: 200, body: Data(#"{"access_token":"new-access","token_type":"DPoP","refresh_token":"new-refresh","sub":"did:plc:wake"}"#.utf8))
        }
        if request.url.path == "/xrpc/app.bsky.feed.getTimeline" {
            if request.headers["Authorization"] == "DPoP old-access" {
                oldRequest.fulfill()
                return HTTPResponse(statusCode: 401)
            }
            if request.headers["Authorization"] == "DPoP new-access" {
                return HTTPResponse(statusCode: 200, body: Data(#"{"feed":[]}"#.utf8))
            }
        }
        return HTTPResponse(statusCode: 404)
    }
}

/// The timeout also bounds a regression that leaves callers held forever.
private final class WakeCompletion: @unchecked Sendable {
    private let condition = NSCondition()
    private var done = false

    func signal() { condition.withLock { done = true; condition.broadcast() } }

    func wait() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let deadline = Date().addingTimeInterval(2)
                let completed = self.condition.withLock {
                    while !self.done {
                        if !self.condition.wait(until: deadline) { return self.done }
                    }
                    return true
                }
                continuation.resume(returning: completed)
            }
        }
    }
}

private extension Task where Success == Void, Failure == Error {
    func wakeValue() async throws {
        let completion = WakeCompletion()
        Task<Void, Never>.detached { _ = await self.result; completion.signal() }
        guard await completion.wait() else { throw URLError(.timedOut) }
        try await value
    }
}

@MainActor
private final class WakeWindows {
    var tasks: [Task<Void, Error>] = []
}

@MainActor
final class SessionWakeTests: XCTestCase {
    private func manager() throws -> AccountManager {
        let store = AccountStore(storage: WakeMemoryStorage())
        try store.save(PersistedAccount(
            did: "did:plc:wake", handle: "wake.example", pds: URL(string: "https://pds.example")!,
            issuer: "https://issuer.example", accessToken: "old-access", refreshToken: "old-refresh", scope: nil,
            dpopPrivateKeyRaw: P256.Signing.PrivateKey().rawRepresentation
        ))
        try store.setCurrent(did: "did:plc:wake")
        return AccountManager(store: store)
    }

    private func context(_ manager: AccountManager, _ server: WakeServer) throws -> LiveServiceContext {
        try LiveServiceContext(accountManager: manager, config: .yoruMimizuku, accountDID: "did:plc:wake", http: server)
    }

    private func timeline(_ context: LiveServiceContext) -> Task<Void, Error> {
        Task {
            let result = try await TimelineService(
                sender: context.sender, metadataResolver: context.metadataResolver,
                config: context.config, refreshGate: context.refreshGate
            ).getTimeline(pds: context.account.pds, issuer: context.issuer,
                          accessToken: context.account.accessToken, refreshToken: context.account.refreshToken)
            XCTAssertTrue(result.response.feed.isEmpty)
            try context.persist(result.refreshed)
        }
    }

    private func observeWindows(app: NotificationCenter, manager: AccountManager,
                                server: WakeServer, windows: WakeWindows) -> [NSObjectProtocol] {
        (0..<2).map { _ in
            app.addObserver(forName: SessionGuard.didWake, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated {
                    let snapshot = Result {
                        try LiveServiceContext(accountManager: manager, config: .yoruMimizuku,
                                               accountDID: "did:plc:wake", http: server)
                    }
                    windows.tasks.append(Task {
                        let context = try snapshot.get()
                        try await context.refreshSession()
                    })
                }
            }
        }
    }

    func testTwoWakeWindowsAndPendingTimelineShareOneSavedRenewal() async throws {
        let manager = try manager()
        let server = WakeServer()
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: manager.refreshGate, workspace: workspace, app: app)
        let windows = WakeWindows()
        let observers = observeWindows(app: app, manager: manager, server: server, windows: windows)
        defer { for observer in observers { app.removeObserver(observer) } }
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        let pending = timeline(try context(manager, server))
        await fulfillment(of: [server.oldRequest], timeout: 2)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(windows.tasks.count, 2)
        try await pending.wakeValue()
        for task in windows.tasks { try await task.wakeValue() }
        let calls = await server.tokenRequests
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(try manager.current()?.refreshToken, "new-refresh")
        withExtendedLifetime(guarder) {}
    }

    func testOfflineWakeSendsNoTokenAndLaterTimelineRenewsOnce() async throws {
        let manager = try manager()
        let server = WakeServer()
        await server.setOffline(true)
        let workspace = NotificationCenter()
        let app = NotificationCenter()
        let guarder = SessionGuard(gate: manager.refreshGate, workspace: workspace, app: app)
        let windows = WakeWindows()
        let observers = observeWindows(app: app, manager: manager, server: server, windows: windows)
        defer { for observer in observers { app.removeObserver(observer) } }
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(windows.tasks.count, 2)
        for task in windows.tasks {
            do {
                try await task.wakeValue()
                XCTFail("offline metadata must fail")
            } catch let error as URLError {
                XCTAssertEqual(error.code, .notConnectedToInternet)
            }
        }
        let offlineCalls = await server.tokenRequests
        XCTAssertEqual(offlineCalls, 0)
        XCTAssertEqual(try manager.current()?.refreshToken, "old-refresh")
        await server.setOffline(false)
        try await timeline(try context(manager, server)).wakeValue()
        let calls = await server.tokenRequests
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(try manager.current()?.refreshToken, "new-refresh")
        withExtendedLifetime(guarder) {}
    }
}
