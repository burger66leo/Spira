"""Inspect owned executables, resources and notices without launching the application."""
from pathlib import Path
import sys

from model import ReleaseError, require

RETIRED = (
    b'polar.sh', b'freePreparationSeconds', b'customerPortalURL', b'/api/spira/trial', b'tw.com.prizm.spira.license',
    b'tw.com.prizm.spira.trial', b'LicenseAccessStore', b'LicenseLiveComposition',
    b'TrialController', b'LicenseSettingsSection',
)


# Binary plists and compiled translations can store strings as UTF-16.
MARKERS = tuple(marker.decode('ascii').lower().encode(encoding)
                for marker in RETIRED for encoding in ('ascii', 'utf-16-le', 'utf-16-be'))


def verify_content(path, *, exported=False):
    require(path.is_file() and not path.is_symlink(), f'Invalid bundle file: {path.name}')
    data = path.read_bytes().lower()
    # Local diagnostic binaries retain debug paths. Distribution exports must be stripped.
    if exported:
        require(b'/users/' not in data and b'/volumes/' not in data,
                f'Workstation path in exported executable: {path.name}')
    require(not any(marker in data for marker in MARKERS),
            f'Retired activation or trial marker in {path.name}')


def verify_free_client(root, app, *, exported=False):
    root, app = Path(root), Path(app)
    helper = app / 'Contents/Helpers/SpiraSettings.app'
    for product in (app, helper):
        resources = product / 'Contents/Resources'
        for name in ('LICENSE', 'NOTICES.md'):
            verify_notice(resources / name, root / name)
        for manifest in (root / 'Spira/Resources/Extensions').glob('*/manifest.json'):
            notice = manifest.with_name('LICENSE')
            verify_notice(resources / 'Extensions' / manifest.parent.name / 'LICENSE', notice)
        verify_content(product / 'Contents/Info.plist')
        for path in resources.rglob('*'):
            require(not path.is_symlink(), f'Unexpected resource link: {path.name}')
            if path.is_dir():
                continue
            name = path.name.lower()
            require(not (name.startswith(('trial', 'commerce')) and name.endswith('.json')),
                    f'Retired commercial configuration in {product.name}: {path.name}')
            verify_content(path)
        for name in ('Rectangle.txt', '3FDragUnstuck.txt', 'Sparkle.txt'):
            verify_notice(resources / name, root / 'Spira/Resources/Licenses' / name)
    verify_notice(app / 'Contents/Resources/CLI/LICENSE', root / 'Packages/SpiraExtensionKit/LICENSE')
    for binary in (app / 'Contents/MacOS/Spira', helper / 'Contents/MacOS/SpiraSettings',
                   app / 'Contents/Helpers/spira'):
        require(binary.is_file() and not binary.is_symlink(), f'Missing executable: {binary.name}')
        verify_content(binary, exported=exported)


def verify_notice(path, expected):
    require(path.is_file() and not path.is_symlink() and path.read_bytes() == expected.read_bytes(),
            f'Missing or changed notice: {path.name}')


if __name__ == '__main__':
    try:
        verify_free_client(Path(__file__).resolve().parents[2], Path(sys.argv[1]))
    except (OSError, ReleaseError) as error:
        sys.exit(str(error))
