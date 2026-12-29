#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export AGENT_STATUS_TOOL=codex
# macOS blocks downloaded scripts that are run directly, so python3 runs this one.
exec python3 "${SCRIPT_DIR}/../hooks/agent-status-hook.py" "$@"
