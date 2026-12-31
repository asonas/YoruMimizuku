import XCTest
@testable import BlueskyCore

final class ProfileServiceTests: XCTestCase {
    private let pds = URL(string: "https://pds.example")!
    private let issuer = URL(string: "https://bsky.social")!

    /// Trimmed `app.bsky.actor.getProfile` response (a profileViewDetailed).
    private static let body = Data(##"""
    {
      "did": "did:plc:me",
      "handle": "me.bsky.social",
      "displayName": "Me",
      "avatar": "https://cdn.example/me.jpg",
      "description": "hello",
      "followersCount": 10,
      "followsCount": 20,
      "postsCount": 30
    }
    """##.utf8)

    private func makeService(http: HTTPClient) -> ProfileService {
        let sender = DPoPRequestSender(http: http, proofBuilder: DPoPProofBuilder(crypto: FakeDPoPCryptoProvider()))
        return ProfileService(sender: sender, metadataResolver: OAuthMetadataResolver(http: http), config: .yoruMimizuku)
    }

    func testGetProfileSendsAuthorizedGetWithActorAndDecodes() async throws {
        let http = FakeHTTPClient(response: HTTPResponse(statusCode: 200, body: Self.body))
        let service = makeService(http: http)

        let result = try await service.getProfile(
            pds: pds, issuer: issuer, accessToken: "atk", refreshToken: "rtk", actor: "did:plc:me"
        )

        XCTAssertNil(result.refreshed)
        XCTAssertEqual(result.response.handle, "me.bsky.social")
        XCTAssertEqual(result.response.avatar, "https://cdn.example/me.jpg")
        XCTAssertEqual(result.response.description, "hello")
        XCTAssertEqual(result.response.followersCount, 10)
        XCTAssertEqual(result.response.followsCount, 20)
        XCTAssertEqual(result.response.postsCount, 30)

        let sent = try XCTUnwrap(http.sentRequests.last)
        XCTAssertEqual(sent.method, .get)
        XCTAssertTrue(
            sent.url.absoluteString.hasPrefix("https://pds.example/xrpc/app.bsky.actor.getProfile"),
            "unexpected url: \(sent.url.absoluteString)"
        )
        XCTAssertEqual(sent.url.query?.contains("actor=did:plc:me"), true)
        XCTAssertEqual(sent.headers["Authorization"], "DPoP atk")
    }

    func testGetProfileRefreshesOnUnauthorizedAndRetries() async throws {
        let unauthorized = HTTPResponse(statusCode: 401, body: Data(##"{"error":"invalid_token"}"##.utf8))
        let metadata = HTTPResponse(statusCode: 200, body: Data(##"""
        {
          "issuer": "https://bsky.social",
          "authorization_endpoint": "https://bsky.social/oauth/authorize",
          "token_endpoint": "https://bsky.social/oauth/token"
        }
        """##.utf8))
        let tokens = HTTPResponse(statusCode: 200, body: Data(##"""
        {"access_token":"atk2","token_type":"DPoP","refresh_token":"rtk2","sub":"did:plc:me"}
        """##.utf8))
        let profile = HTTPResponse(statusCode: 200, body: Self.body)
        let http = SequencedHTTPClient([unauthorized, metadata, tokens, profile])
        let service = makeService(http: http)

        let result = try await service.getProfile(
            pds: pds, issuer: issuer, accessToken: "old", refreshToken: "rtk", actor: "did:plc:me"
        )

        XCTAssertEqual(result.refreshed?.accessToken, "atk2")
        XCTAssertEqual(result.response.handle, "me.bsky.social")
        XCTAssertEqual(http.sentRequests.last?.headers["Authorization"], "DPoP atk2")
    }

    /// The counts are optional in the lexicon; a missing one stays nil so the
    /// app can show it as unknown rather than as zero.
    func testGetProfileLeavesMissingCountsNil() async throws {
        let body = Data(##"{"did":"did:plc:me","handle":"me.bsky.social","followersCount":0}"##.utf8)
        let http = FakeHTTPClient(response: HTTPResponse(statusCode: 200, body: body))

        let result = try await makeService(http: http).getProfile(
            pds: pds, issuer: issuer, accessToken: "atk", refreshToken: nil, actor: "did:plc:me"
        )

        XCTAssertEqual(result.response.followersCount, 0)
        XCTAssertNil(result.response.followsCount)
        XCTAssertNil(result.response.postsCount)
        XCTAssertNil(result.response.description)
    }
}

extension ProfileServiceTests {
    func testProfileDistinguishesUnknownViewerFromNotFollowing() throws {
        func decode(_ extra: String) throws -> ProfileViewDetailed {
            try JSONDecoder().decode(ProfileViewDetailed.self, from: Data(
                "{\"did\":\"did:plc:person\",\"handle\":\"person.example\"\(extra)}".utf8
            ))
        }
        XCTAssertNil(try decode("").viewer)
        XCTAssertEqual(try decode(",\"viewer\":{}").viewer, ProfileViewerState())
        XCTAssertEqual(try decode(",\"viewer\":{\"following\":\"at://did:plc:viewer/app.bsky.graph.follow/old\"}")
            .viewer?.following, "at://did:plc:viewer/app.bsky.graph.follow/old")
    }
}
