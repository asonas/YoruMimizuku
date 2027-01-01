import XCTest
import BlueskyCore
@testable import YoruMimizukuKit

final class LinkCardTests: XCTestCase {
    private let url = URL(string: "https://example.com/post")!

    func testKeepsShortTextAndClipsAt500Characters() {
        let markedLetter = "e" + String(repeating: "\u{0301}", count: 7)
        for text in ["", "A short title", String(repeating: "a", count: 500),
                     String(repeating: "a", count: 501), String(repeating: markedLetter, count: 500)] {
            let card = LinkCard(url: url, title: text, description: text)
            XCTAssertEqual(card.title, String(text.prefix(500)))
            XCTAssertEqual(card.description, String(text.prefix(500)))
        }
    }

    func testMegabyteOfFlagsThroughBothSources() throws {
        let text = String(repeating: "\u{1F1EF}", count: 250_000)
        let expected = String(repeating: "\u{1F1EF}\u{1F1EF}", count: 500)
        let titleHTML = "<meta property=\"og:title\" content=\"\(text)\">"
        let descriptionHTML = "<meta property=\"og:title\" content=\"Short title\"><meta property=\"og:description\" content=\"\(text)\">"
        let ogpTitle = try XCTUnwrap(OGP.parse(html: titleHTML, url: url))
        let ogpDescription = try XCTUnwrap(OGP.parse(html: descriptionHTML, url: url))
        XCTAssertEqual(ogpTitle.title, expected)
        XCTAssertEqual(ogpDescription.title, "Short title")
        XCTAssertEqual(ogpDescription.description, expected)
        let external = try XCTUnwrap(LinkCard(EmbedExternal(
            uri: url.absoluteString, title: text, description: text, thumb: nil)))
        XCTAssertEqual(external.title, expected)
        XCTAssertEqual(external.description, expected)
    }

    func testClipsOnlyBetweenCharacters() {
        let cases = [
            ("\u{1F1EF}\u{1F1EF}", 500),
            ("\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}", 500),
            ("e" + String(repeating: "\u{0301}", count: 10), 363),
            ("\u{1100}\u{1161}\u{11A8}", 500),
            ("\r\n", 500),
        ]
        for (unit, units) in cases {
            let text = String(repeating: unit, count: 5_000)
            let expected = String(repeating: unit, count: units)
            let card = LinkCard(url: url, title: text, description: text)
            XCTAssertEqual(card.title, expected)
            XCTAssertEqual(card.description, expected)
        }
    }

    func testLeavesOutSingleCharacterBeyondScalarLimit() {
        let text = "xe" + String(repeating: "\u{0301}", count: 500_000)
        let card = LinkCard(url: url, title: text, description: text)
        XCTAssertEqual(card.title, "x")
        XCTAssertEqual(card.description, "x")
    }
}
