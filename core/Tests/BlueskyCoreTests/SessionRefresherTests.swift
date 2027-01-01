import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import BlueskyCore

final class SessionRefresherTests: XCTestCase {
    func testRenewalRequiresNetworkMetadataEvenWhenCachedMetadataIsFresh() async throws {
        let issuer = URL(string: "https://127.0.0.1:1")!
        let url = issuer.appendingPathComponent(".well-known/oauth-authorization-server")
        let cache = URLCache(memoryCapacity: 1_048_576, diskCapacity: 0, diskPath: nil)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = cache
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 3
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel(); cache.removeAllCachedResponses() }
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT: 0)
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Cache-Control": "max-age=300", "Date": date.string(from: Date()),
                           "Content-Type": "application/json"]))
        let body = Data(#"{"issuer":"https://127.0.0.1:1","authorization_endpoint":"https://127.0.0.1:1/oauth/authorize","token_endpoint":"https://127.0.0.1:1/oauth/token"}"#.utf8)
        let cachedRequest = URLRequest(url: url)
        cache.storeCachedResponse(CachedURLResponse(response: response, data: body, storagePolicy: .allowedInMemoryOnly),
                                  for: cachedRequest)
        let deadline = Date().addingTimeInterval(2)
        while cache.cachedResponse(for: cachedRequest) == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(cache.cachedResponse(for: cachedRequest))
        let http = MetadataRecordingClient(base: URLSessionHTTPClient(session: session))
        let cached = try await http.send(HTTPRequest(url: url, method: .get))
        XCTAssertEqual(cached.statusCode, 200)
        XCTAssertEqual(cached.body, body)
        http.reset()
        do {
            _ = try await makeRefresher(http: http).refresh(issuer: issuer, refreshToken: "old")
            XCTFail("Expected metadata network failure")
        } catch is URLError {
        } catch {
            XCTFail("Expected URLError, got \(error)")
        }
        let requests = http.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.method, .get)
        XCTAssertEqual(requests.first?.url, url)
        XCTAssertFalse(requests.contains { $0.method == .post })
    }

    private let issuer = URL(string: "https://bsky.social")!

    private static let metadata = HTTPResponse(statusCode: 200, body: Data(##"""
    {
      "issuer": "https://bsky.social",
      "authorization_endpoint": "https://bsky.social/oauth/authorize",
      "token_endpoint": "https://bsky.social/oauth/token"
    }
    """##.utf8))

    private func makeRefresher(http: HTTPClient, gate: RefreshGate = RefreshGate()) -> SessionRefresher {
        let sender = DPoPRequestSender(http: http, proofBuilder: DPoPProofBuilder(crypto: FakeDPoPCryptoProvider()))
        return SessionRefresher(
            sender: sender,
            metadataResolver: OAuthMetadataResolver(http: http),
            config: .yoruMimizuku,
            refreshGate: gate
        )
    }

    func testRefreshReturnsNewTokensAndSendsRefreshGrant() async throws {
        let tokens = HTTPResponse(statusCode: 200, body: Data(##"""
        {"access_token":"atk2","token_type":"DPoP","refresh_token":"rtk2","expires_in":3600,"sub":"did:plc:alice"}
        """##.utf8))
        let http = SequencedHTTPClient([Self.metadata, tokens])
        let refresher = makeRefresher(http: http)

        let result = try await refresher.refresh(issuer: issuer, refreshToken: "rtk")

        XCTAssertEqual(result.accessToken, "atk2")
        XCTAssertEqual(result.refreshToken, "rtk2")
        let tokenReq = try XCTUnwrap(http.sentRequests.last)
        XCTAssertEqual(tokenReq.url.absoluteString, "https://bsky.social/oauth/token")
        let body = String(data: tokenReq.body ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("grant_type=refresh_token"), "body: \(body)")
        XCTAssertTrue(body.contains("refresh_token=rtk"), "body: \(body)")
    }

    func testRefreshSurfacesInvalidGrantSoSessionExpiryCanCatchIt() async throws {
        let denied = HTTPResponse(statusCode: 400, body: Data(##"{"error":"invalid_grant"}"##.utf8))
        let http = SequencedHTTPClient([Self.metadata, denied])
        let refresher = makeRefresher(http: http)

        do {
            _ = try await refresher.refresh(issuer: issuer, refreshToken: "dead")
            XCTFail("expected invalid_grant to throw")
        } catch let error as OAuthError {
            guard case .tokenRequestFailed(400, "invalid_grant", _) = error else {
                return XCTFail("unexpected error: \(error)")
            }
            XCTAssertTrue(SessionExpiry.reportIfExpired(error), "SessionExpiry must recognize this as expired")
        }
    }

    func testConcurrentRefreshesOnSameTokenCoalesceThroughGate() async throws {
        let tokens = HTTPResponse(statusCode: 200, body: Data(##"""
        {"access_token":"atk2","token_type":"DPoP","refresh_token":"rtk2","sub":"did:plc:alice"}
        """##.utf8))
        // Two metadata+token pairs are queued, but a coalesced refresh must consume
        // only the first pair (one token-endpoint call), leaving the rest unused.
        let http = SequencedHTTPClient([Self.metadata, tokens, Self.metadata, tokens])
        let gate = RefreshGate()
        let refresher = makeRefresher(http: http, gate: gate)
        let issuer = self.issuer

        async let a = refresher.refresh(issuer: issuer, refreshToken: "rtk")
        async let b = refresher.refresh(issuer: issuer, refreshToken: "rtk")
        let first = try await a
        let second = try await b

        XCTAssertEqual(first.accessToken, "atk2")
        XCTAssertEqual(second.accessToken, "atk2")
        let tokenCalls = http.sentRequests.filter { $0.url.absoluteString == "https://bsky.social/oauth/token" }
        XCTAssertEqual(tokenCalls.count, 1, "the single-use refresh token must be consumed once")
    }
}

private final class MetadataRecordingClient: HTTPClient, @unchecked Sendable {
    private let base: any HTTPClient
    private let lock = NSLock()
    private var recorded: [HTTPRequest] = []
    var requests: [HTTPRequest] { lock.withLock { recorded } }

    init(base: any HTTPClient) { self.base = base }
    func reset() { lock.withLock { recorded.removeAll() } }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.withLock { recorded.append(request) }
        return try await base.send(request)
    }
}
