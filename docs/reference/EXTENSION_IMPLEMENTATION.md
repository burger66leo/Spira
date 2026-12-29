# Declarative extensions: implementation contract

This reference owns SDK loading and native source boundaries. Start with the
[authoring guide](../EXTENSION_AUTHORING.md) or [installed CLI walkthrough](EXTENSION_CLI.md).
Behavior, editing and accepted versions belong to the
[gesture contract](../GESTURE_CONTRACT.md#current-versions-and-rejection-policy).
Exact source field constraints belong to the SDK validators and [schemas](../../Schemas/extension-package.schema.json).

## Boundaries

- `SpiraExtensionKit` owns Foundation-only DTOs, validation, reference resolution and canonical source content. It imports no host services or native UI.
- `SpiraExtensionIO` owns bounded local SVG file loading. The author CLI creates, validates and packs files without a repository or running App.
- Native `GestureSourceAdapter` captures source scope, origin and appearance into local values. `NativeContentCatalog` projects the saved Content Library, while App resources supply acquisition offers.
- `GestureSourceMaterializer` constructs both Edge and Dial values. `PackageConfigurationPlanner` calls it for each selected part, producing one complete candidate.
- `ConfigurationPlanner`, `ConfigurationEngine` and `ConfigurationStore` retain existing planning, confirmation and write authority. App and CLI do not own separate mutation pipelines.
- Native providers execute operations. Sources introduce no plugin runtime, executable installation, renderer or new desktop route.

## Canonical package content (format 17)

A package contains operations, independent typed gestures and optional configurations.
`manifest.gestures` is the ordered list of relative JSON files. Packed delivery contains
`{manifest, gestures}` with resolved definitions in the same order. File locators alone do
not change canonical content identity. Other metadata, scope, appearance, definitions and
array ordering participate in identity.

`ExtensionGesture` derives `type` from its typed `Definition`; JSON selects `edge` or `dial`.
An Edge definition contains its category, optional axis and semantic interaction.
It contains no physical input defaults, travel distance or numeric stage boundaries. A Dial definition contains its ordered `operationIDs`.
No gesture or configuration has an independent version. Stable content IDs and the package
release identify authored content; there are no old template/kit constructors or readers.

`ExtensionPackage.content()` validates references and returns operations,
`ResolvedExtensionGesture` values and configurations. Each resolved gesture retains its
authored definition and referenced operations in first-use order. Encode the authored
package for delivery, rather than manufacturing a second resolved wire format.

## Package metadata and files

The manifest owns identity, package release, localized title/optional summary, a required usage guide, author,
license, required scope, minimum host, optional icon/package palette, operations, gesture paths and
optional configurations. English is required for supplied localized dictionaries. Bundled
sources provide all eight App languages for titles and summaries.

`manifest.guide` maps language tags to Markdown with at least one nonblank entry in any language.
Bundled guides cover all eight App languages.
The guide resolves by the active locale, then English, then the first available language tag in sorted order.
Settings renders headings, paragraphs, lists and web links in a read-only sheet. The packed JSON retains the guide
and changes to it participate in the package's release identity. An already admitted format-17 source in a
saved configuration can use its summary or title as a guide until the author updates it.

A package owns an optional complete foreground/background palette; operations and gestures
own optional icons only. Symbols keep their string representation; outlined SVG retains its
validated source. [Icons.swift](../../Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/Icons.swift)
and [Appearance.swift](../../Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/Appearance.swift)
own validation and image accounting. Native local values capture one independent authored appearance. App/CLI only display and
inherit it; source updates/removal leave applied values unchanged.

Package scope is universal or a unique nonempty set of exact App bundle IDs. It restricts
all contents and survives local copying, editing, extraction, presets and backup restore.
Provenance is descriptive and neither grants execution nor requires an installed source.
Unknown fields, null values, retired shapes and unsupported versions reject without conversion.

## App presets: portable author composition

Optional `ExtensionConfiguration` values arrange package-local Edge gesture references and
an optional Dial gesture reference. Configurations have no target, live layer or inline Dial
operations. A single gesture needs no configuration wrapper. The user chooses App/Global
and Keep/Replace parts when applying; a missing App Profile is created in the same commit.

Applying uses the current library pin or an earlier import in the same transaction. Preview
and Cancel publish nothing. Keep preserves the complete old owner and inheritance mode;
all-Keep creates no Profile. Replace installs fresh content/IDs, preserves applicable input preferences and effective
enablement. Source updates or removal never rewrite applied settings.

## Common interaction encoding

Edges use common `InteractionDefinition` mode/presentation/payload values for segmented
one-shot selection, continuous volume or Resolve Shuttle. Dial authoring directly declares
ordered one-shot operation IDs and materializes the native rotary definition. Runtime and
editing policy remain separate from source identity. The
[behavior contract](../GESTURE_CONTRACT.md#supported-routes) owns supported execution.

## Shared Action contracts

`ActionRegistry` supplies coarse capability, eligible surfaces, setup requirements,
completion semantics and configuration schemas. Edge/Dial validation supplies actual
restrictions; the behavior contract supplies Resolve's required foreground identity.
Author capability envelope 3 has one `capabilities` array and a `starters` list.
`eligibleSurfaces` distinguishes `edgeStage`, `edgeContinuous`, `edgeShuttle` and `dial`.
A stage route alone does not establish Dial eligibility.

Native scoped execution rechecks captured/actual foreground and PID. Compiled Shuttle
commands keep full effective operations; cleanup retains its stop exception to the retired
movement permit while still checking scope, Resolve, process, focus and policy.

## Shared Swift API

Source types are `ExtensionPackage`, `ExtensionManifest`, `ExtensionAction`,
`ExtensionGesture`, `ExtensionEdgeDefinition`, `ExtensionDialDefinition`,
`ExtensionConfiguration` and `AppearancePalette`. See the
[standalone consumer](../../Packages/SpiraExtensionKit/Examples/SwiftConsumer/Sources/Consumer/main.swift).
The unpublished [API baseline](../../Packages/SpiraExtensionKit/API/1.0.json) and clean-export
verifier cover this source surface; no public release is implied.

## CLI acceptance

The installed CLI owns authoring and daily App handoff. The clean standalone SDK supports
authoring only. Daily `gesture apply` and `package apply-configuration` resolve the current
source/revision, prepare through the shared host planner, confirm and commit the retained
candidate. Raw compound work uses `config plan/apply`; no independent configuration CLI
group or old template/kit selector alias exists. Neither surface executes desktop operations.

## App acceptance

App reviews sources into the same Content Library and uses the same materializer and
candidate/write boundaries as CLI. Applied Edge/Dial/operations preserve local appearance,
restrictions and origin after source update/removal. Native recovery validates the entire backup
and preserves rejected original bytes before explicit replacement.

## Validation and verification

`sync_action_schema.py --check` verifies registry/schema parity. Clean export tests validate
source-only compilation, CLI, examples, frozen rejection data and public API. Native tests
exercise source admission, App/CLI candidates, independent ownership, stale reviews,
restrictions, appearance, budgets and original preservation in isolated storage. See
[Roadmap](../ROADMAP.md) for remaining author/editor and physical acceptance; successful
configuration storage alone does not prove an operation's real desktop effect.

## Bundled templates

`Spira/Resources/Extensions` owns built-in JSON behavior and localized metadata. Fresh
defaults acquire windows, values, shortcuts and starter through the same source model.
Finder, starter and Safari expose independent Dial gestures. Affinity Dial, CalDays, Codex
Dial, Finder, Raycast, Resolve and Safari are optional offers. All sources are removable; there is no native
recipe overlay or automatic source reinstallation on launch.

Finder and CalDays App copies are synchronized explicitly from SDK examples with
`sync_local_packages.py`; `--check` verifies parity. Source update/removal and adoption are
separate transactions, preserving personal settings until selected replacement is confirmed.
