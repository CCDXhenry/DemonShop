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

return Rules
