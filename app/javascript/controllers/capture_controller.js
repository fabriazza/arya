import { Controller } from "@hotwired/stimulus"

// One visible action per attachment type. Cloud mode opens web file picker;
// native bridge handles same tap in Private mode.
export default class extends Controller {
  static targets = ["privacyRadio", "imageInput", "documentInput", "imageStatus", "documentStatus"]

  connect() {
    this.imageInputTarget.addEventListener("change", this.imageChanged)
    this.documentInputTarget.addEventListener("change", this.documentChanged)
  }

  disconnect() {
    this.imageInputTarget.removeEventListener("change", this.imageChanged)
    this.documentInputTarget.removeEventListener("change", this.documentChanged)
  }

  get isCloudMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value === "cloud"
  }

  pickImage() {
    if (this.isCloudMode) this.imageInputTarget.click()
  }

  pickDocument() {
    if (this.isCloudMode) this.documentInputTarget.click()
  }

  imageChanged = () => {
    this.imageStatusTarget.textContent = this.selectionLabel(this.imageInputTarget.files, "image")
  }

  documentChanged = () => {
    this.documentStatusTarget.textContent = this.selectionLabel(this.documentInputTarget.files, "document")
  }

  selectionLabel(files, noun) {
    if (!files?.length) return ""
    return files.length === 1 ? files[0].name : `${files.length} ${noun}s selected`
  }
}
