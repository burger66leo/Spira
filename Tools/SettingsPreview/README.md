# Everyday UI workflow

1. Open the component in Xcode and use its `#Preview` to adjust layout and controls.
2. Use the full workspace Canvas in `Spira/UI/Settings/SettingsWorkspacePreviews.swift` to confirm page composition.
   Settings components and the full workspace belong to the `SpiraSettings` target.
   Select that target for Canvas; the normal `Spira` scheme still builds and embeds its helper.
   The main input-owner target contains no local Settings workspace.
3. Run the smallest relevant build/checks before committing. Ordinary UI changes do not need standalone app builds, all-page screenshots, or the full test suite.

`GeneralSettingsCanvasState` defines memory-only settings values and inert access state. Each preview owner holds it in State and supplies bindings to `GeneralSettingsCanvasPreview`; the full workspace keeps edits when switching pages. Both the component previews in `GeneralSettingsPresentation.swift` and the full `SettingsCanvasPreview` use it. The full workspace also supplies memory-only profile/action dependencies. They render the actual production presentation tree; edits never write preferences, request access, open file dialogs, or execute actions. App/input startup guards also reject Xcode preview hosts.

Light/dark, access-needed, and input-running component scenarios remain available in Canvas. The full workspace scenarios cover page selection, App inheritance, and window sizes. Real touch input requires running Spira from Xcode.

Historical PNGs under `.build` are retained evidence, not the current UI. Rebuild
through `run.sh` into a fresh capture directory when comparing current feedback.

# Optional standalone tool

Managed captures use `python3 Tools/UIVisual/run.py capture --build -- --settings-only --light`.
For SettingsPreview, the build step verifies and reuses a current bundle. After a
Swift edit it recompiles incrementally, keeping separate intermediates for the
interactive and batch products. A capture without `--build` requires an already
verified batch bundle.
The shared Runner verifies each producer frame in `capture-evidence.json` and retains source
and configuration identity. New captures are temporary; pass `--output /absolute/destination`
to the Runner when the batch is a deliverable. Direct `run.sh --capture-dir` calls forward
to that same owner and treat the explicit directory as the delivery destination.
Preview recipes and renderers remain product-owned; compiler execution and freshness use the
shared Apple capability through `Tools/Development/compiler_runtime.py`. The existing storage
resolver supplies the dedicated `preview` profile; `sdk`, `apps`, `apps-batch` and `ModuleCache`
children share its compiler lock. Old `.build/preview*` caches are preserved. Finished PNGs are verified directly;
there is no second StoreScreens collection or duplicate image tree. The declared `sourceInputs`
in `ui-visual.json` also own build freshness inputs, so unrelated repository changes do not
invalidate captures. Source additions, resources, compiler identity and linked outputs still do.
The distinct Ring fixture uses `capture --target ring --build` and defaults to native
frames so material and backdrop rendering are visible. Add `-- --transition` for its
existing timed sequence. `-- --bitmap` and the legacy `run.sh --capture-dir` retain
bitmap diagnostics, which may omit material; frame readiness is not visual approval.
Legacy output arguments forward to shared capture instead of running a separate session.
Visual/language review is recorded separately with `review`; capture success alone is
not approval. Native test execution and capture share the bounded Mac desktop lease.
Explicit output verifies custody before removing temporary originals. Failed saves retain a
recovery hold and report the original workspace; `capture-resume` retries only delivery and
retirement. Ordinary successful captures remain in TMP for 24 hours for review. Historical
captures remain readable and are preserved. The global `ui-visual-workflow`
skill owns cross-product operation instructions.

No mode means no compilation or window: `Tools/SettingsPreview/run.sh` only shows usage. The executable also requires an explicit mode before opening the workspace.

```sh
# Shared action/operation failure panel, command and release-stop details in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/action-feedback-review --action-feedback-only --light
Tools/SettingsPreview/run.sh --capture-dir .build/app-preset-review --app-preset-only --light

# Shared production two-entry left rail, windows detail and gesture workspace in eight languages.
# These are isolated design fixtures, not the production Settings navigation.
Tools/SettingsPreview/run.sh --capture-dir .build/two-tab-review --two-tab-only --light --native
# Add --capture-language zh-Hant for the two-screen single-language batch.

# Library, source review, detail, App/Global selection and confirmation in eight languages.
# Add --capture-language zh-Hant for a seven-screen comparison using the same fixtures.
python3 Tools/UIVisual/run.py capture --build -- --library-flow-only --light

# Capture the function catalog, continuous choices and local website editor in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/action-library-review --action-library-only --light --native

# Gesture operation/zones/effects, presentation choice, Dial scopes/preferences and source pages in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/gesture-layers-review --gesture-layers-only --light

# Action presets: Dial/Stage/Tap entries, collection, local copy, forms and capability filtering.
Tools/SettingsPreview/run.sh --capture-dir .build/action-presets-review --action-presets-only --light

# Content Library categories/search, two same-name CalDays sources with distinct IDs,
# and App/position/review in all eight languages.
Tools/SettingsPreview/run.sh --capture-dir .build/template-center-review --template-center-only --light


# Every language selection label under each of the eight interface locales.
python3 Tools/UIVisual/run.py capture --build -- --language-options-only --light

# Only the Traditional Chinese light General Settings page (one native frame).
python3 Tools/UIVisual/run.py capture --build -- --settings-only --light --native

# Open the Dial, then switch to General Settings in the same window (two native frames).
python3 Tools/UIVisual/run.py capture --build -- --dial-tab-switch-only --light --native


# Command-line tools section only: uninstalled and installed, Traditional Chinese/light.
# Inert fixtures; never installs a command or changes the user's shell.
python3 Tools/UIVisual/run.py capture --build -- --cli-only --light --native

# Compile the isolated graph without launching it.
Tools/SettingsPreview/run.sh --build-only

# Reuse that build without recompiling the graph.
Tools/SettingsPreview/run.sh --capture-dir .build/settings-review --light --reuse-build

# Explicitly open an inert, resizable workspace.
Tools/SettingsPreview/run.sh --open --light --minimum

# Capture only the settings page and its full-length form.
Tools/SettingsPreview/run.sh --capture-dir .build/settings-review --light

# Inspect Debug Mode and runtime recovery notices in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/execution-review --execution-only --light --native

# Capture the language selector in all eight supported languages.
Tools/SettingsPreview/run.sh --capture-dir .build/language-settings-review --language-settings-only --light

# Inspect the shared source selector, Stage/continuous execution and compact trigger links.
Tools/SettingsPreview/run.sh --capture-dir .build/gesture-flow-review --gesture-flow-only --light

# Inspect custom Stage, smooth volume, brightness and editable setting destinations.
Tools/SettingsPreview/run.sh --capture-dir .build/custom-gesture-review --gesture-custom-only --light --native

# Inspect the overview, template categories/list, value range and combined trigger/feedback destination.
Tools/SettingsPreview/run.sh --capture-dir .build/gesture-navigation-review --gesture-navigation-only --light --native

# Inspect Detail modes, scalar recommendations/constraints and local response exploration in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/detail-flow-review --detail-flow-only --light

# Inspect native window editing, the command proportion gallery and new preset details in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/window-editor-review --windows-only --light

# Capture one real Gesture Detail using authored function icons only.
Tools/SettingsPreview/run.sh --capture-dir .build/action-resources-review --detail-content-only --single --native --dark

# Dial entry, quick configuration, App/Raycast selection and explicit apply in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/dial-configuration-review --dial-configuration-only --light

# macOS Shortcut selection, configured and unavailable targets in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/macos-shortcut-review --macos-shortcuts-only --light

# Application target editor, searchable choice list and favorite-App dial setup in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/application-review --applications-only --light

# Inspect installed packages, installation/update previews and diagnostics in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/package-delivery-review --packages-only --light

# Capture the production permission-recovery sheet content (not an attached sheet)
# with missing/partial/granted access, stopped input and a disconnected device, in Traditional Chinese.
Tools/SettingsPreview/run.sh --capture-dir .build/permission-recovery-review --permission-recovery-only --light

# Open a real permission sheet in the isolated producer and request normal AppKit termination.
# Requires a native desktop; checks terminateLater/reply and willTerminate without restarting macOS or the installed App.
Tools/SettingsPreview/run.sh --capture-dir .build/permission-termination-review --permission-termination-only --light --native

# Inspect onboarding stages and recovery variants in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/onboarding-review --onboarding-only --light --native
# Add --capture-language zh-Hant (or zh-Hans/en), --dark, or --reduce-motion.
# The Metal field uses a fixed phase for comparable screenshots.
# Open the same four production pages with live motion and inert scenario navigation.
Tools/SettingsPreview/run.sh --open --onboarding-only --light


# Compile only the Edge presentation/fixture graph without Ring or a private bridge.
Tools/SettingsPreview/run.sh --build-only --edge-only

# Open the inert, paused Edge scene; scrub countdown or explicitly replay.
Tools/SettingsPreview/run.sh --open --edge-only --dark

# Inspect Capsule Edge, Stage and Tap over textured backgrounds in three languages.
Tools/SettingsPreview/run.sh --capture-dir .build/edge-review --edge-only --native --light

# Explicitly capture all eleven scenarios when a broad review is needed.
Tools/SettingsPreview/run.sh --capture-dir .build/workspace-review --all --dark
```

Edge `--edge-only` also captures the shared desktop destination outline and an inert
Restore header in three languages; it does not capture a live AX window or execute a
window command.

Edge `--edge-only` compiles the production `UI/Feedback/Track` renderer with its
Debug-only PreviewSupport and shared backdrop, without Settings services or Ring's
private glass bridge. Its output is `SpiraEdgePreview.app`; the workspace output remains
`SpiraSettingsPreview.app`, so the two graphs never overwrite one another. `--open`
starts paused at 40% preparation; `--vertical` and `--staged` choose those scenarios.
Xcode's direct component Preview uses the same scene and production view.
Its `--native` uses a visible, inert preview window and captures only its rectangle
with the system screenshot utility, so WindowServer material blur can be inspected.
Omit it for offscreen layout PNGs, which do not establish material rendering.

`--reuse-build` verifies a product-owned receipt against current source/resources,
compiler identity and bundled/linked outputs. Missing or stale evidence fails with
an instruction to build explicitly; it does not silently rebuild. The receipt only
establishes compiler input/output freshness, not visual or runtime correctness.
The common visual runner can own output directories and process cleanup while this
script retains the isolated compiler graph. Locale selection remains scenario-specific:
most groups capture three languages; onboarding accepts `--capture-language`. Do not label other groups as single-locale captures.

The script forwards arguments to the tool. Symbol browsing builds the pinned native UI dependency through the SDK scratch profile into a separate `symbols-ui` child; its preview module/library copy is separate from the Foundation SDK. Display fixtures include `--minimum`, `--wide`, `--light`, `--dark`, `--reduce-motion`, `--empty-dial`, `--disabled-dial`, and `--missing-model`; these are not saved preferences. The bundled trackpad model and compiled localization resources are included. The standalone build excludes live wrappers, runtime adapters, stores, file services, and the private bridging header; it includes pure gesture/interaction logic and the readiness coordinator.

`./dev check core-boundary` independently compiles the pure gesture graph and rejects a Host type
in a negative compiler probe. It complements the presentation source audit and does not
claim that every native Domain/IPC type is a portable SDK module.

The lightweight architecture audit is optional and ignores ordinary labels/comments while checking common interpolated references. It is a source smoke check, not a Swift parser. It runs during the standalone build; it is not a prerequisite for every Xcode Canvas refresh.

The tool copies the committed `Spira/Resources/Extensions` authoring folders into its
bundle. Bundled presets use the same SDK JSON loader as the app; there is no checkout
fallback or preview-specific behavior recipe.

```sh
./dev check edit --path Tools/SettingsPreview/validate_architecture.py
./dev check handoff --path Tools/SettingsPreview/validate_architecture.py
```


`run.sh --capture-dir DIRECTORY --shortcut-only --light --native` captures the production
shortcut Action editor and one-Stage page-navigation detail in all three languages.
The target name and test result are inert fixture data; captures never activate or
send keyboard events to another App.

`run.sh --capture-dir DIRECTORY --profile-only --light` captures Safari's inherited,
custom and disabled gesture inspector, plus inherited/custom Dial settings, in all three
languages using the shared production
workspace. Add `--native` to check compositor output. Workspace captures use the minimum
viewport and wait for the trackpad surface to load. Header/component Canvas previews
and captures share fixed Safari/Finder icons; missing App fixtures retain fallback icons.

`--detail-surfaces-only --native --light` (or `--dark`) captures Dial, Stage and
Continuous at the shared minimum workspace size in Traditional Chinese. It reuses
Canvas fixtures and the production inspector's raised Detail surfaces. Foreground/accent
roles, Dial glass and 3D materials retain their existing styles.
The six matching light/dark cases are also available in `SettingsWorkspacePreviews.swift`.

`--trackpad-labels-only --native --light` (or `--dark`) captures the shared top, left,
right and bottom Gesture Detail fixtures at 1440 × 900 in Traditional Chinese. It
settles motion for reproducible label comparisons without changing the model size,
camera tuning, glass or selection focus. The flat Bands/Controls Canvas uses the
same projected zone corners and screen-space label layout as the native workspace.

`--trackpad-fit-only --native --light` captures Dial, Stage and Continuous using
shared fixtures at 1024 × 700, 1180 × 800, 1440 × 900 and 1024 × 900 in Traditional
Chinese. Reduce Motion settles the pose. SwiftUI fits a fixed-aspect stage to the central
canvas; a fixed camera framing makes the model grow with that stage. Text and native
Dial glass retain their own screen-space sizes. Compare both complete-model visibility
and the increase in actual model size across windows.

`--localization-only --light` captures all eight supported languages using production
Settings at 460 pt, permission onboarding at the workspace minimum, and permission
and window-help text at 340 pt. These inert fixtures share Canvas
presentation and do not grant system access. Run through the managed UI runner;
review the retained images separately from resource and reflow tests.

For a single Traditional Chinese Gesture Detail image, use the existing content capture
with `--detail-content-only --single --native --dark`. This renders the production
window split Detail with a selected command row against in-memory dependencies, without launching the installed App.

`--gesture-customization-only --native --light` captures the production Gesture Detail
before/after customization and its real native alert in all eight
languages. Use `--dark` for the dark appearance. Fixtures are inert and use memory-only
configuration; alert captures require the attached system sheet and use the system screenshot utility. Run with
`python3 Tools/UIVisual/run.py capture --build -- --gesture-customization-only --native --light`.

The shared `AppearanceCanvasFixture` uses the production icon renderer to compare
authored package pairs, host fallbacks, disabled presentation, symbols and outlined SVG
with inert data. Its lower panel directly exercises the shared SVG
adapter at 16/24/32 points, package-pair and host-color presentations, curves/arcs,
evenodd holes, nonzero origins and partly/wholly outside artwork. These are geometry
fixtures; package admission is verified separately by SDK/control tests. The shared composition is
900 × 1004 points. The middle panels compare all five shared states and the production
Edge/Dial components. Use native captures for Liquid Glass; bitmap captures omit its
composited bubbles. Run both appearances for the eight supported locales:

```sh
python3 Tools/UIVisual/run.py capture --build -- --appearance-only --native --light
python3 Tools/UIVisual/run.py capture -- --appearance-only --native --dark
```

These frames use the same fixture as the shared Xcode Canvas previews; they do not rebuild
personal settings or prove physical desktop effects.

`--local-input-only --native --light` (or `--dark`) captures 32 Traditional Chinese
frames from `LocalInputCanvasFixture`: staged, volume, Shuttle and Dial before/after
editors and matching direct/configuration reviews; mode changes, Global capture and
selective reset; back/selection and real submission-lifecycle busy/error states.
The same fixture has a component `#Preview`; candidates use the real planner with a
deterministic allocator and assert direct/configuration equality before capture.
These are memory-only production views, not an input owner or evidence of physical feel.

```sh
python3 Tools/UIVisual/run.py capture --build -- --local-input-only --native --light
python3 Tools/UIVisual/run.py capture -- --local-input-only --native --dark
```
