"""Shared XcodeGen update settings; public values only, never signing credentials."""
from __future__ import annotations
import argparse
import base64
import os
from pathlib import Path
import sys
from urllib.parse import urlsplit

from model import ReleaseError, read_json, require
from transport import url

ROOT = Path(__file__).resolve().parents[2]


def validate_values(feed, key):
    require(isinstance(feed, str) and bool(feed), 'Missing SPIRA_UPDATE_FEED_URL')
    parsed = urlsplit(feed)
    base = f'{parsed.scheme}://{parsed.netloc}'
    path = parsed.path.removeprefix('/')
    require(bool(path) and not parsed.query and not parsed.fragment and url(base, path) == feed,
            'Update feed must be an absolute HTTPS object URL without query or fragment')
    require(isinstance(key, str) and bool(key), 'Missing SPIRA_UPDATE_PUBLIC_KEY')
    try:
        require(len(base64.b64decode(key, validate=True)) == 32, 'Invalid Ed25519 update public key')
    except ValueError as error:
        raise ReleaseError('Invalid Ed25519 update public key') from error
    return {'publicBaseURL':base, 'feedKey':path, 'sparklePublicKey':key}


def public_config(root):
    fragment = read_json(Path(root)/'release/distribution/update-settings.json')
    try:
        settings = fragment['targets']['Spira']['settings']['base']
        require(set(settings) == {'SPIRA_UPDATE_FEED_URL', 'SPIRA_UPDATE_PUBLIC_KEY'},
                'Unexpected public update settings')
        require(fragment == {'targets':{'Spira':{'settings':{'base':settings}}}},
                'Update settings fragment must configure only Spira update values')
        return validate_values(settings['SPIRA_UPDATE_FEED_URL'], settings['SPIRA_UPDATE_PUBLIC_KEY'])
    except (KeyError, TypeError) as error:
        raise ReleaseError('Invalid public update settings fragment') from error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--validate-build', action='store_true', required=True)
    parser.parse_args()
    try:
        public_config(ROOT)
        # Xcode resolves defaults from the same fragment. Explicit archive/rehearsal
        # overrides are validated here and matched to their selected target by Apple.verify_app.
        validate_values(os.environ.get('SPIRA_UPDATE_FEED_URL'), os.environ.get('SPIRA_UPDATE_PUBLIC_KEY'))
        print('Update build settings: HTTPS feed and Ed25519 key validated.')
        return 0
    except (ReleaseError, OSError, ValueError) as error:
        print('Update build configuration: '+str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
