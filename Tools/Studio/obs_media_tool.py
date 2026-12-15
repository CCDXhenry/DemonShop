# OBS 视口采集命令行：校准、边界复核、原尺寸截图与受守卫录像。
"""All successful capture commands require an approved, unchanged Play viewport."""
import argparse
import json
from pathlib import Path
import sys
import time

from obs_controller import OBSController, DEFAULT_SOURCE_NAME
from obs_viewport import CaptureInvalid, DEFAULT_CALIBRATION, PROJECT
from websockets.exceptions import WebSocketException


def _add_target_args(subparser):
    subparser.add_argument('--place', choices=['lobby', 'game'], help='目标场景别名：lobby（大厅）或 game（游戏）')
    subparser.add_argument('--project', default=PROJECT, help='窗口标题关键字，留空则自动识别唯一可用窗口')
    subparser.add_argument('--allow-edit', action='store_true', help='允许捕获 Edit 编辑模式视口（默认仅限 Play 客户端）')


def main():
    parser = argparse.ArgumentParser(description='OBS Studio 准确视口采集')
    parser.add_argument('--calibration', default=str(DEFAULT_CALIBRATION))
    sub = parser.add_subparsers(dest='command', required=True)
    cal = sub.add_parser('calibrate', help='识别目标视口并生成边界预览，等待复核')
    _add_target_args(cal)
    cal.add_argument('--preview-dir', default='.cache/obs-viewport/acceptance')
    sub.add_parser('approve', help='查看预览并确认四边完整后，批准当前校准')
    sub.add_parser('check', help='只读验证校准；无效时返回非零退出码')
    sub.add_parser('idle', help='停用窗口捕获源并切回空闲场景，避免 WGC 常驻影响鼠标/桌面')
    shot = sub.add_parser('screenshot')
    shot.add_argument('--save')
    shot.add_argument('--source', default=DEFAULT_SOURCE_NAME)
    shot.add_argument('--width', type=int, default=0, help='准确采集不允许缩放；保留参数以明确拒绝旧调用')
    shot.add_argument('--format', default='png', choices=['png', 'jpg', 'webp'])
    shot.add_argument('--quality', type=int, default=-1)
    shot.add_argument('--no-auto-calibrate', action='store_true', help='禁用采集前自动重校准，严格沿用已有校准')
    shot.add_argument('--keep-active', action='store_true', help='截图后保持窗口捕获源激活，不切回空闲场景')
    _add_target_args(shot)
    rec = sub.add_parser('record')
    rec.add_argument('action', choices=['start', 'status', 'chapter'])
    rec.add_argument('--duration', type=float, default=10, help='本命令持续守卫并自动停止，最大 300 秒')
    rec.add_argument('--expect-motion', action='store_true')
    rec.add_argument('--name', default='Mark')
    rec.add_argument('--no-auto-calibrate', action='store_true', help='禁用录像前自动重校准，严格沿用已有校准')
    _add_target_args(rec)
    args = parser.parse_args()
    controller = OBSController(calibration_path=args.calibration)
    try:
        if args.command == 'calibrate':
            controller.guard.calibrate(project=args.project, place=args.place, allow_edit=args.allow_edit)
            result = controller.calibration_preview(args.preview_dir)
            result['status'] = 'pending_boundary_review'
        elif args.command == 'approve':
            result = controller.approve_boundaries()
        elif args.command == 'check':
            result = controller.guard.validate()
        elif args.command == 'idle':
            result = controller.guard.release_to_idle()
        elif args.command == 'screenshot':
            path = args.save or str(Path('.cache/obs-viewport') / f'capture_{time.time_ns()}.{args.format}')
            result = controller.take_screenshot(
                source_name=args.source,
                save_path=path,
                image_format=args.format,
                image_width=args.width or None,
                quality=args.quality,
                auto_calibrate=not args.no_auto_calibrate,
                project=args.project,
                place=args.place,
                allow_edit=args.allow_edit,
                release_idle=not args.keep_active,
            )
        elif args.action == 'status':
            result = controller.get_record_status()
        elif args.action == 'chapter':
            controller.guard.validate()
            result = {'marked': controller.create_record_chapter(args.name)}
        else:
            controller.start_record(
                expect_motion=args.expect_motion,
                max_duration_sec=args.duration,
                auto_calibrate=not args.no_auto_calibrate,
                project=args.project,
                place=args.place,
                allow_edit=args.allow_edit,
            )
            print(json.dumps({'status': 'recording', 'duration_limit': min(args.duration, 300)}), flush=True)
            try:
                deadline = time.monotonic() + min(args.duration, 300)
                while time.monotonic() < deadline and not controller._guard_stop.wait(0.2):
                    pass
            finally:
                result = {'video': controller.stop_record(), 'status': 'pending_video_review'}
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (CaptureInvalid, RuntimeError, OSError, ValueError, WebSocketException) as error:
        print(json.dumps({'status': 'invalid', 'error': str(error)}, ensure_ascii=False), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
