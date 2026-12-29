#!/usr/bin/env python3
"""Create a fresh, allowlisted author SDK tree. Does not create remotes, tags or publish."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / 'Tools/Extensions/public_sdk.json'


def allowed_source(source: str) -> bool:
    path = Path(source)
    if path.is_absolute() or '..' in path.parts:
        return False
    sdk = 'Packages/SpiraExtensionKit/'
    if source.startswith(sdk):
        relative = source[len(sdk):]
        if relative in ('README.md', 'LICENSE'):
            return True
        if relative.startswith('Sources/SpiraExtensionKit/'):
            return path.name not in {'ConfigurationControl.swift', 'ControlProtocol.swift'} and path.suffix == '.swift'
        if relative.startswith('Sources/SpiraExtensionIO/'):
            return path.suffix == '.swift'
        if relative.startswith('Sources/SpiraCLI/'):
            return path.name in ('Entry.swift', 'AuthorCLI.swift', 'ExtensionCommand.swift', 'ExtensionScaffold.swift', 'ExtensionInit.swift')
        if relative in ('Examples/WindowDial/README.md', 'Examples/WindowDial/manifest.json', 'Examples/WindowDial/window-dial.json', 'Examples/RaycastFileSearch/README.md', 'Examples/AffinityDial/gestures/affinity.dial.json', 'Examples/FinderDial/gestures/finder.tools.json', 'Examples/CalDays/gestures/calendar-days.dial.json', 'Examples/AffinityDial/manifest.json', 'Examples/AffinityDial/LICENSE', 'Examples/AffinityDial/README.md', 'Examples/RaycastFileSearch/manifest.json', 'Examples/RaycastFileSearch/LICENSE', 'Examples/FinderDial/manifest.json', 'Examples/FinderDial/LICENSE', 'Examples/WindowHalves/manifest.json', 'Examples/WindowHalves/window-halves.json', 'Examples/Volume/manifest.json', 'Examples/Volume/volume.json', 'Examples/ResolveShuttle/manifest.json', 'Examples/ResolveShuttle/shuttle.json', 'Examples/CalDays/manifest.json', 'Examples/CalDays/calendar-days.json', 'Examples/CalDays/LICENSE', 'Examples/CustomIcons/manifest.json', 'Examples/CustomIcons/templates/windows.json'):
            return True
        return relative.startswith(('Tests/', 'Examples/SwiftConsumer/', 'API/'))
    return source == 'Tools/Extensions/PublicPackage.swift' or (source.startswith('Schemas/') and path.suffix == '.json')


def export(destination: Path) -> Path:
    destination = destination.expanduser().absolute()
    if destination.exists() or destination.is_symlink():
        raise ValueError('Export destination must not exist')
    entries = json.loads(MANIFEST.read_text())['files']
    payloads = {}
    hashes = {}
    for source, targets in entries.items():
        src = ROOT / source
        if not allowed_source(source) or src.is_symlink() or not src.resolve().is_relative_to(ROOT) or not src.is_file():
            raise ValueError('Unsafe or missing source: ' + source)
        data = src.read_bytes()
        hashes[source] = hashlib.sha256(data).hexdigest()
        for target in ([targets] if isinstance(targets, str) else targets):
            relative = Path(target)
            if not relative.parts or relative.is_absolute() or '..' in relative.parts or target == 'SOURCE.json' or target in payloads:
                raise ValueError('Unsafe or duplicate export path: ' + target)
            payloads[target] = data
    # Read and validate every source before creating the destination.
    destination.mkdir(parents=True)
    for target, data in payloads.items():
        path = destination / target
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    provenance = {'schemaVersion': 1, 'sdkVersion': '1.0.0',
                  'revision': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
                  'dirty': bool(subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT, text=True).strip()),
                  'sourceSHA256': hashes}
    (destination / 'SOURCE.json').write_text(json.dumps(provenance, indent=2, sort_keys=True) + '\n')
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    try:
        print(export(args.output))
    except (OSError, ValueError) as error:
        parser.exit(1, str(error) + '\n')


if __name__ == '__main__':
    main()
