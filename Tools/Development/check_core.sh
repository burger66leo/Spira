#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CORE_OUTPUT="$("$ROOT/dev" storage path sdk)/core-boundary"
exec "$ROOT/dev" storage exec sdk -- python3 "$ROOT/Tools/Development/core_boundary.py" --output "$CORE_OUTPUT"
