import { Controller } from "@hotwired/stimulus"

// Classic show/hide password toggle - see app/views/devise/shared/_password_field.html.erb.
// Wraps a single password <input>; toggles its type between "password"/
// "text" and swaps the eye/eye-off icon.
export default class extends Controller {
  static targets = ["input", "show", "hide"]

  toggle() {
    const isHidden = this.inputTarget.type === "password"
    this.inputTarget.type = isHidden ? "text" : "password"
    this.showTarget.classList.toggle("hidden", isHidden)
    this.hideTarget.classList.toggle("hidden", !isHidden)
  }
}
