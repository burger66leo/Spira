# Source and asset notices

Copyright © 2026 Spira contributors.

Spira’s original application code, Settings helper, gesture engine, UI, tests
and project tooling are licensed under the [GNU General Public License, version 3
only](LICENSE) (SPDX `GPL-3.0-only`). The exceptions below retain their own terms.
Spira comes without warranty. See the license for details.

| Component | Origin and terms |
| --- | --- |
| Author SDK, author CLI, official SDK examples | [Spira Extension Kit MIT license](Packages/SpiraExtensionKit/LICENSE). Keep individual package notices with their files. |
| Window geometry and Stage Manager handling | [Rectangle v2.0.3 attribution, revision, files and MIT terms](Spira/Resources/Licenses/Rectangle.txt). See [window geometry](Spira/Domain/Actions/Windows/WindowGeometry.swift). |
| Three-finger drag release | Inspired by 3FDragUnstuck. [MIT notice](Spira/Resources/Licenses/3FDragUnstuck.txt). |
| Software updates | Sparkle 2.10.0, pinned in [Package.resolved](Spira.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved). [Sparkle and bundled dependency notices](Spira/Resources/Licenses/Sparkle.txt) come from that revision. Refresh them when updating. |
| Distribution tooling | [Vendored create-dmg MIT license](Tools/Release/vendor/create-dmg/LICENSE). |
| Raycast companion | The [companion code](Extensions/RaycastCompanion/package.json) uses MIT. The icon is covered separately below. |
| Apple frameworks | macOS supplies MultitouchSupport at runtime. The repository contains a [local contact layout](Spira/Platform/Hardware/MultitouchTypes.h). No Apple framework binary is included in source. Review private API compatibility and the origin of the declarations before distribution. |

## Bundled packages

Each package in [the bundled catalog](Spira/Resources/Extensions) has an MIT
manifest and its own LICENSE file. Preserve the notice in the package you use.
Historical fixtures preserve the metadata delivered with earlier releases.

## Artwork, recordings and brand

The [runtime trackpad model](Spira/Resources/Models/MagicTrackpad.usdc) ships
with the App and public source. Blender files and original exports stay private.
Spira reserves rights to this artwork, the [App icon](Spira/Resources/AppIcon.icon),
[onboarding image](Spira/Resources/Onboarding/OnboardingHero.png),
[companion icon](Extensions/RaycastCompanion/assets/extension-icon.png) and
[demo recordings](docs/media). The project’s software licenses do not grant a
separate license to reuse these assets or the Spira and PRIZM brands. Third-party
marks belong to their respective owners.

The README preview combines excerpts from Leo’s Command Dial, volume and window
placement recordings.
The full clips are compressed copies of the original silent website videos.
The editable Affinity design file stays private. Xcode builds the icons directly
from the included Icon Composer document and SVG layers.

Identify unofficial builds clearly. Use distinct names and artwork for distribution
and avoid implying endorsement by Spira or PRIZM.
