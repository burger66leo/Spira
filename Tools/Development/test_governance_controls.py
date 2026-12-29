"""Budgets, unknown skips, expired quarantine and source-changing retries fail visibly."""
import copy
from datetime import date
from pathlib import Path
import subprocess
import tempfile
import unittest

from governance import inventory, policy, ROOT
from governance_controls import check_cases, source_state, validate_controls


class GovernanceControlTests(unittest.TestCase):
    def controls(self):return copy.deepcopy(policy()['controls'])

    def test_case_budgets_and_undeclared_skips_fail(self):
        controls=self.controls()
        case=dict(id='FixtureTests/testRule()',result='Passed',lane='deterministic',durationSeconds=0.1)
        check_cases([case],controls)
        for changes in [dict(result='Skipped'),dict(result='Expected Failure'),dict(durationSeconds=None),dict(durationSeconds=float('nan')),dict(durationSeconds=10000)]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):check_cases([dict(case,**changes)],controls)
        check_cases([dict(case,result='Skipped')],controls,{case['id']})

    def test_quarantine_requires_owner_reason_future_expiry_and_compensation(self):
        controls=self.controls();entries=inventory();operations=__import__('json').loads((ROOT/'devkit-project.json').read_text())['operations']
        exception=dict(test='DialSelectionTests/testCancelStartsFiveClockwiseActions()',owner='gesture',responsible='maintainer',reason='fixture regression',expiresOn='2099-01-01',compensatingCheck='check.test-sdk')
        controls['quarantine']=[exception]
        validate_controls(controls,entries,operations,today=date(2026,10,20))
        for changes in [dict(owner='unknown'),dict(reason=''),dict(expiresOn='2026-10-19'),dict(compensatingCheck='check.docs'),dict(test='UnknownTests/testMissing()'),dict(test='DialSelectionTests/testMissing()'),dict(responsible='')]:
            spec=self.controls();spec['quarantine']=[dict(exception,**changes)]
            with self.subTest(changes=changes), self.assertRaises(ValueError):validate_controls(spec,entries,operations,today=date(2026,10,20))
        controls['quarantine']*=2
        with self.assertRaises(ValueError):validate_controls(controls,entries,operations)

    def test_missing_console_fails_only_for_declared_desktop_tests(self):
        from governance_controls import require_desktop
        from unittest.mock import patch,Mock
        require_desktop([dict(resources=dict(ui='none'))])
        with patch('os.stat',return_value=Mock(st_uid=-1)), self.assertRaisesRegex(ValueError,'console/GUI'):
            require_desktop([dict(resources=dict(ui='appkit'))])

    def test_compensation_is_fresh_and_cycles_fail_before_execution(self):
        from governance_controls import run_compensations
        from unittest.mock import patch,Mock
        import os,json
        controls=self.controls()
        controls['quarantine']=[dict(test='RuleTests/testRule()',compensatingCheck='check.test-sdk')]
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            with patch('governance_controls.subprocess.run',return_value=Mock(returncode=0)) as run:
                records=run_compensations(['RuleTests'],controls,root,root)
                self.assertEqual(records[0]['status'],'passed')
                self.assertNotIn('SPIRA_CHECK_PARENT_REPORT',run.call_args.kwargs['env'])
            with patch.dict(os.environ,SPIRA_QUARANTINE_CHAIN=json.dumps(['RuleTests/testRule()'])), \
                    patch('governance_controls.subprocess.run') as run, self.assertRaisesRegex(ValueError,'Cyclic'):
                run_compensations(['RuleTests'],controls,root,root)
            run.assert_not_called()

    def test_content_fingerprint_changes_on_untracked_edited_deleted_and_symlink_inputs(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            subprocess.run(['git','init','-q'],cwd=root,check=True)
            path=root/'source';path.write_text('before')
            subprocess.run(['git','add','.'],cwd=root,check=True)
            first=source_state(root)
            path.write_text('after');second=source_state(root);self.assertNotEqual(first,second)
            subprocess.run(['git','add','.'],cwd=root,check=True);self.assertEqual(second,source_state(root))
            (root/'new').write_text('new');self.assertNotEqual(second,source_state(root));(root/'new').unlink()
            path.unlink();self.assertNotEqual(first,source_state(root))
            path.symlink_to('/not/read/as/source');self.assertNotEqual(first,source_state(root))


if __name__=='__main__':unittest.main()
