# Onboarding and app entry

## Entry ownership

`AppCoordinator` owns one menu-bar item, one entry window, startup handoff and application lifecycle. LaunchServices and the runtime handoff still ensure one input owner. The preferences command and app-reopen handler route to the same window. First setup opens automatically; a completed, healthy install stays in the menu bar. Settings and Testing share their existing workspace after verified first-use completion.

The state machine is `preparing → onboarding | workspace`. Preparing waits for the actual asynchronous event-tap attachment (at most 500 ms) before classifying an otherwise healthy returning user as needing repair. No permission prompt, restart or recording happens automatically. The native menu provides status and the App commands described below.

`onboardingCompletedVersion.v1` is written only by the accepted finish action, after
permissions, connected input, an enabled event tap and a fresh active touch frame in the
same input session. Presentation alone never completes setup. Closing, disconnecting
the helper or quitting before finish keeps the guide required. A new launch starts at
Welcome only until setup has begun; subsequent launches resume from current permission facts. Existing recorded versions remain accepted for compatibility. Finishing setup opens Gesture Settings directly.

## Modules

| Module | Responsibility |
| --- | --- |
| `Domain/Startup/AppReadinessSnapshot` / `OnboardingPlan` | Separate authorization, hardware connection, event tap and contact evidence; decide first-run versus repair. |
| `Domain/Startup/TouchInputReadiness` | Session identity and monotonically increasing real-touch evidence. Empty/lift frames cannot confirm a touch; active touch frames advance the sequence. |
| `Platform/Permissions/Permissions` | Query IOKit/Accessibility, issue explicit requests, and open System Settings. Raw input is never substituted for authorization. |
| `Platform/Hardware/TrackpadManager` | One hardware subscription; reset session evidence on restart, reject stale callbacks and release timers/observers on stop. |
| `App/Startup/AppReadinessCoordinator` | App-scoped routes, completion persistence commands and formal execution readiness. No concrete service lookup. |
| `UI/Onboarding/State/OnboardingFeatureModel` | Stable steps, button commands, fresh-touch verification and error presentation. |
| `UI/Onboarding/SpiraEntryView` / `SpiraOnboardingView` | Entry presentation, repair banner and permission cards using semantic colors. |
| `InteractionReadinessGate` / `InteractionExecutionPermit` | Prevent mid-contact acquisition and invalidate queued effects when readiness changes. |

## Permission and recovery behavior

Only a user pressing a permission button requests access. Re-entering the app checks actual status and reconnects input when access changed. Authorization and runtime connection are distinct facts: granting a checkbox does not imply the event tap is attached or a device is connected. Reconnect and Restart are explicit verification-step actions; the latter waits for the old process to exit before opening the app again. The watcher
checks exit again after its ten-second deadline and does not reopen a still-running
App. Repeated restart requests share the first request.

Spira can also reconnect a registered touch device in the background. The existing event
tap observes the end of a native precise scroll without momentum. If the current input
session has received no active contact in the preceding second, Spira re-registers the
touch devices, at most once every 30 seconds. Idle time alone never triggers this check.
The existing session reset invalidates old gesture work. Local logs record the ages of
the last hardware callback and the last accepted contact at the time of an attempt.

After completed setup, users may browse/edit without access. The workspace shows why gestures are not ready and offers Check Setup. Revocation does not replace an editor with an unsolicited onboarding window; it stops formal interaction immediately when detected. The pure contact observer remains available whenever the underlying source can provide input.

Debug Mode is an internal action-suppression policy: only Debug builds accept
`SPIRA_SUPPRESS_ACTIONS=1` at launch. It has no Settings control or persisted
preference; Release builds always ignore it and the retired `debugModeEnabled.v1`
key.

During the guide, formal gesture execution is paused independently of the development-only Debug Mode policy. Entering the workspace enables it only if current readiness facts permit. If readiness changes during a contact, that contact is drained before a new one can be acquired. UI/action work queued under an older execution generation cannot run after permission loss, setup review, reconnect or re-enable. Cancellation still clears previews and restores unfinished continuous actions.

## Manual version rollback

Current-schema restore and application-version rollback are different operations. Spira
has no application-version rollback command or automatic restore-on-failure behavior.
The [gesture contract](../GESTURE_CONTRACT.md#current-versions-and-rejection-policy)
owns supported formats; the [storage boundary](../ARCHITECTURE.md) owns preservation.

1. Identify the old raw copy and an App build known to read it. Verify the raw file's
   byte count and SHA-256 against its matching metadata. A schema number alone does not
   establish which App build wrote it. Unknown compatibility requires investigation
   before replacing the active file.
2. Quit Spira and wait for its helper and all discovered writers to stop. Do not restore
   while another process may write. Stop if a writer cannot be stopped normally.
3. Preserve the newest active configuration's exact bytes in a **new** recovery pair under
   `config.json.backups`. Never reuse or alter the old pair. Record raw filename, byte
   count, SHA-256, preservation time and `preservedBy.kind = manual`; record known App
   identity/version/build and directly observed format with their provenance, otherwise
   `unknown`. Do not infer the original writer from the preserving App's version.
4. Read both new files back and verify the raw bytes, count, hash and filename correspondence.
   A partial pair is failure evidence, not a usable preservation result. Recheck that the
   active file still equals the bytes just preserved. If it changed, stop and preserve
   the new bytes before reviewing again.
5. Re-read the old raw and its metadata immediately before replacement. Verify their
   filename correspondence, byte count and SHA-256 again; stop if anything differs from
   the reviewed pair. Restore those exact verified old bytes, then read the active file back and verify its hash
   and count against the old pair. Leave all recovery pairs intact. Manually start the
   compatible old App only after this verification succeeds.

If any result is uncertain, read the active file and both pairs before taking another
write action. A backup's existence does not prove that a rebuild or restore committed.
Do not automatically retry, repair half-pairs, delete newer settings, reset preferences,
regrant CLI access or change OS permissions as part of rollback. This procedure must be
rehearsed with isolated copies; documentation alone is not an observed rollback rehearsal.

## Visual guide and first-use handoff

The three stages are Welcome, Permissions and Verification. One full-window
Metal light field uses the App’s semantic palette behind a central content column, with a quiet text region,
fixed progress header and fixed action dock, owned by `OnboardingShell`. Focused permission recovery uses a separate compact sheet with a neutral system-style background,
without onboarding artwork, branding or progress indicators. The permission sheet
explicitly allows application termination through SwiftUI
`presentationPreventsAppTermination(false)`, including system logout/restart requests;
it owns no unsaved editor transaction. Other editing sheets retain their own policy. Its background is darker
than the cards in each appearance, including dark mode.
The header shows only progress shapes; its stage label remains available to VoiceOver.
There is no skip action or deferred-workspace command. It has no framed illustration pane.
Welcome pairs the production 3D trackpad and Dial with one heading and a short
value statement; the illustration never changes a system value or verifies a trigger.
Permissions shows two separate cards with translucent solid-color fills and no outline strokes. Each card shows its name
and one trailing capsule: a System Settings action while access is missing, replaced by
a success status when granted. Card and control fills remain neutral; icons, titles and actions use yellow for missing
access and green when granted. Each card includes a brief purpose subtitle. The heading shield
and shared Metal field use yellow while permissions are incomplete. There is no selected-card state. Continue
stays in the fixed dock and is enabled only after both grants. While access is missing, the dock also offers an explicit Restart action for grants
that require a new process. Status refresh never
advances the page automatically. The page omits the heading subtitle, help disclosure and return-to-app hint. The recovery sheet and Settings share two separate permission cards: each shows its
name and either a granted checkmark or a single System Settings button. Cards reuse
`SpiraSettingsRow`; missing access uses its warning exclamation-mark icon tile. Purpose prose,
raw-input diagnostics and instructional schematics are omitted. The sheet shows a
connection-recovery card only when permissions are granted but input is unavailable,
and offers explicit Restart while permissions are missing or the event tap is stopped.

Verification uses the shared production 3D trackpad model and contact renderer with the
existing passive contact transport and calibration via reusable `TrackpadContactSurface`.
The first fresh hardware touch confirms the stage; a circular checkmark sits on the
calibrated glass below the live contact entities and follows the shared bounded pointer tilt. Pointer
drag changes presentation only and never writes readiness. The page omits the heading subtitle
and connection-details disclosure. Missing permissions, a disconnected device and a stopped
input connection retain their applicable inline recovery actions. Changing steps detaches
contact presentation; visibility starts/stops passive observation through its existing policy. Helper contact updates never verify touch or replace main-owned
readiness with helper-local defaults; service snapshots remain authoritative. Returning
to the active scene explicitly refreshes status through the existing command boundary.

Verification is the final page. Fresh touch leaves the success stamp visible and enables
Set Up Your Gestures; pressing it rechecks readiness, records completion and opens Gesture
Settings directly. No extra completion page or automatic navigation follows the touch.
The first workspace handoff shows a dismissible menu-bar return hint owned by that entry
view's presentation state; reopening a completed setup does not show it again. Loss of readiness removes confirmation and blocks finish. Normal actions
remain paused until the accepted finish transition.
See the [UI workspace](UI_WORKSPACE.md#onboarding-composition-and-assets) for previews
and instructional asset ownership, and the [roadmap](../ROADMAP.md#visual-onboarding--remaining-acceptance)
for physical qualification still required.

## Flow redesign under review

The full-window central presentation, per-permission actions and single Gesture Settings
handoff are implemented. Resume persistence, a concrete starter-template handoff and
optional practice remain proposals. Preserve the three-stage runtime and permission/
execution gates; the roadmap owns selection and remaining acceptance.

The first-use outcome is that a person understands what Spira does, grants the two
required permissions, confirms a fresh touch, finds one usable gesture setting and
knows how to reopen the App. A successful contact check establishes input readiness;
it does not establish that a person has learned a gesture or configured a template.

### Page responsibilities

| Page | User question and content | Primary action | Secondary/exit behavior |
| --- | --- | --- | --- |
| Welcome | What can I do with my trackpad? Show one concrete gesture and its outcome, then explain that access and a contact check follow. | Begin setup. | No skip; unfinished setup stays required. |
| Permissions | Why are Input Monitoring and Accessibility needed, and what should I do next? Show two separate cards, each combining access state and its Settings action in one trailing position. | Open System Settings from the corresponding row; after both grants, Continue. | Back and automatic status refresh on return. Never advance merely because a grant arrived. |
| Contact check and handoff | Does Spira receive my trackpad input? Show the calibrated surface, then acknowledge the fresh contact. | Set Up Your Gestures after current-session confirmation; opens Gesture Settings directly. | Back. Show specific blockers and inline recovery. |

Keep the progress header, content region and bottom actions in stable positions.
Each page has one instructional heading, one next task and one primary action.
Decorative art supports the task rather than competing with it. The welcome
outcome illustration cannot count as learning or verifying a trackpad gesture. A replacement should use the same concrete example
in the welcome explanation and eventual settings handoff.

### Entry, exit and recovery decisions

- Fresh install: welcome → permissions → contact check → ready → Gesture Settings.
  Show Permissions even when both grants already exist; its real permission statuses let the
  user confirm readiness before continuing. Only verified finish records completion.
- Partial access: keep granted status visible and direct attention to the missing
  permission. Returning from System Settings refreshes real facts without moving the
  page. Denial or a missing Spira entry needs an actionable explanation beside the
  permission control.
- Contact check blocked: distinguish missing permission, no supported device and
  stopped event tap. Show Check Permissions, connection guidance or Reconnect for the
  applicable cause. Keep Restart as the explicit fallback when it is applicable;
  generic waiting-for-touch text must not obscure a known runtime failure.
- Readiness lost after contact confirmation: invalidate success and finish immediately,
  including on Ready. Show the actual cause and a route to fix it. Never show an
  unconditional success illustration with an unavailable primary action.
- Close or quit early: keep completion unset and formal actions paused. Reopening the
  helper retains the owner's unfinished stage. Entering Permissions records only that
  setup has started in the private `onboardingStarted.v1` preference. A new App launch
  returns to Permissions while either grant is missing, or to Verification when both
  grants exist, even if input services still need repair. Quitting from Welcome before
  beginning setup leaves Welcome as the next entry. Previously confirmed touches never
  survive relaunch: verification takes a new baseline and requires fresh input before
  completion. Existing completion records take precedence over unfinished progress.
- Returning healthy install: remain in the menu bar; open settings normally. Returning
  with a failure: use focused recovery, preserve the editor and avoid replaying Welcome.
  Recovery closes back to the same workspace rather than claiming first-use completion.

The next useful product step is a concrete starter-gesture handoff. Before selecting
it, choose one bundled template, its destination and whether it is already configured.
Opening or previewing it must not silently install or replace settings. Reuse the
existing destination/review/apply path. Optional guided practice remains a separate
candidate: it needs temporary-configuration ownership, cancellation and input-loss
semantics before real actions can run. Neither practice nor Testing should block setup.

### Preview review matrix

Review the existing production composition before changing spacing or artwork. Use
`OnboardingCanvasPreview` for component iteration and the managed SettingsPreview
producer for comparable screenshots; see the [capture workflow](../../Tools/SettingsPreview/README.md).

| State | Existing fixture | Review focus |
| --- | --- | --- |
| Welcome | `step: .welcome` | Product benefit, device/outcome relationship, primary action and exit wording. |
| Neither permission granted | `step: .permissions` | Selected card, instructional example versus real status, clear next action. |
| Only Input Monitoring granted | `scenario: .monitoringGranted` | Accessibility guidance and retained granted state. |
| Only Accessibility granted | `scenario: .accessibilityGranted` | Input Monitoring guidance and retained granted state. |
| Both permissions granted | `scenario: .permissionsGranted` | Continue replaces the permission request at the fixed primary position. |
| Waiting for touch | `step: .verification` | Instruction, empty surface, disabled-action explanation. |
| Touch confirmed | `scenario: .touchConfirmed` | Visible success and enabled continuation without implying gesture practice. |
| Device disconnected | `scenario: .noDevice` | Specific blocker and visible recovery. |
| Event tap stopped | `scenario: .eventTapStopped` | Reconnect/restart hierarchy and meaningful status. |
| Access lost before finish | `scenario: .verificationRevoked` | No stale success claim; useful repair route. |
| Repair entry | `scenario: .repair` | No welcome replay or misleading first-run progress. |

The current batch captures those eleven states in English, Simplified Chinese and
Traditional Chinese at the native minimum size, 1024 × 700. Run light and dark as
separate batches. Canvas additionally covers a 760 × 700 stacked fallback. The recovery
sheet, preparing route, workspace readiness notice and additional recovery states need separate review; the eleven-state batch must not
be presented as every possible entry composition. Synthetic contact rendering has a
separate `TrackpadContactSurface` component preview with an inert confirmation control. A confirmed-status screenshot
alone does not prove contact rendering or input behavior.

Review full-resolution originals for clipped text, required scrolling, card selection,
status contrast, primary/secondary hierarchy and consistency between explanation and
actual destination. Keep source identity and capture evidence with the images. Native
screenshots establish layout; permission behavior, keyboard/VoiceOver navigation,
real contact confirmation and installed-App return still need their own observations.

## Verification and cleanup

Verification displays the calibrated trackpad and translucent real contacts only. The current step captures a baseline sequence; previously received touches cannot complete it. Device reconnect or permission loss invalidates prior confirmation, including confirmation before the final handoff.

Closing an unfinished guide does not enter the workspace or record completion. Closing
the window still stops recording, detaches contact observation and releases model
resources. Formal execution stays gated until verified finish. Returning users retain
their existing workspace/recovery behavior. Native permission panels, hardware interaction and relaunch are intentionally not invoked by tests or Canvas.

Tests cover first-run/repair/review routing, explicit requests, stable steps, stale-touch rejection, permission revocation, device replacement, completion persistence, unfinished-close/relaunch behavior, contact-boundary gating and invalidation of queued execution. Existing model/resource and recorder lifecycle tests continue to apply.

The approach draws from Echocue's app-scoped plan and stable permission step, and TriFit's permission-step state and return-from-settings refresh. Spira has no dependency on either product's packages or runtime.

## Menu bar operation

Left-clicking the menu bar icon opens Spira directly. Right-clicking or Control-clicking
opens a native menu with Open Spira, About Spira and Quit Spira. Both the direct click and
Open Spira use the existing Settings workspace and permission recovery flow.
Update checks live in General Settings. The menu icon uses the App symbol; its tooltip
and accessibility description report startup, missing permissions, unfinished setup,
unavailable trackpad/input, Debug Mode or normal operation.

Closing Settings keeps the App running. To stop using gestures, choose Quit Spira;
normal application termination stops the App and its Settings helper. There is no manual
pause/resume state. Workspace notices show missing permissions, unavailable input and
Debug Mode, with the existing setup recovery entry for runtime issues.

On first launch with a new configuration, Spira requests Launch at login once.
Upgrades preserve the existing choice. Turning it off in Spira or macOS keeps it
off on subsequent launches. If registration fails, retry manually in Settings →
General → App behavior. If macOS requires approval, use Open Login Items to
allow Spira in System Settings. The main App owns registration and the Settings
helper reads the current macOS status through its private connection. Turning
the switch off prevents future login launches while the current session keeps running.
