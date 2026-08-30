import LLM

/// Same `{title, category, tags, summary}` shape as the cloud Categorizer
/// service (app/services/categorizer.rb) - confirmed decision, see
/// PLAN.md's "Decisions" - so a memo looks/behaves identically regardless
/// of which privacy mode produced it. `@Generatable` gives us guaranteed
/// structured output from the local LLM instead of hand-parsing free text.
@Generatable
struct Categorization {
    let title: String
    let category: String
    let tags: [String]
    let summary: String
}

enum LlmError: Error {
    case loadFailed
}

/// Wraps LLM.swift (a thin Swift wrapper over llama.cpp) for on-device LLM
/// categorization - spec section 3 Mode A step 3 / section 5's local-mode
/// flows, using SmolLM2 per the spec's own suggestion (see PLAN.md's
/// Android counterpart, same GGUF file, same llama.cpp runtime family for
/// consistency across platforms). Quantized by `bartowski` (a well-known,
/// widely-used GGUF quantizer) - the model's own publisher
/// (`HuggingFaceTB/SmolLM2-360M-Instruct-GGUF`) only ships a Q8_0 file, no
/// Q4_K_M, discovered via a `noFilteredURL` failure while testing this.
///
/// `HuggingFaceModel(...)` auto-downloads the GGUF on first use (spec
/// section 9 "app must handle downloads transparently"), same as
/// WhisperWrapper's model - no manual download-management code needed here.
actor LlmWrapper {
    static let shared = LlmWrapper()

    private var bot: LLM?

    private func loadedBot() async throws -> LLM {
        if let bot { return bot }

        let hfModel = HuggingFaceModel("bartowski/SmolLM2-360M-Instruct-GGUF", .Q4_K_M)
        guard let bot = try await LLM(from: hfModel) else {
            throw LlmError.loadFailed
        }
        self.bot = bot
        return bot
    }

    /// Categorizes assembled text (typed text, voice transcript, image OCR
    /// text, document extracted text, or a joined `mixed` composite) into
    /// `{title, category, tags, summary}`. `imageDescription` (Phase 6
    /// decision 7) is the on-device image classifier's semantic label-based
    /// description, kept as a separately-labeled prompt section rather than
    /// merged into `text` - mirrors the cloud CategorizeJob's prompt
    /// composition, so a text-free photo (no OCR match at all) still gets
    /// categorized sensibly.
    func categorize(text: String, imageDescription: String = "") async throws -> Categorization {
        let bot = try await loadedBot()

        var noteSection = "Note: \"\(text)\""
        if !imageDescription.isEmpty {
            noteSection += "\nImage content: \"\(imageDescription)\""
        }

        let prompt = """
        Write a short title, pick one category, list 1-3 tags, and write a \
        one-sentence summary for this note.

        Categories: Work, Personal, Idea, Recipe, Travel, Note, Reminder, Other.

        \(noteSection)
        """

        let result = try await bot.respond(to: prompt, as: Categorization.self)
        return result.value
    }
}
