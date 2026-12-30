#!/usr/bin/env bash
# Minimal runnable example: offline strict-replay question against the bundled fixtures.
# Usage: bash examples/ask_replay.sh ["your question"]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

QUESTION="${1:-常规版本的发布窗口是什么时间？}"
moon run --target native cmd/kb -- ask "$QUESTION"
