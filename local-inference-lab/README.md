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

## Layout

```text
local-inference-lab/
├── datasets/            # coverage matrix and synthetic JSONL corpus
├── schemas/             # corpus, output, result, model, report contracts
├── scripts/score.py     # standard-library validator and deterministic scorer
├── tests/               # synthetic smoke artifacts and unit tests
├── reports/             # redacted aggregate reports safe for source control
├── reviewer-workflow.md # human annotation/rating/freeze process
└── requirements.md      # hardware, quality, performance, privacy rules
```

S1A smoke fixtures remain for tooling tests. S1B adds 300 synthetic draft cases from fixed matrix: 180 development, 60 validation, 60 sealed test. Human approval/correction and freeze belong only to S1C. Do not treat drafts as benchmark truth or create placeholder model artifacts.

## Validate corpus and scorer

```sh
python3 local-inference-lab/scripts/score.py \
  --corpus local-inference-lab/datasets/categorization-v1.jsonl \
  --coverage-matrix local-inference-lab/datasets/coverage-matrix-v1.json
python3 -m unittest discover -s local-inference-lab/tests -p 'test_*.py'
```

Scoring also requires `--results`, `--manifest`, and `--metadata` together. Output is aggregate-only and binds corpus/model/prompt identities. Human rubric scores supply title/tag/summary semantics; scorer deterministically aggregates them with fixed weights.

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
