"""Local release identities and validated, atomic evidence. No service credentials."""
from __future__ import annotations
import contextlib
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

class ReleaseError(ValueError):
    pass

def require(condition, message):
    if not condition:
        raise ReleaseError(message)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode()

def file_digest(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

def now():
    return dt.datetime.now(dt.timezone.utc).isoformat()

def read_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError) as error:
        raise ReleaseError(f'Cannot read JSON: {path}') from error

def atomic_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as f:
            json.dump(value, f, indent=2, ensure_ascii=False)
            f.write('\n'); f.flush(); os.fsync(f.fileno())
        os.replace(temp, path)
    finally:
        if os.path.exists(temp): os.unlink(temp)

@contextlib.contextmanager
def lock(path):
    path = Path(path); path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('a') as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ReleaseError('RELEASE_BUSY: another writer holds this candidate') from error
        try: yield
        finally: fcntl.flock(f, fcntl.LOCK_UN)

def contained(base, relative):
    require(isinstance(relative, str) and relative and not Path(relative).is_absolute(), 'Expected relative path')
    resolved = (Path(base) / relative).resolve()
    require(resolved.is_relative_to(Path(base).resolve()), 'Path escapes retained root')
    return resolved

def run(args, root=None, timeout=300):
    # Deliberately never persist raw service output or credential arguments in receipts.
    try:
        p = subprocess.run([str(x) for x in args], cwd=root, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired as error:
        raise ReleaseError(f'Outcome unknown: {Path(str(args[0])).name} timed out; reconcile before retry') from error
    if p.returncode:
        raise ReleaseError(f'{Path(str(args[0])).name} exited {p.returncode}; inspect with the configured tool (raw service output withheld)')
    return p.stdout

def schema_validate(value, schema, location='$'):
    """Validate the deliberately small JSON Schema vocabulary in our checked-in schemas."""
    types={'object':dict, 'array':list, 'string':str, 'integer':int, 'boolean':bool, 'null':type(None)}
    expected=schema.get('type')
    if expected:
        choices=expected if isinstance(expected,list) else [expected]
        require(any(isinstance(value,types[t]) and not (t=='integer' and isinstance(value,bool)) for t in choices), f'{location}: invalid type')
    if 'enum' in schema: require(value in schema['enum'], f'{location}: invalid enum')
    if isinstance(value,dict):
        require(set(schema.get('required',[])) <= value.keys(), f'{location}: missing required fields')
        props=schema.get('properties',{})
        extra=schema.get('additionalProperties',True)
        if extra is False: require(value.keys() <= props.keys(), f'{location}: unknown fields')
        for k,v in value.items():
            if k in props: schema_validate(v,props[k],f'{location}.{k}')
            elif isinstance(extra,dict): schema_validate(v,extra,f'{location}.{k}')
    elif isinstance(value,list):
        require(len(value)>=schema.get('minItems',0),f'{location}: too few items')
        if schema.get('uniqueItems'): require(len({canonical(v) for v in value})==len(value), f'{location}: duplicates')
        for i,v in enumerate(value): schema_validate(v,schema.get('items',{}),f'{location}[{i}]')
    elif isinstance(value,str):
        require(len(value)>=schema.get('minLength',0),f'{location}: empty string')
        if 'pattern' in schema: require(re.fullmatch(schema['pattern'],value) is not None,f'{location}: invalid format')
    elif isinstance(value,int) and not isinstance(value,bool):
        require(value>=schema.get('minimum',value),f'{location}: below minimum')

def validate(root, kind, value):
    schema_validate(value,read_json(Path(root)/'Tools/Release/schemas'/f'{kind}.json'))
    return value

def source(root):
    commit=run(['git','rev-parse','HEAD'],root).decode().strip()
    dirty=bool(run(['git','status','--porcelain','--untracked-files=all'],root).strip())
    names=run(['git','ls-files','-z','--cached','--others','--exclude-standard'],root).decode().split('\0')
    files={}
    for name in sorted(set(names)-{''}):
        p=Path(root)/name
        if p.is_symlink(): files[name]=digest(os.readlink(p).encode())
        elif p.is_file(): files[name]=file_digest(p)
        else: files[name]=None
    toolchain=run(['xcodebuild','-version'],root).decode().strip()
    return {'commit':commit,'inputs':digest(canonical(files)),'toolchain':toolchain,'dirty':dirty}

class Store:
    def __init__(self, root, candidate):
        require(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+-[1-9][0-9]*',candidate) is not None,'Invalid candidate ID')
        self.root=Path(root); self.path=self.root/'.build/releases'/candidate
        self.state_path=self.path/'state.json'
        self.candidate=candidate
    def load(self):
        state=validate(self.root,'candidate',read_json(self.state_path))
        require(state['candidate']==self.candidate,'Candidate identity mismatch')
        require(state['integrity']==digest(canonical({k:v for k,v in state.items() if k!='integrity'})), 'Candidate evidence corrupted')
        return state
    def save(self,state):
        state['integrity']=digest(canonical({k:v for k,v in state.items() if k!='integrity'}))
        validate(self.root,'candidate',state)
        atomic_json(self.state_path,state)
    def matched(self,state):
        require(state['source']==source(self.root), 'Source/toolchain changed; qualify a new candidate')
    def artifact(self,state):
        a=state.get('artifact')
        require(a is not None,'No artifact')
        p=contained(self.path,a['file'])
        require(p.is_file() and p.stat().st_size==a['size'] and file_digest(p)==a['sha256'], 'Artifact missing or changed')
        return p
    def success(self,state,step,details=None):
        state['steps'][step]={'status':'succeeded','time':now(),'details':details or {}}
        self.save(state)
    def need(self,state,*steps):
        for step in steps:
            require(state['steps'].get(step,{}).get('status')=='succeeded',f'Prerequisite incomplete: {step}')
    def pending(self,state,step,details=None):
        state['steps'][step]={'status':'pending','time':now(),'details':details or {}}
        self.save(state)
