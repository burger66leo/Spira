"""Prove that test compile targets reject host/IO leakage and missing membership."""
import copy
import json
import subprocess
import unittest
from unittest.mock import patch

from boundaries import ROOT, source_membership, validate


class TestBoundaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.objects=json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(ROOT/'Spira.xcodeproj/project.pbxproj')]))['objects']

    def test_real_project_graph_matches_the_production_core_and_sdk_contract(self):
        validate()

    def test_isolated_target_rejects_host_or_io_product_dependencies(self):
        for name in ('SpiraCoreTests','SpiraSDKContractTests','SpiraFrontendTests'):
            objects=copy.deepcopy(self.objects)
            target=next(o for o in objects.values() if o.get('isa')=='PBXNativeTarget' and o['name']==name)
            target['dependencies']=['host']
            with self.assertRaisesRegex(ValueError,'host targets'):
                source_membership(objects,name)
            target['dependencies']=[]
            objects['io']=dict(productName='SpiraExtensionIO')
            target['packageProductDependencies'].append('io')
            with self.assertRaisesRegex(ValueError,'unexpected package products'):
                source_membership(objects,name)

    def test_extracted_tests_cannot_also_compile_in_the_mixed_target(self):
        for name, filename in (('SpiraCoreTests', 'ContinuousActionSessionTests.swift'),
                               ('SpiraFrontendTests', 'BubbleLayoutTests.swift')):
            with self.subTest(target=name):
                objects = copy.deepcopy(self.objects)
                target = next(o for o in objects.values() if o.get('isa')=='PBXNativeTarget' and o['name']=='SpiraTests')
                source = next(o for o in objects.values() if o.get('isa')=='PBXNativeTarget' and o['name']==name)
                phase = next(objects[p] for p in target['buildPhases'] if objects[p]['isa']=='PBXSourcesBuildPhase')
                isolated = next(objects[p] for p in source['buildPhases'] if objects[p]['isa']=='PBXSourcesBuildPhase')
                test = next(key for key in isolated['files'] if objects[objects[key]['fileRef']].get('path')==filename)
                phase['files'].append(test)
                with patch('boundaries.subprocess.check_output', return_value=json.dumps(dict(objects=objects))), \
                        self.assertRaisesRegex(ValueError, 'missing or duplicated'):
                    validate()

    def test_sdk_allows_data_only_foundation_xml_but_rejects_host_imports_and_file_parser(self):
        from pathlib import Path
        from core_boundary import validate_sdk_source
        path = ROOT / 'Packages/SpiraExtensionKit/Sources/SpiraExtensionKit/SVGIcon.swift'
        for source in ('import Foundation\nimport FoundationXML\nlet parser = XMLParser(data: Data())',
                       'import FoundationXML\nimport AppKit',
                       'import FoundationXML\nlet parser = XMLParser(contentsOf: url)'):
            with self.subTest(source=source), patch.object(Path, 'read_text', return_value=source):
                if 'AppKit' in source or 'contentsOf:' in source:
                    with self.assertRaises(SystemExit): validate_sdk_source(path)
                else:
                    validate_sdk_source(path)

    def test_core_action_sessions_reject_live_framework_imports(self):
        from pathlib import Path
        read_text = Path.read_text
        for name in ('ContinuousActionSession.swift', 'ShuttleActionSession.swift', 'ExecutionPolicy.swift', 'TouchInputReadiness.swift', 'RuntimeLaunchPolicy.swift'):
            def changed(path, *args, **kwargs):
                text = read_text(path, *args, **kwargs)
                return text + '\nimport AppKit\n' if path.name == name else text
            with self.subTest(source=name), patch.object(Path, 'read_text', changed), \
                    self.assertRaisesRegex(ValueError, 'forbidden test-boundary import'):
                validate()

    def test_native_suite_scheme_rejects_an_app_build_entry(self):
        import xml.etree.ElementTree as ET
        parse = ET.parse
        def changed(path):
            tree = parse(path)
            if path.name == 'Spira Native Tests.xcscheme':
                tree.find('./BuildAction/BuildActionEntries/BuildActionEntry/BuildableReference').set('BlueprintName', 'Spira')
            return tree
        with patch('boundaries.ET.parse', side_effect=changed), \
                self.assertRaisesRegex(ValueError, 'Spira Native Tests: unexpected build/test targets'):
            validate()

    def test_frontend_rejects_framework_or_service_leakage_and_missing_sources(self):
        from pathlib import Path
        read_text = Path.read_text
        for name, dependency in (('SpiraWorkspaceMetrics.swift', 'AppKit'),
                                  ('SettingsSubmissionLifecycle.swift', 'SpiraExtensionIO'),
                                  ('RaycastEditorDraft.swift', 'SpiraHostClient'),
                                  ('ShortcutRecordingState.swift', 'AppKit')):
            def changed(path, *args, **kwargs):
                text = read_text(path, *args, **kwargs)
                return text + '\nimport ' + dependency + '\n' if path.name == name else text
            with patch.object(Path, 'read_text', changed), self.assertRaisesRegex(ValueError, 'forbidden test-boundary import'):
                validate()
        objects = copy.deepcopy(self.objects)
        target = next(o for o in objects.values() if o.get('isa')=='PBXNativeTarget' and o['name']=='SpiraFrontendTests')
        phase = next(objects[p] for p in target['buildPhases'] if objects[p]['isa']=='PBXSourcesBuildPhase')
        phase['files'].pop()
        with patch('boundaries.subprocess.check_output', return_value=json.dumps(dict(objects=objects))), \
                self.assertRaisesRegex(ValueError, 'SpiraFrontendTests: compile graph drifted'):
            validate()

    def test_import_attributes_and_declaration_imports_cannot_bypass_isolation(self):
        from pathlib import Path
        read_text = Path.read_text
        for declaration in ('@preconcurrency import AppKit', '@_implementationOnly import SpiraExtensionIO',
                            'import class AppKit.NSWindow'):
            def changed(path, *args, **kwargs):
                text = read_text(path, *args, **kwargs)
                return text + '\n' + declaration + '\n' if path.name == 'FeedbackCanvasLayout.swift' else text
            with self.subTest(declaration=declaration), patch.object(Path, 'read_text', changed), \
                    self.assertRaisesRegex(ValueError, 'forbidden test-boundary import'):
                validate()

    def test_daily_scheme_cannot_drop_targets_or_hide_tests(self):
        import xml.etree.ElementTree as ET
        parse = ET.parse
        for change in ('skipped', 'SkippedTests', 'SelectedTests', 'missing'):
            def changed(path):
                tree = parse(path)
                if path.name == 'Spira.xcscheme':
                    testables = tree.find('./TestAction/Testables')
                    first = testables[0]
                    if change == 'skipped':
                        first.set('skipped', 'YES')
                    elif change == 'missing':
                        testables.remove(first)
                    else:
                        ET.SubElement(first, change)
                return tree
            with self.subTest(change=change), patch('boundaries.ET.parse', side_effect=changed), \
                    self.assertRaisesRegex(ValueError, 'Spira: (unexpected build/test targets|hidden test exclusions)'):
                validate()

    def test_frontend_cannot_hide_io_in_an_allowed_foundation_source(self):
        from pathlib import Path
        read_text = Path.read_text
        for expression in ('UserDefaults.standard', 'FileManager.default', 'URLSession.shared',
                           'DispatchQueue.main', 'Task.sleep(for: .seconds(1))'):
            def changed(path, *args, **kwargs):
                text = read_text(path, *args, **kwargs)
                return text + '\n' + expression + '\n' if path.name == 'FeedbackCanvasLayout.swift' else text
            with self.subTest(expression=expression), patch.object(Path, 'read_text', changed), \
                    self.assertRaisesRegex(ValueError, 'live IO or scheduling'):
                validate()

    def test_deleted_source_membership_cannot_pass_boundary_check(self):
        objects=copy.deepcopy(self.objects)
        target=next(o for o in objects.values() if o.get('isa')=='PBXNativeTarget' and o['name']=='SpiraCoreTests')
        phase=next(objects[p] for p in target['buildPhases'] if objects[p]['isa']=='PBXSourcesBuildPhase')
        phase['files'].pop()
        with patch('boundaries.subprocess.check_output',return_value=json.dumps(dict(objects=objects))), \
                self.assertRaisesRegex(ValueError,'compile graph drifted'):
            validate()


if __name__=='__main__':unittest.main()
