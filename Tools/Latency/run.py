"""Explicit latency diagnostic. Owns only its fixture, never production input or settings."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'Tools/Development'))
from core_boundary import sources
from report import summarize, render


def stop(process):
    if process and process.poll() is None:
        os.killpg(process.pid, signal.SIGTERM)
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--count', type=int, default=200)
    parser.add_argument('--desktop', action='store_true')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--leased', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not 1 <= args.count <= 2000:
        parser.error('count must be 1...2000')
    if args.desktop and not args.leased:
        log = ROOT / '.build/latency-sessions' / (str(uuid.uuid4()) + '.log')
        log.parent.mkdir(parents=True, exist_ok=True)
        return subprocess.call([sys.executable, str(ROOT/'Tools/Development/session_runtime.py'), 'session',
            '--resource', 'macOS:desktop', '--project', str(ROOT), '--timeout', '1800', '--resource-timeout', '1800',
            '--session-log', str(log), '--', sys.executable, str(Path(__file__).resolve()), *sys.argv[1:], '--leased'])
    # Adopted diagnostics use unique retained evidence roots, like the existing AX probe.
    destination = (args.output or ROOT / '.build/latency-runs' / str(uuid.uuid4())).resolve()
    destination.mkdir(parents=True, exist_ok=False)
    print(destination, flush=True)
    subprocess.run([str(ROOT / 'Tools/Extensions/spira'), '--help'], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    scratch = subprocess.check_output([str(ROOT / 'dev'), 'storage', 'path', 'sdk'], text=True).strip()
    sdk = Path(subprocess.check_output(['swift', 'build', '--package-path', str(ROOT/'Packages/SpiraExtensionKit'),
        '--scratch-path', scratch, '--show-bin-path'], text=True).strip())
    mac_cache = subprocess.check_output([str(ROOT/'dev'), 'storage', 'path', 'mac'], text=True).strip()
    binary = destination / 'latency-probe'
    link = ['-I', str(sdk/'Modules'), *map(str, (sdk/'SpiraExtensionKit.build').glob('*.o'))]
    if not (sdk/'Modules').is_dir():
        link = ['-I', str(sdk), str(sdk/'libSpiraExtensionKit.a')]
    extra = ['Spira/Diagnostics/TriggerLatency.swift', 'Spira/Actions/ActionExecutor.swift',
        'Spira/App/InteractionUpdateCoalescer.swift', 'Spira/App/ContinuousActionDriver.swift',
        'Spira/UI/Feedback/Dial/RingMotion.swift', 'Tools/Latency/main.swift']
    command = [str(ROOT/'dev'), 'storage', 'exec', 'mac', '--', 'swiftc', '-O', '-module-cache-path', str(Path(mac_cache)/'ModuleCache.noindex'), *link,
        *map(str, sources()), *extra, '-o', str(binary)]
    with (destination/'build.log').open('w') as log:
        build = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)
    if build.returncode:
        print((destination/'build.log').read_text())
        return build.returncode
    manifest = dict(schemaVersion=1, mode='synthetic-engine-owned-target' if args.desktop else 'synthetic-engine-inert-adapter',
        count=args.count, warmupPerRoute=20, clock='systemUptime; same host; sleep invalidates run',
        commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
        dirty=subprocess.check_output(['git', 'status', '--porcelain'], cwd=ROOT, text=True).splitlines(),
        os=platform.platform(), hardware=platform.machine(), compilerOptimization='-O',
        sourceHashes={str(path.relative_to(ROOT)):hashlib.sha256(path.read_bytes()).hexdigest() for path in [*sources(), *[ROOT/p for p in extra]]},
        binarySHA256=hashlib.sha256(binary.read_bytes()).hexdigest(),
        sourceDiff=subprocess.check_output(['git', 'diff', '--binary'], cwd=ROOT, text=True),
        observerDeadlineSeconds=1, observerPollSeconds=.002, physicalInput=False, visibleFrameObserved=False)
    (destination/'manifest.json').write_text(json.dumps(manifest, indent=2))
    env = dict(os.environ, SPIRA_LATENCY_DIR=str(destination/'periodic'), SPIRA_LATENCY_CAPACITY='2000000')
    receiver = None
    try:
        command = [str(binary), '--output', str(destination/'trace.json'), '--count', str(args.count)]
        if args.desktop:
            receiver = subprocess.Popen([str(binary), '--receiver', '1', '--output', str(destination/'receiver.json')],
                env=env, start_new_session=True, stdout=subprocess.DEVNULL)
            deadline = time.monotonic()+10
            while not (destination/'receiver.json.ready').exists():
                if receiver.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError('Fixture failed to become ready')
                time.sleep(.05)
            command += ['--target-pid', str(receiver.pid), '--receiver-trace', str(destination/'receiver.json')]
        process = subprocess.Popen(command, env=env, cwd=ROOT, start_new_session=True)
        try:
            status = process.wait(timeout=max(180, args.count*2))
        finally:
            stop(process)
        if not (destination/'trace.json').exists():
            (destination/'run-status.json').write_text(json.dumps(dict(exitCode=status, reason='No completed source trace; inspect process output')))
            return status or 1
        summary = summarize(json.loads((destination/'trace.json').read_text()),
            json.loads((destination/'receiver.json').read_text()) if receiver else None)
        (destination/'summary.json').write_text(json.dumps(summary, indent=2))
        (destination/'report.html').write_text(render(summary))
        (destination/'run-status.json').write_text(json.dumps(dict(exitCode=status, incomplete=summary['incomplete'])))
        print(json.dumps(summary['groups'], indent=2))
        return status or int(summary['incomplete'])
    finally:
        stop(receiver)


if __name__ == '__main__':
    def interrupted(_signal, _frame):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, interrupted)
    raise SystemExit(main())
