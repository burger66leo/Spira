"""Product-owned Apple distribution adapter using Devkit's guarded compiler profile."""
from __future__ import annotations
import json
from pathlib import Path
import plistlib
import re
import shutil
import tempfile
import contextlib
from free_client import verify_free_client
from model import run, require, ReleaseError, atomic_json, file_digest

class Apple:
    def __init__(self,root,config):
        self.root=Path(root);self.config=config
    def signing(self):
        identity=self.config['developerID']
        require(identity and identity.startswith('Developer ID Application:'),'Configure Developer ID Application identity; Apple Development cannot distribute')
        team=re.search(r'\(([A-Z0-9]{10})\)$',identity)
        require(team is not None and team.group(1)==self.config['teamID'],'Developer ID certificate team differs from release teamID')
        found=run(['security','find-identity','-v','-p','codesigning']).decode()
        require('"'+identity+'"' in found,'Configured Developer ID is not available in Keychain')
        return identity
    def build(self,store,state,*,project=None,output=None):
        identity=self.signing()
        c=self.config
        require(c['sparklePublicKey'] and c['publicBaseURL'],'Configure Sparkle public key and download domain before a distributable build')
        from transport import url
        feed=url(c['publicBaseURL'],c['feedKey'])
        derived=run([self.root/'dev','storage','path','mac'],self.root).decode().strip()
        output = store.path if output is None else output
        archive=output/'Spira.xcarchive';export=output/'export'
        require(not archive.exists() and not export.exists(),'Archive output already exists; inspect before rebuilding')
        settings=['CODE_SIGN_STYLE=Manual',f'CODE_SIGN_IDENTITY={identity}',f'DEVELOPMENT_TEAM={c["teamID"]}',f'MARKETING_VERSION={state["version"]}',f'CURRENT_PROJECT_VERSION={state["build"]}','ENABLE_HARDENED_RUNTIME=YES','CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO','ENABLE_TESTABILITY=NO','COPY_PHASE_STRIP=YES','STRIP_INSTALLED_PRODUCT=YES','DEPLOYMENT_POSTPROCESSING=YES','STRIP_STYLE=non-global','DEBUG_INFORMATION_FORMAT=dwarf-with-dsym',f'ARCHS={" ".join(c["architectures"])}','ONLY_ACTIVE_ARCH=NO',f'SPIRA_UPDATE_FEED_URL={feed}',f'SPIRA_UPDATE_PUBLIC_KEY={c["sparklePublicKey"]}']
        run([self.root/'dev','storage','exec','mac','--','xcodebuild','-project',project or self.root/'Spira.xcodeproj','-scheme','Spira','-configuration','Release','-destination','generic/platform=macOS','-derivedDataPath',derived,'-archivePath',archive,'archive',*settings],self.root,timeout=1800)
        options=output/'ExportOptions.plist'
        options.write_bytes(plistlib.dumps({'method':'developer-id','teamID':c['teamID'],'signingStyle':'manual','signingCertificate':identity,'destination':'export'}))
        run([self.root/'dev','storage','exec','mac','--','xcodebuild','-exportArchive','-archivePath',archive,'-exportPath',export,'-exportOptionsPlist',options],self.root,timeout=900)
        app=export/'Spira.app';self.verify_app(app,state)
        staging=output/'dmg-staging';staging.mkdir()
        run(['ditto',app,staging/'Spira.app'])
        dmg=output/f'Spira-{state["candidate"]}.dmg'
        from dmg import package
        package(self.root,staging,dmg)
        run(['codesign','--sign',identity,'--timestamp',dmg])
        return dmg
    def verify_app(self,app,state):
        c=self.config
        run(['codesign','--verify','--deep','--strict',app])
        self.verify_signature(app)
        helper=app/'Contents/Helpers/SpiraSettings.app'
        require(helper.is_dir(),'Missing Settings helper')
        self.verify_signature(helper)
        helper_info=plistlib.loads((helper/'Contents/Info.plist').read_bytes())
        require(helper_info.get('CFBundleIdentifier')==c['bundleID']+'.settings','Wrong Settings helper bundle ID')
        for key in ('CFBundleShortVersionString','CFBundleVersion'):
            require(helper_info.get(key)==str(state['version'] if key=='CFBundleShortVersionString' else state['build']),f'Settings helper plist mismatch: {key}')
        helper_arches=run(['lipo','-archs',helper/'Contents/MacOS/SpiraSettings']).decode().split()
        require(set(helper_arches)==set(c['architectures']),'Settings helper architecture mismatch')
        verify_free_client(self.root,app,exported=True)
        self.verify_author_cli(app,state)
        info=plistlib.loads((app/'Contents/Info.plist').read_bytes())
        for key,value in [('CFBundleIdentifier',c['bundleID']),('CFBundleShortVersionString',state['version']),('CFBundleVersion',str(state['build'])),('LSMinimumSystemVersion',c['minimumSystemVersion']),('SUPublicEDKey',c['sparklePublicKey'])]:
            require(info.get(key)==value,f'App plist mismatch: {key}')
        from transport import url
        require(info.get('SUFeedURL')==url(c['publicBaseURL'],c['feedKey']),'Wrong embedded feed URL')
        arches=run(['lipo','-archs',app/'Contents/MacOS/Spira']).decode().split()
        require(set(arches)==set(c['architectures']),'Architecture mismatch')
    def verify_author_cli(self,app,state):
        cli=app/'Contents/Helpers/spira'
        require(cli.is_file() and not cli.is_symlink(),'Missing bundled author CLI')
        self.verify_signature(cli,expected_identifier=self.config['bundleID']+'.cli')
        require(set(run(['lipo','-archs',cli]).decode().split())==set(self.config['architectures']),'Author CLI architecture mismatch')
        version=json.loads(run([cli,'version','--json']))
        require(version.get('buildFlavor')=='app-bundled' and version.get('cliProtocolVersion')==3,'Wrong author CLI build surface')
        require(version.get('appVersion')==state['version'] and version.get('appBuild')==str(state['build']),'Author CLI App version mismatch')
        require(version.get('bundleIdentifier')==self.config['bundleID'],'Author CLI bundle mismatch')
        capabilities=json.loads(run([cli,'capabilities','--json']))
        commands={item['name'] for item in capabilities.get('commands',[])}
        require({'cli.install','cli.status','cli.uninstall','extension.validate','extension.pack'}.issubset(commands),'Incomplete author CLI')
        require(not any(name.startswith(('config.','gesture.','raycast.')) for name in commands),'Internal commands leaked into author CLI')
        schema_root=app/'Contents/Resources/CLI/Schemas'
        names={'extension-manifest.schema.json','extension-gesture.schema.json','extension-package.schema.json'}
        require(all((schema_root/name).is_file() and not (schema_root/name).is_symlink() for name in names),'Missing bundled CLI schemas')
        schemas=json.loads(run([cli,'extension','schema','--json']))
        require(names.issubset(schemas.get('schemas',{})),'Author CLI cannot load its bundled schemas')
        require((app/'Contents/Resources/CLI/LICENSE').is_file(),'Missing author CLI license')

    def verify_signature(self,app,expected_identifier=None):
        """Inspect each owned executable; deep verification alone does not enforce its policy."""
        import subprocess
        run(['codesign','--verify','--strict',app])
        p=subprocess.run(['codesign','-dv','--verbose=4',str(app)],capture_output=True,timeout=30)
        require(p.returncode==0,'Cannot inspect App signing')
        details=p.stderr.decode()
        require(f'TeamIdentifier={self.config["teamID"]}' in details and 'Authority=Developer ID Application:' in details,'Wrong distribution signing identity')
        if expected_identifier is not None:
            require(('Identifier='+expected_identifier+'\n') in details,'Wrong executable signing identifier')
        require(re.search(r'flags=.*\bruntime\b',details) is not None,'Missing Hardened Runtime')
        ent=run(['codesign','-d','--entitlements',':-',app])
        entitlements=plistlib.loads(ent) if ent.strip() else {}
        for key in ('get-task-allow','cs.debugger','cs.disable-library-validation','cs.allow-jit',
                    'cs.allow-unsigned-executable-memory','cs.disable-executable-page-protection',
                    'cs.allow-dyld-environment-variables'):
            require(not entitlements.get('com.apple.security.'+key,False),f'Unsafe release entitlement: {key}')
    def notarize(self,store,state,reconcile_id=None,*,wait=False):
        profile=self.config['notaryProfile'];require(profile,'Configure notaryProfile')
        step=state['steps'].get('notarize',{})
        submission=step.get('details',{}).get('submissionID')
        if reconcile_id:
            require(step.get('status')=='pending' and not submission,'Reconciliation only applies to an unknown submission')
            require(re.fullmatch(r'[a-fA-F0-9-]{36}',reconcile_id) is not None,'Invalid submission UUID')
            info=json.loads(run(['xcrun','notarytool','info',reconcile_id,'--keychain-profile',profile,'--output-format','json']))
            require(info.get('name')==Path(state['artifact']['file']).name,'Reconciled submission filename mismatch')
            submission=reconcile_id
            store.pending(state,'notarize',{**step['details'],'submissionID':submission})
        if not submission:
            require(step.get('status')!='pending','Submission outcome unknown: reconcile with notarytool history before retry')
            store.pending(state,'notarize',{'submittedSHA256':file_digest(store.artifact(state))})
            data=json.loads(run(['xcrun','notarytool','submit',store.artifact(state),'--keychain-profile',profile,'--output-format','json'],timeout=180))
            submission=data['id']
            store.pending(state,'notarize',{'submissionID':submission,'submittedSHA256':file_digest(store.artifact(state))})
        data=json.loads(run(['xcrun','notarytool','info',submission,'--keychain-profile',profile,'--output-format','json']))
        if wait and data['status']=='In Progress':
            data=json.loads(run(['xcrun','notarytool','wait',submission,'--keychain-profile',profile,
                                 '--timeout','10m','--output-format','json'],timeout=620))
        require(data['status']=='Accepted',f'Notarization {data["status"]}; query same submission {submission}, do not resubmit')
        log=json.loads(run(['xcrun','notarytool','log',submission,'--keychain-profile',profile]))
        require(log.get('sha256')==state['steps']['notarize']['details']['submittedSHA256'],'Apple submission does not match submitted bytes')
        dmg=store.path/state['artifact']['file']
        if file_digest(dmg)!=state['artifact']['sha256']:
            # Recover a successful staple interrupted before evidence was saved.
            run(['codesign','--verify','--strict',dmg]);run(['xcrun','stapler','validate',dmg])
        else:
            run(['xcrun','stapler','staple',dmg]);run(['xcrun','stapler','validate',dmg])
        return submission,dmg
    def verify_dmg(self,store,state):
        dmg=store.artifact(state)
        run(['codesign','--verify','--strict',dmg]);run(['xcrun','stapler','validate',dmg])
        run(['spctl','--assess','--type','open','--context','context:primary-signature',dmg])
        with tempfile.TemporaryDirectory(prefix='spira-dmg-') as temp:
            mount=Path(temp)/'mount';mount.mkdir()
            run(['hdiutil','attach','-readonly','-nobrowse','-mountpoint',mount,dmg])
            try:
                require((mount/'Applications').is_symlink() and (mount/'Applications').resolve()==Path('/Applications'),'Missing Applications link')
                self.verify_app(mount/'Spira.app',state)
            finally: run(['hdiutil','detach',mount])
