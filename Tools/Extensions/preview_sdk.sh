#!/bin/zsh
# Build a Foundation-only module for direct swiftc preview runners.
set -euo pipefail
cd "$(dirname "$0")/../.."
cache=${SPIRA_PREVIEW_CACHE:?Preview storage owner is required}
sdk=${SPIRA_PREVIEW_SDK:?Preview SDK storage owner is required}
mkdir -p "$sdk"
if python3 Tools/SettingsPreview/build_receipt.py verify "$sdk" --recipe sdk >/dev/null 2>&1; then
  print 'Reusing verified Preview SDK'
  exit 0
fi
python3 Tools/SettingsPreview/build_receipt.py prepare "$sdk" --recipe sdk
compile() { python3 Tools/Development/compiler_runtime.py run --timeout 1200 -- "$@"; }
compile swiftc -module-cache-path "$cache/ModuleCache" -emit-library -emit-module -parse-as-library -module-name SpiraExtensionKit \
  Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/*.swift \
  -emit-module-path "$sdk"/SpiraExtensionKit.swiftmodule \
  -o "$sdk"/libSpiraExtensionKit.dylib

for module in SpiraExtensionIO; do
  compile swiftc -module-cache-path "$cache/ModuleCache" -emit-library -emit-module -parse-as-library -module-name "$module" \
    Packages/SpiraExtensionKit/Sources/"$module"/*.swift \
    -I "$sdk" -L "$sdk" -lSpiraExtensionKit \
    -emit-module-path "$sdk"/"$module".swiftmodule \
    -o "$sdk"/lib"$module".dylib
done

python3 Tools/SettingsPreview/build_receipt.py record "$sdk" --recipe sdk
