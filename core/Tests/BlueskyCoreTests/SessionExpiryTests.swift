import XCTest
@testable import BlueskyCore

final class SessionExpiryTests: XCTestCase {
    func testExactServerDescriptionsMapToAppReasons() {
        let cases: [(String?, SessionEndReason)] = [
            ("Session expired", .sessionExpired),
            ("Refresh token expired", .refreshTokenExpired),
            ("Refresh token replayed", .refreshTokenReplayed),
            ("Invalid refresh token", .invalidRefreshToken),
            ("session expired", .other), ("", .other), (nil, .other),
            ("prefix Session expired suffix", .other), ("did:plc:secret", .other),
            ("unrecognized", .other)
        ]
        for (description, expected) in cases {
            let error = OAuthError.tokenRequestFailed(status: 400, error: "invalid_grant", description: description)
            XCTAssertEqual(SessionExpiry.reason(for: error), expected)
        }
    }

    func testOtherErrorsAreNotSessionEndings() {
        XCTAssertNil(SessionExpiry.reason(for: OAuthError.tokenRequestFailed(status: 400, error: "invalid_request", description: "Session expired")))
        XCTAssertNil(SessionExpiry.reason(for: URLError(.notConnectedToInternet)))
    }

    func testUnknownInvalidGrantStillReportsExpiry() {
        XCTAssertTrue(SessionExpiry.reportIfExpired(OAuthError.tokenRequestFailed(status: 400, error: "invalid_grant", description: "unknown")))
    }

    func testErrorSummaryOmitsOAuthTextAndAccountDID() {
        XCTAssertEqual(ErrorSummary.text(for: OAuthError.tokenRequestFailed(status: 400, error: "invalid_grant", description: "secret")), "OAuthError")
        XCTAssertEqual(ErrorSummary.text(for: AccountError.unknownAccount("did:plc:secret")), "AccountError")
        XCTAssertEqual(ErrorSummary.text(for: XRPCError.requestFailed(status: 403, body: .init(error: "Forbidden", message: "secret"))), "HTTP 403 Forbidden")
    }
}
