import { Controller } from "@hotwired/stimulus"

// Generic, non-bridge "Add another" helper for repeatable text inputs
// (Phase 6: link URLs - `memo[link_urls][]`, decision 4). Not specific to
// links - reusable anywhere a same-named repeatable input list is needed.
export default class extends Controller {
  static targets = ["container", "template"]

  add() {
    this.containerTarget.appendChild(this.templateTarget.content.cloneNode(true))
  }
}
