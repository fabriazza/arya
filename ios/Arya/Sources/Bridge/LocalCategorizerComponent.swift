import Foundation
import HotwireNative

private struct CategorizeMessageData: Decodable {
    let text: String
    let memoId: String
    // Phase 6 decision 7: the on-device image classifier's semantic
    // description (what an image depicts, not what it says) - kept
    // separate from `text` (literal extracted/typed text) all the way
    // through. Empty string when no image was involved.
    let imageDescription: String?
}

private struct RegisterTextMessageData: Decodable {
    let memoId: String
    let text: String
}

private struct ReadTextMessageData: Decodable {
    let memoId: String
}

private struct ReadTextReply: Encodable {
    let text: String
}

private struct AckReply: Encodable {}

/// Native counterpart of
/// app/javascript/controllers/bridge/local_categorizer_controller.js
/// (bridge component 2, PLAN.md Phase 4, revised Phase 6). Runs the
/// on-device LLM (LlmWrapper/SmolLM2) over whatever text the web side
/// assembled (typed text, voice transcript, image OCR text, document
/// extracted text, link title/description, or - since Phase 6 decision 5 -
/// any joined combination of these for an auto-inferred `mixed` memo) and
/// replies with the same `{title, category, tags, summary}` shape as the
/// cloud Categorizer service.
///
/// Protocol:
///   web -> native "categorize" { text, imageDescription }
///   native -> web reply(to: "categorize") Categorization
final class LocalCategorizerComponent: BridgeComponent {
    override class var name: String { "local_categorizer" }

    override func onReceive(message: Message) {
        switch message.event {
        case "categorize":
            handleCategorize(message)
        case "registerText":
            handleRegisterText(message)
        case "readText":
            handleReadText(message)
        default:
            break
        }
    }

    private func handleCategorize(_ message: Message) {
        guard let data: CategorizeMessageData = message.data() else { return }
        let imageDescription = data.imageDescription ?? ""
        guard !data.text.isEmpty || !imageDescription.isEmpty else { return }

        LocalMemoStorage.saveSearchText(
            memoId: data.memoId,
            text: [data.text, imageDescription.isEmpty ? nil : "Image content: \(imageDescription)"].compactMap { $0 }.joined(separator: "\n")
        )

        Task {
            do {
                let categorization = try await LlmWrapper.shared.categorize(
                    text: data.text, imageDescription: imageDescription
                )
                try await reply(to: "categorize", with: categorization)
            } catch {
                NSLog("LocalCategorizerComponent: categorization failed: \(error)")
            }
        }
    }

    // Phase 7: persists the literal typed-text field (content_type "text")
    // into the local content manifest - see plans/phase7.md, architecture mapping §5 and
    // `LocalMemoStorage.writeText`. Every other capture source has a raw
    // file a cloud job can re-derive text from later; typed text has none,
    // so it must be stored verbatim here to survive a future Local ->
    // Cloud transfer.
    private func handleRegisterText(_ message: Message) {
        guard let data: RegisterTextMessageData = message.data() else { return }
        LocalMemoStorage.writeText(memoId: data.memoId, text: data.text)
        reply(to: "registerText", with: AckReply())
    }

    private func handleReadText(_ message: Message) {
        guard let data: ReadTextMessageData = message.data() else { return }
        reply(to: "readText", with: ReadTextReply(text: LocalMemoStorage.localText(memoId: data.memoId)))
    }
}
