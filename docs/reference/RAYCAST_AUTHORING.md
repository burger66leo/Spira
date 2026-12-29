# Authoring Raycast templates

Spira launches Raycast commands through the existing native action provider. Extensions contain declarative recipes and action dependencies; they do not execute scripts or load a runtime.

Raycast command execution is a foundational Action capability. The optional
`app.spira.raycast` content package supplies recipes and setup slots, not the executor.
Developers can use `raycastCommand` directly without importing that package or installing
the reverse-direction Raycast Companion.

Create an operation-only scaffold with
`Tools/Extensions/spira extension init /tmp/my-raycast --starter raycast-command`.
The [RaycastFileSearch example](../../Packages/SpiraExtensionKit/Examples/RaycastFileSearch/manifest.json)
uses an actual copied Search Files link and a `fallbackText=Spira` variant. Its
[guide](../../Packages/SpiraExtensionKit/Examples/RaycastFileSearch/README.md) covers validation,
packing and explicit native placement. Optional operation `title` dictionaries travel with
applied snapshots and use the same locale resolver as native display.

## Local setup slots

Current packages use format/API 17. Declare an unbound action explicitly:

```json
{
  "id": "search",
  "name": "Search",
  "icon": "bolt",
  "isEnabled": false,
  "configuration": { "type": "raycastCommand", "needsLocalSetup": true },
  "slot": {
    "provider": "raycast",
    "capability": "oneShot",
    "required": true,
    "title": { "en": "Search", "zh-Hans": "搜索", "zh-Hant": "搜尋" },
    "summary": { "en": "Choose your search command.", "zh-Hans": "选择搜索命令。", "zh-Hant": "選擇搜尋指令。" }
  }
}
```

The action ID is the slot identity and can be referenced by either side of a stage. Disabled unbound Raycast references are valid for installation. Users must bind a real command locally before execution. Slot metadata is optional, but provides the title, summary and required status for installation UI. It accepts only `raycast` and `oneShot`; a continuous interaction cannot reference a slot. Title and summary require nonempty English text, and may provide additional locales.

After binding, configuration uses `{ "type": "raycastCommand", "deeplink": "<actual copied command link>" }` and the action can be enabled. Never include both `deeplink` and `needsLocalSetup`, or encode `needsLocalSetup: false`. Bound actions may retain slot metadata. The app owns local binding and recipe snapshots; the SDK only validates package data.

Package format/API versions follow [version policy](../GESTURE_CONTRACT.md#current-versions-and-rejection-policy). Repository replacement requires a
higher package version and higher versions for changed templates, preserving stable IDs.

## Command links and options

Copy an actual command deep link from Raycast. The shared Foundation `RaycastDeeplink` parser requires exactly `raycast://extensions/owner/extension/command`. The three decoded path segments use letters, digits, dots, underscores or hyphens, begin with a letter or digit, and cannot contain traversal. Credentials, ports, fragments, raw whitespace/control characters and malformed percent escapes are rejected.

Known query keys are `launchType`, `arguments`, `context` and `fallbackText`. Each can appear at most once, including percent-encoded spellings of the key. Values must be explicit. `launchType` accepts `userInitiated` or `background`. `arguments` and `context` must decode to JSON objects; arrays, scalars and malformed JSON fail. An absent fallback and an empty fallback are distinct. Query decoding follows URL percent encoding: a literal `+` remains a plus sign.

`RaycastLaunchOptions` exposes `launchType`, `argumentsJSON`, `contextJSON` and `fallbackText`. Construct `RaycastDeeplink` to validate, then read its throwing `launchOptions` property or call `replacingOptions`. An unchanged options value returns the exact original link. Edits replace only known keys, preserve unknown query items byte for byte in their original order (including duplicate unknown keys), and safely encode new option values. JSON text is preserved, not normalized.

Diagnostics use stable `ExtensionDiagnostic.code` and `.path`: `invalid_deeplink`, `invalid_percent_encoding`, `duplicate_query_option`, `invalid_query_option`, `invalid_launch_type`, `invalid_arguments_json` and `invalid_context_json`. Package validation prefixes the field path with the action's `configuration.deeplink` path. Slot errors include `unbound_action_enabled`, `provider_mismatch` and `capability_mismatch`.

## Native integration ownership

The SDK owns pure link/options parsing and package validation. Domain/Configuration
owns action data, binding requirements, snapshot resolution and redaction; Platform
owns installation detection and launch. Settings uses injected inert transport for
Canvas. CLI requests use the running app's revision-checked service, never direct
configuration-file writes. The [local companion](RAYCAST_COMPANION.md) is a separate,
unpublished client of that same service.

Spira does not embed Raycast's runtime or discover commands from its private storage.
A launch acknowledges a request rather than proving command completion. Real command
behavior and Raycast confirmation require explicit manual verification; automated
checks and Canvas must not execute user commands.

## Validation

Run `spira extension validate Extensions/Examples/raycast-multitool --json` before distribution. Pack it with `spira extension pack Extensions/Examples/raycast-multitool --output /tmp/spira-raycast-example.json --json`, then review that source in the product Content Library.

JSON Schemas describe the current local-setup variants and provider/capability fields.
The SDK validator additionally checks identifiers, options, references, stage ordering and
semantic relationships. Old manifests and retired fields are rejected.

## Native binding and runtime eligibility

The app installs each template's unbound slots independently and stores binding-owned
requirements and stage positions. Connect a copied link and explicitly enable the
action, or use an existing enabled Raycast command. Required unconfigured/disabled
connections prevent the entire binding from entering runtime resolution. A shared
command later becoming disabled or invalid restores that requirement failure. Reconnect
rows persist after shared binding, and rebinding one direction does not alter another
direction that happens to use the same command.

Native configuration and private backups retain requirements and complete local payloads.
Converting a template to custom explicitly removes its template
requirements. Slot-associated actions keep their Raycast provider in the editor.

A native Test Launch is explicit, obeys debug-mode suppression, and reports a sent
request rather than command completion. The editor validates advanced drafts before
updating the saved link and retains unknown query items. Canvas uses unavailable,
inert transport; no copied example is executed by preview or automated tests.
