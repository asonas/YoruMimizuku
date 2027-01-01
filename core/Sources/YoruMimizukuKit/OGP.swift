import Foundation

/// Pragmatic OGP (Open Graph protocol) extraction from an HTML document, used to
/// build a `LinkCard` for a bare URL in a post body when the post carries no
/// external embed. Regex-based on purpose: link previews only need the handful
/// of `<meta>`/`<title>` tags in `<head>`, and a tolerant scan over the raw
/// markup beats pulling in a full HTML parser for that.
public enum OGP {
    /// Build a card from `html` for the page at `url`. Returns nil when neither
    /// `og:title` nor a `<title>` is present — a card with no title is noise.
    public static func parse(html: String, url: URL) -> LinkCard? {
        let title = metaContent(in: html, property: "og:title")
            ?? titleTag(in: html)
        guard let title, !title.isEmpty else { return nil }

        let description = metaContent(in: html, property: "og:description")
            ?? metaContent(in: html, name: "description")
            ?? ""
        let thumbURL = metaContent(in: html, property: "og:image")
            .flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }

        return LinkCard(url: url, title: title, description: description, thumbURL: thumbURL)
    }

    /// `<meta property="..." content="...">` in either attribute order.
    private static func metaContent(in html: String, property: String) -> String? {
        metaContent(in: html, attribute: "property", value: property)
            ?? metaContent(in: html, attribute: "name", value: property)
    }

    /// `<meta name="..." content="...">` in either attribute order.
    private static func metaContent(in html: String, name: String) -> String? {
        metaContent(in: html, attribute: "name", value: name)
    }

    private static func metaContent(in html: String, attribute: String, value: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: value)
        let key = "\(attribute)\\s*=\\s*[\"']\(escaped)[\"']"
        let content = #"content\s*=\s*("[^"]*"|'[^']*')"#
        // Hostile pages must not slow the scan: keep these patterns linear in the input.
        // The fallback consumes a nonmatching tag so nested starts are not retried.
        // Possessive loops (*+) run out of regex stack on a long tag and end the scan.
        let forward = "<meta(?:(?>[^>]*?\(key))[^>]*\(content)|[^>]*)"
        let backward = "<meta(?:(?>[^>]*\(content))[^>]*\(key)|[^>]*)"
        let quoted = firstCapture(forward, in: html) ?? firstCapture(backward, in: html)
        return quoted.map { decodeEntities(String($0.unicodeScalars.dropFirst().dropLast())) }
    }

    private static func titleTag(in html: String) -> String? {
        firstCapture("<title[^>]*+(?:>([^<]*)</title>)?", in: html)
            .map(decodeEntities)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func firstCapture(_ pattern: String, in html: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        var result: String?
        regex.enumerateMatches(in: html, range: range) { match, _, stop in
            guard let match,
                  let captured = Range(match.range(at: 1), in: html) else { return }
            result = String(html[captured])
            stop.pointee = true
        }
        return result
    }

    /// Decode the named and numeric character references that commonly appear in
    /// meta content. Numeric references are decoded first so a literal "&amp;#39;"
    /// round-trips correctly (it must yield "&#39;", not an apostrophe).
    static func decodeEntities(_ text: String) -> String {
        var result = text
        if let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let range = NSRange(text.startIndex..., in: text)
            result = ""
            result.reserveCapacity(text.utf8.count)
            var cursor = text.startIndex
            for match in regex.matches(in: text, range: range) {
                guard let whole = Range(match.range, in: text),
                      let hexFlag = Range(match.range(at: 1), in: text),
                      let digits = Range(match.range(at: 2), in: text) else { continue }
                let radix = text[hexFlag].isEmpty ? 10 : 16
                guard let value = UInt32(text[digits], radix: radix),
                      let scalar = Unicode.Scalar(value) else { continue }
                result.append(contentsOf: text[cursor..<whole.lowerBound])
                result.unicodeScalars.append(scalar)
                cursor = whole.upperBound
            }
            result.append(contentsOf: text[cursor...])
        }
        let named: [(String, String)] = [
            ("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"),
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}
