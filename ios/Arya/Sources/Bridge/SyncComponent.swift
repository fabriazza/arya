import Foundation
import HotwireNative

private struct ApplyPullMessageData: Decodable {
    let memos: [SyncMemoPayload]
    let deletions: [String]
    let cursor: String?
}

private struct PushResultMessageData: Decodable {
    let id: String
    let success: Bool
}

private struct QueueChangeMessageData: Decodable {
    let method: String
    let path: String
    let params: [String: ParamValue]
}

private struct PullStateReply: Encodable {
    let updatedSince: String?
}

private struct ApplyPullReply: Encodable {
    let pulled: Int
}

private struct ChangePayload: Encodable {
    let id: String
    let method: String
    let path: String
    let params: [String: ParamValue]
}

private struct PendingChangesReply: Encodable {
    let changes: [ChangePayload]
}

private struct AckReply: Encodable {}

/// Native counterpart of
/// app/javascript/controllers/bridge/sync_controller.js (Phase 5's 5th
/// bridge component - see PLAN.md Phase 5). Purely data-plane: reads/
/// writes the on-device SQLite index (`LocalMemoStorage`'s Phase 5
/// additions) - all actual networking happens on the web side. See the JS
/// file's comment for why: the vendored @hotwired/hotwire-native-bridge
/// library only supports web-initiated messages (native never
/// spontaneously pushes one), so every step is a web -> native request
/// this component replies to, even though conceptually "native tells web
/// what to sync."
///
/// Protocol (see sync_controller.js for the full step-by-step):
///   web -> native "pullState"      {}                       -> { updatedSince }
///   web -> native "applyPull"      { memos, deletions, cursor } -> { pulled }
///   web -> native "pendingChanges" {}                       -> { changes }
///   web -> native "pushResult"     { id, success }          -> {} (ack)
///   web -> native "queueChange"    { method, path, params } -> {} (ack)
///
/// PLAN.md decision 4: the only "visible proof" this phase is a log line
/// after each pull/push - no new native screen.
final class SyncComponent: BridgeComponent {
    override class var name: String { "sync" }

    override func onReceive(message: Message) {
        switch message.event {
        case "pullState":
            handlePullState(message)
        case "applyPull":
            handleApplyPull(message)
        case "pendingChanges":
            handlePendingChanges(message)
        case "pushResult":
            handlePushResult(message)
        case "queueChange":
            handleQueueChange(message)
        default:
            break
        }
    }

    private func handlePullState(_ message: Message) {
        reply(to: "pullState", with: PullStateReply(updatedSince: LocalMemoStorage.latestUpdatedAt()))
    }

    private func handleApplyPull(_ message: Message) {
        guard let data: ApplyPullMessageData = message.data() else { return }

        LocalMemoStorage.applySync(data.memos, deletions: data.deletions, cursor: data.cursor)
        NSLog("Arya sync: pulled \(data.memos.count), deleted \(data.deletions.count)")
        reply(to: "applyPull", with: ApplyPullReply(pulled: data.memos.count))
    }

    private func handlePendingChanges(_ message: Message) {
        let changes = LocalMemoStorage.pendingChanges().map {
            ChangePayload(id: $0.id, method: $0.method, path: $0.path, params: $0.params)
        }
        reply(to: "pendingChanges", with: PendingChangesReply(changes: changes))
    }

    private func handlePushResult(_ message: Message) {
        guard let data: PushResultMessageData = message.data() else { return }

        LocalMemoStorage.markPushResult(id: data.id, success: data.success)
        NSLog("Arya sync: pushed \(data.id) (\(data.success ? "ok" : "failed, will retry"))")
        reply(to: "pushResult", with: AckReply())
    }

    private func handleQueueChange(_ message: Message) {
        guard let data: QueueChangeMessageData = message.data() else { return }

        LocalMemoStorage.queueChange(method: data.method, path: data.path, params: data.params)
        reply(to: "queueChange", with: AckReply())
    }
}
