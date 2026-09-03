import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native private-mode recorder. Same single interactive control as cloud
// recorder; audio stays in app sandbox and native STT returns transcript.
export default class extends BridgeComponent {
  static component = "recorder"
  static targets = ["recordButton", "timer", "status", "transcript", "privacyRadio", "memoId"]

  connect() {
    super.connect()
    this.recording = false
    this.elapsed = 0
  }

  disconnect() {
    this.stopTimer()
  }

  get isLocalMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
  }

  toggle() {
    if (!this.isLocalMode || !this.enabled) return
    this.recording ? this.stop() : this.start()
  }

  start() {
    this.recording = true
    this.setRecording(true)
    this.statusTarget.textContent = "Recording on device… Tap again to finish."
    this.send("start", { memoId: this.memoIdTarget.value })
  }

  stop() {
    this.recording = false
    this.setRecording(false)
    this.statusTarget.textContent = "Transcribing on device…"
    this.send("stop", {}, (message) => {
      const transcript = message.data?.transcript ?? ""
      this.transcriptTarget.value = transcript
      this.statusTarget.textContent = transcript
        ? "Voice recording transcribed."
        : "On-device transcription returned no text."
      this.dispatch("transcribed", { detail: { text: transcript } })
    })
  }

  setRecording(recording) {
    this.recordButtonTarget.classList.toggle("is-recording", recording)
    this.recordButtonTarget.setAttribute("aria-pressed", String(recording))
    this.recordButtonTarget.setAttribute("aria-label", recording ? "Stop voice recording" : "Start voice recording")
    if (recording) {
      this.elapsed = 0
      this.renderTimer()
      this.timerId = window.setInterval(() => { this.elapsed += 1; this.renderTimer() }, 1000)
    } else {
      this.stopTimer()
      this.timerTarget.textContent = "Tap to record"
    }
  }

  renderTimer() {
    const minutes = String(Math.floor(this.elapsed / 60)).padStart(2, "0")
    const seconds = String(this.elapsed % 60).padStart(2, "0")
    this.timerTarget.textContent = `${minutes}:${seconds}`
  }

  stopTimer() {
    if (this.timerId) window.clearInterval(this.timerId)
    this.timerId = null
  }
}
