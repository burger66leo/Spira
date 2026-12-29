import contextlib
import importlib.util
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch
import owner


class PreviewOwnerTests(unittest.TestCase):
    def test_both_workers_contend_on_the_actual_shared_sdk_cache(self):
        storage = owner.load_adapter(owner.ROOT/'Tools/Development/runtime.py','preview_storage_test')
        core = storage.load_core()
        with tempfile.TemporaryDirectory() as directory:
            home=Path(directory).resolve(); cache=home/'preview-sdk';cache.mkdir()
            # Both public shell graphs use this exact owner, so exercise the real
            # portable protocol rather than a second test-only lock mechanism.
            with patch.dict(os.environ, {'DEVKIT_HOME':str(home)}), patch.object(owner,'preview_cache',return_value=cache), \
                 patch.object(owner,'cache_lock',side_effect=core.cache_lock), \
                 patch.object(owner,'visual_module') as visual:
                with core.cache_lock(cache):
                    for command in [['zsh','settings-worker'],['zsh','ring-worker']]:
                        with self.assertRaisesRegex(ValueError,'BUILD_BUSY'):
                            owner.execute(command)
                visual.assert_not_called()

    def test_compiler_guard_outlives_worker_cleanup_on_failure(self):
        events=[]
        @contextlib.contextmanager
        def guard(path):
            events.append('locked')
            try:yield 1
            finally:events.append('unlocked')
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory).resolve()
            workspace=SimpleNamespace(owner=False,environment={},directory=lambda _:root,finish=Mock())
            def run(*_):
                events.extend(['worker-failed','worker-drained'])
                raise RuntimeError('compiler failed')
            modules={'operation_lifecycle.py':SimpleNamespace(ResultWorkspace=lambda *_:contextlib.nullcontext(workspace)),
                     'execution_session.py':SimpleNamespace(run_producer=run,finalize_workspace=lambda *args,**kwargs:None)}
            with patch.object(owner,'preview_cache',return_value=root),patch.object(owner,'cache_lock',guard),patch.object(owner,'visual_module',side_effect=modules.__getitem__):
                with self.assertRaisesRegex(RuntimeError,'compiler failed'):owner.execute(['compiler'])
            self.assertEqual(events,['locked','worker-failed','worker-drained','unlocked'])
            workspace.finish.assert_not_called()

    def test_shared_finalizer_retires_success_and_holds_failed_explicit_save(self):
        shared=owner.visual_module('execution_session.py')
        lifecycle=owner.visual_module('operation_lifecycle.py')
        for fail_save in (False,True):
            with self.subTest(fail_save=fail_save),tempfile.TemporaryDirectory() as directory:
                root=Path(directory).resolve();observed=[]
                def workspace(project,environment):
                    work=lifecycle.ResultWorkspace(project,environment);observed.append(work);return work
                modules={'operation_lifecycle.py':SimpleNamespace(ResultWorkspace=workspace),'execution_session.py':shared}
                environment=dict(os.environ,DEVKIT_HOME=str(root/'host'))
                for name in ('DEVKIT_OPERATION_WORKSPACE','DEVKIT_OPERATION_TOKEN','DEVKIT_SAVE_RESULTS'):
                    environment.pop(name,None)
                if fail_save:environment['DEVKIT_SAVE_RESULTS']=str(root)  # Existing destination must never be overwritten.
                with patch.dict(os.environ,environment,clear=True),patch.object(lifecycle.tempfile,'gettempdir',return_value=str(root)), \
                     patch.object(owner,'ROOT',root), \
                     patch.object(owner,'preview_cache',return_value=root/'cache'), \
                     patch.object(owner,'cache_lock',return_value=contextlib.nullcontext()), \
                     patch.object(owner,'visual_module',side_effect=modules.__getitem__):
                    command=['/usr/bin/true']
                    if fail_save:
                        with self.assertRaises(FileExistsError):owner.execute(command)
                    else:owner.execute(command)
                work=observed[0]
                self.assertEqual(work.path.exists(),fail_save)
                envelope=root/'.build/ui-capture-results'/work.path.name/'preview-owner.json'
                import json
                self.assertEqual(json.loads(envelope.read_text())['status'],'passed')
                if fail_save:self.assertTrue(any(output['holds'] for output in work.record['outputs']))
