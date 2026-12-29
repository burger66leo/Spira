"""Candidate orchestration must resume evidence without crossing publication boundaries."""
import contextlib
import io
import json
from unittest.mock import patch

from test_release import ReleaseFixture
import pipeline
from model import atomic_json, digest


class PipelineTests(ReleaseFixture):
    def plan(self, through='verify'):
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run', return_value=b'spira-r2\n'):
            return pipeline.inspect(self.root, self.store.candidate, through)

    def invoke(self, args):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            result = pipeline.main(['--candidate', self.store.candidate, *args], self.root)
        return result, output.getvalue()

    def complete(self, *steps):
        for step in steps:
            if step == 'build':
                p = self.store.path/'test.dmg'
                p.write_bytes(b'archive')
                self.state['artifact'] = {'file':p.name, 'size':p.stat().st_size, 'sha256':digest(p.read_bytes())}
            self.store.success(self.state, step)

    def test_plan_is_read_only_and_never_includes_publication(self):
        before = self.store.state_path.read_bytes()
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run', return_value=b'spira-r2\n'), patch('pipeline.release.main') as execute:
            result, output = self.invoke(['--through', 'upload-private'])
        self.assertEqual(result, 0)
        plan = json.loads(output)
        self.assertEqual(plan['nextStep'], 'check')
        self.assertFalse(plan['publicExposure'])
        self.assertEqual([r['step'] for r in plan['steps']], list(pipeline.STAGES['upload-private']))
        self.assertNotIn('public', [arg for row in plan['steps'] for arg in row['command']])
        self.assertEqual(before, self.store.state_path.read_bytes())
        execute.assert_not_called()

    def test_confirmation_required_before_any_execution(self):
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run', return_value=b'spira-r2\n'), patch('pipeline.release.main') as execute:
            result, output = self.invoke(['--execute'])
        self.assertEqual(result, 1)
        self.assertIn('--confirm', output)
        execute.assert_not_called()

    def test_local_build_needs_no_remote_confirmation(self):
        def execute(args, root):
            self.complete(args[0])
            return 0
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.release.main', side_effect=execute) as runner:
            result, _ = self.invoke(['--through', 'build', '--execute'])
        self.assertEqual(result, 0)
        self.assertEqual([c.args[0][0] for c in runner.call_args_list], ['check', 'build'])

    def test_artifact_pipeline_needs_only_apple_and_resumes_at_notarization(self):
        calls = []

        def execute(args, root):
            step = args[0]
            calls.append(step)
            if step == 'notarize':
                self.assertIn('--wait', args)
                if calls.count(step) == 1:
                    self.store.pending(self.state, step, {'submissionID':'retained-id'})
                    return 1
            if step == 'verify':
                self.store.success(self.state, step, {'files':{}})
            else:
                self.complete(step)
            return 0

        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run') as probe, patch(
                'pipeline.release.main', side_effect=execute):
            result, output = self.invoke(['--through', 'artifact'])
            self.assertEqual(result, 0)
            self.assertEqual([row['step'] for row in json.loads(output)['steps']],
                             ['check', 'build', 'notarize', 'verify'])
            self.assertEqual(self.invoke(['--through', 'artifact', '--execute'])[0], 1)
            self.assertEqual(calls, [])
            args = ['--through', 'artifact', '--execute', '--confirm']
            self.assertEqual(self.invoke(args)[0], 1)
            self.assertEqual(self.invoke(args)[0], 0)
            self.assertEqual(self.invoke(['--through', 'artifact', '--execute'])[0], 0)
            probe.assert_not_called()
        self.assertEqual(calls, ['check', 'build', 'notarize', 'notarize', 'verify'])

    def test_resume_skips_success_and_stops_on_first_failure(self):
        self.complete('check', 'reserve', 'build')
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.release.main', return_value=1) as runner:
            result, output = self.invoke(['--execute', '--confirm'])
        self.assertEqual(result, 1)
        self.assertIn('stopped at notarize', output)
        self.assertEqual(runner.call_count, 1)
        self.assertEqual(runner.call_args.args[0][0], 'notarize')

    def test_dirty_or_changed_source_never_executes(self):
        with patch('pipeline.source', return_value={**self.snap, 'dirty':True}), patch('pipeline.run', return_value=b'spira-r2\n'), patch('pipeline.release.main') as runner:
            result, output = self.invoke(['--execute', '--confirm'])
        self.assertEqual(result, 1)
        self.assertIn('Dirty checkout', output)
        runner.assert_not_called()

    def test_unknown_apple_submission_requires_reconciliation(self):
        self.complete('check', 'reserve', 'build')
        self.store.pending(self.state, 'notarize', {'submittedSHA256':'a'*64})
        plan = self.plan()
        self.assertIn('submission outcome unknown', ' '.join(plan['blockers']))
        self.store.pending(self.state, 'notarize', {'submissionID':'inspected-id', 'submittedSHA256':'a'*64})
        self.assertEqual(self.plan()['blockers'], [])

    def test_partial_build_does_not_automatically_rebuild(self):
        self.complete('check', 'reserve')
        self.store.pending(self.state, 'build')
        self.assertIn('Build incomplete', ' '.join(self.plan()['blockers']))
        plan = self.plan('artifact')
        self.assertEqual(plan['blockers'], [])
        self.assertEqual(plan['nextStep'], 'build')
        self.assertIn('--retry-build', plan['steps'][1]['command'])

    def test_configuration_drift_blocks_even_finished_pipeline(self):
        self.complete('check', 'build')
        path = self.root/'release/distribution/config.json'
        atomic_json(path, {**json.loads(path.read_text()), 'notaryProfile':'changed'})
        self.assertIn('configuration changed', ' '.join(self.plan('build')['blockers']))

    def test_verified_artifact_and_metadata_tamper_block_resume(self):
        p = self.store.path/'test.dmg'
        p.write_bytes(b'archive')
        self.state['artifact'] = {'file':p.name, 'size':p.stat().st_size, 'sha256':digest(p.read_bytes())}
        notes = self.store.path/'notes.html'
        notes.write_bytes(b'notes')
        self.complete('check', 'reserve', 'build', 'notarize')
        self.store.success(self.state, 'verify', {'files':{'notes.html':digest(b'notes')}})
        notes.write_bytes(b'tampered')
        self.assertIn('metadata missing or changed', ' '.join(self.plan()['blockers']))
        p.write_bytes(b'wrong')
        self.assertIn('Artifact missing or changed', ' '.join(self.plan()['blockers']))

    def test_frozen_candidate_private_upload_can_resume_after_head_advances(self):
        self.complete('check', 'reserve', 'build', 'notarize')
        self.store.success(self.state, 'verify', {'files':{}})
        with patch('pipeline.source', side_effect=AssertionError('Frozen upload must not require current HEAD')), patch('pipeline.run', return_value=b'spira-r2\n'):
            plan = pipeline.inspect(self.root, self.store.candidate, 'upload-private')
        self.assertEqual(plan['blockers'], [])
        self.assertEqual(plan['nextStep'], 'upload-private')

    def test_new_candidate_plan_does_not_create_retained_state(self):
        self.store.state_path.unlink()
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run', return_value=b'spira-r2\n'):
            plan = pipeline.inspect(self.root, self.store.candidate, 'verify')
        self.assertEqual(plan['blockers'], [])
        self.assertFalse(self.store.state_path.exists())

    def test_exploratory_candidate_cannot_enter_pipeline(self):
        self.state['promotable'] = False
        self.store.save(self.state)
        self.assertIn('Exploratory candidates', ' '.join(self.plan()['blockers']))

    def test_full_candidate_resume_uses_only_private_and_apple_steps(self):
        def execute(args, root):
            step = 'upload-private' if args[0] == 'upload' else args[0]
            self.complete(step)
            if step == 'verify':
                self.store.success(self.state, step, {'files':{}})
            return 0
        with patch('pipeline.source', return_value=self.snap), patch('pipeline.run', return_value=b'spira-r2\n'), patch('pipeline.release.main', side_effect=execute) as runner:
            result, _ = self.invoke(['--through', 'upload-private', '--execute', '--confirm'])
            self.assertEqual(result, 0)
            self.assertEqual(runner.call_count, 6)
            runner.reset_mock()
            result, _ = self.invoke(['--through', 'upload-private', '--execute'])
            self.assertEqual(result, 0)
            runner.assert_not_called()

    def test_source_change_between_steps_stops_before_build(self):
        def execute(args, root):
            self.complete(args[0])
            return 0
        with patch('pipeline.source', side_effect=[self.snap, self.snap, {**self.snap,'inputs':'c'*64}]), patch('pipeline.release.main', side_effect=execute) as runner:
            result, output = self.invoke(['--through', 'build', '--execute'])
        self.assertEqual(result, 1)
        self.assertIn('Source/toolchain changed', output)
        self.assertEqual(runner.call_count, 1)
