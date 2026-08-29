import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native on-device image picker + OCR for local ("Full Privacy") mode - see
// PLAN.md Phase 4, bridge component 3.
//
// Replaces the plain `<input type=file accept="image/*">` used by cloud
// mode: native presents the system photo/camera picker itself, saves the
// image to app-sandbox storage (never uploaded), runs on-device OCR
// (Vision framework on iOS / ML Kit Text Recognition on Android), and
// replies with only the recognized text - image bytes never reach the web
// view or the network. The extracted text feeds bridge--local_categorizer
// (directly, via the "extracted" dispatch below).
//
// Native counterpart: Phase 4 steps 3-11 (iOS `ImagePickerComponent.swift`,
// Android `ImagePickerComponent.kt`). Protocol:
//   web -> native "pick" { memoId }
//   native -> web reply   { text }   (empty string if OCR found nothing)
export default class extends BridgeComponent {
  static component = "image_picker"
  static targets = ["pickButton", "status", "extractedText", "memoId"]

  connect() {
    super.connect()
  }

  pick() {
    if (!this.enabled) return

    this.statusTarget.textContent = "Opening on-device image picker…"
    this.send("pick", { memoId: this.memoIdTarget.value }, (message) => {
      const text = message.data?.text ?? ""
      this.extractedTextTarget.value = text
      this.statusTarget.textContent = text
        ? "Image captured, text extracted on-device."
        : "Image captured on-device (no text recognized)."

      this.dispatch("extracted", { detail: { text } })
    })
  }
}
