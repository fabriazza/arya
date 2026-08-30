import Foundation

/// Regex-based HTML `<title>`/meta-description extraction for on-device
/// link metadata fetch (Phase 6 decision 1, `LocalLinkFetcherComponent`).
/// Split out from the bridge component itself so it's directly unit-
/// testable without a live network fetch, following the same
/// wrapper-in-OnDevice/thin-bridge-component split as
/// OcrWrapper/PdfWrapper/WhisperWrapper.
///
/// Lightweight regex-based extraction rather than pulling in a full HTML
/// parser dependency (no Nokogiri-equivalent ships with iOS) - good
/// enough for `<title>`/`<meta name="description">`, the same two fields
/// the cloud-mode `LinkFetcher` (Nokogiri) extracts.
enum LinkMetadataExtractor {
    static func extractTitle(from html: String) -> String {
        extract(pattern: #"<title[^>]*>(.*?)</title>"#, from: html)
    }

    static func extractDescription(from html: String) -> String {
        let patterns = [
            #"<meta[^>]+name=["']description["'][^>]+content=["'](.*?)["']"#,
            #"<meta[^>]+content=["'](.*?)["'][^>]+name=["']description["']"#,
            #"<meta[^>]+property=["']og:description["'][^>]+content=["'](.*?)["']"#
        ]
        for pattern in patterns {
            let result = extract(pattern: pattern, from: html)
            if !result.isEmpty { return result }
        }
        return ""
    }

    private static func extract(pattern: String, from html: String) -> String {
        guard
            let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
            let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
            let range = Range(match.range(at: 1), in: html)
        else { return "" }

        return decodeEntities(String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// `<title>`/`content="..."` values commonly contain HTML entities
    /// (`&amp;`, `&#39;`, etc.) - decode via `NSAttributedString`'s HTML
    /// document reader rather than hand-rolling an entity table.
    private static func decodeEntities(_ string: String) -> String {
        guard let data = string.data(using: .utf8) else { return string }
        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue
        ]
        return (try? NSAttributedString(data: data, options: options, documentAttributes: nil))?.string ?? string
    }
}
