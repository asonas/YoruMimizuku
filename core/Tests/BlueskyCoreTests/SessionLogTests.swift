#if os(macOS)
import XCTest
import OSLog
import BlueskyCore
import PlatformApple

final class SessionLogTests: XCTestCase {
    @MainActor func testRealSessionFlowsWriteOnlyExactPublicMessages() async throws {
        // The log dates an entry about 10 ms before Date().
        let began = Date().addingTimeInterval(-1)
        let now = Date(timeIntervalSince1970: 2000000)
        let access = "SECRET_ACCESS_TOKEN"
        let refresh = "SECRET_REFRESH_TOKEN"
        let next = "SECRET_NEXT_REFRESH_TOKEN"
        let did = "did:plc:log-secret"
        let handle = "secret-handle.example"
        let key = "SECRET_PRIVATE_KEY"
        let unknown = "unknown \(refresh) \(did) \(handle)"
        let cases: [(String, SessionEndReason)] = [
            ("Session expired", .sessionExpired),
            ("Refresh token expired", .refreshTokenExpired),
            ("Refresh token replayed", .refreshTokenReplayed),
            ("Invalid refresh token", .invalidRefreshToken),
            (unknown, .other)
        ]
        let tokenData = try JSONSerialization.data(withJSONObject: [
            "access_token": access, "token_type": "DPoP", "refresh_token": refresh, "sub": did
        ])
        let tokens = try JSONDecoder().decode(TokenResponse.self, from: tokenData)
        let login = OAuthLoginResult(did: did, pds: URL(string: "https://pds.example")!,
                                     authorizationServerIssuer: "https://bsky.social", tokens: tokens)
        let metadata = HTTPResponse(statusCode: 200, body: Data(#"{"issuer":"https://bsky.social","authorization_endpoint":"https://bsky.social/oauth/authorize","token_endpoint":"https://bsky.social/oauth/token"}"#.utf8))
        var expected: [String] = []
        for (description, reason) in cases {
            let store = AccountStore(storage: SessionEventStorage())
            let manager = AccountManager(store: store, now: { now }, onEvent: SessionLog.record)
            var account = try manager.add(loginResult: login, handle: handle, dpopPrivateKeyRaw: Data(key.utf8))
            account.signedInAt = reason == .other ? nil : now.addingTimeInterval(-6 * 86400 - 23 * 3600)
            try store.save(account)
            let denied = HTTPResponse(statusCode: 400, body: try JSONSerialization.data(withJSONObject: [
                "error": "invalid_grant", "error_description": description
            ]))
            let http = SequencedHTTPClient([metadata, denied])
            let refresher = Self.refresher(http: http, gate: manager.refreshGate)
            do {
                _ = try await refresher.refresh(issuer: URL(string: login.authorizationServerIssuer)!, refreshToken: refresh)
                XCTFail("Expected refusal")
            } catch {
                XCTAssertEqual(SessionExpiry.reason(for: error), reason)
            }
            XCTAssertEqual(http.sentRequests.filter { $0.url.path == "/oauth/token" }.count, 1)
            let days = reason == .other ? "unknown" : "6"
            expected.append("Session ended: \(reason.rawValue), days since sign-in: \(days)")
        }

        let storage = SessionEventStorage()
        let accounts = GuardedAccounts(storage: storage)
        defer { withExtendedLifetime(accounts) {} }
        let manager = accounts.manager
        try manager.add(loginResult: login, handle: handle, dpopPrivateKeyRaw: Data(key.utf8))
        storage.failWrites()
        let issued = HTTPResponse(statusCode: 200, body: try JSONSerialization.data(withJSONObject: [
            "access_token": access, "token_type": "DPoP", "refresh_token": next, "sub": did
        ]))
        let http = SequencedHTTPClient([metadata, issued])
        let result = try await Self.refresher(http: http, gate: manager.refreshGate)
            .refresh(issuer: URL(string: login.authorizationServerIssuer)!, refreshToken: refresh)
        XCTAssertEqual(result.refreshToken, next)
        expected.append("Renewed session could not be saved")
        storage.allowWrites()
        XCTAssertTrue(manager.unsavedRenewals.retry(upTo: 5))
        expected.append("Renewed session saved after an earlier failure")

        let predicate = NSPredicate(format: "subsystem == %@ AND category == %@", PerfSignpost.subsystem, "Session")
        let deadline = Date().addingTimeInterval(3)
        var messages: [String] = []
        repeat {
            // A store is a snapshot; reopen it while waiting for log delivery.
            let logStore = try OSLogStore(scope: .currentProcessIdentifier)
            messages = try logStore.getEntries(at: logStore.position(date: began), matching: predicate)
                .compactMap { $0 as? OSLogEntryLog }
                .filter { $0.date >= began }
                .map(\.composedMessage)
            if messages.count >= expected.count { break }
            try await Task.sleep(for: .milliseconds(50))
        } while Date() < deadline
        XCTAssertEqual(messages.sorted(), expected.sorted())
        for message in messages {
            for secret in [access, refresh, next, did, handle, key, "<private>"] + cases.map(\.0) {
                XCTAssertFalse(message.contains(secret))
            }
        }
    }

    private static func refresher(http: HTTPClient, gate: RefreshGate) -> SessionRefresher {
        SessionRefresher(
            sender: DPoPRequestSender(http: http, proofBuilder: DPoPProofBuilder(crypto: FakeDPoPCryptoProvider())),
            metadataResolver: OAuthMetadataResolver(http: http), config: .yoruMimizuku, refreshGate: gate
        )
    }
}
#endif
