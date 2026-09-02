import HotwireNative
import PhotosUI
import UIKit

private struct PickMessageData: Decodable {
    let memoId: String
}

private struct ExtractedImageMessageData: Encodable {
    let text: String
    let description: String
}

/// Native counterpart of
/// app/javascript/controllers/bridge/image_picker_controller.js (bridge
/// component 3, PLAN.md Phase 4, extended Phase 6 decision 7). Replaces
/// the plain `<input type=file accept="image/*">` used by cloud mode:
/// presents the system photo picker itself (`PHPickerViewController` -
/// out-of-process, no photo-library permission prompt needed), saves the
/// image to app-sandbox storage (never uploaded), runs on-device OCR
/// *and* on-device image classification (OcrWrapper / Vision framework),
/// and replies with both as distinct fields. Image bytes never reach the
/// web view or the network.
///
/// Protocol:
///   web -> native "pick" { memoId }
///   native -> web reply(to: "pick") { text, description }
///
/// NOTE: `BridgeComponent` is a plain Swift class (not NSObject-derived),
/// so it can't itself conform to the `@objc` `PHPickerViewControllerDelegate`
/// protocol - `PickerDelegateHelper` below is a small composed NSObject
/// that does that job and forwards the result back here.
final class ImagePickerComponent: BridgeComponent {
    override class var name: String { "image_picker" }

    private var pickerDelegate: PickerDelegateHelper?

    private var presentingViewController: UIViewController? {
        delegate?.destination as? UIViewController
    }

    override func onReceive(message: Message) {
        guard message.event == "pick" else { return }
        guard let data: PickMessageData = message.data() else { return }
        guard let presentingViewController else { return }

        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1

        let picker = PHPickerViewController(configuration: configuration)
        let helper = PickerDelegateHelper(memoId: data.memoId) { [weak self] text, description in
            self?.reply(to: "pick", with: ExtractedImageMessageData(text: text, description: description))
            self?.pickerDelegate = nil
        }
        pickerDelegate = helper
        picker.delegate = helper

        presentingViewController.present(picker, animated: true)
    }
}

private final class PickerDelegateHelper: NSObject, PHPickerViewControllerDelegate {
    private let memoId: String
    private let onResult: (String, String) -> Void

    init(memoId: String, onResult: @escaping (String, String) -> Void) {
        self.memoId = memoId
        self.onResult = onResult
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        guard let provider = results.first?.itemProvider else {
            onResult("", "")
            return
        }

        provider.loadObject(ofClass: UIImage.self) { [memoId, onResult] object, _ in
            guard let image = object as? UIImage, let jpegData = image.jpegData(compressionQuality: 0.9) else {
                onResult("", "")
                return
            }

            let url = LocalMemoStorage.attachmentURL(memoId: memoId, kind: "image", fileExtension: "jpg")
            try? jpegData.write(to: url)
            LocalMemoStorage.registerAttachment(memoId: memoId, url: url, kind: "image")

            Task.detached(priority: .userInitiated) {
                let text = (try? OcrWrapper.recognizeText(imagePath: url.path)) ?? ""
                let description = (try? OcrWrapper.classify(imagePath: url.path)) ?? ""
                if !description.isEmpty {
                    LocalMemoStorage.appendImageDescription(memoId: memoId, description: description)
                }
                await MainActor.run { onResult(text, description) }
            }
        }
    }
}
