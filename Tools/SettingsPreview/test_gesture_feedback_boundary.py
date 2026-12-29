import shutil
import json
import tempfile
import unittest
from pathlib import Path

import gesture_feedback_boundary as boundary
import validate_architecture as guard


class GestureFeedbackBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        for folder in ('Spira/UI/Feedback',):
            shutil.copytree(guard.ROOT / folder, self.root / folder)
        shutil.copyfile(guard.ROOT/'ui-visual.json',self.root/'ui-visual.json')
        script = self.root / 'Tools/SettingsPreview/run.sh'
        script.parent.mkdir(parents=True)
        shutil.copyfile(guard.ROOT / 'Tools/SettingsPreview/run.sh', script)

    def tearDown(self):
        self.temp.cleanup()

    def audit(self):
        return boundary.audit(self.root, guard.code)

    def test_value_rendering_and_debug_fixtures_have_valid_boundaries(self):
        self.assertEqual(self.audit(), [])

    def test_runtime_rendering_rejects_window_control_and_demo_data(self):
        file = self.root / 'Spira/UI/Feedback/Track/Accidental.swift'
        for source in ['let pointer = NSEvent.mouseLocation', 'let state = SpiraConfiguration.demo']:
            file.write_text(source)
            self.assertTrue(self.audit())

    def test_preview_cannot_acquire_live_dependencies_or_leak_to_release(self):
        file = self.root / 'Spira/UI/Feedback/PreviewSupport/Track/Accidental.swift'
        file.write_text('let sample = true')
        self.assertTrue(any('Debug-only' in e for e in self.audit()))
        file.write_text('#if DEBUG\nlet workspace = NSWorkspace.shared\n#endif')
        self.assertTrue(any('preview acquires live' in e for e in self.audit()))

    def test_edge_graph_cannot_regain_ring_bridge_or_overwrite_settings_product(self):
        file = self.root / 'Tools/SettingsPreview/run.sh'
        source = file.read_text()
        self.assertIn('-D EDGE_PREVIEW', source)
        file.write_text(source.replace('-D EDGE_PREVIEW',
                                       '-D EDGE_PREVIEW -import-objc-header Spira/UI/Feedback/Dial/BackdropTypes.h'))
        self.assertTrue(any('must not depend on Ring' in e for e in self.audit()))
        file.write_text(source.replace('preview_name=SpiraEdgePreview', 'preview_name=SpiraSettingsPreview'))
        self.assertTrue(any('products must be distinct' in e for e in self.audit()))

    def test_declared_edge_graph_cannot_include_ring_sources(self):
        path=self.root/'ui-visual.json';manifest=json.loads(path.read_text())
        original=list(manifest['buildInputs']['edge'])
        for pattern in ('Spira/UI/Feedback/Dial/*','Spira/UI/Feedback/*'):
            with self.subTest(pattern=pattern):
                manifest['buildInputs']['edge']=original+[pattern]
                path.write_text(json.dumps(manifest))
                self.assertTrue(any('must not depend on Ring' in e for e in self.audit()))


    def test_preview_graph_requires_shared_pipeline_and_rejects_host_authority(self):
        path = self.root / 'ui-visual.json'
        original = json.loads(path.read_text())
        for recipe in ('settings', 'edge', 'ring'):
            for bad in ('Spira/Configuration/ConfigurationDocumentReader.swift', 'Spira/Configuration/ConfigurationEngine.swift', 'Spira/Configuration/*'):
                manifest = json.loads(json.dumps(original))
                manifest['buildInputs'][recipe].append(bad)
                path.write_text(json.dumps(manifest))
                self.assertTrue(any('host authority' in item for item in self.audit()))
            manifest = json.loads(json.dumps(original))
            manifest['buildInputs'][recipe].remove('Spira/Configuration/ConfigurationPlanner.swift')
            path.write_text(json.dumps(manifest))
            self.assertTrue(any('missing shared pure source' in item for item in self.audit()))

    def test_legacy_preview_folder_cannot_hold_runtime_controllers(self):
        shutil.rmtree(self.root / 'Spira/UI/Feedback/Track')
        file = self.root / 'Spira/UI/Preview/GestureFeedbackController.swift'
        file.parent.mkdir(parents=True)
        file.write_text('final class GestureFeedbackController {}')
        self.assertTrue(any('runtime feedback belongs' in e for e in self.audit()))


if __name__ == '__main__':
    unittest.main()
