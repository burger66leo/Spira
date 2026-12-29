"""Phase failures retain measurements and cannot run stale tests after a failed build."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch
import json

from native_worker import execute_phases, run_xcode


class NativeWorkerTests(unittest.TestCase):
    def test_phases_are_sequential_and_use_distinct_result_bundles(self):
        with tempfile.TemporaryDirectory() as folder:
            spec=dict(report=folder,root=folder,command=['xcodebuild'],selection=['-only-testing:SpiraCoreTests/Fixture'],
                      timeouts=dict(compile=1200,execution=600))
            runner=Mock(return_value=Mock(returncode=0))
            phases=execute_phases(spec,runner,iter([0,2,3,7]).__next__)
            self.assertEqual([p['durationSeconds'] for p in phases],[2,4])
            self.assertEqual([c.args[0][-1] for c in runner.call_args_list],['build-for-testing','test-without-building'])
            self.assertNotEqual(runner.call_args_list[0].args[0],runner.call_args_list[1].args[0])
            self.assertEqual(json.loads((Path(folder)/'phases.json').read_text()),phases)

    def test_fresh_products_measure_warm_compile_without_repeating_tests(self):
        with tempfile.TemporaryDirectory() as folder:
            spec=dict(report=folder,root=folder,command=['xcodebuild'],selection=[],freshProducts=True,
                      cacheState='fresh-products',timeouts=dict(compile=1200,execution=600))
            runner=Mock(return_value=Mock(returncode=0))
            phases=execute_phases(spec,runner)
            self.assertEqual([p['phase'] for p in phases],['compile','compile-warm','execution'])
            self.assertEqual(sum(c.args[0][-1]=='test-without-building' for c in runner.call_args_list),1)

    def test_compile_failure_or_timeout_stops_execution_and_retains_failure(self):
        for effect in [Mock(returncode=65), subprocess.TimeoutExpired(['xcodebuild'],1200)]:
            with tempfile.TemporaryDirectory() as folder:
                spec=dict(report=folder,root=folder,command=['xcodebuild'],selection=[],timeouts=dict(compile=1200,execution=600))
                runner=Mock(side_effect=effect) if isinstance(effect,Exception) else Mock(return_value=effect)
                with self.assertRaises((subprocess.CalledProcessError,subprocess.TimeoutExpired)):
                    execute_phases(spec,runner)
                self.assertEqual(runner.call_count,1)
                phases=json.loads((Path(folder)/'phases.json').read_text())
                self.assertEqual(phases[0]['status'],'failed')
                self.assertGreaterEqual(phases[0]['durationSeconds'],0)

    def test_shared_compiler_completion_precedes_worker_receipt(self):
        with tempfile.TemporaryDirectory() as folder:
            spec=dict(report=folder,root=folder,command=['xcodebuild'],selection=[],timeouts=dict(compile=10,execution=10))
            compiler=Mock()
            compiler.run.return_value=Mock(returncode=0)
            with patch('compiler_runtime.load_compiler',return_value=compiler):
                execute_phases(spec,run_xcode)
            self.assertEqual(compiler.run.call_count,2)
            self.assertEqual([c.args[0][-1] for c in compiler.run.call_args_list],['build-for-testing','test-without-building'])
            self.assertEqual(json.loads((Path(folder)/'worker-status.json').read_text())['cleanupStatus'],'completed')

    def test_unverified_shared_compiler_cleanup_cannot_complete_worker(self):
        with tempfile.TemporaryDirectory() as folder:
            spec=dict(report=folder,root=folder,command=['xcodebuild'],selection=[],timeouts=dict(compile=10,execution=10))
            error=RuntimeError('Owned compiler did not exit')
            error.producer_cleanup={'status':'needsAttention'}
            compiler=Mock();compiler.run.side_effect=error
            with patch('compiler_runtime.load_compiler',return_value=compiler):
                with self.assertRaisesRegex(RuntimeError,'did not exit'):execute_phases(spec,run_xcode)
            self.assertEqual(json.loads((Path(folder)/'worker-status.json').read_text())['cleanupStatus'],'needsAttention')
            self.assertEqual(compiler.run.call_count,1)


if __name__ == '__main__':unittest.main()
