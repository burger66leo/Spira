from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from free_client import verify_free_client, ReleaseError


class FreeClientTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / 'Spira.app'
        self.helper = self.app / 'Contents/Helpers/SpiraSettings.app'
        self.binaries = [self.app / 'Contents/MacOS/Spira', self.app / 'Contents/Helpers/spira',
                         self.helper / 'Contents/MacOS/SpiraSettings']
        for binary in self.binaries:
            self.write(binary, b'fixture')
        for name in ('Rectangle.txt', '3FDragUnstuck.txt', 'Sparkle.txt'):
            self.write(self.root / 'Spira/Resources/Licenses' / name)
            for product in (self.app, self.helper):
                self.write(product / 'Contents/Resources' / name)
        self.write(self.root / 'Spira/Resources/Extensions/windows/manifest.json', b'{}')
        self.write(self.root / 'Spira/Resources/Extensions/windows/LICENSE')
        for name in ('LICENSE', 'NOTICES.md'):
            self.write(self.root / name)
        for product in (self.app, self.helper):
            self.write(product / 'Contents/Info.plist')
            for name in ('LICENSE', 'NOTICES.md', 'Extensions/windows/LICENSE'):
                self.write(product / 'Contents/Resources' / name)
        self.write(self.root / 'Packages/SpiraExtensionKit/LICENSE')
        self.write(self.app / 'Contents/Resources/CLI/LICENSE')
        verify_free_client(self.root, self.app)

    def write(self, path, data=b'notice'):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def test_application_and_package_notices_are_required_in_both_bundles(self):
        for product in (self.app, self.helper):
            self.write(product / 'Contents/Info.plist')
            for name in ('LICENSE', 'NOTICES.md', 'Extensions/windows/LICENSE'):
                path = product / 'Contents/Resources' / name
                path.unlink()
                with self.assertRaisesRegex(ReleaseError, 'notice'):
                    verify_free_client(self.root, self.app)
                self.write(path)

    def test_retired_services_in_any_executable(self):
        for binary in self.binaries:
            for marker in (b'tw.com.prizm.spira.license', b'/api/spira/trial', b'api.polar.sh'):
                self.write(binary, b'prefix\x00' + marker)
                with self.assertRaisesRegex(ReleaseError, 'Retired activation'):
                    verify_free_client(self.root, self.app)
            self.write(binary, b'fixture')

    def test_export_rejects_debug_paths_in_each_executable(self):
        verify_free_client(self.root, self.app, exported=True)
        for binary in self.binaries:
            for path in (b'/Users/example/project', b'/Volumes/disk/build'):
                self.write(binary, b'fixture\x00' + path)
                verify_free_client(self.root, self.app)
                with self.assertRaisesRegex(ReleaseError, 'Workstation path'):
                    verify_free_client(self.root, self.app, exported=True)
            self.write(binary, b'fixture')

    def test_renamed_resources_and_metadata(self):
        for product in (self.app, self.helper):
            for name, encoding, value in (
                ('Info.plist', 'utf-16-be', 'customerPortalURL'),
                ('Resources/en.lproj/Settings.strings', 'utf-16-le', 'BUY.POLAR.SH'),
                ('Resources/CLI/route.json', 'utf-8', '/api/spira/trial'),
            ):
                path = product / 'Contents' / name
                self.write(path, value.encode(encoding))
                with self.assertRaisesRegex(ReleaseError, 'Retired activation'):
                    verify_free_client(self.root, self.app)
                self.write(path)

    def test_nested_legacy_files_and_changed_notices(self):
        for product in (self.app, self.helper):
            for name in ('TrialTest.json', 'commerce.JSON'):
                path = product / 'Contents/Resources/nested' / name
                self.write(path)
                with self.assertRaisesRegex(ReleaseError, 'Retired commercial'):
                    verify_free_client(self.root, self.app)
                path.unlink()
            notice = product / 'Contents/Resources/Sparkle.txt'
            self.write(notice, b'truncated')
            with self.assertRaisesRegex(ReleaseError, 'notice'):
                verify_free_client(self.root, self.app)
            self.write(notice)
