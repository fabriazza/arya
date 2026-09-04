package dev.arya.arya.bridge

import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LocalMemoStorage
import dev.arya.arya.ondevice.ParamValue
import dev.arya.arya.ondevice.SyncMemoPayload
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import android.util.Log

@Serializable
private data class ApplyPullMessageData(
    val memos: List<SyncMemoPayload>,
    val deletions: List<String> = emptyList(),
    val cursor: String? = null
)

@Serializable
private data class PushResultMessageData(val id: String, val success: Boolean)

@Serializable
private data class QueueChangeMessageData(
    val method: String,
    val path: String,
    val params: Map<String, ParamValue>
)

@Serializable
private data class PullStateReply(val updatedSince: String?)

@Serializable
private data class ApplyPullReply(val pulled: Int)

@Serializable
private data class ChangePayload(
    val id: String,
    val method: String,
    val path: String,
    val params: Map<String, ParamValue>
)

@Serializable
private data class PendingChangesReply(val changes: List<ChangePayload>)

@Serializable
private class AckReply

/**
 * Native counterpart of
 * app/javascript/controllers/bridge/sync_controller.js (Phase 5's 5th
 * bridge component - see PLAN.md Phase 5). Purely data-plane: reads/writes
 * the on-device SQLite index (`LocalMemoStorage`'s Phase 5 additions) -
 * all actual networking happens on the web side. See the JS file's comment
 * for why: the vendored @hotwired/hotwire-native-bridge library only
 * supports web-initiated messages (native never spontaneously pushes
 * one), so every step is a web -> native request this component replies
 * to, even though conceptually "native tells web what to sync."
 *
 * Protocol (see sync_controller.js for the full step-by-step):
 *   web -> native "pullState"      {}                       -> { updatedSince }
 *   web -> native "applyPull"      { memos, deletions, cursor } -> { pulled }
 *   web -> native "pendingChanges" {}                       -> { changes }
 *   web -> native "pushResult"     { id, success }          -> {} (ack)
 *   web -> native "queueChange"    { method, path, params } -> {} (ack)
 *
 * PLAN.md decision 4: the only "visible proof" this phase is a log line
 * after each pull/push - no new native screen.
 */
class SyncComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        when (message.event) {
            "pullState" -> handlePullState()
            "applyPull" -> handleApplyPull(message)
            "pendingChanges" -> handlePendingChanges()
            "pushResult" -> handlePushResult(message)
            "queueChange" -> handleQueueChange(message)
        }
    }

    private val context get() = delegate.destination.fragment.requireContext()

    private fun handlePullState() {
        scope.launch {
            val updatedSince = LocalMemoStorage.latestUpdatedAt(context)
            replyTo("pullState", PullStateReply(updatedSince))
        }
    }

    private fun handleApplyPull(message: Message) {
        val data = message.data<ApplyPullMessageData>() ?: return

        scope.launch {
            LocalMemoStorage.applySync(context, data.memos, data.deletions, data.cursor)
            Log.i("AryaSync", "pulled ${data.memos.size}, deleted ${data.deletions.size}")
            replyTo("applyPull", ApplyPullReply(data.memos.size))
        }
    }

    private fun handlePendingChanges() {
        scope.launch {
            val changes = LocalMemoStorage.pendingChanges(context).map {
                ChangePayload(it.id, it.method, it.path, it.params)
            }
            replyTo("pendingChanges", PendingChangesReply(changes))
        }
    }

    private fun handlePushResult(message: Message) {
        val data = message.data<PushResultMessageData>() ?: return

        scope.launch {
            LocalMemoStorage.markPushResult(context, data.id, data.success)
            Log.i("AryaSync", "pushed ${data.id} (${if (data.success) "ok" else "failed, will retry"})")
            replyTo("pushResult", AckReply())
        }
    }

    private fun handleQueueChange(message: Message) {
        val data = message.data<QueueChangeMessageData>() ?: return

        scope.launch {
            LocalMemoStorage.queueChange(context, data.method, data.path, data.params)
            replyTo("queueChange", AckReply())
        }
    }
}
