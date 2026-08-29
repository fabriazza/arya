# NeoMind

"Second digital brain" — capture voice memos, text, links, images, and
documents; auto-transcribe, tag, and categorize. Two privacy modes: **Cloud**
(server-side processing) and **Full Privacy** (on-device only, metadata-only
sync). Full spec: `neomind_prompt.md` (project owner's reference doc, not
checked into this repo).

## Status

Following the spec's 8-phase roadmap (see `PLAN.md` for the detailed,
currently-active implementation plan):

- [x] **Phase 1** — Setup + core data models (Rails 8, PostgreSQL, pgvector
      extension, Devise `User`, Active Storage, `Memo` model, basic CRUD)
- [x] **Phase 2** — Voice capture & upload (base): `MediaRecorder`-based
      Stimulus recorder, cloud vs local branching in `MemosController#create`
- [x] **Phase 3** — Cloud mode: transcription (Groq `whisper-large-v3-turbo`),
      categorization + embeddings (OpenAI `gpt-4o-mini` /
      `text-embedding-3-small` via `ruby_llm`), Solid Queue, live Turbo
      Stream updates as each job completes
- [ ] Phase 4/5 — Full Privacy mode: native STT/LLM/OCR bridges, on-device
      SQLite + sync (needs a Hotwire Native mobile shell)
- [ ] Phase 6 — Multimodal content flows (text/link/image/document, both modes)
- [ ] Phase 7 — Mode transition (`convert_to_cloud` / `convert_to_local`)
- [ ] Phase 8 — Semantic search (pgvector / sqlite-vec)

## Requirements

* Ruby (pinned via `mise.toml` — see `.ruby-version`)
* PostgreSQL with the `pgvector` extension available
* Node not required (importmap-rails; Tailwind via `tailwindcss-rails`)

## Setup

```bash
bin/setup                     # bundle install + db:prepare (app + queue DBs)
cp .env.example .env           # fill in GROQ_API_KEY / OPENAI_API_KEY
```

Without real API keys, cloud-mode jobs still run safely: they catch the
resulting provider error and mark the memo `processing_status: failed`
(visible in the UI) instead of crashing.

## Running

```bash
bin/dev   # web (Puma) + Tailwind watcher + Solid Queue jobs worker (bin/jobs)
```

Solid Queue uses its own `queue` database in development (see
`config/database.yml` / `config/queue.yml`), separate from the primary app
database, mirroring the production multi-db setup.

## Tests

```bash
bin/rails test
```

External APIs (Groq, OpenAI) are stubbed with `webmock` in tests — no network
calls, no real API keys needed to run the suite.

## Architecture notes

* **Privacy modes** (`Memo#privacy_mode`): `cloud` memos store content via
  Active Storage server-side and get processed by background jobs
  (`TranscribeJob` → `CategorizeJob` → `GenerateEmbeddingJob`). `local`
  ("Full Privacy") memos never attach raw content server-side (enforced by
  model validation) — only metadata (title/category/tags/summary) is meant
  to sync from the device; actual on-device processing/storage is Phase 4/5.
* **Cloud job pipeline** (`Memo#processing_status`): `pending` →
  `transcribing` (voice only) → `categorizing` → `generating_embedding` →
  `done` (or `failed`, with the error recorded in `metadata["error"]`).
  External API clients live in `app/services/` (`GroqTranscriptionClient`,
  `Categorizer`, `Embedder`), kept separate from the jobs that orchestrate
  them.
* **Background jobs**: Solid Queue. Run via `bin/jobs` (bundled into
  `bin/dev`/`Procfile.dev`).
* **Live updates**: Turbo Streams (`turbo_stream_from @memo` +
  `broadcast_replace_to`) push job progress to the browser without a page
  reload, on both the memo list and detail views.
* **Semantic search groundwork**: `Memo#embedding` (`vector(1536)`, via the
  `neighbor` gem, OpenAI `text-embedding-3-small`) is populated by
  `GenerateEmbeddingJob`; the actual search UI/endpoint is Phase 8.
