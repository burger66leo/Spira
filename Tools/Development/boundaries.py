#!/usr/bin/env python3
"""Validate compiled test membership against the independent production boundaries."""
import json
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

from core_boundary import ROOT, sources, swift_imports, live_io


FRONTEND_SOURCES = (
    'Spira/UI/Feedback/Backdrop/FeedbackBackdropStyle.swift',
    'Spira/UI/Feedback/Presentation/FeedbackPresentationPlan.swift',
    'Spira/UI/Feedback/Presentation/FeedbackSampling.swift',
    'Spira/UI/Feedback/Layout/FeedbackCanvasLayout.swift',
    'Spira/UI/Feedback/Layout/FeedbackContentLayout.swift',
    'Spira/UI/Feedback/Layout/FeedbackWindowPlacement.swift',
    'Spira/Configuration/Preferences/AppPreference.swift',
    'Spira/Domain/Support/AppAppearanceMode.swift',
    'Spira/Domain/Support/AppLanguageMode.swift',
    'Spira/UI/Settings/State/ActionEditingSession.swift',
    'Spira/UI/Settings/State/SettingsSubmissionLifecycle.swift',
    'Spira/UI/Settings/State/RaycastEditorDraft.swift',
    'Spira/UI/Settings/State/ShortcutRecordingState.swift',
    'Spira/Domain/Actions/SpiraAction.swift',
    'Spira/Domain/Actions/GestureActionSlot.swift',
    'Spira/Domain/Actions/Windows/WindowGeometry.swift',
    'Spira/Domain/Support/NativeWireValidation.swift',
    'Spira/Domain/Support/ContentAppearanceState.swift',
    'Spira/Domain/Support/BuiltInName.swift',
    'Spira/Domain/Support/RingAppearanceValue.swift',
    'Spira/Domain/Gestures/DialSelection.swift',
    'Spira/Domain/Gestures/RotationSettings.swift',
    'Spira/UI/Layout/SpiraWorkspaceMetrics.swift',
    'Spira/UI/Layout/SpiraPageSwipeSequence.swift',
    'Spira/UI/Feedback/Windows/WindowDestinationMotion.swift',
    'Spira/UI/Feedback/Dial/BubbleLayout.swift',
    'Spira/UI/Feedback/Dial/DialFeedbackLayout.swift',
    'Spira/UI/Feedback/Layout/FeedbackComponentLayout.swift',
    'Spira/UI/Settings/Trackpad/Motion/TrackpadExpansionState.swift',
    'Spira/UI/Settings/Trackpad/Motion/TrackpadMotionState.swift',
    'Spira/UI/Settings/Trackpad/Motion/TrackpadPresentationTuning.swift',
    'Spira/UI/Settings/Trackpad/Geometry/TrackpadCanvasLayout.swift',
    'Spira/UI/Settings/Trackpad/Geometry/TrackpadSurfaceCalibration.swift',
)
FRONTEND_ASSERTIONS = "SpiraTests/Features/BooleanAssertions.swift"

def source_membership(objects, target_name, products_allowed=('SpiraExtensionKit',)):
    paths = {}
    def walk(identifier, prefix=Path()):
        obj=objects[identifier]
        path=prefix/obj.get('path','')
        if obj.get('isa') in ('PBXGroup','PBXVariantGroup'):
            for child in obj.get('children',[]):walk(child,path)
        else:paths[identifier]=path.as_posix()
    project=next(obj for obj in objects.values() if obj.get('isa')=='PBXProject')
    walk(project['mainGroup'])
    target=next(obj for obj in objects.values() if obj.get('isa')=='PBXNativeTarget' and obj['name']==target_name)
    if target.get('dependencies'):
        raise ValueError(f'{target_name}: test target must not depend on host targets')
    products=[objects[key]['productName'] for key in target.get('packageProductDependencies',[])]
    if products!=list(products_allowed):
        raise ValueError(f'{target_name}: unexpected package products; expected {list(products_allowed)}')
    members=[]
    for phase in target['buildPhases']:
        obj=objects[phase]
        if obj['isa']=='PBXSourcesBuildPhase':
            members.extend(paths[objects[key]['fileRef']] for key in obj['files'])
    if len(members)!=len(set(members)):raise ValueError('Duplicate test compile sources')
    return set(members)


def validate(root=ROOT):
    objects=json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(root/'Spira.xcodeproj/project.pbxproj')]))['objects']
    isolated=set(p.relative_to(root).as_posix() for p in (root/'SpiraTests/Core/Isolated').rglob('*.swift'))
    core=set(p.relative_to(root).as_posix() for p in sources(root))|isolated
    sdk=set(p.relative_to(root).as_posix() for p in (root/'Packages/SpiraExtensionKit/Tests/SpiraExtensionKitTests').glob('*.swift'))
    if not isolated or not sdk:raise ValueError('Isolated test boundaries cannot be empty')
    for target,expected in [('SpiraCoreTests',core),('SpiraSDKContractTests',sdk)]:
        if source_membership(objects,target)!=expected:
            raise ValueError(f'{target}: compile graph drifted from its declared boundary')
    frontend_tests = {p.relative_to(root).as_posix()
        for folder in ('Features/Settings/Isolated', 'Presentation/Isolated')
        for p in (root/'SpiraTests'/folder).rglob('*.swift')}
    frontend_production = set(FRONTEND_SOURCES)
    if not frontend_tests or source_membership(objects, 'SpiraFrontendTests') != frontend_production | frontend_tests | {FRONTEND_ASSERTIONS}:
        raise ValueError('SpiraFrontendTests: compile graph drifted from its declared boundary')
    for name in frontend_production:
        if live_io(root/name):
            raise ValueError(f'{name}: live IO or scheduling in frontend boundary')
    # Every extracted test must compile exactly once, in its declared target.
    from governance import native_sources
    expected_by_target = {}
    for entry in native_sources(root).values():
        expected_by_target.setdefault(entry['target'], set()).add(entry['path'])
    all_tests = set().union(*expected_by_target.values())
    for target, expected in expected_by_target.items():
        products = ('SpiraExtensionKit',)
        if target == 'SpiraTests':
            products = ('SpiraExtensionKit', 'SpiraExtensionIO', 'SpiraControlClient')
        actual = source_membership(objects, target, products) & all_tests
        if actual != expected:
            raise ValueError(f'{target}: missing or duplicated test source membership')
    # Test-only schemes must not smuggle App/helper builds back into isolated execution.
    for scheme, targets in (('Spira Logic', {'SpiraCoreTests', 'SpiraSDKContractTests'}),
                            ('Spira Frontend', {'SpiraFrontendTests'}),
                            ('Spira', set(expected_by_target)),
                            ('Spira Native Tests', set(expected_by_target))):
        tree = ET.parse(root/'Spira.xcodeproj/xcshareddata/xcschemes'/f'{scheme}.xcscheme')
        for query in ('./BuildAction/BuildActionEntries/BuildActionEntry/BuildableReference',
                      './TestAction/Testables/TestableReference/BuildableReference'):
            if scheme == 'Spira' and query.startswith('./BuildAction'):
                continue  # The daily product scheme also builds the App and helper.
            names = [ref.attrib['BlueprintName'] for ref in tree.findall(query)]
            if set(names) != targets or len(names) != len(targets):
                raise ValueError(f'{scheme}: unexpected build/test targets')
        testables = tree.findall('./TestAction/Testables/TestableReference')
        if any(t.attrib.get('skipped') != 'NO' or t.find('SkippedTests') is not None
               or t.find('SelectedTests') is not None for t in testables):
            raise ValueError(f'{scheme}: hidden test exclusions or partial selection')
    for paths, allowed in ((core | sdk, {'Foundation','CoreGraphics','XCTest','SpiraExtensionKit'}),
                           (frontend_production | frontend_tests | {FRONTEND_ASSERTIONS}, {'Foundation','CoreGraphics','Observation','simd','SpiraExtensionKit','XCTest'})):
        for name in paths:
            imports=swift_imports(root/name)
            if set(imports) - allowed:
                raise ValueError(f'{name}: forbidden test-boundary import')
    package=json.loads(subprocess.check_output(['swift','package','--package-path',str(root/'Packages/SpiraExtensionKit'),'dump-package']))
    contract=next(t for t in package['targets'] if t['name']=='SpiraExtensionKit')
    if contract['dependencies']:raise ValueError('SDK contract module depends on IO/host products')
    target=next(t for t in package['targets'] if t['name']=='SpiraExtensionKitTests')
    if target['dependencies']!=[{'byName':['SpiraExtensionKit',None]}]:
        raise ValueError('SwiftPM contract tests depend on IO/client products')
    print(f'Test boundaries passed: {len(core)-len(isolated)} production Core sources, {len(isolated)} Core test files, {len(sdk)} SDK contract test files; {len(frontend_tests)} frontend test files and {len(frontend_production)} frontend production sources; isolated targets exclude host/UI dependencies.')


if __name__=='__main__':validate()
