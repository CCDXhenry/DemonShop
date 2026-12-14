-- 聊天管理器：支持清档，以及非正式环境的加金币、锁血与恐怖事件调试命令
--!strict
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TeleportService = game:GetService("TeleportService")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Lifecycle = require(ReplicatedStorage.Scripts.Shared.LifecycleTool)
local GMConfig = require(ServerStorage.Core.Scripts.GMConfig)
local Info = require(script.Parent.Parent.ServerGameInfo)
type QuickCommandHandler = {
	HandleLockHealthChat: (Player, string) -> (),
}
local quickCommandModule = script.Parent.Parent:FindFirstChild("QuickCommandService")
local QuickCommandService: QuickCommandHandler? = if quickCommandModule and quickCommandModule:IsA("ModuleScript")
	then (require :: (ModuleScript) -> QuickCommandHandler)(quickCommandModule)
	else nil
local Manager = {}
Manager.__index = Manager
export type Manager = typeof(setmetatable({} :: { scope: Lifecycle.Lifecycle? }, Manager))
local DefaultAddCoinsAmount = 1000
local horrorDebugHandler: ((Player, string) -> ())? = nil
local function NormalizePermanentItemId(rawArg: string?): number?
	if type(rawArg) ~= "string" or rawArg == "" then
		return nil
	end
	local directNum = tonumber(rawArg)
	if directNum and directNum % 1 == 0 and Config.PermanentItems[directNum] then
		return directNum
	end
	local digits = string.match(rawArg, "(%d+)$")
	if digits then
		local parsed = tonumber(digits)
		if parsed and parsed % 1 == 0 and Config.PermanentItems[parsed] then
			return parsed
		end
	end
	local upper = string.upper(rawArg)
	for keyName, itemId in Config.PermanentItemId do
		if string.upper(keyName) == upper and Config.PermanentItems[itemId] then
			return itemId
		end
	end
	return nil
end

local function HandlePermanentDebugChat(player: Player, unfilteredText: string): ()
	local tokens: { string } = {}
	for word in string.gmatch(unfilteredText, "%S+") do
		table.insert(tokens, word)
	end
	local sub = string.lower(tokens[2] or "help")
	local arg = tokens[3]
	if sub == "grant" or sub == "gift" then
		local source: "Debug" | "Gift" = if sub == "gift" then "Gift" else "Debug"
		if arg and string.lower(arg) == "all" then
			for _, itemId in Config.PermanentItemOrder do
				Info.GrantPermanentItem(player, itemId, source)
			end
			print("[PermDebug] Granted all P0 permanent items to", player.Name)
		else
			local itemId = NormalizePermanentItemId(arg)
			if itemId then
				Info.GrantPermanentItem(player, itemId, source)
				print("[PermDebug] Granted", itemId, "to", player.Name)
			end
		end
	elseif sub == "revoke" or sub == "reset" then
		if sub == "reset" or (arg and string.lower(arg) == "all") then
			for _, itemId in Config.PermanentItemOrder do
				Info.RevokePermanentItem(player, itemId)
			end
			Info.SetReviveTalismanStock(player, 0)
			print("[PermDebug] Reset permanent items for", player.Name)
		else
			local itemId = NormalizePermanentItemId(arg)
			if itemId then
				Info.RevokePermanentItem(player, itemId)
				print("[PermDebug] Revoked", itemId, "from", player.Name)
			end
		end
	elseif sub == "talisman" then
		local count = tonumber(arg or "")
		if count and count >= 0 and count % 1 == 0 then
			Info.SetReviveTalismanStock(player, count)
			print("[PermDebug] Set talisman stock =", count, "for", player.Name)
		end
	elseif sub == "night" then
		workspace:SetAttribute("HorrorPhase", "Night")
	elseif sub == "day" then
		workspace:SetAttribute("HorrorPhase", "Day")
	end
end
local function HandleTutorialDebugChat(player: Player, unfilteredText: string): ()
	local tokens: { string } = {}
	for word in string.gmatch(unfilteredText, "%S+") do
		table.insert(tokens, word)
	end
	local sub = string.lower(tokens[2] or "reset")
	if sub == "reset" or sub == "restart" then
		if Info.SetManualTutorialCompleted(player, false) then
			print("[TutorialDebug] Reset manual tutorial for", player.Name)
		end
	elseif sub == "complete" or sub == "done" then
		if Info.SetManualTutorialCompleted(player, true) then
			print("[TutorialDebug] Completed manual tutorial for", player.Name)
		end
	end
end
function Manager.SetHorrorDebugHandler(handler: ((Player, string) -> ())?): ()
	horrorDebugHandler = handler
end
local function IsProductionEnvironment(): boolean
	if RunService:IsStudio() then
		return false
	end
	return Config.GameId > 0 and game.GameId == Config.GameId
end
local function CanUseAddCoins(userId: number): boolean
	if IsProductionEnvironment() then
		return false
	end
	if RunService:IsStudio() and userId < 0 then
		return true
	end
	return GMConfig.IsGMPlayer(userId)
end
local function ParseAddCoinsAmount(unfilteredText: string?): number?
	local rawArg = if type(unfilteredText) == "string" then string.match(unfilteredText, "^%S+%s+(%S+)") else nil
	if rawArg == nil then
		return DefaultAddCoinsAmount
	end
	local parsed = tonumber(rawArg)
	if not parsed or parsed ~= parsed or parsed <= 0 or parsed % 1 ~= 0 or parsed > Config.Player.Economy.MaximumCoins then
		return nil
	end
	return parsed
end
function Manager.new(): Manager
	return setmetatable({ scope = nil }, Manager)
end
function Manager.Init(self: Manager): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	local folder = TextChatService:FindFirstChild("CustomTextChatCommands")
	if Config.ClearDataStorePlaceId > 0 then
		local command = folder and folder:FindFirstChild("ClearDataStoreCommand")
		if not command or not command:IsA("TextChatCommand") then
			warn("[Chat] Missing configured clear-data command")
		else
			scope:Connect(command.Triggered:Connect(function(source: TextSource): ()
				if RunService:IsStudio() or not GMConfig.IsGMPlayer(source.UserId) then
					return
				end
				local player = Players:GetPlayerByUserId(source.UserId)
				if not player then
					return
				end
				local options = Instance.new("TeleportOptions")
				options:SetTeleportData({ gameStartPlaceId = Config.LobbyPlaceId, defaultPlayerSaveInfo = Config.CreateDefaultPlayerSaveInfo() })
				local ok, reason = pcall(function(): boolean
					TeleportService:TeleportAsync(Config.ClearDataStorePlaceId, { player }, options)
					return true
				end)
				options:Destroy()
				if not ok then
					warn("[Chat] Clear-data teleport failed", reason)
				end
			end))
		end
	end
	if not IsProductionEnvironment() then
		if QuickCommandService ~= nil then
			local lockHealthCommand = folder and folder:FindFirstChild("LockHealthCommand")
			if lockHealthCommand and lockHealthCommand:IsA("TextChatCommand") then
				scope:Connect(lockHealthCommand.Triggered:Connect(function(source: TextSource, unfilteredText: string): ()
					local player = Players:GetPlayerByUserId(source.UserId)
					if player then
						QuickCommandService.HandleLockHealthChat(player, unfilteredText)
					end
				end))
			else
				warn("[Chat] Missing LockHealthCommand under TextChatService.CustomTextChatCommands")
			end
		end
		local addCommand = folder and folder:FindFirstChild("AddCoinsCommand")
		if addCommand and addCommand:IsA("TextChatCommand") then
			scope:Connect(addCommand.Triggered:Connect(function(source: TextSource, unfilteredText: string): ()
				if not CanUseAddCoins(source.UserId) then
					return
				end
				local player = Players:GetPlayerByUserId(source.UserId)
				if not player then
					return
				end
				local amount = ParseAddCoinsAmount(unfilteredText)
				if not amount then
					return
				end
				Info.AddCoins(player, amount)
			end))
		else
			warn("[Chat] Missing AddCoinsCommand under TextChatService.CustomTextChatCommands")
		end
		local horrorCommand = folder and folder:FindFirstChild("HorrorDebugCommand")
		if horrorCommand and horrorCommand:IsA("TextChatCommand") then
			scope:Connect(horrorCommand.Triggered:Connect(function(source: TextSource, unfilteredText: string): ()
				if not CanUseAddCoins(source.UserId) then
					return
				end
				local player = Players:GetPlayerByUserId(source.UserId)
				if not player then
					return
				end
				if horrorDebugHandler then
					horrorDebugHandler(player, unfilteredText)
				end
			end))
		end
		local permCommand = folder and folder:FindFirstChild("PermanentDebugCommand")
		if permCommand and permCommand:IsA("TextChatCommand") then
			scope:Connect(permCommand.Triggered:Connect(function(source: TextSource, unfilteredText: string): ()
				if not CanUseAddCoins(source.UserId) then
					return
				end
				local player = Players:GetPlayerByUserId(source.UserId)
				if player then
					HandlePermanentDebugChat(player, unfilteredText)
				end
			end))
		end
		local tutorialCommand = folder and folder:FindFirstChild("TutorialDebugCommand")
		if tutorialCommand and tutorialCommand:IsA("TextChatCommand") then
			scope:Connect(tutorialCommand.Triggered:Connect(function(source: TextSource, unfilteredText: string): ()
				if not CanUseAddCoins(source.UserId) then
					return
				end
				local player = Players:GetPlayerByUserId(source.UserId)
				if player then
					HandleTutorialDebugChat(player, unfilteredText)
				end
			end))
		end
	end
end
function Manager.Destroy(self: Manager): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
end
export type ServerPlayerChatCommandManager = Manager
return Manager
