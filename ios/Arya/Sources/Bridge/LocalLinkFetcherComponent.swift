import Foundation
import HotwireNative

private struct FetchMessageData: Decodable {
    let url: String
}

private struct LinkMetadataMessageData: Encodable {
    let title: String
    let description: String
}

private struct RegisterLinksMessageData: Decodable {
    struct Entry: Decodable {
        let url: String
        let title: String?
        let description: String?
    }
    let memoId: String
    let links: [Entry]
}

private struct AckReply: Encodable {}

/// Native counterpart of
/// app/javascript/controllers/bridge/local_link_fetcher_controller.js
/// (6th bridge component, PLAN.md Phase 6 decision 1). Fetches a URL's
/// page and extracts its <title>/meta-description natively (via
/// `LinkMetadataExtractor`) - `URLSession` has no browser-style CORS
/// restriction, unlike a plain JS `fetch()` against an arbitrary
/// third-party site from inside the WKWebView, so this is what makes
/// local ("Full Privacy") mode's link memos reliable for real-world
/// sites. The raw page content (and the URL itself) never reach the
/// server - only the derived title/description feed on-device
/// categorization, mirroring OCR/document extracted text.
///
/// Protocol:
///   web -> native "fetch" { url }
///   native -> web reply(to: "fetch") { title, description }
final class LocalLinkFetcherComponent: BridgeComponent {
    override class var name: String { "local_link_fetcher" }

    override func onReceive(message: Message) {
        switch message.event {
        case "fetch":
            handleFetch(message)
        case "registerLinks":
            handleRegisterLinks(message)
        default:
            break
        }
    }

    private func handleFetch(_ message: Message) {
        guard let data: FetchMessageData = message.data(), let url = URL(string: data.url) else {
            reply(to: "fetch", with: LinkMetadataMessageData(title: "", description: ""))
            return
        }

        // BridgeComponent is main-thread-bound. Keep component reference in a
        // MainActor task; URLSession remains asynchronous and does not block UI.
        // Capturing `self` in Task.detached then forwarding it through
        // MainActor.run violates Swift 6's sendability rules.
        Task { @MainActor [weak self] in
            let html = (try? await Self.fetchHTML(url: url)) ?? ""
            let title = LinkMetadataExtractor.extractTitle(from: html)
            let description = LinkMetadataExtractor.extractDescription(from: html)
            _ = try? await self?.reply(to: "fetch", with: LinkMetadataMessageData(title: title, description: description))
        }
    }

    // Phase 7: persists the raw URL(s) - plus their fetched title/
    // description, mirrored into local metadata - into the manifest. Like
    // typed text, a link has no separate raw file and nothing a cloud job
    // can re-derive it from later (see plans/phase7.md, architecture mapping §5).
    private func handleRegisterLinks(_ message: Message) {
        guard let data: RegisterLinksMessageData = message.data() else { return }
        let entries = data.links.map { (url: $0.url, title: $0.title ?? "", description: $0.description ?? "") }
        LocalMemoStorage.registerLinks(memoId: data.memoId, entries: entries)
        reply(to: "registerLinks", with: AckReply())
    }

    private static func fetchHTML(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, _) = try await URLSession.shared.data(for: request)
        return String(data: data, encoding: .utf8) ?? ""
    }
}
