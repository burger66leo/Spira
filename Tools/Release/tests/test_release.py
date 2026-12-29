"""Release failure boundaries using isolated repositories and in-memory service state."""
import contextlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import release
from model import ReleaseError,Store,atomic_json,canonical,digest,contained,lock,validate
from transport import ConditionalConflict,R2,NS,edit_feed,parse_feed,verify_public_release_file
ROOT=Path(__file__).resolve().parents[3]

def copy_release_fixture(root):
    # Never copy a maintainer's Apple or hosting configuration into test trees.
    shutil.copytree(ROOT/'release', root/'release',
                    ignore=shutil.ignore_patterns('config.json', 'rehearsal.json'))
    folder = root/'release/distribution'
    for name in ('config', 'rehearsal'):
        shutil.copyfile(folder/(name+'.example.json'), folder/(name+'.json'))


class ReleaseFixture(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        shutil.copytree(ROOT/'Tools/Release/schemas',self.root/'Tools/Release/schemas')
        copy_release_fixture(self.root)
        # Fixture build identity stays fixed when the real product advances.
        metadata=self.root/'release/distribution/versions/0.1.0/release.json'
        data=json.loads(metadata.read_text());data['build']=1
        atomic_json(metadata,data)
        (self.root/'project.yml').write_text("    MARKETING_VERSION: '0.1.0'\n    CURRENT_PROJECT_VERSION: 1\n")
        self.config=release.config(self.root)
        self.store=Store(self.root,'0.1.0-1')
        self.snap={'commit':'a'*40,'inputs':'b'*64,'toolchain':'Xcode fixture','dirty':False}
        self.state={'schemaVersion':1,'candidate':'0.1.0-1','version':'0.1.0','build':1,'source':self.snap,'configDigest':digest(canonical(self.config)),'promotable':True,'artifact':None,'steps':{},'integrity':''}
        self.store.save(self.state)

class ReleaseTests(ReleaseFixture):
    def test_corrupted_receipt_rejected(self):
        data=json.loads(self.store.state_path.read_text());data['promotable']=False
        atomic_json(self.store.state_path,data)
        with self.assertRaisesRegex(ReleaseError,'corrupted'):self.store.load()
    def test_missing_prerequisite_rejected(self):
        with self.assertRaisesRegex(ReleaseError,'Prerequisite'):self.store.need(self.state,'verify')
    def test_paths_cannot_escape_or_follow_symlink(self):
        with self.assertRaises(ReleaseError):contained(self.store.path,'../../secrets')
        (self.store.path/'escape').symlink_to(self.root)
        with self.assertRaises(ReleaseError):contained(self.store.path,'escape/project.yml')
    def test_artifact_tamper_rejected(self):
        p=self.store.path/'test.dmg';p.write_bytes(b'archive')
        self.state['artifact']=release.artifact_info(self.store,p);self.store.save(self.state)
        p.write_bytes(b'changed')
        with self.assertRaisesRegex(ReleaseError,'changed'):self.store.artifact(self.state)
    def test_source_drift_rejected(self):
        with patch('model.source',return_value={**self.snap,'inputs':'c'*64}):
            with self.assertRaisesRegex(ReleaseError,'changed'):self.store.matched(self.state)
    def test_config_drift_rejected(self):
        with patch('model.source',return_value=self.snap):
            with self.assertRaisesRegex(ReleaseError,'config changed'):
                release.input_match(self.root,self.store,self.state,{**self.config,'notaryProfile':'another'})
    def test_schema_rejects_unknown_fields_and_bool_build(self):
        with self.assertRaises(ReleaseError):validate(self.root,'config',{**self.config,'secret':'oops'})
        data=release.version_inputs(self.root);data['build']=True
        with self.assertRaises(ReleaseError):validate(self.root,'release',data)
    def test_version_drift(self):
        (self.root/'project.yml').write_text("    MARKETING_VERSION: '0.1.0'\n    CURRENT_PROJECT_VERSION: 2\n")
        with self.assertRaisesRegex(ReleaseError,'drift'):release.version_inputs(self.root)
    def test_writer_lock_blocks_second_writer(self):
        with lock(self.store.path/'.lock'):
            with self.assertRaisesRegex(ReleaseError,'BUSY'):
                with lock(self.store.path/'.lock'):pass
    def test_dirty_source_check_does_not_run_builds(self):
        with patch('release.source',return_value={**self.snap,'dirty':True}),patch('release.run') as runner,contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(release.main(['check','--validate-only'],self.root),1)
            runner.assert_not_called()
    def test_validate_only_does_not_record_qualification(self):
        before=self.store.state_path.read_bytes()
        with patch('release.source',return_value=self.snap),contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(release.main(['check','--validate-only'],self.root),0)
        self.assertEqual(before,self.store.state_path.read_bytes())
    def test_failed_check_can_resume_only_matching_inputs(self):
        self.state['steps']['check']={'status':'failed','time':'2026-01-01T00:00:00+00:00','details':{}}
        self.store.save(self.state)
        with patch('release.source',return_value=self.snap),patch('model.source',return_value=self.snap),patch('release.run',return_value=b''),contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(release.main(['check'],self.root),0)
        self.assertEqual(self.store.load()['steps']['check']['status'],'succeeded')

    def test_interrupted_build_retries_without_overwriting_existing_outputs(self):
        self.store.success(self.state, 'check')
        self.store.pending(self.state, 'build')
        old_archive = self.store.path / 'Spira.xcarchive'
        old_archive.mkdir()

        def build(store, state, *, output):
            self.assertNotEqual(output, store.path)
            self.assertEqual(output.parent, store.path)
            dmg = output / 'test.dmg'
            dmg.write_bytes(b'retried archive')
            return dmg

        with patch('model.source', return_value=self.snap), patch('release.Apple') as apple, contextlib.redirect_stdout(io.StringIO()):
            apple.return_value.build.side_effect = build
            self.assertEqual(release.main(['build', '--retry-build'], self.root), 0)
        self.assertTrue(old_archive.is_dir())
        saved = self.store.load()
        self.assertEqual(saved['steps']['build']['status'], 'succeeded')
        self.assertEqual(self.store.artifact(saved).read_bytes(), b'retried archive')

    def test_verify_resumes_renamed_metadata_from_pending_receipt(self):
        dmg = self.store.path / 'test.dmg'
        dmg.write_bytes(b'archive')
        self.state['artifact'] = release.artifact_info(self.store, dmg)
        tools = self.root / '.build/release-tools' / f'Sparkle-{self.config["sparkleVersion"]}' / 'bin'
        tools.mkdir(parents=True)
        (tools / 'generate_appcast').touch()
        atomic_json(self.root / 'Tools/Release/sparkle-tools.json', {'tools':{}})
        final = self.store.path / 'updates'
        final.mkdir()
        appcast = final / 'appcast.xml'
        appcast.write_bytes(b'checked metadata')
        details = {'sha256': self.state['artifact']['sha256'],
                   'files': {'updates/appcast.xml': digest(appcast.read_bytes())}}
        self.store.pending(self.state, 'verify', details)
        with patch('release.run') as runner:
            self.assertEqual(release.verify_sparkle(self.store, self.store.load(), self.config), details)
            appcast.write_bytes(b'tampered')
            with self.assertRaisesRegex(ReleaseError, 'Verified metadata changed'):
                release.verify_sparkle(self.store, self.store.load(), self.config)
            runner.assert_not_called()
    def test_public_upload_without_manual_qualification_never_writes(self):
        self.state['steps']['verify']={'status':'succeeded','time':'2026-01-01T00:00:00+00:00','details':{}}
        p=self.store.path/'test.dmg';p.write_bytes(b'archive');self.state['artifact']=release.artifact_info(self.store,p)
        with patch('release.R2') as remote:
            with self.assertRaises(ReleaseError):release.upload(self.store,self.state,self.config,'public')
            remote.assert_not_called()
    def test_qualification_for_other_digest_rejected(self):
        self.state['artifact']={'file':'a','sha256':'c'*64,'size':1}
        record={'schemaVersion':1,'candidate':'0.1.0-1','sha256':'d'*64,'sourceVersion':'0.0.9','sourceBuild':1,'targetVersion':'0.1.0','targetBuild':2,'machine':'test','os':'26.0','observedAt':'2026-10-05T00:00:00+00:00','scenarios':[{'scenario':'clean-install','result':'passed','evidence':'observed.txt'}]}
        p=self.root/'observations.json';atomic_json(p,record)
        with self.assertRaisesRegex(ReleaseError,'another artifact'):release.qualification(self.store,self.state,p)

    def test_free_upgrade_requires_the_frozen_build_and_each_recovery_check(self):
        self.assertEqual(release.FREE_UPGRADE_SCENARIOS, {"backup-restore", "sleep-wake-reconnect"})
        baseline={'version':'27.4.1','build':15,'sha256':'f'*64}
        self.state.update(version='27.5.0',build=16,candidate='27.5.0-16',
                          artifact={'file':'fixture','sha256':'c'*64,'size':1})
        self.state['steps']['verify']={'status':'succeeded','time':'2026-10-01T00:00:00+00:00',
                                      'details':{'freeUpgradeFrom':baseline}}
        (self.root/'observation.txt').write_text('Isolated test fixture')
        scenarios=[{'scenario':name,'result':'passed','evidence':'observation.txt'}
                   for name in sorted(release.SCENARIOS | release.FREE_UPGRADE_SCENARIOS)]
        record={'schemaVersion':1,'candidate':self.state['candidate'],'sha256':'c'*64,
                'sourceVersion':'27.4.1','sourceBuild':15,'sourceSHA256':'f'*64,
                'targetVersion':'27.5.0','targetBuild':16,'machine':'test','os':'26.0',
                'observedAt':'2026-10-05T00:00:00+00:00','scenarios':scenarios}
        path=self.root/'observations.json'
        for change in ({'sourceVersion':'27.4.0'},{'sourceBuild':14},{'sourceSHA256':'d'*64}):
            atomic_json(path,{**record,**change})
            with self.assertRaisesRegex(ReleaseError,'verified predecessor'):
                release.qualification(self.store,self.state,path)
        atomic_json(path,{**record,'scenarios':scenarios[:-1]})
        with self.assertRaisesRegex(ReleaseError,'every required scenario'):
            release.qualification(self.store,self.state,path)
        for row in scenarios:
            if row['scenario'] not in release.FREE_UPGRADE_SCENARIOS: continue
            row['result']='not-tested'
            atomic_json(path,record)
            with self.assertRaisesRegex(ReleaseError,'eligible release exception'):
                release.qualification(self.store,self.state,path,accept_untested=True)
            row['result']='passed'
        atomic_json(path,record)
        result=release.qualification(self.store,self.state,path)
        self.assertEqual(result['acceptanceExceptions'],[])
        self.assertEqual(len(result['evidence']),len(scenarios)+1)

        self.state.update(build=17,candidate='27.5.0-17')
        record.update(targetBuild=17,candidate='27.5.0-17')
        rows={r['scenario']:r for r in scenarios}
        rows['clean-install']['result']='not-tested'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'eligible release exception'):
            release.qualification(self.store,self.state,path,accept_untested=True)
        record['sha256']=self.state['artifact']['sha256']='ca33d28faee0e4653f42e4d0a22e2b8cb74cc4a1bd3706e129e1109627ecc2b1'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'eligible release exception'):
            release.qualification(self.store,self.state,path)
        result=release.qualification(self.store,self.state,path,accept_untested=True)
        self.assertEqual(result['acceptanceExceptions'],['clean-install'])
        rows['settings-preservation']['result']='not-tested'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'settings-preservation'):
            release.qualification(self.store,self.state,path,accept_untested=True)

    def test_free_upgrade_manifest_rejects_impossible_baselines(self):
        manifest=release.version_inputs(self.root)
        path=self.root/'release/distribution/versions/0.1.0/release.json'
        manifest['freeUpgradeFrom']={'version':'0.0.9','build':1,'sha256':'d'*64}
        atomic_json(path,manifest)
        with self.assertRaisesRegex(ReleaseError,'baseline must be older'):
            release.version_inputs(self.root)
        manifest['freeUpgradeFrom']['sha256']='short'
        atomic_json(path,manifest)
        with self.assertRaisesRegex(ReleaseError,'invalid format'):
            release.version_inputs(self.root)

    def test_qualified_exception_is_explicit_and_cannot_replace_the_update_or_a_failure(self):
        self.state['build']=2
        self.state['artifact']={'file':'a','sha256':'c'*64,'size':1}
        self.state['steps']['verify']={'status':'succeeded','time':'2026-10-01T00:00:00+00:00','details':{}}
        (self.root/'observed.txt').write_text('Retained observation or approved exception')
        scenarios=[{'scenario':name,'result':'passed','evidence':'observed.txt'} for name in sorted(release.SCENARIOS)]
        record={'schemaVersion':1,'candidate':self.state['candidate'],'sha256':'c'*64,'sourceVersion':'0.0.9',
                'sourceBuild':1,'targetVersion':'0.1.0','targetBuild':2,'machine':'test','os':'26.0',
                'observedAt':'2026-10-05T00:00:00+00:00','scenarios':scenarios}
        path=self.root/'observations.json'
        by_name={row['scenario']:row for row in scenarios}
        by_name['clean-install']['result']='not-tested'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'eligible release exception'):
            release.qualification(self.store,self.state,path)
        result=release.qualification(self.store,self.state,path,accept_untested=True)
        self.assertEqual(result['acceptanceExceptions'],['clean-install'])
        self.assertIn('qualification/clean-install.evidence',result['evidence'])

        by_name['old-to-new-update']['result']='not-tested'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'eligible release exception: old-to-new-update'):
            release.qualification(self.store,self.state,path,accept_untested=True)
        by_name['old-to-new-update']['result']='passed'
        by_name['clean-install']['result']='failed'
        atomic_json(path,record)
        with self.assertRaisesRegex(ReleaseError,'Manual scenario failed'):
            release.qualification(self.store,self.state,path,accept_untested=True)

class FeedTests(unittest.TestCase):
    def item(self,build,channel=None):
        p=ET.Element('item');ET.SubElement(p,f'{{{NS}}}version').text=str(build)
        ET.SubElement(p,'enclosure',{'url':f'https://example.com/{build}.dmg',f'{{{NS}}}edSignature':'signed','length':'42'})
        if channel:ET.SubElement(p,f'{{{NS}}}channel').text=channel
        return p
    def test_beta_promotion_reuses_archive_and_keeps_newer_entries(self):
        feed=edit_feed(None,self.item(2),2,'beta','promote')
        feed=edit_feed(feed,self.item(3),3,'stable','promote')
        original=parse_feed(feed).findall('channel/item')[1].find('enclosure').attrib
        feed=edit_feed(feed,self.item(2),2,'stable','promote')
        entries=parse_feed(feed).findall('channel/item')
        self.assertEqual(len(entries),2)
        selected=next(x for x in entries if x.findtext(f'{{{NS}}}version')=='2')
        self.assertIsNone(selected.find(f'{{{NS}}}channel'))
        self.assertEqual(selected.find('enclosure').attrib,original)
    def test_withdrawal_preserves_other_channels(self):
        feed=edit_feed(None,self.item(2),2,'beta','promote')
        feed=edit_feed(feed,self.item(3),3,'stable','promote')
        result=edit_feed(feed,None,2,'beta','withdraw')
        self.assertEqual([x.findtext(f'{{{NS}}}version') for x in parse_feed(result).findall('channel/item')],['3'])
    def test_stable_cannot_be_demoted(self):
        feed=edit_feed(None,self.item(2),2,'stable','promote')
        with self.assertRaises(ReleaseError):edit_feed(feed,self.item(2),2,'beta','promote')
    def test_entities_and_malformed_feed_rejected(self):
        for data in [b'<!DOCTYPE rss><rss/>',b'<rss>',b'<html/>']:
            with self.assertRaises(ReleaseError):parse_feed(data)

class MemoryR2(R2):
    def __init__(self):self.objects={};self.writes=0
    def get(self,key):return (self.objects[key],digest(self.objects[key])) if key in self.objects else (None,None)
    def put(self,key,data,content_type,cache,etag=None,absent=False):
        if absent and key in self.objects:raise ConditionalConflict('conditional conflict')
        if etag and self.get(key)[1]!=etag:raise ConditionalConflict('conditional conflict')
        self.objects[key]=data;self.writes+=1
    def delete(self,key):self.objects.pop(key,None)

class TransportTests(unittest.TestCase):
    def test_mismatched_public_file_without_stale_cache_evidence_never_purges(self):
        key='spira/releases/27.4.1-15/release-notes.zh-Hant.html'
        public_url='https://downloads.prizm.com.tw/'+key
        for cache_status,origin,fresh,reason in [
            ('MISS',b'good',b'good','without a cached response'),
            ('HIT',b'wrong',b'good','R2 origin differs'),
            ('HIT',b'good',b'wrong','Fresh public file still differs'),
        ]:
            with (
                self.subTest(reason=reason),
                patch('transport.fetch_response',side_effect=[(b'wrong',cache_status),(fresh,'MISS')]),
                patch('transport.run') as run,
            ):
                r=MemoryR2()
                r.objects[key]=origin
                with self.assertRaisesRegex(ReleaseError,reason):
                    verify_public_release_file(r,key,public_url,digest(b'good'))
                run.assert_not_called()

    def test_purge_does_not_pass_if_the_exact_public_url_keeps_serving_wrong_bytes(self):
        key='spira/releases/27.4.1-15/release-notes.zh-Hant.html'
        public_url='https://downloads.prizm.com.tw/'+key
        r=MemoryR2()
        r.objects[key]=b'good'
        responses=[(b'wrong','HIT'),(b'good','MISS')]+[(b'wrong','HIT')]*4
        with (
            patch('transport.fetch_response',side_effect=responses),
            patch('transport.shutil.which',return_value='/tools/spira-cache-purge'),
            patch('transport.run') as run,
            patch('transport.time.sleep'),
            contextlib.redirect_stdout(io.StringIO()),
            self.assertRaisesRegex(ReleaseError,'after cache purge'),
        ):
            verify_public_release_file(r,key,public_url,digest(b'good'))
        run.assert_called_once_with(['/tools/spira-cache-purge',public_url,'--confirm'],timeout=30)

    def test_release_notes_disallow_edge_html_transforms(self):
        r=MemoryR2()
        with patch.object(r,'put',wraps=r.put) as put:
            r.immutable('release-notes.en.html',b'<p>Notes</p>','text/html; charset=utf-8')
        self.assertIn('no-transform',put.call_args.args[3])

    def test_idempotence_and_conflict(self):
        r=MemoryR2();r.immutable('app.dmg',b'bytes','application/octet-stream')
        r.immutable('app.dmg',b'bytes','application/octet-stream');self.assertEqual(r.writes,1)
        with self.assertRaises(ReleaseError):r.immutable('app.dmg',b'other','application/octet-stream')
    def test_unknown_upload_reconciles_matching_bytes(self):
        class TimeoutR2(MemoryR2):
            def put(self,*args,**kwargs):
                super().put(*args,**kwargs);raise ReleaseError('timeout')
        r=TimeoutR2();r.immutable('a',b'bytes','application/octet-stream');self.assertEqual(r.writes,1)
    def test_cross_host_publisher_serialization(self):
        r=MemoryR2()
        with r.publisher('feed'):
            with self.assertRaises(ReleaseError):
                with r.publisher('feed'):pass
        self.assertIsNone(r.get('feed.publisher-lock')[0])
    def test_conditional_feed_write_rejects_concurrent_change(self):
        r=MemoryR2();r.objects['feed']=b'old';_,etag=r.get('feed');r.objects['feed']=b'newer'
        with self.assertRaises(ReleaseError):r.put('feed',b'ours','application/xml','no-cache',etag=etag)
        self.assertEqual(r.objects['feed'],b'newer')


class PublicationTests(ReleaseFixture):
    def setUp(self):
        super().setUp()
        self.config['publicBaseURL']='https://downloads.prizm.com.tw'
        self.config['targets']={'public':{'accountID':'a'*32,'bucket':'releases','profile':'r2','access':'public'}}
        self.state['configDigest']=digest(canonical(self.config))
        dmg=self.store.path/'Spira-0.1.0-1.dmg';dmg.write_bytes(b'signed candidate fixture')
        self.state['artifact']=release.artifact_info(self.store,dmg)
        updates=self.store.path/'updates';updates.mkdir()
        shutil.copy2(dmg,updates/dmg.name)
        feed=edit_feed(None,FeedTests().item(1),1,'stable','promote')
        (updates/'appcast.xml').write_bytes(feed)
        for locale in ['en','zh-Hans','zh-Hant']:(updates/f'release-notes.{locale}.html').write_text('notes fixture')
        for step in ['check','reserve','build','notarize','verify','qualify','upload-public']:
            self.state['steps'][step]={'status':'succeeded','time':'2026-10-05T00:00:00+00:00','details':{}}
        (self.store.path/'observed.txt').write_text('fixture observation')
        self.state['steps']['qualify']['details']={'sha256':self.state['artifact']['sha256'],'evidence':{'observed.txt':release.file_digest(self.store.path/'observed.txt')}}
        self.state['steps']['verify']['details']={'files':{str(p.relative_to(self.store.path)):release.file_digest(p) for p in updates.iterdir()}}
        self.store.save(self.state)
        self.remote=MemoryR2()
        for p in updates.iterdir():
            if p.name!='appcast.xml':self.remote.objects[release.candidate_key(self.state)+'/'+p.name]=p.read_bytes()
    def plan(self,operation='promote'):
        from types import SimpleNamespace
        with patch('release.R2',return_value=self.remote):
            result=release.prepare(self.store,self.state,self.config,SimpleNamespace(channel='stable',operation=operation))
        return Path(result['plan'])
    def public_fetch(self,url):
        return self.remote.objects[url.removeprefix(self.config['publicBaseURL']+'/')]
    def test_public_upload_clears_one_stale_file_and_promotion_reuses_verified_bytes(self):
        stale_url=self.config['publicBaseURL']+'/'+release.candidate_key(self.state)+'/release-notes.zh-Hant.html'
        received=[]
        def public_file(url):
            received.append(url)
            if url==stale_url and received.count(url)<=2:
                return b'stale bytes','HIT'
            return self.public_fetch(url.split('?')[0]),'MISS'
        with (
            patch('release.R2',return_value=self.remote),
            patch('release.fetch',side_effect=self.public_fetch),
            patch('transport.fetch_response',side_effect=public_file),
            patch('transport.shutil.which',return_value='/tools/spira-cache-purge'),
            patch('transport.run') as run,
            patch('transport.time.sleep'),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            release.upload(self.store,self.state,self.config,'public')
            plan=self.plan()
            release.publish(self.store,self.state,self.config,plan,'promote','stable')
        run.assert_called_once_with(['/tools/spira-cache-purge',stale_url,'--confirm'],timeout=30)
        self.assertEqual(received.count(stale_url),4)
        self.assertEqual(sum(url.startswith(stale_url+'?spira_verify=') for url in received),1)
        self.assertIsNotNone(self.remote.get(self.config['feedKey'])[0])

    def test_changed_remote_feed_refuses_stale_plan(self):
        plan=self.plan();self.remote.objects[self.config['feedKey']]=edit_feed(None,FeedTests().item(3),3,'stable','promote')
        old=self.remote.objects[self.config['feedKey']]
        with patch('release.R2',return_value=self.remote),patch('release.fetch',side_effect=self.public_fetch):
            with self.assertRaisesRegex(ReleaseError,'Remote feed changed'):
                release.publish(self.store,self.state,self.config,plan,'promote','stable')
        self.assertEqual(self.remote.objects[self.config['feedKey']],old)
    def test_interrupted_publication_resumes_after_origin_write(self):
        plan=self.plan()
        def fail_feed(url):
            if url.endswith('appcast.xml'):raise ReleaseError('CDN unavailable')
            return self.public_fetch(url)
        with (
            patch('release.R2',return_value=self.remote),
            patch('release.fetch',side_effect=fail_feed),
            patch('transport.fetch_response',side_effect=lambda url:(self.public_fetch(url),'HIT')),
        ):
            with self.assertRaisesRegex(ReleaseError,'unavailable'):
                release.publish(self.store,self.state,self.config,plan,'promote','stable')
        self.assertEqual(self.store.load()['steps']['promote-stable']['status'],'pending')
        feed=self.remote.objects[self.config['feedKey']]
        with patch('release.R2',return_value=self.remote),patch('release.fetch',side_effect=self.public_fetch):
            result=release.publish(self.store,self.state,self.config,plan,'promote','stable')
        self.assertEqual(feed,self.remote.objects[self.config['feedKey']])
        self.assertIn('not observed',result['websiteStatus'])
        handoff=json.loads((self.store.path/result['handoff']).read_text())
        self.assertEqual(handoff['schemaVersion'],2)
        self.assertEqual(handoff['sourceRevision'],self.state['source']['commit'])
        self.assertEqual(handoff['sha256'],self.state['artifact']['sha256'])
        checksum=handoff.pop('handoffDigest')
        self.assertEqual(checksum,digest(canonical(handoff)))
    def test_mutated_manual_evidence_blocks_publication(self):
        (self.store.path/'observed.txt').write_text('altered')
        with self.assertRaisesRegex(ReleaseError,'evidence changed'):
            self.plan()
    def test_withdrawal_still_works_when_local_archive_is_damaged(self):
        self.remote.objects[self.config['feedKey']]=edit_feed(None,FeedTests().item(1),1,'stable','promote')
        self.state['steps']['promote-stable']={'status':'succeeded','time':'2026-10-05T00:00:00+00:00','details':{}}
        self.store.save(self.state)
        self.store.artifact(self.state).write_bytes(b'damaged')
        plan=self.plan('withdraw')
        with patch('release.R2',return_value=self.remote),patch('release.fetch',side_effect=self.public_fetch):
            release.publish(self.store,self.state,self.config,plan,'withdraw','stable')
        self.assertEqual(parse_feed(self.remote.objects[self.config['feedKey']]).findall('channel/item'),[])

class AppleTests(ReleaseFixture):
    def test_development_identity_cannot_be_used_for_distribution(self):
        from apple import Apple
        self.config['developerID']='Apple Development: test'
        with self.assertRaisesRegex(ReleaseError,'Developer ID'):
            Apple(self.root,self.config).signing()
    def test_certificate_team_mismatch_stops_before_build(self):
        from apple import Apple
        self.config['teamID']='L9TL7AU3YP'
        self.config['developerID']='Developer ID Application: Fixture (MOCKTEAM01)'
        with patch('apple.run') as runner:
            with self.assertRaisesRegex(ReleaseError,'team differs'):
                Apple(self.root,self.config).signing()
            runner.assert_not_called()

    def test_distribution_archive_uses_manual_signing_for_package_products(self):
        from apple import Apple
        adapter=Apple(self.root,self.config)
        commands=[]
        def execute(args,*positional,**kwargs):
            commands.append([str(value) for value in args])
            if args[1:]==['storage','path','mac']: return str(self.root/'derived').encode()
            return b''
        with patch.object(adapter,'signing',return_value='Developer ID Application: Fixture'),patch.object(adapter,'verify_app'),patch('apple.run',side_effect=execute),patch('dmg.package'):
            adapter.build(self.store,self.state)
        archive=next(command for command in commands if 'archive' in command)
        self.assertIn('CODE_SIGN_STYLE=Manual',archive)
        self.assertIn('ENABLE_TESTABILITY=NO',archive)
        self.assertIn('DEPLOYMENT_POSTPROCESSING=YES',archive)
        self.assertIn('SPIRA_UPDATE_FEED_URL='+self.config['publicBaseURL']+'/'+self.config['feedKey'],archive)
        self.assertIn('SPIRA_UPDATE_PUBLIC_KEY='+self.config['sparklePublicKey'],archive)

    def test_owned_executable_rejects_unsafe_entitlements(self):
        from apple import Apple
        import plistlib
        app=self.root/'SpiraSettings.app'
        details=f'Authority=Developer ID Application: Fixture\nTeamIdentifier={self.config["teamID"]}\nflags=0x10000(runtime)\n'.encode()
        for key in ('get-task-allow','cs.debugger','cs.disable-library-validation','cs.allow-jit',
                    'cs.allow-unsigned-executable-memory','cs.disable-executable-page-protection',
                    'cs.allow-dyld-environment-variables'):
            with self.subTest(key=key),patch('apple.run',side_effect=[b'',plistlib.dumps({'com.apple.security.'+key:True})]),patch('subprocess.run',return_value=subprocess.CompletedProcess([],0,b'',details)):
                with self.assertRaisesRegex(ReleaseError,'Unsafe release entitlement'):
                    Apple(self.root,self.config).verify_signature(app)

    def test_owned_executable_requires_runtime_flag_and_distribution_team(self):
        from apple import Apple
        good=f'Authority=Developer ID Application: Fixture\nTeamIdentifier={self.config["teamID"]}\nflags=0x10000(runtime)\n'
        for details, message in ((good.replace('flags=0x10000(runtime)','path=/runtime/fixture'),'Hardened Runtime'),
                                 (good.replace(self.config['teamID'],'WRONGTEAM0'),'identity'),
                                 (good.replace('Developer ID Application:','Apple Development:'),'identity')):
            with self.subTest(message=message),patch('apple.run',return_value=b''),patch('subprocess.run',return_value=subprocess.CompletedProcess([],0,b'',details.encode())):
                with self.assertRaisesRegex(ReleaseError,message):
                    Apple(self.root,self.config).verify_signature(self.root/'SpiraSettings.app')
        with patch('apple.run',return_value=b''),patch('subprocess.run',return_value=subprocess.CompletedProcess([],0,b'',good.encode())):
            Apple(self.root,self.config).verify_signature(self.root/'SpiraSettings.app')

    def test_embedded_helper_is_independently_inspected(self):
        from apple import Apple
        import plistlib
        app=self.root/'Spira.app';helper=app/'Contents/Helpers/SpiraSettings.app'
        (helper/'Contents').mkdir(parents=True)
        helper_info={'CFBundleIdentifier':self.config['bundleID']+'.settings',
                     'CFBundleShortVersionString':'0.1.0','CFBundleVersion':'1'}
        (helper/'Contents/Info.plist').write_bytes(plistlib.dumps(helper_info))
        adapter=Apple(self.root,self.config)
        with patch('apple.run',return_value=b''),patch.object(adapter,'verify_signature',side_effect=[None,ReleaseError('Unsafe helper')]) as inspect:
            with self.assertRaisesRegex(ReleaseError,'Unsafe helper'):
                adapter.verify_app(app,self.state)
            self.assertEqual(inspect.call_args_list[0].args,(app,))
            self.assertEqual(inspect.call_args_list[1].args,(helper,))
        with patch('apple.run',return_value=b''),patch.object(adapter,'verify_signature'):
            helper_info['CFBundleIdentifier']='other.settings'
            (helper/'Contents/Info.plist').write_bytes(plistlib.dumps(helper_info))
            with self.assertRaisesRegex(ReleaseError,'helper bundle ID'):
                adapter.verify_app(app,self.state)

    def test_bundled_author_cli_has_independent_signature_architecture_and_version_checks(self):
        from apple import Apple
        app=self.root/'Spira.app';cli=app/'Contents/Helpers/spira'
        cli.parent.mkdir(parents=True);cli.write_bytes(b'fixture executable')
        resources=app/'Contents/Resources/CLI';(resources/'Schemas').mkdir(parents=True)
        names={'extension-manifest.schema.json','extension-gesture.schema.json','extension-package.schema.json'}
        for name in names:(resources/'Schemas'/name).write_text('{}')
        (resources/'LICENSE').write_text('MIT')
        adapter=Apple(self.root,self.config)
        version={'buildFlavor':'app-bundled','cliProtocolVersion':3,'appVersion':self.state['version'],
                 'appBuild':str(self.state['build']),'bundleIdentifier':self.config['bundleID']}
        commands=['cli.install','cli.status','cli.uninstall','extension.validate','extension.pack']
        def respond(args,**kwargs):
            if args[0]=='lipo':return ' '.join(self.config['architectures']).encode()
            if args[1]=='version':return json.dumps(version).encode()
            if args[1]=='capabilities':return json.dumps({'commands':[{'name':x} for x in commands]}).encode()
            return json.dumps({'schemas':dict.fromkeys(names,{})}).encode()
        with patch.object(adapter,'verify_signature') as signing,patch('apple.run',side_effect=respond):
            adapter.verify_author_cli(app,self.state)
            signing.assert_called_once_with(cli,expected_identifier=self.config['bundleID']+'.cli')
            version['cliProtocolVersion']=1
            with self.assertRaisesRegex(ReleaseError,'Wrong author CLI build surface'):
                adapter.verify_author_cli(app,self.state)
            version['cliProtocolVersion']=3
        version['appBuild']='wrong'
        with patch.object(adapter,'verify_signature'),patch('apple.run',side_effect=respond):
            with self.assertRaisesRegex(ReleaseError,'CLI App version mismatch'):adapter.verify_author_cli(app,self.state)
        version['appBuild']=str(self.state['build']);commands.append('config.apply')
        with patch.object(adapter,'verify_signature'),patch('apple.run',side_effect=respond):
            with self.assertRaisesRegex(ReleaseError,'Internal commands leaked'):adapter.verify_author_cli(app,self.state)
        cli.unlink()
        with self.assertRaisesRegex(ReleaseError,'Missing bundled author CLI'):adapter.verify_author_cli(app,self.state)

    def test_pending_submission_is_queried_without_resubmission(self):
        from apple import Apple
        p=self.store.path/'Spira-0.1.0-1.dmg';p.write_bytes(b'original')
        self.state['artifact']=release.artifact_info(self.store,p)
        self.config['notaryProfile']='fixture'
        self.store.pending(self.state,'notarize',{'submissionID':'id','submittedSHA256':release.file_digest(p)})
        commands=[]
        def apple_run(args,**kwargs):
            commands.append(args)
            if 'info' in args:return b'{"status":"In Progress"}'
            if 'wait' in args:
                self.assertIn('id', args)
                self.assertEqual(self.store.load()['steps']['notarize']['details']['submissionID'], 'id')
                return b'{"status":"Accepted"}'
            if 'log' in args:return json.dumps({'sha256':release.file_digest(p)}).encode()
            return b''
        with patch('apple.run',side_effect=apple_run):
            Apple(self.root,self.config).notarize(self.store,self.state,wait=True)
        self.assertFalse(any('submit' in args for args in commands))
        self.assertTrue(any('wait' in args for args in commands))
        self.assertTrue(any('staple' in args for args in commands))
    def test_unknown_submission_never_blindly_resubmits(self):
        from apple import Apple
        self.config['notaryProfile']='fixture';self.store.pending(self.state,'notarize',{'submittedSHA256':'a'*64})
        with patch('apple.run') as runner:
            with self.assertRaisesRegex(ReleaseError,'unknown'):
                Apple(self.root,self.config).notarize(self.store,self.state)
            runner.assert_not_called()

class ReservationTests(ReleaseFixture):
    def setUp(self):
        super().setUp()
        self.remote=MemoryR2()
        self.store.success(self.state,'check')
    def reserve(self):
        with patch('release.R2',return_value=self.remote),patch('model.source',return_value=self.snap):
            return release.reserve(self.store,self.state,self.config)
    def test_shared_build_collision_rejected(self):
        self.reserve()
        self.state['steps'].pop('reserve');self.store.save(self.state)
        with self.assertRaisesRegex(ReleaseError,'reserved'):self.reserve()
    def test_same_claim_resumes_and_ledger_is_monotonic(self):
        claim=self.reserve()['claim']
        self.assertEqual(self.reserve()['claim'],claim)
        self.remote.objects['spira/reservations/index.json']=canonical({'lastBuild':5})
        self.assertEqual(self.reserve()['claim'],claim)
        self.assertEqual(json.loads(self.remote.objects['spira/reservations/index.json'])['lastBuild'],5)
    def test_regressing_new_claim_is_rejected(self):
        self.remote.objects['spira/reservations/index.json']=canonical({'lastBuild':5})
        with self.assertRaisesRegex(ReleaseError,'exceed'):self.reserve()

if __name__=='__main__':unittest.main()
