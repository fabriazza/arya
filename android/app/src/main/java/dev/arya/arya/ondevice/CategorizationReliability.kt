package dev.arya.arya.ondevice

/**
 * Pure retry/merge/fallback policy for [Categorization] results - split out
 * of [LlmWrapper] so it's testable with plain JUnit (`app/src/test/`, no
 * emulator/instrumentation needed) since it touches no Android framework
 * APIs.
 *
 * Exists to work around a real, observed failure mode of prompting a
 * small (360M-parameter) on-device model for structured JSON: a field can
 * come back syntactically present but semantically empty (`""`/`[]`) -
 * see [LlmWrapper]'s class doc comment for why this happens on each
 * platform. `LlmWrapper.categorize` retries a few independent samples on
 * an incomplete result, then falls back to synthesizing plain, non-empty
 * defaults straight from the input - the memo stays fully usable (and
 * editable) even in the worst case, rather than showing a blank title/
 * category/summary.
 */
object CategorizationReliability {
    fun isComplete(categorization: Categorization): Boolean =
        categorization.title.isNotBlank() &&
            categorization.category.isNotBlank() &&
            categorization.tags.isNotEmpty() &&
            categorization.summary.isNotBlank()

    /** Keeps whichever fields are non-empty so far across attempts - a
     * later attempt might fill in a field an earlier one left blank (or
     * vice versa), and there's no reason to discard a good field just
     * because a different field was empty in the same attempt. */
    fun merge(accumulated: Categorization?, latest: Categorization): Categorization {
        if (accumulated == null) return latest
        return Categorization(
            title = accumulated.title.ifBlank { latest.title },
            category = accumulated.category.ifBlank { latest.category },
            tags = accumulated.tags.ifEmpty { latest.tags },
            summary = accumulated.summary.ifBlank { latest.summary }
        )
    }

    /** Last resort after every retry still left at least one field blank:
     * synthesizes plain, non-empty defaults straight from the input so the
     * UI never shows a literally-blank title/category/summary - the memo
     * is still fully usable (and editable), just without the LLM's own
     * phrasing for whichever field it couldn't reliably fill in. */
    fun fallbackCategorization(partial: Categorization?, text: String, imageDescription: String): Categorization {
        val source = (text.ifBlank { imageDescription }).trim()

        return Categorization(
            title = partial?.title?.trim()?.ifBlank { null } ?: source.take(60).ifBlank { "Untitled" },
            category = partial?.category?.trim()?.ifBlank { null } ?: "Other",
            tags = partial?.tags?.takeIf { it.isNotEmpty() } ?: emptyList(),
            summary = partial?.summary?.trim()?.ifBlank { null } ?: source.take(140).ifBlank { "No summary available." }
        )
    }
}
