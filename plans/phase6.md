# Arya — Phase 6 Plan (Multimodal Content Support)

## Context
Spec: `/Users/fabrizioazzarri/Downloads/arya_prompt.md`, §8 Phase 6 —
creation flows for `text`/`link`/`image`/`document` in both modes, the
`mixed` content type, server-side link-metadata fetch + OCR + document
text extraction for Cloud mode.

## What already exists (Phases 1–5), no rework needed
- Local mode image/document capture already fully built (Phase 4):
  `bridge--image_picker` / `bridge--document_picker` (native pick + OCR/PDF
  extraction on-device → `bridge--local_categorizer`).
- Text memo, both modes — already works end-to-end.
- Schema already has `link_urls` (jsonb array, cloud + local schema),
  `image_urls`/`document_urls` (cloud, jsonb arrays), `metadata` (jsonb).
- `nokogiri` already present (transitive Rails dep) — no new gem needed for
  HTML parsing.

## Real gaps this phase fixes
1. No link (`content_type: link`) UI or flow at all.
2. Cloud-mode image/document memos never get categorized —
   `MemosController#enqueue_processing` only fires for `voice` or when
   `text_content` is already present at create; an uploaded image/document
   has neither, so it's stuck at `pending` forever.
3. No `mixed` content type UI/logic.
4. (New, from discussion below) No semantic understanding of images that
   contain no legible text at all (e.g. a photo of a cat) — OCR alone
   returns nothing to categorize on.

## Decisions (confirmed with user)
1. **Local link fetch — new native bridge, `bridge--local_link_fetcher`**
   (5th local bridge, same shape as recorder/image_picker/document_picker):
   native does the HTTP GET + HTML title/meta-description parsing. Avoids
   the CORS fragility of fetching arbitrary third-party sites from inside
   the WKWebView/WebView via plain JS `fetch()`.
2. **Cloud-mode OCR — reuse `ruby_llm`'s vision-capable model**
   (`gpt-4o-mini`, already configured), not a system Tesseract
   binary/gem. Matches Phase 4's precedent of departing from the spec's
   literal Tesseract mention in favor of platform-appropriate equivalents,
   avoids a new system-level dependency.
3. **Cloud-mode document extraction — PDF *and* DOCX now** (`pdf-reader` +
   `docx` gems, both pure-Ruby, no system deps). Note this makes cloud
   mode's document support *wider* than local mode's (still PDF-only,
   Phase 4's `PDFKit`/`pdfbox-android`) — acceptable asymmetry, not
   revisiting Phase 4's native pickers this phase.
4. **Link input — repeatable multi-URL input** (like the existing
   multi-image/multi-document file inputs), consistent with `link_urls`
   already being an array in both schemas.
5. **Mixed content type — auto-inferred, not user-selected.** Drop the
   content-type dropdown's section-gating entirely: the form always shows
   all capture sections (voice, image, document, link, text) at once.
   `content_type` becomes a derived/hidden value computed from which
   sections actually have content at organize/submit time: exactly one
   populated → that type (`voice`/`image`/`document`/`link`/`text`); more
   than one populated → `mixed`. Removes a redundant manual selector (the
   sections themselves already disambiguate).
6. **Link metadata storage — yes, in scope.** Fetched
   title/description stored in `metadata` jsonb, keyed per URL (e.g.
   `metadata["links"] = [{ "url" => ..., "title" => ..., "description" => ... }]`).
7. **Semantic image analysis beyond OCR — yes, both modes (new
   capability, proposed design below; flagging for explicit confirmation
   since it's additive scope beyond the spec's literal OCR-only wording).**

## Decision 7 detail — image semantic analysis (confirmed, revised)
Goal: a photo with no legible text (e.g. a cat photo) should still
categorize sensibly. **User correction on the first draft:** the semantic
description is *not* OCR — it must be kept as its own, separate signal
(not concatenated into `text_content`, which represents literal
extracted/typed text only), while still (a) feeding categorization/tagging
and (b) feeding the search embedding, both now and once Phase 8 builds the
search UI on top.

**Two distinct channels per image, both modes:**
- `text_content` gets only literal OCR text, same as every other content
  type (unchanged from the original draft) — nothing new here.
- A new **`description`** signal (what the image depicts, not what it
  says) is captured separately and stored in the `metadata` jsonb/JSON
  column, never merged into `text_content`.

- **Cloud mode:** decision 2's single vision-capable `ruby_llm` chat call
  now uses a **structured schema response** (new `ImageAnalysisSchema`,
  same `with_schema` pattern as `CategorizationSchema`) with two distinct
  fields: `ocr_text` and `description`. Still one API call per image, no
  extra cost/latency. `AnalyzeImageJob` appends `ocr_text` to
  `memo.text_content` (as before) and appends `{attachment_id, description}`
  to `memo.metadata["images"]` (array, one entry per attached image) —
  kept structurally separate.
- **Local mode:** extend the existing `bridge--image_picker` (not a new
  bridge) to also run on-device image classification/labeling, in the
  native `OcrWrapper`-adjacent code from Phase 4:
  - iOS: Vision framework's `VNClassifyImageRequest` (built into Vision,
    ~1300 scene/object labels, no model download).
  - Android: ML Kit **Image Labeling** (`com.google.mlkit:image-labeling`,
    bundled/auto-managed model, same ergonomics as the already-used Text
    Recognition dependency).
  - Synthesize a short description from the top N confident labels above
    a threshold (e.g. `"cat, pet, animal"` → `"Image shows: cat, pet,
    animal"`) — computed unconditionally (not just as an OCR-empty
    fallback), since it's a distinct signal from OCR text now, not a
    substitute for it.
  - **Bridge protocol change:** `bridge--image_picker`'s reply becomes
    `{ text, description }` (two fields, was just `{ text }`) so the web
    side can route them separately — `text` still feeds
    `bridge--local-categorizer`'s existing `sourceText` target
    (→ eventually `text_content`, subject to the usual
    `no_text_content_when_local` never-leaves-device rule); `description`
    feeds a *new* `imageDescription` target that is passed to native's
    `categorize` bridge message as a distinct field (not concatenated into
    the `text` the local LLM prompt calls "extracted text") and is also
    written into the local SQLite row's existing (currently-unused)
    `metadata` JSON column, keyed the same shape as cloud's
    `metadata["images"]`, so Phase 8's on-device embedding step has it
    ready without redoing this work.
  - Real-device caveat carried over from Phase 4: like
    `VNRecognizeTextRequest`, `VNClassifyImageRequest` may behave
    differently/unavailable on Simulator — same
    `#if targetEnvironment(simulator)` test-skip pattern if affected.

**Downstream use of the separated `description` signal:**
- **Categorization (both modes):** the categorization prompt now takes
  *both* signals but keeps them labeled/distinct rather than silently
  merged — e.g. cloud's `CategorizeJob` builds the model input as
  `text_content` plus a clearly separate `"Image content: <description>"`
  section (not stored back onto `memo.text_content` — this composition
  happens only in the prompt-building step); local mode's `categorize`
  bridge message likewise carries `text` and `imageDescription` as
  separate fields so the native LLM prompt can label them distinctly, same
  idea as Rails'.
- **Search / embeddings (cloud, actionable now):** `GenerateEmbeddingJob`
  already runs for every memo (and, per this phase's other fix, now
  actually reaches image memos, which previously never got this far).
  Its embedding-input text gains the image description(s) from
  `memo.metadata["images"]` alongside the existing `text_content` +
  `summary` + `tags` — so once Phase 8 ships a search UI, image-only
  memos (no OCR text at all) are already correctly embedded by *meaning*,
  not just by whatever tags the categorizer happened to pick. No
  reprocessing needed later.
- **Search / embeddings (local, deferred):** local on-device embedding
  generation doesn't exist yet at all (Phase 5 decision 5 explicitly
  deferred sqlite-vec + the embedding model to Phase 8). This phase only
  ensures the `description` is captured and durably stored in the local
  `metadata` column now, so Phase 8's local embedding step can consume it
  without another schema/plumbing change — no local embedding math happens
  this phase, matching the existing Phase 5/8 boundary.
- **Sync scope note:** the local→cloud metadata *sync* payload (Phase 5's
  `sync.json.jbuilder` fields: id/title/category/tags/summary/
  privacy_mode/content_type/processing_status/created_at/updated_at) is
  **not** being expanded to include the generic `metadata` column this
  phase — a local-mode image's `description` is a derived signal from raw
  device content, treated with the same on-device-only privacy posture as
  OCR text (`no_text_content_when_local`'s spirit), so it only ever
  influences the *local* categorization prompt and (later) the *local*
  embedding — it does not travel to the cloud DB. Flagging this as an
  assumption — say so if you actually want image descriptions visible
  cross-device via sync.

## Architecture

### Rails: link fetch + image/document extraction jobs
- `Services::LinkFetcher` — `Net::HTTP` GET (with redirect + timeout
  handling) + Nokogiri parse of `<title>` / `<meta name="description">`
  per URL. Raises `LinkFetchError` (new, same pattern as
  `CategorizationError`/`TranscriptionError`/`EmbeddingError`) on network
  failure; caller marks the memo `failed` same as existing jobs.
- `FetchLinkJob` — cloud mode, `link` (and `mixed` memos with a link
  component). For each `memo.link_urls` entry: fetch metadata, append
  `{url, title, description}` to `metadata["links"]`, append
  `"#{title}: #{description}"` to the composite text. Chains into
  `CategorizeJob` once all URLs for the memo are processed.
- `AnalyzeImageJob` — cloud mode, `image` (and `mixed`). One
  `RubyLLM.chat` vision call per attached image, `with_schema(ImageAnalysisSchema)`
  returning `{ocr_text, description}` (decision 7, structured — not a
  single blended string). Appends `ocr_text` to `text_content` as before;
  appends `{attachment_id, description}` to `memo.metadata["images"]`
  (kept structurally separate, never merged into `text_content`). Chains
  into `CategorizeJob`.
- `ExtractDocumentTextJob` — cloud mode, `document` (and `mixed`). Picks
  `pdf-reader` or `docx` extraction based on the attachment's content
  type. Appends extracted text into `text_content`. Chains into
  `CategorizeJob`.
- **Mixed-memo fan-in:** a mixed memo can have more than one of
  (image, document, link) attached at once, each processed by an
  independent async job. Need a small completion guard so
  `CategorizeJob` fires exactly once, after *all* of that memo's
  constituent extraction jobs finish, not once per job. Simplest
  approach: each extraction job, after appending its own text chunk,
  checks whether every expected source for that memo now has content
  (e.g. re-derives "expected sources" from what's actually attached to
  the memo: `images.attached?`, `documents.attached?`,
  `link_urls.present?`) before calling `CategorizeJob.perform_later` —
  last job to finish is the one that actually triggers it. Voice text
  content, if present in a mixed memo, is already there synchronously at
  create (typed) or via existing `TranscribeJob` (recorded).
- **`CategorizeJob` prompt composition (revised per decision 7):** builds
  the model input from labeled sections rather than a single blob —
  `memo.text_content` (literal text) plus, only if `memo.metadata["images"]`
  is present, a distinctly-labeled `"Image content: <description>
  [| <description> ...]"` section — passed to `Categorizer#categorize` as
  one composed string (no signature change to `Categorizer` itself). This
  composed string is never written back onto `memo.text_content`.
- **`GenerateEmbeddingJob` (existing, Phase 3) gains one line:** its
  embedding-input text (`text_content` + `summary` + `tags.join`) now also
  includes `memo.metadata["images"]`'s descriptions, so cloud-mode image
  memos are embedded by *meaning* even with zero OCR text — see decision 7
  for why this belongs in this phase rather than being deferred to Phase 8.
- `MemosController#enqueue_processing`: replace the current
  `voice? / text_content.present?` branching with dispatch per attached
  source (voice → `TranscribeJob` as today; each present image →
  `AnalyzeImageJob`; each present document → `ExtractDocumentTextJob`;
  each present link URL → `FetchLinkJob`; plain text_content with no
  other sources → `CategorizeJob` directly as today). `content_type` is
  now server-computed too (decision 5) — see below.
- `content_type` inference (decision 5): computed in `MemosController#create`
  from which of (`text_content`, `audio`, `images`, `documents`,
  `link_urls`) are actually present, overriding whatever the form/bridge
  submitted (or replacing that field's submission entirely) — exactly one
  present → that type, more than one → `mixed`, none → validation error
  (a memo needs *some* content). Written as a `Memo` class method or
  controller-private helper; needs a single canonical place since both
  the cloud form-submit path and local mode's bridge-driven submit must
  agree on it.

### JS / bridge (local mode)
- New `bridge--local_link_fetcher` (decision 1): protocol mirrors
  image/document pickers —
  `web → native "fetch" { url }` / `native → web reply { title, description }`
  per URL (one call per URL in the repeatable input, decision 4).
- `bridge--image_picker`'s reply shape changes to `{ text, description }`
  (decision 7, revised) — `text` (OCR) keeps feeding the existing
  `sourceText` target; `description` (semantic, always computed, not just
  an OCR-empty fallback) feeds a new `imageDescription` target, forwarded
  to `bridge--local_categorizer` as a distinct field — never merged into
  the `text` string.
- `bridge--local_categorizer`'s `currentSourceText` getter changes from
  "first non-blank source" to "join all non-blank sources with type
  labels" (mirrors the cloud composite-text shape, spec §5.F's
  `"Recipe: [image OCR text] + [link description]"` example) — used for
  every content type now, not just literal `mixed`, since decision 5 means
  there's no longer a separate manual "mixed mode" toggle; the join
  naturally degrades to a single source's text when only one section has
  content. **Image `description` is carried as a separate field on the
  outgoing `categorize` bridge message** (not folded into this joined
  `text` string, mirroring cloud's `CategorizeJob` composition above), and
  is written into the local SQLite row's `metadata` JSON column on reply
  (for Phase 8's future local embedding step) — never sent to the server.
- Content-type is no longer a form `<select>` at all (decision 5) — becomes
  a hidden field the JS computes right before submit from which sections
  are non-empty, mirroring the server-side inference above (belt-and-
  suspenders — the server recomputes it independently regardless, per the
  "no_text_content_when_local"-style precedent of not trusting the client
  alone for anything that matters).

### Views
- `_form.html.erb`: drop the `content_type` `<select>`; add a repeatable
  URL input section (paired "Add another URL" pattern) feeding both the
  cloud `memo[link_urls][]` array param and
  `bridge--local_link_fetcher`; all capture sections (voice/image/
  document/link/text) always visible now (decision 5).
- `_memo.html.erb`/`show.html.erb`: render link URLs + fetched
  title/description (from `metadata["links"]`); cloud-mode image/document
  previews (thumbnails / download links) — currently not rendered at all.

## Files to modify / create
- `app/controllers/memos_controller.rb` — rewritten
  `enqueue_processing`; new `content_type` inference helper; `memo_params`
  permits `link_urls: []`
- `app/models/memo.rb` — validation that at least one content source is
  present; content_type inference helper if shared with the model instead
  of the controller
- `app/jobs/fetch_link_job.rb`, `analyze_image_job.rb`,
  `extract_document_text_job.rb` (new); `categorize_job.rb` (labeled
  prompt composition: text_content + separate image-description section,
  decision 7); `generate_embedding_job.rb` (embedding-input text gains
  image descriptions from `metadata["images"]`)
- `app/services/link_fetcher.rb`, `link_fetch_error.rb` (new);
  `image_analysis_schema.rb` (new, `with_schema` shape for `AnalyzeImageJob`,
  mirrors `categorization_schema.rb`)
- `app/views/memos/_form.html.erb`, `_memo.html.erb`, `show.html.erb`
- `app/javascript/controllers/bridge/local_categorizer_controller.js`
  (composite source-text join), `local_link_fetcher_controller.js` (new)
- `Gemfile` — `pdf-reader`, `docx`
- iOS: new `Sources/Bridge/LocalLinkFetcherComponent.swift`; extend
  `OcrWrapper.swift` (or new `ImageClassifierWrapper.swift`) for
  `VNClassifyImageRequest`; `AppDelegate.swift` registration
- Android: new `bridge/LocalLinkFetcherComponent.kt`; extend
  `OcrWrapper.kt` (or new `ImageClassifierWrapper.kt`) for ML Kit Image
  Labeling (+ new Gradle dep); `AryaApplication.kt` registration
- Tests: `test/models/memo_test.rb` (content-type inference, "needs at
  least one source" validation), `test/controllers/memos_controller_test.rb`
  (enqueue branching per content combo), new job/service tests
  (`test/jobs/`, `test/services/`, WebMock-stubbed like existing
  `TranscribeJob`/`Categorizer` tests) — including one asserting
  `memo.text_content` never contains the image `description` string
  (proving the two channels stay separate) and one asserting
  `GenerateEmbeddingJob`'s input text does include it, iOS/Android unit
  tests for the new link-fetch bridge + image-classification path
  (asserting the `{text, description}` reply shape and that `metadata` in
  local SQLite gets the description, `text_content`/`sourceText` does not)
- `README.md`, `PLAN.md` — Phase 6 status + write-up (after execution)

## Steps
- [ ] Rails: `Services::LinkFetcher` + `LinkFetchError`; `FetchLinkJob`
- [ ] Rails: `ImageAnalysisSchema` + `AnalyzeImageJob` (structured
      `{ocr_text, description}` vision call; `ocr_text` → `text_content`,
      `description` → `metadata["images"]`, kept separate)
- [ ] Rails: `ExtractDocumentTextJob` (PDF via `pdf-reader`, DOCX via
      `docx` gem, dispatched by attachment content type)
- [ ] Rails: content_type inference helper (shared model/controller);
      `Memo` validation requiring ≥1 content source; rewritten
      `enqueue_processing` dispatching per attached source with mixed-memo
      fan-in guard
- [ ] Rails: `CategorizeJob` prompt composition (labeled
      text_content + image-description section, not merged);
      `GenerateEmbeddingJob` embedding-input text gains image descriptions
- [ ] Rails: `_form.html.erb` — drop content_type select, add repeatable
      URL inputs, ensure all sections always visible; `_memo.html.erb`/
      `show.html.erb` — render links + image/document previews
- [ ] JS: `local_categorizer_controller.js` composite source-text join;
      hidden content_type field computed pre-submit
- [ ] JS/iOS/Android: `bridge--local_link_fetcher` (Stimulus controller +
      Swift + Kotlin native components), registered alongside existing 5
- [ ] iOS: `VNClassifyImageRequest` added alongside OCR in the image-
      analysis path, always computing a label-based `description`
      (decision 7, not merely an OCR-empty fallback)
- [ ] Android: ML Kit Image Labeling dep + wrapper, same always-computed
      `description` behavior
- [ ] Tests: Rails (jobs/services/controller/model), iOS
      (`xcodebuild test`), Android (`connectedDebugAndroidTest`) — new
      cases for every new code path above; confirm no regressions
- [ ] Update `README.md` status checklist + new `PLAN.md` Phase 6 section

## Reuse
- `RubyLLM.chat` (`Categorizer`'s existing client setup) — `AnalyzeImageJob`
  reuses the same configured client/model, just with image content in the
  message and a different prompt.
- `TranscribeJob`'s pending→processing→chain-to-CategorizeJob shape as the
  template for all 3 new extraction jobs.
- `CategorizationError`/`TranscriptionError`/`EmbeddingError` pattern for
  the new `LinkFetchError`.
- Phase 4's bridge component pattern (`BridgeComponent`, `shouldLoad`,
  registration in `AppDelegate`/`AryaApplication`) for
  `bridge--local_link_fetcher` — 6th bridge, same shape as the other 5.
- Phase 4's existing `OcrWrapper` per platform — decision 7 extends these
  rather than creating parallel classes, where practical.
- Existing repeatable-input precedent: multi-image/multi-document file
  inputs (`memo[images][]`, `memo[documents][]`) as the template for the
  new repeatable URL input's markup/JS pattern.

## Verification
- `bin/rails test` green — new job tests (WebMock-stubbed HTTP for link
  fetch, stubbed `RubyLLM.chat` structured responses for image analysis,
  fixture PDF/DOCX files for document extraction, mirroring existing
  `Categorizer`/`GroqTranscriptionClient` test patterns), new controller
  tests (enqueue dispatch per content combination, content_type inference
  correctness, mixed-memo fan-in triggers `CategorizeJob` exactly once),
  new model test (≥1-content-source validation). Explicit assertions that
  `text_content` never contains the image `description` value (separation
  holds) while `GenerateEmbeddingJob`'s computed input text does include
  it. No regressions to Phases 1–5.
- iOS: `xcodebuild test` — new unit tests for `LocalLinkFetcherComponent`
  (fixture HTML → title/description) and the image-classification
  fallback (fixture cat photo with no text → non-empty label-based
  description), alongside all existing wrapper tests unchanged.
- Android: `./gradlew :app:connectedDebugAndroidTest` — same fixture-based
  tests as iOS, run on the existing emulator AVD.
- Manual: create one memo of each type (text/link/image/document/voice) in
  both modes; create ≥1 memo combining multiple sources in both modes and
  confirm it's auto-inferred as `mixed` with a sensible composite
  category/summary; upload a text-free photo (e.g. of an animal/object)
  in both modes and confirm it still gets a sensible category instead of
  landing in an "Other"/empty bucket.

## After this phase (roadmap, unchanged from Phase 4/5's notes)
- Phase 7: `convert_to_cloud`/`convert_to_local` transition actions.
- Phase 8: semantic search — local embedding generation + sqlite-vec
  extension integration + search UI.
