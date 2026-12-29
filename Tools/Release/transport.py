"""R2 S3 transport: explicit target, read-back verification, conditional publication."""
from __future__ import annotations
import contextlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import uuid
from urllib.parse import urlparse
import urllib.request
import xml.etree.ElementTree as ET
from model import ReleaseError, require, digest, canonical, file_digest, run

NS='http://www.andymatuschak.org/xml-namespaces/sparkle'
ET.register_namespace('sparkle',NS)

class ConditionalConflict(ReleaseError):
    """The S3 service explicitly rejected a conditional write (HTTP 412)."""

def url(base,key):
    require(isinstance(base,str) and urlparse(base).scheme=='https' and urlparse(base).hostname and urlparse(base).username is None and urlparse(base).password is None and not urlparse(base).query and not urlparse(base).fragment,'Configure HTTPS publicBaseURL')
    require(not key.startswith('/') and '..' not in key.split('/'),'Invalid object key')
    return base.rstrip('/')+'/'+key

def fetch_response(public_url):
    require(urlparse(public_url).scheme=='https','HTTPS required')
    request=urllib.request.Request(public_url,headers={'User-Agent':'SpiraRelease/1.0'})
    with urllib.request.urlopen(request,timeout=60) as response:
        require(urlparse(response.geturl()).scheme=='https','Insecure redirect')
        return response.read(), response.headers.get('CF-Cache-Status')

def fetch(public_url):
    data,_=fetch_response(public_url)
    return data

def verify_public_release_file(backend,key,public_url,expected):
    data,cache_status=fetch_response(public_url)
    if digest(data)==expected:
        return

    require(cache_status in {'HIT','STALE','UPDATING'},f'Public file differs without a cached response: {public_url}')
    origin,_=backend.get(key)
    require(origin is not None and digest(origin)==expected,f'R2 origin differs from the verified release: {key}')
    # A fresh cache key distinguishes stale bytes from an edge transform that a purge cannot fix.
    fresh=fetch(f'{public_url}?spira_verify={uuid.uuid4().hex}')
    require(digest(fresh)==expected,f'Fresh public file still differs from the verified release: {public_url}')
    purge=shutil.which('spira-cache-purge')
    require(purge,'Stale release file cache: set up spira-cache-purge and retry publication')
    print(f'Purging stale cache for {public_url}',flush=True)
    run([purge,public_url,'--confirm'],timeout=30)

    for delay in (0,1,2,4):
        if delay:
            time.sleep(delay)
        if digest(fetch(public_url))==expected:
            return
    raise ReleaseError(f'Public file still differs after cache purge: {public_url}')

class R2:
    def __init__(self,config,target):
        require(target in config['targets'],f'Configure R2 target: {target}')
        self.target=config['targets'][target]
        require(self.target['access']==target,'Target name/access mismatch')
        self.base=['aws','--no-cli-pager','--region','auto','--profile',self.target['profile'],'--endpoint-url',f"https://{self.target['accountID']}.r2.cloudflarestorage.com",'s3api']
        self.bucket=self.target['bucket']
    def get(self,key):
        with tempfile.TemporaryDirectory(prefix='spira-r2-read-') as temp:
            p=Path(temp)/'object'
            proc=subprocess.run(self.base+['get-object','--bucket',self.bucket,'--key',key,str(p)],capture_output=True,timeout=90)
            if proc.returncode:
                err=proc.stderr.decode(errors='replace')
                if '(NoSuchKey)' in err or '(404)' in err: return None,None
                raise ReleaseError('R2 read failed; verify configured target and credentials (service output withheld)')
            metadata=json.loads(proc.stdout)
            return p.read_bytes(),metadata['ETag']
    def put(self,key,data,content_type,cache,*,etag=None,absent=False):
        with tempfile.TemporaryDirectory(prefix='spira-r2-write-') as temp:
            p=Path(temp)/'object';p.write_bytes(data)
            args=self.base+['put-object','--bucket',self.bucket,'--key',key,'--body',str(p),'--content-type',content_type,'--cache-control',cache]
            if absent: args+=['--if-none-match','*']
            elif etag: args+=['--if-match',etag]
            try:
                result=subprocess.run([str(x) for x in args],capture_output=True,timeout=180)
            except subprocess.TimeoutExpired as error:
                raise ReleaseError('R2 write outcome unknown; reconcile before retry') from error
            if result.returncode:
                message=result.stderr.decode(errors='replace')
                if '(PreconditionFailed)' in message or '(412)' in message:
                    raise ConditionalConflict('R2 conditional write rejected by service')
                raise ReleaseError('R2 write failed; inspect configured target (service output withheld)')
    def delete(self,key):
        run(self.base+['delete-object','--bucket',self.bucket,'--key',key],timeout=90)
    def immutable(self,key,data,content_type):
        current,_=self.get(key)
        if current is not None:
            require(digest(current)==digest(data),'Immutable object conflict; allocate a new candidate')
            return
        cache='public, max-age=31536000, immutable'
        if content_type.startswith('text/html'):
            # Release-note verification compares the exact HTML served by the CDN.
            cache+=', no-transform'
        try: self.put(key,data,content_type,cache,absent=True)
        except ReleaseError:
            # A timeout or race is reconciled by reading, never by blind overwrite.
            current,_=self.get(key)
            require(current is not None and digest(current)==digest(data),'Upload unknown/failed; reconcile object before retry')
        current,_=self.get(key)
        require(current is not None and digest(current)==digest(data),'Uploaded bytes mismatch')
    @contextlib.contextmanager
    def publisher(self,feed_key):
        key=feed_key+'.publisher-lock'
        token=canonical({'owner':str(uuid.uuid4())})
        try: self.put(key,token,'application/json','no-store',absent=True)
        except ReleaseError:
            data,_=self.get(key)
            if data!=token: raise ReleaseError('Channel publisher locked or lease outcome unknown; inspect owner before retry')
        try: yield
        finally:
            data,_=self.get(key)
            if data==token: self.delete(key)

def parse_feed(data):
    require(len(data)<10*1024*1024,'Feed too large')
    require(b'<!DOCTYPE' not in data.upper() and b'<!ENTITY' not in data.upper(),'Feed entities forbidden')
    try: root=ET.fromstring(data)
    except ET.ParseError as e: raise ReleaseError('Invalid feed XML') from e
    require(root.tag=='rss' and len(root.findall('channel'))==1,'Expected RSS channel')
    return root

def edit_feed(current,item,build,channel,operation):
    root=parse_feed(current) if current else ET.Element('rss',{'version':'2.0'})
    body=root.find('channel')
    if body is None:
        body=ET.SubElement(root,'channel');ET.SubElement(body,'title').text='Spira'
    for old in list(body.findall('item')):
        v=old.findtext(f'{{{NS}}}version')
        if v==str(build):
            previous=old.findtext(f'{{{NS}}}channel') or 'stable'
            if operation=='withdraw':
                if previous==channel: body.remove(old)
            else:
                require(not (previous=='stable' and channel=='beta'),'Cannot demote a stable build to beta')
                body.remove(old)
    if operation=='promote':
        require(item is not None,'Missing signed candidate entry')
        entry=ET.fromstring(ET.tostring(item))
        tag=entry.find(f'{{{NS}}}channel')
        if tag is not None: entry.remove(tag)
        if channel=='beta': ET.SubElement(entry,f'{{{NS}}}channel').text='beta'
        body.insert(0,entry)
    return ET.tostring(root,encoding='utf-8',xml_declaration=True)
