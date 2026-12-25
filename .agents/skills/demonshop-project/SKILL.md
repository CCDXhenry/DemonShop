---
name: demonshop-project
description: DemonShop 项目身份、源码入口、多 Place（大厅/游戏）、Studio 包同步、工具及版本管理差异；处理本仓库开发工作时读取。
---
# DemonShop 项目

- 根目录以当前仓库为准，业务为共享合作布娃娃加工游戏：大厅组队匹配入场 + 游戏局内街道击晕、肩扛、存放池、覆盖率画符、祭坛转化、药水提交换金币及昼夜恐怖事件。
- **双场景 Studio 与目录映射**：
  - 大厅（Lobby）：PlaceId `110812537538556`，本地源码目录 `Scripts/`（轻量等待大厅：基础框架 + 组队匹配入场）。
  - 游戏（Game）：PlaceId `91202462830255`，本地源码目录 `Scripts-Game/`（主玩法：加工、商店、自动化、恐怖昼夜循环）。
  - 每次修改本地脚本或 Studio 实例前，必须读取 [multi-place-workflow.md](references/multi-place-workflow.md)，确认修改“大厅”还是“游戏”，严禁 AI 跨目录复制同步。
  - 修改或新增大厅与游戏都会使用的公共逻辑前，必须读取 [studio-package-map.md](references/studio-package-map.md)，确认写入位置属于共享包，并在交付时附带完整的「包同步说明」。
- 服务端入口 `ServerScriptService/ServerRoot.legacy.luau`；客户端入口 `StarterPlayer/StarterPlayerScripts/ClientRoot.local.luau`（分别位于 `Scripts/` 与 `Scripts-Game/`）。
- 业务模块位于 `ServerStorage/Scripts`、`ReplicatedStorage/Scripts/Client` 与 `Shared`；`Core` 和 `GameAnalytics` 为共享/第三方依赖，未经明确授权禁止修改。
- 通用规则读取相邻 `roblox-project-conventions` 和 `roblox-game-dev`；UI 专项读取 `roblox-ui-system`，优先于 SVN UI 旧规则。
- 本地文件为源码入口，经 Script Sync 同步。MCP 只读核对源码，Edit 模式修改 UI/模型/RemoteEvents，不启动未经请求的 Play，也不在 Edit 模式 `require` 业务模块。
- 静态常驻场景 `Workspace.NeonContractDistrict`（含街区、工位、锚点与已摆放自动化设施/解锁底盘）常驻游戏场景 `Workspace`，不放进 `ReplicatedStorage.Models`、不在启动时克隆，以 Studio 云端 Place 为准。
- 运行中动态创建/克隆的模型与道具模板统一以游戏场景 `ReplicatedStorage.Models` 为唯一来源，根目录仅放 6 个分类 `Folder`（`Characters`、`Weapons`、`CarryRigs`、`Items`、`Effects`、`Previews`），代码经 `Shared/ModelTemplates` 访问；恢复导出为 `Assets/Models/GameModels.rbxm`（仅含 `ReplicatedStorage.Models`，不含静态场景、`UnlockPad` 与已退役 `Club`）。不使用 ServerStorage 保存业务模型模板。
- 主 GUI 由 `UIManager.CreateGameScreenGui` 创建和持有；加工客户端只接收 GUI 引用。`GameFrameWrapper` 维护 HUD 根缩放，UIManager 维护窗口根缩放，嵌套包装器不重复缩放。资料补发只更新缓存和设置，不重复初始化业务。
- UI 唯一模板位于 `ReplicatedStorage.UI`。`GameScreenGui` 使用 `ScreenInsets = None`、`IgnoreGuiInset = true` 与固定 `1920×1080` `CenterFrame` 画布（所有屏幕 UI 含移动端触控操作容器 `TouchControlsFrame` 与自研固定跳跃键均固定在画布内，按 `PreferredInput == Touch` 控制显隐，不动态追踪原生 `JumpButton`）；`PaintFaceGui` / `PaintCellFrame` 用于本地身体笔迹；`ScreenLayoutGuideFrame` 仅作设计参考。可恢复导出在 `Assets/UI`，通过 MCP 导入，不作为运行时文件依赖。
- **UI 文本静态与动态本地化划分**：
  1. 静态预置纯英文文案（无变量）：`AutoLocalize = true`，不进 `GameTexts`；
  2. 动态赋值或含参数占位符文案：`AutoLocalize = false`，统一配置在 `GameTexts`；
  3. 纯装饰字符或纯图标控件：`AutoLocalize = false`，不进 `GameTexts`。
- **代码除注释与日志输出外严禁出现中文**：变量名、函数名、表字段 Key、内部字符串标识、Tag 与 Attribute 名称一律使用英文字符；面向玩家文案统一进 `GameTexts`。
- 基础总控为 `ServerGameManager` / `ClientGameManager`，按场景装配各自业务（大厅装配组队入场，游戏装配 `ProcessingManager` / `ClientProcessingManager`）。`ServerGameInfo.GetPlayerInfo` 返回无元表的原生 `GameConfig.PlayerInfo`；修订号、保存锁和关闭状态仅保存在私有 sessions，不公开 profile 包装。`ServerGameInfo` 唯一持有玩家资料，`PlayerInfo` DataStore 直接保存完整原生 `PlayerSaveInfo`，保留基础初始 `dataVersion = 0`，不新增版本或兼容历史存档。
- **`GameConfig` 目录约束与详尽中文注释规范**：`ReplicatedStorage/Scripts/Shared/GameConfig` 目录下仅允许存放由配表工具导出的 `*Data.luau` 与聚合入口 `init.luau`，严禁放入业务脚本、状态机或系统配置模块。`GameConfig` 保持参考框架分段赋值顺序，业务参数追加到末尾，**每一个配置字段、阈值、时长与开关都必须附带清晰的中文注释**（说明用途、单位与默认边界）。`SaveRules` 只做当前原生结构校验与快照复制。
- 基础初始化顺序为 AcquirePlayerSaveInfo → 地区/最终配置解析 → InitPlayerInfo（服务端事件、本玩家及其他玩家通知）→ 场景业务装配/GameReady；资料补发不重新初始化。离场或关服时取消加载并释放租约。`PlayerSaveInfoVersionUpdateTool` 仅保留基础框架预留接口，不注册迁移步骤。
- 客户端基础初始化禁用原生 Backpack。自定义统计按玩家缓存，8 秒批量发送，失败保留重试；离场队列与在途请求在基础总控的同一 25 秒关服预算内收尾。默认关闭时不创建发送循环或访问网络。清档传送携带 `GameConfig.CreateDefaultPlayerSaveInfo` 原生结构，并设 `gameStartPlaceId = GameConfig.LobbyPlaceId`。
- 保留通用玩家、消息、设置、商城、统计、声音和 UI 窗口框架；业务迁移不得删除这些基础能力。
- 参考基础框架为 PlaceId `17432470623`，仅只读；模块、公开方法和事件基线为 `Tools/Gameplay/foundation-reference.json`，门禁 `python Tools/Gameplay/check_foundation_contracts.py`。
- 基础框架 Edit 资源安装器 `Tools/Gameplay/build-foundation-assets.luau` 只增量补齐实例，不替换现有 HUD。基础网络 `NetMsg` 承载基础事件与双场景组队/返回大厅事件；`FoundationRequest` 仅作资料握手，`FoundationNotify` 已退役。游戏内加工网络为 `ProcessingNet`。
- Edit 资源构建器 `Tools/Gameplay/build-game-assets.luau`；离线规则回归 `python Tools/Gameplay/test_rules.py`。
- 存档元数据键集中于 `PlayerSaveLeaseRules.MetadataKeys`，保持持久化字符串兼容；业务代码通过常量访问，不直接改键。
- strict：`pwsh -File Tools/check-strict.ps1 <文件>`、`-Staged`、`-All`（同时支持大厅 `Scripts/` 与游戏 `Scripts-Game/`）。`sourcemap.json`、`sourcemap-lobby.json` 与 `sourcemap-game.json` 为生成缓存，不提交。现有共享库诊断与本次改动诊断分别报告。
- 录屏优先 Studio MCP 的 `video_capture`（或实时 schema 含录像参数的 `screen_capture`）。MCP 录像不可用或失败后，OBS 作为后备：默认场景 `DemonShop_Studio_Viewport`、来源 `DemonShop_Studio_Window`，Studio 标题默认匹配 `Place1`；可用 `ROBLOX_OBS_SCENE` / `ROBLOX_OBS_SOURCE` / `ROBLOX_OBS_PROJECT` 覆盖；工具位于 `Tools/Studio`，依赖 `requirements-obs.txt`。
- 商业音效：读取[商业音效任务与可复现示例](../../../功能文档/2026-12-03-商业音效任务.md)，按本地账本校验 WAV、旧 MP3 及目标体验。
- 音频工具位于 `Tools/Audio`；上传显式提供 names、sounds-dir、manifest、creator-type、creator-id、prefix。本项目也可显式传入 `--api-key-env SIXCUBE_ROBLOX_OPENCLOUD_KEY`。部署工具只生成 Luau，检查目标后经 MCP 执行。
- 动画工作流与自动发布工具：通用规范见 `.agents/skills/roblox-animation-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-animation-workflow`）；独立动作预览场景 `72800180534599`（Edit 模式），配套插件 `Plugins/DemonShop/AnimPreviewStudio.plugin.lua`（工具箱 `演出与动画 → Edit 动画动态预览`）；发布工具 `Tools/Gameplay/publish-studio-animations.luau`（默认归属群组 `33977495`，支持经 Studio MCP `execute_luau` 批量创建/版本覆盖 `CreateAssetVersionAsync` 并自动回填 `targetAnimationsFolder`，减少手工逐条抄写动画 ID）；怪物动画预览、动态 `Model:Scale` 贴地与攻击范围唯一实例源规范见 `roblox-project-conventions/references/model-structure.md`。
- 游戏内虚拟形象工作流：通用规范见 `.agents/skills/roblox-ingame-avatar-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-ingame-avatar-workflow`；个人自用 UGC Bundle 走 `.agents/skills/roblox-avatar-workflow/SKILL.md`）。本项目参数：群组 `33977495`、模板 `ReplicatedStorage.Models.Characters.WizardAvatar`、建模/上云脚本 `Tools/Gameplay/build_wizard_avatar.py` 与 `upload_wizard_avatar.py`、接入脚本 `ServerAvatarNormalizeManager.luau`、`FirstPersonController.luau`、`OpeningFilm/OpeningActors.luau`。
- UI 离线工具：`python Tools/UI/build_screen_layout_guide.py <实测samples.json> --output-dir .cache/layout`。
- SVN 文件及 External 不纳入 Git；保留所有 .svn。不发布 Package。提交、推送与资产发布分别按实际授权执行。
- 新增/维护业务脚本首行中文作用注释，第二行 `--!strict`。用户要求保存的设计文档放根目录 `功能文档/`。
- **交付时的包同步说明**：每次完成涉及代码、配置、UI、模型或资源的改动后，最终回复必须包含明确的「包同步说明」（说明受影响的 Studio 包路径、来源与目标场景，或不需要包同步的原因）。
