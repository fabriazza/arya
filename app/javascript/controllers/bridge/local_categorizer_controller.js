import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// On-device LLM categorization for local ("Full Privacy") mode - see
// PLAN.md Phase 4, bridge component 2 (revised Phase 6, decisions 5 + 7).
//
// Joins whatever text is available across every capture section (typed
// text, voice transcript, image OCR text, document extracted text, link
// title/description) into one labeled composite string and asks the
// native app's local LLM (SmolLM2, via LLM.swift / llama.cpp-Android) to
// categorize it. Also computes `content_type` itself (Phase 6 decision 5:
// no more manual dropdown) from which sections actually have content -
// exactly one -> that type, more than one -> "mixed" - written into the
// hidden `memo[content_type]` field every time `organize` runs.
//
// IMPORTANT: replies here use the *same* {title, category, tags, summary}
// JSON shape as the cloud Categorizer service (app/services/categorizer.rb)
// so a memo looks/behaves identically regardless of which privacy mode
// produced it - confirmed decision, see PLAN.md.
//
// Phase 6 decision 7: an image's semantic `description` (what it depicts,
// not what it says) is carried as a *separate* field on the "categorize"
// message, not folded into the joined `text` - mirrors the cloud
// CategorizeJob's prompt composition (text_content + a distinctly-labeled
// image-content section). Native writes it into local SQLite's `metadata`
// column on reply, for Phase 8's future local embedding step - it is
// never sent to the server (per Memo's no_text_content_when_local spirit).
//
// The reply fills the existing title/category/summary form fields and
// (re)builds hidden memo[tags][] inputs - it does NOT touch text_content:
// per Memo's no_text_content_when_local validation, raw text must never be
// submitted to the server for local-mode memos. The source text used here
// only ever lives in unnamed hidden fields or the visible text_content
// textarea. local-privacy-guard removes that textarea's name in local mode,
// keeping it editable while excluding it from FormData.
//
// Native counterpart: Phase 4 steps 3-11 (iOS `LocalCategorizerComponent.swift`,
// Android `LocalCategorizerComponent.kt`). Protocol:
//   web -> native "categorize" { text, imageDescription }
//   native -> web reply         { title, category, tags, summary }
const LABELS = { voice: "Transcript", image: "Image OCR text", document: "Document text", link: "Link", text: "Text" }

export default class extends BridgeComponent {
  static component = "local_categorizer"
  static targets = [
    "status", "titleField", "categoryField", "summaryField",
    "tagsContainer", "sourceText", "imageDescription", "contentType", "memoId"
  ]

  connect() {
    super.connect()
  }

  // Invoked directly (button click) or chained automatically when a
  // sibling bridge controller (recorder, image_picker, document_picker,
  // local_link_fetcher) dispatches its own "...:transcribed"/
  // "...:extracted"/"...:fetched" custom event. Always recomputes from
  // *all* sourceText targets (not just the event that fired) - Phase 6's
  // auto-inferred `mixed` support means more than one section can have
  // content at once, so a single event's own text is no longer enough.
  organize() {
    if (this.contentTypeTarget) this.contentTypeTarget.value = this.computeContentType()

    const text = this.currentSourceText
    const imageDescription = this.imageDescriptionTarget?.value?.trim() || ""
    this.registerTypedText()
    if (!this.enabled || (!text && !imageDescription)) return Promise.resolve()

    this.statusTarget.textContent = "Organizing on device…"
    return new Promise((resolve) => {
      this.send("categorize", { text, imageDescription, memoId: this.memoIdTarget.value }, (message) => {
        this.applyCategorization(message.data ?? {})
        resolve()
      })
    })
  }

  // Phase 7: the literal typed-text field (content_type "text") is the
  // only capture source with no corresponding raw file and no cloud
  // extraction job to regenerate it from later - unlike a voice
  // transcript/OCR/document text (all reproducible server-side from their
  // own re-uploaded file), so it's the one piece of "sourceText" that must
  // be persisted verbatim into the local content manifest for a future
  // Local -> Cloud transfer (see plans/phase7.md, architecture mapping §5). Re-registers
  // on every organize() call (idempotent overwrite), not just once.
  registerTypedText() {
    if (!this.enabled || !this.hasMemoIdTarget) return

    const field = this.sourceTextTargets.find((el) => el.dataset.contentType === "text")
    const text = field?.value?.trim() || ""
    if (!text) return

    this.send("registerText", { memoId: this.memoIdTarget.value, text }, () => {})
  }

  // Which sourceText-bearing sections actually have content right now,
  // keyed by each field's `data-content-type` (set in _form.html.erb).
  get activeContentTypes() {
    return [ ...new Set(
      this.sourceTextTargets
        .filter((el) => el.value?.trim())
        .map((el) => el.dataset.contentType)
        .filter(Boolean)
    ) ]
  }

  // Phase 6 decision 5: exactly one active section -> that content_type;
  // more than one -> "mixed"; none yet -> leave whatever's already there
  // (e.g. the server-rendered default) rather than clobbering it with "".
  computeContentType() {
    const types = this.activeContentTypes
    if (types.length === 0) return this.contentTypeTarget?.value || ""
    if (types.length === 1) return types[0]
    return "mixed"
  }

  get currentSourceText() {
    return this.sourceTextTargets
      .filter((el) => el.value?.trim())
      .map((el) => `${LABELS[el.dataset.contentType] || "Text"}: ${el.value.trim()}`)
      .join("\n\n")
  }

  applyCategorization({ title, category, tags, summary }) {
    if (title && !this.titleFieldTarget.value.trim()) this.titleFieldTarget.value = title
    if (category) this.categoryFieldTarget.value = category
    if (summary) this.summaryFieldTarget.value = summary
    this.setTags(Array.isArray(tags) ? tags : [])

    this.statusTarget.textContent = "Organized on device. Creating memo…"
  }

  setTags(tags) {
    this.tagsContainerTarget.innerHTML = ""
    tags.forEach((tag) => {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "memo[tags][]"
      input.value = tag
      this.tagsContainerTarget.appendChild(input)
    })
  }
}
