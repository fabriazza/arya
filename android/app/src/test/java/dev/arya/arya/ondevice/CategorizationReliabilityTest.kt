package dev.arya.arya.ondevice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Fast, deterministic plain-JUnit tests (no emulator/instrumentation
 * needed - see `app/build.gradle.kts`'s `testImplementation("junit...")`)
 * for [CategorizationReliability], the retry/merge/fallback policy added
 * to work around a real, observed failure mode: a small on-device model's
 * free-form JSON reply can parse successfully but still leave a required
 * field blank. Mirrors iOS's `LlmWrapperReliabilityTests.swift` - same
 * cases, same reasoning, applied to the Kotlin implementation.
 */
class CategorizationReliabilityTest {
    private fun categorization(
        title: String = "Title", category: String = "Personal",
        tags: List<String> = listOf("tag"), summary: String = "Summary"
    ) = Categorization(title = title, category = category, tags = tags, summary = summary)

    @Test
    fun isCompleteRequiresEveryFieldNonEmpty() {
        assertTrue(CategorizationReliability.isComplete(categorization()))
        assertFalse(CategorizationReliability.isComplete(categorization(title = "")))
        assertFalse(CategorizationReliability.isComplete(categorization(title = "   ")))
        assertFalse(CategorizationReliability.isComplete(categorization(category = "")))
        assertFalse(CategorizationReliability.isComplete(categorization(tags = emptyList())))
        assertFalse(CategorizationReliability.isComplete(categorization(summary = "")))
    }

    @Test
    fun sanitizeCorrectsObviousPersonalCategoryAndRepeatedCategoryTags() {
        val result = CategorizationReliability.sanitize(
            categorization(
                title = "Gatto che salta",
                category = "Work",
                tags = listOf("Work", "Work", "Work"),
                summary = "Il mio gatto salta in casa"
            ),
            text = "Il mio gatto che domenica saltava simpatico in casa",
            imageDescription = ""
        )

        assertEquals("Personal", result.category)
        assertEquals(listOf("gatto", "domenica", "saltava", "simpatico", "casa"), result.tags)
    }

    @Test
    fun sanitizeDeduplicatesUsefulModelTags() {
        val result = CategorizationReliability.sanitize(
            categorization(category = "Recipe", tags = listOf("Pasta", "pasta", "Recipe", "tomato")),
            text = "Pasta recipe",
            imageDescription = ""
        )

        assertEquals("Recipe", result.category)
        assertEquals(listOf("Pasta", "tomato"), result.tags)
    }

    @Test
    fun mergeKeepsFirstNonBlankFieldAcrossAttempts() {
        val firstAttempt = categorization(title = "", category = "Work", tags = emptyList(), summary = "First summary")
        val secondAttempt = categorization(title = "Second title", category = "Personal", tags = listOf("a"), summary = "")

        val merged = CategorizationReliability.merge(firstAttempt, secondAttempt)

        // Whichever attempt had a non-blank value for each field wins -
        // never discards a good field just because a *different* field
        // was blank in the same attempt.
        assertEquals("Second title", merged.title)
        assertEquals("Work", merged.category)
        assertEquals(listOf("a"), merged.tags)
        assertEquals("First summary", merged.summary)
    }

    @Test
    fun mergeWithNullAccumulatedReturnsLatestUnchanged() {
        val latest = categorization()
        assertEquals(latest.title, CategorizationReliability.merge(null, latest).title)
    }

    @Test
    fun fallbackCategorizationSynthesizesNonEmptyFieldsFromText() {
        val result = CategorizationReliability.fallbackCategorization(
            partial = null, text = "Team meeting notes: ship the beta Friday.", imageDescription = ""
        )

        assertFalse(result.title.isEmpty())
        assertEquals("Other", result.category)
        assertFalse(result.summary.isEmpty())
        assertTrue(result.summary.contains("Team meeting notes"))
    }

    @Test
    fun fallbackCategorizationUsesImageDescriptionWhenTextIsEmpty() {
        val result = CategorizationReliability.fallbackCategorization(
            partial = null, text = "", imageDescription = "cat, pet, animal"
        )

        assertTrue(result.title.contains("cat"))
        assertTrue(result.summary.contains("cat"))
    }

    @Test
    fun fallbackCategorizationPrefersPartiallyGoodFieldsOverSynthesizedOnes() {
        val partial = categorization(title = "", category = "Idea", tags = listOf("kept"), summary = "")

        val result = CategorizationReliability.fallbackCategorization(
            partial = partial, text = "Some note text here.", imageDescription = ""
        )

        // The model's own category/tags survive even though title/summary
        // still needed to be synthesized from the input.
        assertEquals("Idea", result.category)
        assertEquals(listOf("kept"), result.tags)
        assertFalse(result.title.isEmpty())
        assertFalse(result.summary.isEmpty())
    }

    @Test
    fun fallbackCategorizationNeverReturnsEmptyFieldsEvenWithBlankInput() {
        val result = CategorizationReliability.fallbackCategorization(partial = null, text = "", imageDescription = "")

        assertFalse(result.title.isEmpty())
        assertFalse(result.category.isEmpty())
        assertFalse(result.summary.isEmpty())
    }
}
