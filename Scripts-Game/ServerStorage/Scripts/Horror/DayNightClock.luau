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
	pendingTalismanUntil: number?,
	deathCFrame: CFrame?,
	reviveInPlaceCFrame: CFrame?,
	invulnerableUntil: number?,
}

export type Callbacks = {
	getActivePlayers: () -> { Player },
	getBlockedReasons: () -> { HorrorTypes.BlockReason },
	onEnterNight: (dayIndex: number, now: number) -> (),
	onEnterDay: (dayIndex: number, now: number) -> (),
	onEnterDawnBlocked: (dayIndex: number, reasons: { HorrorTypes.BlockReason }, now: number) -> (),
	onPlayerDied: (player: Player, dayIndex: number?, phase: string?) -> (),
	onPlayerRevived: ((player: Player, dayIndex: number, reviveType: string) -> ())?,
	onPlayerNormalDeath: ((player: Player, now: number) -> ())?,
	onExecuteRoundReset: () -> (),
	onWipeTriggered: ((now: number) -> ())?,
	hasReviveTalisman: ((player: Player) -> (boolean, number))?,
	consumeReviveTalisman: ((player: Player) -> boolean)?,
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
	workspace:SetAttribute("HorrorPhase", initialPhase)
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

-- 断线重连私服销毁后重建：精准恢复天数、昼夜阶段与剩余秒数（黑夜重连重新启动浓雾与危机调度）
function DayNightClock.RestoreState(
	self: Clock,
	dayIndex: number,
	phase: "Day" | "Night",
	remainingSeconds: number,
	now: number
): ()
	self.started = true
	self.dayIndex = math.max(1, math.floor(dayIndex))
	self.phase = phase
	self.phaseEndsAt = now + math.max(1, math.floor(remainingSeconds))
	self.wipeEndsAt = nil
	self.lastBlockedSignature = ""
	if phase == "Night" then
		self.callbacks.onEnterNight(self.dayIndex, now)
	end
	self:BroadcastPhase(now, "ReconnectRebuild")
end

function DayNightClock.HasPendingTalisman(self: Clock, player: Player, now: number?): boolean
	local life = self.playerLife[player]
	if not life or not life.pendingTalismanUntil then
		return false
	end
	return (now or workspace:GetServerTimeNow()) < life.pendingTalismanUntil
end

function DayNightClock.GetRemainingSeconds(self: Clock, now: number): number
	if self.phase == "DawnBlocked" or self.phase == "WipeResetting" or self.phase == "Settling" then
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
	if life and life.reviveInPlaceCFrame then
		local cf = life.reviveInPlaceCFrame
		life.reviveInPlaceCFrame = nil
		return cf
	end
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
	if not player.Character and self.phase ~= "WipeResetting" and self.phase ~= "Settling" then
		task.spawn(function(): ()
			local curPhase: string = self.phase
			if player.Parent and not player.Character and curPhase ~= "Settling" then
				player:LoadCharacter()
			end
		end)
	end
end

function DayNightClock.RemovePlayer(self: Clock, player: Player): ()
	self.playerLife[player] = nil
	if self.phase ~= "WipeResetting" and self.phase ~= "Settling" then
		self:CheckWipe(workspace:GetServerTimeNow())
	end
end

function DayNightClock.BroadcastPhase(self: Clock, now: number, reason: string?): ()
	workspace:SetAttribute("HorrorPhase", self.phase)
	workspace:SetAttribute("SurvivalGoalComplete", self.dayIndex > HorrorRules.SurvivalDays)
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

local function FinalizeNormalDeath(self: Clock, player: Player, now: number): ()
	local life = self.playerLife[player]
	if not life or not life.dead then
		return
	end
	life.pendingTalismanUntil = nil
	life.respawnAt = nil
	life.respawnInBasement = false
	HorrorNet.Broadcast({
		kind = "PlayerRespawnState",
		userId = player.UserId,
		dead = true,
		respawnEndsAt = nil,
	})
	local wiped = self:CheckWipe(now)
	if not wiped then
		if self.soloNoWipe and #self.callbacks.getActivePlayers() == 1 then
			life.respawnAt = now + Config.Horror.Respawn.DelaySeconds
			life.respawnInBasement = true
			HorrorNet.Broadcast({
				kind = "PlayerRespawnState",
				userId = player.UserId,
				dead = true,
				respawnEndsAt = life.respawnAt,
			})
		elseif self.callbacks.onPlayerNormalDeath then
			self.callbacks.onPlayerNormalDeath(player, now)
		end
	end
end

function DayNightClock.CheckWipe(self: Clock, now: number): boolean
	if self.phase == "WipeResetting" or self.phase == "Settling" then
		return true
	end
	local active = self.callbacks.getActivePlayers()
	local aliveCount = 0
	for _, player in active do
		local life = self.playerLife[player]
		if not life or not life.dead then
			aliveCount += 1
		elseif life.pendingTalismanUntil and now < life.pendingTalismanUntil then
			-- 等待护符复活确认期间暂缓团灭结算
			aliveCount += 1
		end
	end
	if HorrorRules.ShouldTriggerWipe(#active, aliveCount, self.soloNoWipe) then
		self:TriggerWipe(now)
		return true
	end
	return false
end

function DayNightClock.EnterSettling(self: Clock, now: number): boolean
	if self.phase == "WipeResetting" or self.phase == "Settling" then
		return false
	end
	self.phase = "Settling"
	self.wipeEndsAt = nil
	workspace:SetAttribute("HorrorPhase", self.phase)
	for player, life in self.playerLife do
		life.respawnAt = nil
		life.respawnInBasement = false
		life.pendingTalismanUntil = nil
		life.reviveInPlaceCFrame = nil
		life.invulnerableUntil = nil
		player:SetAttribute("InvulnerableUntil", nil)
	end
	self:BroadcastPhase(now, "Settling")
	return true
end

function DayNightClock.ExecuteSettlementReset(self: Clock, now: number): ()
	self.wipeEndsAt = nil
	self.callbacks.onExecuteRoundReset()
	self.started = true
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
		life.pendingTalismanUntil = nil
		life.reviveInPlaceCFrame = nil
		life.invulnerableUntil = nil
		player:SetAttribute("InvulnerableUntil", nil)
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

function DayNightClock.TriggerWipe(self: Clock, now: number): ()
	if self.phase == "WipeResetting" or self.phase == "Settling" then
		return
	end
	if self.callbacks.onWipeTriggered then
		self.callbacks.onWipeTriggered(now)
	else
		self:EnterSettling(now)
	end
end

function DayNightClock.HandleTalismanDecision(self: Clock, player: Player, confirm: boolean, now: number): ()
	local life = self.playerLife[player]
	if self.phase == "WipeResetting" or self.phase == "Settling" or not life or not life.dead or not life.pendingTalismanUntil then
		return
	end
	life.pendingTalismanUntil = nil
	if confirm and self.callbacks.consumeReviveTalisman and self.callbacks.consumeReviveTalisman(player) then
		life.dead = false
		life.respawnAt = nil
		life.respawnInBasement = false
		life.reviveInPlaceCFrame = life.deathCFrame
		local invulnEnds = now + Config.PermanentTuning.TalismanInvulnSeconds
		life.invulnerableUntil = invulnEnds
		player:SetAttribute("InvulnerableUntil", invulnEnds)
		HorrorNet.Broadcast({
			kind = "PlayerRespawnState",
			userId = player.UserId,
			dead = false,
			respawnEndsAt = nil,
		})
		local revivePos = if life.reviveInPlaceCFrame then life.reviveInPlaceCFrame.Position else Vector3.zero
		HorrorNet.Broadcast({
			kind = "TalismanRevived",
			userId = player.UserId,
			position = revivePos,
			invulnerableUntil = invulnEnds,
		})
		if self.callbacks.onPlayerRevived then
			self.callbacks.onPlayerRevived(player, self.dayIndex, "Talisman")
		end
		task.spawn(function(): ()
			local curPhase: string = self.phase
			if player.Parent and curPhase ~= "WipeResetting" then
				player:LoadCharacter()
			end
		end)
		return
	end
	FinalizeNormalDeath(self, player, now)
end

function DayNightClock.OnPlayerDied(self: Clock, player: Player): ()
	if self.phase == "WipeResetting" or self.phase == "Settling" then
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
	local character = player.Character
	local deathCf: CFrame? = nil
	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			deathCf = root.CFrame
		else
			deathCf = character:GetPivot()
		end
	end
	life.dead = true
	life.deathCFrame = deathCf
	life.reviveInPlaceCFrame = nil
	self.callbacks.onPlayerDied(player, self.dayIndex, self.phase)

	if self.callbacks.hasReviveTalisman then
		local hasTalisman, stock = self.callbacks.hasReviveTalisman(player)
		if hasTalisman and stock > 0 then
			local endsAt = now + Config.PermanentTuning.TalismanConfirmSeconds
			life.pendingTalismanUntil = endsAt
			life.respawnAt = nil
			life.respawnInBasement = false
			HorrorNet.Broadcast({
				kind = "PlayerRespawnState",
				userId = player.UserId,
				dead = true,
				respawnEndsAt = nil,
			})
			HorrorNet.FireNotify(player, {
				kind = "TalismanPrompt",
				talismanPendingEndsAt = endsAt,
				talismanStock = stock,
			})
			return
		end
	end

	FinalizeNormalDeath(self, player, now)
end

function DayNightClock.OnCharacterAdded(self: Clock, player: Player): ()
	local life = self.playerLife[player]
	if life then
		if life.dead then
			life.dead = false
			life.respawnAt = nil
			life.pendingTalismanUntil = nil
			HorrorNet.Broadcast({
				kind = "PlayerRespawnState",
				userId = player.UserId,
				dead = false,
				respawnEndsAt = nil,
			})
		end
		local remainingInvuln = if life.invulnerableUntil then life.invulnerableUntil - workspace:GetServerTimeNow() else 0
		local char = player.Character
		if remainingInvuln > 0 and char then
			local ff = Instance.new("ForceField")
			ff.Name = "ReviveTalismanShield"
			ff.Visible = true
			ff.Parent = char
			task.delay(remainingInvuln, function(): ()
				if ff.Parent then
					ff:Destroy()
				end
			end)
		end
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

function DayNightClock.AdvanceDay(self: Clock, days: number, now: number): (boolean, number)
	if self.phase == "WipeResetting" or self.phase == "Settling" then
		return false, self.dayIndex
	end
	local step = math.max(1, math.floor(days))
	self.wipeEndsAt = nil
	self.dayIndex += step
	self.phase = "Day"
	self.phaseEndsAt = now + Config.Horror.Cycle.DayDuration
	self.lastBlockedSignature = ""
	self.callbacks.onEnterDay(self.dayIndex, now)
	local phaseAfterDay: string = self.phase
	if phaseAfterDay ~= "Settling" and phaseAfterDay ~= "WipeResetting" then
		self:BroadcastPhase(now, "DebugNextDay")
	end
	return true, self.dayIndex
end

function DayNightClock.Step(self: Clock, now: number): ()
	if not self.started then
		local initialPhase: HorrorTypes.PhaseKind = if Config.Horror.Cycle.InitialPhase == "Night" then "Night" else "Day"
		local duration = if initialPhase == "Night" then Config.Horror.Cycle.NightDuration else Config.Horror.Cycle.DayDuration
		self.phaseEndsAt = now + duration
		return
	end
	-- 1. 结算等待/团灭窗口处理
	local phaseBeforeStep: string = self.phase
	if phaseBeforeStep == "Settling" then
		return
	end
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

	-- 2. 护符复活决策超时 & 10 秒倒计时地下室复活检查 & 无敌期清理
	for player, life in self.playerLife do
		if life.invulnerableUntil and now >= life.invulnerableUntil then
			life.invulnerableUntil = nil
			player:SetAttribute("InvulnerableUntil", nil)
		end
		if life.dead and life.pendingTalismanUntil and now >= life.pendingTalismanUntil then
			FinalizeNormalDeath(self, player, now)
		end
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
		local phaseAfterDay: string = self.phase
		if phaseAfterDay ~= "Settling" and phaseAfterDay ~= "WipeResetting" then
			self:BroadcastPhase(now, "Dawn")
		end
	elseif currentPhase == "DawnBlocked" then
		local sig = BuildBlockedSignature(blocked)
		if sig ~= self.lastBlockedSignature then
			self.lastBlockedSignature = sig
			self:BroadcastPhase(now, "BlockedChanged")
		end
	end
end

return DayNightClock
