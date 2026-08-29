import WhisperKit

/// Wraps WhisperKit (CoreML-accelerated whisper) for on-device speech-to-text
/// - spec section 2/5.A voice-memo local-mode flow, satisfied via WhisperKit
/// instead of raw whisper.cpp (see PLAN.md's iOS STT library choice).
///
/// Multilingual `base` model (NOT `base.en`) - auto-downloaded by WhisperKit
/// itself on first use (spec section 9 "app must handle downloads
/// transparently"), no manual download-management code needed here. See
/// PLAN.md's language note for why multilingual, including Italian support.
actor WhisperWrapper {
    static let shared = WhisperWrapper()

    private var pipeline: WhisperKit?

    private func loadedPipeline() async throws -> WhisperKit {
        if let pipeline { return pipeline }

        let pipeline = try await WhisperKit(WhisperKitConfig(model: "base"))
        self.pipeline = pipeline
        return pipeline
    }

    /// Transcribes an on-device audio file (wav/mp3/m4a/flac) and returns
    /// the recognized text - language is auto-detected by whisper.
    func transcribe(audioPath: String) async throws -> String {
        let pipeline = try await loadedPipeline()
        let results = try await pipeline.transcribe(audioPath: audioPath)
        return results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
