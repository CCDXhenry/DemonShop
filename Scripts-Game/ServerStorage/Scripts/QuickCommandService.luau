-- 公共快捷命令服务端：校验 GM/Studio 权限，路由调试命令并持有玩家本局锁血状态
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Lifecycle = require(Shared.LifecycleTool)
local QuickCommandNet = require(Shared.QuickCommandNet)
local GMConfig = require(ServerStorage.Core.Scripts.GMConfig)
local Info = require(script.Parent.ServerGameInfo)

export type CommandHandler = (player: Player, args: { string }) -> (boolean, string)

local QuickCommandService = {}
QuickCommandService.__index = QuickCommandService

export type Service = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle?,
}, QuickCommandService))

local DEFAULT_ADD_COINS_AMOUNT = 1000

local HORROR_SUBCOMMANDS: { [string]: boolean } = {
	nextday = true,
	day = true,
	night = true,
	time = true,
	ritual = true,
	egg = true,
	progress = true,
	hp = true,
	kill = true,
	despawn = true,
	danger = true,
	solonowipe = true,
	hitbox = true,
	wipe = true,
	victory = true,
	status = true,
}

local handlers: { [string]: CommandHandler } = {}
local healthLockedPlayers: { [Player]: boolean? } = {}

function QuickCommandService.IsHealthLocked(player: Player): boolean
	return healthLockedPlayers[player] == true
end

function QuickCommandService.IsAllowed(userId: number): boolean
	if not RunService:IsStudio() and Config.GameId > 0 and game.GameId == Config.GameId then
		return false
	end
	if RunService:IsStudio() and userId < 0 then
		return true
	end
	return GMConfig.IsGMPlayer(userId)
end

function QuickCommandService.RegisterHandler(command: string, handler: CommandHandler): ()
	handlers[string.lower(command)] = handler
end

function QuickCommandService.UnregisterHandler(command: string): ()
	handlers[string.lower(command)] = nil
end

local function ExecuteAddCoins(player: Player, args: { string }): (boolean, string)
	local rawArg = args[1]
	local amount = DEFAULT_ADD_COINS_AMOUNT
	if rawArg ~= nil and rawArg ~= "" then
		local parsed = tonumber(rawArg)
		if not parsed or parsed ~= parsed or parsed <= 0 or parsed % 1 ~= 0 or parsed > Config.Player.Economy.MaximumCoins then
			return false, string.format("加金币失败：数量须为 1~%d 的正整数", Config.Player.Economy.MaximumCoins)
		end
		amount = parsed
	end
	if not Info.AddCoins(player, amount) then
		return false, "加金币失败：资料未就绪或已达金币上限"
	end
	return true, string.format("已增加 %d 金币", amount)
end

function QuickCommandService.ParseRawLine(rawText: string): (string?, { string }?, string?)
	local tokens: { string } = {}
	for word in string.gmatch(rawText, "%S+") do
		table.insert(tokens, word)
	end
	if #tokens == 0 then
		return nil, nil, "请输入命令，例如 /AddCoins 5000 或 hp a 50"
	end
	local head = string.lower(tokens[1])
	if string.sub(head, 1, 1) == "/" then
		head = string.sub(head, 2)
	end
	if head == "cleardatastore" or head == "clear" then
		return nil, nil, "安全限制：公共快捷命令面板不支持清档传送"
	end
	if head == "addcoins" or head == "carrybody" or head == "spawnbody" or head == "customer" or head == "horror" or head == "lockhp" or head == "tutorial" then
		local args: { string } = {}
		for i = 2, #tokens do
			table.insert(args, tokens[i])
		end
		return head, args, nil
	end
	if HORROR_SUBCOMMANDS[head] then
		local args: { string } = { head }
		for i = 2, #tokens do
			table.insert(args, tokens[i])
		end
		return "horror", args, nil
	end
	return nil, nil, "未知快捷命令：" .. tokens[1]
end

local function ExecuteCommand(player: Player, cmd: string, args: { string }): (boolean, string)
	if not QuickCommandService.IsAllowed(player.UserId) then
		return false, "无快捷命令权限（仅非正式环境 GM/Studio 可用）"
	end
	local key = string.lower(cmd)
	if key == "addcoins" then
		return ExecuteAddCoins(player, args)
	end
	if key == "tutorial" then
		local option = string.lower(args[1] or "reset")
		if option == "reset" or option == "restart" then
			if Info.SetManualTutorialCompleted(player, false) then
				return true, "已重置新手引导"
			end
			return false, "重置引导失败：玩家资料未就绪"
		elseif option == "complete" or option == "done" then
			if Info.SetManualTutorialCompleted(player, true) then
				return true, "已标记新手引导完成"
			end
			return false, "操作失败：玩家资料未就绪"
		end
		return false, "用法：/tutorial reset 或 /tutorial complete"
	end
	if key == "lockhp" then
		if not RunService:IsStudio() and Config.GameId <= 0
			and (Config.GamePlaceId <= 0 or game.PlaceId ~= Config.GamePlaceId)
		then
			return false, "当前场景未开放锁血"
		end
		local option = string.lower(args[1] or "")
		if #args ~= 1 or (option ~= "on" and option ~= "off") then
			return false, "用法：/lockhp on 或 /lockhp off"
		end
		healthLockedPlayers[player] = if option == "on" then true else nil
		return true, if option == "on" then "锁血已开启（最低 1 HP）" else "锁血已关闭"
	end
	local handler = handlers[key]
	if handler then
		return handler(player, args)
	end
	return false, "命令暂不可用：" .. key
end

local function ExecuteAndNotify(player: Player, cmd: string, args: { string }): ()
	local ok, message = ExecuteCommand(player, cmd, args)
	QuickCommandNet.FireNotify(player, {
		kind = "Result",
		ok = ok,
		message = message,
		command = cmd,
		healthLocked = if cmd == "lockhp" then QuickCommandService.IsHealthLocked(player) else nil,
	})
end

function QuickCommandService.HandleLockHealthChat(player: Player, unfilteredText: string): ()
	local cmd, args = QuickCommandService.ParseRawLine(unfilteredText)
	if cmd == "lockhp" and args then
		ExecuteAndNotify(player, cmd, args)
	end
end

function QuickCommandService.new(): Service
	return setmetatable({
		scope = nil,
	}, QuickCommandService)
end

function QuickCommandService.Init(self: Service): ()
	if self.scope then
		return
	end
	local scope = Lifecycle.new()
	self.scope = scope
	scope:Connect(Players.PlayerRemoving:Connect(function(player: Player): ()
		healthLockedPlayers[player] = nil
	end))
	local conn = QuickCommandNet.ConnectRequest(function(player: Player, req: QuickCommandNet.QuickCommandRequest): ()
		local cmd: string? = nil
		local args: { string } = {}
		if req.rawText ~= nil then
			local parsedCmd, parsedArgs, errMsg = QuickCommandService.ParseRawLine(req.rawText)
			if not parsedCmd then
				QuickCommandNet.FireNotify(player, {
					kind = "Result",
					ok = false,
					message = errMsg or "命令格式无效",
				})
				return
			end
			cmd = parsedCmd
			args = parsedArgs or {}
		elseif req.command ~= nil then
			cmd = req.command
			args = req.args or {}
		end
		if not cmd then
			return
		end
		ExecuteAndNotify(player, cmd, args)
	end)
	if conn then
		scope:Connect(conn)
	end
end

function QuickCommandService.AddPlayer(_self: Service, player: Player): ()
	QuickCommandNet.FireNotify(player, {
		kind = "Permission",
		enabled = QuickCommandService.IsAllowed(player.UserId),
		healthLocked = QuickCommandService.IsHealthLocked(player),
	})
end

function QuickCommandService.Destroy(self: Service): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
		table.clear(healthLockedPlayers)
	end
end

return QuickCommandService
