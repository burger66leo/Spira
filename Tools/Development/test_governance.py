"""Governance rejects unowned tests, false purity and stale resource declarations."""
import copy
import os
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

from governance import ROOT, inventory, native_inventory, policy, validate_resources
from native_tests import main, select


class GovernanceTests(unittest.TestCase):
    def test_inventory_is_unique_and_remote_is_structurally_explicit(self):
        entries = inventory()
        self.assertEqual(len(entries), len({(e['runner'], e['id']) for e in entries}))
        native = native_inventory()
        self.assertEqual(native['CommandProcessRunnerTests']['layer'], 'Integration')
        self.assertEqual(native['CommandProcessRunnerTests']['resources']['processes'], 'owned')
        self.assertEqual(native['WindowDestinationMotionTests']['lane'], 'deterministic')
        self.assertEqual(native['WindowDestinationTests']['lane'], 'desktop')
        for name in ('CompiledInteractionTests', 'ContinuousActionSessionTests', 'ShuttleActionSessionTests', 'ExecutionPolicyTests',
                     'RingSessionRuleTests', 'InteractionReadinessRuleTests', 'ThreeFingerDragPolicyTests',
                     'SpiraInstancePolicyTests', 'RuntimeLaunchPolicyTests'):
            self.assertEqual(native[name]['target'], 'SpiraCoreTests')
            self.assertEqual(native[name]['lane'], 'deterministic')
        for name in ('ContinuousActionDriverTests', 'ActionExecutorTests', 'ValueMappingIntegrationTests',
                     'InteractionEngineTests', 'InteractionReadinessTests', 'TrackGestureTests'):
            self.assertEqual(native[name]['target'], 'SpiraTests')
        for name in ('ActionEditingSessionTests', 'SettingsSubmissionLifecycleTests', 'BubbleLayoutTests',
                     'SpiraWorkspaceMetricsTests', 'WindowDestinationMotionTests', 'SpiraPageSwipeSequenceTests', 'TrackpadMotionGeometryTests',
                     'RaycastEditorDraftTests', 'ShortcutRecordingStateTests', 'FeedbackCanvasGeometryTests'):
            self.assertEqual(native[name]['target'], 'SpiraFrontendTests')
            self.assertEqual(native[name]['resources']['ui'], 'none')
        for name in ('SettingsFeatureModelTests', 'SpiraPageStackTests', 'TrackpadSceneLifecycleTests', 'SettingsServiceTests'):
            self.assertEqual(native[name]['target'], 'SpiraTests')
        for name in ('PreferenceStoreTests', 'AppVisibilityPreferencesTests', 'ProfileStoreTests', 'ConfigurationDocumentReaderTests'):
            self.assertEqual(native[name]['target'], 'SpiraTests')
            self.assertEqual(native[name]['layer'], 'Integration')
            self.assertEqual(native[name]['resources']['stores'], 'temporary')
        for name in ('ProfileResolutionTests', 'RingSessionTests', 'InteractionReadinessTests'):
            self.assertEqual(native[name]['target'], 'SpiraTests')
            self.assertEqual(native[name]['layer'], 'Integration')
            self.assertEqual(native[name]['lane'], 'local')
        for name in ('ActionReferenceTests', 'DialEnablementTests', 'FixedEdgeGestureTests',
                     'FreeUsePreparationTests', 'InteractionEngineTests', 'PointerFreezeTests',
                     'TrackGestureTests', 'TrackFeedbackMotionTests', 'TrackpadObservationTests', 'TrackpadPresentationTests'):
            self.assertEqual(native[name]['lane'], 'local')
        self.assertEqual(native['ThreeFingerDragReleaseTests']['layer'], 'Integration')
        self.assertEqual(native['RuntimeEnvironmentTests']['target'], 'SpiraTests')
        for name in ('ContinuousActionDriverTests', 'HapticPulseSchedulerTests', 'ApplicationActionExecutorTests'):
            self.assertEqual(native[name]['owner'], 'actions')
        for name in ('ActionReferenceTests', 'ContinuousControlTuningTests', 'DialEnablementTests',
                     'FixedEdgeGestureTests', 'FreeUsePreparationTests', 'GestureTriggerTests',
                     'InteractionEngineTests', 'PointerFreezeTests', 'TrackGestureTests', 'SettingsPersistenceTests'):
            self.assertEqual(native[name]['layer'], 'Integration')
        for name in ('ActionSymbolTests', 'FeedbackFocusMaskTests'):
            self.assertEqual(native[name]['resources']['ui'], 'appkit')
        self.assertEqual(native['ShortcutRecorderTests']['target'], 'SpiraTests')
        self.assertEqual(native['ShortcutRecorderTests']['resources']['ui'], 'appkit')

    def test_missing_duplicate_stale_and_unknown_owner_fail(self):
        original = policy()
        cases = []
        spec = copy.deepcopy(original); spec['native'].pop(); cases.append(spec)
        spec = copy.deepcopy(original); spec['native'].append(spec['native'][0]); cases.append(spec)
        spec = copy.deepcopy(original); spec['native'][0]['paths'].append('SpiraTests/Core/Retired.swift'); cases.append(spec)
        spec = copy.deepcopy(original); spec['native'][0]['owner'] = 'unknown'; cases.append(spec)
        for spec in cases:
            with self.subTest(spec=spec['native'][0]), self.assertRaises(ValueError):
                inventory(configuration=spec)

    def test_effects_cannot_be_mislabeled_as_pure(self):
        spec = policy()
        rule = next(r for r in spec['native'] if any('CommandProcessRunner' in p for p in r['paths']))
        rule['profile'] = 'pure'
        with self.assertRaisesRegex(ValueError, 'Undeclared (processes|clock)'):
            inventory(configuration=spec)
        resources = dict(spec['profiles']['pure']['resources'], network='external')
        with self.assertRaises(ValueError):
            validate_resources(resources, 'local')

    def test_resource_backed_defaults_cannot_be_declared_deterministic(self):
        spec = policy()
        rule = next(r for r in spec['native'] if 'SpiraTests/Integration/ProfileResolutionTests.swift' in r['paths'])
        rule['profile'] = 'pure'
        with self.assertRaisesRegex(ValueError, 'Undeclared stores effect.*ProfileResolutionTests'):
            inventory(configuration=spec)

    def test_system_image_and_layer_rendering_cannot_claim_effect_free_inputs(self):
        spec = policy()
        rule = next(r for r in spec['native'] if 'SpiraTests/Presentation/ActionSymbolTests.swift' in r['paths'])
        rule['profile'] = 'pure'
        with self.assertRaisesRegex(ValueError, 'Undeclared ui effect'):
            inventory(configuration=spec)

    def test_retired_license_diagnostic_is_rejected_before_compiling(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(sys, 'argv', ['native_tests.py', '--diagnostic-license']), \
                patch('native_tests.run') as run, self.assertRaises(SystemExit):
            main()
        run.assert_not_called()


if __name__ == '__main__':
    unittest.main()
