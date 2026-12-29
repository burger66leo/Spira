#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/../.."
output=${1:?Usage: compile_catalogs.sh bundle-resource-directory}
mkdir -p "$output"
for catalog in Spira/Resources/Localization/*.xcstrings; do
  xcrun xcstringstool compile "$catalog" --output-directory "$output"
done
