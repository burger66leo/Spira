"""Exercise module routing, consumer closure and conservative fallbacks."""
import unittest

from governance import native_inventory, policy
from module_selection import impacted_modules, select_modules


class ModuleSelectionTests(unittest.TestCase):
    def test_transitive_consumers_and_cycles_terminate(self):
        deps = {'a': [], 'b': ['a'], 'c': ['b'], 'd': ['c', 'b']}
        self.assertEqual(impacted_modules(['a'], deps), set(deps))
        self.assertEqual(impacted_modules(['d'], deps), {'d'})
        self.assertEqual(impacted_modules(['a'], {'a': ['b'], 'b': ['a']}), {'a', 'b'})

    def test_settings_state_excludes_unrelated_geometry(self):
        result = select_modules(['Spira/UI/Settings/State/SettingsFeatureModel.swift'])
        self.assertIn('SettingsFeatureModelTests', result['classes'])
        self.assertNotIn('NativeWindowEngineTests', result['classes'])
        self.assertIn('SettingsServiceTests', result['classes'])
        self.assertIn('ConfigurationControlTests', result['classes'])
        self.assertIn('ShortcutTestServiceTests', result['classes'])
        for name in ('CustomActionIconTests', 'ExtensionIntegrationTests', 'RaycastIntegrationTests',
                     'NativeWindowContractTests', 'SharedActionContractTests', 'ValueMappingIntegrationTests',
                     'BundledExtensionResourceTests'):
            self.assertIn(name, result['classes'])

    def test_own_test_selects_only_its_class_and_explicit_is_never_selected(self):
        result = select_modules(['SpiraTests/Integration/SettingsServiceTests.swift'])
        self.assertEqual(result['classes'], ['SettingsServiceTests'])
        result = select_modules(['SpiraTests/Diagnostics/ProfileStoreDiagnosticsTests.swift'])
        self.assertEqual(result['classes'], [])

    def test_shared_deleted_unknown_and_multi_module_paths_keep_conservative_coverage(self):
        ordinary = {e['id'] for e in native_inventory().values() if e['ordinary']}
        for path in ['project.yml', 'Schemas/extension.schema.json', 'Spira/New/Unmapped.swift',
                     'SpiraTests/Features/DeletedTests.swift']:
            result = select_modules([path])
            self.assertEqual(set(result['classes']), ordinary)
            self.assertTrue(all('fallback' in reasons[0]['reason'] for reasons in result['testReasons'].values()))
        paths = ['Spira/Gesture/TrackGestureRecognizer.swift', 'Spira/UI/Settings/State/Deleted.swift']
        one = select_modules(paths[:1])
        two = select_modules(paths[1:])
        union = select_modules(paths)
        self.assertEqual(set(union['classes']), set(one['classes']) | set(two['classes']))
        self.assertEqual(len(union['classes']), len(set(union['classes'])))

    def test_cross_module_gesture_timing_is_not_lost_on_gesture_changes(self):
        result = select_modules(['Spira/Gesture/Recognizer.swift'])
        for name in ('FreeUsePreparationTests', 'ValueMappingIntegrationTests',
                     'ShuttlePresentationMutationTests', 'GesturePresentationTests'):
            self.assertIn(name, result['classes'])

    def test_action_driver_follows_its_producer(self):
        actions = select_modules(['Spira/App/ContinuousActionDriver.swift'])
        self.assertIn('ContinuousActionDriverTests', actions['classes'])
        self.assertIn('HapticPulseSchedulerTests', actions['classes'])

    def test_frontend_impact_retains_settings_services_and_desktop_collaborators(self):
        settings = select_modules(['Spira/UI/Settings/State/SettingsSubmissionLifecycle.swift'])
        for name in ('SettingsSubmissionLifecycleTests', 'SettingsFeatureModelTests', 'SettingsServiceTests'):
            self.assertIn(name, settings['classes'])
        presentation = select_modules(['Spira/UI/Feedback/Windows/WindowDestinationMotion.swift'])
        for name in ('WindowDestinationMotionTests', 'SpiraPageStackTests', 'TrackpadSceneLifecycleTests'):
            self.assertIn(name, presentation['classes'])
        self.assertEqual(len(presentation['classes']), len(set(presentation['classes'])))

    def test_isolated_action_rules_retain_live_driver_and_provider_collaborators(self):
        for path, name in (('ContinuousActionSession.swift', 'ContinuousActionSessionTests'),
                           ('ShuttleActionSession.swift', 'ShuttleActionSessionTests'),
                           ('ExecutionPolicy.swift', 'ExecutionPolicyTests')):
            result = select_modules(['Spira/Actions/' + path])
            for selected in (name, 'ActionExecutorTests', 'ContinuousActionDriverTests', 'ValueMappingIntegrationTests'):
                self.assertIn(selected, result['classes'])
            self.assertEqual(len(result['classes']), len(set(result['classes'])))

    def test_settings_drafts_and_persistence_keep_their_consumers(self):
        for path, expected in (
                ('Spira/UI/Settings/State/RaycastEditorDraft.swift',
                 ('RaycastEditorDraftTests', 'RaycastIntegrationTests', 'SettingsFeatureModelTests')),
                ('Spira/UI/Settings/State/ShortcutRecordingState.swift',
                 ('ShortcutRecordingStateTests', 'ShortcutRecorderTests', 'ShortcutTestServiceTests')),
                ('Spira/Configuration/Preferences/PreferenceStore.swift',
                 ('PreferenceStoreTests', 'AppVisibilityPreferencesTests', 'SettingsServiceTests'))):
            result = select_modules([path])
            for name in expected:
                self.assertIn(name, result['classes'])
            self.assertEqual(len(result['classes']), len(set(result['classes'])))

    def test_gesture_rules_retain_profile_defaults_and_preference_collaboration(self):
        for path, expected in (
                ('Spira/Interaction/RingSession.swift',
                 ('RingSessionRuleTests', 'RingSessionTests', 'PreferenceStoreTests')),
                ('Spira/Domain/Startup/TouchInputReadiness.swift',
                 ('InteractionReadinessRuleTests', 'InteractionReadinessTests', 'OnboardingTests')),
                ('Spira/Configuration/ConfigurationDefaults.swift',
                 ('ProfileResolutionTests', 'RingSessionTests', 'InteractionEngineTests', 'BundledExtensionResourceTests'))):
            result = select_modules([path])
            for name in expected:
                self.assertIn(name, result['classes'])
            self.assertEqual(len(result['classes']), len(set(result['classes'])))
            self.assertTrue(all('fallback' not in reason['reason']
                                for reasons in result['testReasons'].values() for reason in reasons))

    def test_launch_and_input_policies_retain_their_actual_adapters(self):
        for path, names in (
                ('Spira/Domain/Startup/RuntimeLaunchPolicy.swift', ('RuntimeLaunchPolicyTests', 'RuntimeEnvironmentTests', 'OnboardingTests')),
                ('Spira/Domain/Input/ThreeFingerDragRelease.swift', ('ThreeFingerDragPolicyTests', 'ThreeFingerDragReleaseTests')),
                ('Spira/Domain/Support/SpiraInstancePolicy.swift', ('SpiraInstancePolicyTests', 'OnboardingTests'))):
            result = select_modules([path])
            for name in names:
                self.assertIn(name, result['classes'])
            self.assertTrue(all('fallback' not in reason['reason'] for reasons in result['testReasons'].values() for reason in reasons))

    def test_final_boundaries_preserve_geometry_editor_and_disk_collaboration(self):
        for path, names in (
                ('Spira/UI/Feedback/Layout/FeedbackCanvasLayout.swift',
                 ('FeedbackCanvasGeometryTests', 'FloatingFeedbackLayoutTests', 'FeedbackFocusMaskTests', 'FeedbackPanelHostTests')),
                ('Spira/UI/Settings/State/SettingsFeatureModel.swift',
                 ('SettingsFeatureModelTests', 'SettingsPersistenceTests', 'GesturePresentationTests')),
                ('Spira/Platform/Actions/SystemActionAdapter.swift', ('ApplicationActionExecutorTests',)),
                ('Spira/Configuration/ConfigurationStore.swift',
                 ('ProfileStoreTests', 'SettingsPersistenceTests', 'ExtensionIntegrationTests'))):
            result = select_modules([path])
            for name in names:
                self.assertIn(name, result['classes'])
            self.assertEqual(len(result['classes']), len(set(result['classes'])))

    def test_invalid_dependency_or_route_owner_fails_closed(self):
        spec = policy(); spec['dependencies']['settings'].append('unknown')
        with self.assertRaisesRegex(ValueError, 'dependencies'):
            select_modules(['Spira/App/Unknown.swift'], spec)
        spec = policy(); spec['moduleRoutes'].insert(0, dict(paths=['Spira/*'], owners=['unknown']))
        with self.assertRaisesRegex(ValueError, 'route owner'):
            select_modules(['Spira/App/Unknown.swift'], spec)


if __name__ == '__main__':
    unittest.main()
