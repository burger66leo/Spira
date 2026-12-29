#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DERIVED="$("$ROOT/dev" storage path mac)"
RUN="$ROOT/.build/settings-helper-runs/$(uuidgen | tr '[:upper:]' '[:lower:]')"
mkdir -p "$(dirname "$RUN")"
BUILD_LOG="$RUN-build.log"
echo "Full Settings evidence: $RUN"
"$ROOT/dev" check test-sdk-public >"$RUN-sdk.log" 2>&1
SDK_REPORT="$(python3 - "$RUN-sdk.log" <<'PY2'
from pathlib import Path
import sys
lines=Path(sys.argv[1]).read_text().splitlines()
print(next(line.rsplit('passed: ',1)[1] for line in reversed(lines) if line.startswith('Public SDK export, CLI, source consumer and ')))
PY2
)"
"$ROOT/dev" build mac
"$ROOT/dev" storage exec mac -- xcodebuild \
  -project "$ROOT/Spira.xcodeproj" -scheme 'Spira Settings Integration' -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DERIVED" build >"$BUILD_LOG" 2>&1 || {
    python3 - "$BUILD_LOG" <<'PY'
import sys
from pathlib import Path
for line in Path(sys.argv[1]).read_text().splitlines():
    if 'error:' in line or '** BUILD FAILED **' in line:
        print(line)
PY
    exit 1
  }
python3 "$ROOT/Tools/SettingsIsolation/run_full_settings.py" \
  --host "$DERIVED/Build/Products/Release/SpiraSettingsIntegrationHost.app" \
  --cli-app "$DERIVED/Build/Products/Debug/Spira.app" --author-packages "$SDK_REPORT" --evidence "$RUN"
mv "$BUILD_LOG" "$RUN/build.log"
mv "$RUN-sdk.log" "$RUN/sdk.log"
