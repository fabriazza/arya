package dev.arya.arya.ondevice

import android.content.Context
import com.whispercpp.whisper.WhisperContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * Wraps whisper.cpp's Android JNI binding (com.whispercpp.whisper,
 * vendored - see android/third_party/README.md) for on-device speech-to-
 * text - spec section 2/5.A voice-memo local-mode flow. Mirrors iOS's
 * WhisperWrapper.swift (WhisperKit) API shape: one `transcribe(audioPath)`
 * entry point, model download handled transparently on first use.
 *
 * Multilingual `base` model (NOT `base.en`) - same choice/reasoning as
 * iOS, see PLAN.md's language note (Italian support via whisper's
 * built-in language auto-detection, one model for all languages).
 */
class WhisperWrapper(private val context: Context) {
    private var whisperContext: WhisperContext? = null

    private suspend fun loadedContext(): WhisperContext {
        whisperContext?.let { return it }

        val modelFile = File(ModelDownloader.modelsDir(context), "ggml-base.bin")
        // Bridge messages arrive on Main. Keep model network/file I/O off it.
        withContext(Dispatchers.IO) {
            ModelDownloader.ensureDownloaded(MODEL_URL, modelFile)
        }

        val context = WhisperContext.createContextFromFile(modelFile.absolutePath)
        whisperContext = context
        return context
    }

    /** Transcribes a 16kHz mono WAV file, returns the recognized text. */
    suspend fun transcribe(audioPath: String): String {
        val data = decodeWaveFile(File(audioPath))
        val context = loadedContext()
        return context.transcribeData(data, printTimestamp = false).trim()
    }

    companion object {
        private const val MODEL_URL =
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"
    }
}
