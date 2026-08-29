# NeoMind — Status & Phase 3 Plan (Cloud Mode)

## Context
Spec: `/Users/fabrizioazzarri/Downloads/neomind_prompt.md` — full 8-phase roadmap for
"second brain" voice/text/link/image/document capture app, dual privacy modes
(Full Privacy/local vs Cloud), Hotwire Native mobile wrapper, on-device ML bridges,
semantic search (pgvector + sqlite-vec).

## Status (confirmed against git log / schema / tests)
- **Phase 1 (Setup + Core Data Models): DONE.**
  Rails 8.1.3 app (`rails new neomind -d postgresql --css=tailwind`), PostgreSQL,
  `pgvector` extension enabled (`enable_extension "vector"`), Tailwind, Devise
  `User`, Active Storage installed, `Memo` model (uuid PK, enums
  `privacy_mode`/`content_type`, jsonb `tags`/`metadata`/`image_urls`/
  `document_urls`/`link_urls`, `has_one_attached :audio` +
  `has_many_attached :images/:documents`, `no_attachments_when_local`
  validation, `refresh_attachment_urls` callback), basic CRUD
  (index/show/new/create) behind Devise auth, model/controller tests.
- **Phase 2 (Voice Capture and Upload, base): DONE.**
  `recorder_controller.js` (Stimulus, `MediaRecorder` start/pause/stop),
  `MemosController#create` branches cloud (attaches audio via Active Storage)
  vs local (metadata-only, no-op attach — real on-device save deferred to
  Phase 4/5), Turbo Stream prepend into `#memos` list on create, tests green.
- **Not yet started:** Phase 3 (this plan), Phase 4/5 (native bridges, local
  SQLite/sync), Phase 6 (multimodal flows beyond voice), Phase 7 (mode
  transition), Phase 8 (semantic search UI). No `app/jobs/*` beyond
  `ApplicationJob`; Solid Queue gem present but not installed/configured (no
  `config/queue.yml`, no queue DB/schema, no `bin/jobs`); no LLM/STT client in
  Gemfile; `embedding` column deliberately deferred and still absent from schema.

## This plan's scope: Phase 3 — Cloud Mode Implementation
Per Deliverable 3: `TranscribeJob`, `CategorizeJob`, `GenerateEmbeddingJob`, wired
into Solid Queue, with Turbo Streams broadcasting results live as each job
completes. **Cloud-mode memos only** — local-mode stays metadata-stub until
Phase 4/5 native bridges exist (no regression to Phase 2's local branch).

## Decisions (confirmed with user)
- **STT:** Groq API, `whisper-large-v3-turbo` model
  (https://console.groq.com/docs/model/whisper-large-v3-turbo). No account/key
  yet — wire generically via `ENV["GROQ_API_KEY"]`, fails loudly/gracefully if
  unset (job errors, visible in UI via a `failed` status) so it's easy to plug
  in a real key later.
- **LLM for categorization:** provider choice left to me, optimizing for
  cost/performance, swappable later. **Decision: OpenAI `gpt-4o-mini`** via
  `ruby_llm` — cheap, fast, strong structured-output/JSON-mode support, and
  `ruby_llm` gives us a provider-agnostic interface so swapping to
  Anthropic/Groq-hosted Llama later is a config change, not a rewrite.
- **Embedding:** OpenAI `text-embedding-3-small`, dimension **1536**. Add the
  `embedding` column now (`vector(1536)` via `neighbor`).
- **`ruby_llm` gem (crmne/ruby_llm):** yes, use it for `CategorizeJob` (chat
  completion w/ JSON schema) and `GenerateEmbeddingJob` (`RubyLLM.embed`) —
  it natively supports OpenAI chat + embeddings, and Anthropic/Gemini/etc. as
  drop-in alternates later (spec's extensibility requirement).
  **Caveat:** `ruby_llm` is a chat/embeddings/image abstraction — it does not
  wrap Groq's file-upload audio-transcription endpoint. `TranscribeJob` will
  call Groq's `/openai/v1/audio/transcriptions` REST endpoint directly via
  `Faraday` (already a transitive dep; add explicitly), not through `ruby_llm`.
  I'll verify current `ruby_llm` provider list during implementation in case a
  future version adds native transcription support — if so, swap to it, but
  don't block the plan on that.
- **Secrets:** `.env` via `dotenv-rails` gem (`.env*` already gitignored).
  Add `.env.example` with `GROQ_API_KEY=`, `OPENAI_API_KEY=` placeholders.
- **Solid Queue:** install for real now — `bin/rails solid_queue:install`,
  `config/queue.yml`, dedicated `bin/jobs` worker process added to
  `Procfile.dev`. Use `:solid_queue` as the Active Job adapter in
  development too (not just production) so async job behavior is exercised
  and Turbo Stream broadcasts are visible while developing.
- **Live updates:** `turbo_stream_from @memo` on `show` (and a per-memo stream
  on `index`), jobs broadcast `replace` of the `_memo` partial (and/or a
  dedicated `_status` fragment) as `text_content` → `title/category/tags/summary`
  → `embedding` become available, so the UI updates without reload as
  Transcribe → Categorize → Embed progress.
- **Testing:** stub external HTTP with `webmock` (test group), no live API
  calls in CI/test. Plain `stub_request`, no VCR (keeps it simple; can add
  VCR later if cassette replay becomes worth it).

## Approach
- New `app/services/` directory for external API clients, kept fully separate
  from job orchestration classes (spec: "keep cloud and local processing logic
  as separate as possible... document every ... bridge clearly"). **Note:**
  `app/services` is a Zeitwerk autoload root, so these are top-level classes
  (`GroqTranscriptionClient`, `Categorizer`, `Embedder`), not under a
  `Services::` module — see "Implementation notes / deviations" below.
  - `GroqTranscriptionClient` — Faraday POST multipart audio to Groq,
    returns transcript text.
  - `Categorizer` — wraps `RubyLLM.chat` with a JSON-schema/response
    format prompt, returns `{title, category, tags, summary}`.
  - `Embedder` — wraps `RubyLLM.embed`, returns `Array<Float>` (1536-d).
- Jobs (`app/jobs/`), each cloud-mode-only, chained via `enqueue` on success,
  each sets a `processing_status` field and broadcasts progress:
  - `TranscribeJob` (voice only) → calls `GroqTranscriptionClient` → sets
    `text_content` → enqueues `CategorizeJob`.
  - `CategorizeJob` (any content_type with `text_content` present) → calls
    `Categorizer` → sets `title/category/tags/summary` → enqueues
    `GenerateEmbeddingJob`.
  - `GenerateEmbeddingJob` → calls `Embedder` on
    `"#{text_content}\n#{summary}\n#{tags.join(' ')}"` → sets `embedding`.
  - Each job rescues client errors, sets `processing_status: 'failed'` +
    `metadata["error"]`, broadcasts failure state instead of raising past
    Solid Queue's retry (avoid crashing the UI on a missing/invalid API key
    given Groq isn't wired up yet).
- `Memo` gains `processing_status` enum (`pending/transcribing/categorizing/
  embedding/done/failed`) migration, plus `embedding vector(1536)` column.
- `MemosController#create`, cloud-mode only: enqueue `TranscribeJob` if
  `content_type == 'voice'`, else enqueue `CategorizeJob` directly (text typed
  in immediately, no transcription needed) — mirrors spec §5.A/B cloud flows.
- Model: `broadcasts_to` style — either use Rails' built-in
  `broadcasts_refreshes_to` on `Memo`, or explicit `broadcast_replace_to`
  calls inside each job after `update!`. Prefer explicit calls in jobs (finer
  control over partial + target, matches "document every flow clearly").
- `show.html.erb` wraps content in `turbo_stream_from @memo`; `_memo` partial
  shows `processing_status` badge (e.g. "Transcribing…", "Categorizing…",
  spinner) alongside existing content.
- Solid Queue: `bin/rails solid_queue:install`, `Procfile.dev` gets
  `jobs: bin/jobs`, `config/environments/development.rb` sets
  `config.active_job.queue_adapter = :solid_queue`.
- `dotenv-rails` loads `.env` in dev/test; service clients read
  `ENV.fetch("GROQ_API_KEY")` / `ENV.fetch("OPENAI_API_KEY")` (via `ruby_llm`
  config) and raise a clear config error if missing, caught by the job's
  rescue → `failed` status (not a hard crash).

## Files to modify / create
- `Gemfile`: `ruby_llm`, `faraday`, `dotenv-rails`; test group: `webmock`
- `.env.example` (new), confirm `.env*` stays gitignored (already is)
- `config/initializers/ruby_llm.rb` (new) — configure OpenAI key from ENV
- `db/migrate/*_add_embedding_to_memos.rb` — `t.vector :embedding, limit: 1536` (via `neighbor`)
- `db/migrate/*_add_processing_status_to_memos.rb` — enum column + default `pending`
- `app/models/memo.rb` — `processing_status` enum, `has_neighbors :embedding` (neighbor gem)
- `app/services/groq_transcription_client.rb` (new)
- `app/services/categorizer.rb` (new)
- `app/services/embedder.rb` (new)
- `app/jobs/transcribe_job.rb` (new)
- `app/jobs/categorize_job.rb` (new)
- `app/jobs/generate_embedding_job.rb` (new)
- `app/controllers/memos_controller.rb` — enqueue jobs after cloud-mode create
- `app/views/memos/show.html.erb` — `turbo_stream_from @memo`
- `app/views/memos/_memo.html.erb` — processing-status badge
- `config/queue.yml`, `db/queue_schema.rb` (generated by `solid_queue:install`)
- `Procfile.dev` — add `jobs: bin/jobs`
- `config/environments/development.rb` — `config.active_job.queue_adapter = :solid_queue`
- `test/jobs/transcribe_job_test.rb`, `categorize_job_test.rb`,
  `generate_embedding_job_test.rb` (webmock-stubbed)
- `test/services/*_test.rb` for each client
- `README.md` — setup instructions incl. `.env`, running `bin/jobs`, Solid Queue

## Reuse
- `neighbor` gem (already in Gemfile) for the `embedding` column/query API —
  don't hand-roll pgvector SQL.
- Existing Turbo Stream plumbing from Phase 2 (`create.turbo_stream.erb`,
  `_memo` partial, `#memos` container) — extend rather than replace.
- Existing `Memo` enum pattern (`privacy_mode`, `content_type`) for the new
  `processing_status` enum — same style/comments referencing spec sections.
- `ApplicationJob` base class already generated — subclass it for the 3 new jobs.

## Steps
- [x] Add gems: `ruby_llm`, `faraday`, `dotenv-rails` (main group), `webmock` (test group); `bundle install`
- [x] `bin/rails solid_queue:install`; set `config.active_job.queue_adapter = :solid_queue` in `development.rb` (and confirm `test.rb` stays `:test`/inline for fast specs); add `jobs: bin/jobs` to `Procfile.dev`
- [x] `.env.example` with `GROQ_API_KEY=`, `OPENAI_API_KEY=`; `config/initializers/ruby_llm.rb` reading `ENV["OPENAI_API_KEY"]`
- [x] Migration: `embedding vector(1536)` column (`neighbor`), `has_neighbors :embedding` on `Memo`
- [x] Migration: `processing_status` enum column on `Memo` (default `pending`), enum defined in model with spec-referencing comments
- [x] `GroqTranscriptionClient#transcribe(memo)` — Faraday multipart POST to Groq Whisper endpoint, raises typed error on failure
- [x] `Categorizer#categorize(text)` — `RubyLLM.chat` (OpenAI `gpt-4o-mini`) with structured JSON output → `{title, category, tags, summary}`
- [x] `Embedder#embed(text)` — `RubyLLM.embed` (OpenAI `text-embedding-3-small`) → 1536-d array
- [x] `TranscribeJob`, `CategorizeJob`, `GenerateEmbeddingJob` — each: guard `memo.cloud?`, update status before/after, rescue → `failed` + `metadata["error"]`, broadcast via `broadcast_replace_to`
- [x] Chain: `TranscribeJob` success → enqueue `CategorizeJob`; `CategorizeJob` success → enqueue `GenerateEmbeddingJob`
- [x] `MemosController#create`: after cloud-mode save, enqueue `TranscribeJob` (voice) or `CategorizeJob` (text/other) — leave local branch untouched
- [x] `show.html.erb`: `turbo_stream_from @memo`; `_memo` partial: processing-status badge/spinner
- [x] Tests: webmock-stub Groq + OpenAI HTTP calls; job tests for success + failure (missing key) paths per job; service client tests; controller test asserting job enqueued on cloud create; update model test for new enum/column
- [x] `bin/rails db:migrate` and `bin/rails test` green (38 runs, 98 assertions, 0 failures)
- [x] Update `README.md`: prerequisites (Postgres, Ruby version), `.env` setup, `bin/setup`/`db:prepare`, running `bin/dev` (web+css+jobs), running tests, current phase status/roadmap summary

## Implementation notes / deviations (discovered while executing)
- **No `Services::` namespace.** `app/services` is a Zeitwerk *autoload root*
  (like `app/models`), so its files map to top-level constants, not
  `Services::X`. Classes are `GroqTranscriptionClient`, `Categorizer`,
  `Embedder`, plus one-class-per-file error classes
  (`TranscriptionError`, `CategorizationError`, `EmbeddingError`) and
  `CategorizationSchema`.
- **`processing_status` enum value renamed:** `embedding` →
  `generating_embedding`. The literal name `embedding` would have collided
  with the `embedding` vector column's own generated `embedding?`/`embedding`
  methods (enum defines a same-named boolean predicate). Documented in the
  model.
- **`ruby_llm` auto-parses schema responses.** With `.with_schema(...)`,
  `RubyLLM::Chat` already JSON-parses the model's structured output into a
  Hash (`response.content`) before returning — `Categorizer` does NOT call
  `JSON.parse` itself (that raised `TypeError` in testing).
- **Solid Queue uses its own database even in dev**, not just production:
  `config/database.yml` gained a `queue:` entry under `development` (mirrors
  the existing production trifecta), loaded from the already-generated
  `db/queue_schema.rb`. `test.rb` is untouched — Rails already defaults
  Active Job to the `:test` adapter in the test environment, so no queue DB
  is needed there.
- **Pre-existing Phase 1/2 bug found and fixed:** `active_storage_attachments.record_id`
  was `bigint` (the stock `active_storage:install` migration only reads
  `config.generators.orm`'s `primary_key_type`, never set globally, even
  though `Memo` uses a `uuid` PK). Writing a uuid string into a bigint column
  silently coerced via `to_i` (usually to `0`), so an attachment looked
  "attached" on the same in-memory record right after `.attach` but vanished
  on any fresh `Memo.find` — exactly what `TranscribeJob` does. Fixed via
  `db/migrate/20260828185633_fix_active_storage_attachments_record_id_for_uuid.rb`
  (changes the column to `uuid`; caught by the new job tests, which reload
  the memo from the DB rather than reusing the in-memory object like the
  Phase 1/2 tests did).

## Verification (results)
- `bin/rails test` → 38 runs, 98 assertions, 0 failures, 0 errors
- `bin/rubocop` → no offenses on all touched files
- `bin/rails db:migrate:status` → all migrations up, including the new
  `embedding`, `processing_status`, and active_storage `record_id` fix
- Manual verification (`bin/dev` + real API keys) still pending — no Groq/
  OpenAI account configured yet; job failure path was exercised in tests via
  missing-key/API-error stubs instead, confirming memos land in `failed`
  with a visible message rather than hanging or crashing

## After this phase (roadmap, not in this plan's scope)
- Phase 4/5: native bridges (whisper.cpp/Vosk, SmolLM2, Tesseract/PDFium) +
  on-device SQLite + sync — needs Hotwire Native shell app, out of scope until
  a mobile target project exists.
- Phase 6: link/image/document capture flows (both modes) — cloud-side link
  metadata fetch + OCR/doc-text-extraction can reuse this phase's job/service
  pattern (`FetchLinkMetadataJob`, `ExtractImageTextJob`, etc.).
- Phase 7: `convert_to_cloud`/`convert_to_local` transition actions.
- Phase 8: semantic search UI over `pgvector` (cloud) / `sqlite-vec` (local),
  using the `embedding` column landed in this phase.
