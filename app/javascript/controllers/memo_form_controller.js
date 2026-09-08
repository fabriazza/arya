import { Controller } from "@hotwired/stimulus"

// Private content must be processed before metadata-only form submission.
// Cloud processing remains server-side after normal submission.
export default class extends Controller {
  static targets = ["privacyRadio", "submitButton"]

  async submit(event) {
    if (this.resubmitting) return

    // Local preprocessing can take several seconds. Ignore repeat taps until
    // the first attempt finishes so one gesture can create only one memo.
    if (this.submitting) {
      event.preventDefault()
      return
    }

    if (!this.isLocalMode) return

    event.preventDefault()
    this.submitting = true
    this.setSubmitting(true)

    try {
      const linkFetcher = this.controller("bridge--local-link-fetcher")
      const categorizer = this.controller("bridge--local-categorizer")

      if (linkFetcher?.enabled) await linkFetcher.fetch()
      if (categorizer?.enabled) await categorizer.organize()

      // Submit without a submitter because this button stays disabled while
      // Turbo sends the request. `resubmitting` lets this second submit pass.
      this.resubmitting = true
      this.element.requestSubmit()
    } catch (error) {
      // Bridge controller already renders actionable failure text. Keep form
      // in place and unlock submission so user can retry after reconnecting.
      console.error("Memo creation preparation failed", error)
      this.resubmitting = false
      this.submitting = false
      this.setSubmitting(false)
    }
  }

  setSubmitting(submitting) {
    if (!this.hasSubmitButtonTarget) return

    if (submitting) {
      this.originalSubmitLabel = this.submitButtonTarget.value
      this.submitButtonTarget.value = "Creating…"
      this.submitButtonTarget.disabled = true
    } else {
      this.submitButtonTarget.value = this.originalSubmitLabel || "Create memo"
      this.submitButtonTarget.disabled = false
    }
  }

  get isLocalMode() {
    return this.privacyRadioTargets.find((radio) => radio.checked)?.value === "local"
  }

  controller(identifier) {
    return this.application.getControllerForElementAndIdentifier(this.element, identifier)
  }
}
