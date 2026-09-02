package dev.arya.arya.bridge

import androidx.fragment.app.Fragment
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.AudioRecorder
import dev.arya.arya.ondevice.LocalMemoStorage
import dev.arya.arya.ondevice.WhisperWrapper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable
private data class StartMessageData(val memoId: String)
@Serializable
private data class TranscriptMessageData(val transcript: String)

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/recorder_controller.js (bridge
 * component 1, PLAN.md Phase 4). Captures audio directly via AudioRecord
 * (AudioRecorder.kt) to app-sandbox storage (never uploaded) and runs
 * on-device STT (WhisperWrapper) - only the transcript text crosses back
 * over the bridge, raw audio bytes never do.
 *
 * Protocol:
 *   web -> native "start" { memoId }
 *   web -> native "stop"  {}
 *   native -> web replyTo("stop") { transcript }
 */
class RecorderComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val recorder = AudioRecorder()
    private var currentMemoId: String? = null
    private var currentAudioFile: java.io.File? = null

    private val fragment: Fragment
        get() = delegate.destination.fragment

    override fun onReceive(message: Message) {
        when (message.event) {
            "start" -> handleStart(message)
            "stop" -> handleStop()
        }
    }

    private fun handleStart(message: Message) {
        val data = message.data<StartMessageData>() ?: return
        currentMemoId = data.memoId
        val audioFile = LocalMemoStorage.attachmentFile(fragment.requireContext(), data.memoId, "audio", "wav")
        currentAudioFile = audioFile

        scope.launch {
            recorder.startRecording(audioFile) { }
        }
    }

    private fun handleStop() {
        val memoId = currentMemoId ?: return
        val audioFile = currentAudioFile ?: return
        val context = fragment.requireContext()

        scope.launch {
            recorder.stopRecording()
            LocalMemoStorage.registerAudio(context, memoId, audioFile)
            val transcript = try {
                WhisperWrapper(context).transcribe(audioFile.absolutePath)
            } catch (e: Exception) {
                ""
            }
            replyTo("stop", TranscriptMessageData(transcript))
        }
    }
}
