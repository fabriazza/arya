# Evaluation datasets

`coverage-matrix-v1.json` defines 30 locale/archetype cells. Each cell contributes six development, two validation, and two sealed-test cases: 180/60/60, 150 English and 150 Italian, 300 total. Source types may overlap in mixed-input cells.

`categorization-smoke-v1.jsonl` contains eight synthetic development-only cases. It exists to exercise contracts and scorer; it is not benchmark evidence and must not be expanded into full corpus during S1A.

Full corpus arrives in S1B. Human review and frozen hashes arrive in S1C. See [`../reviewer-workflow.md`](../reviewer-workflow.md).
