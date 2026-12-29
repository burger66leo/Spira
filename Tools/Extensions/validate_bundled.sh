#!/bin/bash
# Use the product SDK validator; keep Xcode and file-authoring field rules identical.
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
validator="$root/Tools/Extensions/spira"
if [[ -n "${SPIRA_CONTRIBUTOR_CLI:-}" ]]; then
    [[ "$CONFIGURATION" == Debug ]] || { echo "Contributor validation requires Debug" >&2; exit 1; }
    validator="$SPIRA_CONTRIBUTOR_CLI"
fi
for package in windows values resolve shortcuts raycast caldays finder starter safari affinity codex; do
    "$validator" extension validate "$root/Spira/Resources/Extensions/$package" --json
done

python3 "$root/Tools/Extensions/sync_action_schema.py" --check --cli "$validator"
