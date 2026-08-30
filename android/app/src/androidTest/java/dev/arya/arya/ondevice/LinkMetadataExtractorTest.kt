package dev.arya.arya.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Exercises the regex-based HTML extraction `LocalLinkFetcherComponent`
 * (Phase 6 decision 1) uses, against inline HTML fixtures (no live
 * network fetch needed - see PLAN.md Phase 6 "Verification"). androidTest
 * (not a local unit test) because `extractDescription`/`extractTitle` use
 * `android.text.Html` for entity-decoding, which needs a real Android
 * runtime - mirrors iOS's `LinkMetadataExtractorTests.swift`.
 */
@RunWith(AndroidJUnit4::class)
class LinkMetadataExtractorTest {
    @Test
    fun extractsTitleAndNameDescription() {
        val html = """
            <html><head>
              <title>Tuscany Wine Guide</title>
              <meta name="description" content="A guide to Tuscan wineries.">
            </head><body></body></html>
        """.trimIndent()

        assertEquals("Tuscany Wine Guide", LinkMetadataExtractor.extractTitle(html))
        assertEquals("A guide to Tuscan wineries.", LinkMetadataExtractor.extractDescription(html))
    }

    @Test
    fun fallsBackToOpenGraphDescription() {
        val html = """
            <html><head>
              <title>Recipe</title>
              <meta property="og:description" content="A simple pasta recipe.">
            </head></html>
        """.trimIndent()

        assertEquals("A simple pasta recipe.", LinkMetadataExtractor.extractDescription(html))
    }

    @Test
    fun returnsEmptyStringsWhenMissing() {
        val html = "<html><head></head><body>No metadata here</body></html>"

        assertEquals("", LinkMetadataExtractor.extractTitle(html))
        assertEquals("", LinkMetadataExtractor.extractDescription(html))
    }
}
