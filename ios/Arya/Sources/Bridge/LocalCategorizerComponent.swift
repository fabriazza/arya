import Foundation
import HotwireNative

private struct CategorizeMessageData: Decodable {
    let text: String
    // Phase 6 decision 7: the on-device image classifier's semantic
    // description (what an image depicts, not what it says) - kept
    // separate from `text` (literal extracted/typed text) all the way
    // through. Empty string when no image was involved.
    let imageDescription: String?
}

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
        guard message.event == "categorize" else { return }
        guard let data: CategorizeMessageData = message.data() else { return }
        let imageDescription = data.imageDescription ?? ""
        guard !data.text.isEmpty || !imageDescription.isEmpty else { return }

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
}
