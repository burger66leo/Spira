# Working agreements

## Spira operation entry

For tasks operating installed Spira (settings, source packages or package authoring),
start with the thin [Spira skill](.agents/skills/spira/SKILL.md). The usual entry is:

```sh
"/Applications/Spira.app/Contents/Helpers/spira" capabilities --json
```

Use the selected App's path if different, then follow `agentQuickstart`; discovery owns
current capabilities and syntax. A [copyable Agent prompt](docs/reference/EXTENSION_CLI.md#copy-to-your-agent)
is available for Agents outside this checkout. Repository development follows the
agreements below; the installed-product workflow does not require a development build.

## Repository development

- Work directly in the primary Spira checkout on `master` by default. Do not create or switch to a separate worktree or task branch unless Leo explicitly asks for isolation.
- Existing isolated work is not delivered merely because its branch has commits. Unless Leo explicitly asks to keep it separate, integrate the requested changes into `master`, resolve conflicts while preserving concurrent work, validate the integrated result, and report the mainline commit before handoff.
- Preserve unrelated local changes when switching or merging. Restore any task-scoped temporary stash after integration; do not commit unrelated changes or reset them away.

- Complete the requested work and run the relevant build, validation, and tests, then proactively create a Git commit for the completed changes. Do not stop at an uncommitted result or ask for commit confirmation again unless the user asks to defer committing.
- By default, commit changes belonging to the current task. When the user explicitly requests committing everything, include all current tracked and untracked repository changes that are not ignored.
- Use a concise commit message describing the final changes and report the commit hash plus validation results. If a required check fails, resolve it when possible; otherwise report the failure before treating the work as complete.
- Follow `.agents/skills/localization/SKILL.md` when changing user-facing copy or localization resources.
- Read [the shared development workflow](docs/devkit-workflow.md), then use `./dev info`.
- Use component `#Preview` and the shared Xcode Canvas composition for everyday UI work.
  Standalone preview apps and batch screenshots are optional tools for explicit tasks or concrete issues.
- Read [Spira operation and storage mappings](docs/DEVELOPER_STORAGE.md) for project-specific choices.
- Follow [validation intents](docs/DEVELOPER_STORAGE.md#validation-intents): everyday changes default to `./dev check edit`. Before handoff, run the checks selected for the task's changed paths through `handoff`, plus focused checks needed for changed behavior. Run `qualify` only for explicitly requested full qualification or a release acceptance requirement; do not run the complete suite for every edit or handoff.
- Website development belongs in `../prizm-web`, not this repository. Read its AGENTS.md and Spira website guide in README.md, then work there. This repo owns the native App/SDK and shared design inputs; explicitly sync those inputs in the website repo rather than adding a sibling build dependency.
- Preserve the manual Apple Development identity and bundle ID. Devkit does not own Spira's
  Input Monitoring/Accessibility permissions or product configuration. `Tools/Extensions/spira`
  remains the product CLI; its compiler uses the declared SDK scratch profile.

## Documentation maintenance

- Start from [the documentation index](docs/README.md) and read only the guidance relevant to the task. Update the existing topic owner before creating another Markdown file.
- Keep one owner for each rule: [Roadmap](docs/ROADMAP.md) owns unfinished product work and acceptance; [Gesture contract](docs/GESTURE_CONTRACT.md) owns behavior, units, editing and version policy; SDK schemas/validators own field constraints; [Architecture](docs/ARCHITECTURE.md) owns native boundaries. Authoring, API and CLI guides explain usage and link to those owners rather than repeating their rules.
- Add a document only for a distinct, durable topic that cannot fit an existing owner. Add it to the documentation index; do not create parallel specifications, per-task plans or completion receipts by default.
- Keep current instructions in documentation and completed task logs, old migration plans and historical test counts in Git history. When consolidating or deleting a document, preserve useful current guidance and repair all references, including skills and tool/asset READMEs.
- Update roadmap priorities and status in place. Distinguish selected work, candidates and deferred work; remove completed task detail instead of accumulating a wish list. Concrete feature packages and foundational Actions remain separate planning lists.
- When changing a documented contract, update its owner, affected usage/examples and code/schema validation together. Keep planned capabilities distinct from implemented behavior and verified acceptance.
- Preserve the managed `docs/devkit-workflow.md` snapshot; changes belong to its upstream workflow. Keep operational instructions and asset governance beside their existing owners.
- Run `./dev check docs` after documentation changes and check any changed Markdown outside its root guides/docs/Tools/Assets/project-skills scope separately. Documentation-only changes need no app build; link checks do not verify behavior or rendering.
