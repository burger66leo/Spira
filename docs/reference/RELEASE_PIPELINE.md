# Spira release pipeline

## Status and ownership

The project CLI, Apple distribution adapter, Sparkle 2.10.0 integration, R2 transport,
publication/withdrawal and website handoff are implemented. Automated control-flow tests
and the development App build pass. Developer ID archive/export, signed DMG packaging,
Apple notarization, stapling, Gatekeeper assessment and Sparkle archive-signature
verification have been exercised. The isolated R2/custom-domain rehearsal has also
observed background discovery/download, Sparkle signature validation, normal quit-time
installation, relaunch and byte-preserved configuration. The production public bucket,
download-domain binding and separate mutable/immutable cache rules are configured.
The hosting probe has verified actual private/public S3 read/write, conditional
conflicts, publisher locking, HTTPS byte identity, mutable cache bypass and immutable
cache HIT. The production appcast has served Spira 27.4.1 (build 15) on stable.
The [isolated cache rehearsal](#isolated-stale-cache-rehearsal) verified recovery
without changing that feed. Complete installed-App permission/provider/offline/error-path
qualification remains open.
Implementation batches and release acceptance belong to the
[roadmap](../ROADMAP.md#p3--standardized-release-system). The
[release skill](../../.agents/skills/release-workflow/SKILL.md) routes design,
implementation and operational requests to these owners.

This document owns pipeline mechanics. [Release schemas](../../Tools/Release/schemas) and
[validators](../../Tools/Release/model.py) own exact field constraints. The record
summaries below explain their use without replacing validation. Native updater lifecycle belongs to [architecture](../ARCHITECTURE.md);
configuration compatibility belongs to the [gesture contract](../GESTURE_CONTRACT.md).
Commercial policy stays in the roadmap and PRIZM policy pages; channel selection must
not introduce a new license/update restriction.

The design adopts the separated check/prepare/mutate/status pattern used by EchoCue's
App Store Connect workflow. It does not import that repository, its ASC metadata or
App Review steps. The requested ASR reference has not been positively identified;
EchoCue is the inspected reference, not a claim of ASR parity.

## Components and boundaries

| Component | Responsibility |
| --- | --- |
| Spira release orchestrator | Candidate identity, plans, dependency ordering, evidence, retry/resume, locks and readiness |
| Project release adapter | Xcode archive/export, product signing configuration, DMG packaging and artifact validation |
| Apple CLI | `xcodebuild`, `codesign`, `notarytool`, `stapler`, Gatekeeper assessment |
| Sparkle adapter | Pinned framework/tools, final-archive signatures, feed generation and updater integration |
| R2 adapter | Explicit account/bucket targets, immutable object upload, remote verification and channel publication |
| PRIZM website | Reviewed download/release information and Cloudflare Pages deployment in its own repo |
| Shared Devkit | Existing declared checks, compiler storage/locks and runtime loading; no Spira-specific release policy |

The thin Python orchestrator packages the installation image through vendored
`create-dmg` 1.3.0, which uses `hdiutil` and Finder layout automation. Its upstream
version, source hashes and license live in `Tools/Release/vendor/create-dmg`; packaging
verifies those bytes before execution and never downloads tooling during a build.
The staging directory contains only `Spira.app`. A locally rendered, language-independent
background places Spira beside an arrow and the Applications drop target. Signing,
notarization and final verification remain owned by the Apple adapter. Finder must be
available in the packaging session; automation failures stop the build.
Choose one supported R2 backend
in configuration, initially AWS CLI against R2's S3 endpoint. Installed `aws`/`rclone`
binaries do not establish credentials or target readiness. Fastlane is an alternative
if its maintenance benefit is demonstrated, not a second mandatory pipeline.

Project entrypoint: [spira-release](../../Tools/Release/spira-release). Do not assume a Devkit release subcommand
is supported or modify the managed Devkit workflow to invent it. Integrate through
declared Devkit capabilities only when supported by the pinned runtime. The release
adapter must use the declared guarded compiler profiles; release artifacts are retained
product evidence, distinct from disposable DerivedData.

## Operating entrypoints

The fixed production base URL is `https://downloads.prizm.com.tw`. R2 serves the
generated `spira/feeds/appcast.xml`; Sparkle in the App compares build numbers,
OS requirements and allowed channels. There is no runtime version API, Worker or
database. Publishing the feed advertises already uploaded artifacts. A DNS change
does not select a version. The combined feed keeps stable and explicitly opted-in
beta entries, as described in [Sparkle channels and public objects](#sparkle-channels-and-public-objects).

Use separate buckets and local profiles for private candidates and build
reservations, qualified public downloads and feeds, and non-promotable update
rehearsals. An unlisted URL in a public bucket is accessible to anyone with the
link. Keep private builds in the private bucket.

The public bucket uses the R2-managed custom-domain DNS binding, minimum TLS 1.2,
with `r2.dev` access disabled. On `downloads.prizm.com.tw`, `/spira/releases/`
is cacheable using origin TTL; 4xx/5xx responses are not stored. Other paths bypass
cache, including feeds and mutable diagnostic objects. Preserve the independent
test-host bypass rule. Bucket-root browsing is not a release index or a health check.

Run these read-only entrypoints first:

```sh
Tools/Release/spira-release hosting
Tools/Release/spira-release pipeline --through artifact
Tools/Release/spira-release status
```

`hosting` reports declared targets and missing local profiles without claiming they
work. `hosting --probe --confirm` exercises real private/public S3 read-back,
If-None-Match conflicts, If-Match replacement and publisher locking, then HTTPS byte
verification, mutable cache bypass and an immutable cache HIT. It writes only diagnostic
text under unique `spira/infrastructure-probes/<id>/` keys and the public
`spira/releases/_hosting-probes/<id>/` prefix. It never writes a channel feed,
canonical build reservation or App binary. Results are retained in
`.build/release-infrastructure/production/<id>/result.json`; partial failures retain
their object keys for inspection. Diagnostic objects can be removed after evidence is
retained; they are not release candidates. A successful probe does not replace
installed-App or publication/withdrawal acceptance.

Before the first release, create an empty production appcast so installed Apps can
check successfully without advertising a candidate. This uses the existing R2 custom
domain directly; no Worker, database or update API is required.

```sh
Tools/Release/spira-release hosting --initialize-feed
Tools/Release/spira-release hosting --initialize-feed --confirm
```

The first command reads the public target and prints the planned URL and feed digests.
The confirmed command creates the empty feed only if absent, under the publication
lock with an If-None-Match write. An existing valid feed is preserved, including all
release entries. It verifies origin/public byte identity and CDN cache bypass, retaining
the result in the infrastructure evidence directory above. On an unknown write outcome,
rerun to inspect/reconcile existing bytes; never delete a feed to retry initialization.
A missing feed produces a Sparkle download error rather than a no-update result.
Initialization does not qualify an App, publish a release entry or update the website.

`pipeline` defaults to a read-only plan with completed steps, next step, external
effects and blockers. With `--execute`, `--through artifact` checks the source, builds
and signs the DMG, waits for Apple notarization, staples it and verifies the final DMG
and local Sparkle metadata. The result includes the DMG path and SHA-256. Only Apple
is contacted by the distribution steps in this mode. `--through build` stops at local
check/build. `--through verify` also reserves the build number in R2 before building,
and `--through upload-private` adds a private artifact upload. Apple and R2 effects
require `--confirm`.

```sh
Tools/Release/spira-release pipeline --through artifact --execute --confirm
Tools/Release/spira-release pipeline --through upload-private --execute --confirm
```

Pin an existing candidate with `--candidate <version>-<build>`. Re-running the same
boundary skips successful matching evidence. The tool rechecks inputs between steps
and stops at the first failure. The artifact pipeline retries an incomplete build in a
new directory and retains previous outputs. It waits up to ten minutes for Apple per
invocation. Run the same command again to query a known submission ID and continue.
An unknown submission requires the existing `notarize --submission-id` recovery
before resuming. Verification checks saved metadata hashes after an interrupted rename.
Frozen private upload can use a retained candidate after HEAD advances;
unfinished source-bound steps cannot. The per-candidate pipeline lock serializes
composite invocations; leaf commands retain their writer locks.

After candidate preparation, record actual installed-App scenarios and run `qualify`.
Use the separate `upload --target public`, reviewed `prepare` plan and `promote`
commands for a requested publication. Transfer the emitted artifact to PRIZM for its
independent import/check/deployment. A test rehearsal cannot be promoted. An upload,
feed promotion and website deployment are separate observed outcomes.

Start on this Mac with the existing Developer ID/Keychain and guarded compiler
profiles. CI can later invoke the same CLI and evidence contracts after macOS runner
credentials and storage are configured. Do not enable automatic tag publication or
replace the state machine with agent instructions. The skill routes intent; the CLI
enforces prerequisites. The roadmap owns remaining acceptance and deferred extensions.

## Inputs, identity and storage

Version source of truth is explicit `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`
in `project.yml`; compare generated build settings and the final App plist against them.
Use a monotonically increasing numeric build number for Sparkle. Never edit bundle
versions after signing. A Git tag is an optional source label, not a publication trigger.

| Record | Contents |
| --- | --- |
| Committed release inputs | Bundle identifier, deployment floor, public update settings, CLI pins and example configuration |
| Ignored local configuration | Distribution team and identity, architectures, explicit R2 targets and credential profile names |
| Committed version inputs | Version/build expectation, localized release notes, known limitations and website handoff inputs |
| Candidate manifest | Candidate/version/build, source commit/input digest/Xcode toolchain, configuration digest, promotability, final artifact path/digest/size and step evidence; exported identity/architectures/OS floor are verified against the bound configuration |
| Step evidence | Step name, pending/succeeded/failed result, observation timestamp and structured details, including Apple submission ID/digest where applicable. Raw CLI service output is withheld; use the named tool explicitly for diagnostic logs |
| Manual qualification | Candidate digest, source/target installed versions, machine/OS, tested scenarios, observation time, result and evidence references |
| Publication record | Plan target/channel/config/candidate fingerprints, prior ETag/feed and desired feed digests, plan digest and observed publication result; website handoff is recorded as emitted with import/deployment unobserved |

Keep signing and hosting configuration local. Only the example files, public build settings
in `release/distribution/update-settings.json`, and version inputs under
`release/distribution/versions/<version>/` belong in source. Generated artifacts/evidence live in a
retained product root `.build/releases/<candidate-id>/`, separate from compiler caches.
Keep candidate outputs until their acceptance, support and recovery retention decisions
are explicit; the CLI has no automatic cleanup command. Do not edit generated evidence
by hand, store it as per-task Markdown receipts or delete it through generic cache cleanup.
Archives, dSYMs, public manifests, logs and private qualification evidence have distinct
retention/access rules. Private logs and machine identifiers are never uploaded as public
release metadata. Back up the required release evidence before host cleanup.

Canonical candidates require a clean committed source checkout, including untracked
build inputs, with locked dependencies. Use an isolated checkout when ongoing work is
dirty; do not stash or include unrelated work. Local exploratory builds may be dirty but
are explicitly non-promotable. Candidate ID is version plus globally reserved build
number; a changed input set requires a new build/candidate, never replacement of an
existing candidate. The committed project build number and candidate state reserve local candidate identity.
`reserve --confirm` claims the global build number in the configured private R2 ledger
with conditional writes and a shared publisher lock. The ledger rejects another owner
and regressing build numbers; the same retained claim can resume after an unknown outcome.
Local signed builds may precede reservation, but public upload/promotion require it.
Reserve before parallel-host builds to avoid wasted conflicting candidate work.

Create input fingerprints from committed release inputs, source/dependency pins and
relevant toolchain/configuration. After packaging, identify the artifact by final SHA-256.
Evidence attaches to those identities, not merely a directory name or today's HEAD.
Promotion can run after HEAD advances if the preserved candidate remains intact and all
required evidence still matches it; it cannot silently rebuild from the newer checkout.

Developer ID credentials and the Sparkle EdDSA private key stay in Keychain or approved
CI secret storage. Keep official profile names in ignored configuration. Document backup/rotation
before public distribution; never generate fresh signing keys on every release.

## Command effects and transitions

These interfaces are runnable. Use `--help` for flags and `status` for missing configuration. Every mutating command names
the candidate and, where relevant, the configured target/channel. Read operations do
not generate keys, create buckets, submit to Apple or publish implicitly.

| Command | Responsibility and effect |
| --- | --- |
| `hosting [--probe --confirm]` | Read-only target/profile inventory by default; explicit probe writes diagnostic text and verifies S3/HTTPS/cache/locks without publication |
| `pipeline --through … [--execute --confirm]` | Read-only candidate plan by default. The artifact boundary produces a verified DMG without R2. Other boundaries can reserve a build or upload privately |
| `check` | Fresh source qualification: validate inputs, run required declared checks; no external mutation |
| `reserve` | Claim the configured build number in the private R2 ledger; external write, required before public upload |
| `prepare` | Read-only readiness/remote diff and publication plan; local plan output only, no candidate build or upload |
| `build` | Archive/export/package/sign locally; no Apple submission, R2 write or App launch |
| `notarize` | Submit exact packaged bytes to Apple, retain/query submission, staple accepted artifact; no R2 upload |
| `verify` | Validate final artifact, generate/verify Sparkle update data and freeze candidate; no publication |
| `qualify` | Validate recorded manual evidence against candidate and required scenarios; never infer hardware success from tests |
| `upload --target private/public` | Upload immutable artifacts to a named configured target and read them back; a public target exposes bytes immediately |
| `promote --channel beta/stable` | Publish a reviewed channel feed using uploaded qualified bytes; produce explicit website handoff |
| `status` | Report observed local/remote step state and blockers; no repair or mutation |
| `withdraw --channel …` | Remove candidate advertisement with conflict checks and produce website withdrawal handoff; no installed-App downgrade |

The pipeline convenience command composes the explicitly selected preparation boundary.
It does not cross Apple/private-upload boundaries without `--execute --confirm`, or
perform public delivery at any boundary.
Planning and a skill invocation do not authorize those external effects; existing user
authorization for a concrete effect remains valid without repeated confirmation.

```mermaid
flowchart TD
    A[Committed inputs] --> B[Fresh source qualification]
    B --> C[Archive and Developer ID export]
    C --> D[Signed DMG]
    D --> E[Apple submission and accepted result]
    E --> F[Staple and final artifact verification]
    F --> G[Sparkle signing and frozen candidate]
    G --> H[Local or private testing]
    H --> I[Candidate qualification]
    I --> J[Public immutable artifacts verified]
    J --> K[Channel feed promotion]
    K --> L[PRIZM handoff and independent deployment]
```

Track build, notarization, artifact verification, qualification, upload and each channel
publication independently. A single linear `released=true` flag cannot represent a
pending Apple request, a private upload or a promoted feed with a pending website change.
Use pending/running/succeeded/failed step records; unknown external outcomes remain
pending reconciliation. Readiness is derived from valid prerequisites, never an editable
boolean. Beta readiness does not imply stable/product acceptance.

## Verification and qualification

### Upgrade compatibility review

Before candidate preparation, compare the intended installed predecessor with the
candidate using the [version policy and frozen baselines](../GESTURE_CONTRACT.md#compatibility-baselines).
Record the affected boundaries in existing candidate qualification evidence:

| Boundary | Review and evidence |
| --- | --- |
| App version/build and minimum macOS | A newer advertised build, supported predecessor/OS and signed/notarized install/update evidence |
| Native schema and imported package sources | Frozen-file load and behavior, explicit edit/reopen, original-byte backup; missing fields, renamed types/units and embedded SDK changes need review even with an unchanged schema number |
| SDK SemVer, package format/API and author versions | Independent SDK fixture checks and native import; retain supported readers or provide tested conversion for an incompatible change |
| Preferences | Existing keys, types, defaults and meanings; isolated historical preference fixture checks |
| Signing and permissions | Inspect changed identifiers/access and codecs; verify offline gestures and permissions on the installed signed predecessor-to-candidate update |

Use path-selected `./dev check handoff` and focused existing operations for affected
tests; the native fixtures are read by `ProfileStoreTests`, `PreferenceStoreTests` and
`ExtensionIntegrationTests`, and SDK fixtures by `./dev check test-sdk-public`.
Source tests do not prove signed-App Keychain access or hardware permission continuity.
For an actual conversion, include unsupported input, failed backup, interruption/retry
and a compatible restore route. Do not treat an unchanged version number or a successful
same-format A/B rehearsal as evidence for a different format's migration.
Capture fixtures from the released App using a dedicated test profile with synthetic
data. Record the App version, build, source commit, artifact digest, native schema and
package format/API alongside the fixtures. Retain native settings, full portable
export, representative preferences and imported package bytes. Exercise inherited and
disabled positions, custom Actions, and source attribution. Keep real credentials,
Keychain items and machine-specific settings out of fixtures. Capture the public SDK
API and author fixtures separately when its stable release ships.

For each candidate, identify the stable predecessors eligible to update directly.
Start installed testing from the previous stable build and exercise each distinct
supported persisted format with its retained fixture, including skipped releases
when they create a different conversion path. Test the first load, an edit, relaunch
and restoration from the compatible backup. If direct conversion is unsupported,
resolve the upgrade path before advertising the candidate to the affected builds.
Record results and supported predecessors in existing qualification evidence.

### Source and artifact checks

The local Release diagnostic, exported App and mounted DMG share
`Tools/Release/free_client.py`. It compares bundled notices against the source tree
and scans all three owned executables, both Info.plists and resource files for
retired service markers in ASCII and UTF-16. Export and mounted-DMG checks
also reject home and volume paths in the three executables. Keep unstripped
diagnostic builds local. The installed upgrade still needs independent network
and permission observations.

Fresh source qualification uses declared docs, localization, storage, SDK and native
presentation checks plus the Settings/Canvas architecture validator. Run SDK/native compilers
and archive sequentially under the existing guarded storage rules. Inventory their inputs
in the release fingerprint so a relevant edit invalidates downstream evidence. Release
archive is the final compilation; an additional identical Debug build is not a release
gate. Synthetic presentation tests do not replace production-process memory or actual input acceptance.

The App build also embeds the `SpiraAuthorCLI` product at
`Contents/Helpers/spira`, plus its Schema files and MIT license at `Contents/Resources/CLI`.
The tool target is `SKIP_INSTALL=YES`; its App dependency builds it before the main App's
embed script, and the enclosing App is signed after resource embedding. It has its own
signing identifier (`tw.com.prizm.spira.cli`) and the same release identity/runtime policy.
The release adapter independently verifies its signature, architecture set, App version/build,
author discovery protocol, command surface and self-contained Schema loading. The bundled
CLI advertises local configuration through its separate discovery entry. The App contains
no standalone author SDK archive.
These guards are automated artifact checks; downloaded install/update and notarized-candidate
acceptance still require the retained release evidence and real installed observations.

Archive/export must sign App and embedded framework/helpers with the intended Developer
ID identity and preserve the bundle ID. The archive command explicitly selects manual
signing for native and Swift Package products to avoid conflicting automatic provisioning.
The Settings helper sets `SKIP_INSTALL=YES` and is embedded by the main App's build
script. Installing both as top-level archive products produces a generic archive that
Xcode cannot export with the Developer ID method.
The main App has an explicit XcodeGen-generated Info.plist. XcodeGen includes
`release/distribution/update-settings.json` so Debug and Release share production
`SPIRA_UPDATE_FEED_URL` and `SPIRA_UPDATE_PUBLIC_KEY` defaults for its Sparkle placeholders.
The release config loader reads that same fragment and derives `publicBaseURL`, `feedKey`
and `sparklePublicKey`; those resolved fields remain part of the validated config schema
and candidate digest, rather than duplicated editable values in `config.json`.
Regenerate the project after changing the fragment. The App pre-build gate rejects
empty/invalid settings before compilation. Distribution and isolated A/B archives can
explicitly override the selected feed; final artifact validation checks the expanded
values against that selection before packaging. Preview and XCTest processes suppress
updater startup without altering persisted automatic-update preferences. Normal builds
remain update-capable regardless of Debug/Release; Apple Development signing is unchanged,
while public distribution still requires Developer ID/notarization. Accepting a newer
stable update replaces the locally compiled App with that published artifact.
Enable Hardened Runtime in the explicit distribution configuration, leaving daily manual Apple Development signing intact.
Release disables testability, strips non-global symbols and retains matching dSYMs
outside the shipped App. `check diagnostic-release-isolation` verifies resolved main/helper
settings, nested signatures, binary/dSYM UUIDs and absence of commercial resources and service endpoints.
Distribution verification separately checks both the main App and embedded Settings
helper for Developer ID/team, the actual runtime flag and absence of debugging,
library-validation, JIT, unsigned-memory, executable-page-protection and DYLD exceptions.
It also checks the helper bundle/version/architectures. These checks do not hide Swift
runtime metadata or establish resistance to a patched executable. Verify declared
architectures; do not advertise Intel support merely because a build option exists.
Exercise actual input APIs/providers under the hardened distribution build early.

Build and Developer ID-sign the DMG before Apple submission. Retain the submission ID
and inspect rejection logs. On acceptance, staple and validate the DMG; if App-level
stapling is needed for the chosen installation/offline path, complete it and repackage
before freezing/signing the final DMG, re-notarizing the final container as required.
Validate Gatekeeper behavior on the downloaded installation; a notarization receipt
alone does not prove permissions or functional behavior.

Final verification mounts the DMG read-only, checks the expected App and Applications
link, validates nested signatures/team/bundle/version/OS/architectures, and detaches
only its own mount. Generate Sparkle EdDSA metadata with the pinned `generate_appcast`
after the artifact's last mutation. Disable delta generation initially. Validate the
generated feed against the final file digest, size, version, public URL and compatibility.
Do not sign then staple or repackage. Freeze the resulting candidate manifest.

Qualification records actual clean installation/first launch, denied/granted Input
Monitoring and Accessibility recovery, representative native/external Actions, offline gestures after restart and configuration preservation. Record an old signed/notarized test
version updating to this exact candidate, including interrupted download, invalid signature,
unavailable feed and restart recovery. Separate destructive/error fixtures from production
channels. The first updater release needs a controlled predecessor fixture; it does not
retroactively enable updates in already-installed Apps without Sparkle.

The roadmap owns full public acceptance. Tests may pass with manual acceptance pending;
status must show that boundary. Rebuilding or modifying final artifact bytes invalidates
artifact/manual/upload evidence. Feed/release-note changes invalidate their signatures
and publication plan even if the DMG stays unchanged.

## Sparkle channels and public objects

App updater lifecycle belongs to a native service, with manual update checking and
localized UI, separate from user-configuration migration.
Use one fixed HTTPS `SUFeedURL` for the combined feed. Stable entries omit a channel;
beta entries carry `sparkle:channel`. Beta publication tooling and the stored opt-in key
are retained, but the App currently hides beta controls and ignores opt-in, requesting
only stable updates. Re-enabling beta delivery requires native UI/channel acceptance.
The combined feed allows the same qualified DMG to be promoted without editing
its embedded feed URL. Promotion of a beta build creates the stable feed entry using
the same archive; there must be only one selected entry per build. Stable-only delivery
does not downgrade a higher installed build; it waits for a newer stable release.

Sparkle is pinned to 2.10.0. The initial security configuration requires HTTPS and
EdDSA archive signatures, independently verified using CryptoKit, and enables
pre-extraction verification. Feed/notes signatures are not enabled in this version;
archive signatures remain mandatory. Enabling signed feeds later requires updating
the adapter to re-sign every feed/notes mutation, including channel promotion.
No public client embeds private bucket credentials. Private candidate delivery is local
or through authenticated/time-limited access; automated private Sparkle delivery requires
a separately tested access adapter, not reuse of an expiring download URL in a public feed.

Public object keys, with hostname/bucket supplied through configuration:

```text
spira/releases/<version>-<build>/Spira-<version>-<build>.dmg
spira/releases/<version>-<build>/release-notes.<locale>.html
spira/feeds/appcast.xml
```

Versioned objects are immutable with long-lived cache headers. Existing objects may be
reused only when downloaded bytes match; different bytes at the same key are a conflict.
Release-note HTML also sends `Cache-Control: no-transform` to preserve the bytes
used for public read-back verification.
Mutable appcast uses bypass/short cache rules on the custom domain and appropriate XML
content type. Inspect effective CDN responses; origin metadata alone is not proof of
cache behavior. Keep older compatible releases referenced by the feed and retain
artifacts needed for recovery; do not prune them as part of promotion.

Before feed mutation, fetch each referenced newly uploaded object through its public
HTTPS URL and verify SHA-256/length. R2/S3 multipart ETags are not SHA-256 checksums.
Publish the complete generated feed after artifacts are available, then verify the
served feed and referenced signatures/URLs. Bucket and custom-domain provisioning are
explicit infrastructure operations, separate from uploading a candidate.

## Publication, recovery and website handoff

`prepare` reports candidate digest, readiness blockers, account/bucket/domain, access
level, current and desired feed digest, cache actions and website changes. Missing
configuration or acceptance is a blocker, never guessed or silently skipped. Promotion
consumes that plan and rechecks evidence plus remote state immediately before mutation.

Lock local candidate writers and use a shared channel publisher lock across hosts.
Compare the current feed to the plan's prior digest; use a conditional write where
supported. A local lock alone cannot prevent another host publishing concurrently.
Stop if remote state changed; regenerate/review a plan rather than overwriting it.

The feed and PRIZM website are not one atomic transaction. The Spira orchestrator emits
a checksummed v2 public handoff containing the qualified source commit
(`sourceRevision`), candidate, build, DMG digest, exact download and release-note URLs,
compatibility and channel, plus a handoff digest. The website repo explicitly imports
and validates it using its own build/deploy workflow. The website importer implements checksum/domain/channel/monotonic-build validation
and downloaded-DMG SHA-256 verification. Promotion also requires anonymous access
to that exact commit in the public Spira repository. Withdrawal can proceed when
the source is unavailable. Import does not deploy. Track emitted, imported
and deployed observations separately; never mark the website deployed on handoff creation. Normal
website builds use committed snapshots and do not read this checkout.

| Failure | Required recovery |
| --- | --- |
| Source check/build/signing fails | Stop dependent steps; fix inputs and create a fresh candidate when inputs changed |
| Apple request times out | Query retained submission ID; reconcile accepted/pending/rejected before submitting again |
| Upload times out | Inspect object and bytes; reuse matching object, retry missing object, stop on conflicting bytes |
| Versioned release file is stale at the CDN | Follow [single-URL cache recovery](#recover-a-stale-cached-release-file) |
| Feed write outcome unknown | Read served/origin feed and reconcile desired/prior state; no blind overwrite |
| Feed changed by another publisher | Stop promotion and regenerate the plan against current channel state |
| Website deployment fails | Report feed/website partial state; resume the explicit handoff or withdraw advertisement as requested |
| Published candidate is faulty | Withdraw its entry without discarding newer/unrelated entries; repair website handoff; ship higher build for installed users |

Use bounded retries for transient errors; deterministic validation/signature failures
are not retried as network errors. Logs retain failure evidence with credentials redacted.
Withdrawal does not delete immutable artifacts or automatically restore an obsolete
whole-feed snapshot. Preserve previous valid feed material for inspection and targeted
recovery. CDN reconciliation/purge is part of observing withdrawal, not proof of instant
worldwide removal. Previously downloaded/public bytes cannot be made secret by withdrawal.

### Recover a stale cached release file

Public upload and pre-promotion both verify each versioned file at its canonical
public HTTPS URL against the candidate's verified SHA-256.

1. If the bytes match, continue with publication immediately.
2. If they differ, require `CF-Cache-Status` of `HIT`, `STALE`, or `UPDATING`.
   Compare the R2 object and a fresh public cache key (the same URL with a unique
   `spira_verify` query value) against the same SHA-256. Stop before purging if
   any of these checks fails.
3. Call `spira-cache-purge <canonical-url> --confirm` once for that file. The helper
   must be on the release host's `PATH`. On the configured Mac it reads the
   `Spira Release Cache Purge` item for `prizm.com.tw` from the login Keychain and
   calls the official Cloudflare CLI with a one-element `files` array.
4. Read back the canonical URL with bounded retries. Continue the same publication
   only after its SHA-256 matches the candidate. Stop if the helper is missing,
   the purge fails, or the public bytes still differ after the retries.

Use this recovery for exact release-file URLs. The mutable appcast uses the feed
read-back and reconciliation procedure above.

For manual recovery use the official Cloudflare CLI with a token
scoped to the production zone and the `Cache Purge` permission. Supply the token
from the local secret store or CI as `CLOUDFLARE_API_TOKEN` and set
`SPIRA_DOWNLOAD_ZONE_ID` to the zone ID. The token does not need zone lookup permission
when the zone ID is supplied directly.

```sh
cf cache purge --zone "$SPIRA_DOWNLOAD_ZONE_ID" --body "$SPIRA_PURGE_BODY" --dry-run
cf cache purge --zone "$SPIRA_DOWNLOAD_ZONE_ID" --body "$SPIRA_PURGE_BODY" --force
```

Set `SPIRA_PURGE_BODY` to a JSON object with a `files` array containing the full
HTTPS URL from the failed release verification. Review the dry run for that one
URL before executing the request. Resume the same candidate and verify the public
file's SHA-256 before promoting the feed.

### Isolated stale-cache rehearsal

On 2026-11-28 (Taipei), Spira 27.4.1 (build 15) exercised the real Cloudflare
purge and publication path. The rehearsal used a unique, cacheable prefix under
`/spira/releases/` on the download domain and a separate beta test appcast.
The A/B test hostname bypasses the CDN cache.

Both the staged release notes and the control file still returned old bytes
with `CF-Cache-Status: HIT` after their R2 objects changed. The CLI purged the
release-notes URL once. The next verified read matched the candidate's SHA-256,
while the control URL still returned `HIT` with its original checksum. The
publisher continued, wrote the isolated beta appcast and verified its served
checksum and build 15 entry.

The rehearsal removed its temporary R2 objects. The production stable appcast's
SHA-256 was identical before and after. The host retains the URL, cache status
and checksum observations in
`.build/release-infrastructure/cache-rehearsal.bDs2t9/observations.json`.

## References

- [Apple notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)
- [Sparkle setup and distribution](https://sparkle-project.org/documentation/)
- [Sparkle feed publication and channels](https://sparkle-project.org/documentation/publishing/)
- [R2 uploads and multipart tools](https://developers.cloudflare.com/r2/objects/upload-objects/)
- [R2 custom-domain caching](https://developers.cloudflare.com/r2/buckets/public-buckets/)

Use pinned tool help and current official references during implementation. Consult implemented command effects above before execution.

## Operating the implemented CLI

Python 3.12+ and Xcode are required. Install pinned tools explicitly with
`python3 Tools/Release/install_tools.py`; the downloaded distribution is checked against
its pinned SHA-256, and extracted tool digests are retained. This does not create signing
keys. The current version/build comes from `project.yml` and its matching version inputs;
creating a candidate is not a public release announcement.
Status reports technical publication prerequisites separately from the manual product
release decision; it cannot infer public-ready from green automated steps.

For official releases, create the ignored `release/distribution/config.json`
from `config.example.json` in the same folder. Preserve any existing local file.
Replace all examples with the approved account and target values. Supply the exact
Developer ID Application identity, Keychain notary profile, `sparkleKeyAccount` and
explicit R2 targets. Configure the production HTTPS feed URL and Sparkle public key
only in `release/distribution/update-settings.json`; it is an XcodeGen target-settings
fragment, not a generated file. Targets use account ID, bucket, AWS profile and
matching `private`/`public` access labels. The target's actual access/cache configuration
must be rehearsed; a label alone is not proof. Region is `auto` for R2. No credential
values belong in this file.

```sh
Tools/Release/spira-release status
Tools/Release/spira-release check --exploratory --validate-only
./dev check test-release-tools
```

`--validate-only` records no success. Exploratory qualification is permanently
non-promotable. With clean committed inputs and available distribution credentials:

```sh
Tools/Release/spira-release check
Tools/Release/spira-release build
Tools/Release/spira-release notarize --confirm
Tools/Release/spira-release verify
Tools/Release/spira-release qualify --evidence /absolute/path/observations.json
Tools/Release/spira-release upload --target private --confirm
```

Public upload requires qualification too. Select a preserved version explicitly with
`--candidate <version>-<build>` when current project versions have advanced. Qualification
JSON follows the [schema](../../Tools/Release/schemas/qualification.json); scenario names
are owned by `SCENARIOS` in [the CLI](../../Tools/Release/release.py). Each observation
references a nonempty local evidence file relative to the record; timestamps must follow
artifact verification and predecessor build must be older. The CLI copies and hashes
private evidence into retained output; the operator is responsible for truthful observations.

For the first free release, the version manifest's `freeUpgradeFrom` pins the
predecessor version, build and DMG SHA-256. Verification retains that baseline
with the candidate. Compare the predecessor DMG with the published checksum
before installation and record its digest in `sourceSHA256`. Qualify against
the actual signed successor. Preserve the baseline when replacing an unshipped
candidate. Historical qualification records retain their original shape.

Use isolated test accounts and synthetic data. For every entry in
`FREE_UPGRADE_SCENARIOS` record the observation and its evidence file.

- Start from build 15 with no grant, an active trial, an expired trial, a valid
  activation, a revoked grant and an unavailable Keychain in separate runs.
  Try Edge and Dial offline on the first eligible gesture and after restart.
  Compare behavior with a clean install. Explicit dwell and cancellation still apply.
- Observe launch, wake, gestures and restart for activation or trial traffic,
  credential access and prompts. Distinguish update requests and user actions.
  Preserve unrelated credentials. Record sanitized observations only.
- Restore the build 15 backup. Check package identity, inherited and disabled
  bindings, configured timings, permission continuity, sleep/wake and reconnect.

For this transition the additional scenarios, clean install, offline restart
and settings preservation require passing evidence even with an exception flag.
When the release owner approves an exception for an explicit candidate, record the
unobserved scenario as `not-tested` and reference the approval and rationale in its
evidence file. Supply `--accept-untested` with `qualify` and the explicit `--candidate`.
The upgrade from an older build to the exact candidate must pass, and a recorded
failure blocks qualification. The receipt lists accepted exceptions and binds their
evidence to the artifact digest. Signing, notarization, and public verification keep
their existing requirements.

```sh
Tools/Release/spira-release reserve --confirm
Tools/Release/spira-release upload --target public --confirm
Tools/Release/spira-release prepare --channel stable
Tools/Release/spira-release promote --channel stable --plan /absolute/path/plan.json --confirm
Tools/Release/spira-release prepare --channel stable --operation withdraw
Tools/Release/spira-release withdraw --channel stable --plan /absolute/path/withdraw-plan.json --confirm
```

Preparation requires uploaded public bytes and qualification for promotion; withdrawal
requires an observed/pending promotion and remains available if local artifact bytes are
damaged. Publication records a website handoff as emitted only. In the PRIZM repo, use
its `npm run release:spira -- --file <handoff>` review and `--apply` import workflow, then
its required checks/commit and separately authorized deployment. Beta is not imported
to the public website.

Notarization returns pending until accepted; rerun against the retained submission ID.
For an unknown submit outcome with no ID, inspect `notarytool history`, then use
`notarize --submission-id <UUID> --confirm`. Accepted submission logs must match submitted
SHA-256. Failed verify attempts retain their temporary staging; a retry stages separately.
Publication retries reconcile desired remote feed bytes instead of overwriting unknown
state. A crashed publisher lock is deliberately not expired automatically: inspect the
remote lock owner and active processes before explicit administrative recovery.

For packaging/transport setup before a real App is ready, run a disposable fake-DMG
probe against the configured private target:

```sh
python3 Tools/Release/smoke_private.py --confirm
```

This creates a valid disk image containing only a clearly marked test README, verifies
its structure, uploads/read-backs the bytes, checks an idempotent retry, then deletes
the remote probe and confirms cleanup. The local DMG and observations remain under
`.build/release-smoke/<UUID>`. It does not build/sign an App, submit notarization, reserve
a build number, update candidate state or publish a feed. These observations cannot
satisfy App/signing/notarization/install/update qualification. A failed cleanup requires
reconciliation of the exact object key retained in `probe.json` before repeating.

The initial R2 adapter uses conditional single-object PUT, bounded CLI timeouts and
explicit operator retries with read-back reconciliation. It does not implement multipart
resume; files must fit the S3 single-PUT limit. Large-file multipart transport is deferred.
The CLI leaves infrastructure, locks, key rotation, and website deployment to
their operating workflows.

Before public use, back up Developer ID and Sparkle private keys through approved secure
storage. If rotation is required, follow Sparkle's documented migration sequence; never
change both trust anchors in one untested update. Feed validation failures and cache
drift stop publication until corrected, preserving the existing release material.

## Initial environment setup

### Isolated A/B update rehearsal

`python3 Tools/Release/rehearsal.py --help` owns two-build updater rehearsals,
separate from canonical release candidates. Create the ignored
`release/distribution/rehearsal.json` from `rehearsal.example.json` and supply the
authorized account and zone IDs. Preserve any existing local file. This configuration
selects `spira-update-test`, `https://updates-test.prizm.com.tw`, and the local
`spira-r2-test` AWS profile. The R2 custom domain owns its DNS record and TLS;
the zone cache rule bypasses caching only on that test hostname. Keep `r2.dev`
disabled. This bucket is publicly downloadable by URL, not an authenticated private
test service. Never put source, credentials or private evidence there.
Public read-back requests identify themselves as `SpiraRelease/1.0`; the zone's
browser integrity check rejects Python's default user agent. Keep HTTPS and zone
security enabled, and verify Sparkle's own user agent can retrieve the same objects.

Each run has its own `spira/rehearsals/<run>/feeds/appcast.xml` and immutable A/B
downloads. A and B retain the production bundle identity, Developer ID and Sparkle
trust anchor, use consecutive build numbers above the current project build, and
embed only that run's test feed. Versions are passed to Xcode before signing;
the project version inputs and production feed remain unchanged. Rehearsals retain
source snapshots/fingerprints, signed archives, notarization submissions and final hashes in
`.build/update-rehearsals/<run>/`. They are always non-promotable; they never create
canonical qualification records, reserve production build identities or emit website
handoffs. Matching dirty inputs can be rehearsed, but A and B must bind identical
source bytes/toolchain. At the first build, tracked and non-ignored working files are
copied into the retained run's `source/` directory and hashed. This is a build-input
archive with no Git checkout, branch or worktree. Both builds use this same snapshot;
later primary edits cannot alter it. Nested SDK commands still use the primary
checkout's declared storage guard through a generated `dev` wrapper. Snapshot mutation
or toolchain drift requires a fresh run; primary edits after capture do not.
Failed verification retains a unique `.verify-*` staging directory and publishes no
verified `updates/` directory. A compiler `BUILD_BUSY` can be retried after the other
owner finishes, without rebuilding or resubmitting the notarized DMG.
For a later run above an already installed test version, pass `--first-build` to
prepare; it must exceed the project build and selects consecutive A/B numbers without
changing production version inputs. Choose numbers above earlier test installations.

```sh
python3 Tools/Release/rehearsal.py prepare --run example-ab
python3 Tools/Release/rehearsal.py build --run example-ab --slot A
python3 Tools/Release/rehearsal.py notarize --run example-ab --slot A --confirm
python3 Tools/Release/rehearsal.py verify --run example-ab --slot A
```

Repeat build/notarize/verify for slot B. Pending Apple submissions resume through the
same notarize command; an unknown submission without an ID requires inspecting Apple
history before administrative reconciliation, never a blind resubmission. The test
profile needs Object Read & Write scoped to the test bucket; the existing private
release profile does not grant access automatically.

```sh
python3 Tools/Release/rehearsal.py upload --run example-ab --slot A --confirm
python3 Tools/Release/rehearsal.py upload --run example-ab --slot B --confirm
python3 Tools/Release/rehearsal.py seed --run example-ab --confirm
```

Download/install A into an explicitly selected writable test location, preserving the
existing installed App and user data. These Apps share the production preferences,
configuration: back up the relevant data and record updater preference
values before enabling automatic checking/downloads for the test. Run only one main
App at a time. Seed exposes an empty feed; verify A's installed identity, then advertise B:

```sh
python3 Tools/Release/rehearsal.py advertise --run example-ab --confirm
python3 Tools/Release/rehearsal.py status --run example-ab
```

Observe automatic discovery/download, use normal Quit from Settings, and wait for the
old process to exit and the installed build to change before launching B. Verify the
live main/helper versions and normal Quit again after updating.
A manual Check for Updates verifies the interactive path only; it does not
prove background scheduling. Retain installed binary hashes/versions, actual Sparkle
logs, observations and configuration/permission continuity separately. Restore
the original App and updater preferences after testing; do not restore configuration
by overwriting changes made during the session. Test builds do not switch themselves
to the production feed. Production updates for a retained rehearsal installation must
use a higher build or an explicit reinstall. Successful rehearsal is updater evidence,
not full product acceptance or permission to promote a production channel.

Spira uses the dedicated Sparkle Keychain account `tw.com.prizm.spira`; the release
configuration contains its public key, and `generate_appcast` explicitly uses that
account. Re-running lookup does not rotate or overwrite the existing key:

```sh
.build/release-tools/Sparkle-2.10.0/bin/generate_keys --account tw.com.prizm.spira -p
```

Create a key with the same command without `-p` only when that account has no existing
key. Private-key export/backup belongs in approved secure storage outside the repo;
never paste it into chat or commit it.

For Developer ID, use Xcode Settings → Apple Accounts → the intended team → Manage
Certificates → + → Developer ID Application. Preserve the existing Apple Development
certificate. Verify the new installed identity with `security find-identity -v -p
codesigning` and copy its exact name into `developerID` only after it is available.
Account Holder authority may be required; do not use Apple Distribution as a substitute.
Keep daily Apple Development signing separate from distribution signing.
The release adapter requires the configured
Team ID to match the Developer ID certificate before starting an archive; notarization
credentials must authorize that distribution team too.

Create a notarization profile in your own interactive terminal, using your Apple Account
and its app-specific password (or an appropriate authorized API key). The password is
entered through the tool's prompt, not in shell arguments or the repository:

```sh
xcrun notarytool store-credentials "$NOTARY_PROFILE" --team-id "$DISTRIBUTION_TEAM_ID"
```

The tool prompts for missing authentication fields and validates before saving. Set
`notaryProfile` to the chosen `NOTARY_PROFILE` name only after success. Do not reuse another product/team's
ASC credentials merely because they are present on this Mac.

Wrangler OAuth authorizes bucket management; it is separate from the release CLI's
AWS S3 profile. If R2 API code `10042` reports that the account has not enabled R2,
the account owner must complete R2 activation/billing/terms in the Dashboard first.
Create a private candidate bucket and leave both `r2.dev` and custom-domain
public access disabled. Create an R2 Object Read & Write token scoped to that bucket,
then enter the S3 access key and secret locally:

```sh
aws configure --profile "$PRIVATE_R2_PROFILE"
```

Use region `auto` and JSON output. Keep the existing AWS default profile intact. Put
only account ID, bucket name, access label and profile name in the private target config.
Check actual S3 access and disabled public exposure before calling the target ready.
The configured public target is a separate bucket on
`downloads.prizm.com.tw`. Create a separate Object Read & Write token limited to that
bucket and save it in the public target profile, preserving the private and default profiles.
Profile presence alone does not establish S3 access; run the explicit hosting probe.
The isolated test credential has its own expiry and is not a production credential.

Before public use, keep an encrypted recovery copy of the Developer ID identity and
its private key, notarization credential recovery details, and the existing Sparkle
private key in approved storage outside this repository. Record the responsible owner
and expiry in that secure store. Revoke/replace an expiring R2 token, update only its
named local profile, and re-run the hosting probe before retiring the old token.
Do not rotate the Sparkle key as routine token maintenance: installed Apps trust its
embedded public key, so changing it requires a separately reviewed continuity plan.

Release input/configuration changes invalidate earlier source qualification. Reserve a
new project build number for the next canonical candidate rather than overwriting a
previous candidate's retained state.
