# Make a gesture package

Install and open Spira, then use its bundled CLI to create JSON packages.
The [App CLI walkthrough](../Packages/SpiraExtensionKit/README.md#build-apply-and-update-a-package)
covers first application, cancellation and selective adoption of an update in the App.
The [CLI walkthrough](reference/EXTENSION_CLI.md#walk-through-a-package-lifecycle)
uses the same packed files for terminal-driven configuration. The [gesture contract](GESTURE_CONTRACT.md#supported-routes) owns
behavior; SDK validators and schemas own exact fields. Current format/API 17 accepts
centered segmented one-shot edges and separately supported Dial operations.
Continuous system volume and Resolve shuttle are also available. Brightness, tap and custom edge triggers are deferred.

Set the CLI path in your terminal session:

```sh
cli=/Applications/Spira.app/Contents/Helpers/spira
"$cli" version --json
```

You can optionally create a shorter command entry with
`"$cli" cli install`; see [command installation](reference/EXTENSION_CLI.md#app-bundled-command-entry).
Short init commands below prompt for missing metadata and scope in a terminal. Scripts must supply the complete flags shown in the file-first workflow.
For Swift library integration or CLI source development, see
[standalone SDK compilation](../Packages/SpiraExtensionKit/README.md#build-the-standalone-sdk).

## Start with operations and one gesture

Write a short usage guide in `manifest.guide`. Provide Markdown in at least one
language, for example `{"en": "## Quick start\n\nApply this template to an edge."}`.
The author CLI starter fills in an initial guide for you. See the
[package metadata contract](reference/EXTENSION_IMPLEMENTATION.md#package-metadata-and-files)
for rendering and language fallback.

The [WindowHalves example](../Packages/SpiraExtensionKit/Examples/WindowHalves/manifest.json)
declares two native window operations and an Edge gesture. A gesture references operation
IDs within its package. The user chooses the App and edge; a valid release executes the
selected window operation. Neutral and cancellation submit no operation.

The App owns each edge's centered trigger and resolves its dimensions from the shared
Spira defaults or an explicit per-gesture override. A package cannot author an arbitrary
trigger, numeric stage threshold, travel distance or input-preference recommendation.
Stages contain only the negative/positive operation references; continuous/Shuttle controls
contain semantic references and supported output policy. See the [local input contract](GESTURE_CONTRACT.md#selected-simplification-author-content-and-local-tuning).

## Continuous volume

Use `"$cli" extension init /tmp/my-volume --starter volume` to create
an independent volume recipe. A continuous recipe uses `mode: continuous`, `presentation: rail` and its
`control` payload. The mode derives update and release behavior.
Its operation is system volume; brightness and custom scalar providers remain deferred.
The host captures the initial volume, updates while sliding, retains on valid release,
and restores on neutral release or cancellation when ownership remains valid. The host
owns the centered trigger and its shared or overridden dimensions.

## Calendar day count

Create a sample with `"$cli" extension init /tmp/my-calendar --starter calendar-days`,
then validate, check local dependencies and pack it. These authoring commands do not execute
operations. The six `localCommand` operations call `/usr/bin/defaults` directly with explicit
arguments to set Calendar's displayed day count. Review the executable and arguments in the
source before saving and choosing an App profile and edge. A valid release executes one
operation; neutral or cancellation executes none. Runtime effects and refresh behavior require
physical acceptance. The [CalDays source](../Packages/SpiraExtensionKit/Examples/CalDays/manifest.json)
is also available for direct inspection.

## Raycast commands

Raycast is a foundational operation type. Use
`"$cli" extension init /tmp/my-raycast --starter raycast-command` for an
unbound operation, then paste an actual command deeplink and enable it. No Raycast recipe
package or reverse-direction companion is required. The
[RaycastFileSearch example](../Packages/SpiraExtensionKit/Examples/RaycastFileSearch/manifest.json)
contains two bound operations and eight-language titles. See the
[Raycast author guide](reference/RAYCAST_AUTHORING.md) for options and setup rules.

## Resolve shuttle

Resolve is an optional source installed before selecting its gestures or configuration in the App.
Installation alone does not apply settings. Run `"$cli" extension init /tmp/my-shuttle --starter resolve-shuttle` to author an independent package.
The `mode: shuttle` interaction references three distinct keyboard
shortcuts. The bundled recipe uses Resolve defaults J/K/L, and its horizontal axis fits
the top and bottom edges. The host admits commands only while the captured Resolve process
remains foreground; returning to neutral or ending a contact requests stop. A request is
not proof that playback stopped. See the [gesture contract](GESTURE_CONTRACT.md#shuttle-command-sessions).

## Finder Dial gesture

The [FinderDial example](../Packages/SpiraExtensionKit/Examples/FinderDial/manifest.json)
is the canonical source for the built-in `app.spira.finder` package and SDK export. It
provides Back, Forward, Open Terminal Here, Copy Path and Enclosing Folder. Its package scope restricts all content to Finder. Its independent gesture replaces only the five-item Dial, leaving edge settings untouched. The Terminal
operation embeds its script as literal `localCommand` arguments, so packing does not leave a
checkout-path dependency. Selection and Automation requirements, authoring commands and the
atomic CLI import/placement flow are explained in the
[example guide](../Packages/SpiraExtensionKit/Examples/FinderDial/README.md).

## Optional whole-App configuration

A configuration arranges package-local Edge and Dial gestures. It has no separate
version or destination. Every manifest declares universal scope or a list of exact App
bundle identifiers; that restriction also applies to operations used separately. The
user chooses an allowed App or Global destination and the parts to replace.
`--with-configuration` adds an arrangement for the starter gesture; a standalone
Dial needs no configuration wrapper.
Edge recipes must pass current admission; Dial keeps its existing one-shot requirements.
Import saves a reviewed source; choosing and confirming placement is a separate action.

## File-first workflow for developers and Agents

Use the author CLI to create and validate a workspace; tools never execute the declared
operations during authoring:

```sh
"$cli" version --json
"$cli" capabilities --json
"$cli" extension init /tmp/my-spira-workspace --name "My Workspace" \
  --id org.example.my-workspace --author "Example Author" --license MIT \
  --universal --non-interactive
"$cli" extension validate /tmp/my-spira-workspace --json
"$cli" extension pack /tmp/my-spira-workspace --output /tmp/workspace.json
```

Review package ID, author, version, actions and destinations, then open source review:

```sh
"$cli" app review /tmp/workspace.json --json
```

In Spira, review and add the source to the library. Choose the gesture to use,
select an App or Global and a compatible edge, then review and confirm the replacement.
An App without a Profile is created when you confirm. Canceling preserves the
existing configuration. The [App-bundled entry](reference/EXTENSION_CLI.md#open-the-app-and-request-source-review)
reports only that a handoff was requested. Saving, applying and observing the physical
result are independent outcomes.

## Start with a working example

The checked-in WindowHalves example matches the default scaffold. Run the same validation
and packing commands against a copied directory; never edit the source example in place.

## Define behavior and editable values

Select the segmented command recipe and window operations. Presentation may use regions
or rail; it does not change execution timing. Sensitivity, neutral distance, arming,
feedback and trigger geometry belong to the App. Authors define supported operation content
and output policies; the validator owns the allowed combinations.

## Validate, deliver and apply

`validate` checks data and references; `pack` creates a portable JSON source. Both reject
unsupported versions and edge routes. `pack --output` rejects the input packed JSON, source
manifest and listed gesture files, including aliases, before writing. Separate output files
can be created or replaced. App source review and application create separate
transactions, with source identity retained as provenance on applied snapshots. Neither
a successful validation nor a requested handoff proves that a target window moved.

## Official gestures use the same authoring data

The bundled window catalog uses the same SDK validation and package contract as imported
content. Built-in and acquired packages share the same current format and source lifecycle.

## Author-owned icon resources

The [CustomIcons example](../Packages/SpiraExtensionKit/Examples/CustomIcons/manifest.json)
shows supported symbols and embedded SVG resources. Source validation checks resource
limits; applying a source creates independent local snapshots.
Normally let Edge/Dial gestures inherit the package icon and give operations their own
function icons. The [SDK icon workflow](../Packages/SpiraExtensionKit/README.md#author-icons-and-palette)
shows the optional `icons/` source directory, SVG embedding with `set-icon`, and validation
and packing. Editing an SVG original requires running `set-icon` again.

## Foundational Actions and discovery

Use `spira capabilities --json` and the schema for the current author surface. Use the generated SDK capability matrix for Edge stage, continuous, Shuttle and Dial
eligibility, including the conditional Resolve requirement. Do not infer support from a
coarse Action capability or provider name alone.

## Other behaviors and next steps

Continuous volume, Resolve Shuttle and eligible one-shot Edge/Dial operations are implemented.
Other continuous targets, tap and custom input triggers remain outside the current author
surface. See the [supported routes](GESTURE_CONTRACT.md#supported-routes); physical hardware
and target-App acceptance remain separate from author-package validation.

## Starter and appearance authoring

The [SDK init/file guide](../Packages/SpiraExtensionKit/README.md#init-and-file-ownership) owns the installed-CLI
starter flow, including independent `window-dial`, repeated App restrictions and automatic fields.
The same guide provides [SVG and palette authoring](../Packages/SpiraExtensionKit/README.md#author-icons-and-palette)
and the generated [operation capability matrix](../Packages/SpiraExtensionKit/README.md#operation-capabilities).
