# Gesture triggers, feedback and verification

Behavior is owned by the [gesture contract](../GESTURE_CONTRACT.md#supported-routes).
The current edge route starts in a centered region on a selected edge, uses that fixed
center for selection and executes a native window command on valid release. Dial is
independent. Whole-edge, contact-relative motion, tap and continuous or shuttle edge
routes are deferred and must be rejected at all product admission boundaries.

## One resolved path

```text
Global or App edge owner with its own size
                 ↓
      Profile and edge resolution
                 ↓
     centered rectangle and origin
             ↙              ↘
 routing + recognition    preview + bounds
             ↓
 TrackGestureSession → InteractionEngine → native window executor
```

The edge owner supplies depth and length. `EdgeActivationRegion` anchors the rectangle
to the selected edge and centers it along that edge. Select an edge on the model and open
**Input Settings → Start Area** to change its size. An App that inherits the edge follows
Global. An App with a local edge retains its size when Global changes. The
[gesture contract](../GESTURE_CONTRACT.md#edge-trigger-ownership) owns persistence and validation.

## Region and partition taps

Tap and tap partitions are deferred in this batch. A package or configuration cannot
use them to bypass centered stage admission. Their historical implementation does not
indicate current user-facing availability.

## Feedback and verification

Preview renders the resolved rectangle and stage selection without dispatching actions.
A selected command executes once on valid release; a neutral release, input cancellation,
permission loss or target invalidation must not submit an action. Native tests verify
geometry, selection, completion and Profile behavior; they are not physical acceptance.

## Author and developer entry points

Author format/API 16 edge templates declare a segmented window command recipe. They do
not supply custom trigger geometry. The author CLI validates and packs the source; the
App reviews and applies it separately. `gesture set` or `gesture.tune` can set an
individual edge's depth and span on its addressed Profile. See the [CLI guide](EXTENSION_CLI.md#configuration-control).

## Physical acceptance

After the selected development batches, test four edges on the intended trackpad with
real windows. Record activation, stage selection, neutral, release, cancellation,
permission loss and unintended triggering during normal input. Synthetic frames and
Canvas previews do not establish real gesture feel or third-party application behavior.
