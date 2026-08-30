import UIKit
import Vision

enum OcrError: Error {
    case invalidImage
}

/// Wraps Apple's Vision framework for on-device OCR *and* (Phase 6,
/// decision 7) semantic image classification - spec section 5.D Image
/// Memo local-mode flow. No model download needed (both `VNRecognizeTextRequest`
/// and `VNClassifyImageRequest` ship with iOS). OCR chosen over Tesseract
/// per the approved Phase 4 plan (native OCR beats Tesseract.js on size/
/// speed - see PLAN.md's OCR decision). Android's counterpart uses ML Kit
/// Text Recognition + Image Labeling for the same reasons.
enum OcrWrapper {
    /// Top-N confident labels to keep when synthesizing a description -
    /// picked pragmatically (Phase 6 decision 7 left this unspecified),
    /// not from any spec requirement.
    private static let maxLabels = 3
    private static let minConfidence: Float = 0.3

    /// Synchronous/blocking - callers should run this off the main thread
    /// (see ImagePickerComponent, which wraps it in `Task.detached`).
    static func recognizeText(imagePath: String) throws -> String {
        let handler = try imageRequestHandler(imagePath: imagePath)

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

        try handler.perform([request])

        if let recognitionError { throw recognitionError }
        return recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// On-device image classification (Phase 6 decision 7): synthesizes a
    /// short, comma-joined description from the top confident labels
    /// ("cat, pet, animal") - a *distinct* signal from OCR text, used even
    /// when an image has no legible text in it at all (e.g. a photo of a
    /// cat). Returns "" if nothing clears `minConfidence`, same
    /// error-swallowing convention as `recognizeText`'s callers.
    static func classify(imagePath: String) throws -> String {
        let handler = try imageRequestHandler(imagePath: imagePath)

        var labels: [String] = []
        var classificationError: Error?

        let request = VNClassifyImageRequest { request, error in
            if let error {
                classificationError = error
                return
            }
            let observations = request.results as? [VNClassificationObservation] ?? []
            labels = observations
                .filter { $0.confidence >= minConfidence }
                .sorted { $0.confidence > $1.confidence }
                .prefix(maxLabels)
                .map(\.identifier)
        }

        try handler.perform([request])

        if let classificationError { throw classificationError }
        return labels.joined(separator: ", ")
    }

    private static func imageRequestHandler(imagePath: String) throws -> VNImageRequestHandler {
        guard
            let image = UIImage(contentsOfFile: imagePath),
            let cgImage = image.cgImage
        else {
            throw OcrError.invalidImage
        }
        return VNImageRequestHandler(cgImage: cgImage, options: [:])
    }
}
