# Arya Local Inference Lab

Versioned evaluation workspace for Arya's on-device memo categorizer. Work follows [`plans/local-inference-v2.md`](../plans/local-inference-v2.md).

## Scope

- Compare mobile GGUF categorization models under one `{title, category, tags, summary}` contract.
- Measure English/Italian quality, latency, memory, model size, and thermal behavior.
- Keep Full Privacy inputs and model execution on device.
- Produce reproducible aggregate reports without committing models, private content, or sensitive device data.

## Approved sequence

Each implementation session executes one work package from plan's **Current checkpoint**, verifies it, updates plan/log, commits, pushes branch, then stops. Resume with:

```text
Read plans/local-inference-v2.md, inspect git status/log, and execute only Current checkpoint.
```

See [`requirements.md`](requirements.md) for locked requirements and benchmark protocol.

## Planned layout

```text
local-inference-lab/
├── datasets/       # synthetic JSONL corpus; no user-derived content
├── schemas/        # corpus, result, model-manifest, review schemas
├── scripts/        # deterministic validation/scoring/report tools
├── reports/        # concise aggregate reports safe for source control
└── requirements.md # hardware, quality, performance, privacy rules
```

Folders arrive in their assigned work packages. Do not create placeholder model artifacts.

## Repository safety

Ignored locally:

- GGUF weights and partial downloads
- raw device logs and unredacted benchmark captures
- private/ad-hoc datasets
- generated temporary output and caches

Allowed in commits:

- synthetic corpus and human-reviewed annotations
- schemas and deterministic scripts
- aggregate machine-readable metrics without prompts or generated text
- concise Markdown decisions and benchmark summaries
- model provenance, checksums, licenses, and conversion recipes

Never commit authentication tokens, signing material, device serial numbers, raw private memos, production data, or downloaded model binaries.
