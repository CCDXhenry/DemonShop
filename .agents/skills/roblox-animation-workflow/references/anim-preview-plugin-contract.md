# AnimPreviewStudio 插件协作契约

本文档定义 AI 生成/维护的预览展台与 Studio Edit 动态预览插件 `AnimPreviewStudio`（`ProjectToolsBridge_v2` 端点 `anim-preview`）之间的标准数据结构与安全约定。

## 1. 插件模式与入口约定
- **运行模式**：仅限 Roblox Studio **Edit 模式**（`RunService:IsRunning() == false`）。
- **工具箱入口**：`ProjectToolsBridge_v2` → `演出与动画` → **`Edit 动画动态预览`**（`id = "anim-preview"`）。
- **支持双模式**：
  - **展台批量模式（Stage）**：自动扫描 `Workspace` 顶层 `Folder` 中带预览属性的 Rig，同步驱动整组展位。
  - **单 Rig 模式（Single Rig）**：绑定或自动跟随 Explorer 选中的任意带 `Motor6D` 模型，汇总 `AnimSaves`、`Selection` 与共享动画容器中的全部 `KeyframeSequence` 点选即播。

## 2. 展台目录与属性标准

推荐在独立预览场景 `Workspace` 中按如下结构摆放（幂等重建，与既有展台错开坐标）：

```text
Workspace/
└── <StageFolderName>/                 -- 例如 NightZombiePreview / MonsterPreview
    ├── Backdrop (Part, Anchored=true) -- 可选：衬托模型剪影的深色背板
    ├── 01_<AnimName>/                 -- 单个展位目录（支持直接放 Model 或子 Folder 包一层）
    │   ├── Deck (Part, Anchored=true) -- 展位底座，顶面高度明确
    │   ├── Caption (Part + SurfaceGui)-- 标牌，Face=Front 对准正面镜头
    │   └── Preview_<AnimName> (Model) -- 克隆自目标 Rig，必带预览属性
    ├── ...
    └── <EditorRigName> (Model)        -- 不加预览属性，保持原始 C0/C1 干净
        └── AnimSaves (Folder)         -- 放入全部 KeyframeSequence 副本供 Animation Editor 打开
```

### 展位 Rig 识别属性（任选其一，类型为 `string`）
插件按以下顺序扫描 Rig 属性以匹配动画名：
1. `PreviewAnim`（新展台推荐）
2. `PreviewZombieAnim`（兼容既有夜间僵尸展台）
3. `PreviewGait`（兼容既有步态展台）

属性值必须与 `KeyframeSequence.Name` 完全一致。

### 动画源查找优先级
- **展台批量模式**：
  1. `ReplicatedStorage.DemonShop_Animations`（若存在对应名称的 `KeyframeSequence`）
  2. 展台 `Folder` 后代节点中的同名 `KeyframeSequence`
- **单 Rig 模式**（合并去重后显示，附来源标签）：
  1. `[AnimSaves]`：绑定 Rig 下的 `AnimSaves` 子目录
  2. `[Selection]`：当前 Explorer 同时选中的 `KeyframeSequence`
  3. `[Shared]`：`ReplicatedStorage.DemonShop_Animations`

## 3. 物理与 `BaseC0` 防误保存约定
- **Rig 锚定要求**：`HumanoidRootPart.Anchored = true`，其余所有子肢体 `Anchored = false`（确保 `Motor6D.C0` 更新与 Studio Animation Editor 均正常工作）。
- **禁止污染绑定姿态**：
  - 插件优先读取 `Motor6D` 上已有的 `BaseC0` 属性（若无则仅在内存字典中缓存原始 `C0`，不写脏场景属性）。
  - 停止复位、切换模式/Rig、关闭面板、进入 Play 或插件卸载时，插件会自动将所有已驱动 `Motor6D` 还原为 `baseC0` 且 `Transform = CFrame.identity`。
- **与临时会话脚本兼容**：若此前曾通过 `execute_luau` 启动旧的 `_G.__NightZombieEditPreview` 临时循环，插件启动驱动时会自动调用其 `stop(true)` 接管，避免双循环叠加抖动。
- **可选 Run 态脚本**：若展台附带 `RunContext = Client` 的预览脚本，请在 Play 启播前先还原 `BaseC0` 属性，再改用 `KeyframeSequenceProvider:RegisterKeyframeSequence` + `Animator:LoadAnimation` 播放。

## 4. 防滑步滚动刻度条联调指南
- 验收 `Walk` / `Run` 时，推荐引导用户打开插件底部 **「防滑步滚动刻度条（临时，不保存）」**：
  - 插件会在目标 Rig 脚底临时生成 `Archivable = false` 的 `__DemonShop_AnimPreviewTreadmill`（6 条柔和半透明 Neon 横向刻度条），沿 Rig 局部 `+Z`（后方）按输入速度匀速循环滚动；
  - 将速度输入框设为阶段 3 FK 实测的 `recommendedCadence`（`studs/s`），并配合 `0.5x` 或 `0.25x` 倍速与 `-1/+1 帧` 步进观察；
  - **合格判据**：支撑脚落地后，脚掌与经过的刻度条保持相对锁死，无明显前后溜滑或穿入底座。
  - 关闭开关、停止复位或关闭面板时临时目录会自动销毁，绝不写入场景文件。
