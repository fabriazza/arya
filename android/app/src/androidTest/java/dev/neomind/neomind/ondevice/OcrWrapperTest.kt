package dev.neomind.neomind.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Exercises OcrWrapper against a real bundled image fixture
 * (test_fixtures/on_device/image_sample.png, a rasterized PDF page
 * containing the text "Team meeting notes: ship the beta Friday." - see
 * test_fixtures/on_device/README.md and iOS's OcrWrapperTests.swift for
 * the matching test). Unlike iOS's Vision framework (unreliable on
 * Simulator), ML Kit Text Recognition works fine on the emulator, so this
 * test isn't skipped here.
 */
@RunWith(AndroidJUnit4::class)
class OcrWrapperTest {
    @Test
    fun recognizesTextInBundledImageFixture() = runBlocking {
        val imageFile = copyAssetToFile("image_sample.png")

        val text = OcrWrapper.recognizeText(imageFile.absolutePath)

        assertTrue("expected OCR text to contain \"meeting\", got: $text", text.contains("meeting", ignoreCase = true))
    }
}
