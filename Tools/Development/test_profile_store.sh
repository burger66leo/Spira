#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RUN_ID="$(uuidgen | tr '[:upper:]' '[:lower:]')"
REPORT_DIR="$ROOT/.build/profile-store-runs/$RUN_ID"
mkdir -p "$REPORT_DIR"
printf 'ConfigurationStore diagnostic evidence: %s\n' "$REPORT_DIR"
trap 'PROBE_STATUS=$?; printf "failed (exit %s)\n" "$PROBE_STATUS" > "$REPORT_DIR/run-status.txt"' ERR
DERIVED="$("$ROOT/dev" storage path mac)"
export TEST_RUNNER_SPIRA_PROFILESTORE_PROBE_DIR="$REPORT_DIR"
"$ROOT/dev" storage exec mac -- xcodebuild \
  -project "$ROOT/Spira.xcodeproj" -scheme Spira -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DERIVED" \
  -only-testing:SpiraTests/ProfileStoreDiagnosticsTests test 2>&1 | tee "$REPORT_DIR/native-tests.log"
python3 - "$REPORT_DIR" <<'PY'
import json,sys
from pathlib import Path
root=Path(sys.argv[1]); result=json.loads((root/'profile-store.json').read_text())
assert result['writes']==200 and result['reads']==5000
assert result['readsDuringWriteBurst']>0
assert result['executionEnvironment']=='unhosted-xctest'
assert result['buildConfiguration']=='Debug'
for group in ['writer','reader','readerDuringWriteBurst']:
    values=result[group]
    assert 0<=values['meanMilliseconds']<=values['maxMilliseconds']
    assert 0<=values['p95Milliseconds']<=values['maxMilliseconds']
print(json.dumps({key:result[key] for key in ['writer','readerDuringWriteBurst','readsDuringWriteBurst','beforeBytes','peakDuringWritesBytes','afterBytes']},indent=2))
PY
printf 'passed\n' > "$REPORT_DIR/run-status.txt"
