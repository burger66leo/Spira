# Documentation entrypoints

The current authoring boundary supports centered one-shot and Volume/Resolve Shuttle
Edge gestures plus an independent Dial. The [route contract](GESTURE_CONTRACT.md#supported-routes)
owns availability; the [Roadmap](ROADMAP.md#authoring-scope--implemented-boundary) distinguishes
implemented authoring from remaining physical and publication acceptance.

| Task | Start here |
| --- | --- |
| Install and try Spira | [English](../README.md) · [繁體中文](readme/zh-Hant.md) · [简体中文](readme/zh-Hans.md) · [日本語](readme/ja.md) · [Français](readme/fr.md) · [Italiano](readme/it.md) · [Deutsch](readme/de.md) · [Español](readme/es.md) |
| Build and contribute | [Contributor build](../README.md#build-from-source), [contributing](../CONTRIBUTING.md), [security](../SECURITY.md), [notices](../NOTICES.md) |
| 釐清範本、SDK、CLI、App 與網站的分工／待決策 | [作者入口與交付總覽](ARCHITECTURE.md#authoring-entrypoints-and-delivery) |
| Decide product priorities and release acceptance | [Roadmap](ROADMAP.md) |
| Understand packages, gestures, configurations and applied uses | [Current architecture](ARCHITECTURE.md#package-unit-architecture), [remaining application acceptance](ROADMAP.md#source-library-and-application--remaining-acceptance) |
| Build, validate and locate developer outputs | [Development operations](DEVELOPER_STORAGE.md), [shared workflow](devkit-workflow.md) |
| Select lightweight editing, handoff or complete validation | [Validation intents](DEVELOPER_STORAGE.md#validation-intents) |
| Place tests by responsibility and select focused native checks | [Test responsibilities](DEVELOPER_STORAGE.md#test-responsibilities) |
| Inspect test ownership, resources, budgets and isolation | [Test governance](DEVELOPER_STORAGE.md#test-governance-and-classification) |
| Use the Configuration control CLI and compare SDK/native coverage | [Architecture](ARCHITECTURE.md#configuration-control-cli), [remaining acceptance](ROADMAP.md#configuration-control-cli--implementation-and-remaining-acceptance) |
| Review the shared authoring model | [Shared contract](GESTURE_CONTRACT.md#planned-shared-authoring-contract), [remaining planning and acceptance](ROADMAP.md#selected-work-physical-authoring-acceptance) |
| Understand author content versus local gesture tuning | [Selected baseline](GESTURE_CONTRACT.md#selected-simplification-author-content-and-local-tuning), [Technical Plan](GESTURE_CONTRACT.md#technical-plan-exact-fields-and-boundaries), [validation and remaining acceptance](ROADMAP.md#validation-ownership) |
| Build, apply and update an author package | [installed App authoring walkthrough](../Packages/SpiraExtensionKit/README.md#build-apply-and-update-a-package), [installed App CLI walkthrough](reference/EXTENSION_CLI.md#walk-through-a-package-lifecycle) |
| Create a template by editing files, as a developer or Agent | [File-first authoring](EXTENSION_AUTHORING.md#file-first-workflow-for-developers-and-agents) |
| Let an Agent discover and use the CLI | [Copyable Agent entry](reference/EXTENSION_CLI.md#copy-to-your-agent), [Spira skill](../.agents/skills/spira/SKILL.md), [quickstart](reference/EXTENSION_CLI.md#agent-quickstart) |
| Maintain internal editor/Agent/CLI tooling | [Client API](GESTURE_API.md), [CLI usage](reference/EXTENSION_CLI.md) |
| Change gesture behavior or providers | [Gesture contract](GESTURE_CONTRACT.md), [native architecture](ARCHITECTURE.md) |
| Build or preview the product website | [PRIZM website development](../README.md#website-development) |
| Edit Settings or preview UI | [UI workspace](reference/UI_WORKSPACE.md) |
| Design, implement or operate website-distributed App releases | [Release pipeline](reference/RELEASE_PIPELINE.md), [release skill](../.agents/skills/release-workflow/SKILL.md) |

## Ownership

The [release batches](ROADMAP.md#first-release-convergence--selected-batches) retain
native App delivery. Public SDK authoring is selected alongside that work, targeting
stable 1.0 after the remaining physical, independent-author and distribution acceptance.
Authoring uses operations, independent Edge/Dial gestures and optional configurations.
Direct and arranged application share source admission and materialization after content-library acquisition. The SDK also implements
the current package format with shared localized package metadata; native Settings
uses one bundled/imported catalog and one entry per package. The [public source plan](ROADMAP.md#3-free-app-and-public-source) covers the full App and the separately scoped MIT SDK, CLI and examples.
Current internal authoring/API capabilities are not yet a published support promise.
External editor/Agent runtime control remains separate, unselected work.

The roadmap owns unfinished work and acceptance gates. The gesture contract owns
terminology, units, behavior and [current versions/rejection](GESTURE_CONTRACT.md#current-versions-and-rejection-policy).
SDK validators own exact field constraints; architecture owns native responsibilities.
Authoring/API guides explain these rules without redefining them.

Keep documentation beside the relevant owner and update it in place. Completed task
logs, old migration plans and historical test counts belong in Git history. Add a
reference only for a distinct topic that cannot fit its existing owner. The shared
Devkit workflow is a managed snapshot; update it through its upstream workflow.

## Focused references

| Topic | Reference |
| --- | --- |
| Package format, loading and bundled definitions | [Package contract](reference/EXTENSION_IMPLEMENTATION.md) |
| Edge coverage, geometry and taps | [Triggers](reference/GESTURE_TRIGGERS.md) |
| Smooth bounded controls and brightness support | [Value controls](reference/VALUE_CONTROLS.md) |
| Model rendering, projection and resources | [Trackpad architecture](reference/TRACKPAD_3D_ARCHITECTURE.md), [asset guide](../Assets/Trackpad/README.md) |
| Memory and object-lifetime diagnostics | [Heap ownership](DEVELOPER_STORAGE.md#heap-ownership-and-configuration-diagnostics) |
| Raycast commands and local companion | [Authoring](reference/RAYCAST_AUTHORING.md), [companion](reference/RAYCAST_COMPANION.md) |
| Startup, permissions and recovery | [App entry](reference/ONBOARDING_AND_APP_ENTRY.md) |
| Visible copy and locale coverage | [Localization skill](../.agents/skills/localization/SKILL.md) |

Run `./dev check docs` for local file links and heading anchors across root guides,
`docs/`, `Tools/`, `Assets/` and project skills under `.agents/skills/`. Generated
cache/dependency directories are excluded. Examples should use
committed fixtures and shared validators. Link checks do not verify behavior or rendering.
