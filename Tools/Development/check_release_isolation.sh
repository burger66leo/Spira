#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ "${1:-}" != --guarded ]]; then
  DERIVED="$("$ROOT/dev" storage path mac)"
  exec "$ROOT/dev" storage exec mac -- bash "$0" --guarded "$DERIVED"
fi
DERIVED="$2"
xcodebuild -project "$ROOT/Spira.xcodeproj" -scheme Spira -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$DERIVED" build
mkdir -p "$ROOT/.build/release-isolation"
for PRODUCT in Spira SpiraSettings; do
  xcodebuild -project "$ROOT/Spira.xcodeproj" -target "$PRODUCT" -configuration Release \
    -showBuildSettings -json > "$ROOT/.build/release-isolation/$PRODUCT-release-build-settings.json"
done
python3 - "$ROOT/.build/release-isolation/Spira-release-build-settings.json" "$ROOT/.build/release-isolation/SpiraSettings-release-build-settings.json" <<'PYSETTINGS'
import json, sys
settings = {entry['target']: entry['buildSettings'] for path in sys.argv[1:] for entry in json.load(open(path))}
for target in ('Spira', 'SpiraSettings'):
    actual = settings[target]
    for key, value in {'ENABLE_TESTABILITY': 'NO', 'DEAD_CODE_STRIPPING': 'YES',
                       'COPY_PHASE_STRIP': 'YES', 'STRIP_INSTALLED_PRODUCT': 'YES',
                       'STRIP_STYLE': 'non-global', 'DEBUG_INFORMATION_FORMAT': 'dwarf-with-dsym'}.items():
        if actual.get(key) != value:
            raise SystemExit(f'{target}: unsafe Release setting {key}={actual.get(key)}')
    if {'DEBUG', 'SPIRA_CONTRIBUTOR_BUILD', 'CONFIGURATION_CONTROL_FIXTURE'} & set(actual.get('SWIFT_ACTIVE_COMPILATION_CONDITIONS', '').split()):
        raise SystemExit(f'{target}: development condition in Release')
print('Main and Settings helper Release build settings passed')
PYSETTINGS
swiftc -parse-as-library "$ROOT/Spira/Domain/Startup/RuntimeLaunchPolicy.swift" \
  "$ROOT/Spira/App/Startup/RuntimeEnvironment.swift" \
  "$ROOT/Tools/Development/ReleaseEnvironmentProbe.swift" -o "$ROOT/.build/release-isolation/release-environment-probe"
"$ROOT/.build/release-isolation/release-environment-probe" --developer-control
for PRODUCT in Spira SpiraSettings; do
  APP="$DERIVED/Build/Products/Release/$PRODUCT.app"
  BINARY="$APP/Contents/MacOS/$PRODUCT"
  diff -r "$ROOT/Spira/Resources/Extensions" "$APP/Contents/Resources/Extensions"
  if [[ "$PRODUCT" == Spira ]]; then
    diff -r "$ROOT/Spira/Resources/Extensions" "$APP/Contents/Helpers/SpiraSettings.app/Contents/Resources/Extensions"
  fi
  codesign --verify --deep --strict "$APP"
  nm "$BINARY" > "$ROOT/.build/release-isolation/$PRODUCT-release-symbols.txt"
  xcrun swift-demangle < "$ROOT/.build/release-isolation/$PRODUCT-release-symbols.txt" > "$ROOT/.build/release-isolation/$PRODUCT-release-demangled.txt"
  if rg '(Spira|SpiraSettings)\.(ConfigurationControlServer|ExtensionCatalogStore|ExtensionPackageService)(\.|[ >]|$)' "$ROOT/.build/release-isolation/$PRODUCT-release-demangled.txt"; then
    echo "External development services remain in $PRODUCT Release" >&2; exit 1
  fi
  xcrun dwarfdump --uuid "$BINARY" > "$ROOT/.build/release-isolation/$PRODUCT-binary-uuids.txt"
  xcrun dwarfdump --uuid "$DERIVED/Build/Products/Release/$PRODUCT.app.dSYM" > "$ROOT/.build/release-isolation/$PRODUCT-dsym-uuids.txt"
  python3 - "$ROOT/.build/release-isolation/$PRODUCT-binary-uuids.txt" "$ROOT/.build/release-isolation/$PRODUCT-dsym-uuids.txt" <<'PYUUID'
import re, sys
uuids = [set(re.findall(r'UUID: ([A-Fa-f0-9-]+) \(([^)]+)\)', open(path).read())) for path in sys.argv[1:]]
if not uuids[0] or uuids[0] != uuids[1]:
    raise SystemExit('Release dSYM does not match executable architectures/UUIDs')
PYUUID
done
python3 "$ROOT/Tools/Release/free_client.py" "$DERIVED/Build/Products/Release/Spira.app"
echo 'Release protection, signatures, dSYMs and commercial resource isolation passed'
