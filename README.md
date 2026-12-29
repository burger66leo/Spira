# Spira

**English** · [繁體中文](docs/readme/zh-Hant.md) · [简体中文](docs/readme/zh-Hans.md) · [日本語](docs/readme/ja.md) · [Français](docs/readme/fr.md) · [Italiano](docs/readme/it.md) · [Deutsch](docs/readme/de.md) · [Español](docs/readme/es.md)

Rotate two fingers to pick a command. Slide one finger along the edge of your
trackpad to change the volume or move a window. Spira runs in the macOS menu bar.

[Download Spira 27.5.0 for Mac](https://downloads.prizm.com.tw/spira/releases/27.5.0-17/Spira-27.5.0-17.dmg) · [Website](https://prizm.com.tw/spira) · [Build 17 source](https://github.com/burger66leo/Spira/tree/c03aa08be1c3efb8ff6a1e4aaa5e0acdb58d294d)

![Select a command, adjust the volume and snap a Blender window to the left half of the screen.](docs/media/spira.gif)

**Watch the gestures** · MP4

[Command Dial · 9s](docs/media/commands.mp4) · [Volume · 12s](docs/media/volume.mp4) · [Window Placement · 9s](docs/media/windows.mp4)

[Still image](docs/media/commands-poster.jpg) · [Try Window Halves](Packages/SpiraExtensionKit/README.md#try-window-halves)

## Set up gestures for one app

In Safari, you can assign the top edge of the trackpad to window placement.
Slide left to fill the left half of the screen or right to fill the right half.
Your gestures in other apps stay the same.

![Safari gesture settings with six window layouts along the top edge of the trackpad.](docs/media/window-layout-en.png)

## Get Spira

Spira is free. Open the signed and notarized disk image, drag Spira to Applications
and launch it. Existing users can check for updates in Spira.

Spira’s Mac app and gesture engine use [GPL-3.0-only](LICENSE). The
[SDK and author CLI](Packages/SpiraExtensionKit/LICENSE) and all eleven bundled
gesture packages use MIT. See [component and artwork terms](NOTICES.md) for
the model, icon, demo recordings and third-party notices.

- Use macOS 26 or later with a MacBook trackpad or Magic Trackpad. The documented
  build targets Apple silicon. Spira loads Apple's private MultitouchSupport
  framework, so macOS updates can affect compatibility.
- Input Monitoring lets Spira detect gestures. Accessibility lets it act on windows
  and send input. Some configured actions need additional Automation permissions.
  See [permission setup and recovery](docs/reference/ONBOARDING_AND_APP_ENTRY.md).
- Local gestures work offline without an account. Official
  update checks contact the update service. Actions you configure can open URLs,
  run commands or communicate with other apps. Review packages before applying them.
  Keep personal configuration and backups private.

☕ [Support Spira on Ko-fi](https://ko-fi.com/prizmtw)

## Build from source

Use a Git clone on an Apple silicon Mac with full Xcode, its Metal toolchain,
Git and Python 3. The development toolchain used here is Xcode 27.3.
The first build fetches the pinned Sparkle package. From the repository root run

```sh
Tools/Development/build_contributor.sh
```

This compiles a Debug App, Settings helper and CLI under
`.build/contributor/unsigned/Build/Products/Debug/`. No private Devkit, external
disk, website checkout or signing certificate is needed for the compile check.

To run Spira, install your own Apple Development identity and run
`Tools/Development/build_contributor.sh --sign`. Set `SPIRA_SIGN_IDENTITY` to the
certificate fingerprint if you have multiple identities. The script prints the
App path. Run it from that location in a separate macOS test account. Contributor
builds disable official updates but share the official bundle IDs and use the
same per-user settings. Quit other copies first, back up settings and avoid
replacing an installed App. macOS may ask for fresh permissions after a signing
change. Verify an Edge gesture and a Dial command using a test window.

Read [Contributing](CONTRIBUTING.md) for tests and review, and [Security](SECURITY.md)
for private vulnerability reporting.

## Develop

The following workflow is for maintainers with Devkit installed.

Read [AGENTS.md](AGENTS.md) and [development operations](docs/DEVELOPER_STORAGE.md),
then run `./dev info`. Open `Spira.xcodeproj` and use the Spira scheme.
`project.yml` owns project structure. Preserve the configured Apple Development
identity and bundle ID so daily builds retain their system permission identity.

Use component `#Preview` and the shared Settings Canvas for UI work.
`./dev check handoff` selects compilation and relevant test layers from changed paths. Run
`./dev build mac` for Mac compilation, `./dev check test-native-logic` for isolated Core/SDK contracts,
`./dev check test-sdk` for SDK IO/client tests,
and `./dev check docs` for documentation links. Real gestures and Input Monitoring /
Accessibility setup require running the app on a MacBook or Magic Trackpad.
Standalone preview tools are optional: [Settings](Tools/SettingsPreview/README.md),
[Ring](Tools/RingPreview/README.md).

## Website development

Spira's website lives in the separate PRIZM website repository. Maintainers
use a sibling checkout named `prizm-web`. Read its AGENTS.md and Spira README
section for the Next.js and Cloudflare Pages workflow.

To develop the site, switch to `../prizm-web` and run `npm run dev`. Website builds
use committed public snapshots rather than importing this checkout. When the App's
semantic colors or complete SDK example changes, run
`npm run sync:spira -- --source /path/to/Spira` in the website repo, review the diff and
run `npm run check`. The sync does not include test credentials, Keychain or user data.
Normal App builds do not require the website repo.

## Free access

All gestures are free. The gesture engine runs locally on your Mac. System permissions, updates and
network actions that users configure are independent. See [gesture timing](docs/GESTURE_CONTRACT.md#gesture-timing)
and the [public source release gates](docs/ROADMAP.md#3-free-app-and-public-source).

## Author SDK and internal development tools

The [author SDK](Packages/SpiraExtensionKit/README.md) implements operations, independent
Edge/Dial gestures and optional configurations, with a separate MIT source export.
Full App publication is planned separately. Content Library reviews packed author JSON and applies
independent local settings. Stable SDK 1.0 remains unpublished.
Publication and minimum-OS/real-author acceptance remain tracked in the
[roadmap](docs/ROADMAP.md#2-deliver-the-sdk-to-external-developers--remaining-acceptance).
Alternate editor/Agent runtime control and arbitrary executable plugins are outside this
selected author surface. The native checkout retains internal tooling separately.

Local configuration uses the App-bundled configuration control service in Debug and Release.
The retired file-based Debug listener is removed.

For an Agent's first task, use the [copyable Agent entry](docs/reference/EXTENSION_CLI.md#copy-to-your-agent)
or the thin [Spira skill](.agents/skills/spira/SKILL.md). Both start at the installed CLI's
`capabilities --json`; current commands and schemas stay in discovery.

Start with [template authoring](docs/EXTENSION_AUTHORING.md) or
[the client API](docs/GESTURE_API.md) for an editor/Agent integration.
App builds include the authoring and configuration CLI at `Contents/Helpers/spira` with bundled
Schema files and its MIT license. Run it directly from the installed App, then use
`cli install` to create a user-owned command entry (default `~/.local/bin`). No shell
profile is edited; conflicts are preserved. See [command-entry management](docs/reference/EXTENSION_CLI.md#app-bundled-command-entry)
for PATH, App moves, updates and removal. Local configuration uses the selected running
App without a separate Settings access switch; this does not grant macOS Input Monitoring
or Accessibility permissions.

[CLI usage](docs/reference/EXTENSION_CLI.md) covers package scaffolding, validation,
stateless author files and revision-checked transactions through the selected running App host.
Packages are declarative data; native providers execute their supported actions.
Installing/updating a source package does not overwrite already-applied snapshots.

Configuration lives at `~/Library/Application Support/Spira/config.json`.
Supported versions and rejection behavior belong to the
[version contract](docs/GESTURE_CONTRACT.md#current-versions-and-rejection-policy).
Unsupported or invalid files remain untouched.
Share reusable gestures as extension packages. Private configuration backups contain local action data.

## Project guidance

[The documentation index](docs/README.md) routes to behavior, architecture, SDK/API,
UI and runtime references. Localization supports Traditional Chinese, Simplified Chinese, Japanese, English,
French, Italian, German and Spanish; follow [the localization skill](.agents/skills/localization/SKILL.md)
when editing visible copy. [The asset guide](Assets/Trackpad/README.md) owns the
runtime trackpad model and describes the private export workflow.
