<!-- Managed by apple-devkit/scripts/sync_workflow.py; do not edit here.
Source: https://github.com/burger66leo/apple-devkit/blob/4707f4d08b8e60465e151ac3cdfeabfc1184a87f/docs/workflow.md
SHA256: 6d1e7109078c8ed352fab8f27f575fdb75ced7b56dd0543f4226629aee372968
-->

# Shared development workflow

This is the portable Devkit API v1 workflow. In consumers this file is an offline,
managed snapshot at `docs/devkit-workflow.md`; change its Devkit source and explicitly
sync selected projects. Runtime upgrades and documentation updates are independent.

## Agent and human entrypoint

Read the repository's `AGENTS.md`, this workflow, and only the project guidance relevant
to the task. Use `./dev info` to discover supported operations in `devkit-project.json`.
Project skills own domain methods and refer here for shared tooling rules; they need
not repeat them or exist merely to wrap `./dev`.

Use Canvas/component previews for everyday UI iteration. Compile the affected target
when needed; run focused logic tests for behavior changes and structure checks for
project changes. Run only operations the project declares. Full validation is explicit;
documentation-only changes need no app build. There is no mandatory doctor/plan,
workspace-wide scan, or network request before ordinary editing.

`--reuse` can reuse successful unchanged checks for 24 hours when declared inputs,
toolchain, tool pin, resolved storage and products still match. Release validation
requires fresh checks. A historical receipt does not prove current product health.
Device launches, app installation and publishing remain explicit task effects.

## Ownership and dependencies

| Owner | Responsibility |
| --- | --- |
| Project | Source, schemes, signing, product dependencies, tests, preview fixtures, release decisions |
| Project manifest/scripts | Supported operations and compiler arguments |
| Shared Devkit | Entrypoint semantics, verified runtime loading, optional storage routing, locks and receipts |
| Host configuration | Physical disk and cache-root locations |
| Catalog | Registration and observed adoption/drift; no authority to run or change products |

Product code must not import developer tooling. Consumers use a digest-pinned runtime;
they must not import a sibling Devkit checkout or depend on another product checkout.
The shared runtime must not branch on product IDs. Product adapters must not fork the
shared bootstrap implementation. Use optional capabilities for Apple, Web and backend.

`./dev bootstrap` explicitly installs the commit/SHA declared by the project lock.
Normal commands use installed bytes offline. Missing runtime fails instead of fetching.
Upgrade through `tool plan --lock candidate.json`, review, `tool apply --lock candidate.json`,
verify affected operations and commit the pin. Apply retains a rollback lock for
`tool rollback --lock <saved-lock>`. No automatic latest-version upgrade is required.

## Storage and Preview evidence

Source stays in the repository. Host configuration, runtimes, locks, receipts and
rollback metadata live under `~/Library/Application Support/Devkit` (or explicit
`DEVKIT_HOME`). Compiler output follows declared profiles. A configured but missing
external volume makes guarded CLI compilers fail; do not silently fall back locally.
CLI locks are keyed by canonical cache path and held for the compiler's lifetime.

`./dev storage xcode-configure` writes ignored per-user workspace settings. Reopen
the workspace to activate them. Xcode owns hashed children under a separate GUI base;
GUI builds do not use CLI locks or mount guards. Keep the external volume connected.
Separate CLI/GUI caches are intentional; Simulator data and optional standalone tools
are separate resources and are not relocated by DerivedData settings.

Report these observations separately, with project/scheme, time and evidence:

| Observation | Evidence and limit |
| --- | --- |
| Configured | Workspace settings match expected GUI base; says nothing about the open session |
| Resolved | Fresh build-settings query resolves products/intermediates into that base; no Canvas proof |
| Live storage observed | Current compiler or preview-host paths show the actual cache in use |
| Canvas rendered | The selected preview visibly renders; does not prove every scenario or external routing |

An old-path process is evidence that some work is still local. Do not upgrade unknown
activation to verified, infer it from old artifacts, or interrupt an active build to
make a report look clean. Recheck after a normal workspace reopen. Runtime/catalog
configuration and live GUI evidence remain separate facts.

Cleanup requires concrete paths, ownership, reproducibility and no active user.
Protect source, signing, product/user configuration, release evidence, screenshots,
backups and Devkit state. Never delete `.build` wholesale: it can contain both cache
and retained evidence. Inventory old caches and optional tools before migrating them.
