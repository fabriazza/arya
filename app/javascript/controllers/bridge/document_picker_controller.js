import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native on-device document picker + text extraction for local ("Full
// Privacy") mode - see PLAN.md Phase 4, bridge component 4.
//
// Same shape as bridge--image_picker: native presents the system document
// picker, saves the document to app-sandbox storage (never uploaded), runs
// on-device text extraction (PDFKit on iOS / pdfbox-android's
// PDFTextStripper on Android), and replies with only the extracted text.
// The extracted text feeds bridge--local_categorizer.
//
// Native counterpart: Phase 4 steps 3-11 (iOS `DocumentPickerComponent.swift`,
// Android `DocumentPickerComponent.kt`). Protocol:
//   web -> native "pick" { memoId }
//   native -> web reply   { text }   (empty string if extraction found nothing)
export default class extends BridgeComponent {
  static component = "document_picker"
  static targets = ["pickButton", "status", "extractedText", "memoId", "privacyRadio"]

  connect() {
    super.connect()
  }

  pick() {
    const isLocal = this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
    if (!this.enabled || !isLocal) return

    this.statusTarget.textContent = "Opening on-device document picker…"
    this.send("pick", { memoId: this.memoIdTarget.value }, (message) => {
      const text = message.data?.text ?? ""
      this.extractedTextTarget.value = text
      this.statusTarget.textContent = text
        ? "Document captured, text extracted on-device."
        : "Document captured on-device (no text extracted)."

      this.dispatch("extracted", { detail: { text } })
    })
  }
}
