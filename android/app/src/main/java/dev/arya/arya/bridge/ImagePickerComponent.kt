package dev.arya.arya.bridge

import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LocalMemoStorage
import dev.arya.arya.ondevice.OcrWrapper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.util.UUID

@Serializable
private data class PickMessageData(val memoId: String)
@Serializable
private data class ExtractedImageMessageData(val text: String, val description: String)

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/image_picker_controller.js (bridge
 * component 3, PLAN.md Phase 4, extended Phase 6 decision 7). Replaces
 * the plain `<input type=file accept="image">` used by cloud mode:
 * presents the system photo picker itself (`PickVisualMedia` -
 * out-of-process, no storage permission needed), saves the image to
 * app-sandbox storage (never uploaded), runs on-device OCR *and*
 * on-device image classification (OcrWrapper/ML Kit), and replies with
 * both as distinct fields. Image bytes never reach the web view or the
 * network.
 *
 * Protocol:
 *   web -> native "pick" { memoId }
 *   native -> web replyTo("pick") { text, description }
 *
 * NOTE: registers the picker launcher via the low-level
 * `ActivityResultRegistry.register` (not the lifecycle-checked
 * `registerForActivityResult`) because this component is created lazily,
 * on first message from the web - by then the destination Fragment may
 * already be past STARTED, which `registerForActivityResult` forbids. A
 * fresh UUID key per pick avoids "already registered" collisions.
 */
class ImagePickerComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        if (message.event != "pick") return
        val data = message.data<PickMessageData>() ?: return

        val activity = delegate.destination.fragment.requireActivity() as FragmentActivity
        val launcher = activity.activityResultRegistry.register(
            "arya-image-picker-${UUID.randomUUID()}",
            ActivityResultContracts.PickVisualMedia()
        ) { uri -> handlePicked(data.memoId, uri) }

        launcher.launch(
            androidx.activity.result.PickVisualMediaRequest(
                ActivityResultContracts.PickVisualMedia.ImageOnly
            )
        )
    }

    private fun handlePicked(memoId: String, uri: Uri?) {
        val context = delegate.destination.fragment.requireContext()
        if (uri == null) {
            replyTo("pick", ExtractedImageMessageData("", ""))
            return
        }

        scope.launch {
            val destination = LocalMemoStorage.attachmentFile(context, memoId, "image", "jpg")
            context.contentResolver.openInputStream(uri)?.use { input ->
                destination.outputStream().use { output -> input.copyTo(output) }
            }
            LocalMemoStorage.registerAttachment(context, memoId, destination, "image")

            val text = try {
                OcrWrapper.recognizeText(destination.absolutePath)
            } catch (e: Exception) {
                ""
            }
            val description = try {
                OcrWrapper.classify(destination.absolutePath)
            } catch (e: Exception) {
                ""
            }
            if (description.isNotEmpty()) {
                LocalMemoStorage.appendImageDescription(context, memoId, description)
            }
            replyTo("pick", ExtractedImageMessageData(text, description))
        }
    }
}
