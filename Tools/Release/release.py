#!/usr/bin/env python3
"""Spira distribution CLI. Credentials are referenced by named external profiles only."""
from __future__ import annotations
import argparse
import base64
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
import xml.etree.ElementTree as ET
from model import ReleaseError, Store, atomic_json, canonical, contained, digest, file_digest, lock, now, read_json, require, run, source, validate
from apple import Apple
from transport import R2, NS, edit_feed, fetch, parse_feed, url, verify_public_release_file
from update_settings import public_config

ROOT=Path(__file__).resolve().parents[2]
CHECKS=[['./dev','check',x] for x in ['docs','test-storage','test-release-tools','localization','test-sdk','test-native-presentation']]+[['python3','Tools/SettingsPreview/validate_architecture.py']]
SCENARIOS={'clean-install','permissions-grant-deny-recover','native-actions','external-actions','offline-gesture-restart','settings-preservation','old-to-new-update','interrupted-update','invalid-signature','unavailable-feed','restart-recovery'}

FREE_UPGRADE_SCENARIOS = {
    'backup-restore', 'sleep-wake-reconnect',
}


def config(root):
    raw=read_json(root/'release/distribution/config.json')
    require(isinstance(raw,dict), 'Release config must be an object')
    public=public_config(root)
    require(not set(raw).intersection(public), 'Public update values belong only in update-settings.json')
    c=validate(root,'config',{**raw,**public})
    return c

def version_inputs(root):
    text=(root/'project.yml').read_text()
    version=re.findall(r"^    MARKETING_VERSION: ['\"]?([0-9.]+)",text,re.M)
    build=re.findall(r'^    CURRENT_PROJECT_VERSION: ([0-9]+)',text,re.M)
    require(len(version)==len(build)==1,'Declare one project-owned marketing/build version')
    release=validate(root,'release',read_json(root/'release/distribution/versions'/version[0]/'release.json'))
    require(release['version']==version[0] and release['build']==int(build[0]),'Version inputs drift from project.yml')
    if 'freeUpgradeFrom' in release:
        require(release['freeUpgradeFrom']['build'] < release['build'], 'Upgrade baseline must be older')
    return release

def candidate_key(state): return f'spira/releases/{state["candidate"]}'

def input_match(root,store,state,c):
    store.matched(state)
    require(state['configDigest']==digest(canonical(c)),'Release config changed; create new candidate')

def reserve(store,state,c):
    store.need(state,'check')
    require(state['promotable'],'Exploratory candidates cannot reserve public build identity')
    input_match(store.root,store,state,c)
    backend=R2(c,'private')
    existing=state['steps'].get('reserve',{}).get('details',{}).get('claim')
    claim=existing or {'candidate':state['candidate'],'build':state['build'],'source':state['source'],'owner':str(uuid.uuid4())}
    store.pending(state,'reserve',{'claim':claim})
    index_key='spira/reservations/index.json'
    key=f'spira/reservations/build-{state["build"]}.json'
    payload=canonical(claim)
    with backend.publisher(index_key):
        current,_=backend.get(key)
        if current is not None:
            require(current==payload,'Build number already reserved by another candidate/owner')
        else:
            raw,etag=backend.get(index_key)
            index=json.loads(raw) if raw is not None else {'lastBuild':0}
            require(state['build']>index['lastBuild'],'Build number must exceed shared reservation ledger')
            backend.immutable(key,payload,'application/json')
        raw,etag=backend.get(index_key)
        index=json.loads(raw) if raw is not None else {'lastBuild':0}
        if state['build']>index['lastBuild']:
            desired=canonical({'lastBuild':state['build']})
            backend.put(index_key,desired,'application/json','no-store',etag=etag,absent=raw is None)
            check,_=backend.get(index_key)
            require(check==desired,'Build ledger update pending reconciliation')
    return {'claim':claim,'target':'private'}

def artifact_info(store,path):
    return {'file':str(path.relative_to(store.path)),'sha256':file_digest(path),'size':path.stat().st_size}

def qualification(store,state,path,*,accept_untested=False):
    q=validate(store.root,'qualification',read_json(path))
    require(q['candidate']==state['candidate'] and q['sha256']==state['artifact']['sha256'],'Qualification is for another artifact')
    require(q['targetVersion']==state['version'] and q['targetBuild']==state['build'] and q['sourceBuild']<q['targetBuild'],'Record an older installed predecessor build')
    from datetime import datetime
    try:
        observed=datetime.fromisoformat(q['observedAt'])
        verified=datetime.fromisoformat(state['steps']['verify']['time'])
        require(observed.tzinfo is not None and observed>=verified,'Qualification predates artifact verification')
    except ValueError as e: raise ReleaseError('Invalid qualification timestamp') from e
    # Use the predecessor frozen with this candidate, even after the checkout advances.
    baseline = state['steps']['verify']['details'].get('freeUpgradeFrom')
    required = SCENARIOS
    mandatory = {'old-to-new-update'}
    if baseline is not None:
        require((q['sourceVersion'], q['sourceBuild'], q.get('sourceSHA256')) ==
                (baseline['version'], baseline['build'], baseline['sha256']),
                'Free upgrade requires the verified predecessor version, build and DMG digest')
        required = SCENARIOS | FREE_UPGRADE_SCENARIOS
        mandatory.add('settings-preservation')
        # Owner-approved exception is scoped to this exact notarized artifact.
        if (state['candidate'] == '27.5.0-17' and
                state['artifact']['sha256'] == 'ca33d28faee0e4653f42e4d0a22e2b8cb74cc4a1bd3706e129e1109627ecc2b1'):
            mandatory |= {'interrupted-update', 'invalid-signature', 'unavailable-feed', 'restart-recovery'}
        else:
            mandatory |= FREE_UPGRADE_SCENARIOS | {'clean-install', 'offline-gesture-restart'}
    names=[x['scenario'] for x in q['scenarios']]
    require(len(names)==len(set(names)) and set(names)==required,'Record every required scenario exactly once')
    exceptions=[]
    for row in q['scenarios']:
        if row['result']=='not-tested':
            require(accept_untested and row['scenario'] not in mandatory,
                    f'Untested scenario requires an eligible release exception: {row["scenario"]}')
            exceptions.append(row['scenario'])
        else:
            require(row['result']=='passed',f'Manual scenario failed: {row["scenario"]}')
        p=contained(Path(path).parent,row['evidence'])
        require(p.is_file() and p.stat().st_size>0,'Missing manual observation evidence or exception rationale')
    # Copy evidence into protected retained output and fingerprint it.
    evidence=store.path/'qualification';evidence.mkdir(exist_ok=True)
    entries={}
    for row in q['scenarios']:
        data=contained(Path(path).parent,row['evidence']).read_bytes()
        dest=evidence/(row['scenario']+'.evidence');dest.write_bytes(data)
        entries[str(dest.relative_to(store.path))]=digest(data)
    atomic_json(evidence/'record.json',q)
    entries['qualification/record.json']=file_digest(evidence/'record.json')
    return {'sha256':q['sha256'],'evidence':entries,'acceptanceExceptions':sorted(exceptions)}

def publication_identity(state):
    return digest(canonical({k:v for k,v in state.items() if k not in ['integrity','steps']} | {'steps':{k:v for k,v in state['steps'].items() if k in ['check','reserve','build','notarize','verify','qualify','upload-public']}}))

def public_ready(store,state,c):
    store.need(state,'check','reserve','build','notarize','verify','qualify')
    require(state['promotable'] and not state['source']['dirty'],'Exploratory candidate cannot publish')
    require(state['configDigest']==digest(canonical(c)),'Config differs from frozen candidate')
    store.artifact(state)
    require(state['steps']['qualify']['details']['sha256']==state['artifact']['sha256'],'Stale qualification')
    for path,sha in state['steps']['qualify']['details']['evidence'].items():
        require(file_digest(contained(store.path,path))==sha,'Manual evidence changed')
    for path,sha in state['steps']['verify']['details']['files'].items():
        require(file_digest(contained(store.path,path))==sha,'Update metadata changed')

def signed_item(store,state):
    root=parse_feed((store.path/'updates/appcast.xml').read_bytes())
    entries=[x for x in root.findall('channel/item') if x.findtext(f'{{{NS}}}version')==str(state['build'])]
    require(len(entries)==1,'Expected one candidate feed entry')
    return entries[0]

def verify_sparkle(store,state,c):
    tools=store.root/'.build/release-tools'/f'Sparkle-{c["sparkleVersion"]}'/'bin'
    require((tools/'generate_appcast').is_file(),'Install pinned Sparkle distribution tools with Tools/Release/install_tools.py')
    record=read_json(store.root/'Tools/Release/sparkle-tools.json')['tools']
    for name,sha in record.items(): require(file_digest(contained(tools,name))==sha,'Sparkle tools changed; inspect installation')
    final=store.path/'updates'
    if final.exists():
        details=state['steps'].get('verify',{}).get('details',{})
        require(details.get('sha256')==state['artifact']['sha256'] and details.get('files'),
                'Update staging already exists; inspect before regeneration')
        for relative,sha in details['files'].items(): require(file_digest(contained(store.path,relative))==sha,'Verified metadata changed')
        return details
    updates=Path(tempfile.mkdtemp(prefix='.verify-',dir=store.path))
    dmg=store.artifact(state)
    shutil.copy2(dmg,updates/dmg.name)
    release=version_inputs(store.root)
    prefix=candidate_key(state)
    for locale,relative in release['notes'].items():
        notes=contained(store.root/'release/distribution/versions'/state['version'],relative)
        require(notes.is_file(),f'Missing release notes: {locale}')
        shutil.copy2(notes,updates/f'release-notes.{locale}.html')
    run([tools/'generate_appcast','--account',c['sparkleKeyAccount'],'--maximum-deltas','0','--download-url-prefix',url(c['publicBaseURL'],prefix)+'/','-o',updates/'appcast.xml',updates],timeout=300)
    generated=parse_feed((updates/'appcast.xml').read_bytes())
    entries=[x for x in generated.findall('channel/item') if x.findtext(f'{{{NS}}}version')==str(state['build'])]
    require(len(entries)==1,'Expected one generated candidate entry')
    item=entries[0]
    enclosure=item.find('enclosure')
    require(enclosure is not None and enclosure.get('length')==str(dmg.stat().st_size),'Feed length mismatch')
    require(enclosure.get('url')==url(c['publicBaseURL'],prefix+'/'+dmg.name),'Feed archive URL mismatch')
    signature=enclosure.get(f'{{{NS}}}edSignature')
    require(signature and len(base64.b64decode(signature,validate=True))==64,'Missing EdDSA signature')
    # Verify independently using CryptoKit against the configured key, not tool claims.
    swift=store.root/'Tools/Release/verify_signature.swift'
    derived=run([store.root/'dev','storage','path','mac'],store.root).decode().strip()
    run([store.root/'dev','storage','exec','mac','--','swift','-module-cache-path',str(Path(derived)/'ModuleCache.noindex'),swift,c['sparklePublicKey'],signature,dmg],timeout=120)
    for old in item.findall(f'{{{NS}}}releaseNotesLink'): item.remove(old)
    for locale in release['notes']:
        node=ET.SubElement(item,f'{{{NS}}}releaseNotesLink',{'{http://www.w3.org/XML/1998/namespace}lang':locale})
        node.text=url(c['publicBaseURL'],prefix+f'/release-notes.{locale}.html')
    minimum=item.find(f'{{{NS}}}minimumSystemVersion')
    if minimum is None: minimum=ET.SubElement(item,f'{{{NS}}}minimumSystemVersion')
    minimum.text=c['minimumSystemVersion']
    root=parse_feed((updates/'appcast.xml').read_bytes())
    channel=root.find('channel')
    for old in list(channel.findall('item')): channel.remove(old)
    channel.append(item)
    (updates/'appcast.xml').write_bytes(ET.tostring(root,encoding='utf-8',xml_declaration=True))
    require(file_digest(updates/dmg.name)==state['artifact']['sha256'],'Archive changed in update staging')
    details = {'files': {str((final / p.name).relative_to(store.path)): file_digest(p)
                         for p in updates.iterdir() if p.is_file()},
               'sha256': state['artifact']['sha256']}
    if 'freeUpgradeFrom' in release:
        details['freeUpgradeFrom'] = release['freeUpgradeFrom']
    store.pending(state,'verify',details)
    updates.rename(final)
    return details

def upload(store,state,c,target):
    store.need(state,'verify');store.artifact(state)
    if target=='public': public_ready(store,state,c)
    else: require(state['configDigest']==digest(canonical(c)),'Config changed')
    backend=R2(c,target)
    hashes=state['steps']['verify']['details']['files']
    for relative,sha in hashes.items():
        p=contained(store.path,relative)
        require(file_digest(p)==sha,'Upload inputs changed')
        if p.name=='appcast.xml': continue
        data=p.read_bytes();key=candidate_key(state)+'/'+p.name
        backend.immutable(key,data,'text/html; charset=utf-8' if p.suffix=='.html' else 'application/x-apple-diskimage')
        if target=='public':
            verify_public_release_file(backend,key,url(c['publicBaseURL'],key),sha)
    return {'access':target,'configDigest':digest(canonical(c)),'sha256':state['artifact']['sha256']}

def withdrawal_ready(state,c,channel):
    require(state['configDigest']==digest(canonical(c)),'Config changed; restore reviewed publication target for withdrawal')
    require(state['steps'].get('promote-'+channel,{}).get('status') in ['pending','succeeded'],'No observed or pending promotion for this channel')

def prepare(store,state,c,args):
    if args.operation=='promote':
        public_ready(store,state,c)
        store.need(state,'upload-public')
    else: withdrawal_ready(state,c,args.channel)
    backend=R2(c,'public');current,etag=backend.get(c['feedKey'])
    item=signed_item(store,state) if args.operation=='promote' else None
    desired=edit_feed(current,item,state['build'],args.channel,args.operation)
    plan={'schemaVersion':1,'candidate':state['candidate'],'channel':args.channel,'operation':args.operation,'configDigest':digest(canonical(c)),'candidateDigest':publication_identity(state),'priorFeed':digest(current) if current is not None else None,'priorETag':etag,'desiredFeed':digest(desired),'feedFile':f'plans/{args.operation}-{args.channel}.xml','planDigest':''}
    plan['planDigest']=digest(canonical({k:v for k,v in plan.items() if k!='planDigest'}))
    validate(store.root,'plan',plan)
    p=contained(store.path,plan['feedFile']);p.parent.mkdir(exist_ok=True);p.write_bytes(desired)
    out=p.with_suffix('.json');atomic_json(out,plan)
    return {'plan':str(out),'target':c['targets']['public'],'operation':args.operation,'channel':args.channel,'publicExposure':True,'website':'handoff only; PRIZM deployment is separate'}

def publish(store,state,c,plan_path,operation,channel):
    if operation=='promote':
        public_ready(store,state,c);store.need(state,'upload-public')
    else: withdrawal_ready(state,c,channel)
    plan=validate(store.root,'plan',read_json(plan_path))
    require(plan['planDigest']==digest(canonical({k:v for k,v in plan.items() if k!='planDigest'})),'Plan corrupted')
    require(plan['candidate']==state['candidate'] and plan['configDigest']==digest(canonical(c)) and plan['operation']==operation and plan['channel']==channel,'Wrong publication plan')
    # A retried mutation may already have a pending step but its stable candidate inputs must match.
    desired=contained(store.path,plan['feedFile']).read_bytes()
    require(digest(desired)==plan['desiredFeed'],'Plan feed changed')
    backend=R2(c,'public')
    with backend.publisher(c['feedKey']):
        current,etag=backend.get(c['feedKey'])
        actual=digest(current) if current is not None else None
        if actual!=plan['desiredFeed']:
            require(plan['candidateDigest']==publication_identity(state),'Candidate state changed; regenerate plan')
            require(actual==plan['priorFeed'] and etag==plan['priorETag'],'Remote feed changed; regenerate plan')
            if operation=='promote':
                for rel,sha in state['steps']['verify']['details']['files'].items():
                    p=contained(store.path,rel)
                    if p.name!='appcast.xml':
                        key=candidate_key(state)+'/'+p.name
                        verify_public_release_file(backend,key,url(c['publicBaseURL'],key),sha)
            store.pending(state,operation+'-'+channel,{'planDigest':plan['planDigest']})
            backend.put(c['feedKey'],desired,'application/rss+xml; charset=utf-8','no-cache, max-age=0, must-revalidate',etag=etag,absent=current is None)
        data,_=backend.get(c['feedKey']);require(data is not None and digest(data)==plan['desiredFeed'],'Origin publication pending reconciliation')
        require(digest(fetch(url(c['publicBaseURL'],c['feedKey'])))==plan['desiredFeed'],'CDN feed pending reconciliation; inspect caching before retry')
    handoff={'schemaVersion':2,'sourceRevision':state['source']['commit'],'candidate':state['candidate'],'version':state['version'],'build':state['build'],'sha256':state['artifact']['sha256'],'minimumSystemVersion':c['minimumSystemVersion'],'channel':channel,'operation':operation,'downloadURL':url(c['publicBaseURL'],candidate_key(state)+'/'+Path(state['artifact']['file']).name),'feedURL':url(c['publicBaseURL'],c['feedKey']),'releaseNotes':{locale:url(c['publicBaseURL'],candidate_key(state)+f'/release-notes.{locale}.html') for locale in ['en','zh-Hans','zh-Hant']}}
    handoff['handoffDigest']=digest(canonical(handoff))
    path=store.path/f'website-{operation}-{channel}.json';atomic_json(path,handoff)
    return {'feedDigest':plan['desiredFeed'],'handoff':str(path.relative_to(store.path)),'websiteStatus':'emitted; import/deployment not observed'}

def main(argv=None,root=ROOT):
    argv=list(sys.argv[1:] if argv is None else argv)
    if argv[:1]==['pipeline']:
        from pipeline import main as pipeline_main
        return pipeline_main(argv[1:],root)
    if argv[:1]==['hosting']:
        from hosting import main as hosting_main
        return hosting_main(argv[1:],root)
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command',choices=['pipeline','hosting','check','reserve','prepare','build','notarize','verify','qualify','upload','promote','withdraw','status'])
    parser.add_argument('--candidate');parser.add_argument('--exploratory',action='store_true')
    parser.add_argument('--validate-only',action='store_true',help='check inputs only; does not record source qualification')
    parser.add_argument('--target',choices=['private','public']);parser.add_argument('--channel',choices=['beta','stable'])
    parser.add_argument('--operation',choices=['promote','withdraw'],default='promote')
    parser.add_argument('--submission-id',help='reconcile an unknown Apple request from inspected notarytool history')
    parser.add_argument('--wait',action='store_true',help='wait up to ten minutes for notarization')
    parser.add_argument('--retry-build',action='store_true',help='retry an incomplete build in a new local directory')
    parser.add_argument('--accept-untested',action='store_true',help='qualify an explicit candidate with approved untested scenarios recorded as exceptions')
    parser.add_argument('--evidence',type=Path);parser.add_argument('--plan',type=Path)
    parser.add_argument('--confirm',action='store_true',help='acknowledge Apple submission or remote write described by the explicit command')
    args=parser.parse_args(argv);root=Path(root)
    if args.wait and args.command!='notarize':
        parser.error('--wait requires notarize')
    if args.retry_build and args.command!='build':
        parser.error('--retry-build requires build')
    if args.accept_untested and (args.command!='qualify' or not args.candidate):
        parser.error('--accept-untested requires qualify and an explicit --candidate')
    try:
        c=config(root)
        release=version_inputs(root)
        candidate=args.candidate or f'{release["version"]}-{release["build"]}'
        store=Store(root,candidate)
        state=None
        if args.command=='status':
            state=store.load() if store.state_path.exists() else None
            blockers=[]
            for key in ['developerID','notaryProfile','sparklePublicKey','publicBaseURL']:
                if not c[key]: blockers.append('Configure '+key)
            if not c['targets']: blockers.append('Configure R2 targets')
            if c['targets']:
                try:
                    profiles=set(run(['aws','configure','list-profiles']).decode().splitlines())
                    for target in c['targets'].values():
                        if target['profile'] not in profiles: blockers.append('Configure AWS profile: '+target['profile'])
                except (ReleaseError,OSError): blockers.append('AWS profile lookup unavailable')
            if state:
                try: store.artifact(state) if state['artifact'] else None
                except ReleaseError as e: blockers.append(str(e))
                if state['configDigest']!=digest(canonical(c)): blockers.append('Candidate config differs')
                if state['source']!=source(root): blockers.append('Current checkout differs; preserved candidate can still be promoted')
                try: public_ready(store,state,c)
                except (ReleaseError,OSError,KeyError) as error: blockers.append(str(error))
            print(json.dumps({'candidate':candidate,'state':state,'blockers':blockers,'publicReleaseDecision':'native product, hardware and source publication acceptance are separate','publicationPrerequisitesMet':False if state is None else all(state['steps'].get(x,{}).get('status')=='succeeded' for x in ['check','reserve','build','notarize','verify','qualify','upload-public']) and not blockers},indent=2));return 0
        with lock(store.path/'.writer.lock'):
            if args.command=='check':
                require(candidate==f'{release["version"]}-{release["build"]}','Candidate does not match committed version inputs')
                snap=source(root)
                require(args.exploratory or not snap['dirty'],'Dirty checkout: commit task inputs or use non-promotable --exploratory')
                if args.validate_only:
                    print(json.dumps({'candidate':candidate,'source':snap,'qualified':False,'config':'valid'}));return 0
                previous=store.load() if store.state_path.exists() else None
                if previous:
                    input_match(root,store,previous,c)
                    require(set(previous['steps']) <= {'check'},'Candidate already built; allocate a new build')
                state={'schemaVersion':1,'candidate':candidate,'version':release['version'],'build':release['build'],'source':snap,'configDigest':digest(canonical(c)),'promotable':not snap['dirty'] and not args.exploratory and (previous is None or previous['promotable']),'artifact':None,'steps':{},'integrity':''}
                store.pending(state,'check')
                results={}
                for command in CHECKS:
                    name=command[-1]
                    store.pending(state,'check',{'checks':results,'running':name})
                    print('Checking '+name,flush=True)
                    run(command,root,timeout=1800)
                    results[name]='succeeded'
                require(source(root)==snap,'Inputs changed during source checks')
                store.success(state,'check',{'checks':results})
            else:
                state=store.load()
                if args.command in ['build','notarize','verify']: input_match(root,store,state,c)
                if args.command=='reserve':
                    require(args.confirm,'reserve writes the private shared build ledger; specify --confirm')
                    store.success(state,'reserve',reserve(store,state,c))
                elif args.command=='build':
                    store.need(state,'check')
                    require(state['artifact'] is None,'Candidate already has an artifact; do not rebuild or invalidate it')
                    output = None
                    if args.retry_build:
                        require(state['steps'].get('build',{}).get('status') in ('pending','failed'),
                                'No incomplete build to retry')
                        output = Path(tempfile.mkdtemp(prefix='build-attempt-',dir=store.path))
                    store.pending(state,'build')
                    dmg=Apple(root,c).build(store,state,output=output);store.matched(state);state['artifact']=artifact_info(store,dmg);store.success(state,'build')
                elif args.command=='notarize':
                    require(args.confirm,'notarize submits to Apple; specify --confirm')
                    store.need(state,'build');require('verify' not in state['steps'],'Frozen candidate cannot be re-stapled')
                    submission,dmg=Apple(root,c).notarize(store,state,args.submission_id,wait=args.wait)
                    state['artifact']=artifact_info(store,dmg);store.success(state,'notarize',{'submissionID':submission})
                elif args.command=='verify':
                    store.need(state,'notarize');Apple(root,c).verify_dmg(store,state)
                    details=verify_sparkle(store,state,c);store.matched(state);store.success(state,'verify',details)
                elif args.command=='qualify':
                    store.need(state,'verify');store.artifact(state);require(args.evidence,'Supply observed --evidence JSON')
                    store.success(state,'qualify',qualification(store,state,args.evidence,accept_untested=args.accept_untested))
                elif args.command=='upload':
                    require(args.confirm and args.target,'upload requires explicit --target and --confirm')
                    details=upload(store,state,c,args.target);store.success(state,'upload-'+args.target,details)
                elif args.command=='prepare':
                    require(args.channel,'Publication plan requires --channel')
                    print(json.dumps(prepare(store,state,c,args),indent=2));return 0
                elif args.command in ['promote','withdraw']:
                    require(args.confirm and args.plan and args.channel,'Publication requires --plan, --channel and --confirm')
                    details=publish(store,state,c,args.plan,args.command,args.channel)
                    store.success(state,args.command+'-'+args.channel,details)
            print(json.dumps({'candidate':candidate,'step':args.command,'status':'succeeded'}));return 0
    except (ReleaseError,OSError,KeyError,ValueError,subprocess.TimeoutExpired) as error:
        if args.command in ['check','build','verify','qualify'] and 'state' in locals() and state is not None:
            if args.command in state['steps'] and state['steps'][args.command]['status']=='pending':
                state['steps'][args.command]['status']='failed'
                store.save(state)
        print('spira-release: '+str(error),file=sys.stderr);return 1

if __name__=='__main__': raise SystemExit(main())
