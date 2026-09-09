# Corpus reviewer workflow

Applies to `categorization-v1`. All content must remain synthetic and non-user-derived.

## Roles and split access

- Coding assistant drafts all 300 cases from `datasets/coverage-matrix-v1.json`.
- Human reviewer approves or corrects every validation and test annotation.
- Development cases may remain `draft` and evolve during runtime/prompt work.
- Validation is hidden from prompt changes only after freeze. Test stays sealed from tuning and candidate selection; open once for selected-winner confirmation.
- Reviewer must not paste private memos, production exports, contact details, or private attachment text into cases or notes.

## Case review

For each validation/test case:

1. Confirm input is synthetic, natural in declared locale, and matches source/challenge cell.
2. Confirm category is best of eight allowed values; record ambiguity in `review.notes`, not alternate schema fields.
3. Confirm title concepts describe useful short titles without requiring exact wording.
4. Confirm tag concepts are topical, non-duplicative, and do not merely repeat category.
5. Confirm summary facts contain every fact needed for faithful/useful summary.
6. Confirm forbidden hallucinations name plausible unsupported claims model must not invent.
7. Correct draft, set `state` to `approved`, add non-identifying reviewer handle and UTC `reviewed_at`.

Second pass checks locale/source/category balance and near-duplicates. Freeze happens only in S1C: set approved cases to `frozen`, sort by stable ID, compute file SHA-256, and record corpus/config versions. Content edits after freeze require new corpus version and full affected-split review.

## Output rating rubric

Per-case benchmark reviewer records three scores in inference result. Scores measure concepts and facts, never exact string match.

| Score | Title | Tags | Summary |
| ---: | --- | --- | --- |
| 1.0 | concise, accurate, distinguishes memo | useful concepts covered, no harmful tag | all required facts faithful and useful |
| 0.5 | broadly accurate but vague/awkward | partly useful, important concept missing | core meaning present, omission or minor unsupported detail |
| 0.0 | wrong/misleading/empty | unrelated, unusable, or empty | contradicts input, misses core meaning, or materially invents |

Use intermediate values only with short reviewer rationale in private review workspace. `hallucination=true` whenever output asserts material claim unsupported by input. Deterministic scorer consumes recorded ratings, category equality, and output locale; it does not claim semantic quality from lexical matching.

## Freeze and privacy checklist

- [ ] 60 validation and 60 test cases each reviewed by human.
- [ ] Stable IDs, split, locale, and matrix cells validated.
- [ ] No user-derived/private content or identifying reviewer data.
- [ ] Test set absent from prompt/training/candidate-selection workspaces.
- [ ] Corpus files and score configuration hashed after final ordering.
- [ ] Hash/version change documented before benchmark starts.
