import AVFoundation
import HotwireNative

private struct StartMessageData: Decodable {
    let memoId: String
}

private struct TranscriptMessageData: Encodable {
    let transcript: String
}

/// Native counterpart of
/// app/javascript/controllers/bridge/recorder_controller.js (bridge
/// component 1, PLAN.md Phase 4). Captures audio directly via
/// `AVAudioRecorder` to app-sandbox storage (never uploaded) and runs
/// on-device STT (WhisperWrapper) - only the transcript text crosses back
/// over the bridge, raw audio bytes never do.
///
/// Protocol:
///   web -> native "start" { memoId }
///   web -> native "stop"  {}
///   native -> web reply(to: "stop") { transcript }
final class RecorderComponent: BridgeComponent {
    override class var name: String { "recorder" }

    private var recorder: AVAudioRecorder?

    override func onReceive(message: Message) {
        switch message.event {
        case "start":
            handleStart(message)
        case "stop":
            handleStop(message)
        default:
            break
        }
    }

    private func handleStart(_ message: Message) {
        guard let data: StartMessageData = message.data() else { return }

        let url = LocalMemoStorage.audioURL(memoId: data.memoId)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.record()
            self.recorder = recorder
        } catch {
            NSLog("RecorderComponent: failed to start recording: \(error)")
        }
    }

    private func handleStop(_ message: Message) {
        guard let recorder else {
            reply(to: "stop", with: TranscriptMessageData(transcript: ""))
            return
        }
        recorder.stop()
        self.recorder = nil
        let audioPath = recorder.url.path
        LocalMemoStorage.registerAudio(memoId: recorder.url.deletingLastPathComponent().lastPathComponent, url: recorder.url)

        Task {
            do {
                let transcript = try await WhisperWrapper.shared.transcribe(audioPath: audioPath)
                try await reply(to: "stop", with: TranscriptMessageData(transcript: transcript))
            } catch {
                NSLog("RecorderComponent: transcription failed: \(error)")
                _ = try? await reply(to: "stop", with: TranscriptMessageData(transcript: ""))
            }
        }
    }
}
