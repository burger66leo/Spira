# Magic Trackpad asset

`Source/magicTrackPad.blend` is the authoritative editable model. Both this file
and the archived revision use Blender's relative directory (`//`) in place of a
local home directory. Check decompressed data for machine-specific paths before
publishing future edits. `asset.json` tracks the sanitized files. The original
download receipt records the import before this change.

## Distribution

The public source includes the [runtime USDC](../../Spira/Resources/Models/MagicTrackpad.usdc).
Builds require no Blender installation or authoring files. The preparation steps below
apply only to the private repository. Keep `Source/`, `Exports/` and inspection
receipts there. The runtime geometry and materials remain accessible in the App.

## Asset metadata

`asset.json` and `export-inspection.json` retain source/export checksums, dimensions,
inspection results and validation receipts. They are asset metadata, not application
configuration. Use a Blender version that reads the source format; the recorded tool is
Blender 5.2. Historical render receipts do not establish the current app's appearance.

## Source and runtime ownership

- Commit the `.blend` source and this receipt in private Git; the current asset
  is small enough that Git LFS is unnecessary. Reassess if large textures arrive.
- Blender backup files and temporary exports under `Staging/` are ignored.
- Keep editable source outside `Spira/`; `project.yml` recursively includes that
  directory in the application target. Do not bundle `.blend` files.
- The current runtime artifact is `Spira/Resources/Models/MagicTrackpad.usdc`,
  prepared from the corrected user export retained in `Exports/`.
  `Tools/Trackpad/prepare_runtime.py` removes authoring cameras/lights while
  preserving the exported geometry and materials. Run it with Blender 5.2.
- The runtime copy has no external asset dependencies, so USDC can be used directly.
  The raw export includes an environment texture retained under `Exports/textures/`.
  If later exports add external textures, package them in USDZ or bundle and
  validate all dependencies. Keep checksums and validation status in `asset.json`.
- USD metadata is Z-up, meters. RealityKit imports it with Y-up visual bounds of
  approximately 160 × 10.22 × 114.9 mm. Do not rotate it a second time.
- Recheck touch-surface calibration, supported OS behavior and product lighting in
  the current Settings renderer when changing the asset.

## Export contract

1. Use a Blender version that can read the supplied format, with factory startup
   and automatic script execution disabled. Inspect a working copy; keep the
   authoritative source unchanged unless intentionally editing the model.
2. Inspect evaluated meshes, materials, dimensions, transforms, and external
   texture dependencies. Pack missing dependencies into the repository source or
   store them beside it. Resolve missing textures before accepting the export.
3. Export the device geometry only; runtime owns camera, lighting, selection,
   and motion. Evaluate required modifiers. Use USD-compatible PBR materials;
   bake unsupported procedural shaders when necessary.
4. Normalize the exported geometry to meters, Y-up, with the touch surface in
   the X/Z plane. +X points right and -Z points toward the top edge of the UI.
   Center the touch surface on X/Z. Document any source-to-export correction.
5. Record the actual usable surface width/depth and its Y elevation; do not use
   the outer chassis bounds as the gesture surface. Surface calibration is a
   separate typed presentation contract in the Settings renderer.
6. Use self-contained USDC when there are no external dependencies; otherwise
   package all textures in USDZ. Validate the export in the app's RealityKit
   renderer, including dark/light appearance, edge directions, silhouette,
   materials, and minimum window size. Blender rendering alone is insufficient.
7. Update `asset.json` with inspected values, exporter version/settings, current
   source checksum, exported artifact checksum, and validation status.

The running Settings renderer and its lifecycle are documented in
[the trackpad architecture](../../docs/reference/TRACKPAD_3D_ARCHITECTURE.md).
Keep the editable source, exports and inspection receipts when cleaning developer caches.
