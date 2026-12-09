# Studio 包结构

修改或新增大厅与游戏都会使用的公共逻辑前，先查本文件，确认写入位置是不是包同步代码。

扫描日期：2026-12-09。只读扫描，Studio 处于 Edit 模式。

| 场景 | Studio | PlaceId | 本地目录 | 共享包数量 |
|------|--------|---------|----------|------------|
| 大厅 | （大厅）开发人员-恶魔商店 | `110812537538556` | `Scripts/` | 36 |
| 游戏 | （游戏）开发人员_恶魔商店 | `91202462830255` | `Scripts-Game/` | 36 |

两侧全部 36 个同路径共享包 `PackageId` 与 `VersionNumber` 已完全一致。

## 怎么判断

包边界是直接挂有 `PackageLink` 的实例。它的后代属于这个包，除非后代自己另有 `PackageLink`。

这些父级本身不是包，不能把整个目录当成已同步代码：`ReplicatedStorage.Scripts`、`ReplicatedStorage.Scripts.Client`、`ReplicatedStorage.Scripts.Shared`、`ReplicatedStorage.UI`、`ServerStorage.Scripts`。

- 修改公共逻辑：目标必须属于下面的共享包表（包根本身或它的子树）；只改用户选定场景的那一份，由开发者在 Studio 发布变更并在另一场景拉取更新。
- 新增公共逻辑：先说明「需要包同步」或「不需要包同步」。需要两边一致时放进已有共享包子树，或明确列为需在 Studio 新建并发布的包；只服务单个场景时写入对应场景目录。
- 严禁 AI 跨 `Scripts/` 与 `Scripts-Game/` 复制同步业务代码。

## 共享包总表（双侧已同步，共 36 个）

### 共享资产包（2 个）

| Studio 路径 | 类型 | 版本 | PackageId | 说明 |
|-------------|------|------|-----------|------|
| `ReplicatedStorage.Models` | Folder | 1 | `rbxassetid://126417273055570` | 含 `CarryRigs`、`Characters`、`Effects`、`Items`、`Previews`、`Weapons` |
| `ReplicatedStorage.Sounds` | Folder | 1 | `rbxassetid://132943246553620` | 含 `UI` 及 8 个玩法音效目录（大厅 `ClientRoot` 仅预加载 `Sounds.UI`） |

### 服务、事件与 Core（6 个）

| Studio 路径 | 类型 | 版本 | PackageId | 说明 / 直接子节点 |
|-------------|------|------|-----------|-------------------|
| `ReplicatedStorage.BindableEvents` | Folder | 1 | `rbxassetid://84594816843203` | 客户端可绑定事件容器 |
| `ReplicatedStorage.RemoteEvents` | Folder | 1 | `rbxassetid://97642513942606` | 双端远程事件容器（23 个事件） |
| `ServerStorage.BindableEvents` | Folder | 1 | `rbxassetid://99229914410564` | 服务端可绑定事件容器 |
| `ReplicatedStorage.Core` | Folder | 119 | `rbxassetid://16901093167` | 团队公共 Core（需单独明确授权才可修改） |
| `ServerStorage.Core` | Folder | 48 | `rbxassetid://17154062326` | 团队公共 Core（需单独明确授权才可修改） |
| `ReplicatedStorage.GameAnalytics` | ModuleScript | 7 | `rbxassetid://17335116987` | 第三方统计依赖（禁止业务改动） |

### Shared 共享脚本包（12 个）

| Studio 路径 | 类型 | 版本 | PackageId | 说明 |
|-------------|------|------|-----------|------|
| `ReplicatedStorage.Scripts.Shared.FoundationNet` | ModuleScript | 1 | `rbxassetid://111161722179841` | 基础握手协议 |
| `ReplicatedStorage.Scripts.Shared.GameConfig` | ModuleScript | 2 | `rbxassetid://113151349133457` | 含 `GameConfig/*Data` 子节点及 `SceneType` |
| `ReplicatedStorage.Scripts.Shared.GameSoundTool` | ModuleScript | 1 | `rbxassetid://76768712649619` | 音效播放工具 |
| `ReplicatedStorage.Scripts.Shared.GameTexts` | ModuleScript | 2 | `rbxassetid://93924306502973` | 本地化文本键表 |
| `ReplicatedStorage.Scripts.Shared.GameTypes` | ModuleScript | 1 | `rbxassetid://140586655079604` | 通用类型（被 `UIManager` 引用） |
| `ReplicatedStorage.Scripts.Shared.LifecycleTool` | ModuleScript | 1 | `rbxassetid://135903985015310` | 生命周期作用域管理工具 |
| `ReplicatedStorage.Scripts.Shared.LobbyTeamRules` | ModuleScript | 2 | `rbxassetid://113751256670538` | 组队、开局等待与 `SceneType` 纯规则 |
| `ReplicatedStorage.Scripts.Shared.NetCallbacks` | ModuleScript | 1 | `rbxassetid://101364951970265` | 通用回调契约 |
| `ReplicatedStorage.Scripts.Shared.NetMsg` | ModuleScript | 2 | `rbxassetid://136932845378090` | 远程事件收发封装 |
| `ReplicatedStorage.Scripts.Shared.PlayerProfileRules` | ModuleScript | 1 | `rbxassetid://103498316093490` | 玩家档案规则 |
| `ReplicatedStorage.Scripts.Shared.RuneGlyphData` | ModuleScript | 1 | `rbxassetid://139727490707265` | 符文图腾配置（被 `UIManager` 引用） |
| `ReplicatedStorage.Scripts.Shared.SaveRules` | ModuleScript | 1 | `rbxassetid://129417099819101` | 存档校验规则 |

### 客户端共享脚本包（6 个）

| Studio 路径 | 类型 | 版本 | PackageId | 说明 |
|-------------|------|------|-----------|------|
| `ReplicatedStorage.Scripts.Client.ClientGameInfo` | ModuleScript | 2 | `rbxassetid://84630387042154` | 客户端本地/他人档案及组队状态缓存 |
| `ReplicatedStorage.Scripts.Client.ClientGameManager` | ModuleScript | 1 | `rbxassetid://109977529802254` | 客户端共享基础总控，按 `SceneType` 动态加载场景总控 |
| `ReplicatedStorage.Scripts.Client.ClientMsg` | ModuleScript | 1 | `rbxassetid://132008296633056` | 客户端本地消息总线 |
| `ReplicatedStorage.Scripts.Client.PaintPointer` | ModuleScript | 1 | `rbxassetid://71423745131496` | 绘图指针工具（被 `UIManager` 引用） |
| `ReplicatedStorage.Scripts.Client.ProcessingTextTool` | ModuleScript | 1 | `rbxassetid://127967231726545` | 加工与本地化文本工具（被 `UIManager` 引用） |
| `ReplicatedStorage.Scripts.Client.UIManager` | ModuleScript | 2 | `rbxassetid://81253119519060` | UI 框架入口（含全部子模块） |

### 服务端与入口共享脚本包（10 个）

| Studio 路径 | 类型 | 版本 | PackageId | 说明 |
|-------------|------|------|-----------|------|
| `ServerScriptService.ServerRoot` | Script | 1 | `rbxassetid://72127398405974` | 服务端唯一启动入口 |
| `ServerStorage.Scripts.AnalyticsTool` | ModuleScript | 1 | `rbxassetid://125835009987632` | 统计上报与关服刷新队列 |
| `ServerStorage.Scripts.PlayerContextTool` | ModuleScript | 1 | `rbxassetid://117319783052928` | 玩家地区与 A/B 配置解析 |
| `ServerStorage.Scripts.PlayerSaveInfoVersionUpdateTool` | ModuleScript | 1 | `rbxassetid://136231465903369` | 存档结构校验保留入口 |
| `ServerStorage.Scripts.PlayerSaveLeaseRules` | ModuleScript | 1 | `rbxassetid://90128259262644` | 存档租约键与过期规则 |
| `ServerStorage.Scripts.ServerConfig` | ModuleScript | 1 | `rbxassetid://123757945423062` | 服务端配置 |
| `ServerStorage.Scripts.ServerGameInfo` | ModuleScript | 1 | `rbxassetid://135086174127867` | 服务端唯一玩家资料持有者 |
| `ServerStorage.Scripts.ServerGameManager` | ModuleScript | 1 | `rbxassetid://100217147046832` | 服务端共享总控（含 `ServerMarketplaceManager`、`ServerPlayerSettingManager`、`ServerPlayerChatCommandManager` 子模块） |
| `ServerStorage.Scripts.ServerMsg` | ModuleScript | 1 | `rbxassetid://75964511478427` | 服务端本地消息总线 |
| `ServerStorage.Scripts.ServerPlayerSaveStore` | ModuleScript | 1 | `rbxassetid://115943524718270` | 存档租约与持久化存储层 |

## 非包资源（按场景独占）

`ReplicatedStorage.UI` 容器本身不建包：

- **仅大厅（`110812537538556`）**：`ReplicatedStorage.UI.GameScreenGui`（精简基础壳层：含 `CenterFrame` + `UIScale` + `NoticeText`、`WindowCanvas`、`OverlayCanvas`、`ModalButton`）、`LobbyFrame`、`CreateTeamWindow`
- **仅游戏（`91202462830255`）**：`ReplicatedStorage.UI.GameScreenGui`（完整局内 HUD，含 `ReturnLobbyButton` / `WaitingTeamBanner`）及 14 个纯局内模板（`BruteNameGui`、`BruteShopFrame`、`GamePlayerHeadGui`、`MonsterHealthBillboard`、`PaintCellFrame`、`PaintFaceGui`、`PaintRuneImage`、`PersonalHudFrame`、`PersonalShopFrame`、`QuickCommandFrame`、`ScreenLayoutGuideFrame`、`TargetGui`、`WallRitualSurfaceGui`、`WorldInteractionPrompt`）
- **未来跨场景公共弹窗（如设置/商城等）**：按单个 `Frame` 实例单独 Convert to Package，放进双方 `ReplicatedStorage.UI` 下按需同步

## 非包脚本（按场景独占，不得跨目录复制）

### 场景启动脚本（各自独占）

- `StarterPlayer.StarterPlayerScripts.ClientRoot`（大厅仅预加载基础 UI/音效，游戏调用 `ClientPreloadManager.PrepareGame`）

### 仅大厅（`Scripts/`）

- `ServerStorage.Scripts.Lobby.ServerLobbySceneManager`（大厅服务端总控：装配好友、大厅玩家与 4 区组队入场）
- `ServerStorage.Scripts.Lobby.ServerPlayerFriendManager`
- `ServerStorage.Scripts.Lobby.ServerLobbyPlayerManager`
- `ServerStorage.Scripts.Lobby.ServerLobbyTeamAreaManager`
- `ReplicatedStorage.Scripts.Client.Lobby.ClientLobbySceneManager`（大厅客户端总控：注册 `CreateTeamWindow`、初始化 `TeamArea` 指示与 `LobbyFrame`）
- `ReplicatedStorage.Scripts.Client.Lobby.ClientLobbyTeamAreaManager`
- `ReplicatedStorage.Scripts.Client.Lobby.CreateTeamWindow`
- `ReplicatedStorage.Scripts.Client.Lobby.LobbyFrameController`

### 仅游戏（`Scripts-Game/`）

- `ServerStorage.Scripts.ServerGameSceneManager`（游戏服务端总控：装配 `ProcessingManager`、`QuickCommandService`、开局等待门禁与返回大厅传送）
- `ReplicatedStorage.Scripts.Client.ClientGameSceneManager`（游戏客户端总控：装配 `ClientToolbar`、`QuickCommandView`、`ClientProcessingManager`、`PlayerHealthBarView` 与 `ReturnLobbyButton` / `WaitingTeamBanner`）
- `ServerStorage.Scripts.ProcessingManager` 及 `Processing/`、`Horror/` 与全部街道/加工/战斗/自动化服务端模块
- `ReplicatedStorage.Scripts.Client.ClientProcessingManager` 及 `Processing/`、`Horror/`、`ClientPreloadManager`、`ClientToolbar`、`QuickCommandView`、`PlayerHealthBarView` 等全部局内表现/预热模块
- `ReplicatedStorage.Scripts.Shared.ProcessingNet`、`HorrorNet`、`HorrorRules`、`HorrorTypes`、`QuickCommandNet`、`Hints`、`GameData`、`ModelTemplates` 及全部加工/战斗/恐怖纯规则模块
