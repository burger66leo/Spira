---
name: release-workflow
description: Design, implement, qualify, or operate Spira's website distribution pipeline, including Developer ID builds, notarization, Sparkle, R2 candidates, and channel promotion. Use for release batches and readiness decisions, not ordinary Debug builds or website authoring.
---

# Spira release workflow

This project-local skill routes the implemented CLI and remaining operational acceptance.
Its invocation alone does not authorize uploads/publication.

## Route the request

- Read the [P3 batches](../../../docs/ROADMAP.md#p3--standardized-release-system)
  to select implementation scope and acceptance. Priority P3 is separate from the
  roadmap's numbered product stages. Do not begin all batches for a request to design
  the system or implement one batch.
- Read the [pipeline design](../../../docs/reference/RELEASE_PIPELINE.md) for component
  boundaries, identities, transitions, failure recovery and proposed command effects.
- Follow [development operations](../../../docs/DEVELOPER_STORAGE.md) and the
  [shared workflow](../../../docs/devkit-workflow.md); use `./dev info` to discover
  existing checks, including `./dev check test-release-tools`. Inspect
  `Tools/Release/spira-release --help` before using the implemented commands.
- Website edits/deployment belong to the PRIZM repo. Follow its own instructions
  when that work is requested; use an explicit artifact handoff, never a sibling
  checkout dependency in normal builds.
- Public update defaults have one owner: `release/distribution/update-settings.json`,
  included by XcodeGen and resolved by the release loader. Normal Debug/Release Apps
  both check the stable feed; do not blank settings to create an update-disabled build.
  Regenerate after changes, preserve Preview/XCTest isolation and explicit A/B feed
  overrides, and inspect the built Info.plist. Signing/notarization remain separate
  distribution requirements; do not change daily signing to enable update checks.

## Design or implement a batch

1. Inspect current code, declared operations and pending changes. Determine what is
   implemented, what is only designed, and what has actually been exercised.
2. Select the earliest unfinished dependency of the requested batch. Describe its
   deliverable and external effects. Existing user authorization persists; skill
   invocation or a P3 planning request alone is not publication authorization.
3. Implement the bounded batch with deterministic state/schema validation and tests
   for meaningful transitions, corruption, retries or failure boundaries. Keep tool
   credentials out of source, generated public metadata and logs.
4. Use the real declared checks for the affected work. Mocked service success proves
   orchestration only; retain actual Apple/R2/installed-App observations separately.
   Follow the localization skill for new native user-facing copy.
5. Update this design's implementation boundary and the roadmap's remaining acceptance
   together. Remove completed batch detail rather than accumulating task receipts.
   Commit task changes following AGENTS.md and report validation plus remaining gaps.

Keep durable mechanics in the pipeline owner, pending priorities/acceptance in the
roadmap, and runnable constraints in future schemas/validators. Do not add a parallel
release specification or fabricate a successful release record for documentation work.

## Prepare or operate a release

Before preparing a candidate, perform the [compatibility review](../../../docs/reference/RELEASE_PIPELINE.md#upgrade-compatibility-review).
Compare the intended predecessor and candidate, keeping App version/build, native schema,
SDK source SemVer, package format/API and author package versions separate. A schema
number that has not changed does not prove compatibility: imported source packages are
decoded inside native configuration.

Use the frozen fixtures and owning tests linked from the [version policy](../../../docs/GESTURE_CONTRACT.md#compatibility-baselines).
Do not regenerate an old fixture with the new encoder to make a failing reader pass.
For a storage/SDK shape or meaning change, retain the supported reader or implement a
tested conversion before claiming upgrade readiness. Test retry after interruption,
backup failure and unsupported input when adding a conversion. For unchanged formats,
run the relevant frozen-baseline tests and preserve existing store protections.
Keychain/signing/permission changes additionally require installed signed-App evidence;
temporary-store tests cannot establish that acceptance. Record relevant versions,
decisions, checks and remaining gaps with the candidate's existing qualification evidence.
Do not invent successful manual scenarios or add a migration framework for a routine release.

Choose the existing entrypoint for the requested outcome:

- Hosting setup/readiness: `spira-release hosting`; after target-specific write
  authorization, `hosting --probe --confirm` verifies diagnostic S3/HTTPS/cache/locks.
  Profile inventory is not proof of credentials or public delivery.
- First production feed: `hosting --initialize-feed` reads the configured public target
  and plans an empty appcast; with target-specific authorization, add `--confirm` to
  create it only if absent and verify HTTPS/cache behavior. Existing feeds are preserved.
  This enables no-update checks without publishing an App or claiming release acceptance.
- Candidate preparation/resume: `spira-release pipeline --through artifact` is read-only.
  Add `--execute --confirm` for a signed, notarized and verified DMG without R2.
  `--through build` stops before notarization. `--through verify` also reserves the
  build in R2, and `--through upload-private` additionally uploads the artifact.
  Pin retained candidates with `--candidate`. For recovery, follow the
  [operating entrypoints](../../../docs/reference/RELEASE_PIPELINE.md#operating-entrypoints).
- A/B updater checks: use the [isolated rehearsal](../../../docs/reference/RELEASE_PIPELINE.md#isolated-ab-update-rehearsal).
  Rehearsal artifacts remain non-promotable, even after a successful installed update.
- Publication/withdrawal: use the separate leaf commands and reviewed plan below.
  The preparation pipeline never records manual acceptance, exposes App binaries,
  mutates a public feed or deploys PRIZM.
- Stale public release files: follow [single-URL cache recovery](../../../docs/reference/RELEASE_PIPELINE.md#recover-a-stale-cached-release-file).

Inspect the implemented CLI's help and validators before issuing commands. Pin a
candidate identity and requested target/channel; produce a reviewable plan before
external mutation. Do not choose a remote target by guessing from installed CLI tools.

Source qualification must match the candidate's committed inputs. Artifact qualification
must match the final DMG digest. Changing either invalidates dependent evidence. A
promotion selects the already qualified artifact; it does not rebuild it from current HEAD.

Distinguish local preparation, Apple submission, private upload, public object exposure,
feed promotion and website deployment. Run only effects authorized by the user's
request. If an effect needs authorization, finish independent preparation first and
identify the exact target, candidate and missing authorization; avoid repeated prompts
for effects already authorized.

On timeout or unknown outcome, inspect the existing submission/object/feed before
retrying. Resume only matching inputs; stop on conflicts, failed validation, changed
remote channel state or exhausted bounded retries. Report the concrete blocker without
marking a skipped check successful or weakening signing/access controls.

Use `status` to distinguish source checks, artifact verification, manual qualification,
upload, feed exposure and website handoff. Withdrawal stops further distribution;
it does not downgrade installed Apps. Public-ready requires the roadmap's actual
download/install/update and product acceptance, not only green build output.
