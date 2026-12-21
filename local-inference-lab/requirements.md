# Local Inference v2 Requirements Snapshot

Status: approved provisional requirements for work package S0. Resource ceilings marked **deferred** must be locked from corrected SmolLM2 baseline before candidate results are inspected.

## 1. Hardware eligibility

Full Privacy creation and Cloud → Local conversion require all platform conditions below.

| Platform | OS/API | Architecture | Physical memory | Validation reference |
| --- | --- | --- | ---: | --- |
| iOS | iOS 16.4+ | arm64, A14-class or newer | ≥4 GiB | iPhone 12/A14 minimum; Xcode Simulator is functional-only |
| Android | API 28+ | arm64-v8a | ≥6 GiB reported total RAM | Samsung SM-A546B mandatory available baseline |

Runtime eligibility uses OS/API, architecture, and reported physical RAM. Product model names are validation metadata, not primary authorization logic. Debug builds may override eligibility only for tests; release builds may not.

Ineligible devices are Cloud-only:

- Disable new Full Privacy selection.
- Disable Cloud → Local conversion before server capability preparation.
- Explain hardware requirement and keep Cloud mode selected.
- Existing local memos remain readable/exportable and may move Local → Cloud with explicit consent.
- Never automatically upload, convert, or delete local content.

Power-saving mode does not make device ineligible. Detect iOS Low Power Mode / Android Battery Saver, warn that inference may slow down, and continue. App cannot and must not change system power setting.

## 2. Available Android baseline

Captured via ADB on 2026-09-08; serial omitted intentionally.

| Field | Value |
| --- | --- |
| Product | Samsung SM-A546B (`a54x`) |
| Android / API | Android 16 / API 36 |
| ABI | `arm64-v8a` |
| Reported RAM | 7,614,456 KiB (~7.26 GiB usable; 8 GB marketed class) |
| Build | `samsung/a54xnaeea/a54x:16/BP4A.251205.006/A546BXXSLFZG3:user/release-keys` |
| Battery Saver during capture | Off |

Every physical-device report records model/device name, OS/API, ABI, reported RAM, build fingerprint, power-saving state, charging state, and thermal status. Never record ADB serial, account identifiers, network identifiers, or private prompt/output text.

No physical iPhone is currently available. Xcode Simulator covers implementation and functional parity only. Physical-iPhone latency, memory, battery, and thermal evidence remains release blocker.

## 3. Candidate size matrix

Production ceiling stays unset until empirical comparison.

| Tier | Initial candidate | Approximate Q4_K_M artifact |
| --- | --- | ---: |
| Baseline | SmolLM2-360M-Instruct | ~258 MiB observed |
| Mid | Qwen2.5-0.5B-Instruct | ~379 MiB observed |
| Mid | Qwen3-0.6B | ~462 MiB observed |
| Quality | Qwen3-1.7B | ~1.19 GiB observed |

All initial candidates use Apache-2.0 source weights. Artifact sizes, source revisions, tokenizer/template compatibility, licenses, and SHA-256 values must be reconfirmed when manifests are created. Production candidate must be reproducibly converted/quantized from official source weights; third-party GGUF files are experiment inputs, not permanent provenance.

LFM2-350M is excluded: custom LFM Open License v1.0 imposes commercial revenue threshold, and official supported-language list omits Italian.

## 4. Quality contract

Required output:

```json
{
  "title": "non-empty string",
  "category": "Work|Personal|Idea|Recipe|Travel|Note|Reminder|Other",
  "tags": ["one or more non-empty strings"],
  "summary": "non-empty string"
}
```

Hard gates:

- Structurally valid and complete after grammar, validation, and fallback: 100%.
- No privacy leak, crash, cross-memo state leakage, or unsupported license.
- Hallucination rate no worse than corrected SmolLM2 baseline.
- Performance/resource gates pass independently; quality cannot compensate for failure.

Balanced quality score:

| Dimension | Weight |
| --- | ---: |
| Category correctness | 30% |
| Summary faithfulness/usefulness | 25% |
| Tag usefulness | 20% |
| Title usefulness | 15% |
| Input-language preservation | 10% |

Candidate must beat corrected SmolLM2 with positive paired 95% confidence interval on frozen validation set. Among candidates within 3 percentage points of best score, smallest artifact wins. Selected winner receives one sealed final-test run; subsequent tuning requires a newly reviewed/frozen test version.

## 5. Timing protocol

Warm latency measures complete native `categorize()` request:

1. Request accepted.
2. Prompt prepared and evaluated.
3. Tokens generated.
4. JSON decoded, sanitized, retried/fallback if needed.
5. Validated result returned to bridge.

Model must already be loaded and resident. Download and initial load are excluded from warm latency but measured separately.

Requirements:

- Warm p95 ≤2,000 ms under normal power and nominal/fair thermal state.
- Use monotonic clocks.
- Run at least 3 unreported warm-ups before measured sequence.
- Report count, p50, p95, maximum, failures, retries, generated tokens, and input-token count.
- Use same corpus subset/order, context, output cap, grammar, and prompt version for every candidate.
- Record low-power runs separately; correctness/cancellation still required, 2-second gate does not apply.
- Cold path reports download bytes/time, checksum time, model-load time, and first request time. No preliminary cold latency gate; UI must show cancellable progress and recover from interruption.

## 6. Memory and thermal protocol

Measure and report:

- Peak resident/physical footprint during cold load and warm sequence.
- Baseline memory before model load and incremental model/runtime cost.
- Thermal state before, during, and after run.
- Battery Saver/Low Power state and charging state.
- Crashes, OS memory-pressure callbacks, unload/reload behavior, and sustained-performance degradation.

Platform sources will be defined in implementation tests (for example Android process memory APIs/ADB diagnostics and iOS task/ProcessInfo APIs). Do not compare unlike memory metrics without labeling them.

**Deferred gates:** numeric peak-memory ceiling, allowed thermal transition, and sustained-run degradation threshold are locked in S2D from corrected SmolLM2 measurements before any candidate validation report is opened. Raw measurements may be captured during development, but candidate selection cannot proceed until gates are versioned here.

## 7. Evaluation data and privacy

- AI coding assistant creates 300 synthetic examples: 180 development, 60 validation, 60 final test.
- Human reviewer approves/corrects all validation and final-test annotations before freeze.
- No real user memo, production export, or private attachment may seed corpus.
- Final-test content stays out of prompt tuning, training, and candidate selection.
- Aggregate checked-in reports omit input/output text. Synthetic per-case result files may exist only in ignored raw-results workspace until scorer produces aggregates.

## 8. Planned schema contracts

S1A will encode these as machine-validated JSON schemas:

- **Corpus case:** stable ID, split, locale, source types, input fields, expected category, acceptable concepts, required facts, forbidden hallucinations, review state.
- **Inference result:** case/model/runtime IDs, timing/token/memory/thermal metrics, structured output, retry/fallback/error state.
- **Model manifest:** model/source revision, URL, SHA-256, architecture, quantization, bytes, prompt/template version, context/output limits, license and NOTICE metadata.
- **Aggregate report:** app/runtime/model/device versions, corpus hash, score configuration, quality metrics, hard-gate outcomes, performance percentiles, redaction declaration.

Schemas reject unknown required-contract versions. Report tooling fails closed when corpus hash, model checksum, prompt version, or required device metadata is absent.
