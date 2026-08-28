# NeoMind — Phase 1 & 2 Implementation Plan

## Context
Spec: `/Users/fabrizioazzarri/Downloads/neomind_prompt.md` — full 8-phase roadmap for
"second brain" voice/text/link/image/document capture app, dual privacy modes
(Full Privacy/local vs Cloud), Hotwire Native mobile wrapper, on-device ML bridges,
semantic search (pgvector + sqlite-vec).

Repo `neomind` is currently empty (no commits, no Rails app yet).

Scope of *this* plan: **Phase 1 (Setup + Core Data Models)** and **Phase 2 (Voice
Capture and Upload, base)** per Deliverable 2. Later phases (cloud jobs, native
bridges, sync, search) are out of scope here and will get their own plans.

Environment confirmed: Ruby 4.0.6 (pinned via `mise.toml` in repo root), Rails 8.1.3, PostgreSQL 18.1 all installed locally.

## Decisions (confirmed)
- **JS/CSS:** importmap-rails (Rails 8 default) for JS. **Tailwind CSS** for styling (`rails new ... --css=tailwind`, uses `tailwindcss-rails` gem).
- **Auth:** Devise for `User` model (real auth, not stub). `Memo belongs_to :user`.
- **File storage:** Active Storage.
  - Cloud mode: `has_one_attached :audio`, `has_many_attached :images`, `has_many_attached :documents` on `Memo`. Dev/test use Active Storage `:local` disk service; S3 (`:amazon`) service config added in Phase 3 when cloud pipeline is fleshed out (gem `aws-sdk-s3` added then, not now).
  - Local/Full-Privacy mode: **no server-side attachment at all** — raw content never leaves the device, per spec §3. Rails server only ever receives metadata (title, category, tags, summary, content_type, privacy_mode) for local-mode memos. `audio_url`/`image_urls`/`document_urls` stay nil/empty server-side for these records; actual local file paths live in the on-device SQLite store (Phase 5, out of scope here).
  - `audio_url`/`image_urls`/`document_urls` DB columns are kept per spec schema but are **derived/display columns**: for cloud-mode memos they're populated from Active Storage blob URLs (via a model callback/method after attach); they are simply unused (nil) for local-mode memos.
- **pgvector gem:** `neighbor` gem (idiomatic Rails/ActiveRecord API, wraps pgvector-ruby). Extension enabled now in Phase 1 (`enable_extension "vector"`) so it's available; actual `embedding` column is deferred to Phase 8 (added via its own migration once embedding model/dimension is chosen), not created in this phase.
- **Phase 2 scope:** both privacy-mode branches stubbed in `MemosController#create`/JS. No native app yet, so "local" branch can't really write to a device filesystem (that requires Hotwire Native, Phase 4/5). For now: cloud branch is fully functional (uploads audio via Active Storage); local branch persists metadata only and intentionally skips file storage, demonstrating the metadata-only contract — actual native on-device save logic deferred to Phase 4/5.

## Approach
- `rails new neomind -d postgresql --css=tailwind` (importmap default JS, Tailwind CSS via `tailwindcss-rails`).
- `rails generate devise:install` + `rails generate devise User`; add `user_id` FK to memos.
- Enable `pgvector` extension via migration (`enable_extension "vector"`); add `neighbor` gem; `embedding` column via `t.vector :embedding, limit: N` (dimension TBD per embedding model chosen in Phase 8 — placeholder dimension now, e.g. 384 for MiniLM/local or 1536 for OpenAI ada — needs a decision but not blocking for Phase 1 schema, can use a generic size or make nullable/no dimension constraint yet).
- `Memo` model: uuid PK, `belongs_to :user`; fields per spec table (title, category, tags jsonb, summary, privacy_mode enum, content_type enum, text_content, metadata jsonb, embedding vector, link_urls jsonb); `has_one_attached :audio`, `has_many_attached :images`, `has_many_attached :documents` for cloud-mode content.
- Basic CRUD views/controller (index, show, new, create) using Turbo Frames, protected by `before_action :authenticate_user!`.
- Stimulus `recorder_controller.js` wrapping `MediaRecorder` API: start/pause/stop. On stop: if privacy_mode is cloud, POST audio blob (multipart) to `MemosController#create`; if privacy_mode is local, skip upload and just submit metadata fields (stub — no real device storage yet).

## Files to modify / create
- `Gemfile` (`pg`, `neighbor`, `devise`; `image_processing` for Active Storage variants if needed)
- `db/migrate/*_enable_pgvector_extension.rb`
- `db/migrate/*_devise_create_users.rb` (Devise generator)
- `db/migrate/*_create_memos.rb` (uuid PK, `belongs_to :user`, enums, jsonb; **no `embedding` column yet** — added in Phase 8)
- Active Storage install migrations (`rails active_storage:install`)
- `app/models/memo.rb` (enums, `has_one_attached :audio`, `has_many_attached :images/:documents`, `belongs_to :user`)
- `app/models/user.rb` (Devise modules)
- `app/controllers/memos_controller.rb` (branches on `privacy_mode` in `create`)
- `app/controllers/application_controller.rb` (`before_action :authenticate_user!`)
- `app/views/memos/{index,show,new,_form}.html.erb`
- `app/views/devise/...` (default Devise views, `rails generate devise:views` optional)
- `app/javascript/controllers/recorder_controller.js` + `controllers/index.js` registration
- `config/routes.rb` (`devise_for :users`, `resources :memos`)
- `config/storage.yml` (local disk service, `:amazon` block scaffolded but unused/commented until Phase 3)
- `test/models/memo_test.rb`, `test/controllers/memos_controller_test.rb`

## Reuse
N/A — greenfield project, no existing code yet. Will lean on Rails 8 generators
(`devise`, `active_storage:install`, scaffolds) and built-in Solid Queue/Cache/Cable
defaults rather than hand-rolling equivalents.

## Steps
- [ ] `rails new neomind -d postgresql --css=tailwind` (importmap + Tailwind)
- [ ] Add `neighbor` gem, `enable_extension "vector"` migration, verify `vector` column type works
- [ ] Add `devise` gem, `rails generate devise:install`, `rails generate devise User`, migrate
- [ ] `rails active_storage:install`, migrate; configure `config/storage.yml` local disk service for dev/test
- [ ] Generate `Memo` model + migration: uuid PK, `belongs_to :user`, enums (`privacy_mode`: local/cloud, `content_type`: voice/text/link/image/document/mixed), jsonb columns (tags, image_urls, document_urls, link_urls, metadata) — **no `embedding` column** (deferred to Phase 8)
- [ ] Add `has_one_attached :audio`, `has_many_attached :images`, `has_many_attached :documents` to `Memo`; add helper method(s) to populate `audio_url`/`image_urls`/`document_urls` from attached blobs post-save (cloud mode only)
- [ ] Build Memos CRUD controller + views (index/show/new/create) behind Devise auth, using Turbo Frames
- [ ] Build `recorder_controller.js` (MediaRecorder start/pause/stop)
- [ ] Wire recorder to new-memo form: cloud branch uploads audio blob via multipart POST + Active Storage direct/inline attach; local branch stub — submits metadata-only params, no file, `privacy_mode: 'local'`
- [ ] Unit tests: Memo model validations/enums/attachments, MemosController#create for both cloud (with audio) and local (metadata-only) branches, Devise auth redirect
- [ ] `bin/rails db:create db:migrate` and `bin/rails test` green

## Verification
- `bin/rails test` passes (model + controller specs)
- `bin/rails server`, manually create a text memo via UI
- Manually test recorder controller in browser (mic permission, start/stop, blob posts to server, memo row appears via Turbo Stream/redirect)
- `bin/rails db:migrate:status` shows pgvector extension + memos table applied cleanly
