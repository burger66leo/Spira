# Gesture contract

This document owns behavior, units, editing and reader policy. SDK schemas and validators
own field constraints; [Architecture](ARCHITECTURE.md) owns native boundaries.
Authors start with [authoring](EXTENSION_AUTHORING.md); editors use [the API](GESTURE_API.md).
Dial rotation remains a separate gesture family. Global Dial hand configuration is
captured at contact start: right uses clockwise travel, left uses counterclockwise
travel. Left mirrors the arc, pointer, dismissal and focus geometry around the pivot;
text and action icons remain upright. Both retain the stored action order and return
to neutral without execution. Changing the preference applies to the next contact;
physical edge bindings, thresholds and sensitivity are unchanged.

A valid discrete release submits its selected Action independently of feedback dismissal.
Dial collapse may continue while the Action runs; animation completion never authorizes
or resubmits an Action. Execution still rechecks captured target, Profile, foreground
and generation permits. Cancellation and neutral release do not submit an Action.

## Terms and ownership

| Term | Owner and meaning |
| --- | --- |
| Template definition | Author recipe, action references and editing policy |
| Applied gesture | Independent execution snapshot, descriptive source identity and explicit local editing policy for every bundled/imported package |
| Resolved layout | Native spatial regions, origin and signed command indexes |
| Value mapping | SDK bounds for smooth relative output |
| Selection | Neutral or a selected command region during contact |
| Session | Captured binding/target and live ownership; scalar sessions retain an initial value, shuttle sessions retain requested/issued command state |
| Execution outcome | Provider request acceptance or observed native value operation |

Bundled and imported package application both materialize an independent local snapshot.
`GestureBinding` directly stores `interaction`, `localActions`, `editingPolicy`,
required `scope` and optional `origin`. Policy controls editing; scope controls execution;
origin is descriptive. Source lookup is never required to execute or edit a local value.
There are no behavior variants or legacy reference resolver. Rejection and original-byte
preservation are described under [current versions](#current-versions-and-rejection-policy).

Each edge or Dial owns its complete `localActions` collection in memory and on disk.
References resolve inside that owner, IDs remain globally unique, and retained disabled
settings obey the same rules. Read projections, equality and encoding never allocate IDs
or repair ownership. Explicit copies and first inherited content edits clone and remap one
owner; later tuning and enable/disable preserve its IDs. Edge disable captures inherited
settings, while Dial disable is mode-only. Restoring inheritance removes the local owner.

Configuration previews and Settings model selection never execute an Action. Authoring
data, user overrides, derived output and live provider handles remain separate.

Package operation `name` remains the canonical author fallback. Optional `title` dictionaries
require nonempty English and nonempty translations. The SDK locale resolver supplies exact,
regional/language and English fallbacks; applied local Actions retain the dictionary. Display
language changes never rewrite stored names, IDs, commands or titles. A user rename clears
that local Action's authored title and built-in-name provenance. Bundled and imported labels
use this same policy; author data cannot claim trusted built-in provenance.

## Unified interaction definition

Current edges support centered segmented one-shot commands, continuous system volume, and Resolve shuttle. The
SDK accepts `mode: staged` with `stages` and `presentation: regions` or `rail`,
with one-shot operations. Selection and release execution are derived from the mode. The host fixes the trigger at each edge midpoint and owns its geometry.
An application-wide depth and length are inherited unless a gesture explicitly overrides
them. The same effective values feed recognition and presentation.

The user starts within the centered region, moves to preview a signed stage, and lifts
to execute the selected operation once. A neutral release or cancellation executes
nothing. Contact configuration remains captured for the interaction. Dial retains its
separate rotary selection and one-shot execution contract.

A volume session captures the initial device value on activation. Sliding updates that
value continuously relative to the fixed edge midpoint. Releasing outside the neutral
zone retains the last value. Returning to neutral and releasing, or cancelling the
contact, restores the initial value when the session still owns the device. External
changes or loss of device ownership prevent rollback from overwriting another actor.

### Dial and native rotation

An enabled effective Dial with at least one configured, enabled one-shot Action replaces
native rotation for the foreground App. This starts at native rotation begin, before the
Dial activation threshold; small rotations are reserved too. Native magnify/pinch events
pass through unchanged. Pinching cancels Dial selection without executing an Action.
A mixed rotate/pinch motion can therefore still zoom the target App.

App and CLI changes use the same effective Profile resolution, including Global inheritance,
explicit disable and inactive-Profile fallback. An empty or unusable Dial does not reserve
rotation. Disabling Dial or pausing Spira restores native rotation on the next native gesture;
a sequence already reserved drains through its end/cancel. Enabling never takes over a
native sequence already passing through.

Focus changes, configuration changes, input-session changes and event-tap interruption
invalidate pending Dial presentation and execution. An orphan native update without a begin
is passed through and cannot admit Dial for the current raw contact. A fresh contact is
required after cancellation. Unknown gesture subtypes are passed through.

Native events do not reliably identify the raw trackpad device. Rotation replacement is
foreground-App-wide across trackpads, while Dial recognition keeps its existing single-device
contact ownership. It does not promise independent native rotation on another trackpad.

## Supported routes

| Input | Current route | Update | Release / cancellation |
| --- | --- | --- | --- |
| Edge | Centered segmented one-shot commands | Preview selected stage | Execute once on valid release; neutral/cancellation executes none |
| Edge | Centered continuous system volume | Update volume as the finger moves | Retain on valid release; neutral or cancellation restores the captured initial value when ownership remains valid |
| Edge | Resolve shuttle using centered segmented selection | Immediately request signed playback tiers | Neutral, release or cancellation requests stop while the captured Resolve process remains foreground |
| Dial | Two-finger rotary one-shot commands | Preview selected item | Execute once on valid release; cancellation executes none |

Brightness, tap and custom edge triggers remain unavailable. One-shot routes support native windows, keyboard shortcuts, app launch, URLs, macOS Shortcuts, Raycast, and local commands; native shell and AppleScript actions remain local-only. Portable local commands are reviewed declarative executable-and-argument requests.

## Shuttle command sessions

The `mode: shuttle` definition derives immediate/stop behavior and carries `reverseActionID`, `stopActionID`,
`forwardActionID` in `control`. Physical travel and neutral distance belong to native binding-local `tuning`. It requires centered motion and three distinct enabled, configured keyboard-shortcut Actions with distinct
physical shortcuts. Scalar mappings, restore values and arbitrary timed sequences do
not apply. Action references resolve and remap with their owning binding/template.

The Resolve template uses J/K/L and horizontal centered-edge motion. Select it for the
upper edge of a Resolve App Profile; App identity remains in Profile routing. Timeline
keyboard focus and Resolve's matching shortcut assignments are prerequisites. Selecting
the template does not create a Profile or overwrite any existing binding automatically.
The current Settings surface shows the three command roles and permits sensitivity,
neutral band and arming edits; role replacement remains a configuration authoring edit.

Distance from the fixed edge midpoint outside `neutralDistance` is divided by `fullRangeDistance`
to select signed tiers 1, 2 and 3 (nominal 1×, 2× and 4×). Tier boundaries are one-third
and two-thirds with 0.035 normalized hysteresis; neutral is always zero immediately.
Preparation produces no commands and retains the fixed midpoint reference.
The HUD states the requested tier, never measured playback speed.

A first nonzero request establishes stop before playback. Same-direction increases
repeat the direction command; same-direction decreases stop and restart. Reversal
sends the opposite direction directly. Neutral and release cancel queued direction
commands and stop while the captured process remains foreground. No-op neutral or
already-stopped sessions do not send redundant stops. Focus loss ends the contact,
permits no further output and requires a real lift/new touch after returning. Resolve
may continue playback in the background; background stop is outside this MVP. There is
no activation or global-key cleanup fallback. Timing and runtime ownership belong to
[architecture](ARCHITECTURE.md#shuttle-execution); physical acceptance remains in the
[roadmap](ROADMAP.md#resolve-shuttle--remaining-physical-acceptance).

Command submission failures end the matching shuttle contact until release and use the
same failure panel as ordinary Actions. A failed release stop is reported after gesture
UI cleanup. Command errors and eligible cleanup-stop results remain distinct; stop failure
means stopping is unconfirmed. Suppression stays quiet, and stale/foreground-ineligible
results cannot interrupt a new contact. No automatic retry, focus recognition or background
stop is added. This reports event submission, not the target application's actual playback.

### Selected focus policy (not implemented)

The following rules retain a candidate Resolve shuttle focus contract, not a commitment
to build a complete focus architecture. The small read-only feasibility
validation is closed with limited evidence; full focus architecture and further edge-case
testing are deferred. Any simple guard needs a separate scope decision from that evidence. The current
runtime still has process-only guards; focused-element protection is not shipped. No stored
setting, template field or arbitrary focus macro is introduced. The default target scope is **Resolve's current native keyboard playback
target**, which can be a source or timeline viewer. It does not guarantee timeline-only
control and never silently selects a viewer, clicks a coordinate or sends a focus shortcut.
A timeline-only guarantee is deferred until a reliable semantic target and ownership
contract can be demonstrated. The existence of a native panel-selection command does not
prove that Spira can read back its result or bind subsequent keys to that viewer.

Keep two decisions independent:

| Decision | Meaning | Consequence |
| --- | --- | --- |
| Input safety: allowed | Fresh, coherent focus evidence identifies a supported non-editing playback context in the captured foreground process/window | May request J/K/L, subject to contact ownership |
| Input safety: blocked | Positive editable/secure-text, modal/dialog/sheet, menu/popup or other known incompatible context | No shuttle key, including initial or cleanup K |
| Input safety: unknown | Focus read fails, ownership is inconsistent, a required signal is unavailable, or a custom/opaque element has no qualified classification | No shuttle key; do not assume that missing evidence means non-editing |
| Viewer identity: timeline/source | A qualified adapter has independent semantic evidence for the active playback target | May describe that target; never infer it from group roles, coordinates or localized labels |
| Viewer identity: unknown | The playback viewer cannot be distinguished | Native-target scope can remain eligible **only if input safety is independently allowed**; never present this as confirmed timeline focus |

`AXTextField`, `AXTextArea`, secure/search text subroles, an editor descendant's known
text-input ancestor and editable combo/spin-entry contexts are blocking evidence. Numeric
entry, renaming, title/subtitle editing and search count as text input. A text role is not
made safe by a false/unsupported writable-value result. Conversely, a writable `AXValue`
can describe a slider or scroller, so it is not by itself a text-input test. Secure-input
state, when available through a supported platform signal, also blocks; never inspect
text contents, selected text, passwords or clipboard data to decide eligibility.

A positive window-modal flag, dialog/system-dialog/sheet role or ancestor, an active
menu/popup, or focus moving to another window blocks/invalidates ownership even if the
focused control is a non-text button. A false modal flag is only one piece of evidence:
a standard main window is not proof that no editor or custom dialog is active. Missing
optional attributes on non-window nodes are not automatically fatal, but missing required
window/editor evidence produces unknown. Empty window lists and a window's own AXFocused
flag must not replace the application's focused-window/focused-element references.

Bare `AXGroup`, `AXSplitGroup`, `AXUnknown`, a standard-window title, a visible viewer,
a selected viewer-display toggle or a lack of text roles do not authorize playback.
Generic containers need a version/layout-qualified semantic context classifier; the
current probe has not established a production allow rule for those contexts. Until it
does, they remain unknown. If the common Resolve interface cannot be classified reliably,
keep that context unsupported rather than adding manual calibration, a force-allow switch
or a saved screen rectangle. Do not promise complete coverage from a single Qt fixture.

At admission, collect bounded, read-only focus evidence and capture process identity,
focused window, focused element/context identity and its observation generation. Before
the initial K, every J/L increment or reversal, neutral K and release/cancellation K,
revalidate that same ownership and current input safety. An observer notification of
window/element/application change invalidates pending keys; a fresh read is still required
at the send boundary. Do not block an input event tap with AX queries or queue gestures
while waiting for a slow query. Cached allowed evidence cannot survive a read failure or
observation gap. Notifications and bounded reads must be qualified on actual Resolve;
separate AX reads and event posting do not provide an atomic focus-lock guarantee.

Once focus becomes blocked, unknown, changes window/context or loses observation
continuity, end that contact and cancel queued direction keys. Even a source-to-timeline
change between two otherwise safe contexts requires lift and a fresh contact; never
redirect an existing contact. Returning to the old element cannot resume it. Stop is sent
only if the captured context is still positively allowed and owned. Otherwise discard K
as well: playback may continue, and later feedback must say stopping was not confirmed.
Never restore focus, close a dialog, activate Resolve or send a global/background stop
as cleanup. The no-background-stop scope remains unchanged.

If focus classification is selected later, it must preserve distinct reasons such
as editable input, secure input, modal/menu context, unsupported context, focus read failure
and ownership change; it must not collapse unknown into allowed or a generic Bool. A later
HUD can explain what to leave/close/reselect once per contact, without implying that a
retry or click resolves an unsupported classifier. Exact user-facing copy and runtime
error propagation remain unimplemented. This candidate is not a prerequisite for ordinary
SDK shortcut Actions or feedback for observable command failures. Current scope lives in the
[Roadmap](ROADMAP.md#shuttle-focus-policy--deferred-candidate).

## Command regions

`GestureStageLayout` resolves both directions around the neutral region. Axis-positive
means right/up; negative means left/down. Near-to-far indexes start at one independently
on each side. Vertical presentation therefore orders upper regions far-to-near (3, 2, 1)
and lower regions near-to-far (1, 2, 3). Selection includes direction, so matching indexes
on opposite sides do not highlight together.
Stage HUD geometry reserves a central safe span that covers the projected cancel
region (at least 88 points wide), followed by 16 points of visible clearance before
each 32-point icon/selection slot. Neighboring slots retain at least 12 points of
clearance. Each side distributes its own slots evenly, independent of trigger
thresholds. The rail stays 432 points long for up to three slots per side and grows
for denser layouts; asymmetric layouts size to the denser side. Horizontal and
vertical HUDs share these measurements. Recognition thresholds do not change.
`GestureAxis` owns screen projection, drag translation and reading order for both
axes. Horizontal controls read left to right; vertical controls read top to bottom.
They never reinterpret a horizontal input as a vertical direction. Reading order
does not change direction identity or the near-to-far stage index.

Entering another region, returning to neutral or re-entering emits a selection transition.
Same-region motion updates diagnostic coordinates without dispatch. Hysteresis suppresses
boundary jitter; sampled jumps select only their destination. Only valid release dispatches.

## App preset composition

A package contains operations, independent typed Edge/Dial gestures, and optional flat configurations. An Edge gesture defines its centered interaction; a Dial gesture defines an ordered set of one through five configured one-shot operations. Both can be browsed, previewed and applied directly. A configuration only arranges references to gestures in the same package.

Applying selected parts copies complete independent local owners. Keep preserves existing/inherited settings. Replace captures new semantic content and uses fresh local IDs while retaining applicable local input preferences and effective enablement. Dial is directly editable and replaced as a complete group; removing its last operation retains its scope, origin, appearance and haptics. An all-Keep application creates no Profile.

The native composition boundary is in
[Architecture](ARCHITECTURE.md#app-preset-composition-boundary).

## Author package sources and usage

Content Library stores all acquired packages, including built-in delivery, in one
`sourceEntries` collection. Browsing and Cancel do not store anything. Source-only import
or update stores a validated source without creating an App Profile or altering personal
settings. An explicit add→apply transaction can do both atomically; application always
resolves the source from the resulting library and pins ID, version and content hash.

A package declares required scope: `universal`, or `applications` with a nonempty unique set of exact bundle identifiers. Every operation, gesture and configuration shares that restriction. Configurations contain no destination; the user chooses Global or an exact App,
selected parts and Keep/Replace before confirmation. A restricted source may only be
applied to an allowed App; restricted content cannot be applied to Global. Preview never creates a Profile; commit creates a missing destination
in the same transaction. Universal content remains selectable for either destination.

Applied gestures and Actions are independent local values. Editing policy, execution
scope and descriptive origin have separate owners. Customization removes author editing
locks while keeping scope and origin. Copy, extraction, presets, backup restore and
kit application preserve the effective restriction. A local Action extracted from a
restricted container inherits that restriction. Origin never authorizes execution or
requires a live package. Runtime validates the captured and actual foreground App/PID and
contact generation; A→B→A cannot revive a contact. Unknown identity cannot authorize a
restricted effect.

Only the package has a semantic version; operation, gesture and configuration IDs remain stable. Canonically identical source content is a no-op; file locators alone do not change identity. Changed content requires a strictly newer package release. Same-precedence changes and downgrades reject. Updates change the available source only. To adopt it, the
user explicitly selects destination and replacements again. Keep preserves personal edits;
Replace installs new content while retaining common input preferences, same-route tuning and disabled
state. Cross-route tuning uses host defaults; Dial retains local haptics. No automatic merge or tuning history.

Removing a source retains all personal settings, enablement, scope and descriptive origins.
Related settings are a read-only projection of stored interaction and referenced-operation
origins, not a history or a dependency. Each row identifies one stored Profile/Edge or
Profile/Dial owner; inherited content is not another applied copy. Recorded versions may
be older or mixed. Package detail can change the stored owner's whole-Dial enablement
through the existing settings command, including user-added items; individual operation
flags remain unchanged. The switch does not imply current execution eligibility.
Deleting operations or gestures is a separate edit in Gesture Settings. Removing a built-in
source is equally persistent; launch and bundled resource updates do not reinstall it.
Private backups preserve the complete library, local policy, scope and origins.

## Scalar units and adapter contract

> Deferred: brightness and custom scalar providers are not available in this batch; system volume is available.

Mapping bounds and absolute provider writes use `normalizedFraction` (0–1).
Trackpad geometry and normalized movement are spatial fractions; display percentages are
presentation values (0–100), never a second persisted mapping. Speed controls relative
travel through the configured output range, rather than fixed output percentage points
per distance. Narrowing that range reduces the output change for the same movement.
The gesture safe zone controls when effective movement begins; speed presets preserve it.

A host adapter captures a target once, reads its current absolute value, writes absolute
mapped values and reports availability. Volume captures an audio device; brightness
captures a display. Changing the default device/display does not redirect that session.
SDK `ScalarAdapterContract` describes units, capture, read/write, restoration and update
policy. It does not register third-party executable providers. An increment/decrement
shortcut cannot claim precise absolute values or restoration.

Sessions capture initial value and ownership. Consecutive identical mapped values are
deduplicated; providers write synchronously rather than queueing delayed writes or retries.
There is no advertised frequency limiter. Read/write failure, target loss and invalid input
stop updates. External drift ends ownership and prevents cancellation from overwriting an
external change. Successful cancellation restores the initial value only while owned;
terminal updates cannot resume. A failed write does not advance the displayed value.

## Editing policy and operations

> Centered one-shot stages, continuous system volume, Resolve shuttle, and Dial are available; other interactions remain deferred.

`ExtensionValueMappingPolicy` governs range edits on a smooth continuous mapping.
The mapping contains only normalized `minimum` and `maximum`; the sole editable field
is `range`. SDK validation and native mutation enforce the same policy. Settings exposes
one Range destination, while sensitivity and neutral distance remain local continuous tuning controls. The gesture’s safe zone owns
the motion threshold for both template and custom bindings.

Author `valueMappingPresets` recommend complete bounds rather than a mode or distribution.
Selecting one stores the bounds as the binding override, not the recommendation ID.
`valueMappingPolicy.constraints` bounds the permitted output envelope. Defaults,
recommendations, effective overrides and inactive retained snapshots all undergo validation.
There are no scalar levels, counts, distribution choices or scalar crossing haptics.

Package application captures defaults, constraints and recommendations from validated SDK
content into the applied snapshot. Both bundled and imported recipes store independent
execution, local Action identities and explicit editing policy, alongside separate native input preferences.
Source identity is descriptive; it does not resolve execution or determine edit permissions.
User mapping, speed, activation and Action pairings belong to the Profile/edge binding;
unchanged inherited values stay inherited. Output-range reset uses the stored scalar baseline; physical tuning reset uses the host route default pair. Explicit
conversion to custom retains effective execution and source identity, copies/remaps local
Actions, and clears editing restrictions, slot connections.
Device capture is runtime session state, not a portable preference or author-defined device.
The response explorer uses the production numeric mapper with local simulated input only;
it neither executes a provider nor measures physical gesture feel.
Convert an applied template to custom before replacing locked structure. Installation
and template application are separate explicit operations.

`GestureControlTarget.valueMapping`, parameter patches and trigger payloads edit a complete
prospective configuration. Preview validates without writing; application requires an
observed revision. No-ops preserve revision; inherited bindings gain local overrides only
when changed. Invalid edits leave the last valid configuration intact. Bundle resources supply starter content at launch; they do not rewrite stored snapshots.
Source updates or removal do not rewrite any applied snapshot. Import remaps action references consistently.

## Preference discovery and editing states

> Continuous-control preferences below apply to system volume; other scalar providers remain deferred.

`GesturePreferenceRegistry` projects the existing typed contracts into one read-only
version-2 discovery description. Definitions identify numeric/boolean parameters, the
structured value mapping and the structured trigger, with units, applicability, storage
and binding scope. Numeric defaults/bounds remain owned by `GestureParameterRegistry`;
composite values retain their typed models and schemas rather than arbitrary field bags.

Editing states use `editable`, `templateFixed`, `constrained`, `invalidValue` and
`notApplicable`, with original validator diagnostics. Mapping discovery exposes range,
recommendations and reset permission. It has no mode/distribution/level choices.
A no-op remains legal on a fixed range; every write is validated again.

Platform tuning describes only slow/standard/fast speeds for standard and volume calibrations.
The gesture binding’s `neutralDistance` owns the continuous safe zone. Its default is
10% of the trackpad axis and its editable range is 10–29%, owned by
`GestureParameterRegistry`. UI, CLI discovery, persistence and execution use that exact
value; there is no hidden lower-bound clamp. Smaller stored continuous values reject
validation without conversion. Stage geometry retains its separate fixed neutral contract. Selecting speed preserves the
safe zone and all trigger settings. Continuous control, template overrides and package
recipes have no independent `activationDistance` field; that retired field and parameter
are rejected without conversion. The CLI exposes `--neutral-distance` as a binding edit,
not a continuous template override. These are platform recommendations, not author policy. Discovery does not add persisted fields or a new mutation
protocol. Existing receipt fields remain available; `preferences.version` versions this
optional resolved description independently.

## Local action settings and discovery

> Edge placement supports one-shot stages, continuous system volume, and Resolve shuttle; other edge positions remain deferred. Dial one-shot editing remains available.

Functions are centrally discoverable; configured settings belong to the chosen position.
The function catalog groups native windows, volume, brightness, basic actions and advanced
local scripts. It contains capability definitions, not an inventory of users' URLs or scripts.
Command positions (Dial, Stage and Tap) accept one-shot Actions; continuous positions accept
scalar capabilities. A missing permission or device is runtime availability, not a missing
function definition. There is no AI Action kind; opening an AI service uses the ordinary URL
or application capability.

The Content Library browses reusable gesture recipes independently of the active App.
Use selects an App/Global scope and compatible gesture position, then reviews the captured
before/after configuration before an explicit apply. Cancellation does not write; a stale
configuration or source-definition snapshot is rejected. Applying changes only the chosen
position, creating a local override for inherited settings. Package sources remain unchanged. Basic Action configuration stays at its Dial/Tap/Stage position.

The native configuration document has no root `actions` array. Each explicit Dial and gesture
binding stores `localActions`; all references must resolve in that interaction. The host's
normalized Action index is an execution representation only. Action identities are unique
across explicit interaction owners; inherited Profiles resolve the global owner without
copying it. An authored template slot may drive several positions in its own recipe.
Ordinary position editing creates an independent setting even if another position has the
same value. Dial replacement preserves the item's identity; reordering changes only order.
Native custom Tap positions may be empty (empty action ID), like custom Stage positions;
empty positions never dispatch. Portable package authoring still requires assigned Tap IDs.

New and replacement settings remain editor drafts until explicit confirmation. Save validates
and persists the Action and its placement together against the captured configuration; cancel,
invalid drafts and failed/stale saves publish no partial setting. Removing a position, replacing
its Action or returning to inheritance removes settings with no remaining owner. Editing an
inherited Dial or gesture materializes the whole corresponding interaction and all its settings;
other inherited interactions keep following global changes. There is no per-item inheritance.
Explicit copying reuses values, never mutable references. `savedActionPresets` stores named
single-Action snapshots independently of the execution index and gesture-template collection.
Each application creates a new local Action, drops source template-slot metadata and retains
no preset link. Rename/update/delete of a collection entry never changes applied settings.
The action selector exposes this collection at Dial, Stage, Tap and compatible continuous
positions; provider-locked template slots retain their restrictions. Imported local-setup
snapshots open as incomplete drafts and cannot be saved to a position until configured.
Saving a preset is its own explicit transaction; cancelling the position draft does not undo
an explicitly saved collection entry. Collection-only edits do not invalidate an open position
draft, while changes to any other captured configuration field still reject a stale save.
Full backups include presets and apply the same sanitization, icon/document budgets and
collision handling as other saved content. Per-App exports include only their local settings.
Changing a custom interaction between staged swipe, tap and continuous swipe resets its
zones/effects and clears incompatible trigger settings. A new Tap operation remains a draft
until its first action is confirmed; cancellation/rejection leaves the original interaction
intact. Template-owned structure requires explicit conversion to a custom copy before mode
changes. Provenance and available operations are separate presentation concerns.
Linked global Action instances are not implemented.

Built-in gesture templates keep their exact definition reference, editing policy and local
Action mappings. Personal templates remain snapshots: applying copies their Actions, and
rename/update/delete of the saved entry does not rewrite applied instances. Bounds, response
speed and safe zones remain interaction settings rather than Action parameters.

## Action capability and result boundaries

> Capability descriptions do not enable deferred edge routes; one-shot stages, continuous volume, Resolve shuttle, and Dial are currently exposed.

SDK `ActionRegistry` owns command/scalar capability, supported routes, portable exposure,
parameter schemas and setup/completion requirements. Scalar Actions support only
`continuousValue` when enabled; command Actions support `stageCommand`. Tap remains deferred.
Keyboard shortcuts additionally support the closed `shuttleControl` session route.

`requested` confirms external handoff, including Raycast, app/URL/key/process requests.
It does not confirm external completion. Native window placement observes AX readback;
native scalar writes can observe their own operation. Suppression, unavailability and
failure remain distinct statuses. Window commands use their authored function icons in
Settings and feedback. There is no external window provider or
installation fallback.

`localCommand` is a one-shot package Action with an absolute executable and literal argv.
Optional `requiredFiles` declares required readable files; these declarations do not add
arguments or execute anything. Local preflight checks executable/readable regular files,
following runtime symlinks. Portable package validation stays independent of this Mac.
There is no implicit shell, authored environment or working-directory field. Existing
foreground ownership, eligibility and cancellation checks apply before dispatch. Its owned
process has a ten-second deadline. A zero exit establishes process success, not an observed
Calendar view change or other external UI effect. Private native backups retain the local payload.

## Native window command contract

The current package/API 16 exposes `windowCommand` with the closed command set and
`windowLayout` with validated layout parameters from the SDK registry.
The main App implements the sole window provider. Packages use matching format/API 17 and
`windowCommand` or `windowLayout`; there are no Rectangle action types, provider aliases, converters,
installation checks or URL handoffs. Native failure never selects another provider.
Native layout uses fixed horizontal left/right fractions even on portrait displays,
fixed top/bottom halves, four corner quarters, centered third/half columns and the
display work area for maximize. Centered narrow windows always retain the horizontal width
fraction, including portrait displays. Center-only placement preserves the captured
window’s current size, even when larger than the work area; it writes position only.
Repetition reapplies one layout; only `restore` restores. Target windows move only on
committed release. Custom layouts apply an outer margin; there are no target-window
animations. `enter-full-screen` and `exit-full-screen` are explicit, idempotent
AXFullScreen state commands, separate from `maximize` (fill the desktop work area).
They never toggle blindly or use a keyboard shortcut fallback. Ordinary geometry
commands reject fullscreen windows; exit explicitly before arranging them. Restore
can exit a fullscreen window owned by this provider and then restore its desktop baseline.
Custom layouts specify width and height as fractions of the available work area,
horizontal left/center/right alignment, vertical top/center/bottom alignment and an
outer margin in macOS points. The work area first reserves Dock, menu bar and the
visible Stage Manager strip, then the outer margin on all sides; fractions apply to
that inset area. The target is the focused window on its current display, never a
multi-window arrangement. Pixel rounding uses that display's scale. An exhausted
inset area is unavailable. App minimum-size constraints produce a constrained result
and retain alignment where the actual window fits; restore still owns the observed
frame. Settings/HUD thumbnails are illustrations of a 1440-point-wide desktop;
the passive desktop outline predicts the actual captured-window destination.

Converting an applied template to custom creates independent action copies and
remaps stages and trigger references. Editing them cannot change another gesture's
actions. Reusable gesture content is authored and validated through SDK packages.
The App retains per-position customization and independently applied settings; there is
no personal gesture-template collection or save/update workflow.

The horizontal starter
orders each side from two thirds through half to one third, near to far. Custom
recipes and copied custom/imported snapshots retain their own action order.

Work-area calculation starts with NSScreen.visibleFrame (Dock/menu-bar reservations).
When Stage Manager is enabled and its recent-app strip is configured always visible,
a stable 190-point reservation is applied on the strip side, following the pinned
Rectangle StageUtil preference conventions and stageSize default. An auto-hidden strip
reserves no space. This is a preference-based estimate, not a measured strip width;
missing preference values add no reservation. Preview and placement share this calculator.
Fullscreen previews use the display frame, bypassing the Stage Manager reservation;
macOS owns the actual fullscreen/Space geometry. Exit previews describe the transition
without promising an inferred returning frame. The bundled `focus` recipe selects
fill then fullscreen upward, exit then restore downward, near to far. The bundled
window recipes also include left/right splits, top/bottom splits, fill/restore,
quarters, centered narrow windows and center-only/restore. Fixed-size reading and
wide side variants are custom layouts, not separate bundled recipes.
The fill/restore starter has no outer margin; customize its fill Action as a
window layout to add margins rather than selecting a separate inset-focus recipe.

Capture the intended application's focused window at eligible contact recognition on a
bounded worker, and fail if capture is unavailable; do not substitute another window at release.
Self-process windows are unavailable: their AX writes would enter AppKit on the worker.
Before each write, validate permission, execution permit, process lifetime and focused
window equality. Native AX work uses a serial worker with one reserved operation and
no waiting action backlog and a 100 ms per-message timeout. Geometry work has a
0.5 second operation deadline; fullscreen and restore have a three-second deadline,
including bounded worker polling for the requested fullscreen state and a stable frame.
Focus, permission and execution permit remain validated throughout. An unavailable AX
focus read is not proof of a changed target: the reserved worker may re-read within the
same absolute deadline, without admitting another write until the original process/window
identity is verified. A known different application/window, permission loss or invalid
permit ends the operation immediately and cannot recover within that operation. Persistent
read unavailability returns an unverified timeout, never a fabricated target change.
AX write acceptance
alone is not success; an unobserved transition returns an unverified failure. Fullscreen
history tracks the observed state because macOS may continue adjusting the frame;
desktop history continues requiring a matching placed frame to reject manual moves.
The passive destination outline moves and resizes with a 160 ms ease-out transition
within one captured-window gesture. New selections retarget the currently drawn frame;
unchanged destinations do not restart it. First appearance, display changes and Reduce
Motion snap directly. Neutral, unavailable targets and gesture end immediately remove
the outline, cancel its timer and release its panel/view. Target-window AX placement
itself remains unanimated.
The same absolute deadline covers the executor reservation, fullscreen transition
and subsequent restore placement; no phase starts another timeout budget.
One committed command may continue its own in-flight capture within the same reservation,
so a fast tap never blocks the input queue waiting for AX. Another command cannot join
that reservation. The release deadline includes waiting for that capture.
The main/input queues receive completion asynchronously. No failed or expired command
is retried later. Canvas/Settings previews and configuration edits never capture or move a window.
During a live Stage contact, the selected native command shows a passive desktop
outline of its intended destination, below the HUD. It uses the captured target and
the same geometry as commit; application minimum sizes can still constrain placement.
Neutral, cancellation, release and unavailable/changed targets remove the outline.
Preview reads run on the bounded worker, reserve no backlog, never write a target and
never create or consume restore history. A release may continue its own preview
reservation. Restore outlines use the owned original baseline; without owned history
there is no invented destination.

A successful result requires position and size readback within one point of the target.
Constrained or partially written placement reports failure, while retaining actual
readback for restore ownership when available. Missing readback never claims success.
Preserve the frame before the first owned layout through later owned layouts. An external
frame change invalidates restore ownership and supplies a new baseline only on the next
layout. Restore without owned history does not write; successful restore consumes history.
History is memory-only, bounded and tied to process lifetime plus AX element equality,
never only a numeric PID or element hash.
Restore preserves an original display-spanning or partly offscreen frame while it still
intersects a current display work area; a completely unavailable baseline is not written.

## Events and lifecycle

Recognition is idle → recognizing → active → ended, with cancellation from recognizing
or active. Arming is metadata during recognition. A valid tap may end directly from
recognizing. A terminal session cannot resume before reset/new contact. Neutral is a
selection state, not a cancellation reason. Cleanup releases previews, input and pointer
capture even when provider execution fails. Commands dispatch at most once.

Loss of execution readiness cancels the active interaction and invalidates queued execution
effects. Continuous controls restore only while still owned, using the same cancellation
rules above. Restoring readiness requires completed/deferred setup and ready input;
contacts already down must all release before a new interaction is acquired. To stop using
Spira, quit the App. The [App entry guide](reference/ONBOARDING_AND_APP_ENTRY.md#menu-bar-operation)
owns menu presentation and application lifetime.

## Native three-finger drag release

The optional General Settings plugin is off by default. It assists macOS's existing
three-finger dragging; users enable that system feature themselves. For an uninterrupted
hardware contact sequence whose unfiltered peak count is exactly three, a real zero-contact
frame requests one left-button release at the current pointer position. This ends the
system's lift-and-reposition continuation window. It never sends a button-down and does
not independently prove that a native drag was in progress.

A Track-owned contact or a Dial candidate that has claimed native input rejects assistance
for the rest of that device's contact. Merely observing two fingers before the third lands
does not reject it. Counts above three, timeout frames, backward timestamps and gaps of
300 ms or more reject that sequence. Timeout rejection remains until real release. Counts
and rejection are per device; successful release requests share an 80 ms minimum interval
on the monotonic input clock. The platform can additionally refuse a release while Spira
owns suppression, pointer freezing or a swallowed button-down.

Assistance requires normal execution readiness, its own enabled preference and Debug Mode
off. Preference changes and loss of readiness cannot acquire an already observed
contact midway. Device-session reset and shutdown discard pending state. It is independent
of Profile gesture recipes, Actions and gesture timing. Synthetic Canvas
input never posts mouse events. Real Finder drops, text selection, multi-device input and
interleaving with Dial/Track still require hardware acceptance; automated state tests alone
do not establish their feel or macOS compatibility.

## Gesture timing

Edge and Dial accept input independently of payment, trial status, network and
credential storage. Authored stationary arming retains its movement tolerance.
Tap duration starts at contact. Dial opens on recognition. Stage commands commit
on release and cancellation leaves no queued action. Continuous controls respond
on the first eligible movement. Continuous execution deltas are expressed in standard-travel
units: dividing by `ContinuousControlTuning.standardTravel` yields a signed full-range
fraction. The binding applies safe-zone/initial-offset subtraction and speed once through
`ContinuousControlTuning.normalizedDelta`; editor/Preview conveniences delegate to
the immutable resolved binding rather than implementing another formula.
HUD presentation applies a visual gain of 0.85 to that fraction, with zero at the
rail center and approximately ±0.588 at its safe endpoints, then clamps beyond those
endpoints; it never reapplies binding speed. Visual endpoint saturation does not
clamp execution deltas. The same response calculation serves inert feedback simulations,
which execute no providers.

## Configuration reviews and cancellation

App and CLI configuration writes use the same typed command planner and host authority,
including Dial and personal presets. Ordinary inert Action drafts may survive unrelated
personal-preset collection edits; they revalidate all placement and source state before
preparation and preserve the latest collection. A retained reviewed candidate is different:
any configuration revision change makes confirmation stale. Confirmation never rebuilds
or silently rebases a reviewed candidate.

A discarded preview does not write. A cross-request confirmation is bound to the original
authorized session and candidate. Beginning a commit consumes the handle even if storage
fails; stale/expired reviews require a new preview. Cancellation before admission does
not consume it or persist anything. After admission, storage success/failure is
authoritative. A lost reply is an unknown outcome until readback, never proof of no write.

Restore replaces a complete native configuration, including every stored edge’s
trigger dimensions and package sources. Retired Profile, Dial and configuration share files are
rejected by the restore reader. Recovery/rebuild uses an
explicit reviewed disk token and preserves rejected raw bytes through the existing storage
recovery policy. Rejected versions are never converted or read as current settings.

## Edge trigger ownership

Each stored Global or App edge owns a required `triggerSize` containing normalized
`depth` and `length`. Fresh bindings begin with the host's medium dimensions.
The centered rectangle is derived from the size and physical edge. Inspection,
overlap validation, presentation and recognition use that resolved geometry.

An App edge inherits the complete Global edge while it has no local settings.
Taking ownership captures the effective edge and its size once. Returning to
inheritance removes the local edge. A disabled edge can retain a local copy.
Applying a template preserves the destination’s effective trigger dimensions.

Schema 9 upgrade captures the previous override or shared size for each stored edge.
It leaves inherited slots, disabled markers, actions, Dial data and package sources
intact. The disk and native backup reader converts the document to schema 10 in memory.
Loading retains the original file. The next successful configuration change writes
schema 10 and backs up the previous bytes. IPC and ordinary schema 10 decoding have
one representation of geometry. Native restore can also read a schema 9 backup.

## Current versions and rejection policy

| Contract | Accepted version | Meaning |
| --- | --- | --- |
| Package format/API | Matching 17 only | Operations, typed Edge/Dial gestures and optional configurations |
| Native configuration | 10; 9 at disk and restore boundary only | Each stored edge owns one trigger size |
| Parameter discovery receipt | 1 | Typed parameter information |
| Preference discovery receipt | 3 | Typed preference information |
| Behavior receipt | 3 | Typed behavior information |
| Native control protocol | 11 | Local App configuration requests; older versions rejected |
| Daily configuration CLI output | 12 | Text/JSON projections and direct gesture commands |
| Settings helper protocol | 10 | Private App/helper messages |
| Author CLI envelope | 3 | Stateless author discovery and file operations |

Earlier package formats and native configuration schemas through 8 are rejected.
The disk and native backup reader upgrades schema 9 under the
[edge trigger ownership contract](#edge-trigger-ownership).
Unknown fields, retired template references, unsupported edge triggers and unsupported
interaction recipes are rejected; supported one-shot operations remain valid on stages. The loader preserves
rejected bytes, reports failure, blocks ordinary writes and execution, and provides an
explicit recovery transaction. Schema 5 and older require a compatible old App for manual rollback.
Rebuild creates current defaults after confirmation and does not convert old settings.
Recovery preserves the original raw bytes before any
confirmed replacement. Recovery requires a complete, readback-verified raw/metadata pair
in the existing non-rotating backup directory, followed by another live-byte check. The
metadata identifies the copy; it is not a signature or proof that a replacement committed.
Failed or half-written pairs are retained and cannot be resumed as completed preservation.
Candidate validation and storage encoding happen before preservation. Both App and CLI
require an unavailable configuration at recovery prepare and confirm. A successful Retry
invalidates old recovery reviews even if the fallback value hash is unchanged.
CLI recovery plans/results identify their raw source with `recoveryDiskRevision`,
show an unavailable before state and a root replacement. Successful recovery reports
applied even when default/fallback hashes match. Recovery commits cannot be undone
through the ordinary config undo path.
The preserving App's version never identifies the original writer. Version rollback uses
[the manual procedure](reference/ONBOARDING_AND_APP_ENTRY.md#manual-version-rollback),
separately from current-schema configuration restore.
Dial settings remain independent of edge admission.

### Appearance, scope and budgets

Local Edge, Dial and operations store one captured appearance value; App/CLI provide no appearance editing or reset. Gesture glyphs fall back from item to package to host; operation glyphs fall back from item to function/launch target, without inheriting the package or destination App icon. One complete optional package palette is captured; semantic states override both colors together.

Scope composition is parent∩child and never mutates siblings. Copies, extracted operations and presets retain effective restrictions.

SVG budgets count original UTF-8 source bytes for every stored occurrence, including disabled content. Each source is at most 128 KiB and all stored sources total at most 1 MiB; equal sources are not deduplicated. Source JSON is at most 8 MiB and native configuration documents are at most 2,000,000 bytes. Validate complete candidates and encoded size before prepare/preserve/write.

### CLI configuration editing

App-targeted edits create only the required Profile and edge override. Reads never create
Profiles. `disable` captures/retains the binding without executing it; `enable` restores
retained values. `inherit` removes an App override and uses Global's current values and
state, without resurrecting older App values. Global has no parent to inherit. An already
inherited/absent App edge is unchanged. Whole-Profile disable retains editable configuration
but foreground routing falls back to Global; output must distinguish these states.

Parameter patches preserve omitted values and enabled state. Enablement uses semantic
mode commands. Replacing content retains common local input preferences, same-route tuning,
local Dial haptics and effective enablement. The bundled App Dial template sheet explicitly
enables the destination Dial as part of applying the template. A route change uses the new route's host tuning
pair; no inactive calibration history is saved. A confirmed App owner captures its effective
Global input once and is then independent. Absent trigger-size overrides stay absent and
continue using shared host size. Continuous reset writes only sensitivity and neutral distance.

The App and CLI share semantic operations and the validation/commit boundary. Terminal
confirmation approves the prepared snapshot; later concurrent changes reject it. Noninteractive
CLI calls apply directly through the selected running Host. Unknown outcomes require receipt lookup/state
inspection before retrying; saved settings do not prove successful desktop execution.

### Compatibility baselines

The public App upgrade baseline starts with Spira 27.4.1 (build 15), native schema
10 and package format/API 17. Preserve the meaning of saved profiles, Actions,
trigger dimensions, inherited and disabled positions, and imported package sources
for supported upgrades. Review changes to embedded package types together with the
native reader, even when the outer schema number stays the same. The public App
baseline and the separately published SDK source API have independent release identities.

For a compatible change, retain the supported reader and preserve the meaning of
missing fields. For an incompatible change, identify the old input explicitly and
define how every affected value converts before switching writers. Validate the
converted document before use, preserve the original bytes before replacing a file,
and use the existing revision-checked atomic storage boundary. Failed conversion
uses the existing recovery path. Repeat reads and interrupted writes must be safe
to retry. Downgrade relies on a compatible pre-upgrade backup.

[Windows 1.4.6](../SpiraTests/Fixtures/Configuration/windows-build-15.json) is a
supported format/API 17 fixture. It was packed from the bundled windows directory by
the installed Developer ID signed Spira 27.4.1 (15) CLI, revision
`6eb7a9cc26331d2256987391ebdbee9811996358`. Preserve the exact packed bytes.
The [first free release manifest](../release/distribution/versions/27.5.0/release.json)
pins the predecessor DMG digest. The Windows fixture covers package reading and reuse. Settings and portable backups still require
a dedicated synthetic profile on the released App.

Frozen formats 11–15 and configuration/portable schemas through 7 remain unchanged as
rejection and byte-preservation evidence. The following format/API 16 and native/portable 8
pre-cutover inputs are also immutable and rejected by current readers:

| Frozen input | Purpose |
| --- | --- |
| `Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-16-prepublic.json` | Exact pre-cutover `Current.json` bytes |
| `Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-16-package-unit-prepublic.json` | Exact pre-cutover `PackageUnit/package.json` bytes |
| `SpiraTests/Fixtures/Configuration/schema-8-package-16-prepublic.json` | Synthetic pre-cutover native input: stage, volume, Shuttle, local tuning/default cache, inherited and disabled owners |
| `SpiraTests/Fixtures/Configuration/portable-8-prepublic.json` | Pre-cutover portable export of the same synthetic local settings |
| `Packages/SpiraExtensionKit/API/1.0-format-16-prepublic.json` | Exact pre-cutover unpublished API snapshot, not a second supported API baseline |

`Tools/Extensions/test_export_sdk.py` owns fixed SHA256 checks for these and all earlier frozen
inputs. Ordinary checks read committed bytes; they never regenerate them or seed defaults from
them. The two package inputs are included in clean SDK exports; native data and the frozen API
snapshot stay outside that public mapping. Current-reader tests assert rejection without
editing frozen bytes or expected hashes. These development inputs have no compatibility
reader or converter. Retain released-version
artifacts separately. See the [SDK entrypoint](../Packages/SpiraExtensionKit/README.md) and
[remaining physical/publication acceptance](ROADMAP.md#selected-work-physical-authoring-acceptance).

## Acceptance

Automated checks cover codecs, version gates, command selection/re-entry/hysteresis,
smooth bounds, captured targets, failure/ownership/restoration, snapshot
preservation, forbidden edits and revision races. Rendering and actual volume/display, native window placement/restore and
native window focus/permission behavior require observed UI/hardware use. Build success does
not establish device comfort or external completion. Unfinished acceptance belongs in
[Roadmap](ROADMAP.md).

Native behavior storage uses `{ "type": "template", "use": … }` or
`{ "type": "custom", "interaction": … }`. Variant payloads are exclusive; historical
Swift enum `_0` envelopes are rejected. Template numeric parameters are optional user
overrides: omission inherits the resolved recipe, and applying a template creates no
numeric override. Native document and package fields use omission for absent values;
explicit `null` is rejected. Private host IPC and external provider responses retain
their own protocol semantics. Dial stores normalized `rotationSensitivity` directly;
there is no reader for the retired `rotationSweepDegrees` preference.

### Keyboard command editing and testing

Keyboard capabilities are available to Dial, Stage and tap command routes; each configured position owns its settings. The recorder
captures explicit local first-responder input only: clicking starts recording, plain
Escape cancels, leaving the field stops recording, and Clear stores an incomplete
Action that is excluded from execution. A non-modifier key is required; bare keys
and modifier combinations are supported. Shortcut key codes are physical macOS
positions, so bundled defaults may require rerecording for another keyboard layout.
The three bundled shortcut templates use one horizontal Stage with independent
negative/positive commands: page navigation, tab switching and zoom. Real release
sends the selected command once; these templates never create continuous key repeat.

Gesture execution uses the foreground context captured at contact start and rejects
a changed foreground before sending. Explicit Settings testing captures a target App
before opening Settings, displays its name, activates that exact running instance,
rechecks permission/foreground and sends one key-down/key-up pair. Missing or exited
targets, failed activation and unavailable Accessibility access reject testing;
Debug mode suppresses it. A sent receipt means the event was requested, not that the
App performed a particular operation. Tests do not infer the target App's shortcuts.

Ordinary App shortcuts are posted directly to the captured process. Standard macOS
screenshot combinations (Command-Shift with physical 3, 4 or 5, plus the Control
clipboard variants of 3/4) instead enter the system event stream so the system hotkey
handler can receive them. This includes the existing starter Screenshot Action; saved
configurations need no migration. These combinations retain the same captured-foreground
and Accessibility checks before posting and depend on the user's macOS shortcut settings.
Other combinations, including shuttle playback keys, retain process-targeted delivery.

### Application applicability

The shortcut test target is a Settings-session diagnostic target, separate from Profile
selection. Each App has exactly one Profile, identified by its exact, case-sensitive
`bundleIdentifier`. The Profile with ID `default` is global and omits the
App identifier. Every other Profile requires a valid complete bundle identifier;
duplicate App identities reject even when one Profile is disabled. Uninstalled Apps
remain stored and removable. Profiles have no include/exclude/multi-App rules. Gestures,
Dial configurations, Actions and saved recipes own no App identity or routing policy.

An enabled App Profile matching the foreground App takes precedence; otherwise the
enabled global Profile supplies fallback routing. Unknown App identity uses global.
Ambiguous unvalidated App identities fail closed. Disabling an App Profile relinquishes
routing to global; this differs from explicitly disabling an edge within an App Profile.

App edges and Dial store one explicit override state: `inherit`, `custom`, or `disabled`.
The wire form uses `mode`, plus `settings` for custom and optional retained settings for
disabled. The four named edge keys belong to `edges`; Dial owns its own override.
There is no encoded `gestureBindings` array, disabled-edge list, separate Dial enable flag,
or edge-settings enable flag. Editor collections are derived views of this single state.
Global requires four retained edge settings and an explicit Dial. A disabled App edge
never falls back to global. Inherited positions follow later global edits without copying.
Choosing custom copies the effective edge and enables it; disabling preserves existing
custom settings; choosing custom again restores them. Choosing inherit removes the local
override. Template/custom behavior source remains separate from Profile override state.

`AppProfile.setGestureMode` owns these transitions; Settings supplies the global edge
and persists the resulting candidate. Binding edits, SDK tuning and import redaction
write through `AppProfile.storeGesture`, preserving the same disabled-marker semantics.
There is no separate restore-gesture navigation route; restoring means choosing inherit.

One `ResolvedInteractionProfile` is captured at first contact and remains frozen through
track-to-Dial handoff. It includes resolved gestures, Dial and `ProfileApplicationContext`.
An App context only allows its exact App. The global context excludes Apps claimed by
enabled App Profiles, so entering a different Profile cancels the current operation.
Context is checked on subsequent accepted-device frames, queued presentation/value
updates and dispatch. A blocked contact stays unclaimed until release; changing App
or configuration mid-contact does not reselect a Profile. Explicit renderer/recognition
diagnostics use an inert global context and apply no platform effects.

Schema 7 requires explicit Profile identity, inherit/custom/disabled overrides, canonical
interaction definitions and interaction-local Action ownership. Other native schema numbers and retired scope/identity
fields reject without conversion. Loading preserves rejected stored bytes; rebuilding a
local development configuration is an explicit operation, never a reader migration. Profile selection limits
triggering; it does not infer whether an App implements a particular shortcut.

## Planned shared authoring contract

The coordinated source/API 16 and native schema 9 cutover implements the common
model, scope and appearance storage, source lifecycle and shared App/CLI application core
below. Typed starters (including standalone Dial), the SVG/symbol utility, generated capability
documentation and authored appearance display are implemented. Old formats and
aliases are rejected; source updates remain separate from an explicitly confirmed
incompatible-data rebuild. Remaining integration/physical acceptance is tracked in the
[Roadmap](ROADMAP.md#selected-work-physical-authoring-acceptance). This section's
historical anchor is retained for existing links.

### Problem and scope

The common model makes Edge and Dial independently usable and removes per-content release
counters. It preserves distinct input behavior, independent personal settings and one
shared App/CLI business core.

#### Common model

| Concept | Meaning |
| --- | --- |
| Operation | One effect and its parameters, identified by a stable package-local ID |
| Gesture | One independently browsable, previewable and applicable Edge or Dial definition referencing operations |
| Configuration | Optional flat position arrangement referencing gestures; no inline Dial, effects, target App or nested configuration |

An Edge keeps its supported staged-command, continuous-volume or Resolve-shuttle payload.
A Dial keeps its ordered one-shot selection payload: rotation previews/selects; valid release
invokes once; neutral/cancel invokes nothing. No rotary continuous execution is added.
Reuse ends at application: each selected Edge or Dial owns its local operation copies and
references. Applying a definition twice never links later edits. A single gesture needs no
configuration; a deliberate one-Edge arrangement can still recommend a position.

#### Source and local settings

Built-in and third-party packages use the same Content Library. Applying always resolves a
validated library source; adding and applying may share one transaction. Source-only update
or removal changes no personal settings, appearance, enablement, restriction or provenance.
Provenance records package ID/release and content kind/ID; it describes origin and does not
require a live source, imply synchronization or authorize execution.

Dial operations can be added, removed, reordered, replaced and configured directly in Settings
without Convert to Custom. Count/capability/restriction validation still applies; an empty local
Dial is allowed and does not reserve rotation. Existing Edge structural-editing policy remains
separate. Unlocking editing never clears execution restrictions.

An App's inherited Edge/Dial follows Global until edited. First edit copies the whole effective
interaction into a draft; Save creates a local setting, Cancel preserves inheritance. There
is no per-slot or per-appearance-field Global inheritance. Return to Global removes the local
interaction. Global has no parent.

#### Replacement and confirmation

The selectable replacement unit is one whole Edge or one whole Dial. Direct and configuration
application use the same transformation and validation. Keep/unselected preserves the entire
old setting, including inheritance. Replace installs new local content/policy/appearance,
with fresh local operation IDs, and retains the prior effective enabled/disabled state.
Old operation edits/order/enablement are replaced by the new content. Local Dial haptics, common
Edge input preferences and same-route tuning are retained; cross-route tuning uses host defaults. Shared rotation sensitivity, handedness, host presentation
preferences, Profile enablement and unselected settings do not change. Editing one operation
in Settings is separate from adopting part of a source release; no slot-level update merge.

One confirmation shows destination, selected parts, old/new operations/order, relevant setting
resets/restrictions and retained disabled state. An enabled usable Dial's native-rotation
reservation must be explained. Leaving an unconfirmed preview creates no Profile or writes. Confirmation
creates a missing App Profile and all selected local parts together or changes nothing.

#### One author-maintained release version

Only the package has an authored semantic release version. Operations, gestures and
configurations keep stable IDs, not their own version counters. Any delivered content change,
including effects, scope, defaults, appearance, translations or arrangements, advances the
package release. Formatting/location alone does not. Keep tool-owned format/API/storage/control
versions distinct from author releases. Build metadata alone is not a newer semantic release.

Reimport identical validated content at the same version is a no-op. Same-version changed
content and downgrades of a currently stored source reject; a valid newer release updates the
source only. The library stores one current source, not a version history/tombstone ledger.
Packages provide no author-defined migration hooks. Adoption uses explicit complete-part
replacement; updating a source does not execute migration code or rewrite personal settings.
Dangling references reject; removing a source item never breaks its already applied copies.
Do not guess renamed IDs from filenames or titles. Personal edits never bump a source release
or relabel local provenance; separately replaced Edges or Dials can record different source releases.

#### Explicit App restriction

Authors declare one package scope: universal or a nonempty explicit set of exact bundle IDs.
All package content inherits it. Single-App is a one-element set; no per-item authored scope,
browser-family discovery, wildcard, per-App content branch or local scope editor is added.
List order is irrelevant; duplicate/empty/invalid identifiers reject. Different per-App
implementations require separate packages. This is eligibility, not macOS permission or DRM.

Choose one destination per application. Restricted content cannot target Global. Profiles
still route to one exact App. Placement does not narrow a content set to that App. For local
mixed content, each operation keeps its own restriction, combined with its enclosing gesture
by intersection; universal is identity and an empty intersection rejects. All referenced
operations, including disabled ones, must permit the destination. A selector may compute a
common destination but never stamps sibling restrictions onto every operation.

Editing/customizing keeps restrictions. Replacing an operation brings the new operation's
restriction while retaining its enclosing gesture's restriction; the deleted item's scope is
not attached to the empty position. Removing all original operations never unlocks the same
gesture. Copy a whole interaction with its own/child restrictions. Extract an operation with
its own-and-parent effective restriction, not the current Profile App or sibling intersection.
Copy/export/import/presets/redaction preserve those restrictions without source lookup.
An incompatible destination/import rejects before writes; it never skips values silently.
Source restriction updates/removal leave old applied restrictions intact until explicit
selected replacement. Runtime keeps captured/actual foreground/PID/contact-generation guards;
unknown foreground identity cannot authorize restricted effects. No revocation service.

#### Shared icon and palette

The manifest accepts optional `icon` and `palette`; operations and independent Edge/Dial
gestures accept optional `icon` only. Configurations arrange content and add no appearance
owner. An icon is a nonempty symbol string or exactly `{"type":"svg","source":"<svg …>…</svg>"}`.
PNG, per-item colors, old appearance wrappers, unknown fields and explicit nulls reject.
A palette is exactly `{"foreground":"#RRGGBB","background":"#RRGGBB"}`: both opaque sRGB
members are required, canonicalized uppercase, with at least 3:1 relative-luminance contrast.
No palette means dynamic host defaults, not a captured numeric host color.

Authors normally omit gesture icons and define a package identity plus meaningful operation
icons. A gesture icon is an optional identity override, not required template metadata.
Gestures capture their own icon or the authored package icon; absent authored identity uses
the host gesture glyph. Operations capture their own icon and the package palette, using a
function glyph when absent. App UI may inject the launch target's transient OS image only
when no authored icon exists; floating feedback always uses monochrome identity/function
fallback. Neither context stores OS pixels. Editing names/effects, copying, extraction,
presets and backup restore preserve captured values and restrictions. Source
update/removal cannot alter them; explicit complete-part replacement adopts the new source.
App and CLI expose no appearance editing, reset, theme selector or conversion layer.

**Accepted SVG.** Use Foundation XML parsing and a bounded path tokenizer in the portable
SDK, with no new dependency or SwiftUI/AppKit import. Accept one SVG-namespace `svg` root
with a required square `viewBox` containing four finite numbers; its positive side must
be between 1 and 4096 and its origin components within ±4096. Optional unitless positive
`width` and `height` must occur together and equal the viewBox side. Omission is allowed.
Root children are `path` elements only, separated by whitespace or comments. A UTF-8 XML
declaration is allowed. Nested groups, transforms, shapes, text, styles, IDs, references,
images, metadata elements and unknown attributes reject rather than being ignored.

Root/path may specify `fill` as `currentColor` or `#000000`; omission means a monochrome
fill. Only absent `stroke` or `stroke="none"` is accepted. Root/path `fill-rule` may be
`nonzero` or `evenodd`, with root inheritance and SVG's nonzero default. Each path requires
nonempty `d`. No opacity, gradients, clips, masks, paint-order or CSS variables are accepted.
Multiple paths draw in document order with the same host-selected foreground color;
each path retains its own fill rule. Open subpaths use SVG's implicit closure for filling.

Support the SVG path command families `M/L/H/V/C/S/Q/T/A/Z`, uppercase and lowercase,
including omitted repeated command letters, moveto's subsequent lineto pairs, signed/
decimal/exponent numbers, relative coordinates and reflected-control semantics. Arc flags
must be 0 or 1; implement SVG radius correction, degenerate arcs and endpoint-to-center
conversion as specified by [W3C arc implementation notes](https://www.w3.org/TR/SVG/implnote.html#ArcImplementationNotes).
The shared portable geometry parser converts arcs to cubic segments spanning at most 90
degrees each; native rendering consumes those same segments without another arc conversion.
Quarter-circle subdivision is a documented approximation, not exact arbitrary SVG rendering.
SDK/native fixtures must cover that approximation at the actual 16–32 point display sizes.
Do not silently omit arcs or reflect controls across an incompatible preceding command.

**Viewport containment.** Admission does not reject a valid path merely because part or
all of it is outside the viewBox. The native adapter applies one uniform scale and centers
the declared viewBox inside the caller's square glyph frame, translating the viewBox
origin rather than fitting the artwork's bounding box. In viewBox coordinates, intersect
every path fill with the declared viewBox rectangle before the host's final container
clip. Equivalently, clip the transformed fill to that fitted glyph viewport. This clip
applies to raw glyphs as well as tiles and floating feedback; tile clipping alone is
insufficient. Partially outside artwork shows only the intersection; wholly outside
artwork is accepted but paints no glyph pixels. Keep its normal accessibility label and
host background. Do not substitute a fallback for a successfully validated but invisible
path, and do not add an author-controlled clipping attribute.

The fixed glyph viewport owns layout, padding and hit testing. Oversized ink, curve control
points or nonzero viewBox origins cannot enlarge it, cover neighboring controls or tint
host selection/error decoration. Test containment independently of parent clipping, with
the same valid overshoot fixture at raw, decorated and floating sizes, including curves,
normalized arcs, partially/wholly outside paths and nonzero origins.

Reject DTDs, entity declarations, processing instructions other than the initial XML
declaration, CDATA and external resource access. Disable external entity resolution and
do not provide a file/network resolver. Reject invalid XML/UTF-8, malformed path grammar,
incomplete arguments, nonfinite values and values outside bounds before rendering or writes.
Raw source text is retained byte-for-byte through its UTF-8 string; validation does not
rewrite artwork or run a converter. Normalizing parsed commands is transient computation.

**Budgets and diagnostics.** Hard limits are 128 KiB UTF-8 per SVG, 64 path
elements, 4096 expanded path operations per SVG and absolute numeric/derived coordinate
magnitude at most 1,000,000. Count implicit repeats and arc-derived cubic segments against
the operation limit; check bounds after relative arithmetic and curve/arc conversion too.
Abort parsing immediately when a limit is crossed. Reject unsupported XML before recursing;
the accepted element depth is two. Preserve the 1 MiB aggregate icon-source budget per
complete candidate, counting each stored occurrence, including sources, disabled owners,
actions and presets. Symbols contribute no embedded resource bytes. Keep the independent
8 MiB source JSON and 2,000,000-byte native configuration and transport envelopes; JSON escaping
overhead counts toward those encoded limits. Equal SVG sources do not bypass budgets.

Keep `icon_too_large` and `icon_budget_exceeded`; replace PNG-specific errors with
`invalid_icon_svg`, `unsupported_icon_svg`, `invalid_icon_geometry` and
`icon_complexity_exceeded`. Unknown icon tags use `unsupported_icon_type`. Errors identify
the owning JSON path and, for SVG failures, an XML line/column or path-operation offset.
No malformed supplied icon is treated as missing. Missing/unavailable OS symbol names
continue to use the host symbol fallback without rewriting stored authorship.

**Shared host state.** Define one native-only `IconVisualState` with `normal`, `selected`,
`waiting`, `disabled` and `error`. A single pure resolver normalizes existing caller facts
in this precedence: error → disabled → waiting → selected → normal. Effective enabled state
is both the action/owner's enabled state and the view's `isEnabled`; error is a failure of
the represented content, not an unrelated page error. No additional state is persisted.
Resolve the state once, then use it for both foreground and background. `IconVisualStyle`
contains resolved foreground, background and glyph opacity. It is a transient native value,
not Codable and not stored in author content or personal configuration.

Keep the state/value declarations in `SpiraIcon.swift`. The decorated mapping belongs to
`SpiraSettingsRows.swift`; the floating mapping belongs to `FloatingFeedbackStyle.swift`.
Both consume the same state and return the same style value. DesignSystem must not import
the floating controller or HUD style to obtain a color. These are two finite host mappings,
not a theme registry, configurable policy or new service.

| State | Decorated App icon: foreground / background | Floating icon: foreground / host tint | Glyph opacity |
| --- | --- | --- | --- |
| normal | Captured pair when present; otherwise `SpiraColors.onNeutralContainer` / `settingsSurfaceHierarchy.neutralTile` | `FloatingFeedbackStyle.primary` / `FloatingFeedbackStyle.controlTint` | 1 |
| selected | `SpiraColors.onAccentFill` / `SpiraColors.accentFill` | `FloatingFeedbackStyle.accent` / `FloatingFeedbackStyle.controlTint` | 1 |
| waiting | `SpiraColors.onNeutralContainer` / `settingsSurfaceHierarchy.neutralTile` | `FloatingFeedbackStyle.secondary` / `FloatingFeedbackStyle.controlTint` | 0.45 |
| disabled | `SpiraColors.contentTertiary` / `settingsSurfaceHierarchy.neutralTile` | `FloatingFeedbackStyle.secondary` / `FloatingFeedbackStyle.controlTint` | 0.45 |
| error | `SpiraColors.onDangerContainer` / `SpiraColors.dangerContainer` | `SpiraColors.dangerContent`, resolved for fixed dark HUD / `FloatingFeedbackStyle.controlTint` | 1 |

Floating tint is applied by the existing bubble/capsule/HUD container to its host material,
not painted by the glyph. Decorated tiles similarly consume the style background; the
renderer consumes foreground/opacity only. Host shape, border and selection motion remain
with their current owners. The floating mapping never accepts a palette parameter, so no
authored color can leak into any of its states. Existing countdown/progress drawing keeps
its own host tokens; it is not authored artwork. Do not layer a second state-specific
opacity or saturation onto the glyph after this mapping; retain reveal/dismissal motion
opacity separately. Surrounding labels and controls keep their
existing semantics rather than inheriting an icon's palette or style opacity.

Settings library, package overview/detail, operation/preset rows and confirmation rows
derive disabled from the represented effective value/environment. Their existing selection
model supplies selected; only an existing content-specific preparation/failure supplies
waiting/error. Submitting a confirmation footer does not mark every reviewed icon waiting.
The Dial's preparation and selected position supply waiting/selected; the Edge track's
preparation and stage ID supply them for its glyphs. ActionFeedback supplies error for its
existing failure subject. These callers normalize through the shared resolver, including
overlapping facts, rather than inferring state from a color. Test every mapping and all
pairwise precedence combinations with an unmistakable author pair to prove full override.

Native settings with incompatible versions or invalid fields remain unavailable.
Ordinary writes and execution stay blocked until reviewed recovery succeeds.

#### Init and capability documentation

Installed App CLI is the main author entry. Init: choose a descriptive starter, provide
package name/ID/author/license and scope, optionally request a meaningful arrangement, then
stage/validate/publish a new directory and explain files/next steps. Supplied values are not
asked twice; noninteractive input fails on missing required values without prompting. Keep
window-halves as documented default; add an independent Dial starter, not a second kind quiz.

Default workspace is manifest.json plus one gesture JSON. Manifest owns metadata/scope,
operations, gesture-file list and optional configuration references. Gesture file owns stable
ID/display/typed interaction and operation references. No per-item versions, mandatory wrapper,
empty support folders, copied schemas or offline repository. Tool generates IDs/references,
initial release 1.0.0 and compatibility fields. No extra Create confirmation, styling wizard,
effect test, source acquisition or personal-setting write occurs during init.

An arrangement references only declared gestures; it never secretly generates a Dial. A lone
Dial needs no arrangement. Raycast can remain a disabled needs-setup operation-only starter;
do not invent an enabled placeholder/gesture. Constraints such as Resolve's required scope
must be explained and conflicting supplied values rejected, not silently changed.

SDK README is the portable human capability entry; existing examples supply longer recipes.
Native author/CLI guides link to it. Generate finite eligible-surface tables from shared
contracts and validate minimum examples/starters with the same validators. Registry presence
or raw stageCommand route names alone do not establish actual Edge/Dial availability.
Explain purpose, minimum configuration, valid surfaces, setup/permissions, execution timing,
failure and request-versus-effect outcomes. Keep existing capabilities/schema commands.
check-local checks declared executable/file availability only; it does not run commands,
verify every provider/permission or prove effects. Brightness/deferred routes are not advertised
as enabled. Local commands use explicit executable/arguments; Raycast is command invocation.
Do not require primary authors to build with Swift or depend on private checkout files.

#### Alternatives and limits

- Rename kits only: rejected because Dial would still lack a reusable standalone definition.
- One untyped gesture payload: rejected because it permits meaningless Edge/Dial combinations.
- Mandatory configuration wrapper: rejected because individual gestures can apply directly.
- Item/dependency versions or automatic per-slot merge: rejected because complete replacement
  and one package release/source pin cover the selected workflow without extra bookkeeping.
- Live source appearance/scope inheritance: rejected because update/removal would change
  personal settings. Keep one source-independent captured appearance, not history.
- General SVG conversion, theme language, App-family discovery, local scope editor and version
  ledger: excluded to avoid new rendering, routing or maintenance systems.

Tradeoffs: an unrelated package change invalidates a prepared review; update badges are
package-level; explicit replacement discards selected local edits; source scope narrowing
is not retroactive revocation; SVG authors prepare outlined paths. Document these costs rather than add
services to hide them. Stable public SDK publication and physical target/hardware acceptance
remain separate from validated author data or passing fixtures.


## Selected simplification: author content and local tuning

**Implemented content/input boundary.** Package format/API 17 and native schema 10
separate semantic author content from native local input. The rules below govern current
App/CLI construction and replacement.
The [Roadmap acceptance](ROADMAP.md#content-and-local-tuning--implemented-boundary)
owns unfinished work. Personal-data reads or rebuilding are not part of validation.

### Content and physical preferences

Earlier author files mixed reusable effects with physical input settings, while native stage
selection already ignored authored numeric thresholds. The current design removes misleading author controls and keeps
familiar local input settings without merging personal operation edits into a new source.

Keep only operations, independent Edge/Dial gestures and optional configurations as author
concepts. Authors choose effects, ordered references, stage count, finite interaction mode,
supported orientation/presentation, output range/edit policy, restrictions and appearance.
Configurations arrange content and introduce no physical settings or execution lifecycle.
The host owns physical tuning and input preferences on each applied interaction, using
existing App-wide preferences where applicable. App and CLI share one semantic model,
one effective-setting resolver and one reviewed application/commit core.

| Remove from author content | Future ownership |
| --- | --- |
| Stage `threshold` | Derive boundaries from ordered count and available host geometry; no stored threshold array or per-boundary editor |
| Volume and Shuttle `fullRangeDistance` | Binding-local physical tuning, with route-specific host defaults |
| Edge `defaults` (`armingSeconds`, `hapticEnabled`, `freezePointer`) | Local input preferences; remove authored defaults and their `suggestedTriggerDefaults` cache |

Neutral bands, trigger size, activation geometry and supported finger rules stay host-owned.
Keep operation parameters such as window layout geometry and volume output bounds: these
specify effects, not how far the user moves. Removing author defaults gives up curated
first-use physical feel; authors cannot add another recommendations/defaults object instead.
Sources never remain live runtime owners; local input is captured from the effective destination.

### Finite interaction behavior

| Interaction | During movement | Valid release / termination |
| --- | --- | --- |
| Staged Edge | Select and preview an ordered operation | Execute selected operation once; neutral/cancel executes nothing |
| Dial | Rotate to select and preview an operation | Execute selected operation once; cancel executes nothing |
| Volume Edge | Adjust scalar volume | Preserve existing retain/restore ownership rules |
| Resolve Shuttle Edge | Immediately request a signed playback tier | Preserve existing bounded stop/cleanup and foreground ownership rules |

One operation describes one effect and carries no gesture hold/repeat/release lifecycle.
Shuttle retains the [existing command-session contract](#shuttle-command-sessions): finite
direction presses to reach a tier, no repeated output while holding it, baseline stop,
slowdown/reversal handling and cancellation of stale commands. It remains Resolve-specific
with three distinct configured shortcut roles. This simplification adds no generic event
hooks, repeat intervals, arbitrary scripts, background cleanup or second execution engine.

### Replacement and mode changes

Replace means new authored content plus applicable physical preferences from the destination's
effective setting. Replace operations, output mapping/edit policy, scope, appearance and
provenance under existing validation; local content edits are not merged. Retain effective
enablement and supported common Edge preparation, haptic, pointer and trigger-size settings.

Use exact semantic routes: staged Edge, volume Edge, Shuttle Edge and Dial. The existing
broad native continuous-mode projection is not a compatibility test. Same-route replacement
preserves applicable local tuning, including sensitivity and editable neutral bands where
supported. Cross-route changes use the new route's defaults for route-specific tuning and
discard obsolete values. Keep no hidden route history: switching away and back loses the
former calibration. A changed stage count derives fresh geometry; no thresholds are merged.
Shared host rotation/handedness preferences remain outside replacement; Dial retains local
haptics. No Edge/Dial cross-placement conversion is introduced.

Direct/configuration application, explicit source adoption and supported manual mode changes
use these same rules. New output bounds can change perceived response despite preserved
physical sensitivity. Resetting local feel is a settings edit using host defaults, not source
reapplication, another adoption toggle or a per-field merge chooser.

### Global inheritance and confirmation

One Edge or one Dial owns its content and binding-local preferences together. Until a local
owner exists, inspect the effective Global owner without writing. On confirmed App replacement,
capture applicable preferences into only the selected independent local owner. New App Profiles
and existing inherited App positions use the same rule; Profile creation and application are
atomic. Existing local or disabled-retained settings supply their own applicable preferences;
a disabled position without retained settings uses Global preferences but remains disabled.
Inspect inactive App settings directly instead of using execution routing's Global fallback.
Preserve Profile inactivity and each selected position's effective enablement separately.

After confirmation, that local owner stops following the Global gesture, including its captured
preferences. Keep/unselected positions retain their current owner and inheritance. Global
replacement changes selected Global positions and consequently the Apps still inheriting them;
it does not rewrite local App owners. Source update/removal changes only available sources.

App-wide preferences remain shared for local owners. Preserve an existing trigger-size
override. When no override exists, continue using the shared App-wide size without creating
an override. Do not freeze a resolved shared value into a new override. This is existing host preference scope, not another per-field link
to the Global gesture. Return to Global deletes the whole local override, including its local
disabled marker, and follows the current Global setting/enablement. Keep no old local archive.

Review shows selected parts, retained preferences, route-default resets, effective enablement
and resulting ownership. Reuse existing App/CLI preview and revision-guarded confirmation.
Cancel/back creates no local owner or missing Profile. Configuration changes before confirmation,
including Global edits or concurrent Profile creation, require fresh review; do not rebase silently.

### Source lifecycle, local data and limits

Updating/removing a source never modifies applied content, physical preferences, restrictions,
appearance or provenance. Adoption remains explicit whole-Edge/whole-Dial replacement. Local
copy/export/import and backups retain their documented snapshot and merge/restore semantics;
round trips preserve local tuning. They are not package adoption and must not silently merge
the destination's tuning into restored settings. Operation-only copies carry no gesture tuning.

Use finite typed local values, no generic preference dictionary, tuning library, per-field Global
inheritance, inactive calibration history or source-default cache. Reject retired formats at a
coordinated version boundary, preserving frozen fixtures and original bytes under the existing
[rejection policy](#current-versions-and-rejection-policy). Add no converter, alias or author
migration hook. Recovery stays explicit; rollback stays manual. Exact fields, versions, local
storage shape and ordered modify/delete batches belong to the Technical Plan.


### Selected tradeoffs and rejected alternatives

The chosen boundary gives authors one semantic definition and users one current local input
setting. Same-route adoption preserves applicable tuning; route changes use the new route's
host defaults; confirmed local App content captures its input preferences once. This gives up
curated author input defaults, previous-route calibration and live Global retuning under local
content in exchange for fewer author fields, ownership rules and persisted states.

| Alternative | Benefit | Reason not selected |
| --- | --- | --- |
| Reset all local input on each content adoption | Closest to current construction and a simple whole-owner reset | Reapplying or adopting content discards personal preparation/feedback/sensitivity even when the interaction route has not changed; reset remains an explicit settings edit instead |
| Keep optional author input suggestions | Curated first-use feel, copied at application without a live source dependency | Retains author fields, a recommendation-application path and source-versus-personal precedence; host route defaults and local adjustment meet the selected smaller author model |
| Keep numeric stage thresholds | Preserves an apparent author geometry control | Current native geometry uses count and available space instead; retaining ignored fields is misleading and does not preserve an actual execution capability |
| Remember inactive route calibration | Convenient switching back to a previous mode | Adds hidden retained state, reset/restore questions and validation; one active tuning value deliberately loses the old calibration on a route change |
| Keep live Global tuning under local App content | Global retuning reaches Apps with different local content | Introduces another inheritance relationship; one complete confirmed local owner preserves the existing ownership unit |

These are reasons for accepted choices, not reopened product decisions. Physical input reset
is limited to the addressed controls; continuous tuning resets only sensitivity and neutral
band. Common Edge preferences, local Dial haptics and trigger overrides require their own
explicit edits, with no new reset-all action or field-selection flow.

### Technical Plan: exact fields and boundaries

**Implemented contract.** This section records the exact current fields, local ownership and
coordinated version boundary. Physical/provider and publication acceptance remain in the Roadmap.
[Validation ownership](ROADMAP.md#validation-ownership) links the maintained checks and Canvas workflow.
No production settings, preferences, permissions or input owner are accessed.

#### Shared author definitions

Keep the existing SDK type names and tagged `InteractionDefinition` cases. Remove fields
rather than accept and ignore them. Optional fields are omitted; explicit nulls and unknown
keys reject. Keep current content IDs, count/capability/scope limits and field diagnostics.

```text
author files → shared semantic validation → Content Library
library selection + effective destination → materializer → previous/candidate review
review + unchanged revision → existing commit → local semantic content + local tuning
shared host preferences → existing runtime resolution (including absent size overrides)
```

| Definition | Current members |
| --- | --- |
| `ExtensionEdgeDefinition` | Required `category`, `interaction`; optional `axis`. Delete `defaults` |
| `ExtensionStage` | Required `negativeActionID`, `positiveActionID`. Delete `threshold` and its initializer argument |
| `ExtensionContinuousControl` | Keep `actionID` and existing optional `valueMapping`, `valueMappingPolicy`, `valueMappingPresets`. Delete `fullRangeDistance`. Portable references still require a configured volume operation; local empty-position rules remain separate |
| `ExtensionShuttleControl` | Required `reverseActionID`, `stopActionID`, `forwardActionID` only. Delete authored travel; keep existing distinct-shortcut validation |
| `ExtensionDialDefinition` | Required ordered `operationIDs`; unchanged |
| `InteractionDefinition` | Keep `mode`, `presentation` and the existing case-specific `stages`/`control`/`actionIDs` encoding. Its semantic payload contains no physical calibration |

Delete `ExtensionGestureDefaults`, `GestureSourceDefinition.triggerDefaults`,
`GestureBinding.suggestedTriggerDefaults`, `effectiveTriggerDefaults`,
`hasSupportedTriggerDefaults`, `GestureControlDescription.triggerDefaults`, authored-default
patch/validation helpers and UI callbacks. Remove always-true checks instead of retaining
compatibility stubs. Keep native aliases to shared semantic types where they express reuse;
remove the numeric `thresholds` projection and the legacy `GestureBinding` initializer taking
`mode`, `thresholds` and parallel action arrays. All constructors use semantic stages directly.

No change to operation effects, output-policy fields, icon/palette budgets, package eligibility,
axis/placement validation or editing-policy restrictions. Removing tuning never widens a
restricted package's destination or permits an authored structural edit without customization.

#### Local storage and defaults

Extend the existing native `ContinuousControlTuning` into a strict `Codable`, `Equatable`
value with required finite `fullRangeDistance: Double` and `neutralDistance: Double`.
`GestureBinding` gains one optional stored `tuning: ContinuousControlTuning`; it is required
for volume and Shuttle and absent for staged bindings. A present null, missing continuous
value, staged tuning object, unknown key or out-of-range value rejects before write.
No stored route discriminator is needed: the semantic interaction already identifies it.
The primary binding initializer takes `tuning: ContinuousControlTuning? = nil` instead of a
`neutralDistance` argument; staged callers supply no tuning and volume/Shuttle callers supply
an explicit valid value. Native `ContinuousControlTuning.defaults(for: InteractionDefinition)`
returns the route default or nil for staged/Dial; use that helper for defaults, switching and
reset, not JSON decoder fallback. `isValid` checks both members and native validation checks
presence against the semantic case. Shared semantic types never import this native value.

Remove the old top-level stored `GestureBinding.neutralDistance`. Keep common binding fields
`armingSeconds`, `hapticEnabled`, `freezePointer` and `triggerSize` in their
existing owners; do not wrap or duplicate them in another preferences model. Enablement stays
in `ProfileOverride`, not a second serialized binding flag. Dial keeps its existing local
`hapticEnabled` with no new tuning object. Read-only execution projections may expose resolved
neutral/travel; they do not decode old keys or provide writable compatibility aliases.

| Host route / field | Initialization or validation |
| --- | --- |
| Volume tuning | Travel `0.55`, neutral `0.10` |
| Shuttle tuning | Travel `0.25`, neutral `0.10` |
| Staged geometry | No tuning object; derive equal segments outside fixed `stageCancelDistance = 0.10` |
| Travel / neutral bounds | Existing travel `0.1...2.0`; editable continuous neutral `0.10...0.29`; finite values only |
| Common initial settings | Arming `0` in `0...1` seconds, haptics `true`, freeze pointer `true`, no trigger-size override |
| Dial initial local setting | Haptics `true`; rotation/handedness stay shared |
| Speed editing | Preserve the existing unit: `speed = 0.55 / fullRangeDistance`. Speed is derived, never stored twice; Shuttle's initial speed is therefore `2.2` |

Native route-default construction belongs in `ContinuousControlTuning`; reuse SDK numeric
bounds. Do not use one undifferentiated default for volume and Shuttle. Target-specific
parameter/preference discovery must report these actual host defaults in both parameter
definitions and nested preference definitions from the same native default helper, while the existing
slow/standard/fast recommendations and speed unit remain unchanged. Stage selection,
feedback geometry and compiled execution consume the same resolved geometry/tuning.
Native configuration serializes this local value, not source author defaults.

#### One replacement construction path

Extend `GestureSourceMaterializer` and the existing local structure-edit path; add no service
or generic merge engine. Obtain the addressed destination through inspection resolution before
mutating its draft. Match exact `InteractionDefinition.Operation` cases, not `GestureMode`'s
coarse continuous grouping. All selected parts use the reviewed previous configuration.

| Transition | Resulting binding-local physical settings |
| --- | --- |
| staged → staged | Preserve common Edge settings; derive boundaries from new count; no tuning |
| volume → volume / Shuttle → Shuttle | Preserve common Edge settings and the complete valid tuning value |
| staged ↔ volume, staged ↔ Shuttle, volume ↔ Shuttle | Preserve supported common Edge settings; set tuning to the new route default or omit it for staged |
| Dial → Dial | Preserve local haptics; keep shared rotation/handedness unchanged |

Copy common settings from the effective previous owner, including its trigger dimensions. Preserve effective enablement separately. Newly supplied content
gets fresh local operation IDs, remapped references, incoming policy/scope/appearance/origin;
never copy previous operation policy into it. Existing disabled-retained local values beat
Global values; disabled-without-settings obtains Global preferences and remains disabled.
For inactive Profiles use destination inspection, not execution fallback. Missing App Profile
creation and selected owners remain one candidate/commit. Keep/unselected are unchanged.

Ordinary tuning edits and supported custom mode changes use the same route/default helpers.
Mode changes do not clear common preferences as a side effect. Existing author-structure locks,
operation ownership, restrictions and native capability validation still apply. Return to
Global removes the whole local override and disabled marker; it does not retain any tuning.
Source update/removal does not run replacement. Local copy and backup restore
continue their own documented snapshot/merge rules and do not call package tuning retention.

#### App, CLI and reset contract

Prepare remains write-free and returns the existing immutable previous/candidate review.
Confirm remains revision-guarded: changed Global, destination, source or concurrent Profile
creation requires a fresh review. Do not add context objects, persistent prepare receipts,
a new expiry policy or another lock. Preserve existing authorized direct CLI commit and
request-result querying behavior. App and CLI must commit the same fully validated candidate.

Use existing before/candidate/changes projections for reviewed tuning and ownership, including
unchanged-but-retained preferences. App confirmation derives its explanation from that same
candidate; do not calculate a second result in the view. Display mode-reset values and the
local ownership consequence with existing rows/footer. Settings projections consider only
the addressed gesture’s referenced operations; unrelated placements with other App restrictions
must not change its mode label or hide its tuning controls. No per-field adoption chooser.

Remove control operation `gesture.trigger-defaults`, the `defaults` intent flag and associated
source-recommendation button/copy. Daily CLI already rejects `gesture trigger-defaults`; keep
that rejection and add no alias. Keep `gesture show/set`, `gesture.tune` and existing
parameter patches. Add `--arming-seconds NUMBER` to daily `gesture set`, matching
the existing typed parameter, so preparation editing has App/CLI parity.

Reset affects only explicitly addressed physical parameters. A **continuous-tuning reset**
writes the route-default `speed` and `neutralDistance` pair through existing `gesture.tune`:
volume uses `1.0` and `0.10`; Shuttle uses `2.2` and `0.10`. These map to native travel `0.55`
and `0.25` respectively. It does not substitute the generic standard-speed recommendation
for Shuttle's host default. Staged Edge and Dial have no continuous tuning to reset; retain
existing unsupported-parameter/placement rejection instead of manufacturing a tuning value.

Continuous reset preserves `armingSeconds`, `hapticEnabled`, `freezePointer`, trigger size,
shared host settings, operations/output
mapping/edit policy, appearance, scope, provenance, Profile activation and position enablement.
Common input fields and local Dial haptics change only through their explicit existing edits.
A batch can combine local edits atomically. App edges resume Global settings through
whole-edge inheritance. No source reapplication, reset-all button/verb or field-selection flow is added.
Preference discovery marks speed as `bindingField`; remove unused `parameterOverride` storage
case. Keep the existing staged/continuous receipt grouping for parameter applicability; exact
route identity already exists in the semantic case and behavior/function receipt. Do not add
a second route tag or use the broad grouping for preservation. Keep mapping-policy discovery. Remove source-default receipt fields and update exact
unsupported-protocol diagnostics rather than leave hardcoded messages naming an old version.

#### Coordinated version boundary

| Contract | Previous → current | Reason |
| --- | --- | --- |
| Package format/API | Matching `16` → matching `17` only | Shared payload fields removed; older/mismatched versions reject |
| Native schema | `8` → `9` only | Native tuning shape and shared payload embedded in local data change |
| Native control | `9` → `10` | Interaction writes/readbacks change; source-default operation removed |
| Daily CLI output | `10` → `11` | New readback shape/default ownership and removed receipt fields |
| Settings helper | `8` → `9` | Native configuration/command Codable changes |
| Preference discovery | `2` → `3` | Storage projection and host-default metadata change |
| Parameter discovery / behavior receipt | `1` / `3`, unchanged | Existing parameter names/units and execution semantics retained |
| Author CLI envelope | `3`, unchanged | Envelope unchanged; advertised supported package version changes |
| App / minimum host | `27.3.0` → `27.4.0` | Old App must not claim support for the new package contract |
| Build | `12` → `13` at this baseline | Regenerate project with current manual signing/bundle IDs preserved |
| SDK release label | `1.0.0`, still unpublished | Explicit pre-public breaking API baseline reset, not a released compatibility promise |

Never decrease a build/version or silently reuse an already assigned wire version. Freeze the current API snapshot before an
explicit `--update-api` run; ordinary validation never updates it. No public SDK publishing,
remote tag, release distribution or website work is part of this cutover.

Every maintained source/example release advances its patch once for the delivered content
change while content IDs remain fixed. Unsupported historical examples/frozen data stay
unchanged and remain rejected. New readers reject all prior versions before interpreting
removed fields; new-version documents containing old fields also reject. No compatibility
reader, default-field decoder, converter or author migration hook is added. Preserve raw
originals under existing recovery rules; explicit synthetic rebuild tests are allowed, actual
personal-data reads/rebuilds are not. Rollback remains manual with original bytes and a
matching old executable; it never down-converts a new document.
