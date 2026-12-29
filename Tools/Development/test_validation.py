"""Check routing boundaries without invoking compilers, windows or product services."""
import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from validation import ROOT, changed_paths, main, plan, static_check


class ValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.manifest = json.loads((ROOT / 'devkit-project.json').read_text())
        cls.policy = cls.manifest['validation']

    def nodes(self, intent, *paths):
        return [node['id'] for node in plan(intent, list(paths), self.policy)['nodes']]

    def test_preview_recipe_changes_select_graph_audit_and_fixtures_without_native_app(self):
        edit=self.nodes('edit','ui-visual.json')
        self.assertIn('canvas.boundary',edit);self.assertNotIn('canvas.fixtures',edit)
        handoff=self.nodes('handoff','ui-visual.json')
        self.assertIn('canvas.fixtures',handoff)
        self.assertNotIn('apple.compile',handoff);self.assertNotIn('apple.tests',handoff)

    def test_edit_native_never_compiles_or_runs_xctest(self):
        result = plan('edit', ['Spira/UI/Settings/SettingsWorkspacePreviews.swift'], self.policy)
        self.assertEqual({n['layer'] for n in result['nodes']}, {'static', 'contract'})
        self.assertNotIn('apple.compile', self.nodes('edit', 'Spira/Domain/Input/TouchFrame.swift'))

    def test_handoff_ui_compiles_once_and_combines_relevant_native_layers(self):
        nodes = self.nodes('handoff', 'Spira/UI/Settings/SettingsWorkspacePreviews.swift', 'SpiraTests/Features/SettingsFeatureModelTests.swift')
        self.assertEqual(nodes.count('apple.compile'), 1)
        self.assertNotIn('sdk.tests', nodes)
        self.assertEqual(nodes.count('apple.tests'), 1)
        result = plan('handoff', ['Spira/UI/Settings/SettingsWorkspacePreviews.swift', 'SpiraTests/Features/SettingsFeatureModelTests.swift'], self.policy)
        native = next(n for n in result['nodes'] if n['id'] == 'apple.tests')
        self.assertEqual(native['layers'], ['Contracts', 'Features', 'Integration', 'Presentation'])

    def test_handoff_routes_behavior_storage_and_rendering(self):
        cases = {
            'Spira/Gesture/Recognizer.swift': ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'],
            'Spira/Configuration/ConfigurationStore.swift': ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'],
            'Spira/UI/Settings/State/SettingsFeatureModel.swift': ['Contracts', 'Features', 'Integration', 'Presentation'],
            'Spira/UI/Settings/Trackpad/Rendering/TrackpadRealityHost.swift': ['Contracts', 'Features', 'Integration', 'Presentation'],
            'Spira/App/Settings/SettingsServiceConnection.swift': ['Contracts', 'Features', 'Integration', 'Presentation'],
            'SpiraTests/Integration/DeletedTests.swift': ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'],
            'project.yml': ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'],
        }
        for path, expected in cases.items():
            with self.subTest(path=path):
                result = plan('handoff', [path], self.policy)
                native = next(n for n in result['nodes'] if n['id'] == 'apple.tests')
                self.assertEqual(native['layers'], expected)
                self.assertEqual(native['reasons'], [path])
                self.assertNotIn('--all', native['argv'])

    def test_diagnostic_changes_do_not_implicitly_execute_diagnostics(self):
        nodes = self.nodes('handoff', 'SpiraTests/Diagnostics/ProfileStoreDiagnosticsTests.swift')
        self.assertNotIn('apple.tests', nodes)

    def test_qualification_uses_one_complete_native_run(self):
        result = plan('qualify', ['Spira/Gesture/Recognizer.swift'], self.policy)
        native = [n for n in result['nodes'] if n['id'] == 'apple.tests']
        self.assertEqual(len(native), 1)
        self.assertEqual(native[0]['argv'][-1], '--all')

    def test_native_routes_cover_every_tracked_native_input(self):
        paths = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
        for path in (path for path in filter(None, paths) if (ROOT / path).is_file()):
            with self.subTest(path=path):
                plan('handoff', [path], self.policy)

    def test_raycast_has_separate_handoff_checks_without_native_or_sdk_fanout(self):
        expected = ['source.syntax', 'raycast.lint', 'raycast.compile', 'raycast.types', 'raycast.tests']
        for path in ['Extensions/RaycastCompanion/src/manage-profiles.tsx',
                     'Extensions/RaycastCompanion/tests/spira-client.test.ts',
                     'Extensions/RaycastCompanion/package-lock.json',
                     'Extensions/RaycastCompanion/package.json',
                     'Extensions/RaycastCompanion/assets/extension-icon.png',
                     'Extensions/RaycastCompanion/tsconfig.json',
                     'Extensions/RaycastCompanion/eslint.config.js',
                     'Extensions/RaycastCompanion/src/Deleted.ts']:
            with self.subTest(path=path):
                self.assertEqual(self.nodes('handoff', path), expected)
                self.assertEqual(self.nodes('edit', path), ['source.syntax', 'raycast.lint'])
        self.assertEqual(self.nodes('handoff', 'Extensions/RaycastCompanion/README.md'),
                         ['source.syntax', 'docs.links', 'docs.fixtures'])
        nodes = self.nodes('handoff', 'Extensions/RaycastCompanion/src/manage-profiles.tsx',
                           'Extensions/RaycastCompanion/package.json')
        self.assertEqual(nodes.count('raycast.compile'), 1)
        complete = self.nodes('qualify')
        for name in expected[1:]:
            self.assertIn(name, complete)

    def test_expanded_documentation_roots_are_receipt_inputs(self):
        inputs = self.manifest['operations']['check.docs']['inputs']
        for path in ['*.md', '.github/**/*', 'docs/media/*', 'AGENTS.md', 'Tools/**/*.md', 'Assets/**/*.md', '.agents/skills/**/*.md']:
            self.assertIn(path, inputs)

    def test_operation_manifest_changes_revalidate_documented_commands(self):
        self.assertEqual(self.nodes('edit', 'devkit-project.json'), ['source.syntax', 'docs.links', 'tests.governance'])
        self.assertEqual(self.nodes('handoff', 'devkit-project.json'),
                         ['source.syntax', 'docs.links', 'validation.fixtures', 'docs.fixtures', 'tests.governance'])

    def test_tooling_change_does_not_fan_out_to_product(self):
        self.assertEqual(self.nodes('handoff', 'Tools/Development/validation.py'),
                         ['source.syntax', 'validation.fixtures', 'tests.governance'])

    def test_documentation_inside_product_folders_needs_no_app_build(self):
        for path in ('.github/ISSUE_TEMPLATE/bug.yml', 'docs/media/commands.mp4', 'Assets/Trackpad/README.md', 'Tools/SettingsPreview/README.md', '.agents/skills/localization/SKILL.md'):
            self.assertEqual(self.nodes('handoff', path), ['source.syntax', 'docs.links', 'docs.fixtures'])

    def test_sdk_and_localization_have_their_own_checks(self):
        self.assertIn('sdk.tests', self.nodes('handoff', 'Packages/SpiraExtensionKit/Package.swift'))
        self.assertIn('localization.contract', self.nodes('edit', 'Spira/Localization/L10n.swift'))
        self.assertIn('cli.fixtures', self.nodes('handoff', 'Tools/Extensions/spira'))

    def test_complete_qualification_includes_all_tests_without_manual_diagnostics(self):
        result = plan('qualify', [], self.policy)
        self.assertEqual(result['coverage'], 'complete')
        ids = {n['id'] for n in result['nodes']}
        self.assertIn('apple.tests', ids)
        self.assertIn('sdk.tests', ids)
        self.assertNotIn('release.isolation', ids)
        commands = [n.get('argv', []) for n in plan('release', [], self.policy)['nodes']]
        for diagnostic in ('diagnostic-profile-store',
                           'diagnostic-settings-helper', 'diagnostic-window-ax'):
            self.assertNotIn(['./dev', 'check', diagnostic], commands)

    def test_leaf_operations_have_uniform_effect_and_result_metadata(self):
        for name, operation in self.manifest['operations'].items():
            argv = operation['argv']
            if 'Tools/Development/validation.py' in argv:
                continue
            with self.subTest(operation=name):
                self.assertEqual(argv[:2], ['python3', 'Tools/Development/check_results.py'])
                self.assertEqual(argv[argv.index('--operation') + 1], name)
                kind = argv[argv.index('--kind') + 1]
                if name.startswith('build.'):
                    self.assertEqual(kind, 'compile')
                elif name.startswith('check.test-'):
                    self.assertEqual(kind, 'test')
                elif name.startswith('check.diagnostic-'):
                    self.assertEqual(kind, 'diagnostic')

    def test_release_source_checks_reference_current_leaf_operations(self):
        import ast
        source = ast.parse((ROOT / 'Tools/Release/release.py').read_text())
        assignment = next(n for n in source.body if isinstance(n, ast.Assign)
                          and any(isinstance(t, ast.Name) and t.id == 'CHECKS' for t in n.targets))
        names = next(n for n in ast.walk(assignment.value) if isinstance(n, ast.List)
                     and any(isinstance(x, ast.Constant) and x.value == 'test-sdk' for x in n.elts))
        for name in ast.literal_eval(names):
            operation = self.manifest['operations']['check.' + name]
            self.assertNotIn('Tools/Development/validation.py', operation['argv'])

    def test_unknown_and_outside_paths_fail_closed(self):
        for path in ('unknown/file.swift', '../other/file.swift', '/tmp/file.swift'):
            with self.assertRaises(ValueError):
                self.nodes('handoff', path)

    def test_every_tracked_file_has_an_owner(self):
        paths = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
        for path in (path for path in filter(None, paths) if (ROOT / path).is_file()):
            with self.subTest(path=path):
                plan('edit', [path], self.policy)

    def test_staged_unstaged_deleted_and_untracked_paths_are_selected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.run(['git', *args], cwd=root, check=True, capture_output=True)
            git('init')
            for name in ('deleted', 'unstaged', 'staged'):
                (root / name).write_text('before')
            git('add', '.')
            git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-m', 'fixture')
            (root / 'deleted').unlink()
            (root / 'unstaged').write_text('after')
            (root / 'staged').write_text('after')
            git('add', 'staged')
            (root / 'untracked').write_text('new')
            self.assertEqual(changed_paths(root), ['deleted', 'staged', 'unstaged', 'untracked'])

    def test_static_check_rejects_invalid_source_and_handles_deletion(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'bad.py').write_text('def broken(')
            with self.assertRaises(SyntaxError):
                static_check(['bad.py'], root)
            static_check(['deleted.py'], root)

    def test_run_propagates_failure_and_stops_before_next_node(self):
        with patch('sys.argv', ['validation.py', 'run', '--intent', 'handoff', '--path', 'Tools/Development/validation.py']), \
             patch('validation.execute', side_effect=subprocess.CalledProcessError(1, 'fixture')), \
             patch('validation.subprocess.run') as run, contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(subprocess.CalledProcessError):
                main()
            run.assert_not_called()

    def test_failed_node_result_is_retained_in_aggregate(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'devkit-project.json').write_text(json.dumps(self.manifest))
            failure = subprocess.CalledProcessError(2, ['fixture'])
            failure.check_result = dict(operation='source.syntax', status='failed', exitCode=2,
                                        log='/fixture/output.log')
            with patch('validation.ROOT', root), \
                 patch('sys.argv', ['validation.py', 'run', '--intent', 'handoff', '--path', 'Tools/Development/validation.py']), \
                 patch('validation.execute', side_effect=failure), contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaises(subprocess.CalledProcessError):
                    main()
            result = json.loads(next((root / '.build/validation').glob('*/result.json')).read_text())
            self.assertEqual(result['status'], 'failed')
            self.assertEqual(result['failedNode'], 'source.syntax')
            self.assertEqual(result['results'], [failure.check_result])

    def test_empty_change_run_does_not_report_pass(self):
        with patch('sys.argv', ['validation.py', 'run', '--intent', 'edit']), \
             patch('validation.changed_paths', return_value=[]), contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(ValueError, 'No changes selected'):
                main()

    def test_all_tracked_python_test_suites_are_selected_by_handoff(self):
        paths = subprocess.check_output(['git', 'ls-files', '-z', 'Tools'], cwd=ROOT).decode().split('\0')
        for path in (path for path in filter(None, paths) if (ROOT / path).is_file()):
            if not (Path(path).name.startswith('test_') and path.endswith('.py')):
                continue
            with self.subTest(path=path):
                nodes = plan('handoff', [path], self.policy)['nodes']
                discoveries = []
                for node in nodes:
                    argv = node.get('argv', [])
                    if argv[:2] == ['./dev', 'check']:
                        argv = self.manifest['operations']['check.' + argv[2]]['argv']
                    if 'discover' in argv and '-s' in argv:
                        discoveries.append(Path(argv[argv.index('-s') + 1]))
                self.assertTrue(any(Path(path).parent == directory for directory in discoveries),
                                'No selected unittest discovery owns this test file')

    def test_native_build_keeps_core_boundary_and_sdk_cli_changes_stay_focused(self):
        source = (ROOT / 'Tools/Development/build_mac.sh').read_text()
        self.assertLess(source.index('"$ROOT/dev" check core-boundary'), source.index('storage exec mac -- python3'))
        self.assertEqual(self.nodes('handoff', 'Packages/SpiraExtensionKit/Sources/SpiraCLI/Entry.swift'),
                         ['source.syntax', 'apple.compile', 'sdk.tests', 'sdk.public', 'cli.fixtures', 'cli.bundled'])
        self.assertNotIn('cli.bundled', self.nodes('handoff', 'Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/ExtensionModels.swift'))
        contract = self.nodes('handoff', 'Packages/SpiraExtensionKit/Tests/SpiraExtensionKitTests/GestureParameterTests.swift')
        self.assertEqual(set(contract), {'source.syntax', 'apple.tests', 'tests.governance', 'tests.boundary'})
        self.assertNotIn('apple.compile', contract)
        for path in ['Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/ActionContracts.swift',
                     'Packages/SpiraExtensionKit/Sources/SpiraExtensionIO/ExtensionPackageLoader.swift',
                     'Packages/SpiraExtensionKit/Sources/SpiraHostClient/ConfigurationControlClient.swift',
                     'Packages/SpiraExtensionKit/Package.swift', 'Schemas/extension.schema.json']:
            nodes = plan('handoff', [path], self.policy)['nodes']
            self.assertIn('apple.compile', [node['id'] for node in nodes])
            native = next(node for node in nodes if node['id'] == 'apple.tests')
            self.assertEqual(native['layers'], ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'])

    def test_core_session_edit_selects_only_its_isolated_rules(self):
        for name in ('CompiledInteractionTests', 'ContinuousActionSessionTests', 'ShuttleActionSessionTests', 'ExecutionPolicyTests',
                     'RingSessionRuleTests', 'InteractionReadinessRuleTests', 'ThreeFingerDragPolicyTests',
                     'SpiraInstancePolicyTests', 'RuntimeLaunchPolicyTests'):
            nodes = plan('handoff', ['SpiraTests/Core/Isolated/' + name + '.swift'], self.policy)['nodes']
            self.assertEqual({n['id'] for n in nodes},
                             {'source.syntax', 'tests.governance', 'tests.boundary', 'apple.tests'})
            native = next(n for n in nodes if n['id']=='apple.tests')
            self.assertEqual(native['classes'], [name])
            self.assertEqual(native['tests'][0]['target'], 'SpiraCoreTests')

    def test_frontend_test_edit_selects_one_owner_without_app_or_sdk_io_builds(self):
        for path, name in (
                ('SpiraTests/Features/Settings/Isolated/ActionEditingSessionTests.swift', 'ActionEditingSessionTests'),
                ('SpiraTests/Presentation/Isolated/TrackpadMotionGeometryTests.swift', 'TrackpadMotionGeometryTests'),
                ('SpiraTests/Presentation/Isolated/FeedbackCanvasGeometryTests.swift', 'FeedbackCanvasGeometryTests'),
                ('SpiraTests/Features/Settings/Isolated/RaycastEditorDraftTests.swift', 'RaycastEditorDraftTests'),
                ('SpiraTests/Features/Settings/Isolated/ShortcutRecordingStateTests.swift', 'ShortcutRecordingStateTests')):
            nodes = plan('handoff', [path], self.policy)['nodes']
            self.assertEqual({n['id'] for n in nodes},
                             {'source.syntax', 'tests.governance', 'tests.boundary', 'apple.tests'})
            native = next(n for n in nodes if n['id']=='apple.tests')
            self.assertEqual(native['classes'], [name])
            self.assertEqual(native['tests'][0]['target'], 'SpiraFrontendTests')

    def test_dev_preview_preserves_literal_repeatable_paths_and_native_selection(self):
        paths = ['Tools/Development/a file.py', 'Spira/Gesture/Recognizer.swift']
        command = [str(ROOT / 'dev'), 'check', 'handoff', '--plan']
        for path in [*paths, paths[0]]:
            command += ['--path', path]
        result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        selection = json.loads(result.stdout)
        self.assertEqual(selection['paths'], sorted(paths))
        native = next(node for node in selection['nodes'] if node['id'] == 'apple.tests')
        self.assertEqual(native['layers'], ['Contracts', 'Core', 'Features', 'Integration', 'Presentation'])
        self.assertNotIn('Validation evidence:', result.stdout)

    def test_dev_explicit_edit_runs_only_task_paths(self):
        result = subprocess.run([str(ROOT / 'dev'), 'check', 'edit', '--path',
                                 'Tools/Development/test_validation.py'],
                                cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Validation passed; coverage=selected-paths', result.stdout)
        self.assertNotIn('Running apple.compile', result.stdout)
        self.assertNotIn('Running validation.fixtures', result.stdout)

    def test_dev_preview_matches_actual_documentation_handoff(self):
        command = [str(ROOT / 'dev'), 'check', 'handoff', '--path',
                   'docs/DEVELOPER_STORAGE.md', '--path', '.agents/skills/localization/SKILL.md']
        preview = subprocess.run([*command, '--plan'], cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(preview.returncode, 0, preview.stderr)
        expected = json.loads(preview.stdout)
        execution = subprocess.run(command, cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(execution.returncode, 0, execution.stderr)
        evidence = next(line.removeprefix('Validation evidence: ') for line in execution.stdout.splitlines()
                        if line.startswith('Validation evidence: '))
        actual = json.loads((Path(evidence) / 'result.json').read_text())
        for field in ('intent', 'coverage', 'paths', 'nodes'):
            self.assertEqual(actual[field], expected[field])
        self.assertEqual(actual['status'], 'passed')
        self.assertEqual([result['operation'] for result in actual['results']],
                         [node['id'] for node in expected['nodes']])
        for node, result in zip(actual['nodes'], actual['results']):
            self.assertEqual(result['selection']['paths'], node['reasons'])

    def test_handoff_does_not_depend_on_retained_local_history(self):
        for path in ('docs/README.md', 'Spira/Gesture/Recognizer.swift', 'Tools/Documentation/check_links.py'):
            self.assertNotIn('tests.trends', self.nodes('handoff', path))

    def test_combined_paths_union_independent_module_selections_once(self):
        paths = ['Spira/Gesture/Recognizer.swift', 'Spira/UI/Settings/State/SettingsFeatureModel.swift']
        def native(paths):
            return next(n for n in plan('handoff', paths, self.policy)['nodes'] if n['id']=='apple.tests')
        expected = set(native(paths[:1])['classes']) | set(native(paths[1:])['classes'])
        combined = native(paths)
        self.assertEqual(set(combined['classes']), expected)
        self.assertEqual(len(combined['classes']), len(expected))

    def test_sdk_contracts_have_one_owner_per_aggregate_and_standalone_sdk_is_complete(self):
        native = next(n for n in plan('qualify', [], self.policy)['nodes'] if n['id']=='apple.tests')
        self.assertIn('GestureParameterTests', native['classes'])
        self.assertEqual(self.policy['nodes']['sdk.tests']['argv'],
                         ['bash', 'Tools/Development/test_sdk.sh', '--io-only'])
        # Release preparation uses the standalone operation, which must keep contract coverage.
        argv = self.manifest['operations']['check.test-sdk']['argv']
        self.assertEqual(argv[-1], 'Tools/Development/test_sdk.sh')

    def test_dev_intent_options_fail_closed(self):
        for options in [['--path'], ['--path', '../outside.py'],
                        ['--path', 'unknown/file.py'], ['--plan', '--reuse'], ['--intent', 'qualify'], ['--unknown']]:
            with self.subTest(options=options):
                result = subprocess.run([str(ROOT / 'dev'), 'check', 'handoff', *options],
                                        cwd=ROOT, capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn('Validation evidence:', result.stdout)

    def test_policy_references_declared_operations_without_recursive_aggregates(self):
        self.assertEqual(self.policy['intentOrder'], ['edit', 'handoff', 'qualify', 'release'])
        for spec in self.policy['nodes'].values():
            self.assertIn(spec['intent'], self.policy['intentOrder'])
            argv = spec.get('argv', [])
            if argv[:2] in (['./dev', 'check'], ['./dev', 'build']):
                name = argv[1] + '.' + argv[2]
                operation = self.manifest['operations'].get(self.manifest['aliases'].get(name, name))
                self.assertIsNotNone(operation)
                self.assertNotIn('Tools/Development/validation.py', operation['argv'])


if __name__ == '__main__':
    unittest.main()
