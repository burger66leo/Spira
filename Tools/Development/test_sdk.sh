#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRATCH="$("$ROOT/dev" storage path sdk)"
if (( $# > 1 )); then echo "Usage: $0 [--io-only]" >&2; exit 2; fi
set -- "${1:-}"
case "${1:-}" in
  "") set -- ;;
  --io-only) set -- --skip 'SpiraExtensionKitTests|PublicAuthorSDKTests' ;;
  *) echo "Usage: $0 [--io-only]" >&2; exit 2 ;;
esac
exec "$ROOT/dev" storage exec sdk -- python3 "$ROOT/Tools/Development/compiler_runtime.py" run --timeout 1200 -- swift test "$@" \
  --package-path "$ROOT/Packages/SpiraExtensionKit" --scratch-path "$SCRATCH"
