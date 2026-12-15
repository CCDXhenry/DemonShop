# Studio 视口校准与只读守卫：按物理像素识别客户端视口，布局变化后拒绝采集。
"""Windows-only, read-only Win32/UI Automation inspection; no Studio MCP required."""

import os
import ctypes
from ctypes import wintypes as W
from datetime import datetime, timezone
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CALIBRATION = ROOT / '.cache' / 'obs-viewport' / 'calibration.json'
SCENE = os.environ.get('ROBLOX_OBS_SCENE', 'Roblox_Studio_Viewport')
SOURCE = os.environ.get('ROBLOX_OBS_SOURCE', 'Roblox_Studio_Window')
IDLE_SCENE = os.environ.get('ROBLOX_OBS_IDLE_SCENE', '场景')
PROJECT = os.environ.get('ROBLOX_OBS_PROJECT') or None
PLACE_ALIASES = {
    'lobby': '（大厅）开发人员-恶魔商店',
    'game': '（游戏）开发人员_恶魔商店',
}


def resolve_project_filter(project=None, place=None):
    """Resolve CLI/env project or place alias into a window-title substring filter."""
    if place is not None and str(place).strip():
        key = str(place).strip().lower()
        if key not in PLACE_ALIASES:
            raise ValueError(f'未知的 place 别名：{place}（可选：{", ".join(PLACE_ALIASES)}）。')
        return PLACE_ALIASES[key]
    if project is not None and str(project).strip():
        return str(project).strip()
    return None


def even_canvas_size(width, height):
    """Round viewport dimensions up to even pixels for H.264/OBS compatibility without cropping game pixels."""
    return [width + (width % 2), height + (height % 2)]


def expected_canvas_size(data):
    """Return expected OBS canvas/output dimensions, compatible with legacy calibration files."""
    if data.get('canvas_size'):
        return list(data['canvas_size'])
    width, height = data['layout']['viewport'][2:]
    return even_canvas_size(width, height)


class CaptureInvalid(RuntimeError):
    """Evidence must not be accepted after this error."""


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(path.suffix + '.tmp')
    temp.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')
    temp.replace(path)


def inspect_studio(hwnd=None, project=PROJECT, place=None, allow_edit=False):
    """Identify an unambiguous Studio client and its native QEngineWidget rectangle."""
    if sys.platform != 'win32':
        raise CaptureInvalid('视口校准仅支持 Windows。')
    keyword = resolve_project_filter(project, place)
    import comtypes
    import comtypes.client
    u = ctypes.windll.user32
    k = ctypes.windll.kernel32
    u.SetThreadDpiAwarenessContext.argtypes = [W.HANDLE]
    u.SetThreadDpiAwarenessContext.restype = W.HANDLE
    previous_dpi = u.SetThreadDpiAwarenessContext(W.HANDLE(-4))
    u.GetWindowRect.argtypes = [W.HWND, ctypes.POINTER(W.RECT)]
    u.GetClientRect.argtypes = [W.HWND, ctypes.POINTER(W.RECT)]
    u.ClientToScreen.argtypes = [W.HWND, ctypes.POINTER(W.POINT)]
    u.GetWindowThreadProcessId.argtypes = [W.HWND, ctypes.POINTER(W.DWORD)]
    u.GetWindowTextW.argtypes = [W.HWND, W.LPWSTR, ctypes.c_int]
    u.GetClassNameW.argtypes = [W.HWND, W.LPWSTR, ctypes.c_int]
    u.GetDpiForWindow.argtypes = [W.HWND]
    u.IsWindowVisible.argtypes = [W.HWND]
    u.IsIconic.argtypes = [W.HWND]
    u.IsChild.argtypes = [W.HWND, W.HWND]
    k.OpenProcess.argtypes = [W.DWORD, W.BOOL, W.DWORD]
    k.OpenProcess.restype = W.HANDLE
    k.QueryFullProcessImageNameW.argtypes = [W.HANDLE, W.DWORD, W.LPWSTR, ctypes.POINTER(W.DWORD)]
    k.CloseHandle.argtypes = [W.HANDLE]

    def title(h):
        text = ctypes.create_unicode_buffer(2048)
        u.GetWindowTextW(h, text, len(text))
        return text.value

    def process(h):
        pid = W.DWORD()
        u.GetWindowThreadProcessId(h, ctypes.byref(pid))
        handle = k.OpenProcess(0x1000, False, pid.value)
        if not handle:
            return pid.value, ''
        try:
            buf = ctypes.create_unicode_buffer(32768)
            size = W.DWORD(len(buf))
            if not k.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
                return pid.value, ''
            return pid.value, buf.value
        finally:
            k.CloseHandle(handle)

    def rect(h):
        r = W.RECT()
        if not u.GetWindowRect(h, ctypes.byref(r)):
            raise CaptureInvalid('窗口边界读取失败。')
        return [r.left, r.top, r.right, r.bottom]

    comtypes.CoInitialize()
    try:
        all_visible_titles = []
        studio_windows = []
        callback_type = ctypes.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)

        @callback_type
        def visit(h, _):
            if u.IsWindowVisible(h):
                name = title(h)
                if name:
                    all_visible_titles.append(name)
                if name.endswith('Roblox Studio') and Path(process(h)[1]).name.lower() == 'robloxstudiobeta.exe':
                    studio_windows.append((h, name))
            return True

        u.EnumWindows(visit, 0)

        comtypes.client.GetModule('UIAutomationCore.dll')
        from comtypes.gen import UIAutomationClient as U
        automation = comtypes.client.CreateObject(U.CUIAutomation, interface=U.IUIAutomation)

        def inspect_candidate(target_hwnd):
            target_title = title(target_hwnd)
            if u.IsIconic(target_hwnd):
                raise CaptureInvalid('目标窗口已最小化，无法捕获。')
            # Reject duplicate titles because OBS title matching is not process-specific.
            if sum(1 for t in all_visible_titles if t == target_title) != 1:
                raise CaptureInvalid('目标窗口丢失、标题改变或存在重名窗口。')
            pid, executable = process(target_hwnd)
            if Path(executable).name.lower() != 'robloxstudiobeta.exe':
                raise CaptureInvalid('目标进程不是 RobloxStudioBeta.exe。')
            root = automation.ElementFromHandle(target_hwnd)
            engines = root.FindAll(
                U.TreeScope_Descendants,
                automation.CreatePropertyCondition(U.UIA_AutomationIdPropertyId, 'QEngineWidget'),
            )
            visible = [
                engines.GetElement(i)
                for i in range(engines.Length)
                if not engines.GetElement(i).CurrentIsOffscreen
            ]
            if len(visible) != 1:
                raise CaptureInvalid('无法唯一识别可见的 QEngineWidget 游戏视口。')
            engine = visible[0]
            viewport_hwnd = engine.CurrentNativeWindowHandle
            if not viewport_hwnd or not u.IsChild(target_hwnd, viewport_hwnd) or not u.IsWindowVisible(viewport_hwnd):
                raise CaptureInvalid('游戏视口原生窗口无效。')
            if not allow_edit:
                # The selected document tab must be a client, not server, edit viewport or script.
                title_prefix = target_title.rsplit(' - ', 1)[0] if ' - ' in target_title else target_title
                tabs = root.FindAll(
                    U.TreeScope_Descendants,
                    automation.CreatePropertyCondition(U.UIA_ControlTypePropertyId, U.UIA_TabControlTypeId),
                )
                client_selected = False
                cmdline_tokens = None
                for i in range(tabs.Length):
                    tab = tabs.GetElement(i)
                    if tab.CurrentIsOffscreen:
                        continue
                    tab_name = tab.CurrentName or ''
                    if tab_name in ('客户端', 'Client'):
                        # Qt exposes the active document name on the tab control, but does not
                        # expose SelectionItemPattern on its tab items in this Studio build.
                        client_selected = True
                        break
                    if tab_name and tab_name == title_prefix:
                        # Standalone Studio test clients show the place name on the viewport tab.
                        if cmdline_tokens is None:
                            process_info = comtypes.client.CoGetObject(
                                f'winmgmts:Win32_Process.Handle="{pid}"', dynamic=True
                            )
                            cmdline_tokens = str(process_info.Properties_.Item('CommandLine').Value).lower().split()
                        if any(cmdline_tokens[j:j + 2] == ['-task', 'startclient'] for j in range(len(cmdline_tokens) - 1)):
                            client_selected = True
                            break
                if not client_selected:
                    raise CaptureInvalid('未选中 Play 客户端标签：请进入 Play 并显示客户端视口（如需捕获编辑视口请加 --allow-edit）。')
            client = W.RECT()
            origin = W.POINT(0, 0)
            u.GetClientRect(target_hwnd, ctypes.byref(client))
            u.ClientToScreen(target_hwnd, ctypes.byref(origin))
            viewport = rect(viewport_hwnd)
            relative = [
                viewport[0] - origin.x,
                viewport[1] - origin.y,
                viewport[2] - viewport[0],
                viewport[3] - viewport[1],
            ]
            x, y, width, height = relative
            if min(width, height) < 64 or x < 0 or y < 0 or x + width > client.right or y + height > client.bottom:
                raise CaptureInvalid('游戏视口超出窗口客户区或尺寸无效。')
            cls = ctypes.create_unicode_buffer(256)
            u.GetClassNameW(target_hwnd, cls, len(cls))
            return dict(
                hwnd=target_hwnd,
                pid=pid,
                executable=executable,
                title=target_title,
                window_class=cls.value,
                dpi=u.GetDpiForWindow(target_hwnd),
                client_size=[client.right, client.bottom],
                client_origin=[origin.x, origin.y],
                window_rect=rect(target_hwnd),
                viewport_hwnd=viewport_hwnd,
                viewport=relative,
            )

        if hwnd is not None:
            studio_hwnds = {h for h, _ in studio_windows}
            if hwnd not in studio_hwnds:
                raise CaptureInvalid('目标窗口丢失、最小化、标题改变或存在重名窗口。')
            current_title = title(hwnd)
            if keyword and keyword.lower() not in current_title.lower():
                raise CaptureInvalid(f'目标窗口标题 "{current_title}" 不匹配筛选条件 "{keyword}"。')
            return inspect_candidate(hwnd)

        titles_list = [name for _, name in studio_windows]
        if keyword is not None:
            matched = [(h, name) for h, name in studio_windows if keyword.lower() in name.lower()]
            if len(matched) != 1:
                raise CaptureInvalid(f'需要唯一的 "{keyword}" Studio 窗口，实际找到 {len(matched)} 个。当前窗口：{titles_list}')
            return inspect_candidate(matched[0][0])

        ready = []
        reasons = []
        for candidate_hwnd, candidate_title in studio_windows:
            try:
                ready.append(inspect_candidate(candidate_hwnd))
            except CaptureInvalid as error:
                reasons.append(f'{candidate_title}: {error}')
        if len(ready) == 1:
            return ready[0]
        if len(ready) > 1:
            matched_titles = [item['title'] for item in ready]
            raise CaptureInvalid(f'找到多个可用 Studio 窗口：{matched_titles}，请使用 --place lobby|game 或 --project <关键字> 指定唯一窗口。')
        mode_hint = '（如需捕获编辑视口请加 --allow-edit）' if not allow_edit else ''
        raise CaptureInvalid(f'未找到唯一可用的 Studio 视口{mode_hint}。当前窗口：{titles_list}；排查：{reasons}；可用 --place lobby|game 或 --project <关键字> 指定。')
    finally:
        comtypes.CoUninitialize()
        u.SetThreadDpiAwarenessContext(previous_dpi)


def compare_layout(expected, current):
    for key in ('hwnd', 'pid', 'executable', 'title', 'window_class', 'dpi', 'client_size',
                'client_origin', 'window_rect', 'viewport_hwnd', 'viewport'):
        if expected[key] != current[key]:
            raise CaptureInvalid(f'校准失效：{key} 改变；请重新校准。')


def obs_window_pattern(layout):
    def encode(value):
        return value.replace('#', '#22').replace(':', '#3A')
    return ':'.join(encode(value) for value in
                    (layout['title'], layout['window_class'], Path(layout['executable']).name))


class ViewportGuard:
    def __init__(self, controller, calibration_path=None):
        self.obs = controller
        self.path = Path(calibration_path or DEFAULT_CALIBRATION)

    def load(self):
        if not self.path.exists():
            raise CaptureInvalid('尚未校准：先运行 obs_media_tool.py calibrate。')
        return json.loads(self.path.read_text(encoding='utf-8'))

    def invalidate(self, reason):
        data = self.load()
        data.update(status='invalid', invalid_reason=str(reason), invalidated_at=utc_now())
        write_json(self.path, data)

    def validate(self, require_review=True):
        data = self.load()
        if data['status'] not in (('approved',) if require_review else ('pending_review', 'approved')):
            raise CaptureInvalid(f"校准状态为 {data['status']}，需重新校准/核验边界。")
        try:
            compare_layout(
                data['layout'],
                inspect_studio(
                    data['layout']['hwnd'],
                    project=data.get('project'),
                    place=data.get('place'),
                    allow_edit=data.get('allow_edit', False),
                ),
            )
            self.validate_obs(data)
        except Exception as error:
            self.invalidate(error)
            raise CaptureInvalid(str(error)) from error
        return data

    def validate_obs(self, data):
        request = self.obs.send_request
        if request('GetCurrentProgramScene')['currentProgramSceneName'] != SCENE:
            raise CaptureInvalid('OBS 当前输出场景已改变。')
        video = request('GetVideoSettings')
        if video != data['video']:
            raise CaptureInvalid('OBS 画布、输出尺寸或帧率改变。')
        canvas_w, canvas_h = expected_canvas_size(data)
        if (video['baseWidth'], video['baseHeight'], video['outputWidth'], video['outputHeight']) != (canvas_w, canvas_h, canvas_w, canvas_h):
            raise CaptureInvalid('OBS 实际输出尺寸与校准画布不符，请重新校准。')
        inputs = request('GetInputSettings', {'inputName': SOURCE})
        if inputs['inputKind'] != 'window_capture':
            raise CaptureInvalid('捕获源类型改变。')
        settings = inputs['inputSettings']
        for key, value in data['input_settings'].items():
            if settings.get(key) != value:
                raise CaptureInvalid(f'捕获源设置改变：{key}。')
        if request('GetSourceFilterList', {'sourceName': SOURCE})['filters']:
            raise CaptureInvalid('原始捕获源出现额外滤镜。')
        if request('GetSourceFilterList', {'sourceName': SCENE})['filters']:
            raise CaptureInvalid('输出场景出现额外滤镜。')
        items = request('GetSceneItemList', {'sceneName': SCENE})['sceneItems']
        if len(items) != 1 or items[0]['sourceName'] != SOURCE or not items[0]['sceneItemEnabled']:
            raise CaptureInvalid('场景内容、来源或可见性改变。')
        transform = request('GetSceneItemTransform', {'sceneName': SCENE, 'sceneItemId': items[0]['sceneItemId']})['sceneItemTransform']
        for key, value in data['transform'].items():
            if transform.get(key) != value:
                raise CaptureInvalid(f'场景裁剪或变换改变：{key}。')
        if [transform['sourceWidth'], transform['sourceHeight']] != data['layout']['client_size']:
            raise CaptureInvalid('OBS 原始捕获尺寸与校准客户区不符。')

    def _has_active_output(self):
        request = self.obs.send_request
        try:
            replay_active = request('GetReplayBufferStatus')['outputActive']
        except RuntimeError as error:
            if 'code 604' not in str(error):
                raise
            replay_active = False
        return bool(
            request('GetRecordStatus')['outputActive']
            or request('GetStreamStatus')['outputActive']
            or request('GetVirtualCamStatus')['outputActive']
            or replay_active
        )

    def release_to_idle(self):
        """Disable active window capture and switch to the blank idle scene when no output is active."""
        request = self.obs.send_request
        if self._has_active_output():
            return {'released': False, 'reason': 'output_active'}
        scenes = [s['sceneName'] for s in request('GetSceneList')['scenes']]
        if SCENE in scenes:
            for item in request('GetSceneItemList', {'sceneName': SCENE})['sceneItems']:
                if item['sourceName'] == SOURCE and item.get('sceneItemEnabled'):
                    request('SetSceneItemEnabled', {
                        'sceneName': SCENE,
                        'sceneItemId': item['sceneItemId'],
                        'sceneItemEnabled': False,
                    })
        idle_switched = False
        if IDLE_SCENE and IDLE_SCENE in scenes:
            if request('GetCurrentProgramScene')['currentProgramSceneName'] != IDLE_SCENE:
                request('SetCurrentProgramScene', {'sceneName': IDLE_SCENE})
            idle_switched = True
        if self.path.exists():
            data = self.load()
            if data.get('status') in ('approved', 'pending_review'):
                data['idle'] = True
                data['idle_since'] = utc_now()
                write_json(self.path, data)
        return {'released': True, 'idle_scene': IDLE_SCENE if idle_switched else None}

    def _is_compatible_calibration(self, data, keyword, allow_edit):
        if keyword and keyword.lower() not in data.get('layout', {}).get('title', '').lower():
            return False
        if not allow_edit and data.get('allow_edit', False):
            return False
        return True

    def ensure_calibrated(self, project=PROJECT, place=None, allow_edit=False, auto_approve=True):
        keyword = resolve_project_filter(project, place)
        if self.path.exists():
            cached = self.load()
            if cached.get('idle') and cached.get('status') in ('approved', 'pending_review'):
                if self._is_compatible_calibration(cached, keyword, allow_edit):
                    try:
                        compare_layout(
                            cached['layout'],
                            inspect_studio(
                                cached['layout']['hwnd'],
                                project=cached.get('project'),
                                place=cached.get('place'),
                                allow_edit=cached.get('allow_edit', False),
                            ),
                        )
                        items = self.obs.send_request('GetSceneItemList', {'sceneName': SCENE})['sceneItems']
                        if len(items) != 1 or items[0]['sourceName'] != SOURCE:
                            raise CaptureInvalid('专用场景内容变化，需重新校准。')
                        self.obs.send_request('SetSceneItemEnabled', {
                            'sceneName': SCENE,
                            'sceneItemId': items[0]['sceneItemId'],
                            'sceneItemEnabled': True,
                        })
                        self.obs.send_request('SetCurrentProgramScene', {'sceneName': SCENE})
                        import time
                        time.sleep(0.4)
                        cached['idle'] = False
                        if cached.get('status') != 'approved' and auto_approve:
                            cached['status'] = 'approved'
                            cached['boundary_reviewed_at'] = utc_now()
                        write_json(self.path, cached)
                        return self.validate(require_review=False)
                    except Exception:
                        pass
                return self.calibrate(project=project, place=place, allow_edit=allow_edit, auto_approve=auto_approve)

        try:
            data = self.validate(require_review=False)
        except Exception:
            return self.calibrate(project=project, place=place, allow_edit=allow_edit, auto_approve=auto_approve)

        if not self._is_compatible_calibration(data, keyword, allow_edit):
            return self.calibrate(project=project, place=place, allow_edit=allow_edit, auto_approve=auto_approve)

        if data.get('status') != 'approved' and auto_approve:
            data['status'] = 'approved'
            data['boundary_reviewed_at'] = utc_now()
            write_json(self.path, data)
        return data

    def calibrate(self, project=PROJECT, place=None, allow_edit=False, auto_approve=False):
        request = self.obs.send_request
        if self._has_active_output():
            raise CaptureInvalid('先停止 OBS 当前录像、直播、虚拟摄像头和回放缓冲，再校准。')
        layout = inspect_studio(project=project, place=place, allow_edit=allow_edit)
        x, y, width, height = layout['viewport']
        canvas_w, canvas_h = even_canvas_size(width, height)
        padding = [canvas_w - width, canvas_h - height]
        transitions = request('GetSceneTransitionList')['transitions']
        cuts = [t for t in transitions if t['transitionKind'] == 'cut_transition']
        if not cuts:
            raise CaptureInvalid('OBS 缺少直接切换转场。')
        self.path.parent.mkdir(parents=True, exist_ok=True)
        scene_list = request('GetSceneList')
        scene_items = {s['sceneName']: request('GetSceneItemList', {'sceneName': s['sceneName']})
                       for s in scene_list['scenes']}
        input_list = request('GetInputList')
        write_json(self.path.parent / ('backup-' + datetime.now().strftime('%Y%m%d-%H%M%S-%f') + '.json'),
                   dict(video=request('GetVideoSettings'), scene=request('GetCurrentProgramScene'),
                        scenes=scene_list, scene_items=scene_items, inputs=input_list,
                        transition=request('GetCurrentSceneTransition'),
                        input_settings={i['inputName']: request('GetInputSettings', {'inputName': i['inputName']})
                                        for i in input_list['inputs'] if i['inputKind'] == 'window_capture'}))
        scenes = scene_list['scenes']
        if SCENE not in [s['sceneName'] for s in scenes]:
            request('CreateScene', {'sceneName': SCENE})
        settings = dict(window=obs_window_pattern(layout), priority=0, method=2,
                        client_area=True, cursor=False, force_sdr=True)
        if SOURCE not in [i['inputName'] for i in request('GetInputList')['inputs']]:
            request('CreateInput', dict(sceneName=SCENE, inputName=SOURCE, inputKind='window_capture', inputSettings=settings, sceneItemEnabled=True))
        else:
            request('SetInputSettings', dict(inputName=SOURCE, inputSettings=settings, overlay=False))
        items = request('GetSceneItemList', {'sceneName': SCENE})['sceneItems']
        if len(items) != 1 or items[0]['sourceName'] != SOURCE:
            raise CaptureInvalid('专用场景存在额外内容，请人工检查；不会删除已有场景内容。')
        item_id = items[0]['sceneItemId']
        transform = dict(positionX=0.0, positionY=0.0, rotation=0.0, scaleX=1.0, scaleY=1.0,
                         alignment=5, boundsType='OBS_BOUNDS_NONE', cropToBounds=False,
                         cropLeft=x, cropTop=y, cropRight=layout['client_size'][0]-x-width,
                         cropBottom=layout['client_size'][1]-y-height)
        request('SetSceneItemTransform', dict(sceneName=SCENE, sceneItemId=item_id, sceneItemTransform=transform))
        request('SetSceneItemEnabled', dict(sceneName=SCENE, sceneItemId=item_id, sceneItemEnabled=True))
        request('SetSceneItemLocked', dict(sceneName=SCENE, sceneItemId=item_id, sceneItemLocked=True))
        request('SetCurrentSceneTransition', {'transitionName': cuts[0]['transitionName']})
        request('SetCurrentProgramScene', {'sceneName': SCENE})
        request('SetVideoSettings', dict(baseWidth=canvas_w, baseHeight=canvas_h, outputWidth=canvas_w,
                                         outputHeight=canvas_h, fpsNumerator=60, fpsDenominator=1))
        # Changing the base canvas makes OBS rescale existing scene items. Reapply
        # the physical-pixel transform after the video reset, never before it only.
        request('SetSceneItemTransform', dict(sceneName=SCENE, sceneItemId=item_id, sceneItemTransform=transform))
        # Canvas reset also rescales other scenes; preserve their original transforms.
        for scene_name, original in scene_items.items():
            if scene_name == SCENE:
                continue
            for item in original['sceneItems']:
                original_transform = item['sceneItemTransform']
                writable = {key: original_transform[key] for key in
                            ('positionX', 'positionY', 'rotation', 'scaleX', 'scaleY', 'alignment',
                             'boundsType', 'boundsAlignment', 'boundsWidth', 'boundsHeight',
                             'cropLeft', 'cropTop', 'cropRight', 'cropBottom', 'cropToBounds')}
                if writable['boundsType'] == 'OBS_BOUNDS_NONE':
                    writable.pop('boundsWidth')
                    writable.pop('boundsHeight')
                request('SetSceneItemTransform', dict(sceneName=scene_name, sceneItemId=item['sceneItemId'],
                                                     sceneItemTransform=writable))
        import time
        time.sleep(1.2)  # WGC must have delivered frames before the dimensions are checked.
        calibrated_at = utc_now()
        data = dict(version=1, status='approved' if auto_approve else 'pending_review',
                    calibrated_at=calibrated_at, project=project, place=place,
                    allow_edit=bool(allow_edit), auto_calibrated=bool(auto_approve),
                    idle=False,
                    canvas_size=[canvas_w, canvas_h], canvas_padding=padding,
                    scene=SCENE, source=SOURCE, layout=layout, input_settings=settings,
                    transform=transform, video=request('GetVideoSettings'))
        if auto_approve:
            data['boundary_reviewed_at'] = calibrated_at
        write_json(self.path, data)
        self.validate(require_review=auto_approve)
        return data
