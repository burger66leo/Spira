# Spira CLI

The App-bundled CLI supports authoring and local configuration. The standalone public
SDK export supports authoring only. Current packages use format/API 17; native configuration
uses schema 10. These versions are independent from CLI output and local control versions.
Start with the [installed App authoring walkthrough](../../Packages/SpiraExtensionKit/README.md#build-apply-and-update-a-package)
to create, validate, pack and apply your first JSON package. It runs the CLI
included in Spira.app. The standalone SDK source and Swift compiler are optional
for that workflow.

See the [gesture contract](../GESTURE_CONTRACT.md) and [SDK boundary](../../Packages/SpiraExtensionKit/README.md).

## Agent quickstart

### Copy to your Agent

Copy this prompt and append your task. It works without a checkout or an installed skill:

```text
Help me operate Spira for the task below. Start read-only by running
"/Applications/Spira.app/Contents/Helpers/spira" capabilities --json.
If Spira is installed elsewhere, use that selected App's Contents/Helpers/spira;
locate it or ask me for its location if necessary. Follow agentQuickstart and use
this CLI's discovery, schemas and help for current capabilities and syntax.
For a built-in package, start with package available --json. Adding it to the
Content Library and applying a gesture to a Profile are separate writes.
Read the target if needed, make the authorized change, and read back the result.
Use --preview if asked to show a proposed change without saving. Follow the
plan/apply flow for commands documented as plan-only. If a commit outcome is
unknown, recover using its request UUID on the same Host before retrying.
Do not edit config.json directly.
My task:
```

For skill-capable Agents, the repository provides a thin
[Spira skill](../../.agents/skills/spira/SKILL.md). It routes to discovery rather than
maintaining a command catalog. To use it outside this checkout, copy the complete `spira`
skill directory into the Agent's supported skill location and follow that Agent's loading
instructions. Merely installing Spira does not register the skill with external Agents.
No Agent configuration or skill installation is performed automatically.

### Install a built-in package and apply its Dial

This example uses Codex Dial. Use the CLI inside the running Spira App that contains
the package. A Release build works. Follow discovery for the installed CLI's syntax.
The examples use `jq` to read JSON fields.

1. **Find the offer.** Read `.data.items` and keep the top-level `.revision`.
   Follow `.data.nextCursor` if the list is paged. If the offer is already
   `installed`, skip step 2. If it is absent or unavailable, report that state.

   ```sh
   cli=/Applications/Spira.app/Contents/Helpers/spira
   package_id=app.spira.codex
   offers=$("$cli" package available --json)
   printf '%s\n' "$offers" | jq --arg id "$package_id" '.data.items[] | select(.id == $id) | {id, state}'
   revision=$(printf '%s\n' "$offers" | jq -er 'select(.ok) | .revision')
   ```

2. **Add the source.** For an `available` offer, `--apply` adds the package to the
   Content Library using the observed revision. Keep the UUID for request status
   if the write outcome is unknown. This command only adds the source.

   ```sh
   request_id=$(uuidgen)
   "$cli" package import --offer-id "$package_id" --expected-revision "$revision" \
     --apply --request-id "$request_id" --json
   ```

3. **Apply and verify.** Read the target's current Dial and discover the gesture
   in the saved catalog. Applying the source replaces the target App Profile's
   Dial. If the App already has a custom Dial, use the current read to identify
   what would be replaced and proceed when the request covers that replacement.

   ```sh
   "$cli" gesture list --app com.openai.codex --json
   "$cli" catalog list --kind gesture --package-id "$package_id" --json
   ```

   ```sh
   "$cli" gesture apply --package-id "$package_id" --gesture-id codex.shortcuts \
     --app com.openai.codex --dial --json
   "$cli" package describe --id "$package_id" --json
   ```

   Read `.data.relatedSettings` for the placement, then use its `profileID` with
   `dial describe --profile PROFILE_ID --json` to verify the five actions and
   enabled state. A noninteractive `gesture apply` writes directly. Add
   `--preview` when an unsaved candidate is requested.

For a package delivered as a file or a source update, see the
[package lifecycle walkthrough](#walk-through-a-package-lifecycle).

### Discovery workflow

Use the CLI bundled with the selected Spira App. Do not guess commands from SDK types,
edit config.json, or treat control-protocol names as shell syntax. Start read-only:

```sh
cli=/Applications/Spira.app/Contents/Helpers/spira
"$cli" version --json
"$cli" capabilities --json
"$cli" config schema --json
```

`capabilities` is the offline entry point. Check `buildFlavor`: `author-source` provides
only author tooling; `app-bundled` also provides configuration control. Follow its
`agentQuickstart`. No command entry installation is necessary when using the absolute path.
If the selected App is not running, ask to open it or use `app open` when launch is authorized.
Then inspect the host and current configuration:

```sh
"$cli" app status --json
"$cli" app capabilities --json
"$cli" gesture list --json
"$cli" package available --json
"$cli" package list --json
```

Discovery separates three surfaces:

| Discovery field | Meaning | How to call |
| --- | --- | --- |
| Root `commands` | Author tooling, command-entry management and App handoff | Named CLI command and its declared options |
| Root `configurationCommands` | Actually routed direct configuration CLI commands | Use `command`, `argumentStyle` and `help`; control-style entries expose accepted fields/options |
| Root `batchOperations` / host `operations` | Operation objects for an ordered settings transaction | Put `name` in an operation's `type`, then submit through `config plan` |
| Host `commands` | Control-protocol request names, marked `invocation: controlProtocol` | These are not a list of shell command syntax |

Daily gesture writes use `--app` or `--global`, support `--preview`, and have help at
`gesture --help`. Control argument style uses Profile IDs, source pins and explicit revisions;
read command-specific help, for example `dial set --help` or `gesture parameters --help`.
An operation may have a direct wrapper as well as batch form. Advanced gesture operations
such as `gesture.tune` are batch-only. `configuration.apply` is also batch-only;
`package apply-configuration` is its daily CLI entry. `gesture.summary`, `gesture.describe`
and `gesture.prepare` are protocol helpers behind daily commands, not direct CLI entries.

Entries are primary unless marked `recommended: false`; those compatibility aliases sort
after the primary vocabulary. `config read` remains a
compatibility alias for the paged Profile summary returned by `profile list`; it is not a
full configuration snapshot. Batch `gesture.assign` remains compatible with `operation.set`;
prefer `operation.set` for new requests. `preset.apply` retains its constrained preset use.
Control CLI discovery includes `requiredOptions`, `optionValueForms` and the operation
`inputRule`. Payload fields differ from envelope identity: `config apply` requires
`--request-id UUID` in addition to plan/revision; wrappers with `--apply` require it too.
JSON-valued flags (including `--package`) take a file or stdin; depth/length take finite
numbers, limit takes an integer, and enabled/visible take literal true or false.

For an ordinary edit, read the target if needed, make the authorized change and
read back. Noninteractive daily commands write directly, and `--json` selects
output format. Use `--preview` to see an unsaved candidate. To determine whether
an existing Dial or edge can be replaced, read its current owner and contents.
Source imports, updates and removals change the library. Applying a gesture or
configuration changes its placement. See the package lifecycle walkthrough below.

For a batch, read `app capabilities` for required operation fields and `config schema` for
operation shapes. Build a JSON file containing `controlProtocolVersion` from the host,
`baseRevision` from the current read, and ordered `operations` with unique `id` and `type`.
Use current source pins and observed Profile IDs; do not invent them. Complex CLI values
such as `--parameters` and `--source` take a JSON file or `-` for stdin, not inline JSON.

```sh
"$cli" config plan --input batch.json --json
# Inspect the returned difference, planID and baseRevision before committing.
"$cli" config apply --plan PLAN_ID --expected-revision BASE_REVISION --request-id UUID --json
"$cli" request status UUID --json
```

For example, a batch can create a Profile and refer to that result in a later operation:

```json
{
  "controlProtocolVersion": 11,
  "baseRevision": "REPLACE_WITH_OBSERVED_REVISION",
  "operations": [
    {"id": "editor", "type": "profile.create", "bundleIdentifier": "org.example.Editor"},
    {"id": "haptic", "type": "dial.haptic", "profile": {"local": "editor"}, "enabled": false}
  ]
}
```

Nested schema describes Profile `id` versus `local`, a pinned source versus `local`,
slot kinds, destination/placement, action selectors and explicit configuration part
keep/replace choices. A source selector also needs `operationID`; an inline action needs
`name` and `configuration`. The shared Action descriptors and gesture parameter schemas
supply their existing field definitions. Package schema references resolve from the offline
schema set returned by `extension schema`; no network fetch is required. Dynamic admission,
source availability and compatibility remain Host planner decisions.

Only apply after the requested change is authorized and the plan matches it. Plans expire
and fail against a changed revision; read again and prepare a new plan instead of forcing it.
After an uncertain apply response, query the original request UUID before retrying. Read back
the owner to confirm the resulting state. CLI settings success does not prove physical
trackpad behavior or a target App's shortcut effect.

## Configuration control

Use the CLI inside the selected running App. Its local configuration service provides
full read/write access without Settings grants or sensitive-content flags. It neither
starts another build nor simulates gestures.

```sh
/Applications/Spira.app/Contents/Helpers/spira app status --json
/Applications/Spira.app/Contents/Helpers/spira app capabilities --json
```

The examples below use `spira` after installing its command entry. `--app` identifies the
application whose gestures are being configured, using a unique installed display name
or exact bundle ID. Ambiguous names return candidates. Reads never create Profiles.

```sh
# Global and configured App summaries
spira gesture list
# Effective edges and Dial, with inheritance sources
spira gesture list --app 'DaVinci Resolve'
# One edge, including values, units, ranges and editability
spira gesture show --app 'DaVinci Resolve' --edge top --json
# Source discovery is separate from placed settings.
spira catalog list --kind gesture --gesture-type edge --json
```

### Change a gesture

```sh
spira gesture apply --package-id app.spira.resolve --gesture-id shuttle --app 'DaVinci Resolve' --edge top
spira gesture set --app 'DaVinci Resolve' --edge top --speed 1.5
spira gesture set --app 'DaVinci Resolve' --edge top --neutral-distance 0.12 --json
spira gesture disable --app 'DaVinci Resolve' --edge top
spira gesture enable --app 'DaVinci Resolve' --edge top
spira gesture inherit --app 'DaVinci Resolve' --edge top
```

Writes require exactly one `--app` or `--global` and one edge. App edits create the
required Profile/override atomically. `inherit` on an App without an override is unchanged;
Global cannot inherit. Disable retains settings; enable restores them. Template replacement
retains common local input preferences and same-route tuning; switching routes uses host defaults without calibration history. See the
[editing contract](../GESTURE_CONTRACT.md#cli-configuration-editing).

Supported patch flags are `--arming-seconds`, `--speed`, `--neutral-distance`, `--region-depth`, `--region-span`,
`--haptic-enabled true|false` and `--freeze-pointer true|false`. Inspect `show` for applicable
fields and bounds. Speed means gesture sensitivity, not measured Resolve playback rate.
To reset continuous input, set only the route-default sensitivity and safe zone together:

```sh
spira gesture set --global --edge bottom --speed 1 --neutral-distance 0.10
spira gesture set --app 'DaVinci Resolve' --edge top --speed 2.2 --neutral-distance 0.10
```

Inspect the selected route before using these examples: the first pair is for volume and
the second for Shuttle. They preserve arming, haptics, pointer, trigger-size ownership and
content. The standard-speed recommendation is distinct from Shuttle's host default.
Use `gesture show` to read back the saved position. [Whole-owner Global capture](../GESTURE_CONTRACT.md#selected-simplification-author-content-and-local-tuning)
applies to CLI and App confirmations alike. Staged Edge/Dial reject continuous parameters.
No reset-all or source-default command exists.
Template replacement and parameter patches are separate commands. Trigger origins remain centered.

### Confirmation, output and recovery

Terminal stdin shows a diff and asks once on terminal stderr. Noninteractive Agent/script
calls apply directly through the running App. `--yes` explicitly skips terminal
confirmation; `--preview` validates and returns the proposed change without saving.
`--json` selects structured output and does not imply confirmation. A terminal
stdin with redirected stderr requires `--yes` or `--preview`. EOF/default answer declines.

JSON output uses envelope version 12 and local control protocol 11. Daily output identifies
its `responseProfile`; the general control response retains its `data` envelope.

| Response profile | Fields and interpretation |
| --- | --- |
| `gesture` | `status`, `target`, `changes`, `current`, `revision`, `requestID`, `commitState`; daily edge inspection/edit and historical edge results |
| `sourceApplication` | Plan differences/IDs during preview; commit `outcome`, `beforeRevision`, `afterRevision`, `changedPaths`, `resolvedIDs`, plus `status`, `revision`, `requestID`, `commitState` |
| `receipt` | `current` contains the historical control response; outer `requestID`, `revision` and `commitState` describe that historical write |
| `failure` | `error.code`, `error.path`, `error.message`, `error.nextStep`, request/commit identity |

Source commit `outcome:noop` produces `status:unchanged`; a confirmed noop can still have
`commitState:committed`. Source results do not promise a single-edge `current` projection.
Source `--preview` discards its plan; a later invocation prepares again. Use explicit
`config plan`/`config apply` to commit the same retained candidate you inspected.

For the gesture response profile, preview keeps
`current` unchanged and adds `candidate`. Values report Profile inheritance separately
from trigger-size inheritance. An inactive App Profile also reports actual Global routing.
`sourceProfileID` names the owner of displayed values. `editingKind` separately reports
`templateLocked`, `editableCopy` or `manual`; `contentOrigin` is descriptive provenance, without a live source hash.
`inheritanceOrigin`/`inheritanceFunction` describe what restoring Global will resume.
`routed.evaluation` is `notEvaluated` for a Global inspection without foreground; in that
case the other routing fields are not an execution claim. App inspections evaluate routing
for the explicitly requested bundle, even if that App has no stored Profile.
Lists are paged with `--limit` (1–100) and `--cursor`; use `nextCursor` to continue.

Exit status is 0 for success/unchanged/preview, 1 for host/access/validation/conflict,
2 for invalid command syntax, and 3 for a declined confirmation. JSON stdout contains
one object; prompts and human-readable errors use stderr. Saved settings do not establish
successful desktop action execution.

```sh
spira request status REQUEST_ID --json
```

Development CLI `--host-app APP_PATH` is shared by daily/control/recovery commands; keep the
same selected Host when querying receipts. The bundled CLI uses its containing App and
rejects an override to another App.

CLI-side read/planning transport failures have `commitState:not-started`; Host rejections
can report `not-committed`. Only a potentially dispatched write can have `unknown`. Local input errors distinguish `cli.input_unreadable` from
`cli.invalid_json`, with the flag in `path`; nested typed decoding preserves safe field
paths without echoing values. Correct these inputs rather than querying a write receipt.

On an unknown write outcome, query that commit request ID and inspect current settings
before retrying. Receipts are bounded to the current App session and can expire; a missing
receipt does not prove no write occurred. Configuration conflicts require a fresh read.
Old file-control flags, `gesture describe/tune/reset` and protocol 1 are rejected without aliases.

### Identify the actual running build

```sh
spira app status --json
spira diagnostic check --json
```

`host.buildIdentity` belongs to the running App. `cliIdentity` belongs to the App containing
the CLI executable, which can differ from the running host. Each reports its embedded
source revision, declared product-input SHA256, dirty flag, target, version and build.
A standalone CLI or fixture without this signed resource reports `status: unavailable`;
it never reads the checkout to invent an installed identity. The Settings handshake also
carries distinct host/helper identities. The hash input contract and readback validation
are owned by [Architecture](../ARCHITECTURE.md#installed-build-identity).

### Plan and apply a configuration batch

Daily gesture commands manage preparation, revisions and commit request IDs internally.
Advanced `config plan`/`config apply` remain available for compound operations. Read the
host capabilities/schema first; use control protocol 11 and the observed base revision.
These operations use the same native mutation and storage owners as Settings.

### Walk through a package lifecycle

Create `v1.json` and `v2.json` with the [SDK walkthrough](../../Packages/SpiraExtensionKit/README.md#build-apply-and-update-a-package). Use the CLI inside the running development App and an isolated configuration. Set `work`, `package_id` and `bundle` to your files, stable package ID and test App. Inspect `app status --json` first: the running host's build identity must match `cliIdentity`.

```sh
cli=/Applications/Spira.app/Contents/Helpers/spira
work=/absolute/path/to/packed/files
package_id=com.example.window-halves
bundle=com.apple.calculator
revision() { "$cli" package list --json | jq -er 'select(.ok) | .revision'; }
write_source() {
  verb="$1"
  file="$2"
  revision_now=$(revision) || return
  request_id=$(uuidgen) || return
  "$cli" package "$verb" --package "$file" --expected-revision "$revision_now" \
    --apply --request-id "$request_id" --json
}
write_source import "$work/v1.json"
```

Adding a source changes the library only. Use `gesture show` to inspect the target position
before an authorized replacement. In an interactive terminal, omit `--yes` to use the
command's built-in confirmation.

```sh
"$cli" gesture show --app "$bundle" --edge top --json
"$cli" gesture apply --package-id "$package_id" --gesture-id window-halves \
  --app "$bundle" --edge top
"$cli" gesture apply --package-id "$package_id" --gesture-id window-halves \
  --global --edge bottom
write_source update "$work/v2.json"
```

A source update preserves both local owners. Apply the new release to Top and read
back both placements to verify which version each uses.

```sh
"$cli" gesture apply --package-id "$package_id" --gesture-id window-halves \
  --app "$bundle" --edge top
"$cli" gesture show --app "$bundle" --edge top --json
"$cli" gesture show --global --edge bottom --json
```

For a Dial gesture, use `--dial` instead of `--edge`. For an optional configuration,
create a parts file such as `{"top":"replace","dial":"keep"}` using parts declared in that
configuration. Explicit parts identify the requested placements.

```sh
"$cli" package apply-configuration --package-id "$package_id" \
  --configuration-id workspace --parts "$work/parts.json" --app "$bundle" --json
```

Removing a source preserves applied personal settings. Read back the library after removal.

```sh
request_id=$(uuidgen)
"$cli" package remove --package-id "$package_id" \
  --expected-revision "$(revision)" --apply --request-id "$request_id" --json
"$cli" package list --json
```

Raw batches use `gesture.apply` (`source`, `gestureID`, `destination`, `placement`, `existing:"replace"`) and `configuration.apply` (`source`, `configurationID`, `destination`, `parts`). They accept a complete current source pin or an earlier import's `{local:ID}` reference. Neither accepts `profile`; destination creation belongs to the common planner. Old template/kit commands and selectors reject without aliases.

Source discovery uses `catalog list/describe`; `gesture list/show` reads placed settings. Catalog filters intersect scope, type, placement and runtime restrictions without writing. `catalog visibility` changes browsing preference using the current source pin and preference revision. Appearance is authored in packages and captured at application; daily configuration commands do not accept appearance edits or resets. See `app capabilities` and `config schema --json` for exact payloads.

### Related package settings

`package describe` retains its source fields and adds `data.relatedSettings`, computed by
the same snapshot query as the package page. Rows identify actual stored owners with
`profileID`, `bundleIdentifier`, `location`, `storedEnabled`, `profileEnabled` and
`recordedVersions`. Inherited App settings do not create duplicate owner rows. Recorded
versions describe origin, not a promise that local content still matches a release.
`package list` stays compact.

```sh
spira package describe --id app.spira.affinity --json
spira dial disable --profile PROFILE_ID --expected-revision REVISION --json
```

Use a row's `profileID` and the read response's `revision` with existing Dial commands;
inspect the returned plan before `config apply`. Disabling affects the entire destination
Dial, including manually added items, and retains individual operation flags. Use
`dial enable` to restore its stored enablement. A Global owner affects Apps inheriting it.
Source removal leaves local settings unchanged and makes that source's `package describe`
unavailable; it does not turn the related Dial off. There is no package enable/disable command.

### Preferences, private backups and recovery

`spira config export --purpose private-backup --output backup.json --json` writes the
complete native configuration, including installed sources and local Action payloads.
If configuration failed to load, export returns `control.configuration_unavailable`
and creates no backup file.
Use `config restore --input FILE --expected-revision REVISION --json` with a healthy
configuration, review the plan, then confirm using `config apply`.
Preferences have a separate revision and store. Use an extension package to distribute
reusable gestures and Dial templates. Explicit recovery preserves rejected bytes before
confirmed replacement.

When configuration is unavailable, `app status --json` supplies the snapshot `revision`
and `data.recoveryRevision`. Prepare a current-default rebuild with
`config recover --expected-revision REVISION --disk-revision DISK_REVISION --json`.
To restore a current-format full backup, also supply `--input FILE`. Explicit null is invalid.
Review the plan, then confirm using `config apply` with its plan ID, base revision and
a new request UUID. Recovery has no `--apply` shortcut.
The plan and result contain `recoveryDiskRevision`; changed paths describe root replacement.
A committed rebuild reports applied even if the display fallback had identical values.
Ordinary `config undo` rejects recovery commits. Old-schema backups require the
[manual application rollback](ONBOARDING_AND_APP_ENTRY.md#manual-version-rollback) procedure.
Successful Retry or a changed original invalidates a prepared recovery.

## App-bundled command entry

```sh
/Applications/Spira.app/Contents/Helpers/spira cli install
/Applications/Spira.app/Contents/Helpers/spira cli status --json
```

You can also use **Settings → General → Command-line tools → Install**. The default
entry is `~/.local/bin/spira`; Spira never modifies a shell profile or requests sudo.
Open a terminal and run `spira version`. If the command is missing, use **Copy PATH command (zsh/bash)**
and run it in zsh or bash; add the same directory to your shell profile to keep it across sessions.
The copied command updates the current shell only. Settings cannot verify a terminal's PATH.

**Recheck** refreshes status. After moving Spira.app, **Repair** updates an entry owned
by Spira's installation receipt. A same-name external command or invalid ownership receipt
requires attention and is preserved. Valid Homebrew or external entries show installed;
use their original installer to update, repair or remove them. Spira does not take them over.

`cli status --json` reports `installationState`, `manager`, `canInstall` and the entry/target.
`effectiveOnPATH` describes this CLI process only. Without `--directory`, status also checks
known Homebrew directories and its process PATH; default install reuses a valid external
entry. With `--directory PATH`, all operations stay confined to that destination.
See the [installation contract](../ARCHITECTURE.md#command-entry-installation).

## Open the App and request source review

`spira app review PACKAGE.json --json` opens source review. A requested handoff does not
save the source, apply a placement or execute an Action. Review/save and placement remain explicit.

## Command responsibilities

`extension init`, `set-icon`, `validate`, `check-local` and `pack` create and inspect author packages.
Starters include `window-halves`, `window-dial`, `volume`, `resolve-shuttle`, `calendar-days` and optional
`raycast-command`; `--with-configuration` adds a suggested configuration. Package validation and packing do not change live settings or run commands.
`pack --output` must not alias its input packed JSON, source `manifest.json` or any listed
gesture file. Such outputs reject before writing; ordinary separate outputs may be replaced.
`spira capabilities --json` exposes portable Action and value-mapping schemas without a host connection.

## Author files and the product library

Author commands validate and pack files; they do not maintain a second installed-content
repository. The retired install/list/export/remove/catalog extension verbs and --root
option are rejected. Use the App-host package commands for product source management;
the public author SDK excludes native control clients and services.

## Starter and appearance authoring

The [SDK init/file guide](../../Packages/SpiraExtensionKit/README.md#init-and-file-ownership) owns the installed-CLI
starter flow, including independent `window-dial`, repeated App restrictions and automatic fields.
The same guide provides [SVG and palette authoring](../../Packages/SpiraExtensionKit/README.md#author-icons-and-palette)
and the generated [operation capability matrix](../../Packages/SpiraExtensionKit/README.md#operation-capabilities).
