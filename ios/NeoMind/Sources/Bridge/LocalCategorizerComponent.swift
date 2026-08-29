import Foundation
import HotwireNative

private struct CategorizeMessageData: Decodable {
    let text: String
}

/// Native counterpart of
/// app/javascript/controllers/bridge/local_categorizer_controller.js
/// (bridge component 2, PLAN.md Phase 4). Runs the on-device LLM
/// (LlmWrapper/SmolLM2) over whatever text the web side assembled (typed
/// text, voice transcript, image OCR text, document extracted text, or the
/// spec section 5.F "mixed" composite string) and replies with the same
/// `{title, category, tags, summary}` shape as the cloud Categorizer
/// service.
///
/// Protocol:
///   web -> native "categorize" { text }
///   native -> web reply(to: "categorize") Categorization
final class LocalCategorizerComponent: BridgeComponent {
    override class var name: String { "local_categorizer" }

    override func onReceive(message: Message) {
        guard message.event == "categorize" else { return }
        guard let data: CategorizeMessageData = message.data(), !data.text.isEmpty else { return }

        Task {
            do {
                let categorization = try await LlmWrapper.shared.categorize(text: data.text)
                try await reply(to: "categorize", with: categorization)
            } catch {
                NSLog("LocalCategorizerComponent: categorization failed: \(error)")
            }
        }
    }
}
