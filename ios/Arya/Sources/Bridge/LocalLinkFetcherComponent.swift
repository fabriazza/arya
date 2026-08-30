import Foundation
import HotwireNative

private struct FetchMessageData: Decodable {
    let url: String
}

private struct LinkMetadataMessageData: Encodable {
    let title: String
    let description: String
}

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
        guard message.event == "fetch" else { return }
        guard let data: FetchMessageData = message.data(), let url = URL(string: data.url) else {
            reply(to: "fetch", with: LinkMetadataMessageData(title: "", description: ""))
            return
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let html = (try? await Self.fetchHTML(url: url)) ?? ""
            let title = LinkMetadataExtractor.extractTitle(from: html)
            let description = LinkMetadataExtractor.extractDescription(from: html)

            await MainActor.run {
                self?.reply(to: "fetch", with: LinkMetadataMessageData(title: title, description: description))
            }
        }
    }

    private static func fetchHTML(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, _) = try await URLSession.shared.data(for: request)
        return String(data: data, encoding: .utf8) ?? ""
    }
}
