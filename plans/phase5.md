# Arya — Phase 5 Plan (Local Database + Sync)

## Context
Spec: `/Users/fabrizioazzarri/Downloads/arya_prompt.md`, §8 Phase 5 —
on-device SQLite (metadata cache + refs to local content files) on both
platforms, sync logic (pull metadata down on startup, push local changes up
in background), sqlite-vec groundwork for future local semantic search.

Phase 4 (done) built native bridges (STT/LLM/OCR/PDF) and a filesystem
convention (`LocalMemoStorage` on both platforms) for local-mode content,
leaving a `TODO(Phase 5)` marker: no on-device index/query layer exists
yet, and a local-mode memo's metadata is pushed to Rails synchronously as
part of the same Turbo form submit that created it
(`MemosController#create`) — nothing survives being offline at creation
time, and there is no `MemosController#update`/edit UI at all yet.

Current stack has **no token-auth mechanism** (Devise cookie/session only) —
this is why sync is designed to run through the already-authenticated
WebView rather than as an OS-level native background task (see Decisions).

## Decisions (confirmed with user)
1. **Offline creation — additive queue-on-failure (option a).** Today's
   working online path (native processes → Turbo form POST →
   `MemosController#create` → redirect to `show`) is unchanged. Only when
   that submission fails (offline, or a pre-flight `navigator.onLine`
   check says so) does the client fall back to writing a `pending_create`
   row into the local SQLite store instead, to be pushed later by
   `bridge--sync`. Smallest diff, least risk to Phase 4's tested flow.
2. **Sync transport — bridge-mediated (through the WebView), not OS-level
   background sync.** A Stimulus bridge controller running inside the
   already-open, already-authenticated WebView does the actual `fetch()`
   calls (Devise session cookie "just works," no new auth) and hands
   results to native for SQLite writes; native hands back any pending
   local changes for the web side to push. Trade-off accepted: sync only
   runs while some Rails page is open in the app, not while fully closed —
   true OS-scheduled background sync (`WorkManager`/`BGTaskScheduler`)
   would require a new token-auth mechanism (no Doorkeeper/JWT gem exists
   today) and is out of scope for this phase.
3. **Sync content scope — metadata only, both directions, all memos**
   regardless of privacy mode (title/category/tags/summary/content_type/
   privacy_mode/processing_status/created_at/updated_at). Cloud-mode
   memos' actual audio/image/document content is **not** downloaded/cached
   on-device this phase — only their metadata row appears in the local
   index. `*_file_path` columns in the local schema stay null for any
   memo not actually created on *this* device.
4. **UI scope — data layer only, log line for visible proof.** No new
   native screen. The whole app currently has exactly 3 Rails-rendered
   views (`memos#index`, `#show`, `#new`), all served through the WebView;
   this phase doesn't add a 4th (native-rendered) screen — that would be
   throwaway before Phase 6/8 design the real content/search UI. After
   each sync pass, native emits one log line (`os_log`/`print` on iOS,
   `Log.i` on Android: `"Arya sync: pulled N, pushed M"`) — dev-visible
   only, verified primarily via automated wrapper tests (Phase 4's
   pattern), not manual UI inspection.
5. **sqlite-vec deferred entirely to Phase 8** (not just its usage — the
   dependency/extension-loading integration itself). Local schema gets an
   inert nullable `embedding BLOB` column now; no extension is loaded, no
   embedding is ever written this phase. Rationale: Android's stock SQLite
   normally disables extension-loading (would need a custom SQLite build
   like `requery/sqlite-android`), and there's no local embedding *model*
   integrated yet either (`all-MiniLM-L6-v2` per spec §6 is a Phase 8
   concern) — doing the extension plumbing now with nothing to store
   would be unverified, throwaway work. `arya_prompt.md` lives outside
   this repo's working directory, so it isn't edited directly as part of
   this plan — this deviation is recorded here instead (same pattern as
   Phase 4's "Implementation notes / deviations"); hand-edit the spec
   separately if you want it reflected there.
6. **SQLite library — GRDB.swift (iOS), Room (Android).** Room's stock
   driver is fine precisely because sqlite-vec/extension-loading is
   deferred (decision 5) — no custom SQLite build needed this phase.
7. **`Memo#update` added now** (not just retry-of-failed-creates) — a
   minimal edit action/view (title/category/tags/summary only; privacy
   mode and content type are not editable here — those are Phase 6/7
   concerns) gives `bridge--sync`'s push path a real, exercisable "existing
   memo changed locally" case, not just brand-new records.

## Architecture

### Rails: new sync + update surface
- `config/routes.rb`: add `edit`, `update` to the `memos` resource, plus a
  collection route `get :sync` (→ `GET /memos/sync.json`).
- `MemosController#sync`: `current_user.memos`, optional
  `updated_since` query param (`where("updated_at > ?", ...)`), renders
  `app/views/memos/sync.json.jbuilder` — id, title, category, tags,
  summary, privacy_mode, content_type, processing_status, created_at,
  updated_at. **No text_content, no attachment URLs** — matches decision 3
  and mirrors the same privacy-conscious shape `no_text_content_when_local`/
  `no_attachments_when_local` already enforce elsewhere.
- `MemosController#edit`/`#update`: new minimal view
  (`app/views/memos/edit.html.erb`, plain form — not the bridge-heavy
  `_form.html.erb`, since privacy_mode/content_type/attachments aren't
  editable here). `memo_update_params` permits only
  `title`/`category`/`summary`/`tags: []`. `respond_to` needs `format.json`
  too (`head :no_content` / render errors) since `bridge--sync`'s push path
  calls this same endpoint from in-page `fetch()`, not a full-page HTML
  form submit.
- No new auth: both new endpoints ride the existing Devise session, scoped
  to `current_user.memos` like every other action already.

### Bridge: `bridge--sync` (new, 5th bridge component)
- Attached on a persistent layout element (`app/views/layouts/
  application.html.erb`'s `<body>`) so it connects on every full-page
  Hotwire Native visit — natural "on app open / on navigate" trigger point.
  Inert outside a Hotwire Native shell (same `shouldLoad` mechanism the
  other 4 already rely on), so plain browser/test runs are unaffected.
- Protocol (mirrors the existing 4 components' shape):
  1. Native → web `"pull"` (memoId not applicable; sends
     `{ updatedSince }` read from the local store's high-water mark).
  2. Web does `fetch("/memos/sync.json?updated_since=...")` (session
     cookie automatic), replies to native with the raw JSON array.
  3. Native upserts each row into local SQLite (`INSERT OR REPLACE`
     keyed by `id`), advances the high-water mark, marks those rows
     `sync_state = "synced"`.
  4. Native then reads any local rows with `sync_state IN
     ("pending_create", "pending_update")` and sends each to web as
     `"push"` `{ id, method: "POST"|"PATCH", path, params }`.
  5. Web performs the corresponding `fetch()` (POST `/memos` for
     `pending_create`, PATCH `/memos/:id` for `pending_update`), replies
     success/failure; native marks that row `synced` on success, leaves it
     pending (records `last_sync_error`) on failure for the next pass.
  6. Native logs the one summary line (decision 4) once both directions
     finish.
- New Stimulus file: `app/javascript/controllers/bridge/sync_controller.js`.
- Registered in `AryaApplication.kt`'s `Hotwire.registerBridgeComponents`
  and iOS `AppDelegate.swift`'s equivalent call, alongside the existing 4.

### Offline-create fallback (decision 1)
- The existing `bridge--recorder` → `bridge--local-categorizer` → Turbo
  form submit chain (Phase 4) is unchanged for the success path.
- New: a small addition to the form's `data-action` wiring — listen for
  `turbo:submit-end`; if `event.detail.success` is false (request errored)
  **or** a pre-flight `navigator.onLine === false` check short-circuits
  before even attempting the request, hand the assembled `memo[...]`
  fields (id/title/category/tags/summary/content_type/privacy_mode — the
  same fields the Turbo POST would have sent) to native via a
  `"queue_pending_create"` bridge message instead. Native writes a
  `pending_create` row. Exact event-timing edge cases (e.g. whether
  `turbo:submit-end` reliably fires on a hard network exception) get
  nailed down empirically during implementation/testing, with the
  `navigator.onLine` pre-check as the belt-and-suspenders fallback.
- This logic likely lives in `bridge--sync` too (it already owns the
  native-facing queuing vocabulary) rather than a 6th controller, unless
  implementation shows a cleaner split.

### Local SQLite schema (both platforms, mirrors spec §4 + sync bookkeeping)
```
local_memos
  id TEXT PRIMARY KEY
  title, category, summary TEXT
  tags TEXT              -- JSON array
  privacy_mode, content_type, processing_status TEXT
  text_file_path, audio_file_path TEXT
  image_file_paths, document_file_paths, link_urls TEXT   -- JSON arrays
  metadata TEXT           -- JSON
  embedding BLOB NULL     -- inert, TODO(Phase 8) — decision 5
  created_at, updated_at TEXT   -- ISO8601, server-authoritative once synced
  sync_state TEXT         -- "synced" | "pending_create" | "pending_update"
  last_sync_error TEXT NULL
```
- iOS: GRDB `DatabaseQueue` + a migrations directory under
  `ios/Arya/Sources/OnDevice/` (extends `LocalMemoStorage.swift`, which
  already owns the file-path half of this).
- Android: Room `@Entity`/`@Dao`/`RoomDatabase` under
  `ondevice/` (extends `LocalMemoStorage.kt` similarly).
- Both wrap the file-path helpers that already exist in `LocalMemoStorage`
  — this phase adds the *index* on top, doesn't change how files are
  written.

## Files to modify / create
- `config/routes.rb` — add `edit`, `update`, collection `sync`
- `app/controllers/memos_controller.rb` — `#sync`, `#edit`, `#update`,
  `memo_update_params`
- `app/views/memos/sync.json.jbuilder` (new)
- `app/views/memos/edit.html.erb` (new, minimal form)
- `app/views/memos/_memo.html.erb` / `show.html.erb` — add an "Edit" link
- `app/views/layouts/application.html.erb` — add
  `data-controller="bridge--sync"` (or equivalent) to `<body>`
- `app/javascript/controllers/bridge/sync_controller.js` (new)
- iOS: `ios/Arya/Sources/OnDevice/LocalMemoStorage.swift` (extend with
  GRDB), new `Sources/Bridge/SyncComponent.swift`, GRDB SPM package +
  migrations, `AppDelegate.swift` registration
- Android: `LocalMemoStorage.kt` (extend with Room entities/DAO), new
  `bridge/SyncComponent.kt`, Room Gradle deps, `AryaApplication.kt`
  registration
- `PLAN.md` — new Phase 5 section (architecture write-up, steps, decisions,
  deviations, verification — same structure as the existing Phase 4
  section) once this plan is approved and executed
- `README.md` — status checklist entry for Phase 5, brief "local sync" note
  alongside the existing "Mobile shells" section

## Reuse
- `LocalMemoStorage` (both platforms) — existing file-path convention this
  phase's DB layer sits alongside, not replaces.
- Existing bridge component pattern (`BridgeComponent`/`shouldLoad`,
  `Hotwire.registerBridgeComponents`) — `bridge--sync` follows the exact
  same shape as the 4 built in Phase 4.
- `jbuilder` (already in `Gemfile`, unused elsewhere yet) for
  `sync.json.jbuilder`.
- Existing `current_user.memos` scoping pattern from every other
  `MemosController` action.
- Existing model validations (`no_text_content_when_local`,
  `no_attachments_when_local`) — `#update`'s permitted params
  (title/category/summary/tags only) can't violate them by construction,
  no new validation needed.
- `create.turbo_stream.erb` / `_memo.html.erb` partial pattern as the
  template for the update path's `format.turbo_stream` response.

## Steps
- [ ] Rails: routes (`edit`/`update`/collection `sync`); `MemosController`
      `#sync` + `#edit`/`#update` + `memo_update_params`;
      `sync.json.jbuilder`; minimal `edit.html.erb`; edit link in
      `_memo.html.erb`/`show.html.erb`
- [ ] Rails: tests — `#sync` returns only current user's memos, honors
      `updated_since`, excludes `text_content`/attachment URLs;
      `#update` happy path + validation-failure path + JSON format for
      the native push case
- [ ] JS: `bridge--sync` Stimulus controller (pull + push + offline-queue
      fallback wiring on the create form's `turbo:submit-end`); pin/import
      alongside existing bridge controllers; add `data-controller` to
      layout `<body>`
- [ ] iOS: GRDB SPM package; `LocalMemoStorage` gains `local_memos` table +
      migration; `SyncComponent.swift` (pull/push/queue_pending_create
      message handling); register in `AppDelegate.swift`; the one log line
- [ ] iOS: unit tests for the new SQLite layer (insert/upsert, sync_state
      transitions, high-water-mark tracking) using an in-memory GRDB
      queue, following the existing wrapper-test fixture pattern
- [ ] Android: Room deps; `LocalMemoStorage` gains `LocalMemoEntity`/DAO/
      `RoomDatabase`; `SyncComponent.kt` (same message handling); register
      in `AryaApplication.kt`; the one log line
- [ ] Android: instrumented/unit tests mirroring iOS's, using Room's
      in-memory database builder
- [ ] Rails: `bin/rails test` still green; manual pass — create a local
      memo online (unchanged path still works), then simulate offline
      (airplane mode / stop `bin/dev`) and confirm a `pending_create` row
      appears locally and later drains once back online (real-device or
      simulator/emulator networking toggle)
- [ ] Update `PLAN.md` (new Phase 5 section) and `README.md` status
      checklist

## Verification
- Rails: `bin/rails test` — new controller tests for `#sync` (scoping,
  `updated_since`, field shape/exclusions) and `#update` (success,
  validation failure, JSON format); no regressions to existing Phase 1-4
  tests.
- iOS: `xcodebuild test` — new GRDB-backed unit tests for
  `LocalMemoStorage`'s DB layer (in-memory database, no device/network
  needed), same `xcodebuild test` invocation as Phase 4.
- Android: `./gradlew :app:connectedDebugAndroidTest` (or a local
  `testDebugUnitTest` if Room's in-memory builder doesn't need
  instrumentation) — same pattern as Phase 4's wrapper tests.
- Manual end-to-end: on a real device or simulator/emulator, create a
  local-mode memo (a) with `bin/dev` running (confirm unchanged
  online-create behavior, appears in `#index` immediately) and (b) with
  `bin/dev` stopped/airplane mode (confirm the log line shows a queued
  `pending_create`, then restart `bin/dev`/reconnect and navigate again to
  confirm the log line shows it pushed and the memo now appears server-side
  too). Edit a memo's title/tags via the new `/memos/:id/edit` page and
  confirm the change round-trips.

## After this phase (roadmap, unchanged from Phase 4's notes)
- Phase 6: multimodal content flows / creation-flow UI polish, and likely
  where privacy-mode/content-type editing (beyond this phase's minimal
  title/category/tags/summary update) would live if ever added.
- Phase 7: `convert_to_cloud`/`convert_to_local` transition actions.
- Phase 8: semantic search — local embedding generation
  (`all-MiniLM-L6-v2` or similar) + sqlite-vec extension integration
  (deferred whole-cloth from this phase, decision 5) + search UI, now that
  Phase 5's local index exists to query.
