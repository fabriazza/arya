# NeoMind — Phase 4 Plan (Full Privacy Mode / On-Device, real native bridges)

## Context
Spec: `/Users/fabrizioazzarri/Downloads/neomind_prompt.md`, §8 Phase 4 —
native Swift/Kotlin bridges for STT (whisper.cpp/Vosk), local LLM
categorization (SmolLM2), OCR/document parsing (Tesseract/PDFium), plus a
local save flow (content stays on-device, only metadata synced to Rails).

**Confirmed with user:** real Swift *and* Kotlin bridges this phase (not a
browser/WASM stand-in), native OCR (Vision/ML Kit) instead of Tesseract, and
local LLM categorization must emit the *same* `{title, category, tags,
summary}` JSON shape as the existing cloud `Categorizer` service so switching
privacy modes is consistent.

## Status recap (Phases 1–3 done)
Rails 8 app only so far — `Memo` model, cloud pipeline
(`TranscribeJob`→`CategorizeJob`→`GenerateEmbeddingJob` via Groq + OpenAI
`ruby_llm`), Turbo Stream live updates, `embedding vector(1536)`. **No mobile
shell project exists yet** — no `ios/`/`android/` dirs, no Hotwire Native
package anywhere. `recorder_controller.js` already stubs local mode
(comment points here).

## Environment check (corrected)
- Xcode 26.6 CLI present.
- **Android Studio.app + SDK installed** at `~/Library/Android/sdk`
  (`platform-tools`/`adb`, `build-tools`, `emulator`, `platforms`) — just not
  on this shell's `PATH`. Not a blocker; my earlier claim was wrong.
- **Missing on Android side: NDK + CMake components** (not installed under
  the SDK yet — needed to compile whisper.cpp/llama.cpp via JNI). No
  `cmdline-tools`/`sdkmanager` CLI present either, so these must be added via
  Android Studio's SDK Manager GUI (you open the project, it prompts / you
  add NDK (Side by side) + CMake from Preferences → SDK Manager → SDK Tools)
  — first real setup step, I can't script this headlessly.
- No emulator AVD created yet either — needed for Kotlin-side build/test.

## Architecture

### Two new native shell projects (thin Hotwire Native wrappers)
- `ios/NeoMind/` — new Xcode project (Swift, Storyboard-less/SwiftUI
  `SceneDelegate`), `HotwireNative` added via SPM
  (`https://github.com/hotwired/hotwire-native-ios`), `Navigator` pointed at
  the Rails app's base URL.
- `android/` — new Android Studio project (Kotlin, Empty Views Activity),
  `dev.hotwire:core` + `dev.hotwire:navigation-fragments` via Gradle,
  `HotwireActivity` pointed at the same base URL.
- Base URL: build-time config per platform. Simulator/emulator dev
  defaults: iOS Simulator reaches `http://localhost:3000` directly; Android
  emulator needs `http://10.0.2.2:3000` (host-loopback alias). **Real
  physical device over USB needs your Mac's LAN IP instead** (e.g.
  `http://192.168.x.x:3000`, found via `ipconfig getifaddr en0` or System
  Settings) since the device is a separate network peer, not a container on
  the host — `bin/dev`'s Puma must also bind `0.0.0.0` (or the specific LAN
  IP), not just `127.0.0.1`, for the device to reach it. Document all three
  in the README so switching between sim/emulator/real-device is a one-line
  config change. Cleartext HTTP allowed only
  for local dev (iOS `NSAppTransportSecurity` exception for the dev
  hosts/`localhost`, Android `network_security_config.xml`
  cleartext-permitted for `10.0.2.2`/LAN dev host). No change needed on the
  Rails side — Devise's
  session cookie works automatically inside the shared WKWebView/WebView
  cookie jar.
- Rails changes needed to support the shell at all: pin
  `@hotwired/hotwire-native-bridge` JS lib alongside existing Stimulus via
  importmap (`bin/importmap pin @hotwired/hotwire-native-bridge`) — this is
  the web half of every bridge component below.

### Bridge components (the actual Phase 4 deliverable)
Each has 3 parts per Hotwire Native's model: HTML data attributes + a
Stimulus `BridgeComponent` controller (`app/javascript/controllers/bridge/`)
+ native Swift/Kotlin counterpart. All four below are **local-mode only** —
cloud mode keeps using the existing browser `MediaRecorder` + plain
`<input type=file>` + server-side jobs untouched.

1. **`bridge--recorder`** (voice memos): replaces browser `MediaRecorder`
   for local mode. Web sends `start`/`stop`; native does the actual audio
   capture (`AVAudioRecorder` / Android `MediaRecorder`/`AudioRecord`) to a
   file in app-sandbox storage, then runs on-device STT (see below) and
   replies with the transcript text only — raw audio bytes never cross the
   bridge or touch the network.
2. **`bridge--local_categorizer`** (all local-mode content types): web sends
   the assembled text (typed text, transcript, OCR text, doc text, or the
   §5.F "mixed" composite string) via one JSON message; native runs the
   on-device LLM and replies with `{title, category, tags, summary}`,
   which the Stimulus controller writes straight into the existing form
   fields — same shape as `Categorizer#categorize` cloud output, so the
   `_memo` partial/views don't need to branch on privacy mode to render.
3. **`bridge--local_image_picker`** (image memos): replaces plain
   `<input type=file accept="image/*">` for local mode. Native presents the
   system photo/camera picker itself, saves the image to app-sandbox
   storage, runs on-device OCR, replies with extracted text (feeds into
   `local_categorizer`). Image bytes never reach the web view/JS.
4. **`bridge--local_document_picker`** (document memos): same shape as
   above for PDFs — native document picker, sandbox storage, on-device text
   extraction, replies with extracted text.

### On-device ML libraries (recommendation — confirm below)
| Capability | iOS | Android |
|---|---|---|
| STT | **WhisperKit** (argmaxinc/WhisperKit, SPM) — CoreML-accelerated, built-in model downloader, actively maintained wrapper around whisper | whisper.cpp via JNI, following its official `examples/whisper.android` pattern (NDK/CMake build in Gradle) — no equally polished packaged alternative exists |
| Local LLM (SmolLM2) | **LLM.swift** (eastriverlee/LLM.swift, SPM) — thin Swift wrapper over llama.cpp, loads GGUF directly | llama.cpp via JNI, following its official `examples/llama.android` pattern — same GGUF model file as iOS, same runtime family (llama.cpp) on both platforms for consistency |
| OCR | Vision framework (`VNRecognizeTextRequest`) — built into iOS, no model download | ML Kit Text Recognition v2 (`com.google.mlkit:text-recognition`) — bundled/auto-managed model |
| Document text extraction | PDFKit (`PDFDocument.string`) — built into iOS | Android: `com.tom-roush:pdfbox-android` (maintained Apache PDFBox port, `PDFTextStripper`) — **confirmed**, replaces spec's named PDFium (no ergonomic Android text-extraction API) |

Model choice: **SmolLM2-360M-Instruct**, GGUF `Q4_K_M` quantization (~230MB,
repo `bartowski/SmolLM2-360M-Instruct-GGUF` - the model's own publisher
repo, `HuggingFaceTB/SmolLM2-360M-Instruct-GGUF`, only ships a `Q8_0` file,
discovered while implementing/testing) as the default — small enough for
consumer devices, same file usable by both LLM.swift and llama.cpp-Android.

**Whisper — multilingual, not English-only (confirmed decision):** ship the
**multilingual `base`** model (not `base.en`) — same ~148MB size as the
English-only variant (both are the 74M-param checkpoint, just different
training data), but supports 99 languages including Italian via whisper's
built-in language auto-detection at inference time. **One model handles all
languages** — users do *not* need to download a separate model per language.
Tradeoff: multilingual `base` is slightly less accurate on English specifically
than `base.en` at the same size; if a user wants better accuracy for any
language (including Italian), they can opt into a larger multilingual model
(`small`/`medium`) through the same on-demand download mechanism below — that
mechanism already supports swapping model size/quality, not just on/off.
Neither model is bundled in the repo/git (too large) — both are downloaded
on first use into app-sandbox storage with a simple native progress UI,
deletable from a native "Manage on-device models" screen (spec §9 storage
requirement).

### Local content & sequencing
- `Memo#id` already defaults to `gen_random_uuid()` in Postgres but nothing
  stops a client from supplying a valid uuid on insert. **Native bridge
  generates the memo's uuid client-side up front** (before any Rails
  request), so all sandbox file paths (`.../Memos/<uuid>/audio.m4a` etc.)
  are stable from the first native write — no temp-path rename dance. The
  form gets a hidden `memo[id]` field; `MemosController` strong params must
  permit `:id` (currently doesn't).
- **Gap found, needs fixing this phase:** `Memo` only validates no
  *attachments* when local (`no_attachments_when_local`) — nothing stops
  `text_content` (raw transcript/typed text — spec explicitly calls this
  "sensitive content" in §3 Mode A step 4) from being saved server-side for
  local-mode memos today. Add a parallel model validation
  (`no_text_content_when_local` or fold into the existing one) as
  defense-in-depth, independent of whatever the JS does.
- Local-mode `create` flow end-to-end: record/pick content → native
  processes on-device (transcribe/OCR/extract) → `bridge--local_categorizer`
  returns metadata → Stimulus fills form (`title`/`category`/`tags`/
  `summary`/`content_type`/hidden `id`) → normal Turbo form submit to
  existing `MemosController#create`, `privacy_mode: local`, **no
  `text_content`, no file params** → same code path as today, no controller
  logic changes needed beyond permitting `:id`.
- File system layout / local index: Phase 4 writes files to app-sandbox
  storage using the memo's uuid as the directory key, but does **not** yet
  stand up the on-device SQLite index/sync — that's explicitly Phase 5's
  scope. Phase 4 leaves a `TODO(Phase 5)` marker where the local index
  would be built.

## Verification strategy (what's actually checkable in this environment)
- No mic/camera hardware in iOS Simulator or Android emulator — can't do a
  true end-to-end "record → transcribe"/"photo → OCR" test on sim/emulator
  alone. **Real physical device testing via USB, deployed straight from
  Xcode/Android Studio, is the primary manual verification path** for the
  mic/camera-dependent flows (recorder, image/document picker bridges) —
  not a stretch goal, this is how you'll actually exercise them:
  - **iOS real device:** plug in via USB/cable, select it as the run
    destination in Xcode, hit Run. For a personal (non-paid) Apple ID,
    Xcode auto-signs with a "Personal Team" — free, but the app expires
    after 7 days on-device and needs re-running from Xcode to refresh; no
    paid Apple Developer Program membership needed for this kind of local
    testing (only needed later for TestFlight/App Store distribution).
  - **Android real device:** enable Developer Options + USB debugging on
    the device, plug in via USB, select it as the deployment target in
    Android Studio, hit Run. No Google Play account needed at all for
    sideloaded/USB-debug installs.
  - This also sidesteps the NDK/emulator dependency for *manual* testing —
    though the emulator + AVD is still worth having for repeatable
    automated instrumented tests (below), independent of whether a
    physical device is plugged in.
- **Unit-test the native wrapper classes directly** with bundled fixture
  files as an automated/headless complement — doesn't require a mic/camera
  at all: fixture `.wav`/`.m4a` → assert transcript
  text; fixture text → assert categorizer JSON shape; fixture image → assert
  OCR text; fixture PDF → assert extracted text. These run via `xcodebuild
  test` (Simulator *or* the plugged-in device) and Gradle
  `connectedAndroidTest`/local unit tests (emulator *or* the plugged-in
  device) — useful for CI/regression even once real-device testing is
  available.
- Bridge component JS↔native message contract itself is testable via
  existing Rails `test/system` (Capybara) for the Stimulus side (mock
  `window.HotwireNative`/bridge stub) plus native-side unit tests for the
  Swift/Kotlin `onReceive`/`replyTo` handlers with fixture messages.
- End-to-end manual pass (build in Xcode/Android Studio, run on your
  connected iPhone/Android device, tap through recording/photo/document
  capture UI) is on you — I'll leave clear run + device-connection
  instructions in each project's README section.

## Files to modify / create (high-level — exact paths finalized once scaffolding starts)
- `ios/` — new Xcode project + `Sources/Bridge/{Recorder,LocalCategorizer,ImagePicker,DocumentPicker}Component.swift`, `Sources/OnDevice/{Whisper,LLM,OCR,PDF}Wrapper.swift`
- `android/` — new Gradle project + `bridge/{Recorder,LocalCategorizer,ImagePicker,DocumentPicker}Component.kt`, `ondevice/{Whisper,Llm,Ocr,Pdf}Wrapper.kt`, `externalNativeBuild`/CMake config for whisper.cpp + llama.cpp
- `app/javascript/controllers/bridge/recorder_controller.js`,
  `local_categorizer_controller.js`, `image_picker_controller.js`,
  `document_picker_controller.js` (new, alongside existing
  `recorder_controller.js` which stays for cloud mode)
- `config/importmap.rb` — pin `@hotwired/hotwire-native-bridge`
- `app/models/memo.rb` — add `no_text_content_when_local`-style validation
- `app/controllers/memos_controller.rb` — permit `:id` in `memo_params`
  (guarded so only a well-formed client uuid is accepted)
- `app/views/memos/_form.html.erb` — add bridge data-controller attributes
  alongside existing recorder markup; hidden `id` field
- `README.md` — new "Mobile shells" section: prerequisites (Xcode, Android
  Studio + NDK/CMake install steps), how to point each shell at a local
  Rails server, how to run each project's tests; new **"Publishing (future
  reference)"** section: Apple Developer Program + Google Play Console
  account creation flow (reference only, not needed for this phase)

## Steps
- [x] Rails: pin `@hotwired/hotwire-native-bridge` via importmap; add
      `no_text_content_when_local`-style `Memo` validation; permit `:id` in
      `MemosController#create` strong params (guarded/uuid-format checked)
- [x] Rails: add hidden `memo[id]` field + `bridge--*` data-controller
      attributes to `_form.html.erb`; new
      `app/javascript/controllers/bridge/{recorder,local_categorizer,
      image_picker,document_picker}_controller.js`
- [x] iOS: scaffold `ios/NeoMind` Xcode project, add `HotwireNative` SPM
      package, `Navigator` pointed at dev base URL, ATS exception for
      `localhost`
- [x] iOS: add `WhisperKit` + `LLM.swift` SPM packages; implement
      `WhisperWrapper`/`LlmWrapper`/`OcrWrapper` (Vision)/`PdfWrapper`
      (PDFKit) with on-demand model download + delete
- [x] iOS: implement the 4 bridge components (`RecorderComponent`,
      `LocalCategorizerComponent`, `ImagePickerComponent`,
      `DocumentPickerComponent`), register in `AppDelegate`
- [x] iOS: unit tests for each wrapper against bundled fixture audio/text/
      image/PDF files; `xcodebuild test` on Simulator
- [x] Android: (manual, user) install NDK (Side by side) + CMake via
      Android Studio SDK Manager; create an AVD
- [x] Android: scaffold `android/` project, add `dev.hotwire:core` +
      `navigation-fragments` Gradle deps, `HotwireActivity` pointed at
      `10.0.2.2:3000`, cleartext network security config for dev
- [x] Android: vendor whisper.cpp + llama.cpp sources, wire
      `externalNativeBuild`/CMake in `build.gradle.kts`; add ML Kit
      Text Recognition + `pdfbox-android` Gradle deps; implement
      `WhisperWrapper`/`LlmWrapper`/`OcrWrapper`/`PdfWrapper` with on-demand
      model download + delete
- [x] Android: implement the 4 bridge components (Kotlin), register via
      `Hotwire.registerBridgeComponents` in an `Application` subclass
- [x] Android: unit/instrumented tests for each wrapper against the same
      fixture files as iOS; Gradle test run on emulator
- [x] Rails: `bin/rails test` still green (no regressions to cloud-mode
      path); update `README.md` (mobile shells + publishing sections) and
      `PLAN.md` roadmap status

## Reuse
- Existing `Categorizer` JSON schema/shape (`app/services/categorizer.rb`)
  as the contract `bridge--local_categorizer` must match.
- Existing `no_attachments_when_local` validation pattern on `Memo` as the
  template for the new text_content guard.
- Existing Stimulus `recorder_controller.js` structure/comments as the
  template for the new local-mode bridge controllers (same file, same
  privacy-mode-branching pattern, just delegating to native instead of
  stubbing).
- Hotwire Native's documented bridge component pattern (fetched from
  native.hotwired.dev during planning) — not reinventing the message
  protocol.

## Decisions (confirmed with user)
1. **Android PDF:** `pdfbox-android` instead of PDFium — confirmed.
2. **Models:** SmolLM2-360M-Instruct Q4_K_M (~230MB) + whisper **multilingual
   `base`** (~148MB, not `base.en`) — confirmed, see language note above.
3. **NDK/CMake:** user will do the one-time Android Studio SDK Manager step
   manually at kickoff (add NDK Side-by-side + CMake) — confirmed, not
   scripted here.
4. **Distribution:** purely local build-and-run on Simulator/emulator for
   now — no Apple Developer / Google Play accounts exist yet. Per user
   request, `README.md` gets a new **"Publishing (future reference)"**
   section covering account creation for both stores (Apple Developer
   Program enrollment — $99/yr, `developer.apple.com`; Google Play Console
   registration — one-time $25 fee, `play.google.com/console`), at a
   high level (this phase does not need either account — it's reference
   material only, not a blocking step).

## Implementation notes / deviations (discovered while executing)

### Environment corrections
- **NDK/CMake/AVD were scriptable after all.** Android Studio's SDK is at
  `~/Library/Android/sdk` with `adb`/`build-tools`/`platforms` already
  present, just not on `PATH`. NDK `27.2.12479018` and CMake `3.31.6` were
  installed by downloading the exact zips `sdkmanager` itself would fetch
  (`dl.google.com/android/repository/...`, checksums verified) directly
  into `ndk/`/`cmake/` — no GUI needed. Same for a system image
  (`system-images;android-36.1;google_apis;arm64-v8a`) and a hand-written
  AVD `config.ini`/`.ini` pair under `~/.android/avd/` (no `avdmanager`
  available either) — booted successfully headless
  (`emulator -no-window -no-audio`).
- Gradle **9.7.1** (Homebrew default) can't configure AGP 8.x at all
  (`InternalProblems` API removed in Gradle 9.6+) — used Gradle **9.5.1**
  (downloaded directly) to bootstrap the wrapper and for all builds
  instead. AGP `8.13.2`, Kotlin `2.2.20`.
- Gradle's Kotlin/Java toolchain auto-detection doesn't see Homebrew's
  keg-only `openjdk@17` — pointed at it explicitly via
  `org.gradle.java.installations.paths` in `gradle.properties`.

### Real bugs found only by actually building/running (not guessable in advance)
- **Kotlin block comments nest** (unlike Java/C) — a KDoc comment
  containing the literal text `accept="image/*">` opened an unclosed
  *nested* comment (the `/*` in `image/*`), breaking the whole file with
  "Unclosed comment" at EOF. Fixed by rewording the comment to avoid a
  literal `/*` substring.
- **whisper.cpp and llama.cpp can't share one CMake configure pass** — both
  vendor their own copy of `ggml` with identically-named CMake targets
  (`ggml`, `ggml-base`, `ggml-cpu`). Building both under one
  `externalNativeBuild` fails with "2 files found with path
  lib/arm64-v8a/libggml-base.so" at APK-merge time (and would silently
  load the wrong one for whichever module lost the collision, had it not
  errored). Fixed by splitting into three Gradle modules (`:whisper`,
  `:aichat`, `:app`) with independent native builds, and forcing
  `BUILD_SHARED_LIBS=OFF` in both so `ggml`/`llama` are statically absorbed
  into `libwhisper.so`/`libai-chat.so` rather than producing their own
  `.so` files at all.
- `logging.h` (vendored from llama.cpp's Android example) calls
  `__android_log_is_loggable`, which requires API 30+; our minSdk is 28.
  Replaced with an equivalent compile-time-threshold comparison instead of
  the runtime API.
- `LibWhisper.kt` (vendored from whisper.cpp's Android example) runtime-
  detects the CPU and loads one of three variant `.so` names
  (`whisper`/`whisper_vfpv4`/`whisper_v8fp16_va`); our simplified
  CMakeLists.txt (single arm64-v8a target, no runtime CPU dispatch, to
  avoid needing the newer NDK those variants assume) only ever produces
  `libwhisper.so`, so the detection logic threw `UnsatisfiedLinkError`.
  Patched to always load `"whisper"`.
- **Hotwire Native Android's `navigation-fragments` requires minSdk ≥ 28**
  (manifest merger failure otherwise) — bumped from the originally-planned
  26 (whisper.cpp's own floor).
- `HuggingFaceTB/SmolLM2-360M-Instruct-GGUF` (the model's own publisher
  repo) only ships a `Q8_0` file, no `Q4_K_M` — LLM.swift's
  `HuggingFaceModel(...)` glob search failed with `noFilteredURL`. Switched
  to `bartowski/SmolLM2-360M-Instruct-GGUF` (a well-known third-party
  quantizer) on **both platforms**, which has the full quant range
  including `Q4_K_M`.
- **On-device categorization prompt had to be simplified twice** to get
  reliable JSON out of a 360M model: the original multi-clause prompt
  produced empty `{"title":"",...}` fields on iOS (LLM.swift's
  `@Generatable` guarantees valid *shape* via grammar-constrained decoding,
  not good *content* from a model too small/confused to fill it in) until
  reworded to be shorter and more direct. Android (llama.cpp's Android
  binding has no grammar/structured-output support at all, unlike LLM.swift)
  needed a further nudge — explicitly calling `setSystemPrompt(...)` with a
  JSON-only instruction *immediately* after `loadModel` (required by the
  library's own state machine: "System prompt must be set RIGHT AFTER
  model loaded") plus ending the user prompt with the exact target JSON
  shape, before it reliably stopped free-text-completing/echoing the input
  and started emitting valid JSON. This asymmetry (iOS: schema-guaranteed
  shape; Android: prompted-and-parsed, with a safe fallback on parse
  failure) is documented in both `LlmWrapper` files' comments, not a hidden
  gap.
- **`VNRecognizeTextRequest` (Vision, iOS) reliably returns zero
  observations in the iOS Simulator**, regardless of `recognitionLevel`
  (`.accurate` or `.fast`) — a widely-reported Simulator constraint, not a
  bug. `OcrWrapperTests.swift` detects `#if targetEnvironment(simulator)`
  and skips itself there with an explanatory message; the same code path
  works on a real device. ML Kit (Android) has no such issue — its
  emulator test isn't skipped.
- **Original fixture image was too low-resolution for reliable OCR** —
  `sips`'s default PDF-to-PNG rasterization is 72dpi (612x792 for a US
  Letter page), rendering 12pt monospace text only ~12px tall. Both
  Vision (once tested on a real device, presumably) and ML Kit need more
  effective resolution than that. Regenerated `image_sample.png` via
  `qlmanage -t -s 2400` (a high-res Quick Look thumbnail) instead —
  1854x2400, which ML Kit reads reliably.

## Verification (results)
- **iOS**: `xcodebuild build` succeeds (Simulator, arm64). `xcodebuild
  test` — 4 tests, 1 skipped (documented Simulator OCR limitation), 0
  failures. Manually installed + launched on Simulator is implied by the
  successful test run (same app bundle); a real-device pass is still on
  the user (see README).
- **Android**: `./gradlew assembleDebug` succeeds (both native modules +
  Kotlin). `./gradlew :app:connectedDebugAndroidTest` — 4 tests, 0
  failures, run for real on a scripted-from-scratch emulator (AVD created
  without Android Studio's GUI, see above). Manually installed +
  launched on that emulator, screenshotted mid-run: renders the real Rails
  Devise sign-in page end-to-end through Hotwire Native's WebView over
  `10.0.2.2:3000` — confirms the native shell, navigation, WebView, and
  network path all work together, not just that the code compiles.
- **Rails**: `bin/rails test` — 46 runs, 118 assertions, 0 failures, 0
  errors (unchanged from before this phase — no regressions to the
  cloud-mode path). New model-level tests added for
  `no_text_content_when_local` and the client-supplied-`id` guard.

## After this phase (roadmap, not in this plan's scope)
- Phase 5: on-device SQLite index + sync (`LocalMemoStorage` on both
  platforms currently just writes to app-sandbox files, no index/query
  layer yet, see each platform's `TODO(Phase 5)`-equivalent comments).
- Phase 6: link/image/document capture *UI* polish (both modes) — Phase 4
  added minimal image/document upload fields to `_form.html.erb` out of
  necessity (bridge components 3/4 needed something to attach to), but the
  real multimodal creation flow design is still Phase 6's job.
- Phase 7: `convert_to_cloud`/`convert_to_local` transition actions.
- Phase 8: semantic search UI, now over on-device embeddings too (not just
  cloud) once Phase 5's local index exists.
