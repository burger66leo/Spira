# Affinity Dial

An optional five-item Dial package for the unified Affinity App (`com.canva.affinity`).
It sends F1, F2, F3, V and U, in that order. The package does not detect studios or
change tools dynamically. Affinity owns the interpretation of each shortcut.

Studio labels deliberately use numbers: local studio order may differ. V is labelled
Move Tool; U remains Tool U because its tool/cycling behavior can depend on the studio
and Affinity's shortcut set. Verify all five in your installation before relying on them.
These are ordinary key events, not system brightness/media-key requests. When editing
text or using a dialog, unmodified V/U may be interpreted as text or by that dialog.

## Author, validate and pack

From the repository root (or exported SDK root), use the compatible App-bundled `spira`:

```sh
spira extension validate Packages/SpiraExtensionKit/Examples/AffinityDial --json
spira extension check-local Packages/SpiraExtensionKit/Examples/AffinityDial --json
spira extension pack Packages/SpiraExtensionKit/Examples/AffinityDial --output /tmp/affinity-dial.json --json
```

In an exported SDK, replace the source path with `Examples/AffinityDial`.
The manifest owns five localized operations and declares the independent Dial gesture
in `gestures/affinity.dial.json`. Names support all eight Spira languages. No runtime
script or shortcut remapping is added. `sync_local_packages.py` produces the App's
committed offline delivery copy; do not edit that copy separately.

## Install, review and apply

In Spira's Content Library, choose Install for Affinity Dial and confirm the source
review. Installation alone does not change personal settings. This official
`app.spira.*` identity is acquired from App resources; external imports cannot claim it.
Packing above is for author validation, not an alternate official installation route.

After installation, inspect the current Affinity Dial and apply the independent gesture.

```sh
spira gesture list --app com.canva.affinity --json
spira gesture apply --package-id app.spira.affinity --gesture-id affinity.dial \
  --app com.canva.affinity --dial
spira package describe --id app.spira.affinity --json
```

The package scope restricts every item to Affinity. Application replaces that App's
whole Dial while retaining its prior enabled/disabled state. It leaves edge settings
unchanged; a new Affinity Profile inherits all four Global edges. Inspect personalized
contents before replacement.

The package page lists related stored settings and can switch the destination's whole
Dial, including items you added. The CLI reads the same related-settings projection
and uses existing `dial enable`/`dial disable` commands with the row's owner Profile ID.
Source updates do not rewrite personal settings; adopting a newer Dial is an explicit
replacement. Removing the source preserves the Dial and its enabled state.

## Manual acceptance

With an Affinity document in the foreground and no text field active, rotate two fingers,
select each item and release. Confirm studio 1/2/3 for F1/F2/F3, the V tool and the U tool
in each studio. Try U twice to check whether Affinity cycles grouped tools. Note that
package validation and successful application do not verify these target-App effects.
