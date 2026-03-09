#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-diff}"
REPO_DIR="$2"
PROMPT_FILE="$3"

if [[ "$PROMPT_FILE" != /* ]]; then
  PROMPT_FILE="$(cd "$(dirname "$PROMPT_FILE")" 2>/dev/null && pwd)/$(basename "$PROMPT_FILE")"
fi

if ! command -v claude &>/dev/null; then
  echo "ERROR: claude CLI not found"
  exit 1
fi
if [[ ! -f "$PROMPT_FILE" ]]; then
  echo "ERROR: Prompt file not found: $PROMPT_FILE"
  exit 1
fi
if [[ ! -d "$REPO_DIR" ]]; then
  echo "ERROR: Repo dir not found: $REPO_DIR"
  exit 1
fi

cd "$REPO_DIR"

CONTENT=$(git diff HEAD~1 2>/dev/null || true)
if [[ -z "$CONTENT" ]]; then
  echo "No changes to validate"
  exit 0
fi

echo "Running validation..."
RESULT=$(printf '%s\n\n---\nCHANGED CODE:\n%s' "$(cat "$PROMPT_FILE")" "$CONTENT" | claude 2>&1)
echo "$RESULT"

if echo "$RESULT" | grep -qi "stop deployment"; then
  echo "VALIDATION FAILED"
  exit 1
fi

echo "VALIDATION PASSED"
exit 0
