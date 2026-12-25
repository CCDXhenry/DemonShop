-- 特殊恐怖事件纯规则集：昼夜迁移、黎明阻塞、互斥调度、浓雾危险、法阵与蛋边界竞争（无引擎依赖）
--!strict
local HorrorTypes = require(script.Parent.HorrorTypes)

local HorrorRules = {}
HorrorRules.SurvivalDays = 7

function HorrorRules.SurvivalProgress(dayIndex: number): string
	return if dayIndex > HorrorRules.SurvivalDays then tostring(dayIndex) else string.format("%d/%d", dayIndex, HorrorRules.SurvivalDays)
end

HorrorRules.IndoorHuntZones = table.freeze({
	BasementSafe = true,
	Stair = true,
	FirstFloorDoor = true,
} :: { [string]: boolean })

export type FogConfig = {
	WarnSeconds: number,
	ApproachSeconds: number,
	ChaseSeconds: number,
	BasementResetSeconds: number,
}

export type ScheduleConfig = {
	FirstCrisisNight: number,
	MaxCrisesPerNight: number,
	MinRemainingSecondsToTrigger: number,
	WallRitualWeight: number,
	CorpseEggWeight: number,
}

export type ScheduleState = {
	phase: HorrorTypes.PhaseKind,
	dayIndex: number,
	remainingSeconds: number,
	nightCrisisCount: number,
	hasActiveCrisis: boolean,
	now: number,
	nextAllowedAt: number,
}

export type TransitionResult = {
	nextPhase: HorrorTypes.PhaseKind,
	nextDayIndex: number,
	enteredDawnBlocked: boolean,
	enteredDay: boolean,
}

export type ClockCycleConfig = {
	InitialPhase: string,
	DayStartClock: number,
	DayEndClock: number,
	NightEndClock: number,
	DisplayClockMode: ("Segmented" | "Uniform")?,
	DisplayClockStepMinutes: number?,
	DisplayClockUse12Hour: boolean?,
}

export type OutdoorLightConfig = {
	DuskOnStartClock: number,
	DuskOnEndClock: number,
	DawnOffStartClock: number,
	DawnOffEndClock: number,
}

export type AttackVolume = {
	localCFrame: CFrame,
	size: Vector3,
	shape: string,
}

export type MonsterAttackConfig = {
	originHeight: number,
	triggerRange: number,
	hitRange: number,
	halfAngleDeg: number,
	closeRadius: number,
	verticalTolerance: number,
	windupSeconds: number,
	activeSeconds: number,
	recoverySeconds: number,
	animSpeed: number,
	enragedSpeedMultiplier: number,
	windupMoveFactor: number,
}

export type TargetLeadConfig = {
	pingScale: number,
	baseSeconds: number,
	minSeconds: number,
	maxSeconds: number,
	maxSpeed: number,
}

export type SoulSearchConfig = {
	BaseChance: number,
	StepChance: number,
	MaxChance: number,
}

function HorrorRules.ComputeScaledHp(
	baseHp: number,
	playerCount: number,
	dayIndex: number,
	playerScale: number,
	dayScale: number
): number
	local pFactor = 1 + math.max(0, playerCount - 1) * math.max(0, playerScale)
	local dFactor = 1 + math.max(0, dayIndex - 1) * math.max(0, dayScale)
	return math.max(1, math.ceil(baseHp * pFactor * dFactor))
end

function HorrorRules.ResolveFogStage(dangerSeconds: number, cfg: FogConfig): HorrorTypes.DangerStage
	if dangerSeconds >= cfg.ChaseSeconds then
		return "Chase"
	elseif dangerSeconds >= cfg.ApproachSeconds then
		return "Approach"
	elseif dangerSeconds >= cfg.WarnSeconds then
		return "Warn"
	end
	return "Safe"
end

function HorrorRules.StepFogPlayerWithRate(
	state: HorrorTypes.FogPlayerState,
	zone: string,
	dt: number,
	cfg: FogConfig,
	dangerRateMultiplier: number?
): HorrorTypes.FogPlayerState
	local step = math.max(0, dt)
	local rate = math.max(0, dangerRateMultiplier or 1)
	local danger = state.dangerSeconds
	local safeHide = state.safeHideSeconds
	if HorrorRules.IndoorHuntZones[zone] then
		safeHide = math.min(safeHide + step, cfg.BasementResetSeconds)
		if safeHide >= cfg.BasementResetSeconds then
			danger = 0
		end
	else
		-- 离开门内连续安全区时，保留危险值并重新开始累积。
		safeHide = 0
		danger += step * rate
	end
	return {
		dangerSeconds = danger,
		safeHideSeconds = safeHide,
		stage = HorrorRules.ResolveFogStage(danger, cfg),
	}
end

function HorrorRules.StepFogPlayer(
	state: HorrorTypes.FogPlayerState,
	zone: string,
	dt: number,
	cfg: FogConfig
): HorrorTypes.FogPlayerState
	return HorrorRules.StepFogPlayerWithRate(state, zone, dt, cfg, 1)
end

function HorrorRules.IsPointInVisionCone(
	originPos: Vector3,
	forwardDir: Vector3,
	targetPos: Vector3,
	range: number,
	halfAngleDeg: number,
	proximityRange: number
): boolean
	if math.abs(targetPos.Y - originPos.Y) > 10 then
		return false
	end
	local dx = targetPos.X - originPos.X
	local dz = targetPos.Z - originPos.Z
	local distSq = dx * dx + dz * dz
	if distSq <= proximityRange * proximityRange then
		return true
	end
	if distSq > range * range then
		return false
	end
	local fx = forwardDir.X
	local fz = forwardDir.Z
	local fLen = math.sqrt(fx * fx + fz * fz)
	if fLen <= 1e-4 then
		return false
	end
	local dist = math.sqrt(distSq)
	local dot = (fx * dx + fz * dz) / (fLen * dist)
	local cosThreshold = math.cos(math.rad(math.clamp(halfAngleDeg, 0, 180)))
	return dot >= cosThreshold
end

function HorrorRules.ComputeFogDangerRatio(dangerSeconds: number, chaseSeconds: number): number
	return math.clamp(dangerSeconds / math.max(1, chaseSeconds), 0, 1)
end

function HorrorRules.ComputeFogTension(
	dangerSeconds: number,
	chaseSeconds: number,
	safeHideSeconds: number,
	curveExponent: number?
): (number, number)
	if dangerSeconds <= 0 or safeHideSeconds > 0 then
		return 0, 0
	end
	local rawRatio = HorrorRules.ComputeFogDangerRatio(dangerSeconds, chaseSeconds)
	if rawRatio <= 0 then
		return 0, 0
	end
	local curved = rawRatio ^ math.max(0.1, curveExponent or 1.45)
	return rawRatio, math.clamp(curved, 0, 1)
end

function HorrorRules.ComputeMonsterADistanceRatio(
	distanceStuds: number?,
	startDist: number,
	maxDist: number
): number
	if distanceStuds == nil then
		return 0
	end
	local lo = math.max(0, maxDist)
	local hi = math.max(lo + 0.01, startDist)
	return math.clamp((hi - distanceStuds) / (hi - lo), 0, 1)
end

function HorrorRules.ComputeHorrorTension(
	inBasement: boolean,
	monsterADistance: number?,
	monsterAStartDist: number,
	monsterAMaxDist: number,
	ritualProgress: number?,
	eggHatchProgress: number?,
	hasBasementMonster: boolean,
	curveExponent: number?
): (number, number)
	local raw = 0
	if inBasement then
		if hasBasementMonster then
			raw = 1
		else
			raw = math.clamp(math.max(ritualProgress or 0, eggHatchProgress or 0), 0, 1)
		end
	else
		raw = HorrorRules.ComputeMonsterADistanceRatio(monsterADistance, monsterAStartDist, monsterAMaxDist)
	end
	if raw <= 0 then
		return 0, 0
	end
	local curved = raw ^ math.max(0.1, curveExponent or 1.45)
	return raw, math.clamp(curved, 0, 1)
end

function HorrorRules.ComputeFogHeartbeatTuning(
	intensity: number,
	minSpeed: number,
	maxSpeed: number,
	minVol: number,
	maxVol: number
): (number, number)
	local t = math.clamp(intensity, 0, 1)
	if t <= 0 then
		return minSpeed, 0
	end
	return minSpeed + (maxSpeed - minSpeed) * t, minVol + (maxVol - minVol) * t
end

function HorrorRules.StepSmoothIntensity(
	current: number,
	target: number,
	dt: number,
	fadeInSec: number,
	fadeOutSec: number
): number
	local cur = math.clamp(current, 0, 1)
	local tgt = math.clamp(target, 0, 1)
	local stepDt = math.max(0, dt)
	if tgt > cur then
		return math.min(tgt, cur + stepDt / math.max(0.01, fadeInSec))
	elseif tgt < cur then
		return math.max(tgt, cur - stepDt / math.max(0.01, fadeOutSec))
	end
	return tgt
end

function HorrorRules.ResolveDayNightTransition(
	phase: HorrorTypes.PhaseKind,
	remainingSeconds: number,
	blockedReasons: { HorrorTypes.BlockReason },
	dayIndex: number
): TransitionResult
	local blocked = #blockedReasons > 0
	if phase == "Night" and remainingSeconds <= 0 then
		if blocked then
			return {
				nextPhase = "DawnBlocked",
				nextDayIndex = dayIndex,
				enteredDawnBlocked = true,
				enteredDay = false,
			}
		end
		return {
			nextPhase = "Day",
			nextDayIndex = dayIndex + 1,
			enteredDawnBlocked = false,
			enteredDay = true,
		}
	elseif phase == "DawnBlocked" and not blocked then
		return {
			nextPhase = "Day",
			nextDayIndex = dayIndex + 1,
			enteredDawnBlocked = false,
			enteredDay = true,
		}
	end
	return {
		nextPhase = phase,
		nextDayIndex = dayIndex,
		enteredDawnBlocked = false,
		enteredDay = false,
	}
end

function HorrorRules.CanScheduleCrisis(state: ScheduleState, cfg: ScheduleConfig): boolean
	if state.phase ~= "Night" then
		return false
	end
	if state.dayIndex < cfg.FirstCrisisNight then
		return false
	end
	if state.remainingSeconds < cfg.MinRemainingSecondsToTrigger then
		return false
	end
	if state.nightCrisisCount >= cfg.MaxCrisesPerNight then
		return false
	end
	if state.hasActiveCrisis then
		return false
	end
	if state.now < state.nextAllowedAt then
		return false
	end
	return true
end

function HorrorRules.PickCrisisKind(
	roll: number,
	wallWeight: number,
	eggWeight: number,
	hasValidCorpse: boolean
): "WallRitual" | "CorpseEgg"
	if not hasValidCorpse then
		return "WallRitual"
	end
	local w = math.max(0, wallWeight)
	local e = math.max(0, eggWeight)
	local total = w + e
	if total <= 0 then
		return "WallRitual"
	end
	if roll * total < w then
		return "WallRitual"
	end
	return "CorpseEgg"
end

function HorrorRules.CountLitCells(litCells: { [number]: boolean }, totalCells: number): number
	local count = 0
	for i = 1, totalCells do
		if litCells[i] then
			count += 1
		end
	end
	return count
end

-- 单帧法阵裁决：先执行玩家去重擦除，再沿脉络邻接前沿（若提供）推进时间生长，同一帧内只产生唯一结果
function HorrorRules.StepRitualSummonProgress(
	previous: number,
	progress: number,
	dt: number,
	outcome: ("Cleared" | "Summoned")?
): number
	if outcome == "Summoned" then
		return 1
	end
	local target = if outcome == "Cleared" then 0 else math.clamp(progress, 0, 1)
	return target + (previous - target) * math.exp(-8 * math.max(dt, 0))
end

function HorrorRules.StepWallRitualFrame(
	litCells: { [number]: boolean },
	totalCells: number,
	growthBudget: number,
	dt: number,
	fullGrowSeconds: number,
	pendingErases: { number },
	neighbors: { [number]: { number } }?
): (number, { number }, { number }, ("Cleared" | "Summoned")?)
	local erasedCells: { number } = {}
	local addedCells: { number } = {}

	for _, rawId in pendingErases do
		local id = math.floor(rawId)
		if id >= 1 and id <= totalCells and litCells[id] == true then
			litCells[id] = false
			table.insert(erasedCells, id)
		end
	end

	local litCount = HorrorRules.CountLitCells(litCells, totalCells)
	if litCount <= 0 then
		return growthBudget, addedCells, erasedCells, "Cleared"
	end

	local rate = totalCells / math.max(1, fullGrowSeconds)
	local budget = growthBudget + math.max(0, dt) * rate
	while budget >= 1 do
		budget -= 1
		local picked: number? = nil
		if neighbors then
			local bestCandidate: number? = nil
			for i = 1, totalCells do
				if litCells[i] then
					local list = neighbors[i]
					if list then
						for _, nid in list do
							if not litCells[nid] and (bestCandidate == nil or nid < bestCandidate) then
								bestCandidate = nid
							end
						end
					end
				end
			end
			picked = bestCandidate
		end
		if not picked then
			for i = 1, totalCells do
				if not litCells[i] then
					picked = i
					break
				end
			end
		end
		if picked then
			litCells[picked] = true
			table.insert(addedCells, picked)
			litCount += 1
			if litCount >= totalCells then
				return budget, addedCells, erasedCells, "Summoned"
			end
		else
			return budget, addedCells, erasedCells, "Summoned"
		end
	end

	if litCount >= totalCells then
		return budget, addedCells, erasedCells, "Summoned"
	end
	return budget, addedCells, erasedCells, nil
end

function HorrorRules.PackLitBits(litCells: { [number]: boolean }, totalCells: number): buffer
	local byteCount = math.max(1, math.ceil(totalCells / 8))
	local buf = buffer.create(byteCount)
	for byteIdx = 0, byteCount - 1 do
		local mask = 0
		local baseId = byteIdx * 8 + 1
		for bitIdx = 0, 7 do
			local id = baseId + bitIdx
			if id > totalCells then
				break
			end
			if litCells[id] then
				mask = bit32.bor(mask, bit32.lshift(1, bitIdx))
			end
		end
		if mask ~= 0 then
			buffer.writeu8(buf, byteIdx, mask)
		end
	end
	return buf
end

function HorrorRules.UnpackLitBits(bits: buffer, totalCells: number): { [number]: boolean }
	local out: { [number]: boolean } = {}
	local byteLen = buffer.len(bits)
	local byteCount = math.min(byteLen, math.ceil(totalCells / 8))
	for byteIdx = 0, byteCount - 1 do
		local mask = buffer.readu8(bits, byteIdx)
		if mask ~= 0 then
			local baseId = byteIdx * 8 + 1
			for bitIdx = 0, 7 do
				local id = baseId + bitIdx
				if id > totalCells then
					break
				end
				if bit32.band(mask, bit32.lshift(1, bitIdx)) ~= 0 then
					out[id] = true
				end
			end
		end
	end
	return out
end

function HorrorRules.FindMicroCellsInRadius(
	u: number,
	v: number,
	radius: number,
	gridSize: number,
	microMap: buffer
): { number }
	local hit: { number } = {}
	if gridSize <= 0 then
		return hit
	end
	local seen: { [number]: boolean } = {}
	local rSq = radius * radius
	local halfCell = 0.5 / gridSize
	local pad = radius + halfCell
	local x0 = math.clamp(math.floor((u - pad) * gridSize), 0, gridSize - 1)
	local x1 = math.clamp(math.ceil((u + pad) * gridSize) - 1, 0, gridSize - 1)
	local y0 = math.clamp(math.floor((v - pad) * gridSize), 0, gridSize - 1)
	local y1 = math.clamp(math.ceil((v + pad) * gridSize) - 1, 0, gridSize - 1)
	for gy = y0, y1 do
		local cellTop = gy / gridSize
		local cellBot = (gy + 1) / gridSize
		local dy = if v < cellTop then cellTop - v elseif v > cellBot then v - cellBot else 0
		local dySq = dy * dy
		local rowOffset = gy * gridSize
		for gx = x0, x1 do
			local cellLeft = gx / gridSize
			local cellRight = (gx + 1) / gridSize
			local dx = if u < cellLeft then cellLeft - u elseif u > cellRight then u - cellRight else 0
			if dx * dx + dySq <= rSq then
				local mid = buffer.readu16(microMap, (rowOffset + gx) * 2)
				if mid > 0 and not seen[mid] then
					seen[mid] = true
					table.insert(hit, mid)
				end
			end
		end
	end
	return hit
end

local MICRO_NEIGHBORS: { { number } } = {
	{ -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 },
	{ -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 },
}

-- 高精度微格单帧法阵裁决：按画笔圆点精确擦除、极小尾段容错清零、8-邻域存活脉络前沿逐微格蔓延
function HorrorRules.StepWallRitualMicroFrame(
	litCells: { [number]: boolean },
	totalCells: number,
	growthBudget: number,
	dt: number,
	fullGrowSeconds: number,
	pendingDots: { HorrorTypes.WallRitualEraseDot },
	brushRadius: number,
	gridSize: number,
	microMap: buffer,
	microCoords: buffer,
	clearToleranceRatio: number,
	growthPauseRemaining: number,
	growthPauseBelowRatio: number,
	growthPauseSeconds: number
): (number, { number }, { number }, ("Cleared" | "Summoned")?, number)
	local erasedCells: { number } = {}
	local addedCells: { number } = {}

	for _, dot in pendingDots do
		local effectiveRadius = brushRadius * math.clamp(dot.radiusScale or 1, 0.5, 3.0)
		local hits = HorrorRules.FindMicroCellsInRadius(dot.u, dot.v, effectiveRadius, gridSize, microMap)
		for _, mid in hits do
			if litCells[mid] == true then
				litCells[mid] = false
				table.insert(erasedCells, mid)
			end
		end
	end

	local litCount = HorrorRules.CountLitCells(litCells, totalCells)
	if litCount <= 0 then
		return growthBudget, addedCells, erasedCells, "Cleared", 0
	end
	local progress = litCount / math.max(1, totalCells)
	if #erasedCells > 0 and progress <= clearToleranceRatio then
		for i = 1, totalCells do
			if litCells[i] then
				litCells[i] = false
				table.insert(erasedCells, i)
			end
		end
		return growthBudget, addedCells, erasedCells, "Cleared", 0
	end
	if #erasedCells > 0 and progress <= growthPauseBelowRatio then
		return 0, addedCells, erasedCells, nil, growthPauseSeconds
	end

	local growthDt = math.max(0, dt - growthPauseRemaining)
	local pauseRemaining = math.max(0, growthPauseRemaining - dt)
	local rate = totalCells / math.max(1, fullGrowSeconds)
	local budget = growthBudget + growthDt * rate
	while budget >= 1 do
		budget -= 1
		local bestCandidate: number? = nil
		local firstUnlit: number? = nil
		for cand = 1, totalCells do
			if not litCells[cand] then
				if firstUnlit == nil then
					firstUnlit = cand
				end
				local coordOff = (cand - 1) * 2
				local gx = buffer.readu8(microCoords, coordOff)
				local gy = buffer.readu8(microCoords, coordOff + 1)
				local touchesLit = false
				for _, dir in MICRO_NEIGHBORS do
					local nx = gx + dir[1]
					local ny = gy + dir[2]
					if nx >= 0 and nx < gridSize and ny >= 0 and ny < gridSize then
						local nMid = buffer.readu16(microMap, (ny * gridSize + nx) * 2)
						if nMid > 0 and litCells[nMid] then
							touchesLit = true
							break
						end
					end
				end
				if touchesLit then
					bestCandidate = cand
					break
				end
			end
		end
		if not bestCandidate then
			bestCandidate = firstUnlit
		end
		if bestCandidate then
			litCells[bestCandidate] = true
			table.insert(addedCells, bestCandidate)
			litCount += 1
			if litCount >= totalCells then
				return budget, addedCells, erasedCells, "Summoned", 0
			end
		else
			return budget, addedCells, erasedCells, "Summoned", 0
		end
	end

	if litCount >= totalCells then
		return budget, addedCells, erasedCells, "Summoned", 0
	end
	return budget, addedCells, erasedCells, nil, pauseRemaining
end

-- 单帧怪物蛋裁决：先结算伤害再推进孵化（攻击不暂停孵化），唯一结果原子胜出
function HorrorRules.StepEggFrame(
	hp: number,
	hatchElapsed: number,
	hatchDuration: number,
	pendingDamage: number,
	dt: number
): (number, number, ("Broken" | "Hatched")?)
	local nextHp = math.max(0, hp - math.max(0, pendingDamage))
	if nextHp <= 0 then
		return 0, hatchElapsed, "Broken"
	end
	local nextElapsed = math.min(hatchDuration, hatchElapsed + math.max(0, dt))
	if nextElapsed >= hatchDuration then
		return nextHp, hatchDuration, "Hatched"
	end
	return nextHp, nextElapsed, nil
end

function HorrorRules.ShouldTriggerWipe(activePlayerCount: number, alivePlayerCount: number, soloNoWipe: boolean): boolean
	if activePlayerCount <= 0 then
		return false
	end
	if soloNoWipe and activePlayerCount == 1 then
		return false
	end
	return alivePlayerCount <= 0
end

function HorrorRules.WrapClockTime(clockTime: number): number
	local wrapped = clockTime % 24
	if wrapped < 0 then
		wrapped += 24
	end
	return wrapped
end

function HorrorRules.ComputeWorldClockTime(
	phase: HorrorTypes.PhaseKind,
	remainingSeconds: number,
	dayDuration: number,
	nightDuration: number,
	cfg: ClockCycleConfig
): number
	if cfg.DisplayClockMode == "Uniform" then
		local dayDur = math.max(0, dayDuration)
		local nightDur = math.max(0, nightDuration)
		local totalDur = math.max(1, dayDur + nightDur)
		local rawSpan = (cfg.NightEndClock - cfg.DayStartClock) % 24
		local totalSpan = if rawSpan <= 1e-6 then 24 else rawSpan
		if phase == "Day" then
			local elapsed = math.clamp(dayDur - remainingSeconds, 0, dayDur)
			return HorrorRules.WrapClockTime(cfg.DayStartClock + totalSpan * (elapsed / totalDur))
		elseif phase == "Night" then
			local elapsed = dayDur + math.clamp(nightDur - remainingSeconds, 0, nightDur)
			return HorrorRules.WrapClockTime(cfg.DayStartClock + totalSpan * (elapsed / totalDur))
		elseif phase == "DawnBlocked" then
			return HorrorRules.WrapClockTime(cfg.NightEndClock)
		end
		local initialClock = if cfg.InitialPhase == "Night"
			then cfg.DayStartClock + totalSpan * (dayDur / totalDur)
			else cfg.DayStartClock
		return HorrorRules.WrapClockTime(initialClock)
	end

	if phase == "Day" then
		local dur = math.max(1, dayDuration)
		local progress = math.clamp(1 - remainingSeconds / dur, 0, 1)
		local span = (cfg.DayEndClock - cfg.DayStartClock) % 24
		return HorrorRules.WrapClockTime(cfg.DayStartClock + span * progress)
	elseif phase == "Night" then
		local dur = math.max(1, nightDuration)
		local progress = math.clamp(1 - remainingSeconds / dur, 0, 1)
		local span = (cfg.NightEndClock - cfg.DayEndClock) % 24
		return HorrorRules.WrapClockTime(cfg.DayEndClock + span * progress)
	elseif phase == "DawnBlocked" then
		return HorrorRules.WrapClockTime(cfg.NightEndClock)
	end
	local initialClock = if cfg.InitialPhase == "Night" then cfg.DayEndClock else cfg.DayStartClock
	return HorrorRules.WrapClockTime(initialClock)
end

function HorrorRules.ComputeOutdoorLightFactor(clockTime: number, cfg: OutdoorLightConfig): number
	local t = HorrorRules.WrapClockTime(clockTime)
	if t >= cfg.DuskOnEndClock or t < cfg.DawnOffStartClock then
		return 1
	end
	if t >= cfg.DuskOnStartClock and t < cfg.DuskOnEndClock then
		local span = math.max(0.001, cfg.DuskOnEndClock - cfg.DuskOnStartClock)
		return math.clamp((t - cfg.DuskOnStartClock) / span, 0, 1)
	end
	if t >= cfg.DawnOffStartClock and t < cfg.DawnOffEndClock then
		local span = math.max(0.001, cfg.DawnOffEndClock - cfg.DawnOffStartClock)
		return math.clamp(1 - (t - cfg.DawnOffStartClock) / span, 0, 1)
	end
	return 0
end

function HorrorRules.FormatClockTime(clockTime: number, stepMinutes: number?, use12Hour: boolean?): string
	local t = HorrorRules.WrapClockTime(clockTime)
	local totalMinutes: number
	if stepMinutes == nil then
		totalMinutes = math.floor(t * 60 + 0.5) % (24 * 60)
	else
		local step = math.max(1, math.floor(stepMinutes))
		local rawMinutes = math.floor(t * 60 + 1e-6) % (24 * 60)
		totalMinutes = (math.floor(rawMinutes / step) * step) % (24 * 60)
	end
	local hour = math.floor(totalMinutes / 60)
	local minute = totalMinutes % 60
	if use12Hour == true then
		local period = if hour >= 12 then "PM" else "AM"
		local hour12 = hour % 12
		if hour12 == 0 then
			hour12 = 12
		end
		return string.format("%d:%02d %s", hour12, minute, period)
	end
	return string.format("%02d:%02d", hour, minute)
end

function HorrorRules.FormatWorldClockTime(
	phase: HorrorTypes.PhaseKind,
	remainingSeconds: number,
	dayDuration: number,
	nightDuration: number,
	cfg: ClockCycleConfig
): string
	local clockTime = HorrorRules.ComputeWorldClockTime(phase, remainingSeconds, dayDuration, nightDuration, cfg)
	return HorrorRules.FormatClockTime(clockTime, cfg.DisplayClockStepMinutes or 1, cfg.DisplayClockUse12Hour == true)
end

local function PickNumericField(overrides: { [string]: any }?, baseCfg: { [string]: any }, key: string, fallback: number): number
	if overrides then
		local ov = overrides[key]
		if type(ov) == "number" and ov == ov and math.abs(ov) ~= math.huge then
			return ov
		end
	end
	local bv = baseCfg[key]
	if type(bv) == "number" and bv == bv and math.abs(bv) ~= math.huge then
		return bv
	end
	return fallback
end

function HorrorRules.ResolveMonsterAttackConfig(baseCfg: { [string]: any }, overrides: { [string]: any }?): MonsterAttackConfig
	local fallbackRange = PickNumericField(overrides, baseCfg, "AttackRange", 5.0)
	local triggerRange = math.max(0.5, PickNumericField(overrides, baseCfg, "AttackTriggerRange", fallbackRange))
	local hitRange = math.max(triggerRange, PickNumericField(overrides, baseCfg, "AttackHitRange", fallbackRange))
	local closeRadius = math.clamp(PickNumericField(overrides, baseCfg, "AttackCloseRadius", 1.8), 0, hitRange)
	local halfAngleDeg = math.clamp(PickNumericField(overrides, baseCfg, "AttackHalfAngleDeg", 60), 5, 180)
	local verticalTolerance = math.max(0.5, PickNumericField(overrides, baseCfg, "AttackVerticalTolerance", 4.5))
	local originHeight = PickNumericField(overrides, baseCfg, "AttackOriginHeight", 0)
	local windupSeconds = math.max(0.05, PickNumericField(overrides, baseCfg, "AttackWindupSeconds", 0.35))
	local activeSeconds = math.max(0.04, PickNumericField(overrides, baseCfg, "AttackActiveSeconds", 0.12))
	local recoverySeconds = math.max(0.05, PickNumericField(overrides, baseCfg, "AttackRecoverySeconds", 0.25))
	local animSpeed = math.max(0.1, PickNumericField(overrides, baseCfg, "AttackAnimSpeed", 1.0))
	local enragedMult = math.max(0.5, PickNumericField(overrides, baseCfg, "EnragedAttackSpeedMultiplier", 1.0))
	local windupMoveFactor = math.clamp(PickNumericField(overrides, baseCfg, "AttackWindupMoveFactor", 0), 0, 1.5)
	return {
		originHeight = originHeight,
		triggerRange = triggerRange,
		hitRange = hitRange,
		halfAngleDeg = halfAngleDeg,
		closeRadius = closeRadius,
		verticalTolerance = verticalTolerance,
		windupSeconds = windupSeconds,
		activeSeconds = activeSeconds,
		recoverySeconds = recoverySeconds,
		animSpeed = animSpeed,
		enragedSpeedMultiplier = enragedMult,
		windupMoveFactor = windupMoveFactor,
	}
end

function HorrorRules.ComputeAttackTimings(cfg: MonsterAttackConfig, enraged: boolean): (number, number, number, number)
	local mult = if enraged then math.max(0.5, cfg.enragedSpeedMultiplier) else 1.0
	return cfg.windupSeconds / mult, cfg.activeSeconds / mult, cfg.recoverySeconds / mult, cfg.animSpeed * mult
end

function HorrorRules.ResolveAttackWindupProgress(
	phase: HorrorTypes.AttackPhase?,
	startedAt: number?,
	windupEndsAt: number?,
	serverNow: number
): number?
	if phase ~= "Windup" or not startedAt or not windupEndsAt
		or windupEndsAt <= startedAt or serverNow >= windupEndsAt then
		return nil
	end
	return math.clamp((serverNow - startedAt) / (windupEndsAt - startedAt), 0, 1)
end

function HorrorRules.ResolveAttackPhase(
	elapsed: number,
	windup: number,
	active: number,
	recovery: number
): HorrorTypes.AttackPhase?
	if elapsed < 0 then
		return "Windup"
	end
	if elapsed < windup then
		return "Windup"
	end
	if elapsed < windup + active then
		return "Active"
	end
	if elapsed < windup + active + recovery then
		return "Recovery"
	end
	return nil
end

function HorrorRules.IsPointInAttackTrigger(
	monsterPos: Vector3,
	targetPos: Vector3,
	originHeight: number,
	triggerRange: number,
	verticalTolerance: number
): boolean
	if math.abs(targetPos.Y - (monsterPos.Y + originHeight)) > verticalTolerance then
		return false
	end
	local dx = targetPos.X - monsterPos.X
	local dz = targetPos.Z - monsterPos.Z
	return (dx * dx + dz * dz) <= (triggerRange * triggerRange)
end

local function IsFiniteNumber(value: number): boolean
	return value == value and math.abs(value) ~= math.huge
end

function HorrorRules.ComputeTargetLeadSeconds(pingSeconds: number, cfg: TargetLeadConfig): number
	local safePing = if type(pingSeconds) == "number" and IsFiniteNumber(pingSeconds) and pingSeconds > 0
		then pingSeconds
		else 0
	local minSec = math.max(0, cfg.minSeconds)
	local maxSec = math.max(minSec, cfg.maxSeconds)
	return math.clamp(safePing * math.max(0, cfg.pingScale) + math.max(0, cfg.baseSeconds), minSec, maxSec)
end

function HorrorRules.ComputeTargetLeadOffset(
	targetVel: Vector3,
	pingSeconds: number,
	cfg: TargetLeadConfig,
	scaleFactor: number?
): (number, number, number)
	local lead = HorrorRules.ComputeTargetLeadSeconds(pingSeconds, cfg) * math.clamp(scaleFactor or 1, 0, 2)
	local vx = if IsFiniteNumber(targetVel.X) then targetVel.X else 0
	local vz = if IsFiniteNumber(targetVel.Z) then targetVel.Z else 0
	local speedSq = vx * vx + vz * vz
	if speedSq <= 1e-8 or lead <= 0 then
		return 0, 0, lead
	end
	local speed = math.sqrt(speedSq)
	if cfg.maxSpeed > 0 and speed > cfg.maxSpeed then
		local ratio = cfg.maxSpeed / speed
		vx *= ratio
		vz *= ratio
	end
	return vx * lead, vz * lead, lead
end

function HorrorRules.IsTargetInPredictedAttackTrigger(
	monsterPos: Vector3,
	targetPos: Vector3,
	targetVel: Vector3,
	pingSeconds: number,
	originHeight: number,
	triggerRange: number,
	verticalTolerance: number,
	cfg: TargetLeadConfig,
	windupLungeSpeed: number?
): boolean
	-- 非对称双门控：服务端当前位置与延迟外推位置（扣除前摇前冲可覆盖距离）均在触发范围内才出手，防止高速逃跑空挥或迎面急停提前抬手
	if not HorrorRules.IsPointInAttackTrigger(monsterPos, targetPos, originHeight, triggerRange, verticalTolerance) then
		return false
	end
	local leadDx, leadDz, lead = HorrorRules.ComputeTargetLeadOffset(targetVel, pingSeconds, cfg, 1)
	local predDx = (targetPos.X + leadDx) - monsterPos.X
	local predDz = (targetPos.Z + leadDz) - monsterPos.Z
	local predDist = math.sqrt(predDx * predDx + predDz * predDz)
	local lungeStep = if type(windupLungeSpeed) == "number" and IsFiniteNumber(windupLungeSpeed) and windupLungeSpeed > 0
		then windupLungeSpeed * lead
		else 0
	return math.max(0, predDist - lungeStep) <= triggerRange
end

function HorrorRules.IsPointInAttackSector(
	monsterPos: Vector3,
	forwardDir: Vector3,
	targetPos: Vector3,
	originHeight: number,
	hitRange: number,
	halfAngleDeg: number,
	closeRadius: number,
	verticalTolerance: number
): boolean
	if math.abs(targetPos.Y - (monsterPos.Y + originHeight)) > verticalTolerance then
		return false
	end
	local dx = targetPos.X - monsterPos.X
	local dz = targetPos.Z - monsterPos.Z
	local distSq = dx * dx + dz * dz
	if distSq <= closeRadius * closeRadius then
		return true
	end
	if distSq > hitRange * hitRange then
		return false
	end
	local fx = forwardDir.X
	local fz = forwardDir.Z
	local fLen = math.sqrt(fx * fx + fz * fz)
	if fLen <= 1e-4 then
		return false
	end
	local dist = math.sqrt(distSq)
	local dot = (fx * dx + fz * dz) / (fLen * dist)
	local cosThreshold = math.cos(math.rad(math.clamp(halfAngleDeg, 0, 180)))
	return dot >= cosThreshold
end

function HorrorRules.IsTargetInPredictedAttackHit(
	monsterPos: Vector3,
	forwardDir: Vector3,
	targetPos: Vector3,
	targetVel: Vector3,
	pingSeconds: number,
	originHeight: number,
	hitRange: number,
	halfAngleDeg: number,
	closeRadius: number,
	verticalTolerance: number,
	cfg: TargetLeadConfig,
	leadScale: number?
): boolean
	if not HorrorRules.IsPointInAttackSector(
		monsterPos,
		forwardDir,
		targetPos,
		originHeight,
		hitRange,
		halfAngleDeg,
		closeRadius,
		verticalTolerance
	) then
		return false
	end
	local rawDx = targetPos.X - monsterPos.X
	local rawDz = targetPos.Z - monsterPos.Z
	local rawDistSq = rawDx * rawDx + rawDz * rawDz
	local leadDx, leadDz = HorrorRules.ComputeTargetLeadOffset(targetVel, pingSeconds, cfg, leadScale or 1.0)
	local predDx = (targetPos.X + leadDx) - monsterPos.X
	local predDz = (targetPos.Z + leadDz) - monsterPos.Z
	local predDistSq = predDx * predDx + predDz * predDz
	-- 仅当目标正朝远离方向移动时，要求延迟外推后的位置仍留在命中半径内，避免高速逃跑边缘隔空受击
	if predDistSq > rawDistSq then
		return predDistSq <= hitRange * hitRange
	end
	return true
end

function HorrorRules.ComputeEggRepelRadius(shellSize: Vector3, playerRadius: number, margin: number): number
	local shellRadius = math.max(shellSize.X, shellSize.Z) * 0.5
	return shellRadius + math.max(0, playerRadius) + math.max(0, margin)
end

function HorrorRules.ResolveEggPushDirection(playerPos: Vector3, eggPos: Vector3, fallbackFacing: Vector3?): Vector3
	local dx = playerPos.X - eggPos.X
	local dz = playerPos.Z - eggPos.Z
	local lenSq = dx * dx + dz * dz
	if lenSq > 0.0025 then
		local inv = 1 / math.sqrt(lenSq)
		return Vector3.new(dx * inv, 0, dz * inv)
	end
	if fallbackFacing then
		local fx = fallbackFacing.X
		local fz = fallbackFacing.Z
		local fLenSq = fx * fx + fz * fz
		if fLenSq > 0.0025 then
			local inv = 1 / math.sqrt(fLenSq)
			return Vector3.new(-fx * inv, 0, -fz * inv)
		end
	end
	return Vector3.new(0, 0, 1)
end

function HorrorRules.ComputeEggSurfaceDistance(
	origin: Vector3,
	eggCenter: Vector3,
	shellRadius: number,
	halfHeight: number
): (number, number)
	local dx = eggCenter.X - origin.X
	local dz = eggCenter.Z - origin.Z
	local horizDist = math.sqrt(dx * dx + dz * dz)
	local surfaceHoriz = math.max(0, horizDist - math.max(0, shellRadius))
	local surfaceVert = math.max(0, math.abs(eggCenter.Y - origin.Y) - math.max(0, halfHeight))
	return surfaceHoriz, surfaceVert
end

function HorrorRules.IsPointInAttackVolume(anchorCFrame: CFrame, volume: AttackVolume, point: Vector3): boolean
	local worldCf = anchorCFrame * volume.localCFrame
	local p = worldCf:PointToObjectSpace(point)
	local hx = math.max(volume.size.X * 0.5, 1e-4)
	local hy = math.max(volume.size.Y * 0.5, 1e-4)
	local hz = math.max(volume.size.Z * 0.5, 1e-4)
	if volume.shape == "Cylinder" then
		return math.abs(p.X) <= hx and (p.Y / hy) ^ 2 + (p.Z / hz) ^ 2 <= 1.0
	elseif volume.shape == "Ball" then
		return (p.X / hx) ^ 2 + (p.Y / hy) ^ 2 + (p.Z / hz) ^ 2 <= 1.0
	end
	return math.abs(p.X) <= hx and math.abs(p.Y) <= hy and math.abs(p.Z) <= hz
end

function HorrorRules.IsTargetInPredictedAttackVolumeTrigger(
	anchorCFrame: CFrame,
	volume: AttackVolume,
	targetPos: Vector3,
	targetVel: Vector3,
	pingSeconds: number,
	cfg: TargetLeadConfig
): boolean
	if HorrorRules.IsPointInAttackVolume(anchorCFrame, volume, targetPos) then
		return true
	end
	local leadDx, leadDz = HorrorRules.ComputeTargetLeadOffset(targetVel, pingSeconds, cfg, 1.0)
	if leadDx == 0 and leadDz == 0 then
		return false
	end
	return HorrorRules.IsPointInAttackVolume(anchorCFrame, volume, targetPos + Vector3.new(leadDx, 0, leadDz))
end

function HorrorRules.IsTargetInPredictedAttackVolumeHit(
	anchorCFrame: CFrame,
	volume: AttackVolume,
	targetPos: Vector3,
	targetVel: Vector3,
	pingSeconds: number,
	cfg: TargetLeadConfig,
	leadScale: number?
): boolean
	local leadDx, leadDz = HorrorRules.ComputeTargetLeadOffset(targetVel, pingSeconds, cfg, leadScale or 1.0)
	return HorrorRules.IsPointInAttackVolume(anchorCFrame, volume, targetPos + Vector3.new(leadDx, 0, leadDz))
end

function HorrorRules.ComputeSummonFogMetrics(
	progress: number,
	minRadius: number,
	maxRadius: number,
	radiusExp: number,
	densityExp: number
): (number, number)
	local p = math.clamp(progress, 0, 1)
	if p <= 0.0001 then
		return 0, 0
	end
	local radius = minRadius + (maxRadius - minRadius) * (p ^ math.max(0.1, radiusExp))
	local density = p ^ math.max(0.1, densityExp)
	return radius, density
end

function HorrorRules.ComputeSummonFogDistanceWeight(
	playerPos: Vector3,
	originPos: Vector3,
	fogRadius: number,
	outerFalloffRatio: number,
	verticalTolerance: number,
	globalFloorWeight: number?
): number
	if fogRadius <= 0.001 then
		return 0
	end
	if math.abs(playerPos.Y - originPos.Y) > math.max(1, verticalTolerance) then
		return 0
	end
	local floorWeight = if globalFloorWeight ~= nil then math.clamp(globalFloorWeight, 0, 1) else 0
	local dx = playerPos.X - originPos.X
	local dz = playerPos.Z - originPos.Z
	local horizDist = math.sqrt(dx * dx + dz * dz)
	local outerR = fogRadius * math.max(1, outerFalloffRatio)
	if horizDist >= outerR then
		return floorWeight
	end
	local t = math.clamp(1 - horizDist / outerR, 0, 1)
	local radialWeight = t * t * (3 - 2 * t)
	return math.max(radialWeight, floorWeight)
end

function HorrorRules.ComputeSummonFogGlobalFloor(
	progress: number,
	startProgress: number,
	maxFloorWeight: number
): number
	local p = math.clamp(progress, 0, 1)
	local startP = math.clamp(startProgress, 0, 0.99)
	if p <= startP then
		return 0
	end
	local t = math.clamp((p - startP) / (1 - startP), 0, 1)
	local smooth = t * t * (3 - 2 * t)
	return smooth * math.clamp(maxFloorWeight, 0, 1)
end

function HorrorRules.ComputeSummonFogNearFade(
	playerPos: Vector3,
	originPos: Vector3,
	startDist: number,
	endDist: number,
	minFactor: number
): number
	local clampedMin = math.clamp(minFactor, 0, 1)
	local hi = math.max(0.01, startDist)
	local lo = math.clamp(endDist, 0, hi)
	local dx = playerPos.X - originPos.X
	local dz = playerPos.Z - originPos.Z
	local horizDist = math.sqrt(dx * dx + dz * dz)
	if horizDist >= hi then
		return 1
	end
	if horizDist <= lo or hi - lo <= 0.001 then
		return clampedMin
	end
	local t = math.clamp((horizDist - lo) / (hi - lo), 0, 1)
	local smooth = t * t * (3 - 2 * t)
	return clampedMin + (1 - clampedMin) * smooth
end

-- 按楼梯底口与顶口 Z 轴线性插值计算对应位置的楼梯踏步面高度
function HorrorRules.ComputeStairSurfaceY(pos: Vector3, stairBottom: Vector3, stairTop: Vector3): number
	local dz = stairTop.Z - stairBottom.Z
	if math.abs(dz) < 1e-4 then
		return stairBottom.Y
	end
	local t = math.clamp((pos.Z - stairBottom.Z) / dz, 0, 1)
	return stairBottom.Y + (stairTop.Y - stairBottom.Y) * t
end

-- 判定坐标是否处于楼梯踏步面及上方（排除楼梯正下方的地下室区域）
function HorrorRules.IsPositionOnStairSlope(pos: Vector3, stairBottom: Vector3, stairTop: Vector3, underMargin: number?): boolean
	local margin = if underMargin ~= nil then underMargin else 1.0
	return pos.Y >= HorrorRules.ComputeStairSurfaceY(pos, stairBottom, stairTop) - margin
end

-- 跨楼层或经由楼梯时的确定性桥接航点构造（同层返回 nil 交由同层通视/Pathfinding 处理）
function HorrorRules.BuildStairBridgeWaypoints(
	fromZone: HorrorTypes.ZoneKind,
	toZone: HorrorTypes.ZoneKind,
	toPos: Vector3,
	bridge: { top: Vector3, bottom: Vector3, outside: Vector3 },
	allowedZones: { [string]: boolean }
): { Vector3 }?
	local fromZ: string = fromZone
	local toZ: string = toZone
	local fromBasement = fromZ == "BasementSafe"
	local toBasement = toZ == "BasementSafe"
	local fromUpper = fromZ == "FirstFloorDoor" or fromZ == "FirstFloor"
	local toUpper = toZ == "FirstFloorDoor" or toZ == "FirstFloor"
	local midPoint = bridge.bottom:Lerp(bridge.top, 0.5)

	if fromZ == "Stair" and toZ == "Stair" then
		return { toPos }
	elseif fromBasement and toZ == "Stair" then
		return { bridge.bottom, toPos }
	elseif fromBasement and toUpper then
		local seq = { bridge.bottom, midPoint, bridge.top }
		if toZ == "FirstFloor" and allowedZones.FirstFloor then
			table.insert(seq, bridge.outside)
		end
		table.insert(seq, toPos)
		return seq
	elseif fromUpper and toZ == "Stair" then
		local seq: { Vector3 } = {}
		if fromZ == "FirstFloor" then
			table.insert(seq, bridge.outside)
		end
		table.insert(seq, bridge.top)
		table.insert(seq, toPos)
		return seq
	elseif fromUpper and toBasement then
		local seq: { Vector3 } = {}
		if fromZ == "FirstFloor" then
			table.insert(seq, bridge.outside)
		end
		table.insert(seq, bridge.top)
		table.insert(seq, midPoint)
		table.insert(seq, bridge.bottom)
		return seq
	elseif fromZ == "Stair" and toBasement then
		return { bridge.bottom }
	elseif fromZ == "Stair" and toUpper then
		local seq = { bridge.top }
		if toZ == "FirstFloor" and allowedZones.FirstFloor then
			table.insert(seq, bridge.outside)
		end
		table.insert(seq, toPos)
		return seq
	end

	return nil
end

-- 第 7 天起开启祭坛寻魂判定（含第 7 天及后续天数）
function HorrorRules.IsSoulSearchActive(dayIndex: number): boolean
	return math.floor(dayIndex) >= HorrorRules.SurvivalDays
end

-- 计算第 7 天祭坛寻魂当前累计概率（基础概率 + 未中次数 * 步长，钳制在 [0, maxChance]）
function HorrorRules.ComputeSoulSearchChance(
	missCount: number,
	baseChance: number,
	stepChance: number,
	maxChance: number
): number
	local misses = math.max(0, math.floor(missCount))
	local base = math.max(0, baseChance)
	local step = math.max(0, stepChance)
	local cap = math.clamp(maxChance, 0, 1)
	return math.clamp(base + misses * step, 0, cap)
end

-- 单次祭坛/自动炼化寻魂判定：返回 (是否找到灵魂, 判定后未中计数, 本次生效概率)
function HorrorRules.RollSoulSearch(
	dayIndex: number,
	missCount: number,
	roll01: number,
	cfg: SoulSearchConfig
): (boolean, number, number)
	local misses = math.max(0, math.floor(missCount))
	if not HorrorRules.IsSoulSearchActive(dayIndex) then
		return false, misses, 0
	end
	local chance = HorrorRules.ComputeSoulSearchChance(misses, cfg.BaseChance, cfg.StepChance, cfg.MaxChance)
	if chance > 0 and roll01 < chance then
		return true, misses, chance
	end
	return false, misses + 1, chance
end

export type MutationCandidateInput = {
	id: string,
	kind: string,
	location: string,
	stage: string,
	mutatedOnce: boolean?,
	hasParent: boolean,
	inBasementLayer: boolean,
}

-- 收集当前活跃手动绘画会话中的所有白膜 ID（主白膜与同批次陪画白膜），无活跃会话时返回 nil
function HorrorRules.CollectActivePaintBodyIds(centerId: string?, batchIds: { string }?): { [string]: boolean }?
	if centerId == nil then
		return nil
	end
	local activeIds: { [string]: boolean } = {
		[centerId] = true,
	}
	if batchIds then
		for _, id in ipairs(batchIds) do
			activeIds[id] = true
		end
	end
	return activeIds
end

-- 判断白膜是否符合尸体变异候选条件：排除正在手动绘画中（主白膜与批量陪画）、已变异、变异中、献祭中与非地下室白膜
function HorrorRules.IsBodyEligibleForMutation(
	body: MutationCandidateInput,
	activePaintIds: { [string]: boolean }?
): boolean
	if body.kind ~= "Body" or body.mutatedOnce == true or body.stage == "Mutating" or not body.hasParent then
		return false
	end
	if body.location == "Altar" then
		return false
	end
	if activePaintIds ~= nil and activePaintIds[body.id] == true then
		return false
	end
	return body.inBasementLayer
end

export type ResolvedHorrorDayConfig = {
	dayIndex: number,
	eggHatchSeconds: number,
	eggHighDangerSeconds: number,
	eggBaseHp: number,
	ritualFormSeconds: number,
	ritualInitialLitRatio: number,
	monsterBDurationSeconds: number,
	maxCrisesPerNight: number,
	initialNightDelay: number,
	cooldownAfterCrisis: number,
	triggerChancePerCheck: number,
	wallRitualWeight: number,
	corpseEggWeight: number,
	fogWarnSeconds: number,
	fogApproachSeconds: number,
	fogChaseSeconds: number,
	hpDayMultiplier: number,
	fromTable: boolean,
}

local function PickFinitePositive(value: unknown, fallback: number): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge and value > 0 then
		return value
	end
	return fallback
end

local function PickFiniteNonNegative(value: unknown, fallback: number): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge and value >= 0 then
		return value
	end
	return fallback
end

local function PickFiniteRange(value: unknown, minVal: number, maxVal: number, fallback: number): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge and value >= minVal and value <= maxVal then
		return value
	end
	return fallback
end

-- 将法阵“无人擦除时从出现到满阵出怪的实际秒数”折算为内部 0%->100% 满生长时长
function HorrorRules.ComputeRitualFullGrowSeconds(formSeconds: number, initialLitRatio: number): number
	local clampedRatio = math.clamp(initialLitRatio, 0, 0.95)
	return math.max(1, formSeconds / math.max(0.05, 1 - clampedRatio))
end

-- 按人数增量与当天血量天数倍率计算怪物/尸蛋最终最大血量
function HorrorRules.ComputeScaledHpWithDayMultiplier(
	baseHp: number,
	playerCount: number,
	playerScale: number,
	dayMultiplier: number
): number
	local pFactor = 1 + math.max(0, playerCount - 1) * math.max(0, playerScale)
	local dFactor = math.max(0.01, dayMultiplier)
	return math.max(1, math.ceil(baseHp * pFactor * dFactor))
end

-- 按天数解析恐怖事件配置：取 <= 当前天数的最大配置行；低于最小天取第一行；缺表或字段非法逐项回退 GameConfig.Horror 默认值
function HorrorRules.ResolveHorrorDayConfig(
	dayIndex: number,
	dayTable: { [number]: any }?,
	horrorCfg: any
): ResolvedHorrorDayConfig
	local safeDay = math.max(1, math.floor(dayIndex))
	local eggCfg = if horrorCfg and horrorCfg.CorpseEgg then horrorCfg.CorpseEgg else {}
	local ritualCfg = if horrorCfg and horrorCfg.WallRitual then horrorCfg.WallRitual else {}
	local scheduleCfg = if horrorCfg and horrorCfg.Schedule then horrorCfg.Schedule else {}
	local fogCfg = if horrorCfg and horrorCfg.FogHunt then horrorCfg.FogHunt else {}
	local monsterCfg = if horrorCfg and horrorCfg.Monsters then horrorCfg.Monsters else {}

	local defaultInitialLit = PickFiniteRange(ritualCfg.InitialLitRatio, 0, 0.95, 0.30)
	local defaultFullGrow = PickFinitePositive(ritualCfg.FullGrowSeconds, 60)
	local defaultFormSeconds = math.max(1, defaultFullGrow * (1 - defaultInitialLit))
	local defaultDayScale = PickFiniteNonNegative(monsterCfg.DayIndexHpScale, 0.10)
	local defaultHpMult = 1 + math.max(0, safeDay - 1) * defaultDayScale

	local defaultFogWarn = PickFiniteNonNegative(fogCfg.WarnSeconds, 20)
	local defaultFogApproach = math.max(defaultFogWarn, PickFiniteNonNegative(fogCfg.ApproachSeconds, 35))
	local defaultFogChase = math.max(defaultFogApproach, PickFiniteNonNegative(fogCfg.ChaseSeconds, 50))

	local pickedRow: any = nil
	if dayTable then
		local bestLeKey: number? = nil
		local minKey: number? = nil
		for k, row in dayTable do
			if type(k) == "number" and type(row) == "table" then
				if minKey == nil or k < minKey then
					minKey = k
				end
				if k <= safeDay and (bestLeKey == nil or k > bestLeKey) then
					bestLeKey = k
				end
			end
		end
		local chosenKey = if bestLeKey ~= nil then bestLeKey else minKey
		if chosenKey ~= nil then
			pickedRow = dayTable[chosenKey]
		end
	end

	local fromTable = pickedRow ~= nil
	local row = pickedRow or {}

	local fogWarn = PickFiniteNonNegative(row.fogWarnSeconds, defaultFogWarn)
	local fogApproach = PickFiniteNonNegative(row.fogApproachSeconds, defaultFogApproach)
	if fogApproach < fogWarn then
		fogApproach = math.max(fogWarn, defaultFogApproach)
	end
	local fogChase = PickFiniteNonNegative(row.fogChaseSeconds, defaultFogChase)
	if fogChase < fogApproach then
		fogChase = math.max(fogApproach, defaultFogChase)
	end

	local rawLitRatio = row.ritualInitialLitRatio
	local litRatio = if type(rawLitRatio) == "number" and rawLitRatio == rawLitRatio and rawLitRatio >= 0 and rawLitRatio < 1
		then rawLitRatio
		else defaultInitialLit

	return {
		dayIndex = safeDay,
		eggHatchSeconds = PickFinitePositive(row.eggHatchSeconds, PickFinitePositive(eggCfg.HatchDuration, 52)),
		eggHighDangerSeconds = PickFiniteNonNegative(row.eggHighDangerSeconds, PickFiniteNonNegative(eggCfg.HighDangerRemainingSeconds, 15)),
		eggBaseHp = math.max(1, math.floor(PickFinitePositive(row.eggBaseHp, PickFinitePositive(eggCfg.EggBaseHp, 100)))),
		ritualFormSeconds = PickFinitePositive(row.ritualFormSeconds, defaultFormSeconds),
		ritualInitialLitRatio = litRatio,
		monsterBDurationSeconds = PickFinitePositive(row.monsterBDurationSeconds, PickFinitePositive(ritualCfg.MonsterDurationSeconds, 38)),
		maxCrisesPerNight = math.floor(PickFiniteNonNegative(row.maxCrisesPerNight, PickFiniteNonNegative(scheduleCfg.MaxCrisesPerNight, 2))),
		initialNightDelay = PickFiniteNonNegative(row.initialNightDelay, PickFiniteNonNegative(scheduleCfg.InitialNightDelay, 60)),
		cooldownAfterCrisis = PickFiniteNonNegative(row.cooldownAfterCrisis, PickFiniteNonNegative(scheduleCfg.CooldownAfterCrisis, 25)),
		triggerChancePerCheck = PickFiniteRange(row.triggerChancePerCheck, 0, 1, PickFiniteRange(scheduleCfg.TriggerChancePerCheck, 0, 1, 0.35)),
		wallRitualWeight = math.floor(PickFiniteNonNegative(row.wallRitualWeight, PickFiniteNonNegative(scheduleCfg.WallRitualWeight, 50))),
		corpseEggWeight = math.floor(PickFiniteNonNegative(row.corpseEggWeight, PickFiniteNonNegative(scheduleCfg.CorpseEggWeight, 50))),
		fogWarnSeconds = fogWarn,
		fogApproachSeconds = fogApproach,
		fogChaseSeconds = fogChase,
		hpDayMultiplier = PickFinitePositive(row.hpDayMultiplier, defaultHpMult),
		fromTable = fromTable,
	}
end

function HorrorRules.SelectFarthestPointIndex(points: { Vector3 }, referencePos: Vector3): number?
	if #points == 0 then
		return nil
	end
	local bestIdx = 1
	local bestDistSq = -1
	for i, pt in points do
		local dx = pt.X - referencePos.X
		local dz = pt.Z - referencePos.Z
		local distSq = dx * dx + dz * dz
		if distSq > bestDistSq then
			bestDistSq = distSq
			bestIdx = i
		end
	end
	return bestIdx
end

function HorrorRules.SamplePointInBox(
	cf: CFrame,
	size: Vector3,
	inset: number,
	u: number,
	v: number
): Vector3
	local safeInset = math.max(0, inset)
	local halfX = math.max(0, size.X * 0.5 - safeInset)
	local halfZ = math.max(0, size.Z * 0.5 - safeInset)
	local rx = (math.clamp(u, 0, 1) * 2 - 1) * halfX
	local rz = (math.clamp(v, 0, 1) * 2 - 1) * halfZ
	return cf:PointToWorldSpace(Vector3.new(rx, -size.Y * 0.5, rz))
end

function HorrorRules.StepEmptyFloorRetreatTimer(
	currentElapsed: number,
	hasFirstFloorPlayer: boolean,
	dt: number,
	delaySeconds: number
): (number, boolean)
	if hasFirstFloorPlayer then
		return 0, false
	end
	local nextElapsed = math.max(0, currentElapsed) + math.max(0, dt)
	return nextElapsed, nextElapsed >= math.max(0, delaySeconds)
end

return HorrorRules
