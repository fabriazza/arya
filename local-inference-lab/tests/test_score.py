#!/usr/bin/env python3

import copy
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

LAB = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("score", LAB / "scripts" / "score.py")
score = importlib.util.module_from_spec(SPEC)
assert SPEC.loader
SPEC.loader.exec_module(score)


class ScoreTests(unittest.TestCase):
    def setUp(self):
        self.corpus_path = LAB / "datasets" / "categorization-smoke-v1.jsonl"
        self.cases = score.load_jsonl(self.corpus_path)
        self.manifest = score.load_json(LAB / "tests" / "fixtures" / "model-manifest.json")
        self.results = score.load_jsonl(LAB / "tests" / "fixtures" / "results.jsonl")
        self.metadata = score.load_json(LAB / "tests" / "fixtures" / "metadata.json")

    def test_all_schemas_are_valid_json_and_smoke_artifacts_validate(self):
        for path in sorted((LAB / "schemas").glob("*.json")):
            self.assertIsInstance(score.load_json(path), dict)
        score.validate_corpus(self.cases)
        manifest_schema = score.schema("model-manifest.schema.json")
        score.validate(self.manifest, manifest_schema, "manifest", manifest_schema)
        score.validate_results(self.results, self.cases, self.manifest)

    def test_coverage_matrix_totals_and_balance(self):
        matrix = score.load_json(LAB / "datasets" / "coverage-matrix-v1.json")
        self.assertEqual(30, len(matrix["cells"]))
        totals = {split: sum(cell["targets"][split] for cell in matrix["cells"]) for split in ("development", "validation", "test")}
        self.assertEqual({"development": 180, "validation": 60, "test": 60}, totals)
        self.assertEqual(matrix["total_cases"], sum(totals.values()))
        for locale in ("en", "it"):
            self.assertEqual(150, sum(sum(cell["targets"].values()) for cell in matrix["cells"] if cell["locale"] == locale))

    def test_score_is_deterministic_and_redacted(self):
        first = score.score(self.cases, self.results, self.manifest, self.metadata, self.corpus_path)
        second = score.score(self.cases, self.results, self.manifest, self.metadata, self.corpus_path)
        self.assertEqual(first, second)
        self.assertEqual(1.0, first["quality"]["composite"])
        self.assertEqual(170, first["performance"]["latency_p95_ms"])
        self.assertEqual(0, first["hard_gates"]["tag_violations"])
        category_tagged = copy.deepcopy(self.results)
        category_tagged[0]["output"]["tags"] = [category_tagged[0]["output"]["category"]]
        flagged = score.score(self.cases, category_tagged, self.manifest, self.metadata, self.corpus_path)
        self.assertEqual(1, flagged["hard_gates"]["tag_violations"])
        rendered = json.dumps(first)
        self.assertNotIn(self.cases[0]["input"]["text"], rendered)
        self.assertEqual({"contains_input_text": False, "contains_output_text": False, "device_identifiers_removed": True}, first["redaction"])

    def test_rejects_unknown_fields_and_missing_results(self):
        invalid = copy.deepcopy(self.cases)
        invalid[0]["private_text"] = "must fail closed"
        with self.assertRaises(score.ValidationError):
            score.validate_corpus(invalid)
        with self.assertRaisesRegex(score.ValidationError, "missing 1 corpus cases"):
            score.validate_results(self.results[:-1], self.cases, self.manifest)

    def test_cli_writes_same_report_twice(self):
        command = [sys.executable, str(LAB / "scripts" / "score.py"), "--corpus", str(self.corpus_path), "--results", str(LAB / "tests" / "fixtures" / "results.jsonl"), "--manifest", str(LAB / "tests" / "fixtures" / "model-manifest.json"), "--metadata", str(LAB / "tests" / "fixtures" / "metadata.json")]
        with tempfile.TemporaryDirectory() as directory:
            first = Path(directory) / "first.json"
            second = Path(directory) / "second.json"
            subprocess.run(command + ["--output", str(first)], check=True)
            subprocess.run(command + ["--output", str(second)], check=True)
            self.assertEqual(first.read_bytes(), second.read_bytes())


if __name__ == "__main__":
    unittest.main()
