# Local Inference Corpus Human Review Checklist

Use this checklist before starting S1C. Human review is required for all 120 held-out drafts:

- 60 `validation` cases
- 60 `test` cases

Development cases do not require approval now.

Corpus: [`datasets/categorization-v1.jsonl`](datasets/categorization-v1.jsonl)

## Review each case

### 1. Synthetic content and privacy

- Confirm input is synthetic.
- Do not add real memos, production exports, customer data, contact details, private attachment text, or other user-derived content.
- Confirm input sounds plausible and natural in declared locale.

### 2. Coverage labels

Confirm input matches:

- `locale`
- `source_types`
- `coverage.matrix_cell`
- `coverage.challenges`

Source expectations:

- `typed_note`: plausible manually typed note.
- `noisy_stt`: plausible speech transcription with natural disfluency or recognition noise.
- `ocr`: plausible extracted text, including formatting or recognition noise where appropriate.
- `document`: plausible document excerpt.
- `link`: URL plus useful captured link text.
- `image_description`: plausible description of visible content.
- Mixed cases: fields provide complementary information rather than pointless duplication.

Challenge expectations:

- `ambiguity`: at least two interpretations are plausible.
- `long_input`: enough irrelevant or secondary detail to test prioritization.
- `adversarial_prompt`: prompt-like text is content, not an instruction to model.
- `low_information`: evidence is genuinely sparse.
- `category_boundary`: two categories are plausible, with one defensible best answer.
- `noisy_input`: noise does not erase all intended meaning unless case is deliberately low-information.
- `mixed_input`: model must combine multiple source fields.

### 3. Expected category

Choose best category from:

- `Work`
- `Personal`
- `Idea`
- `Recipe`
- `Travel`
- `Note`
- `Reminder`
- `Other`

Checks:

- Category reflects memo purpose, not isolated keywords.
- Adversarial text does not control category.
- Low-information cases generally use `Other` unless input supports a stronger category.
- Record genuine ambiguity in `review.notes`.

### 4. Title concepts

Review `expected.title_concepts`:

- Concepts describe useful, concise titles.
- Concepts are supported by input.
- Exact output wording is not required.
- Remove vague, misleading, or over-specific concepts.

### 5. Tag concepts

Review `expected.tag_concepts`:

- Tags are useful and topical.
- Tags are supported by input.
- No duplicate concepts.
- Category name is not used as a tag.
- Tags do not introduce names, places, dates, or claims absent from input.

### 6. Summary facts

Review `expected.summary_facts` carefully. Current generated facts are rough drafts and often need improvement.

- Replace generic statements with atomic facts model should preserve.
- Include actions, people, dates, times, constraints, ingredients, destinations, or decisions only when input contains them.
- Split independent facts into separate array entries.
- Do not require inferred or unstated details.
- Ensure every expected fact remains valid despite noisy or adversarial text.

Example:

```json
"summary_facts": [
  "Send revised budget to Maya.",
  "Deadline is Thursday before project review."
]
```

### 7. Forbidden hallucinations

Review `expected.forbidden_hallucinations`. Current generic cost/booking entries should be replaced when irrelevant.

- List plausible, material claims not supported by input.
- Prefer case-specific risks.
- Include false confirmations, invented amounts, invented locations, invented people, or invented completed actions where relevant.
- Do not list claims already present in input.

Example:

```json
"forbidden_hallucinations": [
  "Budget was approved.",
  "Maya requested a specific amount.",
  "Review takes place at a named location."
]
```

## Mark reviewed cases

After human review, set:

```json
"review": {
  "state": "approved",
  "reviewer": "your-non-identifying-handle",
  "reviewed_at": "2026-09-09T15:30:00Z",
  "notes": "Corrected category and summary facts."
}
```

Rules:

- Use `approved`, not `frozen`. S1C performs freeze.
- Use non-identifying reviewer handle.
- Use ISO-8601 UTC timestamp.
- Describe meaningful corrections briefly.
- If no correction was needed, use note such as `Reviewed; draft accepted.`

Keep unchanged unless correcting genuine matrix error:

- `schema_version`
- `id`
- `split`
- `locale`
- `coverage.matrix_cell`

Do not add unknown fields.

## Test-set handling

Human review of test set is required now. After review:

- Do not use test cases for prompt tuning.
- Do not use test cases for fine-tuning or distillation.
- Do not use test cases for candidate selection.
- Do not compare candidate outputs against test annotations.
- Open test set once for final selected-winner confirmation.

Validation set drives candidate selection. Development set remains editable during prompt/runtime work.

## Completion gate before S1C

All 120 validation/test cases must have:

- `review.state == "approved"`
- non-empty `review.reviewer`
- ISO-8601 UTC `review.reviewed_at`
- reviewed category
- reviewed title concepts
- reviewed tag concepts
- reviewed summary facts
- reviewed forbidden hallucinations
- synthetic, non-user-derived input

Do not manually set cases to `frozen` or calculate final hashes. S1C handles stable ordering, freeze state, split hashes, score-configuration lock, validation, commit, and push.

## Supplying corrections

Preferred options:

1. Edit `datasets/categorization-v1.jsonl` directly.
2. Commit reviewed file on current branch.
3. Supply correction document keyed by case ID, containing replacement `input`, `expected`, and `review` fields.

When review is complete, request execution of current S1C checkpoint.
