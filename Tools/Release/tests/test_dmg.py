from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import sys

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from dmg import package
from model import ReleaseError


class DMGTests(unittest.TestCase):
    def test_pinned_layout_uses_applications_drop_target_before_signing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copytree(TOOLS / 'vendor', root / 'Tools/Release/vendor')
            (root / 'staging/Spira.app').mkdir(parents=True)
            with patch('dmg.run') as execute:
                package(root, root / 'staging', root / 'Spira.dmg')
            render, command = [call.args[0] for call in execute.call_args_list]
            self.assertEqual(render[0], 'swift')
            self.assertEqual(command[:2], ['bash', root / 'Tools/Release/vendor/create-dmg/create-dmg'])
            self.assertIn('--app-drop-link', command)
            self.assertEqual(command[command.index('--app-drop-link') + 1:command.index('--app-drop-link') + 3], ['445', '190'])
            self.assertNotIn('--notarize', command)
            self.assertNotIn('--codesign', command)
            self.assertEqual(command[-2:], [root / 'Spira.dmg', root / 'staging'])

    def test_changed_vendor_bytes_fail_before_execution(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copytree(TOOLS / 'vendor', root / 'Tools/Release/vendor')
            (root / 'staging/Spira.app').mkdir(parents=True)
            script = root / 'Tools/Release/vendor/create-dmg/create-dmg'
            script.write_text(script.read_text() + '\n# changed\n')
            with patch('dmg.run') as execute, self.assertRaisesRegex(ReleaseError, 'Pinned create-dmg source differs'):
                package(root, root / 'staging', root / 'Spira.dmg')
            execute.assert_not_called()

    def test_packaging_rejects_export_logs_in_installation_image(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'staging/Spira.app').mkdir(parents=True)
            (root / 'staging/Packaging.log').write_text('private export output')
            with patch('dmg.run') as execute, self.assertRaisesRegex(ReleaseError, 'only Spira.app'):
                package(root, root / 'staging', root / 'Spira.dmg')
            execute.assert_not_called()
