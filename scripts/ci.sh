#!/usr/bin/env bash
# Local CI parity script. Runs only checks that are meaningful for the current milestone.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PY_BIN="${PYTHON_BIN:-}"
if [[ -z "$PY_BIN" ]]; then
  if command -v python3 >/dev/null 2>&1; then PY_BIN="python3"; else PY_BIN="python"; fi
fi

command -v moon >/dev/null 2>&1 || {
  echo "ERROR: MoonBit 'moon' command not found on PATH." >&2
  exit 1
}

"$PY_BIN" tools/validate_fixtures.py
bash -n scripts/demo.sh scripts/ci.sh

moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js

echo "CI checks passed."
