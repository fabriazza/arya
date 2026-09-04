# Arya — Phase 8 Plan (Semantic Search)

## Context
Phase 8 completes semantic search across both privacy modes. Cloud memos already receive 1536-dimensional OpenAI `text-embedding-3-small` vectors through `GenerateEmbeddingJob`; `Memo` already declares `has_neighbors :embedding`. Missing pieces: authenticated search endpoint, pgvector index, UI, voice queries, local embedding generation, sqlite-vec integration, and local index lifecycle.

Phase 5 deliberately left nullable/inert embedding fields in iOS GRDB and Android Room. Phase 7 now preserves enough local content to build useful vectors, but one gap remains: voice transcripts, image OCR, document text, and fetched link text cross the bridge for categorization without being retained as a unified local search source. Phase 8 must persist that composite text locally while keeping it off Rails.

Confirmed product behavior:
- Mass-market UX exposes one search box with no Cloud/Local mode selector. Every online search covers all memos automatically.
- Server searches Cloud memo content embeddings plus metadata-only embeddings for Full Privacy memos. Full Privacy raw content remains unavailable to Rails/OpenAI; only already-synchronized title/category/tags/summary contribute to its server vector.
- Hotwire Native also searches richer on-device vectors for Full Privacy memos in parallel. Client merges server and device rankings and deduplicates by memo UUID, so a local memo found through both metadata and private content appears once.
- Browser search still includes Full Privacy memos through their server-side metadata embeddings; opening one correctly states that content exists only on its originating device.
- Voice search works in native apps and browser. Native voice audio is transcribed on-device, then transcript participates in normal online all-memo search. Browser voice uploads ephemeral query audio for cloud transcription.
- Search query text is sent to server whenever network is available because one-box search always includes Cloud memos. UI/privacy documentation states this clearly. Full Privacy raw memo content, local vector, local rank, and query audio never leave device. Offline native search automatically falls back to device-only Full Privacy results.

## Approach

### 1. Server search
- Add dedicated `SearchController` routes for search page, server JSON search, and browser query transcription. Keep `MemosController` focused on memo CRUD/sync/transitions.
- Validate normalized query length; require Devise authentication for every endpoint.
- Generate query vector synchronously with existing `Embedder`, then query `current_user.memos.where.not(embedding: nil)` using Neighbor cosine distance. Limit result count (20) and return metadata-only JSON needed by result cards.
- Add pgvector HNSW cosine index migration (`vector_cosine_ops`, partial on non-null vectors) so nearest-neighbor queries scale.
- Refactor vector input into explicit reusable policies: Cloud memos use title + extracted/raw text + summary + tags + image descriptions; Full Privacy memos use only synchronized title + category + summary + tags. Dedicated metadata-embedding job writes local memo vectors without changing their on-device processing status.
- Add idempotent backfill task/job for every missing server vector. Metadata edits regenerate the applicable vector. Local creation/sync schedules metadata-only generation; transitions clear/rebuild using destination-mode policy.
- Extend `GroqTranscriptionClient` with an audio/blob-oriented entry point reused by memo transcription and ephemeral browser voice-query transcription. Query audio is held only for request duration and never attached to a Memo/Active Storage.

### 2. Local embedding model
- Use **`intfloat/multilingual-e5-small` Q8_0 GGUF**, 384 dimensions, through existing llama.cpp runtime family. This exceeds `all-MiniLM-L6-v2` baseline for Arya: retrieval-trained rather than generic similarity-only, multilingual (including Italian), 512-token context, and Q8 retrieval rankings reported effectively identical to full precision. Candidate artifact: `TwinSunsLLC/multilingual-e5-small-gguf/multilingual-e5-small-q8_0.gguf`, ~126 MiB, MIT metadata, derived from MIT base model.
- Follow E5 contract exactly: prefix stored memo input with `passage: ` and queries with `query: `; L2-normalize 384-float output. Use top-k ranking, not brittle absolute threshold (model has high cosine-similarity floor).
- iOS reuses current `LLM.swift` dependency’s public `getEmbeddings` API with a separate `LLM` instance/model, leaving SmolLM2 categorization instance untouched.
- Android adds isolated `:semanticsearch` native module using existing vendored llama.cpp sources. Isolation is required because current `:aichat` JNI binding has process-global generation model/context state and cannot safely load a second embedding model. New module exposes purpose-built embed/index/search JNI calls and statically absorbs its llama.cpp/ggml copy, matching existing module collision-avoidance pattern.
- Download embedding model on first native search with progress/status UI, checksum verification, atomic temporary-file rename, retry, and delete/re-download support. Server results may render first while local model/index becomes ready; after first successful load, incremental re-indexing remains local.

### 3. Local source and index lifecycle
- Add local-only `searchText` and `embeddingVersion` fields to GRDB/Room schemas. Increment iOS migration and Android Room database version with explicit migration; no destructive migration.
- Extend local categorizer bridge request handling to persist its complete labeled composite (`text` plus separately labeled image description) as `searchText`. This captures voice transcript, OCR, document text, link metadata, typed text, and mixed content without syncing any of it.
- Compose local passage from locally available `searchText` plus title/category/tags/summary and local image descriptions. Metadata-only local memos synced onto another device remain searchable from allowed metadata, while origin device gets richer content ranking.
- Build index lazily on first native search to avoid surprise ~126 MiB download during capture. Backfill every local row, then mark `embeddingVersion`; process only stale rows on later searches/syncs.
- Re-index local rows after categorization source persistence, metadata pull/update, and Cloud → Local content replacement. Delete vector entry after confirmed Local → Cloud cleanup. Use model/version string to force safe full re-index when model, prefixing, pooling, dimension, or normalization changes.

### 4. sqlite-vec storage
- Use dedicated on-device vector DB keyed back to memo UUID, rather than replacing existing GRDB/Room metadata databases.
- iOS adds pinned `jkrukowski/SQLiteVec` package (bundles sqlite-vec C source, iOS 13+) and stores 384-float vectors in a `vec0` table plus UUID↔integer-row mapping. This avoids coupling vec virtual-table lifecycle to GRDB migrations while retaining GRDB as metadata source of truth.
- Android `:semanticsearch` statically compiles SQLite amalgamation + pinned sqlite-vec C source into its JNI library and owns equivalent vector DB/mapping. This avoids Android framework SQLite’s lack of public extension-loading support and avoids replacing Room.
- Upsert/delete vector rows transactionally. Fetch ranked UUIDs from vec0, then hydrate result metadata from GRDB/Room in rank order. Keep existing inert embedding blob column only for schema compatibility; vec0 is search source of truth.

### 5. Search bridge, voice, deduplication, and result merging
- Add `bridge--semantic-search` web controller plus Swift/Kotlin `SemanticSearchComponent`.
- Protocol covers local text search, native recording start/stop + ephemeral Whisper transcript, indexing/model progress, model status, and model deletion. Raw query audio is deleted immediately after transcription.
- One form always starts both available branches in parallel: authenticated server JSON search, plus native local bridge search when running inside Hotwire Native. Browser uses server branch only; offline native keeps local branch results.
- Merge incomparable OpenAI and E5 rankings with Reciprocal Rank Fusion, never raw-distance comparison. Deduplicate by memo UUID before rendering; duplicate local hits accumulate rank evidence from both lists, prefer locally hydrated metadata, and receive one “Full Privacy” result card. Stable source priority breaks score ties.
- Render result cards with DOM APIs/`textContent`, not raw HTML from native metadata. Include accessible form label, keyboard submit, recording state, server/local progress, partial-failure messaging, empty state, result count, and navigation to existing memo show pages. No search-mode controls.

## Files to modify

### Rails/web
- `config/routes.rb`
- `app/controllers/search_controller.rb` (new)
- `app/services/embedder.rb`
- `app/services/groq_transcription_client.rb`
- `app/jobs/generate_embedding_job.rb`
- Server embedding backfill and local-metadata embedding job/task under `app/jobs/` or `lib/tasks/`
- `app/models/memo.rb` (shared embedding source / regeneration hook or service delegation)
- New pgvector index migration under `db/migrate/`
- `app/views/search/index.html.erb` (new)
- `app/views/layouts/application.html.erb` and/or existing navigation entry points
- `app/javascript/controllers/bridge/semantic_search_controller.js` (new)
- `app/javascript/controllers/browser_search_recorder_controller.js` (new)
- `app/javascript/controllers/bridge/local_categorizer_controller.js` (search-source persistence contract)
- Search controller/service/job/system tests under `test/`

### iOS
- `ios/project.yml` (SQLiteVec dependency)
- `ios/Arya/AppDelegate.swift` (bridge registration)
- `ios/Arya/Sources/OnDevice/LocalMemoStorage.swift` (migration, source/version fields, hydration hooks)
- `ios/Arya/Sources/OnDevice/LocalEmbedder.swift` (new; E5 download/load/embed contract)
- `ios/Arya/Sources/OnDevice/LocalVectorStore.swift` (new; sqlite-vec mapping/upsert/search/delete)
- `ios/Arya/Sources/Bridge/LocalCategorizerComponent.swift`
- `ios/Arya/Sources/Bridge/PrivacyTransitionComponent.swift`
- `ios/Arya/Sources/Bridge/SemanticSearchComponent.swift` (new)
- iOS tests for model vectors, ranking, migrations, lifecycle, and bridge payloads

### Android
- `android/settings.gradle.kts` (new `:semanticsearch` module)
- New `android/semanticsearch/` Gradle/CMake/JNI/Kotlin module
- Pinned sqlite-vec amalgamation/source provenance under `android/third_party/`
- `android/app/build.gradle.kts` (module dependency; Room schema version support as needed)
- `android/app/src/main/java/dev/arya/arya/AryaApplication.kt` (bridge registration)
- `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoDatabase.kt` (schema/version/migration)
- `android/app/src/main/java/dev/arya/arya/ondevice/LocalMemoStorage.kt`
- Existing local categorizer/privacy-transition components
- New `bridge/SemanticSearchComponent.kt`
- Android JVM/instrumented tests for model vectors, sqlite-vec ranking, migration, lifecycle, and bridge payloads

### Documentation
- `README.md`
- `PLAN.md` roadmap status after implementation
- `plans/phase8.md` implementation findings/results

## Reuse
- Server vectors/query provider: `app/services/embedder.rb`, `app/jobs/generate_embedding_job.rb`, `config/initializers/ruby_llm.rb`.
- pgvector model API: `Memo.has_neighbors :embedding` in `app/models/memo.rb`; installed Neighbor 1.2 relation scope accepts ownership/privacy chaining and explicit cosine distance.
- Browser STT transport/error style: `app/services/groq_transcription_client.rb`.
- Result content/card semantics: `app/views/memos/_memo.html.erb`.
- Native metadata/content source: iOS `LocalMemoStorage.swift`; Android `LocalMemoStorage.kt`/`LocalMemoDatabase.kt`.
- Bridge request/reply and Kotlin serialization patterns: existing `bridge--sync` and native `SyncComponent` implementations.
- Native voice: iOS `WhisperWrapper` + AVAudioRecorder pattern; Android `WhisperWrapper` + `AudioRecorder`.
- Local embedding runtime: existing LLM.swift/llama.cpp family and model downloader conventions.
- Privacy transition hooks: existing native `PrivacyTransitionComponent` + `clearManifest`/`replaceContent` paths.

## Steps
- [x] Confirm multilingual E5 Q8_0 model selection and artifact provenance/checksum policy.
- [x] Refactor reusable cloud embedding input; add regeneration/backfill and HNSW cosine index.
- [x] Add authenticated all-memo server search and ephemeral browser voice-transcription endpoints with strict ownership scoping, mode-specific embedding inputs, and validation.
- [x] Build one-box search page, query privacy disclosure, browser recorder, accessible states, safe result rendering, UUID deduplication, and rank fusion.
- [x] Persist local categorization composite as device-only `searchText`; add non-destructive GRDB/Room migrations and embedding-version tracking.
- [x] Integrate E5 Q8 model download/verification/load/embed on iOS and Android using existing llama.cpp family.
- [x] Integrate dedicated sqlite-vec vector stores and UUID mappings on both platforms.
- [x] Implement lazy backfill plus incremental re-index/delete hooks for sync, edits, capture, and both privacy transitions.
- [x] Add semantic-search native bridges, on-device voice-query transcription, progress/error/model-management protocol, and registration.
- [x] Add cloud and native tests, fixed multilingual semantic fixtures, privacy-contract tests, and Phase 1–7 regression runs.
- [x] Update `README.md`, roadmap status in `PLAN.md`, and this plan’s implementation-results notes.

## Verification

### Rails
- Search requires authentication and never returns another user’s memo.
- Server results include Cloud memos and Full Privacy memos with vectors derived only from synchronized metadata.
- Tests prove local `text_content`, attachment data/URLs, raw links, image descriptions, local search text, and device vectors cannot enter Full Privacy server embedding input or response.
- Cosine ordering works with controlled vectors; nil embeddings excluded; result cap enforced.
- Blank/oversized query rejected; OpenAI/Groq failures produce safe UI errors.
- Browser voice audio is never persisted to Memo/Active Storage.
- Metadata edits regenerate correct mode-specific vector; backfill is idempotent; pgvector index exists with cosine operator class.
- Run `bin/rails test`, RuboCop on changed Ruby, and existing security checks.

### Native/shared relevance
- Golden multilingual fixture set includes English and Italian queries/passages plus unrelated distractors. Assert relevant memo ranks first/within top-k on both platforms.
- Assert output dimension 384, finite values, L2 norm near 1, deterministic repeat ranking, E5 query/passage prefixes, and Q8 artifact checksum.
- Do not require byte-identical iOS/Android vectors; require same top-k ordering on golden fixtures.

### iOS
- GRDB migration preserves existing local rows/manifests/pending sync data.
- sqlite-vec upsert/search/delete and UUID mapping work against real file-backed DB.
- Lazy backfill indexes only local rows; metadata-only and rich-content local rows both rank; cloud rows excluded.
- Capture/sync/edit/conversion hooks mark stale, re-index, or delete correctly.
- Voice-query audio is deleted after Whisper transcription; device search works offline.
- Run `xcodegen generate`, `xcodebuild build`, and full `xcodebuild test` with existing macro-validation flags. Real-device pass covers microphone and performance/thermal behavior.

### Android
- Explicit Room migration preserves existing rows and manifests; no fallback-to-destructive migration.
- Build packages one isolated semantic-search `.so` per target ABI without ggml/sqlite symbol collisions.
- Real sqlite-vec JNI tests cover upsert/search/delete, UUID hydration, stale-version backfill, and Cloud exclusion.
- Run `./gradlew assembleDebug`, JVM tests, and full connected instrumented suite on emulator. Real-device pass covers microphone and latency/memory.

### End-to-end
- One typed query searches all memos without mode selection.
- Browser returns Cloud-content and Full-Privacy-metadata matches; native adds richer device-only Full Privacy matches.
- Same local memo returned by server metadata and device content appears once after UUID deduplication; rank fusion is deterministic and badges remain correct.
- Browser cloud voice and native on-device voice both feed same one-box search.
- Offline native search works from local index; server failure does not discard device results.
- First model download, interruption/retry, checksum failure, delete, and re-download.
- Existing memo, offline-created memo, metadata edit, Cloud → Local, and Local → Cloud each produce correct server and device index state.
- Network inspection proves only query text and server-permitted metadata cross network; native query audio, local raw content, vectors, and local ranking remain on-device.

## Decisions
- Confirmed: use `multilingual-e5-small` Q8_0 (~126 MiB, 384 dimensions) instead of English-only `all-MiniLM-L6-v2`. E5 supports Arya’s multilingual voice/content use case, is purpose-trained for retrieval, and stays within practical on-device size.
- Pin exact GGUF and sqlite-vec revisions/checksums during implementation; reject mismatches before atomic model promotion.

## Implementation results
- Server: `SearchController` serves one-box HTML, all-memo JSON results, and ephemeral browser STT. `MemoEmbeddingInput` enforces Cloud-content vs Full-Privacy-metadata inputs; dedicated jobs cover metadata vectors and idempotent backfill. Migration adds partial cosine HNSW index.
- Web: `bridge--semantic-search` runs server/device branches concurrently, renders whichever completes first, fuses ranks with RRF, deduplicates UUIDs, builds result DOM with `textContent`, handles partial failures, and supports browser/native voice.
- Local source: categorizer messages now include memo UUID and persist complete labeled `searchText`. GRDB migration and explicit Room 1→2 migration add `searchText`/`embeddingVersion`; offline queue hydration makes pre-sync memos searchable.
- iOS: direct llama C API is used for E5 because LLM.swift's generation-oriented `getEmbeddings` reads token output rather than pooled sequence output for this encoder and returned a zero vector in real testing. Arya now requests mean pooling and `llama_get_embeddings_seq`, normalizes output, verifies model SHA-256, and stores vectors through SQLiteVec 0.0.14.
- Android: new isolated `:semanticsearch` module statically links existing pinned llama.cpp plus SQLite 3.46.1/sqlite-vec v0.1.9. Purpose-built JNI provides pooled normalized embeddings and vector CRUD/KNN without colliding with `:aichat` globals or replacing Room.
- Lifecycle: first native search downloads/backfills lazily; sync/categorization/conversion changes clear version markers; Local→Cloud manifest deletion removes vector; model deletion clears index and invalidates versions for re-download/rebuild.
- Verification: Rails 104 runs/324 assertions, zero failures; RuboCop clean. iOS full Simulator suite (31 test methods, documented Vision skips only) passes, including real downloaded multilingual E5 inference and sqlite-vec ranking. Android 7 JVM tests + 23 connected tests pass on physical SM-A546B, including real E5 Italian retrieval, Room migration/storage, and sqlite-vec JNI ranking. `assembleDebug` succeeds.
