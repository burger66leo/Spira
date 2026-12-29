# Smooth bounded value controls

This guide covers volume authoring, preferences and native adapters. Brightness remains deferred.
Behavior and version policy belong to [the gesture contract](../GESTURE_CONTRACT.md).
Exact field constraints belong to SDK schemas and validators.

System volume uses the `continuousValue` route. Signed movement smoothly adjusts
one captured value inside an optional range. Stage regions select one-shot actions;
they do not represent scalar output levels. Stepped mappings and distribution templates
are retired and rejected by current typed readers.

## Ownership

| Layer | Responsibility |
| --- | --- |
| SDK `ValueMapping.swift` | Normalized bounds, author policy, range recommendations and validation |
| Native configuration | Host route defaults, local tuning, persistence and import validation |
| Domain `ContinuousValueMapper.swift` | Smooth relative output and neutral restoration |
| Native `ContinuousActionSession.swift` | Captured provider, ownership, writes and rollback |
| Settings | Shared range rows, response controls and an inert numeric explorer |

## Authoring

Use matching package format/API 17. The [volume example](../../Packages/SpiraExtensionKit/Examples/Volume/manifest.json)
contains a bounded volume template. A control declares:

```json
{
  "actionID": "volume",
  "valueMapping": { "minimum": 0.1, "maximum": 0.4 },
  "valueMappingPolicy": {
    "editableFields": ["range"],
    "constraints": { "minimum": 0.1, "maximum": 0.6 }
  },
  "valueMappingPresets": [{
    "id": "quiet",
    "title": { "en": "Quiet", "zh-Hans": "安静", "zh-Hant": "安靜" },
    "valueMapping": { "minimum": 0.1, "maximum": 0.4 }
  }]
}
```

Values use normalized fractions (0–1). Missing bounds default to 0 and 1; minimum must
be less than maximum. A mapping contains only `minimum` and `maximum`. Retired `mode`,
`stepCount` and `levels` fields are unknown-field errors, including a former continuous
mode tag. A policy requires a mapping. An empty `editableFields` array locks range edits;
omitting the policy allows edits. Native configuration, import, CLI and package loading
use the same validation, including inactive bindings and retained snapshots.

### Author recommendations and constraints

The [current volume template](../../Packages/SpiraExtensionKit/Examples/Volume/volume.json)
shows range recommendations inside an author envelope. Brightness remains deferred. Recommendations are optional
permitted edits of the default, not a whitelist of legal choices. Selecting one stores
its complete bounds, not its ID. Constraints apply to defaults, recommendations and
user overrides; `allowedModes`, `allowedStepCounts` and `allowsCustomLevels` are retired.

### Preference storage and response exploration

| Data | Owner and persistence |
| --- | --- |
| Output bounds, constraints and recommendations | Captured with the local semantic content |
| Effective bounds and speed | Local content bounds and a separate typed binding-local tuning pair |
| Motion safe zone | Gesture binding only; shared by template and custom behaviors |
| Inherited values | Default profile until an actual local edit |
| Personal template | Effective recipe, constraints and recommendations |
| Captured target and original output | Runtime session; never exported |
| Explorer starting value, motion and output | Local view state; never persisted or executed |

Explicit conversion to custom releases author policy and recommendations. Personal
snapshots retain their own recipe and defaults when the source package is removed.
The explorer shares production activation/speed normalization, smooth bounds and
neutral restoration. Changing bounds, speed or starting value resets its local state.
It does not simulate contact eligibility or establish physical gesture feel.

## Shared preference presentation

The continuous-control overview has one Range destination showing its current endpoints.
The destination contains minimum/maximum rows and optional range recommendations;
there is no output-mode selector, distribution selector or per-level editor. Template
reset appears only for a template use and remains subject to its policy.

Settings and CLI use `GesturePreferenceRegistry` for range bounds, recommendations,
reset permission and semantic editing reasons. Every write still runs validation.
`GestureTuningDescription` owns only slow/standard/fast calibration. The overview exposes
speed and range; the gesture’s trigger destination owns its safe zone for template and
custom bindings. Its displayed and saved radius is identical to the execution radius;
SDK discovery owns the shared default and bounds. Selecting speed preserves that zone.
Component `#Preview` owns inert response exploration using the resolved gesture safe-zone
threshold and the production value mapper, with no device writes. See the
[gesture contract](../GESTURE_CONTRACT.md#preference-discovery-and-editing-states)
for threshold and retired-field rejection rules.

## Runtime behavior

A session captures the provider and reads its current value without writing. Output is
the captured initial value plus relative motion scaled by the configured range width,
clamped to the endpoints. Zero effective motion restores the exact initial value,
even when that value is outside the range. The first effective adjustment of an
out-of-range initial value is clamped after applying its relative movement.

Valid release retains successful changes. Cancellation restores the initial value
while the session still owns its writes. Consecutive identical outputs are deduplicated.
External drift greater than 0.005, target loss and failed reads end ownership. A failed
write stops updates without advancing the displayed value; cancellation may roll back
previous successful writes if ownership and provider access remain valid. The session
never captures a new baseline midway through the gesture. Track movement feedback is
independent of the output value; there is no scalar-level crossing or scalar detent state.

The native host submits device updates independently of UI rendering, coalescing movement
at a bounded device cadence. Valid release bypasses that cadence to commit the latest
position; cancellation discards pending motion before ownership-checked rollback.
Scheduling and CoreAudio capability capture belong to the
[native architecture](../ARCHITECTURE.md), rather than authoring or stored preferences.

Injected provider tests cover smooth changes, both bounds, neutral return, failure and
ownership. They do not change system volume or brightness. Device-specific granularity
and physical feel remain hardware acceptance.

## Brightness provider and presentation (deferred)

Brightness shares the volume mapping, preferences and session. The adapter captures
the main display once. Changes to the main display do not redirect the session. Offline
displays end target availability. The adapter checks both DisplayServices entry points
before attempting a read or write; missing entry points report `controlUnsupported`.
Invalid or failed reads report `readUnavailable`; entry-point availability alone does
not establish support for a particular display. This private-framework adapter does not promise support for every external
display; percentages describe normalized values, not measured luminance.

Failure presentation uses `invalidInput`, `readUnavailable`, `writeFailed`,
`ownershipLost`, `targetUnavailable` and `controlUnsupported`. Failed writes preserve the last displayed value;
the native host presents an unavailable/stopped message without restarting the session.
Debug suppression does not show hardware-failure messages. Canvas uses inert brightness
fixtures, while tests inject display IDs and failures. Settings describes the main-display
target without querying hardware. The adapter captures built-in/external target metadata
with the display ID, and the serial worker forwards that immutable metadata with scalar
feedback; App presentation localizes the display type beside the percentage. No target
metadata is persisted or used to redirect an active gesture. Low-level DisplayServices
read/write functions are private; captured `Target` operations are the platform boundary.
Target identity is held by the captured provider closures, rather than a separate string
that could imply an ownership guarantee. Core tests exercise injected provider rules;
Integration tests exercise captured display targets with the session, without accessing
physical displays.

## Optional CLI workflow

CLI is an optional adapter for SDK authoring and validated host edits:

```sh
Tools/Extensions/spira extension validate Extensions/Examples/value-controls --json
Tools/Extensions/spira extension pack Extensions/Examples/value-controls --output ./value-controls.json
spira gesture show --global --edge bottom --json
spira gesture set --global --edge bottom --speed 1.5 --json
spira gesture show --global --edge bottom --json
```

Native `GestureControlTarget.valueMapping` supplies complete bounds, not a partial merge.
The direct CLI advertises accepted fields through `show`; richer mapping edits remain native.
The CLI internally preserves the observed configuration revision.
Offline authoring does not require a running App.

## Deferred behavior

A separate range-selection gesture followed by independent adjustment remains deferred.
Stage actions that set an explicit scalar value are not an implemented route.
