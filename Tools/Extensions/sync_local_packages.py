#!/usr/bin/env python3
"""Explicitly sync/check offline App delivery content from its checked-in author source."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def package_files(source):
    source = source.resolve()
    manifest_path = source / 'manifest.json'
    if manifest_path.is_symlink():
        raise ValueError('Package sources must be ordinary files.')
    manifest = json.loads(manifest_path.read_text())
    names = ['manifest.json', *manifest['gestures']]
    if (source / 'LICENSE').exists():
        names.append('LICENSE')
    result = {}
    for name in names:
        relative = Path(name)
        path = source / relative
        if relative.is_absolute() or '..' in relative.parts or path.is_symlink() or not path.resolve().is_relative_to(source):
            raise ValueError('Package paths must remain inside their source folder.')
        result[relative] = path.read_bytes()
    return result


def sync(source, destination, check=False):
    """Check never writes; sync owns declared files and refuses unknown destination files."""
    expected = package_files(source)
    if destination.is_symlink():
        raise ValueError('The delivery folder must not be a symlink.')
    existing = {p.relative_to(destination) for p in destination.rglob('*') if p.is_file() or p.is_symlink()}
    if existing - expected.keys():
        raise ValueError('Unexpected delivery files; review and remove stale files explicitly.')
    for name in expected:
        target = destination / name
        if target.is_symlink() or not target.resolve().is_relative_to(destination.resolve()):
            raise ValueError('Delivery paths must be ordinary files inside the delivery folder.')
    differences = [name for name, data in expected.items() if not (destination / name).is_file() or (destination / name).read_bytes() != data]
    if check:
        return not differences
    for name in differences:
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(expected[name])
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    try:
        matches = [sync(ROOT / ('Packages/SpiraExtensionKit/Examples/' + name),
                        ROOT / ('Spira/Resources/Extensions/' + folder), check=args.check)
                   for name, folder in [('CalDays', 'caldays'), ('FinderDial', 'finder'), ('AffinityDial', 'affinity')]]
    except (ValueError, OSError, KeyError) as error:
        raise SystemExit(str(error)) from error
    if not all(matches):
        raise SystemExit('Local package delivery differs; run python3 Tools/Extensions/sync_local_packages.py.')
    print('Local package delivery matches author sources.' if args.check else 'Synced local package delivery from author sources.')


if __name__ == '__main__':
    main()
