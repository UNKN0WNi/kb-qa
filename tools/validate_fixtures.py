#!/usr/bin/env python3
"""Validate fixture schemas/contracts without third-party Python dependencies.

Default mode validates the skeleton smoke fixtures and schema files.
Pass --strict-plan once the full 40-question corpus and manifest.json exist.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REQUIRED_KEYS = {
    "id",
    "question",
    "expect_answerable",
    "expect_citations",
    "keywords",
    "category",
}
ALLOWED_CATEGORIES = {"A", "B", "C", "D"}
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def load_json(path: Path) -> object:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"invalid JSON {path}: {exc}") from exc


def validate_qa_row(row: object, line_no: int, path: Path) -> None:
    where = f"{path}:{line_no}"
    if not isinstance(row, dict):
        raise ValueError(f"{where}: each line must be a JSON object")
    keys = set(row)
    if keys != REQUIRED_KEYS:
        raise ValueError(f"{where}: keys mismatch, missing={REQUIRED_KEYS - keys}, extra={keys - REQUIRED_KEYS}")
    if not isinstance(row["id"], str) or not row["id"].strip():
        raise ValueError(f"{where}: id must be a non-empty string")
    if not isinstance(row["question"], str) or not row["question"].strip():
        raise ValueError(f"{where}: question must be a non-empty string")
    if type(row["expect_answerable"]) is not bool:
        raise ValueError(f"{where}: expect_answerable must be a boolean")
    for field in ("expect_citations", "keywords"):
        if not isinstance(row[field], list) or not all(isinstance(x, str) for x in row[field]):
            raise ValueError(f"{where}: {field} must be an array of strings")
    if len(set(row["expect_citations"])) != len(row["expect_citations"]):
        raise ValueError(f"{where}: duplicate expect_citations")
    for cid in row["expect_citations"]:
        if not re.match(r"^.+#[0-9]+$", cid):
            raise ValueError(f"{where}: invalid logical chunk id {cid!r}")
    if row["category"] not in ALLOWED_CATEGORIES:
        raise ValueError(f"{where}: invalid category {row['category']!r}")
    if row["category"] in ("C", "D"):
        if row["expect_answerable"] is not False:
            raise ValueError(f"{where}: category {row['category']} must have expect_answerable=false")
        if row["expect_citations"]:
            raise ValueError(f"{where}: refusal categories must not list expected citations")
    else:
        if row["expect_answerable"] is not True or not row["expect_citations"]:
            raise ValueError(f"{where}: answerable categories require expected citations")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict-plan", action="store_true", help="require full 40-item plan fixtures + manifest.json")
    args = parser.parse_args()

    try:
        qa_schema = load_json(ROOT / "fixtures/schema/qa.schema.json")
        manifest_schema = load_json(ROOT / "fixtures/schema/manifest.schema.json")
        if not isinstance(qa_schema, dict) or qa_schema.get("type") != "object":
            raise ValueError("qa.schema.json must describe an object")
        if not isinstance(manifest_schema, dict) or "chunk_manifest_sha256" not in manifest_schema.get("properties", {}):
            raise ValueError("manifest.schema.json is missing chunk_manifest_sha256")

        qa_path = ROOT / "fixtures/qa.jsonl" if args.strict_plan else ROOT / "fixtures/qa.smoke.jsonl"
        if not qa_path.exists():
            raise ValueError(f"missing QA fixture: {qa_path}")
        rows = []
        for line_no, line in enumerate(qa_path.read_text(encoding="utf-8").splitlines(), start=1):
            if not line.strip():
                continue
            row = json.loads(line)
            validate_qa_row(row, line_no, qa_path)
            rows.append(row)
        ids = [r["id"] for r in rows]
        if len(ids) != len(set(ids)):
            raise ValueError("duplicate question ids found")

        corpus_dir = ROOT / "fixtures/corpus"
        md_files = sorted(p for p in corpus_dir.rglob("*.md") if p.is_file())
        if not md_files:
            raise ValueError("no markdown files under fixtures/corpus")

        if args.strict_plan:
            dist = Counter(r["category"] for r in rows)
            expected = {"A": 16, "B": 8, "C": 8, "D": 8}
            if len(rows) != 40 or dict(dist) != expected:
                raise ValueError(f"full plan requires 40 items with A/B/C/D={expected}, got {dict(dist)}")
            if not (8 <= len(md_files) <= 12):
                raise ValueError(f"full plan requires 8..12 markdown docs, got {len(md_files)}")
            manifest = load_json(ROOT / "fixtures/manifest.json")
            if not isinstance(manifest, dict):
                raise ValueError("manifest.json must be an object")
            if not HEX64_RE.match(str(manifest.get("chunk_manifest_sha256", ""))):
                raise ValueError("manifest.json has invalid chunk_manifest_sha256")
            known_ids = {c["id"] for f in manifest.get("files", []) for c in f.get("chunks", [])}
            if not known_ids:
                raise ValueError("manifest.json contains no chunk ids (adjust check if chunk list layout changes)")
            for r in rows:
                unknown = set(r["expect_citations"]) - known_ids
                if unknown:
                    raise ValueError(f"question {r['id']} references unknown chunks: {sorted(unknown)}")

        print(
            f"OK: fixtures valid ({'strict-plan' if args.strict_plan else 'smoke'} mode); "
            f"{len(rows)} QA rows, {len(md_files)} markdown docs"
        )
        return 0
    except (ValueError, OSError, json.JSONDecodeError) as exc:
        print(f"FIXTURE VALIDATION FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
