import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Coordinates consented privacy transitions. Browser fetches only preparation
// JSON; native owns files and sends their bytes directly to capability routes.
export default class extends BridgeComponent {
  static component = "privacy_transition"
  static targets = ["status", "localContent", "localLinks"]

  async convert(event) {
    const button = event.currentTarget
    const memoId = button.dataset.memoId
    const direction = button.dataset.direction
    if (!confirm(direction === "to_cloud" ? "Upload this device-only content to Arya Cloud?" : "Download content to this device and remove it from Arya Cloud?")) return
    this.status(`Preparing transfer…`)
    const response = await fetch(`/memos/${memoId}/prepare_transition`, {
      method: "POST", credentials: "same-origin",
      headers: { "Accept": "application/json", "Content-Type": "application/json", "X-CSRF-Token": this.csrfToken },
      body: JSON.stringify({ direction })
    })
    if (!response.ok) return this.status("This memo cannot be converted right now.")
    const prepared = await response.json()
    this.send("transfer", { ...prepared, baseUrl: window.location.origin }, ({ data }) => {
      this.status(data?.error || "Transfer complete.")
      if (data?.success) window.location.reload()
    })
  }

  readLocal() {
    this.send("readText", { memoId: this.element.dataset.memoId }, ({ data }) => {
      if (this.hasLocalContentTarget) this.localContentTarget.textContent = data?.text || "No local text content."
    })
  }

  readLinks() {
    this.send("readLinks", { memoId: this.element.dataset.memoId }, ({ data }) => {
      if (!this.hasLocalLinksTarget) return
      const links = Array.isArray(data?.links) ? data.links : []
      this.localLinksTarget.innerHTML = ""
      if (!links.length) {
        this.localLinksTarget.textContent = "No local links."
        return
      }
      links.forEach((url) => {
        const item = document.createElement("div")
        const link = document.createElement("a")
        link.href = url
        link.target = "_blank"
        link.rel = "noopener"
        link.className = "text-blue-700"
        link.textContent = url
        item.appendChild(link)
        this.localLinksTarget.appendChild(item)
      })
    })
  }

  preview(event) {
    this.send("preview", { memoId: this.element.dataset.memoId, kind: event.currentTarget.dataset.kind, index: Number(event.currentTarget.dataset.index || 0) }, () => {})
  }

  async deleteMemo() {
    const memoId = this.element.dataset.memoId
    if (!confirm("Delete this memo permanently from Arya and this device? This cannot be undone.")) return

    this.status("Deleting memo…")
    try {
      const response = await fetch(`/memos/${memoId}.json`, {
        method: "DELETE",
        credentials: "same-origin",
        headers: { "Accept": "application/json", "X-CSRF-Token": this.csrfToken }
      })
      if (!response.ok) return this.status("Memo could not be deleted. Device content was left intact.")

      // Server first: never remove irreplaceable private content if the
      // authenticated deletion fails. Sync tombstones retry this cleanup.
      this.send("clearLocalMemo", { memoId }, () => window.Turbo.visit("/memos"))
    } catch (_) {
      this.status("Memo could not be deleted. Device content was left intact.")
    }
  }

  status(message) { if (this.hasStatusTarget) this.statusTarget.textContent = message }
  get csrfToken() { return document.querySelector('meta[name="csrf-token"]')?.content || "" }
}
