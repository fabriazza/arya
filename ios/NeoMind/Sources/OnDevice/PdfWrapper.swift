import Foundation
import PDFKit

enum PdfError: Error {
    case invalidDocument
}

/// Wraps PDFKit for on-device document text extraction - spec section 5.E
/// Document Memo local-mode flow. No model download needed (ships with
/// iOS). Android's counterpart uses `pdfbox-android` instead of PDFium -
/// PDFium has no ergonomic public text-extraction API on Android, see
/// PLAN.md's Android PDF decision (confirmed).
enum PdfWrapper {
    /// Synchronous/blocking - callers should run this off the main thread
    /// (see DocumentPickerComponent, which wraps it in `Task.detached`).
    static func extractText(pdfPath: String) throws -> String {
        guard let document = PDFDocument(url: URL(fileURLWithPath: pdfPath)) else {
            throw PdfError.invalidDocument
        }
        return (document.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
