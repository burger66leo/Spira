#!/usr/bin/env python3
"""Exercise the real App-bundled author executable using isolated command-entry directories."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
APP = None


class BundledCLITests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='spira-bundled-cli-')
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name).resolve()
        self.app = self.base/'Spira.app'
        self.cli = self.app/'Contents/Helpers/spira'
        self.cli.parent.mkdir(parents=True)
        shutil.copy2(APP/'Contents/Helpers/spira', self.cli)
        shutil.copy2(APP/'Contents/Info.plist', self.app/'Contents/Info.plist')
        shutil.copytree(APP/'Contents/Resources/CLI', self.app/'Contents/Resources/CLI')
        shutil.copy2(APP/'Contents/Resources/SpiraBuildIdentity.json', self.app/'Contents/Resources/SpiraBuildIdentity.json')
        self.directory = self.base/'bin'
        self.env = {**os.environ, 'PATH': str(self.directory)}

    def run_cli(self, *args, code=0, protocol=3, native=False):
        result = subprocess.run([str(self.cli), *map(str,args), '--json'], cwd=self.base,
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode, code, result.stdout+result.stderr)
        self.assertEqual(result.stderr, '')
        data = json.loads(result.stdout)
        if native:
            self.assertEqual(data['status'] != 'failed', code == 0)
            self.assertEqual(data['protocolVersion'], protocol)
            self.assertEqual(data['controlProtocolVersion'], 11)
        else:
            self.assertEqual(data['ok'], code==0)
            self.assertEqual(data['cliProtocolVersion'], protocol)
        if protocol == 12:
            self.assertEqual(data['cliIdentity'], json.loads((self.app/'Contents/Resources/SpiraBuildIdentity.json').read_text()))
        return data

    def entry(self, command, **kwargs):
        return self.run_cli('cli', command, '--directory', self.directory, **kwargs)

    def test_version_resources_and_public_boundary(self):
        info = plistlib.loads((self.app/'Contents/Info.plist').read_bytes())
        self.assertIn('spira-author', [scheme for item in info.get('CFBundleURLTypes', []) for scheme in item.get('CFBundleURLSchemes', [])])
        version = self.run_cli('version')
        self.assertEqual(version['buildFlavor'], 'app-bundled')
        self.assertEqual(version['appVersion'], info['CFBundleShortVersionString'])
        self.assertEqual(version['appBuild'], info['CFBundleVersion'])
        capabilities = self.run_cli('capabilities')
        self.assertEqual(capabilities['appIntegration'], {'launch': True, 'import': True, 'apply': False, 'liveControl': True})
        self.assertEqual(capabilities['configurationDiscovery'], {'command': 'app capabilities', 'cliProtocolVersion': 12, 'requiresRunningHost': True})
        commands = {x['name'] for x in capabilities['commands']}
        self.assertTrue({'cli.install','cli.status','cli.uninstall','app.open','app.review'}.issubset(commands))
        self.assertFalse(any(x.startswith(('config.','gesture.','raycast.')) for x in commands))
        schemas = self.run_cli('extension','schema')['schemas']
        self.assertEqual(set(schemas), {'extension-manifest.schema.json','extension-gesture.schema.json','extension-package.schema.json'})
        self.run_cli('gesture', 'read', code=2, protocol=12, native=True)
        self.run_cli('raycast', 'read', code=2)
        unavailable = self.run_cli('config','read',code=1,protocol=12)
        self.assertEqual(unavailable['diagnostics'][0]['code'], 'control.unavailable')
        self.assertFalse(self.directory.exists())

    def test_configuration_discovery_and_usage_do_not_launch_or_mutate_an_app(self):
        schema = self.run_cli('config', 'schema', protocol=12)
        operations = {item['properties']['type']['const'] for item in schema['data']['oneOf']}
        self.assertTrue({'profile.create', 'gesture.apply', 'dial.set', 'operation.set'}.issubset(operations))
        missing_identity = self.run_cli('config', 'apply', '--plan', 'example', '--expected-revision', 'revision', code=2, protocol=12)
        self.assertEqual(missing_identity['diagnostics'][0]['code'], 'cli.request_id_required')
        self.assertEqual(missing_identity['commitState'], 'not-started')
        retired = self.run_cli('catalog', 'list', '--include-sensitive', code=2, protocol=12)
        self.assertEqual(retired['commitState'], 'not-started')
        self.run_cli('app', 'status', code=1, protocol=12)
        self.assertFalse(self.directory.exists())

    def test_discovered_direct_commands_reach_their_parser_and_batch_names_are_explicit(self):
        before = sorted(str(p.relative_to(self.base)) for p in self.base.rglob('*'))
        discovery = self.run_cli('capabilities')
        commands = discovery['configurationCommands']
        names = [item['name'] for item in commands]
        self.assertEqual(len(names), len(set(names)))
        self.assertTrue({'gesture.parameters', 'gesture.show', 'config.plan'}.issubset(names))
        self.assertTrue({'configuration.apply', 'gesture.summary', 'gesture.prepare', 'gesture.describe', 'gesture.tune'}.isdisjoint(names))
        for item in commands:
            args = item['command'].split()[1:]
            result = subprocess.run([str(self.cli), *args, '--help'], cwd=self.base, env=self.env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, (item, result.stdout, result.stderr))
            self.assertTrue(result.stdout.strip(), item)
        operations = discovery['batchOperations']
        self.assertTrue(all(item['invocation'] == 'batchOperation' and item['via'] == 'config plan' for item in operations))
        self.assertIn('configuration.apply', [item['name'] for item in operations])
        self.assertEqual(discovery['agentQuickstart'][1], 'spira capabilities --json')
        for verb in ['parameters']:
            result = self.run_cli('gesture', verb, code=1, protocol=12)
            self.assertEqual(result['diagnostics'][0]['code'], 'control.unavailable')
        tune = self.run_cli('gesture', 'tune', code=2, protocol=12)
        self.assertEqual(tune['diagnostics'][0]['code'], 'cli.batch_only_operation')
        batch = self.run_cli('configuration', 'apply', code=2, protocol=12)
        self.assertEqual(batch['diagnostics'][0]['code'], 'cli.batch_only_operation')
        self.assertIn('config plan', batch['diagnostics'][0]['message'])
        internal = self.run_cli('gesture', 'prepare', code=2, protocol=12)
        self.assertEqual(internal['diagnostics'][0]['code'], 'cli.protocol_only_command')
        self.assertEqual(before, sorted(str(p.relative_to(self.base)) for p in self.base.rglob('*')))

    def test_configuration_inputs_reject_ignored_flags_and_classify_file_errors(self):
        path = self.base/'operation.json'
        path.write_text(json.dumps({'bundleIdentifier': 'com.example.Editor'}))
        mixed = self.run_cli('profile', 'create', '--input', path, '--bundle-identifier', 'com.example.Other', '--expected-revision', 'revision', code=2, protocol=12)
        self.assertEqual(mixed['diagnostics'][0]['code'], 'cli.invalid_arguments')
        duplicate = self.run_cli('config', 'apply', '--plan', 'first', '--planID', 'second', code=2, protocol=12)
        self.assertEqual(duplicate['diagnostics'][0]['code'], 'cli.invalid_option')
        missing = self.run_cli('config', 'plan', '--input', self.base/'missing.json', code=1, protocol=12)
        self.assertEqual(missing['diagnostics'][0]['code'], 'cli.input_unreadable')
        self.assertEqual(missing['diagnostics'][0]['path'], '--input')
        self.assertEqual(missing['commitState'], 'not-started')
        path.write_text('{bad')
        malformed = self.run_cli('config', 'plan', '--input', path, code=2, protocol=12)
        self.assertEqual(malformed['diagnostics'][0]['code'], 'cli.invalid_json')
        self.assertEqual(malformed['diagnostics'][0]['path'], '--input')
        wrong_host = self.run_cli('request', 'status', '00000000-0000-0000-0000-000000000001',
                                  '--host-app', self.base/'Other.app', code=2, protocol=12, native=True)
        self.assertEqual(wrong_host['error']['code'], 'cli.wrong_app')

    def test_author_starters_pack_semantics_without_local_input(self):
        for starter in ['window-halves', 'window-dial', 'volume', 'resolve-shuttle']:
            source = self.base / starter; packed = self.base / (starter + '.json')
            scope = ['--app-bundle-id', 'com.blackmagic-design.DaVinciResolve'] if starter == 'resolve-shuttle' else ['--universal']
            self.run_cli('extension', 'init', source, '--starter', starter, '--name', starter, '--id', 'org.example.' + starter,
                         '--author', 'Fixture', '--license', 'MIT', *scope, '--non-interactive')
            self.run_cli('extension', 'validate', source)
            self.run_cli('extension', 'pack', source, '--output', packed)
            self.run_cli('extension', 'validate', packed)
            value = json.loads(packed.read_text())
            self.assertEqual((value['manifest']['formatVersion'], value['manifest']['apiVersion']), (17, 17))
            def assert_semantic(node):
                if isinstance(node, dict):
                    self.assertFalse(set(node) & {'threshold', 'fullRangeDistance', 'defaults', 'tuning', 'armingSeconds', 'neutralDistance'})
                    for item in node.values(): assert_semantic(item)
                elif isinstance(node, list):
                    for item in node: assert_semantic(item)
            assert_semantic(value)
            if starter == 'window-dial':
                self.assertEqual(value['gestures'][0]['type'], 'dial')
                self.assertNotIn('configurations', value['manifest'])
        self.assertFalse(self.directory.exists())

    def test_pack_preserves_source_definitions_and_reports_current_api(self):
        source = self.base / 'pack-source'; packed = self.base / 'packed.json'
        self.run_cli('extension', 'init', source, '--starter', 'volume', '--name', 'Volume',
                     '--id', 'org.example.pack-source', '--author', 'Example', '--license', 'MIT', '--universal', '--non-interactive')
        self.run_cli('extension', 'pack', source, '--output', packed)
        manifest = source / 'manifest.json'
        gesture = source / json.loads(manifest.read_text())['gestures'][0]
        alias = self.base / 'manifest-link.json'; alias.symlink_to(manifest)
        files = [manifest, gesture, packed]; before = {p: p.read_bytes() for p in files}
        for output in [manifest, gesture, packed, alias]:
            result = self.run_cli('extension', 'pack', packed if output == packed else source, '--output', output, code=2)
            self.assertEqual(result['diagnostics'][0]['code'], 'cli.output_overlaps_source')
            self.assertEqual(before, {p: p.read_bytes() for p in files})
        self.run_cli('extension', 'validate', source)
        value = json.loads(manifest.read_text()); value['apiVersion'] = 16; manifest.write_text(json.dumps(value))
        failure = self.run_cli('extension', 'validate', source, code=1)
        self.assertEqual(failure['diagnostics'][0]['message'], 'Format 17 requires API 17.')
        self.assertFalse(self.directory.exists())

    def test_handoff_rejects_invalid_requests_without_launching(self):
        for args in [('app', 'apply'), ('app', 'open', 'extra'), ('app', 'review'),
                     ('app', 'review', '--force'), ('app', 'open', '--json')]:
            self.run_cli(*args, code=2)
        self.run_cli('app', 'review', self.base/'missing.json', code=1)
        invalid = self.base/'invalid.json'
        invalid.write_text('{}')
        self.run_cli('app', 'review', invalid, code=1)
        self.assertFalse(self.directory.exists())

    def test_install_is_idempotent_and_uninstall_removes_only_owned_entry(self):
        self.assertFalse(self.entry('status')['installed'])
        self.assertFalse(self.directory.exists())
        result = self.entry('install')
        self.assertTrue(result['installed'] and result['targetAvailable'] and result['effectiveOnPATH'])
        self.assertEqual((self.directory/'spira').resolve(), self.cli)
        self.assertTrue(self.entry('install')['installed'])
        through_entry = subprocess.check_output([str(self.directory/'spira'),'version','--json'],text=True)
        self.assertEqual(json.loads(through_entry)['buildFlavor'],'app-bundled')
        (self.directory/'other-tool').write_text('preserve')
        self.assertFalse(self.entry('uninstall')['installed'])
        self.assertFalse(self.entry('uninstall')['installed'])
        self.assertEqual((self.directory/'other-tool').read_text(),'preserve')
        self.assertTrue(self.cli.is_file())

    def test_app_move_can_repair_managed_broken_link(self):
        self.entry('install')
        self.app.rename(self.base/'Moved Spira.app')
        self.app = self.base/'Moved Spira.app'
        self.cli = self.app/'Contents/Helpers/spira'
        self.assertFalse(self.entry('status')['targetAvailable'])
        self.assertTrue(self.entry('install')['targetAvailable'])
        self.assertEqual((self.directory/'spira').resolve(),self.cli)
        self.assertFalse(self.entry('uninstall')['installed'])

    def test_same_path_update_uses_new_app_identity_without_reinstall(self):
        self.entry('install')
        info_file = self.app/'Contents/Info.plist'
        info = plistlib.loads(info_file.read_bytes())
        info['CFBundleShortVersionString']='27.0.1';info['CFBundleVersion']='999'
        info_file.write_bytes(plistlib.dumps(info))
        result = json.loads(subprocess.check_output([str(self.directory/'spira'),'version','--json'],text=True))
        self.assertEqual(result['appVersion'],'27.0.1')
        self.assertEqual(result['appBuild'],'999')

    def test_foreign_file_and_broken_symlink_are_never_overwritten(self):
        self.directory.mkdir()
        entry = self.directory/'spira'
        entry.write_text('other tool')
        for command in ['install','uninstall']:
            self.assertEqual(self.entry(command,code=1)['diagnostics'][0]['code'],'cli.command_conflict')
        self.assertEqual(entry.read_text(),'other tool')
        entry.unlink();entry.symlink_to(self.base/'missing-foreign-tool')
        for command in ['install','uninstall']:
            self.entry(command,code=1)
        self.assertEqual(os.readlink(entry),str(self.base/'missing-foreign-tool'))

    def test_modified_entry_or_corrupt_receipt_is_preserved(self):
        self.entry('install')
        entry = self.directory/'spira'
        entry.unlink();entry.write_text('replaced by user')
        self.entry('uninstall',code=1)
        self.assertEqual(entry.read_text(),'replaced by user')
        entry.unlink();entry.symlink_to(self.cli)
        receipt=self.directory/'.spira-cli.json';receipt.write_text('bad JSON')
        self.assertEqual(self.entry('install',code=1)['diagnostics'][0]['code'],'cli.invalid_installation')
        self.assertEqual(receipt.read_text(),'bad JSON')

    def test_path_shadow_is_reported_without_running_foreign_command(self):
        foreign=self.base/'foreign';foreign.mkdir()
        tool=foreign/'spira';tool.write_text('#!/bin/sh\nexit 99\n');tool.chmod(0o755)
        self.env['PATH']=str(foreign)+':'+str(self.directory)
        self.assertFalse(self.entry('install')['effectiveOnPATH'])
        self.assertTrue(self.entry('status')['installed'])

    def test_app_directory_and_invalid_flags_fail_without_writes(self):
        self.run_cli('cli','install','--directory',self.app/'Contents/NewDirectory',code=1)
        self.assertFalse((self.app/'Contents/NewDirectory').exists())
        for args in [('cli','install','--directory'),('cli','install','--json'),('cli','unknown')]:
            self.run_cli(*args,code=2)
        self.assertFalse(self.directory.exists())


def main():
    global APP
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app',type=Path)
    options=parser.parse_args()
    derived=subprocess.check_output([str(ROOT/'dev'),'storage','path','mac'],text=True).strip() if options.app is None else None
    APP=options.app or Path(derived)/'Build/Products/Debug/Spira.app'
    subprocess.run(['codesign','--verify','--deep','--strict',str(APP)],check=True)
    subprocess.run(['codesign','--verify','--strict',str(APP/'Contents/Helpers/spira')],check=True)
    result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(BundledCLITests))
    raise SystemExit(0 if result.wasSuccessful() else 1)

if __name__=='__main__':main()
