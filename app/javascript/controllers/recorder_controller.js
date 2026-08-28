import { Controller } from "@hotwired/stimulus"

// Wraps the browser MediaRecorder API to capture a voice memo.
//
// - Cloud mode (privacyModeValue == "cloud"): on stop, the recorded Blob is
//   placed into the hidden file input so it's uploaded to the server as
//   part of the normal multipart form submit (see MemosController#create).
// - Local/"Full Privacy" mode (privacyModeValue == "local"): recording still
//   works in-browser for demo purposes, but the Blob is intentionally *not*
//   attached to the form — per spec section 3, raw audio must never leave
//   the device. Real on-device persistence (native filesystem write) is a
//   Hotwire Native bridge, implemented in Phase 4/5, not here.
export default class extends Controller {
  static targets = ["startButton", "stopButton", "status", "preview", "fileInput", "privacyRadio"]
  static values = { privacyMode: String }

  connect() {
    this.chunks = []
    this.mediaRecorder = null
  }

  get privacyMode() {
    const checked = this.privacyRadioTargets.find((r) => r.checked)
    return checked ? checked.value : this.privacyModeValue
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
      this.startButtonTarget.disabled = true
      this.stopButtonTarget.disabled = false
      this.statusTarget.textContent = "Recording…"
    } catch (error) {
      this.statusTarget.textContent = `Microphone access denied or unavailable: ${error.message}`
    }
  }

  stop() {
    if (this.mediaRecorder && this.mediaRecorder.state !== "inactive") {
      this.mediaRecorder.stop()
    }
    this.startButtonTarget.disabled = false
    this.stopButtonTarget.disabled = true
  }

  handleRecordingStopped() {
    const blob = new Blob(this.chunks, { type: "audio/webm" })
    const url = URL.createObjectURL(blob)
    this.previewTarget.src = url
    this.previewTarget.classList.remove("hidden")

    if (this.privacyMode === "cloud") {
      const file = new File([blob], "memo.webm", { type: "audio/webm" })
      const dataTransfer = new DataTransfer()
      dataTransfer.items.add(file)
      this.fileInputTarget.files = dataTransfer.files
      this.statusTarget.textContent = "Recorded. Will upload to the cloud on save."
    } else {
      // Stub: local/"Full Privacy" mode has no server upload path yet.
      this.fileInputTarget.value = ""
      this.statusTarget.textContent =
        "Recorded (Full Privacy mode). On-device save isn't implemented yet " +
        "outside the native app (see Phase 4/5) — only metadata will be saved for now."
    }
  }
}
