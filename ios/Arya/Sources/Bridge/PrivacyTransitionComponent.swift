import AVKit
import HotwireNative
import PDFKit
import UIKit

private struct LocalContentRequest: Decodable { let memoId: String }
private struct PreviewRequest: Decodable { let memoId: String; let kind: String; let index: Int }
private struct LocalTextReply: Encodable { let text: String }
private struct LocalLinksReply: Encodable { let links: [String] }
private struct TransferRequest: Decodable { let memoId: String; let direction: String; let capability: String; let baseUrl: String }
private struct TransferReply: Encodable { let success: Bool; let error: String? }

/// Server response shape for `POST /privacy_transitions/to_local_manifest`
/// (see `PrivacyTransitionsController#to_local_manifest`).
private struct CloudManifest: Decodable {
    struct Attachment: Decodable { let filename: String; let contentType: String; let byteSize: Int; let url: String }

    let memoId: String
    let textContent: String?
    let linkUrls: [String]
    let metadata: [String: AnyDecodableValue]
    let audio: Attachment?
    let images: [Attachment]
    let documents: [Attachment]
    let finalizationCapability: String

    enum CodingKeys: String, CodingKey {
        case memoId = "memo_id", textContent = "text_content", linkUrls = "link_urls"
        case metadata, audio, images, documents
        case finalizationCapability = "finalization_capability"
    }
}

/// Minimal permissive JSON value decoder - the manifest's `metadata` field
/// is opaque, sanitized server-side JSON (image/link descriptions) that's
/// only ever re-serialized verbatim into the local SQLite `metadata`
/// column, never inspected field-by-field here.
private enum AnyDecodableValue: Decodable {
    case null, bool(Bool), number(Double), string(String), array([AnyDecodableValue]), object([String: AnyDecodableValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([AnyDecodableValue].self) { self = .array(value) }
        else if let value = try? container.decode([String: AnyDecodableValue].self) { self = .object(value) }
        else { self = .null }
    }

    var jsonObject: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        case .array(let value): return value.map(\.jsonObject)
        case .object(let value): return value.mapValues(\.jsonObject)
        }
    }
}

/// Read-only sandbox access plus capability transfer coordination. File
/// paths are never returned to WebKit; preview receives only a memo id/
/// kind/index. See PHASE7_ARCHITECTURE.md for the full transfer protocol.
final class PrivacyTransitionComponent: BridgeComponent {
    override class var name: String { "privacy_transition" }

    override func onReceive(message: Message) {
        switch message.event {
        case "readText":
            guard let request: LocalContentRequest = message.data() else { return }
            reply(to: "readText", with: LocalTextReply(text: LocalMemoStorage.localText(memoId: request.memoId)))
        case "readLinks":
            guard let request: LocalContentRequest = message.data() else { return }
            reply(to: "readLinks", with: LocalLinksReply(links: LocalMemoStorage.localLinks(memoId: request.memoId)))
        case "preview":
            guard let request: PreviewRequest = message.data() else { return }
            preview(request)
        case "clearLocalMemo":
            guard let request: LocalContentRequest = message.data() else { return }
            LocalMemoStorage.clearManifest(memoId: request.memoId)
            reply(to: "clearLocalMemo", with: TransferReply(success: true, error: nil))
        case "transfer":
            guard let request: TransferRequest = message.data() else { return }
            Task { await transfer(request) }
        default:
            break
        }
    }

    private func preview(_ request: PreviewRequest) {
        guard let path = LocalMemoStorage.localPath(memoId: request.memoId, kind: request.kind, index: request.index),
              let presenter = delegate?.destination as? UIViewController else { return }
        let url = URL(fileURLWithPath: path)
        if request.kind == "audio" {
            let player = AVPlayerViewController(); player.player = AVPlayer(url: url); presenter.present(player, animated: true) { player.player?.play() }
        } else if request.kind == "document" {
            let controller = UIViewController(); let pdf = PDFView(frame: controller.view.bounds); pdf.autoresizingMask = [.flexibleWidth, .flexibleHeight]; pdf.document = PDFDocument(url: url); controller.view.addSubview(pdf); presenter.present(controller, animated: true)
        } else if let image = UIImage(contentsOfFile: path) {
            let controller = UIViewController(); let view = UIImageView(image: image); view.contentMode = .scaleAspectFit; view.frame = controller.view.bounds; view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; controller.view.addSubview(view); presenter.present(controller, animated: true)
        }
    }

    // MARK: - Transfer

    private func transfer(_ request: TransferRequest) async {
        switch request.direction {
        case "to_cloud":
            await transferToCloud(request)
        case "to_local":
            await transferToLocal(request)
        default:
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "unknown transfer direction"))
        }
    }

    // MARK: Local -> Cloud (native multipart upload)

    private func transferToCloud(_ request: TransferRequest) async {
        guard let url = URL(string: request.baseUrl + "/privacy_transitions/to_cloud") else {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "invalid server URL")); return
        }

        let manifest = LocalMemoStorage.contentManifest(memoId: request.memoId)
        let boundary = "Arya-\(UUID().uuidString)"
        let body = MultipartFormData.build(boundary: boundary, manifest: manifest)

        var httpRequest = URLRequest(url: url)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("Bearer \(request.capability)", forHTTPHeaderField: "Authorization")
        httpRequest.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        httpRequest.httpBody = body

        do {
            let (_, response) = try await URLSession.shared.data(for: httpRequest)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "upload failed")); return
            }
        } catch {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "upload failed: \(error.localizedDescription)")); return
        }

        // Second-stage consent: only remove the on-device copy after the
        // user explicitly confirms the cloud upload succeeded and they
        // want the local sandbox copy deleted (see plans/phase7.md).
        let shouldDelete = await confirm(
            "Upload finished. Arya Cloud now has this memo's content. " +
            "Delete the copy stored only on this device?"
        )
        if shouldDelete {
            LocalMemoStorage.clearManifest(memoId: request.memoId)
        }
        _ = try? await reply(to: "transfer", with: TransferReply(success: true, error: nil))
    }

    // MARK: Cloud -> Local (manifest download + atomic promote + finalize)

    private func transferToLocal(_ request: TransferRequest) async {
        guard let manifestURL = URL(string: request.baseUrl + "/privacy_transitions/to_local_manifest") else {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "invalid server URL")); return
        }

        var manifestRequest = URLRequest(url: manifestURL)
        manifestRequest.httpMethod = "POST"
        manifestRequest.setValue("Bearer \(request.capability)", forHTTPHeaderField: "Authorization")

        let manifest: CloudManifest
        do {
            let (data, response) = try await URLSession.shared.data(for: manifestRequest)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "could not fetch cloud manifest")); return
            }
            manifest = try JSONDecoder().decode(CloudManifest.self, from: data)
        } catch {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "could not fetch cloud manifest: \(error.localizedDescription)")); return
        }

        // Stage every download in a scratch directory first - only promote
        // (move into the real sandbox paths) once every single download
        // has succeeded, so a failed/partial download never corrupts an
        // existing local manifest.
        let stagingDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }

        do {
            let stagedAudioPath: URL?
            if let audio = manifest.audio {
                stagedAudioPath = try await download(audio, to: stagingDirectory)
            } else {
                stagedAudioPath = nil
            }
            let stagedImagePaths = try await withThrowingTaskGroupOrdered(manifest.images) { try await self.download($0, to: stagingDirectory) }
            let stagedDocumentPaths = try await withThrowingTaskGroupOrdered(manifest.documents) { try await self.download($0, to: stagingDirectory) }

            // Every download succeeded - promote into the real per-memo
            // sandbox directory (collision-safe filenames, same convention
            // as the on-device capture bridges).
            let finalAudioPath = try stagedAudioPath.map { try promote(from: $0, memoId: manifest.memoId, kind: "audio") }
            let finalImagePaths = try stagedImagePaths.map { try promote(from: $0, memoId: manifest.memoId, kind: "image") }
            let finalDocumentPaths = try stagedDocumentPaths.map { try promote(from: $0, memoId: manifest.memoId, kind: "document") }

            let metadataImages = arrayOfStringDicts(manifest.metadata["images"])
            let metadataLinks = arrayOfStringDicts(manifest.metadata["links"])

            LocalMemoStorage.replaceContent(
                memoId: manifest.memoId, text: manifest.textContent, linkUrls: manifest.linkUrls,
                audioPath: finalAudioPath, imagePaths: finalImagePaths, documentPaths: finalDocumentPaths,
                metadataImages: metadataImages, metadataLinks: metadataLinks
            )
        } catch {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "download failed: \(error.localizedDescription)"))
            return
        }

        // Second-stage consent, after a fully successful local download:
        // only now ask the user to confirm removing the sensitive content
        // from Arya Cloud.
        let shouldFinalize = await confirm(
            "Content downloaded to this device. Remove it from Arya Cloud now?"
        )
        guard shouldFinalize else {
            _ = try? await reply(to: "transfer", with: TransferReply(success: true, error: "Downloaded locally; cloud content was left untouched."))
            return
        }

        guard let finalizeURL = URL(string: request.baseUrl + "/privacy_transitions/finalize_to_local") else {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "invalid server URL")); return
        }
        var finalizeRequest = URLRequest(url: finalizeURL)
        finalizeRequest.httpMethod = "POST"
        finalizeRequest.setValue("Bearer \(manifest.finalizationCapability)", forHTTPHeaderField: "Authorization")

        do {
            let (_, response) = try await URLSession.shared.data(for: finalizeRequest)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "downloaded locally, but could not finalize cloud removal")); return
            }
        } catch {
            _ = try? await reply(to: "transfer", with: TransferReply(success: false, error: "downloaded locally, but could not finalize cloud removal: \(error.localizedDescription)")); return
        }

        _ = try? await reply(to: "transfer", with: TransferReply(success: true, error: nil))
    }

    private func download(_ attachment: CloudManifest.Attachment, to directory: URL) async throws -> URL {
        guard let remoteURL = URL(string: attachment.url) else { throw TransferError.invalidURL }
        let (data, response) = try await URLSession.shared.data(from: remoteURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw TransferError.downloadFailed }

        let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathComponent(attachment.filename)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination)
        return destination
    }

    private func promote(from stagedURL: URL, memoId: String, kind: String) throws -> String {
        let fileExtension = stagedURL.pathExtension.isEmpty ? "bin" : stagedURL.pathExtension
        let destination = LocalMemoStorage.attachmentURL(memoId: memoId, kind: kind, fileExtension: fileExtension)
        try FileManager.default.moveItem(at: stagedURL, to: destination)
        return destination.path
    }

    private func arrayOfStringDicts(_ value: AnyDecodableValue?) -> [[String: String]] {
        guard case .array(let items)? = value else { return [] }
        return items.compactMap { item -> [String: String]? in
            guard case .object(let fields) = item else { return nil }
            var result: [String: String] = [:]
            for (key, fieldValue) in fields {
                if case .string(let stringValue) = fieldValue { result[key] = stringValue }
            }
            return result
        }
    }

    @MainActor
    private func confirm(_ message: String) async -> Bool {
        guard let presenter = delegate?.destination as? UIViewController else { return false }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: "Arya", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Not now", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "Confirm", style: .destructive) { _ in continuation.resume(returning: true) })
            presenter.present(alert, animated: true)
        }
    }

    private enum TransferError: Error { case invalidURL, downloadFailed }
}

/// Downloads a list of attachments while preserving their original order
/// (task groups don't otherwise guarantee completion order).
private func withThrowingTaskGroupOrdered<Attachment: Sendable>(
    _ items: [Attachment], _ operation: @escaping (Attachment) async throws -> URL
) async throws -> [URL] {
    guard !items.isEmpty else { return [] }
    var results = [URL?](repeating: nil, count: items.count)
    try await withThrowingTaskGroup(of: (Int, URL).self) { group in
        for (index, item) in items.enumerated() {
            group.addTask { (index, try await operation(item)) }
        }
        for try await (index, url) in group {
            results[index] = url
        }
    }
    return results.compactMap { $0 }
}

/// Builds a `multipart/form-data` body for the Local -> Cloud upload from a
/// snapshot manifest - see `PrivacyTransitionsController#to_cloud`'s
/// expected `memo[...]` parts.
private enum MultipartFormData {
    static func build(boundary: String, manifest: LocalMemoStorage.ContentManifest) -> Data {
        var body = Data()

        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        func appendFile(_ name: String, path: String) {
            guard let data = FileManager.default.contents(atPath: path) else { return }
            let filename = (path as NSString).lastPathComponent
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(mimeType(for: filename))\r\n\r\n".data(using: .utf8)!)
            body.append(data)
            body.append("\r\n".data(using: .utf8)!)
        }

        if let text = manifest.text, !text.isEmpty { appendField("memo[text_content]", text) }
        for link in manifest.linkUrls { appendField("memo[link_urls][]", link) }
        for description in manifest.imageDescriptions { appendField("memo[image_descriptions][]", description) }
        if let audioPath = manifest.audioPath { appendFile("memo[audio]", path: audioPath) }
        for path in manifest.imagePaths { appendFile("memo[images][]", path: path) }
        for path in manifest.documentPaths { appendFile("memo[documents][]", path: path) }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    private static func mimeType(for filename: String) -> String {
        switch (filename as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "heic": return "image/heic"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "pdf": return "application/pdf"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        default: return "application/octet-stream"
        }
    }
}
