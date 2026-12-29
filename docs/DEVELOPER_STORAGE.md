# Spira development operations and storage

Read [the shared development workflow](devkit-workflow.md) for common Agent routing,
validation, runtime upgrades, storage protections and GUI evidence. `devkit-project.json`
declares Spira's supported operations; `project.yml` owns project structure.

## Validation intents

Use the smallest intent appropriate to the work. The project-owned `validation`
section in `devkit-project.json` owns path-to-check routes and commands.
`testGovernance` owns discovered test responsibilities, modules and resource requirements. The runner uses existing pinned Devkit operations; it does not change
the shared runtime, storage, signing or product configuration.

| Intent | Entry | Scope |
| --- | --- | --- |
| Edit | `./dev check` / `./dev check edit` | Changed-file syntax and relevant static/contract checks; no product compilation or XCTest |
| Handoff | `./dev check handoff` | Edit checks plus relevant App compilation, automatically selected native layers, SDK/CLI/Raycast checks and tool fixtures |
| Qualify | `./dev check qualify` | All static checks, App compilation, complete SDK/CLI/Raycast, tooling and native test suites |
| Release | `./dev check release` | Qualification plus signed Release resource isolation; does not publish |

With no check argument, `./dev check` selects `edit`. Intent entries select scope;
`./dev build mac` compiles the App; `./dev check test-*` executes tests;
`./dev check diagnostic-*` runs an explicit probe. `check docs`,
`check localization` and `check core-boundary` validate static/contract boundaries.
`check release` selects release validation; `check test-release-tools` tests release
orchestration code. Retired names and check/build aliases are removed.

Preview/Canvas remains the daily UI workspace. Handoff compiles affected App changes
and selects native classes through `testGovernance.moduleRoutes` and its transitive
consumer dependencies. Module impact spans all responsibility layers, so gesture changes
also exercise their Integration and Presentation consumers. Layers describe responsibility
and support explicit focused commands; they do not cap module impact. Multiple paths union
their class selections into one XCTest execution, retaining each class's path reasons.
Shared/project inputs and deleted or unclassified native test sources conservatively select
all ordinary classes. Changes to an existing test select its discovered owning classes.
Diagnostics stay explicit.

`Extensions/RaycastCompanion` has its own terminal route. Edit selects its ESLint/
Prettier checks; handoff additionally builds the companion, then typechecks it and
runs its Node CLI-fixture tests. Changes to source, tests, assets, npm manifests/lock
and lint/TypeScript configuration stay in this route rather than selecting native
App or Foundation SDK tests. The build precedes typechecking because it generates
`raycast-env.d.ts`. Qualify/release include these checks, but Raycast installation,
live metadata lint and publishing remain explicit. Prepare dependencies with
`npm ci` in the companion directory; checks never install dependencies implicitly.
See [Raycast setup and acceptance](reference/RAYCAST_COMPANION.md#checks).

The Canvas boundary gate also audits generated App/helper target source membership and
package products. After changing `project.yml`, regenerate the project before checking;
ordinary builds must not broaden helper capabilities to resolve a missing symbol.

`./dev check test-cli-bundled` tests the actual signed Debug App executable after a Mac build,
using temporary App copies and command-entry directories. It never installs into the user’s
PATH directory or changes the installed App. CLI/project build changes select this check
after compilation; it covers packaging, resources, command ownership, moves and collisions.

`check docs` audits the root README/AGENTS guides and Markdown under `docs/`,
`Tools/`, `Assets/` and `.agents/skills/`, including new untracked source documents.
It also checks documented `./dev` check/build names against `devkit-project.json`,
intent options (`--path`/`--plan`), leaf options (`--reuse`) and shared verb/subcommand
names. Inline code and shell fences are checked without executing commands; wildcard
operation families must match a declared entry. Describe unsupported commands in
prose rather than presenting them as runnable code. This checks entrypoint validity,
not shell execution, file existence in command arguments or runtime prerequisites.
Manifest changes also select documentation checks, so removing or renaming an
operation catches stale examples even when no Markdown changed.
Generated build/cache/dependency directories and external directory symlinks are
excluded. Markdown changes select documentation checks rather than product builds;
link checks validate local files/anchors without fetching remote URLs or verifying
behavior, rendered appearance or the correctness of prose.

`check test-native` discovers all ordinary classes across `SpiraTests`, `SpiraCoreTests`,
`SpiraSDKContractTests` and `SpiraFrontendTests`; explicit Diagnostics are excluded. New classes require
validated ownership/resource metadata before execution. Qualify/release use
one complete native execution instead of also repeating the handoff selections.
Focused layer commands discover XCTest classes from source directories; there is no
parallel class registry to maintain.

Inspect selection without executing it, or explain one path:

```sh
./dev check handoff --plan
./dev check handoff --plan --path Spira/UI/Settings/SettingsWorkspacePreviews.swift
```

Edit/handoff default to staged, unstaged and untracked changes, including deleted
paths. Unknown paths fail and require an owning route. Repeat `--path` to explicitly
select files for execution or `--plan`; these results cover only the selected paths,
not repository qualification. `--plan` prints the same selection without executing
checks or creating validation evidence. Intent options reject `--reuse` and unknown
flags; leaf operations keep their existing Devkit options. Qualify/release always
select the complete automated suite, even on a clean tree. Commands run sequentially, shared nodes execute once,
and the first failure stops the run. A clean edit/handoff run fails with no selected
checks rather than reporting a test pass. Qualification parses all tracked source
inputs, while edit/handoff parse only the selected files.
Run aggregates fresh, without `--reuse`; reuse is intended for individual leaf
operations, whose input sets do not depend on the current Git change selection.

Window-opening probes, profile-store contention, standalone
screenshots and real AX/hardware acceptance remain explicit diagnostics rather than
automatic gates. Ordinary native tests use the adopted shared operation-lifecycle workspace,
pinned independently by `devkit-lifecycle-lock.json` and loaded through
`Tools/Development/lifecycle_runtime.py`. The UI runtime embeds the same shared lifecycle source. Its declared session adapter
`Tools/Development/session_runtime.py` exposes Runner resource sessions without loading a
capture manifest; desktop tests and captures use the same existing desktop lease.
The outer check owns it through compiler execution, xcresult parsing, inventory validation
and result projection. Direct native-script execution owns its own workspace; a nested
native producer joins its parent's workspace and never deletes it. Compiler output remains
in the guarded Mac profile, separate from temporary results.

Successful native runs remove raw logs, test trees and xcresult bundles after consumption.
Failed, timed-out and cancelled runs keep partial results in system TMP for 24 hours; the
next owned native operation removes expired, unlocked workspaces for the same canonical
project. The OS may remove TMP earlier. There is no background cleanup service. Cancellation
forwards through the owning process chain; it cannot report a successful test.
Native runner/worker completion records acknowledge process cleanup after the owned Xcode
groups have exited and final phase measurements are written. The native check allows the
runner time to finish that acknowledgement before escalation. If cleanup cannot be verified,
`nativeCleanup` is `needsAttention`: raw TMP is preserved even when saving was requested,
and automatic expiry collection is blocked pending review. It never reports a completed save
while a native worker may still be writing.

Set `DEVKIT_SAVE_RESULTS` to a new absolute directory when raw native evidence must survive:

```sh
DEVKIT_SAVE_RESULTS=/absolute/new/native-results ./dev check test-native-logic
DEVKIT_SAVE_RESULTS=/absolute/new/handoff-native ./dev check handoff --path Spira/Domain/Support/SpiraInstancePolicy.swift
```

This saves the native workspace on success, failure or cancellation. Existing destinations
are never overwritten. Saving verifies the file manifest and publishes a completed custody
receipt before retiring raw results. A failed copy, verification or receipt publication fails
the operation and places a recovery hold on the originals; expiry collection cannot remove them.
The result reports the recovery workspace. Save only adopted release/incident/debug evidence.
Execution outcome, process quiescence, custody and per-output retirement are recorded separately.
Only the outer owner retires outputs, while holding the exclusive consumer lease and checking
path identity. Child participants cannot retire their parent, and dedicated external outputs
cannot enroll existing data or consume shared compiler/dependency caches.

Recovery uses the adopted lifecycle loader's `resume` command with `--project` and `--workspace`.
Use `--destination` to retry saving or `--summary` to commit a repaired result envelope; resolve
the owning `recovery`/`custody` holds explicitly with repeated `--release` arguments. Unknown
cleanup requires fresh process-stop evidence before `--stopped` and release of the `cleanup`
hold. Recovery rechecks custody and path identity and never reruns the tests. Interrupted
retirement resumes only the same operation's remaining outputs. Direct native-script execution
also commits compact results before retiring raw output; the immutable custody snapshot stays
beside the normal result envelope under `.build/check-results/`.
Standalone screenshots use their own human-viewing policy over the same lifecycle: successful
captures remain in TMP for 24 hours. Explicit output verifies the selected capture subtree and
commits custody before retirement. Failed delivery holds originals against expiry; `capture-resume`
retries custody without rendering again. Compact capture results live under `.build/ui-capture-results/`.
The UI pin selects the same runtime from the project CLI and global Skill. Specialized diagnostic
roots, previously exported diagnostic evidence, Runner job history and historical `.build` directories retain their owners.

Each leaf operation and aggregate node still retains a schema-1 result envelope under
`.build/check-results/<UUID>/`: operation, responsibility, platform, command, source identity,
selection, timing, exit/status, executed-test count and output log. Native envelopes retain
compact selection, validated inventory, summary and phase measurements in `native`; phase
commands with temporary paths are omitted. `nativeResults` declares deleted, temporary or
saved storage and its available path. Deleted raw results have no durable artifact reference.
Compilation/static/diagnostic counts remain null. Ordinary tests reject missing/zero counts;
native tests additionally require complete validated case inventories and approved skips.
Phase compile/execution timeouts propagate to the outer `timedOut` flag and timeout failure
category, including governance retry/timeout summaries. Native JSON fields are projected
independently: malformed fields appear in `native[].evidenceErrors`, while readable selection,
case and phase data remain available. Malformed native evidence fails validation and retains
raw results; it is not mislabeled as a failure to store the result envelope.

Intent runs retain their plan and node results in `.build/validation/<UUID>/result.json`.
A failed node stops the run and retains the failing node and evidence; an incomplete
run cannot report a pass. Existing specialized diagnostics retain their own artifacts
in addition to the common envelope. Platforms describe where a check executes;
`host` denotes developer-tool checks, not product-platform acceptance.

### Daily editing and handoff

For a working tree owned by one task, the usual sequence is:

```sh
./dev check edit
./dev check handoff --plan
./dev check handoff
```

Edit checks source syntax and relevant contracts/lint; handoff adds affected builds
and automated tests. Inspect the plan before a costly run. In a shared working tree,
use explicit task paths so unrelated changes do not select other tasks' checks:

```sh
./dev check edit --path Tools/Development/validation.py
./dev check handoff --plan --path Tools/Development/validation.py
./dev check handoff --path Tools/Development/validation.py
```

Repeat `--path` for every changed, added or deleted file belonging to the task.
Use the same path arguments for `--plan` and execution; regenerate the preview if
the paths or routing policy change. Without explicit paths, both commands discover
the working tree independently, so intervening edits can change the selection.
Explicit-path validation does not qualify the rest of the working tree. There is no
need to run every focused command after a successful handoff; use focused checks for
iteration or behavior the path selection cannot infer.

| Changed responsibility | Daily work | Handoff selection / additional acceptance |
| --- | --- | --- |
| Native contracts, gesture/domain, Features, persistence or presentation | `./dev check edit`; component previews for UI | App build plus selected native layers; focused layer commands below are optional for iteration |
| Foundation SDK, IO or host-client source / package manifest / schemas | `./dev check edit` | SDK/CLI fixtures plus native consumer build and Contracts/Core/Integration tests |
| SDK tests or CLI implementation | `./dev check edit` | SDK tests and CLI fixtures |
| SymbolsUI source / package configuration | `./dev check edit`; Canvas | Native consumer build and Canvas boundary; package currently has no test target |
| Raycast companion | `./dev check edit` | Lint, local build, TypeScript and Node tests; prepare npm dependencies explicitly |
| Developer tools | `./dev check edit` | Owning Python fixtures; compiler/probe script behavior may also require its focused operation |
| Markdown in the documented audit scope | `./dev check docs` | Link/anchor audit and documentation-checker fixtures; no App build |
| Localization resources or visible copy | `./dev check localization` and localization skill | Localization fixtures, affected native build/tests; source-path selection cannot infer every visible-copy change |
| Real input, AX, memory, standalone preview or capture tools | Relevant focused check / explicit diagnostic | Run the acceptance required by the changed behavior; ordinary handoff does not launch these probes |

`./dev build mac` first runs `./dev check core-boundary`, so native handoff already
checks independent Core compilation and rejects host dependencies. `SpiraCoreTests`
compiles the same restricted interaction/action production graph with its isolated tests.
SDK contract and frontend tests retain their own boundaries; remaining native
collaboration tests use `SpiraTests`. Tools/Trackpad, Tools/WindowProbe and Tools/UIVisual have syntax/related
tooling coverage, but their real execution remains explicit; their routing is not
proof that resource preparation, AX interaction or capture succeeded.

Use `./dev check qualify` only when complete automated qualification is requested.
`./dev check release` adds Release resource isolation. The release CLI's source
checks and candidate qualification have their own documented acceptance in the
[release pipeline](reference/RELEASE_PIPELINE.md); neither intent constitutes
publication or hardware acceptance.

### Test responsibilities

Test responsibility and execution intent are separate: the layer describes what a
test proves, while edit/handoff/qualify describes when its checks run. Native tests
use the following source directories, with compile targets described below:

| Directory | Responsibility | Focused command |
| --- | --- | --- |
| `Contracts` | Native JSON, validators, package resources and event/Action contracts | `./dev check test-native-contracts` |
| `Core` | Deterministic gesture, Profile, selection and execution decisions | `./dev check test-native-core` |
| `Features` | Editor/state/service orchestration with injected dependencies | `./dev check test-native-features` |
| `Integration` | Persistence, import/install, IPC and native adapter collaboration using isolated fixtures | `./dev check test-native-integration` |
| `Presentation` | Layout, projection, motion and rendering lifetime calculations | `./dev check test-native-presentation` |
| `Diagnostics` | Opt-in contention evidence | `diagnostic-profile-store` |

Foundation SDK contract tests stay in `Packages/SpiraExtensionKit/Tests/SpiraExtensionKitTests`
and compile in `SpiraSDKContractTests`, depending only on the contract product.
`check test-sdk` executes all four SwiftPM test targets, including contracts and public author fixtures, so standalone
SDK validation and release preparation remain complete. Intent aggregates invoke the SDK
script with `--io-only`: native checks own contract execution in that aggregate, while
SwiftPM owns IO and host-client execution; the independent public export owns author-fixture execution. SwiftPM also declares the
contract target with only the contract dependency for package-local use.

`./dev check test-sdk-public` additionally exports the allowlisted
author-only source into retained `.build/sdk-public-runs/<UUID>/SDK`, compiles self-contained
tests and the external Swift consumer, scaffolds/validates/packs staged Edge, independent
Dial, volume and Resolve Shuttle, and compares the public API baseline. The generated
packages are retained for comparison against the App-bundled CLI. Its compilers hold the declared SDK scratch lock; native/compiler
operations sharing these profiles must run sequentially. The export has no native source
or host-control client. API baseline regeneration is an explicit reviewed operation, never
part of ordinary checks. Developer-tool, CLI and documentation tests stay beside their owning
tools. Presentation XCTest verifies calculations and lifetimes; use component
`#Preview` and shared Canvas for appearance, and explicit real input/AX probes for
system behavior. Screenshots and synthetic input do not establish hardware feel or
production memory acceptance.

Put a behavior's complete rule coverage in its lowest responsible layer. Higher
layers should check wiring, transaction boundaries and captured snapshots rather
than repeat the same permutations. A test that exercises several modules belongs
to the highest boundary it actually uses; an injected adapter fixture does not
constitute real macOS permission or AX acceptance.

Layer commands produce selection, compiler logs, xcresult and parsed summary in a
unique temporary workspace directory, including `tests.json` and
`inventory.json`. Each selected class must appear with terminal test cases in the
declared target bundle. Source-declared zero-argument XCTest methods must also match
the executed case identities; a partial class cannot pass. Missing/unexpected classes or methods, duplicate case identities, unknown
results and summary/count mismatches fail even if xcodebuild exits successfully.
Unexpected XCTest skips and expected failures fail. A declared unexpired quarantine
may approve one skipped/expected-failure case after its compensating check passes;
the whole native run still requires a positive passed-test count. Remote rehearsal
remains structurally excluded from ordinary selection. Whole-target
runs record the discovered ordinary classes and exclude Diagnostics before
reconciling results. Unknown classes, unclassified source
directories, duplicate class identities and empty/failed results are errors. Use
`python3 Tools/Development/native_tests.py --layer Core --list` to inspect selection
without compiling. Repeat `--layer` to combine affected layers in one run, or use
`--class` for an explicit current class. Diagnostics require their dedicated entries.

`SpiraTests/Core/Isolated` owns independent interaction and action-session rules. This
includes interaction compilation, continuous-control ownership/rollback, Shuttle pacing
with an injected clock, and execution suppression. The existing Core target explicitly
compiles the three injected action-session/policy sources, without their live providers
or App driver; it does not create another target per action family. Configured-runtime
and platform adapter suites use Integration with their real collaborators. Dial rule and
input readiness/permit cases use explicit values in Core; Profile/default fallback and
resolved Dial/visual collaboration stay in Integration, and gesture preference persistence
stays with PreferenceStore. Resource-backed `SpiraConfiguration.demo` and catalog access
cannot be declared deterministic, even when a test does not call Bundle directly. This
classification complements compile isolation; it does not make resource-backed tests pure.
Single-instance, three-contact release and explicit launch-policy tests also use Core.
ProcessInfo reads, preference exposure and the native CGEvent release adapter remain with
App/Integration collaborators. The non-Debug launch probe compiles both the policy source
and the App runtime extension; the policy extraction does not change development-mode gates.
Window geometry presentation checks live in Presentation, separate from Core geometry. Shuttle runtime
rules use explicit Core inputs; editor-to-runtime presentation preservation has its own
Integration check. `check boundaries` validates exact target membership, disallows host
and IO/client target dependencies, rejects boundary import drift and prevents duplicate
extracted tests in `SpiraTests`. PreferenceStore/visibility UserDefaults cases and ConfigurationStore
file/revision cases remain Integration tests with temporary storage; Settings IPC and
import/export keep their service, package and persistence collaborators. Do not admit
storage sources into an effect-free target just because Foundation provides the API.
Core production typechecking rejects configuration, package-loader, IPC-client and live
action-executor types through its negative compile probe.

`./dev check test-native-logic` runs the Core interaction/action rules and SDK contract tests through the
hidden `Spira Logic` scheme, without App/helper or presentation sources. Test-only paths
in those targets select their own class/build graph. Broader native paths retain App/helper
consumer compilation and relevant cross-module tests. Every native run holds one Mac
storage lease across build-for-testing and test-without-building, retaining separate phase
measurements and Build/Tests xcresults. Framework/App tests keep the desktop lease;
the isolated Core, SDK contract and frontend graphs do not require it. Selection within `SpiraTests` still reduces execution
rather than its shared compilation cost. Further target extraction requires measured need.

`SpiraFrontendTests` shares one effect-free boundary across Settings coordination and
Presentation calculations, including canvas/content placement, backdrop geometry and
sampling capability. Pure preference definitions are value dependencies; PreferenceStore
and UserDefaults are excluded. `Features/Settings/Isolated` owns visit/submission and action
edit sequencing with injected callbacks, Raycast option drafts and shortcut-recording
admission. The AppKit recorder/first-responder adapter keeps its own desktop tests.
`Presentation/Isolated` owns workspace/Dial layout,
window interpolation, swipe admission, Trackpad camera fit, calibration and motion math.
The target compiles a reviewed source closure and the SDK contract product, with no
AppKit/SwiftUI/RealityKit, IO/client products, localized resources, service or store sources.
Pure cases moved out of page-host/Trackpad tests execute only here; lifecycle and
configuration/service collaboration remain in `SpiraTests`. The small Boolean assertion
helpers are shared test utilities, not another behavioral test suite. Inspect or run with:

```sh
python3 Tools/Development/native_tests.py --target SpiraFrontendTests --list
python3 Tools/Development/native_tests.py --target SpiraFrontendTests
```

Keep Settings's persisted state, IPC acknowledgements and actual desktop/rendering lifetime
checks with their collaborators. Only admit another test into the frontend graph when its
complete dependency closure fits this resource boundary; do not replace those collaborators
with test-only type stubs. Source membership and import guards reject dependencies outside
the reviewed graph, and test membership guards reject duplicate execution across targets.
Import checks include Swift attributes and declaration-scoped imports. Core/frontend
source checks also reject direct Foundation IO and scheduling inside admitted sources. The daily Spira
scheme and hidden test schemes must include each owning target once and cannot hide a
target or apply a partial test selection. CLI selection and explicit diagnostic exclusions
remain runner-owned and are reconciled against the executed method inventory.

A mixed suite's primary owner follows its actual responsibility. Continuous-action and
haptic drivers, application adapters and editor/persistence scenarios have separate source
ownership where a shared file would misclassify them. Feature commands include moved
collaborators through their existing policy paths rather than a second class registry.

A test target is justified by an independently enforceable dependency/resource boundary,
not by one target per directory or test class. Existing test-file edits in extracted graphs
build their own scheme. Cross-boundary selections execute once through the hidden `Spira Native Tests`
scheme, whose build action includes only the test targets and their dependencies. App/helper
consumer compilation remains the separate handoff build node; complete ordinary discovery reconciles every method in its declared target.

### Test governance and classification

Review a test along three independent dimensions: responsibility (the layer above),
product module (the behavior owner), and execution requirements (resources and effects).
A feature command may combine layers for one module; it does not define another layer.
Edit/handoff/qualify/release remain execution intents rather than test categories.

`./dev check governance` validates discovered native classes, package/tool suite files
and explicit diagnostics against `testGovernance` in `devkit-project.json`. Each has
one responsibility, primary module owner, execution lane and complete resource profile
(network, UI/framework, clock, stores, subprocesses and exclusive compiler storage).
Unknown/duplicate ownership, stale patterns and undeclared direct effects in deterministic
tests fail. Discovery derives class identities from sources; metadata owns paths and
resources, not another class registry. A static effect scan does not prove transitive purity.

`python3 Tools/Development/governance.py --json` prints the inventory without running tests.
The lanes are deterministic in-process, isolated local integration, desktop/framework
lifecycle, explicit diagnostics and candidate acceptance. Desktop tests remain ordinary
regression checks and are not silently moved out of handoff. Resource profiles are
conservative requirements, not proof of actual runtime isolation or hardware coverage.

Never include secret files in source, inventory or evidence. Process-runner tests live in
Integration; pure destination-motion assertions are separate from desktop window lifetime
and footprint tests. Injected URLProtocol tests declare fixture networking, not external
service acceptance.

Handoff selects owning modules and transitive consumers across responsibility layers.
Existing test-file edits select their discovered class; shared contracts, deleted test
sources and unknown impact retain a visible conservative fallback.
`testGovernance.dependencies` owns producer/consumer impact; per-test `covers` declarations
retain cross-module collaboration such as feedback driven by gesture input.
The plan includes exact classes, compile target, owner/lane/resources and path/dependency
reasons. Feature commands are views of the same path policy, without shell class registries.

For new or changed tests, identify the behavior owner, lowest sufficient layer,
required resources, cleanup and intended evidence in review. Keep temporary files,
preference domains and child processes owned by the fixture; restore shared state and
terminate only owned processes. Inject clocks/schedulers into decision tests where
possible. Actual timer, process and rendering tests may use bounded waits with explicit
completion/timeout and cleanup. Do not replace lifecycle acceptance with fake time.
Keep reusable fixtures scoped to the module or boundary they model; share them only
when consumers use the same contract, without introducing live service startup.

The author changing a behavior maintains its test metadata and impact routes in the same
change. Review the primary module owner, collaboration coverage and actual resource needs;
then run routing/tool fixtures and path-selected handoff. Physical and candidate acceptance
remain assigned to the [Roadmap](ROADMAP.md), with their own observed evidence.

### Budgets and failure governance

`testGovernance.controls` in `devkit-project.json` owns reviewed per-case lane budgets,
phase/check timeouts and quarantine. Current case budgets retain a measured maximum,
allowance, factor and host/toolchain reference. They are provisional engineering limits,
not a production performance or memory claim; review them when the host, scenario or
source boundary changes. Do not increase a budget or repeatedly retry to make an unexplained failure disappear. Diagnose the failure and retain its evidence.

Native checks enable XCTest timeouts without automatic retries or parallel test workers.
The selected lanes determine the maximum XCTest allowance; each terminal case additionally
must fit its own lane budget. Compiler and execution phases have separate deadlines, and
common checks have an overall process-group deadline. Timeout/interruption retains partial
logs and phase status, terminates the owned process group, and cannot report success.
Framework/desktop tests require the invoking user's console/GUI session. Pure logical
checks do not. Existing AX, service and hardware prerequisites remain explicit acceptance.
Fixture assertions and domain harnesses own detached processes, stores and object lifetimes;
a process-group census is not proof that every system resource was released.

`./dev check test-native-logic-fresh` measures the isolated targets with fresh compiler
products under the guarded Mac profile's `GovernanceBaselines/<run UUID>` child. It then
measures another build against those same products and executes tests once. `phases.json`
separates fresh-product compilation, warm-product compilation and test execution, retaining
environment and result bundles. OS/toolchain/package caches may already be warm; this does
not claim a completely cold machine. Ordinary runs label their existing-product state
without inferring that compilation was cached. The external compiler child is reproducible
cache; raw test results follow the temporary workspace policy above. Compact phase
measurements remain available after raw cleanup.

A quarantine entry names one discovered `Class/testMethod()` identity, module `owner`,
`responsible` maintainer, `reason`, `expiresOn` (inclusive UTC date) and registered test
`compensatingCheck`. Stale methods, duplicate entries, expired exceptions, unknown owners,
non-test compensation and whole-target self-compensation fail. Selected quarantines run
fresh compensating checks with separate retained envelopes before native execution; cycles
fail before compilation. An exception does not automatically exclude a test or approve a
normal failure. Only a deliberate matching skip/expected failure may be accepted, with its
record visible in the inventory. Ordinary nonnative checks reject skips/expected failures.

`./dev check governance-trends` explicitly writes `.build/test-governance/trends.json`.
Dated operation groups use the pinned Devkit QA v1 attempt reducer. Spira still owns selection,
native inventory, owners, lanes and release acceptance. Records without a start time appear
in `undated` with their original status and retain native evidence. They never imply retry order.
Historical groups preserve legacy grouping and cannot establish a current performance baseline.
On another host install the commit recorded in `devkit-qa-lock.json` from the corresponding
apple-devkit checkout with `python3 scripts/export_qa.py --commit <commit>` before reading trends.
No adjacent checkout is used at runtime. Restore the adapter and lock together to roll back.
It is an observational report, outside intent validation: stale or damaged local history
must not decide whether an unrelated current change passes. It reads compact native projections from check envelopes and legacy raw evidence without
requiring new raw bundles to survive. It groups native case duration,
selected/executed/skipped/failed counts by owner and lane, retains compile/execution phase
measurements, and groups operation attempts by source fingerprint and selection. Common
results include host, timeout, source identity and failure category. Fingerprints cover
tracked and untracked nonignored inputs in this checkout; these are local observations,
not qualification of another checkout or an external service.

A same-source pass following a failure remains `passed-after-failure`; a later failure
remains `failed`. Every attempt and failure category stays visible for investigation.
The report does not infer that a source edit resolves a failure or turn historical failures
into a permanent validation gate. Historical evidence without these fields remains legacy
evidence, without assigning today's module owners or inferring current health.
Review trends, exceptions and budget changes at release preparation and after routing or
boundary changes. No new scheduled job or CI host is implied by these local checks.

## Focused operations

| Task | Operation |
| --- | --- |
| Mac UI compilation | `./dev build mac` |
| Isolated native gesture Core compilation and host rejection | `./dev check core-boundary` |
| Raycast local build and generated environment types | `./dev build raycast` |
| Raycast CLI-fixture tests | `./dev check test-raycast` |
| Raycast TypeScript checking | `./dev check raycast-types` |
| Raycast ESLint/Prettier checking | `./dev check raycast-lint` |
| SDK IO and host-client tests | `./dev check test-sdk` |
| Independent Core and SDK contract tests | `./dev check test-native-logic` |
| Test compile membership/dependency guard | `./dev check boundaries` |
| Complete ordinary native test targets | `./dev check test-native` |
| Storage integration | `./dev check test-storage` |
| Temporary-file configuration save/read contention probe | `./dev check diagnostic-profile-store` |
| Full signed Release Settings helper integration (opens test windows) | `./dev check diagnostic-settings-helper` |
| Native window geometry, placement, restore and rejection tests | `./dev check test-windows` |
| Explicit real AX test with two owned fixture windows | `./dev check diagnostic-window-ax` |
| Native Settings service, state, readiness and persistence checks | `./dev check test-settings-service` |
| Release resource isolation | `./dev check diagnostic-release-isolation` |
| Localization | `./dev check localization` |
| Documentation links | `./dev check docs` |
| Release orchestration tests | `./dev check test-release-tools` |

## Daily command entrypoints

Use AppRunner for the installed native App: normal Run delegates compilation to the
project's `./dev build mac`, then verifies, installs and launches the product. Use `./dev`
for declared builds and validation; a direct Mac build does not install or launch the App.
The project retains signing, product configuration and permission ownership.

Package authoring uses the separate product CLI, `Tools/Extensions/spira extension`.
It validates sources and produces portable JSON for native import without an offline
repository. Product sources live in the App's configuration. Even CLI help can compile the SPM product through
the SDK scratch guard, so serialize wrapper calls with other SDK compilation.
See [CLI responsibilities and the CalDays workflow](reference/EXTENSION_CLI.md#command-responsibilities)
for the delivery steps, command groups and public/internal boundary.

## Shared compiler execution

`Tools/Development/compiler_runtime.py` loads `apple_compile.py` from the existing adopted
Apple execution bundle. It introduces no compiler-specific pin or sibling checkout dependency.
Spira retains command recipes, scheme/configuration, test selection, expected outputs, manual
Apple Development signing and semantic acceptance. The shared capability owns bounded process
execution, cancellation and output capture; syntax and compiler success remain separate facts.

Syntax checks parse only selected files. Core-boundary still performs its real positive and
negative compiler probes under the SDK guard. Mac builds and native build-for-testing use the
Mac guard. SwiftPM build, bin-path lookup and SDK tests use the SDK guard. CLI execution is
outside that guard. Compiler-native incremental builds remain Xcode/SwiftPM responsibilities.
Native test compilation and execution retain one owning storage lease; failed compilation
cannot enter test-without-building. Actual inventory and minimum-count checks remain in Spira.

Preview recipes retain the isolated Settings/Edge/Ring graphs. The owner resolves and locks
`preview` through the same portable storage authority before compilation or reuse. Its `sdk`,
`apps`, `apps-batch` and `ModuleCache` children contain only reproducible compiler outputs.
Configured missing volumes fail before compiler execution, without local fallback. Xcode Canvas
uses its separate GUI base and is not intercepted by this CLI pipeline.

The shared freshness mechanism reads the product's existing `ui-visual.json` source inputs,
toolchain and output bytes. Missing/stale/incomplete builds require an explicit build. Captures
keep their own readiness and storage policy. The existing Runner owner-build v1 boundary still
receives exactly the built product before its compiler lock is released; install/launch are
separate operations. Build-only never installs; installed-only launch never compiles.

The execution bundle's dependency graph loads only the requested capability. Compiler code uses
`execution_core` and `apple_products`; resource sessions additionally use `resource_claims` and
the existing lifecycle module. Neither depends on Runner orchestration. Preview's project owner
keeps its cache guard and evidence location, while the shared finalizer records execution/cleanup
and delegates saving and retirement to the lifecycle owner.

`ui-visual.json.buildInputs` owns separate Settings, Edge, Ring and SDK compiler inputs, with
shared dependencies declared once. These declarations also supply the actual Swift compiler source
arguments, so source membership and reuse do not maintain parallel lists. `sourceInputs` remains the broader capture provenance scope;
it is not a compile-reuse key. Preview SDK reuse verifies the required modules/libraries before
an explicit Preview build; it compiles only ExtensionKit and ExtensionIO. Unused historical
HostClient outputs are preserved and do not enter the reuse key. Capture reuse still never
implicitly builds. The Preview cache guard covers rendering because the producer reads the
same linked products; shortening that guard would require a separate immutable product handoff.

## Xcode schemes

`project.yml` owns five shared schemes. `Spira` is the everyday Debug Run/test scheme
and the Release archive/build entrypoint.
Xcode may also list automatic package/target schemes; those are library or tool build
entries, not additional shared App modes. The existing instance handoff stops the
previous input owner before starting another.

`spira-devkit.json` declares `apple.runnerInstall.Spira`: Apple Runner installs normal
Mac Run/restart requests at `/Applications/Spira.app`, keeping the same bundle identity
and manual signing requirement. Build-only leaves that installed copy untouched. Compiler
products stay in the resolved external Mac profile; installation does not move DerivedData.
Runner verifies the built, staged and existing bundles, normally terminates the installed
main App (which closes its Settings helper), then replaces the whole bundle. A failed swap
restores the old bundle. One previous installed bundle is retained per destination under
Apple Runner's `managed-installs` support directory; repeated installs replace only that
owned backup. Task histories contain logs/results, not one App copy per build.

Source changes to the shared Runner worker belong in apple-devkit and are
adopted through a committed digest-pinned export, never a sibling runtime dependency.

Daily execution uses `/Applications/Spira.app`. With Apple Runner CLI 2,
use Build and Run once to record the installed Debug configuration and executable
fingerprint. Then use Launch / Switch Preset (Command-R)
to restart that same installation without compilation, Xcode queries or reinstallation.
Build and Run (Shift-Command-R) updates the installed program after source changes.
A missing, externally replaced or different-configuration App requires that explicit
update; launch never silently compiles.
Native Mac schemes use the local host without an Xcode destination query.
Other schemes also switch using local metadata and saved device selections without
automatically querying Xcode. Use Search Devices to discover a new destination;
this explicit search has a 20-second timeout, remains cancellable and does not block
building for an already selected device. Switching projects or starting a build
cancels that search and its child processes. Metadata invalidates when the project,
Scheme, package-lock, install declaration, scheme management or pinned worker changes.
Saved destinations are prior selections; the actual build verifies availability.

Xcode's normal Run still launches its own GUI build product. For the daily installed
App, launch through Runner and use Xcode's Debug → Attach to Process when a debugger
is needed. Canvas remains the UI iteration workspace. Do not redirect compiler output
into `/Applications` or change the manual signing/bundle identity to unify these paths.

Use the standalone Apple Runner CLI 2 for terminal and Agent requests. The optional
GUI calls the same executable and shares its saved presets.

```sh
apple-runner projects
apple-runner preset list Spira
apple-runner build . --scheme Spira --mac --wait
apple-runner run Spira --mac --preset '授權模擬' --restart --wait
apple-runner launch Spira --mac --preset '授權模擬' --restart --wait
apple-runner status --json
apple-runner history --json
apple-runner logs JOB_ID
apple-runner cancel JOB_ID
```

Use `apple-runner doctor` to identify the CLI and execution runtime. The preset
examples assume a registered project and saved preset. Omit the preset for the
saved selection. The build example runs from this checkout without installation.
Use `--wait` to propagate the job result and `--json` for machine-readable output.

Runner owns daily execution, installation and task history.
`spira-devkit.json` declares `apple.runnerBuild.Spira.macOS` so ordinary
Runner builds invoke the existing `./dev build mac`, including its core-boundary
preflight, check-result recording and `mac` storage guard. The owner accepts Debug
and Release configurations; a failed owner operation fails the Runner job without
falling back to a second compiler path. CLI and GUI share this delegation.

`Tools/Development/build_mac.sh` is the entrypoint; its guarded compiler helper
`build_mac.py` also handles an optional private `APPLE_RUNNER_BUILD_REQUEST`.
Before releasing the compiler lock, it copies the App into the job's artifact
directory and writes a token-bound `product.json` with configuration, product
fingerprint and public launch expansion settings. Runner verifies this handoff,
then uses its existing signed-bundle installer and LaunchServices launcher.
Ordinary `./dev build mac` compiles Debug only and does not install or launch.
No Runner storage guard wraps the owner operation, avoiding a nested lock.
Installed `launch` still bypasses compilation and uses `/Applications/Spira.app`.
StoreKit Run retains the separate background Xcode route described above.

A daily build does not substitute for `./dev check handoff` and its selected checks.
SDK authoring continues through `Tools/Extensions/spira`; it is a separate
product-facing CLI.

The daily Scheme menu shows only `Spira`. `project.yml` declares its first position
and hides the shared validation schemes through XcodeGen's scheme management.
Run `xcodegen generate` after changing target membership or scheme declarations.
A running Xcode process alone does not require closing projects. Coordinate only
when the same project has known unsaved project/scheme edits or an active build;
wait for that build and preserve those edits before regeneration. Reload/reopen
the affected project afterward only if Xcode has not picked up the changes. XcodeGen's
`postGenCommand` runs `Tools/Development/configure_schemes.py` to apply the
same daily menu to the current user's ignored project/package preferences, suppress
automatic native-target schemes, and remove retired validation/licensing scheme records. It
preserves other preferences and custom scheme entries. No per-user file is committed.
Use Product → Scheme → Manage Schemes to show an SDK, CLI or validation scheme when
needed; hidden shared schemes remain available to `xcodebuild` and the declared checks.

`Spira Settings Integration` validates the complete Settings composition through the
production private socket, including preference/update mirrors, subscriptions, the
renderer viewport/four-corner projection and rejection of saves after owner loss.
Its dedicated host/helper are validation executables, not alternate App launch modes.

Daily UI work stays in component previews and the Settings Canvas. Debug/Release App
builds share the production update defaults from `release/distribution/update-settings.json`;
regenerate after changing them. Preview/test hosts suppress updater startup. Installing
a local build does not create an update-disabled product; accepting a newer stable
update replaces it with the published artifact. The Mac build preserves
Spira's manual Apple Development signing identity and bundle ID; it does not launch the
app. Input Monitoring/Accessibility grants, user configuration and live gesture behavior
remain product responsibilities.

`spira-devkit.json` declares the Mac DerivedData, SDK scratch and dedicated Preview profiles. The product CLI
`Tools/Extensions/spira` shares SDK scratch with package tests, preserving product arguments.
Xcode's bundled-package build gate runs `Tools/Extensions/validate_bundled.sh` through
that same product CLI and SDK scratch profile. It validates the committed JSON sources
before compiling the app. Run SDK compilation/tests, the Mac build and native tests sequentially;
their SDK phase uses the same guarded cache and reports `BUILD_BUSY` for a concurrent writer.
`Tools/Development/runtime.py` is the shared loader; the adjacent shell scripts own compiler
arguments. SDK APIs and source remain project-owned.

Xcode uses a separate `apple/spira/gui` base under the host data root. Reopen the workspace
after per-user configuration. Successful path resolution is not live Canvas verification.

Legacy `.build/DerivedData`, package-local `.build`, historical feature validation directories
and global Xcode caches remain pending an ownership/activity review. Optional RingPreview
and SettingsPreview compilers use the declared `preview` profile for App, SDK and module-cache
outputs; old local Preview caches remain untouched. Historical captures remain evidence; new
captures follow the temporary/explicit-output lifecycle above. Both tools remain explicit
operations rather than everyday prerequisites. Consult their READMEs for execution modes.

## Trigger latency diagnostics

`./dev check diagnostic-latency` compiles an optimized driver using the production
Engine, ActionExecutor, completion ordering and continuous driver, then writes unique
retained evidence under `.build/latency-runs/<UUID>/`. It uses authored frames and inert
providers; it does not start production input, edit preferences or change permissions.
Each discrete route (Edge Tap, Edge Stage, Dial) has 20 marked warm-up attempts followed
by 200 samples. Continuous probes exercise volume/brightness pacing against an inert
value provider, including read/write and rollback observations. Run larger or desktop
experiments explicitly:

```sh
python3 Tools/Latency/run.py --count 1000
python3 Tools/Latency/run.py --desktop --count 200
python3 Tools/Latency/report.py /absolute/run/trace.json --output /absolute/report
```

Desktop mode acquires the shared desktop session lease, then opens one owned fixture and sends correlated keyboard events only while
that fixture is foreground. It requires existing Accessibility access; failed readiness,
focus or permission is a failed probe, never a reason to change grants. Fixture state
mutation is observed separately from submitted requests. It does not establish actual
screen presentation or native window AX timing; the separate window AX probe owns that
acceptance. The receiver is always stopped by the runner. Physical touch and third-party
App/real volume/brightness performance remain manual acceptance.

To inspect the actual App path, explicitly launch the normal input owner with an absolute
`SPIRA_LATENCY_DIR` environment value. Capture is disabled otherwise. The recorder writes
`<directory>/<run-id>/trace.json` every two seconds from a utility queue. A run is bounded
(default 131,072 events; `SPIRA_LATENCY_CAPACITY` permits 1,024–2,000,000), counts overflow,
and never reads command text or records raw touch coordinates, window titles or device IDs.
Stop at a complete exported snapshot; abrupt process termination may lose the final two
seconds. Start a fresh run after sleep/wake or input-owner restart. Gesture time remains
independent of diagnostic time. Queue events use source-frame IDs and Engine events add
contact IDs; terminal frames correlate with their ActionContext and adapter receipts.

Reports include `trace.json`, `summary.json`, `report.html`, manifest/build identities and
collector microbenchmark evidence. The HTML supports route filtering and per-sample
waterfalls, with the slowest samples first. Stage percentages use adjacent causal
checkpoints within each sample; parallel animation/presentation is excluded from action
cost. p99 is omitted below 1,000 samples. Coalesced/no-op updates, cancellations and unknown
effects remain distinct from successful writes. The collector microbenchmark measures
recorder call cost only, not whole-App observer effect. Synthetic timings bypass hardware
and the production controller's input queues and do not establish physical acceptance.
Cross-process fixture times use system uptime on the same host and must stay in one awake
epoch. Receiver state can change before the sender returns from its final event post;
no observer acknowledgment blocks production execution.

These diagnostic outputs are retained local evidence, not product resources or a committed
task report. Remove only explicitly abandoned run directories after checking ownership.

## Heap ownership and configuration diagnostics

For a live Settings ownership investigation, identify one exact App PID and retain
its launch time, build identity and observed UI actions. Do not combine same-name
processes or interpret a reopened window as a closed-window checkpoint. Capture
memory graphs before closing and after the chosen cooldown; inspect their saved
snapshots instead of repeatedly reading a changing live process:

```sh
leaks --outputGraph=/absolute/evidence/open.memgraph --noContent PID
heap -sortBySize /absolute/evidence/open.memgraph > /absolute/evidence/open-heap.txt
vmmap -summary /absolute/evidence/open.memgraph > /absolute/evidence/open-vmmap.txt
leaks --referenceTree=SettingsFeatureModel /absolute/evidence/open.memgraph
python3 Tools/SettingsIsolation/inspect_heap.py --opened /absolute/evidence/open-heap.txt \
  --closed /absolute/evidence/closed-10s-heap.txt /absolute/evidence/closed-60s-heap.txt
```

The inspector requires complete heap tables with balanced allocation counts/bytes,
one process lifetime, and actual Settings/3D instances in the open snapshot. It
rejects remaining instances after close and excludes generic key-path/type metadata
from object counts. This establishes absence of the named object types at the saved
checkpoints; it does not prove absence of all leaks or attribute GPU backing bytes.
Retain the graphs, reference trees and UI observations beside the inspection result.
Reachable framework resources can remain even when `leaks` reports zero leaks.

`./dev check diagnostic-profile-store` runs an opt-in unhosted XCTest probe against temporary
configuration files. It retains 200 actual writes, 5,000 concurrent snapshots,
overlapping-reader timings and current-test-process footprint in a unique
`.build/profile-store-runs/<UUID>` directory. It checks persisted state against the
published snapshot and writes a final run status. This probe uses the ordinary Debug native test host. It does not
modify the user's configuration or establish Release App memory/gesture acceptance.

## Full Settings helper integration

`./dev check diagnostic-settings-helper` builds `Spira Settings Integration` in Release with the
same guarded Mac profile and manual Apple Development identity, then launches the
integration host and its embedded validation helper. It opens complete Settings windows.
Before that build, it runs the clean public SDK check and builds the Debug App to obtain
its actual bundled CLI; compilers run sequentially through their declared profiles.
`./dev check test-settings-service` runs unhosted native tests for message buffering,
preference allowlists, configuration validation/read-write, Profile resolution,
import/export, Settings mutations, templates and shortcut editing/testing.
Onboarding and continuous-control sessions run through
their own feature/layer commands. `check test-windows` selects only window geometry,
destination, engine, scheduler, contract and rejection tests; interaction and package
coverage belong to their respective layers. Neither Settings operation starts the production input owner or changes its
configuration, preferences or system permissions.

The Release integration host supplies a fresh temporary configuration, uniquely named
fixture UserDefaults domain and synthetic touch source. The harness copies the signed host product into its local evidence
root before LaunchServices launch; compilation still uses the guarded external profile.
The host shares that temporary store between the production Settings and control services.
A fixture CLI bundle copies the Debug App command/resources and points its owner to the
signed integration executable. It compares all four author starters against the clean SDK,
then exercises terminal cancellation, App/Global application, tuning, selective adoption
and source update/removal. Its control socket is removed after the owned process exits;
no installed App endpoint is used.
The validation helper uses Canvas-style offscreen rendering so desktop occlusion does
not turn its measured renderer off. Production helpers retain normal occlusion pausing.
The helper compiles the same production presentation, launcher and
private socket service. Its automatic driver exists only in `SpiraSettingsValidation`;
production `SpiraSettings` has no integration driver. The fixture host removes its own
preference domain during normal shutdown. Evidence declares these substitutions.

Each `.build/settings-helper-runs/<UUID>` retains signed executable identities/hashes,
logs, heap graphs/tables, vmmap observations, configuration/readback results and synthetic touch observations. The check kills one owned helper before saving, then
runs 20 full-window cycles with revision/invalid-edit rejection, preference/update mirrors,
preview delivery/cancellation, page changes and subscription cancellation. Each ready
checkpoint requires one loaded asset, a nonzero native renderer viewport and four
projected surface corners. It checks launcher
endpoint-directory removal, zero owned subscriptions after close, the same host
lifetime, no Settings/RealityKit engine/driver texture objects in the final host heap,
10/30/60-second cooldown and the provisional 16 MiB growth gate. The first saved cycle
also exercises SVG/package-palette admission, prepare without a write, missing-App Profile
creation on confirmation, App/Global application, stale-review rejection, source update/removal
preservation and selected-part adoption through the authenticated helper session. It also
compares prepared candidates with disk/readback for route replacement, Global capture,
disabled state, trigger-size ownership and selective continuous reset, and rejects stale
Global/concurrently-created Profile reviews. After memory
sampling, the host shows a fixture Dial, starts its real delayed dismissal and immediately
shows a new session. Both actual callbacks must prove new-session retention and eventual
presentation/geometry release. The ring uses only an injected model and fixture preferences;
its graphics are deliberately outside the cold/final Settings memory samples. Finally it stops the
owner with a loaded helper, attempts a real Settings commit after the observed socket
disconnection, requires both a new immediate write and confirmation to fail as unavailable
before dispatch (rather than reporting an unknown submitted result), with no cached or disk change,
and verifies helper termination. Failure retains artifacts;
failed builds retain the adjacent build log. The main App's actual pipeline, real gesture
feel and whole-system graphics caching remain distinct acceptance.

Production builds embed `SpiraSettings.app` under `Contents/Helpers` before main-App
signing. Both targets preserve their explicit bundle identities and the shared manual
Apple Development setting. Verify the complete nested signatures after building; the
website distribution pipeline still owns Developer ID/notarization/update qualification.

## Isolated physical gesture acceptance

The Debug App accepts an explicit `SPIRA_ACCEPTANCE_ROOT` environment variable naming an
existing, canonical, current-user-owned mode-0700 directory whose basename is a UUID.
It uses only that directory's `config.json` and the independent
`SpiraPhysicalAcceptance.<UUID>` preferences domain; its Settings helper receives the same
root. Invalid roots and Release launches with this variable fail closed rather than falling
back to personal storage. This is a development launch boundary, not an import/rebuild mode.
Use freshly authored current fixtures; never seed it from personal settings.

The production recognizer, hardware adapters, input ownership and feedback controllers still
run. The updater startup is suppressed. Existing `SPIRA_SUPPRESS_ACTIONS=1`
can suppress operation execution while checking physical feedback. It does not simulate
physical contacts. Exit the existing input owner before starting the isolated App, and
quit the isolated App before returning to the installed owner. Keep its configuration and
logs in its temporary evidence root and remove only its UUID preference domain during cleanup.
Do not claim physical success until the operator has performed and observed each gesture.

## Native window AX fixture

`check test-windows` also tests the passive destination panel's interrupted animation,
Reduce Motion/display-change snapping and release of panel/view/timer. Its memory
test warms three cycles, displays fullscreen-sized frames and interrupts movement
over 30 cycles, then attaches raw physical-footprint samples as
`destination-panel-memory` in the XCTest result bundle. Object-lifetime assertions
verify release; footprint samples belong to the unhosted test process and do not
measure production or WindowServer/GPU memory. They are observations, not a memory
budget or a zero-growth guarantee.

`./dev check diagnostic-window-ax` compiles the production geometry, public AX transport and
placement/history engine into a standalone developer driver under guarded SDK/Mac
profiles, then opens two windows in a separate owned fixture process. It verifies read-only
destination prediction against fixed and custom geometry placement, observed fullscreen entry/exit
(including three repeated entry/exit cycles),
desktop-baseline restoration from fullscreen, 20 layout/restore cycles,
same-process focus changes and manual-move
ownership. The runner retains `build.log`, `probe.log`, `ax-fixture.json` and
`run-status.txt` under `.build/window-runs/<UUID>`. The JSON includes the actual AX
foreground/window identity and fullscreen reads used by production guards, plus raw
attribute-read errors. Window hashes are diagnostic labels only; production ownership
continues using process lifetime and AX equality. These observations distinguish an
unavailable read from a verified focus change without re-reading after the failure.
The runner limits the owned process group to
30 seconds. It never starts production input, reads user gesture settings or changes
Accessibility grants. An unlocked interactive desktop is required to focus the owned
fixture. Missing access or an unavailable foreground is an explicit failure, not a successful fixture.
The fixture is separate because AX writes to one's own AppKit process bypass cross-process
main-thread dispatch; production rejects a self target. This test does not establish
third-party app, physical gesture, multiple-display, memory or downloaded-update acceptance.

## App icon assets

`Spira/Resources/AppIcon.icon` is the authoritative Icon Composer document compiled
by Xcode for the App and Settings helper. Its name matches
`ASSETCATALOG_COMPILER_APPICON_NAME` in `project.yml`; keep the document and its
referenced SVG layers together. Edit this repository copy with Icon Composer.
Do not maintain another runtime copy or flatten its appearance variants into PNGs.

The private maintainer checkout retains the original Affinity Designer artwork
at `Assets/AppIcon/Source/Spira.afdesign`. It contains a local image path and
is excluded from the initial public snapshot. Keep the original during cleanup.
Preserve the internal SVG filenames when updating the Icon Composer document.
Only the compiled icon belongs in the shipped product. After an icon update, run the
path-selected handoff checks and inspect the built App's icon resources and
bundle icon metadata.

## Distribution artifacts

The [release pipeline](reference/RELEASE_PIPELINE.md) owns publication mechanics.
`Tools/Release/spira-release` uses the existing guarded Mac compiler profile for
archive/export and signature verification. `.build/releases/<candidate-id>/` retains
archives, dSYMs, candidate state, final DMGs and qualification/publication evidence;
`.build/release-tools/` holds the explicitly installed pinned Sparkle distribution.
These outputs are not disposable DerivedData. The release CLI has no automatic cleanup;
retain/backup support and recovery evidence before explicit host cleanup.
Isolated updater rehearsals retain source snapshots, A/B archives, DMGs and observations
under `.build/update-rehearsals/<run>/`, using the same guarded compiler profiles.
Keep any local user-data/preference backups there private; only the verified test DMGs
and test feed belong in the dedicated rehearsal bucket. These runs are non-promotable
and follow the [A/B rehearsal workflow](reference/RELEASE_PIPELINE.md#isolated-ab-update-rehearsal).
Hosting configuration/probe observations are retained under
`.build/release-infrastructure/production/`, separate from canonical candidates.
The `hosting` entrypoint records no App qualification or publication success.
The `pipeline` entrypoint resumes the same candidate store and guarded profiles;
it does not install a runner, create a worktree or publish a channel.
