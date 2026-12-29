"""Rehearsals cannot target production or advertise unverified artifacts."""
import contextlib
import base64
import io
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import rehearsal
from test_release import copy_release_fixture
from model import ReleaseError, atomic_json, file_digest
from transport import fetch, NS

ROOT = Path(__file__).resolve().parents[3]


class RehearsalTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        copy_release_fixture(self.root)
        shutil.copytree(ROOT / 'Tools/Release/schemas', self.root / 'Tools/Release/schemas')
        (self.root / 'project.yml').write_text("    MARKETING_VERSION: '27.0.0'\n    CURRENT_PROJECT_VERSION: 4\n")
        release = self.root / 'release/distribution/versions/27.0.0/release.json'
        data = json.loads(release.read_text())
        data['build'] = 4
        atomic_json(release, data)

    def invoke(self, *args):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return rehearsal.main([*args, '--run', 'fixture'], self.root)

    def test_production_host_and_bucket_rejected(self):
        path = self.root / 'release/distribution/rehearsal.json'
        original = json.loads(path.read_text())
        for changes in ({'publicBaseURL': 'https://downloads.prizm.com.tw'},
                        {'bucket': 'spira-release-private'}):
            atomic_json(path, {**original, **changes})
            with self.assertRaises(ReleaseError):
                rehearsal.configuration(self.root)

    def test_run_path_escape_rejected(self):
        with self.assertRaises(ReleaseError):
            rehearsal.RehearsalStore(self.root, '../production', 'A')

    def test_prepare_creates_only_nonpromotable_plan(self):
        self.assertEqual(self.invoke('prepare'), 0)
        plan = json.loads((self.root / '.build/update-rehearsals/fixture/plan.json').read_text())
        self.assertFalse(plan['promotable'])
        self.assertEqual(plan['builds'], {'A': 5, 'B': 6})
        self.assertEqual(plan['feedKey'], 'spira/rehearsals/fixture/feeds/appcast.xml')
        self.assertFalse((self.root / '.build/releases').exists())
        self.assertEqual(self.invoke('prepare'), 1)

    def test_advertisement_requires_confirmation_and_uploaded_b(self):
        self.assertEqual(self.invoke('prepare'), 0)
        with patch('rehearsal.backend') as backend:
            self.assertEqual(self.invoke('advertise'), 1)
            backend.assert_not_called()
        self.assertEqual(self.invoke('advertise', '--confirm'), 1)

    def test_repeated_rehearsal_can_use_higher_builds_without_changing_project(self):
        self.assertEqual(self.invoke('prepare', '--first-build', '7'), 0)
        plan = json.loads((self.root / '.build/update-rehearsals/fixture/plan.json').read_text())
        self.assertEqual(plan['builds'], {'A': 7, 'B': 8})
        self.assertIn('CURRENT_PROJECT_VERSION: 4', (self.root / 'project.yml').read_text())
        self.assertEqual(self.invoke('status', '--first-build', '9'), 1)

    def test_rehearsal_rejects_regressing_build_override(self):
        self.assertEqual(self.invoke('prepare', '--first-build', '4'), 1)
        self.assertFalse((self.root / '.build/update-rehearsals/fixture/plan.json').exists())

    def test_legacy_run_cannot_mix_snapshot_and_live_builds(self):
        self.assertEqual(self.invoke('prepare'), 0)
        path = self.root / '.build/update-rehearsals/fixture/plan.json'
        plan = json.loads(path.read_text())
        plan['source'] = {'inputs': 'old', 'toolchain': 'Xcode'}
        atomic_json(path, plan)
        with patch('rehearsal.source', return_value={'inputs': 'new', 'toolchain': 'Xcode'}), \
                patch('rehearsal.Apple') as apple:
            self.assertEqual(self.invoke('build', '--slot', 'B'), 1)
            apple.assert_not_called()

    def test_snapshot_freezes_bytes_and_keeps_primary_storage_owner(self):
        (self.root / 'dev').write_text('#!/bin/sh\noriginal\n')
        (self.root / 'input.swift').write_text('original')
        snapshot = {'inputs': 'stable', 'toolchain': 'Xcode'}
        directory = self.root / '.build/frozen'
        with patch('rehearsal.source', return_value=snapshot), \
                patch('rehearsal.run', return_value=b'dev\0input.swift\0'):
            manifest = rehearsal.snapshot_sources(self.root, directory)
        (self.root / 'input.swift').write_text('next edit')
        rehearsal.verify_snapshot(directory, manifest)
        self.assertEqual((directory / 'input.swift').read_text(), 'original')
        self.assertEqual((self.root / 'dev').read_text(), '#!/bin/sh\noriginal\n')
        self.assertIn(str(self.root / 'dev'), (directory / 'dev').read_text())
        (directory / 'input.swift').write_text('tampered')
        with self.assertRaisesRegex(ReleaseError, 'Retained source changed'):
            rehearsal.verify_snapshot(directory, manifest)

    def test_snapshot_rejects_source_changes_during_copy(self):
        (self.root / 'dev').write_text('#!/bin/sh\n')
        with patch('rehearsal.source', side_effect=[{'inputs': 'before'}, {'inputs': 'after'}]), \
                patch('rehearsal.run', return_value=b'dev\0'):
            with self.assertRaisesRegex(ReleaseError, 'while copying'):
                rehearsal.snapshot_sources(self.root, self.root / '.build/frozen')

    def test_changed_verified_bytes_rejected(self):
        store = rehearsal.RehearsalStore(self.root, 'fixture', 'B')
        store.path.mkdir(parents=True)
        dmg = store.path / 'test.dmg'
        dmg.write_bytes(b'dmg')
        feed = store.path / 'feed.xml'
        feed.write_bytes(b'original')
        state = {'artifact': rehearsal.artifact(dmg), 'steps': {'verify': {
            'status': 'succeeded', 'details': {'files': {'feed.xml': file_digest(feed)}}}}}
        feed.write_bytes(b'changed')
        with self.assertRaisesRegex(ReleaseError, 'metadata changed'):
            list(rehearsal.verified_files(store, state))

    def test_public_verification_identifies_release_client(self):
        with patch('transport.urllib.request.urlopen') as opener:
            response = opener.return_value.__enter__.return_value
            response.geturl.return_value = 'https://updates-test.prizm.com.tw/file.dmg'
            response.read.return_value = b'archive'
            self.assertEqual(fetch('https://updates-test.prizm.com.tw/file.dmg'), b'archive')
            request = opener.call_args.args[0]
            self.assertEqual(request.get_header('User-agent'), 'SpiraRelease/1.0')
            response.geturl.return_value = 'http://insecure.example/file.dmg'
            with self.assertRaisesRegex(ReleaseError, 'Insecure redirect'):
                fetch('https://updates-test.prizm.com.tw/file.dmg')

    def test_busy_signature_compiler_retains_staging_and_allows_retry(self):
        distribution, test = rehearsal.configuration(self.root)
        distribution['publicBaseURL'] = test['publicBaseURL']
        store = rehearsal.RehearsalStore(self.root, 'fixture', 'B')
        store.path.mkdir(parents=True)
        dmg = store.path / 'test.dmg'
        dmg.write_bytes(b'dmg')
        state = {'run': 'fixture', 'slot': 'B', 'version': '27.0.0', 'build': 6,
                 'artifact': rehearsal.artifact(dmg), 'steps': {'notarize': {'status': 'succeeded'}}}
        tools = self.root / '.build/release-tools/Sparkle-2.10.0/bin'
        tools.mkdir(parents=True)
        generator = tools / 'generate_appcast'
        generator.write_bytes(b'fixture tool')
        atomic_json(self.root / 'Tools/Release/sparkle-tools.json',
                    {'tools': {'generate_appcast': file_digest(generator)}})
        busy = True

        def run(args, *unused, **kwargs):
            if Path(args[0]).name == 'generate_appcast':
                root = ET.Element('rss')
                item = ET.SubElement(ET.SubElement(root, 'channel'), 'item')
                ET.SubElement(item, f'{{{NS}}}version').text = '6'
                ET.SubElement(item, f'{{{NS}}}shortVersionString').text = '27.0.0'
                ET.SubElement(item, 'enclosure', {'url': test['publicBaseURL'] + '/spira/rehearsals/fixture/B/test.dmg',
                    'length': '3', f'{{{NS}}}edSignature': base64.b64encode(b'x' * 64).decode()})
                Path(args[-2]).write_bytes(ET.tostring(root))
            elif 'path' in args:
                return b'/guarded/mac'
            elif busy:
                raise ReleaseError('BUILD_BUSY')
            return b''

        with patch('rehearsal.Apple'), patch('rehearsal.run', side_effect=run):
            with self.assertRaisesRegex(ReleaseError, 'BUILD_BUSY'):
                rehearsal.verify(store, state, distribution)
            self.assertFalse((store.path / 'updates').exists())
            self.assertEqual(len(list(store.path.glob('.verify-*'))), 1)
            busy = False
            details = rehearsal.verify(store, state, distribution)
        self.assertTrue((store.path / 'updates/appcast.xml').exists())
        self.assertEqual(set(details['files']), {'updates/test.dmg', 'updates/appcast.xml'})


if __name__ == '__main__':
    unittest.main()
