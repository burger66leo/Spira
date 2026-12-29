"""Serialize the existing Preview compiler/render graph with the portable cache lock."""
import importlib.util
import os
from pathlib import Path
import signal
import sys

ROOT = Path(__file__).resolve().parents[2]
def preview_cache():
    return Path(load_adapter(ROOT/'Tools/Development/runtime.py', 'spira_preview_storage').project_paths(ROOT)['profiles']['preview']['path'])


def load_adapter(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def cache_lock(path):
    return load_adapter(ROOT / 'Tools/Development/runtime.py', 'spira_preview_storage').cache_lock(path)


def visual_module(name):
    adapter = load_adapter(ROOT / 'Tools/Development/session_runtime.py', 'spira_preview_visual')
    return adapter.load_module(name)


def execute(command):
    cache = preview_cache()
    with cache_lock(cache):
        session = visual_module('execution_session.py')
        results = visual_module('operation_lifecycle.py')
        environment = dict(os.environ, SPIRA_PREVIEW_CACHE=str(cache), SPIRA_PREVIEW_SDK=str(cache/'sdk'))
        with results.ResultWorkspace(ROOT, environment) as workspace:
            log = workspace.directory('preview-owner')/'native.log'
            print('Preview owner log: ' + str(log), flush=True)
            error = None
            try:
                session.run_producer(command, ROOT, workspace.environment, log, 1800)
            except BaseException as caught:
                error = caught
                raise
            finally:
                envelope = ROOT/'.build/ui-capture-results'/workspace.path.name/'preview-owner.json' if workspace.owner else None
                session.finalize_workspace(workspace, envelope, error=error,
                    details=dict(error=str(error) if error else None))



if __name__ == '__main__':
    def interrupted(*_):
        raise KeyboardInterrupt('Preview owner interrupted')
    signal.signal(signal.SIGTERM, interrupted)
    try:
        execute(sys.argv[1:])
    except KeyboardInterrupt:
        raise SystemExit(130)
