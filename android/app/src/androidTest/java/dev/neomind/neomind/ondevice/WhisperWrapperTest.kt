package dev.neomind.neomind.ondevice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Exercises WhisperWrapper against a real bundled speech fixture
 * (test_fixtures/on_device/speech_sample.wav, macOS `say` TTS output for
 * "Buy milk, eggs, and bread", resampled to 16kHz mono - see
 * test_fixtures/on_device/README.md and iOS's WhisperWrapperTests.swift
 * for the matching test).
 *
 * NOTE: on first run this downloads whisper.cpp's multilingual `base`
 * ggml model (~148MB) over the network - see PLAN.md's STT model choice/
 * language note. Subsequent runs reuse the cached model.
 */
@RunWith(AndroidJUnit4::class)
class WhisperWrapperTest {
    @Test
    fun transcribesBundledSpeechFixture() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val audioFile = copyAssetToFile("speech_sample.wav")

        val transcript = WhisperWrapper(context).transcribe(audioFile.absolutePath)

        assertTrue("expected a non-empty transcript, got: $transcript", transcript.isNotEmpty())
    }
}
