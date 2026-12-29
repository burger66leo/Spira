"""Hosting probes stay diagnostic; explicit initialization only creates an absent feed."""
import contextlib
import io
import subprocess
from types import SimpleNamespace
from unittest.mock import patch

from test_release import ReleaseFixture, MemoryR2
import hosting
from model import ReleaseError
from transport import ConditionalConflict, R2


class HostingTests(ReleaseFixture):
    def test_feed_plan_is_read_only_and_does_not_require_private_credentials(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response') as http, patch('hosting.inventory') as inventory, contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(hosting.main(['--initialize-feed'], self.root), 0)
        self.assertEqual(self.public.writes + self.private.writes, 0)
        http.assert_not_called()
        inventory.assert_not_called()

    def test_feed_creation_and_repeat_preserve_bytes(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=self.http):
            report = {}
            hosting.initialize_feed(self.config, report, True)
            self.assertEqual(report['status'], 'passed')
            self.assertTrue(report['publicationPerformed'])
            self.assertEqual(self.public.objects[self.config['feedKey']], hosting.EMPTY_FEED)
            self.assertEqual(hosting.parse_feed(hosting.EMPTY_FEED).findall('channel/item'), [])
            writes = self.public.writes
            report = {}
            hosting.initialize_feed(self.config, report, True)
            self.assertFalse(report['publicationPerformed'])
            self.assertEqual(self.public.writes, writes)
            self.assertEqual(self.private.writes, 0)

    def test_existing_releases_are_never_replaced(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=self.http):
            current = b'<rss><channel><item><title>Published release</title></item></channel></rss>'
            self.public.objects[self.config['feedKey']] = current
            hosting.initialize_feed(self.config, {}, True)
        self.assertEqual(self.public.objects[self.config['feedKey']], current)
        self.assertEqual(self.public.writes, 0)

    def test_feed_appearing_during_initialization_is_not_erased(self):
        factory = self.backends()
        original = self.public.get
        reads = 0
        def changed(key):
            nonlocal reads
            if key == self.config['feedKey']:
                reads += 1
                if reads == 2:
                    self.public.objects[key] = b'<rss><channel><item/></channel></rss>'
            return original(key)
        with patch('hosting.R2', side_effect=factory), patch.object(self.public, 'get', side_effect=changed), patch('hosting.response') as http:
            with self.assertRaisesRegex(ReleaseError, 'Remote feed changed'):
                hosting.initialize_feed(self.config, {}, True)
        self.assertIn(b'<item/>', self.public.objects[self.config['feedKey']])
        http.assert_not_called()

    def test_initialization_failure_retains_evidence_and_retry_does_not_rewrite(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=OSError('offline')), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(hosting.main(['--initialize-feed', '--confirm'], self.root), 1)
        import json
        evidence = list((self.root/'.build/release-infrastructure/production').glob('*/result.json'))
        self.assertEqual(len(evidence), 1)
        self.assertEqual(json.loads(evidence[0].read_text())['status'], 'failed')
        writes = self.public.writes
        with patch('hosting.R2', return_value=self.public), patch('hosting.response', side_effect=self.http):
            hosting.initialize_feed(self.config, {}, True)
        self.assertEqual(self.public.writes, writes)

    def test_stale_or_cached_served_feed_cannot_pass(self):
        factory = self.backends()
        self.public.objects[self.config['feedKey']] = hosting.EMPTY_FEED
        for data, cache, error in [(b'stale', 'DYNAMIC', 'Served feed differs'), (hosting.EMPTY_FEED, 'HIT', 'bypass')]:
            with patch('hosting.R2', side_effect=factory), patch('hosting.response', return_value=(data, {'cache':cache})):
                with self.assertRaisesRegex(ReleaseError, error):
                    hosting.initialize_feed(self.config, {}, True)

    def backends(self):
        self.private, self.public = MemoryR2(), MemoryR2()
        for name, backend in [('private', self.private), ('public', self.public)]:
            backend.target = self.config['targets'][name]
            backend.bucket = backend.target['bucket']
        return lambda c, target: self.private if target == 'private' else self.public

    def http(self, address):
        key = address.removeprefix(self.config['publicBaseURL'] + '/')
        return self.public.objects[key], {'status':200, 'cache':'HIT' if '/releases/' in key else 'DYNAMIC'}

    def test_inventory_does_not_verify_or_write_credentials(self):
        with patch('hosting.run', return_value=b'spira-r2\nspira-r2-public\n'), patch('hosting.R2') as remote:
            report = hosting.inventory(self.config)
        self.assertFalse(report['credentialsVerified'])
        self.assertEqual(report['blockers'], [])
        remote.assert_not_called()

    def test_missing_profile_is_explicit(self):
        with patch('hosting.run', return_value=b'spira-r2\n'):
            report = hosting.inventory(self.config)
        self.assertEqual(report['blockers'], ['Configure AWS profile: spira-r2-public'])

    def test_probe_requires_confirmation_before_remote_access(self):
        with patch('hosting.run', return_value=b'spira-r2\nspira-r2-public\n'), patch('hosting.R2') as remote, contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(hosting.main(['--probe'], self.root), 1)
        remote.assert_not_called()

    def test_probe_checks_actual_conflict_lock_and_cache_without_publishing(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=self.http):
            report = {'blockers':[]}
            hosting.probe(self.config, report)
        self.assertEqual(report['status'], 'passed')
        self.assertTrue(report['credentialsVerified'])
        for backend in (self.private, self.public):
            self.assertNotIn(self.config['feedKey'], backend.objects)
            self.assertFalse(any(key.endswith('.dmg') or '/reservations/' in key or key.endswith('.publisher-lock') for key in backend.objects))

    def test_cached_mutable_control_object_is_a_failure(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=lambda address:(self.http(address)[0], {'status':200, 'cache':'HIT'})):
            with self.assertRaisesRegex(ReleaseError, 'bypass'):
                hosting.probe(self.config, {'blockers':[]})

    def test_missing_cache_hit_does_not_report_success(self):
        with patch('hosting.R2', side_effect=self.backends()), patch('hosting.response', side_effect=lambda address:(self.http(address)[0], {'status':200, 'cache':'DYNAMIC'})):
            report = {'blockers':[]}
            with self.assertRaisesRegex(ReleaseError, 'HIT not observed'):
                hosting.probe(self.config, report)
        self.assertNotIn('status', report)

    def test_same_public_private_bucket_rejected_before_writes(self):
        factory = self.backends()
        self.public.bucket = self.private.bucket
        with patch('hosting.R2', side_effect=factory):
            with self.assertRaisesRegex(ReleaseError, 'separate'):
                hosting.probe(self.config, {'blockers':[]})
        self.assertEqual(self.private.writes + self.public.writes, 0)

    def test_s3_conflicts_are_distinguished_from_unknown_failures(self):
        backend = R2(self.config, 'public')
        for message in (b'An error occurred (PreconditionFailed)', b'An error occurred (412)'):
            with patch('transport.subprocess.run', return_value=SimpleNamespace(returncode=1, stderr=message)):
                with self.assertRaises(ConditionalConflict):
                    backend.put('probe', b'bytes', 'text/plain', 'no-store', absent=True)
        with patch('transport.subprocess.run', return_value=SimpleNamespace(returncode=1, stderr=b'secret service detail')):
            with self.assertRaisesRegex(ReleaseError, 'service output withheld') as error:
                backend.put('probe', b'bytes', 'text/plain', 'no-store', absent=True)
        self.assertNotIsInstance(error.exception, ConditionalConflict)
        self.assertNotIn('secret service detail', str(error.exception))
        with patch('transport.subprocess.run', side_effect=subprocess.TimeoutExpired('aws', 180)):
            with self.assertRaisesRegex(ReleaseError, 'outcome unknown'):
                backend.put('probe', b'bytes', 'text/plain', 'no-store', absent=True)

    def test_transport_outage_cannot_count_as_conditional_conflict(self):
        factory = self.backends()
        original = self.private.put
        def outage(key, data, *args, **kwargs):
            if key in self.private.objects and kwargs.get('absent'):
                raise ReleaseError('service unavailable')
            return original(key, data, *args, **kwargs)
        with patch('hosting.R2', side_effect=factory), patch.object(self.private, 'put', side_effect=outage):
            with self.assertRaisesRegex(ReleaseError, 'service unavailable'):
                hosting.probe(self.config, {'blockers':[]})
