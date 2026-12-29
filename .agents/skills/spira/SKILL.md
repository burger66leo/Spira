---
name: spira
description: Operate the installed Spira App through its CLI to inspect or change gesture and Dial settings, manage source packages, or author and validate packages. Use for Spira product tasks; repository development and release operations follow their own project guidance.
---

# Spira operation

## Find the entry

Use the CLI inside the selected installed Spira App. The usual path is
`/Applications/Spira.app/Contents/Helpers/spira`; for another installation, substitute
that App's path. If it is missing, locate the selected App or ask for its location.
Discovery does not require building the SDK, installing a shell entry or changing PATH.

Start read-only:

```sh
"/Applications/Spira.app/Contents/Helpers/spira" capabilities --json
```

Follow the relevant steps of `agentQuickstart` and check `buildFlavor`. Offline authoring
needs no running App; an `author-source` CLI provides only authoring. Live configuration
needs the App-capable CLI and running
selected Host. Launch only within the user's authorized scope.

## Discover, then operate

The current CLI discovery, schemas and command help own capabilities and syntax.
Use `commands` for author tooling, `configurationCommands` for direct configuration calls,
and `batchOperations` for batch JSON;
Host protocol command names are not shell syntax. Read only the schema/help needed for
the task, using discovered identifiers, revisions and source pins.

For built-in packages, start with `package available --json` and follow the
[built-in package walkthrough](../../../docs/reference/EXTENSION_CLI.md#install-a-built-in-package-and-apply-its-dial).
If the skill is installed without the repository guide, discover `package import` for
the offer and `gesture apply` for the placement through `configurationCommands`.

For an authorized live configuration change, read the target if needed, write once,
then read back. Read an existing Dial or edge to identify what a replacement would
overwrite. `--json` selects output. Noninteractive daily commands write directly.
Use `--preview` when asked for an unsaved candidate, and follow plan/apply for
plan-only commands. Saving a source package and applying its content are separate.
Do not edit the configuration file directly.

Keep the same selected Host for recovery. With explicit plan/apply, record the apply request
UUID before dispatch; daily writes return their generated UUID. If `commitState` is
`unknown`, query that request's status before retrying. A missing or
expired receipt does not establish that nothing was written: inspect current state first.
Use returned diagnostics to repair input; reread and replan after a stale revision or
expired plan. Successful settings persistence does not prove a desktop Action's effect.
