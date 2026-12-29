#!/usr/bin/env python3
import shutil
import tempfile
import unittest
import sys
sys.dont_write_bytecode = True
from pathlib import Path
import validate_architecture as guard


class ArchitectureGuardTests(unittest.TestCase):
    def setUp(self):
        self.original_root, self.original_settings = guard.ROOT, guard.SETTINGS
        self.original_presentation_roots = guard.PRESENTATION_ROOTS
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        shutil.copytree(guard.SETTINGS, root / 'Spira/UI/Settings')
        shutil.copytree(guard.ROOT / 'Spira/UI/Onboarding', root / 'Spira/UI/Onboarding')
        shutil.copytree(guard.ROOT / 'Spira/Domain/Gestures', root / 'Spira/Domain/Gestures')
        for folder in ('Spira/Interaction', 'Spira/Actions', 'Spira/Configuration/Preferences', 'Spira/Platform/Actions', 'Spira/Domain/Actions'):
            shutil.copytree(guard.ROOT / folder, root / folder)
        for file in ('Spira/App/Settings/SettingsHelperCoordinator.swift', 'Spira/App/Settings/SettingsLiveComposition.swift', 'Spira/App/AppCoordinator.swift', 'Spira/App/InteractionController.swift',
                     'Spira/App/Settings/SettingsServiceOwner.swift',
                     'Spira/Configuration/BundledExtensionPackages.swift',
                     'Spira/Platform/Hardware/TrackpadManager.swift', 'Spira/Platform/Input/ScrollSuppressor.swift', 'Spira/Platform/Permissions/Permissions.swift'):
            destination = root / file
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(guard.ROOT / file, destination)
        for file in guard.PAGE_CHROME_FILES:
            destination = root / file
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(guard.ROOT / file, destination)
        guard.ROOT = root
        guard.SETTINGS = root / 'Spira/UI/Settings'
        guard.PRESENTATION_ROOTS = [guard.SETTINGS, root / 'Spira/UI/Onboarding']

    def test_generated_target_graph_rejects_owner_sources_and_frameworks_in_helper(self):
        from native_target_boundary import audit, load_project, target_graph
        graph = target_graph(load_project(self.original_root / 'Spira.xcodeproj/project.pbxproj'))
        self.assertEqual(audit(graph), [])
        self.assertIn('Spira/Configuration/ConfigurationEngine.swift', graph['Spira']['sources'])
        for name in ('SpiraSettings', 'SpiraSettingsValidation'):
            self.assertIn('Spira/Configuration/ConfigurationPlanner.swift', graph[name]['sources'])
            self.assertNotIn('Spira/Configuration/ConfigurationEngine.swift', graph[name]['sources'])
            graph[name]['sources'].add('Spira/Configuration/ConfigurationEngine.swift')
            graph[name]['sources'].add('Spira/Platform/Hardware/TrackpadManager.swift')
            graph[name]['products'].add('Sparkle')
        errors = audit(graph)
        self.assertTrue(any('ConfigurationEngine.swift' in item for item in errors))
        self.assertTrue(any('TrackpadManager.swift' in item for item in errors))
        self.assertTrue(any('forbidden package product Sparkle' in item for item in errors))
        graph['SpiraAuthorCLI']['products'].add('SpiraHostClient')
        self.assertTrue(any('SpiraAuthorCLI: forbidden package product' in item for item in audit(graph)))
        graph['SpiraAuthorCLI']['sources'].add('Packages/SpiraExtensionKit/Sources/SpiraCLI/ConfigCommands.swift')
        self.assertTrue(any('SpiraAuthorCLI: author source allowlist' in item for item in audit(graph)))
        graph['Spira']['sources'].add('Spira/UI/Settings/SettingsPresentationView.swift')
        self.assertTrue(any('Spira: forbidden source Spira/UI/Settings' in item for item in audit(graph)))

    def test_configuration_validation_cannot_resolve_localized_strings(self):
        path = guard.ROOT / 'Spira/Configuration/ConfigurationValidation.swift'
        path.write_text('enum Validator { let copy = L10n.System.invalidFile }')
        self.assertTrue(any('validation semantics' in item for item in guard.audit()))

    def test_shared_page_chrome_cannot_acquire_feature_state_or_persistence(self):
        for name in guard.PAGE_CHROME_FILES:
            path = guard.ROOT / name
            original = path.read_text()
            for dependency in ['SettingsFeatureModel', 'SpiraConfiguration', 'ConfigurationStore']:
                with self.subTest(file=name, dependency=dependency):
                    path.write_text(original + f'\nlet dependency: {dependency}\n')
                    self.assertTrue(any('shared page chrome cannot acquire feature dependency' in error for error in guard.audit()))
            path.write_text(original)

    def test_actions_and_system_adapters_cannot_acquire_live_policy(self):
        path = guard.ROOT / 'Spira/Actions/ActionExecutor.swift'
        path.write_text(path.read_text() + '\nlet policy = DebugMode.isEnabled\n')
        self.assertTrue(any('concrete Action dependency' in error for error in guard.audit()))
        path = guard.ROOT / 'Spira/Platform/Actions/SystemActionAdapter.swift'
        path.write_text(path.read_text() + '\nlet policy = DebugMode.isEnabled\n')
        self.assertTrue(any('system adapter must receive execution policy' in error for error in guard.audit()))
        path = guard.ROOT / 'Spira/Domain/Actions/ActionContext.swift'
        path.write_text(path.read_text() + '\nlet app = NSWorkspace.shared.frontmostApplication\n')
        self.assertTrue(any('live capture belongs to App' in error for error in guard.audit()))

    def test_continuous_session_cannot_default_to_valid(self):
        path = guard.ROOT / 'Spira/Actions/ContinuousActionSession.swift'
        path.write_text(path.read_text().replace('valid: () -> Bool, observe:', 'valid: () -> Bool = { true }, observe:'))
        self.assertTrue(any('validity injection must be mandatory' in error for error in guard.audit()))

    def test_permissions_and_onboarding_cannot_own_runtime_dependencies(self):
        path = guard.ROOT / 'Spira/Platform/Permissions/Permissions.swift'
        path.write_text(path.read_text() + '\nlet input = TrackpadManager.shared\n')
        self.assertTrue(any('runtime composition belongs to App' in error for error in guard.audit()))
        path = guard.ROOT / 'Spira/UI/Onboarding/State/OnboardingDependencies.swift'
        path.write_text(path.read_text() + '\nlet refreshRuntime: () -> Void\n')
        self.assertTrue(any('runtime commands belong to Readiness owner' in error for error in guard.audit()))

    def test_language_preference_reader_cannot_apply_presentation_context(self):
        file = guard.ROOT / 'Spira/Configuration/Preferences/AppLanguagePreferences.swift'
        file.write_text(file.read_text() + '\nlet context = LocalizationContext.language\n')
        self.assertTrue(any('presentation language application belongs to App' in error for error in guard.audit()))

    def test_input_adapter_cannot_access_live_preferences_or_shared_composition(self):
        file = guard.ROOT / 'Spira/Platform/Input/ScrollSuppressor.swift'
        original = file.read_text()
        for dependency in ['PreferenceStore()', 'InputLiveComposition.scrollSuppressor', 'ScrollSuppressor.shared']:
            file.write_text(original + '\nlet value = ' + dependency + '\n')
            self.assertTrue(any('input adapter must receive dependencies' in error for error in guard.audit()))
        file.write_text(original.replace('freezePreference: @escaping () -> Bool,', 'freezePreference: @escaping () -> Bool = { true },'))
        self.assertTrue(any('injection must be mandatory' in error for error in guard.audit()))

    def testNativeCompositionRejectsInstalledRepositoryDependencies(self):
        path = guard.ROOT / 'Spira/App/Settings/SettingsLiveComposition.swift'
        path.write_text(path.read_text() + '\nlet catalog = ExtensionCatalogStore(root: root)\n')
        self.assertTrue(any('external package dependency' in error for error in guard.audit()))

    def tearDown(self):
        guard.ROOT, guard.SETTINGS = self.original_root, self.original_settings
        guard.PRESENTATION_ROOTS = self.original_presentation_roots
        self.temp.cleanup()

    def test_settings_navigation_and_window_cannot_acquire_feature_resources(self):
        navigation = guard.SETTINGS / 'State/SettingsNavigationState.swift'
        original = navigation.read_text()
        navigation.write_text(original + '\nlet accidental: SettingsPersistence\n')
        self.assertTrue(any('navigation must not persist' in error for error in guard.audit()))
        navigation.write_text(original)
        root = guard.SETTINGS / 'SettingsPresentationView.swift'
        original = root.read_text()
        root.write_text(original + '\nlet accidental = TrackpadTouchDisplayModel()\n')
        self.assertTrue(any('diagnostic lifetime belongs' in error for error in guard.audit()))
        root.write_text(original + '\nlet accidental = model.dependencies\n')
        self.assertTrue(any('use a feature capability' in error for error in guard.audit()))
        root.write_text(original)

    def test_template_models_cannot_acquire_catalog_or_localization(self):
        path = guard.ROOT / 'Spira/Domain/Gestures/GestureSourceModels.swift'
        original = path.read_text()
        for dependency in ['GestureContentCatalog.definitions', 'LocalizationContext.locale', 'L10n.Settings.name']:
            path.write_text(original + '\nlet accidental = ' + dependency + '\n')
            self.assertTrue(any('forbidden gesture-domain dependency' in error for error in guard.audit()))

    def test_bundled_recipes_cannot_return_to_swift_constructors(self):
        path = guard.ROOT / 'Spira/Configuration/BundledExtensionPackages.swift'
        path.write_text(path.read_text() + '\nlet recipe = ExtensionGesture(id: "alternate")\n')
        self.assertTrue(any('bundled recipes must come from JSON' in error for error in guard.audit()))

    def test_valid_graph_and_injected_runtime_dependency(self):
        self.assertEqual(guard.audit(), [])
        file = guard.SETTINGS / 'PreviewSupport/AccidentalRuntime.swift'
        file.write_text('let accidentalStore = ConfigurationStore.shared\n')
        self.assertTrue(any('ConfigurationStore' in error for error in guard.audit()))

    def test_gesture_domain_rejects_transport_ui_and_device_dependencies(self):
        file = guard.ROOT / 'Spira/Domain/Gestures/AccidentalDependency.swift'
        for dependency in ['import AppKit', 'import SwiftUI', 'let client: ConfigurationControlClient', 'let value = SystemVolume.read()']:
            file.write_text(dependency)
            self.assertTrue(any('forbidden gesture-domain dependency' in error for error in guard.audit()))

    def test_window_geometry_cannot_acquire_ax_ui_or_system_preferences(self):
        directory = guard.ROOT / 'Spira/Domain/Actions/Windows'
        directory.mkdir(parents=True, exist_ok=True)
        file = directory / 'AccidentalDependency.swift'
        for dependency in ['import SwiftUI', 'import ApplicationServices', 'let defaults = UserDefaults.standard', 'let access: NativeWindowAccess']:
            file.write_text(dependency)
            self.assertTrue(any('forbidden window-domain dependency' in error for error in guard.audit()))

    def test_execution_cannot_use_legacy_mode_for_event_semantics(self):
        file = guard.ROOT / 'Spira/Interaction/AccidentalMode.swift'
        for value in ['if binding.mode == .continuous {}', 'let mode: GestureMode']:
            file.write_text(value)
            self.assertTrue(any('typed behavior contract' in error for error in guard.audit()))
        file.write_text('if binding.behaviorContract.requiresValueSession {}')
        self.assertEqual(guard.audit(), [])

    def test_contact_defaults_cannot_diverge_between_live_canvas_and_environment(self):
        for name in ('PreviewSupport/SettingsCanvasFixtures.swift',
                     'Trackpad/Presentation/TrackpadDisplayOptions.swift'):
            file = guard.SETTINGS / name
            original = file.read_text()
            file.write_text(original.replace('AppPreference.showFingerTouches.defaultBool', 'false'))
            self.assertTrue(any('contact default must use' in error for error in guard.audit()))
            file.write_text(original)

    def test_finger_preference_cannot_be_wired_to_region_overview(self):
        for name in ('PreviewSupport/SettingsCanvasFixtures.swift',):
            file = guard.SETTINGS / name
            original = file.read_text()
            file.write_text(original.replace('.init(showContacts:', '.init(showRegions:'))
            self.assertTrue(any('must not inject diagnostic region' in error for error in guard.audit()))
            file.write_text(original)

    def test_profile_scope_cannot_return_to_interaction_inspectors(self):
        file = guard.SETTINGS / 'Gestures/GestureEditorView.swift'
        file.write_text(file.read_text() + '\nlet chooseApplication: () -> Void\n')
        self.assertTrue(any('policy/chooser belongs to' in error for error in guard.audit()))

    def test_production_helper_contact_preference_is_required(self):
        file = guard.ROOT / 'Spira/App/Settings/SettingsHelperCoordinator.swift'
        original = file.read_text()
        for value in [original.replace('.init(showContacts:', '.init(showRegions:'),
                      original.replace('session.booleanBinding(.showFingerTouches)', 'session.booleanBinding(.showDock)')]:
            file.write_text(value)
            self.assertTrue(any('SettingsHelperCoordinator.swift:' in error for error in guard.audit()))
        file.write_text(original)

    def test_workspace_preview_macros_cannot_access_live_services(self):
        file = guard.SETTINGS / 'SettingsWorkspacePreviews.swift'
        file.write_text(file.read_text() + '\n#Preview { ConfigurationStore.shared }\n')
        self.assertTrue(any('Preview macro references ConfigurationStore' in error for error in guard.audit()))

    def test_startup_guard_must_precede_effects(self):
        file = guard.ROOT / 'Spira/App/InteractionController.swift'
        file.write_text(file.read_text().replace('func start() {', 'func start() {\n        startSomethingUnsafe()'))
        self.assertTrue(any('preview guard must precede' in error for error in guard.audit()))

    def test_preview_labels_and_comments_do_not_count_as_runtime_dependencies(self):
        file = guard.SETTINGS / 'PreviewSupport/Labels.swift'
        file.write_text('#Preview("Permissions / ConfigurationStore") { Text("https://example.com/Permissions") }\n'
                        '// ConfigurationStore.shared\n/* Permissions */\n')
        self.assertEqual(guard.audit(), [])

    def test_runtime_dependencies_inside_string_interpolation_are_checked(self):
        file = guard.SETTINGS / 'PreviewSupport/Interpolation.swift'
        file.write_text(r'Text("Value: \(ConfigurationStore.shared)")' + '\n')
        self.assertTrue(any('ConfigurationStore' in error for error in guard.audit()))


if __name__ == '__main__':
    unittest.main()
