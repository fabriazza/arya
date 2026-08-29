import XCTest
@testable import NeoMind

/// Exercises PdfWrapper against a real bundled document fixture
/// (test_fixtures/on_device/document_sample.pdf, containing the text
/// "Team meeting notes: ship the beta Friday." - see
/// test_fixtures/on_device/README.md). No model download needed (PDFKit
/// ships with iOS), so this test is fast and fully offline.
final class PdfWrapperTests: XCTestCase {
    func testExtractsTextFromBundledDocumentFixture() throws {
        guard let pdfPath = Bundle(for: Self.self).path(forResource: "document_sample", ofType: "pdf") else {
            XCTFail("Missing document_sample.pdf fixture")
            return
        }

        let text = try PdfWrapper.extractText(pdfPath: pdfPath)

        XCTAssertTrue(
            text.localizedCaseInsensitiveContains("meeting"),
            "expected extracted text to contain \"meeting\", got: \(text)"
        )
    }
}
