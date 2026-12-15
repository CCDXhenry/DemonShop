---
name: roblox-obs-capture
description: 录制 Roblox Studio Play 视口。优先使用 Studio MCP 的 video_capture，或实时 schema 含录像参数的 screen_capture；工具不在列表中或调用失败时，再用 OBS 校准并采集 Windows 客户端视口。用户要求录屏、检查动作、闪烁或时机，或排查 OBS 抓错窗口、裁切偏移、黑屏与冻结时使用。普通 MCP 截图无需调用。
---

# 录屏：Studio MCP 优先，OBS 后备

Play 录像先走 Roblox Studio MCP。静止画面继续用 `screen_capture`，不把每次看图改成录像。MCP 录像工具不在当次列表中，或调用失败、超时、没有可核验的视频文件时，再走下方 OBS 流程。实例、日志和运行状态检查继续使用已有 Studio 工具。

## MCP 优先路径

- 录像只用于动作、闪烁、时机，或用户明确要求录屏。单帧继续 `screen_capture`。
- 确认当前任务已授权 Play 再启动 Play。调用本 skill 本身不构成启动游戏的授权。不修改游戏源码来实现捕获。不改 `CameraType`，不用 `camera_position` 锁视角。
- 先 `list_roblox_studios`，按目标场景取 PlaceId（大厅 `110812537538556` / 游戏 `91202462830255`）的 `studio_id`，再读当次工具 schema。有 `video_capture` 就用它。没有时，若 `screen_capture` 的实时参数包含录像模式，按该 schema 调用。参数与文档不一致时以实时 schema 为准。
- 预期调用仅在 schema 仍是这一形时使用：Play 的 Client 上 `is_start: true`，动作结束后 `is_start: false`。核验返回的视频、manifest、frame_times 和 warnings。`status` 为 `partial`，或没有视频文件，不算通过。
- 工具不在列表中，或调用失败（含 `Target is not reachable`、VRAM 不足、超时）时，说明原因后进入 OBS 流程。MCP 失败后不得仍宣称 MCP 验收通过，也不得跳过 OBS 的校准和丢帧检查。
- 用户点名要 OBS，或要求 60 FPS、客户区裁切和丢帧连续性证明时，直接用 OBS。

## OBS 后备：工具与前提

OBS 采集走本地 WebSocket，不依赖 Studio MCP。普通 MCP 截图无需改走 OBS。

- 复用仓库 `Tools/Studio/obs_media_tool.py`、`obs_controller.py`、`obs_studio_bridge.py` 和 `obs_verify_video.py`，不要临时另写一套截屏或自动绑定脚本。
- 确认当前任务已授权 Play 验证再启动 Play；配置 OBS 或调用本 skill 本身不构成启动游戏的授权。不修改游戏源码来实现捕获。
- OBS 已启动并开启本地 WebSocket 服务，默认 `127.0.0.1:4455`。需要认证时使用环境变量 `OBS_WEBSOCKET_PASSWORD`，不打印、提交密码或为方便连接关闭认证。建议在 OBS 保持禁用实时预览（`PreviewEnabled=false`），减少对桌面/高分屏合成的影响。
- Python 依赖声明在 `Tools/Studio/requirements-obs.txt`；视频文件核验需要 PATH 中的 `ffmpeg`、`ffprobe`。先检查现有环境，缺失时才安装所需依赖。
- 保持目标窗口未最小化、选中对应视图（默认要求 Play 的“客户端 / Client”文档标签；仅在显式需要捕获编辑视口时加 `--allow-edit`）。支持多窗口同时开启：不指定 `--place`/`--project` 时自动识别唯一可用视口，也可通过 `--place lobby|game`（对应大厅 `110812537538556` / 游戏 `91202462830255`）或 `--project <标题关键字>` 指定。

## 校准与采集

以下命令在项目根目录运行。公共专用场景/来源与空闲场景默认为 `Roblox_Studio_Viewport` / `Roblox_Studio_Window` / `场景`，可通过 `ROBLOX_OBS_SCENE`、`ROBLOX_OBS_SOURCE`、`ROBLOX_OBS_IDLE_SCENE`、`ROBLOX_OBS_PROJECT` 环境变量覆盖。

`screenshot` 与 `record start` **默认在采集前自动重校准，并在采集结束后自动停用捕获源并切回空闲场景 `场景`**（避免 WGC 长期常驻导致鼠标/桌面延迟；下次采集自动快速唤醒，布局变化则自动重校准）。如需手动切回空闲态可执行 `obs_media_tool.py idle`；截图时加 `--keep-active` 可保持源激活。录像进行期间若窗口或布局发生变化，后台守卫仍会立即中止录像并标为 `invalid`。

```powershell
# 自动识别唯一 Play 窗口（或指定 --place lobby|game / --project <关键字>）
python Tools/Studio/obs_media_tool.py screenshot --place game --save .cache/obs-viewport/example.png
python Tools/Studio/obs_media_tool.py record start --place game --duration 15 --expect-motion

# 按需捕获 Edit 编辑模式视口（不启动 Play）
python Tools/Studio/obs_media_tool.py screenshot --place game --allow-edit --save .cache/obs-viewport/edit.png

# 只读检查当前校准状态 / 手动切回空闲态
python Tools/Studio/obs_media_tool.py check
python Tools/Studio/obs_media_tool.py idle
```

工具通过只读 Win32 / UI Automation 识别 `QEngineWidget`，按实际物理像素裁剪客户区、设置 1:1 画布与输出及 60 FPS。不要根据桌面截图的逻辑坐标手填裁剪值，也不要套用历史分辨率。当前编码器要求偶数宽高；遇到奇数像素视口时，工具会自动**向上取偶数**（画布最多 +1px，游戏画面 1:1 完整保留不裁剪，右侧/底部最多多 1px 黑边）。

如需在正式采集前人工核验边界预览并锁定静态校准，仍可使用手动两步流程，并在采集时传入 `--no-auto-calibrate`：

```powershell
python Tools/Studio/obs_media_tool.py calibrate --place game
# 打开 .cache/obs-viewport/acceptance/window-reference.png 与 viewport.png 确认四边完整
python Tools/Studio/obs_media_tool.py approve
python Tools/Studio/obs_media_tool.py screenshot --no-auto-calibrate --save .cache/obs-viewport/example.png
```

仅在测试安排了持续运动时加 `--expect-motion`，静止场景应省略。录像命令在前台持续守卫并自动停止，最长 300 秒；Python 调用方在完成 Play 校准后使用 `RobloxRecordSession` 上下文。不要使用旧版跨进程 `record start/stop` 调用，也不要直接点击 OBS 录制按钮或用热键绕过守卫。

## 失效与验收

- 截图取最终合成场景，必须与录像构图一致，保留原始尺寸。不要用原始窗口源截图代替裁剪后的成果。
- 每次采集检查窗口身份、DPI、客户区、原生视口边界和 OBS 来源、场景、变换及输出设置。窗口重启、位置或尺寸变化、面板影响视口、切换文档/服务器视图、停止 Play 或 OBS 配置变化时，按检查结果重新校准。
- `invalid` 是持久失效状态，恢复旧布局也不能自动放行。遇到黑屏、目标丢失、边界变化或疑似冻结，保留失败原因并停止本轮取证；不能忽略错误、自动重绑其他窗口或自动降级 MCP 后仍声明 OBS 验收通过。
- 文件存在、接口成功和能播放均不足以证明准确。录像结束后运行下面的核验命令，检查实际尺寸、60 FPS、完整解码和首中尾关键帧；有运动要求时还须确认画面更新。核对录像边车 JSON 中渲染/编码丢帧差值，任一大于零不通过连续性验收。

```powershell
python Tools/Studio/obs_verify_video.py "录像返回的绝对路径.mp4"
```

- 文件核验通过后的 `pending_visual_review` 仍须逐一查看首、中、尾关键帧，确认边界、HUD 和预期画面。只有机器检查和视觉核验均通过，才将结果标为验收通过。
- 守卫采用采样而非逐帧监控，实际检查间隔受机器负载影响。不要承诺识别两次检查间变化又恢复的瞬态布局，也不要承诺单张截图与某个渲染帧严格同步；单帧闪烁和短暂特效应提前连续录制再抽帧。

## 交付与维护

- 校准、备份及采集产物默认位于 `.cache/obs-viewport/`，属于本机状态，不提交 Git；报告保留有效时段和采集时校准信息，不把句柄、尺寸或本次成功结果当作下次仍有效的依据。
- 交付专用场景名称、有效截图和录像路径、实际验证结果及限制；结束时停止自己启动的录制。若结束了自己启动的 Play，说明下一次 Play 需要重新校准，不要将失效状态伪装为“就绪”。
- 修改采集工具后执行 `python -m unittest discover -s Tools/Studio -p test_obs_integration.py -v`。默认回归不启动 Play；实机用例需先完成 Play 校准与复核，再显式设置 `OBS_LIVE_TESTS=1`。区分离线回归、实际录像检查和未执行场景。
- 仅维护 skill、文档或本地 Python 采集工具时，无需 Script Sync / Package 同步；不据此提交、推送或发布项目。
