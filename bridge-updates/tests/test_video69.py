import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec=importlib.util.spec_from_file_location('video69',Path(__file__).parents[1]/'server/video_jobs69.py')
v=importlib.util.module_from_spec(spec);spec.loader.exec_module(v)
OWNER='7dcc1569-1111-4333-8999-abcdef012345'
OTHER='7dcc1569-2222-4333-8999-abcdef012345'
JOB='7dcc1569-3333-4333-8999-abcdef012345'

class VideoTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.old=v.BASE;v.BASE=Path(self.temp.name)
    def tearDown(self):v.BASE=self.old;self.temp.cleanup()
    def test_submit_is_idempotent_and_uses_quality_defaults(self):
        with patch.object(v,'launch') as launch:
            a=v.submit(OWNER,'A realistic small robot walking',JOB)
            b=v.submit(OWNER,'A realistic small robot walking',JOB)
            self.assertEqual(a['id'],b['id']);self.assertEqual(a['steps'],50);self.assertEqual(a['width'],1280)
            self.assertEqual(launch.call_count,1)
            with self.assertRaises(ValueError):v.submit(OTHER,'A realistic small robot walking',JOB)
    def test_queue_bound_and_no_prompt_upload_from_other_paths(self):
        with patch.object(v,'launch'):
            for _ in range(3):v.submit(OWNER,'A realistic small robot walking')
            with self.assertRaisesRegex(ValueError,'QUEUE_FULL'):v.submit(OWNER,'A fourth video is not submitted')
        with self.assertRaises(ValueError):v.directory('../config')
    def test_ownership_and_chunk_alignment(self):
        state={'id':JOB,'owner':OWNER,'stage':'complete','bytes':1000,'sha256':'a'*64}
        v.save(state)
        with self.assertRaisesRegex(ValueError,'NOT_FOUND'):v.handle({'action':'status','job_id':JOB,'owner':OTHER})
        with self.assertRaisesRegex(ValueError,'OFFSET_INVALID'):v.handle({'action':'chunk','job_id':JOB,'owner':OWNER,'offset':1})
    def test_live_progress_not_fake_timer(self):
        with patch.object(v,'launch'):v.submit(OWNER,'A realistic small robot walking',JOB)
        state=v.read(JOB);self.assertIsNone(v.public(state)['eta_seconds'])
        v.atomic(v.directory(JOB)/'progress.json',{'stage':'rendering','at':v.time.time(),'step':3,'remaining_seconds':1234})
        public=v.public(state);self.assertEqual(public['stage'],'rendering');self.assertTrue(public['eta_measured'])
        self.assertGreater(public['eta_seconds'],1200)
        self.assertNotIn('prompt',public);self.assertNotIn('owner',public);self.assertNotIn('ref',public)
    def test_sdk_log_envelopes_are_filtered(self):
        logs=json.dumps([{'data':'JARVIS_VIDEO69='+json.dumps({'stage':'rendering','step':3})+'\n'},{'data':'untrusted arbitrary logs'}])
        self.assertEqual(v.events(logs),[{'stage':'rendering','step':3}])

if __name__=='__main__':unittest.main()
