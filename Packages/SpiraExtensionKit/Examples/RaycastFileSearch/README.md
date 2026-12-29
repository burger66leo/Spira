# Raycast File Search

Two operation-only examples use the Search Files command's actual Copy Deeplink,
observed in a local Raycast installation:

- `search-files`: `raycast://extensions/raycast/file-search/search-files`.
- `search-spira`: the same link with `fallbackText=Spira`.

Both use `raycastCommand` directly; importing `app.spira.raycast`, installing a Spira
Raycast companion, or creating a script executor is unnecessary. Raycast and its File
Search command must be installed and enabled. Links request launch; they do not prove
that search UI opened or results were produced. The official guide is
[Raycast Deeplinks](https://developers.raycast.com/information/lifecycle/deeplinks).

## Authoring and delivery

From this example directory, use the installed App CLI (`spira` after command installation):

```sh
spira extension init /tmp/my-raycast --starter raycast-command
spira extension validate . --json
spira extension pack . --output /tmp/raycast-files.json --json
```

The scaffold starts disabled and requires local setup. To bind a known command, replace
`needsLocalSetup` with its copied `deeplink` and set `isEnabled` to true. Do not declare
both setup state and a link. This bound example is portable JSON and includes eight
operation-title languages; missing languages fall back to English.

For native CLI application, use one `config plan` batch: import the packed package,
create an App Profile if needed, then `dial.set` with `existing: "replace"` and operation
selectors referencing the imported source's local operation ID. Use `profile: {"local":
"profile-operation-id"}` for a Profile created in the same batch, and `source: {"local":
"import-operation-id"}` for its newly imported source. Apply the exact plan/base revision
with a new request UUID. The native App and CLI share the planner and host commit authority.
Choose an explicit destination; this package does not overwrite Global or Finder by itself.

## Real-case acceptance

Use a dedicated TextEdit Dial for the two operations, retaining its inherited edges and
all other App configurations. First choose Search Files and verify the file-search UI
opens; then choose Search Spira Files and verify `Spira` appears in the search input.
Handle any Raycast confirmation explicitly. Package/CLI validation does not establish
physical gesture acceptance. Parameters are literal values; this example does not read
selected text, files or clipboard content, and does not inject shell commands.
