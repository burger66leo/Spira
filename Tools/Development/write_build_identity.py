#!/usr/bin/env python3
"""Embed declared product input identity, or inspect an already built App. No runtime Git access."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import struct
import subprocess

ROOTS = ('Spira/', 'Packages/SpiraExtensionKit/Sources/', 'Tools/Development/',
         'Tools/Extensions/', 'Tools/Localization/', 'Tools/Release/')
FILES = {'LICENSE', 'NOTICES.md', 'Packages/SpiraExtensionKit/LICENSE', 'Packages/SpiraExtensionKit/Package.swift', 'project.yml',
         'release/distribution/update-settings.json', 'devkit-project.json', 'devkit-lock.json', 'spira-devkit.json'}
PREFIX = b'SpiraProductInputs/v1\0'


def included(path):
    return (path in FILES or path.startswith(ROOTS)) and '__pycache__' not in Path(path).parts and not path.endswith('.pyc')


def git(root, *args):
    return subprocess.check_output(['git', '-C', str(root), *args])


def content_hash(records):
    digest = hashlib.sha256(PREFIX)
    for path in sorted(records, key=lambda value: value.encode('utf-8')):
        name = path.encode('utf-8'); value = records[path]
        digest.update(struct.pack('>Q', len(name))); digest.update(name)
        digest.update(b'\0' if value is None else b'\1')
        content = value if value is not None else b''
        digest.update(struct.pack('>Q', len(content))); digest.update(content)
    return digest.hexdigest()


def source_identity(root):
    root = Path(root)
    revision = git(root, 'rev-parse', 'HEAD').decode().strip()
    head = {}
    for record in git(root, 'ls-tree', '-rz', '--full-tree', 'HEAD').split(b'\0'):
        if not record: continue
        metadata, raw_path = record.split(b'\t', 1)
        path = raw_path.decode('utf-8')
        if metadata.split()[0] not in (b'100644', b'100755') or not included(path): continue
        head[path] = metadata.split()[2].decode()
    paths = {p.decode('utf-8') for p in git(root, 'ls-files', '--cached', '--others', '--exclude-standard', '-z').split(b'\0') if p}
    records = {}
    for name in paths | set(head):
        if not included(name): continue
        path = root / name
        regular = path.exists() and stat.S_ISREG(path.lstat().st_mode) and not any(parent.is_symlink() for parent in path.parents if parent != root and root in parent.parents)
        if regular: records[name] = path.read_bytes()
        elif name in head: records[name] = None
    # One cat-file process for all HEAD regular blobs, including deleted working files.
    historical = {}
    if head:
        payload = ''.join(head[name] + '\n' for name in sorted(head)).encode()
        output = subprocess.check_output(['git', '-C', str(root), 'cat-file', '--batch'], input=payload)
        offset = 0
        for name in sorted(head):
            newline = output.index(b'\n', offset)
            size = int(output[offset:newline].split()[-1]); start = newline + 1
            historical[name] = output[start:start + size]; offset = start + size + 1
    dirty = any(records.get(name) != historical.get(name) for name in records.keys() | historical.keys())
    return {'sourceRevision': revision, 'sourceContentSHA256': content_hash(records), 'dirty': dirty}


def identity(root, target, version, build):
    return {'status': 'available', 'schemaVersion': 1, **source_identity(root),
            'target': target, 'version': version, 'build': build}


def read_identity(app):
    path = Path(app) / 'Contents/Resources/SpiraBuildIdentity.json'
    if not path.is_file(): return {'status': 'unavailable'}
    value = json.loads(path.read_text())
    if (value.get('schemaVersion') != 1 or value.get('status') != 'available' or
            not all(isinstance(value.get(key), str) and value[key] for key in ('sourceRevision', 'target', 'version', 'build')) or
            not isinstance(value.get('dirty'), bool) or not re.fullmatch('[0-9a-f]{64}', value.get('sourceContentSHA256', ''))):
        raise ValueError('Invalid embedded build identity')
    return value


def tree_hash(app):
    paths = []
    for directory, children, names in os.walk(app):
        children[:] = sorted(name for name in children if name not in {'.build', '.git', '__pycache__', '.swiftpm', 'ModuleCache'})
        for name in children[:]:
            path = Path(directory) / name
            if path.is_symlink(): paths.append(path); children.remove(name)
        paths.extend(Path(directory) / name for name in sorted(names) if name != '.DS_Store')
    digest = hashlib.sha256()
    for path in sorted(set(paths)):
        digest.update(os.path.relpath(path, app).encode()); digest.update(b'\0')
        digest.update(b'symlink\0' + os.readlink(path).encode() if path.is_symlink() else hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def inspect_bundle(path, receipt=None):
    app = Path(path).resolve(strict=True)
    info_data = (app / 'Contents/Info.plist').read_bytes()
    executable = plistlib.loads(info_data)['CFBundleExecutable']
    if not executable or Path(executable).name != executable: raise ValueError('Invalid App executable')
    binary = app / 'Contents/MacOS' / executable
    fingerprint = hashlib.sha256(info_data + binary.read_bytes()).hexdigest()
    value = {'productPath': str(app), 'identity': read_identity(app),
             'executableSHA256': hashlib.sha256(binary.read_bytes()).hexdigest(),
             'runnerFingerprintSHA256': fingerprint, 'productSHA256': tree_hash(app), 'helpers': []}
    for helper in sorted((app / 'Contents/Helpers').glob('*.app')):
        helper_info = inspect_bundle(helper)
        value['helpers'].append(helper_info)
    if receipt:
        recorded = json.loads(Path(receipt).read_text())
        matches = Path(recorded['app']).resolve() == app and recorded['fingerprint'] == fingerprint
        if 'productSHA256' in recorded: matches = matches and recorded['productSHA256'] == value['productSHA256']
        value['runnerReceiptMatches'] = matches
        if not matches: raise ValueError('App path or corresponding Runner receipt digest differs')
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--output', type=Path)
    parser.add_argument('--target', default=os.environ.get('TARGET_NAME'))
    parser.add_argument('--version', default=os.environ.get('MARKETING_VERSION'))
    parser.add_argument('--build', default=os.environ.get('CURRENT_PROJECT_VERSION'))
    parser.add_argument('--inspect-bundle', type=Path)
    parser.add_argument('--runner-receipt', type=Path)
    args = parser.parse_args()
    if args.inspect_bundle: result = inspect_bundle(args.inspect_bundle, args.runner_receipt)
    else:
        if not args.output or not all((args.target, args.version, args.build)): parser.error('Build requires output, target, version and build')
        result = identity(args.root, args.target, args.version, args.build)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        encoded = json.dumps(result, sort_keys=True, indent=2) + '\n'
        if not args.output.exists() or args.output.read_text() != encoded: args.output.write_text(encoded)
    print(json.dumps(result, sort_keys=True, indent=2))


if __name__ == '__main__': main()
