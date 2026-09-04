import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native on-device link metadata fetch for local ("Full Privacy") mode -
// PLAN.md Phase 6 decision 1 (6th bridge component, same shape as
// recorder/image_picker/document_picker). Fetches each URL's title/
// description *natively* (no CORS restriction, unlike a plain JS
// `fetch()` against an arbitrary third-party site from inside the
// WebView). The URL itself never reaches the server for local-mode memos
// (Memo's `no_attachments_when_local` guard now also covers `link_urls`) -
// only the derived title/description text feeds `bridge--local-categorizer`,
// exactly like image OCR / document extracted text.
//
// Protocol (one call per URL in the repeatable input, decision 4):
//   web -> native "fetch" { url }
//   native -> web reply(to: "fetch") { title, description }
//
// Native counterpart: iOS `LocalLinkFetcherComponent.swift`, Android
// `LocalLinkFetcherComponent.kt`.
export default class extends BridgeComponent {
  static component = "local_link_fetcher"
  static targets = ["urlInput", "status", "extractedText", "memoId"]

  async fetch() {
    if (!this.enabled) return

    const urls = this.urlInputTargets.map((el) => el.value?.trim()).filter(Boolean)
    if (urls.length === 0) return

    this.statusTarget.textContent = "Fetching link info on-device…"

    const results = await Promise.all(urls.map((url) => this.fetchOne(url)))
    const text = results
      .map(({ title, description }) => [ title, description ].filter(Boolean).join(": "))
      .filter(Boolean)
      .join("\n")

    this.extractedTextTarget.value = text
    this.statusTarget.textContent = text
      ? "Link info fetched on-device."
      : "No metadata found for the given URL(s)."

    // Phase 7: persist the raw URLs (and their fetched title/description)
    // into the local content manifest - like typed text, a link has no
    // separate raw file and no way to be reconstructed later except by
    // storing the URL itself (see plans/phase7.md, architecture mapping §5).
    if (this.hasMemoIdTarget) {
      const links = urls.map((url, index) => ({ url, title: results[index]?.title || "", description: results[index]?.description || "" }))
      this.send("registerLinks", { memoId: this.memoIdTarget.value, links }, () => {})
    }

    this.dispatch("fetched", { detail: { text } })
  }

  fetchOne(url) {
    return new Promise((resolve) => {
      this.send("fetch", { url }, (message) => {
        resolve({ title: message.data?.title ?? "", description: message.data?.description ?? "" })
      })
    })
  }
}
