#!/usr/bin/env python3
"""Verify opt-in behavior without compiling or launching a native app."""
import shutil
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PreviewEntrypointTests(unittest.TestCase):
    def run_script(self, tool, *arguments):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / 'Tools' / tool / 'run.sh'
            script.parent.mkdir(parents=True)
            shutil.copyfile(ROOT / 'Tools' / tool / 'run.sh', script)
            result = subprocess.run(['zsh', str(script), *arguments], capture_output=True, text=True)
            self.assertFalse((root / '.build').exists())
            return result

    def test_settings_without_mode_only_shows_usage(self):
        result = self.run_script('SettingsPreview')
        self.assertEqual(result.returncode, 0)
        self.assertIn('Xcode Canvas', result.stdout)

    def test_ring_without_arguments_only_shows_usage(self):
        result = self.run_script('RingPreview')
        self.assertEqual(result.returncode, 0)
        self.assertIn('No arguments', result.stdout)

    def test_settings_requires_a_mode_before_display_options(self):
        self.assertEqual(self.run_script('SettingsPreview', '--dark').returncode, 2)

    def test_capture_requires_a_directory(self):
        for arguments in [('--capture-dir',), ('--capture-dir', '--light')]:
            self.assertEqual(self.run_script('SettingsPreview', *arguments).returncode, 2)

    def test_reuse_cannot_be_a_build_mode(self):
        self.assertEqual(self.run_script('SettingsPreview', '--build-only', '--reuse-build').returncode, 2)

    def test_reuse_executes_only_existing_producer_and_forwards_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            tool = root / 'Tools/SettingsPreview'
            tool.mkdir(parents=True)
            shutil.copyfile(ROOT / 'Tools/SettingsPreview/run.sh', tool / 'run.sh')
            (tool / 'build_receipt.py').write_text('import sys\nassert sys.argv[1] == "verify"\n')
            (tool / 'collect.py').write_text('')
            (tool / 'owner.py').write_text('import os,sys\nos.execvp(sys.argv[1],sys.argv[1:])\n')
            binary = root / '.build/preview-cache/apps/SpiraSettingsPreview.app/Contents/MacOS/SpiraSettingsPreview'
            binary.parent.mkdir(parents=True)
            binary.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            binary.chmod(0o755)
            output = root / 'captures with spaces'
            result = subprocess.run(['zsh', str(tool / 'run.sh'), '--capture-dir', str(output),
                                     '--reuse-build', '--language-settings-only', '--dark'],
                                    capture_output=True, text=True, env={**os.environ, 'UI_VISUAL_RUNTIME':'fixture', 'SPIRA_PREVIEW_CACHE':str(root/'.build/preview-cache')})
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.splitlines(), ['--capture-dir', str(output),
                                                          '--language-settings-only', '--dark'])

    def test_direct_capture_routes_to_shared_owner_before_native_execution(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            tool = root / 'Tools/SettingsPreview'; tool.mkdir(parents=True)
            shutil.copyfile(ROOT / 'Tools/SettingsPreview/run.sh', tool / 'run.sh')
            adapter = root / 'Tools/UIVisual/run.py'; adapter.parent.mkdir()
            adapter.write_text('import json,sys\nprint(json.dumps(sys.argv[1:]))\n')
            output = root / 'review with spaces'
            env = dict(os.environ); env.pop('UI_VISUAL_RUNTIME', None)
            result = subprocess.run(['zsh', str(tool/'run.sh'), '--capture-dir', str(output), '--dark'],
                                    capture_output=True, text=True, env=env)
            self.assertEqual(result.returncode, 0, result.stderr)
            import json
            self.assertEqual(json.loads(result.stdout), ['capture','--build','--output',str(output),'--','--dark'])
            self.assertFalse((root/'.build').exists())

    def test_ring_legacy_native_and_bitmap_modes_share_the_declared_target(self):
        import json
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory);tool=root/'Tools/RingPreview';tool.mkdir(parents=True)
            shutil.copyfile(ROOT/'Tools/RingPreview/run.sh',tool/'run.sh')
            adapter=root/'Tools/UIVisual/run.py';adapter.parent.mkdir()
            adapter.write_text('import json,sys\nprint(json.dumps(sys.argv[1:]))\n')
            output=root/'ring review';env=dict(os.environ);env.pop('UI_VISUAL_RUNTIME',None)
            for args, extra in [([str(output),'--transition','--dark'],['--native','--transition','--dark']),
                                (['--capture-dir',str(output)],['--bitmap'])]:
                result=subprocess.run(['zsh',str(tool/'run.sh'),*args],capture_output=True,text=True,env=env)
                self.assertEqual(result.returncode,0,result.stderr)
                self.assertEqual(json.loads(result.stdout),['capture','--target','ring','--build','--output',str(output),'--',*extra])
            self.assertFalse((root/'.build').exists())

    def test_managed_ring_defaults_native_and_bitmap_is_explicit(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory);tool=root/'Tools/RingPreview';tool.mkdir(parents=True)
            shutil.copyfile(ROOT/'Tools/RingPreview/run.sh',tool/'run.sh')
            settings=root/'Tools/SettingsPreview';settings.mkdir()
            (settings/'owner.py').write_text('import os,sys\nos.execvp(sys.argv[1],sys.argv[1:])\n')
            (settings/'collect.py').write_text('')
            (settings/'build_receipt.py').write_text('import sys\nassert sys.argv[1]=="verify"\n')
            binary=root/'.build/preview-cache/apps/SpiraRingPreview.app/Contents/MacOS/SpiraRingPreview'
            binary.parent.mkdir(parents=True);binary.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n');binary.chmod(0o755)
            output=root/'frames';env={**os.environ,'UI_VISUAL_RUNTIME':'fixture', 'SPIRA_PREVIEW_CACHE':str(root/'.build/preview-cache')}
            for extras, expected in [([], [str(output)]), (['--bitmap'],['--capture-dir',str(output)])]:
                result=subprocess.run(['zsh',str(tool/'run.sh'),'--capture-dir',str(output),'--reuse-build','--native',*extras],capture_output=True,text=True,env=env)
                self.assertEqual(result.returncode,0,result.stderr)
                self.assertEqual(result.stdout.splitlines(),expected)

    def test_direct_open_uses_the_shared_desktop_session(self):
        import json
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory);tool=root/'Tools/SettingsPreview';tool.mkdir(parents=True)
            shutil.copyfile(ROOT/'Tools/SettingsPreview/run.sh',tool/'run.sh')
            adapter=root/'Tools/UIVisual/run.py';adapter.parent.mkdir()
            adapter.write_text('import json,sys\nprint(json.dumps(sys.argv[1:]))\n')
            env=dict(os.environ);env.pop('UI_VISUAL_RUNTIME',None)
            result=subprocess.run(['zsh',str(tool/'run.sh'),'--open','--reuse-build','--light'],capture_output=True,text=True,env=env)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(json.loads(result.stdout),['view','--','--light'])
            self.assertFalse((root/'.build').exists())


if __name__ == '__main__':
    unittest.main()
