# Aggregate reports

Only redacted aggregate JSON and concise Markdown summaries belong here. Never commit raw device logs, prompts, model outputs, private content, device serials, or downloaded artifacts.

`aggregate-report-v1` binds report to app/runtime/model/prompt, corpus SHA-256, score weights, and non-identifying device metadata. Scorer computes nearest-rank p50/p95 and emits no case text.
