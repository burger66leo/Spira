"""Selection/evidence checks without compiling or launching native products."""
from collections import Counter
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

from governance import feature_classes
from native_tests import LAYERS, ROOT, discover, main, _run, select, validate_result, validate_inventory


def run(names, root):
    report = root / '.build/native-tests/fixture'
    report.mkdir(parents=True)
    return _run(names, root, report)


class NativeLayerTests(unittest.TestCase):
    @staticmethod
    def tree(identifiers, statuses=None, bundle='SpiraTests'):
        statuses = statuses or ['Passed'] * len(identifiers)
        return {'testNodes': [{'nodeType': 'Test Plan', 'children': [
            {'nodeType': 'Unit test bundle', 'name': bundle, 'children': [
                {'nodeType': 'Test Suite', 'name': 'Fixture', 'children': [
                    {'nodeType': 'Test Case', 'nodeIdentifier': identifier, 'result': status}
                    for identifier, status in zip(identifiers, statuses)]}]}]}]}

    def test_inventory_accepts_complete_selection_and_explicit_skips(self):
        summary = dict(result='Passed', passedTests=2, failedTests=0, skippedTests=1, totalTestCount=3)
        tree = self.tree(['ActiveTests/first()', 'ActiveTests/second()', 'RehearsalTests/remote()'],
                         ['Passed', 'Passed', 'Skipped'])
        result = validate_inventory(summary, tree, ['ActiveTests', 'RehearsalTests'], allowed_skips={'RehearsalTests/remote()'})
        self.assertEqual(result['status'], 'passed')
        self.assertEqual(result['expectedClasses'], result['observedClasses'])

    def test_positive_summary_cannot_hide_missing_or_unexpected_classes(self):
        summary = dict(result='Passed', passedTests=1, failedTests=0, totalTestCount=1)
        for expected in [['ActiveTests', 'MissingTests'], ['DifferentTests']]:
            with self.subTest(expected=expected), self.assertRaisesRegex(ValueError, 'selection mismatch'):
                validate_inventory(summary, self.tree(['ActiveTests/first()']), expected)

    def test_positive_class_summary_cannot_hide_a_missing_method(self):
        summary = dict(result='Passed', passedTests=1, failedTests=0, totalTestCount=1)
        metadata = {'ActiveTests': dict(methods=['ActiveTests/first()', 'ActiveTests/second()'])}
        with self.assertRaisesRegex(ValueError, 'Native method mismatch: missing=.*second'):
            validate_inventory(summary, self.tree(['ActiveTests/first()']), ['ActiveTests'], metadata=metadata)

    def test_inventory_rejects_duplicates_nonterminal_nodes_and_wrong_bundles(self):
        summary = dict(result='Passed', passedTests=2, failedTests=0, totalTestCount=2)
        trees = [self.tree(['ActiveTests/first()', 'ActiveTests/first()']),
                 self.tree(['ActiveTests/first()'], ['unknown']),
                 self.tree(['ActiveTests/first()'], bundle='OtherTests'),
                 {'testNodes': []}, {}, self.tree(['missing-identity']), self.tree(['ActiveTests/'])]
        for tree in trees:
            with self.subTest(tree=tree), self.assertRaises(ValueError):
                validate_inventory(summary, tree, ['ActiveTests'])

    def test_inventory_counts_must_match_summary(self):
        tree = self.tree(['ActiveTests/first()'])
        base = dict(result='Passed', passedTests=1, failedTests=0, totalTestCount=1)
        for changes in [dict(passedTests=2), dict(totalTestCount=2), dict(skippedTests=1),
                        dict(totalTestCount=True), dict(passedTests='1'), dict(expectedFailures=1)]:
            with self.subTest(changes=changes), self.assertRaisesRegex(ValueError, 'count mismatch'):
                validate_inventory(dict(base, **changes), tree, ['ActiveTests'])

    def test_failed_inventory_retains_raw_results_and_missing_selection(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            summary = json.dumps(dict(result='Passed', passedTests=1, failedTests=0, totalTestCount=1))
            tree = json.dumps(self.tree(['ActiveTests/first()']))
            with patch('native_tests.subprocess.check_output', side_effect=['/guarded/mac\n', summary, tree]), \
                 patch('native_tests.run_owned') as compiler:
                compiler.return_value.returncode = 0
                with self.assertRaisesRegex(ValueError, 'MissingTests'):
                    run(['ActiveTests', 'MissingTests'], root)
            report = next((root / '.build/native-tests').iterdir())
            self.assertEqual(json.loads((report / 'tests.json').read_text()), json.loads(tree))
            inventory = json.loads((report / 'inventory.json').read_text())
            self.assertEqual(inventory['status'], 'failed')
            self.assertIn('MissingTests', inventory['expectedClasses'])

    def test_layers_partition_all_ordinary_classes_and_leave_diagnostics_explicit(self):
        classes = discover()
        selected = [name for layer in LAYERS for name in select([layer], [])]
        self.assertEqual(set(selected), {name for name, layer in classes.items() if layer != 'Diagnostics'})
        self.assertTrue(all(count == 1 for count in Counter(selected).values()))
        with self.assertRaisesRegex(ValueError, 'explicit'):
            select([], ['ProfileStoreDiagnosticsTests'])

    def test_unknown_or_empty_selection_fails_before_compilation(self):
        for names in ([], ['RetiredConfigurationTests']):
            with self.assertRaises(ValueError):
                select([], names)

    def test_layer_and_explicit_class_selection_deduplicates(self):
        names = select(['Integration'], ['SettingsServiceTests'])
        self.assertEqual(names.count('SettingsServiceTests'), 1)

    def test_unclassified_and_duplicate_classes_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'SpiraTests/BadTests.swift'
            source.parent.mkdir()
            source.write_text('final class BadTests: XCTestCase {}')
            with self.assertRaisesRegex(ValueError, 'Unclassified'):
                discover(root)
            source.unlink()
            for layer in ('Core', 'Features'):
                path = source.parent / layer / source.name
                path.parent.mkdir()
                path.write_text('final class BadTests: XCTestCase {}')
            with self.assertRaisesRegex(ValueError, 'Duplicate'):
                discover(root)

    def test_success_requires_actual_passed_tests(self):
        validate_result(dict(result='Passed', passedTests=1, failedTests=0))
        for result in [dict(result='Passed', passedTests=0, failedTests=0),
                       dict(result='Failed', passedTests=1, failedTests=1), {}]:
            with self.assertRaises(ValueError):
                validate_result(result)

    def test_runner_retains_selection_and_result_with_guarded_compiler_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            summary = json.dumps(dict(result='Passed', passedTests=2, failedTests=0, skippedTests=0, totalTestCount=2))
            tree = json.dumps(self.tree(['SettingsServiceTests/first()', 'SettingsServiceTests/second()']))
            with patch('native_tests.subprocess.check_output', side_effect=['/guarded/mac\n', summary, tree]), \
                 patch('native_tests.run_owned') as compiler:
                compiler.return_value.returncode = 0
                run(['SettingsServiceTests'], root)
            argv = compiler.call_args.args[0]
            self.assertEqual(argv[1], str(root/'Tools/Development/session_runtime.py'))
            self.assertEqual(argv[2:7], ['session', '--resource', 'macOS:desktop', '--project', str(root)])
            self.assertEqual(argv[argv.index('--')+1:argv.index('--')+6], [str(root/'dev'), 'storage', 'exec', 'mac', '--'])
            spec = json.loads(Path(argv[-1]).read_text())
            self.assertIn('-only-testing:SpiraTests/SettingsServiceTests', spec['selection'])
            self.assertEqual(spec['command'][spec['command'].index('-derivedDataPath') + 1], '/guarded/mac')
            self.assertEqual(spec['command'][spec['command'].index('-scheme') + 1], 'Spira Native Tests')
            self.assertFalse(any('CODE_SIGN' in value for value in argv))
            report = next((root/'.build/native-tests').iterdir())
            self.assertEqual(json.loads((report/'selection.json').read_text())['classes'], ['SettingsServiceTests'])
            self.assertEqual(json.loads((report/'summary.json').read_text())['passedTests'], 2)
            self.assertEqual(json.loads((report/'tests.json').read_text()), json.loads(tree))
            self.assertEqual(json.loads((report/'inventory.json').read_text())['observedClasses'], ['SettingsServiceTests'])

    def test_target_selection_and_pure_logic_selection_remain_distinct(self):
        from governance import native_sources
        sources = native_sources()
        for arguments, targets in ((['--target', 'SpiraFrontendTests'], {'SpiraFrontendTests'}),
                                    (['--logical'], {'SpiraCoreTests', 'SpiraSDKContractTests'})):
            with patch('sys.argv', ['native_tests.py', *arguments]), patch('native_tests.run') as runner:
                main()
            selected = runner.call_args.args[0]
            self.assertEqual({sources[name]['target'] for name in selected}, targets)
            self.assertEqual(len(selected), len(set(selected)))

    def test_isolated_module_targets_build_without_app_or_desktop_session(self):
        for target, folder, scheme in (
                ('SpiraCoreTests', 'Core/Isolated', 'Spira Logic'),
                ('SpiraFrontendTests', 'Presentation/Isolated', 'Spira Frontend')):
            with self.subTest(target=target), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                path = root/'SpiraTests'/folder/'FixtureTests.swift'
                path.parent.mkdir(parents=True)
                path.write_text('final class FixtureTests: XCTestCase { func testRule() {} }')
                summary = json.dumps(dict(result='Passed', passedTests=1, failedTests=0, totalTestCount=1))
                tree = json.dumps(self.tree(['FixtureTests/testRule()'], bundle=target))
                with patch('native_tests.subprocess.check_output', side_effect=['/guarded/mac', summary, tree]), \
                        patch('native_tests.run_owned') as compiler:
                    compiler.return_value.returncode = 0
                    run(['FixtureTests'], root)
                argv = compiler.call_args.args[0]
                self.assertEqual(argv[:5], [str(root/'dev'), 'storage', 'exec', 'mac', '--'])
                spec = json.loads(Path(argv[-1]).read_text())
                self.assertEqual(spec['command'][spec['command'].index('-scheme') + 1], scheme)
                self.assertEqual(spec['selection'], ['-only-testing:' + target + '/FixtureTests'])

    def test_complete_target_excludes_new_diagnostic_classes_automatically(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for layer, name in [('Core', 'ExampleTests'), ('Diagnostics', 'NewProbeTests')]:
                path = root / 'SpiraTests' / layer / (name + '.swift')
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('final class ' + name + ': XCTestCase {}')
            summary = json.dumps(dict(result='Passed', passedTests=1, failedTests=0, skippedTests=0, totalTestCount=1))
            tree = json.dumps(self.tree(['ExampleTests/first()']))
            with patch('native_tests.subprocess.check_output', side_effect=['/guarded/mac\n', summary, tree]), \
                 patch('native_tests.run_owned') as compiler:
                compiler.return_value.returncode = 0
                run(None, root)
            argv = compiler.call_args.args[0]
            spec = json.loads(Path(argv[-1]).read_text())
            self.assertIn('-only-testing:SpiraTests', spec['selection'])
            self.assertIn('-skip-testing:SpiraTests/NewProbeTests', spec['selection'])

    def test_feature_scripts_are_views_of_validated_policy(self):
        classes = discover()
        for feature in ('settings-service', 'windows'):
            script = (ROOT/'Tools/Development'/('test_'+feature.replace('-', '_')+'.sh')).read_text()
            self.assertIn('--feature '+feature, script)
            self.assertNotIn('--class ', script)
            selected = feature_classes(feature)
            self.assertEqual(len(selected), len(set(selected)))
            self.assertTrue(set(selected) <= classes.keys())
        selected = feature_classes('settings-service')
        for name in ('ShortcutRecordingStateTests', 'ShortcutRecorderTests', 'PreferenceStoreTests', 'AppVisibilityPreferencesTests', 'SettingsPersistenceTests'):
            self.assertIn(name, selected)
        for name in ['OnboardingTests', 'ContinuousActionSessionTests']:
            self.assertNotIn(name, selected)


if __name__ == '__main__':
    unittest.main()
