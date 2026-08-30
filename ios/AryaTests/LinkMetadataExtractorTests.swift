import XCTest
@testable import Arya

/// Exercises the regex-based HTML extraction `LocalLinkFetcherComponent`
/// (Phase 6 decision 1) uses, against inline HTML fixtures (no live
/// network fetch needed - see PLAN.md Phase 6 "Verification").
final class LinkMetadataExtractorTests: XCTestCase {
    func testExtractsTitleAndNameDescription() {
        let html = """
        <html><head>
          <title>Tuscany Wine Guide</title>
          <meta name="description" content="A guide to Tuscan wineries.">
        </head><body></body></html>
        """

        XCTAssertEqual(LinkMetadataExtractor.extractTitle(from: html), "Tuscany Wine Guide")
        XCTAssertEqual(LinkMetadataExtractor.extractDescription(from: html), "A guide to Tuscan wineries.")
    }

    func testFallsBackToOpenGraphDescription() {
        let html = """
        <html><head>
          <title>Recipe</title>
          <meta property="og:description" content="A simple pasta recipe.">
        </head></html>
        """

        XCTAssertEqual(LinkMetadataExtractor.extractDescription(from: html), "A simple pasta recipe.")
    }

    func testReturnsEmptyStringsWhenMissing() {
        let html = "<html><head></head><body>No metadata here</body></html>"

        XCTAssertEqual(LinkMetadataExtractor.extractTitle(from: html), "")
        XCTAssertEqual(LinkMetadataExtractor.extractDescription(from: html), "")
    }
}
