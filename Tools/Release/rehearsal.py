#!/usr/bin/env python3
"""Two-build Sparkle rehearsal; never publishes a production channel or website."""
from __future__ import annotations
import argparse
import base64
import json
from pathlib import Path
import re
import shlex
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET

from apple import Apple
from model import (ReleaseError, atomic_json, canonical, contained, digest, file_digest,
                   lock, now, read_json, require, run, source)
from release import config, version_inputs
from transport import NS, R2, fetch, parse_feed, url

ROOT = Path(__file__).resolve().parents[2]


def configuration(root):
    production = config(root)
    test = read_json(root / 'release/distribution/rehearsal.json')
    require(set(test) == {'schemaVersion', 'accountID', 'bucket', 'profile', 'publicBaseURL', 'zoneID'},
            'Unexpected rehearsal configuration')
    require(test['schemaVersion'] == 1, 'Unknown rehearsal configuration version')
    require(test['bucket'] == 'spira-update-test' and
            test['publicBaseURL'] == 'https://updates-test.prizm.com.tw',
            'Rehearsal must use the isolated test bucket and hostname')
    require(test['publicBaseURL'] != production['publicBaseURL'], 'Production hostname forbidden')
    require(all(test['bucket'] != target['bucket'] for target in production['targets'].values()),
            'Production bucket forbidden')
    require(re.fullmatch(r'[a-f0-9]{32}', test['accountID']) is not None, 'Invalid account ID')
    require(isinstance(test['profile'], str) and test['profile'], 'Missing rehearsal AWS profile')
    return production, test


class RehearsalStore:
    def __init__(self, root, run_id, slot):
        require(re.fullmatch(r'[a-z0-9][a-z0-9-]{0,63}', run_id) is not None, 'Invalid run ID')
        require(slot in ('A', 'B'), 'Expected slot A or B')
        self.root = Path(root)
        self.run_path = self.root / '.build/update-rehearsals' / run_id
        self.path = self.run_path / slot
        self.state_path = self.path / 'state.json'

    def save(self, state):
        atomic_json(self.state_path, state)

    def pending(self, state, step, details=None):
        state['steps'][step] = {'status': 'pending', 'time': now(), 'details': details or {}}
        self.save(state)

    def success(self, state, step, details=None):
        state['steps'][step] = {'status': 'succeeded', 'time': now(), 'details': details or {}}
        self.save(state)

    def need(self, state, *steps):
        for step in steps:
            require(state['steps'].get(step, {}).get('status') == 'succeeded',
                    'Rehearsal prerequisite incomplete: ' + step)

    def artifact(self, state):
        artifact = state.get('artifact')
        require(artifact is not None, 'Missing rehearsal artifact')
        path = contained(self.path, artifact['file'])
        require(path.is_file() and file_digest(path) == artifact['sha256'] and
                path.stat().st_size == artifact['size'], 'Rehearsal artifact changed')
        return path


def artifact(path):
    return {'file': path.name, 'sha256': file_digest(path), 'size': path.stat().st_size}


def snapshot_sources(root, directory):
    """Retain build inputs, not a Git checkout; compile through the primary storage owner."""
    require(not directory.exists(), 'Source snapshot already exists')
    before = source(root)
    names = run(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], root).decode().split('\0')
    files = {}
    for name in sorted(set(names) - {''}):
        original = root / name
        if not original.exists() and not original.is_symlink():
            continue
        destination = contained(directory, name)
        destination.parent.mkdir(parents=True, exist_ok=True)
        if original.is_symlink():
            require(not original.is_dir(), 'Directory symlinks are not supported in rehearsal inputs')
            # Freeze file bytes rather than letting a symlink follow later primary edits.
            require(original.is_file(), 'Broken source symlink')
        shutil.copy2(original, destination)
        files[name] = file_digest(destination)
    require(source(root)['inputs'] == before['inputs'], 'Source changed while copying; use a fresh run')
    # Nested SDK compilers keep using the primary checkout's declared storage guard.
    # This wrapper is a retained generated build input, not an edited source file.
    wrapper = directory / 'dev'
    wrapper.write_text('#!/bin/sh\nexec ' + shlex.quote(str(root / 'dev')) + ' "$@"\n')
    wrapper.chmod(0o755)
    files['dev'] = file_digest(wrapper)
    return {'source': before, 'files': files, 'digest': digest(canonical(files))}


def verify_snapshot(directory, snapshot):
    require(digest(canonical(snapshot['files'])) == snapshot['digest'], 'Source manifest changed')
    for name, expected in snapshot['files'].items():
        path = contained(directory, name)
        require(path.is_file() and not path.is_symlink() and file_digest(path) == expected,
                'Retained source changed: ' + name)


def verify(store, state, distribution):
    store.need(state, 'notarize')
    Apple(store.root, distribution).verify_dmg(store, state)
    final = store.path / 'updates'
    require(not final.exists(), 'Verified update staging exists; inspect before regenerating')
    tools = store.root / '.build/release-tools' / ('Sparkle-' + distribution['sparkleVersion']) / 'bin'
    for name, expected in read_json(store.root / 'Tools/Release/sparkle-tools.json')['tools'].items():
        require(file_digest(tools / name) == expected, 'Pinned Sparkle tools changed')
    directory = Path(tempfile.mkdtemp(prefix='.verify-', dir=store.path))
    dmg = store.artifact(state)
    shutil.copy2(dmg, directory / dmg.name)
    prefix = f'spira/rehearsals/{state["run"]}/{state["slot"]}'
    run([tools / 'generate_appcast', '--account', distribution['sparkleKeyAccount'],
         '--maximum-deltas', '0', '--download-url-prefix', url(distribution['publicBaseURL'], prefix) + '/',
         '-o', directory / 'appcast.xml', directory], timeout=300)
    feed = parse_feed((directory / 'appcast.xml').read_bytes())
    items = feed.findall('channel/item')
    require(len(items) == 1, 'Expected one rehearsal update')
    item = items[0]
    enclosure = item.find('enclosure')
    require(item.findtext(f'{{{NS}}}version') == str(state['build']), 'Wrong rehearsal build')
    require(item.findtext(f'{{{NS}}}shortVersionString') == state['version'], 'Wrong rehearsal version')
    require(enclosure is not None and enclosure.get('url') == url(distribution['publicBaseURL'], prefix + '/' + dmg.name)
            and enclosure.get('length') == str(dmg.stat().st_size), 'Wrong rehearsal download')
    signature = enclosure.get(f'{{{NS}}}edSignature', '')
    require(len(base64.b64decode(signature, validate=True)) == 64, 'Missing rehearsal signature')
    derived = run([store.root / 'dev', 'storage', 'path', 'mac'], store.root).decode().strip()
    run([store.root / 'dev', 'storage', 'exec', 'mac', '--', 'swift', '-module-cache-path',
         str(Path(derived) / 'ModuleCache.noindex'), store.root / 'Tools/Release/verify_signature.swift',
         distribution['sparklePublicKey'], signature, dmg], timeout=120)
    directory.rename(final)
    return {'files': {str(p.relative_to(store.path)): file_digest(p) for p in final.iterdir() if p.is_file()}}


def verified_files(store, state):
    store.need(state, 'verify')
    store.artifact(state)
    for relative, expected in state['steps']['verify']['details']['files'].items():
        path = contained(store.path, relative)
        require(file_digest(path) == expected, 'Verified rehearsal metadata changed')
        yield path


def backend(test):
    target = {key: test[key] for key in ('accountID', 'bucket', 'profile')}
    target['access'] = 'public'
    return R2({'targets': {'public': target}}, 'public')


def main(argv=None, root=ROOT):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['prepare', 'status', 'build', 'notarize', 'verify', 'upload', 'seed', 'advertise'])
    parser.add_argument('--run', required=True, dest='run_id')
    parser.add_argument('--slot', choices=['A', 'B'], default='A')
    parser.add_argument('--first-build', type=int, help='prepare only: first test build, above the project build')
    parser.add_argument('--confirm', action='store_true', help='acknowledge Apple submission or test-bucket write')
    args = parser.parse_args(argv)
    root = Path(root)
    try:
        production, test = configuration(root)
        require(args.first_build is None or args.command == 'prepare', '--first-build is only valid for prepare')
        store = RehearsalStore(root, args.run_id, args.slot)
        plan_path = store.run_path / 'plan.json'
        with lock(store.run_path / '.writer.lock'):
            if args.command == 'prepare':
                require(not plan_path.exists(), 'Run already exists; use status or a fresh run ID')
                release = version_inputs(root)
                first_build = args.first_build if args.first_build is not None else release['build'] + 1
                require(first_build > release['build'], 'Test build must be above the project build')
                plan = {'kind': 'update-rehearsal', 'promotable': False, 'run': args.run_id,
                        'createdAt': now(), 'test': test, 'productionConfigDigest': digest(canonical(production)),
                        'version': release['version'], 'builds': {'A': first_build, 'B': first_build + 1},
                        'feedKey': f'spira/rehearsals/{args.run_id}/feeds/appcast.xml'}
                atomic_json(plan_path, plan)
            plan = read_json(plan_path)
            require(plan['kind'] == 'update-rehearsal' and plan['promotable'] is False and plan['run'] == args.run_id,
                    'Not a rehearsal plan')
            require(plan['test'] == test and plan['productionConfigDigest'] == digest(canonical(production)),
                    'Rehearsal configuration changed; use a new run')
            distribution = {**production, 'publicBaseURL': test['publicBaseURL'], 'feedKey': plan['feedKey']}
            if args.command in ('prepare', 'status'):
                summary = {**plan}
                if 'snapshot' in summary:
                    snapshot = summary['snapshot']
                    summary['snapshot'] = {'source': snapshot['source'], 'digest': snapshot['digest'],
                                           'fileCount': len(snapshot['files'])}
                print(json.dumps({'plan': summary, 'states': {slot: read_json(store.run_path / slot / 'state.json')
                    if (store.run_path / slot / 'state.json').exists() else None for slot in ('A', 'B')}}, indent=2))
                return 0
            if args.command in ('seed', 'advertise'):
                require(args.confirm, 'Test feed mutation requires --confirm')
                remote = backend(test)
                if args.command == 'seed':
                    desired = b'<?xml version="1.0"?><rss version="2.0"><channel><title>Spira update rehearsal</title></channel></rss>'
                else:
                    b_store = RehearsalStore(root, args.run_id, 'B')
                    b_state = read_json(b_store.state_path)
                    b_store.need(b_state, 'upload')
                    list(verified_files(b_store, b_state))
                    desired = (b_store.path / 'updates/appcast.xml').read_bytes()
                    dmg = b_store.artifact(b_state)
                    require(digest(fetch(url(test['publicBaseURL'], f'spira/rehearsals/{args.run_id}/B/' + dmg.name)))
                            == b_state['artifact']['sha256'], 'Served update differs from B')
                expected = plan.get('servedFeedSHA256')
                with remote.publisher(plan['feedKey']):
                    current, etag = remote.get(plan['feedKey'])
                    if current != desired:
                        require((current is None and expected is None) or
                                (current is not None and digest(current) == expected), 'Test feed changed remotely')
                        # Save desired identity before mutation so an unknown write can resume.
                        plan['pendingFeedSHA256'] = digest(desired)
                        atomic_json(plan_path, plan)
                        remote.put(plan['feedKey'], desired, 'application/rss+xml; charset=utf-8',
                                   'no-cache, no-store, max-age=0, must-revalidate', etag=etag, absent=current is None)
                    require(fetch(url(test['publicBaseURL'], plan['feedKey'])) == desired, 'Served feed is stale')
                plan['servedFeedSHA256'] = digest(desired)
                plan.pop('pendingFeedSHA256', None)
                atomic_json(plan_path, plan)
            else:
                state = read_json(store.state_path) if store.state_path.exists() else None
                if args.command == 'build':
                    require(state is None, 'Build already started; retain evidence and use a fresh run after failure')
                    directory = store.run_path / 'source'
                    if 'snapshot' in plan:
                        require(source(root)['toolchain'] == plan['snapshot']['source']['toolchain'],
                                'A/B toolchains differ')
                        verify_snapshot(directory, plan['snapshot'])
                    else:
                        require('source' not in plan, 'Legacy run needs a fresh snapshot-based run')
                        plan['snapshot'] = snapshot_sources(root, directory)
                        atomic_json(plan_path, plan)
                    state = {'kind': 'update-rehearsal', 'promotable': False, 'run': args.run_id, 'slot': args.slot,
                             'candidate': f'{plan["version"]}-{plan["builds"][args.slot]}', 'version': plan['version'],
                             'build': plan['builds'][args.slot], 'source': plan['snapshot']['source'],
                             'snapshotDigest': plan['snapshot']['digest'], 'artifact': None, 'steps': {}}
                    store.pending(state, 'build')
                    dmg = Apple(root, distribution).build(store, state, project=directory / 'Spira.xcodeproj')
                    verify_snapshot(directory, plan['snapshot'])
                    state['artifact'] = artifact(dmg)
                    store.success(state, 'build')
                else:
                    require(state is not None and state['kind'] == 'update-rehearsal' and state['promotable'] is False,
                            'Missing rehearsal build')
                    if args.command == 'notarize':
                        require(args.confirm, 'Apple submission requires --confirm')
                        store.need(state, 'build')
                        require('verify' not in state['steps'], 'Verified artifact cannot be restapled')
                        submission, dmg = Apple(root, distribution).notarize(store, state)
                        state['artifact'] = artifact(dmg)
                        store.success(state, 'notarize', {'submissionID': submission})
                    elif args.command == 'verify':
                        store.success(state, 'verify', verify(store, state, distribution))
                    elif args.command == 'upload':
                        require(args.confirm, 'Test artifact exposure requires --confirm')
                        remote = backend(test)
                        for path in verified_files(store, state):
                            if path.name == 'appcast.xml':
                                continue
                            key = f'spira/rehearsals/{args.run_id}/{args.slot}/' + path.name
                            remote.immutable(key, path.read_bytes(), 'application/x-apple-diskimage')
                            require(digest(fetch(url(test['publicBaseURL'], key))) == file_digest(path),
                                    'Served rehearsal download changed')
                        store.success(state, 'upload', {'bucket': test['bucket']})
            print(json.dumps({'run': args.run_id, 'slot': args.slot, 'command': args.command,
                              'status': 'succeeded', 'promotable': False}))
            return 0
    except (ReleaseError, OSError, KeyError, ValueError) as error:
        print('spira-rehearsal: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
