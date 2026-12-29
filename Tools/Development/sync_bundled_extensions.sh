#!/bin/bash
set -euo pipefail
# Xcode's folder copy merges incremental output. Replace the owned generated catalog
# so removed presets cannot survive a build or invalidate an embedded helper signature.
SOURCE="$SRCROOT/Spira/Resources/Extensions"
DESTINATION="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/Extensions"
test -d "$SOURCE"
test -n "$TARGET_BUILD_DIR"
test -n "$UNLOCALIZED_RESOURCES_FOLDER_PATH"
rm -rf "$DESTINATION"
ditto "$SOURCE" "$DESTINATION"
# The App and Settings helper ship under the same terms.
for notice in LICENSE NOTICES.md; do
  ditto "$SRCROOT/$notice" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/$notice"
done
