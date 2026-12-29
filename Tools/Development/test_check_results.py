"""Exercise retained evidence with real tiny subprocesses, without product effects."""
import contextlib
import io
import json
import os
import time
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from check_results import execute, test_count, signal_group, live_group


class CheckResultTests(unittest.TestCase):
    def test_reaped_group_needs_no_system_process_scan(self):
        with patch('check_results.os.killpg', side_effect=ProcessLookupError) as probe, \
                patch('check_results.subprocess.check_output') as snapshot:
            self.assertEqual(live_group(71), [])
            probe.assert_called_once_with(71, 0)
            snapshot.assert_not_called()

    def test_denied_cleanup_signal_requires_fresh_proof_of_no_live_members(self):
        for rows in ('', '71 72 Z\n', '99 72 S\n'):
            with self.subTest(rows=rows), patch('check_results.os.killpg', side_effect=PermissionError), \
                    patch('check_results.subprocess.check_output', return_value=rows) as snapshot:
                signal_group(71, 9)
                snapshot.assert_called_once()
        with patch('check_results.os.killpg', side_effect=PermissionError), \
                patch('check_results.subprocess.check_output', return_value='71 72 S\n'), \
                self.assertRaises(PermissionError):
            signal_group(71, 9)

    def run_check(self, root, kind, source, timeout=None):
        with contextlib.redirect_stdout(io.StringIO()):
            return execute('fixture', kind, 'unit', 'host', [sys.executable, '-c', source], root,
                           selection={'paths': ['fixture.py']}, timeout=timeout)

    def report(self, root):
        return json.loads(next((root / '.build/check-results').glob('*/result.json')).read_text())

    def test_common_result_retains_selection_logs_and_positive_execution(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            result = self.run_check(root, 'test', 'print("Ran 3 tests in 0.001s")')
            self.assertEqual(result['executedTests'], 3)
            self.assertEqual(result['status'], 'passed')
            self.assertEqual(result['selection']['paths'], ['fixture.py'])
            self.assertTrue(Path(result['log']).is_file())
            self.assertIsInstance(result['durationSeconds'], float)
            self.assertEqual(self.report(root), result)

    def test_empty_or_missing_execution_is_failed_with_evidence(self):
        for output in ['Ran 0 tests in 0.001s', 'BUILD SUCCEEDED']:
            with self.subTest(output=output), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                with self.assertRaisesRegex(ValueError, 'empty'):
                    self.run_check(root, 'test', f'print({output!r})')
                self.assertEqual(self.report(root)['status'], 'failed')
                self.assertNotEqual(self.report(root)['exitCode'], 0)

    def test_nonzero_exit_cannot_become_pass_and_logs_survive(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_check(root, 'test', 'print("Ran 3 tests in 0.001s"); raise SystemExit(2)')
            result = self.report(root)
            self.assertEqual(result['exitCode'], 2)
            self.assertEqual(result['status'], 'failed')
            self.assertIn('Ran 3', Path(result['log']).read_text())

    def test_compile_and_static_success_do_not_claim_executed_tests(self):
        for kind in ['compile', 'static', 'diagnostic']:
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as folder:
                result = self.run_check(Path(folder), kind, 'print("BUILD SUCCEEDED")')
                self.assertIsNone(result['executedTests'])
                self.assertEqual(result['kind'], kind)

    def test_last_suite_total_wins_over_nested_fixture_output(self):
        self.assertEqual(test_count('Native tests: 2 passed\nRan 38 tests in 1s'), 38)
        self.assertEqual(test_count('Executed 2 tests, with 0 failures\nExecuted 70 tests, with 0 failures'), 70)
        self.assertIsNone(test_count('BUILD SUCCEEDED'))

    def test_swiftpm_sums_separate_test_products_without_nested_totals(self):
        output = "Test Suite 'HostTests.xctest' passed at now.\n Executed 4 tests, with 0 failures\nTest Suite 'Selected tests' passed.\n Executed 4 tests, with 0 failures\nTest Suite 'IOTests.xctest' passed at now.\n Executed 58 tests, with 0 failures\nTest Suite 'Selected tests' passed.\n Executed 58 tests, with 0 failures"
        self.assertEqual(test_count(output), 62)
        self.assertEqual(test_count(output+'\nNative tests: 70 passed'), 70)
        with self.assertRaisesRegex(ValueError, 'Repeated test products'):
            test_count(output+output)

    def test_multiple_swiftpm_bundle_totals_are_combined_without_nested_duplicates(self):
        output = ("Test Suite 'Small' passed\nExecuted 3 tests, with 0 failures\n"
                  "Test Suite 'All tests' passed at 12:00.\nExecuted 79 tests, with 0 failures\n"
                  "Test Suite 'All tests' passed at 12:01.\nExecuted 8 tests, with 0 failures\n")
        self.assertEqual(test_count(output), 87)
        self.assertEqual(test_count(output + 'Native tests: 86 passed\n'), 86)

    def test_node_tap_counts_only_passed_cases_and_rejects_empty_execution(self):
        self.assertEqual(test_count('TAP version 13\n1..12\n# tests 12\n# pass 12\n# fail 0\n'), 12)
        self.assertEqual(test_count('# tests 12\n# pass 10\n# skipped 2\n'), 10)
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            with self.assertRaisesRegex(ValueError, 'empty'):
                self.run_check(root, 'test', 'print("TAP version 13\\n1..0\\n# tests 0\\n# pass 0")')
            self.assertEqual(self.report(root)['status'], 'failed')

    def test_nested_operation_uses_the_enclosing_result_and_log(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            command = [sys.executable, str(Path(__file__).with_name('check_results.py')),
                       '--operation', 'nested', '--kind', 'test', '--layer', 'unit',
                       '--platform', 'host', '--', sys.executable, '-c',
                       'print("Ran 2 tests in 0.001s")']
            with contextlib.redirect_stdout(io.StringIO()):
                result = execute('outer', 'test', 'unit', 'host', command, root)
            self.assertEqual(result['executedTests'], 2)
            self.assertNotIn('Check evidence:', Path(result['log']).read_text())

    def test_timeout_kills_owned_group_and_retains_partial_output(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            with self.assertRaises(subprocess.TimeoutExpired):
                self.run_check(root,'test','import time; print("started",flush=True); time.sleep(30)',timeout=0.2)
            result=self.report(root)
            self.assertTrue(result['timedOut'])
            self.assertEqual(result['failureCategory'],'timeout')
            self.assertIn('started',Path(result['log']).read_text())

    def test_live_child_and_unexpected_skips_cannot_report_success(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            source='import subprocess,sys; subprocess.Popen([sys.executable,"-c","import time; time.sleep(30)"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); print("Ran 1 test in 0.01s")'
            with self.assertRaisesRegex(ValueError,'live processes'):
                self.run_check(root,'test',source)
            self.assertEqual(self.report(root)['status'],'failed')
        for output in ['Ran 2 tests in 0.01s\nOK (skipped=1)', '# tests 2\n# pass 1\n# skipped 1']:
            with tempfile.TemporaryDirectory() as folder, self.assertRaisesRegex(ValueError,'Unexpected skipped'):
                self.run_check(Path(folder),'test',f'print({output!r})')

    def test_native_projection_excludes_parent_or_compensation_siblings(self):
        from native_results import compact_results
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name, owner in [('native-parent', 'parent.json'), ('native-child', 'child.json')]:
                report = root/name; report.mkdir()
                (report/'selection.json').write_text(json.dumps(dict(checkReport=owner,classes=[name])))
                (report/'inventory.json').write_text(json.dumps(dict(status='passed',cases=[])))
                (report/'phases.json').write_text(json.dumps([dict(phase='compile',command=['temporary/path'])]))
            values = compact_results(root, 'child.json')
            self.assertEqual([r['runID'] for r in values], ['native-child'])
            self.assertNotIn('checkReport', values[0]['selection'])
            self.assertNotIn('command', values[0]['phases'][0])

    def test_projection_write_failure_preserves_raw_results(self):
        import check_results
        import os
        with tempfile.TemporaryDirectory() as folder, patch.object(tempfile, 'tempdir', folder):
            root = Path(folder).resolve()
            producer = "import os,json;from pathlib import Path;r=Path(os.environ['DEVKIT_OPERATION_WORKSPACE'])/'native-fixture';r.mkdir();(r/'selection.json').write_text(json.dumps(dict(checkReport=os.environ['SPIRA_CHECK_PARENT_REPORT'])));(r/'inventory.json').write_text(json.dumps(dict(status='passed',cases=[])));(r/'raw').write_text('original');print('Native tests: 1 passed, 0 skipped')"
            persist = check_results.write_result
            def write(destination, result):
                if result.get('nativeResults', {}).get('disposition') == 'pending':
                    raise OSError('projection disk full')
                persist(destination, result)
            with patch.object(check_results, 'write_result', side_effect=write), \
                    contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(OSError, 'projection disk full'):
                execute('native-fixture', 'test', 'unit', 'host', [sys.executable, '-c', producer], root, native_results=True)
            result = self.report(root)
            self.assertEqual(result['status'], 'failed')
            self.assertEqual(result['failureCategory'], 'result-storage')
            self.assertEqual((Path(result['nativeResults']['path'])/'native-fixture/raw').read_text(), 'original')

    @staticmethod
    def native_fixture(cleanup='completed'):
        return ("import os,json;from pathlib import Path;"
            "r=Path(os.environ['DEVKIT_OPERATION_WORKSPACE'])/'native-fixture';r.mkdir();"
            "(r/'selection.json').write_text(json.dumps(dict(checkReport=os.environ['SPIRA_CHECK_PARENT_REPORT'])));"
            "(r/'inventory.json').write_text(json.dumps(dict(status='passed',cases=[])));"
            f"(r/'native-status.json').write_text(json.dumps(dict(cleanupStatus={cleanup!r},checkReport=os.environ['SPIRA_CHECK_PARENT_REPORT'])));"
            "(r/'raw').write_text('original');print('Native tests: 1 passed, 0 skipped',flush=True)")

    def test_unconfirmed_cleanup_blocks_save_and_expiry_collection(self):
        from native_results import workspace_runtime
        with tempfile.TemporaryDirectory() as folder, patch.object(tempfile, 'tempdir', folder):
            root = Path(folder).resolve()
            destination = root/'saved'
            with patch.dict(os.environ, DEVKIT_SAVE_RESULTS=str(destination)), \
                    contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(ValueError, 'cleanup'):
                execute('native-fixture', 'test', 'unit', 'host',
                        [sys.executable, '-c', self.native_fixture('running')], root, native_results=True)
            result = self.report(root)
            self.assertEqual(result['status'], 'failed')
            self.assertEqual(result['nativeCleanup'], 'needsAttention')
            self.assertEqual(result['failureCategory'], 'cleanup-incomplete')
            self.assertFalse(destination.exists())
            workspace = Path(result['nativeResults']['path'])
            runtime = workspace_runtime()
            self.assertEqual(runtime.sweep(root, now=time.time()+3*86400), [])
            self.assertEqual((workspace/'native-fixture/raw').read_text(), 'original')

    def test_forced_native_timeout_does_not_trust_a_premature_completion_marker(self):
        import check_results
        with tempfile.TemporaryDirectory() as folder, patch.object(tempfile, 'tempdir', folder):
            root = Path(folder).resolve()
            destination = root/'saved'
            source = "import signal,time;signal.signal(signal.SIGTERM,signal.SIG_IGN);" + self.native_fixture() + ";time.sleep(30)"
            run_logged = check_results.run_logged
            def bounded(*args, **kwargs):
                kwargs['cancel_grace'] = 0.05
                return run_logged(*args, **kwargs)
            with patch.dict(os.environ, DEVKIT_SAVE_RESULTS=str(destination)), \
                    patch.object(check_results, 'run_logged', side_effect=bounded), \
                    contextlib.redirect_stdout(io.StringIO()), self.assertRaises(subprocess.TimeoutExpired):
                execute('native-fixture', 'test', 'unit', 'host', [sys.executable,'-c',source], root,
                        timeout=0.2, native_results=True)
            result = self.report(root)
            self.assertTrue(result['timedOut'])
            self.assertEqual(result['nativeCleanup'], 'needsAttention')
            self.assertFalse(destination.exists())
            self.assertEqual((Path(result['nativeResults']['path'])/'native-fixture/raw').read_text(), 'original')

    def test_malformed_fields_preserve_other_evidence_and_foreign_siblings_are_skipped(self):
        from native_results import compact_results
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            report = root/'native-owned'; report.mkdir()
            (report/'selection.json').write_text(json.dumps(dict(checkReport='mine',classes=['RuleTests'])))
            (report/'summary.json').write_text('{')
            (report/'phases.json').write_text(json.dumps([dict(status='failed',timedOut=True)]))
            foreign = root/'native-foreign';foreign.mkdir()
            (foreign/'selection.json').write_text(json.dumps(dict(checkReport='other')))
            (foreign/'summary.json').write_text('{')
            entry, = compact_results(root, 'mine')
            self.assertEqual(entry['selection']['classes'], ['RuleTests'])
            self.assertTrue(entry['phases'][0]['timedOut'])
            self.assertEqual(entry['evidenceErrors'][0]['file'], 'summary.json')
            self.assertNotIn('summary', entry)
            (report/'selection.json').write_text('{')
            (report/'native-status.json').write_text(json.dumps(dict(checkReport='mine',cleanupStatus='completed')))
            entry, = compact_results(root, 'mine')
            self.assertEqual(len(entry['evidenceErrors']), 2)
            self.assertTrue(entry['phases'][0]['timedOut'])

    def test_missing_executable_retains_failure(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(OSError):
                execute('missing', 'compile', 'compile', 'host', ['/no/such/compiler'], root)
            self.assertEqual(self.report(root)['status'], 'failed')


if __name__ == '__main__':
    unittest.main()
