# Arya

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
- [x] **Phase 4 (Android + iOS native bridges done)** — Full Privacy mode:
      real native Swift (iOS, `ios/`) and Kotlin (Android, `android/`)
      bridges for on-device STT (WhisperKit/whisper.cpp), LLM categorization
      (LLM.swift/llama.cpp + SmolLM2), OCR (Vision/ML Kit), and document
      text extraction (PDFKit/pdfbox-android).
- [x] **Phase 5** — Local database + sync: on-device SQLite index
      (GRDB on iOS, Room on Android) mirroring memo metadata, a 5th bridge
      component (`bridge--sync`) that pulls metadata down and pushes
      locally-queued changes up through the already-authenticated WebView
      (no new auth needed), an offline-create fallback queue for local-mode
      memo creation, and a minimal `Memo#update` (title/category/summary/
      tags). sqlite-vec itself is deferred to Phase 8 - see `PLAN.md`.
- [x] **Phase 6** — Multimodal content flows, both modes: link memos
      (repeatable URL input, native `bridge--local_link_fetcher` for local
      mode, server-side `LinkFetcher`/Nokogiri for cloud), cloud-mode
      image analysis (OCR + a *separate* semantic description signal via
      a vision LLM) and document extraction (PDF + DOCX), on-device image
      classification (Vision/ML Kit) for the same separate-description
      signal locally, and content_type auto-inference (no more manual
      dropdown - the form always shows every capture section, `mixed` is
      derived from which ones actually have content). See `PLAN.md`.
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
* **Local ("Full Privacy") mode server-side guards**: `Memo` validates that
  local-mode memos carry neither raw attachments (`no_attachments_when_local`)
  nor raw `text_content` (`no_text_content_when_local`) - only
  title/category/tags/summary may sync from the device. The web form
  (`app/javascript/controllers/local_privacy_guard_controller.js`) disables
  those fields client-side too, but the model validations hold regardless of
  client behavior.
* **Metadata sync + editing (Phase 5)**: `GET /memos/sync.json`
  (`MemosController#sync`, optional `updated_since`) returns a metadata-only
  JSON list (no `text_content`, no attachment URLs) for the on-device SQLite
  index. `PATCH /memos/:id` (`MemosController#update`) is deliberately
  narrow - only title/category/summary/tags - used both by a minimal
  browser edit page (`/memos/:id/edit`) and by the native sync push path.
  See "Mobile shells" below for the native side.
* **Multimodal content (Phase 6)**: `content_type` is no longer a manual
  field - `MemosController#inferred_content_type` derives it server-side
  (cloud mode) from which of text/audio/images/documents/link_urls are
  actually present in the request (one source -> that type, more than one
  -> `mixed`); local mode keeps trusting the client's computed value since
  the server never sees local-mode content. Each source gets its own
  extraction job - `AnalyzeImageJob` (vision-LLM OCR + a *separate*
  semantic `description`, kept out of `text_content`, see decision 7),
  `ExtractDocumentTextJob` (`pdf-reader` + `docx` gems), `FetchLinkJob`
  (`LinkFetcher`, Nokogiri) - each calling `ExtractionFanIn#finish_source!`
  so `CategorizeJob` fires exactly once per memo even when several sources
  are processing in parallel (a `mixed` memo). `GenerateEmbeddingJob`'s
  input now folds in image descriptions too, so image-only memos are
  embedded by meaning ahead of Phase 8's search UI.

## Mobile shells (Phase 4 + 5)

Two thin Hotwire Native apps wrap this same Rails app - no separate mobile
codebase for the UI, just native bridge components for on-device STT/LLM/
OCR/document-text-extraction (local/"Full Privacy" mode only; cloud mode is
unchanged, plain browser). See `PLAN.md` for the full architecture writeup
and decisions.

### iOS (`ios/`)

- **Prerequisites**: Xcode 15+, [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`brew install xcodegen`) - the `.xcodeproj` is generated from
  `ios/project.yml`, not committed.
- **Generate + open**:
  ```bash
  cd ios
  xcodegen generate
  open Arya.xcodeproj
  ```
- **Point it at your Rails server**: edit `AryaServerURL` in
  `ios/project.yml` (`AppConfig.swift` reads it from `Info.plist`).
  - iOS **Simulator**: `http://localhost:3000` works as-is (`bin/dev`
    running on your Mac).
  - **Real device over USB**: use your Mac's LAN IP instead (e.g.
    `http://192.168.1.23:3000`, find it via `ipconfig getifaddr en0`), and
    make sure `bin/dev`'s Puma binds beyond `127.0.0.1` (e.g.
    `bin/rails server -b 0.0.0.0`). A personal (non-paid) Apple ID works
    fine for this via Xcode's "Personal Team" auto-signing - the app just
    expires after 7 days and needs re-running from Xcode.
  - Local dev over plain HTTP is allowed via a blanket `NSAllowsArbitraryLoads`
    ATS exception in `project.yml` - **tighten this before any real
    distribution**, see "Publishing" below.
- **Bridge components** (`ios/Arya/Sources/Bridge/`): `RecorderComponent`
  (on-device audio capture + WhisperKit STT), `LocalCategorizerComponent`
  (on-device SmolLM2 categorization via LLM.swift), `ImagePickerComponent`
  (`PHPickerViewController` + Vision OCR + Vision `VNClassifyImageRequest`
  image classification, Phase 6), `DocumentPickerComponent`
  (`UIDocumentPickerViewController` + PDFKit text extraction),
  `LocalLinkFetcherComponent` (Phase 6: `URLSession` + regex-based
  `<title>`/meta-description extraction, no browser CORS restriction),
  `SyncComponent` (Phase 5: on-device SQLite index + sync, see below).
  Each wraps an on-device model/library in `ios/Arya/Sources/OnDevice/` -
  see file comments for the exact wire protocol each speaks with its
  web-side Stimulus counterpart in `app/javascript/controllers/bridge/`.
- **Local database + sync (Phase 5)**: `LocalMemoStorage.swift` also owns
  a GRDB-backed `local_memos` SQLite table (metadata mirror + a generic
  pending-change queue), driven entirely by `bridge--sync`
  (`app/javascript/controllers/bridge/sync_controller.js`) pulling/pushing
  through the WebView's already-authenticated session - no separate native
  networking/auth. See `PLAN.md`'s Phase 5 section for the full protocol
  and the offline-create fallback design.
- **Models**: WhisperKit's multilingual `base` model and
  `bartowski/SmolLM2-360M-Instruct-GGUF` (Q4_K_M) are both downloaded
  on-demand on first use (not bundled in the repo/git) - expect the first
  `RecorderComponent`/`LocalCategorizerComponent` use in a fresh
  Simulator/device to take a while to fetch ~150-230MB each.
- **Tests**: `ios/AryaTests/` has one XCTest per on-device wrapper
  (Whisper/Llm/Ocr/Pdf), exercised against real fixture files in
  `test_fixtures/on_device/` (not fake audio/images - real TTS speech, a
  real rendered PDF, a real rasterized OCR image), plus
  `LocalMemoStorageTests` (Phase 5) for the SQLite index/sync layer.
  ```bash
  cd ios
  xcodebuild test -project Arya.xcodeproj -scheme Arya \
    -destination 'platform=iOS Simulator,name=iPhone 17' \
    -skipMacroValidation -skipPackagePluginValidation
  ```
  The `-skipMacroValidation -skipPackagePluginValidation` flags work around
  Xcode's interactive "macro must be enabled" trust prompt for LLM.swift's
  macro (normally clicked through once in the Xcode GUI; needed for every
  CLI `xcodebuild` invocation instead).
  **Known Simulator limitation**: `OcrWrapperTests` auto-skips two tests on
  the Simulator - Vision's `VNRecognizeTextRequest` reliably returns zero
  observations there regardless of `recognitionLevel`, and (discovered in
  Phase 6) `VNClassifyImageRequest` throws "Failed to create espresso
  context" there too (a separate Core ML backend issue, same underlying
  Simulator constraint) - both are widely-reported Simulator limitations,
  not bugs here. Run on a real device destination to actually exercise
  either. The mic/camera-dependent bridge components (recorder,
  image/document pickers) likewise need a real device for a full manual
  UI pass - Simulator/emulator have no mic/camera hardware.

### Android (`android/`)

- **Prerequisites**: Android Studio (or just the command-line SDK), NDK
  `27.2.12479018` + CMake `3.31.6` installed under the SDK's `ndk/`/`cmake/`
  dirs (Android Studio → Preferences → SDK Manager → SDK Tools, or download
  the matching zips from `dl.google.com/android/repository/` directly), a
  JDK 17 (`brew install openjdk@17`; point Gradle at it via
  `org.gradle.java.installations.paths` in `android/gradle.properties` if
  it isn't auto-detected).
  - **Cosmetic Android Studio quirk (harmless, fixed in Phase 6):** since
    the system image/NDK/CMake were installed by downloading the raw SDK
    zips directly (see Phase 4's environment notes above) rather than
    through `sdkmanager`, they initially lacked the `package.xml` metadata
    file Android Studio's own SDK/AVD Manager UI uses to recognize an
    "installed" package - so its GUI could show something like "Missing
    system image android-36.1/google_apis/arm64-v8a" even though the AVD
    boots and runs fine from the command line (`emulator`/`gradlew`
    read the files directly, no `package.xml` needed). A `package.xml` was
    added under the system image's directory to resolve this in Android
    Studio's UI too - purely cosmetic, doesn't change how tests run.
- **First-time setup**:
  ```bash
  cd android
  echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
  ./gradlew assembleDebug
  ```
- **Point it at your Rails server**: pass `-PAryaServerUrl=...` to
  Gradle, or edit the default in `app/build.gradle.kts`.
  - Android **emulator**: `http://10.0.2.2:3000` (default) - the
    emulator's host-loopback alias for your Mac's `bin/dev`.
  - **Real device over USB**: use your Mac's LAN IP instead (e.g.
    `http://192.168.1.23:3000`), and make sure `bin/dev`'s Puma binds
    beyond `127.0.0.1` (e.g. `bin/rails server -b 0.0.0.0`). No Google Play
    account needed for USB-debug installs via Android Studio/`adb install`.
  - Cleartext HTTP for local dev is allowed via
    `res/xml/network_security_config.xml`, scoped to `10.0.2.2`/`localhost`
    - **tighten this before any real distribution**, see "Publishing" below.
- **Three Gradle modules**, not one - `:whisper` and `:aichat` each vendor
  their own copy of `ggml` (from whisper.cpp and llama.cpp respectively)
  with identically-named CMake targets, so they can't share one native
  build; each gets its own isolated `externalNativeBuild` instead. `:app`
  depends on both.
  - `:whisper` - whisper.cpp's official Android JNI binding
    (`com.whispercpp.whisper`), vendored near-verbatim from
    `ggml-org/whisper.cpp`'s own `examples/whisper.android/lib`.
  - `:aichat` - llama.cpp's official Android JNI binding (`com.arm.aichat`),
    vendored near-verbatim from `ggml-org/llama.cpp`'s own
    `examples/llama.android/lib`.
  - Both link their vendored ggml/llama/whisper sources
    (`android/third_party/`, see that directory's README) as **static**
    libraries baked into `libwhisper.so`/`libai-chat.so` - not their own
    `libggml*.so` - to avoid the same packaging collision.
- **Bridge components** (`app/src/main/java/dev/arya/arya/bridge/`):
  `RecorderComponent` (on-device `AudioRecord` capture + whisper.cpp STT),
  `LocalCategorizerComponent` (on-device SmolLM2 categorization via
  llama.cpp), `ImagePickerComponent` (`PickVisualMedia` + ML Kit OCR + ML
  Kit Image Labeling classification, Phase 6), `DocumentPickerComponent`
  (`OpenDocument` + pdfbox-android text extraction),
  `LocalLinkFetcherComponent` (Phase 6: `HttpURLConnection` + regex-based
  `<title>`/meta-description extraction), `SyncComponent` (Phase 5:
  on-device SQLite index + sync, see below). Each wraps an on-device
  model/library in `app/src/main/java/dev/arya/arya/ondevice/` - see file
  comments for the exact wire protocol each speaks with its web-side
  Stimulus counterpart in `app/javascript/controllers/bridge/`.
- **Local database + sync (Phase 5)**: `LocalMemoStorage.kt` also owns a
  Room-backed `local_memos` table (metadata mirror + a generic
  pending-change queue), driven entirely by `bridge--sync` pulling/pushing
  through the WebView's already-authenticated session. **Real bug found
  while wiring this up (affects all of Phase 4's bridge components, not
  just this one):** `Hotwire.config.jsonConverter` defaults to `null` and
  nothing set it, so every `message.data<T>()`/`replyTo(...)` call would
  have thrown at runtime the first time a real message round-tripped -
  fixed in `AryaApplication.kt` by registering `KotlinXJsonConverter()`
  (needs the kotlinx.serialization Gradle plugin + `@Serializable` on
  every message data class, both added). See `PLAN.md`'s Phase 5 section
  for details.
- **Models**: whisper.cpp's multilingual `base` ggml model and
  `bartowski/SmolLM2-360M-Instruct-GGUF` (Q4_K_M) are both downloaded
  on-demand on first use by `ModelDownloader.kt` (not bundled in the repo/
  git, and unlike iOS's WhisperKit/LLM.swift, neither whisper.cpp's nor
  llama.cpp's Android JNI bindings auto-download - Arya's own code has
  to) - expect the first `RecorderComponent`/`LocalCategorizerComponent`
  use on a fresh emulator/device to take a while to fetch ~150-230MB each.
- **Tests**: `app/src/androidTest/java/dev/arya/arya/ondevice/` has
  one instrumented test per on-device wrapper (Whisper/Llm/Ocr/Pdf), plus
  Phase 6's image-classification and `LinkMetadataExtractor` cases,
  exercised against the same real fixture files as iOS
  (`test_fixtures/on_device/`, copied into `app/src/androidTest/assets/`),
  plus `LocalMemoStorageTest` (Phase 5) for the SQLite index/sync layer.
  Unlike iOS's Simulator (where Vision OCR/classification are unreliable),
  ML Kit works fine on the emulator, so none of these are skipped here -
  all run for real, including the two model-downloading ones. **Real bug
  found while adding Phase 6's second `LlmWrapperTest` case (both calling
  `LlmWrapper(context).categorize(...)` in the same instrumented process,
  matching how production calls it too - a fresh `LlmWrapper` per bridge
  message):** a per-instance `modelLoaded` flag was useless (each call gets
  a *new* `LlmWrapper` instance, but the underlying `AiChat` engine is a
  process-wide singleton) - the second call would call `engine.loadModel`
  again and crash with "Cannot load model in ModelReady!". Fixed by
  checking the engine's actual shared `isModelLoaded` state instead.
  ```bash
  cd android
  # one-time: create+boot an AVD (see PLAN.md for exact avdmanager-free
  # config.ini steps used originally), then:
  ./gradlew :app:connectedDebugAndroidTest
  ```
  The mic/camera-dependent bridge components (recorder, image/document
  pickers) still need a full manual UI pass on a real device or emulator
  with a virtual camera configured - the wrapper tests above bypass the
  UI/hardware entirely by calling the wrappers directly with fixture files.

### Publishing (future reference, not needed yet)

No Apple Developer or Google Play account exists for this project yet -
current testing is purely local build-and-run on Simulator/emulator/USB-
connected devices. For future reference, when it's time to actually publish:

- **Apple Developer Program**: enroll at
  [developer.apple.com/programs](https://developer.apple.com/programs/enroll/)
  ($99/year). Needed for TestFlight distribution and the App Store; not
  needed for local device testing via Xcode (a free Apple ID + "Personal
  Team" signing covers that, just with a 7-day app expiry).
- **Google Play Console**: register at
  [play.google.com/console](https://play.google.com/console/) (one-time
  $25 registration fee). Needed for any Play Store distribution (internal
  testing tracks included); not needed for sideloaded/USB-debug installs
  via Android Studio.
- Before either: replace the dev-only ATS `NSAllowsArbitraryLoads` /
  Android cleartext-traffic exceptions with a real HTTPS-only production
  host, and review the microphone/camera/photo-library usage-description
  strings for App Store/Play Store review requirements.
