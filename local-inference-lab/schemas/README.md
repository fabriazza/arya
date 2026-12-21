# Schema contracts

JSON Schema draft 2020-12 contracts:

- `corpus-case.schema.json`: synthetic input, coverage labels, expected concepts/facts, provenance, review state.
- `categorization-output.schema.json`: native `{title, category, tags, summary}` response.
- `model-manifest.schema.json`: pinned source/artifact/runtime/prompt/license identity.
- `inference-result.schema.json`: per-case output, metrics, execution state, and human rubric ratings.
- `aggregate-report.schema.json`: redacted quality/performance report safe for source control.

Contracts reject unknown fields. `scripts/score.py` supports exactly schema features used here with Python standard library, then applies cross-record checks JSON Schema cannot express: unique IDs and inputs; ID/split/locale agreement; matrix cell/source/challenge counts; non-empty input content; synthetic provenance; review metadata; complete one-result-per-case coverage; and manifest/model/prompt identity.

Schema changes require version bump when meaning or required fields change. S1C freezes corpus and score configuration hashes.
