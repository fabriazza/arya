import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

const RRF_K = 60

export default class extends BridgeComponent {
  static component = "semantic_search"
  static targets = ["form", "query", "results", "status", "voiceButton", "modelButton"]
  static values = { resultsUrl: String, transcribeUrl: String }

  connect() {
    super.connect()
    this.recording = false
    this.mediaRecorder = null
  }

  submit(event) {
    event.preventDefault()
    const query = this.queryTarget.value.trim()
    if (!query) return

    this.statusTarget.textContent = this.enabled
      ? "Searching server and preparing on-device index…"
      : "Searching all memos…"
    this.resultsTarget.replaceChildren()
    const sequence = (this.searchSequence || 0) + 1
    this.searchSequence = sequence
    let serverReply = null
    let localReply = this.enabled ? null : { results: [] }

    const update = () => {
      if (this.searchSequence !== sequence) return
      const results = this.mergeResults(serverReply?.results || [], localReply?.results || [])
      if (serverReply || localReply) {
        this.resultsTarget.replaceChildren()
        this.renderResults(results)
      }
      const pending = [!serverReply && "server", !localReply && "on-device"].filter(Boolean)
      const errors = [serverReply?.error, localReply?.error].filter(Boolean)
      this.statusTarget.textContent = pending.length
        ? `${results.length} results so far. Still searching ${pending.join(" and ")}…`
        : `${results.length} result${results.length === 1 ? "" : "s"}${errors.length ? `. ${errors.join(" ")}` : ""}`
    }

    this.serverSearch(query)
      .catch((error) => ({ error: error.message, results: [] }))
      .then((reply) => { serverReply = reply; update() })
    if (this.enabled) {
      this.localSearch(query)
        .catch((error) => ({ error: error.message, results: [] }))
        .then((reply) => { localReply = reply; update() })
    }
  }

  async serverSearch(query) {
    const response = await fetch(`${this.resultsUrlValue}?q=${encodeURIComponent(query)}`, {
      headers: { Accept: "application/json" }, credentials: "same-origin"
    })
    const body = await response.json()
    if (!response.ok) throw new Error(body.error || "Server search failed.")
    return body
  }

  localSearch(query) {
    return new Promise((resolve) => {
      const timer = window.setTimeout(() => resolve({ error: "On-device search timed out.", results: [] }), 120000)
      this.send("search", { query }, (message) => {
        window.clearTimeout(timer)
        resolve(message.data || { results: [] })
      })
    })
  }

  mergeResults(serverResults, localResults) {
    const merged = new Map()
    const add = (result, rank, source) => {
      const current = merged.get(result.id) || { result, score: 0, sources: new Set() }
      current.score += 1 / (RRF_K + rank + 1)
      current.sources.add(source)
      if (source === "device") current.result = { ...result, url: result.url || `/memos/${result.id}` }
      merged.set(result.id, current)
    }
    serverResults.forEach((result, rank) => add(result, rank, "server"))
    localResults.forEach((result, rank) => add(result, rank, "device"))
    return [...merged.values()]
      .sort((a, b) => b.score - a.score || Number(b.sources.has("device")) - Number(a.sources.has("device")) || a.result.id.localeCompare(b.result.id))
      .map(({ result, sources }) => ({ ...result, matched_on_device: sources.has("device") }))
  }

  renderResults(results) {
    if (results.length === 0) {
      const empty = document.createElement("p")
      empty.className = "text-gray-500 dark:text-gray-400"
      empty.textContent = "No matching memos."
      this.resultsTarget.append(empty)
      return
    }

    results.forEach((result) => this.resultsTarget.append(this.resultCard(result)))
  }

  resultCard(result) {
    const card = document.createElement("article")
    card.className = "border border-gray-200 dark:border-white/10 rounded p-3"

    const title = document.createElement("a")
    title.className = "font-medium break-words dark:text-white"
    title.href = result.url || `/memos/${result.id}`
    title.textContent = result.title || "Untitled"
    card.append(title)

    const meta = document.createElement("p")
    meta.className = "text-sm text-gray-500 dark:text-gray-400"
    const privacy = result.privacy_mode === "local" ? "Full Privacy" : "Cloud"
    const device = result.matched_on_device ? " · on-device match" : ""
    meta.textContent = `${this.humanize(result.content_type)} · ${privacy}${device}${result.category ? ` · ${result.category}` : ""}`
    card.append(meta)

    if (result.summary) {
      const summary = document.createElement("p")
      summary.className = "mt-2 text-gray-700 dark:text-gray-300"
      summary.textContent = result.summary
      card.append(summary)
    }
    return card
  }

  humanize(value) {
    if (!value) return "Memo"
    return value.replaceAll("_", " ").replace(/^./, (char) => char.toUpperCase())
  }

  toggleVoice() {
    if (this.enabled) {
      this.recording ? this.stopNativeVoice() : this.startNativeVoice()
    } else {
      this.recording ? this.stopBrowserVoice() : this.startBrowserVoice()
    }
  }

  startNativeVoice() {
    this.recording = true
    this.setVoiceState(true)
    this.send("startVoice", {})
  }

  stopNativeVoice() {
    this.recording = false
    this.setVoiceState(false)
    this.statusTarget.textContent = "Transcribing on device…"
    this.send("stopVoice", {}, (message) => this.useTranscript(message.data))
  }

  async startBrowserVoice() {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })
      this.chunks = []
      this.mediaRecorder = new MediaRecorder(stream)
      this.mediaRecorder.ondataavailable = (event) => { if (event.data.size) this.chunks.push(event.data) }
      this.mediaRecorder.onstop = () => this.uploadBrowserVoice(stream)
      this.mediaRecorder.start()
      this.recording = true
      this.setVoiceState(true)
    } catch (error) {
      this.statusTarget.textContent = `Microphone unavailable: ${error.message}`
    }
  }

  stopBrowserVoice() {
    this.recording = false
    this.setVoiceState(false)
    this.mediaRecorder?.stop()
  }

  async uploadBrowserVoice(stream) {
    stream.getTracks().forEach((track) => track.stop())
    this.statusTarget.textContent = "Transcribing voice query…"
    const blob = new Blob(this.chunks, { type: this.mediaRecorder.mimeType || "audio/webm" })
    const data = new FormData()
    data.append("audio", blob, "search-query.webm")
    try {
      const response = await fetch(this.transcribeUrlValue, {
        method: "POST", body: data, credentials: "same-origin",
        headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }
      })
      const body = await response.json()
      if (!response.ok) throw new Error(body.error || "Transcription failed.")
      this.useTranscript(body)
    } catch (error) {
      this.statusTarget.textContent = error.message
    }
  }

  useTranscript({ transcript } = {}) {
    if (!transcript) {
      this.statusTarget.textContent = "No speech recognized."
      return
    }
    this.queryTarget.value = transcript
    this.formTarget.requestSubmit()
  }

  setVoiceState(recording) {
    this.voiceButtonTarget.textContent = recording ? "Stop recording" : "Search by voice"
    this.voiceButtonTarget.setAttribute("aria-pressed", String(recording))
  }

  deleteModel() {
    if (!this.enabled || !window.confirm("Delete on-device semantic search model and index? It will download again next search.")) return
    this.send("deleteModel", {}, () => { this.statusTarget.textContent = "On-device search model deleted." })
  }
}
