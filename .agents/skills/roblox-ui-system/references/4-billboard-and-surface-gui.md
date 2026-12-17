# 3D 空间 UI (BillboardGui 与 SurfaceGui) 规范

本规范为 Roblox 3D 空间中的头顶浮动标牌（BillboardGui）与场景表面投射界面（SurfaceGui）提供设计、自适应与性能保障标准。

---

## 一、物理实例与属性预置准则

所有 3D 空间 UI 必须在 Studio **Edit 模式** 下预置于 `ReplicatedStorage.UI`（Folder）中，以 `XxxGui` 命名。

### 1. BillboardGui 核心属性
- **`AlwaysOnTop = true`**：
  - 确保角色轻微穿模、障碍物边缘遮挡或极端俯仰视角下，核心状态（血条、倒计时、交互提示）始终清晰可见，不被几何体切碎。
- **`LightInfluence = 0`**：
  - 完全不受 3D 场景暗光、阴影或动态光照污染，保持图标与字形的清晰对比度与自发光识别度。
- **`MaxDistance` 合理裁剪**：
  - 必须根据游戏视野显式配置 `MaxDistance`（如场景标牌 `70 ~ 120` studs），超出视距自动停止渲染，避免视锥内无效绘制开销。
- **`Active = true`（可点击交互标牌必设）**：
  - 当 `BillboardGui` 克隆至 `LocalPlayer.PlayerGui` 且内部包含可点击 `TextButton` / `ImageButton` 时，必须同时设置 `BillboardGui.Active = true` 与按钮 `Active = true`，否则点击或触控事件无法正常透传触发。
- **`Size` 尺度规范**：
  - 世界标牌物理尺寸推荐使用 studs 尺度（如 `{8, 0}, {4.25, 0}` 或 `{7, 0}, {2.95, 0}`），内部子节点全比例（Scale 1.0）排布，完全交由原生视口投影；
  - **近景交互型标牌推荐混合尺度（`Scale + Offset`，如 `UDim2.new(2.4, 100, 1.25, 52)`）**：适用于展台、商店、NPC 等玩家会近距离靠近交互的 3D 标牌。小 `Scale` 可防止镜头贴近时爆屏遮挡主体，`Offset` 则在中远距离提供保底像素清晰度；
  - 屏幕贴合型标牌可使用像素 Offset（如 `{0, 160}, {0, 60}`）。

### 2. 实战资产参数参考 (来自实际工程落地)
- **场景库存/垃圾堆指示牌 (`ThrowStockpileGui`)**：
  - `Size = {8, 0}, {4.25, 0}`，`MaxDistance = 70` studs，`StudsOffset = (0, 11.8, 0)`。
- **永久升级属性标牌 (`UpgradeSpeedSignGui`, `UpgradeCarrySignGui`)**：
  - `Size = {7, 0}, {2.95, 0}`，`MaxDistance = 55` studs，`StudsOffset = (0, 0, 0)`。
- **场景指引箭头标牌 (`UpgradeGuideGui`)**：
  - `Size = {4, 0}, {1.34, 0}`，`MaxDistance = 180` studs，超远视距引导。

### 3. 内部 Frame 锚点贴底契约
- 根容器命名为 `XxxFrame`（如 `SignFrame`、`StockpileFrame`）。
- **锚点与位置**：
  - `AnchorPoint = Vector2.new(0.5, 1)`。
  - `Position = UDim2.new(0.5, 0, 1, 0)`。
  - 说明：贴在 Billboard 画布的底部正中，保证当标牌高度或缩放变化时，标牌始终牢牢锚定在 3D 附着点（Adornee）上方，不会上下漂移悬空。
- **根缩放（按需挂载）**：
  - 仅在需要缩放动效（弹出/呼吸等）或接入第四点 4.2 `UIAdapter` 固定像素画布例外分支时，在根 `XxxFrame` 下挂载直接子节点 `UIScale`；常规原生全 `Scale` 标牌无需预留空闲 `UIScale`。

---

## 二、客户端私有隔离原则 (Local-Only)

在多人联机游戏中，3D 标牌的挂载位置是决定网络带宽与多端稳定性的生命线：

```text
┌─────────────────────────────────────────────────────────────┐
│ ❌ 严重反模式：挂载在 Workspace 物理部件下                  │
│    服务端克隆 -> Workspace.Part.BillboardGui               │
│    后果：全服广播网络同步、所有客户端渲染同一副本、无法私有化 │
└─────────────────────────────────────────────────────────────┘
                             │
                             ▼
┌─────────────────────────────────────────────────────────────┐
│ ✅ 权威规范：客户端本地私有挂载 (Local-Only)                 │
│    客户端从 ReplicatedStorage.UI 模板克隆至:                 │
│    Players.LocalPlayer.PlayerGui                            │
│    并将 billboardGui.Adornee 指向目标 3D Part               │
│    优势：零网络同步带宽、私有化显示、销毁无多端残留         │
└─────────────────────────────────────────────────────────────┘
```

- **必须采用 Local-Only 的场景**：
  - 自身头顶指示箭头、自身血条/耐力条；
  - 玩家当前瞄准的准星、交互距离内的 ProximityPrompt / E 键提示；
  - 客户端预测的伤害飘字与倒计时。
- **全服可见的世界看板**：
  - 仅用于固定建筑或场景公共大屏，通过客户端统一渲染更新。

---

## 三、3D 文本与描边自适应

### 1. 原生自适应规则（首选默认流派）
- 与屏幕 UI 不同，3D BillboardGui 会随着相机拉远而物理缩小，因此常规 3D 标牌采用**原生全 `Scale` 排布 + 原生字号/描边自适应**：
  - **原生全 `Scale` BillboardGui 内的所有自适应文本必须开启 `TextScaled = true`**：
    - **高危陷阱**：**严禁在 `TextScaled = true` 之后再赋值 `TextWrapped = false`**。Roblox 引擎会在将 `TextWrapped` 设为 `false` 时**静默把 `TextScaled` 重置回 `false`**，导致字号锁死在默认的 `8` px（画面中缩成极小字体）；如需单行自适应，应保持 `TextWrapped = true` 并把 `TextScaled = true` 放在属性赋值末尾；
    - **例外对齐**：若属于第四点 4.2 固定像素画布 + `UIScale` 例外分支，因整块画布已由 `UIScale` 等比缩放，文本允许保留固定 `TextSize`；
  - 文本挂载的 `UIStroke`（无论原生流派或例外分支）**严禁使用 `FixedSize`，必须强制设置为 `StrokeSizingMode = ScaledSize`**，`Thickness` 常规设为 `0.05`；
  - 容器边框 `UIStroke` 强制使用 `StrokeSizingMode = ScaledSize`，`Thickness` 设为 `0.025`（2.5% 短边比例），**严禁误填整数像素**。

### 2. 高亮按钮清晰度、角标避让与图标替换
- **高亮渐变按钮清晰度与角标避让**：
  - 亮色渐变按钮（如亮绿色购买按钮）上的白色文字在 3D 标牌中远距离容易发虚，应采用高对比度渐变（底部加深饱和度）并搭配深黑加粗 `UIStroke`（`StrokeSizingMode = ScaledSize`，`Thickness = 0.08 ~ 0.09`）；
  - 原价/折扣角标（如 `OrigPriceBadge`）应放置在卡片角落，避免直接叠压在购买按钮或价格文本上方。
- **高频货币/R 币图标使用内置高清贴图或透明底 PNG 替代字体 Unicode 符号**：
  - 避免直接将 `\u{E002}` 等字体私有符号拼接进价格文本（在 3D 缩放下易受字体采样与描边影响发糊）；
  - **Robux 图标优先直接使用 Roblox 内置高清贴图 `rbxasset://textures/ui/common/robux@3x.png`**（免上传、免审核、高分锐利）；其余游戏自定义货币图标使用 `512×512` 透明底 PNG（`rbxassetid://`）；
  - 均通过 `ImageLabel`（`SizeConstraint = Enum.SizeConstraint.RelativeYY`、`ScaleType = Enum.ScaleType.Fit`）与 `TextLabel` 一同放入横向居中 `UIListLayout` 容器；已购态仅隐藏 `ImageLabel` 并扩宽文本显示 `OWNED`。

### 3. 杜绝业务脚本 RenderStepped 距离轮询反模式
- 严禁业务脚本在客户端编写 `RunService.RenderStepped` 计算 `(camera.CFrame.Position - part.Position).Magnitude` 去动态调整 `Thickness` 或 `Size`。
- **首选方案**必须完全依赖 Roblox C++ 原生引擎（`Scale` 排布 + `TextScaled` + `ScaledSize`）驱动，达成零脚本开销与无抖动镜头缩放；仅当遇到像素宽裁剪等刚需、符合第四点 4.2 准入条件时，才允许交由框架级 `UIAdapter` 集中托管。

---

## 四、UIAdapter 特定场景例外与生命周期

> [!IMPORTANT]
> **主次关系与互斥禁令**：常规 3D 标牌**一律首选第三点的原生全 `Scale` + `ScaledSize` 零帧轮询方案**，无需接入 `UIAdapter`。以下两个接口仅作为**特定场景例外/兼容分支**使用，且**严禁与原生全 `Scale` 流派混用**。

### 1. 纯 Offset 屏幕贴合标牌随分辨率缩放（仅限纯 Offset）
- 针对纯像素 `Offset` 屏幕贴合型 BillboardGui，需要在不同视口分辨率下保持相同视觉占比时：
  ```luau
  UIAdapter.AddAdaptiveBillboardGui(billboardGui)
  ```
- **触发时机与代价**：仅在初始化及 `OnScreenSizeChange` 时按等比重算 `Offset`，**无每帧开销**。
- **硬性禁令**：适配器底层会直接以 `UDim2.fromOffset(...)` 覆写 `billboardGui.Size`（将 `Scale` 清零），因此**仅限纯像素 `Offset` 屏幕贴合标牌，严禁用于世界 `Scale` 或 `Scale + Offset` 混合尺度标牌**。

### 2. 固定像素画布随 3D 投影缩放（唯一框架级每帧例外）
- **适用边界**：仅限内部结构必须使用固定像素 `Offset` 排版、无法改为全 `Scale` 排布的特殊标牌（例如依赖像素宽裁剪的头顶血条 `PlayerHealthBarView`）：
  ```luau
  UIAdapter.AddAdaptiveFrameOfBillboardGui(frame, billboardGui, frameUIScale)
  ```
- **性能与互斥约束**：
  - 底层通过 `RunService:BindToRenderStep` 每帧读取 `billboardGui.AbsoluteSize` 更新 `frameUIScale.Scale`，是第三点 `RenderStepped` 禁令的**唯一框架级集中例外**（严禁业务脚本自行另写轮询）；
  - 单屏同时活跃实例数量必须受控，严禁常规世界标牌滥用；
  - 要求根 `frame` 使用固定像素 `Offset` 尺寸（`Size.X.Offset > 0`、`Size.Y.Offset > 0`）并挂载 `UIScale`，不得与内部全 `Scale` 流派混用。

### 3. 注销与对象池回收闭环
- **生命周期铁律**：当 3D 标牌所属的实体死亡、被销毁或归还对象池时，必须显式调用注销，否则适配器中残留的引用将导致严重内存泄漏：
  ```luau
  UIAdapter.RemoveAdaptiveBillboardGui(billboardGui)
  UIAdapter.RemoveAdaptiveFrameOfBillboardGui(frame)
  billboardGui:Destroy()
  ```

---

## 五、SurfaceGui 场景投影规范

1. **模板与挂载**：
   - 模板预置于 `ReplicatedStorage.UI`，命名如 `XxxSurfaceGui`。
   - `Face` 明确指定投射面（如 `Enum.NormalId.Front`）。
   - `LightInfluence = 0` 保证室内外看板发光均一。
2. **像素密度与物理尺度 (PixelsPerStud)**：
   - 保持合理的 `PixelsPerStud`（推荐 `20 ~ 50`），避免过大导致模糊或过小浪费 GPU 纹理显存。
   - 内部排版统一使用 Scale 铺满或以 1920×1080 等比缩放，避免场景拉伸形变。

---

## 六、Edit 模式构建/修改 3D BillboardGui 必查断言清单

在 Studio Edit 模式创建或重构 `ReplicatedStorage.UI` 中的 `BillboardGui` 模板后，必须在同一脚本或只读检查中核对以下断言并打印结果：

1. **交互可达性**：含可点击按钮的标牌，`BillboardGui.Active == true` 且目标按钮 `Active == true`。
2. **尺度合规性**：核对 `BillboardGui.Size` 符合场景需求（近景交互型使用 `Scale + Offset` 混合尺度，远景世界型使用纯 `Scale`）。
3. **文本缩放防静默重置**：原生全 `Scale` 标牌遍历所有需要自适应的 `TextLabel` / `TextButton`，断言 `TextScaled == true`（杜绝因后设 `TextWrapped = false` 退化为 8px）；若为 4.2 固定像素画布 + `UIScale` 例外分支，允许固定 `TextSize`。
4. **描边全量缩放**：遍历所有后代 `UIStroke`，断言 `StrokeSizingMode == Enum.StrokeSizingMode.ScaledSize`（高对比按钮文本描边 `0.08 ~ 0.09`）。
5. **图标资源有效性**：遍历货币/功能 `ImageLabel`，确认 `Image` 为非空有效 `rbxasset://` 或 `rbxassetid://`（Robux 优先 `rbxasset://textures/ui/common/robux@3x.png`）。
6. **无旧结构残留**：重构模板时确认旧版容器（如已淘汰的列表或冗余节点）已清理干净。
