import XCTest
@testable import Arya

/// Fast, deterministic unit tests for `LlmWrapper`'s reliability layer
/// (`isComplete`/`merge`/`fallbackCategorization`) added to work around a
/// real, observed failure mode: SmolLM2-360M's grammar-constrained JSON
/// output is always syntactically valid (the whole point of `@Generatable`)
/// but the JSON Schema `@Generatable` derives has no `minLength`, so the
/// sampler is free to legally emit `""` for any string field - especially
/// at higher sampling temperatures. These tests exercise that policy layer
/// directly, with no model/download/inference involved (unlike
/// `LlmWrapperTests`, which is an end-to-end reliability check against the
/// real model and therefore inherently slower and stochastic).
final class LlmWrapperReliabilityTests: XCTestCase {
    private func categorization(
        title: String = "Title", category: String = "Personal",
        tags: [String] = [ "tag" ], summary: String = "Summary"
    ) -> Categorization {
        Categorization(title: title, category: category, tags: tags, summary: summary)
    }

    func testIsCompleteRequiresEveryFieldNonEmpty() {
        XCTAssertTrue(LlmWrapper.isComplete(categorization()))
        XCTAssertFalse(LlmWrapper.isComplete(categorization(title: "")))
        XCTAssertFalse(LlmWrapper.isComplete(categorization(title: "   ")))
        XCTAssertFalse(LlmWrapper.isComplete(categorization(category: "")))
        XCTAssertFalse(LlmWrapper.isComplete(categorization(tags: [])))
        XCTAssertFalse(LlmWrapper.isComplete(categorization(summary: "")))
    }

    func testMergeKeepsFirstNonBlankFieldAcrossAttempts() {
        let firstAttempt = categorization(title: "", category: "Work", tags: [], summary: "First summary")
        let secondAttempt = categorization(title: "Second title", category: "Personal", tags: [ "a" ], summary: "")

        let merged = LlmWrapper.merge(firstAttempt, secondAttempt)

        // Whichever attempt had a non-blank value for each field wins -
        // never discards a good field just because a *different* field
        // was blank in the same attempt.
        XCTAssertEqual(merged.title, "Second title")
        XCTAssertEqual(merged.category, "Work")
        XCTAssertEqual(merged.tags, [ "a" ])
        XCTAssertEqual(merged.summary, "First summary")
    }

    func testMergeWithNilAccumulatedReturnsLatestUnchanged() {
        let latest = categorization()
        XCTAssertEqual(LlmWrapper.merge(nil, latest).title, latest.title)
    }

    func testFallbackCategorizationSynthesizesNonEmptyFieldsFromText() {
        let result = LlmWrapper.fallbackCategorization(
            from: nil, text: "Team meeting notes: ship the beta Friday.", imageDescription: ""
        )

        XCTAssertFalse(result.title.isEmpty)
        XCTAssertEqual(result.category, "Other")
        XCTAssertFalse(result.summary.isEmpty)
        XCTAssertTrue(result.summary.contains("Team meeting notes"))
    }

    func testFallbackCategorizationUsesImageDescriptionWhenTextIsEmpty() {
        let result = LlmWrapper.fallbackCategorization(from: nil, text: "", imageDescription: "cat, pet, animal")

        XCTAssertTrue(result.title.contains("cat"))
        XCTAssertTrue(result.summary.contains("cat"))
    }

    func testFallbackCategorizationPrefersPartiallyGoodFieldsOverSynthesizedOnes() {
        let partial = categorization(title: "", category: "Idea", tags: [ "kept" ], summary: "")

        let result = LlmWrapper.fallbackCategorization(from: partial, text: "Some note text here.", imageDescription: "")

        // The model's own category/tags survive even though title/summary
        // still needed to be synthesized from the input.
        XCTAssertEqual(result.category, "Idea")
        XCTAssertEqual(result.tags, [ "kept" ])
        XCTAssertFalse(result.title.isEmpty)
        XCTAssertFalse(result.summary.isEmpty)
    }

    func testFallbackCategorizationNeverReturnsEmptyFieldsEvenWithBlankInput() {
        let result = LlmWrapper.fallbackCategorization(from: nil, text: "", imageDescription: "")

        XCTAssertFalse(result.title.isEmpty)
        XCTAssertFalse(result.category.isEmpty)
        XCTAssertFalse(result.summary.isEmpty)
    }
}
