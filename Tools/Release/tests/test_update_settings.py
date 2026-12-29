"""Public update defaults and build overrides share one validated contract."""
import contextlib
import io
import json
from unittest.mock import patch

from test_release import ReleaseFixture
import release
import update_settings
from model import ReleaseError
from transport import url


class UpdateSettingsTests(ReleaseFixture):
    def test_release_resolves_the_same_defaults_as_xcodegen(self):
        fragment = json.loads((self.root/'release/distribution/update-settings.json').read_text())
        settings = fragment['targets']['Spira']['settings']['base']
        self.assertEqual(url(self.config['publicBaseURL'], self.config['feedKey']), settings['SPIRA_UPDATE_FEED_URL'])
        self.assertEqual(self.config['sparklePublicKey'], settings['SPIRA_UPDATE_PUBLIC_KEY'])
        settings['SPIRA_UPDATE_FEED_URL'] = 'https://example.com/another/feed.xml'
        (self.root/'release/distribution/update-settings.json').write_text(json.dumps(fragment))
        changed = release.config(self.root)
        self.assertEqual(changed['publicBaseURL'], 'https://example.com')
        self.assertEqual(changed['feedKey'], 'another/feed.xml')

    def test_duplicate_release_values_are_rejected_instead_of_silently_overridden(self):
        path = self.root/'release/distribution/config.json'
        raw = json.loads(path.read_text())
        raw['publicBaseURL'] = 'https://wrong.example.com'
        path.write_text(json.dumps(raw))
        with self.assertRaisesRegex(ReleaseError, 'belong only'):
            release.config(self.root)

    def test_build_validation_rejects_missing_feed_and_invalid_key(self):
        valid = url(self.config['publicBaseURL'], self.config['feedKey'])
        key = self.config['sparklePublicKey']
        for feed, public_key in [(None, key), ('', key), ('http://example.com/feed.xml', key),
                                 ('https://example.com/feed.xml?token=secret', key),
                                 ('https://example.com/feed.xml#fragment', key),
                                 ('https://user:password@example.com/feed.xml', key),
                                 (valid, None), (valid, 'not base64'), (valid, 'YQ==')]:
            with self.subTest(feed=feed), self.assertRaises((ReleaseError, ValueError)):
                update_settings.validate_values(feed, public_key)

    def test_rehearsal_override_is_validated_without_changing_production_defaults(self):
        before = update_settings.public_config(self.root)
        feed = 'https://updates-test.prizm.com.tw/spira/rehearsals/fixture/feeds/appcast.xml'
        env = {'SPIRA_UPDATE_FEED_URL':feed, 'SPIRA_UPDATE_PUBLIC_KEY':self.config['sparklePublicKey']}
        with patch('update_settings.ROOT', self.root), patch('sys.argv', ['update_settings.py', '--validate-build']), patch.dict('os.environ', env, clear=True), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(update_settings.main(), 0)
        self.assertEqual(update_settings.public_config(self.root), before)
        with patch('update_settings.ROOT', self.root), patch('sys.argv', ['update_settings.py', '--validate-build']), patch.dict('os.environ', {}, clear=True), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(update_settings.main(), 1)

    def test_fragment_cannot_introduce_unrelated_build_settings(self):
        path = self.root/'release/distribution/update-settings.json'
        fragment = json.loads(path.read_text())
        fragment['targets']['Spira']['settings']['base']['CODE_SIGN_IDENTITY'] = '-'
        path.write_text(json.dumps(fragment))
        with self.assertRaisesRegex(ReleaseError, 'Unexpected'):
            update_settings.public_config(self.root)
