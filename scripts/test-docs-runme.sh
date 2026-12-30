#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="validate"
DOCS_DIR="$ROOT/docs"
EXTRA_TAG=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --mode=*) MODE="${1#*=}" ;;
    --mode) MODE="${2:?--mode requires a value}"; shift ;;
    --docs-dir=*) DOCS_DIR="${1#*=}" ;;
    --docs-dir) DOCS_DIR="${2:?--docs-dir requires a value}"; shift ;;
    --tag=*) EXTRA_TAG="${1#*=}" ;;
    --tag) EXTRA_TAG="${2:?--tag requires a value}"; shift ;;
    -h|--help)
      echo "Usage: test-docs-runme.sh [--mode=validate|ci|sysext|gpu] [--docs-dir <dir>] [--tag <tag>]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
  shift
done

DOCS_DIR="$(cd "$DOCS_DIR" && pwd)"
export REPO_ROOT="$ROOT"

run_validate() {
  python3 "$ROOT/scripts/build-docs.py" --docs-dir "$DOCS_DIR" --check
  if command -v runme >/dev/null 2>&1; then
    echo "=== Runme cell discovery ($DOCS_DIR) ==="
    (cd "$DOCS_DIR" && runme list --json) | python3 -c '
import json, sys
raw = sys.stdin.read().strip()
if not raw:
    print("WARN: runme list returned empty output", file=sys.stderr)
    sys.exit(1)
cells = json.loads(raw)
names = [c.get("name", "") for c in cells]
print(f"Runme discovered {len(cells)} cells ({len([n for n in names if n])} named).")
'
  else
    echo "NOTE: runme not installed; static docs validation passed (install via: brew install runme)."
  fi
}

require_runme() {
  if ! command -v runme >/dev/null 2>&1; then
    echo "ERROR: runme is required for --mode=${MODE} (install via: brew install runme)" >&2
    exit 1
  fi
}

case "$MODE" in
  validate)
    run_validate
    ;;
  ci)
    run_validate
    require_runme
    echo "=== Running Runme CI checks (tag=ci) ==="
    (cd "$DOCS_DIR" && runme run --all --tag=ci --skip-prompts)
    ;;
  sysext)
    require_runme
    TAG="${EXTRA_TAG:-sysext-smoke}"
    echo "=== Running Runme sysext smoke checks (tag=${TAG}) ==="
    (cd "$DOCS_DIR" && runme run --all --tag="$TAG" --skip-prompts)
    ;;
  gpu)
    require_runme
    TAG="${EXTRA_TAG:-gpu-smoke}"
    echo "=== Running Runme GPU workload smoke checks (tag=${TAG}) ==="
    (cd "$DOCS_DIR" && runme run --all --tag="$TAG" --skip-prompts)
    ;;
  *)
    echo "ERROR: Invalid mode '$MODE' (expected validate, ci, sysext, or gpu)" >&2
    exit 2
    ;;
esac
