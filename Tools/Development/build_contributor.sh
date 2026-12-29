#!/bin/bash
# A standalone, Debug-only build. Keep the checked-in signing identity unchanged.
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${1:-}" in
  '') signing=(CODE_SIGNING_ALLOWED=NO);;
  --sign)
    identity="${SPIRA_SIGN_IDENTITY:-}"
    if [[ -z "$identity" ]]; then
      identity="$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}' | sort -u)"
    fi
    if ! [[ "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
      echo "Set SPIRA_SIGN_IDENTITY to one Apple Development certificate SHA-1 fingerprint." >&2
      exit 2
    fi
    signing=("CODE_SIGN_IDENTITY=$identity" CODE_SIGN_STYLE=Manual)
    ;;
  *) echo "Usage: $0 [--sign]" >&2; exit 2;;
esac
variant=unsigned
if [[ "${1:-}" == --sign ]]; then variant=signed; fi
derived="$PWD/.build/contributor/$variant"
sdk=(--package-path Packages/SpiraExtensionKit --scratch-path "$PWD/.build/contributor/sdk")
swift build "${sdk[@]}" --product spira
validator="$(swift build "${sdk[@]}" --show-bin-path)/spira"
xcodebuild -project Spira.xcodeproj -scheme Spira -configuration Debug \
  -destination 'generic/platform=macOS' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO -derivedDataPath "$derived" \
  -onlyUsePackageVersionsFromResolvedFile "${signing[@]}" "SPIRA_CONTRIBUTOR_CLI=$validator" \
  'OTHER_SWIFT_FLAGS=$(inherited) -DSPIRA_CONTRIBUTOR_BUILD' build
app="$derived/Build/Products/Debug/Spira.app"
test -x "$app/Contents/Helpers/spira"
test -x "$app/Contents/Helpers/SpiraSettings.app/Contents/MacOS/SpiraSettings"
# The SDK validator runs on the host. All embedded binaries target Apple silicon.
for binary in MacOS/Spira Helpers/spira Helpers/SpiraSettings.app/Contents/MacOS/SpiraSettings; do
  xcrun lipo "$app/Contents/$binary" -verify_arch arm64
done
if [[ "${1:-}" == --sign ]]; then
  codesign --verify --strict --deep "$app"
fi
echo "Contributor build: $app"
