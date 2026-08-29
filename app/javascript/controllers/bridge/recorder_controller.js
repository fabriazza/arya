import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native on-device audio capture + on-device STT for local ("Full Privacy")
// mode - see PLAN.md Phase 4, bridge component 1.
//
// Coexists with the plain browser `recorder` controller (recorder_controller.js,
// outside this bridge/ directory): both are attached to the same recording
// UI (data-controller="recorder bridge--recorder"), each guards on the
// currently-checked privacy-mode radio, so only one actually does anything
// per click. This one only acts for `privacy_mode: local`.
//
// `BridgeComponent`'s `static get shouldLoad` (in the vendored
// @hotwired/hotwire-native-bridge library) already means this controller
// never connects at all outside a Hotwire Native shell that advertises
// support for the "recorder" component - so on a plain desktop/mobile
// browser (including the Rails test suite), this file is fully inert.
//
// Native counterpart: Phase 4 steps 3-11 (iOS `RecorderComponent.swift`,
// Android `RecorderComponent.kt`). Protocol:
//   web -> native "start" {}                 native starts AVAudioRecorder /
//                                             MediaRecorder to app-sandbox
//                                             storage keyed by the memo's id
//                                             (see the hidden `memo[id]`
//                                             field / `#memoId` target).
//   web -> native "stop"  {}                 native stops recording, runs
//                                             on-device STT (WhisperKit /
//                                             whisper.cpp), replies:
//   native -> web reply   { transcript }     raw audio bytes never cross
//                                             the bridge or touch the
//                                             network - only the transcript
//                                             text comes back.
export default class extends BridgeComponent {
  static component = "recorder"
  static targets = ["startButton", "stopButton", "status", "transcript", "privacyRadio", "memoId"]

  connect() {
    super.connect()
  }

  get isLocalMode() {
    const checked = this.privacyRadioTargets.find((radio) => radio.checked)
    return checked?.value === "local"
  }

  start() {
    if (!this.isLocalMode || !this.enabled) return

    this.startButtonTarget.disabled = true
    this.stopButtonTarget.disabled = false
    this.statusTarget.textContent = "Recording (on-device)…"

    this.send("start", { memoId: this.memoIdTarget.value })
  }

  stop() {
    if (!this.isLocalMode || !this.enabled) return

    this.startButtonTarget.disabled = false
    this.stopButtonTarget.disabled = true
    this.statusTarget.textContent = "Transcribing on-device…"

    this.send("stop", {}, (message) => {
      const transcript = message.data?.transcript ?? ""
      this.transcriptTarget.value = transcript
      this.statusTarget.textContent = transcript
        ? "Transcribed on-device. Tap \u201cOrganize on-device\u201d to continue."
        : "On-device transcription failed or returned no text."

      // Let bridge--local_categorizer (and anything else) react without a
      // direct object reference between the two controllers.
      this.dispatch("transcribed", { detail: { text: transcript } })
    })
  }
}
