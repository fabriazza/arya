package dev.arya.arya.bridge

import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.Categorization
import dev.arya.arya.ondevice.LlmWrapper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable
private data class CategorizeMessageData(val text: String)

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/local_categorizer_controller.js
 * (bridge component 2, PLAN.md Phase 4). Runs the on-device LLM
 * (LlmWrapper/SmolLM2) over whatever text the web side assembled (typed
 * text, voice transcript, image OCR text, document extracted text, or the
 * spec section 5.F "mixed" composite string) and replies with the same
 * `{title, category, tags, summary}` shape as the cloud Categorizer
 * service.
 *
 * Protocol:
 *   web -> native "categorize" { text }
 *   native -> web replyTo("categorize") Categorization
 */
class LocalCategorizerComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        if (message.event != "categorize") return
        val data = message.data<CategorizeMessageData>() ?: return
        if (data.text.isEmpty()) return

        val context = delegate.destination.fragment.requireContext()
        scope.launch {
            val categorization = try {
                LlmWrapper(context).categorize(data.text)
            } catch (e: Exception) {
                Categorization(title = "", category = "Other", tags = emptyList(), summary = "")
            }
            replyTo("categorize", categorization)
        }
    }
}
