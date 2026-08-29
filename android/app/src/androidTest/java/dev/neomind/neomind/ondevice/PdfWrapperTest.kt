package dev.neomind.neomind.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Exercises PdfWrapper against a real bundled document fixture
 * (test_fixtures/on_device/document_sample.pdf, containing the text
 * "Team meeting notes: ship the beta Friday." - see
 * test_fixtures/on_device/README.md and iOS's PdfWrapperTests.swift for
 * the matching test).
 */
@RunWith(AndroidJUnit4::class)
class PdfWrapperTest {
    @Test
    fun extractsTextFromBundledDocumentFixture() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val pdfFile = copyAssetToFile("document_sample.pdf")

        val text = PdfWrapper.extractText(context, pdfFile.absolutePath)

        assertTrue("expected extracted text to contain \"meeting\", got: $text", text.contains("meeting", ignoreCase = true))
    }
}
