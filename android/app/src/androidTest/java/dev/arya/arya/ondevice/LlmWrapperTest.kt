package dev.arya.arya.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Exercises LlmWrapper end-to-end against plain text (no fixture file
 * needed - matches iOS's LlmWrapperTests.swift).
 *
 * NOTE: on first run this downloads SmolLM2-360M-Instruct (Q4_K_M GGUF,
 * ~230MB) over the network - see PLAN.md's LLM model choice. Asserts on
 * structure ({title, category, tags, summary}) rather than exact wording,
 * same reasoning as iOS's test.
 */
@RunWith(AndroidJUnit4::class)
class LlmWrapperTest {
    @Test
    fun categorizesPlainText() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext

        val result = LlmWrapper(context).categorize("Team meeting notes: ship the beta Friday.")

        assertFalse(result.title.isEmpty())
        assertFalse(result.category.isEmpty())
        assertFalse(result.tags.isEmpty())
        assertFalse(result.summary.isEmpty())
    }

    /**
     * Phase 6 decision 7: a text-free photo (no OCR text at all, e.g. a
     * photo of a cat) should still categorize sensibly via the separate
     * `imageDescription` channel - not merged into `text`, but still
     * enough on its own for the LLM to produce a valid categorization.
     */
    @Test
    fun categorizesFromImageDescriptionAloneWhenTextIsEmpty() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext

        val result = LlmWrapper(context).categorize("", imageDescription = "cat, pet, animal")

        assertFalse(result.category.isEmpty())
        assertFalse(result.summary.isEmpty())
    }
}
