#!/usr/bin/env python3
"""Configuration parser boundary checks. Live socket/TTY tests belong to native integration."""
from contextlib import contextmanager
import ctypes
import hashlib
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import threading
import uuid
import unittest

REPO = Path(__file__).resolve().parents[2]


class CLIExecutableFixture:
    @classmethod
    def setUpClass(cls):
        override = os.environ.get('SPIRA_CLI_BINARY')
        if override:
            cls.binary = Path(override)
        else:
            subprocess.run([str(REPO / 'Tools/Extensions/spira'), '--help'], check=True, stdout=subprocess.DEVNULL)
            scratch = subprocess.check_output([str(REPO / 'dev'), 'storage', 'path', 'sdk'], text=True).strip()
            directory = subprocess.check_output(['swift', 'build', '--package-path', str(REPO / 'Packages/SpiraExtensionKit'), '--scratch-path', scratch, '--show-bin-path'], text=True).strip()
            cls.binary = Path(directory) / 'spira'

    def reject(self, *args):
        result = subprocess.run([str(self.binary), *args, '--json'], capture_output=True, text=True, timeout=10, stdin=subprocess.DEVNULL)
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        value = json.loads(result.stdout)
        self.assertTrue(value.get('status') == 'failed' or value.get('ok') is False)
        return value


class ConfigCLIIntegration(CLIExecutableFixture, unittest.TestCase):
    @contextmanager
    def host(self, reply, count=1):
        """Real transport/parser with this test process as the selected executable peer."""
        with tempfile.TemporaryDirectory(prefix='spira-cli-contract-') as temp:
            app = Path(temp) / 'Spira.app'
            executable = app / 'Contents/MacOS/Spira'
            executable.parent.mkdir(parents=True)
            # macOS framework Python can exec a different Mach-O than sys.executable.
            buffer = ctypes.create_string_buffer(4096)
            libproc = ctypes.CDLL('/usr/lib/libproc.dylib')
            self.assertGreater(libproc.proc_pidpath(os.getpid(), buffer, len(buffer)), 0)
            executable.symlink_to(Path(os.fsdecode(buffer.value)).resolve())
            digest = hashlib.sha256(str(app).encode()).hexdigest()[:20]
            root = Path(f'/tmp/spira-control-{os.getuid()}')
            root.mkdir(mode=0o700, exist_ok=True)
            endpoint = root / f'{digest}.sock'
            server = socket.socket(socket.AF_UNIX)
            server.bind(str(endpoint)); endpoint.chmod(0o600)
            server.listen(); server.settimeout(5)
            requests, errors = [], []
            def receive(peer, size):
                data = b''
                while len(data) < size:
                    part = peer.recv(size - len(data))
                    if not part:
                        raise EOFError('Incomplete CLI request')
                    data += part
                return data
            def serve():
                try:
                    for _ in range(count):
                        peer, _ = server.accept()
                        with peer:
                            peer.settimeout(5)
                            size, = struct.unpack('>I', receive(peer, 4))
                            request = json.loads(receive(peer, size))
                            requests.append(request)
                            response = dict(cliProtocolVersion=12, controlProtocolVersion=11,
                                requestID=request['id'], command=request['command'], ok=True,
                                status='completed', host={'sessionID': 'fixture'}, data={}, diagnostics=[], commitState='not-started')
                            response.update(reply(request))
                            data = json.dumps(response).encode()
                            peer.sendall(struct.pack('>I', len(data)) + data)
                except Exception as error:
                    errors.append(error)
            thread = threading.Thread(target=serve, daemon=True); thread.start()
            try:
                yield app, requests
                thread.join(timeout=6)
                self.assertFalse(thread.is_alive(), 'CLI did not reach selected host')
                self.assertEqual(errors, [])
            finally:
                server.close(); endpoint.unlink(missing_ok=True)

    def invoke(self, *args, code=0):
        result = subprocess.run([str(self.binary), *args, '--json'], capture_output=True,
                                text=True, timeout=10, stdin=subprocess.DEVNULL)
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        return json.loads(result.stdout)

    def test_retired_dial_transfer_commands_reject(self):
        self.reject('dial', 'import')
        self.reject('dial', 'export')

    def test_private_backup_export_writes_only_payload(self):
        with tempfile.TemporaryDirectory() as temp:
            backup = {'schemaVersion': 10, 'profiles': [], 'sourceEntries': []}
            output = Path(temp) / 'backup.json'
            with self.host(lambda _: {'data': backup}) as (app, requests):
                self.invoke('config', 'export', '--purpose', 'private-backup', '--output', str(output),
                            '--host-app', str(app))
                self.assertEqual(requests[0]['command'], 'config.export')
                self.assertEqual(requests[0]['arguments'], {'purpose': 'private-backup'})
                self.assertEqual(json.loads(output.read_text()), backup)
                self.assertEqual(output.stat().st_mode & 0o777, 0o600)

    def test_flat_operation_codecs_reach_plan_with_wire_types(self):
        with tempfile.TemporaryDirectory() as temp:
            file = Path(temp) / 'value.json'
            file.write_text('{"manifest":{},"gestures":[]}')
            cases = [(['package', 'import', '--package', str(file)], {'package': {'manifest': {}, 'gestures': []}}),
                     (['dial', 'haptic', '--profile', 'default', '--enabled', 'false'],
                      {'profile': {'id': 'default'}, 'enabled': False})]
            for args, expected in cases:
                with self.subTest(args=args), self.host(lambda _: {}) as (app, requests):
                    self.invoke(*args, '--expected-revision', 'base', '--host-app', str(app))
                    self.assertEqual(requests[0]['command'], 'config.plan')
                    operation = requests[0]['arguments']['input']['operations'][0]
                    for key, value in expected.items():
                        self.assertEqual(operation[key], value)

    def test_transport_failure_only_marks_potential_writes_unknown(self):
        cases = [(['app', 'status'], 'not-started'),
                 (['config', 'plan'], 'not-started'),
                 (['config', 'apply', '--plan', 'p', '--expected-revision', 'r', '--request-id', str(uuid.uuid4())], 'unknown'),
                 (['preference', 'reset', '--key', 'example'], 'unknown')]
        for args, state in cases:
            with self.subTest(args=args), self.host(lambda _: {'requestID': str(uuid.uuid4())}) as (app, _):
                result = self.invoke(*args, '--host-app', str(app), code=1)
                self.assertEqual(result['commitState'], state)
        with self.host(lambda _: {'requestID': str(uuid.uuid4())}) as (app, _):
            # --apply has not started when the planning response is lost.
            result = self.invoke('profile', 'create', '--bundle-identifier', 'org.example.Test',
                '--expected-revision', 'r', '--apply', '--request-id', str(uuid.uuid4()), '--host-app', str(app), code=1)
            self.assertEqual(result['commitState'], 'not-started')
        def lose_apply(request):
            return {'data': {'planID': 'p', 'baseRevision': 'r'}} if request['command'] == 'config.plan' else {'requestID': str(uuid.uuid4())}
        with self.host(lose_apply, count=2) as (app, _):
            result = self.invoke('profile', 'create', '--bundle-identifier', 'org.example.Test',
                '--expected-revision', 'r', '--apply', '--request-id', str(uuid.uuid4()), '--host-app', str(app), code=1)
            self.assertEqual(result['commitState'], 'unknown')

    def test_recovery_preserves_selected_host_and_historical_state(self):
        request_id = str(uuid.uuid4())
        for data in [{'outcome': 'applied'}, {'value': True},
                     {'result': {'status': 'applied', 'requestID': request_id, 'revision': 'after'}}]:
            history = dict(data=data, commitState='committed', revision='after', requestID=request_id)
            with self.subTest(data=data), self.host(lambda _: {'data': history}) as (app, requests):
                result = self.invoke('request', 'status', request_id, '--host-app', str(app))
                self.assertEqual(result['commitState'], 'committed')
                self.assertEqual(result['revision'], 'after')
                self.assertEqual(result['requestID'], request_id)
                self.assertEqual(requests[0]['command'], 'request.status')

    def test_source_noop_keeps_commit_evidence_and_reports_unchanged(self):
        def reply(request):
            if request['command'] == 'catalog.describe':
                return {'revision': 'r', 'data': {'source': {'packageID': 'example', 'packageVersion': '1.0.0', 'contentHash': 'pin'}}}
            if request['command'] == 'config.plan':
                return {'revision': 'r', 'data': {'planID': 'p', 'baseRevision': 'r'}}
            return {'revision': 'r', 'commitState': 'committed', 'data': {'outcome': 'noop',
                    'beforeRevision': 'r', 'afterRevision': 'r', 'changedPaths': [], 'resolvedIDs': {}}}
        with self.host(reply, count=3) as (app, requests):
            result = self.invoke('gesture', 'apply', '--package-id', 'example', '--gesture-id', 'g',
                                 '--global', '--edge', 'top', '--host-app', str(app))
            self.assertEqual(result['status'], 'unchanged')
            self.assertEqual(result['outcome'], 'noop')
            self.assertEqual(result['revision'], 'r')
            self.assertEqual(result['commitState'], 'committed')
            self.assertEqual(result['responseProfile'], 'sourceApplication')
            self.assertEqual(result['requestID'], requests[-1]['id'])

    def test_discovery_describes_identity_value_forms_and_compatibility_aliases(self):
        discovery = self.invoke('capabilities')
        self.assertEqual(discovery['configurationCommands'][-1]['name'], 'config.read')
        self.assertEqual(discovery['batchOperations'][-1]['name'], 'gesture.assign')
        commands = {item['name']: item for item in discovery['configurationCommands']}
        self.assertIn('--request-id', commands['config.apply']['requiredOptions'])
        self.assertEqual(commands['config.apply']['optionValueForms']['--request-id'], 'UUID')
        self.assertEqual(commands['package.import']['optionValueForms']['--package'], 'JSON_FILE|-')
        self.assertFalse(commands['config.read']['recommended'])
        self.assertEqual(commands['config.read']['preferredCommand'], 'profile.list')
        operations = {item['name']: item for item in discovery['batchOperations']}
        self.assertFalse(operations['gesture.assign']['recommended'])
        self.assertEqual(operations['gesture.assign']['preferredOperation'], 'operation.set')

    def test_local_input_errors_preserve_category_and_option(self):
        with tempfile.TemporaryDirectory() as temp:
            file = Path(temp) / 'broken.json'; file.write_text('{bad')
            result = self.reject('config', 'plan', '--input', str(file))
            self.assertEqual(result['diagnostics'][0]['code'], 'cli.invalid_json')
            self.assertEqual(result['diagnostics'][0]['path'], '--input')
            self.assertEqual(result['commitState'], 'not-started')
            result = self.invoke('config', 'plan', '--input', str(file.with_name('missing.json')), code=1)
            self.assertEqual(result['diagnostics'][0]['code'], 'cli.input_unreadable')
            self.assertEqual(result['commitState'], 'not-started')
        self.reject('edge-defaults', 'set', '--depth', '0.12', '--length', '0.25')
        self.reject('gesture', 'size-reset', '--profile', 'default', '--edge', 'top')
        self.reject('profile', 'list', '--limit', '1.2')

    def test_retired_file_control_option_is_rejected(self):
        self.reject('config', 'read', '--control-root', '/tmp/obsolete-spira-control')

    def test_old_file_apply_grammar_is_rejected(self):
        self.reject('config', 'apply', '/tmp/obsolete-input.json')

    def test_retired_package_uses_is_rejected_without_host(self):
        result = self.reject('package', 'uses', '--id', 'org.example.package')
        self.assertEqual(result['diagnostics'][0]['code'], 'cli.unknown_command')

    def test_configuration_schema_remains_discoverable_without_host(self):
        result = subprocess.run([str(self.binary), 'config', 'schema', '--json'], capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        value = json.loads(result.stdout)
        self.assertTrue(value['ok'])
        operations = {item['properties']['type']['const'] for item in value['data']['oneOf']}
        self.assertIn('gesture.tune', operations)
        self.assertNotIn('gesture.trigger-defaults', operations)
        shapes = {item['properties']['type']['const']: item for item in value['data']['oneOf']}
        apply = shapes['gesture.apply']['properties']
        self.assertEqual(apply['source']['oneOf'][0]['required'], ['local'])
        self.assertEqual(set(apply['source']['oneOf'][1]['required']), {'packageID', 'packageVersion', 'contentHash'})
        self.assertEqual({v['properties']['kind']['const'] for v in apply['destination']['oneOf']}, {'global', 'application'})
        assignment = shapes['operation.set']
        self.assertEqual({v['properties']['kind']['const'] for v in assignment['properties']['slot']['oneOf']},
                         {'dial', 'continuous', 'tap', 'template', 'stage', 'shuttle'})
        self.assertEqual(assignment['dependentRequired']['source'], ['operationID'])
        tuning = shapes['gesture.tune']['properties']['parameters']['anyOf']
        self.assertTrue(any('speed' in variant['properties'] for variant in tuning))
        self.assertTrue(any('armingSeconds' in variant['properties'] for variant in tuning))
        self.assertEqual(shapes['configuration.apply']['properties']['parts']['additionalProperties']['enum'], ['keep', 'replace'])
        schemas = self.invoke('extension', 'schema')['schemas']
        reference = shapes['package.import']['properties']['package']['$ref'].split('/')[-1]
        self.assertIn(reference, schemas)



if __name__ == '__main__':
    unittest.main()
