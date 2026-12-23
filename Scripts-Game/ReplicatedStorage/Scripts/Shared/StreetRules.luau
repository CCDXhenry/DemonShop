-- 街道个体状态的纯判定，供服务端与离线回归共用
--!strict
local Rules = {}

function Rules.Injury(hp: number, maximum: number, threshold: number): "Down" | "Limping" | "Hurt" | "Healthy"
	if hp <= 0 then
		return "Down"
	end
	if hp >= maximum then
		return "Healthy"
	end
	return if hp / maximum <= threshold then "Limping" else "Hurt"
end

function Rules.Surprised(action: string?, hp: number): boolean
	return hp > 0 and (action == "Sit" or action == "Lean" or action == "Inspect" or action == "Chat")
end

function Rules.Owns(owner: string?, id: string, lease: number?, generation: number?): boolean
	return owner == id and lease ~= nil and lease == generation
end

function Rules.Night(phase: string?): boolean
	return phase == "Night" or phase == "DawnBlocked"
end

function Rules.Available(
	phase: string?,
	protected: boolean?,
	stagger: number?,
	flee: number?,
	panic: number?,
	now: number
): boolean
	return phase == "Strolling" and not protected and math.max(stagger or 0, flee or 0, panic or 0) <= now
end

function Rules.Incident(
	distance: number,
	radius: number,
	near: number,
	outer: number,
	down: boolean,
	visible: boolean,
	budget: number
): string
	if distance <= near then
		return "Panic"
	end
	if distance <= radius then
		return if down and visible and budget > 0 then "Witness" else "Panic"
	end
	return if distance <= outer and visible then "Observe" else "None"
end

function Rules.Mark(seen: { [string]: number }, id: string, epoch: number): boolean
	if seen[id] == epoch then
		return false
	end
	seen[id] = epoch
	return true
end

function Rules.Reciprocal(id: string, partnerBack: string?): boolean
	return partnerBack == id
end

function Rules.PairWalk(enabled: boolean, night: boolean, distance: number, protected: boolean, clear: boolean): boolean
	return enabled and not night and distance <= 8 and not protected and clear
end

function Rules.Fresh(previous: number?, seq: number, start: number, now: number, duration: number): boolean
	return previous ~= nil and seq > previous and start <= now + 0.15 and start + duration > now
end

export type BubbleRect = { left: number, right: number, top: number, bottom: number }

function Rules.BubbleRect(anchorX: number, anchorY: number, width: number, height: number): BubbleRect
	return {
		left = anchorX - width * 0.5,
		right = anchorX + width * 0.5,
		top = anchorY - height,
		bottom = anchorY,
	}
end

function Rules.RectsOverlap(a: BubbleRect, b: BubbleRect, pad: number?): boolean
	local p = pad or 0
	return a.left - p < b.right and a.right + p > b.left and a.top - p < b.bottom and a.bottom + p > b.top
end

function Rules.EstimateBubblePixels(
	studWidth: number,
	studHeight: number,
	distance: number,
	fovDeg: number,
	viewportHeight: number
): (number, number)
	if distance <= 0.1 or viewportHeight <= 0 or fovDeg <= 1 then
		return 0, 0
	end
	local pxPerStud = viewportHeight / (2 * distance * math.tan(math.rad(fovDeg * 0.5)))
	return studWidth * pxPerStud, studHeight * pxPerStud
end

export type GaitSpec = { minSpeed: number, maxSpeed: number, cadence: number }

local GaitSpecs: { [string]: GaitSpec } = {
	WalkSleepy = { minSpeed = 2.8, maxSpeed = 3.2, cadence = 3.0 },
	WalkHandsBack = { minSpeed = 3.0, maxSpeed = 3.5, cadence = 3.25 },
	WalkPocket = { minSpeed = 3.3, maxSpeed = 3.9, cadence = 3.6 },
	WalkCurious = { minSpeed = 3.5, maxSpeed = 4.2, cadence = 3.85 },
	WalkShy = { minSpeed = 3.8, maxSpeed = 4.6, cadence = 4.2 },
	Walk = { minSpeed = 4.2, maxSpeed = 4.8, cadence = 7.0 },
	WalkSocial = { minSpeed = 4.0, maxSpeed = 4.8, cadence = 4.4 },
	WalkConfident = { minSpeed = 4.5, maxSpeed = 5.2, cadence = 4.85 },
	WalkBrisk = { minSpeed = 5.5, maxSpeed = 6.5, cadence = 6.0 },
}

local TemperGaits: { [number]: { string } } = {
	[1] = { "Walk", "WalkPocket", "WalkConfident" },
	[2] = { "WalkShy", "Walk", "WalkSleepy" },
	[3] = { "WalkCurious", "Walk", "WalkPocket" },
	[4] = { "WalkSocial", "WalkConfident", "Walk" },
	[5] = { "WalkBrisk", "WalkConfident", "Walk" },
	[6] = { "WalkHandsBack", "WalkPocket", "WalkSleepy", "Walk" },
}

function Rules.GetGaitSpec(key: string): GaitSpec
	return GaitSpecs[key] or GaitSpecs.Walk
end

function Rules.PickExpressiveness(
	roll01: number,
	naturalWeight: number?,
	expressiveWeight: number?,
	exaggeratedWeight: number?
): "Natural" | "Expressive" | "Exaggerated"
	local nw = math.max(0, naturalWeight or 50)
	local ew = math.max(0, expressiveWeight or 35)
	local xw = math.max(0, exaggeratedWeight or 15)
	local total = nw + ew + xw
	if total <= 0 then
		nw, ew, xw = 50, 35, 15
		total = 100
	end
	if roll01 < nw / total then
		return "Natural"
	elseif roll01 < (nw + ew) / total then
		return "Expressive"
	end
	return "Exaggerated"
end

function Rules.PickTripPurpose(roll01: number): string
	if roll01 < 0.30 then
		return "PassBy"
	elseif roll01 < 0.45 then
		return "Commute"
	elseif roll01 < 0.60 then
		return "Shop"
	elseif roll01 < 0.70 then
		return "BuyFood"
	elseif roll01 < 0.80 then
		return "BuyDrink"
	elseif roll01 < 0.95 then
		return "Leisure"
	end
	return "Social"
end

function Rules.PickGaitForTemper(temper: number, roll01: number, purpose: string?): string
	local r = math.clamp(roll01, 0, 0.9999)
	if purpose == "Commute" and temper ~= 6 and r < 0.65 then
		return "WalkBrisk"
	end
	local pool = TemperGaits[temper] or TemperGaits[1]
	local index = math.clamp(math.floor(r * #pool) + 1, 1, #pool)
	return pool[index]
end

function Rules.GaitSpeed(gaitKey: string, percentile: number): number
	local spec = Rules.GetGaitSpec(gaitKey)
	local t = math.clamp(percentile, 0, 1)
	return spec.minSpeed + (spec.maxSpeed - spec.minSpeed) * t
end

function Rules.ShouldAbandonTrip(now: number, deadline: number?, retries: number, maxRetries: number): boolean
	return (deadline ~= nil and now >= deadline) or retries >= maxRetries
end

function Rules.EvaluateOvertake(
	forwardX: number,
	forwardZ: number,
	deltaX: number,
	deltaZ: number,
	selfSpeed: number,
	otherSpeed: number,
	checkDist: number,
	speedDelta: number
): number
	if selfSpeed - otherSpeed < speedDelta then
		return 0
	end
	local fLen = math.sqrt(forwardX * forwardX + forwardZ * forwardZ)
	if fLen <= 0.001 then
		return 0
	end
	local fx, fz = forwardX / fLen, forwardZ / fLen
	local rx, rz = -fz, fx
	local ahead = deltaX * fx + deltaZ * fz
	if ahead < 1.5 or ahead > checkDist then
		return 0
	end
	local lateral = deltaX * rx + deltaZ * rz
	if math.abs(lateral) >= 2.0 then
		return 0
	end
	return if lateral >= 0 then -1 else 1
end

export type ActorCapability = {
	weapon: number?,
	carryTool: number?,
}

export type PopulationScalingConfig = {
	MinPopulation: number?,
	Population: number,
	DynamicBaseCount: number?,
	PlayerBaseWeight: number?,
	PlayerWeaponStep: number?,
	PlayerCarryStep: number?,
	BruteBaseWeight: number?,
	BruteWeaponStep: number?,
	BruteCarryStep: number?,
}

function Rules.ComputeTargetPopulation(
	players: { ActorCapability },
	unlockedBrutes: { ActorCapability },
	cfg: PopulationScalingConfig
): number
	local maxPop = math.max(1, math.floor(cfg.Population))
	local minPop = math.clamp(math.floor(cfg.MinPopulation or 1), 1, maxPop)
	local total = cfg.DynamicBaseCount or 0
	local pBase = cfg.PlayerBaseWeight or 0
	local pWeapon = cfg.PlayerWeaponStep or 0
	local pCarry = cfg.PlayerCarryStep or 0
	for _, actor in players do
		local w = math.max(1, math.floor(actor.weapon or 1))
		local c = math.max(1, math.floor(actor.carryTool or 1))
		total += pBase + (w - 1) * pWeapon + (c - 1) * pCarry
	end
	local bBase = cfg.BruteBaseWeight or 0
	local bWeapon = cfg.BruteWeaponStep or 0
	local bCarry = cfg.BruteCarryStep or 0
	for _, actor in unlockedBrutes do
		local w = math.max(1, math.floor(actor.weapon or 1))
		local c = math.max(1, math.floor(actor.carryTool or 1))
		total += bBase + (w - 1) * bWeapon + (c - 1) * bCarry
	end
	return math.clamp(math.floor(total + 0.5), minPop, maxPop)
end

export type MemoryKind = "Block" | "WeaponNear" | "CarryNear" | "WitnessHit" | "DirectHit"
export type MemoryEntry = {
	kind: MemoryKind,
	rank: number,
	expiresAt: number,
	blockCount: number?,
	lastBlockAt: number?,
}

local MemoryRanks: { [string]: number } = {
	Block = 1,
	WeaponNear = 2,
	CarryNear = 3,
	WitnessHit = 4,
	DirectHit = 5,
}

function Rules.MemoryRank(kind: string): number
	return MemoryRanks[kind] or 0
end

-- 严格可信攻击来源归属：自动化攻击或缺失来源绝不归责附近玩家。
function Rules.ResolveTrustedAttacker(sourceKind: string?, attackerUserId: number?): number?
	if sourceKind == nil or sourceKind == "" or sourceKind == "Automation" then
		return nil
	end
	if attackerUserId == nil or attackerUserId <= 0 then
		return nil
	end
	return attackerUserId
end

-- 写入按玩家区分的短期记忆：取较晚截止时间，不逐击叠加时长。
function Rules.RecordPlayerMemory(
	memory: { [number]: MemoryEntry },
	userId: number,
	kind: MemoryKind,
	now: number,
	duration: number,
	blockCooldown: number?
): MemoryEntry
	local rank = Rules.MemoryRank(kind)
	local deadline = now + math.max(0, duration)
	local existing = memory[userId]
	if not existing or existing.expiresAt <= now then
		local entry: MemoryEntry = {
			kind = kind,
			rank = rank,
			expiresAt = deadline,
			blockCount = if kind == "Block" then 1 else 0,
			lastBlockAt = if kind == "Block" then now else nil,
		}
		memory[userId] = entry
		return entry
	end
	existing.expiresAt = math.max(existing.expiresAt, deadline)
	if rank >= existing.rank then
		existing.kind = kind
		existing.rank = rank
	end
	if kind == "Block" then
		local cd = blockCooldown or 1.6
		if not existing.lastBlockAt or now >= existing.lastBlockAt + cd then
			existing.blockCount = (existing.blockCount or 0) + 1
			existing.lastBlockAt = now
		end
	end
	return existing
end

function Rules.PrunePlayerMemory(memory: { [number]: MemoryEntry }?, now: number): ()
	if not memory then
		return
	end
	for userId, entry in memory do
		if entry.expiresAt <= now then
			memory[userId] = nil
		end
	end
end

function Rules.ClearPlayerMemory(memory: { [number]: MemoryEntry }?, userId: number): ()
	if memory then
		memory[userId] = nil
	end
end

function Rules.SelectActiveMemory(
	memory: { [number]: MemoryEntry }?,
	now: number,
	visibleUserIds: { [number]: boolean }?
): (number?, MemoryEntry?)
	if not memory then
		return nil, nil
	end
	local bestUserId: number? = nil
	local bestEntry: MemoryEntry? = nil
	for userId, entry in memory do
		if entry.expiresAt <= now then
			continue
		end
		if visibleUserIds and not visibleUserIds[userId] then
			continue
		end
		if
			not bestEntry
			or entry.rank > bestEntry.rank
			or (entry.rank == bestEntry.rank and entry.expiresAt > bestEntry.expiresAt)
		then
			bestUserId = userId
			bestEntry = entry
		end
	end
	return bestUserId, bestEntry
end

function Rules.BlockReaction(blockCount: number): "Yield" | "Shrug" | "Reroute"
	if blockCount <= 1 then
		return "Yield"
	elseif blockCount == 2 then
		return "Shrug"
	end
	return "Reroute"
end

function Rules.MemoryPosture(kind: string?): "None" | "Yield" | "Wary" | "Shy"
	if kind == "DirectHit" or kind == "WitnessHit" then
		return "Shy"
	elseif kind == "WeaponNear" or kind == "CarryNear" then
		return "Wary"
	elseif kind == "Block" then
		return "Yield"
	end
	return "None"
end

function Rules.EvaluateYieldSide(forwardX: number, forwardZ: number, deltaX: number, deltaZ: number): number
	local fLen = math.sqrt(forwardX * forwardX + forwardZ * forwardZ)
	if fLen <= 0.001 then
		return 1
	end
	local fx, fz = forwardX / fLen, forwardZ / fLen
	local rx, rz = -fz, fx
	local lateral = deltaX * rx + deltaZ * rz
	return if lateral >= 0 then -1 else 1
end

export type MicroEventDef = {
	kind: string,
	category: "Pair" | "Event",
	participants: number,
	minDuration: number,
	maxDuration: number,
	nightAllowed: boolean,
	requiresPoiKind: string?,
	requiresCarryNear: boolean?,
	requiresHeadOn: boolean?,
	seatPreserving: boolean?,
	leadVariant: string,
	replyVariant: string?,
	leadTrack: string?,
	replyTrack: string?,
	leadBubble: string?,
	replyBubble: string?,
	replyDelay: number?,
	phase2Variant: string?,
	phase2At: number?,
	phase2Bubble: string?,
}

local MicroEventDefs: { [string]: MicroEventDef } = {
	HighFive = {
		kind = "HighFive",
		category = "Pair",
		participants = 2,
		minDuration = 2.2,
		maxDuration = 3.0,
		nightAllowed = false,
		leadVariant = "HighFive",
		replyVariant = "HighFive",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "HighFive",
		replyBubble = "Greet",
		replyDelay = 0.8,
	},
	Handshake = {
		kind = "Handshake",
		category = "Pair",
		participants = 2,
		minDuration = 2.5,
		maxDuration = 3.6,
		nightAllowed = false,
		leadVariant = "Handshake",
		replyVariant = "Handshake",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "Handshake",
		replyBubble = "ChatReply",
		replyDelay = 1.0,
	},
	GiveDirections = {
		kind = "GiveDirections",
		category = "Pair",
		participants = 2,
		minDuration = 3.0,
		maxDuration = 4.6,
		nightAllowed = false,
		leadVariant = "GiveDirections",
		replyVariant = "SharedObserve",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "Directions",
		replyBubble = "Greet",
		replyDelay = 1.2,
	},
	Apologize = {
		kind = "Apologize",
		category = "Pair",
		participants = 2,
		minDuration = 2.2,
		maxDuration = 3.2,
		nightAllowed = true,
		leadVariant = "Apologize",
		replyVariant = "WaitCompanion",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "Apologize",
		replyBubble = "ChatReply",
		replyDelay = 0.9,
	},
	SharedObserve = {
		kind = "SharedObserve",
		category = "Pair",
		participants = 2,
		minDuration = 3.0,
		maxDuration = 4.5,
		nightAllowed = true,
		leadVariant = "SharedObserve",
		replyVariant = "SharedObserve",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "SharedLook",
		replyDelay = 0.9,
	},
	BenchChat = {
		kind = "BenchChat",
		category = "Pair",
		participants = 2,
		minDuration = 3.6,
		maxDuration = 5.6,
		nightAllowed = false,
		requiresPoiKind = "Sit",
		seatPreserving = true,
		leadVariant = "BenchChat",
		replyVariant = "BenchChat",
		leadTrack = "SitBench",
		replyTrack = "SitBench",
		leadBubble = "Chat",
		replyBubble = "ChatReply",
		replyDelay = 1.3,
	},
	WaitCompanion = {
		kind = "WaitCompanion",
		category = "Pair",
		participants = 2,
		minDuration = 2.5,
		maxDuration = 4.0,
		nightAllowed = false,
		leadVariant = "WaitCompanion",
		replyVariant = "SocialWave",
		leadTrack = "",
		replyTrack = "SocialWave",
		leadBubble = "WaitPeer",
		replyBubble = "Greet",
		replyDelay = 0.9,
	},
	NearBumpApology = {
		kind = "NearBumpApology",
		category = "Event",
		participants = 2,
		minDuration = 2.4,
		maxDuration = 3.6,
		nightAllowed = true,
		requiresHeadOn = true,
		leadVariant = "NearBumpApology",
		replyVariant = "NearBumpApology",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "ExcuseMe",
		replyBubble = "Apologize",
		replyDelay = 0.7,
		phase2Variant = "Apologize",
		phase2At = 0.9,
		phase2Bubble = "Apologize",
	},
	VendingTap = {
		kind = "VendingTap",
		category = "Event",
		participants = 1,
		minDuration = 3.0,
		maxDuration = 4.8,
		nightAllowed = true,
		requiresPoiKind = "InteractProp",
		seatPreserving = true,
		leadVariant = "InteractVending",
		leadTrack = "InteractVending",
		phase2Variant = "VendingTap",
		phase2At = 1.2,
		phase2Bubble = "VendingTap",
	},
	BenchDozeWake = {
		kind = "BenchDozeWake",
		category = "Event",
		participants = 1,
		minDuration = 3.2,
		maxDuration = 4.8,
		nightAllowed = false,
		requiresPoiKind = "Sit",
		seatPreserving = true,
		leadVariant = "BenchDozeWake",
		leadTrack = "SitBench",
		phase2Variant = "BenchDozeWake",
		phase2At = 1.8,
		phase2Bubble = "DozeWake",
	},
	SharedWitnessCarry = {
		kind = "SharedWitnessCarry",
		category = "Event",
		participants = 2,
		minDuration = 2.5,
		maxDuration = 4.0,
		nightAllowed = true,
		requiresCarryNear = true,
		leadVariant = "SharedWitnessCarry",
		replyVariant = "SharedObserve",
		leadTrack = "",
		replyTrack = "",
		leadBubble = "SharedLook",
		replyBubble = "WitnessCarry",
		replyDelay = 0.65,
	},
}

local StandingPairOrder = { "HighFive", "Handshake", "GiveDirections", "Apologize", "SharedObserve", "WaitCompanion" }

function Rules.GetMicroEventDefs(): { [string]: MicroEventDef }
	return MicroEventDefs
end

function Rules.GetMicroEventDef(kind: string): MicroEventDef?
	return MicroEventDefs[kind]
end

function Rules.GetStandingPairKinds(night: boolean): { string }
	local out: { string } = {}
	for _, kind in StandingPairOrder do
		local def = MicroEventDefs[kind]
		if def and (not night or def.nightAllowed) then
			table.insert(out, kind)
		end
	end
	return out
end

function Rules.ClampEventDuration(value: number, minBound: number?, maxBound: number?): number
	local lo = math.max(2.0, minBound or 2.0)
	local hi = math.min(6.0, math.max(lo, maxBound or 6.0))
	return math.clamp(value, lo, hi)
end

function Rules.IsSameSeatGroup(poiA: string?, poiB: string?): boolean
	if not poiA or not poiB or poiA == poiB then
		return false
	end
	local groupA = poiA:match("^(.+)/")
	local groupB = poiB:match("^(.+)/")
	return groupA ~= nil and groupA == groupB
end

function Rules.ComputeBudgetUsage(active: number, used: number, add: number): (boolean, number, number)
	local limit = math.floor(math.max(0, active) / 3)
	return used + add <= limit, used + add, limit
end

function Rules.CanStartMicroEvent(
	activeEvents: number,
	maxActive: number,
	globalCooldownUntil: number,
	kindCooldownUntil: number,
	personalCooldownUntil: number,
	roomAvailable: boolean,
	night: boolean,
	nightAllowed: boolean,
	now: number
): boolean
	if activeEvents >= math.max(1, maxActive) then
		return false
	end
	if night and not nightAllowed then
		return false
	end
	if not roomAvailable then
		return false
	end
	return now >= globalCooldownUntil and now >= kindCooldownUntil and now >= personalCooldownUntil
end

function Rules.TokenMatches(
	currentEventId: number?,
	currentGen: number?,
	expectedEventId: number?,
	expectedGen: number?
): boolean
	if expectedEventId ~= nil and currentEventId ~= expectedEventId then
		return false
	end
	if expectedGen ~= nil and currentGen ~= expectedGen then
		return false
	end
	return true
end

return Rules
