# OBS 采集回归：验证失效拒绝、错误传播与录像所有权；实机测试需显式开启。
import copy
import json
import os
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import Mock, patch

from PIL import Image
from obs_controller import OBSController
from obs_studio_bridge import RobloxMediaBridge, RobloxRecordSession
from obs_viewport import (
    CaptureInvalid,
    IDLE_SCENE,
    PLACE_ALIASES,
    SCENE,
    SOURCE,
    ViewportGuard,
    compare_layout,
    even_canvas_size,
    expected_canvas_size,
    obs_window_pattern,
    resolve_project_filter,
    write_json,
)


class TestCaptureSafety(unittest.TestCase):
    def test_every_layout_change_invalidates(self):
        keys = ('hwnd', 'pid', 'executable', 'title', 'window_class', 'dpi', 'client_size',
                'client_origin', 'window_rect', 'viewport_hwnd', 'viewport')
        expected = dict.fromkeys(keys, 'original')
        for key in keys:
            with self.subTest(key=key):
                actual = dict(expected, **{key: 'changed'})
                with self.assertRaises(CaptureInvalid):
                    compare_layout(expected, actual)
        compare_layout(expected, expected)

    def test_window_pattern_escapes_obs_delimiters(self):
        self.assertEqual(obs_window_pattern(dict(title='RobloxProject:#1', window_class='Qt', executable='RobloxStudioBeta.exe')),
                         'RobloxProject#3A#221:Qt:RobloxStudioBeta.exe')

    def test_layout_failure_is_sticky_until_recalibration(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'calibration.json'
            write_json(path, dict(status='approved', layout={'hwnd': 123}, project='RobloxProject'))
            guard = ViewportGuard(Mock(), path)
            with patch('obs_viewport.inspect_studio', side_effect=CaptureInvalid('window gone')):
                with self.assertRaises(CaptureInvalid):
                    guard.validate()
            self.assertEqual(guard.load()['status'], 'invalid')
            with patch('obs_viewport.inspect_studio') as inspect:
                with self.assertRaises(CaptureInvalid):
                    guard.validate()
                inspect.assert_not_called()

    def test_pending_boundary_review_blocks_capture(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'calibration.json'
            write_json(path, dict(status='pending_review'))
            guard = ViewportGuard(Mock(), path)
            with self.assertRaises(CaptureInvalid):
                guard.validate()

    def test_wrong_scene_stops_obs_validation(self):
        obs = Mock()
        obs.send_request.return_value = {'currentProgramSceneName': 'Other'}
        with self.assertRaises(CaptureInvalid):
            ViewportGuard(obs).validate_obs({})

    def test_screenshot_rejects_black_or_wrong_size(self):
        obs = OBSController()
        data = {'layout': {'viewport': [0, 0, 100, 80]}}
        with self.assertRaises(CaptureInvalid):
            obs._validate_image(Image.new('RGB', (100, 80)), data)
        with self.assertRaises(CaptureInvalid):
            obs._validate_image(Image.new('RGB', (80, 80), 'red'), data)

    def test_layout_change_during_screenshot_does_not_write_file(self):
        obs = OBSController()
        obs.guard = Mock()
        obs.guard.validate.side_effect = [{'layout': {'viewport': [0, 0, 100, 80], 'title': 'T'}}, CaptureInvalid('resized')]
        image = Image.new('RGB', (100, 80), 'red')
        image.paste('blue', (0, 0, 50, 40))
        obs._scene_image = Mock(return_value=image)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'capture.png'
            with self.assertRaises(CaptureInvalid):
                obs.take_screenshot(save_path=str(path), auto_calibrate=False)
            self.assertFalse(path.exists())

    def test_obs_failure_never_falls_back_to_mcp(self):
        obs = Mock()
        obs.take_screenshot.side_effect = CaptureInvalid('invalid capture')
        native = Mock()
        with self.assertRaises(CaptureInvalid):
            RobloxMediaBridge(native, obs).capture_screenshot()
        native.call_tool.assert_not_called()

    def test_does_not_take_over_existing_recording(self):
        obs = OBSController()
        obs.get_record_status = Mock(return_value={'outputActive': True})
        obs.send_request = Mock()
        with self.assertRaises(CaptureInvalid):
            obs.start_record()
        obs.send_request.assert_not_called()
        obs.stop_record()
        obs.send_request.assert_not_called()

    def test_watchdog_stops_owned_recording_after_layout_failure(self):
        obs = OBSController()
        obs._owns_recording = True
        obs._record_start_time = time.monotonic()
        obs._max_duration = 300
        obs._guard_stop = Mock()
        obs._guard_stop.wait.return_value = False
        obs._guard_stop.is_set.return_value = False
        obs.guard = Mock()
        obs.guard.validate.side_effect = CaptureInvalid('Play stopped or viewport changed')
        obs.stop_record = Mock()
        obs._watch_record()
        obs.stop_record.assert_called_once()
        obs.guard.invalidate.assert_called_once()
        self.assertIn('Play stopped', obs._record_error)

    def test_odd_viewport_rounds_canvas_up_without_cropping_game_pixels(self):
        layout = {
            'hwnd': 101,
            'pid': 202,
            'executable': r'C:\Roblox\RobloxStudioBeta.exe',
            'title': '（游戏）开发人员_恶魔商店 - Roblox Studio',
            'window_class': 'Qt6Window',
            'dpi': 96,
            'client_size': [300, 200],
            'client_origin': [0, 0],
            'window_rect': [0, 0, 320, 240],
            'viewport_hwnd': 303,
            'viewport': [10, 20, 101, 81],
        }
        state = {
            'video': {'baseWidth': 1920, 'baseHeight': 1080, 'outputWidth': 1920, 'outputHeight': 1080, 'fpsNumerator': 60, 'fpsDenominator': 1},
            'input_settings': {},
            'transform': {},
        }

        def request(kind, args=None):
            args = args or {}
            if kind in ('GetReplayBufferStatus', 'GetRecordStatus', 'GetStreamStatus', 'GetVirtualCamStatus'):
                return {'outputActive': False}
            if kind == 'GetSceneTransitionList':
                return {'transitions': [{'transitionKind': 'cut_transition', 'transitionName': 'Cut'}]}
            if kind == 'GetSceneList':
                return {'scenes': [{'sceneName': SCENE}]}
            if kind == 'GetSceneItemList':
                return {'sceneItems': [{'sceneItemId': 1, 'sourceName': SOURCE, 'sceneItemEnabled': True, 'sceneItemTransform': state['transform']}]}
            if kind == 'GetInputList':
                return {'inputs': [{'inputName': SOURCE, 'inputKind': 'window_capture'}]}
            if kind == 'GetCurrentProgramScene':
                return {'currentProgramSceneName': SCENE}
            if kind == 'GetCurrentSceneTransition':
                return {'transitionName': 'Cut'}
            if kind == 'SetInputSettings':
                state['input_settings'] = copy.deepcopy(args['inputSettings'])
                return {}
            if kind == 'GetInputSettings':
                return {'inputKind': 'window_capture', 'inputSettings': state['input_settings']}
            if kind == 'SetSceneItemTransform':
                state['transform'] = copy.deepcopy(args['sceneItemTransform'])
                return {}
            if kind == 'GetSceneItemTransform':
                return {'sceneItemTransform': {**state['transform'], 'sourceWidth': layout['client_size'][0], 'sourceHeight': layout['client_size'][1]}}
            if kind == 'SetVideoSettings':
                state['video'] = copy.deepcopy(args)
                return {}
            if kind == 'GetVideoSettings':
                return copy.deepcopy(state['video'])
            if kind == 'GetSourceFilterList':
                return {'filters': []}
            return {}

        obs = Mock()
        obs.send_request.side_effect = request
        with tempfile.TemporaryDirectory() as temp:
            guard = ViewportGuard(obs, Path(temp) / 'calibration.json')
            with patch('obs_viewport.inspect_studio', return_value=layout), patch('time.sleep'):
                data = guard.calibrate(place='game', allow_edit=True, auto_approve=True)
        self.assertEqual(data['status'], 'approved')
        self.assertEqual(data['canvas_size'], [102, 82])
        self.assertEqual(data['canvas_padding'], [1, 1])
        self.assertEqual(expected_canvas_size(data), [102, 82])
        self.assertEqual(data['transform']['cropLeft'], 10)
        self.assertEqual(data['transform']['cropTop'], 20)
        self.assertEqual(data['transform']['cropRight'], 300 - 10 - 101)
        self.assertEqual(data['transform']['cropBottom'], 200 - 20 - 81)
        self.assertEqual(data['video']['baseWidth'], 102)
        self.assertEqual(data['video']['baseHeight'], 82)

    def test_even_canvas_size(self):
        self.assertEqual(even_canvas_size(1920, 1080), [1920, 1080])
        self.assertEqual(even_canvas_size(1281, 719), [1282, 720])
        self.assertEqual(even_canvas_size(100, 81), [100, 82])

    def test_resolve_project_filter(self):
        self.assertEqual(resolve_project_filter(place='lobby'), PLACE_ALIASES['lobby'])
        self.assertEqual(resolve_project_filter(place='GAME'), PLACE_ALIASES['game'])
        self.assertEqual(resolve_project_filter(project='  DemonShop  '), 'DemonShop')
        self.assertIsNone(resolve_project_filter())
        self.assertIsNone(resolve_project_filter(project='   '))
        with self.assertRaises(ValueError):
            resolve_project_filter(place='unknown')

    def test_ensure_calibrated_reuses_valid_and_recalibrates_on_change(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'calibration.json'
            guard = ViewportGuard(Mock(), path)
            existing = {
                'status': 'pending_review',
                'allow_edit': False,
                'layout': {'title': f"{PLACE_ALIASES['lobby']} - Roblox Studio", 'viewport': [0, 0, 100, 80]},
            }
            with patch.object(guard, 'validate', return_value=copy.deepcopy(existing)), \
                 patch.object(guard, 'calibrate') as mock_cal:
                res = guard.ensure_calibrated(place='lobby', allow_edit=False, auto_approve=True)
                mock_cal.assert_not_called()
                self.assertEqual(res['status'], 'approved')
                self.assertEqual(guard.load()['status'], 'approved')

            with patch.object(guard, 'validate', side_effect=CaptureInvalid('resized')), \
                 patch.object(guard, 'calibrate', return_value={'status': 'approved'}) as mock_cal:
                res = guard.ensure_calibrated(place='game', allow_edit=True, auto_approve=True)
                mock_cal.assert_called_once_with(project=None, place='game', allow_edit=True, auto_approve=True)
                self.assertEqual(res['status'], 'approved')

            with patch.object(guard, 'validate', return_value=copy.deepcopy(existing)), \
                 patch.object(guard, 'calibrate', return_value={'status': 'approved'}) as mock_cal:
                guard.ensure_calibrated(place='game', allow_edit=False, auto_approve=True)
                mock_cal.assert_called_once_with(project=None, place='game', allow_edit=False, auto_approve=True)

    def test_ensure_calibrated_does_not_reuse_edit_for_play(self):
        with tempfile.TemporaryDirectory() as temp:
            guard = ViewportGuard(Mock(), Path(temp) / 'calibration.json')
            edit_data = {
                'status': 'approved',
                'allow_edit': True,
                'layout': {'title': f"{PLACE_ALIASES['game']} - Roblox Studio", 'viewport': [0, 0, 100, 80]},
            }
            with patch.object(guard, 'validate', return_value=edit_data), \
                 patch.object(guard, 'calibrate', return_value={'status': 'approved', 'allow_edit': False}) as mock_cal:
                res = guard.ensure_calibrated(place='game', allow_edit=False, auto_approve=True)
                mock_cal.assert_called_once_with(project=None, place='game', allow_edit=False, auto_approve=True)
                self.assertFalse(res['allow_edit'])

    def test_release_to_idle_disables_source_and_switches_to_idle_scene(self):
        calls = []

        def request(kind, args=None):
            calls.append((kind, args or {}))
            if kind in ('GetReplayBufferStatus', 'GetRecordStatus', 'GetStreamStatus', 'GetVirtualCamStatus'):
                return {'outputActive': False}
            if kind == 'GetSceneList':
                return {'scenes': [{'sceneName': SCENE}, {'sceneName': IDLE_SCENE}]}
            if kind == 'GetSceneItemList':
                return {'sceneItems': [{'sceneItemId': 7, 'sourceName': SOURCE, 'sceneItemEnabled': True}]}
            if kind == 'GetCurrentProgramScene':
                return {'currentProgramSceneName': SCENE}
            return {}

        obs = Mock()
        obs.send_request.side_effect = request
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'calibration.json'
            write_json(path, {'status': 'approved', 'idle': False})
            guard = ViewportGuard(obs, path)
            res = guard.release_to_idle()
            self.assertEqual(res, {'released': True, 'idle_scene': IDLE_SCENE})
            saved = guard.load()
            self.assertEqual(saved['status'], 'approved')
            self.assertTrue(saved['idle'])
        self.assertIn(('SetSceneItemEnabled', {'sceneName': SCENE, 'sceneItemId': 7, 'sceneItemEnabled': False}), calls)
        self.assertIn(('SetCurrentProgramScene', {'sceneName': IDLE_SCENE}), calls)

    def test_release_to_idle_skips_when_recording_active(self):
        def request(kind, args=None):
            if kind == 'GetRecordStatus':
                return {'outputActive': True}
            return {'outputActive': False}

        obs = Mock()
        obs.send_request.side_effect = request
        guard = ViewportGuard(obs)
        res = guard.release_to_idle()
        self.assertEqual(res, {'released': False, 'reason': 'output_active'})
        self.assertFalse(any(call.args[0].startswith('Set') for call in obs.send_request.call_args_list))

    def test_take_screenshot_releases_to_idle_after_capture(self):
        obs = OBSController()
        cal_data = {'layout': {'viewport': [0, 0, 100, 80], 'title': 'T'}, 'canvas_size': [100, 80]}
        obs.guard = Mock()
        obs.guard.ensure_calibrated.return_value = cal_data
        obs.guard.validate.return_value = cal_data
        obs.guard.path = Path('calibration.json')
        image = Image.new('RGB', (100, 80), 'red')
        image.paste('blue', (0, 0, 50, 40))
        obs._scene_image = Mock(return_value=image)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'capture.png'
            obs.take_screenshot(save_path=str(path), release_idle=True)
            self.assertTrue(path.exists())
            obs.guard.release_to_idle.assert_called_once()

            obs.guard.release_to_idle.reset_mock()
            obs._owns_recording = True
            obs.take_screenshot(save_path=str(path), release_idle=True)
            obs.guard.release_to_idle.assert_not_called()

    def test_session_start_and_stop_errors_propagate(self):
        obs = Mock()
        obs.start_record.side_effect = CaptureInvalid('bad calibration')
        with self.assertRaises(CaptureInvalid):
            with RobloxRecordSession(obs_controller=obs):
                self.fail('should not enter')
        obs.start_record.side_effect = None
        obs.stop_record.side_effect = CaptureInvalid('bad video')
        with self.assertRaises(CaptureInvalid):
            with RobloxRecordSession(obs_controller=obs):
                pass


@unittest.skipUnless(os.environ.get('OBS_LIVE_TESTS') == '1', 'Set OBS_LIVE_TESTS=1 after Play calibration/review')
class TestOBSIntegration(unittest.TestCase):
    def test_live_scene_screenshot_and_guarded_recording(self):
        obs = OBSController()
        obs.guard.validate()
        with tempfile.TemporaryDirectory() as temp:
            result = obs.take_screenshot(save_path=str(Path(temp) / 'viewport.png'))
            self.assertEqual(result['dimensions'], obs.guard.load()['layout']['viewport'][2:])
        with RobloxRecordSession(max_duration_sec=4, obs_controller=obs) as session:
            import time
            time.sleep(2)
        self.assertTrue(Path(session.video_output_path).is_file())


if __name__ == '__main__':
    unittest.main()
