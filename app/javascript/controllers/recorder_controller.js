import { Controller } from "@hotwired/stimulus"

// Browser MediaRecorder path for Cloud mode. One tap starts; next tap stops.
export default class extends Controller {
  static targets = ["recordButton", "timer", "status", "preview", "fileInput", "privacyRadio"]
  static values = { privacyMode: String }

  connect() {
    this.chunks = []
    this.mediaRecorder = null
    this.elapsed = 0
  }

  disconnect() {
    this.stopTimer()
    this.mediaRecorder?.stream?.getTracks().forEach((track) => track.stop())
  }

  get privacyMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value || this.privacyModeValue
  }

  toggle() {
    if (this.privacyMode !== "cloud") return
    this.mediaRecorder?.state === "recording" ? this.stop() : this.start()
  }

  async start() {
    if (!navigator.mediaDevices?.getUserMedia) {
      this.statusTarget.textContent = "Recording isn't supported in this browser."
      return
    }

    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      this.chunks = []
      this.mediaRecorder = new MediaRecorder(stream)
      this.mediaRecorder.addEventListener("dataavailable", (event) => {
        if (event.data.size > 0) this.chunks.push(event.data)
      })
      this.mediaRecorder.addEventListener("stop", () => {
        stream.getTracks().forEach((track) => track.stop())
        this.handleRecordingStopped()
      })
      this.mediaRecorder.start()
      this.setRecording(true)
      this.statusTarget.textContent = "Recording… Tap again to finish."
    } catch (error) {
      this.statusTarget.textContent = `Microphone access denied or unavailable: ${error.message}`
    }
  }

  stop() {
    if (this.mediaRecorder?.state === "recording") this.mediaRecorder.stop()
    this.setRecording(false)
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

  handleRecordingStopped() {
    const blob = new Blob(this.chunks, { type: "audio/webm" })
    this.previewTarget.src = URL.createObjectURL(blob)
    this.previewTarget.classList.remove("hidden")
    const file = new File([blob], "memo.webm", { type: "audio/webm" })
    const dataTransfer = new DataTransfer()
    dataTransfer.items.add(file)
    this.fileInputTarget.files = dataTransfer.files
    this.statusTarget.textContent = "Voice recording ready."
  }
}
