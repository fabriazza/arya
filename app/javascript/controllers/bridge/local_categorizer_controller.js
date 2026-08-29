import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// On-device LLM categorization for local ("Full Privacy") mode - see
// PLAN.md Phase 4, bridge component 2.
//
// Takes whatever text is available for the current content type (typed
// text, voice transcript, image OCR text, document extracted text, or the
// spec section 5.F "mixed" composite string) and asks the native app's
// local LLM (SmolLM2, via LLM.swift / llama.cpp-Android) to categorize it.
//
// IMPORTANT: replies here use the *same* {title, category, tags, summary}
// JSON shape as the cloud Categorizer service (app/services/categorizer.rb)
// so a memo looks/behaves identically regardless of which privacy mode
// produced it - confirmed decision, see PLAN.md.
//
// The reply fills the existing title/category/summary form fields and
// (re)builds hidden memo[tags][] inputs - it does NOT touch text_content:
// per Memo's no_text_content_when_local validation, raw text must never be
// submitted to the server for local-mode memos. The source text used here
// only ever lives in unnamed (non-submitted) hidden fields or the visible
// text_content textarea, which the local-mode branch of the form's submit
// handling clears before submit (see recorder_controller.js's existing
// privacy-mode branching pattern for the same idea applied to audio).
//
// Native counterpart: Phase 4 steps 3-11 (iOS `LocalCategorizerComponent.swift`,
// Android `LocalCategorizerComponent.kt`). Protocol:
//   web -> native "categorize" { text }
//   native -> web reply         { title, category, tags, summary }
export default class extends BridgeComponent {
  static component = "local_categorizer"
  static targets = [
    "organizeButton", "status", "titleField", "categoryField", "summaryField",
    "tagsContainer", "tagsDisplay", "sourceText"
  ]

  connect() {
    super.connect()
  }

  // Invoked directly (button click) or chained automatically when a
  // sibling bridge controller (recorder, image_picker, document_picker)
  // dispatches its own "...:transcribed"/"...:extracted" custom event.
  organize(event) {
    const text = event?.detail?.text ?? this.currentSourceText
    if (!this.enabled || !text) return

    this.statusTarget.textContent = "Organizing on-device…"
    this.send("categorize", { text }, (message) => {
      this.applyCategorization(message.data ?? {})
    })
  }

  get currentSourceText() {
    return this.sourceTextTargets.map((el) => el.value).find((value) => value?.trim())
  }

  applyCategorization({ title, category, tags, summary }) {
    if (title) this.titleFieldTarget.value = title
    if (category) this.categoryFieldTarget.value = category
    if (summary) this.summaryFieldTarget.value = summary
    this.setTags(Array.isArray(tags) ? tags : [])

    this.statusTarget.textContent = "Organized on-device. Review and save."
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
    this.tagsDisplayTarget.value = tags.join(", ")
  }
}
