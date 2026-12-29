"""Reviewed test budgets, expiring exceptions and source identity for retained attempts."""
from datetime import date, datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess


def source_state(root):
    try:
        names=subprocess.check_output(['git','ls-files','--cached','--others','--exclude-standard','-z'],cwd=root,stderr=subprocess.DEVNULL).decode().split('\0')
    except subprocess.CalledProcessError:return None
    digest=hashlib.sha256()
    for name in sorted(set(names)-{''}):
        path=root/name
        digest.update(name.encode()+b'\0')
        if path.is_symlink():digest.update(b'link:'+str(path.readlink()).encode())
        elif path.is_file():digest.update(path.read_bytes())
        else:digest.update(b'deleted')
        digest.update(b'\0')
    return digest.hexdigest()


def validate_controls(spec, entries, operations, today=None, root=None):
    root = root or Path(__file__).resolve().parents[2]
    today=today or datetime.now(timezone.utc).date()
    for key in ('compile','execution','static','test','diagnostic'):
        value=spec['timeouts'][key]
        if isinstance(value,bool) or not isinstance(value,(float,int)) or not math.isfinite(value) or value<=0:
            raise ValueError(f'Invalid timeout: {key}')
    for lane,budget in spec['laneBudgets'].items():
        value=budget['maxCaseSeconds']
        if (isinstance(value,bool) or not isinstance(value,(int,float)) or not math.isfinite(value) or value<=0
                or not budget.get('basis') or not budget.get('environment')):
            raise ValueError(f'Budget requires a measured basis/environment: {lane}')
    ids={e['id']:e for e in entries if e['runner']=='native'}
    seen=set()
    for exception in spec['quarantine']:
        identity=exception['test'];name=identity.split('/')[0]
        if identity in seen or name not in ids or not ids[name]['ordinary']:
            raise ValueError('Quarantine requires a unique ordinary test identity')
        text=(root/ids[name]['path']).read_text()
        classes=list(re.finditer(r'\bclass\s+(\w+)\s*:\s*XCTestCase\b',text))
        index=next(i for i,m in enumerate(classes) if m[1]==name)
        body=text[classes[index].end():classes[index+1].start() if index+1<len(classes) else len(text)]
        methods={name+'/'+method+'()' for method in re.findall(r'func\s+(test\w+)\s*\(',body)}
        if identity not in methods:raise ValueError(f'Stale quarantine method: {identity}')
        if not re.fullmatch(r'\w+/test\w+\(\)',identity):raise ValueError('Quarantine must name one XCTest method')
        if (not exception.get('responsible') or not exception.get('reason') or exception.get('owner')!=ids[name]['owner']
                or date.fromisoformat(exception['expiresOn'])<today):
            raise ValueError(f'Expired/incomplete quarantine: {identity}')
        compensation=exception.get('compensatingCheck')
        operation=operations.get(compensation,{})
        argv=operation.get('argv',[])
        if '--kind' not in argv or argv[argv.index('--kind')+1]!='test':
            raise ValueError('Quarantine requires a registered compensating test check')
        if compensation=='check.test-native':raise ValueError('Whole-target self-compensation is not valid')
        seen.add(identity)
    for entry in ids.values():
        if entry['ordinary'] and entry['lane'] not in spec['laneBudgets']:
            raise ValueError(f'Missing execution budget: {entry["lane"]}')
    return seen


def check_cases(cases, controls, allowed_skips=()):
    for case in cases:
        if case['result'] in ('Skipped','Expected Failure') and case['id'] not in allowed_skips:
            raise ValueError(f'Unexpected skip/expected failure: {case["id"]}')
        if case['result']=='Skipped' and case['id'] in allowed_skips:continue
        if controls and case.get('lane'):
            value=case.get('durationSeconds')
            if not isinstance(value,(int,float)) or isinstance(value,bool) or not math.isfinite(value) or value<0:
                raise ValueError(f'Missing case duration: {case["id"]}')
            limit=controls['laneBudgets'][case['lane']]['maxCaseSeconds']
            if value>limit:raise ValueError(f'Test execution budget exceeded: {case["id"]} ({value:.3f}s > {limit}s)')


def require_desktop(entries):
    if not any(e['resources']['ui'] in ('appkit','realitykit','hardware') for e in entries):return
    import os
    if (os.stat('/dev/console').st_uid != os.getuid()
            or subprocess.run(['launchctl','print',f'gui/{os.getuid()}'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode):
        raise ValueError('Selected desktop/framework tests require this user console/GUI session')


def run_compensations(expected, controls, report, root):
    """Require fresh independent compensation evidence before accepting a quarantined skip."""
    import os
    selected = [entry for entry in controls['quarantine'] if entry['test'].split('/')[0] in expected]
    chain = json.loads(os.environ.get('SPIRA_QUARANTINE_CHAIN','[]'))
    if any(entry['test'] in chain for entry in selected):raise ValueError('Cyclic/self-compensating quarantine')
    records = []
    try:
        for operation in sorted({entry['compensatingCheck'] for entry in selected}):
            environment = dict(os.environ, SPIRA_QUARANTINE_CHAIN=json.dumps(chain+[entry['test'] for entry in selected]))
            environment.pop('SPIRA_CHECK_PARENT_REPORT',None)
            log = report/(operation.replace('.','-')+'-compensation.log')
            record = dict(operation=operation, tests=[entry['test'] for entry in selected if entry['compensatingCheck']==operation],log=str(log),status='running')
            records.append(record)
            with log.open('w') as output:
                code = subprocess.run([str(root/'dev'),'check',operation.removeprefix('check.')],cwd=root,env=environment,stdout=output,stderr=subprocess.STDOUT).returncode
            record.update(status='passed' if code==0 else 'failed',exitCode=code)
            if code:raise ValueError(f'Quarantine compensation failed: {operation}; {log}')
    finally:
        (report/'compensations.json').write_text(json.dumps(records,indent=2)+'\n')
    return records
