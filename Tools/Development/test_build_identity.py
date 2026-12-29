import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest

from write_build_identity import content_hash, identity, inspect_bundle, read_identity, source_identity


class BuildIdentityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git('init', '-q')
        self.git('config', 'user.email', 'fixture@example.invalid'); self.git('config', 'user.name', 'Fixture')
        for path, data in {'Spira/Input.swift': b'let x = 1\n', 'docs/README.md': b'guide',
                           '.gitignore': b'.build/\nignored/\n'}.items(): self.write(path, data)
        self.commit()

    def git(self, *args):
        return subprocess.check_output(['git', '-C', str(self.root), '-c', 'core.hooksPath=/dev/null', *args])

    def write(self, path, data):
        target = self.root / path; target.parent.mkdir(parents=True, exist_ok=True); target.write_bytes(data)

    def commit(self):
        self.git('add', '.'); self.git('commit', '-qm', 'Fixture')

    def test_hash_has_fixed_domain_framing_and_bytewise_path_order(self):
        expected = b'SpiraProductInputs/v1\0' + b'\0\0\0\0\0\0\0\1a\1\0\0\0\0\0\0\0\1x'
        self.assertEqual(content_hash({'a': b'x'}), hashlib.sha256(expected).hexdigest())
        self.assertEqual(content_hash({'é': b'1', 'a': b'2'}), content_hash({'a': b'2', 'é': b'1'}))
        self.assertNotEqual(content_hash({'a': None}), content_hash({'a': b''}))
        self.assertNotEqual(content_hash({'a': b'bc'}), content_hash({'ab': b'c'}))

    def test_source_edit_add_delete_and_commit_have_explicit_identity(self):
        original = source_identity(self.root); self.assertFalse(original['dirty'])
        self.write('Spira/Input.swift', b'let x = 2\n')
        changed = source_identity(self.root); self.assertTrue(changed['dirty'])
        self.assertNotEqual(changed['sourceContentSHA256'], original['sourceContentSHA256'])
        self.commit(); committed = source_identity(self.root)
        self.assertFalse(committed['dirty']); self.assertEqual(committed['sourceContentSHA256'], changed['sourceContentSHA256'])
        self.assertNotEqual(committed['sourceRevision'], original['sourceRevision'])
        self.write('Spira/Added.swift', b'new')
        self.assertNotEqual(source_identity(self.root)['sourceContentSHA256'], committed['sourceContentSHA256'])
        (self.root / 'Spira/Added.swift').unlink(); (self.root / 'Spira/Input.swift').unlink()
        deleted = source_identity(self.root)
        self.assertTrue(deleted['dirty']); self.assertEqual(deleted['sourceContentSHA256'], content_hash({'Spira/Input.swift': None}))

    def test_docs_tests_generated_outputs_and_python_cache_do_not_change_identity(self):
        original = source_identity(self.root)
        for path in ['docs/README.md', 'SpiraTests/Test.swift', '.build/Cache', 'Spira.xcodeproj/project.pbxproj',
                     'Spira.xcodeproj/xcshareddata/xcschemes/Spira.xcscheme', 'Tools/Development/__pycache__/test.pyc',
                     'Tools/Development/test.pyc', 'ignored/Test.swift']:
            self.write(path, b'changed')
        self.assertEqual(source_identity(self.root), original)
        os.symlink('Input.swift', self.root / 'Spira/Link.swift')
        self.assertEqual(source_identity(self.root), original)

    def test_declared_product_roots_and_metadata_are_target_specific(self):
        a = identity(self.root, 'Spira', '27', '9'); b = identity(self.root, 'SpiraSettings', '27', '9')
        self.assertEqual(a['sourceContentSHA256'], b['sourceContentSHA256']); self.assertNotEqual(a['target'], b['target'])
        for path in ['Packages/SpiraExtensionKit/Package.swift', 'Packages/SpiraExtensionKit/Sources/CLI.swift',
                     'Tools/Development/new.py', 'Tools/Extensions/new.py', 'Tools/Localization/new.py',
                     'Tools/Release/new.py', 'project.yml', 'release/distribution/update-settings.json',
                     'devkit-project.json', 'devkit-lock.json', 'spira-devkit.json']:
            before = source_identity(self.root); self.write(path, b'input')
            self.assertNotEqual(source_identity(self.root)['sourceContentSHA256'], before['sourceContentSHA256'], path)

    def test_bundle_inspection_matches_runner_algorithm_and_never_substitutes_checkout(self):
        app = self.root / 'Spira.app'; resources = app / 'Contents/Resources'; resources.mkdir(parents=True)
        self.assertEqual(read_identity(app), {'status': 'unavailable'})
        binary = app / 'Contents/MacOS/Spira'; binary.parent.mkdir(); binary.write_bytes(b'fixture executable')
        info = plistlib.dumps({'CFBundleExecutable': 'Spira'}); (app / 'Contents/Info.plist').write_bytes(info)
        embedded = identity(self.root, 'Spira', '27', '9')
        (resources / 'SpiraBuildIdentity.json').write_text(json.dumps(embedded))
        value = inspect_bundle(app)
        self.assertEqual(value['identity'], embedded)
        self.assertEqual(value['executableSHA256'], hashlib.sha256(binary.read_bytes()).hexdigest())
        self.assertEqual(value['runnerFingerprintSHA256'], hashlib.sha256(info + binary.read_bytes()).hexdigest())
        self.assertNotEqual(value['executableSHA256'], value['runnerFingerprintSHA256'])
        receipt = self.root / 'receipt.json'
        receipt.write_text(json.dumps({'app': str(app), 'fingerprint': value['runnerFingerprintSHA256'], 'productSHA256': value['productSHA256']}))
        self.assertTrue(inspect_bundle(app, receipt)['runnerReceiptMatches'])
        binary.write_bytes(b'other executable')
        with self.assertRaises(ValueError): inspect_bundle(app, receipt)


if __name__ == '__main__': unittest.main()
