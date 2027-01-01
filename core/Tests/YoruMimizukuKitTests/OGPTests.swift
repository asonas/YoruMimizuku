import XCTest
@testable import YoruMimizukuKit

final class OGPTests: XCTestCase {
    private let pageURL = URL(string: "https://example.com/blog/post")!

    func testParsesOpenGraphTags() {
        let html = """
        <html><head>
        <meta property="og:title" content="An Article">
        <meta property="og:description" content="Worth reading.">
        <meta property="og:image" content="https://cdn.example.com/hero.jpg">
        <title>fallback title</title>
        </head><body></body></html>
        """

        let card = OGP.parse(html: html, url: pageURL)

        XCTAssertEqual(card?.url, pageURL)
        XCTAssertEqual(card?.title, "An Article")
        XCTAssertEqual(card?.description, "Worth reading.")
        XCTAssertEqual(card?.thumbURL, URL(string: "https://cdn.example.com/hero.jpg"))
    }

    func testParsesReversedAttributeOrderAndSingleQuotes() {
        let html = """
        <meta content='Reversed' property='og:title'/>
        <meta content='https://cdn.example.com/i.png' property='og:image' />
        """

        let card = OGP.parse(html: html, url: pageURL)

        XCTAssertEqual(card?.title, "Reversed")
        XCTAssertEqual(card?.thumbURL, URL(string: "https://cdn.example.com/i.png"))
    }

    func testFallsBackToTitleTagAndMetaDescription() {
        let html = """
        <html><head>
        <title>Plain Title</title>
        <meta name="description" content="Plain description.">
        </head></html>
        """

        let card = OGP.parse(html: html, url: pageURL)

        XCTAssertEqual(card?.title, "Plain Title")
        XCTAssertEqual(card?.description, "Plain description.")
        XCTAssertNil(card?.thumbURL)
    }

    func testDecodesHTMLEntities() {
        let html = """
        <meta property="og:title" content="Q&amp;A &#x27;quoted&#x27; &lt;tag&gt; &#12354;">
        """

        let card = OGP.parse(html: html, url: pageURL)

        XCTAssertEqual(card?.title, "Q&A 'quoted' <tag> あ")
    }

    func testResolvesRelativeImageURL() {
        let html = """
        <meta property="og:title" content="t">
        <meta property="og:image" content="/images/hero.jpg">
        """

        let card = OGP.parse(html: html, url: pageURL)

        XCTAssertEqual(card?.thumbURL, URL(string: "https://example.com/images/hero.jpg"))
    }

    func testReturnsNilWithoutAnyTitle() {
        let html = "<html><body>no metadata here</body></html>"

        XCTAssertNil(OGP.parse(html: html, url: pageURL))
    }

    func testIgnoresWhitespaceAroundTitleTag() {
        let html = "<title>\n  Spaced Out \n</title>"

        XCTAssertEqual(OGP.parse(html: html, url: pageURL)?.title, "Spaced Out")
    }

    func testReadsGreaterThanInContentInBothAttributeOrders() {
        for html in [
            "<meta property=\"og:title\" content=\"Home > Blog\">",
            "<meta content=\"Home > Blog\" property=\"og:title\">",
        ] {
            XCTAssertEqual(OGP.parse(html: html, url: pageURL)?.title, "Home > Blog")
        }
    }

    func testParsesUnclosedMetaTagsPromptly() {
        let fragment = "<meta property=\"og:title\" "
        let html = String(repeating: fragment, count: 1_000_000 / fragment.utf8.count)
        assertParsesPromptly(html: html, expectedTitle: nil)
    }

    func testKeepsOtherKindOfQuoteInMetaValues() {
        for (quote, title, image) in [
            ("\"", "It's a post", "https://cdn.example.com/it's.png"),
            ("'", "Say \"hi\"", "https://cdn.example.com/\"hi\".png"),
            ("\"", "\u{0301}It's a post", "https://cdn.example.com/it's.png"),
            ("'", "\u{0301}Say \"hi\"", "https://cdn.example.com/\"hi\".png"),
        ] {
            for reversed in [false, true] {
                for descriptionKey in ["property=\"og:description\"", "name=\"description\""] {
                    func tag(_ key: String, _ value: String) -> String {
                        let content = "content=\(quote)\(value)\(quote)"
                        return "<meta \(reversed ? content + " " + key : key + " " + content)>"
                    }
                    let html = tag("property=\"og:title\"", title)
                        + tag(descriptionKey, title)
                        + tag("property=\"og:image\"", image)
                    let card = OGP.parse(html: html, url: pageURL)
                    XCTAssertEqual(card?.title, title)
                    XCTAssertEqual(card?.description, title)
                    XCTAssertEqual(card?.thumbURL, URL(string: image))
                }
            }
        }
    }

    func testParsesRepeatedOtherQuotesPromptly() {
        let fragment = "<meta content=\"it's\">"
        let html = String(repeating: fragment, count: 1_000_000 / fragment.utf8.count)
        assertParsesPromptly(html: html, expectedTitle: nil)
    }

    func testLongMetaValueDoesNotHideFollowingTitle() {
        let value = String(repeating: "a", count: 300_000)
        let html = "<meta property=\"og:description\" content=\"\(value)\"><meta property=\"og:title\" content=\"Following title\">"
        XCTAssertEqual(OGP.parse(html: html, url: pageURL)?.title, "Following title")
        let contentFirst = "<meta property=\"og:description\" content=\"\(value)\"><meta content=\"Following title\" property=\"og:title\">"
        XCTAssertEqual(OGP.parse(html: contentFirst, url: pageURL)?.title, "Following title")
    }

    func testParsesUnclosedTitleTagsPromptly() {
        let fragment = "<title"
        let html = String(repeating: fragment, count: 1_000_000 / fragment.utf8.count)
        assertParsesPromptly(html: html, expectedTitle: nil)
    }

    func testParsesRepeatedNumericReferencesPromptly() {
        let prefix = "<meta property=\"og:title\" content=\""
        let suffix = "\">"
        let reference = "&#12354;"
        let count = (1_000_000 - prefix.utf8.count - suffix.utf8.count) / reference.utf8.count
        let references = String(repeating: reference, count: count)
        let html = prefix + references + suffix
        assertParsesPromptly(html: html, expectedTitle: String(repeating: "あ", count: 500))
        XCTAssertEqual(OGP.decodeEntities(references), String(repeating: "あ", count: count))
    }

    private func assertParsesPromptly(html: String, expectedTitle: String?) {
        let html = html + String(repeating: " ", count: 1_000_000 - html.utf8.count)
        let parsed = expectation(description: "Parsed hostile page")
        let url = pageURL
        DispatchQueue.global().async {
            XCTAssertEqual(OGP.parse(html: html, url: url)?.title, expectedTitle)
            parsed.fulfill()
        }
        // Parsing takes about a second at most; 30 seconds tolerates busy machines and fails slow scans.
        wait(for: [parsed], timeout: 30)
    }
}
