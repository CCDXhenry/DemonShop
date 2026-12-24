---
name: roblox-animation-workflow
description: Roblox 角色与怪物动画端到端工作流：涵盖参考动作拆解（视频/Mixamo 特征提炼）、程序化 KeyframeSequence 生成与防滑步力学（交替支撑、Ground-Lock FK 贴地、实机 cadence 测算）、按 AnimPreviewStudio 插件契约搭建 Edit 动态预览展台、验收后批量首次发布或 CreateAssetVersionAsync 原地版本覆盖及实机接入。当用户要求制作/修改/调优 Roblox 动作动画、修复走路滑步、搭建 Edit 动态预览展台、与 AnimPreviewStudio 插件配合，或发布/覆盖群组动画资产时使用。
---

# Roblox 动画端到端工作流 (`roblox-animation-workflow`)

本 Skill 规范从动作参考拆解、程序化 `KeyframeSequence` 制作、全帧 FK 防滑步校验、Edit 动态预览验收到资产发布与实机接入的完整闭环，并与 Studio 本地插件 `AnimPreviewStudio` 协同工作。

> 项目专属参数（预览场景 PlaceId、发布群组 ID、动画目录路径）统一由各业务项目的 `AGENTS.md` / 项目 Skill 提供，本公共 Skill 保持通用脱敏。

## 5 阶段标准工作流

### 阶段 1：需求对齐与参考拆解
1. **明确边界**：确认目标 `Rig`（R15 / R6 / 自定义怪物骨骼）、动作清单（`Idle` / `Walk` / `Run` / `Action`）、循环属性（`Loop`）、优先级（`Enum.AnimationPriority`）以及是否需要同时配合表情/挂件替换。
2. **参考动作拆解**：
   - **参考视频（`.mp4` 等）**：逐帧读取关键节拍，提炼时长、站姿错步、重心转移曲线、躯干扭转、手臂状态（下垂死沉/前伸/护胸）与头部歪斜/俯仰节奏。
   - **Mixamo 等外部参考**：提取可辨识的轮廓特征（驼背角度、步幅比例、跛行节奏、扑抓幅度），优先保留“可一眼读出性格”的核心特征；所有最终 `AssetId` 集中放在配置表中，后续可一键替换为 FBX 重定向导出的资产。
3. **关联表情 Decal 提醒**：若动作验收同时涉及面部表情贴图（`Decal.Texture`），必须先解析出真实图像纹理 URI，严禁把商品/Decal ID 直接写入 `Decal.Texture`。

### 阶段 2：编写本地程序化 `--!strict` 生成脚本
- 默认采用 **30 FPS** 采样、首尾帧严格闭合（`t = 0` 与 `t = duration` 姿态一致，循环无跳帧）。
- 使用纯 Luau 构建完整 `KeyframeSequence` → `Keyframe` → 层级 `Pose` 树（名称必须与目标 `Rig` 的 `Motor6D.Part1` 严格一致）。
- **坐标系与力学规范**：编写前必读 [fk-groundlock-and-cadence.md](references/fk-groundlock-and-cadence.md)，严禁凭感觉写反四肢/躯干旋转方向，也严禁使用双腿同相脉冲导致平移滑步。
- 保存至项目 `Tools/Gameplay/` 下的 `.luau` 工具脚本，首行中文作用注释、第二行 `--!strict`，并通过项目 strict 检查（0 Error）。

### 阶段 3：全帧 FK 数学与防滑步硬校验（必须先于人工验收）
在交付预览前，对每套动画执行全帧 Forward Kinematics（FK）扫描并输出数值报告：
1. **脚底贴地净空**：移动循环应确保任意帧最低支撑脚贴近 `restFootY`（建议执行 Ground-Lock 求解使支撑脚净空接近 `0.000`，消除浮空与踩地穿模）。
2. **连续后蹬无停滞**：验证 `Walk` / `Run` 任意相邻帧中支撑脚水平向后推进速度连续（`reverseFrames = 0`、`stallFrames = 0`）。
3. **头部/面部朝向可读**：验证 `Head` / `FaceShell` 世界俯仰角（一般控制在 `-5° ~ -20°`，避免低头看地导致表情不可见或仰头看天）。
4. **步频 `cadence` 测算**：记录 `stridePerCycle` 与 `recommendedCadence = stridePerCycle / duration`，供阶段 5 精确匹配移动速度。

### 阶段 4：按 `AnimPreviewStudio` 契约搭建 Edit 动态预览
- 先确认目标为独立预览场景的 **Edit 模式**（未明确要求不得启动 Play）。
- 严格遵守 [anim-preview-plugin-contract.md](references/anim-preview-plugin-contract.md) 的目录结构与属性契约：
  - 将 `KeyframeSequence` 存入项目共享动画容器（如 `ReplicatedStorage.DemonShop_Animations`）并在预览 `EditorRig.AnimSaves` 放一份副本（保持 `EditorRig` 原始 `C0`/`C1` 干净，供 Studio Animation Editor 直接编辑）；
  - 展台 Rig 写入 `PreviewAnim`（或兼容属性 `PreviewZombieAnim` / `PreviewGait`），`HumanoidRootPart.Anchored = true`、其余部位 `Anchored = false`；
  - 提醒用户通过 Studio 插件 **`Edit 动画动态预览`（`AnimPreviewStudio`）** 的「展台批量模式」或「单 Rig 模式」进行动态检视，利用倍速（`0.25x ~ 2x`）、时间轴拖拽、`-1/+1 帧` 步进与**脚下防滑步滚动刻度条**（临时 `Archivable = false`、填入 `recommendedCadence`）直观验收。
- **验收门禁**：若后台 Edit 截图返回纯白/不可见，必须如实说明，不得声称已完成像素级目视确认；等待用户在 Studio 视口明确确认通过后，方可进入阶段 5。

### 阶段 5：发布 / 原地版本覆盖与实机接入
1. **首次发布**：通过项目批量发布工具调用 `AssetService:CreateAssetAsync(seq, Enum.AssetType.Animation, req)` 发布至项目指定群组，确认全部返回有效正整数 `AssetId`（任一条失败即停止汇报）。
2. **二次调优原地覆盖（推荐）**：对已接入配置的动作做微调/防滑步重做时，优先调用 `AssetService:CreateAssetVersionAsync(seq, Enum.AssetType.Animation, existingAssetId, req)` 原地更新版本号。**优势**：`AssetId` 不变，无需修改配置表、无需触发多场景包同步。
3. **业务接入与防滑步校准**：
   - 将新发布动画 URI 集中写入项目配置与预加载清单（避免首次播放卡顿）；
   - 在运动控制逻辑中按动作键读取各自的 `recommendedCadence`，通过 `track:AdjustSpeed(math.clamp(speed / cadence, minRate, maxRate))` 匹配真实移速，并检查 `maxRate` 是否会截断慢步态；
   - 切换动作/状态/昼夜时做好旧轨道平滑淡出与销毁清理，防止残余轨道叠加。
4. **收尾检查**：运行项目 `--!strict` 检查与相关离线回归，并在交付回复中附明确的「包同步说明」。

## 避坑与反模式清单
- ❌ **严禁**未经用户预览确认就直接向群组发布大量正式动画资产。
- ❌ **严禁**在 Edit 态留着被动态预览改脏的 `Motor6D.C0` 直接保存模型（务必使用 `AnimPreviewStudio` 插件自动还原 `BaseC0`）。
- ❌ **严禁**给 `Walk` 左右腿写重叠脉冲相位（会产生双腿同前/同后、中段停滞与严重平移滑步）。
- ❌ **严禁**所有差异化步幅的行走动画共用同一个硬编码 `cadence`。
- ❌ **严禁**把 Decal 商品 ID 直接写进 `Decal.Texture`。
