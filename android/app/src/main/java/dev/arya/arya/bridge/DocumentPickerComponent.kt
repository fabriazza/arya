package dev.arya.arya.bridge

import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LocalMemoStorage
import dev.arya.arya.ondevice.PdfWrapper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.util.UUID

@Serializable
private data class DocumentPickMessageData(val memoId: String)
@Serializable
private data class DocumentExtractedTextMessageData(val text: String)

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/document_picker_controller.js (bridge
 * component 4, PLAN.md Phase 4). Same shape as ImagePickerComponent:
 * presents the system document picker (`OpenDocument`), saves the
 * document to app-sandbox storage (never uploaded), runs on-device text
 * extraction (PdfWrapper/pdfbox-android), and replies with only the
 * extracted text.
 *
 * Protocol:
 *   web -> native "pick" { memoId }
 *   native -> web replyTo("pick") { text }
 *
 * NOTE: see ImagePickerComponent for why this uses the low-level
 * `ActivityResultRegistry.register` instead of `registerForActivityResult`.
 */
class DocumentPickerComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        if (message.event != "pick") return
        val data = message.data<DocumentPickMessageData>() ?: return

        val activity = delegate.destination.fragment.requireActivity() as FragmentActivity
        val launcher = activity.activityResultRegistry.register(
            "arya-document-picker-${UUID.randomUUID()}",
            ActivityResultContracts.OpenDocument()
        ) { uri -> handlePicked(data.memoId, uri) }

        launcher.launch(arrayOf("application/pdf"))
    }

    private fun handlePicked(memoId: String, uri: Uri?) {
        val context = delegate.destination.fragment.requireContext()
        if (uri == null) {
            replyTo("pick", DocumentExtractedTextMessageData(""))
            return
        }

        scope.launch {
            val destination = LocalMemoStorage.attachmentFile(context, memoId, "document", "pdf")
            context.contentResolver.openInputStream(uri)?.use { input ->
                destination.outputStream().use { output -> input.copyTo(output) }
            }
            LocalMemoStorage.registerAttachment(context, memoId, destination, "document")

            val text = try {
                PdfWrapper.extractText(context, destination.absolutePath)
            } catch (e: Exception) {
                ""
            }
            replyTo("pick", DocumentExtractedTextMessageData(text))
        }
    }
}
