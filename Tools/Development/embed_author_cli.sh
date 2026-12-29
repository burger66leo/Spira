#!/bin/bash
set -euo pipefail
# All bytes are copied before Xcode signs the containing App. Never patch an installed App.
: "${TARGET_BUILD_DIR:?}" "${CONTENTS_FOLDER_PATH:?}" "${BUILT_PRODUCTS_DIR:?}" "${SRCROOT:?}"
test -f "$BUILT_PRODUCTS_DIR/spira"
DESTINATION="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
# Replace the owned resource directory so removed schemas cannot survive an incremental update.
rm -rf "$DESTINATION/Resources/CLI"
mkdir -p "$DESTINATION/Helpers" "$DESTINATION/Resources/CLI/Schemas"
/usr/bin/ditto "$BUILT_PRODUCTS_DIR/spira" "$DESTINATION/Helpers/spira"
# The source author SDK is MIT; ship its license with the executable.
/usr/bin/ditto "$SRCROOT/Packages/SpiraExtensionKit/LICENSE" "$DESTINATION/Resources/CLI/LICENSE"
for schema in extension-manifest extension-gesture extension-package; do
  /usr/bin/ditto "$SRCROOT/Schemas/$schema.schema.json" "$DESTINATION/Resources/CLI/Schemas/$schema.schema.json"
done
