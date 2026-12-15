-- 恐怖事件调试服务：校验 GM/Studio 权限并执行 /horror 聊天命令与公共快捷命令调试指令
--!strict
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local HorrorNet = require(Shared.HorrorNet)
local GMConfig = require(ServerStorage.Core.Scripts.GMConfig)

local HorrorDebugService = {}

export type Host = {
	nextDay: (days: number?) -> string,
	setDay: () -> string,
	setNight: () -> string,
	setRemainingSeconds: (seconds: number) -> string,
	spawnRitual: (wallId: string?) -> string,
	spawnEgg: () -> string,
	setProgress: (pct01: number) -> string,
	setEggRemaining: (seconds: number) -> string,
	setHp: (target: string, hp: number) -> string,
	killTarget: (target: string) -> string,
	addDanger: (seconds: number) -> string,
	toggleSoloNoWipe: (arg: string?) -> string,
	toggleHitbox: (player: Player, arg: string?) -> string,
	forceWipe: () -> string,
	triggerVictory: () -> string,
	getStatusSummary: () -> string,
}

function HorrorDebugService.IsAllowed(userId: number): boolean
	if not RunService:IsStudio() and Config.GameId > 0 and game.GameId == Config.GameId then
		return false
	end
	if RunService:IsStudio() and userId < 0 then
		return true
	end
	return GMConfig.IsGMPlayer(userId)
end

local function RunSubcommand(host: Host, player: Player, cmd: string, args: { string }): (boolean, string)
	if not HorrorDebugService.IsAllowed(player.UserId) then
		return false, "无调试权限"
	end
	local sub = string.lower(cmd)
	local a1 = args[1]
	local a2 = args[2]

	if sub == "nextday" then
		if a1 == nil or a1 == "" then
			return true, host.nextDay(1)
		end
		local days = tonumber(a1)
		if not days or days ~= days or days < 1 or days > 99 or days % 1 ~= 0 then
			return false, "用法：/horror nextday [天数(1~99)]"
		end
		return true, host.nextDay(days)
	elseif sub == "day" then
		return true, host.setDay()
	elseif sub == "night" then
		return true, host.setNight()
	elseif sub == "time" then
		local sec = tonumber(a1 or "")
		if sec then
			return true, host.setRemainingSeconds(sec)
		end
		return false, "用法：/horror time <秒数>"
	elseif sub == "ritual" then
		return true, host.spawnRitual(a1)
	elseif sub == "egg" then
		if a1 and tonumber(a1) then
			return true, host.setEggRemaining(tonumber(a1) :: number)
		end
		return true, host.spawnEgg()
	elseif sub == "progress" then
		local pct = tonumber(a1 or "")
		if pct then
			return true, host.setProgress(math.clamp(pct / 100, 0, 1))
		end
		return false, "用法：/horror progress <0~100>"
	elseif sub == "hp" then
		local hp = tonumber(a2 or "")
		if a1 and hp then
			return true, host.setHp(string.lower(a1), hp)
		end
		return false, "用法：/horror hp <A|B|C|egg> <血量>"
	elseif sub == "kill" or sub == "despawn" then
		return true, host.killTarget(string.lower(a1 or "all"))
	elseif sub == "danger" then
		local delta = tonumber(a1 or "20") or 20
		return true, host.addDanger(delta)
	elseif sub == "solonowipe" then
		return true, host.toggleSoloNoWipe(a1)
	elseif sub == "hitbox" then
		return true, host.toggleHitbox(player, a1)
	elseif sub == "wipe" then
		return true, host.forceWipe()
	elseif sub == "victory" then
		return true, host.triggerVictory()
	elseif sub == "status" then
		return true, host.getStatusSummary()
	end
	return false, "未知 /horror 子命令：" .. sub
end

function HorrorDebugService.Execute(host: Host, player: Player, cmd: string, args: { string }): string
	local _, msg = RunSubcommand(host, player, cmd, args)
	HorrorNet.FireNotify(player, {
		kind = "DebugNotice",
		debugMessage = msg,
	})
	return msg
end

function HorrorDebugService.ExecuteForQuickCommand(host: Host, player: Player, args: { string }): (boolean, string)
	local sub = args[1] or "status"
	local subArgs: { string } = {}
	for i = 2, #args do
		table.insert(subArgs, args[i])
	end
	return RunSubcommand(host, player, sub, subArgs)
end

function HorrorDebugService.ParseChatAndExecute(host: Host, player: Player, unfilteredText: string): ()
	local tokens: { string } = {}
	for w in string.gmatch(unfilteredText, "%S+") do
		table.insert(tokens, w)
	end
	-- tokens[1] is "/horror"
	local cmd = tokens[2] or "status"
	local args: { string } = {}
	for i = 3, #tokens do
		table.insert(args, tokens[i])
	end
	HorrorDebugService.Execute(host, player, cmd, args)
end

return HorrorDebugService
