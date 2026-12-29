# Build a gesture editor or tool

Native Settings and the App-bundled CLI edit the same configuration through shared native
semantic operations. The standalone [public author SDK](../Packages/SpiraExtensionKit/README.md)
creates packages; it does not expose the native control client. The retired file-based Debug
listener has no supported entrypoint. Ordinary Debug and Release use the App-lifetime configuration control service.

For executable examples see the [CLI guide](reference/EXTENSION_CLI.md#configuration-control).
Behavior/version policy belongs to the [gesture contract](GESTURE_CONTRACT.md); native
transport/ownership belongs to [Architecture](ARCHITECTURE.md#configuration-control-cli).

## Choose the operation

| Intent | Entry | Boundary |
| --- | --- | --- |
| Discover current scopes | `gesture list` | Summaries first; reads create no Profiles |
| Inspect an App | `gesture list --app NAME_OR_BUNDLE` | Effective edges/Dial and inheritance sources |
| Inspect one edge | `gesture show --app NAME_OR_BUNDLE --edge top --json` | Values, definitions, units, limits and editing policy |
| Patch supported fields | `gesture set ... --speed 1.5` | Preserve omitted values and disabled state |
| Replace behavior | `gesture apply ... --package-id PACKAGE_ID --gesture-id GESTURE_ID` | New semantic content, applicable local input retained |
| Enable/disable | `gesture enable/disable ...` | Retain configured values and attribution |
| Restore Profile inheritance | `gesture inherit ...` | Remove selected App edge override only |
| Preview a change | Add `--preview` | Full validation without writing |

## Read first

Use `--global` or a unique installed App display name/exact bundle ID. CLI output version 12
and control protocol 11 are independent from package format/API 17 and configuration schema 10.
Inspect applicable parameter definitions; a generic registry entry is not permission to
change every binding. `speed` is hand-motion sensitivity, not observed playback speed.

`current.source` and `overrideMode` describe Profile configuration inheritance.
`sourceProfileID` identifies the owner supplying values; `editingKind` independently reports
locked template, editable copy or manual content. `template` remains descriptive provenance,
and `inheritanceTemplate`/`inheritanceFunction` identify what Global would resume. Geometry
follows the same edge owner as actions and behavior. Global inspection reports
`routed.evaluation: notEvaluated`; an explicit App target evaluates routing separately from
retained editor content. An absent App has a null target Profile ID and inherits Global;
reads never synthesize stored Profiles. `profileActive` and `routed` distinguish retained
editable App values from Global fallback when the whole App Profile is inactive.
Read-only projections are never accepted as writable stored configurations.

## Shared native operations

`GestureConfigurationCommand` owns parameter, mode, trigger-size, template, customization,
slot, Action-placement and affected Profile/package operations. `GestureParameterMutation`,
`GestureSourceEdits`, `ActionPlacement` and the existing native planners retain their
specialized validation. `ConfigurationEngine` validates the whole candidate, checks
new dependencies and commits through ConfigurationStore against the observed revision.

Settings write methods require an explicit Profile destination captured at the UI intent,
before asynchronous dispatch. Settings keeps inert drafts and its signed-helper IPC. A save submits typed native commands
and adopts the host's authoritative snapshot. Dial/preset composition uses typed commands;
there is no raw whole-configuration Settings save. ConfigurationPlanner creates one immutable
candidate and diff; a retained host review commits those exact IDs or rejects as stale.
Imports and recovery retain their explicit reviewed transactions.

The CLI sends local typed requests through its containing App's peer-verified socket. Human
terminal invocations show changes before confirmation; noninteractive calls apply directly
through the running App. Both use the same candidate/validation/commit path. The helper uses
its own signed connection rather than the public control socket. Changes affect subsequent contacts; active contacts
retain their captured configuration.

## Preference discovery and editing

The SDK parameter registry and native `GestureControlDescription` retain values, parameter
states, author policy, calibrated tuning and mapping recommendations. Scalar mappings use
existing `ExtensionValueMapping` and editing-policy validation. The CLI's first direct patch
surface advertises only its accepted fields; richer native editing still uses shared commands.

Offline portable mapping schemas are exposed by `spira capabilities --json`. Live `gesture show`
reports applicable definitions, including blocking reasons. Recommendations are complete
mapping candidates, not the full list of legal values. Discovery does not loosen author locks
or centered-edge admission. Unsupported tap/contact/whole-edge requests reject atomically.

## Preview, apply and recovery

Preview returns the observed state plus candidate/diff without creating or saving a Profile.
Application pins the prepared revision and source identity. Stale confirmation rejects rather
than silently rebasing. Unchanged operations retain the revision and do not rotate backups.

A timeout after write dispatch can mean the commit succeeded. Query `request status` using
the commit request ID, then inspect state if the receipt expired or the host restarted.
Receipts are session-bounded and retain complete configuration results.
Configuration success reports saved state, not execution of a gesture or desktop Action.
