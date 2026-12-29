"""Plan or resume a candidate pipeline. Public delivery remains a separate operation."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys

import release
from model import (ReleaseError, Store, canonical, contained, digest, file_digest,
                   lock, require, run, source)

STAGES = {
    'check': ('check',),
    'build': ('check', 'build'),
    'artifact': ('check', 'build', 'notarize', 'verify'),
    'verify': ('check', 'reserve', 'build', 'notarize', 'verify'),
    'upload-private': ('check', 'reserve', 'build', 'notarize', 'verify', 'upload-private'),
}
EFFECTS = {
    'check': 'local source checks',
    'reserve': 'private R2 build-number reservation',
    'build': 'local Developer ID archive and signed DMG',
    'notarize': 'Apple submission, query and stapling',
    'verify': 'local artifact and Sparkle signature verification',
    'upload-private': 'private R2 artifact upload',
}
EXTERNAL = {'reserve', 'notarize', 'upload-private'}


def command(candidate, step, through, status):
    args = ['upload', '--target', 'private'] if step == 'upload-private' else [step]
    args += ['--candidate', candidate]
    if step in EXTERNAL:
        args.append('--confirm')
    if through == 'artifact':
        if step == 'notarize':
            args.append('--wait')
        if step == 'build' and status in ('pending', 'failed'):
            args.append('--retry-build')
    return args


def inspect(root, candidate, through):
    """Read-only plan; retain no receipts and never probe/write remote services."""
    c = release.config(root)
    current = release.version_inputs(root)
    store = Store(root, candidate)
    state = store.load() if store.state_path.exists() else None
    rows = []
    blockers = []
    steps = state['steps'] if state else {}
    for name in STAGES[through]:
        status = steps.get(name, {}).get('status', 'not-started')
        rows.append({'step': name, 'status': status, 'effect': EFFECTS[name],
                     'command': ['Tools/Release/spira-release', *command(candidate, name, through, status)]})
    remaining = [r['step'] for r in rows if r['status'] != 'succeeded']
    if state:
        if not state['promotable']:
            blockers.append('Exploratory candidates cannot enter the distribution pipeline')
        if state['configDigest'] != digest(canonical(c)):
            blockers.append('Candidate configuration changed; allocate a new build')
        # A pending notary operation may have stapled bytes before recording success.
        if steps.get('build', {}).get('status') == 'succeeded' and steps.get('notarize', {}).get('status') != 'pending':
            try:
                store.artifact(state)
            except ReleaseError as error:
                blockers.append(str(error))
        if steps.get('verify', {}).get('status') == 'succeeded':
            for relative, sha in steps['verify']['details']['files'].items():
                p = contained(store.path, relative)
                if not p.is_file() or file_digest(p) != sha:
                    blockers.append('Verified update metadata missing or changed: ' + relative)
        if through != 'artifact' and steps.get('build', {}).get('status') in ('pending', 'failed'):
            blockers.append('Build incomplete; inspect retained archive/export before retrying the build command')
        notary = steps.get('notarize', {})
        if 'notarize' in remaining and notary.get('status') == 'pending' and not notary.get('details', {}).get('submissionID'):
            blockers.append('Apple submission outcome unknown; reconcile using notarize --submission-id before resuming')
    if not state or any(x in remaining for x in ('check', 'reserve', 'build', 'notarize', 'verify')):
        snap = source(root)
        if snap['dirty']:
            blockers.append('Dirty checkout; commit task inputs before preparing a distribution candidate')
        if state and snap != state['source']:
            blockers.append('Source/toolchain changed; allocate a new build')
        if not state and candidate != f'{current["version"]}-{current["build"]}':
            blockers.append('New candidate must match committed version inputs')
    if 'build' in remaining:
        for key in ('developerID', 'sparklePublicKey', 'publicBaseURL'):
            if not c[key]:
                blockers.append('Configure ' + key)
    if 'notarize' in remaining and not c['notaryProfile']:
        blockers.append('Configure notaryProfile')
    if any(x in EXTERNAL - {'notarize'} for x in remaining):
        if 'private' not in c['targets']:
            blockers.append('Configure private R2 target')
        else:
            try:
                profiles = run(['aws', 'configure', 'list-profiles']).decode().splitlines()
                profile = c['targets']['private']['profile']
                if profile not in profiles:
                    blockers.append('Configure AWS profile: ' + profile)
            except (ReleaseError, OSError):
                blockers.append('AWS profile lookup unavailable')
    complete = not remaining and not blockers
    return {'candidate': candidate, 'through': through, 'steps': rows,
            'nextStep': remaining[0] if remaining else None,
            'blockers': blockers, 'complete': complete,
            **({'artifact': {**state['artifact'], 'path': str(store.path / state['artifact']['file'])}}
               if through == 'artifact' and complete else {}),
            'publicExposure': False, 'manualQualification': 'separate installed-App evidence required',
            'publication': 'separate reviewed prepare/promote and website deployment'}


def main(argv=None, root=release.ROOT):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--candidate')
    parser.add_argument('--through', choices=STAGES, default='verify')
    parser.add_argument('--execute', action='store_true', help='execute incomplete steps; default is a read-only plan')
    parser.add_argument('--confirm', action='store_true', help='authorize the planned Apple/private R2 effects')
    args = parser.parse_args(argv)
    root = Path(root)
    try:
        current = release.version_inputs(root)
        candidate = args.candidate or f'{current["version"]}-{current["build"]}'
        plan = inspect(root, candidate, args.through)
        if not args.execute:
            print(json.dumps(plan, indent=2))
            return 0
        require(not plan['blockers'], '; '.join(plan['blockers']))
        external = [r['step'] for r in plan['steps'] if r['status'] != 'succeeded' and r['step'] in EXTERNAL]
        require(not external or args.confirm,
                'Pipeline has Apple/private R2 effects (' + ', '.join(external) + '); specify --confirm')
        store = Store(root, candidate)
        with lock(store.path / '.pipeline.lock'):
            for step in STAGES[args.through]:
                # Re-read evidence after every command, rather than trusting a saved plan.
                plan = inspect(root, candidate, args.through)
                require(not plan['blockers'], '; '.join(plan['blockers']))
                row = next(r for r in plan['steps'] if r['step'] == step)
                if row['status'] == 'succeeded':
                    continue
                require(step not in EXTERNAL or args.confirm, 'External pipeline step requires --confirm')
                print('Pipeline: ' + step, flush=True)
                require(release.main(row['command'][1:], root) == 0,
                        'Pipeline stopped at ' + step + '; inspect status and resume matching inputs')
            plan = inspect(root, candidate, args.through)
            require(plan['complete'], 'Pipeline did not complete its requested boundary')
        print(json.dumps(plan, indent=2))
        return 0
    except (ReleaseError, OSError, KeyError, ValueError) as error:
        print('spira-release pipeline: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
