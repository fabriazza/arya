# Evaluation datasets

`coverage-matrix-v1.json` defines 30 locale/archetype cells. Each cell contributes six development, two validation, and two sealed-test cases: 180/60/60, 150 English and 150 Italian, 300 total. Source types may overlap in mixed-input cells.

`categorization-smoke-v1.jsonl` contains eight synthetic development-only cases. It exercises contracts and scorer; it is not benchmark evidence.

`categorization-v1.jsonl` contains 300 synthetic drafts generated cell-by-cell from matrix: 180 development, 60 validation, 60 test. All remain `draft`; none are frozen or approved benchmark evidence. `scripts/generate_corpus_v1.py` reproduces S1B drafts but must not overwrite human corrections made during S1C.

Validate full structure and coverage:

```sh
python3 local-inference-lab/scripts/score.py \
  --corpus local-inference-lab/datasets/categorization-v1.jsonl \
  --coverage-matrix local-inference-lab/datasets/coverage-matrix-v1.json
```

Human review and frozen hashes arrive in S1C. See [`../reviewer-workflow.md`](../reviewer-workflow.md).
