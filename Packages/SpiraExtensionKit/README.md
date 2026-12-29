# Spira Author SDK

Make your own trackpad gestures for Spira on macOS. Start with Window Halves:
slide left or right from the top edge and lift your finger to place the focused
window on that side of the screen.

[Get Spira from the product website](https://prizm.com.tw/spira) ·
[Try Window Halves](#try-window-halves) ·
[Build the Swift SDK](#build-the-standalone-sdk)

The Author SDK includes the `SpiraExtensionKit` and `SpiraExtensionIO` Swift libraries,
the `spira extension` CLI, JSON schemas and official examples. See [LICENSE](LICENSE)
for the MIT terms for the SDK,
author CLI and official examples. Spira branding and App assets require separate rights.

## Try Window Halves

Install a compatible [Spira App](#versions-and-compatibility) in `/Applications` and open it.
Grant the requested Input Monitoring and Accessibility permissions for trackpad input
and window arrangement. The CLI included with the App can pack JSON without Xcode.

Set up a workspace in Terminal and keep this session open.

```sh
cli=/Applications/Spira.app/Contents/Helpers/spira
work=$(mktemp -d)
```

Use the prepacked `window-halves.json` if your SDK release includes it. To build the
same package from the [Window Halves source](Examples/WindowHalves/manifest.json),
run these commands from the SDK root.

```sh
"$cli" extension validate Examples/WindowHalves --json
"$cli" extension pack Examples/WindowHalves --output "$work/window-halves.json"
printf '%s\n' "$work/window-halves.json"
```

1. Open **Settings → Extensions → Import Package…**, choose the packed JSON, review it
   and select **Add**.
2. Choose **Use template** beside **Window Halves**. Select a test App with a resizable
   window, using **Add Application…** if needed, and choose **Top**. Review the
   destination and confirm with **Apply template**.
3. Focus that window. Start at the center of the trackpad’s top edge, slide left or
   right into the corresponding region, then lift your finger. The window should move
   to that half of the screen. Check the window itself after the save and apply steps.

### Make it your own

In the same Terminal session, scaffold a separate package. The generated package ID
lets you repeat the exercise alongside the official example.

```sh
source_dir="$work/my-window-halves"
package_id="com.example.window-halves.run$(uuidgen | tr '[:upper:]' '[:lower:]')"
"$cli" extension init "$source_dir" --starter window-halves \
  --name "Reversed Window Halves" --id "$package_id" \
  --author "Example Author" --license MIT --universal --non-interactive
open -t "$source_dir/window-halves.json"
```

In `definition.interaction.stages[0]`, set `negativeActionID` to `"right"` and
`positiveActionID` to `"left"`. You can also change the gesture’s English `title`
to `"Reversed Window Halves"`. Save the file, then validate and pack it.

```sh
"$cli" extension validate "$source_dir" --json
"$cli" extension pack "$source_dir" --output "$work/reversed-window-halves.json"
printf '%s\n' "$work/reversed-window-halves.json"
```

Import this package, open its own library entry, and apply its gesture to the same
App and Top edge. Sliding left should now place the window on the right. For a package
you intend to distribute, choose a stable package ID and use the
[update walkthrough](#build-apply-and-update-a-package) to rehearse an update.

## Supported surface

Authors declare package-local operations, independent Edge or Dial gestures and optional
placement suggestions. The author CLI scaffolds, validates, inspects and packs source.
Spira reviews and saves packages, applies them to user-selected destinations and executes
supported operations. Saving the source and applying a gesture are separate steps.

Edge supports centered staged gestures that submit one-shot operations on release,
continuous system volume and Resolve Shuttle. Dial supports one-shot operations.
See the [operation matrix](#operation-capabilities) for supported combinations.
The standalone SDK is for file-based authoring. App control and Settings integration
belong to the installed App.

For reproducible SDK issues, include the SDK tag, `spira version --json`, macOS version,
a minimal shareable source and the failing command or review step. Use the
[product website](https://prizm.com.tw/spira) for App installation and support.

## First use by an Agent

Run `spira version --json` and `spira capabilities --json`. Use `buildFlavor` to
identify the executable and `agentQuickstart` to discover the author workflow. Use
`spira extension schema --json` to inspect the schemas. With the App-bundled
executable, `app review` can open the source review for a user to confirm.

## Build, apply and update a package

Install Spira in `/Applications` and open it. The CLI is included at
`/Applications/Spira.app/Contents/Helpers/spira`. You can run the commands below
from any working directory. They use `jq` to edit the example JSON.
Use an App version compatible with the package and a development
configuration you can change. Pick an installed App that has no entry in
Gesture Settings yet. This exercise sets its Top and Bottom edges.

```sh
cli=/Applications/Spira.app/Contents/Helpers/spira
"$cli" version --json
work=$(mktemp -d)
source_dir="$work/window-halves"
package_id="com.example.window-halves.run$(uuidgen | tr '[:upper:]' '[:lower:]')"
"$cli" extension init "$source_dir" --name "Window Halves" --id "$package_id" \
  --author "Example Author" --license MIT --universal --non-interactive
"$cli" extension validate "$source_dir" --json
"$cli" extension pack "$source_dir" --output "$work/v1.json"
printf '%s\n' "$work/v1.json"
```

Keep `cli`, `work`, `source_dir` and `package_id` in the same terminal session
for the update steps below. To request source review directly from the terminal,
run `"$cli" app review "$work/v1.json" --json`, then continue at the source
review in step 1.

The generated ID keeps this exercise distinct from other sources in your
library. Choose your own stable package ID for a package you distribute.
The manifest sets its scope. This example is universal. A restricted package
uses applications scope with a nonempty set of exact App bundle IDs for all its content. Repeat `--app-bundle-id` for multiple Apps; duplicate IDs reject.

1. In Spira, open **Settings → Extensions → Import Package…** and choose `v1.json`.
   Review the source and choose **Add**.
2. In the package detail, choose **Use template** beside **Window Halves**.
   Choose **Add Application…**, select your test App and choose **Top**. The review shows
   the inherited Global setting and says that confirmation will create the App
   profile. Cancel once and check that the App still has no profile in Gesture Settings.
3. Repeat the selection and choose **Apply template**. Spira creates the profile and
   opens Gesture Settings at Top. Return to the package detail and apply the same
   template to **Bottom** on the App you just added. Both positions now use version 1.

Publish the changed gesture in package release 1.1.0. Keep the package and content IDs; gestures and configurations have no independent versions.

```sh
jq '.version = "1.1.0"' "$source_dir/manifest.json" > "$work/manifest.json"
mv "$work/manifest.json" "$source_dir/manifest.json"
jq '.title = {en: "Window Halves v2"}' \
  "$source_dir/window-halves.json" > "$work/template.json"
mv "$work/template.json" "$source_dir/window-halves.json"
"$cli" extension validate "$source_dir" --json
"$cli" extension pack "$source_dir" --output "$work/v2.json"
printf '%s\n' "$work/v2.json"
```

4. Open **Package options** in the Extensions package detail and choose **Import newer version…**.
   Select `v2.json`, review the update and choose **Update package**. The library now offers
   **Window Halves v2**. Top and Bottom still have their original applied settings.
5. Choose **Use template**, select the same App and **Top** for **Window Halves v2**, and cancel
   at confirmation. Check Gesture Settings. Top and Bottom still have the
   original template settings.
6. Return to the package detail, repeat that selection and confirm. Top now uses **Window Halves v2**. Bottom
   retains the original settings and source version. Package removal from Extensions removes the source from the library and preserves both local placements.

For physical execution, focus a resizable test window and try the applied
gesture. Window movement is a separate check from saving settings.
For subsequent terminal sessions, set `cli` to the bundled executable again.
Use **Settings → General → Command-line tools → Install**, or run `"$cli" cli install`,
to create `~/.local/bin/spira`.
Add `~/.local/bin` to your shell's PATH to use `spira` directly. The
[CLI installation](#cli-command-entry) instructions explain relocating the App.

Use `"$cli" capabilities --json` and
`"$cli" extension schema --json` to inspect the author surface.

The scaffold uses two `windowCommand` operations and one segmented recipe. Motion
selects a region; release submits the selected action. A neutral release or cancellation
submits no action. The host owns the centered trigger and each edge’s size. Templates do not provide trigger configuration
or physical recommendations: no `defaults`, stage `threshold` or control `fullRangeDistance`.
Authors define ordered effects; the App owns sensitivity, neutral distance and preparation. Unsupported combinations are rejected, not interpreted as
another route.

[`Examples/WindowHalves`](Examples/WindowHalves/manifest.json) is the source example;
[`Examples/Volume`](Examples/Volume/manifest.json) demonstrates continuous volume; use `"$cli" extension init /tmp/my-volume --starter volume` to scaffold it.
[`Examples/CustomIcons`](Examples/CustomIcons/manifest.json) demonstrates author-owned
icons. Operations may provide an optional `title` language dictionary in addition to their stable fallback `name`. English is required when `title` is present; missing locales fall back to English. The same data drives bundled, imported and applied labels; user renaming clears the authored title on that local copy.

Manifest titles require English; optional summaries, when present, also require
English. Missing localized values fall back to English. Use `ExtensionPackageLoader`
then `package.content()` to obtain validated, resolved operations and recipes.
[`Examples/FinderDial`](Examples/FinderDial/manifest.json) supplies a Finder-only five-item Dial gesture with a portable Terminal resolver.
[`Examples/AffinityDial`](Examples/AffinityDial/manifest.json) supplies an optional Affinity-only five-item Dial gesture for F1/F2/F3/V/U, with no edge placements or studio detection.
[`Examples/RaycastFileSearch`](Examples/RaycastFileSearch/manifest.json) demonstrates direct Raycast operations and a prefilled search without a provider-content package. Use `"$cli" extension init /tmp/my-raycast --starter raycast-command` for an unbound operation scaffold.
`Examples/SwiftConsumer` compiles separately against the exported products.

The App-bundled CLI has an additional local App handoff. `app review` requests a review;
it does not itself save or apply the package. Saving a source, applying its content to a
position and observing an actual action are separate steps. The standalone source CLI
does not launch or control the App.

## Creation inputs and gesture modes

Use the [init and file guide](#init-and-file-ownership) for the starter-first prompts,
required script metadata, inferred Resolve scope and optional configuration.
Prompts use stderr; `--json` keeps one result on stdout. `--non-interactive` never
prompts. Its default starter is `window-halves`; pass `--starter` for an explicit choice.

The starter writes operations into `manifest.json` and one gesture JSON where applicable.
Keep `manifest.gestures` as the ordered file list. Edge operation references are derived from interaction roles. A Dial definition directly declares its ordered `operationIDs`.
Rename display text freely while keeping IDs stable. Manage the package release explicitly; content IDs remain stable. Validation and packing preserve the input definitions. `pack --output` must be separate
from the input packed JSON, source manifest and listed gesture files, including path aliases.
A separate output can be created or replaced, including inside the workspace.

Interactions contain `mode`, `presentation` and the matching payload:

- `staged` uses `stages` and executes the selected operation on valid release.
- `continuous` uses `control` for system volume.
- `shuttle` uses `control` for reverse/stop/forward in Resolve.
- A gesture with `type: "dial"` has `definition: {operationIDs: [...]}` and is independently browsable, previewable and applicable. It does not use an Edge `interaction.mode`.

The mode fixes execution timing. Presentation choices are bounded: staged and Shuttle
allow `regions` or `rail`; continuous uses `rail`. Mode and presentation are gesture fields,
not additional author objects. Starters are editable examples of these existing behaviors.
The App owns sensitivity, neutral distance, arming and feedback preferences.
The Raycast starter creates one operation needing setup. Configuring it does not generate
a gesture; add a gesture JSON when you want to provide a reusable Edge or Dial gesture.

## Optional whole-App configuration

Use `"$cli" extension init /tmp/window-workspace --with-configuration` to include a suggested arrangement for the starter Edge or Dial gesture. A configuration only references gesture IDs in its own package through `edges[].gestureID` and optional `dialGestureID`. Omit configurations for a single Edge or Dial gesture. The user chooses a permitted App or Global destination and Keep/Replace parts at application time.

Package metadata, operations and optional configurations live in `manifest.json`. Each file in `manifest.gestures` contains `id`, localized `title`/`summary`, a `type` (`edge` or `dial`), and the matching `definition`. The manifest may supply `icon` and one complete `palette`; operations/gestures may supply `icon` only. Use a system symbol or outlined SVG. Configurations add no appearance fields.

## Direct local commands

An operation may describe a local executable and literal arguments for an eligible staged
Edge or Dial placement; the Calendar starter is a staged Edge example. Executables and
required files remain local dependencies, and validation/packing never run commands.
Verify availability and paths on the target Mac.

## Execution results and failure handling

The App owns action execution and its result. Validation, packing, source review and
preview do not establish that a window moved or an external request completed. A
`requested` receipt means submission, not observed completion. The App checks context
and permissions before execution and reports failures using its existing result boundary.

## Versions and compatibility

| Surface | Current authoring baseline |
| --- | --- |
| SDK source | Targets `1.0.0`; stable publication pending |
| Package format and API | Both must be `17` |
| Author CLI JSON envelope | `3` |
| Package minimum host | `minimumHostVersion` is required and must be at least `27.4.0` |
| Standalone Swift build | Apple Silicon, macOS 26+, Apple Swift 6.4 (Xcode 27) |

The host floor and toolchain above describe the source baseline. The stable release
matrix will name the actual App build and macOS versions qualified with the export.
The planned 1.x commitment covers the published Swift source API, documented author
CLI and format 17 packages. Changes that break those contracts require a major SDK
release and upgrade notes. Swift compatibility is at the source level.

An author owns their package’s SemVer. Keep operation, gesture and configuration
IDs stable across updates. The validator rejects earlier prepublication formats,
unknown fields and unsupported routes. Diagnostics include machine-readable codes
and paths.

## CLI command entry

The walkthrough uses the bundled executable's full path. To create a shorter entry:

```sh
/Applications/Spira.app/Contents/Helpers/spira cli install
/Applications/Spira.app/Contents/Helpers/spira cli status --json
```

The default entry is `~/.local/bin/spira`. Include that directory in your shell's
PATH before invoking `spira` directly. Installation leaves shell configuration
to you. If you move Spira.app, run `cli install` from its new location.

## Build the standalone SDK

For Swift library integration or changes to the author CLI, use the exported source
tree. Its baseline targets Apple Silicon, macOS 26+, Apple Swift 6.4 (Xcode 27),
in Swift 5 language mode. Minimum-OS acceptance is pending. There is no binary
ABI or library-evolution promise.

Run from the standalone SDK root:

```sh
swift build
swift run spira extension init ./my-package --name "My Package" --id org.example.my-package \
  --author "Example Author" --license MIT --universal --non-interactive
swift run spira extension validate ./my-package --json
swift run spira extension pack ./my-package --output ./package.json
```

`swift run` builds and runs the source CLI. It supports the author commands;
use the installed App's CLI for the optional `app review` handoff.
The [Swift consumer example](Examples/SwiftConsumer/Package.swift) builds against the
exported libraries.

## Source and examples

The standalone tree includes the author CLI, schemas, examples, tests and a
`SOURCE.json` record of the source revision and file hashes. The validator and
schemas define the accepted package fields.

Create a Resolve shuttle package with `"$cli" extension init ./my-shuttle --starter resolve-shuttle`. The host sends its three configured keyboard shortcuts only to the foreground Resolve process. See the [ResolveShuttle example](Examples/ResolveShuttle/manifest.json).

Create a Calendar example with `"$cli" extension init ./my-calendar --starter calendar-days`. Validation and packing do not execute its commands; review its `/usr/bin/defaults` executable and arguments before applying it to a Calendar profile.

## Operation capabilities

This matrix is generated from `spira capabilities --json`, the same admission projection
used by Edge and Dial validation. A gesture must also satisfy its payload and scope rules;
Resolve Shuttle always requires the captured Resolve process to remain foreground.

<!-- capability-matrix:start -->
| Operation | Edge stage | Edge continuous | Edge shuttle | Dial | Requirement | Completion |
| --- | --- | --- | --- | --- | --- | --- |
| `keyboardShortcut` | Yes | — | Yes | Yes | foregroundApplication; Shuttle only: `com.blackmagic-design.DaVinciResolve` foreground | requestAccepted |
| `launchApplication` | Yes | — | — | Yes | installedApplication | requestAccepted |
| `openURL` | Yes | — | — | Yes | none | requestAccepted |
| `localCommand` | Yes | — | — | Yes | localScript | requestAccepted |
| `macOSShortcut` | Yes | — | — | Yes | namedShortcut | requestAccepted |
| `raycastCommand` | Yes | — | — | Yes | raycastCommand | requestAccepted |
| `windowCommand` | Yes | — | — | Yes | accessibilityWindow | effectObserved |
| `windowLayout` | Yes | — | — | Yes | accessibilityWindow | effectObserved |
| `volume` | — | Yes | — | — | audioDevice | valueSession |
| `brightness` | — | — | — | — | supportedDisplay | valueSession |
<!-- capability-matrix:end -->

`requestAccepted` means the OS or provider accepted a request; it does not prove the external
effect completed. `effectObserved` uses the native window provider's readback. `valueSession`
is the host's captured-value/update/retain-or-restore contract. `check-local` checks declared
executable and required-file availability only. Validation and packing execute no operations.

Portable operation examples (put these in `manifest.operations`, with stable IDs and names):

```json
{"id":"left","name":"Left Half","isEnabled":true,"configuration":{"type":"windowCommand","command":"left-half"}}
{"id":"search","name":"Raycast Search","isEnabled":true,"configuration":{"type":"raycastCommand","deeplink":"raycast://extensions/raycast/file-search/search-files"}}
{"id":"task","name":"Run Task","isEnabled":true,"configuration":{"type":"localCommand","executable":"/usr/bin/true","arguments":[]}}
```

Native window management is built into Spira and needs Accessibility. Raycast uses an actual
command deeplink and an installed Raycast command; Spira requests launch rather than importing
Raycast's runtime. For a terminal program, declare an absolute executable and argument array
with `localCommand`. A shell is an explicit executable such as `/bin/sh`, with the script
passed as an argument; native `shellCommand`/`appleScript` values are not portable source types.
Review executable paths and arguments before acquiring a source. See [RaycastFileSearch](Examples/RaycastFileSearch/README.md)
and [Window Dial](Examples/WindowDial/README.md) for complete examples.

## Init and file ownership

Start with `spira extension init /tmp/my-package`. In a terminal, choose one descriptive
starter, then provide only missing name, package ID, author, license and scope. Scope is
`universal` or comma-separated exact App bundle IDs. Scripts use repeated `--app-bundle-id`
flags instead. Resolve pre-fills its exact restriction and rejects conflicting scope.
An optional arrangement is offered for gesture starters; Raycast starts as one disabled
operation needing setup and has no hidden gesture or arrangement. No icon/color wizard or
second Create step is required. EOF, invalid combinations and existing destinations publish nothing.

| File | Author edits | Tool supplies |
| --- | --- | --- |
| `manifest.json` | Package metadata/scope, operation effects, optional appearance/arrangement, next package release | Current format/API/minimum host, first release, stable starter IDs and references |
| `window-halves.json` or chosen gesture file | Gesture title and behavior referencing operation IDs | A valid typed Edge or Dial starting point; no child version |

`spira extension init /tmp/my-dial --starter window-dial` creates two window operations and
one standalone Dial. Rotation selects; valid release invokes once; neutral/cancel invokes
nothing. Add `--with-configuration` only to recommend its Dial placement. A configuration
arranges existing gesture IDs and adds no operation or gesture wrapper.

To add another gesture, create a gesture JSON with a distinct stable ID, reference operations
declared in the same manifest, and add its relative path to `manifest.gestures`. Then validate
and pack the whole package. Files are not discovered automatically or imported on their own.

## Author icons and palette

Use an optional manifest `icon` and one optional complete `palette` containing opaque
`foreground` and `background` values in `#RRGGBB` form, with at least 3:1 contrast.
Normally omit the Edge/Dial gesture `icon`: it inherits the package icon, then falls back
to a host gesture glyph. Override it only when a gesture needs a distinct identity.
Give operations meaningful function icons; an omitted operation icon uses its function
fallback rather than the package icon. Operations and gestures never define a palette.
A configuration only arranges gestures and has no icon. Missing palette values use host defaults.
Symbols are strings; SVG is embedded as `{"type":"svg","source":"<svg …>…</svg>"}`.

For a package with several gestures, use this author-workspace convention:

```text
my-package/
├── manifest.json
├── gestures/
│   ├── shuttle.json
│   └── editing-dial.json
└── icons/
    ├── package.svg
    └── operations/
        ├── reverse.svg
        └── stop.svg
```

These directory and SVG filenames are conventions, not required names or an asset registry.
List gesture JSON paths explicitly in `manifest.gestures`; the CLI does not move the
root-level gesture file created by `init`. Keep content IDs stable when moving files or
renaming labels. SVG filenames may follow operation IDs or short descriptive names.

```sh
spira extension set-icon ./my-package --target package --file ./my-package/icons/package.svg
spira extension set-icon ./my-package --target operation:resolve.reverse --file ./my-package/icons/operations/reverse.svg
spira extension validate ./my-package --json
spira extension pack ./my-package --output /tmp/my-package.spira-package.json --json
```

Use operation IDs that exist in your manifest (the example above assumes `resolve.reverse`).
For a system symbol, replace `--file PATH` with `--symbol backward.fill`.
Use `--target gesture:ID` only for an intentional gesture icon override; package icons
use `--target package` and operation icons use `--target operation:ID`.
`set-icon` reads and embeds SVG source in the owning manifest or gesture JSON; it does not
store a file reference. Keep SVG files as editable author originals. After editing an SVG,
rerun `set-icon`, validate and pack again. `pack` uses embedded JSON content and does not
scan `icons/` or refresh it from external files. There is no separate icon version.

Supply exactly one of `--file` and `--symbol`. The command validates the complete candidate
and atomically changes only its owning file, checking the workspace again before writing.
It preserves palette, IDs and release version; authors choose the next package release.
PNG input and `--rendering` are rejected. Palette edits belong in the manifest; there is no
palette wizard or App appearance editor. Updating/removing a library source leaves applied
values unchanged; users explicitly choose complete Edge/Dial parts to adopt a new release.

Prepare outlined SVG paths in your vector editor: expand strokes, flatten transforms and
convert shapes/text to paths. Use one SVG-namespace root, square viewBox (side 1–4096),
direct filled `path` children, optional `currentColor`/black fill and nonzero/evenodd rules.
All M/L/H/V/C/S/Q/T/A/Z command families are supported, including relative commands; arcs
are normalized to cubic segments of at most 90 degrees. Maximums are 64 paths, 4096 expanded
operations, 128 KiB UTF-8 per icon and 1 MiB per complete stored candidate. No styles, groups,
transforms, strokes, text, images, DTD/entities, external references or automatic conversion.
ViewBox clipping preserves declared positioning, including partly/wholly outside artwork.

Remove export metadata/extra namespaces and percentage dimensions. Affinity can optimize
rectangular curves back into `rect` even after Convert to Curves; check the exported file
and prepare equivalent filled paths or a path-preserving export. The SDK rejects unsupported
features with field and XML/path locations; it never silently draws only part of a file.
