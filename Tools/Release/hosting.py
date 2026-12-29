"""Inspect release hosting or probe its actual S3/HTTPS behavior using diagnostic text."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys
import urllib.request
import uuid

import release
from model import ReleaseError, atomic_json, digest, now, require, run
from transport import ConditionalConflict, R2, parse_feed, url


EMPTY_FEED = (b'<?xml version="1.0" encoding="utf-8"?>\n'
              b'<rss version="2.0"><channel><title>Spira</title>'
              b'<description>Spira software updates</description>'
              b'<language>en</language></channel></rss>\n')


def initialize_feed(c, report, confirm=False):
    """Plan or create an absent production feed; never replace existing bytes."""
    backend = R2(c, 'public')
    key = c['feedKey']
    current, _ = backend.get(key)
    if current is not None:
        parse_feed(current)
    report.update({'operation':'initialize-feed', 'target':backend.target,
                   'feedURL':url(c['publicBaseURL'], key),
                   'priorFeedSHA256':digest(current) if current is not None else None,
                   'desiredFeedSHA256':digest(current if current is not None else EMPTY_FEED),
                   'wouldCreate':current is None, 'publicationPerformed':False,
                   'status':'planned'})
    if not confirm:
        return
    if current is None:
        with backend.publisher(key):
            # Reconcile a concurrent initializer, but never erase a published update.
            actual, _ = backend.get(key)
            require(actual is None or actual == EMPTY_FEED,
                    'Remote feed changed; inspect before retry')
            if actual is None:
                backend.put(key, EMPTY_FEED, 'application/rss+xml; charset=utf-8',
                            'no-cache, no-store, max-age=0, must-revalidate', absent=True)
                report['publicationPerformed'] = True
            require(backend.get(key)[0] == EMPTY_FEED, 'Origin feed differs; reconcile before retry')
        current = EMPTY_FEED
    actual, headers = response(report['feedURL'])
    require(actual == current, 'Served feed differs; inspect CDN before retry')
    require(headers['cache'] in ('DYNAMIC', 'BYPASS'), 'Feed must bypass CDN cache')
    report.update({'feedHTTPS':headers, 'status':'passed', 'releasePublicationPerformed':False})
    # An existing populated feed is preserved; initialization does not advertise a release.


def response(address):
    request = urllib.request.Request(address, headers={'User-Agent':'SpiraRelease/1.0'})
    with urllib.request.urlopen(request, timeout=60) as result:
        require(result.geturl() == address, 'Unexpected hosting redirect')
        return result.read(), {'status':result.status, 'cache':result.headers.get('CF-Cache-Status'),
                               'cacheControl':result.headers.get('Cache-Control')}


def inventory(c):
    profiles = run(['aws', 'configure', 'list-profiles']).decode().splitlines()
    blockers = []
    for name in ('private', 'public'):
        if name not in c['targets']:
            blockers.append('Configure R2 target: ' + name)
        elif c['targets'][name]['profile'] not in profiles:
            blockers.append('Configure AWS profile: ' + c['targets'][name]['profile'])
    return {'publicBaseURL':c['publicBaseURL'], 'feedURL':url(c['publicBaseURL'], c['feedKey']),
            'targets':c['targets'], 'blockers':blockers,
            'credentialsVerified':False, 'publicationPerformed':False}


def probe(c, report):
    """No release binaries, channel feed writes, or canonical build reservations."""
    require(not report['blockers'], '; '.join(report['blockers']))
    private = R2(c, 'private')
    public = R2(c, 'public')
    require((private.target['accountID'], private.bucket) != (public.target['accountID'], public.bucket),
            'Private and public release storage must be separate')
    token = uuid.uuid4().hex
    prefix = 'spira/infrastructure-probes/' + token
    immutable = 'spira/releases/_hosting-probes/' + token + '/immutable.txt'
    payload = b'Spira hosting probe only. This is not an App release.\n'
    report.update({'probeID':token, 'objects':{'private':[prefix+'/conditional.txt'],
                  'public':[prefix+'/mutable.txt', immutable]}, 'observedAt':now()})
    for target, backend in (('private', private), ('public', public)):
        key = prefix + ('/conditional.txt' if target == 'private' else '/mutable.txt')
        backend.put(key, payload, 'text/plain; charset=utf-8', 'no-store', absent=True)
        actual, etag = backend.get(key)
        require(actual == payload and etag, target + ' read-back differs')
        # Exercise real conditional writes and the same cross-host lock as publication,
        # using a diagnostic key, never the production feed or build ledger.
        try:
            backend.put(key, b'must-not-overwrite', 'text/plain', 'no-store', absent=True)
        except ConditionalConflict:
            pass
        else:
            raise ReleaseError(target + ' failed If-None-Match conflict protection')
        require(backend.get(key)[0] == payload, target + ' conditional conflict changed bytes')
        with backend.publisher(key):
            try:
                with backend.publisher(key):
                    raise ReleaseError('Publisher lock allowed a second owner')
            except ReleaseError as error:
                require('locked' in str(error), 'Publisher lock did not reject the second owner')
            changed = payload + b'Conditional replacement verified.\n'
            backend.put(key, changed, 'text/plain; charset=utf-8', 'no-store', etag=etag)
            require(backend.get(key)[0] == changed, target + ' conditional replacement differs')
            try:
                backend.put(key, b'must-not-overwrite', 'text/plain', 'no-store', etag=etag)
            except ConditionalConflict:
                pass
            else:
                raise ReleaseError(target + ' failed stale If-Match conflict protection')
            require(backend.get(key)[0] == changed, target + ' stale replacement changed bytes')
        require(backend.get(key+'.publisher-lock')[0] is None, target + ' lock not released')
        report[target+'S3'] = 'read/write/conflict/conditional replacement/publisher lock passed'
        if target == 'public':
            actual, headers = response(url(c['publicBaseURL'], key))
            require(actual == changed, 'Public mutable HTTPS bytes differ')
            require(headers['cache'] in ('DYNAMIC', 'BYPASS'), 'Mutable objects must bypass CDN cache')
            report['mutableHTTPS'] = headers
    public.immutable(immutable, payload, 'text/plain; charset=utf-8')
    observations = []
    for _ in range(4):
        actual, headers = response(url(c['publicBaseURL'], immutable))
        require(actual == payload, 'Public immutable HTTPS bytes differ')
        observations.append(headers)
        if headers['cache'] == 'HIT':
            break
    report['immutableHTTPS'] = observations
    require(any(x['cache'] == 'HIT' for x in observations), 'CDN cache HIT not observed; inspect effective rules')
    report.update({'credentialsVerified':True, 'probeSHA256':digest(payload), 'status':'passed'})


def main(argv=None, root=release.ROOT):
    parser = argparse.ArgumentParser(description=__doc__)
    operation = parser.add_mutually_exclusive_group()
    operation.add_argument('--probe', action='store_true', help='write retained diagnostic text and verify S3/HTTPS/cache/locks')
    operation.add_argument('--initialize-feed', action='store_true', help='plan creation of an absent empty production feed; never overwrite an existing feed')
    parser.add_argument('--confirm', action='store_true', help='authorize the selected diagnostic writes or empty-feed creation')
    args = parser.parse_args(argv)
    root = Path(root)
    report = None
    evidence = None
    try:
        c = release.config(root)
        if args.initialize_feed:
            report = {'observedAt':now()}
            if args.confirm:
                evidence = root/'.build/release-infrastructure/production'/uuid.uuid4().hex/'result.json'
            initialize_feed(c, report, args.confirm)
            if evidence is not None:
                atomic_json(evidence, report)
                report['evidence'] = str(evidence)
        else:
            report = inventory(c)
        if args.probe:
            require(args.confirm, 'Hosting probe writes public/private diagnostic text; specify --confirm')
            evidence = root/'.build/release-infrastructure/production'/uuid.uuid4().hex/'result.json'
            report['status'] = 'pending'
            try:
                probe(c, report)
            finally:
                atomic_json(evidence, report)
            report['evidence'] = str(evidence)
        print(json.dumps(report, indent=2))
        return 0
    except (ReleaseError, OSError, KeyError, ValueError) as error:
        if report is not None and evidence is not None:
            report.update({'status':'failed', 'error':str(error)})
            atomic_json(evidence, report)
        print('spira-release hosting: ' + str(error), file=sys.stderr)
        if evidence is not None:
            print('Evidence: ' + str(evidence), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
