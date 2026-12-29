import json
import os
from pathlib import Path
import shutil
import subprocess
import time
import signal
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]


class AdoptionTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.repo=Path(self.temp.name).resolve()/'repo'
        for folder in ['Tools/Development','Tools/Extensions','Packages/SpiraExtensionKit','data','bin']:
            (self.repo/folder).mkdir(parents=True,exist_ok=True)
        for name in ['dev','devkit-lock.json','devkit-project.json','spira-devkit.json']:
            shutil.copyfile(ROOT/name,self.repo/name)
        (self.repo/'dev').chmod(0o755)
        for name in ['runtime.py','build_mac.sh','build_mac.py','test_sdk.sh','check_core.sh','test_native.sh','native_tests.py','check_results.py','governance.py','native_worker.py','governance_controls.py','native_results.py','validation.py','module_selection.py','lifecycle_runtime.py','session_runtime.py','compiler_runtime.py']:
            shutil.copyfile(ROOT/'Tools/Development'/name,self.repo/'Tools/Development'/name)
        visual = self.repo/'Tools/UIVisual/run.py'
        visual.parent.mkdir(parents=True)
        shutil.copyfile(ROOT/'Tools/UIVisual/run.py', visual)
        for name in ['ui-visual.json', 'ui-visual-lock.json']:
            shutil.copyfile(ROOT/name, self.repo/name)
        shutil.copyfile(ROOT/'devkit-lifecycle-lock.json', self.repo/'devkit-lifecycle-lock.json')
        for layer, name in [('Core', 'FixtureTests'), ('Diagnostics', 'FixtureProbeTests'),
                            ('Diagnostics', 'ProfileStoreDiagnosticsTests')]:
            path = self.repo / 'SpiraTests' / layer / (name + '.swift')
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('final class ' + name + ': XCTestCase { func test0() {} }')
        manifest = json.loads((self.repo/'devkit-project.json').read_text())
        manifest['testGovernance']['native'] = [
            dict(paths=['SpiraTests/Core/*'], owner='gesture', profile='pure'),
            dict(paths=['SpiraTests/Diagnostics/*'], owner='configuration', profile='diagnostic')]
        manifest['testGovernance']['suites'] = []
        manifest['testGovernance']['features'] = {}
        manifest['validation'] = dict(nodes={'apple.tests':dict(intent='handoff',kind='test',layer='mixed',platform='macos',argv=[])},
            routes=[dict(paths=['SpiraTests/*'],nodes=['apple.tests'])])
        manifest['testGovernance']['operationOwners'] = {key:value for key,value in manifest['testGovernance']['operationOwners'].items() if key in manifest['operations'] or key in manifest['validation']['nodes']}
        (self.repo/'devkit-project.json').write_text(json.dumps(manifest))
        # This fixture tests routing/signing, not compiler semantics. The real Core
        # compilation and negative probe run separately through check.core-boundary.
        (self.repo/'Tools/Development/core_boundary.py').write_text(
            'import json,sys\nfrom pathlib import Path\n'
            + f'with open({str(self.repo / "calls.jsonl")!r},"a") as f:f.write(json.dumps(["core"]+sys.argv[1:])+"\\n")\n')
        shutil.copyfile(ROOT/'Tools/Extensions/spira',self.repo/'Tools/Extensions/spira')
        lock=json.loads((self.repo/'devkit-lock.json').read_text())
        self.home=self.repo.parent/'host';runtime=Path('runtimes')/lock['sha256']/'runtime.py'
        (self.home/runtime).parent.mkdir(parents=True)
        original=Path(os.environ.get('DEVKIT_HOME','~/Library/Application Support/Devkit')).expanduser()
        shutil.copyfile(original/runtime,self.home/runtime)
        visual_lock = json.loads((ROOT/'ui-visual-lock.json').read_text())
        visual_runtime = Path('visual-runtimes')/visual_lock['bundleDigest']
        shutil.copytree(original/visual_runtime, self.home/visual_runtime)
        lifecycle_lock = json.loads((ROOT/'devkit-lifecycle-lock.json').read_text())
        lifecycle_runtime = Path('lifecycle-runtimes')/lifecycle_lock['bundleDigest']
        shutil.copytree(original/lifecycle_runtime, self.home/lifecycle_runtime)
        (self.home/'hosts').mkdir()
        (self.home/'hosts/default.json').write_text(json.dumps({'schemaVersion':1,'dataRoot':str(self.repo/'data'),'requiredMount':'/'}))
        self.marker=self.repo/'calls.jsonl'
        self.env=dict(os.environ,DEVKIT_HOME=str(self.home),PATH=str(self.repo/'bin')+os.pathsep+os.environ['PATH'], TMPDIR=str(self.repo.parent))
        self.env.pop('DEVKIT_OPERATION_WORKSPACE', None)
        self.env.pop('DEVKIT_OPERATION_TOKEN', None)
        self.env.pop('DEVKIT_SAVE_RESULTS', None)
        self.env.pop('SPIRA_CHECK_PARENT_REPORT', None)
        for tool in ['xcodebuild','swift']:
            script=self.repo/'bin'/tool
            script.write_text('#!/usr/bin/env python3\nimport json,sys,os,time,signal\nfrom pathlib import Path\n'+
                              f'with open({str(self.marker)!r},"a") as f:f.write(json.dumps([{tool!r}]+sys.argv[1:])+"\\n")\n'+
                              'if os.environ.get("FIXTURE_SLEEP_ACTION","never") in sys.argv:time.sleep(60)\n' +
                              'if "build-for-testing" in sys.argv:\n mode=os.environ.get("FIXTURE_COMPILE_MODE")\n if mode=="fail":print("compile failed",flush=True);sys.exit(65)\n if mode in ("sleep","ignore-term"):\n  def stop(*_):Path("xcode-cancelled").touch();sys.exit(130)\n  signal.signal(signal.SIGTERM,signal.SIG_IGN if mode=="ignore-term" else stop)\n  Path("xcode-ready").touch()\n  time.sleep(60)\n' +
                              'if sys.argv[1:2] == ["test"]:print("Executed 1 test, with 0 failures")\n' +
                              'if "--show-bin-path" in sys.argv:\n p=Path(sys.argv[sys.argv.index("--scratch-path")+1])/"debug";p.mkdir(parents=True,exist_ok=True);b=p/"spira";b.write_text("#!/bin/sh\\nprintf \'%s\\\\n\' \\\"$*\\\"\\n");b.chmod(0o755);print(p)\n')
            script.chmod(0o755)
        xcrun = self.repo/'bin/xcrun'
        xcrun.write_text('#!/usr/bin/env python3\nimport json,os,sys,subprocess\n'
                         'if sys.argv[1:2] != ["xcresulttool"]:sys.exit(subprocess.call(["/usr/bin/xcrun", *sys.argv[1:]]))\n'
                         'if sys.argv[4:5]==["summary"] and os.environ.get("FIXTURE_BAD_SUMMARY"):print("{");sys.exit(0)\n'
                         'count=int(os.environ.get("FIXTURE_PASSED_TESTS", "1"))\n'
                         'if sys.argv[4:5] == ["tests"]:\n print(json.dumps({"testNodes":[{"nodeType":"Unit test bundle","name":"SpiraTests","children":[{"nodeType":"Test Case","nodeIdentifier":"FixtureTests/test"+str(i)+"()","result":"Passed","durationInSeconds":0.01} for i in range(count)]}]}))\n'
                         'else:print(json.dumps(dict(result="Passed", passedTests=count, failedTests=0, skippedTests=0, totalTestCount=count)))\n')
        xcrun.chmod(0o755)

    def run_script(self,name,*args):
        return subprocess.run(['bash',str(self.repo/name),*args],env=self.env,text=True,capture_output=True)

    def calls(self):return [json.loads(s) for s in self.marker.read_text().splitlines()]

    def test_bare_check_runs_edit_without_product_compilers(self):
        recorder = self.repo/'Tools/Development/record_check.py'
        recorder.write_text('import json\nfrom pathlib import Path\n'
                            + f'with open({str(self.marker)!r}, "a") as output:output.write(json.dumps(["edit"])+"\\n")\n')
        manifest_path = self.repo/'devkit-project.json'
        manifest = json.loads(manifest_path.read_text())
        manifest['operations']['check.edit'] = {
            'argv': ['python3', str(recorder)], 'effect': 'read', 'inputs': []}
        manifest_path.write_text(json.dumps(manifest))
        for args in [('check',), ('check', 'edit')]:
            result = self.run_script('dev', *args)
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls(), [['edit'], ['edit']])

    def test_named_test_and_build_operations_have_distinct_effects(self):
        result = self.run_script('dev', 'check', 'test-sdk')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls()[0][:2], ['swift', 'test'])
        self.marker.unlink()
        result = self.run_script('dev', 'build', 'mac')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls()[0][0], 'core')
        self.assertEqual(self.calls()[-1][0], 'xcodebuild')
        self.assertEqual(self.calls()[-1][-1], 'build')

    def test_sdk_aggregate_leaves_contracts_and_public_export_to_their_owners(self):
        standalone = self.run_script('Tools/Development/test_sdk.sh')
        self.assertEqual(standalone.returncode, 0, standalone.stderr)
        self.assertNotIn('--skip', self.calls()[0])
        self.marker.unlink()
        aggregate = self.run_script('Tools/Development/test_sdk.sh', '--io-only')
        self.assertEqual(aggregate.returncode, 0, aggregate.stderr)
        argv = self.calls()[0]
        self.assertEqual(argv[argv.index('--skip') + 1], 'SpiraExtensionKitTests|PublicAuthorSDKTests')

    def test_retired_commands_are_rejected_before_execution(self):
        for name in ['ui', 'mac', 'logic', 'sdk', 'native', 'release-validation', 'licensing', 'core']:
            with self.subTest(name=name):
                result = self.run_script('dev', 'check', name)
                self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.marker.exists())

    def test_mac_build_preserves_scheme_and_signing(self):
        result=self.run_script('Tools/Development/build_mac.sh')
        self.assertEqual(result.returncode,0,result.stderr)
        calls=self.calls()
        self.assertEqual(calls[0][0], 'core')
        self.assertEqual(calls[0][-1], str(self.repo/'data/apple/spira/sdk/DerivedData/core-boundary'))
        args=calls[-1]
        self.assertEqual(args[args.index('-scheme')+1],'Spira')
        self.assertEqual(args[args.index('-derivedDataPath')+1],str(self.repo/'data/apple/spira/mac/DerivedData'))
        self.assertFalse(any('CODE_SIGN' in arg for arg in args))
        self.assertEqual(args[-1],'build')

    def test_sdk_test_uses_shared_scratch(self):
        result=self.run_script('Tools/Development/test_sdk.sh');self.assertEqual(result.returncode,0,result.stderr)
        args=self.calls()[0]
        self.assertEqual(args[:2],['swift','test'])
        self.assertEqual(args[args.index('--scratch-path')+1],str(self.repo/'data/apple/spira/sdk/DerivedData'))

    def test_native_suite_cleans_unique_results_and_preserves_signing(self):
        for _ in range(2):
            result = self.run_script('Tools/Development/test_native.sh')
            self.assertEqual(result.returncode, 0, result.stderr)
        calls = [args for args in self.calls() if args[-1] in ('build-for-testing', 'test-without-building')]
        self.assertEqual(len(calls), 4)
        reports = []
        for args in calls:
            self.assertIn('-only-testing:SpiraTests', args)
            self.assertIn('-skip-testing:SpiraTests/FixtureProbeTests', args)
            self.assertIn('-skip-testing:SpiraTests/ProfileStoreDiagnosticsTests', args)
            self.assertFalse(any('CODE_SIGN' in arg for arg in args))
            self.assertEqual(args[args.index('-derivedDataPath')+1], str(self.repo/'data/apple/spira/mac/DerivedData'))
            reports.append(Path(args[args.index('-resultBundlePath')+1]).parent)
        self.assertNotEqual(reports[0], reports[2])
        for report in reports:
            self.assertFalse(report.exists())
        self.assertFalse((self.repo/'.build/native-tests').exists())

    def native_report(self):
        return json.loads(max((self.repo/'.build/check-results').glob('*/result.json'),key=lambda p:p.stat().st_mtime_ns).read_text())

    def test_native_check_keeps_compact_results_after_raw_cleanup(self):
        result = self.run_script('dev', 'check', 'test-native')
        self.assertEqual(result.returncode, 0, result.stderr)
        record = self.native_report()
        self.assertEqual(record['nativeResults'], dict(disposition='deleted', path=None))
        self.assertEqual(record['native'][0]['inventory']['status'], 'passed')
        self.assertEqual(len(record['native'][0]['phases']), 2)
        self.assertEqual(record['artifacts'], [])
        self.assertFalse((self.repo/'.build/native-tests').exists())
        self.assertEqual(list((self.repo.parent/'devkit-operations').glob('*/run-*')), [])

    def test_handoff_consumes_compact_native_result_before_cleanup(self):
        result = self.run_script('dev', 'check', 'handoff', '--path', 'SpiraTests/Core/FixtureTests.swift')
        self.assertEqual(result.returncode, 0, result.stderr)
        record = json.loads(next((self.repo/'.build/validation').glob('*/result.json')).read_text())
        self.assertEqual(record['status'], 'passed')
        self.assertEqual(record['results'][0]['nativeResults']['disposition'], 'deleted')
        self.assertEqual(record['results'][0]['native'][0]['inventory']['status'], 'passed')
        self.assertFalse((self.repo/'.build/native-tests').exists())

    def test_native_compile_failure_keeps_partial_raw_and_phase_measurements(self):
        self.env['FIXTURE_COMPILE_MODE'] = 'fail'
        result = self.run_script('dev', 'check', 'test-native')
        self.assertNotEqual(result.returncode, 0)
        record = self.native_report()
        self.assertEqual(record['status'], 'failed')
        self.assertEqual(record['nativeResults']['disposition'], 'temporary')
        self.assertTrue(Path(record['nativeResults']['path']).is_dir())
        self.assertEqual(record['native'][0]['phases'][0]['status'], 'failed')
        self.assertFalse(any(call[-1] == 'test-without-building' for call in self.calls()))

    def test_explicit_save_and_save_failure_preserve_required_evidence(self):
        destination = self.repo.parent/'saved-native'
        self.env['DEVKIT_SAVE_RESULTS'] = str(destination)
        result = self.run_script('dev', 'check', 'test-native')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.native_report()['nativeResults'], dict(disposition='saved', path=str(destination)))
        self.assertTrue(next(destination.glob('native-*/inventory.json')).is_file())
        # Reusing a destination must fail without overwriting the original or losing TMP.
        before = next(destination.glob('native-*/inventory.json')).read_bytes()
        result = self.run_script('dev', 'check', 'test-native')
        self.assertNotEqual(result.returncode, 0)
        records = [json.loads(p.read_text()) for p in (self.repo/'.build/check-results').glob('*/result.json')]
        failed = next(r for r in records if r['status'] == 'failed')
        self.assertEqual(failed['failureCategory'], 'result-storage')
        self.assertTrue(Path(failed['nativeResults']['path']).exists())
        self.assertEqual(next(destination.glob('native-*/inventory.json')).read_bytes(), before)

    def test_failed_save_survives_expiry_and_recovers_without_reexecution(self):
        from native_results import workspace_runtime
        destination = self.repo.parent/'existing-native'
        destination.mkdir()
        (destination/'keep').write_text('original destination')
        self.env['DEVKIT_SAVE_RESULTS'] = str(destination)
        result = self.run_script('dev', 'check', 'test-native')
        self.assertNotEqual(result.returncode, 0)
        record = self.native_report()
        workspace = Path(record['nativeResults']['path'])
        before = self.calls()
        runtime = workspace_runtime()
        recovered = self.repo.parent/'recovered-native'
        with patch.object(runtime.tempfile, 'tempdir', str(self.repo.parent)):
            self.assertEqual(runtime.sweep(self.repo, now=time.time()+3*86400), [])
            receipt = runtime.resume(self.repo, workspace, destination=recovered, release=['recovery', 'custody'])
        self.assertEqual(receipt['remaining'], [])
        self.assertEqual(self.calls(), before)
        self.assertTrue(next(recovered.glob('native-*/inventory.json')).is_file())
        self.assertEqual((destination/'keep').read_text(), 'original destination')
        self.assertEqual(self.native_report()['status'], 'failed')

    def test_facade_cancellation_finalizes_owned_xcode_and_temporary_results(self):
        self.env['FIXTURE_COMPILE_MODE'] = 'sleep'
        for command in [('check', 'test-native'), ('check', 'handoff', '--path', 'SpiraTests/Core/FixtureTests.swift')]:
            with self.subTest(command=command), tempfile.TemporaryFile() as output:
                (self.repo/'xcode-ready').unlink(missing_ok=True)
                (self.repo/'xcode-cancelled').unlink(missing_ok=True)
                process = subprocess.Popen(['bash', str(self.repo/'dev'), *command],
                                           env=self.env, stdout=output, stderr=subprocess.STDOUT)
                try:
                    deadline = time.monotonic() + 15
                    while not (self.repo/'xcode-ready').exists() and time.monotonic() < deadline: time.sleep(0.05)
                    self.assertTrue((self.repo/'xcode-ready').exists())
                    process.terminate()
                    self.assertNotEqual(process.wait(timeout=20), 0)
                    record = self.native_report()
                    self.assertEqual(record['status'], 'failed')
                    self.assertEqual(record['failureCategory'], 'interrupted')
                    workspace = Path(record['nativeResults']['path'])
                    self.assertEqual(json.loads((workspace/'.workspace.json').read_text())['status'], 'cancelled')
                    self.assertTrue((self.repo/'xcode-cancelled').exists())
                    if 'handoff' in command:
                        validation = json.loads(next((self.repo/'.build/validation').glob('*/result.json')).read_text())
                        self.assertEqual(validation['status'], 'failed')
                        self.assertEqual(validation['failedNode'], 'apple.tests')
                finally:
                    if process.poll() is None: process.kill();process.wait()

    def test_cancelled_save_waits_for_unresponsive_compiler_and_final_phase(self):
        self.env['FIXTURE_COMPILE_MODE'] = 'ignore-term'
        for index, command in enumerate((('check', 'test-native'),
                ('check', 'handoff', '--path', 'SpiraTests/Core/FixtureTests.swift'))):
            destination = self.repo.parent/f'saved-cancellation-{index}'
            self.env['DEVKIT_SAVE_RESULTS'] = str(destination)
            (self.repo/'xcode-ready').unlink(missing_ok=True)
            owned = {}
            with self.subTest(command=command), tempfile.TemporaryFile() as output:
                process = subprocess.Popen(['bash', str(self.repo/'dev'), *command], env=self.env,
                    stdout=output, stderr=subprocess.STDOUT, start_new_session=True)
                try:
                    deadline = time.monotonic() + 15
                    while not (self.repo/'xcode-ready').exists() and time.monotonic() < deadline: time.sleep(0.02)
                    self.assertTrue((self.repo/'xcode-ready').exists())
                    rows = self.process_table()
                    children = {process.pid}
                    while True:
                        expanded = children | {pid for pid, row in rows.items() if row[0] in children}
                        if children == expanded: break
                        children = expanded
                    owned = {pid:rows[pid] for pid in children if pid in rows}
                    process.terminate()
                    self.assertNotEqual(process.wait(timeout=20), 0)
                    live = self.process_table()
                    self.assertEqual([pid for pid in owned if pid in live and not live[pid][2].startswith('Z')], [])
                    record = self.native_report()
                    self.assertEqual(record['failureCategory'], 'interrupted')
                    self.assertEqual(record['nativeCleanup'], 'completed')
                    self.assertEqual(record['nativeResults']['disposition'], 'saved')
                    phases = json.loads(next(destination.glob('native-*/phases.json')).read_text())
                    self.assertEqual(phases[-1]['status'], 'failed')
                    self.assertEqual(record['native'][0]['phases'],
                                     [{k:v for k,v in p.items() if k != 'command'} for p in phases])
                    completion = json.loads(next(destination.glob('native-*/native-status.json')).read_text())
                    self.assertEqual(completion['cleanupStatus'], 'completed')
                    self.assertEqual(completion['status'], 'cancelled')
                finally:
                    remaining = self.process_table()
                    for group in {row[1] for pid,row in owned.items() if pid in remaining
                                  and remaining[pid][1] == row[1] and not remaining[pid][2].startswith('Z')}:
                        if group != os.getpgrp():
                            try: os.killpg(group, signal.SIGKILL)
                            except ProcessLookupError: pass
                    if process.poll() is None: process.kill(); process.wait()

    @staticmethod
    def process_table():
        rows = subprocess.check_output(['ps', '-axo', 'pid=,ppid=,pgid=,stat='], text=True)
        return {int(pid):(int(parent),int(group),status) for pid,parent,group,status in
                (row.split() for row in rows.splitlines())}

    def test_phase_timeouts_reach_outer_result_and_governance_trends(self):
        from governance_trends import summarize
        for phase, action in [('compile', 'build-for-testing'), ('execution', 'test-without-building')]:
            with self.subTest(phase=phase):
                self.env['FIXTURE_SLEEP_ACTION'] = action
                path = self.repo/'devkit-project.json'
                manifest = json.loads(path.read_text())
                manifest['testGovernance']['controls']['timeouts'].update(compile=0.15 if phase=='compile' else 1200, execution=0.15)
                path.write_text(json.dumps(manifest))
                result = self.run_script('dev', 'check', 'test-native')
                self.assertNotEqual(result.returncode, 0)
                record = self.native_report()
                self.assertEqual(record['failureCategory'], 'timeout')
                self.assertTrue(record['timedOut'])
                self.assertEqual(record['native'][0]['phases'][-1]['phase'], phase)
                self.assertTrue(record['native'][0]['phases'][-1]['timedOut'])
                self.assertEqual(record['nativeResults']['disposition'], 'temporary')
        self.assertEqual(sum(group['timeouts'] for group in summarize(self.repo)['operations']), 2)

    def test_malformed_summary_keeps_selection_phases_and_original_error(self):
        self.env['FIXTURE_BAD_SUMMARY'] = '1'
        result = self.run_script('dev', 'check', 'test-native')
        self.assertNotEqual(result.returncode, 0)
        record = self.native_report()
        self.assertEqual(record['failureCategory'], 'native-evidence')
        entry = record['native'][0]
        self.assertEqual(entry['selection']['classes'], ['FixtureTests'])
        self.assertEqual(len(entry['phases']), 2)
        self.assertEqual(entry['evidenceErrors'][0]['file'], 'summary.json')
        self.assertNotIn('summary', entry)
        self.assertEqual(record['nativeResults']['disposition'], 'temporary')
        raw = Path(record['nativeResults']['path'])
        self.assertEqual(next(raw.glob('native-*/summary.json')).read_text().strip(), '{')

    def test_empty_native_success_is_rejected(self):
        self.env['FIXTURE_PASSED_TESTS'] = '0'
        result = self.run_script('Tools/Development/test_native.sh')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Native selection mismatch', result.stderr)

    def test_product_cli_preserves_args_and_same_sdk_scratch(self):
        result=self.run_script('Tools/Extensions/spira','extension','validate','package.json')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('extension validate package.json',result.stdout)
        for args in self.calls():
            self.assertEqual(args[args.index('--scratch-path')+1],str(self.repo/'data/apple/spira/sdk/DerivedData'))

    def test_missing_mount_stops_before_compiler(self):
        (self.home/'hosts/default.json').write_text(json.dumps({'schemaVersion':1,'dataRoot':str(self.repo/'data'),'requiredMount':'/missing-volume'}))
        result=self.run_script('Tools/Development/build_mac.sh')
        self.assertNotEqual(result.returncode,0)
        self.assertIn('local fallback forbidden',result.stderr)
        self.assertFalse(self.marker.exists())

    def test_missing_runtime_never_fetches_during_build(self):
        shutil.rmtree(self.home/'runtimes')
        result=self.run_script('Tools/Development/build_mac.sh')
        self.assertNotEqual(result.returncode,0)
        self.assertIn('runtime missing',result.stderr)
        self.assertFalse(self.marker.exists())


if __name__=='__main__':unittest.main()
