package dev.arya.arya.ondevice

import android.content.Context
import com.arm.aichat.AiChat
import com.arm.aichat.InferenceEngine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.reduce
import kotlinx.serialization.Serializable
import org.json.JSONObject
import java.io.File

/** Same `{title, category, tags, summary}` shape as the cloud Categorizer
 * service (app/services/categorizer.rb) and iOS's LlmWrapper.swift -
 * confirmed decision, see PLAN.md's "Decisions".
 */
@Serializable
data class Categorization(
    val title: String,
    val category: String,
    val tags: List<String>,
    val summary: String
)

/**
 * Wraps llama.cpp's Android JNI binding (com.arm.aichat, vendored - see
 * android/third_party/README.md) for on-device LLM categorization - spec
 * section 3 Mode A step 3 / section 5's local-mode flows, using SmolLM2
 * per the spec's own suggestion. Same GGUF file/quantization as iOS
 * (bartowski/SmolLM2-360M-Instruct-GGUF, Q4_K_M) - same llama.cpp runtime
 * family on both platforms for consistency, see PLAN.md.
 *
 * NOTE: unlike iOS's LLM.swift (`@Generatable` macro - grammar-constrained,
 * guaranteed-valid-JSON output), llama.cpp's Android JNI binding here has
 * no structured-output/grammar support exposed - this wrapper prompts for
 * JSON and parses the model's free-form response, with a safe fallback if
 * parsing fails. Documented asymmetry, not a hidden shortcut - see
 * PLAN.md's Android LLM notes.
 */
class LlmWrapper(private val context: Context) {
    private var modelLoaded = false

    private suspend fun engine(): InferenceEngine {
        val engine = AiChat.getInferenceEngine(context)
        engine.state.first { it is InferenceEngine.State.Initialized || it is InferenceEngine.State.ModelReady }

        if (!modelLoaded) {
            val modelFile = File(ModelDownloader.modelsDir(context), "SmolLM2-360M-Instruct-Q4_K_M.gguf")
            ModelDownloader.ensureDownloaded(MODEL_URL, modelFile)
            engine.loadModel(modelFile.absolutePath)
            // Must be set immediately after loadModel - see InferenceEngine's
            // own "System prompt must be set RIGHT AFTER model loaded!"
            // requirement (InferenceEngineImpl.kt, vendored). Establishes the
            // JSON-only instruction once per model load, not per categorize
            // call (a second setSystemPrompt call would fail that check).
            engine.setSystemPrompt(
                "You are a note-organizing assistant. Always reply with a single JSON object: " +
                    "{\"title\": ..., \"category\": ..., \"tags\": [...], \"summary\": ...}. No other text."
            )
            modelLoaded = true
        }
        return engine
    }

    suspend fun categorize(text: String): Categorization {
        val engine = engine()
        val prompt = """
            Note: "$text"

            Categories: Work, Personal, Idea, Recipe, Travel, Note, Reminder, Other.

            Respond with ONLY a JSON object, nothing else, in this exact shape:
            {"title": "...", "category": "...", "tags": ["..."], "summary": "..."}
        """.trimIndent()

        val response = engine.sendUserPrompt(prompt).reduce { accumulator, token -> accumulator + token }
        return parseCategorization(response)
    }

    private fun parseCategorization(response: String): Categorization {
        val jsonText = Regex("\\{.*\\}", RegexOption.DOT_MATCHES_ALL).find(response)?.value
            ?: return fallbackCategorization()

        return try {
            val json = JSONObject(jsonText)
            val tagsArray = json.optJSONArray("tags")
            val tags = (0 until (tagsArray?.length() ?: 0)).map { tagsArray!!.getString(it) }
            Categorization(
                title = json.optString("title", ""),
                category = json.optString("category", "Other"),
                tags = tags,
                summary = json.optString("summary", "")
            )
        } catch (e: Exception) {
            fallbackCategorization()
        }
    }

    private fun fallbackCategorization() = Categorization(
        title = "",
        category = "Other",
        tags = emptyList(),
        summary = ""
    )

    companion object {
        private const val MODEL_URL =
            "https://huggingface.co/bartowski/SmolLM2-360M-Instruct-GGUF/resolve/main/SmolLM2-360M-Instruct-Q4_K_M.gguf"
    }
}
