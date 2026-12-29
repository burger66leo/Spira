#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# SDK and native compilers run sequentially under their declared profiles.
"$ROOT/Tools/Extensions/spira" --help > /dev/null
SDK_SCRATCH="$("$ROOT/dev" storage path sdk)"
SDK="$(swift build --package-path "$ROOT/Packages/SpiraExtensionKit" --scratch-path "$SDK_SCRATCH" --show-bin-path)"
REPORT="$ROOT/.build/window-runs/$(uuidgen)"
mkdir -p "$REPORT"
printf '%s\n' "$REPORT"
if [[ -d "$SDK/Modules" ]]; then
  link_inputs=( -I "$SDK/Modules" "$SDK/SpiraExtensionKit.build/"*.o )
else
  link_inputs=( -I "$SDK" "$SDK/libSpiraExtensionKit.a" )
fi
"$ROOT/dev" storage exec mac -- swiftc -O "${link_inputs[@]}" \
  "$ROOT/Spira/Domain/Actions/Windows/"*.swift \
  "$ROOT/Spira/Platform/Actions/Windows/NativeWindowAccess.swift" \
  "$ROOT/Spira/Platform/Actions/Windows/NativeWindowOperation.swift" \
  "$ROOT/Spira/Platform/Actions/Windows/NativeWindowHistory.swift" \
  "$ROOT/Spira/Platform/Actions/Windows/NativeWindowFullScreenTransition.swift" \
  "$ROOT/Spira/Platform/Actions/Windows/NativeWindowEngine.swift" \
  "$ROOT/Tools/WindowProbe/main.swift" \
  -o "$REPORT/window-probe" > "$REPORT/build.log" 2>&1
python3 - "$REPORT" <<'PY'
import os
from pathlib import Path
import signal
import subprocess
import sys
root = Path(sys.argv[1])
with (root / 'probe.log').open('w') as log:
    process = subprocess.Popen([str(root / 'window-probe'), '--report-dir', str(root)],
                               stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        status = process.wait(timeout=30)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGTERM)
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
        status = 1
        log.write('Owned probe timed out; process group terminated.\n')
(root / 'run-status.txt').write_text(str(status) + '\n')
print((root / 'probe.log').read_text())
sys.exit(0 if status == 0 else 1)
PY
