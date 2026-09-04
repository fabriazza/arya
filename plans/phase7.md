# Arya — Phase 7 Plan (Privacy-Mode Transitions)

> **Status: implemented.** This file consolidates Phase 7 planning, pre-implementation architecture mapping, implementation notes, and verification results.

## Context
Phase 6 is implemented. Phase 7 implements the specification’s two conversion flows:

- **Full Privacy → Cloud:** upload the memo’s device-local sensitive content, process it in the cloud when needed, switch `privacy_mode` to `cloud`, then remove the device copy only after explicit confirmation.
- **Cloud → Full Privacy:** download sensitive content to the device-local store, retain cloud metadata, delete cloud sensitive content, then switch `privacy_mode` to `local`.

The design must preserve Arya’s existing privacy boundary: local-mode raw text, attachment files, URLs, and local-only derived image descriptions never reach Rails except during an explicitly user-initiated conversion to Cloud.

## Findings so far
- Rails only exposes `index/show/new/create/edit/update` plus metadata-only `GET /memos/sync`; there are no transition routes/actions yet (`config/routes.rb`, `app/controllers/memos_controller.rb`). At this baseline, the repository had no Phase 7 implementation files or tracked code changes, so implementation started from completed Phase 6.
- Cloud content is represented by `Memo#text_content`, `link_urls`, and Active Storage `audio`, `images`, and `documents`; attachment URL columns are derived by `Memo#refresh_attachment_urls` (`app/models/memo.rb`).
- The cloud creation pipeline already dispatches/transcribes/extracts/categorizes through jobs after upload. `MemosController#enqueue_processing` is the reuse point for Cloud conversion processing.
- Native local storage already has per-memo paths plus SQLite records containing text/audio/image/document/link paths and metadata (`ios/Arya/Sources/OnDevice/LocalMemoStorage.swift`, `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoStorage.kt`). Current capture implementation only writes conventional singular `audio`, `image`, and `document` files, and does not populate the corresponding SQLite path fields or persist local text/link values. This conflicts with the Phase 6 repeatable/multiple-source UI and must be corrected as part of the reliable Phase 7 local-content manifest—not worked around by guessing paths. The iOS GRDB schema is built by its single `createLocalMemos` migrator and Android Room is at schema version 1, so the manifest expansion must include an additive iOS migration and Room version/migration (or explicitly destructive development-only reset, consistent with the no-legacy-data decision).
- [x] Phase 7 must make local content **viewable/playable on its owning device**, both after Cloud → Local conversion and for existing local memos where raw content is still available. The memo detail UI needs local-mode controls backed by a read-only native bridge: render returned text/link metadata in the web view and have native preview/play sandboxed audio, image, and document files using platform-native viewers.
- [x] Treat real-device integration validation as a **dedicated follow-on validation phase** after Phase 7 implementation, rather than a Phase 7 completion blocker. Retain automated iOS/Android coverage as the Phase 7 verification baseline. Device connection/provisioning and Rails-server reachability are prerequisites for that subsequent validation phase.
- There are no active users or legacy memos/files. Phase 7 can therefore replace the incomplete local-capture bookkeeping directly: no compatibility migration, recovery fallback, or “legacy content unavailable” UI is needed.
- The existing sync bridge proves that browser JS performs authenticated Rails networking while native bridge messages carry JSON only. Phase 7 must not send file bytes through this channel: Local → Cloud needs a deliberate native-to-Rails authenticated multipart-transfer protocol, and Cloud → Local needs a cloud-content manifest with text/link content plus safe attachment download URLs.
- `ExtractionFanIn` already serializes cloud extraction completion and queues categorization once (`app/jobs/concerns/extraction_fan_in.rb`). A conversion must reset stale extraction/failure state before reusing `MemosController#enqueue_processing`.
- The shared memo partial is already Turbo-replaced as cloud jobs progress and distinguishes Cloud/Full Privacy (`app/views/memos/_memo.html.erb`), making it the natural location for individual transition actions; the index has no current selection/action toolbar. Local-mode detail rendering currently contains only a generic privacy notice, while cloud detail already renders all raw-content variants.
- The existing Hotwire Native bridge pattern is established for recorder, pickers, local categorization, link fetching, and sync. Its current JavaScript components and matching Swift/Kotlin registrations provide the direct extension points for a transition/content bridge. The memo form already has an up-front stable UUID used as the local storage key (`app/views/memos/_form.html.erb`).

## Approach
Use explicit, user-confirmed per-memo and bulk actions backed by a dedicated transition bridge:

1. A Rails action prepares/accepts an authenticated conversion request and enforces ownership and legal source state.
2. Use a short-lived, single-use, server-recorded **transfer capability** scoped to user, memo, and direction. Browser JS requests it under the normal Devise session; the native `bridge--privacy-transition` receives only that narrow token and performs direct HTTPS multipart upload/download work. This avoids routing local raw bytes through bridge JSON or depending on native cookie/CSRF replication.
3. The native component owns local filesystem and SQLite work (collect/upload local content for Local → Cloud; download/persist cloud content for Cloud → Local). Rails exposes a cloud-content manifest containing sensitive text/link data and expiring direct attachment URLs only to an authorized capability.
4. Rails changes cloud state transactionally only after the corresponding native transfer succeeds. Every Local → Cloud conversion resets pipeline state and reuses attachment/extraction/categorization so cloud-derived metadata replaces local-derived metadata.
5. Each direction is recoverable/idempotent: a failed download/upload must leave the original source intact. The UI obtains web consent before starting; destructive cleanup happens last only after one native finalization confirmation (batch-level for bulk), and only for items whose transfer succeeded.

## Finalized decisions
- Provide individual and bulk conversion now.
- Require two-stage consent: an explanatory web confirmation before starting, then one native finalization confirmation after transfer completion. Bulk finalization summarizes ready and failed items; only successful items are cleaned up.
- Use short-lived, server-recorded, single-use transfer capabilities rather than sharing WebView cookies/CSRF state with native HTTP clients or placing file bytes in bridge messages.
- Local → Cloud always re-runs cloud extraction/transcription, categorization, and embedding; cloud-derived title/category/tags/summary replace local-generated values when processing completes.
- There are no pre-Phase-7 user memos to migrate. Make local manifests complete for all future captures and conversions, without a legacy compatibility layer.
- Local memo detail content is available only inside Hotwire Native. Plain web browsers continue to display only metadata/privacy messaging for local memos, because they cannot access the device sandbox.

## Pre-implementation architecture mapping

The following snapshot records Phase 6 behavior and gaps that drove Phase 7. “Current” and “not implemented” statements in this section describe that baseline; implementation outcomes appear later in this document.

### 1. Current Memo Rendering (Cloud vs Local)

#### Cloud Mode (`privacy_mode: cloud`)
- **Rendered fields:**
  - Title, category, tags, summary (always)
  - Processing status badge (while not `done`)
  - `text_content` (if present)
  - Image descriptions from `metadata["images"][].description`
  - Image previews via `memo.images.each` (Active Storage URLs)
  - Document links via `memo.documents.each` (Active Storage URLs)
  - Link URLs with fetched title/description from `metadata["links"][]`
  - Audio player via `url_for(memo.audio)` if present
- **Hidden in Rails view:** raw attachment URLs are derived and populated by `Memo#refresh_attachment_urls` after attachment save

#### Local Mode (`privacy_mode: local`)
- **Rendered fields:**
  - Title, category, tags, summary (only metadata)
  - Generic message: "This memo's content lives only on the device that created it."
- **Hidden in Rails view:** no raw content rendered (text_content always nil per validation)
- **NOT YET IMPLEMENTED:** local-mode content display (audio playback, image preview, document viewer, link opening)

### 2. Active Storage Behavior

- **Cloud-mode attachments:** `memo.audio`, `memo.images`, `memo.documents` (has_one_attached, has_many_attached)
- **Attachment lifecycle:**
  - Created: `#attach()` in `MemosController#attach_content` (Phase 6, only cloud)
  - URL derived: `Memo#refresh_attachment_urls` reads blob URLs post-save
  - Columns populated: `audio_url`, `image_urls[]`, `document_urls[]` (display/cache columns)
  - Purge: attachment deleted when blob is deleted or attachment is detached
- **No local-mode attachments:** Phase 4/5 never attach files server-side for local memos

### 3. Sync Payload (Phase 5 `GET /memos/sync.json`)

**Explicitly metadata-only** (`app/views/memos/sync.json.jbuilder`):
```json
[
  {
    "id": "uuid",
    "title": "...",
    "category": "...",
    "tags": ["..."],
    "summary": "...",
    "privacy_mode": "local|cloud",
    "content_type": "voice|text|link|image|document|mixed",
    "processing_status": "pending|transcribing|categorizing|generating_embedding|done|failed|extracting",
    "created_at": "ISO8601",
    "updated_at": "ISO8601"
  }
]
```

**Excluded intentionally:**
- `text_content` (raw text never cached on-device per Phase 5 decision 3)
- Attachment URLs (no raw files synced to local DB)
- `link_urls` (raw URLs never cached on-device)
- `metadata` (derived only, not synced)
- `embedding` (no vector search yet in Phase 5)

### 4. Native Bridge/Storage APIs (Phase 4/5)

#### iOS: `LocalMemoStorage.swift`
- **File paths:**
  - `audioURL(memoId:)` → `Documents/AryaMemos/{memoId}/audio.m4a`
  - `imageURL(memoId:)` → `Documents/AryaMemos/{memoId}/image.jpg`
  - `documentURL(memoId:)` → `Documents/AryaMemos/{memoId}/document.pdf`
- **SQLite table** (`local_memos`, GRDB):
  - Metadata columns: id, title, category, summary, tags, privacyMode, contentType, processingStatus, createdAt, updatedAt, syncState
  - **Path columns (currently NOT populated):** textFilePath, audioFilePath, imageFilePaths (JSON array), documentFilePaths (JSON array), linkUrls (JSON array)
  - Generic storage: `metadata` (JSON)
  - Other: `embedding` (blob, unused Phase 5), sync bookkeeping columns

#### Android: `LocalMemoStorage.kt` + `LocalMemoDatabase.kt` (Room)
- **File paths:**
  - `audioFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/audio.wav`
  - `imageFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/image.jpg`
  - `documentFile(context, memoId)` → `context.filesDir/AryaMemos/{memoId}/document.pdf`
- **Room table** (`LocalMemoRecord`):
  - Metadata columns: same as iOS
  - **Path columns (currently NOT populated):** textFilePath, audioFilePath, imageFilePaths, documentFilePaths, linkUrls
  - Generic storage: `metadata` (JSON string)
  - Other: `embedding` (blob, unused Phase 5), sync bookkeeping

#### Current Bridge Components (Phase 4/5)
1. **`RecorderComponent`** (voice): writes to `audioURL(memoId)`, replies only with `{transcript}` text
2. **`ImagePickerComponent`** (image): writes to `imageURL(memoId)`, replies with `{text, description}`
3. **`DocumentPickerComponent`** (document): writes to `documentURL(memoId)`, replies with `{text}`
4. **`LocalLinkFetcherComponent`** (link): fetches URL, replies with `{title, description}` (no file write)
5. **`LocalCategorizerComponent`** (categorization): accepts `{text, imageDescription}`, replies with `{title, category, tags, summary}`
6. **`SyncComponent`** (metadata sync): pulls/pushes via authenticated Rails endpoints

**Critical gap:** None of the capture bridges persist their outputs into the SQLite path fields. Image/document files are written to disk but only audio path awareness exists implicitly. Typed text and link URLs are never persisted at all (correct privacy-wise, but makes them unrecoverable).

### 5. Phase 7 Transfer Direction Requirements

#### Local → Cloud Transfer
**What to collect from device:**
- `text_content` text file (if exists)
- `audio_url` file (if exists)
- `image_urls[]` files (if exist)
- `document_urls[]` files (if exist)
- `link_urls[]` array values (if exist)
- Image descriptions from `metadata["images"][]` (preserve)

**Transfer protocol:**
- Native multipart HTTP POST to `POST /memos/{id}/convert_to_cloud` with bearer token
- Parts: `memo[text_content]`, `memo[audio]` (binary), `memo[images][]` (binaries), `memo[documents][]` (binaries), `memo[link_urls][]` (text array)
- Rails response: capability token consumed; memo switched to `cloud`, content attached, pipeline reset & enqueued

**Cloud-side aftermath:**
- `MemosController#attach_content` attaches all files to Active Storage
- `Memo#refresh_attachment_urls` derives `audio_url`, `image_urls`, `document_urls`
- `MemosController#enqueue_processing` resets `text_content`, `embedding`, extraction metadata, and queues appropriate jobs
- Jobs (`TranscribeJob`, `AnalyzeImageJob`, etc.) override local-generated metadata with cloud results

#### Cloud → Local Transfer
**What to manifest/download:**
- `text_content` text (if present) → sandbox text file
- `link_urls[]` array → stored in SQLite
- `audio.attached?` → download blob to `audioFile(context, memoId)` via expiring URL
- `images.attached?` → download each blob to collision-safe image files via expiring URLs
- `documents.attached?` → download each blob to collision-safe document files via expiring URLs
- `metadata["images"][]` descriptions (if present) → preserved in local SQLite metadata
- `metadata["links"][]` title/description (if present) → preserved in local SQLite metadata

**Transfer protocol:**
1. JS requests manifest: `GET /memos/{id}/convert_to_local_manifest` → Rails returns JSON with text/link content and expiring S3 URLs
2. Native downloads: streams each URL into staging directory, atomically promotes on full success
3. Native notifies Rails: `POST /memos/{id}/convert_to_local_finalize` with bearer token → Rails purges cloud content, sets `privacy_mode: local`, broadcasts update

**Cloud-side aftermath:**
- Active Storage audio/images/documents deleted
- `text_content`, `link_urls`, `audio_url`, `image_urls`, `document_urls` cleared
- `embedding`, extraction-related `metadata` fields cleared
- `privacy_mode` set to `local`
- Processing status reset to `pending` (content is now local-only)

### 6. Local Content Display (Baseline Gap)

#### Planned Read-Only Bridge
**Purpose:** Allow web view to request platform-native display of sandboxed local files without exposing paths to JavaScript or allowing arbitrary file access.

**Protocol:**
- `web -> native "preview" { memoId, contentType, attachmentIndex }` → native opens system viewer
- `web -> native "readText" { memoId }` → native returns `{ text }`
- `web -> native "readLinks" { memoId }` → native returns `{ links: ["url1", "url2"] }`
- Native never replies with file paths or attachment data; only operational confirmations or limited text strings

**Native Implementation:**
- iOS: `AVAudioPlayerViewController`, `UIImageViewController`, `PDFViewController`, `WKWebView` for links
- Android: `MediaPlayer`, `ImageView`/Gallery intent, `PdfRenderer`, `Intent.ACTION_VIEW` for links

#### View Changes Needed
- Local memo show page needs: text display area, audio player, image gallery, document viewer list, link list
- All backed by bridge calls only; no Rails-side content access

---

### 7. Complete Local Content Manifest Requirement

To make Phase 7 work reliably, we must upgrade Phase 4/5 capture to populate all path fields:

| Content Type | File Path(s) | SQLite Field(s) | Bridge Reply | Phase 7 Role |
|---|---|---|---|---|
| Voice | `audioURL()` | `audioFilePath` | `{transcript}` | Upload/download audio file |
| Text (typed) | Text file (NEW) | `textFilePath` (NEW) | N/A | Upload text file OR store locally |
| Image | `imageURL()` × N | `imageFilePaths[]` | `{text, description}` | Upload/download image files |
| Document | `documentURL()` × N | `documentFilePaths[]` | `{text}` | Upload/download document files |
| Link | (no file) | `linkUrls[]` | `{title, description}` | Upload/download link URLs (no file) |

This ensures Phase 7 has a complete, discoverable manifest for every local memo's content.

## Implementation blueprint

### Rails transfer lifecycle
- Add a `TransferCapability` model/table with a digest of an opaque random token (never persist the plaintext), `user_id`, `memo_id`, direction (`to_cloud`/`to_local`), expiry, state/timestamps, and a purpose-limited finalization token/digest where needed. Index lookup/expiry fields and expire/reject unused or terminal capabilities.
- Add authenticated preparation endpoints for one memo and a validated bulk selection. They verify ownership, source mode, and non-terminal transfer state, then issue one capability per memo so bulk failures stay isolated.
- Add a token-authenticated Local → Cloud multipart endpoint. It accepts raw text, link URLs, and named audio/image/document parts directly from the native client; validates capability scope and the expected source manifest; atomically switches to `cloud`, attaches content, clears local-only transition markers, resets stale `text_content`, `embedding`, extraction metadata/status/error state, refreshes attachment URLs, consumes the capability, and invokes the existing `enqueue_processing` pipeline. No native raw file crosses bridge JSON.
- Add a token-authenticated Cloud → Local manifest endpoint. It returns text/link content, filenames/content types, sanitized derived metadata, and expiring direct Active Storage download URLs. It consumes the download capability and supplies a separate short-lived single-use finalization capability only after the manifest is issued.
- Add the finalization endpoint. It accepts only the scoped finalization capability after native storage/download success and user consent; transactionally purges Active Storage audio/images/documents, clears cloud raw fields (`text_content`, `link_urls`, derived attachment URLs, embedding, and content-derived `metadata`), changes `privacy_mode` to `local`, marks completion, and broadcasts the memo update. If download/finalization fails or is cancelled, cloud source content remains unchanged.

### Native transfer and local content access
- Add `bridge--privacy-transition` on the memo detail/index pages. JS starts prepared transfer sessions, passes only memo ids/direction/capabilities/manifests to native, reports per-item progress/results into the web UI, and requests native batch finalization confirmation. It does not serialize files or raw local content.
- Implement matching Swift/Kotlin bridge components and a native HTTP transfer client. Local → Cloud reads a complete manifest and streams multipart data using the capability bearer authorization. Cloud → Local streams downloads into a staging directory, verifies each write, atomically promotes the completed staging directory/SQLite record, and only then reports ready-for-finalization.
- Extend `LocalMemoStorage`/Room/GRDB with a full local-content manifest API. Persist actual text in a sandbox text file, URL arrays, audio path, image/document path arrays, attachment names/types, and safe metadata. Update existing recorder/image/document/link capture bridges to register each captured value/attachment in this manifest; use unique attachment filenames so multiple selections do not overwrite each other. Remove a memo’s entire manifest/files only after native finalization consent and accepted Rails result.
- Add read-only local-content bridge operations for memo details. Return local text/link data to the rendered detail view; launch native audio playback, image preview/gallery, document viewer, and external/browser link opening for sandbox paths/URLs. These operations are enabled only for Hotwire Native/local memos.

### UX and bulk behavior
- Add memo-detail conversion controls, mode-specific availability/error states, and a local-content section. Add index checkboxes, a bulk action toolbar, direction chooser, initial confirmation modal, and progress/result panel.
- Process bulk items independently with bounded native concurrency. The UI reports each item as transferred/ready, failed, cancelled, or finalized. The final native prompt describes exactly which successful items will have their old source deleted; failed/cancelled items are untouched and retryable.

## Files to modify
- `db/migrate/*_create_transfer_capabilities.rb` (new), `db/schema.rb`
- `app/models/transfer_capability.rb` (new), `app/models/memo.rb`
- `config/routes.rb`, `app/controllers/memos_controller.rb`, and a dedicated token-authenticated transition controller/service layer (new)
- `app/views/memos/index.html.erb`, `_memo.html.erb`, `show.html.erb`, plus focused transition/bulk-toolbar partials (new as needed)
- `app/javascript/controllers/bridge/privacy_transition_controller.js` (new), and `app/javascript/controllers/index.js`
- iOS: `Sources/Bridge/PrivacyTransitionComponent.swift` (new), `Sources/OnDevice/LocalMemoStorage.swift`, a new native transfer/download client, `AppDelegate.swift`, and XCTest coverage
- Android: `bridge/PrivacyTransitionComponent.kt` (new), `ondevice/LocalMemoStorage.kt`, `ondevice/LocalMemoDatabase.kt`, a new native transfer/download client, `AryaApplication.kt`, and instrumented tests
- Rails model/controller/request/service/job tests and native bridge/storage/HTTP-client tests
- `README.md`, `PLAN.md`

## Reuse
- `Memo#refresh_attachment_urls` for cloud attachment URL derivation.
- `MemosController#attach_content` and `#enqueue_processing` for accepted cloud uploads and post-upload processing.
- Existing `BridgeComponent` request/callback protocol in `bridge--sync`, `bridge--image-picker`, and their Swift/Kotlin counterparts; component registration lists in `ios/Arya/AppDelegate.swift` and `android/.../AryaApplication.kt` are the required native integration points.
- Existing local SQLite `LocalMemoRecord` fields and local memo-directory conventions, extended into one complete content manifest rather than creating a second local store.
- `Memo#expected_extraction_sources`, `MemosController#attach_content`, `#enqueue_processing`, `ExtractionFanIn`, and the existing jobs for the Local → Cloud post-upload cloud pipeline.
- `Memo#refresh_attachment_urls` and Active Storage attachment APIs for attachment materialization/purge.

## Decisions needed
- [x] Include both **per-memo and bulk conversion** in Phase 7. Bulk operations need item selection, per-item progress/outcomes, and failure isolation so one bad transfer does not prevent other selected memos from completing.
- [x] **Use two-stage consent:** a web confirmation before an individual/bulk transfer starts, then one native finalization confirmation after transfer success. For bulk conversion the final prompt is batch-level and summarizes ready/failed items; cleanup applies only to ready items, while failed items retain their original source content.
- [x] **Use short-lived, single-use server-recorded transfer capabilities.** Tokens are scoped to the authenticated user, memo, and direction; native performs direct multipart upload/download using the token. This keeps raw bytes out of Hotwire bridge JSON and avoids sharing Devise session cookies/CSRF credentials with native HTTP clients.
- [x] **Local → Cloud always re-runs cloud processing** after upload. Existing local generated metadata may remain displayed during processing, but `TranscribeJob`/extraction and cloud categorization replace it with cloud-derived results before the memo becomes `done`.

## Steps
- [x] Map the current rendered memo fields, Active Storage behavior, sync payload, and native bridge/storage APIs needed for both transition directions.
- [x] Finalize the capability-backed native transfer protocol, authorization/state validation, stale-job state reset, failure recovery, and confirmation semantics.
- [x] Add a short-lived/single-use transfer-capability persistence model and Rails endpoints/services for receiving a Local → Cloud multipart transfer, serving an authorized Cloud → Local manifest, and finalizing Cloud content deletion/mode switch.
- [x] Add the Stimulus/native transition bridge for iOS and Android, including read-only local-content retrieval plus platform-native audio/image/document preview handlers.
- [x] Extend local SQLite/file storage for a reliable multi-file local-content manifest: persist/retrieve text, URLs, attachment path arrays and metadata by memo id; use collision-safe per-attachment filenames; delete only confirmed finalized content; migrate/correct existing capture writers to keep the manifest accurate.
- [x] Add per-memo and bulk transition controls, item selection, progress/outcome reporting, errors, and confirmations; add local-mode content display/play/open controls backed by the read-only native bridge.
- [x] Add Rails, iOS, and Android regression coverage and update project documentation.

## Verification
- Rails tests cover capability token digest/expiry/single-use behavior, ownership, invalid source state, malformed manifests, attachment/text/link transfer for every content combination, pipeline reset/re-dispatch, raw-content purge, Turbo/broadcast-visible mode changes, bulk failure isolation, and no-data-loss ordering for every failure/cancel path.
- iOS `xcodebuild test` and Android `connectedDebugAndroidTest` cover capability-authenticated multipart upload, manifest download/staging/atomic promotion, complete manifest persistence, local rendering/preview dispatch, progress results, and cleanup only after acknowledged success.
- A dedicated post-implementation real-device validation phase will run the same bidirectional conversion scenarios on provisioned iOS and Android devices connected to the development Mac and able to reach the Rails server. It is planned separately from Phase 7 implementation and does not block automated Phase 7 verification.
- Manual real-device checks convert text, voice, link, image, document, and mixed memos in both directions, individually and in a partially failing bulk selection; confirm Cloud mode makes content available on another device, while Local mode removes server raw content, retains it only in local sandbox storage, and renders/plays it only through the local native bridge.

## Implementation notes / deviations (discovered while completing this phase)
- The prior session's resumed state had Rails transfer-capability plumbing (`TransferCapability`, `PrivacyTransitionsController`, `MemosController#prepare_transition(s)`) already written and passing its own tests, but the native/JS side was materially incomplete and, in places, did not compile:
  - iOS's `PrivacyTransitionComponent.swift` only implemented a stub `to_local` manifest fetch (no download, no finalize, no `to_cloud` at all) and had never been built (`localPath`/`localLinks` used optional-chaining on values `try?`'s automatic-flattening (SE-0230) had already made non-optional - a straight compile error once actually built).
  - Android's `PrivacyTransitionComponent.kt` didn't handle the `transfer` bridge message at all, and its capture bridges (`RecorderComponent`, `ImagePickerComponent`, `DocumentPickerComponent`) still wrote to the old Phase 4 singular `audio.wav`/`image.jpg`/`document.pdf` paths and never called any `register*` manifest function - so `imageFilePaths`/`documentFilePaths`/`audioFilePath` were always empty and multi-attachment memos would silently overwrite their own files.
  - Neither platform ever persisted typed `text_content` or `link_urls[]` into the local manifest, even though `LocalMemoRecord`/`LocalMemoRecord` (Room) already had `textFilePath`/`linkUrls` columns from a previous session - `writeText`/an Android equivalent existed (iOS) or didn't exist at all (Android) but nothing ever called them.
- Completed, in order:
  1. **Local content manifest completeness** (both platforms): added collision-safe `attachmentFile`/`attachmentURL` writers to the two capture-only bridges that didn't yet use them (Android's Recorder/ImagePicker/DocumentPicker; iOS's were already wired from the earlier session), added `writeText`/`registerLinks` (iOS) and `writeText`/`registerLinks` (Android, newly added) driven by two new bridge messages - `local_categorizer`'s `organize()` now also fires a fire-and-forget `registerText` message whenever the literal typed-text field has a value, and `local_link_fetcher`'s `fetch()` fires `registerLinks` with the URL(s) + fetched title/description. These are the only two capture sources with no raw file and no cloud job that can regenerate them later (voice/image/document text is always re-derived server-side by `TranscribeJob`/`AnalyzeImageJob`/`ExtractDocumentTextJob` after upload, so it doesn't need native persistence beyond the file itself).
  2. **Full native transfer client** (both platforms): `PrivacyTransitionComponent` now implements both directions end-to-end - Local → Cloud reads the local manifest and performs a real multipart/form-data POST (hand-built body, no third-party HTTP dependency added) to `/privacy_transitions/to_cloud` with the capability bearer token; Cloud → Local fetches the manifest, downloads every attachment into a scratch/staging directory, and only promotes (moves) them into the real per-memo sandbox directory once every download has succeeded, then calls `/privacy_transitions/finalize_to_local`. Both directions gate their destructive step (local file deletion for Local → Cloud; cloud purge for Cloud → Local) behind a second native confirmation dialog (`UIAlertController`/`AlertDialog`) shown only after the transfer itself has already succeeded - matching the plan's two-stage-consent decision.
  3. **Read-only local content bridge**: added `readLinks` (alongside the already-present `readText`) and wired a "Show local links" button/target in `_memo.html.erb`; `preview` (audio/image/document) was already present from the prior session on both platforms - Android's version now uses a `FileProvider` (new `res/xml/file_paths.xml` + manifest `<provider>` entry) instead of a bare `file://` URI, since plain file URIs are blocked by `FLAG_GRANT_READ_URI_PERMISSION` targets on modern Android.
  4. **Bulk/per-memo UI**: the per-memo convert button, status line, and the index page's bulk checkbox/toolbar (`privacy_bulk_controller.js` + `MemosController#prepare_transitions`) were already present from the prior session and needed no changes - only the local-content section gained the links button/target above.
  5. **Regression coverage**: added Rails controller tests for `prepare_transition`/`prepare_transitions` (per-memo capability issuance, ineligible-mode rejection, ownership scoping, bulk failure isolation) and for `to_cloud` (attachment upload + mixed content-type inference + image-description metadata, rejecting an already-cloud memo, single-use capability replay rejection); added iOS `LocalMemoStorageTests` cases for `writeText`/`registerAttachment`/`registerLinks`/`replaceContent`/`clearManifest`; added the equivalent Android `LocalMemoStorageTest` cases (same five behaviors) to `androidTest`.
- Verified locally (see below) with `bin/rails test`, `xcodebuild test` (iPhone 17 simulator), and `./gradlew :app:assembleDebug` / `:app:compileDebugAndroidTestKotlin` (real device/emulator instrumented-test execution is out of scope for this environment and remains part of Phase 7b, per the existing decision above).

## Verification (results)
- `bin/rails test`: 93 runs, 263 assertions, 0 failures (includes the new `prepare_transition(s)` and `to_cloud` attachment/replay coverage above).
- `bundle exec rubocop` on every new/changed Ruby file: no offenses.
- iOS: `xcodebuild -project Arya.xcodeproj -scheme Arya -destination 'platform=iOS Simulator,name=iPhone 17' build` succeeds; `xcodebuild test ... -only-testing:AryaTests/LocalMemoStorageTests` passes all 10 cases (5 pre-existing Phase 5 cases + 5 new Phase 7 manifest cases). The full `AryaTests` run has one pre-existing, unrelated failure (`LlmWrapperTests.testCategorizesFromImageDescriptionAloneWhenTextIsEmpty`, real on-device SmolLM2 inference on the Simulator) not touched by this phase.
- Android: `./gradlew :app:compileDebugKotlin`, `:app:assembleDebug`, and `:app:compileDebugAndroidTestKotlin` all succeed (no connected device/emulator was available in this environment to actually run `connectedDebugAndroidTest` - tracked under Phase 7b's real-device validation, consistent with the existing decision that real-device runs are a follow-on phase, not a Phase 7 completion blocker).
