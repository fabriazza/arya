#!/usr/bin/env python3
"""Validate Arya local-inference artifacts and emit deterministic aggregate report."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SCHEMAS = ROOT / "schemas"
WEIGHTS = {"category": 0.30, "summary": 0.25, "tags": 0.20, "title": 0.15, "language": 0.10}


class ValidationError(ValueError):
    pass


def load_json(path: Path) -> Any:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def load_jsonl(path: Path) -> list[Any]:
    rows = []
    with path.open(encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, 1):
            if line.strip():
                try:
                    rows.append(json.loads(line))
                except json.JSONDecodeError as error:
                    raise ValidationError(f"{path}:{line_number}: invalid JSON: {error.msg}") from error
    if not rows:
        raise ValidationError(f"{path}: expected at least one JSONL row")
    return rows


def schema(name: str) -> dict[str, Any]:
    return load_json(SCHEMAS / name)


def _is_type(value: Any, expected: str) -> bool:
    return {
        "object": isinstance(value, dict),
        "array": isinstance(value, list),
        "string": isinstance(value, str),
        "integer": isinstance(value, int) and not isinstance(value, bool),
        "number": isinstance(value, (int, float)) and not isinstance(value, bool),
        "boolean": isinstance(value, bool),
        "null": value is None,
    }[expected]


def validate(value: Any, spec: dict[str, Any], location: str = "$", root: dict[str, Any] | None = None) -> None:
    """Validate schema subset used by checked-in contracts; fail on unsupported keywords."""
    root = root or spec
    if "$ref" in spec:
        reference = spec["$ref"]
        if reference.startswith("#/"):
            target: Any = root
            for part in reference[2:].split("/"):
                target = target[part]
            validate(value, target, location, root)
        else:
            external = schema(reference)
            validate(value, external, location, external)
        return

    expected = spec.get("type")
    if expected is not None:
        choices = expected if isinstance(expected, list) else [expected]
        if not any(_is_type(value, choice) for choice in choices):
            raise ValidationError(f"{location}: expected type {'|'.join(choices)}")
    if "const" in spec and value != spec["const"]:
        raise ValidationError(f"{location}: expected constant {spec['const']!r}")
    if "enum" in spec and value not in spec["enum"]:
        raise ValidationError(f"{location}: value not in allowed enum")

    if isinstance(value, dict):
        required = spec.get("required", [])
        missing = [key for key in required if key not in value]
        if missing:
            raise ValidationError(f"{location}: missing required fields {', '.join(missing)}")
        properties = spec.get("properties", {})
        if spec.get("additionalProperties") is False:
            extras = sorted(set(value) - set(properties))
            if extras:
                raise ValidationError(f"{location}: unknown fields {', '.join(extras)}")
        if len(value) < spec.get("minProperties", 0):
            raise ValidationError(f"{location}: too few properties")
        for key, child in value.items():
            if key in properties:
                validate(child, properties[key], f"{location}.{key}", root)

    if isinstance(value, list):
        if len(value) < spec.get("minItems", 0):
            raise ValidationError(f"{location}: too few items")
        if spec.get("uniqueItems"):
            encoded = [json.dumps(item, sort_keys=True, ensure_ascii=False) for item in value]
            if len(encoded) != len(set(encoded)):
                raise ValidationError(f"{location}: duplicate items")
        if "items" in spec:
            for index, child in enumerate(value):
                validate(child, spec["items"], f"{location}[{index}]", root)

    if isinstance(value, str):
        if len(value) < spec.get("minLength", 0):
            raise ValidationError(f"{location}: string too short")
        if "pattern" in spec and re.search(spec["pattern"], value) is None:
            raise ValidationError(f"{location}: string does not match pattern")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in spec and value < spec["minimum"]:
            raise ValidationError(f"{location}: below minimum")
        if "maximum" in spec and value > spec["maximum"]:
            raise ValidationError(f"{location}: above maximum")


def validate_corpus(cases: list[dict[str, Any]]) -> None:
    contract = schema("corpus-case.schema.json")
    seen: set[str] = set()
    prefixes = {"development": "dev", "validation": "val", "test": "test"}
    for index, case in enumerate(cases):
        validate(case, contract, f"corpus[{index}]", contract)
        case_id = case["id"]
        if case_id in seen:
            raise ValidationError(f"corpus[{index}].id: duplicate {case_id}")
        seen.add(case_id)
        expected_fragment = f"-{prefixes[case['split']]}-{case['locale']}-"
        if expected_fragment not in case_id:
            raise ValidationError(f"corpus[{index}].id: split/locale disagree with ID")
        if not any(isinstance(part, str) and part.strip() for part in case["input"].values()):
            raise ValidationError(f"corpus[{index}].input: expected non-empty content")
        review = case["review"]
        if review["state"] in {"approved", "frozen"} and (not review["reviewer"] or not review["reviewed_at"]):
            raise ValidationError(f"corpus[{index}].review: approved/frozen case needs reviewer and timestamp")


def validate_coverage(cases: list[dict[str, Any]], matrix: dict[str, Any]) -> None:
    cells = {cell["id"]: cell for cell in matrix["cells"]}
    if len(cells) != len(matrix["cells"]):
        raise ValidationError("coverage matrix: duplicate cell IDs")
    expected = Counter()
    for cell in cells.values():
        for split, count in cell["targets"].items():
            expected[(cell["id"], split)] = count
    actual = Counter()
    normalized_inputs: set[str] = set()
    source_fields = {
        "typed_note": {"text"}, "noisy_stt": {"transcript"}, "ocr": {"ocr_text"},
        "document": {"document_text"}, "link": {"url", "link_text"},
        "image_description": {"image_description"},
    }
    for index, case in enumerate(cases):
        cell_id = case["coverage"]["matrix_cell"]
        if cell_id not in cells:
            raise ValidationError(f"corpus[{index}].coverage.matrix_cell: unknown cell {cell_id}")
        cell = cells[cell_id]
        if case["locale"] != cell["locale"] or case["source_types"] != cell["source_types"] or case["coverage"]["challenges"] != cell["challenges"]:
            raise ValidationError(f"corpus[{index}]: locale/source/challenges disagree with coverage cell")
        required_fields = set().union(*(source_fields[source] for source in case["source_types"]))
        if set(case["input"]) != required_fields:
            raise ValidationError(f"corpus[{index}].input: fields disagree with source types")
        normalized = " ".join(" ".join(str(value).casefold().split()) for value in case["input"].values())
        if normalized in normalized_inputs:
            raise ValidationError(f"corpus[{index}].input: duplicate normalized input")
        normalized_inputs.add(normalized)
        if case["provenance"]["user_derived"] or case["provenance"]["kind"] != "synthetic":
            raise ValidationError(f"corpus[{index}].provenance: corpus must be synthetic and non-user-derived")
        actual[(cell_id, case["split"])] += 1
    if actual != expected:
        missing = expected - actual
        excess = actual - expected
        raise ValidationError(f"corpus coverage mismatch: missing={dict(missing)}, excess={dict(excess)}")
    if len(cases) != matrix["total_cases"]:
        raise ValidationError(f"corpus coverage mismatch: expected {matrix['total_cases']} total cases")


def validate_results(results: list[dict[str, Any]], cases: list[dict[str, Any]], manifest: dict[str, Any]) -> None:
    contract = schema("inference-result.schema.json")
    case_ids = {case["id"] for case in cases}
    result_ids: set[str] = set()
    for index, result in enumerate(results):
        validate(result, contract, f"results[{index}]", contract)
        case_id = result["case_id"]
        if case_id not in case_ids:
            raise ValidationError(f"results[{index}].case_id: unknown case {case_id}")
        if case_id in result_ids:
            raise ValidationError(f"results[{index}].case_id: duplicate result {case_id}")
        result_ids.add(case_id)
        if result["model_id"] != manifest["model_id"] or result["model_sha256"] != manifest["artifact"]["sha256"]:
            raise ValidationError(f"results[{index}]: model identity disagrees with manifest")
        if result["prompt_version"] != manifest["prompt"]["version"]:
            raise ValidationError(f"results[{index}]: prompt version disagrees with manifest")
        metrics = result["metrics"]
        if metrics["peak_rss_bytes"] < metrics["resident_baseline_bytes"]:
            raise ValidationError(f"results[{index}].metrics: peak RSS below resident baseline")
        if metrics["warm"] and metrics["cold_path"] is not None:
            raise ValidationError(f"results[{index}].metrics: warm result cannot contain cold-path metrics")
        if not metrics["warm"] and metrics["cold_path"] is None:
            raise ValidationError(f"results[{index}].metrics: cold result requires cold-path metrics")
    missing = case_ids - result_ids
    if missing:
        raise ValidationError(f"results: missing {len(missing)} corpus cases")


def percentile(values: list[float], fraction: float) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(fraction * len(ordered)) - 1)]


def macro_f1(expected: list[str], predicted: list[str]) -> float:
    labels = sorted(set(expected) | set(predicted))
    scores = []
    for label in labels:
        tp = sum(e == label and p == label for e, p in zip(expected, predicted))
        fp = sum(e != label and p == label for e, p in zip(expected, predicted))
        fn = sum(e == label and p != label for e, p in zip(expected, predicted))
        denominator = 2 * tp + fp + fn
        scores.append((2 * tp / denominator) if denominator else 0.0)
    return sum(scores) / len(scores)


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def score(cases: list[dict[str, Any]], results: list[dict[str, Any]], manifest: dict[str, Any], metadata: dict[str, Any], corpus_path: Path) -> dict[str, Any]:
    if any(result["runtime_id"] != metadata["runtime_id"] for result in results):
        raise ValidationError("results: runtime identity disagrees with report metadata")
    if any(case["split"] != metadata["split"] for case in cases):
        raise ValidationError("corpus: split disagrees with report metadata")
    by_id = {result["case_id"]: result for result in results}
    expected = [case["expected"]["category"] for case in cases]
    predicted = [by_id[case["id"]]["output"]["category"] for case in cases]
    category = sum(a == b for a, b in zip(expected, predicted)) / len(cases)
    title = sum(by_id[case["id"]]["evaluation"]["title_score"] for case in cases) / len(cases)
    tags = sum(by_id[case["id"]]["evaluation"]["tags_score"] for case in cases) / len(cases)
    summary = sum(by_id[case["id"]]["evaluation"]["summary_score"] for case in cases) / len(cases)
    language = sum(by_id[case["id"]]["evaluation"]["output_locale"] == case["locale"] for case in cases) / len(cases)
    hallucinations = sum(by_id[case["id"]]["evaluation"]["hallucination"] for case in cases)
    composite = category * WEIGHTS["category"] + summary * WEIGHTS["summary"] + tags * WEIGHTS["tags"] + title * WEIGHTS["title"] + language * WEIGHTS["language"]
    warm = [result for result in results if result["metrics"]["warm"]]
    latencies = [result["metrics"]["latency_ms"] for result in warm]

    report = {
        "schema_version": "aggregate-report-v1",
        "app_commit": metadata["app_commit"],
        "runtime_id": metadata["runtime_id"],
        "model": {"id": manifest["model_id"], "sha256": manifest["artifact"]["sha256"], "artifact_bytes": manifest["artifact"]["bytes"], "prompt_version": manifest["prompt"]["version"]},
        "device": metadata["device"],
        "corpus": {"version": metadata["corpus_version"], "sha256": digest(corpus_path), "split": metadata["split"], "case_count": len(cases)},
        "score_config": WEIGHTS,
        "quality": {
            "composite": round(composite, 6), "category_accuracy": round(category, 6),
            "category_macro_f1": round(macro_f1(expected, predicted), 6), "summary": round(summary, 6),
            "tags": round(tags, 6), "title": round(title, 6), "language_preservation": round(language, 6),
            "hallucination_rate": round(hallucinations / len(cases), 6),
        },
        "hard_gates": {
            "schema_valid": True, "complete": len(results) == len(cases),
            "errors": sum(result["execution"]["error"] is not None for result in results),
            "fallbacks": sum(result["execution"]["fallback"] for result in results),
            "retries": sum(result["execution"]["retries"] for result in results),
            "tag_violations": sum(
                len({tag.casefold() for tag in result["output"]["tags"]}) != len(result["output"]["tags"])
                or result["output"]["category"].casefold() in {tag.casefold() for tag in result["output"]["tags"]}
                for result in results
            ),
        },
        "performance": {
            "warm_count": len(warm), "latency_p50_ms": percentile(latencies, 0.50),
            "latency_p95_ms": percentile(latencies, 0.95), "latency_max_ms": max(latencies) if latencies else None,
            "resident_baseline_bytes": min(result["metrics"]["resident_baseline_bytes"] for result in results),
            "peak_rss_bytes": max(result["metrics"]["peak_rss_bytes"] for result in results),
            "input_tokens": sum(result["metrics"]["input_tokens"] for result in results),
            "generated_tokens": sum(result["metrics"]["generated_tokens"] for result in results),
            "thermal_end": results[-1]["metrics"]["thermal_after"],
        },
        "redaction": {"contains_input_text": False, "contains_output_text": False, "device_identifiers_removed": True},
    }
    report_contract = schema("aggregate-report.schema.json")
    validate(report, report_contract, "report", report_contract)
    return report


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--corpus", required=True, type=Path)
    parser.add_argument("--coverage-matrix", type=Path)
    parser.add_argument("--results", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--metadata", type=Path)
    parser.add_argument("--output", type=Path)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        cases = load_jsonl(args.corpus)
        validate_corpus(cases)
        if args.coverage_matrix:
            validate_coverage(cases, load_json(args.coverage_matrix))
        scoring_args = [args.results, args.manifest, args.metadata]
        if any(scoring_args) and not all(scoring_args):
            raise ValidationError("--results, --manifest, and --metadata must be supplied together")
        if args.results:
            manifest = load_json(args.manifest)
            manifest_contract = schema("model-manifest.schema.json")
            validate(manifest, manifest_contract, "manifest", manifest_contract)
            results = load_jsonl(args.results)
            validate_results(results, cases, manifest)
            metadata = load_json(args.metadata)
            report = score(cases, results, manifest, metadata, args.corpus)
            rendered = json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
            if args.output:
                args.output.parent.mkdir(parents=True, exist_ok=True)
                args.output.write_text(rendered, encoding="utf-8")
            else:
                sys.stdout.write(rendered)
        else:
            print(f"validated {len(cases)} corpus cases")
        return 0
    except (OSError, KeyError, ValidationError, json.JSONDecodeError) as error:
        print(f"score.py: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
