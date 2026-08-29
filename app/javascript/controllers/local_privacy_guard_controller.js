import { Controller } from "@hotwired/stimulus"

// Plain (non-bridge) Stimulus controller - connects in any browser, not
// just inside a Hotwire Native shell. Structural, always-on guard
// (independent of whether any bridge component is even present): while
// "Full Privacy" is the selected privacy mode, disables every form field
// that could otherwise carry raw sensitive content to the server
// (text_content, the plain cloud-only image/document file inputs) -
// disabled fields are simply never submitted, so there's no reliance on
// submit-time ordering/races. This is belt-and-suspenders alongside
// Memo's server-side `no_text_content_when_local` / `no_attachments_when_local`
// validations (see PLAN.md Phase 4 "Gap found, needs fixing this phase").
export default class extends Controller {
  static targets = ["privacyRadio", "cloudOnlyField"]

  connect() {
    this.sync()
  }

  sync() {
    const isLocal = this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
    this.cloudOnlyFieldTargets.forEach((field) => { field.disabled = isLocal })
  }
}
