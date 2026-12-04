"""Regression checks for interrupted audio batches."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

import requests

from resume_audio import AudioBatch


class AudioResumeTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.record = self.root / 'batch.json'
        self.record.write_text(json.dumps({
            'flowId': 'flow', 'placeId': 101,
            'items': [{'name': name, 'nodeId': name, 'state': 'not_started'}
                      for name in ('Click', 'Other')],
        }), encoding='utf-8')
        self.batch = AudioBatch(self.record, self.root)

    def actions(self):
        return {row['name']: row['action'] for row in self.batch.status()}

    def test_unknown_generation_does_not_requeue_other_items(self):
        self.batch.record('Click', 'generation_submit', {})
        self.assertEqual(self.actions(), {'Click': 'reconcile_generation', 'Other': 'generate'})
        self.batch.record('Click', 'generation_session', {'sessionId': 'existing'})
        self.assertEqual(self.actions()['Click'], 'check_generation')
        self.batch.record('Click', 'generation_ready', {'generationId': 'result'})
        self.assertEqual(self.actions()['Click'], 'download')

    def test_explicit_nonacceptance_can_retry(self):
        self.batch.record('Click', 'generation_submit', {})
        self.batch.record('Click', 'generation_not_started', {'reason': 'free_shared'})
        self.assertEqual(self.actions()['Click'], 'generate')

    def test_unknown_upload_is_not_resubmitted_and_other_asset_advances(self):
        self.choose('Click')
        self.choose('Other')
        self.batch.configure('group', '42', 'Test_', 'Sounds', 'Sounds/manifest.json')
        session = Mock()
        session.post.side_effect = [requests.Timeout(), session.post.return_value]
        session.post.return_value.status_code = 202
        session.post.return_value.json.return_value = {'path': 'operations/other'}
        session.get.return_value.status_code = 200
        session.get.return_value.json.return_value = {'done': False}
        with self.assertRaises(requests.Timeout):
            self.batch.advance_cloud('Click', 'key', session)
        reopened = AudioBatch(self.record, self.root)
        with self.assertRaises(ValueError):
            reopened.advance_cloud('Click', 'key', session)
        reopened.advance_cloud('Other', 'key', session)
        self.assertEqual(self.actions(), {'Click': 'reconcile_upload', 'Other': 'check_upload'})
        self.assertEqual(session.post.call_count, 2)
        self.batch.record('Click', 'upload_operation', {'operation': 'assets/v1/operations/click'})
        self.assertEqual(self.actions()['Click'], 'check_upload')

    def choose(self, name):
        self.batch.record(name, 'generation_submit', {})
        self.batch.record(name, 'generation_session', {'sessionId': 'session_' + name})
        self.batch.record(name, 'generation_ready', {'generationId': 'result_' + name})
        source = self.root / (name + '.mp3')
        source.write_bytes(name.encode())
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        self.batch.record(name, 'candidate', {'file': source.name, 'sha256': digest})
        self.batch.record(name, 'select', {'sha256': digest})

    def test_explicit_upload_rejection_can_retry(self):
        self.choose('Click')
        self.batch.configure('group', '42', 'Test_', 'Sounds', 'Sounds/manifest.json')
        session = Mock()
        session.post.return_value.status_code = 429
        self.batch.advance_cloud('Click', 'key', session)
        self.assertEqual(self.actions()['Click'], 'upload')
        session.get.assert_not_called()

    def test_upload_restart_review_and_studio_readback(self):
        self.batch.record('Click', 'generation_submit', {})
        self.batch.record('Click', 'generation_session', {'sessionId': 'session'})
        self.batch.record('Click', 'generation_ready', {'generationId': 'result'})
        source = self.root / 'candidate.mp3'
        source.write_bytes(b'candidate')
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        self.batch.record('Click', 'candidate', {'file': source.name, 'sha256': digest})
        self.assertEqual(self.actions()['Click'], 'select')
        self.batch.record('Click', 'select', {'sha256': digest})
        self.assertEqual(self.actions()['Click'], 'authorize_deployment')
        self.batch.configure('group', '42', 'Test_', 'Sounds', 'Sounds/manifest.json')
        self.assertEqual(self.actions()['Click'], 'upload')
        session = Mock()
        session.post.return_value.status_code = 202
        session.post.return_value.json.return_value = {'path': 'operations/abc'}
        session.get.return_value.status_code = 200
        session.get.return_value.json.return_value = {'done': False}
        self.batch.advance_cloud('Click', 'key', session)
        self.assertEqual(self.actions()['Click'], 'check_upload')
        session.get.return_value.json.return_value = {'done': True, 'response': {'assetId': '123'}}
        self.batch.advance_cloud('Click', 'key', session)
        session.post.assert_called_once()
        self.assertEqual(self.actions()['Click'], 'check_review')
        session.get.return_value.json.return_value = {'moderationResult': {'moderationState': 'Approved'}}
        self.batch.advance_cloud('Click', 'key', session)
        self.assertEqual(self.actions()['Click'], 'read_studio')
        baseline = {'present': True, 'soundId': 'rbxassetid://99', 'looped': False, 'playbackSpeed': 1}
        self.batch.record('Click', 'studio_baseline', baseline)
        self.assertIn('rbxassetid://99', self.batch.studio_code('Click', apply=True))
        self.assertEqual(self.actions()['Click'], 'verify_studio')
        with self.assertRaises(ValueError):
            self.batch.studio_code('Click', apply=True)
        self.batch.record('Click', 'studio_readback', baseline)
        self.assertEqual(self.actions()['Click'], 'apply_studio')
        self.batch.studio_code('Click', apply=True)
        self.batch.record('Click', 'studio_readback', {**baseline, 'soundId': 'rbxassetid://123'})
        self.assertEqual(self.actions()['Click'], 'finalize')
        with patch('resume_audio.write_json', side_effect=OSError('interrupted')):
            with self.assertRaises(OSError):
                self.batch.finalize('Click')
        self.assertEqual((self.root / 'Sounds/Click.mp3').read_bytes(), b'candidate')
        self.assertEqual(self.actions()['Click'], 'finalize')
        self.batch.finalize('Click')
        self.assertEqual(self.actions()['Click'], 'complete')
        self.assertEqual(json.loads((self.root / 'Sounds/manifest.json').read_text())['sounds']['Click']['assetId'], '123')


if __name__ == '__main__':
    unittest.main()
