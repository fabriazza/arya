import { Controller } from "@hotwired/stimulus"

// Private fields stay interactive but lose their names, so raw text/URLs
// never enter FormData. File controls are disabled because native pickers
// own private image/document/audio capture.
export default class extends Controller {
  static targets = ["privacyRadio", "cloudOnlyField", "privateContentField"]

  connect() {
    this.sync()
  }

  privateContentFieldTargetConnected(field) {
    this.syncPrivateField(field, this.isLocalMode)
  }

  sync() {
    const isLocal = this.isLocalMode
    this.cloudOnlyFieldTargets.forEach((field) => { field.disabled = isLocal })
    this.privateContentFieldTargets.forEach((field) => this.syncPrivateField(field, isLocal))
  }

  syncPrivateField(field, isLocal) {
    if (!field.dataset.cloudFieldName && field.name) field.dataset.cloudFieldName = field.name
    if (isLocal) {
      field.removeAttribute("name")
    } else if (field.dataset.cloudFieldName) {
      field.name = field.dataset.cloudFieldName
    }
  }

  get isLocalMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
  }
}
