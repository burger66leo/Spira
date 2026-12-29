# Raycast Companion

`Extensions/RaycastCompanion` is an unpublished reverse-direction prototype: Raycast
would manage Spira configuration. It is not required for Spira to launch Raycast commands.
Use the [Raycast author guide](RAYCAST_AUTHORING.md) for that supported direction.

The retained companion still calls the retired file-candidate `config diff` grammar.
It is not supported with the current App-bundled CLI (control protocol 9, output envelope 10).
Do not install it as a current profile-management workflow. Migration remains deferred;
its existing fixture checks do not establish compatibility with the running App.

## Checks

Prepare dependencies with `npm ci` in `Extensions/RaycastCompanion`. The project owns
compilation, type checking, linting and isolated fixture tests:

```sh
./dev build raycast
./dev check raycast-types
./dev check raycast-lint
./dev check test-raycast
```

Checks do not install or publish the extension. The manifest's publisher remains a local
placeholder, so live store metadata validation and publishing require separate review.

## Boundary for a future migration

Use the App-bundled CLI's semantic profile/Dial commands or retained configuration plans,
with explicit destination IDs, fresh revisions and bounded receipt handling. Do not recreate
configuration mutation or commit logic in the companion, edit persisted files, or revive
retired diff/file-control commands. Read/write grants remain owned by Spira's settings.
The [CLI guide](EXTENSION_CLI.md) owns the current executable contract.
