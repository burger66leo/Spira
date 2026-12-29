#!/bin/zsh
set -euo pipefail
if [[ $# -eq 0 || ${1:-} == --help || ${1:-} == -h ]]; then
  print 'Optional tool: run.sh --build-only | --capture-dir DIRECTORY | OUTPUT_DIRECTORY [--dark]'
  print 'No arguments means no build or temporary panels.'
  print 'Shared target ring defaults to native frames. Direct --capture-dir keeps bitmap diagnostics; material may be incomplete.'
  exit 0
fi
cd "$(dirname "$0")/../.."
if [[ ${1:-} != --build-only ]]; then
  if [[ ${1:-} == --capture-dir ]]; then
    if [[ $# -lt 2 || -z $2 || $2 == --* ]]; then
      print -u2 'Ring capture requires an output directory.'; exit 2
    fi
    capture_output=$2
    shift 2
  elif [[ ${1:-} != --* ]]; then
    capture_output=$1
    shift
    argv=(--native "$@")
  else
    print -u2 'Choose --build-only, --capture-dir DIRECTORY, or OUTPUT_DIRECTORY.'; exit 2
  fi
  if [[ $capture_output != /* ]]; then capture_output="$PWD/$capture_output"; fi
  if [[ -z ${UI_VISUAL_RUNTIME:-} ]]; then
    if ! (( ${argv[(Ie)--native]} )); then argv=(--bitmap "$@"); fi
    capture_args=("${(@)argv:#--reuse-build}")
    build_args=()
    if ! (( ${argv[(Ie)--reuse-build]} )); then build_args=(--build); fi
    exec python3 Tools/UIVisual/run.py capture --target ring "${build_args[@]}" --output "$capture_output" -- "${capture_args[@]}"
  fi
  python3 Tools/SettingsPreview/collect.py --validate "$capture_output"
fi
run_preview() {
preview_cache=${SPIRA_PREVIEW_CACHE:?Preview storage owner is required}
preview_sdk="$preview_cache/sdk"
preview_app="$preview_cache/apps/SpiraRingPreview.app"
compile() { python3 Tools/Development/compiler_runtime.py run --timeout 1200 -- "$@"; }
capture_output=${SPIRA_PREVIEW_CAPTURE_OUTPUT:-}
if ! (( ${argv[(Ie)--reuse-build]} )); then
mkdir -p "$preview_app/Contents/MacOS"
python3 Tools/SettingsPreview/build_receipt.py prepare "$preview_app"
zsh Tools/Extensions/preview_sdk.sh
sources=("${(@f)$(python3 Tools/SettingsPreview/build_receipt.py sources --recipe ring)}")
compile swiftc -module-cache-path "$preview_cache/ModuleCache" -D DEBUG -D RING_PREVIEW -import-objc-header Spira/UI/Feedback/Backdrop/FocusBlurTypes.h \
  -o "$preview_app/Contents/MacOS/SpiraRingPreview" -I "$preview_sdk" -L "$preview_sdk" \
  -lSpiraExtensionKit -lSpiraExtensionIO -Xlinker -rpath -Xlinker "$preview_sdk" "${sources[@]}"
cat > "$preview_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>tw.com.prizm.spira.ring-preview</string>
<key>CFBundleExecutable</key><string>SpiraRingPreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
</dict></plist>
PLIST
Tools/Localization/compile_catalogs.sh "$preview_app/Contents/Resources"
ditto Spira/Resources/Extensions "$preview_app/Contents/Resources"/Extensions
python3 Tools/SettingsPreview/build_receipt.py record "$preview_app"
fi
if [[ "${1:-}" == "--build-only" ]]; then
  exit 0
fi
python3 Tools/SettingsPreview/build_receipt.py verify "$preview_app"
argv=("${(@)argv:#--reuse-build}")
if (( ${argv[(Ie)--bitmap]} )); then
  argv=("${(@)argv:#--bitmap}")
  argv=("${(@)argv:#--native}")
  "$preview_app/Contents/MacOS/SpiraRingPreview" --capture-dir "$capture_output" "$@"
else
  argv=("${(@)argv:#--native}")
  "$preview_app/Contents/MacOS/SpiraRingPreview" "$capture_output" "$@"
fi

}
export SPIRA_PREVIEW_CAPTURE_OUTPUT=${capture_output:-}
exec python3 Tools/SettingsPreview/owner.py zsh -e -u -o pipefail -c "$functions[run_preview]" -- "$@"
