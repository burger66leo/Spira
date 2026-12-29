# Product roadmap

The selected launch pairs a fully free macOS App distributed through the PRIZM
website with the complete buildable Spira project on GitHub. The planned release requires no account,
payment or trial and removes the device limit and three-second wait. The native client has removed the access service.
[Transition and publication](#3-free-app-and-public-source)
owns the migration, release decisions and evidence still required.

Public SDK authoring delivery is selected alongside the App work, targeting stable SDK
1.0 after the remaining physical, independent-author and distribution acceptance.
The implemented author surface starts with package operations and independent Edge/Dial gestures; optional configurations arrange them across an App. SDK, CLI and official examples retain their separate MIT scope.

Configuration control CLI is implemented as a separate workstream below; installed-product
acceptance remains. Alternate editors, direct Agent Action execution and arbitrary executable
plugins remain unselected. Bundled presets remain App resources; reusable gestures use SDK packages and applied settings remain configuration.

This page owns unfinished product work, selected batches and acceptance. Current
behavior belongs to [the gesture contract](GESTURE_CONTRACT.md); native boundaries belong
to [Architecture](ARCHITECTURE.md). Current versions and rejection policy belong to
[the contract](GESTURE_CONTRACT.md#current-versions-and-rejection-policy), not duplicated
version numbers here. The implemented author surface is fixed for this scope; only the
remaining validation and delivery gates below are selected. Local success does not establish public readiness.

## First-release convergence — selected batches

Ship native volume, supported-display brightness and window arrangement through Edge,
the supported Edge and Command Dial interactions, with native Settings, permission recovery,
personal configuration backup/restore and updates. Existing foundational
Actions, including Raycast command invocation and local commands, remain available through
native editors. Optional workflow content stays secondary and does not become a new
integration framework. Do not add providers, a
marketplace, an account system or a replacement Settings/rendering framework.

Keep the Foundation module, typed Actions/parameters, validators, bundled JSON presets
and development CLI. Module-level Swift `public` access supports imports by App/helper
and tools. Only the separately allowlisted author export forms the stable external SDK;
internal public visibility alone is not its support boundary. Do not mechanically
change access modifiers, rename all package/Action identities or move core logic into UI.
The release CLI remains internal distribution tooling, separate from the extension CLI.

| Batch | Depends on | Concrete deliverable | Exit evidence |
| --- | --- | --- | --- |
| C4 — Finish the three native workflows | Native runtime and shared editing core | Usable volume, supported brightness and native window commands/custom layouts, with understandable controls and failure feedback | Eight-language component/Settings review and complete native user workflows pass; advanced integrations do not block the primary flow |
| C5 — Qualify hardware and lifecycle | C4 | Observed gesture feel, permission/target recovery and production main/helper resource behavior on intended hardware | The feature, onboarding and memory acceptance below is observed on signed development builds; unsupported display/App boundaries are recorded |
| C6 — Free App and public source | Start alongside C4, finish before final C5 observations | Unconditional access, upgrade fixtures, reviewed public source tree and matching site preview | The [transition checks](#3-free-app-and-public-source) pass locally including an independent build |

| C7 — Produce a qualified candidate | C4–C6 | Clean committed App-only candidate, nested signatures, Developer ID/notarization, updater configuration and retained distribution evidence through the existing pipeline | Candidate identity/digest and archive/export/staple/Gatekeeper evidence pass; App-bundled CLI is embedded and independently verified; no standalone SDK archive/authoring examples are distributed |
| C8 — Rehearse and launch the App | C7 | Download/install, two-build update, offline use and public source and native-focused website handoff | All release/product/source gates pass on the exact candidate before requested promotion/deployment; rollback/withdrawal is rehearsed |

The author SDK is a separate parallel source artifact, not bundled into the App candidate.
C4's automated checks and inert presentation review do not close C5's physical acceptance.
Start C6 now. Repeat affected C5 workflows after removing access checks. C8 verifies the downloaded build against the reviewed source revision. Compiler checks run sequentially through guarded profiles.

### C4 — Primary native product completion

Complete volume and supported-display brightness with smooth bounded adjustment, including
response/start controls, bounds, recommendations and inert response exploration. Complete
all native window commands with capture/readback/restore semantics and native failure
feedback. Primary workflows use bundled presets and ordinary native editors exclusively.

Verify first-use selection, preparing/ready/neutral/cancel feedback, allowed editing,
invalid-input recovery, per-App inheritance, package template use, backup and reopen.
Keep settings controls understandable without package IDs, raw schema versions or CLI
instructions. Missing permission/target/device and no restore history report the native
cause; no installation advice or alternate provider is introduced. Use the existing
component/Settings Canvas composition and tests; do not add a new UI shell or rendering
engine. The acceptance sections below own the detailed scenarios.

### C5 — Physical acceptance before distribution qualification

Observe the selected feature workflows, visual onboarding and production memory acceptance
below on intended hardware with the actual signed development App. Keep build identity,
machine/OS, scenario, observation and result with retained local evidence. Establish
supported brightness coverage and constraints before writing product claims; classify
unsupported combinations as explicit limits rather than silently claiming support.

Dial native-rotation replacement uses the shared effective configuration and the existing
event tap. The temporary Affinity probe established rotate-only suppression with pure pinch
still working. Production integration requires a fresh physical check: enabled Dial prevents
canvas rotation while pure pinch zoom works, and disabling Dial restores native rotation on
a fresh gesture. Mixed-motion zoom and app-wide multi-trackpad scope are explicit limits in
the [contract](GESTURE_CONTRACT.md#dial-and-native-rotation); probe results alone do not
establish production acceptance.

Selected hardware scope is the current Mac first; a second Mac and multi-display
coverage remain deferred physical observations, not waived acceptance.

The [current physical-authoring status](#selected-work-physical-authoring-acceptance)
records what has been observed under the current input boundary. Earlier builds and
prototype observations remain in Git history and retained local evidence; they do not
qualify the current candidate. Cancellation, remaining target workflows, lifecycle and
minimum-supported-OS observations remain open.

Include permission denial/revocation/recovery, target changes/disconnect, sleep/wake,
helper open/close and reconnect. Measure the production main/helper aggregate and the
closed-window curve using the Instruments/heap workflow. Automated fixture
success and synthetic input are separate evidence. C7/C8 repeat installation-sensitive
checks on the actual distribution candidate; C5 cannot close those gates early.

### C6 — Free App and public source

Follow [section 3](#3-free-app-and-public-source) in dependency order. Verify [offline gesture access](ARCHITECTURE.md#offline-gesture-access) on the signed candidate.

### C7/C8 — Candidate, rehearsal and website handoff

Use the existing [release pipeline](reference/RELEASE_PIPELINE.md), release skill and
[P3 operational batches](#p3--standardized-release-system), rather than building another
publisher. C7 packages the main App, its required helper, App-bundled command-line executable,
internal linked dependencies and bundled presets. The CLI schemas/license are App resources;
the SDK source archive and authoring examples remain separate artifacts. Development tools still validate the candidate's source and bundled resources.
Canonical candidates require clean committed inputs and fresh qualification evidence.

C8 observes downloaded installation, permissions/helper continuity, the selected native
features and offline upgrade scenarios on the exact signed/notarized candidate. Rehearse an
update between two candidate builds using the current supported configuration format;
do not reintroduce rejected development formats to create update fixtures. Verify settings
and package persistence, offline/error recovery and failed-update/withdrawal behavior.

Website edits belong in `prizm-web` under its own instructions. Align SDK availability
and developer-entry claims with the independent SDK gates below; present
native features, supported hardware, setup, free use and source access, download/update and known
limits. Preserve current terms and public-input ownership; use explicit snapshots/handoff,
never a sibling build dependency. Candidate preparation is separate from any requested
upload, promotion, service retirement or website deployment.

### Batch completion and first-release exit

Each batch produces a bounded reviewable change, relevant validation and a task-only
Git commit; fix observed regressions before starting its dependent acceptance. Record
remaining hardware/service/environment blockers in the existing acceptance owner rather
than declaring a partially observed batch complete. Keep evidence in the existing diagnostic
or release artifact roots; do not create per-batch specifications or completion receipts.

The App can ship when the remaining C4–C8 and the linked feature, onboarding, resource, public source and
release gates are complete. The stable whole-App author SDK has its own selected delivery gates below. Alternate
editors, Agent runtime control and a marketplace remain outside that selected scope.

## 1. Complete the native feature workflows — current work

Finish a small built-in preset catalog around native volume, supported display brightness
and window commands. The provider implementations exist; product/hardware acceptance
remains. Old window payloads are rejected without conversion. Raycast command invocation is a
foundational Action; the Raycast recipe package is optional.
Preset or package count is not a release gate. The local optional-package flow offers
CalDays, DaVinci Resolve, Finder, Raycast and Safari offline through source-only review;
the default catalog initially acquires volume, windows, navigation and starter. All saved sources reuse
existing update/removal and independent-use storage. One native catalog now owns package,
recipe and kit projections plus local delivery states; Settings no longer merges separate
registries or legacy reference adapters. CalDays/Finder delivery uses explicit
author-source synchronization with drift checks. Installed-App acceptance covers source
import, explicit App/Global application, source-only update/removal and removal persisting
across restart. Physical gestures and effects in target applications remain open.

### CalDays author workflow — selected

CalDays is a declarative Apple Calendar package: `localCommand` calls the system
`/usr/bin/defaults` executable directly with the selected 2–7-day argument. No dedicated
CalDays CLI, Node runtime, script dependencies or App build dependency on its checkout
are required. The top edge offers all six choices; Dial uses 2/3/4/5/7. A valid release
executes once. Source JSON is validated and packed with the SDK author CLI; checking
that package never writes Calendar preferences.

The local author-to-use flow and a Calendar Edge effect have been observed in Debug.
Remaining acceptance covers Split View preservation, negative App scoping, physical Dial
behavior, reopen/update of the placed source and the signed download candidate. Requalify
the current source/App identity before making public support claims. Source review/save,
placement and observed Calendar effects remain separate outcomes. SDK dependency inspection
and path rebinding remain available for integrations with external tools.

### Concrete native features

A feature package delivers a specific user task. App launch, URL opening and keyboard
shortcuts are foundational Actions rather than separate feature-package milestones.
Multiple templates or modes of the same feature belong to that feature's package.

Selected feature implementation is limited to the following workflows. Definition,
compiled snapshot and session boundaries are owned by Architecture; remaining work is
product/hardware acceptance. Resolve physical acceptance is tracked
below as part of the optional author examples, separately from the native feature release gates. Additional integrations and utility packages remain deferred;
do not begin them merely because the shared Action types can represent them.

| Native feature | User outcome | Delivery direction / current boundary |
| --- | --- | --- |
| Volume | Adjust volume smoothly with optional bounds | Existing native provider; smooth bounded mapping with captured audio target |
| Brightness | Adjust supported display brightness smoothly with optional bounds | Existing native provider; establish actual supported display coverage |
| Window arrangement | Arrange the focused window without installing another app | Native provider implemented; physical and distribution acceptance remains |

Raycast slot binding is an existing connector to preserve and verify, not a requirement
to create more feature packages. AeroSpace, MonitorControl integration, media/clipboard/
snippets/search utilities and Workspace sequencing are not selected work.

### Resolve shuttle — remaining physical acceptance

The foreground Shuttle implementation is ready for physical acceptance. Its behavior and
adapter timing belong to the [command-session contract](GESTURE_CONTRACT.md#shuttle-command-sessions)
and [execution boundary](ARCHITECTURE.md#shuttle-execution). Earlier keyboard/prototype
trials establish feasibility only; they do not qualify current physical gestures.

Use a separate fixture project/timeline with generated media and record App/source identity.
Remaining observations are:

- Repeated forward/reverse requests, slow-to-fast and high-to-low changes, both reversals,
  rapid changes during restart, and reproducible tiers from an explicit stopped baseline.
- Return to neutral, lift at every tier and cancellation; confirm observed stop and no
  delayed restart after lift or interruption. Keep warm-up and timeline-boundary cases separate.
- Foreground loss, target exit, permission loss and input interruption terminate future
  output. Returning to Resolve requires a fresh touch. Background stop is excluded; do
  not activate Resolve or send a global stop key as cleanup.

Observe playhead movement separately from accepted key posts or requested tiers. Qualify
stop/restart timing from actual playback and hand feel; scheduler tests and dispatch time
alone do not establish playback latency. Keep raw evidence in the existing ignored
`.build/resolve-input-validation/` run directories.

#### Shuttle focus policy — deferred candidate

Keep the existing foreground guard and manual prerequisite: keyboard focus must be in the
intended playback area. Shared failure feedback and matching-contact guards are implemented;
physical failure/stop observations remain part of the workflow above. The
[focus policy](GESTURE_CONTRACT.md#selected-focus-policy-not-implemented) is a deferred
candidate, not an implementation checklist or a prerequisite for the current SDK scope.

Text/modal probes have not qualified playback-area classification. Further rename,
secure-input and layout testing, automatic focus selection, AX observers, timeline/source
identification and small focus guards remain deferred. Track-height authoring, coordinates
and calibration are unselected. Reopen these only for a concrete valuable workflow with a
reliable input contract; do not extend the SDK to rescue a prototype.

### Authoring scope — implemented boundary

Operations, independent Edge/Dial gestures and optional configurations are implemented.
The current scope retains built-in modes, starter-first init, explicit gesture-file paths
and the existing minimal generated layout. No new mode engine, wizard, registry, provider
or SDK feature is selected. The [SDK guide](../Packages/SpiraExtensionKit/README.md#init-and-file-ownership)
teaches authoring; [supported routes](GESTURE_CONTRACT.md#supported-routes) and validators
own behavior and field constraints.

The content/local-input separation, source-output protection, current-version diagnostics,
clean SDK export and bundled CLI checks have local acceptance. Future work here is limited
to reproduced defects and the physical/publication gates, without reopening the model.

### Source library and application — remaining acceptance

Built-in and third-party packages use the same library, review and App/Global application
pipeline. Source update/removal preserves applied settings; adopting a new source requires
explicit destination/part confirmation. App/CLI planning and isolated transaction checks
are complete. The [architecture](ARCHITECTURE.md#package-unit-architecture) owns implementation;
[stable-publication acceptance](#remaining-acceptance-before-stable-publication) owns the
remaining exact-candidate source review, application, recovery and update observations.

### Selected work: physical authoring acceptance

The [shared authoring contract](GESTURE_CONTRACT.md#planned-shared-authoring-contract),
SVG/package-palette cutover and isolated App/helper/CLI acceptance are complete.
[Storage guidance](DEVELOPER_STORAGE.md#full-settings-helper-integration) owns the signed
integration workflow; [architecture](ARCHITECTURE.md#monochrome-icon-boundary) owns rendering
and geometry lifetimes; the [shared Canvas](../Tools/SettingsPreview/README.md) compares pixels.

Isolated physical Edge/Dial feedback acceptance is complete: SVG rendering, Edge haptics,
Dial selection and rapid close/reopen preserve the new presentation. Those feedback checks
suppressed Actions. With real output enabled under the current content/local-input boundary,
isolated Volume baseline and continuous-reset acceptance now cover smooth adjustment,
release retention/stopping and restoration of the session's initial volume after neutral release.
Same-route source replacement retained stored tuning and felt approximately unchanged;
that observation does not establish a precise sensitivity comparison.

Volume-to-Shuttle mode switching and physical Shuttle neutral/release stopping remain
unobserved in this acceptance session. Resolve Shuttle retains its Resolve-only boundary.
Keep stored-setting evidence separate from desktop effects, and include reviewed recovery
and round trips without reading or rebuilding incompatible personal settings. Remaining
provider/hardware effects, SDK publication, notarization and website distribution require
their own acceptance.

Broader Shuttle support and marketplace infrastructure remain unselected. Compatibility
readers remain excluded; SDK publication follows the separate acceptance gates below.

### Content and local tuning — implemented boundary

The content/local-input boundary and isolated SDK/App/CLI/Canvas acceptance are implemented.
The [gesture contract](GESTURE_CONTRACT.md#selected-simplification-author-content-and-local-tuning)
owns exact fields, versions, replacement/reset rules and whole-owner Global capture.
Confirmed App placements are independent; source lifecycle changes do not rewrite them.
Personal settings are not read or rebuilt as part of validation.

#### Validation ownership

Use the [clean SDK checks and signed Settings integration workflow](DEVELOPER_STORAGE.md#full-settings-helper-integration)
for author-to-application parity, cancellation, source lifecycle, route changes, stale reviews,
local tuning and selective reset. The [shared Canvas](../Tools/SettingsPreview/README.md)
compares the same inert planner candidates across editor, direct application and configuration
confirmation in both appearances. The fixture control bridge belongs only to the signed
integration host; it adds no production input owner or helper capability.

[Compatibility baselines](GESTURE_CONTRACT.md#compatibility-baselines) remain immutable.
Retain original-byte protection and manual rollback; add no migration hooks, compatibility
readers or automatic personal-data rebuild. Completed batch/file inventories stay in Git history.

#### Remaining acceptance

[Physical authoring acceptance](#selected-work-physical-authoring-acceptance) still owns real
feel, provider effects and Resolve playback against the current content/input boundary.
Fixtures and component captures do not establish these observations, stable SDK publication,
notarization or website distribution. Follow their existing selected gates separately.

### Selected work: native window acceptance

The native window provider, current-format bundled presets, focused-window
capture, bounded background AX access, geometry/readback, restore history and three-language
Settings integration are implemented. New starter templates use `app.spira.windows`;
old Rectangle templates and applied Actions are rejected. Behavior
and compatibility belong to the [native window contract](GESTURE_CONTRACT.md#native-window-command-contract),
and runtime ownership belongs to [execution](ARCHITECTURE.md#execution).

The selected extraction uses Rectangle v2.0.3 formulas with pinned provenance and MIT /
Spectacle attribution in `Spira/Resources/Licenses/Rectangle.txt`. It adds no Rectangle.app,
new window-manager process, shortcut framework, private window-id symbol, snapping monitor
or animation engine. Next/previous display, custom gaps, drag
snapping, multi-window tiling and Spaces navigation remain candidates. Passive Stage
destination previews, corner quarters, centered columns, center-only placement and
preference-based Stage Manager strip reservations and explicit fullscreen/exit commands
are implemented;
qualify their actual appearance, cancellation and placement agreement on hardware.

Remaining native window acceptance:

- Observe all supported commands in Safari, Finder, Terminal and a Chromium/Electron App on
  intended hardware, including minimum sizes, same-app focus changes, manual moves,
  failed restore, close/reopen, sleep/wake and permission denial/revocation/recovery.
- Observe portrait/multiple displays, mixed scales, Dock/menu-bar reservations and
  display disconnect. Automated coordinate/transport fixtures do not replace these checks.
- Measure idle and repeated-window history memory on the production process. Comparable
  Release size checks and bounded fixture history do not establish a production memory budget.
- Qualify helper signatures, downloaded installation/update, Accessibility continuity and
  actual Developer ID/notarization through the existing release workflow. Local Apple
  Development builds and fixture success do not establish distribution readiness.

Run `./dev check test-windows` for geometry, transport/ownership and native/package rejection
coverage, then the affected Settings service, localization, SDK, CLI and documentation
checks. Keep compiler checks sequential through the guarded storage profiles. Physical
or distribution acceptance remains open until its actual evidence is retained.

### Selected work: validate the simplified starter workflows

The three current routes, reader versions and rejection policy belong to
[the gesture contract](GESTURE_CONTRACT.md). Spira owns gesture recognition, command
selection, scalar sessions, feedback and validated configuration. The native provider owns window workflows. The SDK describes native scalar adapters;
third-party executable registration, new IPC transports and sequences remain deferred.

Remaining acceptance is concrete:

- Beyond the observed Volume baseline/reset, verify device disconnect, external adjustments,
  authored narrow ranges, starting outside the range and cancellation. Qualify native
  brightness separately on supported displays; this does not add an author SDK route.
- Exercise current native window settings on intended hardware; confirm that failure
  reports the native cause and restore requires native owned history. Qualify native
  starter commands through the native window acceptance above.
- Render continuous and command Detail states in all eight App languages; exercise
  built-in preset selection → explicit application → allowed edits → configuration backup
  → reopen without CLI dependence.

Native and package removals never silently convert old positional or native window data.
Rejected files remain preserved; author re-export or developer reset is explicit.
AeroSpace, MonitorControl integration and additional feature packages remain deferred.

Bundled preset JSON remains an internal authoring format, loaded and validated through
the shared module. Development CLI and schemas help maintain it; ordinary users configure
features in native Settings. Personal configuration backups carry applied setup and stay
separate from authoring/catalog sources. Runtime and data formats remain in their existing
contract/schema owners; this roadmap does not create another format.

The [source-library workflow](#source-library-and-application--remaining-acceptance) covers
source acquisition and application in native Settings. Public author SDK delivery and
[Configuration control CLI support](#configuration-control-cli--implementation-and-remaining-acceptance)
have separate acceptance gates.

### Foundational Actions

These are the building blocks available to gestures and the Command Dial. Their
configuration, discoverability, execution feedback and recovery are baseline product
work alongside the first feature packages; they are not extra plugin-count milestones.

| Action | Baseline behavior | Current native/internal implementation |
| --- | --- | --- |
| Launch application | Select an installed app, open/activate it, report an unavailable target | Native action and current package contract |
| Keyboard shortcut | Record/configure a key combination and send it to the intended foreground app | Native Action, local recorder, captured-target Settings test and three editable Stage templates; real App/keyboard-layout acceptance remains required |
| Open URL | Configure and open HTTP/HTTPS or mailto links | Native action and current package contract; arbitrary app schemes remain a scope decision |
| macOS Shortcut | Search/select a named Shortcut, refresh the library and observe execution failures | Native Action and current package format; exact-name targets, missing/duplicate detection and bounded process lifecycle; real library/system-effect acceptance remains |
| Raycast command | Connect a copied command link, validate options and request launch | Foundational native/SDK Action independent of optional content packages; requires local Raycast/command setup. The reverse-direction companion is an unmigrated prototype and remains deferred. |
| Shell command | Configure a local command and optional working directory | Native action and SDK `localCommand` with explicit executable/arguments; local setup remains required |
| AppleScript | Configure and run a local script with understandable failures | Native editor action; no dedicated declarative AppleScript operation |
| Window layout | Trigger a verified window command | Current `windowCommand`/`windowLayout`; unsupported providers are rejected |
| Volume control | Supply scalar execution for supported value routes | Native action/current format exists; smooth bounded output through one value session |
| Brightness control | Supply native scalar execution on a supported captured display | Native action and current package format; building block of the brightness package |

Action discovery and parameter contracts now come from the shared SDK registry; CLI
uses that source, and portable-to-native conversion is typed. Foundation Actions have
an explicit package-version boundary. Product acceptance still requires physical target,
permission, foreground-focus and external completion checks. Process/application/link/key
handoff confirms a request; asynchronous completion tracking remains separate work if a
concrete feature needs it. Keep Workspace sequencing deferred until that need is defined.

These action types already exist; this table tracks remaining product acceptance. Native Action support does not imply that
external packages can declare every type. Expand the SDK allowlist only through an
explicit contract/schema/validation change; do not bypass it with an invented package.

Verify editing, save/reopen, target/permission failure, Debug suppression and local setup. One-shot Actions may be selected by the Dial
or command gestures; scalar providers require their continuous lifecycle.
Multi-action sequences, dynamic text/context injection and new provider types remain
separate scope decisions rather than assumed baseline capabilities.

### Feature acceptance

Each offering must pass the whole user workflow:

- Choose a built-in or imported package template, apply it, and understand its controls.
- Configure permitted values; reject forbidden or invalid edits without losing valid data.
- Execute on intended hardware, including neutral return, cancellation and provider failure.
- Save, quit/reopen, and export/import without losing configuration or local setup requirements.
- Verify the native UI in English, Simplified Chinese and Traditional Chinese using
  component previews and the shared Canvas, then assess actual gesture feel on hardware.

Data design and execution boundaries evolve with these native feature workflows. Change architecture when a concrete workflow exposes a missing boundary.
Use the shared internal definitions, validation and native execution path for bundled
presets and personal configuration. Keep author definitions, user overrides, resolved results and live
session state separate.

Developer fixtures may exercise read → preview → revision-checked apply → readback,
including invalid edits, no-ops, stale revisions and timeout recovery. The same native
editing guarantees are required by Settings; proving an external Agent/client workflow is
not first-release acceptance.

Exit when the selected native offerings and their product/hardware gates are complete.
Do not add a new provider solely to fill a count.

### Selected supporting work: production memory acceptance

Use Instruments, saved heap graphs and external per-process footprint observations to
establish a production baseline: idle, 20 Settings open/close cycles and repeated gestures.
Measure both main and helper processes on the same signed build/hardware and retain the
closed-window 10/30/60-second curve. Explain sustained growth before selecting an
optimization. Passive display subscription overhead and actual device input remain part
of acceptance; synthetic lifecycle fixtures do not establish a production memory budget.
Use the existing [heap ownership workflow](DEVELOPER_STORAGE.md#heap-ownership-and-configuration-diagnostics)
and keep this acceptance separate from feature package count.

The Settings helper and main-owned service transports are implemented. Use the
[full Release integration check](DEVELOPER_STORAGE.md#full-settings-helper-integration)
to verify the complete workspace with isolated service fixtures. Remaining acceptance:

- Measure the production main/helper aggregate footprint and closed-window curve with
  real input, normal gesture overlays, passive previews off/on and the intended signed build.
- Physically verify onboarding, permissions/denial/recovery, continued gestures while
  Settings opens/closes, update UI and reconnect/disconnect behavior.
- Qualify helper signing/embedding, Hardened Runtime, downloaded installation/update,
  owner replacement and permission continuity through the existing release pipeline.

Temporary fixture configuration, and synthetic input do not establish
these physical or distribution gates.

Changing the RealityKit view API and custom Metal rendering remain candidates rather
than selected replacement work. Probe success alone does not complete these gates.

### Visual onboarding — remaining acceptance

The three-stage visual guide uses a full-window Metal light field in the App palette, central page
composition, native device/outcome illustration, real permission cards and one Gesture
Settings handoff. Reduced Motion freezes the decorative field and illustrative movement. Current
behavior belongs to [app entry](reference/ONBOARDING_AND_APP_ENTRY.md#visual-guide-and-first-use-handoff);
preview and asset governance belong to the [UI workspace](reference/UI_WORKSPACE.md#onboarding-composition-and-assets).
Implementation and automated checks do not establish installed first-use acceptance.

Selected remaining design review: audit the eleven Preview states in the full-window
composition, then review the concrete starter-template handoff. The [flow proposal](reference/ONBOARDING_AND_APP_ENTRY.md#flow-redesign-under-review)
records the review matrix, implemented page responsibilities and remaining candidate
behavior. Permission, fresh-touch and finish-time readiness gates remain required. Starter-template selection and guided practice remain candidates
until their configuration ownership and destinations are decided.

Selected remaining qualification:

- Observe fresh-install and returning-user flows on the intended signed installation,
  with a built-in trackpad and a supported external trackpad.
- Observe actual permission denial/grant, System Settings return, missing App entry,
  reconnect/relaunch, revocation before finish, unfinished-guide close/relaunch and menu-bar return.
- Verify keyboard/VoiceOver, Reduced Motion, eight-language layout, light/dark appearance
  and actual minimum window size. Native snapshots establish layout only; Canvas and
  real interaction observations remain separate evidence.
- Use the existing release workflow when qualifying a downloaded website build. No
  permission toggles or production configuration are changed merely to create fixtures.

Candidate extension: an optional guided first gesture after setup. The welcome
volume meter demonstrates an outcome only; it is not a practice engine or recognizer. Before
implementing practice, decide simulated versus real feedback, temporary configuration
ownership, outcome persistence and teardown. Preserve normal execution policy and
verify cancel/lift, abort, disconnect and permission loss. Real actions require an explicit
start outside the existing verification guide; this candidate does not block setup.

Assess first-use sessions by whether a new user can explain the feature, grant access,
confirm a touch, find a starter template and reopen Spira without assistance. Record where
help was needed and elapsed time excluding System Settings detours; establish a baseline
before selecting numerical targets. Accounts, paywalls and analytics are outside this work.

## 2. Deliver the SDK to external developers — remaining acceptance

The authoring model, init, JSON file workflow, validation/packing, source-output protection,
App-bundled CLI and clean standalone export are implemented. Keep this scope fixed; no
additional SDK features or structural redesign are selected. SDK, CLI and official examples
retain their MIT licensing scope. The [SDK entrypoint](../Packages/SpiraExtensionKit/README.md)
owns the supported surface, and the [version contract](GESTURE_CONTRACT.md#current-versions-and-rejection-policy)
owns current reader/API/protocol versions and rejection policy.

Author source delivery and App execution remain separate. Packed sources enter the shared
library; reviewed application creates independent local settings. Standalone SDK exports contain
only the allowlisted author source, schemas, fixtures, examples and API baseline, with no
native App or host-control client. Local automated/isolated acceptance does not establish
stable SDK publication or support for a downloaded candidate.

### Author CLI delivery — remaining candidate acceptance

The App includes the author executable and explicit command-entry management; the standalone
SDK remains an optional source artifact. Authors do not need Xcode for the App-bundled CLI.
The [authoring architecture](ARCHITECTURE.md#authoring-entrypoints-and-delivery) and
[CLI guide](reference/EXTENSION_CLI.md) own responsibilities and commands.

Remaining downloaded-candidate observations:

- Verify exact nested CLI signatures, architectures and resources on the distribution artifact.
- Exercise first installation, command entry/PATH, relocating/updating the App and removal,
  preserving unrelated existing tools and installation ownership.
- Observe cold/running App source review, cancellation/failure, first-use onboarding and
  reopen/update. Source saving, placement and actual effects must be recorded separately.

### Configuration control CLI — implementation and remaining acceptance

The App-bundled configuration CLI and Settings share typed planning, one host write authority,
reviewed candidates and source-independent applied settings. Discovery, inspection, local
parameter edits, enable/disable/inherit and bounded write-result queries are implemented.
The [architecture](ARCHITECTURE.md#configuration-control-cli) and
[editing contract](GESTURE_CONTRACT.md#cli-configuration-editing) own the current boundaries.
No offline settings store, old command listener, compatibility reader or automatic rebuild exists.

Before declaring public installed-product support:

- Observe the exact signed/notarized candidate on minimum/current supported macOS: service
  startup/shutdown, App copy identity, first use, active Settings, local dependencies,
  reopen and update. Local fixtures do not qualify that artifact.
- Complete an independent end-user Agent discovery → Profile/edge/Dial plan → apply →
  native Settings readback workflow. Configuration acceptance does not execute an Action
  as proof of correctness and is separate from the first-release gates.

Direct desktop Action execution, alternate editors and new public host-control surfaces
remain unselected; this cleanup does not expand CLI support.

### Remaining acceptance before stable publication

- Complete the [deferred physical authoring observations](#selected-work-physical-authoring-acceptance),
  including current Calendar/Resolve workflows. Freeze the supported model/source API and
  compatibility promise against the qualified identity; do not introduce another format cutover.
- Observe the signed candidate's author-file selection, source/part review, cancel, confirmed
  apply, source removal, reopen and backup/restore. Verify first-use/returning recovery,
  failed backups and permission/target/local-setup failures without losing settings.
- Qualify Apple Silicon on the declared minimum and current supported macOS using the
  declared compiler; verify the candidate App against the manifest minimum host before
  publishing a compatibility matrix.
- Have an independent author complete the delivered Swift/JSON examples using public docs,
  identifying same-name sources and preserving unrelated settings at the reviewed destination.
  Distinguish saving, applying and physical execution. Retain first-public golden artifacts
  and the existing consumer/API checks for subsequent releases.
- Produce the final clean source export with hashes, license and support/version matrix.
  Publish the author SDK from the allowlisted tree in its own GitHub repository. Lead
  with Window Halves, one physical demo from the qualified App and the prepacked
  Window Halves JSON from that export. The README sends download traffic to
  the product site and leads authors from the packed example to editable JSON and Swift.
- Once both public links work, announce the demo and App download first. Follow with
  the Window Halves import-and-edit walkthrough, then use first-week download and
  author feedback to fix onboarding. GitHub handles reproducible author SDK issues;
  private installation diagnostics use product support. Maintain the sources in
  the App repository and export when the author surface changes.
- Remote creation, tags, push, website claims and publication require their own authorization
  and must refer to the actual delivery.

## 3. Free App and public source

**Public release pending.** The native client runs without activation or a trial.
[Contributor builds](../README.md#build-from-source) and the website's free-access
pages are available for review. Remaining release evidence follows below.
Keep the App, helper, gesture engine, UI, SDK, CLI, examples, tests, build tools and
developer documentation together in a public project. Preserve the stable SDK boundary
and optional standalone export. Public source does not make internal APIs supported.
The PRIZM site stays in its own repository. Signing credentials, user records and
private operations remain outside public source.

### Migration order and evidence

1. **Capture upgrade evidence.** Freeze sanitized
   build 15 settings, preferences, imported sources and backup fixtures. Use the
   [frozen Windows package](GESTURE_CONTRACT.md#compatibility-baselines) for bundled content. Record expected behavior for new,
   free, trial, expired, activated, revoked and unavailable Keychain states. Inventory
   distributed builds, reviewer links, actual orders and active service dependencies
   before scheduling retirement. Public sales are disabled in the current plan.
2. **Verify offline gestures.** Exercise first eligible Edge and Dial actions in
   every prior state, offline and after restart. Preserve deliberate dwell,
   recognition thresholds, cancellation, target checks and user-configured timing.
   Verify continuous controls, release without a late action, sleep/wake and reconnect.
3. **Observe the downloaded client.** Verify fresh and upgrade fixtures without
   reading credentials, contacting Polar or the trial service, or prompting for a key.
   Record requests during launch, wake and use. Preserve packages, settings, backups,
   permission identity and unrelated Keychain data. Review all eight locales,
   accessibility labels and screenshots. Document remaining network behavior.
4. **Inspect release contents.** Verify the App and helper exclude retired endpoints,
   test configuration and activation UI. Retain SDK licenses, third-party notices,
   signatures and update checks. Confirm the website sync works after resource removal.
5. **Retire services separately after rollout.** Inventory Preview and Production
   trial Workers, D1 records, secrets, Polar products and review builds with their
   owners. Keep a supported upgrade path and a dated notice for old clients. Resolve
   any existing customer commitments and retention requirements before shutdown.
   Observe old-client failures and rehearse restoration before disabling endpoints.
   Require explicit approval for service changes, credential retirement or data deletion.
   Verify the new build still works with old endpoints unavailable.

### Public repository preparation

Start this review alongside step 1. Repeat it on the exact publication tree.

- **Rights review.** Follow the [component notices](../NOTICES.md). Verify asset
  provenance, the private MultitouchSupport declarations and all required notices
  on the exact release tree. Resolve outstanding redistribution questions before
  publishing. Keep Blender files, raw exports and receipts private. Include only the runtime USDC.
- **Clean initial snapshot.** Retain original history privately. Export the reviewed
  source as a single initial commit with attribution and keep the source revision
  mapping private. Use `git archive` on the reviewed tree with the committed
  `.gitattributes` exclusions. Check that the Affinity original, trackpad
  authoring files, raw exports and receipts are absent from both ZIP and bundle.
  Create the bundle from a fresh repository initialized with that archive.
  Git clones and bundles of the private repository retain the excluded files. Keep the buildable Icon Composer document. Audit the final files,
  Git refs and downloadable artifacts for credentials, private paths, customer
  data and operational settings. Never change visibility on the original repository.
- **Independent build.** Verify the contributor path from a fresh clone on a second Mac
  with documented Xcode/macOS versions and available dependencies. Remove assumptions
  about Leo's checkout, private Devkit access, external disks, signing team or the
  website. Provide a local signing override for contributors while preserving official
  identities. Build App, helper and CLI, run focused tests and try a real gesture.
  Document permission differences and how to avoid replacing the official install.
  Keep release credentials out of fork builds and untrusted CI.
- **Community readiness.** Pair the README demos with the verified official download.
  Test the issue forms, read-only CI and private reporting channel before inviting contributions. Have an independent reader reproduce installation
  and find the source corresponding to the download.

## 4. Release through the website

1. In [prizm-web](../README.md#website-development), first make the snapshot importer,
   verification scripts and tests independent of commerce files. Keep explicit sync
   from committed native inputs for semantic colors and SDK examples. Verify a sync
   before and after native resource removal. Ordinary builds remain independent.
2. Replace pricing, checkout, Pro comparisons and activation instructions in all eight
   languages with download, source, permissions, limitations, help and upgrade guidance.
   Preserve legacy FAQ anchors and route old purchase links to migration information.
   Review privacy, use and historical purchase policies against observed behavior.
   Check metadata, localized routes, redirects, mobile and desktop previews and run
   `npm run check`. Keep staging unindexed and unavailable downloads disabled.
3. For C7/C8, pair the reviewed source revision with the signed, notarized DMG,
   digest, release notes and update feed. If using a clean snapshot, build from that
   tree and verify its mapping. Test clean install, denial and recovery, build 15
   upgrade, backup restore, offline gestures and failed updates on real hardware.
   Rehearse withdrawal and retain a free fallback build before retiring old services.
4. After explicit publication approval, publish the reviewed source and matching
   release, verify unauthenticated clone and download, then enable the localized
   website links and indexing. Check the live source, digest, installation and
   update path before announcing. Pause announcements and withdraw a broken download
   if verification fails. Assume public source copies persist.

### Launch and follow-up

Lead with a short real Edge and Dial demo and a direct download. Follow with the
Window Halves tutorial once SDK acceptance passes. Use GitHub for reproducible bugs
and demos, private support for personal diagnostics. Review first-week installation
and permission issues, then first-month aggregate downloads, source engagement,
independent builds and shared packages. Use available aggregate counts and voluntary
feedback without adding in-App tracking. Prioritize blockers over star counts.

Optional sponsorship without entitlements, a curated extension gallery and community
events are candidates after launch. Paid unlocks, recurring billing and an account
service are outside this release.

## Updates and distribution — work across the stages

Qualify the existing upgrade, rejection and preservation policy on native features, then
verify an installable, updatable candidate through C7/C8. Track three independent changes:

| Change | Required decision and acceptance |
| --- | --- |
| App binary | Sparkle 2.10.0 is integrated with configuration-gated startup; installed-App update qualification remains pending. Verify signed downloads, installation, version checks, release notes and failure recovery through the [release batches](#p3--standardized-release-system). |
| User configuration | Verify rejection, original-byte preservation and explicit recovery on the actual predecessor/candidate before public compatibility promises. The gesture contract owns current reader boundaries; development baselines do not imply conversion or automatic rebuilding. |
| Internal presets / tooling | Keep bundled data and applied snapshots validated. Stable author SDK delivery is selected below; source updates must not rewrite applied snapshots. |

Release signing/notarization and Hardened Runtime feasibility should be tested early
with Spira's actual input/providers and helper components. Do not leave distribution
problems until the website launch milestone.

## P3 — Standardized release system

Priority: **P3**. CLI/adapters and native updater implemented; operational acceptance pending; this does not replace
current native-feature and public source acceptance or mean the App is ready to publish.
P3 is a work priority, independent of the numbered product stages above.
The goal is a reproducible local-first candidate pipeline with explicit testing and
public promotion, later runnable in CI with the same semantics.

The [release pipeline](reference/RELEASE_PIPELINE.md) owns architecture, CLI
effects, evidence identity, channels and recovery. The
[release-workflow skill](../.agents/skills/release-workflow/SKILL.md) guides bounded
batch implementation and operation. The CLI is `Tools/Release/spira-release`; `./dev check test-release-tools` tests its state and
failure boundaries. Signed/notarized artifacts and the isolated R2/custom-domain A/B
flow have exercised background download, verified quit-time installation, relaunch and
configuration retention. Stable publication has been exercised with 27.4.1 (build 15).
Full permission/provider/offline/error-path acceptance remains pending. The resumable candidate pipeline
can produce a verified local DMG with Apple notarization and no R2 reservation. The
hosting diagnostic entrypoint and production public bucket/domain/cache rules are
implemented; hosting probes retain actual infrastructure acceptance independently.
Selected compatibility work for the next candidate:

1. Freeze the build 15 App fixtures defined by the
   [upgrade compatibility review](reference/RELEASE_PIPELINE.md#upgrade-compatibility-review)
   and add their load, edit and reopen assertions to the owning tests.
2. Qualify the signed build 15-to-candidate update with those settings, installed
   package sources, free access across legacy states and permission continuity. Exercise backup recovery
   if the candidate changes the written format.
3. At the first stable SDK publication, freeze its public API and author fixtures
   under its own release identity.

Add a conversion when a concrete persisted contract changes. The
[version policy](GESTURE_CONTRACT.md#compatibility-baselines) defines the storage
guarantees and the pipeline owns how each candidate verifies them.

Run the remaining B1–B7 operational rehearsals in dependency order. These labels track
unfinished acceptance, not a new implementation sequence or authorization for external
effects. Complete local preparation before seeking any still-missing authorization for a concrete Apple submission, remote target
or public channel. Preserve existing user authorization rather than asking again.

| Batch | Remaining acceptance |
| --- | --- |
| B1 — State and local qualification | Rehearse the private shared build reservation ledger against the configured actual R2 target |
| B2 — Distribution archive | Verify the configured feed endpoint, actual permissions and representative providers on the installed distribution candidate |
| B3 — DMG and notarization | Rehearse unknown-submission reconciliation and clean-user/offline installation |
| B4 — Sparkle and qualification | Observe manual checks, stable-only delivery (including previously opted-in installs), OS/version filtering, signature failures, unavailable/interrupted downloads and settings retention and offline use. Beta delivery remains deferred |
| B5 — R2 transport | Verify interrupted upload recovery against the actual target; multipart resume remains deferred |
| B6 — Promotion and withdrawal | Rehearse authorized real target withdrawal and cross-host publisher conflict |
| B7 — Release rehearsal | Complete actual permission/provider/offline scenarios, failed-update recovery, production publication/withdrawal and website handoff/deployment rehearsal with retained evidence |

Each batch updates implemented mechanics and removes completed detail here, retaining
only unfinished acceptance. Record concrete machine/service evidence in the retained
release output, not new per-task Markdown reports. Mocked adapters establish control-flow
correctness; actual Apple, R2 and installed-App observations establish operational readiness.

CI scheduling, automatic Git-tag publication, delta updates, phased rollout, signed-feed
key rotation automation and automated private Sparkle access are deferred extensions.
They are not required to complete the local-first P3 pipeline. Credential backup/rotation
procedure and a reviewed signing/feed-security choice are required before public use.

## Outside the first release

Hosted plugin marketplace/publishing, arbitrary executable providers, embedded custom
UI runtimes and a separate range-selection-then-adjust gesture remain deferred. They
are not prerequisites for native functionality or website distribution.
Alternate editors, direct Agent Action execution and companion publication remain deferred.
The separate Configuration control CLI acceptance is tracked above; it is not a
first-release prerequisite.
The selected stable whole-App author SDK is tracked separately above.
