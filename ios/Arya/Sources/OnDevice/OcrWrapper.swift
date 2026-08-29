import UIKit
import Vision

enum OcrError: Error {
    case invalidImage
}

/// Wraps Apple's Vision framework for on-device OCR - spec section 5.D
/// Image Memo local-mode flow. No model download needed (ships with iOS).
/// Chosen over Tesseract per the approved Phase 4 plan (native OCR beats
/// Tesseract.js on size/speed - see PLAN.md's OCR decision). Android's
/// counterpart uses ML Kit Text Recognition v2 for the same reason.
enum OcrWrapper {
    /// Synchronous/blocking - callers should run this off the main thread
    /// (see ImagePickerComponent, which wraps it in `Task.detached`).
    static func recognizeText(imagePath: String) throws -> String {
        guard
            let image = UIImage(contentsOfFile: imagePath),
            let cgImage = image.cgImage
        else {
            throw OcrError.invalidImage
        }

        var recognizedText = ""
        var recognitionError: Error?

        let request = VNRecognizeTextRequest { request, error in
            if let error {
                recognitionError = error
                return
            }
            let observations = request.results as? [VNRecognizedTextObservation] ?? []
            recognizedText = observations
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        if let recognitionError { throw recognitionError }
        return recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
