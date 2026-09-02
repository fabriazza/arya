import LLM

/// Same `{title, category, tags, summary}` shape as the cloud Categorizer
/// service (app/services/categorizer.rb) - confirmed decision, see
/// PLAN.md's "Decisions" - so a memo looks/behaves identically regardless
/// of which privacy mode produced it. `@Generatable` gives us guaranteed
/// structured *shape* from the local LLM instead of hand-parsing free text
/// - note "shape" only: the generated JSON Schema declares each string
/// field as plain `"type": "string"` (no `minLength`), so the grammar-
/// constrained sampler is still free to legally emit `""` for any field.
/// That's a real, observed failure mode of a 360M model under grammar
/// constraints (see `categorize`'s retry/fallback below), not a decoding
/// bug - `JSONDecoder` always succeeds here.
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

    // A 360M model's grammar-constrained sampling occasionally emits a
    // legally-empty string for a required field (see `Categorization`'s
    // doc comment) - lowering the sampler's default temperature (0.8,
    // tuned for open-ended chat) sharpens the distribution toward
    // higher-probability tokens for this deterministic extraction task,
    // measurably reducing (not eliminating) that failure mode.
    private static let samplingTemperature: Float = 0.2

    // Each retry is a fresh independent sample (see `bot.history = []`
    // below) - since sampling is stochastic, a field that came back empty
    // on one attempt often doesn't on the next. 3 attempts keeps worst-
    // case latency bounded (a single attempt is a few seconds on-device)
    // while making a fully-blank result rare in practice.
    private static let maxCategorizeAttempts = 3

    private var bot: LLM?

    private func loadedBot() async throws -> LLM {
        if let bot { return bot }

        let hfModel = HuggingFaceModel("bartowski/SmolLM2-360M-Instruct-GGUF", .Q4_K_M)
        guard let bot = try await LLM(from: hfModel, temp: Self.samplingTemperature) else {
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
    ///
    /// Never returns a field the caller would need to blank-check: retries
    /// a few independent samples on an incomplete result, then synthesizes
    /// non-empty defaults (reusing whatever fields *did* come back across
    /// attempts) from the input itself as a last resort - see
    /// `fallbackCategorization`.
    func categorize(text: String, imageDescription: String = "") async throws -> Categorization {
        let bot = try await loadedBot()
        let prompt = Self.buildPrompt(text: text, imageDescription: imageDescription)

        var best: Categorization?
        for _ in 0..<Self.maxCategorizeAttempts {
            // Each call is an independent one-shot categorization, not a
            // multi-turn conversation - clearing history before every
            // attempt (a) keeps retries from being biased by their own
            // prior (possibly-incomplete) response, and (b) stops
            // unrelated memos from bleeding context into each other across
            // calls on this shared actor/singleton bot.
            bot.history = []

            let result = try await bot.respond(to: prompt, as: Categorization.self).value
            if Self.isComplete(result) { return result }

            best = Self.merge(best, result)
        }

        return Self.fallbackCategorization(from: best, text: text, imageDescription: imageDescription)
    }

    private static func buildPrompt(text: String, imageDescription: String) -> String {
        var noteSection = "Note: \"\(text)\""
        if !imageDescription.isEmpty {
            noteSection += "\nImage content: \"\(imageDescription)\""
        }

        return """
        Write a short title, pick one category, list 1-3 tags, and write a \
        one-sentence summary for this note. Every field is required and \
        must be non-empty.

        Categories: Work, Personal, Idea, Recipe, Travel, Note, Reminder, Other.

        Example:
        Note: "Pick up milk, eggs, and bread on the way home."
        {"title": "Grocery run", "category": "Personal", "tags": ["groceries", "errands"], "summary": "Buy milk, eggs, and bread on the way home."}

        \(noteSection)
        """
    }

    static func isComplete(_ categorization: Categorization) -> Bool {
        !categorization.title.trimmed.isEmpty
            && !categorization.category.trimmed.isEmpty
            && !categorization.tags.isEmpty
            && !categorization.summary.trimmed.isEmpty
    }

    /// Keeps whichever fields are non-empty so far across attempts - a
    /// later attempt might fill in a field an earlier one left blank (or
    /// vice versa), and there's no reason to discard a good field just
    /// because a different field was empty in the same attempt.
    static func merge(_ accumulated: Categorization?, _ latest: Categorization) -> Categorization {
        guard let accumulated else { return latest }
        return Categorization(
            title: accumulated.title.trimmed.isEmpty ? latest.title : accumulated.title,
            category: accumulated.category.trimmed.isEmpty ? latest.category : accumulated.category,
            tags: accumulated.tags.isEmpty ? latest.tags : accumulated.tags,
            summary: accumulated.summary.trimmed.isEmpty ? latest.summary : accumulated.summary
        )
    }

    /// Last resort after every retry still left at least one field blank:
    /// synthesizes plain, non-empty defaults straight from the input so
    /// the UI never shows a literally-blank title/category/summary - the
    /// memo is still fully usable (and editable), just without the LLM's
    /// own phrasing for whichever field it couldn't reliably fill in.
    static func fallbackCategorization(from partial: Categorization?, text: String, imageDescription: String) -> Categorization {
        let source = (text.trimmed.isEmpty ? imageDescription : text).trimmed

        let title = partial?.title.trimmed.nonEmpty ?? String(source.prefix(60)).nonEmpty ?? "Untitled"
        let category = partial?.category.trimmed.nonEmpty ?? "Other"
        let tags = partial?.tags.isEmpty == false ? partial!.tags : []
        let summary = partial?.summary.trimmed.nonEmpty ?? String(source.prefix(140)).nonEmpty ?? "No summary available."

        return Categorization(title: title, category: category, tags: tags, summary: summary)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonEmpty: String? { isEmpty ? nil : self }
}
