import XCTest
@testable import BlueskyCore

final class PersistedAccountTests: XCTestCase {
    // The 2.6.0 format: this copy must not follow later changes to PersistedAccount.
    private struct Account260: Codable, Equatable {
        var did: String
        var handle: String?
        var pds: URL
        var issuer: String
        var accessToken: String
        var refreshToken: String?
        var scope: String?
        var dpopPrivateKeyRaw: Data
    }

    private let legacyJSON = #"{"did":"did:plc:abc","handle":"alice.example","pds":"https://pds.example","issuer":"https://bsky.social","accessToken":"atk","refreshToken":"rtk","scope":"atproto","dpopPrivateKeyRaw":"AQID"}"#

    func testLiteral260RecordHasNoSignInDate() throws {
        let account = try JSONDecoder().decode(PersistedAccount.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(account.signedInAt)
        XCTAssertEqual(account.did, "did:plc:abc")
        XCTAssertEqual(account.handle, "alice.example")
    }

    func testCurrentRecordRoundTripsThrough260WithEqualFields() throws {
        var current = sample()
        current.signedInAt = Date(timeIntervalSince1970: 123456)
        let old = try JSONDecoder().decode(Account260.self, from: JSONEncoder().encode(current))
        let expected = try JSONDecoder().decode(Account260.self, from: JSONEncoder().encode(sample()))
        XCTAssertEqual(old, expected)
        let returned = try JSONDecoder().decode(PersistedAccount.self, from: JSONEncoder().encode(old))
        current.signedInAt = nil
        XCTAssertEqual(returned, current)
    }

    func testAccountStoreAndIndexRoundTripThrough260() throws {
        let storage = InMemorySecureStorage()
        let store = AccountStore(storage: storage)
        var account = try JSONDecoder().decode(PersistedAccount.self, from: Data(legacyJSON.utf8))
        account.signedInAt = Date(timeIntervalSince1970: 123456)
        try store.save(account)
        try store.setCurrent(did: account.did)
        let data = try XCTUnwrap(storage.data(for: "account.\(account.did)"))
        let old = try JSONDecoder().decode(Account260.self, from: data)
        let expected = try JSONDecoder().decode(Account260.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(old, expected)
        try storage.set(JSONEncoder().encode(old), for: "account.\(account.did)")
        account.signedInAt = nil
        XCTAssertEqual(try store.account(did: account.did), account)
        XCTAssertEqual(try store.index(), AccountsIndex(dids: [account.did], currentDID: account.did))
    }

    private func sample() -> PersistedAccount {
        PersistedAccount(
            did: "did:plc:abc",
            handle: "alice.bsky.social",
            pds: URL(string: "https://pds.example")!,
            issuer: "https://bsky.social",
            accessToken: "atk",
            refreshToken: "rtk",
            scope: "atproto transition:generic",
            dpopPrivateKeyRaw: Data([0x01, 0x02, 0x03])
        )
    }

    func testRoundTripsThroughJSON() throws {
        let account = sample()
        let data = try JSONEncoder().encode(account)
        let decoded = try JSONDecoder().decode(PersistedAccount.self, from: data)
        XCTAssertEqual(decoded, account)
    }

    func testFromLoginResultCopiesFieldsAndKey() throws {
        let tokensJSON = ##"{"access_token":"atk","token_type":"DPoP","refresh_token":"rtk","scope":"atproto","sub":"did:plc:xyz"}"##
        let tokens = try JSONDecoder().decode(TokenResponse.self, from: Data(tokensJSON.utf8))
        let login = OAuthLoginResult(
            did: "did:plc:xyz",
            pds: URL(string: "https://pds.example")!,
            authorizationServerIssuer: "https://bsky.social",
            tokens: tokens
        )
        let account = PersistedAccount(
            loginResult: login,
            handle: "bob.bsky.social",
            dpopPrivateKeyRaw: Data([0xAA])
        )
        XCTAssertEqual(account.did, "did:plc:xyz")
        XCTAssertEqual(account.handle, "bob.bsky.social")
        XCTAssertEqual(account.pds, URL(string: "https://pds.example")!)
        XCTAssertEqual(account.issuer, "https://bsky.social")
        XCTAssertEqual(account.accessToken, "atk")
        XCTAssertEqual(account.refreshToken, "rtk")
        XCTAssertEqual(account.scope, "atproto")
        XCTAssertEqual(account.dpopPrivateKeyRaw, Data([0xAA]))
    }

    func testAccountsIndexRoundTripsThroughJSON() throws {
        let index = AccountsIndex(dids: ["did:plc:a", "did:plc:b"], currentDID: "did:plc:b")
        let data = try JSONEncoder().encode(index)
        XCTAssertEqual(try JSONDecoder().decode(AccountsIndex.self, from: data), index)
    }
}
