import { Controller } from "@hotwired/stimulus"

// Private content must be processed before metadata-only form submission.
// Cloud processing remains server-side after normal submission.
export default class extends Controller {
  static targets = ["privacyRadio"]

  async submit(event) {
    if (this.resubmitting || !this.isLocalMode) return

    event.preventDefault()
    const submitter = event.submitter
    const linkFetcher = this.controller("bridge--local-link-fetcher")
    const categorizer = this.controller("bridge--local-categorizer")

    if (linkFetcher?.enabled) await linkFetcher.fetch()
    if (categorizer?.enabled) await categorizer.organize()

    this.resubmitting = true
    this.element.requestSubmit(submitter)
    this.resubmitting = false
  }

  get isLocalMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
  }

  controller(identifier) {
    return this.application.getControllerForElementAndIdentifier(this.element, identifier)
  }
}
