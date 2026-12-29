import json
import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import export_sdk
from verify_public_sdk import check_api


class PublicSDKBoundaryTests(unittest.TestCase):
    def test_frozen_artifacts_keep_original_bytes(self):
        # Frozen evidence is never a defaults seed or an API-baseline update input.
        expected = {
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/CalDays/caldays.json': '1149d5fd0bd56d939ee656d7f179a13a8a85d149c4733ba836419e34dae578d7',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-11-prepublic.json': 'd45315e21f6a593f9b904e38038abe0fd68b8990e5236611df35e71cbef4a9c6',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-12-prepublic.json': 'd29ed734f14700c78d2b9644075d386b15948370c453b153c6470cb374e6f947',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-13-prepublic.json': 'c5b7e857f13635fc7817239d743f65fb2a992a7b7aa2605c79950ae3289c6a62',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-14-prepublic.json': '0f4e21b8edea59186d6507fbf3f63bb19e692dd1458b3e3c10479b6f827bf62c',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-15-prepublic.json': '2341c3238aad1a9adf88608916d938600b1a99d874cecff7bc19bb48a24a553f',
            'SpiraTests/Fixtures/Configuration/schema-7-package-15-prepublic.json': '6f536039705456e6204ddc8c44f5769f73ba39f34add42436a3ea3ac29c90a98',
            'SpiraTests/Fixtures/Configuration/portable-7-prepublic.json': 'd1be7d65627803290323b0923e4627afe7009fec0c6db988e44fce8142bbeb7e',
            'SpiraTests/Fixtures/Configuration/portable-5-prepublic.json': '315da41352bc93c5758324df25e0a1a300cc75537e2052c83114e6f87a48b3dd',
            'SpiraTests/Fixtures/Configuration/preferences-prepublic.json': 'ac7e7a4c1cd103c192e64d4529e0b5407f0f9b710be931a7f18d087cc78ed124',
            'SpiraTests/Fixtures/Configuration/schema-2-package-11-prepublic.json': '57fadfe8431bacef3486282d621038a2c7d5069ea01b9c598d0fdfb2a329da43',
            'SpiraTests/Fixtures/Configuration/schema-2-sdk-1.0.json': '4bbc83bab172aa30619cf25afd9ee2c7bdad9908173d708ea128b16f2149e462',
            'SpiraTests/Fixtures/Configuration/schema-3-package-12-prepublic.json': '8c9f471fbccfa336260f42cde08d0fff680085e4f2e6fd199cd5f1837a1fdb97',
            'SpiraTests/Fixtures/Configuration/schema-5-package-14-prepublic.json': 'e5a3e69907584960b9ed10d60cfa9f21dc029274d94f81512b7b93ac4294d245',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-16-prepublic.json': '42a05661046a54b77cf44503ba058973e4b71e5b62fb465c4efb02a540d4f08d',
            'Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/format-16-package-unit-prepublic.json': '42a05661046a54b77cf44503ba058973e4b71e5b62fb465c4efb02a540d4f08d',
            'SpiraTests/Fixtures/Configuration/windows-build-15.json': 'c5a9821b3f5dc6540736f8c4cb7a964209f9d710fa87635493213e130735dd30',
            'SpiraTests/Fixtures/Configuration/schema-8-package-16-prepublic.json': '788787ff876c1d1ee63622117666bf2797b2698ba8c9a16a1ca2ca68ea31e55c',
            'SpiraTests/Fixtures/Configuration/portable-8-prepublic.json': 'c97ed221c660d465caca2d5897f2adcb750b59d90f3dbe2529d9acb24a776c00',
            'Packages/SpiraExtensionKit/API/1.0-format-16-prepublic.json': '9c770c732515289b0f562621c07bd1a43652fb8c067465725cca51a9ce887b2c',
        }
        for path, digest in expected.items():
            with self.subTest(path=path):
                self.assertEqual(hashlib.sha256((export_sdk.ROOT / path).read_bytes()).hexdigest(), digest)

    def test_export_cannot_include_native_or_host_control_sources(self):
        for source in ['Spira/App/AppCoordinator.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraHostClient/ConfigurationControlClient.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/ConfigurationControl.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/ControlProtocol.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraControlClient/ControlSocket.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraCLI/NativeGestureCommands.swift',
                       'Packages/SpiraExtensionKit/Sources/SpiraCLI/ConfigCommands.swift',
                       'Packages/SpiraExtensionKit/Examples/CalDays/runtime.swift',
                       'Packages/SpiraExtensionKit/Examples/FinderDial/runtime.swift',
                       'Packages/SpiraExtensionKit/Examples/AffinityDial/runtime.swift',
                       'Packages/SpiraExtensionKit/Examples/RaycastFileSearch/runtime.swift',
                       'Packages/SpiraExtensionKit/Examples/WindowHalves/runtime.swift']:
            with self.subTest(source=source), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                manifest = root / 'manifest.json'
                manifest.write_text(json.dumps({'files': {source: 'leak.swift'}}))
                with patch.object(export_sdk, 'MANIFEST', manifest):
                    with self.assertRaises(ValueError):
                        export_sdk.export(root / 'SDK')
                self.assertFalse((root / 'SDK').exists())

    def test_export_includes_author_boundary_tests_without_retired_recommendations(self):
        with tempfile.TemporaryDirectory() as folder:
            destination = export_sdk.export(Path(folder) / 'SDK')
            self.assertTrue((destination / 'Tests/PublicAuthorSDKTests/AuthorInputBoundaryTests.swift').is_file())
            self.assertFalse(any(destination.rglob('TriggerDefaultsTests.swift')))

    def test_export_does_not_replace_an_existing_tree(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            sentinel = root / 'source.txt'
            sentinel.write_text('keep')
            with self.assertRaises(ValueError):
                export_sdk.export(root)
            self.assertEqual(sentinel.read_text(), 'keep')

    def test_source_api_gate_rejects_removal_and_new_cases_of_existing_enums(self):
        baseline = {'symbols': {'enum': {'kind': 'swift.enum', 'declaration': 'enum Route'}}, 'relationships': []}
        with self.assertRaises(ValueError):
            check_api(baseline, {'symbols': {}, 'relationships': []})
        with self.assertRaises(ValueError):
            check_api(baseline, {'symbols': {**baseline['symbols'], 'case': {'kind': 'swift.enum.case', 'declaration': 'case new'}},
                                 'relationships': [('memberOf', 'case', 'enum')]})
        check_api(baseline, {'symbols': {**baseline['symbols'], 'function': {'kind': 'swift.func', 'declaration': 'func added()'}},
                             'relationships': []})
