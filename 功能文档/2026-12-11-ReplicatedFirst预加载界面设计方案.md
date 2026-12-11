# ReplicatedFirst 预加载界面设计方案

> 文档状态：已对齐方案（待实施）
> 创建日期：2026-12-11
> 适用范围：DemonShop 双场景（游戏场景 `91202462830255` ↔ `Scripts-Game/`、大厅场景 `110812537538556` ↔ `Scripts/`）

---

## 1. 背景与目标

当前项目中大厅（`Scripts/`）与游戏（`Scripts-Game/`）的 `ReplicatedFirst` 均为空目录，客户端启动链路仅在 `StarterPlayerScripts/ClientRoot.local.luau` 阶段才开始初始化 `ClientGameManager` 与资源预加载（大厅预加载基础 UI/音效，游戏启动 `ClientPreloadManager.PrepareGame` 分级下载与预热）。这导致以下体验问题：

1. **进场默认灰屏**：进入 Place 初期在 `ReplicatedStorage` 与场景完全复制前，玩家会看到 Roblox 默认加载界面。
2. **首屏就绪前画面跳变**：`game:IsLoaded()` 后到玩家资料握手完成、主 HUD（`GameScreenGui`）创建完成以及首屏关键资产下载完成之间，可能短暂裸露未初始化的场景或默认视角。
3. **跨场景传送断层**：大厅与游戏之间通过服务端 `TeleportAsync` 传送时未挂载自定义传送界面，会闪现 Roblox 默认传送画面。

本方案旨在新增一套商业级、双场景通用的 `ReplicatedFirst` 预加载界面与传送衔接体系，在保证首屏极速、平滑、不卡死的前提下，严格遵循项目 `roblox-ui-system` 规范与 Studio Package 同步约定。

---

## 2. 多场景架构与 Studio 包同步设计

### 2.1 落地顺序与独立包结构

- **优先落地场景**：先在**游戏场景**（`Scripts-Game/`，PlaceId `91202462830255`）搭建与验证，避免在未建包前产生双份散落代码。
- **独立共享包容器**：在游戏场景 `ReplicatedFirst` 下建立容器 `PreloadSystem`（`Folder`）：
  - `ReplicatedFirst.PreloadSystem.PreloadClient`（`LocalScript`）：预加载界面总控逻辑，进场第一时间接管屏幕并驱动进度、超时、跳过、淡出与传送界面预注册。
  - `ReplicatedFirst.PreloadSystem.LoadingScreenGui`（`ScreenGui`）：在 Studio Edit 模式下预制的霓虹暗黑主题 UI 模板。
- **包同步方式**：完成游戏场景开发与验证后，在 Studio 中将 `ReplicatedFirst.PreloadSystem` 整体 **Convert to Package**，再于大厅场景（`110812537538556`）拉取该包，实现脚本与 UI 模板的一键双侧一致同步。**严禁 AI 跨 `Scripts/` 与 `Scripts-Game/` 目录复制代码。**

### 2.2 场景自适应适配策略

`PreloadClient` 通过 `game.PlaceId` 与 `ReplicatedStorage` 中现有模块按需适配双场景，无需维护两套脚本：

| 维度 | 游戏场景（`91202462830255`） | 大厅场景（`110812537538556`） |
|---|---|---|
| 引擎加载阶段 | `game:IsLoaded()` | `game:IsLoaded()` |
| 资料与主 HUD 阶段 | 监听 `ClientGameManager` 写入的 `LocalPlayer` 就绪标记 | 监听 `ClientGameManager` 写入的 `LocalPlayer` 就绪标记（同源共享包） |
| 首屏资产阶段 | 读取 `ClientPreloadManager` 的 **P1（Critical）** 下载进度与完成标记（`PreloadCriticalProgress` / `PreloadCriticalDone`） | 若未检测到 `ClientPreloadManager`，由 `PreloadClient` 在 `ReplicatedStorage` 就绪后监测/执行大厅基础 UI 与 `Sounds.UI` 等关键资产下载进度 |
| 后续后台预加载 | P2（High）、P3（Normal）及 `AssetWarmup` 渲染预热在界面退出后继续后台执行 | 其余非首屏资源由大厅既有逻辑继续执行 |

### 2.3 受影响的现有模块与包同步规划

1. **现有共享包改动（需在游戏侧修改后发布包更新，大厅侧拉取）**：
   - `ReplicatedStorage.Scripts.Shared.GameTexts`（`PackageId: rbxassetid://93924306502973`）：新增 `GameTexts.Preload` 节点，集中管理阶段状态文案与轮播 Tips（遵守代码内零中文规范）。
   - `ReplicatedStorage.Scripts.Client.ClientGameManager`（`PackageId: rbxassetid://109977529802254`）：在 `OnPlayerInfo` 中完成 `UIManager.CreateGameScreenGui()`、`self.scene:Start(gui)` 且置 `self.started = true` 后，向 `Players.LocalPlayer` 写入就绪 Attribute（如 `PreloadHudReady = true`）；在 `Destroy()` 时清理对应 Attribute。
2. **新增共享包（需在 Studio 新建并发布包，大厅侧拉取）**：
   - `ReplicatedFirst.PreloadSystem`（含 `PreloadClient` 与 `LoadingScreenGui`）。
3. **场景独占改动（仅游戏场景 `Scripts-Game/`，不需要包同步）**：
   - `ReplicatedStorage.Scripts.Client.ClientPreloadManager`：补充向 `Players.LocalPlayer` 写入 P1 Critical 下载进度（`0 ~ 1`）与完成标记的属性更新（或提供只读事件/进度查询供实时同步），确保 `PreloadClient` 能实时反映真实 P1 下载进度，同时不引入反向依赖。

---

## 3. 加载阶段、退出条件与超时/跳过策略

### 3.1 加权进度模型（单调平滑）

整体进度条采用分段加权目标值 + 每帧 `RenderStepped` 平滑插值（只进不退），避免进度条卡顿或倒退：

| 阶段 | 权重区间 | 判定来源 | 阶段描述（示例键） |
|---|---|---|---|
| **阶段 1：引擎与场景加载** | `0% ~ 20%` | `game:IsLoaded()` | `LoadingWorld`（正在加载场景基础结构） |
| **阶段 2：玩家资料与主界面** | `20% ~ 45%` | `LocalPlayer:GetAttribute("PreloadHudReady") == true` | `SyncingProfile`（正在同步玩家档案与界面） |
| **阶段 3：首屏核心资产** | `45% ~ 100%` | 游戏：`PreloadCriticalProgress`（`0..1`）与 `PreloadCriticalDone`<br>大厅：基础 UI / 音效预加载完成 | `LoadingAssets`（正在加载核心资产） |
| **阶段 4：收尾进入** | `100%` | 三项退出条件同时满足 / 触发超时 / 玩家点击跳过 | `Ready`（准备就绪，即将进入） |

> 注：若阶段 2 与阶段 3 在真实运行中并发推进（例如 `ClientPreloadManager.PrepareGame()` 与 `ClientGameManager.Init()` 同时在 `task.defer` 中启动），采用联合进度计算：`0.20 * worldFlag + 0.25 * hudFlag + 0.55 * criticalProgress`，保证即便某一步提前完成也能平滑增长至 100%。

### 3.2 跨模块零耦合通信契约

由于 `ReplicatedFirst` 执行时机早于 `ReplicatedStorage`，为避免脚本竞态与循环引用，跨端模块统一通过 **`Players.LocalPlayer` 的 Attributes** 进行状态传递（Attribute 名称使用纯英文字符）：

| Attribute 名称 | 类型 | 写入方 | 读取方 | 含义 |
|---|---|---|---|---|
| `PreloadHudReady` | `boolean` | `ClientGameManager` | `PreloadClient` | 玩家资料握手、主 `GameScreenGui` 创建及场景 `Start` 已完成 |
| `PreloadCriticalProgress` | `number` (`0..1`) | `ClientPreloadManager`（或大厅兜底预加载） | `PreloadClient` | 首屏核心资产（游戏 P1 / 大厅核心 UI 与音效）下载比例 |
| `PreloadCriticalDone` | `boolean` | `ClientPreloadManager`（或大厅兜底预加载） | `PreloadClient` | 首屏核心资产下载已结束（含成功与失败终态） |

### 3.3 退出条件、12 秒兜底超时与 6 秒延迟 Skip

1. **正常退出条件（首屏就绪即退出）**：
   - `game:IsLoaded() == true`
   - `PreloadHudReady == true`
   - `PreloadCriticalDone == true`
   - 三者均满足后，将目标进度推进至 `100%`，等待进度条视觉追平（不超过 0.25s）后执行 0.4s 平滑淡出。
   - **后台静默续传**：游戏场景中 P2（High）、P3（Normal）资产下载以及 `AssetWarmup` 渲染预热继续在后台静默运行，不阻塞玩家进入游戏。
2. **12 秒兜底超时**：
   - 自 `PreloadClient` 启动起计时，若达到 **12 秒** 仍未全部满足退出条件（如弱网或个别资源超时），强制记录日志告警并推进进度条至 `100%` 后平滑淡出，防止玩家永久卡在加载界面。
3. **6 秒延迟 Skip 按钮**：
   - 当加载耗时达到 **6 秒** 且 **`game:IsLoaded()` 为 `true`** 时，将 `SkipButton` 淡入激活（若 `game:IsLoaded()` 尚未完成，继续等待引擎基础加载完成再显示，避免跳过后出现空世界）。
   - 玩家点击 `SkipButton` 后，立即解除等待循环并执行淡出退场；未完成的后台预加载任务（含 P1 剩余部分与 P2/P3）继续在后台运行，不被取消。

---

## 4. 跨场景传送无缝衔接（TeleportService）

为彻底消除大厅 ↔ 游戏传送及清档传送期间的 Roblox 默认灰屏，接入完整 `TeleportService` 生命周期：

1. **进场接管（`PreloadClient` 启动第 1 帧）**：
   - 立即调用 `ReplicatedFirst:RemoveDefaultLoadingScreen()` 移除引擎默认加载屏。
   - 调用 `TeleportService:GetArrivingTeleportGui()` 检测是否携带由上一场景传入的加载界面：
     - **命中时**：将其 `Parent` 重新挂载到 `LocalPlayer:WaitForChild("PlayerGui")`，复用该现有 UI 实例继续驱动进度条、Tips 与 Skip 逻辑（若其中部分动态状态残留则重置为当前场景初始阶段），实现跨 Place 零闪烁无缝过渡。
     - **未命中时**（首次进服或非传送进入）：从 `ReplicatedFirst.PreloadSystem.LoadingScreenGui` 克隆模板并挂载至 `PlayerGui`。
2. **离场预注册（`TeleportService:SetTeleportGui`）**：
   - 在首次加载界面完成初始化或淡出清理之前，从 `ReplicatedFirst.PreloadSystem.LoadingScreenGui` 额外克隆一份处于初始干净状态（进度 `0%`、`SkipButton` 隐藏、`GroupTransparency` / 各子元素透明度复位）的副本，调用 `TeleportService:SetTeleportGui(teleportGui)` 注册。
   - 后续无论是大厅匹配传送进入游戏、游戏内点击 `ReturnLobbyButton` 返回大厅，还是清档重进，服务端直接调用 `TeleportAsync` 即可自动向目标客户端传递该同款暗黑霓虹加载界面，无需修改服务端传送接口参数。

---

## 5. UI 模板层级与视觉规范（Studio Edit 唯一来源）

严格遵循 `roblox-ui-system` 八大铁律：**全部 UI 节点在 Studio Edit 预制于 `ReplicatedFirst.PreloadSystem.LoadingScreenGui`，严禁运行时通过 `Instance.new` 拼装或补建任何控件与样式。**

### 5.1 ScreenGui 与画布规范

- **ScreenGui 属性**：
  - `Name = "LoadingScreenGui"`
  - `DisplayOrder = 1000`（高于游戏内 `GameScreenGui` 及所有模态弹窗）
  - `ScreenInsets = Enum.ScreenInsets.None`
  - `IgnoreGuiInset = true`
  - `ResetOnSpawn = false`
  - `ZIndexBehavior = Enum.ZIndexBehavior.Sibling`
- **多端适配方案**：
  - 全屏底板独立铺满真实视口（适应超宽屏、刘海屏、全面屏不留黑边）；
  - 核心内容放在固定 `1920×1080` 居中容器 `CenterFrame`（`AnchorPoint = (0.5, 0.5)`、`Position = (0.5, 0, 0.5, 0)`、`Size = {0, 1920}, {0, 1080}`）内，子节点挂载 `UIScale`，由 `PreloadClient` 监听 `workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize")` 按 `math.min(vw / 1920, vh / 1080)` 实时等比缩放。

### 5.2 节点层级结构（霓虹暗黑主题）

```text
LoadingScreenGui (ScreenGui)
├── BackdropFrame (Frame, Size={1,0,1,0}, Active=true, 拦截底层误触)
│   ├── UIGradient (深炭黑 #0B0A10 -> 暗夜紫黑 #181024 -> 焦灼暗红 #241016)
│   └── BackgroundImage (ImageLabel, Size={1,0,1,0}, ScaleType=Crop, ImageTransparency=0.65, Visible=false 占位预留)
└── CenterFrame (Frame, AnchorPoint=(0.5,0.5), Position=(0.5,0,0.5,0), Size={0,1920,0,1080}, BackgroundTransparency=1)
    ├── UIScale (Scale=1)
    ├── BrandGroup (Frame, 中上部品牌视觉区, BackgroundTransparency=1)
    │   ├── LogoImage (ImageLabel, Visible=false 占位预留，后续填入 rbxassetid 即可启用)
    │   ├── TitleLabel (TextLabel, "DEMON SHOP", T1 72pt 级别, AutoLocalize=true, 含 ScaledSize UIStroke)
    │   └── SubtitleLabel (TextLabel, "NEON CONTRACT DISTRICT", T4 32pt 级别, AutoLocalize=true, 含 ScaledSize UIStroke)
    ├── ProgressGroup (Frame, 中下部进度区, BackgroundTransparency=1)
    │   ├── StageLabel (TextLabel, 初始 "CONNECTING...", T4 32pt, DesignTextSize=32, TextScaled=false, AutoLocalize=true)
    │   ├── PercentLabel (TextLabel, 初始 "0%", T3 44pt, DesignTextSize=44, TextScaled=false, AutoLocalize=false)
    │   └── ProgressBarBg (Frame, 暗紫黑圆角轨道 + ScaledSize 霓虹描边 0.02)
    │       ├── UIStroke (StrokeSizingMode=ScaledSize, Thickness=0.02, Color=霓虹紫红)
    │       ├── UICorner
    │       └── ProgressFill (Frame, AnchorPoint=(0,0.5), Size={0,0,1,0}, 初始宽 0)
    │           ├── UIGradient (霓虹紫红 #FF2E7E -> 炽热琥珀 #FF9A2E)
    │           ├── UICorner
    │           └── GlowBar (Frame, 顶部细高光条，增强霓虹发光质感)
    ├── TipLabel (TextLabel, 底部轮播提示文本, T5 28pt, DesignTextSize=28, TextWrapped=true, AutoLocalize=true)
    └── SkipButton (TextButton, 右下角安全区内, Visible=false, HasInteractionEffect=true, AutoLocalize=true)
        ├── UIScale (Scale=1, 供按压/悬停缩放动效使用)
        ├── UICorner
        ├── UIStroke (StrokeSizingMode=ScaledSize, Thickness=0.02)
        └── ButtonText (TextLabel, "SKIP", T5 28pt, DesignTextSize=28, TextScaled=false, AutoLocalize=true)
```

### 5.3 视觉与排版铁律核对

1. **禁止 `TextScaled`**：单行动态文本（`StageLabel`、`PercentLabel`、`SkipButton.ButtonText`）设置 `TextScaled = false`、`TextWrapped = false`，并标注 `DesignTextSize` Attribute；若文本超出宽度则调用二分字号拟合（`ReplicatedStorage` 就绪后可复用 `TextFitting` 或内置轻量二分函数）。
2. **描边全部 `ScaledSize`**：所有文本与边框 `UIStroke` 强制设置 `StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize`，文本推荐 `Thickness = 0.05`，边框容器推荐 `0.015 ~ 0.025`，严禁填整数像素。
3. **预留占位图设计**：`BackgroundImage` 与 `LogoImage` 默认 `Visible = false`、`Image = ""`，当视觉资产就绪后，只需在 Studio Edit 中填入 `Image` 资产 ID 并将 `Visible` 设为 `true`，代码无需任何修改；若 `BackgroundImage.Image ~= ""` 则可自动启用或直接由模板开关控制。
4. **平滑淡出动效**：完成或跳过时，通过 `TweenService` 在 `0.4s` 内将所有可视子节点透明度渐变至 `1`（或统一使用 `CanvasGroup` / 分组透明属性补间），随后立即调用 `gui:Destroy()` 并断开所有连接（`LifecycleTool` 或本地连接表）。

---

## 6. 本地化与工程规范

### 6.1 两阶段本地化衔接策略

由于 `PreloadClient` 运行于 `ReplicatedFirst`，在启动瞬间 `ReplicatedStorage`（含 `GameTexts` 与 `TranslationTool`）可能尚未复制完成，因此采用两阶段策略：

1. **首帧秒显阶段（`ReplicatedStorage` 就绪前）**：
   - 模板内预设纯英文初始静态文案（`DEMON SHOP`、`CONNECTING...`、`SKIP` 等），且除纯数字百分比 `PercentLabel`（`AutoLocalize = false`）外，均开启 `AutoLocalize = true`，依靠 Roblox 原生云端翻译表在首帧直接渲染目标语言。
2. **业务本地化接管阶段（`ReplicatedStorage` 就绪后）**：
   - 在 `PreloadClient` 后台异步等待 `ReplicatedStorage:WaitForChild("Scripts")` 后，按需加载 `GameTexts` 与 `TranslationTool`：
     - 将动态阶段提示（`LoadingWorld`、`SyncingProfile`、`LoadingAssets`、`Ready`）与轮播 Tips（每隔约 3.5 秒切换一条，随机/顺序轮播）通过 `TranslationTool.CustomAutoLocalizeTextLabel` 写入对应控件；
     - `GameTexts.Preload` 中定义所有英文 `source` 与 `key`，**脚本代码中严禁出现任何中文字符串（注释与日志除外）**。

### 6.2 代码规范

- 所有新建/修改脚本首行必须为中文作用注释，第二行为 `--!strict`。
- 使用 `Tools/check-strict.ps1` 验证全部新增与修改脚本无 strict 类型告警。
- `PreloadClient` 自身不强依赖非必需模块，若获取 `GameTexts` / `ClientPreloadManager` 需通过安全的异步探测或 `FindFirstChild` / 带超时 `WaitForChild`，确保即使在极端弱网下也能独立完成超时退出。

---

## 7. 后续落地步骤与验收清单

### 7.1 实施步骤

1. **Step 1（游戏侧 Studio Edit 模板搭建）**：在游戏场景（`91202462830255`）Edit 模式下创建 `ReplicatedFirst.PreloadSystem` 文件夹与 `LoadingScreenGui` 模板，校验 `1920×1080` 排版、`ScreenLayoutGuideFrame` 避让（左上角系统按钮安全区）、`ScaledSize` 描边与占位节点。
2. **Step 2（游戏侧共享包与客户端代码编写）**：
   - 更新 `Scripts-Game/ReplicatedStorage/Scripts/Shared/GameTexts.luau`（新增 `Preload` 词条与 Tips）；
   - 更新 `Scripts-Game/ReplicatedStorage/Scripts/Client/ClientGameManager.luau`（写入/清理 `PreloadHudReady`）；
   - 更新 `Scripts-Game/ReplicatedStorage/Scripts/Client/ClientPreloadManager.luau`（更新 `PreloadCriticalProgress` 与 `PreloadCriticalDone`）；
   - 新增 `Scripts-Game/ReplicatedFirst/PreloadSystem/PreloadClient.client.luau`（按 Script Sync 命名规范落地，实现 `RemoveDefaultLoadingScreen`、`GetArrivingTeleportGui`、`SetTeleportGui`、加权平滑进度、6s `Skip`、12s 超时、Tips 轮播、0.4s 淡出）。
3. **Step 3（静态检查与游戏侧实机验证）**：
   - 运行 `pwsh -File Tools/check-strict.ps1 -All`；
   - 在游戏场景验证首屏预加载全流程、6 秒跳过、12 秒超时兜底、多端分辨率（PC 16:9 / 超宽屏 / 移动横屏）。
4. **Step 4（Studio Package 同步至大厅并双侧联调）**：
   - 在游戏场景 Studio 将 `ReplicatedFirst.PreloadSystem` Convert to Package，并发布 `GameTexts`、`ClientGameManager` 包更新；
   - 切换至大厅场景（`110812537538556`），拉取 `GameTexts`、`ClientGameManager` 更新并插入 `PreloadSystem` 包；
   - 实机测试大厅进场预加载、大厅组队传送至游戏、游戏返回大厅的无缝 `TeleportGui` 衔接。

### 7.2 验收清单

- [ ] 游戏与大厅进场均立即移除 Roblox 默认加载屏，无灰屏闪烁。
- [ ] 正常网络下等待场景 + 资料与主 HUD + 首屏核心资产（游戏 P1 / 大厅基础 UI 与音效）就绪后平滑淡出；退出后 P2/P3 与 Warmup 继续后台运行。
- [ ] 加载超过 6 秒且 `game:IsLoaded()` 时出现 `SKIP` 按钮，点击可平滑退出。
- [ ] 模拟阻塞资料或 P1 资产时，12 秒兜底超时正常触发并安全进入场景。
- [ ] 大厅 ↔ 游戏传送时，目标场景成功接管 `GetArrivingTeleportGui()`，无默认传送灰屏。
- [ ] 1920×1080、超宽屏及移动端视口下居中、满屏底板、字体与 `ScaledSize` 描边显示正常，无中文硬编码或 strict 类型错误。

---

## 8. 包同步说明（本阶段）

- **当前状态**：本次仅输出并沉淀设计文档，**未修改任何代码、配置、UI 模板或 Studio 实例**。
- **是否需要包同步**：当前阶段**不需要**包同步。待后续按第 7 节落地实现时，需在 Studio 中对 `ReplicatedFirst.PreloadSystem`（新建包）、`ReplicatedStorage.Scripts.Shared.GameTexts`（修改包）及 `ReplicatedStorage.Scripts.Client.ClientGameManager`（修改包）执行从游戏场景到/大厅场景的 Package 发布与拉取同步。
