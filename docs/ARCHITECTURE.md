# Native architecture

Public behavior belongs to [the gesture contract](GESTURE_CONTRACT.md). This document
owns native implementation boundaries. Authors use [the authoring guide](EXTENSION_AUTHORING.md);
UI/tool clients use [the API guide](GESTURE_API.md). Accepted versions and rejection behavior are
defined in [version boundaries](GESTURE_CONTRACT.md#current-versions-and-rejection-policy).

The centered Edge/Dial authoring boundary is implemented. Admission follows the
[current version contract](GESTURE_CONTRACT.md#current-versions-and-rejection-policy):
Edge gestures are centered segmented one-shot commands, continuous system volume, or Resolve shuttle, while Dial continues independently.
Descriptions of brightness, tap and custom trigger execution below document deferred implementation and do
not indicate current availability. See the [current contract](GESTURE_CONTRACT.md#supported-routes)
and [remaining acceptance](ROADMAP.md#source-library-and-application--remaining-acceptance).

## Authoring entrypoints and delivery

這一節先釐清「自訂手勢」從製作到執行的責任分工。描述的是現有架構與待決策邊界，
不新增設定寫入或執行 API、不改套件格式，也不代表 SDK 已發布或完整實機驗收完成。

### 使用者目標與基本概念

使用者的目標是「把需要的操作做成可匯入、可選用的手勢範本」。作者可以是人，也可以是 Agent。
一般作者編輯 JSON，不必撰寫 Swift、研究輸入引擎或建立第三方 UI。
主要入口是安裝 Spira App 後使用內附 CLI，建立、驗證和打包 JSON 套件，再由 App
審查來源與套用。需要整合 Swift 程式庫或修改作者工具時，可另外使用獨立 SDK 原始碼；
該路徑需要受支援的 Xcode／Swift。操作流程與原始碼工具鏈條件由
[SDK 說明](../Packages/SpiraExtensionKit/README.md)維護。

| 名稱 | 在這條流程中的意思 |
| --- | --- |
| 操作 | 一個有明確目的的動作定義，例如設定 Calendar 顯示天數；由 App 的既有執行能力處理 |
| 手勢 | 獨立的 Edge 或 Dial 定義，引用操作；不決定目的 App／位置 |
| 套件 | 有來源識別與版本的交付單位，包含操作、手勢及選配的配置 |
| 配置 | 安排套件內的 Edge／Dial 手勢；單一手勢無須包一層配置 |
| 已套用設定 | 使用者確認後，某個 App／位置自己的設定快照；不是執行時再讀作者資料夾 |

精確的內容／使用識別與依賴見下方
[package-unit architecture](#package-unit-architecture)。此處不另訂欄位或版本規則。

### 五個責任邊界

| 層級 | 負責什麼 | 產出／交接 |
| --- | --- | --- |
| 文件與範例 | 告訴人與 Agent 支援什麼、如何取得工具、製作與確認結果 | 可理解的指南與可重現範例 |
| SDK 定義與驗證 | 提供資料型別、Schema、參照解析、能力限制與診斷 | 可由共同規則檢查的資料；不執行操作 |
| 作者 CLI | 建立起始內容、查詢 Schema／能力、驗證、檢查本機依賴、打包 | 作者資料夾、診斷與可匯入 JSON |
| App 來源與設定 | 審查及儲存來源；讓使用者選擇目的 App／位置、確認 Keep／Replace 並儲存設定 | 來源目錄與獨立的已套用設定，各有原本的儲存 owner |
| App 執行 | 依目前 App、手勢、權限及既有存取政策執行操作並呈現結果 | 真實操作結果與失敗回饋 |

SDK 可以包含程式庫、CLI、Schema 與範例，但作者不必全部使用。
對外的主要入口可以是「自訂手勢」與一條 Agent 指令；Swift 程式庫是程式化製作、
載入與檢查套件的選項。這不需要另外增加工作流程引擎、第三方 UI 執行環境或另一套格式。

### 選用時的來源與目的位置

範本列、內容庫與套用審查從已載入的原生套件目錄取得來源資訊，以完整範本 reference
對應套件，不依顯示名稱猜測來源。畫面顯示套件名稱、作者、版本與唯一 ID；內建／已匯入
標示由 host 來源決定。缺少目錄資料時顯示 provider ID，不偽造來源身分。
Settings 根畫面把同一份唯讀目錄傳給子頁與審查 sheet，不另讀磁碟或建立第二份來源 store。
目的位置確認同時顯示 App 名稱與邊緣；套用仍沿用既有來源驗證、目的設定快照與交易。

### Command-entry installation

`Platform/CLI/CommandEntryInstallation` is compiled into the bundled CLI and native
App/helper. Settings composition injects asynchronous IO into a presentation-only
model; this bounded helper-local capability is separate from configuration control.
General Settings refreshes on entry, explicit recheck and operation completion, with no
installation polling. It installs only `~/.local/bin/spira`, never edits shell profiles,
requests sudo or mutates the signed App. Moving the App can repair only receipt-owned links.

Default discovery checks the manual destination, `/opt/homebrew/bin`, `/usr/local/bin`
and the calling process PATH without executing discovered commands or sourcing a shell.
An installed entry must resolve to the current containing App's `Contents/Helpers/spira`,
with the Spira bundle identifier and executable availability. Another App copy, a foreign
command or a broken link needs attention. A manual-destination conflict stays visible.
A matching installed Cask binary in `Caskroom/spira/.metadata/INSTALL_RECEIPT.json`
identifies Homebrew ownership; directory location alone does not. Unsupported/missing
Homebrew metadata falls back to external ownership. Both external forms remain read-only,
even if another Spira receipt exists. No Homebrew distribution is published by this feature.

Manual writes use `.spira-cli.json` ownership records and a short nonblocking directory
lock. Conflicting files, unreceipted links and corrupt/symlink receipts are never replaced.
CLI `--directory` confines inspection and mutation to that directory; default install
reuses an already valid discovered external entry without creating a duplicate. External
removal/repair belongs to its installer. CLI JSON adds `installationState`, `manager` and
`canInstall` alongside existing fields; `effectiveOnPATH` refers only to the CLI caller's
process. Settings reports entry installation separately from terminal usability and offers
a PATH command to copy for the default manual destination; it never infers a terminal's PATH.

### App 交接入口

App 內附 CLI 的 `app open`／`app review` 透過 Launch Services 指向包含它的 App；
若另一份 Spira 正在執行，先報錯，不自動替換輸入 owner。匯入檔在 CLI 端先驗證，
App 的 `spira-author` URL 入口再轉交既有 Settings helper，由原本的 loader 與來源審查處理。
冷啟動與 onboarding 期間保留請求；已有編輯／審查時顯示錯誤，不取代草稿。
CLI 的 `requested` 只表示送出成功，UI 是否已審查、來源是否已儲存與設定是否套用仍是不同證據。
取消不寫入設定；這個 Launch Services 入口不承載配置寫入。Agent 配置使用下節的
獨立、明確啟用服務，仍沿用既有儲存管線。

### 一條主要製作管線

```text
需求 → 文件／範例 → 編輯作者資料夾
     → validate → check-local（含本機指令時）→ pack
     → App 匯入：審查並儲存來源
     → 選用：選擇 App／位置與範本，確認設定變更
     → 實體手勢 → App 執行 → 觀察目標程式效果
```

- `validate` 檢查格式、參照與支援的能力；`check-local` 檢查所宣告的本機依賴。
  兩者都不執行套件宣告的指令，也不證明外部效果。
- `pack` 產生交付檔。作者 CLI 不維護離線 repository；加入內容庫與套用由 App host 處理。
- 匯入只儲存經審查的來源，不更動目前手勢。選用與整套 App 配置套用沿用各自的原生確認流程。
- 已套用設定交給現有原生執行管線；作者 CLI、作者資料夾及網站不成為手勢執行依賴。
- 更新／移除來源與既有設定的關係由
  [來源生命週期](GESTURE_CONTRACT.md#author-package-sources-and-usage)維護。

每個階段都要有自己的證據：能編譯 SDK、資料檢查成功、來源已儲存、設定已套用、
手勢已觸發、目標程式效果符合預期，不能互相代替。CalDays 的 `defaults` 程序完成，
也不能單獨證明 Calendar 畫面已刷新或 Split View 保持正常。

### CLI 與交付的現況

目前公開作者原始套件提供版本／能力查詢及 `spira extension`；開發 checkout 額外提供內部
`config`／`gesture` 工具；App 內附 CLI 可在既有授權下直接完成設定交易。
同一份原始碼有多種編譯入口，不代表要把所有指令都公開，也不必立即拆成多個執行檔。
指令行為由 [CLI 參考](reference/EXTENSION_CLI.md#command-responsibilities)維護。

獨立 SwiftPM 原始套件包含作者 CLI、Schema、範例與自含測試；一般作者以 App 內附工具為主要入口。
已選定的交付方向是隨 App 附帶作者 CLI，與 App 一起簽署及更新；獨立 SDK 原始套件保留。
App 建置已包含作者 CLI、Schema 與授權檔，提供使用者目錄的命令入口安裝／查詢／移除。
入口以指向 App 的連結跟隨同路徑更新，搬移後需明確修復；不改 shell 設定或覆寫其他工具。
本機已驗證 CLI 冷啟動／已執行 App 的來源審查、重複請求保留原審查與取消不寫入設定。
正式下載候選的 Developer ID／公證／安裝更新與首次設定中的交接仍需獨立驗收。網站提供閱讀指南，並從同一份網站 MDX 產生 Markdown／Agent 索引。
網站建置不讀原生 checkout；文件依明確審閱的來源快照更新。
公開原始套件的範圍由[匯出白名單](../Tools/Extensions/public_sdk.json)及
[SDK 說明](../Packages/SpiraExtensionKit/README.md#source-and-examples)維護。

### 待決策與最小維護責任

1. **命令入口與交付細節**：已選定隨 App 附帶免 Xcode 的作者 CLI；仍需決定 PATH 安裝位置、
   更新／移除行為，以及由既有發行管線負責的簽署／版本資訊。完成前不宣告可用的安裝指令。
2. **來源辨識**：同名範本如何讓使用者辨認套件來源，並確認即將套用的內容？
   使用既有 package／template 識別，不增加另一組以顯示名稱推斷來源的規則。
3. **正式支援範圍**：實機驗收與最低系統確認完成後，哪些能力納入首個公開版本？
   實作完成、驗收完成與公開發布是不同狀態。

這階段維持四個既有 owner 就足夠：Schema／驗證器管格式，Gesture contract 管行為與版本政策，
本文件管責任分工，Roadmap 管未完成驗收與交付決策。作者指南與網站解釋用法，
不複製另一套規格或建立額外審批流程。後續工作順序見
[SDK 交付與剩餘驗收](ROADMAP.md#2-deliver-the-sdk-to-external-developers--remaining-acceptance)。

## Configuration control CLI

The App-bundled CLI exposes local configuration through a dedicated App-lifetime service in
ordinary Debug and Release builds. The standalone MIT author SDK remains author-only;
its export allowlist excludes `ControlProtocol`, `SpiraControlClient` and native services.
The file-based development control listener, service and client have been removed; the retired Debug flag cannot start configuration control.
Installed-product acceptance is tracked in [Roadmap](ROADMAP.md#configuration-control-cli--implementation-and-remaining-acceptance);
command usage belongs to [the CLI reference](reference/EXTENSION_CLI.md#configuration-control).
No configuration command executes a desktop Action or synthesizes a contact.

### Responsibilities and coverage

```text
Agent → App-bundled CLI → SpiraControlClient → private local socket
                                                ↓
Settings helper → private Settings IPC → GestureConfigurationCommand
                                                ↓
                 ConfigurationPlanner → immutable candidate + diff
                                                ↓
                 ConfigurationEngine → ConfigurationStore.commit(previous:)
```

`ControlOperationRegistry` owns the operation inventory, allowed/required fields and generated
JSON Schema. `ControlCommandRegistry` owns read/write command discovery. The CLI parses
arguments and forwards typed operations; convenience mutation commands create the same
plan as a multi-operation input. The host does not accept arbitrary JSON Pointer writes
or expose the Settings request enum. `ControlValue` is a bounded JSON transport value, not
an alternative configuration model. Unknown fields/types/operations fail validation;
SDK and native decoders still own their nested data constraints.

| Surface | Configuration owner and rule |
| --- | --- |
| Authoring | Existing SDK models/validators/IO and `extension` commands retain complete JSON authoring, icons/localizations, dependency inspection and packing |
| Native catalog | `NativeContentCatalog(configuration:sources:locale:hostVersion:)` assembles the same saved source entries as Settings; immutable delivery offers require explicit acquisition |
| Profiles | `ProfileConfigurationMutation` is shared by Settings and CLI; Global is protected from CLI removal/disable; App creation rejects an existing bundle identity |
| Sources and uses | `PackageSourceLifecycle` validates source identity and version. Import and update store sources. Removal preserves applied settings and their descriptive origins. |
| Gestures and configurations | `GestureSourceEdits` and `PackageConfigurationPlanner` share typed source materialization, source pins and destination checks; configurations carry per-part Keep/Replace choices |
| Operation placement | `ActionPlacement` and package-operation attribution allocate/isolate local Actions in the same transaction; no orphan draft is published |
| Custom gestures | Explicit customize, structural replacement, Stage/Tap/shuttle/scalar assignment, trigger/tuning, mapping and presentation use the native admission and mutation rules |
| Dial | The native Dial mutation/placement rules enforce capacity, legal command capability, inheritance and independent Action ownership; reorder uses observed item IDs |
| Personal presets | `SavedActionPreset` remains a reusable value snapshot; applying instantiates a new local Action through placement |
| Preferences | Public semantic names map to allowlisted `AppPreference` definitions; storage keys, defaults and validation remain owned there; onboarding is not writable through the CLI |
| Backup/recovery | Private export and backup reads return complete configuration; undo/restore/recover generate plans and retain ConfigurationStore's conflict/backup guarantees |

SDK parity means every supported author value can pass through JSON authoring, validation,
packing and native configuration. It does not mean every Swift helper needs a command or
every Action fits every destination. `ActionRegistry` remains authoritative for portable
exposure, routes, setup and completion semantics. Native shell/AppleScript configurations
are not silently added to the portable package allowlist. Structural edits preserve author
locks unless an explicit customization/replacement operation is requested. Direct
operation configuration uses a narrow name/icon/configuration/enabled payload, not the
private stored Action object; provider payloads use their existing native decoder.

### Shared gesture commands and daily CLI

`GestureConfigurationCommand` owns edge parameter, enabled/disabled/inherit, source gesture,
trigger-size/reset, customization, slot binding and affected Action/Profile/package edits.
UI write methods require an explicit Profile ID; view callbacks capture that destination
before scheduling asynchronous work. Selected navigation state is a read/browsing concern,
not a fallback mutation destination. Settings sends these Codable native operations through `SettingsHelperSession.perform`;
`SettingsDocumentModel` adopts the returned authoritative host snapshot after success.
Dial and personal presets use the same typed commands. The raw whole-snapshot Settings
save is removed. Recovery uses a separately admitted
commit mode with a reviewed disk revision.

`ConfigurationEngine` enforces whole-candidate validation, dependency admission,
revision/previous-snapshot checks and ConfigurationStore publication for both routes. The shared pure ConfigurationPlanner returns one immutable candidate, revision and diff.
It owns no socket, grant or persistence. Cross-request Settings reviews retain that exact
candidate in the host; confirmation commits it without rerunning ID allocation.
`InstalledApplicationCatalog` shares cancellable name/bundle discovery, with icon projection
remaining in the helper. Control request handling uses asynchronous completion so scanning
never waits synchronously on the main actor; disconnected/timed-out peers cancel work.

CLI discovery uses the actual parser ownership: root `capabilities.configurationCommands`
combines the daily command set with the generic control registry, excluding batch-only and
protocol-only names. The daily parser yields other registered gesture commands to the
existing control parser. Root `batchOperations` and host operations identify JSON batch
objects; host command discovery explicitly identifies control-protocol requests. No new
transport or mutation path is introduced. Command-specific control help derives flags from
the same aliases and fields used for parsing. The [Agent quickstart](reference/EXTENSION_CLI.md#agent-quickstart)
owns the first-use sequence. Additive discovery metadata retains existing envelope versions.
Discovery describes required CLI identity and value forms separately from operation payloads;
compatibility aliases remain callable but identify their preferred command/operation.
Both CLI facades share selected-Host resolution and JSON file decoding. Read/planning
transport failures cannot imply an uncertain commit; actual write phases remain conservative.
Historical receipt projection preserves the write's commit state and revision. Daily response
profiles distinguish edge results, source application and receipt lookup; see the CLI guide.
Nested static schemas reuse shared Action/gesture definitions; dynamic admission stays in
ConfigurationPlanner.

`NativeGestureCommands` implements summary/list/show/set/enable/disable/inherit and compatible
template discovery. App names must uniquely match or use an exact bundle ID; no alias table.
Daily mutations hide internal preparation/commit IDs. Terminal stdin confirms a diff on
terminal stderr; noninteractive calls apply directly. `--yes` and `--preview` are explicit
interaction options. CLI output envelope 12 is distinct from native control protocol 11;
old commands/protocols have no compatibility aliases. JSON and text render the same native
projection, including editable retained state and actual routing when a Profile is inactive.

### Configuration preparation and commit admission

`ConfigurationPlanner` produces `PreparedConfiguration`: before/candidate values, base
and candidate revisions, changed paths and resolved IDs. Preparation is inert. The
host-only `ConfigurationEngine` owns retained reviews and validates dependencies,
configuration and disk budgets before ConfigurationStore revision and raw-byte disk checks.
Those checks are not cross-process atomic CAS; the supported operating premise is one
host without another tool writing the configuration file. Settings and
Control transports keep separate authorization; a retained handle belongs to its original
transport session. Confirmation writes that candidate without rebuilding its Actions.
A missing, expired, consumed or stale review needs new preparation and confirmation.
The Engine owns the only retained candidate and expiry; Control plan metadata is a wire
projection of that review, not another candidate/diff/expiry store. Preparation has no
write receipt. Losing its response permits fresh preparation, never automatic commit.

`ConfigurationCommitGate` serializes pending cancellation against the start of persistence.
Cancellation before that transition prevents a write. Once persistence begins, the storage
result is authoritative; later cancellation cannot turn a successful write into a
not-committed response. Settings replies identify the committed revision separately
from the latest mirrored snapshot, so a later update cannot erase a successful receipt. A disconnected caller can lose its response and must reconcile
an authoritative snapshot or available control receipt. This is not a durable request journal. The Engine owns bounded configuration write
results: 256 per owner for 1800 seconds after completion, with capacity reserved before
work and no early eviction. Same ID/input replays its result; changed input conflicts.
Unknown write responses require read-only reconciliation, not automatic resubmission.
Only potentially writing requests retain results; pending preparation retains a review
(16 per owner, 32 total, 600 seconds). Preferences retain their separate existing owner.
Settings IPC 4 exposes read-only `writeResult` with `inProgress`, `committed`,
`notCommitted` or `unavailable`. Control protocol 9 exposes the same Engine outcomes through
its own authorized projection. Queries do not admit work or renew result lifetime. An
unavailable result does not prove no write. A lost Settings reply carries its original
request ID; the document blocks further writes until explicit result query/authoritative
read and manual review. Mirror updates and dismissing an error do not acknowledge it.
No automatic resubmission occurs. A known committed outcome remains known even if a later
snapshot or response projection fails. Preparation retains no result receipt; lost preview
responses require new preparation and confirmation.
The Settings helper has no ConfigurationStore or ConfigurationEngine target membership; Canvas
uses a memory adapter around the same pure planner, not a production storage fallback.

### Installed build identity

`Tools/Development/write_build_identity.py` writes `SpiraBuildIdentity.json` into each App
and helper's resource directory before signing. `InstalledBuildIdentity` reads only the
current bundle; fixtures with no resource report unavailable. Settings requests carry the
helper's own identity and snapshots carry distinct host/helper identities. Control host
metadata uses the running App resource. The CLI decodes its containing App resource via
`BundledCLI.current().app`; a standalone CLI reports unavailable. No running process asks
Git or substitutes public SDK provenance for installed native code.

The declared inputs are regular tracked and nonignored untracked files under `Spira/`,
`Packages/SpiraExtensionKit/Sources/`, `Tools/Development/`, `Tools/Extensions/`,
`Tools/Localization/` and `Tools/Release/`, plus `Packages/SpiraExtensionKit/Package.swift`,
`project.yml`, `release/distribution/update-settings.json`, `devkit-project.json`,
`devkit-lock.json` and `spira-devkit.json`. Python caches/pyc, generated Xcode projects and
schemes, build outputs, docs, tests outside those roots and website files are excluded.
Tracked deletions remain missing records. UTF-8 paths sort bytewise. The SHA256 stream
starts with `SpiraProductInputs/v1` plus NUL, then each record's uint64 big-endian path
length, path bytes, one-byte present marker, uint64 big-endian content length and content.
Missing files have zero content. The dirty flag compares this same path/content set to
HEAD, independently of unrelated scheme edits. The resource also records HEAD revision,
target, marketing version and build. Declared script inputs include Git metadata and the
bounded product roots; the build keeps the existing signing identity and bundle IDs.

`--inspect-bundle PATH` emits the canonical product path, embedded App/helper identities,
raw `executableSHA256`, `runnerFingerprintSHA256` and full-tree `productSHA256`.
`--runner-receipt FILE` checks the receipt's App path and corresponding digest algorithms.
Runner fingerprint is SHA256(Info.plist bytes concatenated with executable bytes); the
separate full-tree algorithm retains relative paths, file hashes and symlink destinations.
The raw executable hash is never compared to a Runner fingerprint. Validation retains
this readback alongside existing Runner evidence, without changing its loader, runtime,
receipt schema, installation or launch policy.

### Local access and process boundaries

The running App starts its configuration control endpoint once and stops it during
termination. Settings has no control-access switches or stored grants. Configuration
reads and writes are available to local tools running as the same macOS user. Admission,
async discovery and commit still observe cancellation and service shutdown. Stopping the
service discards pending reviews; the configuration Engine owns plan expiry and receipts.

`SpiraControlClient` provides bounded, framed, single-request Unix socket connections. The
endpoint is namespaced by current UID and canonical App path in a private local directory.
The listener checks directory ownership/permissions and peer UID, bounds peer/message
counts and read/write timeouts, rejects an active competing listener, and only removes its
owned socket on stop. The client validates the kernel peer PID and canonical executable
path against its selected containing App before sending a request. It does not implicitly
launch an App, switch builds or retry a mutation. The Settings helper keeps its own
private, signed-helper connection; it cannot import this transport or host service.

The transport verifies the OS user and selected App identity; it does not distinguish
AI tools from other local clients and grants no TCC/Input Monitoring/Accessibility
permissions. Current reads, diffs and receipts expose complete command/script/URL/path
payloads without an optional disclosure scope. CLI output is bounded and large diff
values become summaries. Private backups retain full values. Explicit CLI exports create a new private file
rather than replacing an existing path or following a symlink.

### Plans, atomic writes and receipts

`ConfigurationControlService` serializes host requests on the main actor. The pure
`ConfigurationControlMutation` decodes wire operations to typed `ConfigurationBatchOperation` intents, projects catalog reads and validates source pins/hashes.
`ConfigurationPlanner.prepareBatch` owns ordered local references, source admission and the
injected ID allocator, and uses the same native mutations as Settings. `ConfigurationEngine`
prepares, validates and retains the resulting immutable candidate;
`ConfigurationStore` alone validates/backs up/persists/publishes them. There is no CLI settings
store and no dependency from the host service on Settings UI orchestration. Runtime
contacts retain their captured configuration until normal contact completion.

A configuration input contains the control protocol, observed base revision and ordered
named operations. Local references can address earlier newly created Profiles and newly imported sources. IDs from
actual discovery are required; ambiguous/missing content and unsupported variants fail.
Source selections identify package ID/version and content hash. Apply uses the already
validated candidate; it never rereads a changed input file or silently upgrades a source.

Planning normalizes local Action ownership, validates the complete candidate/storage
budget and checks newly introduced local command dependencies before retaining the plan.
It reports base/candidate revisions, operation hash, expiry, changed paths, change summaries
and resolved transaction IDs. No planning step writes user settings. The Engine keeps a
bounded number of expiring reviews in their owner session; the service keeps only plan
projection metadata. Plan IDs belong to that session;
client-edited summary files are not accepted as plans.

Apply requires an observed revision and request UUID, checks access/current revision,
plan expiry and dependencies, and commits the whole candidate once. One invalid operation
prevents the entire batch. Backup or write failure prevents publication. No-op commits
retain the revision and do not rotate private backups. Successful receipts include the
actual before/after revision, plan/hash, changed paths, resolved IDs and applied/noop result.
Configuration success establishes saved settings, not execution of those operations.

Completed write receipts are bounded and retained only within the current owner session.
Same request UUID and payload return the original receipt; a different payload conflicts.
Request lookup returns historical results without replacing their revisions with the
current state. Expiry or restart can make an outcome unknown; admitted results are not evicted early. On timeout, query
the request, then read current state before deciding whether another operation is needed;
missing receipts do not prove no write occurred. Cross-restart exactly-once execution and
a durable journal are not implemented. Socket disconnection does not roll back a commit
that has already started.

Undo creates a new plan from the exact previous private snapshot, if still retained and
if the current revision is the original receipt's after revision. Later edits block undo;
selective rebasing is not implemented. Explicit restore uses a validated native backup. Recovery is a separate plan bound to the reviewed raw
disk revision; the existing recovery path preserves rejected bytes. Ordinary mutations
cannot erase a load error by writing defaults.

Preferences remain in a separate store with their own snapshot revision. Single preference
writes/reset and template visibility use that scope's compare-and-swap revision and
allowlist; they do not change the configuration revision. Configuration transactions
reject preference or external-operation entries, so there is no false cross-store atomicity.

### Discovery and compatibility

Author `version`/`capabilities` and `extension schema` retain their envelope-3/offline
contracts. The App-bundled author capability response points to configuration discovery;
its live-control support flag does not prove that an App is currently running. `config schema` reads the
operation Schema without connecting to an App. `app capabilities` reports command and
operation inventories, schemas, SDK Action capabilities, limits from
the actual host. Command parsing/help and discovery share their registries.

Host responses use CLI envelope 12 and control protocol 11, with request/command/host identity,
status, revision, data, diagnostics and commit state. JSON stdout is one complete result;
compiler/progress output stays on stderr. Exit 0 means command success, 1 operation failure
and 2 invalid CLI usage; codes and commit state, rather than localized text or exit status
alone, determine recovery. Lists page over stable identifiers and revision-bound cursors.
App version, SDK SemVer, package format/API, native configuration schema, CLI envelope and
control protocol remain independently versioned. Package/gesture behavior and version
policy remain in their [existing owner](GESTURE_CONTRACT.md), not a second CLI contract.

Direct one-shot execution would require correlated Action receipts, captured-target checks,
eligibility/Debug policy and explicit handling of uncertain external effects. Continuous
control would additionally require begin/update/end ownership, disconnect stop and cancellation.
Those APIs, raw AX/TCC manipulation, update installation and provider
installation are outside this configuration service. MCP adapters, a public Swift host SDK,
read-only watch and a durable request journal remain separate candidates in Roadmap.

## Definition, resolution and execution

The portable SDK owns authoring values, bounds, policies and validation.
The native gesture Core computes smooth relative output using `ContinuousValueMapper`.
`GestureStageLayout` compiles host geometry for segmented command selection and live
shuttle requests. UI, inert simulation and recognition share the SDK segmentation rules. A runtime session captures an effective binding and target at contact start;
configuration edits affect a later contact.

`GestureControlTarget` carries mapping/parameter/trigger edits. Detail and the service use
the same pure mutation/validation rules. Persisted candidates pass complete validation
before the atomic store write; retired scalar mode and Stage fields are rejected.

Authoring definitions, user overrides, resolved numeric/spatial results and live session
state have distinct owners. New renderer choices do not change execution definitions.
Supported readers and rejection behavior are owned by [version boundaries](GESTURE_CONTRACT.md#current-versions-and-rejection-policy).

### Canonical definition and compiled interaction

SDK `InteractionDefinition` is the sole Codable interaction definition for native custom
bindings, package templates and Dial. It separates mapping, update/release protocol,
execution and presentation. Its closed recipes prevent unsupported policy combinations;
changing regions to a rail never changes when commands execute. Native aliases are
the same SDK values, with no parallel native codec or recipe converter.

`CompiledInteraction` is the runtime projection shared by edge
regions, volume/value adjustment, shuttle and Dial. It has no Codable conformance,
platform I/O, template lookup or storage ownership. Its private initializer and pure
edge/rotation factories keep placement, input, behavior and execution paired.

| Projection | Contents and owner |
| --- | --- |
| `definition` | Exact canonical definition captured for this contact; never re-resolved during motion |
| `placement` | Edge identity or Dial; App applicability stays in the captured Profile context |
| `input` | Edge contact geometry, trigger and authored arming, or captured rotation sensitivity/handedness |
| `behavior` | Command selection with linear regions, rotary menu or existing tap targets; value adjustment; shuttle |
| `execution` | Resolved command Actions, optional scalar Action plus its mapping, or optional shuttle commands |
| `feedback` | Haptic enablement and pointer policy; Dial retains its platform pointer default |
| completion policy | Command on release, scalar retain/restore, or foreground playback stop, derived from execution |

`ResolvedGesture` compiles local snapshots and effective restrictions without source lookup.
`ResolvedGestureBinding` retains the edge geometry adapter and delegates input/feedback
properties to the common projection. Existing geometry helpers still consume its fixed
reference and native layout. `ResolvedDial.resolved(configuration:)` projects the stored
Dial with the rotation settings captured at contact admission. `InteractionEngine` holds
one `resolvedBinding` for the owning contact and replaces it only on the established
Track-to-Dial handoff; full release/reset clears it. Cancellation retains the contact's
snapshot until the existing release boundary, preventing mid-contact reacquisition.

`TrackGestureSession` dispatches on the common behavior and derives release intent from
its completion policy. Scalar mapping and shuttle command lookup use the common
execution payload. `RingSession(binding:)` consumes rotary command selection through
the same structure; its convenience initializer compiles the same definition. The Engine consumes common
capture requirements, enablement and feedback. Preparation remains effect-free, with
commercial preparation injected by the Engine separately from authored edge arming.

`InteractionSegmentation` owns signed segment selection, neutral handling and hysteresis.
`InteractionSelectionState` deduplicates transitions; sampled jumps select their destination.
`GestureStageLayout` supplies native travel boundaries and Action/request content. Both
command-on-release and live shuttle use that layout; dispatch timing remains session policy.
Rotary menu quantization and scalar relative mapping retain their own geometry.

Specialized execution remains explicit: command dispatch, scalar begin/update/retain/restore,
and shuttle desired/issued state with cancellable timing. The shared engine and App drivers
consume typed effects and existing common failure feedback. Missing scalar/shuttle targets
cancel in their own protocol without command fallback. Tap activation takes precedence over
its dormant motion recipe. Window context capture keeps its existing eligibility rules.

The authoritative Profile storage is `edges` and `dialOverride`, each an explicit
`ProfileOverride`: inherit, custom settings, or disabled with optional retained settings.
`gestureBindings`, disabled-region lists and optional Dial accessors are derived editor
projections, never parallel encoded state. A binding's working enable flag is projected from
its owning override; it is not stored again inside edge settings. Dial stores the canonical
rotary definition. Global rotation preferences keep their existing separate scope.

`GestureBinding` stores one local interaction, owned Actions, `editingPolicy`, required
`scope` and optional descriptive `origin`. There are no applied/custom/reference behavior
variants or legacy resolver. Editing permissions come only from policy. Runtime authority
comes only from scope. Origin records package/version/content identity without requiring
a source lookup. Customization clears editing restrictions and connections while preserving
scope and origin; copies and extracted Actions freeze the effective container restriction.
Replacement installs new content while preserving applicable local input preferences and the destination's disabled state.

Dependency direction is content/loading → configuration resolution and validation →
compiled immutable interaction → contact session → typed effects → platform executors.
Settings and preview consume the same definition/compiler; they never call executors.
Readers accept only the current formats in the gesture contract. Old bytes are preserved
on rejection; loading never silently migrates a user configuration.

### Resolution and contact preview parity

`ConfigurationResolver` is the pure shared owner of effective edge/Dial values, ownership,
trigger-size source and availability. `SpiraConfiguration` query methods delegate to it.
`inspect(target:)` returns configured values without execution authority or foreground
routing claims. Targets are Global, an App bundle identifier, or an explicit stored Profile
ID. An absent App inherits Global and retains its requested bundle with no stored Profile;
a stale explicit Profile ID is an error. Neither read creates a synthetic Profile.

`diagnostic(target:foreground:)` also produces renderable touch-observation content. Without
an explicit foreground it reports `RoutingEvaluation.notEvaluated`; supplying one evaluates
actual routing separately from the selected editor target. Diagnostic results never include
an executable Profile. Inactive and disabled retained settings remain inspectable.
`execute(foreground:)` chooses the active matching App or eligible Global, applies all
availability/required-slot/capability rules and Resolve's exact foreground restriction,
and alone returns `ResolvedInteractionProfile`. Unknown foreground, including nil, retains
Global fallback behavior. The resolver compiles local values without a source catalog;
it performs no package discovery, storage or platform I/O.

Settings and Canvas use inspection; passive touch subscriptions use diagnostic content;
contact admission uses execute. `GestureConfigurationDescription` uses inspection and
explicit App routing evaluation; Global views state that routing was not evaluated.
Each process resolves immutable values from the acknowledged configuration. No runtime
projection is persisted or shared as mutable cross-process state.

A live contact retains its admitted binding until release. `TrackpadPresentationSnapshot`
uses the diagnostic binding for the matching active selection, including frozen diagnostic
frames. `hasLiveContact` is independent of visible contact markers, so hiding fingers cannot
switch geometry to a newly edited binding. Editable forms keep current values; contact
geometry keeps captured values; release returns the idle preview to current configuration.
`TrackpadObservationSession` admits pending configuration on the next contact, matching production.

`requestedStage` travels through the diagnostic snapshot and internal Settings IPC.
It is a request, never observed Resolve playback speed. The captured requested keyboard
Action accompanies the diagnostic tier so editing its name/icon/shortcut cannot relabel
an older contact using current settings. Only shuttle keyboard commands are copied here,
not arbitrary script/URL Action payloads. The inert feedback simulation and
production session share `GestureStageLayout` and SDK `InteractionSegmentation`, including
hysteresis and immediate neutral. Simulation emits no scalar value for shuttle and performs no platform
I/O. Surface geometry has a shuttle label variant; the HUD, preview and inspector reuse the
same localized request descriptions. Normal completion records the stop request; cancelled
contacts do not claim playback stopped. These optional diagnostic fields are independent
of native configuration, portable packages and their versions/codecs.

### Shared interaction settings

`InteractionSettingsPresentation` projects the common resolved behavior into a Settings
kind, completion summary, editability and ordered Trigger / Operation feel / Feedback /
Source descriptions. `DialActionsEditorView` keeps the shared navigation and summary;
`GestureEditorView` uses the same capabilities with a shallow overview: function, command
assignments and inline operation feel, followed by Trigger and Display/feedback pages. The projection receives existing bindings/actions or a
resolved Dial; it owns no persistence, input registration or Action execution. Unavailable
recipes remain unavailable and authored templates retain structural ownership.
`InteractionEditingCapabilities` in `Configuration/GestureParameterMutation` owns operation
classification and command, layout, trigger-structure, parameter, response, feedback,
operation-choice and source-conversion permissions. Settings presentation projects those
rules; it owns localized titles, descriptions, page order and scope labels. Custom
shuttle lists its current operation without enabling creation of a new shuttle from an
empty recipe. Full configuration/action validation remains authoritative. App Profile
inheritance stays separate from template provenance.

The current edge contract admits only fixed central motion, including shuttle. Earlier
trigger choice types remain implementation details and do not authorize alternate edge
triggers. Mutations pass through
`GestureParameterMutation` and complete configuration validation. Operation feel owns
scalar/shuttle sensitivity and neutral distance; activation owns authored arming and start
geometry; feedback owns edge haptics and pointer settings. Completion summaries explain the
existing policies rather than exposing programmable release callbacks.

Dial retains its two-finger rotation input, native reorderable action list and five-item
limit. Trigger and operation-feel entries identify shared scope. Handedness, sensitivity,
pointer and appearance continue through injected `DialPreferences` bindings in the shared
preferences page, while actions and haptics continue through the current Profile/Dial
mutation callbacks. Dial Source shows configuration scope and batch setup rather than
pretending that a Dial is an edge template. Neither page changes Profile inheritance or
moves UserDefaults values into the configuration document.

`GestureStructureDraft` captures original/proposed bindings for operation switches and
region-count reviews. Opening/cancelling a review does not write; apply requires the same
original binding and an acknowledged validated save. Prepared Tap changes still use the
existing action composer to save the activation and first command atomically. Ordinary
parameter edits retain immediate validated writes. Action settings for regions, scalar,
custom shuttle roles and Dial use `ActionCompositionView`: drafts, preset copies and local
settings are installed only on confirmation. `ActionPlacement.shuttle` names reverse/stop/
forward destinations, filters discovery/copies/presets to enabled keyboard shortcuts, and
rejects removal or incompatible writes; full configuration validation enforces distinct
shortcut commands. Templates must first become custom to edit these roles. Specialized
execution and foreground-only shuttle completion remain unchanged.

### Settings mutation ownership

Read projections and writes have separate owners. `GestureBindingHostAccess` contains
only queries: interaction, mode, stages, Action IDs, tuning and editing descriptions are
get-only. Its empty unresolved-interaction value is a display fallback; availability and
execution resolution still reject an unavailable template. Reading a field never stores
that fallback or materializes a custom source.

| Entry | Responsibility and source rule |
| --- | --- |
| `GestureParameterMutation` and its named binding methods | Update response, bounds, trigger or presentation. An applied snapshot updates only its executable data, retaining provenance and editing policy. Neither path detaches a source or allocates Actions. |
| `GestureCustomMutation.settingStageCount` | Return a structural draft for an already-custom staged definition. Preserve the renderer and retained Action assignments; reject template or incompatible input without mutation. |
| `ActionPlacement` | Edit a typed position. Ordinary Stage/scalar/shuttle/tap assignments require custom content; authored template slots explicitly update their local recipe and connection metadata. Configuration composition owns local Action allocation and validation. |
| `GestureSourceEdits.convertToCustom` | Explicitly resolve content, make an unrestricted editable definition, copy/remap its Actions and clear authoring constraints. Apply the complete candidate through the existing acknowledged save. |

`DialConfigurationMutation` in `Configuration/ActionPlacement` builds Profile-scoped Dial
candidates for reorder, removal, App/Raycast batch setup, haptics and restore-inheritance.
It receives the configuration, explicit Profile ID and plain input values; it performs no
storage, application discovery or UI work. Effective inherited settings seed edits,
disabled state is retained, layout/list edits clear the batch preset marker, and haptic
edits preserve it. Each interaction's `localActions` is authoritative in memory and on disk;
`SpiraConfiguration.actions` is a read-only traversal. No flattened mutable index, writable
Profile projection, global isolation/pruning, or pack/unpack repair participates in editing.
`InteractionOwnership` copies one explicitly addressed owner and returns its ID mapping.
First inherited content edits clone the complete local closure and remap behavior, slots,
triggers, policy requirements and template-slot identities. Later tuning and toggles retain
owned IDs. Edge disable materializes inherited settings; Dial disable remains mode-only.
Application setup reuses only eligible Actions already owned by that Profile's explicit Dial.
The planner receives an ID allocator, so preparation and collision tests are deterministic.
Validation rejects foreign, missing, duplicate or unreferenced local values; decoding never
repairs them. Encoding orders local records by first reference without allocating identities.
`SettingsFeatureModel` adapts selected applications, submits semantic commands through
`ConfigurationEngine` and owns presentation/error state. Single-command composition
continues through `settingAction`; global `DialPreferences` remain outside these mutations.

`GestureOperation.preparing` and `MotionTriggerChoice` live beside the shared capabilities
in Configuration, not in the UI presentation model. Operation changes build explicit custom
drafts after the same capability checks used by the picker. Labels/help stay in UI extensions.
`requiresCustomCopy` describes authored structural ownership, from the explicit applied editing policy; it is independent of source identity. Shared command
composition admission preserves explicit template-slot pairing and the existing direct
assignment path for stored custom definitions. Model admission and `ActionPlacement` reuse
that rule; position/provider checks and complete validation remain independent safeguards.
Tap preparation only creates a draft; opening/cancelling its composer never saves it. Region-count edits use the custom mutation before opening the existing
structure review. The generic editor commit saves that prepared candidate without
rebuilding its layout from a changed mode. Cancellation/rejection never publishes drafts. Stored authoring
fields remain ordinary values; complete configuration validation and revision checks remain
authoritative for every save. No mutation changes the storage schema or contact lifecycle.
Canvas and test fixtures may explicitly construct custom definitions in memory; they do
not simulate the product's source-conversion transaction or install new Action ownership.

### Reusable content discovery and reviewed edge changes

`TemplateCenterSection` distinguishes App configurations, independent Edge and Dial gestures
and package sources as transient Settings state. `TemplateLibraryResults` filters
injected content without choosing a Profile, resolving storage or executing Actions.
Nonempty search spans kinds and includes an App configuration's referenced gestures and
Dial command names; associated App names also discover their individual gestures.
Grouping and localized type/scope labels stay in UI. Native packages remain content
sources; author-file import adds no persistent installation state or plugin engine.

`GestureSourceChangeDraft` captures the original edge binding plus the exact template or
personal snapshot, or an explicit custom-copy intent. The edge's Change function page
lists compatible single-edge content only. Source replacement/conversion requires a
review; opening/cancelling allocates no Actions and does not persist. The Model compares
the current target and reviewed catalog/snapshot before delegating to existing
`GestureSourceEdits` and acknowledged commit. No new persistence path or codec exists.
App configuration selection/review remains a separate aggregate operation through
`PackageConfigurationPlanner`; no-selection and unchanged candidates have no enabled apply action.

## Content Library entry boundary

`SettingsTemplateWorkspace` owns the Extensions list and the selected package detail.
The detail sidebar routes to Extensions as a single destination, and the workspace
provides the import action and detail-to-list navigation.
Adding an available bundled offer commits against the displayed source and configuration
base. Bundled updates and external imports use the source review. All acquired packages use
the same library projection; previews inject inert memory state.
General Settings owns App-wide preferences. Extensions owns package admission and
application. Only a settings-load error exposes the Settings recovery controls.

Browsing and source management never imply activation. The shared operation/gesture/configuration
planner produces saved gesture configuration. On the package detail, using a bundled standalone
Dial scoped to one App opens a sheet with the destination and the Dial actions. Confirmation
applies or replaces the Dial and enables it in one transaction bound to the displayed source
and configuration base. The native configuration remains the execution authority.
App-configuration details describe independently applied settings, not managed installation.
Applied gestures retain recipe identity as provenance; execution and edit rules come from the stored snapshot.
Saved external sources and usage attribution are managed through `PackageSourceLifecycle`
and the existing configuration store. They do not add another runtime resolution layer.

### Local optional package delivery

`AppPackageResources` loads immutable SDK packages as acquisition offers. Fresh defaults
create only the Global profile and add windows, values, shortcuts and starter to ordinary
`sourceEntries` once. Affinity Dial, CalDays, Codex Dial, Finder, Raycast, Resolve and Safari
are optional offers. Applying a restricted Dial creates its App profile when needed. Removing any source is persistent;
launch and resource updates never reinstall it.

`NativeContentCatalog(configuration:sources:locale:hostVersion:)` assembles executable
choices only from saved entries. Offers cannot become apply sources until accepted into
that same candidate. `NativePackageOffer` projects availability and version state using
shared source gates. Only the host's offer lookup can mark acquisition as `appResource`;
external files cannot claim reserved `app.spira.*` identities. Both acquisition kinds
use the same model, catalog, planner, update and removal rules.

The public SDK AffinityDial, CalDays and FinderDial examples own their delivery JSON and license.
`python3 Tools/Extensions/sync_local_packages.py --check` verifies committed App copies.
App compilation neither synchronizes examples nor depends on checkout paths. Updates
replace available source content only; personal configuration stays independent.

## Two-entry Settings boundary

The left navigation rail has exactly two primary entries: Gesture Settings and Detailed
Settings. Detailed Settings hosts general/permissions settings, reusable content
and source management. Changing entry points does
not change execution authority or the existing source/usage storage contract.

| Owner | Responsibility | Boundary |
| --- | --- | --- |
| Workspace navigation | Primary tab, Detail sidebar route and independent remembered selections | UI state only; switching a page never applies or disables content |
| Gesture workspace | App/Global context, fixed edge/Dial placement, actual configuration and preview | Owns all editing of applied settings; no package-origin label or backlink |
| Detailed Settings workspace | Sidebar with general/permissions settings above built-in and saved external packages; personal collections and add/import access | Hosts existing features; no second source store or configured-action database |
| Package detail projection | Compact identity header, offered templates/operations, discovery switches and a menu for information/update/removal | Built-in and external content share presentation through adapters, preserving distinct capabilities and trust |
| Content/application operations | Destination choice, Keep/Replace review and dependency checks | Gesture Settings owns editing of applied settings |
| Configuration/document owner | Validation, local Action ownership, one acknowledged commit and source attribution | Existing main-process persistence/CAS remains the sole saved authority |
| Native interaction editors/executors | Speed, travel, trigger/haptic settings and capability-specific execution | Package authors supply semantic effects; the host owns input tuning and execution |

Detailed Settings owns one package-detail route, separate from the gesture inspector.
Its body lists templates and operations. Its header shows the package name, summary
and any App restriction. Author, version, identifier and license are available under
Package Information, alongside the menu for updating or removing the source.

`package.describe.relatedSettings` uses `SpiraConfiguration.relatedSettings(toPackageID:)`
to report stored interaction and referenced-operation origins by profile and location.
It retains distinct recorded versions and includes disabled settings with retained values.
Inherited settings and disabled overrides without a local value do not count as local
copies. The readback does not require the originating version to remain installed or
imply the stored content is unchanged. The gesture workspace owns editing, including
the whole-Dial switch.

Catalog command definitions and placed Action settings remain distinct. Package commands
are derived from existing declared recipe/Dial content for the first version; this does
not introduce a manifest command registry, shared mutable Action instances or execution
on browse. Parameters remain local to the selected placement. Shared parameter components
and validation are native, not shared parameter values across every use.

`SettingsFeatureModel` remains the presentation facade and projects concrete
`SettingsContentUse` destinations. `SettingsNavigationState` owns primary/detail routes
and independent remembered selections. `SettingsDetailedWorkspace` composes the sidebar,
General Settings and reusable-content details. `GeneralSettingsPresentation`
selects general/permissions groups via presentation environment, so the live
composition retains ownership of bindings and system access. `SettingsContentUsesView`
reuses native speed/haptic controls and delegates acknowledged writes to the shared model.
Bundled and imported gestures both store descriptive recipe identity with their local snapshot;
local values retain descriptive origin without a separate package-use index.
A built-in Dial use requires a concrete App-local Dial with matching command configurations;
it is not evidence of saved package provenance. No new persistence service is introduced.

A built-in package card does not promise an independently distributable SDK package.
Portability is assessed per capability; native executors remain native unless an explicit
provider/SDK contract change is selected. The UI work introduces no Node/React runtime,
background plugin host, public CLI operations or new package-wide enable semantics.
Visual ordering and staged acceptance belong to the Roadmap and
[presentation](reference/UI_WORKSPACE.md#two-entry-settings-presentation).

## Package-unit architecture

This is the selected replacement for the mixed package/preset/template list described
above. The two-entry left rail and SDK format/API 17 content model are implemented.
The unified read-only native catalog is implemented through `NativeContentCatalog`,
with explicit bundled/imported adapters injected through Settings dependencies. Reviewed
kit parts, explicit kit/recipe/operation origins and ordinary operation-editor drafts are
implemented. Source import/update reviews only source storage. The Extensions list
projects one row per acquired package, opening its templates, operations and source management.
Its visible App-configuration entry delegates to `beginPackageKitUse` and the existing
review/planner rather than introducing a second application service;
Canvas/layout acceptance remains a separate observation.
The SDK accepts only format/API 17 with shared localized package metadata; native
configuration uses schema 10. Kit application reuses the existing review/planner facade with optional parts and a Global
or exact App destination constrained by package scope. The formal importer accepts every supported nonempty package,
without requiring an App preset or a kit. The
[remaining acceptance](ROADMAP.md#source-library-and-application--remaining-acceptance) owns the
deferred real-App and stable-publication gates. Wire fields, versions and public Swift
declarations change together with SDK schemas, validators, loaders and examples.

The SDK author/resolved boundary uses the existing `ExtensionPackage.content()` projection.
`ExtensionTemplate` stores required operation IDs only; `ResolvedExtensionTemplate` pairs
its unchanged `definition` with resolved `actions`. Native adapters consume this projection,
then create their existing independent native Actions and gesture definitions. No additional
resolver service or serialized representation is introduced. See the
[SDK type contract](reference/EXTENSION_IMPLEMENTATION.md#canonical-package-content-format-17).

### Content and use identities

A package is one functional unit and the delivery/version/source boundary. Do not add a
separate Module entity or an arbitrary nested plugin tree for the first version.
Resolve, window management and system controls are representative units. A package can
contain many operations and recipes; one target App, one edge assignment or one Dial is
not its identity. Preserve existing package IDs unless an explicit split is selected;
for example, grouping volume and brightness under the existing values package avoids
splitting a source merely to obtain a sidebar label.

| Concept | Owns | Does not own |
| --- | --- | --- |
| Package | Stable package identity, version, author, license, localized presentation and supplied content | A global execution-enabled flag or arbitrary executable UI |
| Operation definition | Stable package-local identity and a supported Action configuration/defaults, including command or scalar capability | User placement, shared mutable parameters or a new executor |
| Gesture recipe | An interaction definition with operation references, compatible positions and native editing policy | Another private copy of the operation catalog |
| Gesture kit | A named, flat collection of suggested edge recipes and/or Dial operation references; request-selected destination constrained by package scope | Mandatory use of both edges and Dial, or automatic placement on browse |
| Applied use | Exact Profile/App and edge/Dial, independent local configuration, enablement and explicit origin/version metadata | A live dependency on the author folder or package repository |

The content dependency direction is package operations → recipe/kit references → reviewed
local use. Operations remain independently discoverable for ordinary compatible native
selectors when structurally configured; they are not hidden solely under a particular gesture.
`NativeContentPackage.configuredOperations` excludes pending setup slots from package
detail and ordinary operation selection, including direct composition entry points. It
retains complete disabled commands and does not probe installed dependencies. The complete
source operations remain available for recipe resolution and local connection editing. Definition references
are scoped by package, content kind and stable local ID; source/definition versions are
captured when applying. Identical names or Action configurations are not provenance.
Local Action IDs remain local to their owning placement. Shared definitions must never
create shared mutable Action instances between uses.

Template discovery visibility is a local Settings preference, separate from source
availability and applied-use enablement. `AppPreference.hiddenGestureTemplates` owns
its validated main-process storage/transport; live composition injects reads and writes
into `SettingsFeatureModel`, while Canvas uses memory. The gesture editor filters only
its template choices by provider/template identity, retaining the complete definitions
for existing-use resolution. Detailed Settings always lists every recipe with the same
row structure. The package management detail presents concrete recipes and operations
with the shared kit application entry. Kits retain their source-defined aggregate-planning role;
recipe rows alone own discovery switches. No SDK or configuration-schema field is added
for this discovery preference.

Built-in package presentation uses functional names: Volume and brightness, Window
management, Browsing and navigation, Raycast commands, and DaVinci Resolve. All package titles and summaries come from manifest language dictionaries
through the same SDK lookup for bundled and imported sources; no package-ID name switch
or separate native title catalog remains. Package IDs do not change. Raycast's Two-way commands recipe owns two pending connection slots,
not two ready-made standalone operations. Window recipes follow their manifest order:
left/right split, top/bottom split, fill/restore, center/restore, quarters, narrow centered
windows, then the combined fill/full-screen recipe. No priority/group field is added.

Simple features use operations and gesture templates without a kit or App target. The
author CLI defaults to this shape for window-halves and local commands. An explicit
App-configuration scaffold adds a kit referencing that same content; it is not a second
recipe or runtime. A package may still supply operations alone, or a kit containing only
edges or only a Dial. Content must be nonempty and valid. Constraints on
one placed Dial belong to that placement; they do not cap the package's operation count.
The existing Action capability contract continues to reject incompatible scalar/command
placements. The exact next-format shape and field constraints belong to SDK schemas and
validators, not this conceptual table. No generalized workflow engine is selected.

### Native responsibilities

| Owner | Selected responsibility |
| --- | --- |
| Foundation SDK | Portable definitions, identity/reference validation, capability checks and diagnostics; no AppKit, SwiftUI, storage services or execution |
| Package loading/source adapters | Read only current-format bundled or imported definitions, retaining explicit source kind and trust; no gesture-time repository access |
| Native content catalog | One read-only package/operation/recipe/kit projection injected into Settings and selectors; no second persistent store |
| Application planner | Resolve references, check local requirements and capability, choose destination and Keep/Replace, materialize independent values for one acknowledged commit |
| Configuration/document owner | Existing single persistence/CAS authority for configuration and the single source library and local configuration |
| Settings navigation/presentation | Two primary entries; General, Permissions and Extensions destinations; deliver package detail and submit intentions to shared operations |
| Native editors and runtime | Placement-local speed, travel, haptics and execution through existing native providers |

Bundled and external packages use the same catalog and presentation contracts. Explicit
all acquired sources are ordinary removable library entries; immutable resources are only offers;
portable authors cannot claim trusted built-in provenance. Resolve's canonical kit replaces its former native sidecar. The existing App-preset
presentation projects that kit without another content owner.
Portable authors do not need a native Swift registration or Settings View.

New uses record their origin explicitly, including built-in kit/Dial application.
No matching infers origin from names or command equality. Missing origin is valid local
configuration and does not require reconstruction. Any new persisted fields require
a native version/read-policy decision, backup and reader/writer validation together.
Browsing or source-only import never creates a placement. Source update remains reviewed;
there is no automatic propagation into edited local settings. Source removal always preserves personal settings and their descriptive origin. Runtime reads
the validated native configuration, not the source catalog at each gesture.

### Compatibility and scope

Only package format/API 17 is read and written in this development candidate. Earlier
formats, inline recipe Actions and legacy template/kit fields are rejected rather than normalized.
Native configuration uses schema 10. Its schema-9 edge-size transition preserves saved
package sources. This is an intentional pre-public migration, not a compatibility
promise. The unpublished source API baseline is re-established for the new model.

The standalone author CLI validates and packs portable sources. The App-bundled CLI
manages sources and applications through the same native planner and host authority as
Settings. See the [CLI lifecycle walkthrough](reference/EXTENSION_CLI.md#walk-through-a-package-lifecycle).
Website work, marketplaces and broader hosting features are separate product decisions.

## App preset composition boundary

A gesture kit is a flat source suggestion, projected as `GestureKitDefinition` from the
current library. It has no target field. `GestureKitChoices` specifies the request's
`ConfigurationDestination` (Global or an exact App) and the selected edge/Dial replacements.
Package scope constrains all content: a restricted package can target only its exact App.
Preview creates no Profile; confirmation creates a missing App Profile in the same candidate.

`PackageConfigurationPlanner` and `GestureSourceEdits` materialize selected parts through
`ConfigurationPlanner`. All Actions receive independent owner-local IDs from the injected
allocator. Keep preserves the entire old owner; Replace installs new content while retaining
common input preferences, same-route tuning and disabled state. Cross-route tuning uses host
defaults; Dial retains local haptics. No part is immediately saved outside the reviewed transaction.

`ConfigurationStore` owns persistence of the whole configuration document, not only
Profiles. `PackageSourceLifecycle.swift` owns `PackageSourceEntry` and pure source admission,
replacement and removal; `PackageRelatedSettings.swift` owns the snapshot-only related-owner
query. These internal names and file boundaries do not change the `sourceEntries` JSON key,
configuration schema, Application Support path or backup format.

`SpiraConfiguration.sourceEntries` is the sole content library. Each entry stores a
validated SDK package and its acquisition kind. `PackageSourceLifecycle` checks identity,
version and content gates without I/O. There is no `packageUses` index, core registry,
legacy content catalog or independent repository. Local `ContentOrigin` values are
self-contained descriptive metadata, not a second source of authority or a lifecycle index.
Removing a source leaves every personal value and origin intact. Deleting personal
operations belongs in Gesture Settings.

Source-only review never creates settings. Explicit add→apply can be one ordered candidate;
all source references resolve against that candidate's library. Apply pins package ID,
version and content hash, with no source-kind distinction. Update or source removal cannot
alter applied settings. Private backup preserves the complete configuration.

Finder's source lives in `Packages/SpiraExtensionKit/Examples/FinderDial/manifest.json`.
Fresh defaults apply its kit through the same `.kit` command as Settings and CLI. Starter
and Safari also use JSON operations and kits; no Swift behavior or translated-title arrays
remain. Source resources are offers, never gesture-time runtime dependencies.

## Folder responsibilities

| Folder | Owns | Boundary |
| --- | --- | --- |
| `App` | Application lifetime, menu/settings windows, and wiring live input to effects | `AppCoordinator` owns app UI/lifetime; `InteractionController` owns the running interaction pipeline |
| `Domain` | Action, profile, binding, touch-frame, native window command values and pure numeric mapping | Gesture values have no live storage, transport or device dependencies; template data/resolution receive explicit recipes; native catalog/resource and display adapters live in Configuration/UI |
| `Configuration` | Versioned document, profile resolution, defaults, validation, persistence and recovery | Current schema validation and rejection; `Preferences` owns current UserDefaults-backed settings |
| `Gesture` | Rotation/track geometry and recognition state | Emits motion, candidate readiness, real lift, or typed cancellation; no actions, selection, haptic policy, settings reads, or platform calls |
| `Interaction` | Contact routing, Track/Dial selection sessions, cancellation, snapshots, and unified effects | `InteractionEngine` coordinates both families; no live input registration, UI, or action execution |
| `Actions` | Current action dispatch, execution policy, continuous-control sessions | Uses `Platform` adapters; never executes undeclared providers |
| `Platform` | macOS APIs: hardware, event interception, permissions, application context, external command handoff, control adapters | System-specific implementations stay here; private backdrop declarations remain local to `UI/Feedback/Dial` |
| `UI` | `Settings` editors, `Preview` overlays, and `Ring` rendering/surfaces | Displays state and submits edits; no touch recognition |
| `Diagnostics` | Passive touch observation for Settings and onboarding | Observes a copy of the pipeline; does not decide behavior or register input |

These are responsibilities inside a single app target, not separate Swift modules. Folder placement does not enforce dependency boundaries at compile time. Keep `Domain`, `Gesture`, and `Interaction` independent of live platform services when extending them.

`Packages/SpiraExtensionKit` provides Foundation modules: `SpiraExtensionKit` owns
portable DTOs, scope, validators and mapping; `SpiraExtensionIO` owns bounded file loading;
`SpiraControlClient` owns the internal peer-verified socket and is excluded from public export.
The public author CLI is stateless. `GestureSourceAdapter` and
`NativeContentCatalog` project validated source data to native values. Bundled JSON goes
through the same SDK loader as external packages. Domain and Canvas do not acquire storage.

`GestureSourceModels` owns editing policy and descriptive references. `ResolvedGesture`
compiles the local value without source lookup and freezes the intersection of gesture
and Action scopes into its captured Actions. Runtime checks the captured App/PID, current
foreground App/PID and focus generation before restricted effects. Leaving and returning
to the same App cannot revive an old contact. Unknown foreground authority fails closed.
Stored codecs reject unknown and retired fields; there is no compatibility adapter.

Build phases replace the generated `Extensions` resource folder from this source and
replace the embedded Settings helper before signing; incremental folder merges must not
retain deleted presets. Release isolation compares both catalogs with the source and
verifies nested signatures.

Native Settings and the helper compose bundled and reviewed imported SDK package content.
Reusable gesture definitions belong to packages; per-position custom settings live in the
validated configuration. They never
construct an installed repository, and external repository errors cannot affect Settings
readiness. Package application always copies executable content and explicit editing policy
into a local snapshot, keeping exact recipe identity as provenance. Starter gestures use
the same snapshot constructor and catalog, with deterministic local Action isolation;
a missing required starter definition fails rather than constructing a fallback. Host-authored Dial/App Actions
carry explicit built-in name provenance; unused template Actions are not seeded.
User Actions and explicit custom/imported current-format snapshots remain configuration data. No installed
repository is consulted by native composition; applied definitions are local configuration data.
The offline repository, Debug package service/transport and their management screen
are removed. Ordinary author-source Canvas scenarios use SettingsAuthorCanvasFixtures
in the shared SettingsCanvasFixtures owner. Profile/configuration transfer remains a live native feature. Image file import is not
composed by the native Action editor.

The App uses one App-lifetime control socket service in Debug and Release. The old file-based
configuration listener and its Debug startup have been removed. Native Settings sends
semantic configuration operations over its existing signed-helper connection. Both routes
use `GestureConfigurationCommand` and `ConfigurationEngine`; neither bypasses native
validation or ConfigurationStore's revision checks.

SDK `ActionRegistry` owns Action identity, capabilities/routes, parameter schemas,
portable exposure and declared setup/completion requirements. Native Action kinds,
native window commands and keyboard specifications reuse its types. `ActionConfiguration`
retains local-only script cases; a typed adapter maps the portable subset explicitly.
CLI discovery derives from the registry rather than maintaining a second capability
list. Native configuration still owns user drafts, localization provenance and profiles;
Platform owns availability, permissions and actual effects.

Native command handoffs return `requested`; successful process creation does not imply
exit success or external workflow completion. Shared `ActionReceipt` status/codes remain
separate from native localized errors and configuration mutation receipts.

Action icons are portable `ExtensionIcon` values. SVG source bytes belong to the Action snapshot,
so removal/update of a source package cannot strand a file reference. Applying a changed
SVG icon clones a conflicting Action dependency rather than changing previously applied uses.
SDK XML/path validation stays Foundation-only. Icons are author-provided resources,
not editable native settings. `SpiraIcon` owns shared symbol/SVG rendering and
fallback for all operation types. Settings rows, model labels and the HUD all use the
authored icon. Static effect thumbnails, alternate window glyphs and calculated
window-percentage labels are absent. Layout Views supply size and placement, without
resource import, symbol browsing or a second asset registry.
Local action creation keeps the existing function defaults. Current portable resource
values remain renderable; no wire format or source-update behavior changes.


`./dev check core-boundary` compiles the gesture/action/profile value graph, selected input/support
contracts, Gesture, Interaction and the injected Actions layer independently from Configuration, UI, App and Platform.
`Domain/Actions/ActionContext` retains only target identity and an opaque `ActionWindowCapture`;
the native adapter owns its AX capture and checked downcast. Eligibility failures remain
typed until `Localization/ActionResult+Presentation` resolves their existing messages.
The native geometry values use Foundation/CoreGraphics and the Foundation-only SDK.
A negative compiler probe requires Host configuration to remain unavailable; source checks
also prohibit live storage, resource lookup and device providers. Mac UI builds and native
window/Settings checks run this guard first. This proves the selected Core source graph,
not isolation of the whole Domain folder or publication of a new SDK product.
`Diagnostics/TrackpadTouchObservation` owns the diagnostic subscription/lease bridge
outside this Core graph; it does not decide interaction behavior.

## Dependency direction

The native frontend is SwiftUI/AppKit presentation plus editor state. The local service
side owns configuration commits, gesture execution and platform effects.
Settings communicates with the main process through typed IPC; this is a process boundary,
not a requirement to split every feature into a frontend/backend package. Domain values and
SDK contracts remain independent of views. HTTP clients are adapters to external services;
the website belongs to the website repository.

| Responsibility | Native owners | Test boundary |
| --- | --- | --- |
| Frontend presentation and editing | `UI`, Settings feature models and window composition | State/projection checks; desktop lifecycle where required |
| Local rules and service authority | `Domain`, configuration, interaction sessions | Restricted Core graphs where independent; cross-service collaboration remains in the mixed target |
| Effects and external contracts | `Platform`, SDK IO/client products and Settings IPC | Isolated adapter fixtures; live permission/server acceptance stays explicit |


```mermaid
flowchart TD
  App --> Configuration
  App --> Interaction
  App --> Actions
  App --> UI
  App --> Platform
  Interaction --> Gesture
  Interaction --> Domain
  Gesture --> Domain
  Configuration --> Domain
  Actions --> Domain
  Actions --> Platform
  Platform --> Domain
  UI --> Domain
  UI --> Configuration
  UI --> Interaction
  UI --> Platform
```

`UI/Feedback/Dial` consumes Dial presentation values from `Interaction`, and its AppKit surfaces live beside their SwiftUI wrappers. Shared rotation limits and contact configuration values also live in `Domain`, so settings storage does not depend on recognizers or interaction state.

## Configuration

`SpiraConfiguration` is the versioned native JSON document. It stores `AppProfile` values with explicit inherit/custom/disabled edge and Dial overrides. Each explicit interaction owns `localActions`; the root document has no Action library. `LocalActionStorage` packs these local values and unpacks a normalized in-memory Action index for existing execution snapshots, checking ownership and rejecting unresolved, shared or unowned entries. `ActionConfiguration` uses an explicit type tag and typed payload. `ConfigurationValidator` checks schema version, unique identities, valid action references, enabled gesture overlap, and exactly one binding per edge (four required in Default). `ConfigurationStore` keeps the authoritative JSON in Application Support and writes atomically; it returns immutable snapshots to the interaction queue.

An enabled profile with an exact frontmost bundle identifier wins. Disabled and missing app profiles fall back to Default. A profile gesture for the same edge overrides the Default gesture, including when the override is disabled. A nil Dial inherits Default; an explicit empty menu stays empty.

## Menu bar and execution readiness

`AppCoordinator` owns the menu bar lifetime. Its native menu controller uses the
readiness snapshot for its tooltip and accessibility description, and forwards Open Spira
to the existing Settings owner. Left click opens the workspace directly; right click or
Control-click presents the native menu anchored below the status button. Update commands
remain in General Settings. It does not acquire input or create a Settings helper until
the user opens Settings. About uses the main App's standard panel; Quit follows normal
application termination, shutting down the helper and interaction pipeline.

`Platform/Permissions/Permissions` owns only system authorization reads and explicit
requests. It does not read input services, preferences or build execution snapshots.
App composition combines authorization with one locked `TouchRuntimeSnapshot`, event-tap
state and Action policy. `AppReadinessCoordinator` is the sole owner of route,
refresh/reconnect commands and execution reconciliation. `ReadinessDependencies`
contains live runtime commands; `OnboardingDependencies` contains passive presentation
transport only. Onboarding emits typed `ReadinessCommand` intents and owns wizard steps,
fresh-contact verification and presentation, without refreshing system services itself.

`ReadinessMirror` only receives owner snapshots and sends typed intents. It has no runtime
or persistence dependency and no execution-authority API. Shared permission UI projects the
same snapshot, including `hasReceivedFrame` for the current input session; monotonic touch
sequence is reserved for fresh-contact verification. The private IPC has one typed readiness
command path, without old permission operations or string command fallbacks.

Native input restart first invalidates admission, drains old platform callbacks, then resets
the recognizer once before registering new device callbacks. First data,
first valid contact and completed restart update readiness facts without repeating TCC
checks. Owner polling remains a fallback; reconnect performs one restart and one owner
refresh. Startup settling observes tap/device readiness without repeatedly querying TCC.
The trackpad inventory scan compares hardware IDs as well as device count, so replacing a
device with another registration cannot leave callbacks attached to an obsolete device.
Enumeration creates fresh framework references; their pointer identity is not a device identity.
Termination clears callbacks and cancels startup, polling and input lifetimes.

Execution permit and the contact gate retain separate responsibilities: invalidate queued
work when readiness is lost, then wait for release before acquiring contacts after recovery.
Debug Mode remains an independent Action execution policy. Stopping use follows normal
App termination; no manual pause state or command crosses the helper boundary.

## Settings process boundary

Production Settings runs in `SpiraSettings.app`, embedded under the main App's
`Contents/Helpers`. `SettingsHelperLauncher` launches one helper on demand; reopening
raises that helper, and closing its last window terminates it. RealityKit's shared
engine and graphics resources therefore belong to the helper process. The main App's
bundle ID, manual signing identity, input registration and permissions remain unchanged.

`project.yml` selects separate source graphs. The main target compiles runtime composition
and feedback, excluding the Settings workspace and symbol browser package. The helper and
its validation target compile client composition and presentation; they exclude hardware/input
owners, keyboard/window executors, ConfigurationStore, preference persistence and the Sparkle service. The helper links neither Sparkle nor HostClient.
Approved helper-local capabilities remain file dialogs, icon lookup, Shortcut catalog reads,
the existing Raycast connection test and bounded command-entry installation described above.
`Tools/SettingsPreview/native_target_boundary.py` inspects the generated target membership
and package products, so reintroducing an owner source or framework fails the Canvas gate.
These are compile-time capability boundaries, not an OS sandbox or a new public module API.

The main App owns configuration persistence, onboarding/readiness decisions (including configuration availability), permission
requests and Sparkle.
The helper owns the existing Settings presentation, selection/editor drafts, system file
pickers, icon lookup and bundled preset presentation. Template application and personal
template saving still write configuration through the main owner. No helper entrypoint starts input or Sparkle.

`SettingsServiceOwner` exposes private native messages over a Unix socket in a fresh,
private temporary directory. Peer credentials must match the same user and the launched
helper PID; code validity requires the expected helper identifier and the main App's
Apple signing team. The helper also checks its connected peer PID against the owner PID
supplied by the launcher. Termination cleanup checks the running application as well as
LaunchServices notifications, including forced helper exits.
Requests/replies carry identities and deadlines, with bounded frame sizes, pending calls
and write bytes. No Mach service, launch agent, persistent broker or public network port
is installed. Anonymous XPC listener endpoints require an existing XPC connection for
transfer; they cannot bootstrap this GUI helper through an archived file.

Configuration edits send the observed revision and previous snapshot. The main owner
validates and atomically persists before acknowledging; the helper publishes only that
acknowledged result. Imports use the same collision/staleness rules. Settings may display
the store's fallback plus load error, but ordinary edits cannot repair a failed load;
automation remains closed while that error is unresolved. Timeouts require rereading,
not automatically retrying a mutation. Snapshots carry an owner-assigned monotonic sequence; late replies cannot replace a
newer acknowledged state. Native requests use a typed command enum with required
payloads; the retired operation/string/optional-field bag is rejected. All RPC waits
suspend through one continuation-based transport, with bounded admission and exactly-once
completion on reply, timeout, task cancellation or disconnect. The reply handler checks
the deadline independently of timer scheduling. Helper intents enqueue synchronously;
the owner consumes socket requests through one ordered stream. Both use FIFO lanes:
configuration, preferences, readiness, updates, snapshots and subscriptions share the
state lane. Shortcut tests use an independent lane
so suspended work cannot block state updates. Ordering is guaranteed within a lane, not across lanes. Queued work counts toward
the 32-command bound and expires at its original deadline without waiting for
a suspended predecessor.
Caller cancellation is marked synchronously before actor cleanup so a delayed
cleanup task cannot submit or publish cancelled work. Cancellation is sent to
the authenticated owner and checked against its connection epoch, active peer, deadline
and request task before further effects. A bounded reader-side registry records requests
before the actor hop, including queued cancellations; completion removes the record.
Late or duplicate cancellation of an absent/completed request is ignored without
retaining tombstones or disconnecting the helper. It does not undo an already admitted effect;
failed or uncertain mutations require a fresh read rather than automatic replay.

The helper starts asynchronously and owns its polling/command tasks and pending touch
subscriptions. Closing marks it disconnected before cancelling tasks and invalidating
the connection; there is no separate close RPC or synchronous shutdown wait. The owner’s
idempotent disconnect path cancels requests and releases subscriptions/recording. Touch
registration completes before queued profile updates; stopping during registration
cleans up its token after acknowledgement or failure. Configuration editors remain in
a saving state until acknowledgement, and publish neither cancelled nor stale results. Local file pickers and pure package previews never create another ConfigurationStore.

General preferences use an allowlisted typed contract and are written by the main owner.

### Configuration and preference storage

Configuration validation reports `ConfigurationError`/`ConfigurationIssue` values without
resolving UI resources; LocalizedError/resource mappings belong to Localization. Recovery
file review uses the shared read-only `ConfigurationRecovery`, while `ConfigurationStore` alone
owns replacement.

`ConfigurationStore.commit(_:previous:)` is the single configuration mutation boundary.
The previous snapshot is mandatory; conflicting edits fail before disk or memory is
changed. A load failure blocks ordinary writes; accepted disk bytes are compared before
replacement, and successful changes retain the previous bytes in the latest five private
backups. Observed external changes/read failures enter recovery-required state and
Settings updates execution readiness immediately without another permission poll. Retry
accepts validated disk data explicitly rather than silently replacing it. Backup failure blocks the write; no-op saves do not rotate backups. Temporary
files have private permissions before atomic replacement. Validation precedes the write,
and only a successful write publishes the candidate.
`reload` accepts an existing validated file without rewriting it. `recover` is a separate
explicit mutation, guarded by the exact reviewed on-disk revision. It preserves raw source
bytes in non-rotating `config.json.backups/recovery-<timestamp>-<uuid>.json` files,
with a same-basename `.metadata.json` sidecar. ConfigurationStore verifies both exact files by
readback before rechecking the live disk bytes and publishing. Metadata records raw name,
length, SHA-256, time, preserving App identity and directly observed schema marker; an
unproven original App version remains unknown. Partial or mismatched copies remain on disk
but never authorize publication. A disappeared accepted source cannot be replaced using
fallback bytes. Raw backup discovery and restore picking exclude metadata sidecars.
[Manual version rollback](reference/ONBOARDING_AND_APP_ENTRY.md#manual-version-rollback)
is an operator procedure, with no App restore-version service. Settings live composition
owns the file picker and replacement confirmation; the helper submits only the selected
bytes and token through typed private IPC. Restore accepts current native backups.
The main owner refreshes readiness after retry/recovery. Configuration availability is
part of execution readiness, so fallback values remain display-only. `SettingsDependencies.commit` uses this same two-snapshot contract in
production, memory-only Canvas and tests; there is no unchecked or optional alternative.

`ConfigurationStore.read()` returns one coherent `ConfigurationSnapshot`: configuration,
canonical JSON bytes, content revision and typed load error. Settings and automation
consume this native value independently; Settings does not use the automation response
as a persistence interface. `ConfigurationStorageError` owns conflicts and load/save
failures. Its presentation extension lives in `Localization`. Native backups use
the same versioned document as live configuration.

`Configuration/Preferences/AppPreference.swift` owns the finite native keys, defaults,
types, valid values and Settings editability. `PreferenceValue` is the shared value
contract, not a Settings-owned storage model. `PreferenceStore` is the UserDefaults
adapter: missing or invalid reads use the same defined default without rewriting stored
data, while invalid writes are rejected before mutation. The private Settings contract
only adapts the allowlisted definitions. Helper bindings and Canvas defaults use those
definitions rather than supplying local fallback values. Input/presentation readers,
onboarding and the retained beta opt-in key use the same adapter; Sparkle owns its internal preferences.
Native window adapters may read macOS-owned WindowManager/Dock domains separately.

Preference key strings stay unchanged, with no alias or migration reader. Pure appearance
and language values have no storage keys; Dial appearance values live in Domain and their
localized titles stay in presentation. App appearance observes normalized preference
reads at the live composition boundary; Settings presentation never accesses UserDefaults.
`AppLanguagePreferences` only reads the normalized language value. The main App,
Settings helper and hosted surfaces apply it through main-actor
`App/Startup/AppLanguageComposition`, which owns the presentation context mutation.
`LocalizationLanguageIdentifier` validates and matches Foundation language identities
without a product list. `Domain/Support/AppLanguageMode` keeps persisted selection separate
from `SpiraLanguagePolicy` (public languages, ordered system matching and English fallback).
The policy is Foundation-only and accepts injected preferred identifiers for tests;
resource lookup remains in `Localization`, and persistence stays in `PreferenceStore`.
The eight public identifiers are `zh-Hant`, `zh-Hans`, `ja`, `en`, `fr`, `it`, `de`, `es`.
The existing `automatic` selection and preference key remain unchanged. Region variants
resolve to a public language, with explicit Chinese script taking precedence over region.
Catalogs and bundled product metadata contain each public language. Switching changes
presentation and formatter context without translating stored user names or wire values.
System-owned permission dialogs follow macOS's application language and localized
InfoPlist resources; the App's own permission guide follows its explicit selection.
`App/Startup/InputLiveComposition` constructs the process ScrollSuppressor with an
explicit freeze-preference closure. The Platform input adapter has no preference
reader, default preference closure or shared-instance lookup. Quartz callbacks use
the creating instance's context, whose lifetime spans the tap run loop. Permissions
receives an event-tap-status closure; it does not depend on App composition. Tests
and validation hosts inject their own preference/status values without starting input.
The readiness model receives presentation snapshots and forwards intents. Input verification remains with the main owner.

Visible previews subscribe to the main input owner's passive transport. Each connection
allows at most eight subscriptions and retains one latest frame per token plus one
unacknowledged delivery batch, at no more than 30 deliveries/second. Cancellation clears
queued frames and stale callbacks; disconnection removes all owned subscriptions and
stops their timer/capture. Normal recognition/effects continue. Pending synchronous save
acknowledgements finish before AppKit can process window closure; helper or owner death
invalidates the channel without a second writer. Owner termination closes the helper. Helper exit requests enter AppKit from a deferred
run-loop callback after the active MainActor/GCD job returns, allowing asynchronous
child-process cleanup to finish before the `terminateLater` reply.

`SpiraSettingsIntegrationHost` and
`SpiraSettingsValidation` exercise the production launcher, service and complete Settings
views in signed Release builds using temporary configuration/defaults
and synthetic input. Validation code is compiled only into its dedicated helper target.
Neither validation target is embedded in the production App. Use
[the supported checks](DEVELOPER_STORAGE.md#full-settings-helper-integration) and keep
[physical/distribution acceptance](ROADMAP.md#selected-supporting-work-production-memory-acceptance)
separate from fixture results.

## Input to action

```mermaid
flowchart LR
  MT[TrackpadManager] --> IC[InteractionController]
  IC --> IE[InteractionEngine]
  IE --> CR[ContactRouter]
  IE --> TS[TrackGestureSession]
  TS --> TG[TrackGestureRecognizer]
  IE --> RG[RotationGestureRecognizer]
  IE --> RS[RingSession]
  PS[ConfigurationStore snapshot] --> IC
  IE --> Effects[InteractionEffect values]
  Effects --> IC
  IC --> SS[ScrollSuppressor]
  IC --> HS[HapticPulseScheduler]
  HS --> HA[HapticHardwareAdapter]
  IC --> UI[Ring and action previews]
  IC --> AE[ActionExecutor]
  AE --> NW[NativeWindowActionExecutor]
  AE --> CC[ContinuousActionSession]
```

`ContactRouter` only owns the contact's device and route. An eligible one-finger start belongs to Track; an ordinary one-finger start passes through and may become Dial when a second finger arrives. A Track still recognizing may explicitly hand off to Dial; an active or cancelled Track never transfers. A contact starting with more than two fingers remains native until full release. Unrelated devices cannot finish or mutate the owning contact.

`TrackGestureRecognizer` consumes a binding's geometric constraints and emits displacement, lift, or `GestureCancellationReason`. `RotationGestureRecognizer` emits angular progress and candidate readiness; it does not know menu counts, selected actions, haptic policy, or pointer preferences. `TrackGestureSession` applies stage hysteresis, resolves actions from its immutable contact binding, and computes continuous-control deltas and haptic counts. `RingSession` consumes the common rotary command selection and quantizes rotation using the contact's sweep and actual action count. Shared `DialSelection` math and rotation limits live in Domain.

`InteractionEngine` owns both sessions and their activation/termination policy. Both families emit the same platform contract: `begin`, complete `inputPolicy`, haptic ticks, presentation/control updates, and an `InteractionCompletion`. Completion distinguishes a real end (with optional discrete action or continuous commit) from typed cancellation. Contact configuration remains stable until full release, including after a partial Dial lift or cancellation. Testing uses this same Engine and discards effects; its snapshots cannot change production routing or dispatch actions.

Haptic admission belongs to `App/InteractionController`: each tick captures the execution
permit, Profile context, input-session generation and device identity. Begin, finish,
cancellation and input invalidation reset the App-owned `HapticPulseScheduler`.
The scheduler owns bounded rail cadence and generation-based cancellation; hardware
pulses run on its serial queue and system fallback runs on the main queue, with admission
rechecked at both delivery boundaries. Reset also clears the cadence baseline. Pending
callbacks retain neither the scheduler nor the controller. `Platform/Hardware/HapticHardwareAdapter.swift`
contains only `HapticHardwareAdapter`, which executes one pulse against a supplied
hardware ID and releases its single-use actuator. App supplies device lookup; the adapter
does not access `TrackpadManager`. A valid connected device whose actuator is unavailable
or fails may use system feedback; stale contacts and disconnected devices may not.


| Boundary | Result |
| --- | --- |
| Real release | Finish once; execute a valid selected discrete action, or keep an active continuous value outside neutral |
| Return to neutral then release | Finish without a discrete action; restore a neutral continuous control |
| Partial Dial lift | Finish once, then reject the remaining contact until full release |
| Pinch, extra finger, changed identity, frame gap, or timeout | Cancel without executing; release interception and pointer freeze; restore continuous controls |
| Candidate click | Cancel the candidate; an already activated interaction owns its clicks |
| Event-tap loss | Cancel both candidates and active sessions; recovery does not acquire the same contact midway |
| Execution disabled, input session reset, or shutdown | Cancel and clear session effects; the readiness gate prevents reacquiring held contacts when execution resumes |
| Track candidate handoff | Release Track candidate policy and permit Dial recognition on that same pair |

Cancellation after an established contact holds rejection through release. An explicit input reset clears ownership; the synthetic timeout boundary also clears it, so a fresh hardware contact can start normally. A frame gap is checked on terminal frames as well as movement frames; an unexpectedly delayed lift cannot submit a stale selection.

`InteractionController` wires frames, passive observation and immutable profile resolution into the Engine, then applies its effects. It contains no gesture owner, Track activation flag, or action-selection decisions. `begin` captures platform action context; main-thread adapters retain captured continuous control handles. Completion uses one cleanup path for previews, context and continuous controls. Generation permits invalidate queued presentation/action work across readiness loss.

`ScrollSuppressor` applies the complete `InteractionInputPolicy` atomically on its event-tap lock. Candidate-to-active transitions retain the same Quartz cursor anchor. Edge policy uses the binding's `freezePointer`; Dial uses the general preference. The same event tap handles mouse movement/buttons, scrolling, pressure and native rotate. Gesture carrier 29 is converted with `NSEvent(cgEvent:)` and only `.rotate` is eligible for suppression; magnify and all other subtypes pass through. Direct rotate is classified by the same path. The adapter receives foreground process facts from App composition; it does not resolve configuration or read storage in the callback. Every terminal interaction releases pointer freezing and active suppression; the adapter retains bounded momentum/pressure/click-up tails to pair already swallowed platform events.

`ConfigurationResolver.nativeRotationEligibility` projects the shared execution resolver into
an immutable Global/App eligibility map. `ConfigurationStore.configurationEngine` publishes input
invalidation before persistence and refresh after success or failure, including reload/recovery;
Settings and CLI do not maintain their own interception state. `InteractionController` supplies
this map and runtime readiness to the existing `ScrollSuppressor`.

Native rotation reservation has its own sequence lifetime; Engine terminal policy does not
release a reserved native tail. The adapter owns a generation and foreground PID. Raw contact
admission captures a ticket, and queued Dial UI/action work rechecks it. Focus, configuration,
readiness and tap interruption invalidate that ticket. Native events with a conflicting recipient
PID pass through and cancel pending Dial work; orphan updates likewise cannot acquire Dial.
A reserved sequence drains after disable, but only a fresh began sequence may reserve again.
The [gesture contract](GESTURE_CONTRACT.md#dial-and-native-rotation) owns the user-visible
scope and multi-device limitations. No package field or Affinity-specific runtime is involved.

The Dial checks recent radial motion both before and after activation. A pinch emits `.cancelled(.pinch)`, never a normal end with an empty selection. Recorded frame diagnostics carry the sanitized cancellation reason alongside phase and selection values, without action payloads.

### Native drag release assistance

`Domain/Input/ThreeFingerDragRelease` consumes value frames and emits only a release
request. `TrackpadManager` preserves the unfiltered callback count alongside the existing
filtered fingers; no second MultitouchSupport callback or event tap is registered.
`InteractionController` feeds the detector on its serial interaction queue, including
rejected-readiness frames so enabling cannot acquire an observed contact midway. The
Engine exposes whether it claims native input; the controller combines ownership before
and after processing so terminal cleanup cannot erase a conflict. Preference and execution
generation permits are rechecked before the platform effect. Settings writes the opt-in
`AppPreference.threeFingerDragRelease` through its existing owner allowlist; no helper
starts input. Closing Settings does not disable the plugin.

`ScrollSuppressor.releaseNativeDragIfUnclaimed` serializes effect admission with its
input-policy lock and rejects active suppression, pointer freeze and swallowed downs.
It posts only a Quartz left-button-up at the current Quartz position. It does not bypass
the event tap's normal pairing rules. The behavior owner is
[native three-finger drag release](GESTURE_CONTRACT.md#native-three-finger-drag-release).
The implementation is inspired by [3FDragUnstuck](https://github.com/ddugel3/3FDragUnstuck),
reviewed at `acaefdcc7690c1d3b7fe3ef47d20812074dafdcb`; its MIT notice ships under
`Spira/Resources/Licenses/3FDragUnstuck.txt`.

## Gesture feedback presentation

Track feedback follows the recognizer’s current snapshot. Dial presents the
selected action on activation. `CommandRingModel` owns reveal and dismissal.
`RingDismissalPresentation` groups the selected target, collapse progress and
final-bubble removal. A new presentation clears the previous exit state.
Only preview fixtures supply demo actions.

`GestureFeedbackView` composes the Track control. Its Capsule surface owns material,
border and shadow; the rail owns axis geometry and normalized placement; stage slots
own selection/disabled tone. Continuous pull uses one opaque gray silhouette with
circular end caps and tangent neck curves, transformed across horizontal/vertical axes;
only the neck changes with stretch,
so the dragged cap stays round and overlapping background content cannot show through. The
Stage marker springs between the recognizer's selected slots. All sliding Track controls
use the same composition: an external name/readout header and a rail-only Capsule.
Horizontal headers place name and readout side by side; vertical headers stack them.
Tap retains the combined Capsule; Stage uses the same external header and rail-only
Capsule as continuous Edge. `GestureStageMarker` isolates AppKit/Core Animation spring
position and bounds in a fixed rail host, restarting from presentation-layer values
when interrupted. Slots provide glyphs rather than overlapping glass circles.

`UI/Feedback` owns the shared presentation flow. `Layout` contains component measurements,
canvas geometry and screen placement; `Presentation` contains immutable component/plan
contracts and interaction snapshots; `Backdrop` owns configuration, masks and sampling
adapters; `Rendering` composes the measured foreground and background. `Track` and `Dial`
own component content, `Hosting` owns passive native-window lifecycle, and `PreviewSupport`
contains only Debug fixtures and Canvas scenes.

`FeedbackPresentationPlan` projects an explicit `FeedbackComponentLayout` and
`FeedbackBackdropStyle` into one rounded-rectangle canvas result. Track supplies measured header,
Capsule, rail and interaction-anchor frames. `FeedbackContentLayout` measures semantic
`title`, `readout`, `control` and optional `accessory` slots; `FeedbackContent` places
caller-supplied views at those frames. Inline headers put the title at the leading edge
and the readout at the trailing edge; stacked headers place the readout below the title.
Track chooses inline for horizontal controls and stacked for vertical controls. Title and
readout slots remain reserved while the value changes. An omitted accessory reserves no space; an enabled
accessory extends the content bounds without moving the control or its interaction anchor.
Sliding Track's focus reference is the union of all occupied slot bounds, including the
header and Capsule, before expansion and feathering. Capsule material follows the control frame only. Tap retains its in-control header and no focus field.
SwiftUI and native hosting consume the same measured content plan.
Dial derives its stable focus reference from the full arc, pivot and reserved
label bounds for the chosen appearance and label side. Reveal/selection do not resize it.
The pointer remains the pivot anchor; optional background offsets only move the focus field.
Backgrounds always use rounded rectangles; there is no shape preference or ellipse path.

The style separates geometric expansion/radius/feather from Gaussian radius, coverage
and shade. Controllers own the style; Track/Ring state never stores copies
of its radius or geometry. Accepted defaults are blur radius 8, horizontal and vertical expansion 10,
corner radius 50, feather 150, coverage 1 and shade 0.12; canvas safety is 8 points.
Dial owns an independent preset with expansion 10 on both axes, corner radius 120,
horizontal offset 8 and vertical offset -8; it uses blur radius 8 and coverage 1 with no shade overlay.
The saved blur-radius
control in Dial preferences affects Dial only; Edge/Stage use the Track preset.
Blur and shade consume the same resolved mask, with independent opacity.
The native blur host invalidates layout only when its region or mask changes and
updates filter radius/opacity only when their resolved values change. Layer changes
disable implicit Core Animation actions; foreground value updates must not restart
background layout or filter animations. This removes redundant work but does not
establish WindowServer/GPU cost or real-device gesture latency.

`FeedbackSampling` selects behind-window Gaussian, fixed system material or disabled
sampling. Configurable Gaussian sampling belongs to the native window host.
Canvas uses inert scenes; the optional native Dial preview uses behind-window sampling.

`FeedbackWindowPlacement` alone converts content/interaction anchors into AppKit screen
frames and top-left canvas clips. Clamping is an explicit host policy; Track preserves
visible foreground and Dial preserves its pointer pivot.
`FeedbackPanelHost` applies that result and owns panel/hosting-view creation and cleanup
for Track, Dial, Action feedback and native previews. Edge command selection uses
Track feedback only; the separate Action card is reserved for execution failures,
avoiding a transient notification before a coalesced Track update. Controllers retain gesture/reveal
lifecycle and preference reads. Native preview closes on anchor detach or parent close.


`GestureBinding.normalizedContinuousDelta` owns response math.
`TrackFeedbackMotion` converts standard-travel execution units into bounded HUD positions;
`TrackFeedbackLayout` owns content size, padding, rail size and effective drag length;
`TrackRailGeometry` projects normalized positions into that measured rail. Neither UI
projection applies sensitivity a second time. Preview drags use these same
functions with snapshotted bindings. `TrackFeedbackSimulationSession` preserves
command selection hysteresis, smooth scalar bounds and readiness origins without a clock or
providers. Canvas owns its clocks and fixtures and consumes its outputs.
`GestureFeedbackTitle` and `GestureFeedbackReadout` supply Track content to the shared
slot composition; the shared control-surface
view owns the glass surface. `FeedbackFocusMaskRenderer` owns mask
construction independently of native blur hosts. Stage neutral feedback reserves an empty header
rather than displaying the trigger region; selected actions supply the name.

Controllers own windows, anchoring and guarded animation scheduling. `GestureOverlayPanel`
owns shared passive-window configuration and edge-clamped popup placement; controllers
retain their distinct lifecycles and content. Rendering consumes values: `RingMotion`
owns shared visibility math and lifecycle timing, while the pivot and bubbles own
animation of their geometry and tone. Controller completion and execution permits
remain separate from rendering state.

Track/Action rendering and interaction snapshots live under `UI/Feedback`. Its
`PreviewSupport` contains Debug-only fixtures and Canvas scenarios. App controllers
inject configuration into the shared `Hosting/FeedbackPanelHost`.
`UI/Feedback/PreviewSupport/Common/GesturePreviewBackdrop.swift` is a
shared inert backdrop, so Edge previews do not depend on Ring rendering or its private
bridge. The Settings architecture audit enforces these rendering/preview boundaries
and separate Edge/Settings preview products.

`CommandRingPreviewFixtures` uses the production `RingSession` and snapshot adapter.
Canvas scenarios are composed in `CommandRingPreviews.swift`; capture tools use those
same inert fixtures. See [UI workspace](reference/UI_WORKSPACE.md#gesture-feedback-surfaces)
for rendering and preview usage.

## Execution

`ActionExecutor` exposes one callback-based entrypoint for one-shot Actions and one typed
result for continuous-session creation. It owns eligibility and injected execution policy,
not live preference reads or system acquisition. `App/Startup/ActionLiveComposition` wires
policy, `Platform/Actions/SystemActionAdapter` requests, control-target capture and the
native window worker. `ActionContext` is a captured value; App composition acquires the
frontmost App and starts eligible window capture once per contact. The executor passes a
live validity-and-policy closure to the window worker, preserving checks before each write.
External requests remain `requested`, rather than claiming completion. There is no shared
executor, live session convenience constructor or alternate public request entrypoint.
Native geometry remains owned by execution; presentation renders the authored function
icon rather than deriving a static window illustration. Direction identities in
trackpad zones use `GestureDirection`; localized labels and arrows are presentation only.
`Domain/Gestures/GestureAxis` owns coordinate projection and reading order, while its
UI presentation extension owns localized titles and symbols.
Settings uses `GestureDetailPresentation` as a read-only projection of configuration
source, availability and resolved execution route. Overview composition starts with the function name, command assignments and settings
entries. Reusable gesture content comes from SDK packages, with no personal-template save action. `GestureOperation` prepares explicit
custom-mode changes without bypassing template policy. Tap preparation delegates to the action
composer so activation and its first action commit atomically. Trigger presentation scopes
separate tap effects, layout and activation controls while retaining one mutation owner.
The existing Detail navigation stack owns browsing/cancellation; `SettingsFeatureModel`
builds copied recipe/action candidates and submits them through `SettingsDocumentModel`,
returning failure without publication.
The editor receives an explicit read closure and a commit callback returning acceptance;
`SettingsSubmissionLifecycle` supplies visit-scoped feedback and accepted completion for
edge edits as well as confirmation pages; the former separate `GestureEditState` is removed.
Rejected changes retain committed values and the current page. Validator errors remain
visible; range controls distinguish validation from rejected storage/application operations.
`ConfigurationStore` reports initial file-creation failure through the same initialization error
channel as failed loading, keeps in-memory defaults available, and clears the error only
after a successful explicit save. Existing rejected files are never overwritten by loading.
Stage and Continuous share page grouping while retaining their distinct execution
contracts and parameter mutations. `GestureDetailMetrics` owns page spacing; shared
rows/sections own only their internal layout.

Track feedback keeps pure layout owners in `UI/Feedback/Layout`: `TrackFeedbackLayout`
owns overall content/header/control bounds, `TrackRailGeometry` resolves rail measurements
and all stage slots.
`TrackStageCounts` supplies negative/positive counts; total and density are derived,
never independently configured. Each rail render resolves one `StageLayout` for both
icons and the selected marker; its results live only for that render, with no persistent
layout cache. This presentation depends on the gesture contract without reversing
the domain dependency.

Native readers for this historical cutover accepted schema 8; package readers/validators accept
matching format/API 17. SDK and native Action enums expose `windowCommand` and parameterized
`windowLayout`. Native adapters map them directly, and catalog lookup uses exact references. There is no legacy
window type, conversion pass, provider alias, Rectangle readiness transport, executor,
URL interface or bundled Rectangle catalog. Rejected source files remain preserved.

`ExtensionWindowLayout` owns the portable layout data and validation. `WindowGeometry`
converts fixed geometric commands into the same layout calculation used by custom
fractions/alignment/margins, leaving center-only, restore and fullscreen as distinct
operations. `NativeWindowRequest` carries either form through prediction and execution;
no new provider, queue or capture lifecycle is introduced. `SettingsFeatureModel`
creates independent action copies when converting templates, and explicit personal
template updates replace snapshots without propagating into previously applied copies.

`NativeWindowActionExecutor` reserves one background operation at a time. `ActionContext`
starts a focused-window capture for eligible commands at contact recognition without blocking the input queue;
release consumes only that captured identity. `NativeWindowAccess` isolates public AX
calls, foreground PID resolution, messaging timeouts and main-thread display snapshots.
When the system-wide AX foreground read returns `noValue`, it reads the current PID
from `NSWorkspace`, which [Rectangle v2.0.3 also uses for application selection](https://github.com/rxhanson/Rectangle/blob/45b25d130b26b01d4792257a1dcbed889609549d/Rectangle/AccessibilityElement.swift#L419-L428).
The application's AX focused window supplies the window identity for capture and revalidation.
BSD process start time
supplies lifetime identity even when LaunchServices has no launch date; self targets
are rejected to avoid direct AppKit writes on the worker. `NativeWindowEngine` owns
placement/readback. `Platform/Actions/Windows/NativeWindowHistory` owns bounded,
memory-only restore entries and ownership. `NativeWindowFullScreenTransition` owns
AX state polling; `NativeWindowOperation` carries one captured identity, permit and
absolute deadline through transition and placement phases. Restore does not re-enter
the executor or reset its deadline. `Domain/Actions/Windows/WindowGeometry` owns pure
AX-global layout calculations; `NativeWindowWorkArea` owns Stage Manager reservation
and strip-side policy. The platform display adapter supplies system preferences.
No private window-id symbol, Rectangle runtime, global shortcut
monitor or animation engine is imported. The bundled license resource pins Rectangle
formula, footprint-window and StageUtil provenance. `GestureFeedbackController`
coordinates previews through the separate `NativeWindowDestinationController` and
invalidates asynchronous results on selection
changes or hide. `NativeWindowActionExecutor.preview` shares the bounded AX worker.
The destination controller reuses one panel during same-capture selections and owns
one main-run-loop timer only during frame movement. The pure `WindowDestinationMotion`
supplies interpolation to native rendering and the component preview. Hiding invalidates
the timer, clears the hosting view and closes/releases the panel. Async selection
revisions remain separate from panel lifetime so a new destination does not hide the
old footprint before it resolves. No screenshot, target-window texture or animation
queue is retained by this renderer.
`NativeWindowEngine.preview` reads geometry/history without writing or mutating ownership.
The footprint and commit use the same Stage Manager work-area adjustment. Command behavior, capture/result/restore policy and versions belong
to the [native window contract](GESTURE_CONTRACT.md#native-window-command-contract).

The main App executes native window actions through the callback-based `ActionExecutor`
entrypoint and delivers the final receipt asynchronously. `InteractionExecutionPermit` remains checked on the
worker before every write. History expires after ten idle minutes, is limited to 64 windows,
clears terminated applications through NSWorkspace notifications and checks closed windows
on a reserved worker every 30 seconds. Timeout work never queues a later write. Settings
receives native readiness from the owner snapshot's Accessibility state; Canvas injects an
inert readiness transport. The helper never captures windows for editing or previews.

### Shuttle execution

`ExtensionShuttleControl` owns the portable three-command shape. Native resolution
remaps all three Action references, including template copies and binding-local Action
isolation. `GestureStageLayout` supplies live segment geometry to the shared SDK segmentation/hysteresis calculation.
`TrackGestureSession` emits `shuttle` events only when the requested tier changes;
`InteractionEngine` forwards typed commands and termination without knowing J/K/L or
platform timing. This route never creates a scalar driver or rollback session.

`ShuttleActionSession` owns a latest desired tier, an issued-command estimate, generation
and cancellable timer. Initial baseline and same-direction slowdown use stop followed
by a provisional 100 ms restart gap; repeated direction keys use 40 ms spacing. Reversal
bypasses that increment gap. Every timer recomputes from the latest request. Neutral,
release and cancellation invalidate stale callbacks before cleanup; there is no replay
of a precomputed key batch. Deterministic tests inject a clock, scheduler and transport.

`InteractionController` owns the live session on the main queue, captures one process
context and uses `KeyboardShortcutExecutor` for foreground/Accessibility checks before
each targeted down/up pair. Sparse tier changes retain FIFO ordering outside the scalar
coalescer; terminal cleanup cancels timers. Execution disable may still stop an owned
foreground operation. A separate focus-generation permit invalidates queued writes immediately. Workspace
activation notifications cancel a held shuttle contact,
including when no new touch frame arrives. Foreground loss sends no cleanup key and
returning cannot resume that contact. Native playback is not read back: requested-tier
feedback and a post receipt are not proof of the requested speed. The SDK/recognizer
have no Resolve connector dependency. Timing constants apply only to shuttle transport.

Current focus protection is process-scoped: `ActionContext` captures the foreground PID,
`shuttleFocusPermit` invalidates queued work on application activation, and
`KeyboardShortcutExecutor` checks the PID and Accessibility before targeted key pairs.
This path does not inspect the focused AX element/window, editable or secure text,
modal dialogs, Resolve page or active viewer. A targeted key request is not proof that
the timeline received it. Stop/cleanup uses the same unverified in-App focus scope.

#### Shared execution feedback

The targeted keyboard executor's `ActionResult` is preserved through shuttle transport;
its existing receipt/status and error-message mapping remain the common command result.
`ShuttleActionSession.Failure` retains the failed command, command/completion phase, original
result, optional cleanup result and unconfirmed-stop flag. The session retires and cancels
timers before cleanup or its exactly-once callback. A failed stop is never retried; a failed
direction may attempt one eligible foreground cleanup stop. Cleanup success never erases
the original failure. Suppression remains quiet and distinct from a transport failure.

`InteractionEngine.contactID` identifies the live contact. `executionFailed(contactID:)`
terminates only a matching active contact, using the existing cancellation/finish effects
without resetting the held-contact boundary. Subsequent motion cannot restart it before
release. Controller retires the corresponding presentation and ignores queued tier/HUD
updates. The existing coalescer's terminal drain discards pending presentation, and haptics
are reset. Delayed results from a previous contact cannot cancel a new one.

`InteractionController` receives the session failure and uses the existing `showActionFailure`
path shared by one-shot Actions and scalar terminal failures. It waits for gesture UI cleanup
before presenting, including a failure emitted synchronously by release-time `finish`.
The existing feedback generation, contact identity, execution permit, foreground PID and
shuttle application-generation ticket prevent stale/background feedback. The existing
foreground observer also expires shared action feedback when the App changes. A successful
submission is still requested, not observed speed or stopped playback. A failed terminal
stop asks the user to check playback in the target App; foreground suppression never adds
a background stop attempt.

`ActionFeedbackSubject` lets the same `ActionFeedbackController`/`ActionFeedbackView` display
an authored Action or a localized operation label/icon. Shuttle has no fabricated saved
Action, separate window or notification service. Failure panels reserve space for bounded
multiline details; normal no-detail previews retain their compact size. SDK-authored Action
definitions continue through the native executor and its internal ActionResult; authors do
not implement feedback callbacks. Storage, SDK schemas and scalar progress/rollback paths
are unchanged. No extension-specific callback or public feedback format was added.

#### Focus evidence and planned boundary

The [selected focus contract](GESTURE_CONTRACT.md#selected-focus-policy-not-implemented)
owns candidate allowed/blocked/unknown semantics and native-target scope. Full focus
architecture is deferred after the small feasibility validation; it is not a prerequisite
for ordinary SDK shortcut execution. If implementation is
selected later, a possible boundary is a read-only platform focus inspector, an immutable
observation/decision supplied by App composition, and a contact-scoped admission/ownership permit consumed by the shuttle
session. Core must not import AppKit/AX or guess a Resolve panel from geometry. Ordinary
one-shot shortcut Actions retain their existing behavior; shuttle focus restrictions must
not globally prevent intentional typing/copy/paste shortcuts in other Actions. No inspector,
classifier, notification integration or new runtime permit is implemented by this decision.

Resolve 21.1.1 Edit-page fixture observations establish the following limited evidence:

| Observed context | Native AX evidence | Limit |
| --- | --- | --- |
| Initial main UI, uncontrolled panel | Focused AXSplitGroup, no returned identifier; standard non-modal focused window | Not evidence of a known playback region |
| Media-pool search field | AXTextArea, writable value; one intermediate focused-element query returned cannotComplete, a later sample read successfully | Main window stayed non-modal even during text input |
| Project Settings, non-text control focused | AXMenuButton; focused AXWindow had AXModal=true and AXUnknown subrole | A non-text focused control is not sufficient to allow playback |
| Project Settings search | AXTextField, writable value; window remained modal | Text and modal reasons can coexist |
| Source viewer selected via native Active Panel Selection | AXGroup; no returned identifier | No unique viewer identifier established |
| Timeline viewer selected via native Active Panel Selection | AXGroup; no returned identifier | Same generic role as source; do not infer viewer identity from role |

The main window's own AXFocused flag was false while the process and focused-element
references identified Resolve; the application's focused-window query is the relevant
reference. An empty AXWindows list was also observed alongside valid focused-window data.
Keep attribute errors, optional absence and actual false values separate. These snapshots
are read-only evidence, not a complete classifier or J/K/L playback test. The native panel
commands were used manually to label fixture samples, not added to the product's execution
pipeline. Search was closed, Project Settings cancelled without saving, and timeline-viewer
display restored. Secure-entry, numeric inline editing, dual-viewer layouts, other locales,
other pages and focus-notification reliability remain unqualified. Local evidence is under
`.build/resolve-input-validation/shuttle-focus-policy/`.

[Apple's modal attribute](https://developer.apple.com/documentation/applicationservices/kaxmodalattribute)
describes window modality, while
[attribute writability](https://developer.apple.com/documentation/applicationservices/1459972-axuielementisattributesettable)
reports whether a value can be modified. Neither is a timeline-focus API. The SDK's
[AXValue definition](https://developer.apple.com/documentation/applicationservices/kaxvalueattribute)
also includes scrollers, so writable value must not be treated as synonymous with text input.

A subsequent small probe performed five read-only samples per labelled state without
activating Resolve. With Resolve manually brought to the foreground, app-local focus/window
reads succeeded in all five samples for each of: an uncontrolled normal Edit context
(AXSplitGroup/non-modal), focused media-pool search (AXTextArea/non-modal), Project Settings
search (AXTextField/modal), and its non-text list (AXList/modal). Expanding search without
focusing its field retained AXSplitGroup; field visibility alone is not editing evidence.
System-wide focused-element reads returned cannotComplete in every sample, even with the
foreground PID confirmed. App-local success must not be represented as coherent system-wide
focus verification. Earlier search samples taken while another process was foreground are
excluded from foreground acceptance. Process-invocation durations are not runtime query
latency measurements. Local evidence is under
`.build/resolve-input-validation/focus-small-validation/`.

This is limited feasibility evidence, not production reliability, transition/race coverage,
a J/K/L delivery test or an allow classifier for generic groups. The automated rename entry
attempt did not establish editing; the user stopped further testing before a manually
confirmed rename sample. Search was closed and Project Settings cancelled without saving;
no text, shortcut playback, product code or stored configuration was changed. Full focus
architecture and further edge-case testing are deferred. SDK shortcut authors continue
using the existing simple command contract; any later shuttle-specific guard belongs in
the native executor/session composition, not every trigger or extension's payload.


`App/InteractionUpdateCoalescer` retains only the latest track presentation, delivered
at approximately 60 Hz on the main queue. The interaction queue owns scalar-driver
admission and terminal submission, forwarding movement directly to `App/ContinuousActionDriver`
without a main-queue hop. The driver owns scalar-session creation, reads, writes and rollback
on one shared `ContinuousActionWorker`, which constructs a private serial queue and checks
its queue at execution boundaries. Device updates have a minimum completion-to-start
interval: 1/30 second for volume and 1/60 second for brightness. The first update is
immediate; subsequent movement replaces one pending absolute displacement, including
while a provider call is in flight. Slow providers never accumulate a queue of writes.
One weak delayed drain enforces the interval without retaining completed sessions.
Progress has a separate latest-value mailbox with at most one pending main-actor delivery;
a busy UI neither gates device progress nor accumulates historical readouts.
Coalescer callbacks, progress and terminal receipts are typed main-actor callbacks;
arbitrary scheduling closures are not accepted. Release retains the latest submitted
displacement even if a drain has already taken it, and finalizes on that same worker
without waiting for the cadence timer or main queue; cancellation prevents pending replay.
The session checks the live permit again after ownership reads and before writing. UI
progress carries contact identity and cannot reopen the HUD after completion. UI retirement
is queued before worker finalization can queue a terminal receipt; contact identity and
the presentation generation captured at contact start reject obsolete failure presentation. A separate,
exactly-once terminal receipt reports committed value, cancellation rollback (unchanged,
restored, ownership/access skip or write failure), or commit failure with rollback result.
Terminal failures may show a notification only while their presentation generation is
current; stale receipts remain diagnostic evidence and cannot cover a newer gesture.
Driver lifecycle is active, finishing with commit intent, then finished. Session update
requires an explicit validity closure, checked before reads and again before writes. Recognition, haptics, input policy and terminal events retain their original order.
A terminal event discards pending presentation and invalidates its scheduled delivery. Valid
continuous release flushes the driver's latest position before completion; cancellation drops it
and restores only while the session still owns its successful writes. Each retained update
rechecks the captured execution permit and Profile context, and control checks live policy.
There is no delayed scalar-write retry after completion or target recapture.
`FeedbackPanelHost` retains observed content by explicit identity and replaces its root only
when identity, plan or clipping changes. Value-based content remains replaceable. Unchanged
window frames and already-visible panels avoid repeated placement/show calls; hiding clears
all rendering identity state.

`ContinuousActionSession.ValueProvider` captures identity, availability, read and absolute
write closures. CoreAudio and DisplayServices adapters supply captured audio/display
targets through App composition. The session receives only a captured provider and owns
mapping, ownership checks, identical-output deduplication and restoration. Session creation
distinguishes unsupported Actions, unavailable targets, unreadable initial values and invalid
mapping. Executor results separately identify suppression, disabled Actions and local setup.
CoreAudio captures supported read properties and writable properties once per gesture,
preserving their preferred/fallback order. Updates still query device availability and
read actual volume for ownership before writing; they do not cache the observed volume.
HAL reads/writes report target loss themselves, avoiding duplicate availability probes
inside those calls. A normal supported-volume update uses one availability read, one
volume read and one write; failed preferred properties may require fallback calls.
Capability changes fail through the captured operations rather than recapturing or
redirecting the target. Starting never writes; target capture is followed by another validity/policy check. Each
continuous update checks contact validity and policy; cancellation retains the session's
ownership check and never restores over an external change. SDK descriptive metadata exposes this contract without a third-party runtime
registration API. Debug Mode suppresses execution while recognition/preview remain active.

The Command Dial renders exactly the enabled, configured one-shot actions referenced by the resolved Dial, up to five; removed actions are never filled with defaults. Its bubble positions and rotation quantization use the same action count. Import/export, models, and gesture definitions do not depend on SwiftUI. The only private platform interfaces are isolated in Platform and the optional backdrop/brightness adapters.

Window Preview and execution accept only `NativeWindowRequest`, with explicit validity
and absolute deadlines at the Engine boundary. The Executor starts the budget at
admission and uses the Engine's monotonic clock through queue wait and operation phases.
`NativeWindowOperation` supplies the shared target/permission/focus/deadline checks.
Preview delivery rechecks contact validity and deadline on the main queue; `expired`
clears the footprint and remains retryable on the next presentation. Confirmed unavailable
or missing-history results remain distinct. A delayed execution receipt reports the
observed operation outcome rather than treating main-queue delivery delay as another write.
The Executor cancels its lifecycle timer and removes its termination observer on release.
Command conversion happens at callers; no command-only native execution overload remains.

Application actions keep their exact target bundle identifier in the Action; Profile
identity and inheritance alone control where the action is available. Settings helper
composition supplies a cancellable application catalog with names and bounded 64-pixel
icon snapshots. The action editor searches this injected catalog and uses the normal
persist-before-publish mutation; it does not open the Profile application dialog or query
live workspace services in View.body. App icons use the existing portable icon format,
without introducing a new schema or external image-import path. `ApplicationCatalogModel`
coalesces same-target scans and owns cancellation plus reply generations. Changing target,
leaving the application action or closing the editor invalidates older results. Action
names/icons/status come only from this catalog; Profile icon caches do not supply action
metadata. Closing the choice popover cancels its waiter, while the shared editor scan can
finish for the target row. No raw bundle-identifier text editing route remains.
The favorite-App dial entry is a user-authored configuration flow, not a bundled template
or persisted preset identity. It collects one to five unique targets in user selection
order, reuses eligible enabled application actions without rewriting custom names/icons,
and creates only missing actions. SettingsFeatureModel commits the actions and selected
Profile's dial together; an inherited App dial becomes an explicit override. Other actions,
gestures, Profile identities and the dial's haptic preference are preserved. Empty, duplicate
or oversized selections cannot commit; no default applications are inserted.
Dial Detail separates single-action additions from quick configuration. App and Raycast
configuration remain reachable at full capacity; subpages return through the same typed
path. Raycast configuration selects up to five enabled, connected Actions in selection
order, then explicitly applies them to the captured Profile ID. Entering a page or creating
a Raycast Action never replaces a Dial. Both builders clear preset identity and preserve
haptics, enablement and unrelated Actions; no implicit Raycast preset writer remains.
Settings submission ownership is divided by scope:

| Owner | Responsibility |
| --- | --- |
| `SettingsDocumentModel` | Admit one configuration write or import at a time, send the observed base to the store, publish only acknowledged values, and expose global storage/conflict errors. An external echo of the acknowledged candidate is accepted; a different newer configuration is retained and the pending completion is rejected. |
| `SettingsSubmissionLifecycle` | Admit one submission per visible visit, distinguish local validation/persistence failures, and run successful completion inline only for the current, uncancelled visit. It owns neither storage nor an input queue. |
| `ActionEditingSession` | Preserve the live Action editor's existing draft and serialized/coalesced pending input. Its edit batching stays separate from one-shot submission admission. |
| Views and captured contexts | Own drafts, browsing/cancel and the successful navigation/close intent. Edge callbacks capture the originating Profile ID rather than consulting a later selection. |

`SettingsFeatureModel` remains the feature facade: it captures operation/review contexts and
routes candidates to its document owner. Its composition dependencies are private. The pure
`SettingsNavigationState` owns navigation/preview selection and reconciles against document
snapshots without performing writes. Named creation/import/enablement operations are separate
from navigation intents. Editors receive a narrow capability value, not persistence or the
entire Settings dependency container. `SettingsObservationModel` owns diagnostic model lifetime;
the window composes feature workspaces and sheet content without managing individual transports.

Edge parameter edits, value-range/recommendation/reset edits, quick configuration and
confirmation pages reuse the same submission lifecycle. Button admission occurs before
the Task is scheduled; async callers may await the same lifecycle directly. Rapid repeated
one-shot submissions are suppressed rather than queued. Range input and preset/reset share
one page's admission and persistence feedback; semantic policy reasons remain presentation.
Entering/leaving a page resets local feedback and invalidates old completion; an already
accepted write still finishes in its persistence owner. Task cancellation does not undo a
saved write. Current Model cancellation/publication and store conflict rules remain intact.
Only the current visit may clear its saving state or navigate, and success completion stays
inline after that check. Import retains its existing transport-specific apply path under
the Model write guard; its acknowledgement dismisses only the original import sheet.
Cancelling an unsubmitted draft does not write, and rejected submissions allow explicit retry.

macOS Shortcut targets retain their exact library name in the existing Action contract;
Profile identity controls applicability independently. Settings composition injects the
library catalog. The editor searches it through a shared setting row and supports explicit
refresh; cancelled or superseded loads cannot publish. Catalog failures preserve process
capacity/timeout/launch causes, nonzero exit diagnostics and output truncation; incomplete
lists are never published. The pure process-result mapping has no main-queue requirement. Missing/renamed targets and duplicate
names require reselection or renaming in Shortcuts, never a guessed replacement. Execution
loads the current library and rechecks validity before invoking the selected target.

One-shot system requests use completion callbacks. `ApplicationActionExecutor` resolves
and opens an App through LaunchServices with validity checks before handoff. Running Apps
use the same foreground open request, preserving their normal reopen/window presentation
instead of bypassing it with a bare activation. The request reuses an existing instance and
does not hide it. Window choice remains owned by the target App and macOS. Its successful
foreground change is intentional; accepted completion is not rejected because the source
Profile moved. Acceptance is not observed foreground/window completion.
URL and Raycast handoffs report `requested`. Process-backed Shortcuts, local commands, shell commands and
AppleScript report observed exit results: zero is `success`, nonzero retains bounded stderr
and an exit diagnostic; launch, capacity and timeout failures remain distinct.

`CommandProcessRunner` owns up to eight concurrent children on Dispatch workers, keeping
blocking process/pipe work off Swift's cooperative executor. It drains
both output streams with a 256 KiB retention limit per stream, and uses monotonic deadlines.
Library listing has a 15-second budget; local commands have a ten-second budget and
other process Actions have a 300-second budget. `SystemActionAdapter` passes local-command
executable/argv directly to the runner after the ordinary eligibility checks; Settings
only edits and reviews the payload. `SpiraExtensionIO.LocalCommandDependencies` owns
read-only file availability checks shared by the author CLI and Settings live composition.
The feature model receives an injected missing-path check; previews never read the file
system. Import context performs pure exact-path rebinding on newly selected Actions before
validation. Review and confirmation check availability without invoking the process runner.
Author packages do not introduce another runtime. Cancellation
or timeout terminates only the owned local process and escalates after one second if needed;
it cannot undo completed Shortcut effects or guarantee cancellation of system-owned work.
App/helper shutdown stops admission, cancels owned children and waits for their cleanup.
Shutdown waiting is deliberately non-cancellable once cleanup starts: continuations resume
when the final owned operation releases, without a cancellation-sensitive polling loop.
The runner has no Action/Profile/presentation policy; adapters translate its result, and
App composition supplies its lifetime. Main App termination awaits the Settings helper:
normal termination gives the helper five seconds to drain its own runner, then force
termination is a bounded fallback with up to two seconds to observe exit. Pending launch
replies use the same policy; shutdown callers share one non-cancellable cleanup task.
No sequences or extra SDK fields are introduced.

Action-library dependencies come from `SpiraConfiguration.actionReferences`: one typed
projection of direct and inherited gesture/Dial assignments, including disabled Profiles,
gestures and dials. Both Detail/editor presentation and deletion use this projection;
Deletion resolves the current action
by ID, rejects any assignment and commits only the action removal. This is an internal
mutation boundary, not a global configured-action list in the Content Library.
`SavedActionPreset` is a named value snapshot in the configuration collection, outside
the normalized execution Action index. `ActionCompositionView` owns selection and local
drafts; `SettingsFeatureModel` owns explicit collection mutations and placement commits.
Instantiation creates fresh identity and strips source slot metadata; placements store no
preset reference. Collection-only revisions may coexist with a captured placement draft,
while all other configuration changes retain stale-save rejection. Native storage,
validation and full-backup sanitization include the collection; gesture recipes retain their
separate Content Library and resolution path.
`ActionEditingSession` serializes live editor saves and coalesces pending input to the latest
draft. Accepted edits drain for their captured action after departure; visit identity prevents
old replies from replacing a new draft or feedback. Failures retain the latest draft for
retry; ordinary close/dismiss waits for accepted edits. Detail deletion uses the shared
`SettingsSubmissionLifecycle`, and editor presentation is synchronous and ID-validated.
The editing Sheet submits content while preserving the owner's latest enablement metadata.

`GestureSourceEdits` owns package-template application and conversion to a custom gesture.
Applied settings and copied Actions remain independent of package source management.
The native configuration reader rejects obsolete fields at the read boundary under the
[version contract](GESTURE_CONTRACT.md#current-versions-and-rejection-policy).
No personal gesture-template model, library, mutation or writer remains.

Settings recovery dialogs belong to `SettingsLiveComposition`, which delegates bounded
file reads to `ConfigurationDocumentReader`. The owner prepares and validates native
backup bytes against the reviewed disk revision, then atomically confirms the retained
candidate. The document payload budget applies to read, encode and decode, while
transport framing has its own limit.

## Specialized implementation references

| Concern | Reference |
| --- | --- |
| Trigger geometry, coverage and taps | [Triggers](reference/GESTURE_TRIGGERS.md) |
| Relative scalar mapping and provider ownership | [Value controls](reference/VALUE_CONTROLS.md) |
| Settings, components and Canvas | [UI workspace](reference/UI_WORKSPACE.md) |
| Model rendering and real-touch diagnostics | [3D architecture](reference/TRACKPAD_3D_ARCHITECTURE.md), [Passive touch display](reference/UI_WORKSPACE.md#trackpad-presentation-and-real-contacts) |
| Raycast launch, slots and transport | [Raycast authoring](reference/RAYCAST_AUTHORING.md), [companion](reference/RAYCAST_COMPANION.md) |
| App lifetime and permissions | [App entry](reference/ONBOARDING_AND_APP_ENTRY.md) |
| Package loading and adaptation | [Package reference](reference/EXTENSION_IMPLEMENTATION.md) |

## Verification

`project.yml` owns target membership. The SDK is a separate Foundation-only package;
native folders remain responsibilities shared by the main and Settings-helper app targets,
not independently compiled modules. Explicit entrypoints determine which process starts live services. Architecture guards check selected boundaries; do not assume folder layout alone
enforces every dependency.

`SpiraCoreTests` compiles the restricted interaction graph and injected action-session
rules with tests under `SpiraTests/Core/Isolated`, without presentation or live host sources.
Continuous value ownership/rollback, Shuttle command pacing/completion and execution
suppression use the same dependency boundary as interaction compilation: value contracts,
injected providers and injected time. They share the existing Core target, while keeping
separate gesture/actions owners. The real action executor, platform providers and App driver
remain outside this graph; their collaboration tests stay in `SpiraTests`. Configuration,
package/default-profile fixtures and event interception likewise stay with their collaborators.
Dial quantization/handedness/sensitivity and input readiness/permit rules use explicit
value fixtures in this same Core graph. The touch-readiness value type joins the graph;
it does not start input or query hardware. Profile fallback, resolved defaults, local-action
snapshots and visual/runtime collaboration remain Integration tests with real bundled
configuration. Gesture preference persistence stays with PreferenceStore's temporary
UserDefaults tests. No alternate default assembler or bundled-data copy is used by Core.
Single-instance arbitration, three-contact release detection and launch-mode selection also
share Core's explicit-input boundary. `Domain/Startup/RuntimeLaunchPolicy.swift` owns pure
selectors in the existing RuntimeEnvironment namespace; its App extension reads ProcessInfo.
CGEvent release admission and private preference exposure remain adapter/contract checks in
`SpiraTests`, separate from the policy permutations.
`SpiraSDKContractTests` imports only the Foundation contract product. Package IO and
host-client tests have their own dependency targets.
`SpiraFrontendTests` groups effect-free Settings visit/draft coordination and Presentation
layout, interpolation, camera fit and motion calculations. These responsibilities retain
their own source/test layers and module owners while sharing one dependency boundary:
Foundation/CoreGraphics/Observation/SIMD and the SDK contract product. The target excludes
AppKit, SwiftUI, RealityKit, resources, stores, IPC and live executors. Pure
component geometry, page-swipe admission and canvas sizing have their own source files;
UI consumers still use those same types. No alternate production implementation is provided
for testing. Settings model transactions, editor/service wiring, window/page hosting and
rendering lifetimes remain in the mixed target and exercise their actual collaborators.
Raycast draft validation and shortcut-recording admission also use this frontend boundary;
the AppKit recorder still exercises first-responder/key-event delivery in `SpiraTests`.
Preference validation through UserDefaults, icon-visibility persistence, profile-file failure
and revision handling, import/export, and Settings socket/acknowledgement flows remain
Integration checks in `SpiraTests`. The preference allowlist's storage behavior belongs
beside `PreferenceStoreTests`, rather than inside the socket/service suite. Extracting
these storage collaborators into Core/frontend would weaken those dependency boundaries.
The frontend also owns canvas/content/window-placement geometry and sampling capability
with the pure preference-definition contract. Layout tests pass rectangles and values;
real stage-to-renderer composition, masks, symbols and window/scene lifetimes retain their
platform collaborators. The source closure excludes preference storage and system dialogs.

Retain the following collaborations in the mixed graph when reviewing future tests:

| Responsibility | Reason to retain the real graph |
| --- | --- |
| Native configuration/packaged resource contracts | Exercise actual native validators, bundled definitions and version rejection; do not create an alternate default configuration for isolation. Disk preservation and template apply/save checks belong in Integration. |
| Configured gesture, Profile and adapter integration | Verify default assignments, captured configuration, interception, provider receipts and imported actions together. Core owns explicit-input policies; Integration owns their configured consumers. |
| Editor, onboarding and diagnostic feature orchestration | Exercise real document admission, acknowledgements, cancellation, observation and localized/transport types. Injecting side effects does not remove these source dependencies. |
| Persistence, package delivery and IPC | Retain actual temporary files/UserDefaults, sockets, revision checks and process framing. Their IO/client products stay outside Core/frontend. |
| Asynchronous action and haptic drivers | Verify actual queues, flush/release and delayed delivery in the App graph; their primary owner is actions. Keep the lower policy permutations in Core. |
| Runtime projection and platform rendering | Keep typed stage/configuration-to-view composition, AppKit image/layer APIs, localized resources and real view/window/scene disposal with their collaborators. Small value-only projections do not justify pulling the whole domain into frontend. |
| Explicit diagnostics | Keep store contention opt-in. Ordinary CLI discovery excludes them regardless of ambient diagnostic environment variables. |

These rules determine admission, not a requirement to reduce the mixed target to zero.
Source membership, attributed imports, package products and shared scheme TestActions are
validated independently of directory names. Broader module selections retain collaborators
across layers and execute each selected method once; shared filenames must not erase
an action adapter's ownership or a Settings projection's consumer coverage.

Remaining unhosted `SpiraTests`
still compile selected production sources directly; test directories alone do not isolate
those dependencies. The project-owned test boundary guard verifies source membership
and product dependencies alongside the existing negative Core compilation probe.

The unhosted tests compile production sources without launching the menu-bar app or
registering live input. Use [development operations](DEVELOPER_STORAGE.md) for managed
builds and tests. Provider/system interactions and rendered UI still need actual device
or Canvas evidence. Current acceptance priorities belong only in [Roadmap](ROADMAP.md).

## Offline gesture access

The App and helper contain no activation service. The interaction engine accepts
configuration and contact input independently of commercial state. Settings IPC
version 12 drops the previous license commands and snapshots. Old clients must
reconnect using a matching helper. No migration reads or clears old credentials.
The [gesture contract](GESTURE_CONTRACT.md#gesture-timing) owns recognition timing.

## App updates

`App/AppCoordinator` owns `AppUpdateService` and starts it after runtime composition.
The service retains Sparkle's standard updater/controller and observes update availability;
SwiftUI App commands supply localized manual checking. It starts only
with a configured HTTPS feed and a valid Ed25519 public key and never in a preview host.
All ordinary Debug/Release builds use the same production feed and public key from
`release/distribution/update-settings.json`, included directly by XcodeGen and read by
the release tools. The App pre-build gate rejects missing/non-HTTPS feeds and invalid
Ed25519 keys. Archive/rehearsal builds may explicitly override the feed and are verified
against their selected target. Preview and XCTest hosts do not start the updater;
there is no separate development product with updates disabled.
Stable is Sparkle's default channel and the only channel currently enabled by the App.
Settings and App menus do not expose beta opt-in. The stored beta preference and private
transport remain for future use, but startup ignores that preference and the Sparkle
delegate always returns no additional channels. A higher installed beta build is not
downgraded; it waits for a newer stable build.

`AppUpdatePresentation` owns mirrored fields and command forwarding without importing
Sparkle. The helper uses that type; only the main process constructs `AppUpdateService`.
Receiving a snapshot suppresses command echoes.

The updater does not migrate configuration. Sparkle owns binary
installation/relaunch; existing configuration readers own stored state. Signed/notarized old-to-new installation and permission continuity remain physical
release acceptance in the [roadmap](ROADMAP.md#p3--standardized-release-system).
The [release pipeline](reference/RELEASE_PIPELINE.md) owns signing, feed publication,
transport and website handoff.

Settings IPC messages and injected presentation ports (including Trackpad Test) belong to
`Configuration/SettingsContracts`, outside the gesture Core. Portable action slots
remain in `Domain/Actions/GestureActionSlot`; process startup flags belong to
`App/Startup/RuntimeEnvironment`. `Configuration/GestureSourceEdits` builds template
apply/copy/save/bind candidates without persistence or navigation. `SettingsFeatureModel`
captures operation contexts, `SettingsNavigationState` owns selection, and
`SettingsDocumentModel` owns global errors and the persist-before-publish transaction.

`ActionFunctionCatalogView` discovers functions by category/search and filters through the
shared ActionRegistry capability contract. `ActionPlacement` captures Profile, interaction
and position; `ActionCompositionView` owns a sheet-local typed route array for categories,
search results, copy sources and function settings. `UI/Layout/SpiraFlowHost` connects
that single history to shared page chrome and `SpiraPageStack`. Gesture Detail and Dial
subpages use the same stack with their own typed routes. There is no nested native
navigation stack or global router. Each flow page declares its title through
`spiraFlowPage`; Back pops its feature path, while Cancel ends the entire draft flow.
`SpiraPageStack` owns the 0.30-second trailing-edge push/pop transition, opaque page
surfaces, clipping, stable page identities and covered-page input/accessibility gating.
Covered pages stay mounted to retain local state and scroll position. A page-active
environment value cancels pending search focus while covered and restores it on return;
Reduce Motion substitutes a 0.12-second fade. Gesture Detail and Dial opt into the
stack's interactive Back callback using the same feature-owned guard as their buttons.
The stack owns temporary swipe progress and settles it before invoking Back once;
cancellation never mutates the path or submission visit. Its transparent AppKit bridge
owns a window/bounds-scoped local event monitor and window observers, removed on
native-view detach/dismantle or window close. Horizontal admission locks the scroll axis;
claimed momentum is quarantined until a fresh physical gesture. Route/availability
changes, other input, resizing, resignation and teardown invalidate pending returns.
Reduce Motion uses interactive opacity, and completed returns suppress the ordinary
pop transition to avoid a second animation. Native controls and modal presentation
remain SwiftUI components. `UI/DesignSystem/SpiraPageChrome` owns page/context headers
and action bars, including standard/compact density and trailing header accessories.
`SpiraPickerSurface` owns the header/body/optional-footer layout for native popovers;
`SpiraInspectorHeader` owns title/summary/accessory presentation for selected library
items. Neither component owns navigation or a feature model. Form confirmations and
batch-setup application stay outside scrollable content; the batch feature reports its
submission state to the owning Dial header to disable Back during an accepted write.
Library inspectors own their scrolling content and fixed template application bar;
main workspace navigation and selection stay separate.
`SpiraSearchField` owns the shared input/entry geometry, clear affordance and cancellable
focus request; features retain search text and filtering. Page chrome knows no Profile,
Action, persistence service or validation rules. Save remains a feature transaction; the
shared action bar only presents the supplied actions and busy state. The Settings/Canvas
architecture check rejects feature-state or live-service dependencies in these shared components. Drafts and search text survive back navigation within
the sheet; the search control sits outside scrolling lists with space for its native focus ring.
The main workspace selection/navigation remains separate. Confirmation checks the
captured configuration, copies inherited settings when needed and persists placement and
Action in one transaction. The existing editor's field services remain injected and inert in
Canvas. Function discovery is available at action positions; the Content Library only
opens the optional-package list or a selected package detail. The retired mixed-list
`ContentLibraryView` is compiled only in Debug for explicit preview/test scenarios and receives browse
bindings without Profile dependencies. `SettingsNavigationState` retains its scope, query
and `TemplateLibraryItem` independently of the selected App through the feature facade. `GestureApplicationContext`
captures source identity, definitions and configuration after Use is pressed;
`GestureUseView` owns a sheet-local App/position/review path. Review construction uses
`GestureSourceEdits` without persistence. Confirmation rejects changed configuration,
changed definitions or a departed use flow, then submits one candidate through the normal
persist-before-publish transaction. Only accepted completion navigates to the chosen
Profile/gesture. Applied gestures remain independent snapshots. Configured instances are
edited at their positions. `ActionReference` remains a diagnostic
projection of direct/inherited use, not an editing or global ownership mechanism.

Shortcut recording presentation lives in `UI/Settings/Actions/ShortcutRecorderView`,
with pure recording state in `UI/Settings/State/ShortcutRecordingState`. It installs
no global event monitors. `ShortcutTestTransport` is an inert-by-default Settings
port; `App/Settings/ShortcutTestService` owns asynchronous test coordination and test
eligibility; `SettingsLiveComposition` supplies captured-target activation and event
delivery. Production Settings requests testing through the authenticated owner
socket; the helper never posts keyboard events. The owner delegates to the normal
ActionExecutor, preserving target, Debug and eligibility checks.
`Platform/Actions/KeyboardShortcutExecutor` validates foreground/permission immediately
before posting one pair directly to the captured PID; injected posting keeps native
unit tests free of real keyboard effects. Bundled shortcut
recipes are ordinary JSON in `Resources/Extensions/shortcuts`, with localized host
presentation and BuiltInName provenance supplied by the existing adapter. The package is
presented by purpose as Browsing and navigation, retaining its existing package/provider,
operation and template identities. Back/forward, tab switching and zoom send declared key
combinations; effects depend on the foreground App and its keyboard configuration.
Template descriptions state those assumptions without claiming a verified App support list.
App applicability remains owned by Profiles; content labels are not execution restrictions.
No package/operation/template supported-App field or App-dependent shortcut dispatch is added.

Action editor fields that fit a row use `SpiraSettingsRow`; `ControlRow` is reserved
for wider controls beneath the label. Symbol popovers and typed selection menus share
`SpiraSettingsSelectionLabel` trigger geometry. `SpiraSettingsSelectRow` owns settings
choice presentation; platform Picker chrome is not used for Action type, window command
or window alignment choices. Segmented source/tab controls remain separate semantics.

App identity belongs exclusively to Profile: one exact bundle identifier per App, with
one global Profile supplying inherited data and fallback routing. Configuration validates
unique App identities and explicit custom/disabled edge states, then resolves inheritance.
SDK `ProfileGestureMode` describes the three App edge states without platform dependencies.
`AppProfile` owns mode transitions and binding writes; Settings only supplies the inherited
edge and coordinates validated persistence. Import/export owns snapshot materialization
and private-action redaction, using Profile mutations rather than a separate state model.
`ResolvedInteractionProfile` supplies one immutable contact snapshot to InteractionEngine.
Its `ProfileApplicationContext` governs queued presentation and dispatch, including the
global fallback's exclusion of Apps claimed by enabled App Profiles. The Core receives
one Profile provider rather than independent gesture and Dial providers. Settings has
one production helper composition and a memory-only Canvas composition. The Content
header selects global or an App and adds App Profiles; gesture inspectors own the
inherit/custom/disabled choice and behavior editing. No scope editor or include/exclude
policy remains. Profile identity and inheritance follow the
[gesture contract](GESTURE_CONTRACT.md#application-applicability).

### Authored appearance display

`ContentAppearanceState` captures optional authored icons and the complete originating
package palette. Operation edits preserve this value; source updates/removal leave it
unchanged. No local appearance editor, OS-image persistence, reset state or compatibility
reader exists. The [gesture contract](GESTURE_CONTRACT.md#shared-icon-and-palette) owns
inheritance, SVG admission, semantic-state behavior and current version boundaries.

## Monochrome icon boundary

The Foundation SDK admits symbols and immutable `ExtensionSVGIcon` values. Its bounded XML
and path parser validates once and normalizes arcs to cubics; native `SpiraSVGGeometry`
converts those commands to Core Graphics paths and clips every fill to the fitted declared
viewBox. The SwiftUI Canvas uses native display-list fills of those retained paths,
including fill rules and per-glyph clipping, so opacity and Liquid Glass composition retain
SVG ink. It does not bridge each fill through `GraphicsContext.withCGContext`.
No native SVG parser, converter, raster intermediate or persistent asset store is added. `SpiraIcon` draws glyphs; `SpiraSettingsIcon` owns the 17/32 glyph/tile ratio.

`IconVisualState.resolve` normalizes error, effective enabled state, waiting and selected
facts once. `SpiraSettingsRows` owns the decorated foreground/background pair mapping;
`FloatingFeedbackStyle` owns the fixed-dark HUD mapping, with no palette input. Both return
`IconVisualStyle`; callers apply glyph opacity once and retain motion opacity separately.
DesignSystem has no dependency on HUD controllers. Platform App imagery remains an injected
presentation lookup prepared in helper composition, including discovered/chosen candidates.
Picker identities and application-Dial mutations carry no image payloads.

`SVGIconGeometryCache` retains successful immutable portable geometry, keyed by exact source.
NSCache admission uses 128 entries and 2 MiB with deterministic cost
`UTF-8 source bytes + 64 + 16 × paths + 16 × commands + 8 × scalars`; the four viewBox scalars
and every normalized coordinate count. Over-budget entries remain usable by an active owner
but are not cached. NSCache may evict earlier; this is not a process-memory ceiling.

`PreparedIconGeometry` retains native paths independently for each active presentation.
Dial/Edge prepare all snapshot icons before movement; selection changes reuse
paths even after cache eviction. Settings glyphs retain local geometry for their source.
Hide/replacement releases Edge/notification values. Dial retains its values through exit
animation, then `clearVisuals()` empties presentation and geometry under the existing
dismissal identity guard. The controller accepts an injected model/preferences; its
appearance scope uses that same store. The actual stale-dismissal callbacks are exercised
by the [signed isolated Settings integration](DEVELOPER_STORAGE.md#full-settings-helper-integration),
after memory sampling and before owner-loss acceptance.
