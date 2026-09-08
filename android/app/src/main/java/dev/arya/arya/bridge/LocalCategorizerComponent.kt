package dev.arya.arya.bridge

import android.util.Log
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LlmWrapper
import dev.arya.arya.ondevice.LocalMemoStorage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable
private data class CategorizeMessageData(val text: String, val imageDescription: String? = null, val memoId: String)

@Serializable
private data class CategorizeReply(
    val state: String,
    val progress: Int? = null,
    val downloadedBytes: Long? = null,
    val totalBytes: Long? = null,
    val title: String? = null,
    val category: String? = null,
    val tags: List<String> = emptyList(),
    val summary: String? = null,
    val error: String? = null
)

@Serializable
private data class RegisterTextMessageData(val memoId: String, val text: String)

@Serializable
private data class ReadTextMessageData(val memoId: String)

@Serializable
private data class ReadTextReply(val text: String)

@Serializable
private class RegisterTextAckReply

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/local_categorizer_controller.js
 * (bridge component 2, PLAN.md Phase 4, revised Phase 6). Runs the
 * on-device LLM (LlmWrapper/SmolLM2) over whatever text the web side
 * assembled (typed text, voice transcript, image OCR text, document
 * extracted text, link title/description, or - since Phase 6 decision 5 -
 * any joined combination of these for an auto-inferred `mixed` memo) and
 * replies with the same `{title, category, tags, summary}` shape as the
 * cloud Categorizer service.
 *
 * Protocol:
 *   web -> native "categorize" { text, imageDescription }
 *   native -> web replyTo("categorize") Categorization
 */
class LocalCategorizerComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        when (message.event) {
            "categorize" -> handleCategorize(message)
            "registerText" -> handleRegisterText(message)
            "readText" -> handleReadText(message)
        }
    }

    private fun handleCategorize(message: Message) {
        val data = message.data<CategorizeMessageData>() ?: return
        val imageDescription = data.imageDescription ?: ""
        if (data.text.isEmpty() && imageDescription.isEmpty()) return

        val context = delegate.destination.fragment.requireContext()
        scope.launch {
            LocalMemoStorage.saveSearchText(
                context, data.memoId,
                listOf(data.text, imageDescription.takeIf { it.isNotEmpty() }?.let { "Image content: $it" }).filterNotNull().joinToString("\n")
            )
            try {
                val categorization = LlmWrapper(context).categorize(
                    data.text,
                    imageDescription,
                    onDownloadProgress = { downloadedBytes, totalBytes ->
                        val progress = if (totalBytes > 0) {
                            ((downloadedBytes * 100) / totalBytes).toInt().coerceIn(0, 100)
                        } else {
                            null
                        }
                        scope.launch {
                            replyTo(
                                "categorize",
                                CategorizeReply(
                                    state = "downloading",
                                    progress = progress,
                                    downloadedBytes = downloadedBytes,
                                    totalBytes = totalBytes.takeIf { it > 0 }
                                )
                            )
                        }
                    },
                    onModelLoading = {
                        scope.launch { replyTo("categorize", CategorizeReply(state = "loading")) }
                    },
                    onModelReady = {
                        scope.launch { replyTo("categorize", CategorizeReply(state = "organizing")) }
                    }
                )
                replyTo(
                    "categorize",
                    CategorizeReply(
                        state = "complete",
                        title = categorization.title,
                        category = categorization.category,
                        tags = categorization.tags,
                        summary = categorization.summary
                    )
                )
            } catch (e: Exception) {
                Log.e("AryaCategorizer", "On-device categorization failed", e)
                replyTo(
                    "categorize",
                    CategorizeReply(state = "error", error = e.message ?: "Unknown model error")
                )
            }
        }
    }

    // Phase 7: persists the literal typed-text field (content_type "text")
    // into the local content manifest - see plans/phase7.md, architecture mapping §5 and
    // `LocalMemoStorage.writeText`. Every other capture source has a raw
    // file a cloud job can re-derive text from later; typed text has none,
    // so it must be stored verbatim here to survive a future Local ->
    // Cloud transfer.
    private fun handleRegisterText(message: Message) {
        val data = message.data<RegisterTextMessageData>() ?: return
        val context = delegate.destination.fragment.requireContext()
        scope.launch {
            LocalMemoStorage.writeText(context, data.memoId, data.text)
            replyTo("registerText", RegisterTextAckReply())
        }
    }

    private fun handleReadText(message: Message) {
        val data = message.data<ReadTextMessageData>() ?: return
        val context = delegate.destination.fragment.requireContext()
        scope.launch {
            replyTo("readText", ReadTextReply(LocalMemoStorage.localText(context, data.memoId)))
        }
    }
}
