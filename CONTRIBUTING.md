# Contributing to Spira

Start with the [build guide](README.md#build-from-source). Small improvements to
reproducible bugs, translations, documentation, tests and example gestures are
welcome. Discuss new permissions, native providers, schema changes and large UI
changes in an issue first. See the [roadmap](docs/ROADMAP.md) for priorities.

## Before submitting

- Keep each change focused. Explain the user-visible effect and how to reproduce
  it. Include tests for behavior changes and sanitized screenshots for UI changes.
- Keep the [gesture contract](docs/GESTURE_CONTRACT.md), SDK validation, examples
  and docs in sync. Preserve stable data identifiers and local user choices.
- For UI strings, follow the [localization guide](.agents/skills/localization/SKILL.md)
  across all eight locales. Keep previews independent of live input and permissions.
- Edit target membership in `project.yml` and regenerate with `xcodegen generate`.
  Keep personal signing identities, machine paths and signing material out of commits.
- Describe the origin and redistribution terms of new code or assets. Include
  attribution. Share only material you have permission to contribute.

## Checks and review

Run the relevant checks from the repository root. The SDK tests use a separate
local build directory and do not require permission to monitor input.

```sh
swift test --package-path Packages/SpiraExtensionKit --scratch-path .build/contributor/sdk
python3 Tools/Localization/check.py
Tools/Development/build_contributor.sh
```

Include the commands and results in your pull request. Identify untested hardware
or OS behavior. Maintainers review scope, compatibility, privacy, accessibility
and regression evidence, then run the [maintainer checks](docs/DEVELOPER_STORAGE.md#validation-intents).
Only maintainers handle official signing and distribution.

Be respectful, focus feedback on the change, and leave out personal information.
Report harassment privately to [support@prizm.com.tw](mailto:support@prizm.com.tw).
Follow the [security reporting process](SECURITY.md) for vulnerabilities.
