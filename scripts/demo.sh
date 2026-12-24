#!/usr/bin/env bash
# Skeleton-stage demo: validates fixtures and shows the planned CLI surface.
# It intentionally does NOT claim W1/W2 functionality is implemented.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PY_BIN="${PYTHON_BIN:-}"
if [[ -z "$PY_BIN" ]]; then
  if command -v python3 >/dev/null 2>&1; then PY_BIN="python3"; else PY_BIN="python"; fi
fi

echo "== kb-qa skeleton demo (pre-W0/W1) =="
"$PY_BIN" tools/validate_fixtures.py

if ! command -v moon >/dev/null 2>&1; then
  echo "NOTE: 'moon' is not on PATH; skipped CLI smoke run. Fixture validation passed."
  echo "Install MoonBit and re-run to execute: moon run --target native cmd/kb"
  exit 0
fi

echo "== CLI entrypoint smoke =="
moon run --target native cmd/kb
echo "Full ask/eval replay demo becomes available after W2; see docs/development-plan-v2.md."
