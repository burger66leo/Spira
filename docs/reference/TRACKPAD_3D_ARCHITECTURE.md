# Trackpad presentation architecture

This reference owns the Settings model renderer and its projection boundary. Gesture
semantics belong to [the contract](../GESTURE_CONTRACT.md); Settings navigation belongs
to [the UI workspace](UI_WORKSPACE.md). The on-screen Command Ring is a separate surface.

## Composition

```mermaid
flowchart TD
  Feature[SettingsFeatureModel] --> Snapshot[TrackpadPresentationSnapshot]
  Snapshot --> Surface[TrackpadSurfaceView]
  Surface --> Host[TrackpadRealityHost]
  Host --> Scene[TrackpadSceneController]
  Scene --> Asset[TrackpadAssetLoader]
  Scene --> Geometry[Surface calibration and geometry]
  Scene --> Projection[Projected zones and anchors]
  Projection --> Controls[SwiftUI bands and controls]
  Controls --> Selection[Selection and preview callbacks]
```

`Gestures/TrackpadConfigurationView` delegates its content to the shared surface.
Presentation values include effective bindings, action metadata, selected edge/stage,
Dial state and explicit display options. Geometry uses Domain's resolved trigger and
Stage layout; it does not interpret a second set of behavior thresholds.

| Location under `UI/Settings/Trackpad` | Responsibility |
| --- | --- |
| `Presentation` | Snapshot, loading/error states, native bands, controls, palette and accessibility |
| `Geometry` | Calibrated normalized surface mapping, projection and hit testing |
| `Motion` | Pose, expansion, tuning and settling; Reduce Motion handling |
| `Rendering` | RealityKit host, model loading, scene ownership, visibility and contact entities |
| `Debug` | Passive touch-display model; no provider execution |

## Rendering and geometry boundary

RealityKit renders the physical asset through a local AppKit `ARView` host. It does not
require camera capture. Native SwiftUI bands and controls use scene-published projection
and the same surface geometry. Text stays readable and accessible; poses move the model
and its annotations together. Native glass/material rendering remains a UI responsibility.

`TrackpadSurfaceCalibration` owns the illustration's surface plane, dimensions and
forward/inverse mapping. This calibrates an asset, not a hardware sensor. Hardware
coordinates remain normalized. Source assets and preparation are documented in
[the asset guide](../../Assets/Trackpad/README.md).

Decorative inward spacing is separate from trigger depth/coverage and does not change
recognition. Geometry preserves configured activation spans and Stage identities,
clipping presentation to the available glass and rounded corners. Continuous envelopes
use the binding's origin and distance; labels remain at their activation anchor.
Projection, hit targets and visible zones consume the same published geometry.

The shared surface also supports an explicit transparent renderer background through
`TrackpadDisplayOptions`. Onboarding uses this to place the same asset and calibrated
contact entities over its Metal field, with editor controls disabled. Settings keeps the
canvas background by default. The background choice is retained across renderer reopen;
it does not create another scene implementation or alter contact/zone geometry.
`TrackpadPresentationSnapshot.contactStyle` selects soft ordinary feedback or larger,
opaque ink cores for authored illustrations. Both use the same calibrated entities,
reuse contact identities and release their meshes on teardown.

The scene publishes each zone's projected corners and label anchor, without font or
label-width policy. `TrackpadZoneLabelLayout` in Presentation owns screen-space bounds,
spacing and the shared 11-point text/icon size. Controls use a horizontal row for
horizontal gestures and an upright vertical stack for vertical gestures. Content that
cannot fit at that size falls back to its icon; unusable bounds omit the visual label.
The original projected hit region and accessible zone label remain available. This
layout does not change camera size or glass styling.

## Selection and feedback

The four edge slots and center Dial use stable selection identities. Feature state owns
selection and clamps selected Stage indexes after configuration changes. A model-zone
click selects/highlights that region and its corresponding Detail group. Feedback uses
an ephemeral token so repeated clicks can replay the pulse; it is never persisted.
Clicks emit callbacks, not provider actions.

`TrackpadZoneLabelContent` resolves assigned Action icons, values and color roles before
rendering; label views only format and arrange that content. Window percentages use a
1440 × 900 illustration viewport so native minimum-window constraints do not turn
fractional layouts into misleading 100% labels. Restore controls remain icon-only.

## Responsive stage layout

Workspace owns the 1024 × 700 minimum content size and the canvas remaining after
navigation, headers and Detail. `TrackpadCanvasLayout` fits a 1.4:1 stage into that
space with 24-point outer insets. SwiftUI grows or shrinks the stage uniformly; a tall
canvas is limited by width and a wide canvas by height. There is no selected-edge
translation, duplicate viewport width, or model-size ceiling.

`TrackpadCameraFit` frames the loaded asset once for that stage aspect ratio, including
the bounded pointer-motion envelope. The perspective FOV is explicitly vertical.
Camera distance depends on the asset and authored pose, not the window size; resizing
changes the native stage size and its projection. Selection and pointer movement do
not change framing. Authored tuning changes can recompute it without reloading the
asset. Extra camera-margin multiplication and screen-space camera insets are removed;
outer spacing has one owner in UI layout. `TrackpadRealityHost.sizeThatFits` accepts
the proposed SwiftUI dimensions explicitly, so the AppKit renderer uses the fitted
stage size rather than retaining a larger native layout size. Projected glass and
controls are overlays on the renderer: the glass plane uses a 1000-point source frame
for its projective transform, which must not participate in stage sizing. SwiftUI-hosted tests
check this size handoff as well as direct native projection growth.

Model, bands and hit regions share that projection. Text/icons retain their existing
screen-space metrics; the native Dial opens at the projected center and keeps its own
size and glass styling. Minimum/default/large/tall workspace fixtures check complete
model and Dial visibility. Native projection tests also require actual model growth
in proportion to the SwiftUI stage, rather than checking non-clipping alone.

Ordinary presentation separates configured region visibility, selection, and optional
real-finger feedback. Active movement does not add a blue drag trail. Model-zone click
feedback uses a soft local pulse and linked Detail highlight. Diagnostics retain contact
coordinates for their own display without becoming another interaction engine.

## Scene lifetime and resources

The surface owns a scene controller per view identity. Loading/retry is scoped; stale
completion cannot replace a newer controller generation. The host handles layout,
projection and teardown without global event monitors. Hidden/detached ordinary windows
stop rendering; Canvas visibility is treated separately because preview hosts can be
offscreen. Settled pose/expansion/contact state does not require perpetual animation.

The SwiftUI surface passes model readiness as a value into the native representable,
so load completion explicitly updates ARView's fade-in without waiting for another
selection or layout change. Capture readiness includes loaded geometry, renderer
attachment, visibility and opacity; a timeout reports these states separately.
Shared Canvas composition and standalone native captures explicitly inject Preview
rendering policy. They retain the renderer when WindowServer reports occlusion;
production Settings retains its visibility gate. This policy is independent of global
Xcode process flags. Native capture windows join the current Space and are captured by Window ID,
including attached Dial panels. Unrelated apps and system dialogs do not enter the
result; capture does not change their pending permissions.

Closing a window disposes the scene and drops the host's `ARView`, even if another
owner retains the host tree. Reopening that host creates a new renderer and reattaches
the current snapshot. Disposal is terminal; queued visibility updates cannot recreate
a disposed host. Lifecycle tests check weak renderer references as well as resource
leases, including repeated close/reopen of a retained host.

The macOS `ARView` API does not expose the iOS `renderOptions` controls. Do not use
underscored framework properties to tune rendering. Evaluate alternatives in separate
optimized processes with the same model, viewport and cooldown before replacing the
renderer. Renderer-only probes do not establish App memory acceptance. Framework
graphics allocations can remain after App-owned objects are released; use heap and
graphics measurements together rather than equating footprint with object retention.
Track the same process lifetime and distinguish actual instances from generic type
metadata. A framework shared-engine root retaining textures is a different ownership
boundary from a Settings controller retaining its renderer. Do not invoke private
framework teardown to force a footprint target. The supported capture and inspection
workflow belongs to [development operations](../DEVELOPER_STORAGE.md#heap-ownership-and-configuration-diagnostics).

Asset loading uses explicit bundle/URL inputs. Keep loading, geometry, motion and native
controls independently testable. Locale, selection, profile and theme updates should
update presentation without reloading the device asset. Remove duplicate axis conversion:
the asset loader and calibration own the supported import orientation.

## Validation

Daily work uses component previews and the shared Canvas composition. Check all four
edges, template/custom/disabled cases, narrow and normal Detail widths, long labels,
three languages, keyboard access and Reduce Motion. Region selection should align while
resizing or settling; the right Detail highlight should correspond to the selected zone.

Geometry tests cover mapping, projection/hit correspondence, Stage extents and motion
limits. Lifecycle tests cover loading cancellation, visibility and host teardown.
Architecture guards protect preview isolation. Live input feedback, energy behavior and
actual rendered appearance require observed device/Canvas evidence. A historical build
or screenshot does not verify the current revision. Use optional standalone capture only
for an explicit task or concrete issue, following [development operations](../DEVELOPER_STORAGE.md).
