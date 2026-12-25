#!/usr/bin/env bash
# Offline demo: validates fixtures, asks a replayed question, checks cassettes and runs eval.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PY_BIN="${PYTHON_BIN:-}"
if [[ -z "$PY_BIN" ]]; then
  if command -v python3 >/dev/null 2>&1; then PY_BIN="python3"; else PY_BIN="python"; fi
fi

echo "== kb-qa offline demo =="
"$PY_BIN" tools/validate_fixtures.py --strict-plan

if ! command -v moon >/dev/null 2>&1; then
  echo "NOTE: 'moon' is not on PATH; skipped CLI demo. Fixture validation passed."
  echo "Install MoonBit and re-run: moon run --target native cmd/kb -- eval"
  exit 0
fi

echo "== CLI help =="
moon run --target native cmd/kb -- --help

echo "== ask (strict replay, no network/key) =="
moon run --target native cmd/kb -- ask "常规版本的发布窗口是什么时间？"

echo "== verify cassettes =="
moon run --target native cmd/kb -- verify-cassette --check-retrieval

echo "== strict replay summary =="
moon run --target native cmd/kb -- replay

echo "== eval (drift check + replay + B0/B1/B2 ablations) =="
moon run --target native cmd/kb -- eval

echo "Demo complete. Reports: reports/eval.json and reports/eval.md"
