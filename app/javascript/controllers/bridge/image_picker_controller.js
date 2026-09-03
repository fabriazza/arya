import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native on-device image picker + OCR + semantic classification for local
// ("Full Privacy") mode - see PLAN.md Phase 4, bridge component 3
// (extended in Phase 6, decision 7).
//
// Replaces the plain `<input type=file accept="image/*">` used by cloud
// mode: native presents the system photo/camera picker itself, saves the
// image to app-sandbox storage (never uploaded), runs on-device OCR
// (Vision framework on iOS / ML Kit Text Recognition on Android) *and*
// on-device image classification (Vision's VNClassifyImageRequest / ML
// Kit Image Labeling), and replies with both as distinct fields - OCR
// `text` (literal) and a semantic `description` (what the image depicts,
// e.g. "cat, pet, animal" -> a short description), kept separate per
// Phase 6 decision 7 so a text-free photo (no OCR match at all) still has
// something meaningful to categorize/search on. Image bytes never reach
// the web view or the network.
//
// Native counterpart: Phase 4 steps 3-11 (iOS `ImagePickerComponent.swift`,
// Android `ImagePickerComponent.kt`), extended Phase 6. Protocol:
//   web -> native "pick" { memoId }
//   native -> web reply   { text, description }   (either may be "")
export default class extends BridgeComponent {
  static component = "image_picker"
  static targets = ["pickButton", "status", "extractedText", "extractedDescription", "memoId", "privacyRadio"]

  connect() {
    super.connect()
  }

  pick() {
    const isLocal = this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
    if (!this.enabled || !isLocal) return

    this.statusTarget.textContent = "Opening on-device image picker…"
    this.send("pick", { memoId: this.memoIdTarget.value }, (message) => {
      const text = message.data?.text ?? ""
      const description = message.data?.description ?? ""
      this.extractedTextTarget.value = text
      this.extractedDescriptionTarget.value = description
      this.statusTarget.textContent = text || description
        ? "Image captured, analyzed on-device."
        : "Image captured on-device (nothing recognized)."

      this.dispatch("extracted", { detail: { text, description } })
    })
  }
}
