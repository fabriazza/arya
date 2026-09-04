import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Phase 5: on-device SQLite index + sync for local ("Full Privacy") mode
// metadata - see PLAN.md Phase 5. Unlike the Phase 4 bridge components
// (each wraps one piece of hardware/on-device ML with a single
// request/reply), this component's job is purely data-plane: pull
// metadata down into the native SQLite index, push locally-queued changes
// up, and - for local-mode memo creation specifically - fall back to an
// offline queue when the normal Turbo form submit can't reach the server
// at all (PLAN.md decision 1, "additive queue-on-failure").
//
// IMPORTANT constraint this design works around: the vendored
// @hotwired/hotwire-native-bridge JS library (see
// vendor/javascript/@hotwired--hotwire-native-bridge.js) only supports
// *web-initiated* messages - BridgeComponent#send(event, data, callback)
// always originates here; native only ever replies via the callback, it
// never spontaneously pushes a message to web. So every step below is
// initiated from this controller, even though conceptually "native tells
// web what to sync."
//
// Attached to the shared layout `<body>` (see application.html.erb), so it
// connects on every full-page Hotwire Native visit - the natural
// "on app open / on navigate" trigger point (PLAN.md decision 2,
// bridge-mediated sync). Inert outside a Hotwire Native shell
// (BridgeComponent's shouldLoad), so plain browser/test runs are
// unaffected.
//
// Native counterpart: iOS `SyncComponent.swift`, Android `SyncComponent.kt`.
// Protocol (all web -> native, native replies via callback):
//   "pullState"      {}                       -> { updatedSince }
//   "applyPull"      { memos, deletions, cursor } -> { pulled: N }
//   "pendingChanges" {}                       -> { changes: [{ id, method, path, params }] }
//   "pushResult"     { id, success }          -> {} (ack)
//   "queueChange"    { method, path, params } -> {} (ack) - offline-create fallback
//
// Metadata-only, both directions (PLAN.md decision 3): the pull fetch hits
// GET /memos/sync.json (see MemosController#sync / sync.json.jbuilder),
// whose `{ memos, deletions, cursor }` response never includes text_content
// or attachment URLs; pushed changes
// are exactly the fields the local-mode create/edit forms already permit
// (title/category/summary/tags/content_type/privacy_mode/id - see
// Memo's no_text_content_when_local/no_attachments_when_local guards).
export default class extends BridgeComponent {
  static component = "sync"

  connect() {
    super.connect()
    this.runSync()
  }

  // --- Pull, then push, on every connect ---

  runSync() {
    if (!this.enabled) return

    this.send("pullState", {}, ({ data }) => {
      const updatedSince = data?.updatedSince
      const url = new URL("/memos/sync.json", window.location.origin)
      if (updatedSince) url.searchParams.set("updated_since", updatedSince)

      fetch(url, { headers: { Accept: "application/json" }, credentials: "same-origin" })
        .then((response) => (response.ok ? response.json() : { memos: [], deletions: [], cursor: null }))
        .then((payload) => this.send("applyPull", {
          memos: payload.memos ?? [], deletions: payload.deletions ?? [], cursor: payload.cursor
        }, () => this.pushPending()))
        .catch(() => this.pushPending())
    })
  }

  pushPending() {
    this.send("pendingChanges", {}, ({ data }) => {
      const changes = data?.changes ?? []
      changes.forEach((change) => this.replay(change))
    })
  }

  replay(change) {
    fetch(change.path, {
      method: change.method,
      headers: {
        Accept: "application/json",
        "Content-Type": "application/x-www-form-urlencoded",
        "X-CSRF-Token": this.csrfToken
      },
      credentials: "same-origin",
      body: this.toBody(change.params)
    })
      .then((response) => this.send("pushResult", { id: change.id, success: response.ok }))
      .catch(() => this.send("pushResult", { id: change.id, success: false }))
  }

  // --- Offline-create fallback ---
  //
  // The memo create form (_form.html.erb) submits via a normal Turbo form
  // POST for the common (online) case - unchanged from Phase 4. These two
  // handlers only kick in for local-mode submissions that can't reach the
  // server, queuing the same fields natively instead of losing them.
  // Wired declaratively on <body> (turbo:submit-start@document / ...-end),
  // not on the form itself, so they fire regardless of which page
  // rendered the form.

  // turbo:submit-start - cancels the doomed request outright when the
  // device is already known offline, rather than waiting for it to fail.
  handleSubmitStart(event) {
    const form = event.target
    if (!this.isLocalMemoCreateForm(form) || navigator.onLine) return

    event.preventDefault()
    this.queueChange(form)
  }

  // turbo:submit-end - fallback for a request that was attempted (device
  // reported online) but still failed (flaky network, server unreachable
  // mid-flight, etc).
  handleSubmitEnd(event) {
    const form = event.target
    if (!this.isLocalMemoCreateForm(form) || event.detail.success) return

    this.queueChange(form)
  }

  isLocalMemoCreateForm(form) {
    if (!(form instanceof HTMLFormElement)) return false
    if (form.dataset.aryaMemoCreateForm !== "true") return false

    const checked = form.querySelector('input[name="memo[privacy_mode]"]:checked')
    return checked?.value === "local"
  }

  queueChange(form) {
    const params = this.formParams(form)
    this.send("queueChange", { method: "POST", path: "/memos", params }, () => {})
  }

  // --- helpers ---

  // Only string fields matter here - local mode already disables (and
  // therefore excludes from FormData) every cloud-only file input
  // (local-privacy-guard's cloudOnlyField targets), so this is a defensive
  // filter, not the primary guard. Drops the authenticity_token too -
  // `replay()`/native's later push always sets a live `X-CSRF-Token`
  // header instead, so a token captured now (and possibly replayed much
  // later) is never relied on.
  formParams(form) {
    const params = {}
    new FormData(form).forEach((value, key) => {
      if (key === "authenticity_token" || typeof value !== "string") return

      if (key in params) {
        params[key] = Array.isArray(params[key]) ? [ ...params[key], value ] : [ params[key], value ]
      } else {
        params[key] = value
      }
    })
    return params
  }

  toBody(params) {
    const usp = new URLSearchParams()
    Object.entries(params ?? {}).forEach(([ key, value ]) => {
      (Array.isArray(value) ? value : [ value ]).forEach((v) => usp.append(key, v))
    })
    return usp
  }

  get csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content ?? ""
  }
}
