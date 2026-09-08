package dev.arya.arya.ondevice

import android.content.Context
import com.arm.aichat.AiChat
import com.arm.aichat.InferenceEngine
import com.arm.aichat.isModelLoaded
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.reduce
import kotlinx.coroutines.withContext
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
    private suspend fun engine(
        onDownloadProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit,
        onModelLoading: () -> Unit
    ): InferenceEngine {
        val engine = AiChat.getInferenceEngine(context)
        val state = engine.state.first {
            it is InferenceEngine.State.Initialized || it.isModelLoaded
        }

        // Real bug found while adding a second Phase 6 test to this suite
        // (both calling `LlmWrapper(context).categorize(...)` in the same
        // instrumented process/app session, matching how production calls
        // this too - `LocalCategorizerComponent` constructs a fresh
        // `LlmWrapper` per bridge message): a per-*instance* `modelLoaded`
        // flag is useless here since `AiChat.getInferenceEngine` returns a
        // process-wide singleton engine but a brand new `LlmWrapper`
        // (with its own fresh `false` flag) is created on every call - the
        // second call would call `engine.loadModel(...)` again and crash
        // with "Cannot load model in ModelReady!" (the engine's own
        // load-once state-machine guard). Fixed by checking the engine's
        // *actual* shared state (`isModelLoaded`) instead of a private
        // per-instance flag that can never be true on a fresh instance.
        if (!state.isModelLoaded) {
            val modelFile = File(ModelDownloader.modelsDir(context), "SmolLM2-360M-Instruct-Q4_K_M.gguf")
            // Bridge messages arrive on Main. Network and file I/O must not
            // run there (Android throws NetworkOnMainThreadException).
            withContext(Dispatchers.IO) {
                ModelDownloader.ensureDownloaded(MODEL_URL, modelFile, onProgress = onDownloadProgress)
            }
            onModelLoading()
            engine.loadModel(modelFile.absolutePath)
            // Must be set immediately after loadModel - see InferenceEngine's
            // own "System prompt must be set RIGHT AFTER model loaded!"
            // requirement (InferenceEngineImpl.kt, vendored). Establishes the
            // JSON-only instruction once per model load, not per categorize
            // call (a second setSystemPrompt call would fail that check).
            engine.setSystemPrompt(
                "You are a note-organizing assistant. Always reply with a single JSON object: " +
                    "{\"title\": ..., \"category\": ..., \"tags\": [...], \"summary\": ...}. " +
                    "Every field is required and must be non-empty. No other text."
            )
        }
        return engine
    }

    // A parsed-but-incomplete (blank-field) or unparseable response is a
    // real, observed failure mode of prompting a small on-device model for
    // free-form JSON (no grammar constraints on this platform - see the
    // class doc comment). Each retry is an independent sample (a fresh
    // `sendUserPrompt` call), so a field that came back empty on one
    // attempt often doesn't on the next; 3 attempts keeps worst-case
    // latency bounded while making a fully-blank result rare in practice.

    suspend fun categorize(
        text: String,
        imageDescription: String = "",
        onDownloadProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _ -> },
        onModelLoading: () -> Unit = {},
        onModelReady: () -> Unit = {}
    ): Categorization {
        val engine = engine(onDownloadProgress, onModelLoading)
        onModelReady()
        val noteSection = if (imageDescription.isNotEmpty()) {
            "Note: \"$text\"\nImage content: \"$imageDescription\""
        } else {
            "Note: \"$text\""
        }
        val prompt = """
            $noteSection

            Choose one category by meaning:
            - Personal: family, pets, home life, hobbies, personal moments
            - Work: job, clients, meetings, workplace projects
            - Idea: concepts or things to explore
            - Recipe: food preparation or ingredients
            - Travel: trips, destinations, hotels or transport
            - Reminder: an action or deadline
            - Note: factual notes that fit no category above
            - Other: only when none applies

            Write in the note's language. Produce 2-5 distinct lowercase topic tags;
            never use the category name as a tag. Summarize the meaning briefly rather
            than copying the note verbatim.

            Example input: "Il mio gatto giocava felice in casa"
            Example output: {"title":"Il gatto gioca in casa","category":"Personal","tags":["gatto","animali","casa"],"summary":"Un momento divertente con il gatto."}

            Respond with ONLY a JSON object, nothing else, in this exact shape. Every
            field is required and must be non-empty:
            {"title": "...", "category": "...", "tags": ["..."], "summary": "..."}
        """.trimIndent()

        var best: Categorization? = null
        repeat(MAX_CATEGORIZE_ATTEMPTS) {
            val response = engine.sendUserPrompt(prompt).reduce { accumulator, token -> accumulator + token }
            val result = CategorizationReliability.sanitize(
                parseCategorization(response), text, imageDescription
            )
            if (CategorizationReliability.isComplete(result)) return result
            best = CategorizationReliability.merge(best, result)
        }

        return CategorizationReliability.sanitize(
            CategorizationReliability.fallbackCategorization(best, text, imageDescription),
            text,
            imageDescription
        )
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

        private const val MAX_CATEGORIZE_ATTEMPTS = 3
    }
}
