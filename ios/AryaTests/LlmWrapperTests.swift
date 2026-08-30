import XCTest
@testable import Arya

/// Exercises LlmWrapper end-to-end against plain text (no fixture file
/// needed for this one - the input is just a string, matching how
/// bridge--local-categorizer assembles text from typed/transcribed/OCR'd/
/// extracted content before calling native `categorize`).
///
/// NOTE: on first run this downloads SmolLM2-360M-Instruct (Q4_K_M GGUF,
/// ~230MB) over the network - see PLAN.md's LLM model choice. Subsequent
/// runs reuse the cached model. Asserts on structure (matches the cloud
/// Categorizer's {title, category, tags, summary} shape - see PLAN.md's
/// "same JSON shape" decision) rather than exact wording, since a 360M
/// model's phrasing isn't deterministic even with @Generatable's
/// schema-constrained output.
final class LlmWrapperTests: XCTestCase {
    func testCategorizesPlainText() async throws {
        let result = try await LlmWrapper.shared.categorize(
            text: "Team meeting notes: ship the beta Friday."
        )

        XCTAssertFalse(result.title.isEmpty)
        XCTAssertFalse(result.category.isEmpty)
        XCTAssertFalse(result.tags.isEmpty)
        XCTAssertFalse(result.summary.isEmpty)
    }

    /// Phase 6 decision 7: a text-free photo (no OCR text at all, e.g. a
    /// photo of a cat) should still categorize sensibly via the separate
    /// `imageDescription` channel - not merged into `text`, but still
    /// enough on its own for the LLM to produce a valid categorization.
    func testCategorizesFromImageDescriptionAloneWhenTextIsEmpty() async throws {
        let result = try await LlmWrapper.shared.categorize(
            text: "", imageDescription: "cat, pet, animal"
        )

        XCTAssertFalse(result.category.isEmpty)
        XCTAssertFalse(result.summary.isEmpty)
    }
}
