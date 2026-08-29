import XCTest
@testable import NeoMind

/// Exercises WhisperWrapper against a real bundled speech fixture
/// (test_fixtures/on_device/speech_sample.wav, macOS `say` TTS output for
/// "Buy milk, eggs, and bread" - see test_fixtures/on_device/README.md).
///
/// NOTE: on first run this downloads WhisperKit's multilingual `base`
/// CoreML model (~148MB) over the network - see PLAN.md's STT model
/// choice/language note. Subsequent runs reuse the cached model in the
/// Simulator's app container, so only the first run is slow.
final class WhisperWrapperTests: XCTestCase {
    func testTranscribesBundledSpeechFixture() async throws {
        guard let audioPath = Bundle(for: Self.self).path(forResource: "speech_sample", ofType: "wav") else {
            XCTFail("Missing speech_sample.wav fixture")
            return
        }

        let transcript = try await WhisperWrapper.shared.transcribe(audioPath: audioPath)

        XCTAssertFalse(transcript.isEmpty, "expected a non-empty transcript, got: \(transcript)")
    }
}
