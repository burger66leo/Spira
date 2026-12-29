# Finder Dial

A format/API 13 package with five one-shot operations and a Finder-only Dial kit.
There are no edge recipes or external script files. The kit replaces only Finder's
Dial; other Apps, Global and Finder's four inherited edges retain their settings.

| Item | Operation |
| --- | --- |
| Back | Command-[, Finder browsing history |
| Forward | Command-], Finder browsing history |
| Open Terminal Here | `/usr/bin/osascript` with the script embedded in the manifest |
| Copy Path | Option-Command-C, Finder's Copy as Pathname |
| Enclosing Folder | Command-Up, the current window's parent folder |

## Develop, validate and pack

`manifest.json` is the only maintained Finder definition (`app.spira.finder`, kit
`finder.tools`). The App's `Resources/Extensions/finder` is an explicitly synchronized
delivery copy, checked by `Tools/Extensions/sync_local_packages.py --check`; do not edit
that copy. The public SDK exports this same author source. To customize the example,
copy the directory and choose a different package ID for your variant. The built-in
identity is reserved and cannot be imported as an additional source in the App.
Operation title dictionaries and package/kit metadata cover eight locales. The same
SDK locale resolver drives built-in, imported and applied labels. User renaming clears
the local authored title; changing display language does not rewrite configuration.

From the repository root, use the App-bundled `spira` or `Tools/Extensions/spira`:

```sh
spira extension validate Packages/SpiraExtensionKit/Examples/FinderDial --json
spira extension check-local Packages/SpiraExtensionKit/Examples/FinderDial --json
spira extension pack Packages/SpiraExtensionKit/Examples/FinderDial --output /tmp/finder-tools.json --json
```

Validation and packing do not run Finder operations or grant Automation permission.
The packed JSON contains the Terminal script and can be reviewed without this checkout.

## Apply with the native configuration CLI

Use the CLI in the selected running App, with read/write access already enabled.
Find the bundled source using `spira kit list --package-id app.spira.finder --json`.
Pass its exact returned `source` reference to `kit.apply`, using `kitID: "finder.tools"`
and `parts: {"dial": "replace"}` plus
`destination: {"kind":"application","bundleIdentifier":"com.apple.finder"}`. Use `config plan`/`config apply` with the current
base revision for an explicitly reviewed batch; no `package.import` is necessary for
this bundled source. Fresh configuration initialization and App application use the
same `.kit` command and planner. The kit leaves all four Finder edges unchanged.

Read `spira profile list --json` to find Finder's stored Profile ID, then
`spira dial describe --profile PROFILE_ID --json`. The result must report enabled,
not inherited, and the five items above in order. In the App, select Finder and
Configure Dial to inspect the same values. A disabled Dial retains its enabled state
when content is replaced; explicitly enable it if required. See the
[CLI guide](../../../../docs/reference/EXTENSION_CLI.md) for grants, revisions,
receipts and unknown write outcomes.

To deliver your own separately identified variant, validate/pack it, then use
`package.import` and `kit.apply` with a local source reference in one configuration
batch. Updating a source never silently reapplies it over user-edited settings.

## Terminal selection rules

The script checks Finder is foreground when it executes. One selected folder opens
Terminal there; one selected file opens Terminal in its containing folder. With no
selection it uses the front Finder window's target. Multiple selections, missing
window context, inaccessible items and non-directory targets report an alert and fail
without opening Terminal. Virtual Finder views may not resolve to filesystem folders.

Paths are passed through AppleScript's `quoted form`; they are never interpolated as
shell code. Terminal opens the resolved directory through `/usr/bin/open`; no command
is typed into an existing shell. The script does not read or overwrite the clipboard.
Copy Path is a separate Finder shortcut and deliberately updates the clipboard.

macOS may ask the executing application for Automation access to Finder. Approve only
when you intend to use this operation. A successful local-dependency check does not
establish that Automation access is granted. The shortcut items use Spira's existing
Accessibility/input permissions. Live Dial execution and Terminal opening are separate
from package validation and automated directory-resolution tests.
