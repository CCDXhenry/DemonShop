-- 服务端昼夜权威时钟：管理白天/黑夜/黎明阻塞闸门、10s 地下室复活及全员同时死亡团灭重开
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local HorrorNet = require(Shared.HorrorNet)
local HorrorZoneService = require(script.Parent.HorrorZoneService)

local DayNightClock = {}
DayNightClock.__index = DayNightClock

export type PlayerLifeState = {
	dead: boolean,
	respawnAt: number?,
	respawnInBasement: boolean,
}

export type Callbacks = {
	getActivePlayers: () -> { Player },
	getBlockedReasons: () -> { HorrorTypes.BlockReason },
	onEnterNight: (dayIndex: number, now: number) -> (),
	onEnterDay: (dayIndex: number, now: number) -> (),
	onEnterDawnBlocked: (dayIndex: number, reasons: { HorrorTypes.BlockReason }, now: number) -> (),
	onPlayerDied: (player: Player) -> (),
	onExecuteRoundReset: () -> (),
}

export type Clock = typeof(setmetatable({} :: {
	started: boolean,
	dayIndex: number,
	phase: HorrorTypes.PhaseKind,
	phaseEndsAt: number,
	wipeEndsAt: number?,
	soloNoWipe: boolean,
	lastBlockedSignature: string,
	playerLife: { [Player]: PlayerLifeState },
	callbacks: Callbacks,
}, DayNightClock))

local function BuildBlockedSignature(reasons: { HorrorTypes.BlockReason }): string
	if #reasons == 0 then
		return ""
	end
	local copy = table.clone(reasons)
	table.sort(copy)
	return table.concat(copy, ",")
end

function DayNightClock.new(callbacks: Callbacks): Clock
	local now = workspace:GetServerTimeNow()
	local initialPhase: HorrorTypes.PhaseKind = if Config.Horror.Cycle.InitialPhase == "Night" then "Night" else "Day"
	local duration = if initialPhase == "Night" then Config.Horror.Cycle.NightDuration else Config.Horror.Cycle.DayDuration
	return setmetatable({
		started = false,
		dayIndex = 1,
		phase = initialPhase,
		phaseEndsAt = now + duration,
		wipeEndsAt = nil,
		soloNoWipe = false,
		lastBlockedSignature = "",
		playerLife = {},
		callbacks = callbacks,
	}, DayNightClock)
end

function DayNightClock.Start(self: Clock, now: number): ()
	if self.started then
		return
	end
	self.started = true
	self.dayIndex = 1
	local initialPhase: HorrorTypes.PhaseKind = if Config.Horror.Cycle.InitialPhase == "Night" then "Night" else "Day"
	local duration = if initialPhase == "Night" then Config.Horror.Cycle.NightDuration else Config.Horror.Cycle.DayDuration
	self.phase = initialPhase
	self.phaseEndsAt = now + duration
	self.lastBlockedSignature = ""
	if initialPhase == "Night" then
		self.callbacks.onEnterNight(self.dayIndex, now)
	end
	self:BroadcastPhase(now, "MatchStarted")
end

function DayNightClock.GetRemainingSeconds(self: Clock, now: number): number
	if self.phase == "DawnBlocked" or self.phase == "WipeResetting" then
		return 0
	end
	return math.max(0, self.phaseEndsAt - now)
end

function DayNightClock.IsPlayerDead(self: Clock, player: Player): boolean
	local life = self.playerLife[player]
	return life ~= nil and life.dead == true
end

function DayNightClock.GetRespawnEndsAt(self: Clock, player: Player): number?
	local life = self.playerLife[player]
	return if life and life.dead then life.respawnAt else nil
end

function DayNightClock.GetDeadUserIds(self: Clock): { number }
	local result: { number } = {}
	for player, life in self.playerLife do
		if life.dead and player.Parent then
			table.insert(result, player.UserId)
		end
	end
	return result
end

function DayNightClock.GetSpawnCFrame(self: Clock, player: Player, defaultSpawn: CFrame): CFrame
	local life = self.playerLife[player]
	if life and life.respawnInBasement then
		life.respawnInBasement = false
		return HorrorZoneService.GetBasementRespawnCFrame()
	end
	return defaultSpawn
end

function DayNightClock.AddPlayer(self: Clock, player: Player): ()
	local existing = self.playerLife[player]
	if not existing then
		self.playerLife[player] = {
			dead = false,
			respawnAt = nil,
			respawnInBasement = false,
		}
	end
	if not player.Character and self.phase ~= "WipeResetting" then
		task.spawn(function(): ()
			if player.Parent and not player.Character then
				player:LoadCharacter()
			end
		end)
	end
end

function DayNightClock.RemovePlayer(self: Clock, player: Player): ()
	self.playerLife[player] = nil
	if self.phase ~= "WipeResetting" then
		self:CheckWipe(workspace:GetServerTimeNow())
	end
end

function DayNightClock.BroadcastPhase(self: Clock, now: number, reason: string?): ()
	local blocked = self.callbacks.getBlockedReasons()
	HorrorNet.Broadcast({
		kind = "DayNightState",
		dayIndex = self.dayIndex,
		phase = self.phase,
		phaseEndsAt = self.phaseEndsAt,
		serverNow = now,
		blockedReasons = blocked,
		reason = reason,
	})
end

function DayNightClock.CheckWipe(self: Clock, now: number): boolean
	if self.phase == "WipeResetting" then
		return true
	end
	local active = self.callbacks.getActivePlayers()
	local aliveCount = 0
	for _, player in active do
		local life = self.playerLife[player]
		if not life or not life.dead then
			aliveCount += 1
		end
	end
	if HorrorRules.ShouldTriggerWipe(#active, aliveCount, self.soloNoWipe) then
		self:TriggerWipe(now)
		return true
	end
	return false
end

function DayNightClock.TriggerWipe(self: Clock, now: number): ()
	if self.phase == "WipeResetting" then
		return
	end
	self.phase = "WipeResetting"
	self.phaseEndsAt = now + Config.Horror.Respawn.WipeBannerSeconds
	self.wipeEndsAt = self.phaseEndsAt
	for _, life in self.playerLife do
		life.respawnAt = nil
		life.respawnInBasement = false
	end
	HorrorNet.Broadcast({
		kind = "RoundReset",
		wipeState = "WipeBanner",
		wipeDuration = Config.Horror.Respawn.WipeBannerSeconds,
	})
	self:BroadcastPhase(now, "Wipe")
end

function DayNightClock.OnPlayerDied(self: Clock, player: Player): ()
	if self.phase == "WipeResetting" then
		return
	end
	local life = self.playerLife[player]
	if not life then
		life = { dead = false, respawnAt = nil, respawnInBasement = false }
		self.playerLife[player] = life
	end
	if life.dead then
		return
	end
	local now = workspace:GetServerTimeNow()
	life.dead = true
	life.respawnAt = now + Config.Horror.Respawn.DelaySeconds
	life.respawnInBasement = true
	self.callbacks.onPlayerDied(player)

	HorrorNet.Broadcast({
		kind = "PlayerRespawnState",
		userId = player.UserId,
		dead = true,
		respawnEndsAt = life.respawnAt,
	})
	self:CheckWipe(now)
end

function DayNightClock.OnCharacterAdded(self: Clock, player: Player): ()
	local life = self.playerLife[player]
	if life and life.dead then
		life.dead = false
		life.respawnAt = nil
		HorrorNet.Broadcast({
			kind = "PlayerRespawnState",
			userId = player.UserId,
			dead = false,
			respawnEndsAt = nil,
		})
	end
end

function DayNightClock.ForceSetPhase(self: Clock, targetPhase: "Day" | "Night", now: number): ()
	self.wipeEndsAt = nil
	if targetPhase == "Night" then
		self.phase = "Night"
		self.phaseEndsAt = now + Config.Horror.Cycle.NightDuration
		self.lastBlockedSignature = ""
		self.callbacks.onEnterNight(self.dayIndex, now)
		self:BroadcastPhase(now, "DebugNight")
	else
		self.phase = "Day"
		self.phaseEndsAt = now + Config.Horror.Cycle.DayDuration
		self.lastBlockedSignature = ""
		self.callbacks.onEnterDay(self.dayIndex, now)
		self:BroadcastPhase(now, "DebugDay")
	end
end

function DayNightClock.SetRemainingSeconds(self: Clock, seconds: number, now: number): ()
	if self.phase == "Day" or self.phase == "Night" then
		self.phaseEndsAt = now + math.max(0, seconds)
		self:BroadcastPhase(now, "DebugTime")
	end
end

function DayNightClock.Step(self: Clock, now: number): ()
	if not self.started then
		local initialPhase: HorrorTypes.PhaseKind = if Config.Horror.Cycle.InitialPhase == "Night" then "Night" else "Day"
		local duration = if initialPhase == "Night" then Config.Horror.Cycle.NightDuration else Config.Horror.Cycle.DayDuration
		self.phaseEndsAt = now + duration
		return
	end
	-- 1. 团灭结算窗口结束 -> 执行彻底重开本局
	local phaseBeforeStep: string = self.phase
	if phaseBeforeStep == "WipeResetting" then
		if self.wipeEndsAt and now >= self.wipeEndsAt then
			self.wipeEndsAt = nil
			self.callbacks.onExecuteRoundReset()
			self.dayIndex = 1
			local resetPhase: HorrorTypes.PhaseKind = if Config.Horror.Cycle.InitialPhase == "Night" then "Night" else "Day"
			self.phase = resetPhase
			local dur = if resetPhase == "Night" then Config.Horror.Cycle.NightDuration else Config.Horror.Cycle.DayDuration
			self.phaseEndsAt = now + dur
			self.lastBlockedSignature = ""
			for player, life in self.playerLife do
				life.dead = false
				life.respawnAt = nil
				life.respawnInBasement = false
				HorrorNet.Broadcast({
					kind = "PlayerRespawnState",
					userId = player.UserId,
					dead = false,
					respawnEndsAt = nil,
				})
				if player.Parent then
					task.spawn(function(): ()
						if player.Parent then
							player:LoadCharacter()
						end
					end)
				end
			end
			HorrorNet.Broadcast({
				kind = "RoundReset",
				wipeState = "Complete",
				wipeDuration = 0,
			})
			self:BroadcastPhase(now, "RoundReset")
			if resetPhase == "Night" then
				self.callbacks.onEnterNight(self.dayIndex, now)
			end
		end
		return
	end

	-- 2. 10 秒倒计时地下室复活检查
	for player, life in self.playerLife do
		if life.dead and life.respawnAt and now >= life.respawnAt then
			life.respawnAt = nil
			if player.Parent then
				task.spawn(function(): ()
					local curPhase: string = self.phase
					if player.Parent and curPhase ~= "WipeResetting" then
						player:LoadCharacter()
					end
				end)
			end
		end
	end

	-- 3. 昼夜迁移与黎明阻塞状态机
	local currentPhase: string = self.phase
	if currentPhase == "Day" then
		if now >= self.phaseEndsAt then
			self.phase = "Night"
			self.phaseEndsAt = now + Config.Horror.Cycle.NightDuration
			self.lastBlockedSignature = ""
			self.callbacks.onEnterNight(self.dayIndex, now)
			self:BroadcastPhase(now, "NightStart")
		end
		return
	end

	local remaining = self:GetRemainingSeconds(now)
	local blocked = self.callbacks.getBlockedReasons()
	local res = HorrorRules.ResolveDayNightTransition(self.phase, remaining, blocked, self.dayIndex)
	if res.enteredDawnBlocked then
		self.phase = "DawnBlocked"
		self.lastBlockedSignature = BuildBlockedSignature(blocked)
		self.callbacks.onEnterDawnBlocked(self.dayIndex, blocked, now)
		self:BroadcastPhase(now, "DawnBlocked")
	elseif res.enteredDay then
		self.dayIndex = res.nextDayIndex
		self.phase = "Day"
		self.phaseEndsAt = now + Config.Horror.Cycle.DayDuration
		self.lastBlockedSignature = ""
		self.callbacks.onEnterDay(self.dayIndex, now)
		self:BroadcastPhase(now, "Dawn")
	elseif currentPhase == "DawnBlocked" then
		local sig = BuildBlockedSignature(blocked)
		if sig ~= self.lastBlockedSignature then
			self.lastBlockedSignature = sig
			self:BroadcastPhase(now, "BlockedChanged")
		end
	end
end

return DayNightClock
