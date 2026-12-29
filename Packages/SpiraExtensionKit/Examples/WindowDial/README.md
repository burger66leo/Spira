# Window Dial

Two window operations and one independent Dial gesture. No configuration wrapper is needed.
Rotate to preview left/right half, then release to apply; neutral and cancel invoke nothing.
The user chooses Global or an App when applying the source. Window effects require Accessibility.

With the installed App CLI (`spira` after command installation):

```sh
spira extension validate . --json
spira extension check-local . --json
spira extension pack . --output /tmp/window-dial.json --json
spira app review /tmp/window-dial.json --json
```

To start your own copy, use `spira extension init /tmp/my-dial --starter window-dial`.
See the [author guide](../../README.md#build-apply-and-update-a-package) for source acquisition,
cancel, first use and selective adoption of a new package release.
