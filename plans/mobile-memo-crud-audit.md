# Complete Mobile Memo CRUD

## Context

Users cannot currently perform all Memo CRUD actions in iOS or Android. Both apps share Rails screens through Hotwire Native, with matching native bridges.

Current support matrix:

| Action | Cloud memo | Full Privacy memo | Notes |
|---|---|---|---|
| Create | Yes | Yes | Native `+` opens `/memos/new`; Full Privacy create also queues on network failure. |
| Read | Yes | Yes | Rails index/detail render metadata; native privacy-transition bridge reads/previews device-only text, links, audio, images, and documents. |
| Update | Yes | Yes | Shared Edit screen updates title/category/summary/tags online. Raw content, type, and privacy mode are intentionally outside this edit surface. |
| Delete | **No** | **No** | No DELETE route, controller action, or UI exists. Local sandbox files and metadata mirrors therefore cannot be removed as a Memo action. |

Goal: add safe deletion for both modes, immediately remove Full Privacy content from current device, and propagate tombstones so other signed-in devices remove stale metadata/content during sync. Offline update/delete remain outside scope; existing offline requirement covers Full Privacy creation and viewing.

## Approach

Add user-scoped Rails destroy support and deletion tombstones. Destroy server record transactionally with tombstone creation; purge Active Storage through existing attachment associations and revoke transfer capabilities through dependent cleanup. Return HTML redirect for browser use and JSON success for bridge use.

Use existing `bridge--privacy-transition` component for native deletion orchestration: confirm destructive action, DELETE server record with CSRF/session credentials, then ask native code to call existing `LocalMemoStorage.clearManifest`. Server-first ordering avoids deleting irreplaceable device-only content when server request fails. Tombstone sync provides eventual cleanup if immediate native callback fails and cleans copies on other devices.

Extend sync response from bare Memo array to `{ memos, deletions, cursor }`. Capture cursor before querying and bound both changed-Memo and tombstone queries by it. Persist cursor natively only after Memo upserts and deletions complete, preventing gaps and avoiding deriving progress from remaining rows. Apply deletions before pending pushes so stale queued updates cannot recreate/update deleted records.

Make queued jobs discard `ActiveRecord::RecordNotFound`, since deleting Memo while processing is valid.

## Files to modify

### Rails

- `config/routes.rb` — add `destroy` to Memo resources.
- `app/controllers/memos_controller.rb` — load Memo for destroy; transactionally create tombstone and destroy; return HTML/JSON responses; emit cursor-bounded sync data.
- `app/models/memo.rb` — destroy associated transfer capabilities.
- `app/models/user.rb` — associate deletion tombstones.
- `app/models/transfer_capability.rb` — no behavior change expected; association cleanup covered from Memo.
- `app/models/memo_deletion.rb` — new tombstone model keyed by user, deleted Memo UUID, and deletion timestamp.
- `db/migrate/*_create_memo_deletions.rb` — new tombstone table/indexes; no foreign key to deleted Memo.
- `app/views/memos/_memo.html.erb` — add destructive Delete control on detail view; native path uses bridge, browser path uses standard DELETE form with confirmation.
- `app/views/memos/sync.json.jbuilder` — render changed memos, tombstones, and sync cursor.
- `app/javascript/controllers/bridge/privacy_transition_controller.js` — confirm, issue authenticated DELETE, trigger native cleanup, and navigate to Memo list only on server success.
- `app/javascript/controllers/bridge/sync_controller.js` — consume structured sync payload and pass memos/deletions/cursor atomically to native side.
- `app/jobs/application_job.rb` — discard jobs whose Memo was deleted before execution.

### iOS

- `ios/Arya/Sources/Bridge/PrivacyTransitionComponent.swift` — handle local cleanup event and reply after completion.
- `ios/Arya/Sources/Bridge/SyncComponent.swift` — decode deletion IDs/cursor and pass them into storage apply.
- `ios/Arya/Sources/OnDevice/LocalMemoStorage.swift` — atomically apply upserts/deletions, clear deleted Memo files/search vectors, and persist explicit sync cursor.
- `ios/AryaTests/LocalMemoStorageTests.swift` — cover tombstone cleanup and cursor advancement.

### Android

- `android/app/src/main/java/dev/arya/arya/bridge/PrivacyTransitionComponent.kt` — handle local cleanup event and reply after completion.
- `android/app/src/main/java/dev/arya/arya/bridge/SyncComponent.kt` — decode deletion IDs/cursor and pass them into storage apply.
- `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoStorage.kt` — apply upserts/deletions, clear deleted Memo files/search vectors, and persist explicit sync cursor.
- `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoDatabase.kt` — add singleton sync-state entity/DAO support and bump Room schema version.
- `android/app/src/androidTest/java/dev/arya/arya/ondevice/LocalMemoStorageTest.kt` — mirror iOS tombstone/cursor tests.

### Tests/docs

- `test/controllers/memos_controller_test.rb` — cover authorization, Cloud/Local destroy responses, tombstone creation, capability cleanup, sync deletion payload, cursor bounds, and Delete UI.
- `test/jobs/*` or `test/application_job_test.rb` — verify queued work safely discards a deleted Memo where practical.
- `README.md` — update mobile sync/CRUD notes and structured sync protocol.

## Reuse

- `MemosController#set_memo` in `app/controllers/memos_controller.rb` — current-user scoping for show/edit/update; extend to destroy.
- `LocalMemoStorage.clearManifest` in `ios/Arya/Sources/OnDevice/LocalMemoStorage.swift` and `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoStorage.kt` — already removes sandbox files, SQLite row, and semantic-search vector.
- `bridge--privacy-transition` in `app/javascript/controllers/bridge/privacy_transition_controller.js` plus native counterparts — existing Memo detail bridge with Memo ID, status UI, native file access, and destructive transition patterns.
- `bridge--sync` protocol in `app/javascript/controllers/bridge/sync_controller.js` plus `SyncComponent` on both platforms — existing metadata pull and pending-change transport.
- Active Storage `has_one_attached`/`has_many_attached` associations in `app/models/memo.rb` — standard destroy cleanup for Cloud blobs/attachments.
- Existing confirmation style in privacy transition bridge and account deletion UI.

## Steps

- [x] Add `MemoDeletion` persistence with user ownership, UUID `memo_id`, `deleted_at`, uniqueness/indexing, and retention-friendly timestamp query.
- [x] Add user-scoped `DELETE /memos/:id`; create tombstone and destroy Memo in one transaction; clean transfer capabilities; return redirect for HTML and `204 No Content` for JSON.
- [x] Add detail-page Delete controls with clear warning. For Hotwire Native, delete server-side first, invoke native manifest cleanup, then return to list. For browser, use standard Rails DELETE submission.
- [x] Extend iOS and Android privacy-transition bridge handlers to reuse `clearManifest` for immediate device cleanup.
- [x] Replace sync array with cursor-bounded structured payload containing changed memos and deletion IDs.
- [x] Persist explicit sync cursor on both platforms and atomically apply upserts/tombstones; deletion removes local files, metadata row, pending change, and semantic vector.
- [x] Discard queued Memo jobs cleanly when target record has been deleted.
- [x] Update Rails, iOS, and Android automated tests and protocol documentation.

## Verification

- Run `bin/rails test`.
- Run iOS storage/unit tests with project’s documented `xcodebuild test` command.
- Run Android unit/instrumentation tests with Gradle on emulator/device.
- Manual iOS and Android matrix:
  - Create, open, metadata-edit, and delete Cloud Memo; verify detail/list removal and attachment purge.
  - Create, open/preview, metadata-edit, and delete Full Privacy Memo; verify server metadata, sandbox files, SQLite row, pending state, and local search result disappear.
  - Cancel confirmation and simulate failed DELETE; verify Memo and device-only content remain intact.
  - Delete on device A, sync device B; verify tombstone removes device B metadata, local content (if present), and search entry.
  - Delete Memo with queued processing jobs and verify workers do not retry/fail noisily.
  - Attempt to delete another user’s Memo and verify `404` with no tombstone or data loss.
