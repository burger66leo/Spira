#!/usr/bin/env python3
"""Disposable fake-DMG packaging/R2 probe; never creates release evidence."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import sys
import uuid
from model import ReleaseError, atomic_json, digest, now, require, run
from release import ROOT, config
from transport import R2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--confirm', action='store_true',
                        help='upload a disposable fake DMG to the configured private bucket and delete it')
    args = parser.parse_args()
    try:
        require(args.confirm, 'Specify --confirm for the private upload/cleanup probe')
        c = config(ROOT)
        backend = R2(c, 'private')
        probe = str(uuid.uuid4())
        output = ROOT / '.build/release-smoke' / probe
        staging = output / 'payload'
        staging.mkdir(parents=True)
        (staging / 'FAKE-DMG-README.txt').write_text(
            'Spira transport test only. Contains no application.\n'
            'Unsigned, not notarized, and never eligible for Sparkle publication.\n')
        dmg = output / f'Spira-FAKE-{probe}.dmg'
        run(['hdiutil', 'create', '-srcfolder', staging, '-volname', 'Spira FAKE TEST',
             '-format', 'UDZO', dmg], timeout=300)
        run(['hdiutil', 'verify', dmg], timeout=90)
        data = dmg.read_bytes()
        key = f'spira/setup-probes/{probe}/{dmg.name}'
        receipt = {'schemaVersion': 1, 'kind': 'fake-dmg-private-probe',
                   'startedAt': now(), 'artifact': str(dmg), 'sha256': digest(data),
                   'target': 'private', 'bucket': backend.bucket, 'objectKey': key,
                   'releaseQualified': False, 'checks': {'dmgStructure': True}}
        receipt_path = output / 'probe.json'
        atomic_json(receipt_path, receipt)
        try:
            backend.immutable(key, data, 'application/x-apple-diskimage')
            require(backend.get(key)[0] == data, 'Fake DMG read-back mismatch')
            receipt['checks']['uploadReadback'] = True
            backend.immutable(key, data, 'application/x-apple-diskimage')
            receipt['checks']['idempotentRetry'] = True
        finally:
            # The unique probe prefix is never used for a release or feed object.
            try:
                backend.delete(key)
                require(backend.get(key)[0] is None, 'Probe cleanup was not confirmed')
                receipt['checks']['remoteCleanup'] = True
            finally:
                receipt['finishedAt'] = now()
                atomic_json(receipt_path, receipt)
        print(json.dumps({'artifact': str(dmg), 'evidence': str(receipt_path),
                          'checks': receipt['checks'], 'releaseQualified': False}, indent=2))
        return 0
    except (ReleaseError, OSError, ValueError) as error:
        print('private-smoke: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
