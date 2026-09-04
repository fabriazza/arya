package dev.arya.arya.bridge

import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.AudioRecorder
import dev.arya.arya.ondevice.LocalSearchResult
import dev.arya.arya.ondevice.LocalSemanticSearch
import dev.arya.arya.ondevice.WhisperWrapper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.io.File
import java.util.UUID

@Serializable private data class SemanticQuery(val query: String)
@Serializable private data class SemanticSearchReply(val results: List<LocalSearchResult>, val error: String? = null)
@Serializable private data class SemanticTranscriptReply(val transcript: String)
@Serializable private class SemanticAck

class SemanticSearchComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val recorder = AudioRecorder()
    private var audioFile: File? = null
    private val context get() = delegate.destination.fragment.requireContext()

    override fun onReceive(message: Message) {
        when (message.event) {
            "search" -> {
                val data = message.data<SemanticQuery>() ?: return
                scope.launch {
                    try {
                        replyTo("search", SemanticSearchReply(LocalSemanticSearch.search(context, data.query)))
                    } catch (error: Exception) {
                        replyTo("search", SemanticSearchReply(emptyList(), "On-device search failed: ${error.message}"))
                    }
                }
            }
            "startVoice" -> scope.launch {
                val file = File(context.cacheDir, "arya-search-${UUID.randomUUID()}.wav")
                audioFile = file
                recorder.startRecording(file) { }
            }
            "stopVoice" -> scope.launch {
                recorder.stopRecording()
                val file = audioFile
                audioFile = null
                val transcript = if (file == null) "" else try { WhisperWrapper(context).transcribe(file.absolutePath) } catch (_: Exception) { "" }
                file?.delete()
                replyTo("stopVoice", SemanticTranscriptReply(transcript))
            }
            "deleteModel" -> scope.launch {
                LocalSemanticSearch.deleteModel(context)
                replyTo("deleteModel", SemanticAck())
            }
        }
    }
}
