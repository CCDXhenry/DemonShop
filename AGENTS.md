# DemonShop 开发入口

处理代码、配置、Studio 或资源前读取 [.agents/skills/demonshop-project/SKILL.md](.agents/skills/demonshop-project/SKILL.md)。

- 多场景工作流与场景切换确认：[.agents/skills/demonshop-project/references/multi-place-workflow.md](.agents/skills/demonshop-project/references/multi-place-workflow.md)（大厅 `110812537538556` ↔ `Scripts/`；游戏 `91202462830255` ↔ `Scripts-Game/`）。
- 共享包与非包脚本映射：[.agents/skills/demonshop-project/references/studio-package-map.md](.agents/skills/demonshop-project/references/studio-package-map.md)（修改公共逻辑前必查；交付附「包同步说明」；严禁 AI 跨目录复制代码）。
- 通用 Roblox/Luau：`.agents/skills/roblox-game-dev/SKILL.md`（SVN External，只读）。
- 工程、配置、网络、模型、配表：`.agents/skills/roblox-project-conventions/SKILL.md`。
- UI 设计、模板、文本拟合与适配：`.agents/skills/roblox-ui-system/SKILL.md`。
- 明确要求优质模型、UI、VFX：`.agents/skills/quality-instance-workflow/SKILL.md`。
- 音频：`.agents/skills/roblox-audio-workflow/SKILL.md`。
- 动画与动作预览：`.agents/skills/roblox-animation-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-animation-workflow`）。本项目独立动作预览场景 `72800180534599`（Edit 模式），配套插件 `Plugins/DemonShop/AnimPreviewStudio.plugin.lua`（`ProjectToolsBridge_v2`：`演出与动画 → Edit 动画动态预览`），动画群组发布归属 `33977495`（二次调优优先 `CreateAssetVersionAsync` 原地覆盖）。
- 游戏内虚拟形象与替身接入：`.agents/skills/roblox-ingame-avatar-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-ingame-avatar-workflow`；个人自用 UGC Bundle 走 `.agents/skills/roblox-avatar-workflow/SKILL.md`）。本项目参数：群组 ID `33977495`、模板 `ReplicatedStorage.Models.Characters.WizardAvatar`（`Assets/Models/WizardAvatar/` + `Tools/Gameplay/build_wizard_avatar.py` / `upload_wizard_avatar.py`）、服务端替身器 `Scripts-Game/ServerStorage/Scripts/ServerGameManager/ServerAvatarNormalizeManager.luau`、第一人称显手 `FirstPersonController.luau`、过场动画热替换 `OpeningFilm/OpeningActors.luau`。
- 角色配音、剧情台词和情绪化语音默认使用公共库 `audio-voxcpm2-voice`（[voxcpm2-voice](.agents/skills/voxcpm2-voice/SKILL.md)）。龙头沿用[恶魔 A 版声线与复现参数](.agents/skills/roblox-audio-workflow/references/demon-voice.md)。已选定台词复用正式 WAV，部署遵循项目音频工作流。
- 本地化：`.agents/skills/roblox-localization-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-localization-workflow`）。
- Excel 配表生成与美化：`.agents/skills/roblox-excel-table-workflow/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit/Skills/roblox-excel-table-workflow`）。
- 录屏：`.agents/skills/roblox-obs-capture/SKILL.md`。优先 Studio MCP 录像，不可用或失败再用 OBS。普通 MCP 截图不因此改走 OBS。
- 分析报告速览与核对：全局 Skill `review-report-digest`（`~/.agents/skills/review-report-digest/SKILL.md`）。手动总结并实证核对 `每日代码分析报告/` 与 `每周架构分析报告/`，支持本地 `.cache/` 忽略/暂缓记忆。
- 默认公共资产和技能库为 `../Roblox-Development-Kit`。通用技能在公共库维护，项目仅保留目录联接和业务差异。`.agents/skills/rdk-reuse/SKILL.md` / `.agents/skills/rdk-capture/SKILL.md`（Junction 联接至 `../Roblox-Development-Kit`）。新建通用模块（UI 动效、物理、网络、角色、VFX、音频、交互等）前，先读取 `../Roblox-Development-Kit/CATALOG.json`；命中时使用 `rdk-reuse` 评估并适配接入。

脚本只编辑本地文件（写前先确认目标为大厅 `Scripts/` 或游戏 `Scripts-Game/`，单次只改一处），经现有 Script Sync 同步，不通过 MCP 覆写源码，不引入 Rojo。持久实例只在 Edit 模式修改。未明确要求不启动 Play。
除注释（`--`）与日志（`print`/`warn`/`error`）外代码中严禁出现中文，面向玩家文案统一进 `GameTexts`；`GameConfig/` 目录仅限 `*Data.luau` 与 `init.luau`，且每个配置字段必须附带详尽中文注释。

静态常驻场景（`Workspace.NeonContractDistrict` 及其街道、建筑、工位、锚点与已摆放的 `AutomationLine` / `UnlockPads`）直接常驻 `Workspace`，不得放入 `ReplicatedStorage.Models`，也不在服务端启动时克隆。

`ReplicatedStorage.Models`（`Folder`）仅作为**运行时动态创建/克隆模板**的唯一实例来源，根目录禁止散放模型，必须按 6 个语义子目录分类存放，业务代码统一通过 `Shared/ModelTemplates` 访问：
- `Characters`：`WhiteR15-People`、`WhiteR15-Gold`、`WhiteR15-Diamond`、`HellBrute_1`、`HellBrute_2`、`AutoClerk`
- `Weapons`：`W01_RustyPan` ~ `W06_AbyssalHammer`（可装备 `Tool` 与内嵌 `Visual` 供发放、工具栏和商店视口共用）
- `CarryRigs`：`CarryRig_T1` ~ `CarryRig_T4`（角色背饰与商店视口共用）
- `Items`：`Potion`
- `Effects`：`ThrowAim`
- `Previews`：`T0`（徒手搬运商店预览）、`ViewportWorld`（3D 视口空容器）

`Assets/Models/GameModels.rbxm` 仅归档分类后的 `ReplicatedStorage.Models`（不含静态场景、不含运行时不克隆的 `UnlockPad` 与已退役的 `Club`）；静态场景以 Studio 云端 Place 为准。模型归档以 Studio Edit 实例树为准，并同步更新 `GameModels.rbxm`。

UI 专项以 roblox-ui-system 为准：全端固定 1920×1080 Center 画布（ScreenInsets=None，含移动端虚拟按键与自研固定跳跃键，禁止脱离画布或动态追踪原生跳跃键）、模板唯一来源、屏幕单行文本二分拟合、描边 ScaledSize；这些覆盖 SVN UI reference 中对应旧规则。
