#!/usr/bin/env python3
"""Validate fixture schemas/contracts without third-party Python dependencies.

Default mode validates the smoke QA fixture plus schema/manifest contracts.
--strict-plan additionally requires the full 40-question plan (A/B/C/D quota),
8..12 markdown docs, and expected-citation closure against the manifest.
Manifest hashes, file sha256 values and chunk byte slices are recomputed; the
validator never trusts a regex shape alone.
"""

from __future__ import annotations

import argparse
import hashlib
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
HEX8_RE = re.compile(r"^[0-9a-f]{8}$")
CID_RE = re.compile(r"^.+#[0-9]+$")
MANIFEST_KEYS = {"chunking_version", "source", "files", "chunk_manifest_sha256"}
MANIFEST_FILE_KEYS = {"relpath", "sha256", "chunks"}
MANIFEST_CHUNK_KEYS = {
    "id",
    "relpath",
    "index",
    "content_sha8",
    "start_line",
    "end_line",
    "start_byte",
    "end_byte",
    "heading_path",
}


def load_json(path: Path) -> object:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"invalid JSON {path}: {exc}") from exc


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def is_int(value: object) -> bool:
    return type(value) is int


def validate_qa_row(row: object, line_no: int, path: Path) -> None:
    where = f"{path}:{line_no}"
    require(isinstance(row, dict), f"{where}: each line must be a JSON object")
    keys = set(row)
    require(
        keys == REQUIRED_KEYS,
        f"{where}: keys mismatch, missing={sorted(REQUIRED_KEYS - keys)}, extra={sorted(keys - REQUIRED_KEYS)}",
    )
    require(isinstance(row["id"], str) and bool(row["id"].strip()), f"{where}: id must be a non-empty string")
    require(
        isinstance(row["question"], str) and bool(row["question"].strip()),
        f"{where}: question must be a non-empty string",
    )
    require(type(row["expect_answerable"]) is bool, f"{where}: expect_answerable must be a boolean")
    for field in ("expect_citations", "keywords"):
        require(
            isinstance(row[field], list) and all(isinstance(x, str) for x in row[field]),
            f"{where}: {field} must be an array of non-empty strings",
        )
    require(
        all(len(x) > 0 and x == x.strip() for x in row["keywords"]),
        f"{where}: keywords must be non-empty trimmed strings",
    )
    require(
        len(set(x.strip() for x in row["keywords"])) == len(row["keywords"]),
        f"{where}: duplicate keywords",
    )
    require(
        len(set(row["expect_citations"])) == len(row["expect_citations"]),
        f"{where}: duplicate expect_citations",
    )
    for cid in row["expect_citations"]:
        require(bool(CID_RE.match(cid)), f"{where}: invalid logical chunk id {cid!r}")
    category = row["category"]
    require(category in ALLOWED_CATEGORIES, f"{where}: invalid category {category!r}")
    if category in ("C", "D"):
        require(row["expect_answerable"] is False, f"{where}: category {category} must have expect_answerable=false")
        require(not row["expect_citations"], f"{where}: refusal categories must not list expected citations")
        require(not row["keywords"], f"{where}: refusal categories must not list keywords")
    else:
        require(
            row["expect_answerable"] is True and bool(row["expect_citations"]),
            f"{where}: answerable categories require expect_answerable=true and expected citations",
        )
        require(bool(row["keywords"]), f"{where}: answerable categories require expected keywords")
        files = {cid.split("#", 1)[0] for cid in row["expect_citations"]}
        if category == "A":
            require(len(files) == 1, f"{where}: category A citations must come from one file")
        else:
            require(
                2 <= len(row["expect_citations"]) <= 3 and len(files) >= 2,
                f"{where}: category B must synthesize 2..3 chunks across at least 2 files",
            )


def load_qa_rows(path: Path) -> list[dict]:
    rows = []
    for line_no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError as exc:
            raise ValueError(f"{path}:{line_no}: invalid JSON: {exc}") from exc
        validate_qa_row(row, line_no, path)
        rows.append(row)
    ids = [r["id"] for r in rows]
    require(len(ids) == len(set(ids)), "duplicate question ids found")
    return rows


def canonical_escape(value: str) -> str:
    return (
        value.replace("\\", "\\\\")
        .replace("\t", "\\t")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )


def chunk_manifest_canonical_text(files: list[dict]) -> str:
    ordered = sorted(files, key=lambda f: f["relpath"])
    lines = ["kb-qa-chunk-manifest-v2"]
    for f in ordered:
        lines.append(f"file\t{canonical_escape(f['relpath'])}")
        for c in f["chunks"]:
            lines.append(
                "chunk\t"
                + "\t".join(
                    [
                        canonical_escape(c["id"]),
                        canonical_escape(c["relpath"]),
                        str(c["index"]),
                        c["content_sha8"],
                        str(c["start_line"]),
                        str(c["end_line"]),
                        str(c["start_byte"]),
                        str(c["end_byte"]),
                        canonical_escape(c["heading_path"]),
                    ]
                )
            )
    return "\n".join(lines) + "\n"


def decode_normalized_text(raw: bytes) -> str:
    if raw.startswith(b"\xef\xbb\xbf"):
        raw = raw[3:]
    text = raw.decode("utf-8")
    return text.replace("\r\n", "\n").replace("\r", "\n")


def validate_manifest(manifest: object, corpus_root: Path, strict: bool) -> set[str]:
    require(isinstance(manifest, dict), "manifest.json must be an object")
    manifest_keys = set(manifest)
    require(
        manifest_keys == MANIFEST_KEYS,
        f"manifest keys mismatch: {sorted(manifest_keys)}",
    )
    require(isinstance(manifest["chunking_version"], str) and bool(manifest["chunking_version"]), "manifest chunking_version")
    require(isinstance(manifest["source"], str), "manifest source must be a string")
    require(isinstance(manifest["files"], list), "manifest files must be an array")
    require(
        isinstance(manifest["chunk_manifest_sha256"], str) and bool(HEX64_RE.match(manifest["chunk_manifest_sha256"])),
        "manifest.json has invalid chunk_manifest_sha256 shape",
    )

    seen_files: set[str] = set()
    known_ids: set[str] = set()
    manifest_relpaths: set[str] = set()
    for fi, f in enumerate(manifest["files"]):
        at = f"manifest.files[{fi}]"
        require(isinstance(f, dict), f"{at} must be an object")
        require(set(f) == MANIFEST_FILE_KEYS, f"{at}: keys must be {sorted(MANIFEST_FILE_KEYS)}")
        relpath = f["relpath"]
        require(isinstance(relpath, str) and bool(relpath), f"{at}.relpath must be a non-empty string")
        require(relpath not in seen_files, f"{at}: duplicate relpath {relpath}")
        seen_files.add(relpath)
        manifest_relpaths.add(relpath)
        require(isinstance(f["sha256"], str) and bool(HEX64_RE.match(f["sha256"])), f"{at}.sha256 invalid")
        require(isinstance(f["chunks"], list), f"{at}.chunks must be an array")

        # Recompute source file sha256 when the corpus file is available.
        source_path = corpus_root.parent / relpath
        # relpaths are like corpus/ops-handbook/x.md while the repo stores them
        # under fixtures/corpus/...; resolve relative to fixtures root.
        if not source_path.exists():
            source_path = ROOT / "fixtures" / relpath
        if strict or source_path.exists():
            require(source_path.exists(), f"{at}: source file missing for {relpath}")
            raw_bytes = source_path.read_bytes()
            actual_sha = hashlib.sha256(raw_bytes).hexdigest()
            require(actual_sha == f["sha256"], f"{at}: file sha256 mismatch for {relpath}")
            norm_text = decode_normalized_text(raw_bytes)
            norm_bytes = norm_text.encode("utf-8")

        for ci, c in enumerate(f["chunks"]):
            cat = f"{at}.chunks[{ci}]"
            require(isinstance(c, dict), f"{cat} must be an object")
            require(
                set(c) == MANIFEST_CHUNK_KEYS,
                f"{cat}: keys must be {sorted(MANIFEST_CHUNK_KEYS)}, got {sorted(set(c))}",
            )
            require(isinstance(c["id"], str) and bool(CID_RE.match(c["id"])), f"{cat}.id invalid")
            require(
                isinstance(c["relpath"], str) and c["relpath"] == relpath,
                f"{cat}.relpath must equal enclosing file relpath",
            )
            require(
                is_int(c["index"]) and c["index"] == ci,
                f"{cat}.index must be contiguous from 0",
            )
            require(c["id"] == f"{relpath}#{ci}", f"{cat}.id must equal relpath#index")
            require(
                isinstance(c["content_sha8"], str) and bool(HEX8_RE.match(c["content_sha8"])),
                f"{cat}.content_sha8 invalid",
            )
            require(is_int(c["start_line"]) and c["start_line"] >= 1, f"{cat}.start_line invalid")
            require(is_int(c["end_line"]) and c["end_line"] >= c["start_line"], f"{cat}.end_line invalid")
            require(is_int(c["start_byte"]) and c["start_byte"] >= 0, f"{cat}.start_byte invalid")
            require(is_int(c["end_byte"]) and c["end_byte"] > c["start_byte"], f"{cat}.end_byte invalid")
            require(isinstance(c["heading_path"], str), f"{cat}.heading_path must be a string")
            require(c["id"] not in known_ids, f"{cat}: duplicate chunk id {c['id']}")
            known_ids.add(c["id"])

            if strict or source_path.exists():
                require(
                    c["end_byte"] <= len(norm_bytes),
                    f"{cat}: byte range exceeds normalized UTF-8 length",
                )
                content_bytes = norm_bytes[c["start_byte"]:c["end_byte"]]
                try:
                    content = content_bytes.decode("utf-8")
                except UnicodeDecodeError as exc:
                    raise ValueError(f"{cat}: byte range is not valid UTF-8: {exc}") from exc
                require(bool(content), f"{cat}: chunk content is empty")
                actual_sha8 = hashlib.sha256(content.encode("utf-8")).hexdigest()[:8]
                require(
                    actual_sha8 == c["content_sha8"],
                    f"{cat}: content_sha8 mismatch (manifest={c['content_sha8']} actual={actual_sha8})",
                )
                lines = norm_text.split("\n")
                if lines and lines[-1] == "" and norm_text.endswith("\n"):
                    lines = lines[:-1]
                require(c["end_line"] <= len(lines), f"{cat}: end_line exceeds file lines")

    # Recompute canonical chunk manifest hash.
    recomputed = hashlib.sha256(chunk_manifest_canonical_text(manifest["files"]).encode("utf-8")).hexdigest()
    require(
        recomputed == manifest["chunk_manifest_sha256"],
        f"chunk_manifest_sha256 mismatch: manifest={manifest['chunk_manifest_sha256']} recomputed={recomputed}",
    )

    if strict:
        actual_md = {
            "corpus/" + str(p.relative_to(corpus_root)).replace("\\", "/")
            for p in corpus_root.rglob("*.md")
            if p.is_file()
        }
        require(
            actual_md == manifest_relpaths,
            f"manifest files mismatch corpus: missing={sorted(actual_md - manifest_relpaths)}, extra={sorted(manifest_relpaths - actual_md)}",
        )
    return known_ids


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict-plan", action="store_true", help="require full 40-item plan fixtures + manifest.json")
    args = parser.parse_args()

    try:
        qa_schema = load_json(ROOT / "fixtures/schema/qa.schema.json")
        manifest_schema = load_json(ROOT / "fixtures/schema/manifest.schema.json")
        require(isinstance(qa_schema, dict) and qa_schema.get("type") == "object", "qa.schema.json must describe an object")
        require(
            isinstance(manifest_schema, dict) and "chunk_manifest_sha256" in manifest_schema.get("properties", {}),
            "manifest.schema.json is missing chunk_manifest_sha256",
        )
        chunk_schema = (
            manifest_schema.get("properties", {})
            .get("files", {})
            .get("items", {})
            .get("properties", {})
            .get("chunks", {})
            .get("items", {})
        )
        require(
            isinstance(chunk_schema, dict)
            and set(chunk_schema.get("required", [])) == MANIFEST_CHUNK_KEYS,
            "manifest.schema.json chunk required fields must match the manifest contract",
        )

        qa_path = ROOT / "fixtures/qa.jsonl" if args.strict_plan else ROOT / "fixtures/qa.smoke.jsonl"
        require(qa_path.exists(), f"missing QA fixture: {qa_path}")
        rows = load_qa_rows(qa_path)

        corpus_dir = ROOT / "fixtures/corpus"
        md_files = sorted(p for p in corpus_dir.rglob("*.md") if p.is_file())
        require(bool(md_files), "no markdown files under fixtures/corpus")

        manifest_path = ROOT / "fixtures/manifest.json"
        known_ids: set[str] = set()
        if manifest_path.exists():
            manifest = load_json(manifest_path)
            known_ids = validate_manifest(manifest, corpus_dir, strict=args.strict_plan)
        elif args.strict_plan:
            raise ValueError(f"missing manifest: {manifest_path}")

        if known_ids:
            for r in rows:
                missing = set(r["expect_citations"]) - known_ids
                require(not missing, f"question {r['id']} references unknown chunks: {sorted(missing)}")

        if args.strict_plan:
            dist = Counter(r["category"] for r in rows)
            expected = {"A": 16, "B": 8, "C": 8, "D": 8}
            require(
                len(rows) == 40 and dict(dist) == expected,
                f"full plan requires 40 items with A/B/C/D={expected}, got {dict(dist)}",
            )
            require(8 <= len(md_files) <= 12, f"full plan requires 8..12 markdown docs, got {len(md_files)}")
            total_chars = sum(len(p.read_text(encoding="utf-8")) for p in md_files)
            require(total_chars >= 28000, f"full plan corpus should be about 30k chars, got {total_chars}")

        print(
            f"OK: fixtures valid ({'strict-plan' if args.strict_plan else 'smoke'} mode); "
            f"{len(rows)} QA rows, {len(md_files)} markdown docs, manifest chunks={len(known_ids)}"
        )
        return 0
    except (ValueError, OSError, json.JSONDecodeError, KeyError, TypeError) as exc:
        print(f"FIXTURE VALIDATION FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
