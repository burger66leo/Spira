# Settings, Canvas and diagnostics

## Shared page presentation

`SpiraPageHeader`, `SpiraContextHeader` and `SpiraActionBar` in `UI/DesignSystem`
own header/button geometry, typography and action placement. `SpiraSearchField`
and `SpiraSearchEntry` share search geometry across function, App, shortcut, icon
and template discovery. Search text and filters remain in the feature.

Headers support trailing accessories and standard/compact density. Form sheets keep
their confirmation bars outside content insets. Source review, template and kit
application, and backup import use `SpiraReviewSurface` for scrolling content, a
fixed error message and action bar, and busy feedback. Each feature supplies its
header, review content, error, confirmation rules and submission lifecycle. The
`--review-surface-comparison-only` capture shows the four confirmation pages and
representative error and busy states.
Dial App/Raycast batch screens own a scrollable body and a fixed compact action bar;
selection count, rejection and saving feedback remain visible, and saving disables Back.
`SpiraPickerSurface` provides the compact header/body/optional-footer geometry for App,
shortcut, symbol and Profile popovers without changing their native presentation or
selection semantics. `SpiraInspectorHeader` gives package template inspectors the
same title/summary/accessory layout; template application stays in a fixed compact bar. Inspector selection is not
a hierarchical push. Main App/Profile routing is unaffected.

Action discovery/editing uses `SpiraFlowHost` with a feature-owned typed route array.
It renders through `SpiraPageStack`, also used by Gesture Detail and Dial subpages:
the next page slides in from the trailing edge; Back removes it to reveal the retained
page beneath. Covered pages preserve local state and scroll position but cannot receive
input or accessibility focus. Search cancels delayed focus while covered and requests
focus again after returning. Reduce Motion uses a short fade instead of displacement.
Cancel discards the current flow; Save closes only after the feature accepts its
transaction. Main workspace/Profile navigation is unchanged. New flow pages should
compose these components rather than add another transition or back history.
Gesture Detail, Dial and Extensions subpages support a horizontal trackpad Back swipe starting
inside the detail column. Dragging reveals the retained page; release at 30% of the
column width returns one level, while a shorter or reversed drag restores the current
page. Vertical, diagonal and forward gestures remain ordinary scrolling. The same
feature-owned Back guard blocks the button and swipe during saving; sheets block
swipe admission. Reduce Motion uses opacity instead of horizontal displacement.
Real trackpad feel and interaction with production input suppression require hardware
acceptance; event ownership and cancellation are defined in the shared stack's
[architecture](../ARCHITECTURE.md).
Use the shared component `#Preview` scenes and action-library capture fixtures to compare
sheet and inspector widths. The implementation boundary is owned by
[architecture](../ARCHITECTURE.md).

Settings row titles accept optional `SpiraSettingsInformation` content. The shared
`SpiraSettingsRowTitle` composes the reusable `SpiraInformationButton` beside the title
with its default exclamation-circle symbol. The button owns the independent hit target,
keyboard/accessibility behavior and native popover without changing the row's control.
Standard, toggle, selection and control rows forward this content. Three-finger drag assistance keeps its
behavior, requirements and source link in this popover rather than expanded below the row.
Custom `SpiraSettingsIconRow` labels can compose the same title component.

## Shared sliders

`UI/DesignSystem/SpiraSlider.swift` owns native slider presentation, step quantization,
keyboard/accessibility increments and disabled state for Settings, simulations and
Preview controls. Callers supply the binding, bounds, optional step and optional fill
color; programmatic updates do not invoke the edit callback. Settings forms use
`SpiraSettingsControlRow` for aligned labels and values, while countdown and Canvas
controls retain compact horizontal layouts. The standalone Edge Preview compiles this
primitive directly without importing Settings rows or services.

## Composition and ownership

The production `SettingsHelperRoot` uses `SettingsLiveComposition`; the shared Canvas supplies memory
configuration and inert system dependencies. Both render `SettingsPresentationView`
through the same `SpiraWorkspace` shell. Presentation receives values, bindings and
callbacks rather than looking up hardware, storage or dialogs.

| Owner | Responsibility |
| --- | --- |
| `UI/Settings/State/SettingsFeatureModel` | Feature orchestration, captured operation contexts and sheet routing; delegates document publication and selection reconciliation |
| `UI/Settings/State/SettingsDocumentModel` | One admission/publication owner shared by edits and import; acknowledges storage before publishing |
| `UI/Settings/State/SettingsNavigationState` | Pure page/profile/gesture selection and preview reconciliation; no writes or platform operations |
| `UI/Settings/State/SettingsObservationModel` | Workspace-owned diagnostic models, observation policy and subscription teardown |
| `UI/Settings/State/SettingsDependencies` | Composition contracts; editors receive only `ActionEditorDependencies`, diagnostics only `SettingsObservationDependencies` |
| `App/Settings/SettingsLiveComposition` | Helper service dependencies, file dialogs and redaction review |
| `App/Settings/SettingsHelperCoordinator` | Helper lifecycle, service snapshots and preference injection |
| `UI/Settings` feature folders | Gestures, Actions, Dial, Templates, Profiles, General, Transfer and Extensions each own their presentation |
| `UI/Settings/PreviewSupport` | Fresh in-memory state and unavailable/inert system transports |
| `UI/Layout/SpiraWorkspace` | Shared sidebar/content/detail/header/footer/bottom navigation geometry |

`SettingsPresentationView` owns window composition and forwards to feature workspaces and
`SettingsSheetContent`. Diagnostic resources live in one `SettingsObservationModel` for the
workspace lifetime. `GestureEditorCommands` is required at each editor construction and
captures the originating Profile/gesture; production has no implicit no-op operation defaults.
Image-only tools explicitly supply Debug inert commands. Navigation intents only change
selection; application creation/removal, importing and Dial enablement use named operations.

Every complete mutation validates and persists atomically before publication. External
updates reconcile open editors and selection; rejected or partial text stays local.
Active contacts keep their initial configuration snapshot. App icons are resolved and
cached in live composition; Canvas uses deterministic metadata without NSWorkspace.

## Workspace and controls

Gestures opens without an inspector. Selecting an edge or Dial reveals it; switching
App or returning to the page hides it. The App header keeps Default first, exposes app
selection/search/addition, and owns per-profile enable/remove menus. The selected
layout keeps the same 3D trackpad in the content column for both edges and Dial;
configuration controls occupy the full-height detail column. Selecting Dial replaces
the projected central control with the production glass Dial in a passive native child
panel, opening and closing
through its shared reveal/dismissal motion. It remains upright above the 3D scene.
Dragging or clicking its bubbles previews selection without executing Actions; the
scene does not tilt while rotating the preview. Edge controls remain available.

Gesture names derive from their fixed edge and are not stored/editable. App names are
resolved display metadata; action names remain editable. Supported document versions and preservation/rejection behavior follow
[version policy](../GESTURE_CONTRACT.md#current-versions-and-rejection-policy).

Gesture editing retains a profile-oriented sidebar. Global Settings is a single-column
form capped at 680 points, without an App selector or profile inspector. Feedback footers
collapse when empty. Dial preferences are shared across Apps and retain their global keys.

Detailed Settings lists General and Permissions & Input above package navigation. General
owns updates, appearance, App behavior and drag assistance. Permissions & Input owns permission and input-service recovery. Package details
and Content Library have separate navigation.

The settings-load error banner offers Retry, Restore Backup and Rebuild.
A selected edge’s input inspector owns trigger size. Global changes appear on
inheriting App edges, with the same trackpad preview used for local edits.
Package sharing enters through Extensions.

Language selection shows invariant endonyms (`English`, `繁體中文`, `简体中文`, `日本語`,
`Français`, `Italiano`, `Deutsch`, `Español`) in both the menu and selected label.
Their catalog values and fallback resources are identical across interface locales;
SwiftUI must not translate them again. Only Automatic follows the interface language.

Command-line tools uses one shared icon row with a concise description. Install/Repair
sits at the trailing edge; confirmed installation shows only its passive status and an
information button. Entering the view checks once, and installation returns its verified
status without polling or a manual Recheck control. The information popover owns management
details, the entry path and a copyable `spira version` command. PATH guidance stays collapsed
under “Command not found?” inside that popover. Failure or attention uses the same popover
with a warning-colored exclamation icon. Canvas previews use inert installation values.

Settings switches
retain their native, trailing control placement. Ordinary one-shot actions retain
standard control sizing rather than the primary action’s larger emphasis.

General has no Agent/CLI access section or permission preferences. The App starts its
local configuration control service for its lifetime. The Settings helper keeps its own
private transport and never owns that listener or imports its client. See
[the configuration boundary](../ARCHITECTURE.md#configuration-control-cli).
CLI configuration commits update the same native snapshot; preference snapshots also refresh
catalog visibility so an external visibility edit does not leave a stale Settings projection.

Software Updates in global Settings shows the installed version, manual checking,
automatic-check preference. The App update channel is stable-only. The helper receives
`AppUpdatePresentation` snapshots and forwards commands to the app-owned `AppUpdateService`; the main menu and
Settings use that one Sparkle controller and its preferences.
Presentation receives values/bindings/callbacks and Canvas remains inert. Builds without
an enabled updater show an unavailable explanation and disable update controls; a disabled
check button is not a claim that the installed version is current. Release qualification
and public feed activation remain owned by the [release pipeline](RELEASE_PIPELINE.md).

`SpiraSettingsRows`, `SpiraSettingsSelectRow` own reusable
rows, switches, menus and sections. Labels/help wrap; native controls retain localized
accessibility labels. Author-locked choices and custom values stay explicit. Detailed
numeric geometry and response settings remain available through the developer API.
Value-range navigation and its minimum/maximum editors use the shared icon rows.
Continuous response presents Slow/Standard/Fast without an explanatory subtitle;
mapping recommendations are a compact selector without a separate help paragraph.
`SpiraSettingsMenu` owns the selected label, trailing downward chevron, hit area,
selection marks, disabled options and accessibility for compact menus. Select rows
and mapping recommendations compose this same component; callers supply typed
resources or already-localized package labels and retain validated mutations.

Gesture Detail opens with the resolved function name and Change function entry, without
source-status captions or a repeated paragraph explaining slide/release behavior.
Operation summaries show their method without a repeated completion hint. Commands and the scalar/shuttle operation feel stay on the overview;
Trigger settings and Display and feedback are the two secondary settings pages. Custom
Stage/Tap layouts remain reachable beside their command assignments. Authored structure
shows Customize beside the command-section heading, while permitted response/feedback
parameters stay editable. There is no personal-template save action,
duplicate source footer or persistent immediate-save instruction.
Change function lists only compatible single-edge package templates; it cannot apply
an entire App configuration. Replacing a template or creating a custom version opens a
confirmation capturing the binding and source content; cancel drops the draft, stale
inputs reject, and successful persistence returns to the overview. Customization uses a
native alert with a single sentence about retaining settings and enabling editing.
It has Cancel/Convert to custom actions; a failed save reports inline on the overview. Its entry disappears after accepted conversion and the
commands become editable in place. Template replacement retains its separate review. No source conversion
is hidden in a field edit.

Content Library browses package App configurations, gesture templates and package sources. Search
spans all three and groups results by kind; names, descriptions, associated App names and
contained command/template names are searchable. The card and inspector state whether an
item applies to multiple positions or one position. Single-template use selects its App
and edge; App configuration use targets its declared App, explicitly reviews Keep/Replace
choices, and disables submission when nothing is selected. The existing atomic candidate
and store validation preserve other edges, disabled state and global Dial preferences.

The Change function page also offers staged swipe, tap or continuous swipe for custom bindings.
`GestureOperation.preparing` clears incompatible mode settings and initializes valid empty
motion structure. Tap returns a prepared draft to the ordinary action composer; its first
action and trigger persist together only after confirmation. Zone settings own Stage count/boundary summaries and Tap layout/count/boundary summaries.
Both are reached beside the command assignments on the overview. Operation switches and zone counts use a local
review draft before saving; Tap activation and its first action still commit together.
Trigger owns coverage, movement origin, timing and start-area geometry; Operation feel owns
sensitivity and neutral distance; Feedback owns haptics and edge pointer policy.
`GestureTriggerSettingsView.Scope` composes activation, Tap layout and Tap effects through
one validated trigger editor. The shared component preview covers regions, value adjustment,
shuttle and Dial with memory-only state. Top-shuttle feedback previews also exercise
reverse/neutral/forward request labels through the same inert tier mapper. Active contact
geometry stays on its captured binding while forms show newly saved values; this remains
true with hidden contact markers. The next contact adopts the edited configuration.

`GestureDetailPresentation` projects source, availability and resolved execution without
owning mutable configuration. Authored structure remains read-only; Interaction links to
Source and templates for an explicit editable copy. That source page shows provenance,
applies a complete template, creates a custom copy or saves a personal snapshot. Conversion
and application return to the overview only after accepted persistence; rejection retains
the source page. Unavailable recipes cannot be converted or silently assigned a new mode.

The action composer distinguishes Create new action (capability categories/search) from
Reuse settings (My action presets and Copy settings from another position). Both paths open
the same local settings draft and share confirmation/cancellation semantics. Discovery-only
catalog previews can omit the creation heading; this does not add another action store or
change main App routing.

Template categories and template choices use shared untitled navigation sections;
category rows adjoin without extra spacing, while choice summaries can wrap.
These cards own insets without adding standalone row padding. Value-range editing stays
a simple minimum/maximum pair.
Category rows navigate and retain their chevron. Template and personal snapshot
choices use `SpiraSettingsChoiceRow`, sharing icon/label geometry with ordinary
settings rows. They apply directly and return to the overview without a navigation
chevron; the current template reference has a checkmark and selected accessibility
trait. Selection uses provider/template/version identity rather than display names.
Template application callbacks return success from the validated persistence owner;
only success returns to the overview. Library application likewise navigates to the
gesture only after success. Rejection keeps the selection page and current
configuration intact, with the existing workspace error message.
Gesture and Dial Detail use a fixed header with 12-point vertical and 16-point horizontal
insets, followed by the overview divider. The page stack has no inter-item gap: the
scroll viewport begins immediately below the header/divider. `ScrollView.contentMargins`
owns 16-point content insets on all sides; the indicator stays at the viewport edge and
content can scroll through its top/bottom margins. Do not inset the scroll viewport with
outer padding or insert fixed spacing below the divider. Page-stack clipping remains
responsible for horizontal navigation transitions, not content spacing.
`GestureDetailMetrics` owns page/group/content gaps; navigation rows own their hit
height. Sections establish the navigation-row placement environment so contained rows
omit standalone vertical padding. Standard sections own 16-point insets; navigation
sections retain 16-point horizontal and 8-point vertical insets, with adjoining rows
and no internal divider. All navigation rows keep a minimum 44-point hit target.
Independent rows retain their 6-point vertical padding. These responsibilities are
not applied twice to each row.
Command zones use `DirectionalStageRows`, with a custom 28-point direction rail spanning
the full height of each command stack and a centered 12-point arrow. The stack determines
the rail height; this layout does not use a Settings row or a fixed-height icon tile.
An 8-point gap separates the rail from its command rows inside the owning Commands section:
left then right for horizontal gestures, up then down for vertical gestures. Horizontal
lists display left stages far-to-near (3, 2, 1) and right stages near-to-far (1, 2, 3).
Vertical lists retain near-to-far order on both sides. This is display order only;
each row retains its original stage index and command binding.
The overview labels its assignments Zones and effects, independent of source.
Each command shows a compact ordinal, its authored function icon and name;
directions are not repeated in every row. These custom command rows have a 36-point
minimum height, 2-point row gaps, and 6-point horizontal/4-point vertical content insets.
Selection uses only an accent background, with a persistent tint after the brief pulse
and no outline. Detail uses
the shared canvas background so the directional section surfaces remain distinct. Spatial HUD
and trackpad geometry retain their own projection; list order does not change gesture
execution, stored references or selection identities.
`GestureDetailComponents` owns the common section treatment and directional rows;
all operation types use the same icon/name treatment. Author policy
still determines editable controls; conversion to custom precedes structural edits.

Model clicks and Detail feedback share a transient `GestureStageSelection` containing
the near-to-far index and direction. Each model zone carries this identity from the
resolved layout; highlighting and scroll anchors compare the whole value. Selecting
a region never changes configuration or executes an action. No preview zone is selected
until a click; navigation clears it, and reducing the count clamps the index while
retaining its direction. Testing converts signed diagnostic indexes to the same value,
with neutral clearing the stage selection. The model omits the dashed activation-bounds
rectangle; recognition bounds and contact/tap feedback remain available independently.

`SpiraWorkspaceMetrics` owns sizing for live windows and Canvas: minimum content area
1024 × 700, default 1180 × 800; bottom navigation is outside scrolling content. Omitted
slots reserve no column space. The trackpad fits its viewport; editor/list content scrolls.
Use minimum, standard, short and wide Canvas variants to check layout and long labels.

For window customization, apply a starter, convert it to custom, then open a Stage
assignment and edit its assigned action. Geometric window commands offer “Customize
proportions”; the custom layout editor exposes width, height, alignment and outer
margin without an effect illustration. The full-screen and restore commands remain
separate actions. Personal action copies retain localized built-in name provenance
until the name is edited; name provenance does not determine library ownership.

Reusable gesture content comes from SDK packages. Applying a package template or
customizing the current gesture retains the existing validation and persistence flow;
there is no personal gesture-template collection. Copy semantics and geometry units
belong to the [gesture contract](../GESTURE_CONTRACT.md#native-window-command-contract).

The Action editor is a shared sheet for Stage and library entry points. Its configuration
section retains an editable name, icon and function-type selector; provider slots can
lock that selector when their contract requires it. Parameters use the same
`SpiraSettingsSection`, `SpiraSettingsRow` and `SpiraSettingsControlRow` primitives as
Gesture Detail. Action activation and Dial assignment are not editor controls. All
one-shot actions are eligible for the Dial's existing-action picker; its slots remain
owned by Dial settings. Editing an action preserves assignments; completing a local-setup placeholder makes
that action available without a separate activation step. Switching an action to a
scalar removes incompatible Dial slots across profiles without changing other slots.

## Action icons

Icons belong to the package/function author. The native Action editor exposes name,
availability and functional parameters; it has no icon selection, symbol browser or
image-import entry. The name/availability disclosure reflects those actual fields.
Developers and Agents define resources through the
[file-first authoring workflow](../EXTENSION_AUTHORING.md#file-first-workflow-for-developers-and-agents).

`SpiraIcon` owns symbol and outlined SVG identity, prepared geometry and viewport clipping.
It supplies native symbol availability checks and `bolt.fill`
fallback without rewriting resources or changing execution. Lists, gesture command rows,
model labels and the HUD use the same authored icon for every operation type.
`SpiraSettingsIconTile` owns the shared rounded-rectangle surface and proportional corner
radius; `SpiraSettingsIcon` owns the captured pair and shared semantic state mapping.
There are no action-specific compatibility aliases. Settings uses the same
insets and aspect-fit content size for symbols and monochrome SVG. Ordinary settings symbols use the same tile primitive. Compact command
rows use 24-point tiles, ordinary rows use 32 and larger preset rows use 40. Model labels,
Dial bubbles and feedback retain their own containers around the shared bare renderer.
Rows own layout and interaction; window parameter editors contain functional fields only.
There is no separate effect renderer, per-user display-mode selector or preview asset.

Applied Actions retain validated embedded bytes independently of package source files.
SDK payload limits are in
[Icons.swift](../../Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/Icons.swift);
whole-document validation also bounds total retained SVG source bytes. The public
[CustomIcons example](../../Packages/SpiraExtensionKit/Examples/CustomIcons/manifest.json)
owns the authored resources. The single `--detail-content-only --single` capture renders
the real Gesture Detail with isolated memory data. Package/document readers follow
[version policy](../GESTURE_CONTRACT.md#current-versions-and-rejection-policy).

Action names use a trailing text field. Action type, window command and alignment
choices use `SpiraSettingsSelectRow`. The foreground shortcut note explains execution
context, while Test target names only the captured diagnostic App. It is not an App
applicability editor; per-App configuration belongs to profile overrides.

## Author-source fixtures

Main and helper Settings compose native package content. Saved author sources live in
configuration data; there is no independent offline repository or Debug package manager.
Author-file import opens source-only review; confirmed sources appear once in the
Content Library. Applying a saved kit, recipe or operation is an explicit native action.
Profile/configuration transfer remains separate.

The Optional Packages list adds an available built-in source in one action. An eligible
single-App Dial shows its destination and ordered actions on the package detail. Apply
commits to an App with no stored Dial; a stored Dial exposes one before-and-after comparison
and Replace. This includes an empty local Dial and a disabled Dial with retained settings.
The Codex Canvas scenarios cover Add, direct Apply and a disabled stored Dial comparison.

SettingsAuthorCanvasFixtures in SettingsCanvasFixtures owns the inert library,
source-review and authored-configuration helpers used by Canvas and the optional preview
tool. These fixtures never write the product configuration. The retired --packages-only
repository-screen capture is removed; ordinary package-flow captures use existing
content-library/source-review scenarios.

## Semantic colors

`UI/DesignSystem/SpiraColors.swift` owns dynamic light/dark colors; it has no upstream
runtime dependency. Use semantic canvas/surface, content hierarchy and accent/status
roles rather than local RGB copies. Pair fills/containers with their matching `on…`
content token; use `accentContent` for readable accent text on neutral surfaces.

Light surfaces rise from a mist-gray canvas to gray-white content and brighter elevated
surfaces; large surfaces avoid pure white. Dark surfaces rise through charcoal.

The presentation container scopes the raised `settingsSurfaceHierarchy` to the Dial,
Stage and Continuous inspector, including its subpages. Editor backgrounds, shared
section cards and neutral icon tiles consume those placement roles; other settings
retain standard surfaces. Light Detail uses `#EAEDEA` beneath `#FAFBF8` cards; dark
Detail uses `#2A3033` beneath `#353D40` cards. This hierarchy adds no shadows or outlines.
The six light/dark Canvas cases and `--detail-surfaces-only` native captures use the
production defaults. Foreground/accent colors, Dial glass and trackpad materials
retain their existing styles.

Controls, selection, preparation and active gesture feedback share one muted ink-blue
accent across both appearances, with deeper light-mode tones and brighter dark-mode
tones. Ordinary help stays neutral; success, warning and danger colors communicate
exceptional status rather than additional accent themes.

The trackpad backdrop and overlay/contact roles also live there; views consume the
semantic colors directly and RealityKit resolves the hosting view's appearance. Device selection
and contacts keep fixed ink-blue tones over the white illustration in either appearance.
The Command Dial glass composition remains a fixed dark surface and resolves the same
ink-blue accent using the brighter dark `accentContent` role for selected glyphs and
pointers. Use the color gallery's Light & Dark Canvas
and the full Settings Canvas to inspect contrast and appearance.

## Preview and runtime isolation

Each Canvas owns independent memory state. It does not write preferences, open dialogs,
request permissions, register input or execute actions. RuntimeEnvironment also rejects
Xcode preview hosts before app startup and input-service effects. The Settings helper
also skips endpoint connection, connection-error dialogs and live shutdown in Preview;
AppCoordinator's input
controller is lazy. Presentation mocks do not replace these startup guards.

Choose visual evidence by review scope. A local cosmetic edit starts with the affected
component preview; page hierarchy uses only the relevant Settings page and representative
state. Cross-language, cross-state and light/dark capture matrices belong to explicitly
selected integration review, rather than every UI iteration. If the existing capture
scenario is broader than the requested review, use the component Canvas or the installed
App for focused manual review instead of automatically running that entire batch.

Use component `#Preview`, then the shared Settings Canvas for everyday UI work.
`GestureEditorView.swift` has explicit volume, brightness and window Detail previews
at 360 × 800 using the embedded editor. Volume/brightness cover smooth bounded
templates plus their custom states; windows cover horizontal split, vertical split,
fill/restore and a custom layout. Each feature also has a dark variant, and a disabled
gesture fixture remains available. These previews use State-backed feature models,
so template selection, custom conversion and allowed edits are interactive in memory.
`GestureDetailPreviewScenario` in `SettingsCanvasFixtures.swift` owns the shared fixture
setup: apply the real template with its action dependencies, then optionally convert
to custom. The corresponding named previews in `SettingsWorkspacePreviews.swift` render the same
three features in the complete workspace. Neither setup acquires live services.
`./dev check edit --path Tools/SettingsPreview/validate_architecture.py` audits selected isolation
boundaries. The [standalone tool](../../Tools/SettingsPreview/README.md) is optional and
requires an explicit build/open/capture mode; it is not a daily prerequisite.

## Trackpad presentation and real contacts

The shared `UI/Settings/Trackpad` surface owns presentation, pure calibrated geometry,
RealityKit rendering and bounded motion. Loading/error states occupy the same viewport;
retry is local. Scene loading uses generation guards. Hidden windows stop rendering;
closing releases observation, scene resources and pending tasks. See
[trackpad architecture](TRACKPAD_3D_ARCHITECTURE.md) for projection and lifecycle contracts.

Live model composition subscribes to a passive branch of the app's existing hardware
source. Real contacts appear as translucent feedback spheres without trails; observation
never changes the selected editor or executes effects. Canvas has no live source.
Region edits affect the next contact. Geometry and recognition share resolved trigger
and command region data; [trigger rules](GESTURE_TRIGGERS.md) own activation semantics.

Normal gesture pages and onboarding use passive touch observation through
`TrackpadObservationTransport` and `TrackpadTouchDisplayModel`. The display subscribes
only while visible; profile changes restart its generation and late callbacks are rejected.
Only App composition owns `TrackpadManager.onFrame`. Observation does not acquire input
ownership, execute providers or save raw frames. Updates are coalesced to about 30 Hz,
with terminal contact states delivered immediately. Closing Settings cancels subscriptions.
The production renderer and its Canvas previews share contact entities, recognition
snapshots and measured geometry. Scene lifecycle tests assert actual model/ARView release.

## Entry and verification

`SpiraEntryView` is the single app entry window for startup, menu bar, Preferences and
reopen. First-run setup and repair belong to the app-scoped readiness coordinator;
permission loss preserves an open editor with a repair banner. See
[app entry](ONBOARDING_AND_APP_ENTRY.md) for permission/contact gating and recovery.

The Settings helper's window responder chain handles Command-W through the normal
window-close lifecycle. Command-Q sends the typed quit command to the main App,
which shuts down input and its helper. Views consume key equivalents first, so an
active shortcut recorder can capture either combination instead of closing or quitting.

Automated checks cover geometry, feature mutations, preview isolation and recorder
lifecycle. Hardware feel, permission panels and rendered three-language layout still
require actual device/Canvas observation. Subtitle budgets belong to
`Tools/Localization/subtitle_limits.json`; their checks do not prove rendered line counts.

## Onboarding composition and assets

`UI/Onboarding/OnboardingCanvasPreview.swift` supplies all three stages, partial-permission,
repair, disconnected-device, stopped-event-tap, confirmed-contact and revoked-verification
fixtures. Xcode exposes three fixed page Previews: Welcome, Permissions and Verify Input,
plus a Flow · Transitions composition. The flow picker updates one persistent
model from the same snapshot factory, preserving the shell and Metal timeline between pages. Use Canvas appearance controls for light/dark rather than separate Preview
declarations; exceptional states remain available to the capture fixtures. The shared
Settings Canvas also exposes the three entry pages and confirmed-touch state. Fixtures
use main-service-shaped snapshots without acquiring permission, hardware or persistence.
The actual entry window minimum is 1024 × 700; a separate 760-point composition exercises
narrow reflow. `OnboardingShell` owns the shared brand/progress header, scrolling content column,
error presentation, action-dock spacing and edge-to-edge Metal field. Full setup and
focused permission recovery compose that shell; page hosts supply content and commands.
Page changes use a 0.32-second fade with a 10-point vertical offset; Reduce Motion disables
this transition animation. Permissions groups a 76-point ultralight shield with its heading, separated from the
neutral permission cards by a 40-point gap.
Progress has no visible stage text, while VoiceOver retains the stage label. There is
no skip callback in the view API or private readiness protocol. Every first-run stage,
including an already-authorized Permissions page, is visited before verified finish.
Every stage uses one central column over an edge-to-edge Metal field.
The header and action dock stay fixed while longer content scrolls. Welcome uses one
small illustrative device; permissions presents two separate cards with translucent solid-color fills and no outline strokes. Each trailing capsule
shows a System Settings action while access is missing, or a success status once granted. Continue stays disabled until both grants. The heading subtitle, return hint and help disclosure are omitted; each card has a short
purpose subtitle and colored icons, titles and actions over neutral fills. There is no selected permission card or mock System
Settings window. Confirmed touch enables the final Gesture Settings handoff on the verification page.
The first workspace handoff shows a dismissible menu-bar return hint. Glass material belongs to controls and the actual contact surface rather
than a surrounding illustration panel. Progress never waits for decorative motion.

`OnboardingVisualStage` owns one full-window SwiftUI stitchable Metal color effect
behind the complete onboarding composition. Both appearances share a slowly breathing
wide, horizontally stretched halo with flowing ribbons, centered along the bottom edge to keep the reading region
quiet. This retains the original analytic ring geometry. The host resolves canvas,
elevated surface, accent fill/container and success/warning container colors directly
from `SpiraColors` for the local appearance, outside the frame callback. The shader
extends ink blue into mist blue and mint by mixing these roles, rather than maintaining
a separate RGB palette. Light mode uses a gray ground and brighter elevated-surface
highlights; dark mode uses charcoal and luminous blue/teal. Geometry and motion stay
identical between appearances, with only pigment and intensity adapting. A broad halo,
colored band and narrow luminous crest give the ring depth. Two bounded radial waves
and a traveling highlight expose the motion without animated noise; mint derives from
the success-container hue lifted to the accent's peak brightness.
Status washes stay subtle;
text and icons carry the actual readiness state. It has no blur stack, textures or
separate renderer lifetime. Its animation schedule is capped at 30 Hz, pauses when removed or the scene
is backgrounded, and freezes both the shader and illustrative contacts for Reduced Motion.
Real contact evidence and readiness remain authoritative; decorative motion cannot
confirm setup. `onboardingVisualTime` supplies a fixed phase for comparable screenshots.
The native helper target compiles `OnboardingAtmosphere.metal`; the isolated Preview
compiler explicitly packages the same shader in `default.metallib`.

Welcome composes the production `TrackpadSurfaceView` model with `CommandRingInlineView`,
which crops the host canvas around `CommandRingView` using its own presentation plan.
The model's explicit transparent-background option blends it into the Metal field;
Settings retains its normal canvas background. Editing controls and live touch observation
are disabled for the illustration. `OnboardingDialFrame` supplies one deterministic clock
for contact rotation, reveal, selection, return and fade. The illustration omits preparation
countdowns and visible captions; its accessibility label still describes the demonstration.
`OnboardingDialDemonstration` uses the bundled starter Dial with the production `RingSession`
and `RingPresentation`, without a recognizer or provider. Contact coordinates use the
model's surface calibration and the shared renderer's opt-in illustration style (larger ink cores); they never enter readiness or count as verification evidence.
The existing onboarding timeline owns scheduling and capture phase. Native window
occlusion pauses playback in AppKit hosts; it does not rely on SwiftUI scene phase.
Welcome derives the Dial and touch illustration directly from each timeline value,
without waiting for a time-change callback;
Reduced Motion holds a selected frame. The accessibility label identifies two-finger rotation as an illustration. The former
`Resources/Onboarding/OnboardingHero.png` remains a retained source asset, without a
runtime role in the new composition. Do not reintroduce it as another nested card.
The verification device renders real contacts in production; Canvas shows two gently
moving sample contacts through its existing preview-rendering environment, without changing
readiness. Its dimensions and contact mapping retain the shared calibration. The larger
620 × 420 stage keeps only the icon-bearing status hint below the model.
`TrackpadContactSurface` shares the production renderer, live contact entities and bounded
pointer-drag tilt. `TrackpadProjectedSurface` owns the camera projection for native bands.
The circular confirmation stamp is a transparent RealityKit plane on the calibrated glass,
below live contact entities, so contacts occlude it and both follow the same model pose.
Its symbol uses light weight with no backing fill, spans 52 mm and defaults to 40% opacity;
callers can adjust `confirmationOpacity` without changing readiness.
Confirmation is supplied by main-owned fresh-touch readiness, never inferred by the renderer.
Recovery sheets keep their full instructional schematic.

The recovery schematic in `SpiraOnboardingView` is a native localized composition rather
than a macOS screenshot. Keep its illustration label visible and distinguish the example
switch from actual access cards. First-use permission instructions use the same localized
path/version fallback and missing-entry guidance without duplicating that schematic.
The workspace return hint describes the existing click-to-open menu-bar behavior.

For this image-heavy flow, the optional SettingsPreview `--onboarding-only` capture mode
renders all stages and state variants in three languages using the same production tree.
It uses the asynchronous capture path and requires the welcome model to finish loading
and produce a visible frame; the fixed welcome phase shows a ready Dial selection.
It packages the production shader. Add `--native` to inspect WindowServer-rendered controls
in an actual inert window. Verification uses the shared 3D trackpad model and real contact renderer; its component
preview supplies synthetic fingers without changing the completion gate. Add
`--capture-language zh-Hant` (also `zh-Hans` or `en`) for a bounded review; add
`--reduce-motion` for the static phase. `--open --onboarding-only` provides a live,
inert three-page review with a separate scenario selector. Xcode component Previews
remain the everyday iteration surface.
Captures do not prove real input, permission grants,
Canvas rendering or installed-build readiness. Current behavioral boundaries belong to
[app entry](ONBOARDING_AND_APP_ENTRY.md#visual-guide-and-first-use-handoff).

## Gesture feedback surfaces

The Edge Feedback HUD (Edge 手勢回饋浮層) uses an axis-aligned Capsule.
Dial and Edge share a fixed dark HUD style independent of the App’s automatic, light
or dark appearance. `FloatingFeedbackStyle` owns near-white primary content, gray-white
secondary content, 35% charcoal native glass tint and a muted 10% white gradient border.
The focus field adds an 8% black cover through the blur’s taper mask. Settings retains its
selected appearance. Both controls frame their foreground before applying native glass,
preserving the Dial pivot’s center during size changes. Edge adds a soft shadow. Only the action name and current value
remain visible; hold/slide/release guidance is an accessibility hint.
The Capsule's shape indicates the axis without a center guide line. Its interaction
center aligns with the initial mouse location, except when screen bounds require clamping.
Continuous control pulls a flat thumb from its neutral anchor through a deforming
neck; the thumb and neck share one neutral silhouette without lighting or shadow.
Stage uses a fixed-length rail with a centered neutral marker and two side areas.
Each side independently spaces its glyphs evenly from near to far; a single glyph
sits at that side’s midpoint. Horizontal positive stages appear right and vertical
positive stages appear above. The HUD arrangement does not change recognition
regions. Stage uses a single native circular marker behind discrete glyph slots.
Slots and their selected header use the authored function icon for all operation types. Live Stage selections also show a quiet, click-through desktop destination
outline; neutral and completion remove it. Restore uses the actual owned baseline,
without deriving a static glyph from window geometry. The horizontal
starter progresses from two thirds to half to one third as the finger travels outward.
The same window package also offers optional Four corners (near upper, far lower on
each side), Centered narrow window (half then third in either direction), and Center and
restore (up centers without resizing, down restores). Top/bottom split stays optional;
new presets do not replace an existing binding until explicitly applied. Position and
size springs restart from the presentation layer on interruption; Reduced Motion
sets final geometry directly. There are no stacked glass/halo circles. All sliding Track controls place the name
and value above a rail-only Capsule: a horizontal row for the horizontal rail
and stacked fixed-height rows for the vertical rail. Both use the same glass, foreground
colors, number size and cross-axis padding.
The native feedback and Dial share a floating container, with separate foreground
and focus-field sizes. All sliding Track controls use the same Capsule reference and defaults in native feedback
and Canvas: 16-point expansion per side, 120-point feather and an 8-point safety margin.
The full-strength field follows the visible Capsule. Header layout whitespace does
not enlarge it; the external title/readout lies in the surrounding feather. Zero
expansion matches the Capsule bounds in both axes (60-point cross-axis breadth). At screen edges the foreground keeps its anchor while
outlying background is trimmed. The region remains stable during drag. Both controllers
inject the shared blur preference. Component Canvas uses the same region and taper
with a public within-window material over its textured scene; its strength is chosen
by macOS rather than an exact Gaussian radius. Tap retains its combined
Capsule. Stage uses the shared external header and rail-only Capsule.
Component previews include textured backgrounds and live transitions; the optional
SettingsPreview `--edge-only` capture covers both axes, Stage and Tap in three languages.

`GestureFeedbackState.viewportSize` is shared by the native panel and its previews.
Reduced Motion removes selection animations. Interactive Edge previews support drag and replay. Drags in Canvas convert pixels through the actual rail geometry, then apply the binding’s
shared activation/response calculation. They do not emulate contact eligibility or
execute providers. Canvas uses `TrackFeedbackSimulationSession`, including smooth value
projection. `TrackFeedbackLayout` supplies the actual rail
length to both rendering and drag adapters. Canvas supplies inert bindings. Stage headers show
only the selected action; neutral state keeps an empty header. Continuous feedback
reaches each rail endpoint at approximately 59% of a value-range change from neutral
under the [gesture unit contract](../GESTURE_CONTRACT.md). Its circular cap
reserves only its radius at the rail ends; Stage retains its glyph-slot inset.
Dial Detail follows the same compact header and page spacing. Its overview contains
enablement, a compact Global/inherited/App-only scope summary, operation/completion summary,
ordered Actions, one Add entry and the common Trigger / Operation feel / Feedback / Source
navigation. Feedback contains Profile haptics; Source contains scope restoration and batch
creation. Operation feel opens the all-App shared preferences. Trigger describes the fixed
two-finger rotation input. See [shared interaction settings](../ARCHITECTURE.md#shared-interaction-settings)
for presentation, valid trigger choices and draft ownership. Scope explains that editing
an inherited Dial materializes the whole interaction. The ordinary action composer handles
creation and reuse. Batch App/Raycast setup selects the incoming menu items. Replacing a
saved App Dial or returning it to Global settings requires one confirmation with current and
resulting actions, enablement and haptics. An empty custom Dial and a disabled Dial with
saved content both count as stored. Quick setup applies directly for Global and for Apps
without stored Dial content. Assignment returns only after a successful save. Shared preferences contains hand,
sensitivity, pointer and appearance controls and identifies its all-App scope.
Rows retain action editing, visible removal menus and native reordering.
Action rows use the shared settings icon/label/accessory geometry, including authored
SVG icons and disabled state. The navigation card owns its insets; the native reorder
list has transparent rows without separators and measures row heights for wrapped names.
The Dial list adapter cancels macOS plain List's extra eight-point horizontal gutters,
so Action icons and the Add row share the section's 16-point alignment. Action labels
open the shared editor with a plain full-width button; their separate trailing menu
owns removal and alternate editing, with its native menu indicator hidden. Navigation
chevrons remain on actual subpage links, including Add and shared preferences.
An empty menu shows its message without reserving list space. Add uses the same
navigation-row geometry and remains disabled at five Actions. Scope is independent of
template provenance. Restoring global inheritance is an auxiliary action at the end, with
an explanation of the replaced App configuration. The shared-preferences entry identifies
its all-App scope before opening it. Action editing is labeled Edit action settings; it
never implies a shared mutable Action across positions.
Explicit Dial bubble clicks return Detail to its overview, locate the matching Action and pulse
its row using the same selection-focus and highlight components as Stage. Repeated
clicks retrigger the pulse; drag rotation only changes the inert Dial simulation.
Cancel clears row focus. Preview focus never persists or opens the Action editor.

`TrackpadDialPreview` in `DialConfigurationPreview.swift` uses production `RingSession`,
`CommandRingView`, focus bounds and motion at the projected central control. No flat
preview card replaces the 3D content. Hand changes preserve logical travel/selection;
spacing and sensitivity use injected preferences. The native preview omits the
focus backdrop so no HUD material or shade covers the 3D model. Shared native glass
bubbles and pivot use a small elevation shadow above the scene; the actual floating
Dial retains its configured background blur. Canvas stays memory-only.
The debug `TrackpadDialRenderingComparison` Canvas switches between embedded glass
and a passive native child panel above the same persistent 3D scene. Both use the same
production model, size, pivot, shadow, active control state and no focus backdrop.
The selected production Settings host is the native panel; the debug fixture can
override it to compare embedded rendering. In-memory bubble hit targets remain in
the scene because native panels ignore mouse events. Use the optional
SettingsPreview `--open --dial-rendering-comparison` flag to inspect it interactively;
`--capture-dir DIRECTORY --dial-rendering-comparison --native --light|--dark` captures
both hosts with RealityKit and child panels included.
The [gesture contract](../GESTURE_CONTRACT.md) owns hand/rotation behavior; Detail lists
retain stored action order.

`CommandRingPreviews.swift` owns
Replayable rotation and handedness scenarios. Its
shared fixtures use the same pure Dial session and snapshot conversion as production. These fixtures only mutate
in-memory presentation values and never execute Actions or register input.

### Settings helper lifetime

The live Settings workspace is hosted by the on-demand `SpiraSettings` helper. Canvas
continues to compose the same presentation with inert dependencies. Main-owned status,
configuration saves, permissions and updates use explicit service
transports; helper window closure terminates its render process. Reopening reads the
current acknowledged configuration rather than restoring a second persistent store.
See
[process boundaries](../ARCHITECTURE.md#settings-process-boundary) and
[full helper integration](../DEVELOPER_STORAGE.md#full-settings-helper-integration).

### Optional input plugins

General Settings includes the Drag Assistance card with the opt-in three-finger drag
release switch. Its information popover contains the macOS setup prerequisite,
continuation tradeoff and upstream attribution.
The switch uses the main-owned typed preference transport. General Settings component
previews and the shared Settings Canvas use memory-only state for the same card.
Execution and contact rules belong to the
[gesture contract](../GESTURE_CONTRACT.md#native-three-finger-drag-release).

### Gesture execution status

The workspace entry composition keeps runtime repair and Debug Mode notices above every
page, outside page scroll content. The helper waits for the main-owned snapshot after
commands. Application lifetime belongs to the
[App entry guide](ONBOARDING_AND_APP_ENTRY.md#menu-bar-operation), and execution readiness
belongs to [Architecture](../ARCHITECTURE.md#menu-bar-and-execution-readiness).

The full Settings Canvas uses the same entry composition and memory-only readiness,
with Debug Mode in Gestures, Settings and simultaneous permission-loss previews.
`Tools/SettingsPreview/run.sh --capture-dir DIRECTORY --execution-only --light`
captures Debug Mode and combined runtime issues in English, Simplified Chinese and
Traditional Chinese; add `--native` for visible preview-window captures. Fixtures do not
acquire input or write user settings.

The Content `AppProfileHeader` selects global or one App Profile. Its plus button chooses
an App and selects the existing Profile or creates one inheriting global. The current
Profile name appears in the header; there is no scope editor or multi-App membership.
Names and icons come from the injected presentation source, with bundle-ID and icon
fallbacks for uninstalled Apps. Canvas and standalone captures share fixed Safari/Finder
icon snapshots and perform no installed-App discovery.

The App gesture inspector uses `SpiraSettingsSelectRow` for inherit/custom/disabled.
Inherited behavior is visible but read-only; custom enables editing; disabled suppresses
the edge entirely, including global fallback. Global gestures retain their enable switch.
Changing App state resets inspector navigation so stale pages cannot bypass the choice.
Template/custom behavior source is a separate selector within custom settings. Dial
retains global inheritance and independent enablement. Matching and inheritance are
owned by the [gesture contract](../GESTURE_CONTRACT.md#application-applicability).

Dial inheritance labels and restore controls share the same “Inherit global” resource
as the App gesture selector.

## Two-entry Settings presentation

`SettingsPresentationView` uses the existing left icon rail with exactly two entries:
Gesture Settings and Detailed Settings. There is no horizontal primary Tab picker.
This is the Settings workspace shell: `SpiraNavigationRail` selects the primary workspace,
`SettingsDetailedWorkspace` composes its secondary sidebar and detail pane, and
`SettingsTemplateWorkspace` routes library selections to `SettingsPackageDetailView`.
The latter is a package detail, distinct from the applied gesture inspector.
Only the left navigation rail reserves height for native window controls. The root shell
fills the vertical window area; secondary lists, package details and gesture/Dial
inspectors add no title-bar safe-area compensation. Keep ordinary content insets inside
headers and scrolling bodies, and let the panes and scroll viewports reach both edges.
The detail sidebar groups general and permissions settings above one content library.
Built-in and external packages share the same saved entries, source review and removal.
Extensions provides search and template application. General includes the optional
three-finger drag release repair.

`TwoTabSettingsCanvas` now renders this production composition using one inert memory
document. Its fixture only selects Volume, Resolve or a settings scenario; it does not
implement a second sidebar, use switch or save path. Both live and Canvas flows use
`SettingsNavigationState`, `SettingsFeatureModel` and `SettingsContentUsesView`.
General Settings and permissions render their actual presentation groups.

The optional producer mode `--two-tab-only` retains its capture name and captures Volume,
Resolve and the main gesture workspace in eight languages; `--capture-language zh-Hant`
selects one language. Each frame records its route or selected edge and in-memory boundary.
Use the managed [UI capture workflow](../../Tools/SettingsPreview/README.md) for source
identity and cleanup. Images establish layout, not hardware gesture acceptance.

The [architecture boundary](../ARCHITECTURE.md#two-entry-settings-boundary) owns module
responsibilities; the [roadmap](../ROADMAP.md#source-library-and-application--remaining-acceptance)
owns remaining acceptance and follow-ups.

Gesture Settings retains the App/Global chooser, trackpad/edge design, Dial and a local
inspector. It answers where and how an interaction is used. Source attribution opens the
matching package within Detailed Settings, and a package use can navigate back to the
exact App/part. Tab changes preserve each workspace's independent browsing/selection state.

Detailed Settings uses a sidebar and selected-content pane. The sidebar groups App-wide
settings first (general, permissions), then built-in/external package entries.
Search, personal action presets and add/import remain reachable within this
workspace rather than separate primary tabs. Component previews retain inert development
scenarios without a product diagnostic workspace. Exact copy and sidebar ordering remain
Canvas design choices rather than new persisted identifiers.

A package detail presents identity and scope, offered edge gestures, offered Dial
configurations, provided commands, and a secondary source-management area. Expand one
recipe or use to see relevant settings. Selecting an unassigned recipe opens destination
and review; an assigned-use row names its App/part and shows actual enablement. Multiple
uses require choosing a concrete use before editing/toggling. Conflicting placement uses
the current explicit replacement review. Source saved/available, destination enabled and
UI visibility must not be combined into one package toggle.

Continuous uses expose native speed and an Advanced haptic toggle; other controls link
to the complete native gesture editor. Further simplification of window arrangements,
ratios and precise controls remains follow-up work. Defaults, validation, units and editors remain owned by Spira.
A package can offer supported defaults but cannot replace the host editor with arbitrary
UI. Use the same parameter components in either workspace; saves affect only the chosen
placement. A full copy of the trackpad designer is not embedded in every package page.

Disabled uses retain their configuration and remain discoverable in Detailed Settings.
Whether dormant choices are hidden from the everyday picker is a presentation candidate,
not a selected storage/execution change. Fixed spatial slots still need a clear
empty/disabled/assigned state in Gesture Settings. Neither hiding an item nor switching
tabs deletes attribution or enables a different action.

## Package-unit presentation

The two left primary entries remain Gesture Settings and Detailed Settings. The detail
sidebar contains General, Permissions and Extensions. A fixed Extensions header contains
Import Package and a local search field. Command-F focuses search. The query filters
acquired sources and available bundled offers by package name, summary, applicable app,
template name and gesture type. Empty result sections are hidden during search.
Built-in and external sources share a compact list with clickable rows. An update badge
marks eligible built-in sources. Update All is available outside search and opens one confirmation with the current and
offered versions and saves the batch as one source transaction. Individual updates live
in the package detail menu, where an imported source can be updated from a file.
Available packages use Add. Applying a gesture is a separate action from acquiring its
source. Selecting a package keeps Extensions selected in the sidebar. The detail uses
`SpiraPageStack` and the Back button in `SpiraPageHeader` to return to the retained list
with its query and scroll position. The detail shows
kits, templates and operations. Gesture Settings owns the applied settings. The
[package-unit architecture](../ARCHITECTURE.md#package-unit-architecture)
owns content/use responsibilities; [remaining acceptance](../ROADMAP.md#source-library-and-application--remaining-acceptance)
owns the deferred real-App and stable-publication gates. Do not create another independent mock Settings shell.

The acquired list shows one entry per functional package. Resolve is one entry; its
editing kit and shuttle recipe are children
inside that detail. Existing system-controls source content may group volume and
brightness in one unit; do not fabricate a source split for display. Built-in/source badges
explain origin without making duplicate navigation entries for one package.

`SettingsPackageDetailView` composes the package detail. `SettingsTemplateWorkspace`
has only the optional-offer list and the selected package detail; its former `detailOnly`
branch and mixed template/preset inspector are removed. `ContentLibraryView` is Debug-only,
retained as an explicit preview/test surface and has no formal Settings route. Package installation and
update buttons consume `NativePackageOffer` states from the same immutable catalog as
the package selectors; Views do not compare source versions. `NativeContentPackage+Presentation` owns native labels; Foundation configuration
adapters own kit and placement adaptation. Views do not register content, execute commands
or persist a second catalog.

A package detail begins with a leading-aligned title, optional introduction and author/version
line. Bundled and imported sources resolve these texts from the same manifest language
dictionaries through the SDK; missing summaries render no empty row.
The header owns 12-point vertical insets; the scrolling body starts 4 points below it,
with 20-point horizontal insets and 16-point section spacing. These are content insets,
not window safe-area compensation. The secondary sidebar uses 2-point row spacing,
6-point vertical row insets and a 30-point minimum height, allowing longer names to wrap.

The detail has two content areas:

1. Gesture templates: every supplied recipe appears once in a flat, always-visible list,
   including recipes referenced by kits. `SpiraGestureTemplateRow` shares icon, title and
   summary geometry with the Gesture Settings replacement picker. Package details omit
   per-row source attribution because the header owns it; the visibility column is
   labeled and uses checkboxes. `SpiraContentRow`
   owns layout; navigation wraps it in a Button, while management supplies an independent
   visibility Toggle and an Apply Template button. The button opens App and position
   selection before confirmation. The template's scope and supported positions determine
   which destinations are available. `SpiraIcon` renders SDK symbols/SVGs and
   `SpiraSettingsIcon` owns the settings tile. Template icons inherit from their package before the default hand
   symbol; the package header uses its authored icon or the shipping-box fallback.
   Each switch controls discovery in the Gesture
   Settings template picker. Detailed Settings retains the complete list. Visibility is a
   main-owned local preference keyed by provider/template identity, independent of source
   version, exported configuration and execution. Hiding an applied template keeps its
   definition available to the editor and leaves its gesture running.
2. Available operations: structurally complete operations use the same row geometry and show
   capability/provider information and each operation’s authored symbol or SVG icon. Content rows
   use spacing rather than separators. Selecting an operation stays in the ordinary native
   destination function picker rather than exposing a destination chooser here. Pending setup
   slots, such as Raycast direction fields, remain in the recipe connection editor and are
   omitted from this section and standalone selectors. Complete disabled commands remain listed.

Packages with kits expose “Apply App Configuration…” in the header. One kit opens the
existing destination review directly; multiple kits use a menu before that same review.
Import remains source-only. Source review shows counts and expandable lists of templates, configured operations
and kits, with identifier/license/host requirements in a separate disclosure. Its main
notice and acquisition action explain that adding a source preserves personal settings.
Kit selection places each part and its supplied content together in a checkbox row.
The destination is shown once; restricted packages show their required App instead of a
single-choice picker. Confirmation compares Current settings and After applying side
by side for each selected edge and Dial, including enablement, App inheritance and
haptics. Unselected parts are excluded. Existing disabled settings get a notice when
selected, and no-change selections cannot proceed.
An identical source shows “Already imported, no changes”, keeps saving disabled and shows
its version once. In the Kit review, local command paths use a disclosure: available system
commands start collapsed; custom paths or missing dependencies start expanded. The injected
local dependency check supplies availability; the View does not inspect files. Preview and
save still perform their existing command checks, and users can expand the paths to edit them.

The header menu opens package information (identifier and license) and offers update/removal
for every acquired package. Built-in and external sources follow the same removal rule. There is no usage list,
inline placement editor, bottom source block or package-origin marker/backlink in the gesture
inspector. Gesture Settings remains the only editor for applied parameters and enablement.
The removal confirmation explains that personal settings remain; deleting those settings
belongs in Gesture Settings.

Gesture kits remain source-defined suggested combinations of edge recipes and/or Dial
operations, used by the existing aggregate review/planner. The management detail does
not repeat them as an informational block or another visibility control; it presents the
concrete recipes and operations once.
No arbitrary nesting, new Module entity, embedded trackpad designer per package or
package-wide execution switch is selected. Personal collections and cross-package search
remain secondary tools in Detailed Settings. Native editors own speed, travel and
haptics; package definitions supply supported defaults and editing policy.

Action composition searches both built-in functions and available package operations,
including operation names, package names and stable IDs. Search matches expand directly;
ordinary browsing keeps package groups collapsible. Existing operation editors expose
“Change function…” in their action bar, except provider-locked slots. Dial overview omits
redundant scope information; its source page retains inheritance controls.

The shared production Canvas includes the bundled windows detail and a memory-only
library-to-application flow with an acquired window kit. Its commands are never run by Canvas.
`--two-tab-only --capture-language zh-Hant` captures the windows detail plus Gesture
Settings at the native minimum content size (1024 × 700). Use a representative long-copy
locale as a separate bounded review; the fixture owns the selected package scenarios and
the producer derives its expected frame count from that list. `--library-flow-only`
captures the library, source review, package detail, App/Global selection and App/Global
confirmation in all eight languages; `--capture-language zh-Hant` bounds it to seven
frames.

Single-template and kit confirmation share one before/after section based on the
prepared configuration. Staged command rows resolve the direction, ordinal and action
through the same mapping view as Gesture Settings. The
`--gesture-review-comparison-only` capture uses the same Safari edge in four frames:
inherited and custom in Gesture Settings, then the single-template and kit reviews.
The fixture checks the resolved stage mappings and enabled state before rendering.

Single-template and package-operation placement pickers share the App and position
navigation rows. They use one combined text label per button and hide decorative
icons and chevrons from accessibility. The feature continues to supply eligibility
and slot details. `--placement-picker-comparison-only` captures both App and position
pages with a universal window template and a Safari-scoped operation.

These captures and the component previews use the production Views and
memory-only dependencies, never personal settings. Resource coverage, image
layout, native persistence and actual gesture execution remain distinct observations.

## Function selection and local settings

Function selection is local to Dial items, custom Stage directions and custom Tap positions;
continuous positions show scalar functions. Search crosses function categories. Website,
App, shortcut, Raycast and local-script parameters are edited at the destination and
saved only after confirmation. Copy settings creates independent values; authored Raycast
slots retain their provider restriction.

The local action selector includes My action presets. The editor's bookmark opens a shared
header/form/action-bar sheet to save a new snapshot or update an existing preset. The collection
supports search, rename and confirmed deletion, shows capability/provider incompatibility and
allows local-setup imports to open for repair. Selecting a preset opens the ordinary settings
draft; only Save installs its independent local copy. Full gesture recipes remain in the Content
Library. Preview fixtures use memory-only collections and never populate the user's settings.

Detailed Settings projects the shared source library. Package details offer operations,
gestures and optional kit application; source updates and removal preserve all personal
settings. There is no repository management, usage index or scoped source switch. Gesture
Settings owns every adjustment to applied configuration. Kit application explicitly chooses
Global or an exact App, parts and replacements before confirmation; package scope limits
legal destinations. Preview does not create a Profile. Successful application opens its
destination. Source metadata does not authorize execution or determine editing permissions.

The Content Library has no App sidebar or active-Profile header. Built-in and personal
recipes share a selected-content inspector. Built-in browsing starts at categories and
pushes into a template list through the shared page stack. Personal templates remain a
flat collection. A separate search page searches titles, summaries and categories across
all built-in categories, or names within the personal scope. Browse scope, route, query
and content selection survive App changes and returning from other sections.

`TemplateOperationGuide` derives supported edges, stage order, continuous ranges and tap
zone bounds from the same recipe/local actions used when applying a template. The inspector
shows operation instructions, selectable gesture-zone diagrams and action mappings with
authored function icons. Functional values remain in the ordinary native editors. Tap targets take precedence
over dormant motion recipes; missing/local-setup and disabled actions stay explicit.
Axis-independent templates label the example orientation and defer the actual edge to
application. Stage diagrams communicate near-to-far order rather than configured travel
distances. Previews never execute actions, access the current window or persist settings.
Use template opens a local flow: App/Global → compatible gesture position → before/after
review → explicit apply. Universal templates offer existing Profiles and an App chooser.
An App-restricted template offers its exact destination even before a Profile exists.
The review reads the effective Global value for a new App, including a disabled position.
Confirmation creates the Profile and applies the selected position in one transaction.
Browsing, preparing a review, Back and Cancel never persist. Back and Cancel invalidate
pending preview results. After a source or configuration change, Review current settings
reloads the selection flow and requires another confirmation.
A successful apply opens that destination in Gestures. Personal rename/delete affect
only the saved collection; applied snapshots remain independent. Content browsing has
no global configured-action list or function-placement entrypoint. The two-entry rail hosts content under Detailed Settings; local action selectors retain
their destination editing routes.

The component previews in `ActionFunctionCatalog.swift`, the shared Settings Canvas and the
optional action-library capture scenarios render this same production composition with
inert dependencies. Stored ownership and copy/inheritance behavior belong to the
[gesture contract](../GESTURE_CONTRACT.md#local-action-settings-and-discovery).

## Appearance Canvas

The shared `SettingsWorkspacePreviews.swift` includes light/dark `AppearanceCanvasFixture`
previews for authored Edge/Dial icons, operation target-App fallback, disabled presentation
and shared SVG/package-palette presentation. Values are inert and use the production `SpiraIcon` renderer.
The `--appearance-only` capture route renders this same fixture across supported languages.
There is no user-facing appearance editor, image selection or reset entry. Author tool and
capture/display boundaries belong to the [architecture](../ARCHITECTURE.md#authored-appearance-display).
