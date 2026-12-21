# Arya Local Inference v2 — Implementation Plan

## Context

Arya currently performs private on-device memo categorization with `SmolLM2-360M-Instruct` Q4_K_M (~230 MiB):

- iOS uses LLM.swift/llama.cpp through `ios/Arya/Sources/OnDevice/LlmWrapper.swift` and grammar-constrained `@Generatable` output.
- Android uses vendored llama.cpp Android JNI through `android/aichat/` and free-form JSON parsing in `android/app/src/main/java/dev/arya/arya/ondevice/LlmWrapper.kt`.
- Both return `{title, category, tags, summary}` through existing Hotwire Native bridge components.
- Reliability retries and deterministic fallbacks exist, but 360M model can return weak or incomplete content.
- Android retries currently reuse native chat/KV history because binding exposes no request reset. Android also uses fixed 8192-token context, default 1024-token generation limit, 2–4 CPU threads, and no grammar exposed to Kotlin.
- Existing multilingual E5 semantic-search runtime is separate and must remain unaffected.

Goal: improve local categorization quality and reliability on real mobile devices without weakening Full Privacy boundaries. Work stays in Arya repository initially. DS4 informs narrow-model validation, reproducible artifacts, stable engine/session boundaries, and quality/performance testing; its large-model runtime is not ported.

## Approach

Use gated sequence inside Arya:

1. Define measurable product/device constraints and representative multilingual evaluation corpus.
2. Make current SmolLM2 implementation trustworthy as baseline, especially Android request isolation and constrained output.
3. Add developer-only benchmark harness and model selection without changing production default.
4. Compare same-size and moderately larger mobile-capable models using identical task contract and physical-device metrics.
5. Select winner only if quality, latency, memory, thermal, license, and artifact-integrity gates pass.
6. Integrate winner behind existing bridge contract, with rollback to baseline.
7. Fine-tune/distill only if available pretrained candidates miss quality/size targets.
8. Extract shared internal native engine boundary only after winning workload is proven. Do not create separate repository unless runtime later serves multiple products or needs independent releases.

Project remains pre-production throughout this work. Candidate rollout stages mean developer-only selection and internal testing, not migration of production users. No candidate becomes release default until full acceptance matrix passes.

## Files to modify

Expected paths; exact additions depend on approved constraints and selected model:

### Shared evaluation and documentation
- `plans/local-inference-v2.md`
- `local-inference-lab/README.md`
- `local-inference-lab/datasets/categorization-v1.jsonl` (300 non-sensitive inputs/annotations with fixed split IDs)
- `local-inference-lab/schemas/` (input, output, model-manifest, and result schemas)
- `local-inference-lab/scripts/score.py` (standard-library deterministic scorer/report generator)
- `local-inference-lab/reports/` (versioned aggregate benchmark summaries; raw private content forbidden)
- `README.md`

### iOS
- `ios/Arya/Sources/OnDevice/LlmWrapper.swift`
- New `ios/Arya/Sources/OnDevice/LocalInferenceModelManifest.swift`
- `ios/Arya/Sources/Bridge/LocalCategorizerComponent.swift`
- New `ios/Arya/Sources/Bridge/DeviceCapabilitiesComponent.swift`
- `ios/Arya/AppDelegate.swift` (bridge registration)
- `ios/AryaTests/LlmWrapperTests.swift`
- `ios/AryaTests/LlmWrapperReliabilityTests.swift`
- New benchmark/model-manifest tests under `ios/AryaTests/`
- `ios/project.yml` only if internal runtime packaging or dependencies change

### Android
- `android/app/src/main/java/dev/arya/arya/ondevice/LlmWrapper.kt`
- New `android/app/src/main/java/dev/arya/arya/ondevice/LocalInferenceModelManifest.kt`
- `android/app/src/main/java/dev/arya/arya/ondevice/ModelDownloader.kt`
- `android/app/src/main/java/dev/arya/arya/bridge/LocalCategorizerComponent.kt`
- New `android/app/src/main/java/dev/arya/arya/bridge/DeviceCapabilitiesComponent.kt`
- `android/app/src/main/java/dev/arya/arya/AryaApplication.kt` (bridge registration)
- `android/aichat/src/main/cpp/aichat/ai_chat.cpp`
- `android/aichat/src/main/java/com/arm/aichat/InferenceEngine.kt`
- `android/aichat/src/main/java/com/arm/aichat/internal/InferenceEngineImpl.kt`
- Existing and new tests under `android/app/src/test/` and `android/app/src/androidTest/`
- Build files only when selected architecture/backend requires them

### Web/UI capability gating
- New `app/javascript/controllers/bridge/device_capabilities_controller.js`
- `app/javascript/controllers/index.js` if controller auto-registration does not cover new file
- `app/views/memos/_form.html.erb`
- `app/views/memos/_memo.html.erb`
- `app/javascript/controllers/bridge/privacy_transition_controller.js`

### Optional later internal module
- `native/arya-inference/` or platform-local equivalent, created only after benchmark gate proves extraction useful

## Reuse

- Existing categorization contract and iOS grammar: `ios/Arya/Sources/OnDevice/LlmWrapper.swift`.
- Existing Android parsing/retry/sanitization: `android/app/src/main/java/dev/arya/arya/ondevice/LlmWrapper.kt` and `CategorizationReliability`.
- Existing bridge payload, progress, and local search-text persistence: iOS/Android `LocalCategorizerComponent`.
- Existing atomic `.part` download and optional checksum support: `android/app/src/main/java/dev/arya/arya/ondevice/ModelDownloader.kt`.
- Existing checksum-verified iOS URL download/promotion/deletion pattern: `ios/Arya/Sources/OnDevice/LocalEmbedder.swift`; replace categorizer's opaque HuggingFaceModel auto-download with this pattern, then construct LLM.swift from verified local URL.
- Existing iOS/Android real-model tests and shared fixtures: `ios/AryaTests/`, `android/app/src/androidTest/`, `test_fixtures/on_device/`.
- Existing direct llama C/JNI experience and checksum conventions from semantic search: `ios/Arya/Sources/OnDevice/LocalEmbedder.swift`, Android `:semanticsearch`, and `plans/phase8.md`.
- Existing Full Privacy storage boundary and device-only `searchText`: `LocalMemoStorage.swift` / `LocalMemoStorage.kt`.
- Existing model-download progress states on Android bridge and compatible state-less iOS reply path in `app/javascript/controllers/bridge/local_categorizer_controller.js`; standardize states rather than inventing separate screens.
- Existing privacy transition controls in `app/javascript/controllers/bridge/privacy_transition_controller.js` and `app/views/memos/_memo.html.erb`; capability gate must run before requesting server transfer capability.
- Existing native bridge registration in iOS `AppDelegate.swift` and Android `AryaApplication.kt`.

## Execution and session protocol

Implementation must not attempt whole plan in one LLM session. Use one bounded work package per session:

1. Start/resume branch `experiment/local-inference-v2`.
2. Read this plan, especially **Current checkpoint**, then inspect `git status` and latest branch commits.
3. Implement only next unchecked work package. Do not begin following package in same session.
4. Run package-specific tests plus listed regression subset.
5. Update this plan: check completed items, append commands/results/decisions to **Implementation log**, and set **Current checkpoint** to exact next package.
6. Commit code, tests, report, and plan update together using `local-inference: <package>` message. Never commit GGUF binaries, downloaded models, raw device logs containing content, signing data, or secrets.
7. Push branch after commit and green checks when remote credentials are available. If push fails, record exact failure in checkpoint; do not rewrite or discard commit.
8. End session. Next session prompt can be: `Read plans/local-inference-v2.md, inspect git status/log, and execute only Current checkpoint.`

Every checkpoint must leave repository buildable. Experimental candidate failures get documented and committed before moving on; do not silently delete evidence. Conditional phases 6 and 7 require separate follow-up plan approval before implementation because either can become large project.

### Work-package/session boundaries

- **S0 — Requirements snapshot:** finalize hardware capability rules, benchmark protocol, schemas, and branch guardrails. Docs/tests only.
- **S1A — Corpus framework:** schemas, coverage matrix, scorer, reviewer workflow, and small fixture smoke set.
- **S1B — Corpus generation:** generate 180 development + 60 validation + 60 sealed test drafts; validate structure.
- **S1C — Human review/freeze:** incorporate reviewed validation/test corrections, freeze hashes, lock score configuration. No model tuning in this session.
- **S2A — Android state isolation:** native reset API, sampler/KV/chat cleanup, state-leakage tests.
- **S2B — Android constrained output:** grammar sampler, bounded context/output, cancellation recovery, tests.
- **S2C — iOS baseline parity:** verified local downloader, standardized states, clean retries, bounded context/output, tests.
- **S2D — Corrected baseline:** run corpus on both platforms, collect aggregate report, lock memory/thermal gates. Android physical; iOS Simulator functional-only.
- **S3A — Model manifests:** shared schema plus Swift/Kotlin loaders and validation tests.
- **S3B — Device capability gate:** native components, bridge registration, form/transition UI, power warning, tests.
- **S3C — Candidate lifecycle:** debug selector, model switch/unload, resource coordination, tests.
- **S4A — Qwen2.5-0.5B:** compatibility smoke, quantization variants, full development/validation benchmark, report.
- **S4B — Qwen3-0.6B:** same isolated process and report.
- **S4C — Qwen3-1.7B:** same isolated process and report; reject early if hard resource/latency gate fails.
- **S4D — Selection:** paired statistics, smallest-within-3-points rule, one sealed final-test run, signed decision report. No runtime changes.
- **S5A — Release-candidate integration:** default manifest, model replacement/deletion, rollback, UI states.
- **S5B — Full regression/release evidence:** Rails/native suites, privacy inspection, SM-A546B run, iOS Simulator run, documentation. Physical iPhone remains release blocker.
- **S6 — Conditional fine-tuning:** stop and create/approve dedicated training plan before any dataset export, training, or conversion.
- **S7 — Conditional engine extraction:** stop and create/approve dedicated native-engine plan after profiling winner.

## Steps

### 0. Lock requirements and gates
- [x] Adopt provisional local-AI hardware floor: iPhone 12/A14 with 4 GiB RAM and iOS 16.4+, plus ARM64 Android with 6 GiB RAM and API 28+; retain broader app OS support only if unsupported devices get explicit local-AI fallback/eligibility behavior. Locked in `local-inference-lab/requirements.md`.
- [x] Use Samsung SM-A546B as mandatory Android physical-device baseline; record exact RAM/OS/build variant in every report. Baseline captured without device serial in `local-inference-lab/requirements.md`.
- [x] Keep model-size decision empirical: test current ~230 MiB tier, ~400–600 MiB tier, and up-to-~1 GiB quality tier before setting production ceiling. Initial matrix and observed sizes documented.
- [x] Require warm categorization p95 ≤2 seconds under normal power/thermal state on supported physical-device floor; track cold load but show cancellable loading UI instead of imposing a preliminary cold-load target. Measurement boundary/protocol documented.
- [ ] Define peak-memory and thermal limits after measuring corrected baseline, then lock them before viewing candidate-model results. Protocol locked now; numeric limits intentionally remain assigned to S2D.
- [x] Use fixed balanced quality score: category correctness 30%, summary faithfulness/usefulness 25%, tags 20%, title 15%, language preservation 10%. Schema, privacy, crash, state-leakage, latency, and hallucination remain hard gates.
- [x] Winner rule: candidate must beat corrected SmolLM2 with positive paired 95% confidence interval; among candidates within 3 percentage points of best quality score, choose smallest artifact.
- [x] Limit candidates and derivatives to permissive commercial-use licenses; verify model, tokenizer, training-data terms, and redistribution separately.
- [x] Keep task-specific fine-tuning/distillation in scope; synthetic examples and cloud-generated draft labels are allowed, with provenance tracking and human-reviewed validation/test data.
- [x] Use strict platform parity for implementation and automated integration. Android physical performance runs use available SM-A546B; iOS functional runs use Xcode Simulator until pre-release physical-device validation.
- [x] Devices below local-AI eligibility floor are Cloud-only: disable new Full Privacy selection and Cloud → Local conversion. Preserve non-destructive read/export/Local → Cloud handling for any existing local development/test memo; never auto-upload, auto-convert, or delete local content.
- [x] Use warning-and-continue behavior in iOS Low Power Mode / Android Battery Saver; never attempt to change system power setting.
- [x] Use developer flag → internal test → opt-in pre-release test → release-default progression. Keep corrected SmolLM2 as rollback during development; no production-user migration exists yet.

### 1. Evaluation foundation
- [x] AI coding assistant creates all 300 synthetic, non-user-derived examples and initial annotations: 180 development/calibration, 60 validation, and 60 final test examples, balanced across English/Italian and content-source classes.
- [x] Generate examples from explicit coverage matrix rather than free-form bulk generation, preventing one style/template from dominating. Cover typed notes, noisy STT, OCR, documents, links, image descriptions, mixed input, ambiguity, long input, adversarial prompt-like content, empty/low-information content, and category boundary cases.
- [x] Store each case with stable ID, split, locale, source type(s), input fields, expected category, acceptable title/tag concepts, factual summary points, forbidden hallucinations, and review state. Never include real private memo content.
- [ ] Human reviewer approves/corrects every 60-case validation and 60-case final-test annotation. Development set may evolve during prompt/runtime work; validation and test sets freeze after review, with content hash/version recorded before candidate comparison.
- [ ] Keep final-test inputs/annotations out of prompt tuning, fine-tuning, and candidate selection; open them only for final winner confirmation. Validation drives selection; final test confirms once.
- [x] Use synthetic inputs and cloud-generated draft annotations where useful, but treat generated annotations only as drafts until required human review completes.
- [x] Define expected category plus human-scored title/tag/summary rubric; avoid brittle exact-string scoring.
- [x] Add deterministic evaluator for schema validity, completeness, allowed category, category macro-F1, language preservation, duplicate/category tags, summary faithfulness, and hallucination flags.
- [x] Build balanced composite from category correctness, title usefulness, tag usefulness, summary faithfulness, and language preservation; treat schema/privacy/crash/hallucination checks as non-compensating gates rather than score components.
- [x] Add performance collection for model size, cold load, warm p50/p95, peak RSS, generated tokens, and thermal/battery observations.
- [x] Ensure fixtures and reports contain no private user content.

### 2. Establish corrected SmolLM2 baseline
- [ ] Add Android native reset operation that clears request chat/KV/sampler state while preserving loaded model; rebuild/cache system prefix deterministically, then call reset before every memo and retry. Add public operation through `InferenceEngine`/`InferenceEngineImpl` and JNI.
- [ ] Add Android grammar-constrained JSON decoding for exact categorization schema, including allowed category enum. Vendored llama.cpp exposes `llama_sampler_init_grammar`; compose it into sampler chain rather than free-form post-parsing alone.
- [ ] Fix context/output budgeting for one-shot categorization; derive limits from measured corpus instead of fixed 8192/1024 defaults.
- [ ] Stop after complete JSON/EOG and make cancellation restore reusable engine state.
- [ ] Pin and verify categorizer artifact checksums on Android and iOS; reject stale/partial/mismatched files atomically. Reuse `LocalEmbedder.swift` download/hash/promotion design on iOS because current LLM.swift HuggingFace auto-download does not provide Arya-owned checksum policy; LLM.swift supports loading verified local URLs.
- [ ] Align iOS and Android prompts, category rules, retry semantics, sanitization, and fallback behavior where platform APIs permit.
- [ ] Record corrected SmolLM2 quality/performance baseline on target physical devices.

### 3. Developer-only candidate harness
- [ ] Add model manifest describing model ID, URL, checksum, architecture, quantization, prompt template/version, context, output cap, and license metadata.
- [ ] Add shared native capability contract reporting supported architecture, physical RAM eligibility, OS/API compatibility, power-saving state, and current model/runtime availability without exposing device identifiers.
- [ ] Add dedicated `device_capabilities` native bridge plus matching Stimulus controller so form and privacy-transition UI share one eligibility source instead of duplicating checks.
- [ ] Gate Full Privacy selection and Cloud → Local conversion from capability result; force new-form selection back to Cloud with an explanation when ineligible. Keep existing local memo read/export and Local → Cloud controls available.
- [ ] Add debug-only candidate selection; production remains pinned to baseline until approval gate.
- [ ] Prevent model switches from colliding with process-global Android state or E5 embedding runtime.
- [ ] Add clean unload/switch/reload lifecycle and memory-pressure handling.
- [ ] Produce machine-readable benchmark results plus concise checked-in reports.

### 4. Candidate evaluation
- [ ] Use initial Apache-2.0 matrix: SmolLM2-360M Q4_K_M baseline (~258 MiB observed artifact), Qwen2.5-0.5B-Instruct Q4_K_M (~379 MiB), Qwen3-0.6B Q4_K_M (~462 MiB), and Qwen3-1.7B Q4_K_M (~1.19 GiB). Reconfirm metadata, checksums, and terms at implementation time.
- [ ] Exclude LFM2-350M from initial matrix: LFM Open License v1.0 has a $10M annual-revenue commercial threshold and official language list omits Italian, conflicting with permissive-license and multilingual requirements.
- [ ] Verify both runtimes before full benchmark: Android vendored llama.cpp already contains Qwen2/Qwen3 architecture code and grammar API; iOS LLM.swift 3.0.3 embeds llama.cpp `b10068`, local-URL loading, and JSON-schema grammar. Run load/tokenize/template/grammar smoke tests because source-level architecture presence does not prove identical artifact behavior.
- [ ] For production candidate, convert and quantize from official Apache-2.0 source weights using pinned conversion tooling rather than relying permanently on third-party GGUF hosting; record source revision, conversion command, tensor inventory, quantization, SHA-256, and license/NOTICE.
- [ ] Benchmark matrix against corrected SmolLM2 under identical task contract. Disable Qwen thinking output explicitly and enforce same JSON grammar/output budget.
- [ ] Compare quantizations under same prompt, grammar, context, and output cap.
- [ ] Test cold download/load, repeated warm requests, app background/cancel, low-memory recovery, offline reuse, checksum failure, and model deletion.
- [ ] Reject candidates failing any mandatory privacy, license, memory, crash, or thermal gate regardless of quality.
- [ ] Select one winner and retain one rollback artifact; document decision with measured evidence.

### 5. Pre-release integration
- [ ] Make winning manifest release candidate without changing Hotwire bridge response contract.
- [ ] Add model-version migration and safe removal of obsolete artifact after successful replacement.
- [ ] Expose actionable download/loading/error states consistently on iOS and Android.
- [ ] Serialize heavy local workloads and coordinate categorizer, Whisper, and E5 residency.
- [ ] Preserve device-only inputs/results and telemetry redaction.
- [ ] Add local developer build flag/model selector and rollback path for staged validation. Arya is pre-production: do not build remote rollout infrastructure or production-user migration machinery.
- [ ] Progress through developer-only candidate → internal test → opt-in pre-release test → release candidate; only release candidate becomes initial production default after all gates pass.

### 6. Conditional task-specific training
- [ ] Trigger only if no pretrained candidate meets approved gates.
- [ ] Build licensed, provenance-tracked training set from synthetic or explicitly approved anonymized examples.
- [ ] Fine-tune/distill smallest viable model on exact schema, language, category, and faithfulness contract.
- [ ] Convert/quantize reproducibly, pin artifact/checksum, and rerun full cross-platform matrix.
- [ ] Ship only if trained model beats production baseline under same acceptance gates.

### 7. Conditional internal engine extraction
- [ ] Profile winner first; extract only measured hot path or lifecycle complexity.
- [ ] Define small stable C ABI for load, categorize, cancel, reset, unload, and metrics.
- [ ] Package internally as iOS XCFramework and Android AAR/JNI module while retaining existing bridge API.
- [ ] Keep model-specific implementation narrow and validated; avoid DS4 features irrelevant to short one-shot mobile inference.
- [ ] Consider separate repository only after independent consumers/release lifecycle exist.

### 8. Documentation and release
- [ ] Document model provenance, license, checksum, storage, deletion, supported devices, and fallback behavior.
- [ ] Update architecture notes and model-management UX documentation.
- [ ] Record benchmark date, app commit, runtime commit, model artifact, OS/device, and test settings.
- [ ] Complete staged physical-device release checklist before removing feature flag.

## Verification

### Automated shared/evaluator
- Corpus schema validation; no private fixtures.
- Deterministic scoring and report generation.
- Prompt/template/version captured in every result.
- Category and structured-output metrics comparable across platforms.

### iOS
- Maintain feature/API/test parity in every milestone, not as a later port.
- Existing reliability and real-model tests remain green.
- Every categorization starts clean; retries do not leak history.
- Artifact download/checksum/promotion/deletion tests pass.
- Cancellation, backgrounding, memory warning, and model reload recover safely.
- Simulator validates function and integration during development; simulator timings never count toward performance gates.
- Physical-device tests cover minimum and representative modern device, English/Italian corpus, peak memory, latency, and thermal behavior before production release. Current lack of physical iPhone blocks final performance approval, not parity implementation.

### Android
- Maintain feature/API/test parity in every milestone.
- JVM reliability tests remain green.
- JNI tests prove reset preserves model but clears memo/retry state and sampler state.
- Grammar guarantees parseable schema; malformed/free-form output cannot escape contract.
- Context truncation preserves intended input region and position accounting.
- Download interruption/checksum/switch/unload tests pass.
- Connected tests pass on Samsung SM-A546B as mandatory available baseline; add lower-floor device or managed-device evidence before claiming broader 6 GiB support.

### Privacy and integration
- Network inspection confirms memo text, image description, generated metadata, vectors, and prompts stay on-device in Full Privacy mode.
- Existing bridge contract, local `searchText`, offline creation, sync, semantic search, and privacy transitions do not regress.
- Whisper, categorizer, and E5 can run sequentially without unsafe simultaneous residency.
- App remains usable after no network, interrupted download, low storage, memory pressure, cancellation, or corrupted model.

### Release gates
- Warm categorization p95 is ≤2 seconds for complete `categorize()` call, measured from request start through validated result with model already resident, under normal power/thermal state on supported physical devices. Download and initial model load are measured/reported separately.
- Low-power/battery-saver mode remains functional but may exceed 2 seconds; app detects mode and explains possible slowdown rather than attempting prohibited system-setting changes.
- Candidate beats corrected SmolLM2 with positive paired 95% confidence interval on frozen validation score; among candidates within 3 percentage points of best score, smallest artifact wins.
- Final selected candidate passes frozen final-test set once without further prompt/model tuning; failure returns process to development/validation and requires new frozen test-set version before another final decision.
- Mandatory schema/completeness/privacy checks reach 100% through grammar plus validation/fallback.
- Device-specific memory, p95 latency, storage, crash, and thermal limits pass.
- Model/runtime licenses and redistribution terms approved.
- Rollback model remains functional.

## Decisions

- Provisional local-AI floor: iPhone 12/A14, 4 GiB, iOS 16.4+; ARM64 Android, 6 GiB, API 28+. Validate before publishing support claim.
- Available mandatory physical baseline: Samsung SM-A546B. iOS stays implementation/test-parity, but final release waits for physical-iPhone performance validation.
- Candidate matrix determines storage ceiling: ~230 MiB, ~400–600 MiB, and up-to-~1 GiB tiers all tested.
- Warm categorization target: p95 ≤2 seconds in normal power/thermal state. Cold load has progress UI, cancellation, and recovery but no preliminary latency target.
- Apps cannot force-disable iOS Low Power Mode or Android Battery Saver. Warn and continue; preserve correctness and cancellation.
- Balanced quality weights: category 30%, summary 25%, tags 20%, title 15%, language preservation 10%. Candidate must show positive paired 95% confidence interval over baseline; smallest model within 3 points of best wins.
- Fine-tuning/distillation allowed. AI assistant creates all 300 synthetic examples and draft annotations. Human reviewer approves/corrects 60 validation and 60 final-test cases before each set freezes; development set remains editable.
- Model and derivative licenses must permit commercial use and intended redistribution.
- Strict iOS/Android implementation parity through every milestone.

## Current checkpoint

`S1C — Human review/freeze`. Await human-reviewed corrections for all 60 validation and 60 test drafts; AI must not self-approve them. Once supplied, incorporate corrections, verify every validation/test case has reviewer metadata, freeze stable ordering and split SHA-256 hashes, lock score configuration/version, run corpus/scorer tests, commit, push, and stop. Do not benchmark, tune prompts/models, inspect candidate outputs, or begin S2 work.

## Implementation log

### S0 — 2026-09-09 — `local-inference: requirements snapshot` (resolve SHA via branch log)
- Scope completed: branch guardrails; hardware eligibility; Samsung baseline capture; candidate-size matrix; quality/timing/privacy contracts; memory/thermal measurement protocol and explicit S2D numeric-gate deferral.
- Files changed: plan plus `local-inference-lab/{README.md,requirements.md,.gitignore}`.
- Verification commands/results: `git diff --check`; required-section assertions; device-serial absence assertion; model/partial-artifact absence assertion — passed.
- Benchmark artifact/report: no model benchmark in S0. ADB captured SM-A546B Android 16/API 36, arm64-v8a, 7,614,456 KiB RAM, Battery Saver off; serial intentionally omitted.
- Decisions or deviations: numeric memory/thermal gates cannot be honest before corrected baseline, so protocol is locked now and numeric limits remain S2D work.
- Push status: pending commit/push at session end.
- Next checkpoint: S1A corpus framework.

### S1A — 2026-09-09 — `local-inference: corpus framework` (resolve SHA via branch log)
- Scope completed: strict corpus/output/result/model/report schemas; 30-cell bilingual coverage matrix; human review/rating/freeze workflow; standard-library validator and deterministic aggregate scorer; eight-case synthetic smoke set.
- Files changed: plan and `local-inference-lab/{README.md,datasets,reports,reviewer-workflow.md,schemas,scripts,tests}`.
- Verification commands/results: corpus-only validation passed for 8 cases; 5 scorer/schema/coverage tests passed; full smoke score emitted; `git diff --check` passed.
- Benchmark artifact/report: none. Smoke model/device/results are synthetic test fixtures and not benchmark evidence.
- Decisions or deviations: title/tag/summary semantics use explicit human rubric ratings; deterministic scorer aggregates ratings and objective category/language checks rather than brittle lexical matching. Full 300-case generation remains S1B.
- Push status: pending commit/push at session end.
- Next checkpoint: S1B corpus generation.

### S1B — 2026-09-09 — `local-inference: generate evaluation corpus` (resolve SHA via branch log)
- Scope completed: generated 300 synthetic annotated drafts from 30 matrix cells: 180 development, 60 validation, 60 test; balanced 150 English/150 Italian and all six single-source plus mixed-source classes; all review states remain draft.
- Files changed: plan; full corpus; deterministic draft generator; matrix-aware validation/tests; lab dataset/schema documentation.
- Verification commands/results: deterministic regeneration SHA-256 `abe842e196c71b29d4043c7cc81b0c18a35618784597bec3162c253682c894e5`; 300-case schema/matrix/ID/source/challenge/provenance/uniqueness validation passed; 6 tests passed; `git diff --check` passed.
- Benchmark artifact/report: none. Corpus remains unreviewed draft and is not benchmark evidence.
- Decisions or deviations: low-information cells intentionally use `Other`; adversarial instructions never coincide with expected `Work`; generator remains reproducibility aid but must not overwrite S1C human corrections.
- Push status: pending commit/push at session end.
- Next checkpoint: S1C human review/freeze; blocked until human-reviewed validation/test corrections are supplied.

Append future entry per completed work package:

```text
### Sx — YYYY-MM-DD — <commit subject; resolve SHA via branch log>
- Scope completed:
- Files changed:
- Verification commands/results:
- Benchmark artifact/report:
- Decisions or deviations:
- Push status:
- Next checkpoint:
```

Do not paste private memo text, secrets, huge command output, or model binaries into log.

## Deferred release prerequisite

Physical-iPhone evidence will be obtained only before release, through acquired/borrowed hardware or an external physical-device lab. Xcode Simulator is accepted for current implementation and functional parity, but cannot approve latency, memory, battery, or thermal gates.
