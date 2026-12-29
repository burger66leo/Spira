#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
"$ROOT/dev" check core-boundary
DERIVED="$("$ROOT/dev" storage path mac)"
exec "$ROOT/dev" storage exec mac -- python3 "$ROOT/Tools/Development/build_mac.py" --derived-data "$DERIVED"
