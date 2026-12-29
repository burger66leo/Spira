"""Retained attempts preserve failed retries and do not relabel legacy evidence."""
import json
from pathlib import Path
import tempfile
import unittest

from governance_trends import summarize


class GovernanceTrendTests(unittest.TestCase):
    def test_retry_is_visible_and_owner_lane_totals_keep_failures_and_skips(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            for index,status in enumerate(['failed','passed']):
                path=root/f'.build/check-results/{index}/result.json';path.parent.mkdir(parents=True)
                path.write_text(json.dumps(dict(operation='fixture',sourceState='same source',startedAt=str(index),status=status,durationSeconds=1,executedTests=2,skippedTests=0,log=f'{index}.log')))
            native=root/'.build/native-tests/run/inventory.json';native.parent.mkdir(parents=True)
            native.write_text(json.dumps(dict(cases=[dict(id='RuleTests/test()',owner='gesture',lane='deterministic',durationSeconds=0.1,result='Passed'),dict(id='RuleTests/testOther()',owner='gesture',lane='deterministic',durationSeconds=0,result='Skipped')],status='passed')))
            result=summarize(root)
            self.assertEqual(result['operations'][0]['status'],'passed-after-failure')
            self.assertEqual(result['operations'][0]['failedAttempts'],1)
            self.assertEqual(result['operations'][0]['logs'],['0.log','1.log'])
            self.assertEqual(result['native'][0]['passed'],1);self.assertEqual(result['native'][0]['skipped'],1)
            # A later revision with different source remains a separate attempt group.
            path=root/'.build/check-results/2/result.json';path.parent.mkdir()
            value=json.loads((path.parent.parent/'1/result.json').read_text());value['sourceState']='fixed source';path.write_text(json.dumps(value))
            self.assertEqual(len(summarize(root)['operations']),2)

    def test_compact_native_projection_keeps_trends_after_raw_directory_is_gone(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            path = root/'.build/check-results/one/result.json'; path.parent.mkdir(parents=True)
            entry = dict(runID='native-one', selection=dict(tests=[dict(owner='gesture',lane='deterministic')]),
                         inventory=dict(status='passed', cases=[dict(id='Rule/test()',owner='gesture',
                             lane='deterministic',result='Passed',durationSeconds=0.2)]),
                         phases=[dict(phase='compile',status='passed',durationSeconds=1)])
            path.write_text(json.dumps(dict(operation='apple.tests',startedAt='now',status='passed',native=[entry])))
            value = summarize(root)
            self.assertEqual(value['native'][0]['selectedClasses'], 1)
            self.assertEqual(value['native'][0]['passed'], 1)
            self.assertEqual(value['native'][0]['durationSeconds'], 0.2)
            self.assertEqual(value['phases'][0]['phases'], entry['phases'])
            self.assertFalse((root/'.build/native-tests').exists())

    def test_undated_native_evidence_keeps_failure_without_claiming_retry_order(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for key, status in [('a', 'failed'), ('b', 'passed')]:
                path = root/'.build/check-results'/key/'result.json'
                path.parent.mkdir(parents=True)
                path.write_text(json.dumps(dict(operation='native-script', status=status,
                    native=[dict(runID=key, phases=[dict(status=status)])])))
            report = summarize(root)
            self.assertEqual(report['operations'], [])
            self.assertEqual([r['status'] for r in report['undated']], ['failed', 'passed'])
            self.assertEqual(len(report['phases']), 2)
            self.assertEqual(report['malformed'], [])

    def test_later_failure_is_not_reported_as_a_recovered_pass(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for index, status in enumerate(('passed', 'failed')):
                path = root/f'.build/check-results/{index}/result.json'
                path.parent.mkdir(parents=True)
                path.write_text(json.dumps(dict(operation='fixture', sourceState='same',
                    startedAt=str(index), status=status)))
            result = summarize(root)['operations'][0]
            self.assertEqual(result['status'], 'failed')
            self.assertEqual(result['failedAttempts'], 1)

    def test_malformed_evidence_is_visible_and_legacy_is_not_assigned_current_owners(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);path=root/'.build/native-tests/old/inventory.json';path.parent.mkdir(parents=True)
            path.write_text(json.dumps(dict(cases=[dict(id='Old/test()',result='Passed')])))
            self.assertEqual(summarize(root)['native'],[])
            path.write_text('{')
            self.assertEqual(summarize(root)['malformed'],[str(path)])


if __name__=='__main__':unittest.main()
