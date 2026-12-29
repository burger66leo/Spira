"""Pinned create-dmg packaging; source bytes are verified before tool execution."""
from pathlib import Path
import json
import hashlib
from model import run, require


def package(root, staging, destination):
    root, staging, destination = Path(root), Path(staging), Path(destination)
    require(staging.is_dir() and {p.name for p in staging.iterdir()} == {'Spira.app'},
            'DMG staging must contain only Spira.app')
    vendor = root / 'Tools/Release/vendor/create-dmg'
    lock = json.loads((vendor / 'upstream.json').read_text())
    require(lock['version'] == '1.3.0', 'Review the create-dmg version before upgrading')
    for name, expected in lock['files'].items():
        path = vendor / name
        require(not path.is_symlink() and path.is_file() and
                hashlib.sha256(path.read_bytes()).hexdigest() == expected,
                'Pinned create-dmg source differs: ' + name)
    background = destination.parent / 'installation-background.png'
    run(['swift', root / 'Tools/Release/dmg_background.swift', background], timeout=120)
    run(['bash', vendor / 'create-dmg', '--volname', 'Spira',
         '--window-pos', '200', '120', '--window-size', '600', '380',
         '--icon-size', '112', '--text-size', '14',
         '--background', background, '--icon', 'Spira.app', '155', '190',
         '--hide-extension', 'Spira.app', '--app-drop-link', '445', '190',
         '--no-internet-enable', '--hdiutil-retries', '5', destination, staging], timeout=300)
