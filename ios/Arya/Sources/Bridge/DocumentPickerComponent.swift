import HotwireNative
import UIKit
import UniformTypeIdentifiers

private struct PickMessageData: Decodable {
    let memoId: String
}

private struct ExtractedTextMessageData: Encodable {
    let text: String
}

/// Native counterpart of
/// app/javascript/controllers/bridge/document_picker_controller.js (bridge
/// component 4, PLAN.md Phase 4). Same shape as ImagePickerComponent:
/// presents the system document picker, saves the document to
/// app-sandbox storage (never uploaded), runs on-device text extraction
/// (PdfWrapper / PDFKit), and replies with only the extracted text.
///
/// Protocol:
///   web -> native "pick" { memoId }
///   native -> web reply(to: "pick") { text }
///
/// NOTE: same composition reasoning as ImagePickerComponent - see
/// `PickerDelegateHelper` there for why `BridgeComponent` can't directly
/// conform to the `@objc` `UIDocumentPickerDelegate` protocol.
final class DocumentPickerComponent: BridgeComponent {
    override class var name: String { "document_picker" }

    private var pickerDelegate: DocumentPickerDelegateHelper?

    private var presentingViewController: UIViewController? {
        delegate?.destination as? UIViewController
    }

    override func onReceive(message: Message) {
        guard message.event == "pick" else { return }
        guard let data: PickMessageData = message.data() else { return }
        guard let presentingViewController else { return }

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf])
        let helper = DocumentPickerDelegateHelper(memoId: data.memoId) { [weak self] text in
            self?.reply(to: "pick", with: ExtractedTextMessageData(text: text))
            self?.pickerDelegate = nil
        }
        pickerDelegate = helper
        picker.delegate = helper

        presentingViewController.present(picker, animated: true)
    }
}

private final class DocumentPickerDelegateHelper: NSObject, UIDocumentPickerDelegate {
    private let memoId: String
    private let onResult: (String) -> Void

    init(memoId: String, onResult: @escaping (String) -> Void) {
        self.memoId = memoId
        self.onResult = onResult
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let sourceURL = urls.first else {
            onResult("")
            return
        }

        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        let destinationURL = LocalMemoStorage.attachmentURL(memoId: memoId, kind: "document", fileExtension: sourceURL.pathExtension.isEmpty ? "pdf" : sourceURL.pathExtension)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            onResult("")
            return
        }

        LocalMemoStorage.registerAttachment(memoId: memoId, url: destinationURL, kind: "document")
        Task.detached(priority: .userInitiated) {
            let text = (try? PdfWrapper.extractText(pdfPath: destinationURL.path)) ?? ""
            await MainActor.run { self.onResult(text) }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onResult("")
    }
}
