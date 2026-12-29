#!/bin/zsh
set -euo pipefail
case ${1:-} in
  --build-only|--open) ;;
  --capture-dir)
    if [[ $# -lt 2 || -z $2 || $2 == --* ]]; then
      print -u2 'Usage: run.sh --capture-dir DIRECTORY [--all] [--light|--dark]'
      exit 2
    fi ;;
  ''|--help|-h)
    print 'Optional tool: run.sh --build-only | --open [OPTIONS] | --capture-dir DIRECTORY [--all] [OPTIONS]'
    print 'Use Xcode Canvas for everyday UI work. No mode means no build or launch.'
    exit 0 ;;
  *) print -u2 'Choose --build-only, --open, or --capture-dir DIRECTORY.'; exit 2 ;;
esac
cd "$(dirname "$0")/../.."
if [[ ${1:-} == --open && -z ${UI_VISUAL_RUNTIME:-} ]]; then
  shift
  view_args=("${(@)argv:#--reuse-build}")
  build_args=()
  if ! (( ${argv[(Ie)--reuse-build]} )); then build_args=(--build); fi
  exec python3 Tools/UIVisual/run.py view "${build_args[@]}" -- "${view_args[@]}"
fi
if [[ ${1:-} == --capture-dir && -z ${UI_VISUAL_RUNTIME:-} ]]; then
  capture_output=$2
  if [[ $capture_output != /* ]]; then capture_output="$PWD/$capture_output"; fi
  shift 2
  capture_args=("${(@)argv:#--reuse-build}")
  build_args=()
  if ! (( ${argv[(Ie)--reuse-build]} )); then build_args=(--build); fi
  exec python3 Tools/UIVisual/run.py capture "${build_args[@]}" --output "$capture_output" -- "${capture_args[@]}"
fi
run_preview() {
preview_cache=${SPIRA_PREVIEW_CACHE:?Preview storage owner is required}
preview_sdk="$preview_cache/sdk"
compile() { python3 Tools/Development/compiler_runtime.py run --timeout 1200 -- "$@"; }
preview_name=SpiraSettingsPreview
preview_bundle_id=tw.com.prizm.spira.settings-preview
if (( ${argv[(Ie)--edge-only]} )); then
  preview_name=SpiraEdgePreview
  preview_bundle_id=tw.com.prizm.spira.edge-preview
fi
preview_app="$preview_cache/apps/${preview_name}.app"
if [[ ${SPIRA_PREVIEW_BATCH:-0} == 1 ]]; then
  if [[ ${1:-} == --open ]]; then
    print -u2 'SPIRA_PREVIEW_BATCH is reserved for builds and batch captures.'
    exit 2
  fi
  preview_app="$preview_cache/apps-batch/${preview_name}.app"
  preview_bundle_id="${preview_bundle_id}.batch"
fi
if (( ${argv[(Ie)--reuse-build]} )); then
  if [[ ${1:-} == --build-only ]]; then
    print -u2 -- '--reuse-build requires --open or --capture-dir.'
    exit 2
  fi
  python3 Tools/SettingsPreview/build_receipt.py verify "$preview_app"
  argv=("${(@)argv:#--reuse-build}")
  if [[ ${1:-} == --capture-dir ]]; then
    python3 Tools/SettingsPreview/collect.py --validate "$2"
    "$preview_app/Contents/MacOS/$preview_name" "$@"
    return
  fi
  exec "$preview_app/Contents/MacOS/$preview_name" "$@"
fi
if [[ $preview_name == SpiraSettingsPreview && ${1:-} == --build-only ]] &&
   python3 Tools/SettingsPreview/build_receipt.py verify "$preview_app" >/dev/null 2>&1; then
  print 'Reusing verified SettingsPreview'
  exit 0
fi
mkdir -p "$preview_app/Contents/MacOS"
python3 Tools/SettingsPreview/build_receipt.py prepare "$preview_app"
# Compile the project-declared graph; the same inputs own its freshness receipt.
python3 Tools/SettingsPreview/validate_architecture.py
zsh Tools/Extensions/preview_sdk.sh
preview_recipe=settings
if (( ${argv[(Ie)--edge-only]} )); then preview_recipe=edge; fi
sources=("${(@f)$(python3 Tools/SettingsPreview/build_receipt.py sources --recipe "$preview_recipe")}")
if [[ $preview_recipe == edge ]]; then
  compile swiftc -module-cache-path "$preview_cache/ModuleCache" -D DEBUG -D EDGE_PREVIEW -import-objc-header Spira/UI/Feedback/Backdrop/FocusBlurTypes.h \
    -I "$preview_sdk" -L "$preview_sdk" -lSpiraExtensionKit -lSpiraExtensionIO \
    -Xlinker -rpath -Xlinker "$preview_sdk" -o "$preview_app/Contents/MacOS/$preview_name" "${sources[@]}"
else
  output_map=$(python3 Tools/SettingsPreview/incremental.py "$preview_app")
  compile swiftc -module-cache-path "$preview_cache/ModuleCache" -D DEBUG -import-objc-header Spira/UI/Feedback/Backdrop/FocusBlurTypes.h \
    -incremental -enable-batch-mode -enable-incremental-file-hashing -j 4 -output-file-map "$output_map" \
    -I "$preview_sdk" -L "$preview_sdk" -lSpiraExtensionKit -lSpiraExtensionIO \
    -Xlinker -rpath -Xlinker "$preview_sdk" -o "$preview_app/Contents/MacOS/$preview_name" "${sources[@]}"
fi
cat > "$preview_app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${preview_bundle_id}</string>
<key>CFBundleName</key><string>Spira Settings Preview</string>
<key>CFBundleExecutable</key><string>${preview_name}</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
</dict></plist>
PLIST
Tools/Localization/compile_catalogs.sh "$preview_app/Contents/Resources"
if ! (( ${argv[(Ie)--edge-only]} )); then
  # SwiftUI's production stitchable library also belongs to the isolated Preview.
  compile xcrun -sdk macosx metal -c Spira/UI/Onboarding/OnboardingAtmosphere.metal \
    -o "${preview_app:h}/OnboardingAtmosphere.air"
  compile xcrun -sdk macosx metallib "${preview_app:h}/OnboardingAtmosphere.air" \
    -o "$preview_app/Contents/Resources/default.metallib"
fi
ditto Spira/Resources/Extensions "$preview_app/Contents/Resources"/Extensions
cp Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/CalDays/caldays.json "$preview_app/Contents/Resources"/caldays.json
cp Spira/Resources/Onboarding/OnboardingHero.png "$preview_app/Contents/Resources"/OnboardingHero.png
cp Spira/Resources/Models/MagicTrackpad.usdc "$preview_app/Contents/Resources"/MagicTrackpad.usdc
python3 Tools/SettingsPreview/build_receipt.py record "$preview_app"
if [[ ${1:-} == "--build-only" ]]; then exit 0; fi
if [[ ${1:-} == --capture-dir ]]; then
  python3 Tools/SettingsPreview/collect.py --validate "$2"
  "$preview_app/Contents/MacOS/$preview_name" "$@"
  return
fi
exec "$preview_app/Contents/MacOS/$preview_name" "$@"
}
exec python3 Tools/SettingsPreview/owner.py zsh -e -u -o pipefail -c "$functions[run_preview]" -- "$@"
