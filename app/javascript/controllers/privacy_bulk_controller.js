import { Controller } from "@hotwired/stimulus"

// Browser-side selection/confirmation only; each selected memo still gets its
// own native capability and therefore fails independently.
export default class extends Controller {
  static targets = ["item", "status"]
  async convert(event) {
    const direction = event.currentTarget.dataset.direction
    const memoIds = this.itemTargets.filter((item) => item.checked).map((item) => item.value)
    if (!memoIds.length || !confirm(`Convert ${memoIds.length} memo(s)? Content is removed only after each successful transfer.`)) return
    const response = await fetch("/memos/prepare_transitions", { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }, body: JSON.stringify({ memo_ids: memoIds, direction }) })
    this.statusTarget.textContent = response.ok ? "Transfers prepared. Open each memo on this device to finish its native transfer." : "Could not prepare transfers."
  }
}
