import AVFoundation
import HotwireNative

private struct SemanticQuery: Decodable { let query: String }
private struct SemanticSearchReply: Encodable { let results: [LocalSearchResult]; let error: String? }
private struct SemanticTranscriptReply: Encodable { let transcript: String }
private struct SemanticAck: Encodable {}

final class SemanticSearchComponent: BridgeComponent {
    override class var name: String { "semantic_search" }
    private var recorder: AVAudioRecorder?

    override func onReceive(message: Message) {
        switch message.event {
        case "search":
            guard let request: SemanticQuery = message.data() else { return }
            Task {
                do {
                    let results = try await LocalSemanticSearch.shared.search(query: request.query)
                    try await reply(to: "search", with: SemanticSearchReply(results: results, error: nil))
                } catch {
                    _ = try? await reply(to: "search", with: SemanticSearchReply(results: [], error: "On-device search failed: \(error.localizedDescription)"))
                }
            }
        case "startVoice": startVoice()
        case "stopVoice": stopVoice()
        case "deleteModel":
            Task {
                await LocalEmbedder.shared.deleteModel()
                _ = try? await reply(to: "deleteModel", with: SemanticAck())
            }
        default: break
        }
    }

    private func startVoice() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("arya-search-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            try AVAudioSession.sharedInstance().setCategory(.record)
            try AVAudioSession.sharedInstance().setActive(true)
            recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder?.record()
        } catch { NSLog("SemanticSearchComponent voice start failed: \(error)") }
    }

    private func stopVoice() {
        guard let recorder else {
            reply(to: "stopVoice", with: SemanticTranscriptReply(transcript: "")); return
        }
        recorder.stop(); self.recorder = nil
        let url = recorder.url
        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            let transcript = (try? await WhisperWrapper.shared.transcribe(audioPath: url.path)) ?? ""
            _ = try? await reply(to: "stopVoice", with: SemanticTranscriptReply(transcript: transcript))
        }
    }
}
