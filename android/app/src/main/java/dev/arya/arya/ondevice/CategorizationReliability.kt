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
    private val categoryKeywords = linkedMapOf(
        "Recipe" to listOf("recipe", "ricetta", "ingredient", "cucin", "forno"),
        "Travel" to listOf("travel", "trip", "viagg", "vacanz", "hotel", "volo"),
        "Work" to listOf("work", "lavor", "meeting", "riunion", "client", "progett", "ufficio"),
        "Reminder" to listOf("remind", "ricord", "scadenz", "appuntament", "todo"),
        "Idea" to listOf("idea", "concept", "invent", "pensato"),
        "Personal" to listOf("gatto", "gatti", "cat", "cane", "cani", "dog", "pet", "famigli", "casa")
    )
    private val allowedCategories = setOf("Work", "Personal", "Idea", "Recipe", "Travel", "Note", "Reminder", "Other")
    private val tagStopWords = setOf(
        "text", "note", "memo", "this", "that", "with", "from", "della", "delle", "degli", "dello",
        "alla", "alle", "agli", "allo", "nella", "nelle", "negli", "nello", "sono", "come", "anche",
        "mio", "mia", "miei", "mie", "che", "del", "dei", "una", "uno", "the", "and", "for"
    )

    fun isComplete(categorization: Categorization): Boolean =
        categorization.title.isNotBlank() &&
            categorization.category.isNotBlank() &&
            categorization.tags.isNotEmpty() &&
            categorization.summary.isNotBlank()

    /** Corrects common tiny-model failures: first-option category bias,
     * repeated category-name tags, and empty tags. Explicit content signals
     * win over a contradictory model category. */
    fun sanitize(categorization: Categorization, text: String, imageDescription: String): Categorization {
        val source = listOf(text, imageDescription).joinToString(" ").lowercase()
        val inferredCategory = categoryKeywords.entries.firstOrNull { (_, words) ->
            words.any(source::contains)
        }?.key
        val modelCategory = categorization.category.trim().takeIf(allowedCategories::contains) ?: "Other"
        val category = inferredCategory ?: modelCategory
        val tags = categorization.tags
            .map(String::trim)
            .filter(String::isNotEmpty)
            .filterNot { tag -> allowedCategories.any { it.equals(tag, ignoreCase = true) } }
            .distinctBy(String::lowercase)
            .take(5)
            .ifEmpty { fallbackTags(source) }

        return categorization.copy(category = category, tags = tags)
    }

    private fun fallbackTags(source: String): List<String> =
        Regex("[\\p{L}\\p{N}]+")
            .findAll(source)
            .map { it.value.lowercase() }
            .filter { it.length >= 3 && it !in tagStopWords }
            .distinct()
            .take(5)
            .toList()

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
