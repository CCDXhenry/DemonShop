-- 服务端共享基础总控：统一装配玩家存档生命周期、商城、设置、聊天、统计并按场景动态加载业务总控
--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local ServerStorage = game:GetService("ServerStorage")
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local Lifecycle = require(Shared.LifecycleTool)
local Config = require(Shared.GameConfig)
local PermanentUpgradeData = require(Shared.GameConfig.PermanentUpgradeData) :: { [number]: { id: number, upgradeKey: string, level: number } }
local Net = require(Shared.NetMsg)
local GMConfig = require(ServerStorage.Core.Scripts.GMConfig)
local Info = require(script.Parent.ServerGameInfo)
local Store = require(script.Parent.ServerPlayerSaveStore)
local Analytics = require(script.Parent.AnalyticsTool)
local Settings = require(script.ServerPlayerSettingManager)
local Marketplace = require(script.ServerMarketplaceManager)
local Chat = require(script.ServerPlayerChatCommandManager)
local PermanentLoadout = require(script.ServerPermanentLoadoutManager)
local AvatarNormalize = require(script.ServerAvatarNormalizeManager)
local Context = require(script.Parent.PlayerContextTool)

export type ServerSceneHost = {
	IsClosing: () -> boolean,
	IsPlayerRemoving: (player: Player) -> boolean,
	CountReadyPlayers: () -> number,
	SavePlayer: (player: Player) -> (),
}

export type SceneManager = {
	Init: (self: SceneManager) -> (),
	OnPlayerJoinStart: ((self: SceneManager, player: Player) -> ())?,
	OnCharacterNormalized: ((self: SceneManager, player: Player, character: Model) -> ())?,
	AddPlayer: (self: SceneManager, player: Player) -> (),
	PrepareRemovePlayer: ((self: SceneManager, player: Player) -> ())?,
	RemovePlayer: (self: SceneManager, player: Player) -> (),
	OnSessionExpired: ((self: SceneManager, player: Player) -> ())?,
	OnServerClosing: ((self: SceneManager, deadline: number) -> ())?,
	Update: (self: SceneManager, seconds: number) -> (),
	Destroy: (self: SceneManager) -> (),
}

type SceneModule = {
	new: (host: ServerSceneHost) -> SceneManager,
}

local LoadModule: (ModuleScript) -> any = require :: any
local Manager = {}
Manager.__index = Manager
export type Manager = typeof(setmetatable(
	{} :: {
		initialized: boolean,
		closing: boolean,
		scope: Lifecycle.Lifecycle,
		store: Store.ServerPlayerSaveStore,
		scene: SceneManager?,
		marketplaceManager: Marketplace.Manager,
		playerSettingManager: Settings.Manager,
		playerChatCommandManager: Chat.Manager,
		permanentLoadoutManager: PermanentLoadout.Manager,
		avatarNormalizeManager: AvatarNormalize.Manager,
		settings: Settings.Manager,
		marketplace: Marketplace.Manager,
		chat: Chat.Manager,
		players: { [Player]: boolean },
		loading: { [Player]: boolean },
		removing: { [Player]: boolean },
		nextSave: number,
	},
	Manager
))
export type ServerGameManager = Manager

local activeManager: Manager? = nil
local closeBound = false

local function ResolvePermanentUpgradeBuyId(upgradeKey: string, targetLevel: number): number
	for _, row in PermanentUpgradeData do
		if row.upgradeKey == upgradeKey and row.level == targetLevel then
			return row.id
		end
	end
	return targetLevel
end

local function ResolveSceneModuleScript(): ModuleScript?
	local serverScripts = script.Parent
	if not serverScripts then
		return nil
	end
	local sceneType = Config.GetCurrentSceneType()
	if sceneType == Config.SceneType.Lobby then
		local lobbyFolder = serverScripts:FindFirstChild("Lobby")
		local lobbyScene = if lobbyFolder then lobbyFolder:FindFirstChild("ServerLobbySceneManager") else nil
		return if lobbyScene and lobbyScene:IsA("ModuleScript") then lobbyScene else nil
	elseif sceneType == Config.SceneType.Game then
		local gameScene = serverScripts:FindFirstChild("ServerGameSceneManager")
		return if gameScene and gameScene:IsA("ModuleScript") then gameScene else nil
	end
	-- 本地离线测试或未配置 PlaceId 的 .rbxl 文件按存在性回退探测
	local fallbackGame = serverScripts:FindFirstChild("ServerGameSceneManager")
	if fallbackGame and fallbackGame:IsA("ModuleScript") then
		return fallbackGame
	end
	local fallbackLobbyFolder = serverScripts:FindFirstChild("Lobby")
	local fallbackLobby = if fallbackLobbyFolder then fallbackLobbyFolder:FindFirstChild("ServerLobbySceneManager") else nil
	if fallbackLobby and fallbackLobby:IsA("ModuleScript") then
		return fallbackLobby
	end
	warn(string.format("[ServerGameManager] No scene module found for placeId=%d", game.PlaceId))
	return nil
end

function Manager.new(): Manager
	local permanentLoadout = PermanentLoadout.new()
	local onSceneNormalized: ((player: Player, character: Model) -> ())? = nil
	local self = setmetatable({
		initialized = false,
		closing = false,
		scope = Lifecycle.new(),
		store = Store.new(DataStoreService:GetDataStore("PlayerInfo")),
		scene = nil :: SceneManager?,
		settings = Settings.new(),
		marketplace = Marketplace.new(),
		chat = Chat.new(),
		permanentLoadoutManager = permanentLoadout,
		avatarNormalizeManager = AvatarNormalize.new(function(player: Player, character: Model): ()
			permanentLoadout:RefreshCharacter(player)
			if onSceneNormalized then
				onSceneNormalized(player, character)
			end
		end),
		players = {},
		loading = {},
		removing = {},
		nextSave = 0,
	}, Manager)
	onSceneNormalized = function(player: Player, character: Model): ()
		local scene = self.scene
		local handler = if scene then scene.OnCharacterNormalized else nil
		if scene and handler then
			handler(scene, player, character)
		end
	end
	self.marketplaceManager = self.marketplace
	self.playerSettingManager = self.settings
	self.playerChatCommandManager = self.chat
	local host: ServerSceneHost = {
		IsClosing = function(): boolean
			return self.closing
		end,
		IsPlayerRemoving = function(player: Player): boolean
			return self.removing[player] == true
		end,
		CountReadyPlayers = function(): number
			local count = 0
			for playerKey in self.players do
				local player = playerKey :: Player
				if player.Parent and not self.removing[player] and player:GetAttribute("GameReady") == true then
					count += 1
				end
			end
			return count
		end,
		SavePlayer = function(player: Player): ()
			self:SavePlayer(player)
		end,
	}
	local sceneModuleScript = ResolveSceneModuleScript()
	if sceneModuleScript then
		local sceneModule = LoadModule(sceneModuleScript) :: SceneModule
		self.scene = sceneModule.new(host)
	end
	return self
end

function Manager.AddPlayer(self: Manager, player: Player): ()
	if self.closing or self.loading[player] or self.players[player] then
		return
	end
	local scene = self.scene
	if scene and scene.OnPlayerJoinStart then
		local onJoinStart = scene.OnPlayerJoinStart
		onJoinStart(scene, player)
	end
	self.loading[player] = true
	player:SetAttribute("GameReady", false)
	local playerSaveInfo, reason = Info.AcquirePlayerSaveInfo(player)
	if not playerSaveInfo then
		self.loading[player] = nil
		if player.Parent and not self.closing then
			warn("[ServerGameManager] Load failed", player.UserId, reason)
			player:Kick("Saved data unavailable. Please rejoin.")
		end
		return
	end
	if self.closing or not player.Parent then
		Info.RemovePlayerInfo(player)
		self.loading[player] = nil
		return
	end
	local region = Context.Get(player)
	if self.closing or not player.Parent then
		Info.RemovePlayerInfo(player)
		self.loading[player] = nil
		return
	end
	local config = Context.ResolveConfig(player, playerSaveInfo.firstEnterVersion)
	if self.closing or not player.Parent then
		Info.RemovePlayerInfo(player)
		self.loading[player] = nil
		return
	end
	Info.InitPlayerInfo(player, playerSaveInfo, region, config)
	self.loading[player] = nil
	self.players[player] = true
	self.permanentLoadoutManager:AddPlayer(player)
	if self.scene then
		self.scene:AddPlayer(player)
	end
	player:SetAttribute("GameReady", true)
	local flushedPending = Info.FlushPendingDiamondRewards(player)
	if flushedPending > 0 then
		self.scope:Spawn(function(): ()
			self:SavePlayer(player)
		end)
	end
	self.marketplace:CheckOwnedGamePasses(player)
	self.scope:Spawn(function(): ()
		self.marketplace:ClaimPendingGiftInbox(player)
	end)
	Analytics.AddPlayer(player)
end

function Manager.SavePlayer(self: Manager, player: Player): ()
	local ok, reason = Info.Save(player)
	if not ok then
		warn("[ServerGameManager] Save failed", player.UserId, reason)
	end
end

function Manager.RemovePlayer(self: Manager, player: Player): ()
	if self.removing[player] then
		return
	end
	if self.loading[player] and not self.players[player] then
		Info.Freeze(player)
		Info.RemovePlayerInfo(player)
		return
	end
	if not self.players[player] then
		return
	end
	self.removing[player] = true
	if self.scene then
		local prepareRemove = self.scene.PrepareRemovePlayer
		if prepareRemove then
			prepareRemove(self.scene, player)
		end
	end
	Info.Freeze(player)
	if self.scene then
		self.scene:RemovePlayer(player)
	end
	self.permanentLoadoutManager:RemovePlayer(player)
	self.marketplace:RemovePlayer(player)
	self.settings:RemovePlayer(player)
	Analytics.RemovePlayer(player)
	self:SavePlayer(player)
	Info.RemovePlayerInfo(player)
	self.players[player] = nil
	self.removing[player] = nil
end

function Manager.Update(self: Manager, seconds: number): ()
	if self.closing then
		return
	end
	if self.scene then
		self.scene:Update(seconds)
	end
	for player in self.players do
		if self.removing[player] then
			continue
		end
		if not Info.IsActive(player) then
			Info.Freeze(player)
			local scene = self.scene
			if scene and scene.OnSessionExpired then
				local onSessionExpired = scene.OnSessionExpired
				onSessionExpired(scene, player)
			end
			player:Kick("Your data session expired. Please rejoin.")
			continue
		end
		Info.Tick(player, seconds)
	end
	local now = os.clock()
	if now < self.nextSave then
		return
	end
	self.nextSave = now + Config.System.Save.Interval
	for player in self.players do
		if not self.removing[player] and not self.store:IsBusy(player.UserId) then
			self.scope:Spawn(function(): ()
				self:SavePlayer(player)
			end)
		end
	end
end

function Manager.Close(self: Manager): ()
	if self.closing then
		return
	end
	self.closing = true
	local deadline = os.clock() + Config.System.Save.ShutdownSeconds
	for player in self.loading do
		task.spawn(function(): ()
			Info.Freeze(player)
			Info.RemovePlayerInfo(player)
		end)
	end
	for player in self.players do
		task.spawn(function(): ()
			self:RemovePlayer(player)
		end)
	end
	while (next(self.players) or next(self.loading)) and os.clock() < deadline do
		Analytics.Flush()
		task.wait(0.1)
	end
	if next(self.players) or next(self.loading) then
		warn("[ServerGameManager] Shutdown timed out with pending data operations")
	end
	local scene = self.scene
	local onClosing = if scene then scene.OnServerClosing else nil
	if scene and onClosing then
		local ok, err = pcall(function(): boolean
			onClosing(scene, deadline)
			return true
		end)
		if not ok then
			warn("[ServerGameManager] Scene OnServerClosing failed:", err)
		end
	end
	Analytics.Close(deadline)
end

function Manager.Init(self: Manager): ()
	if self.initialized then
		return
	end
	assert(activeManager == nil, "Only one server foundation manager may run")
	activeManager = self
	self.initialized = true
	Info.Init(self.store)
	Analytics.Init()
	self.settings:Init()
	self.marketplace:Init()
	self.chat:Init()
	self.avatarNormalizeManager:Init()
	self.permanentLoadoutManager:Init()
	self.scope:Connect(Net.ConnectRequestPurchasePermanentUpgrade(function(
		player: Player,
		upgradeKey: Config.PermanentUpgradeKey,
		expectedLevel: number,
		requestId: string
	): ()
		if self.closing or self.removing[player] then
			return
		end
		local ok, errCode = Info.PurchasePermanentUpgrade(player, upgradeKey, expectedLevel, requestId)
		if ok and errCode ~= "DuplicateRequest" then
			local buyId = ResolvePermanentUpgradeBuyId(upgradeKey, expectedLevel + 1)
			Analytics.AddEvent(player, "SpendGems", {
				Reason = "2003",
				BuyId = tostring(buyId),
			})
			self.scope:Spawn(function(): ()
				self:SavePlayer(player)
			end)
		end
	end))
	self.scope:Connect(Net.ConnectRequestDebugAddDiamonds(function(player: Player, amount: number): ()
		if self.closing or self.removing[player] then
			return
		end
		local isProd = not RunService:IsStudio() and Config.GameId > 0 and game.GameId == Config.GameId
		if isProd then
			return
		end
		if not RunService:IsStudio() and not GMConfig.IsGMPlayer(player.UserId) then
			return
		end
		if Info.DebugAddDiamonds(player, amount) then
			self.scope:Spawn(function(): ()
				self:SavePlayer(player)
			end)
		end
	end))
	self.scope:Connect(Net.ConnectReportStoreUI(function(player: Player, pageId: number): ()
		if self.closing or self.removing[player] or not self.players[player] then
			return
		end
		Analytics.AddStoreUIEvent(player, pageId)
	end))
	if self.scene then
		self.scene:Init()
	end
	self.nextSave = os.clock() + Config.System.Save.Interval
	self.scope:Connect(Players.PlayerAdded:Connect(function(player: Player): ()
		self.scope:Spawn(function(): ()
			self:AddPlayer(player)
		end)
	end))
	self.scope:Connect(Players.PlayerRemoving:Connect(function(player: Player): ()
		self:RemovePlayer(player)
	end))
	self.scope:Connect(RunService.Heartbeat:Connect(function(seconds: number): ()
		self:Update(seconds)
	end))
	if not closeBound then
		closeBound = true
		game:BindToClose(function(): ()
			local manager = activeManager
			if manager then
				manager:Close()
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		self.scope:Spawn(function(): ()
			self:AddPlayer(player)
		end)
	end
end

function Manager.Destroy(self: Manager): ()
	if not self.initialized then
		return
	end
	self:Close()
	if self.scene then
		self.scene:Destroy()
	end
	self.settings:Destroy()
	self.marketplace:Destroy()
	self.chat:Destroy()
	self.avatarNormalizeManager:Destroy()
	self.permanentLoadoutManager:Destroy()
	Analytics.Destroy()
	self.scope:Destroy()
	if not next(self.players) and not next(self.loading) then
		Info.Reset()
	end
	activeManager = nil
	self.initialized = false
end

return Manager
