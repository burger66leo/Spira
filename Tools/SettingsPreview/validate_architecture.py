#!/usr/bin/env python3
"""Check the shared settings/Canvas dependency boundary without launching the app."""
from pathlib import Path
import re
import sys
from gesture_feedback_boundary import audit as audit_gesture_feedback
from native_target_boundary import audit as audit_native_targets, load_project, target_graph

ROOT = Path(__file__).resolve().parents[2]
SETTINGS = ROOT / 'Spira/UI/Settings'
PRESENTATION_ROOTS = [SETTINGS, ROOT / 'Spira/UI/Onboarding']
PAGE_CHROME_FILES = (
    'Spira/UI/DesignSystem/SpiraPageChrome.swift',
    'Spira/UI/DesignSystem/SpiraSearchField.swift',
    'Spira/UI/Layout/SpiraFlowHost.swift',
    'Spira/UI/Layout/SpiraPageStack.swift',
)

FORBIDDEN = re.compile(r'\b(?:ConfigurationStore|UserDefaults|AppStorage|NSOpenPanel|NSSavePanel|NSAlert|FileManager|Permissions|AppCoordinator|InteractionController|TrackpadManager|ScrollSuppressor|SpiraActionExecutor|SettingsLiveComposition|NSWorkspace|SettingsAppIconProvider)\b')

def code(path):
    # Ignore labels and comments, while retaining common string interpolations
    # so an interpolated runtime dependency is still checked.
    def non_code(match):
        token = match[0]
        if token.startswith('"'):
            return ' '.join(re.findall(r'\\(?:#+)?\((.*?)\)', token, flags=re.S))
        return '\n' * token.count('\n')

    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', non_code, path.read_text(), flags=re.S)

def audit():
    errors = audit_gesture_feedback(ROOT, code)
    project = ROOT / "Spira.xcodeproj/project.pbxproj"
    if project.exists():
        errors.extend(audit_native_targets(target_graph(load_project(project))))
    # Reusable page chrome may accept UI intent but cannot acquire feature state or services.
    feature_state = re.compile(r'\b(?:SettingsFeatureModel|SettingsDependencies|SpiraConfiguration|AppProfile|SpiraAction|ActionComposition|ActionPlacement)\b')
    for file in PAGE_CHROME_FILES:
        for match in list(feature_state.finditer(code(ROOT / file))) + list(FORBIDDEN.finditer(code(ROOT / file))):
            errors.append(f'{file}: shared page chrome cannot acquire feature dependency {match[0]}')
    # Native product composition never constructs an installed repository or package transport.
    # This source audit complements private-helper integration; it is not runtime evidence.
    live = ROOT / 'Spira/App/Settings/SettingsLiveComposition.swift'
    for match in re.finditer(r'\b(?:ExtensionCatalogStore|ExtensionRepository|ExtensionPackageService|packageTransport)\b', code(live)):
        errors.append(f'{live.relative_to(ROOT)}: external package dependency {match[0]} in native composition')
    bundled = ROOT / 'Spira/Configuration/BundledExtensionPackages.swift'
    if re.search(r'(?:\bExtension(?:Gesture|Configuration|Manifest|Action|EdgeDefinition|DialDefinition)|\.(?:continuous|staged|stagedScalar))\s*\(', code(bundled)):
        errors.append('BundledExtensionPackages.swift: bundled recipes must come from JSON resources, not Swift constructors')
    language_preferences = ROOT / 'Spira/Configuration/Preferences/AppLanguagePreferences.swift'
    if language_preferences.exists():
        if re.search(r'\b(?:LocalizationContext|L10n|AppLanguageComposition)\b', code(language_preferences)):
            errors.append('AppLanguagePreferences.swift: presentation language application belongs to App composition')
    input_adapter = ROOT / 'Spira/Platform/Input/ScrollSuppressor.swift'
    if re.search(r'\b(?:PreferenceStore|AppPreference|UserDefaults|InputLiveComposition)\b|\.shared\b', code(input_adapter)):
        errors.append('ScrollSuppressor.swift: input adapter must receive dependencies from App composition')
    if re.search(r'freezePreference\s*:\s*@escaping\s*\(\s*\)\s*->\s*Bool\s*=', code(input_adapter)):
        errors.append('ScrollSuppressor.swift: freeze preference injection must be mandatory')
    # Actions route through required injection; sessions never acquire their own device.
    action_forbidden = re.compile(r'\b(?:AppKit|NSWorkspace|Process|DebugMode|UserDefaults|PreferenceStore|SystemVolume|DisplayBrightness|ActionLiveComposition|SystemActionAdapter|KeyboardShortcutExecutor|RaycastActionExecutor|NativeWindowActionExecutor)\b')
    for path in (ROOT / 'Spira/Actions').glob('*.swift'):
        for match in action_forbidden.finditer(code(path)):
            errors.append(f'{path.relative_to(ROOT)}: concrete Action dependency {match[0]} belongs to App/Platform')
    for path in (ROOT / 'Spira/Platform/Actions').rglob('*.swift'):
        if re.search(r'\b(?:DebugMode|PreferenceStore|ActionLiveComposition)\b', code(path)):
            errors.append(f'{path.relative_to(ROOT)}: system adapter must receive execution policy')
    context = ROOT / 'Spira/Domain/Actions/ActionContext.swift'
    if context.exists() and re.search(r'\b(?:NSWorkspace|DebugMode|NativeWindowActionExecutor)\b', code(context)):
        errors.append('ActionContext.swift: live capture belongs to App composition')
    session = ROOT / 'Spira/Actions/ContinuousActionSession.swift'
    if re.search(r'valid\s*:\s*\(\s*\)\s*->\s*Bool\s*=', code(session)):
        errors.append('ContinuousActionSession.swift: validity injection must be mandatory')
    permission_adapter = ROOT / 'Spira/Platform/Permissions/Permissions.swift'
    if permission_adapter.exists() and re.search(r'\b(?:TrackpadManager|ScrollSuppressor|DebugMode|PreferenceStore|AppReadinessSnapshot)\b', code(permission_adapter)):
        errors.append('Permissions.swift: runtime composition belongs to App, not the permission adapter')
    onboarding_dependencies = ROOT / 'Spira/UI/Onboarding/State/OnboardingDependencies.swift'
    if re.search(r'\b(?:readStatus|refreshRuntime|requestAccessibility|requestInputMonitoring|reconnect|relaunch|setActionsEnabled)\b', code(onboarding_dependencies)):
        errors.append('OnboardingDependencies.swift: runtime commands belong to Readiness owner')
    # Gesture data and arithmetic must stay independent of transport, devices and UI.
    domain_forbidden = re.compile(r'\b(?:AppKit|SwiftUI|L10n|LocalizationContext|GestureContentCatalog|BundledExtensionPackages|AppPackageResources|LegacyBundledContent|LegacyBundledAppPresets|NativeContentSources|ConfigurationStore|UserDefaults|SystemVolume|DisplayBrightness|ConfigurationControlDiagnostic|ConfigurationControlClient|ConfigurationControlRequest)\b')
    for path in (ROOT / 'Spira/Domain/Gestures').rglob('*.swift'):
        for match in domain_forbidden.finditer(code(path)):
            errors.append(f'{path.relative_to(ROOT)}: forbidden gesture-domain dependency {match[0]}')
    window_domain_forbidden = re.compile(r'\b(?:AppKit|SwiftUI|ApplicationServices|AXUIElement|UserDefaults|NativeWindowAccess|NativeWindowEngine)\b')
    for path in (ROOT / 'Spira/Domain/Actions/Windows').rglob('*.swift'):
        for match in window_domain_forbidden.finditer(code(path)):
            errors.append(f'{path.relative_to(ROOT)}: forbidden window-domain dependency {match[0]}')
    # The legacy mode classifies provider compatibility, not business event timing.
    legacy_mode = re.compile(r'\bGestureMode\b|\.mode\s*(?:==|!=)\s*\.(?:continuous|discrete)\b')
    for folder in ('Spira/Interaction', 'Spira/Actions'):
        for path in (ROOT / folder).rglob('*.swift'):
            if legacy_mode.search(code(path)):
                errors.append(f'{path.relative_to(ROOT)}: execution must use the typed behavior contract, not legacy GestureMode')
    for path in (path for folder in PRESENTATION_ROOTS for path in folder.rglob('*.swift')):
        text = code(path)
        if re.search(r'\.shared\b', text):
            errors.append(f'{path.relative_to(ROOT)}: shared singleton in preview/presentation source')
        for match in FORBIDDEN.finditer(text):
            errors.append(f'{path.relative_to(ROOT)}: forbidden preview/presentation dependency {match[0]}')
    for file in ('Spira/Configuration/ConfigurationValidation.swift', 'Spira/Configuration/ConfigurationIssue.swift'):
        path = ROOT / file
        if path.exists() and re.search(r'\b(?:L10n|LocalizationContext|LocalizedStringResource|LocalizedError)\b', code(path)):
            errors.append(f'{file}: validation semantics must not acquire presentation dependencies')
    # Feature views cannot reach through the workspace facade into composition-wide capabilities.
    for path in SETTINGS.rglob('*.swift'):
        if re.search(r'\bmodel\.dependencies\b', code(path)):
            errors.append(f'{path.relative_to(ROOT)}: use a feature capability instead of model.dependencies')
    navigation = SETTINGS / 'State/SettingsNavigationState.swift'
    if navigation.exists() and re.search(r'\b(?:SettingsDependencies|SettingsDocumentModel|SettingsPersistence|NSOpenPanel|NSSavePanel)\b|\.commit\(', code(navigation)):
        errors.append('SettingsNavigationState.swift: navigation must not persist or acquire platform operations')
    root = SETTINGS / 'SettingsPresentationView.swift'
    if re.search(r'\b(?:TrackpadTouchDisplayModel)\(', code(root)):
        errors.append('SettingsPresentationView.swift: diagnostic lifetime belongs to SettingsObservationModel')
    # Check every Canvas macro body explicitly.
    for path in (path for folder in PRESENTATION_ROOTS for path in folder.rglob('*.swift')):
        text = code(path)
        for block in re.finditer(r'#Preview[^\n]*\{', text):
            cursor, depth = block.end(), 1
            while cursor < len(text) and depth:
                depth += (text[cursor] == '{') - (text[cursor] == '}')
                cursor += 1
            for match in FORBIDDEN.finditer(text[block.end():cursor]):
                errors.append(f'{path.relative_to(ROOT)}: Preview macro references {match[0]}')
    for file in ('Spira/App/Settings/SettingsHelperCoordinator.swift', 'Spira/UI/Settings/PreviewSupport/SettingsCanvasFixtures.swift'):
        if 'SettingsPresentationView(model:' not in code(ROOT / file):
            errors.append(f'{file}: must compose the shared SettingsPresentationView')
    for file in ('Spira/Domain/Gestures/GestureBinding.swift', 'Spira/UI/Settings/Gestures/GestureEditorView.swift',
                 'Spira/UI/Settings/Dial/DialActionsEditorView.swift'):
        if re.search(r'\b(?:applicationScope|ApplicationScopeSettingsView|chooseApplication)\b', code(ROOT / file)):
            errors.append(f'{file}: application policy/chooser belongs to the Content Profile header')
    header = code(SETTINGS / 'Profiles/AppProfileHeader.swift')
    if re.search(r'\b(?:ApplicationScope|ProfileApplicationScopeEditor|onScopeChange)\b', header):
        errors.append('AppProfileHeader.swift: one App per Profile must not expose scope editing')
    engine = code(ROOT / 'Spira/Interaction/InteractionEngine.swift')
    if re.search(r'gestures: \(\) ->|dial: \(\) ->', engine):
        errors.append('InteractionEngine.swift: contact must receive one resolved Profile provider')
    # Normal settings own contact visibility; region overview belongs to testing.
    for file in ('PreviewSupport/SettingsCanvasFixtures.swift',):
        text = code(SETTINGS / file)
        if re.search(r'\.init\(showRegions:', text):
            errors.append(f'{file}: normal settings must not inject diagnostic region visibility')
        if not re.search(r'\.init\(showContacts: (?:settings\.)?showFingerTouches\)', text):
            errors.append(f'{file}: finger preference must control contact visibility')
    for file, property_name in (
        ('PreviewSupport/SettingsCanvasFixtures.swift', 'showFingerTouches'),
        ('Trackpad/Presentation/TrackpadDisplayOptions.swift', 'showContacts'),
    ):
        if not re.search(r'\bvar ' + property_name + r'\s*=\s*AppPreference\.showFingerTouches\.defaultBool\b', code(SETTINGS / file)):
            errors.append(f'{file}: contact default must use the shared visibility preference')
    helper = code(ROOT / 'Spira/App/Settings/SettingsHelperCoordinator.swift')
    if '.init(showRegions:' in helper:
        errors.append('SettingsHelperCoordinator.swift: normal settings must not inject diagnostic region visibility')
    if '.init(showContacts: contacts.wrappedValue)' not in helper:
        errors.append('SettingsHelperCoordinator.swift: finger preference must control contact visibility')
    if 'session.booleanBinding(.showFingerTouches)' not in helper:
        errors.append('SettingsHelperCoordinator.swift: contact default must use the shared visibility preference')
    options = code(SETTINGS / 'Trackpad/Presentation/TrackpadDisplayOptions.swift')
    if not re.search(r'\bvar showRegions\s*=\s*TrackpadRegionVisibility\.defaultValue\.showsUnselectedRegions\b', options):
        errors.append('TrackpadDisplayOptions.swift: region default must use the shared visibility policy')
    preview = code(SETTINGS / 'PreviewSupport/SettingsCanvasFixtures.swift')
    if 'SpiraWorkspace(' in preview:
        errors.append('Canvas must not maintain a second workspace presentation tree')
    for file in ('Spira/App/AppCoordinator.swift', 'Spira/App/InteractionController.swift',
                 'Spira/Platform/Hardware/TrackpadManager.swift', 'Spira/Platform/Input/ScrollSuppressor.swift'):
        text = code(ROOT / file)
        method = 'applicationDidFinishLaunching' if 'AppCoordinator' in file else 'start'
        if not re.search(r'func ' + method + r'\([^)]*\)\s*\{\s*guard !RuntimeEnvironment.isPreviewHost', text):
            errors.append(f'{file}: preview guard must precede runtime startup')
    return errors

if __name__ == '__main__':
    errors = audit()
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        sys.exit(1)
    print('Settings/Canvas architecture checks passed.')
