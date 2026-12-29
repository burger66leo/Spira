# Native ring comparison

This is an optional comparison tool. Running the script or executable without arguments only shows usage; it does not compile, open panels, or capture to a default directory.

Run `Tools/RingPreview/run.sh /absolute/output/directory` to capture Compact,
Balanced, and Roomy over the same controlled sample window. Add `--dark` for
Dark Mode. The screenshots contain actual SwiftUI glass and the tint-free
Core Animation backdrop blur, not a raster mockup. The preview does not start
touch input or execute actions.

The provided output directory must exist. The tool displays temporary panels
for approximately five seconds and closes them when finished.

Run `Tools/RingPreview/run.sh --build-only` to compile without opening panels or capturing screenshots. The preview uses the current `SpiraConfiguration.demo` profile and shared Domain/Dial sources.

The preview bundle includes the committed `Spira/Resources/Extensions` JSON folders,
loaded through the same SDK path as the app's built-in presets.

For a reported selection animation issue, append `--transition` to capture the live
neutral → selected transition at several short intervals. `timings.json` records the
scheduled offsets and actual capture callback times; these are not GPU frame timestamps.
The mode warms capture before starting the animation, captures asynchronously without
blocking SwiftUI rendering, and waits for all eight transition
frames over the controlled sample window. It fails on a missing image or an incomplete
sequence after a bounded 30-second wait. Add `--appearance compact|balanced|relaxed`
to inspect a specific size, and `--dark` to inspect dark appearance.

```sh
mkdir -p .build/ring-transition-review
Tools/RingPreview/run.sh "$PWD/.build/ring-transition-review" --transition --appearance balanced
```

Compilation uses the declared `preview` storage profile and shared compiler execution.
The Ring recipe, native material rendering and readiness remain product-owned; legacy local
compiler caches and historical images are preserved. Canvas storage remains independent.
