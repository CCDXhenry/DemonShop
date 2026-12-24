-- 街道白膜群体调度：外部复用 Core/RVO 避让、密度感知选点、橱窗驻足锁与受惊扩散
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local Types = require(ReplicatedStorage.Scripts.Shared.GameTypes)
local RVO = require(ReplicatedStorage.Core.Scripts.Shared.RVO)
local Scene = require(script.Parent.Scene)

local StreetCrowd = {}
local Rules = require(ReplicatedStorage.Scripts.Shared.StreetRules)
local Life = require(script.Parent.StreetLife)
StreetCrowd.__index = StreetCrowd

export type DynamicObstacle = {
	id: string,
	position: Vector3,
	velocity: Vector3,
	radius: number,
	locked: boolean,
}

export type AgentGoal = {
	position: Vector3,
	velocity: Vector3,
	target: Vector3,
	desiredSpeed: number,
	maxSpeed: number,
	priority: number,
	elevation: number,
	moving: boolean,
}

export type RouteCheck = (Vector3, Vector3) -> Vector3?
export type PointSampler = (Random) -> Vector3
export type BoundaryPushFn = (Vector3, number?) -> Vector3

export type ActiveMicroEvent = {
	id: number,
	kind: string,
	phase: "Reserved" | "Handoff" | "Active" | "Ending",
	participants: { Types.Item },
	gens: { [string]: number },
	startedAt: number,
	endsAt: number,
	handoffDeadline: number,
	prevGlobalCooldown: number,
	prevKindCooldown: number,
	prevPersonalCooldowns: { [string]: number },
	seatPreserving: boolean,
	carryPlayerId: number?,
	stepAt: number?,
	step: number,
}

export type Crowd = typeof(setmetatable(
	{} :: {
		sim: RVO.RVOSimulator,
		npcAgents: { [string]: RVO.AgentObject },
		proxyAgents: { [string]: RVO.AgentObject },
		poiOccupant: { [string]: string },
		itemPoi: { [string]: string },
		poiCooldownUntil: { [string]: number },
		overtakeCheckAt: { [string]: number },
		seen: {[string]:{[string]:number}},
		met: {[string]:{[string]:boolean}},
		nextSocial: number,
		eventSeq: number,
		activeEvent: ActiveMicroEvent?,
		globalEventCooldownUntil: number,
		kindCooldownUntil: { [string]: number },
		lastItems: { [string]: Types.Item }?,
		random: Random,
	},
	StreetCrowd
))

local RootStandingOffset = 3.0
local AgentVerticalHeight = 6.0
local PoiCrowdCheckRadius = 4.5
local OvertakeCheckInterval = 0.5
local FleeAngles = { 0, 35, -35, 70, -70, 110, -110, 150, -150, 180 }
local FleeDistances = { 16, 10, 5, 2.5 }

local function Flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function FlatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function IsActiveStreetWalker(item: Types.Item): boolean
	return item.kind == "Body"
		and item.location == "Street"
		and item.hits < Config.Npc.Street.StunHits
		and item.tunnelProtected ~= true
		and item.streetPhase ~= "Entering"
		and item.model.Parent ~= nil
end

local function IsStreetDownedBody(item: Types.Item): boolean
	return item.kind == "Body" and item.location == "Street" and item.hits >= Config.Npc.Street.StunHits and item.model.Parent ~= nil
end

function StreetCrowd.new(rvoOverride: any?): Crowd
	local rvo = rvoOverride or RVO
	local defaults: RVO.AgentDefaults = {
		radius = Config.Npc.Rvo.Radius,
		height = AgentVerticalHeight,
		agentTimeHorizon = Config.Npc.Rvo.TimeHorizon,
		obstacleTimeHorizon = Config.Npc.Rvo.TimeHorizon,
		maxNeighbours = Config.Npc.Rvo.MaxNeighbours,
		maxSpeed = math.max(Config.Npc.Movement.FleeSpeed, Config.Npc.Rvo.PanicSpeed),
		priority = 0.5,
		layer = rvo.RVOLayerDefaultAgent,
		collidesWith = rvo.RVOLayerAll,
	}
	local sim = rvo.RVOSimulator.new(Config.Npc.Rvo.SymmetryBias, rvo.MovementPlaneXZ, defaults)
	sim:SetTimeStep(Config.Npc.Rvo.CrowdStepInterval)
	return setmetatable({
		sim = sim,
		npcAgents = {},
		proxyAgents = {},
		poiOccupant = {},
		itemPoi = {},
		poiCooldownUntil = {},
		overtakeCheckAt = {},
		seen={},met={},nextSocial=0,
		eventSeq = 0,
		activeEvent = nil,
		globalEventCooldownUntil = 0,
		kindCooldownUntil = {},
		lastItems = nil,
		random = Random.new(),
	}, StreetCrowd)
end

function StreetCrowd.Reset(self: Crowd): ()
	if self.activeEvent then
		self:ReleaseMicroEvent(nil, self.lastItems, self.activeEvent.id, nil, nil, false)
	end
	self.sim:ClearAgents()
	table.clear(self.npcAgents)
	table.clear(self.proxyAgents)
	table.clear(self.poiOccupant)
	table.clear(self.itemPoi)
	table.clear(self.poiCooldownUntil)
	table.clear(self.overtakeCheckAt)
	table.clear(self.seen)
	table.clear(self.met)
	table.clear(self.kindCooldownUntil)
	self.nextSocial=0
	self.eventSeq = 0
	self.activeEvent = nil
	self.globalEventCooldownUntil = 0
	self.lastItems = nil
end

function StreetCrowd.ReleasePoi(self: Crowd, itemId: string, now: number?, applyCooldown: boolean?): ()
	local poiId = self.itemPoi[itemId]
	if not poiId then
		return
	end
	self.itemPoi[itemId] = nil
	if self.poiOccupant[poiId] == itemId then
		self.poiOccupant[poiId] = nil
	end
	if applyCooldown and now then
		self.poiCooldownUntil[poiId] = now + Config.Npc.Rvo.PoiCooldownSeconds
	end
end

function StreetCrowd.RemoveAgent(self: Crowd, itemId: string, now: number?, applyCooldown: boolean?): ()
	self:ReleasePoi(itemId, now, applyCooldown)
	self.overtakeCheckAt[itemId] = nil
	local agent = self.npcAgents[itemId]
	if agent then
		self.npcAgents[itemId] = nil
		if agent.simulator == self.sim then
			self.sim:RemoveAgent(agent)
		end
	end
end

function StreetCrowd.Free(position: Vector3, id: string, items: {[string]: Types.Item}, key: string): boolean
	for _,p in game:GetService("Players"):GetPlayers() do
		local root = p.Character and p.Character.PrimaryPart
		if root and FlatDist(root.Position,position)<PoiCrowdCheckRadius then return false end
	end
	for oid,o in items do
		if oid==id or o.location~="Street" then continue end
		local root=o.model.PrimaryPart
		if not root then continue end
		local d=FlatDist(root.Position,position)
		local group=key:match("^(.+)/")
		if group and o.poiId and o.poiId~=key and o.poiId:match("^(.+)/")==group and d>=2*Config.Npc.Rvo.Radius then continue end
		if d<PoiCrowdCheckRadius then return false end
	end
	return true
end

function StreetCrowd.ReservePoi(
	self: Crowd,
	itemId: string,
	position: Vector3,
	lastPoiId: string?,
	points: { Scene.InterestPoint },
	items: { [string]: Types.Item },
	now: number,
	random: Random,
	routeCheck: RouteCheck
): Scene.InterestPoint?
	if #points == 0 or Life.Night() then
		return nil
	end
	self:ReleasePoi(itemId, now, false)
	local candidates: { { poi: Scene.InterestPoint, weight: number } } = {}
	local totalWeight = 0
	for _, poi in points do
		if Life.Night() and poi.night==false then continue end
		if poi.kind=="Sit" then
			local track=Life.Track(items[itemId],"SitBench")
			if not track or track.Length<=0 then continue end
		end
		local occupant = self.poiOccupant[poi.id]
		if occupant and occupant ~= itemId then
			continue
		end
		if poi.id == lastPoiId then
			continue
		end
		local cooldown = self.poiCooldownUntil[poi.id]
		if cooldown and now < cooldown then
			continue
		end
		local dist = FlatDist(position, poi.position)
		if dist < 2 or dist > 65 then
			continue
		end
		if not StreetCrowd.Free(poi.position,itemId,items,poi.id) then continue end
		if not routeCheck(position, poi.position) then
			continue
		end
		local distScore = 1 / (1 + math.abs(dist - 22) * 0.06)
		local actor = items[itemId]
		if actor and actor.tripPurpose then
			local purpose = actor.tripPurpose
			local kind = poi.kind or "Inspect"
			local lowerId = string.lower(poi.id)
			if purpose == "BuyDrink" and kind == "InteractProp" then
				distScore *= 2.8
			elseif purpose == "BuyFood" and (string.find(lowerId, "bak", 1, true) ~= nil or string.find(lowerId, "food", 1, true) ~= nil or kind == "Inspect") then
				distScore *= 2.2
			elseif purpose == "Leisure" and (kind == "Sit" or kind == "Lean") then
				distScore *= 2.4
			elseif purpose == "Shop" and kind == "Inspect" then
				distScore *= 2.0
			end
		end
		if actor and actor.visitedPois and table.find(actor.visitedPois, poi.id) then
			distScore *= 0.2
		end
		totalWeight += distScore
		table.insert(candidates, { poi = poi, weight = distScore })
	end
	if #candidates == 0 then
		return nil
	end
	local pick = random:NextNumber(0, totalWeight)
	local chosen = candidates[#candidates].poi
	for _, candidate in candidates do
		pick -= candidate.weight
		if pick <= 0 then
			chosen = candidate.poi
			break
		end
	end
	self.poiOccupant[chosen.id] = itemId
	self.itemPoi[itemId] = chosen.id
	return chosen
end

local function NearestSpacing(candidate: Vector3, selfId: string, items: { [string]: Types.Item }): number
	local minDist = math.huge
	for otherId, other in items do
		if otherId == selfId or not IsActiveStreetWalker(other) then
			continue
		end
		local root = other.model.PrimaryPart
		if root then
			local d = FlatDist(candidate, root.Position)
			if d < minDist then
				minDist = d
			end
		end
		if other.walkTarget then
			local td = FlatDist(candidate, other.walkTarget)
			if td < minDist then
				minDist = td
			end
		end
	end
	return minDist
end

function StreetCrowd.TryOvertakeTarget(
	self: Crowd,
	itemId: string,
	position: Vector3,
	items: { [string]: Types.Item },
	routeCheck: RouteCheck,
	now: number
): Vector3?
	local tripCfg = Config.Npc.Trip
	if not tripCfg or not tripCfg.Enabled then
		return nil
	end
	if (self.overtakeCheckAt[itemId] or 0) > now then
		return nil
	end
	self.overtakeCheckAt[itemId] = now + OvertakeCheckInterval

	local actor = items[itemId]
	if not actor or not actor.walkTarget then
		return nil
	end
	local root = actor.model.PrimaryPart
	local selfVel = if root then Flat(root.AssemblyLinearVelocity) else Vector3.zero
	local toGoal = Flat(actor.walkTarget - position)
	local forward = if selfVel.Magnitude > 0.3 then selfVel.Unit elseif toGoal.Magnitude > 0.3 then toGoal.Unit else nil
	if not forward then
		return nil
	end
	local selfSpeed = Rules.GaitSpeed(actor.gait or "Walk", actor.gaitPercentile or 0.5)
	local chosenSide = if actor.passUntil and now < actor.passUntil then (actor.passSide or 0) else 0
	for otherId, other in items do
		if otherId == itemId or not IsActiveStreetWalker(other) then
			continue
		end
		local oRoot = other.model.PrimaryPart
		if not oRoot then
			continue
		end
		local delta = Flat(oRoot.Position - position)
		local otherSpeed = Flat(oRoot.AssemblyLinearVelocity).Magnitude
		local side = Rules.EvaluateOvertake(
			forward.X,
			forward.Z,
			delta.X,
			delta.Z,
			selfSpeed,
			otherSpeed,
			tripCfg.OvertakeCheckDistance,
			tripCfg.OvertakeSpeedDelta
		)
		if side ~= 0 then
			local useSide = if chosenSide ~= 0 then chosenSide else side
			local right = Vector3.new(-forward.Z, 0, forward.X)
			local aheadDist = math.min(toGoal.Magnitude, tripCfg.OvertakeCheckDistance + 2.5)
			local candidate = position + forward * aheadDist + right * (useSide * tripCfg.OvertakeLateralOffset) - Vector3.yAxis * 3.2
			local routed = routeCheck(position, candidate)
			if routed and StreetCrowd.Free(routed, itemId, items, "") then
				actor.passSide = useSide
				actor.passUntil = now + tripCfg.YieldSideHoldSeconds
				return routed
			end
			break
		end
	end
	return nil
end

function StreetCrowd.ChooseStrollTarget(
	self: Crowd,
	itemId: string,
	position: Vector3,
	items: { [string]: Types.Item },
	random: Random,
	samplePoint: PointSampler,
	routeCheck: RouteCheck,
	now: number?
): Vector3?
	local actor = items[itemId]
	local temper = if actor then actor.temper else nil
	local _ = now

	local bestTarget: Vector3? = nil
	local bestScore = -math.huge
	local candidateCount = Config.Npc.Rvo.TargetCandidateCount
	local minSpacing = Config.Npc.Rvo.TargetMinSpacing
	local minTravel = Config.Npc.Rvo.StrollMinDistance
	for _ = 1, candidateCount do
		local raw = samplePoint(random)
		local dest = routeCheck(position, raw)
		if not dest then
			continue
		end
		local travel = FlatDist(position, dest)
		if travel <= 1.5 then
			continue
		end
		local spacing = NearestSpacing(dest, itemId, items)
		local score = if spacing < minSpacing
			then -40 + spacing * 3
			else math.min(spacing, 18) * 1.4
		if travel < minTravel then
			score -= (minTravel - travel) * 0.8
		end
		if temper == 2 then
			score += math.min(spacing, 22) * 0.65
		elseif temper == 4 then
			score -= math.abs(spacing - 10) * 0.35
		elseif temper == 5 then
			score += travel * 0.25
		elseif temper == 6 then
			score -= travel * 0.15
		end
		score += random:NextNumber(0, 4)
		if score > bestScore then
			bestScore = score
			bestTarget = dest
		end
	end
	return bestTarget
end

function StreetCrowd.ChooseFleeTarget(
	self: Crowd,
	itemId: string,
	position: Vector3,
	heading: Vector3,
	items: { [string]: Types.Item },
	random: Random,
	routeCheck: RouteCheck
): (Vector3?, Vector3)
	local baseHeading = if Flat(heading).Magnitude > 0.01 then Flat(heading).Unit else Vector3.xAxis
	local bestTarget: Vector3? = nil
	local bestDir = baseHeading
	local bestScore = -math.huge
	local foundPreferred = false
	for _, degrees in FleeAngles do
		local dir = CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(baseHeading)
		for _, dist in FleeDistances do
			local desired = position + dir * dist - Vector3.yAxis * 3.2
			local target = routeCheck(position, desired)
			if target then
				local spacing = NearestSpacing(target, itemId, items)
				local score = dist * 0.9 - math.abs(degrees) * 0.14
				if spacing < Config.Npc.Rvo.Radius * 2.2 then
					score -= 10
				else
					score += math.min(spacing, 12) * 0.45
				end
				score += random:NextNumber(0, 1.2)
				if score > bestScore then
					bestScore = score
					bestTarget = target
					bestDir = dir
				end
				if degrees == 0 and dist >= 8 and spacing >= Config.Npc.Rvo.Radius * 2.2 then
					foundPreferred = true
					break
				end
			end
		end
		if foundPreferred then
			break
		end
	end
	return bestTarget, bestDir
end

function StreetCrowd.NotifyIncident(
	self: Crowd,
	incidentPos: Vector3,
	victimId: string,
	items: { [string]: Types.Item }?,
	now: number,
	random: Random?,
	down: boolean?,
	attackerUserId: number?
): ()
	local pool: { [string]: Types.Item }? = items or self.lastItems
	if not pool then
		return
	end
	local itemsMap = pool :: { [string]: Types.Item }
	local rng = random or self.random
	local radius = Config.Npc.Rvo.PanicRadius * (if Life.Night() then Config.Npc.NightMood.PanicRadiusScale else 1)
	local cfg=Config.Npc.Reaction
	local memCfg = Config.Npc.Memory
	local memEnabled = memCfg ~= nil and memCfg.Enabled == true
	local trustedAttacker = if attackerUserId and attackerUserId > 0 then attackerUserId else nil
	local slots,speakers=2,Config.Npc.Speech.IncidentMaxSpeakers
	local victim=itemsMap[victimId]
	local target=victim and victim.model.PrimaryPart
	local victimPos = Flat(incidentPos)
	local index = 0
	for id, other in itemsMap do
		if id == victimId or not IsActiveStreetWalker(other) or other.tunnelProtected == true or other.streetPhase == "Entering" then
			continue
		end
		if other.staggerEnds and now < other.staggerEnds then
			continue
		end
		if other.fleeUntil and now < other.fleeUntil then
			continue
		end
		local root = other.model.PrimaryPart
		if not root then
			continue
		end
		local offset = Flat(root.Position) - victimPos
		local dist = offset.Magnitude
		if dist>cfg.ObserveRadius then continue end
		local facingVictim = dist > 0.001 and root.CFrame.LookVector:Dot(-offset.Unit) > 0
		local losVictim = target ~= nil and facingVictim and Life.Visible(root, target)
		local visible = target~=nil and dist>cfg.ImmediatePanicDistance and (down==true or dist>radius) and losVictim
		local decision=Rules.Incident(dist,radius,cfg.ImmediatePanicDistance,cfg.ObserveRadius,down==true,visible,slots)
		if decision=="None" then continue end
		-- 仅在旁观者能看见且攻击来源可信时记录 WitnessHit；自动化/缺失来源绝不归责玩家。
		if memEnabled and trustedAttacker and (losVictim or visible) then
			local dur = rng:NextNumber(memCfg.WitnessHitMinSeconds, memCfg.WitnessHitMaxSeconds)
			Life.RememberPlayer(other, trustedAttacker, "WitnessHit", now, dur)
		end
		if down and victim then
			local seen=self.seen[victimId] or {}
			self.seen[victimId]=seen
			Rules.Mark(seen,id,victim.downEpoch or 0)
		end
		if decision=="Observe" then
			if not other.poiId and not other.pair and not other.microEventId and not other.waveUntil and not other.behavior and not other.panicUntil and not other.witnessId and other.streetPhase=="Strolling" then
				other.witnessId=victimId
				other.reactAt=now+rng:NextNumber(0.3,0.7)
				other.witnessUntil=now+1.5
				other.alertUntil=math.max(other.alertUntil or 0,now+6)
			end
			continue
		end
		local fresh=(other.dangerUntil or 0)<=now
		other.dangerUntil=now+2
		if decision=="Witness" and fresh and not other.panicUntil and other.streetPhase=="Strolling" then
			slots-=1
			if other.microEventId then
				self:ReleaseMicroEvent(other, itemsMap, other.microEventId, other.microEventGen, now, other.microEventPhase == "Active")
			end
			self:ReleasePoi(id,now,false)
			Life.Clear(other)
			other.poiId,other.walkTarget=nil,nil
			other.witnessId=victimId
			other.reactAt=now+rng:NextNumber(0.1,0.35)
			other.witnessUntil=now+0.72
			other.reaction="Witness"
			other.alertUntil=math.max(other.alertUntil or 0,now+7)
			other.panicHeading=offset.Unit
			other.panicUntil=now+0.72+rng:NextNumber(Config.Npc.Rvo.PanicDurationMin,Config.Npc.Rvo.PanicDurationMax)
			if speakers>0 then Life.Say(other,"Witness",now,true) speakers-=1 end
			continue
		end
		if dist <= radius then
			if dist<0.001 then offset=Vector3.xAxis end
			index += 1
			if other.microEventId then
				self:ReleaseMicroEvent(other, itemsMap, other.microEventId, other.microEventGen, now, other.microEventPhase == "Active")
			end
			self:ReleasePoi(id, now, false)
			Life.Clear(other)
			other.reaction = "Panic"
			other.threatId = "Item:"..victimId
			other.reactAt = now + (if dist <= cfg.ImmediatePanicDistance then rng:NextNumber(0,0.12) else rng:NextNumber(0.1,0.35))
			other.alertUntil = math.max(other.alertUntil or 0,now+7)
			other.poiId = nil
			other.poiLookDir = nil
			other.walkTarget = nil
			other.stuckAnchor = nil
			other.stuckSince = nil
			local spreadSign = if index % 2 == 0 then 1 else -1
			local spreadDeg = spreadSign * rng:NextNumber(8, 28)
			local away = CFrame.Angles(0, math.rad(spreadDeg), 0):VectorToWorldSpace(offset.Unit)
			other.panicHeading = away
			other.panicUntil = now + rng:NextNumber(Config.Npc.Rvo.PanicDurationMin, Config.Npc.Rvo.PanicDurationMax)
			other.nextWalk = now
		end
	end
end

local function eligible(i:Types.Item,now:number):boolean
	return IsActiveStreetWalker(i) and Rules.Available(i.streetPhase,i.tunnelProtected,i.staggerEnds,i.fleeUntil,i.panicUntil,now)
		and not i.poiId and not i.pair and not i.microEventId and not i.behavior and not i.witnessId and not i.waveUntil and (i.alertUntil or 0)<=now
		and i.motionState=="Walking"
end

local function eligibleSeated(i: Types.Item, now: number, requiredPoiKind: string): boolean
	return IsActiveStreetWalker(i)
		and Rules.Available(i.streetPhase, i.tunnelProtected, i.staggerEnds, i.fleeUntil, i.panicUntil, now)
		and i.poiId ~= nil
		and i.poiKind == requiredPoiKind
		and (requiredPoiKind ~= "Sit" or i.alignFrom ~= nil)
		and not i.exitAt
		and not i.pair
		and not i.microEventId
		and not i.witnessId
		and (i.alertUntil or 0) <= now
		and i.motionState == "LookAround"
end

local function EventParticipantValid(self: Crowd, p: Types.Item, ev: ActiveMicroEvent, items: { [string]: Types.Item }?, now: number, checkNight: boolean, def: Rules.MicroEventDef?): boolean
	if items and items[p.id] ~= p then
		return false
	end
	if not IsActiveStreetWalker(p) then
		return false
	end
	if not Rules.Available(p.streetPhase, p.tunnelProtected, p.staggerEnds, p.fleeUntil, p.panicUntil, now) then
		return false
	end
	if p.microEventId ~= ev.id or p.microEventGen ~= ev.gens[p.id] then
		return false
	end
	if ev.seatPreserving then
		if not p.poiId or not Rules.Owns(self.poiOccupant[p.poiId], p.id, p.poiGeneration, p.generation) then
			return false
		end
		if def and def.requiresPoiKind == "Sit" and (not p.alignFrom or p.exitAt ~= nil) then
			return false
		end
	end
	if checkNight and def and Life.Night() and not def.nightAllowed then
		return false
	end
	return true
end

function StreetCrowd.ReleaseMicroEvent(
	self: Crowd,
	item: Types.Item?,
	_items: { [string]: Types.Item }?,
	expectedEventId: number?,
	expectedGen: number?,
	now: number?,
	applyCooldown: boolean?
): boolean
	local ev = self.activeEvent
	if not ev then
		return false
	end
	if expectedEventId ~= nil and ev.id ~= expectedEventId then
		return false
	end
	if item ~= nil and expectedGen ~= nil then
		if ev.gens[item.id] ~= expectedGen then
			return false
		end
	elseif item ~= nil and expectedEventId == nil and item.microEventId ~= ev.id then
		return false
	end
	local eventCfg = Config.Npc.MicroEvents
	local stamp = now or ev.startedAt
	local globalCd = 0
	local kindCd = 0
	if applyCooldown and eventCfg then
		globalCd = stamp + self.random:NextNumber(eventCfg.GlobalCooldownMin, eventCfg.GlobalCooldownMax)
		kindCd = stamp + self.random:NextNumber(eventCfg.KindCooldownMin, eventCfg.KindCooldownMax)
	end
	self.activeEvent = nil
	for _, p in ev.participants do
		if p.microEventId == ev.id and p.microEventGen == ev.gens[p.id] then
			if applyCooldown and eventCfg then
				p.microEventCooldownUntil = stamp + self.random:NextNumber(eventCfg.PersonalCooldownMin, eventCfg.PersonalCooldownMax)
			else
				local prevCd = ev.prevPersonalCooldowns[p.id] or 0
				p.microEventCooldownUntil = if prevCd > 0 then prevCd else nil
				if eventCfg and eventCfg.RetryBackoffSeconds and eventCfg.RetryBackoffSeconds > 0 then
					p.socialAt = math.max(p.socialAt or 0, stamp + eventCfg.RetryBackoffSeconds)
				end
			end
			Life.ClearEventOnly(p)
			if not ev.seatPreserving then
				p.walkTarget = nil
				p.nextWalk = 0
			end
		end
	end
	if applyCooldown and eventCfg then
		self.globalEventCooldownUntil = globalCd
		self.kindCooldownUntil[ev.kind] = kindCd
	else
		self.globalEventCooldownUntil = ev.prevGlobalCooldown
		if ev.prevKindCooldown > 0 then
			self.kindCooldownUntil[ev.kind] = ev.prevKindCooldown
		else
			self.kindCooldownUntil[ev.kind] = nil
		end
	end
	return true
end

function StreetCrowd.BeginMicroEventActive(
	self: Crowd,
	eventId: number,
	now: number,
	random: Random?
): boolean
	local ev = self.activeEvent
	if not ev or ev.id ~= eventId then
		return false
	end
	local def = Rules.GetMicroEventDef(ev.kind)
	if not def then
		self:ReleaseMicroEvent(nil, self.lastItems, eventId, nil, now, false)
		return false
	end
	local eventCfg = Config.Npc.MicroEvents
	local rng = random or self.random
	local minD = math.max(def.minDuration, if eventCfg then eventCfg.MinDurationSeconds else 2.0)
	local maxD = math.min(def.maxDuration, if eventCfg then eventCfg.MaxDurationSeconds else 6.0)
	local duration = Rules.ClampEventDuration(rng:NextNumber(minD, math.max(minD, maxD)), minD, maxD)
	ev.phase = "Active"
	ev.startedAt = now
	ev.endsAt = now + duration
	ev.step = 0
	ev.stepAt = if def.phase2At then now + def.phase2At elseif def.replyDelay then now + def.replyDelay else nil
	local keepTrack = ev.seatPreserving
	for idx, p in ev.participants do
		p.microEventPhase = "Active"
		p.microEventStartedAt = now
		p.microEventUntil = ev.endsAt
		p.pairUntil = ev.endsAt
		local variant = if idx == 1 then def.leadVariant else (def.replyVariant or def.leadVariant)
		local trackKey = if idx == 1 then def.leadTrack else def.replyTrack
		Life.Action(p, ev.kind, variant, now, trackKey, keepTrack)
		if idx == 1 and def.leadBubble then
			Life.Say(p, def.leadBubble, now, true)
		end
	end
	return true
end

function StreetCrowd.ReserveMicroEvent(
	self: Crowd,
	kind: string,
	participants: { Types.Item },
	items: { [string]: Types.Item },
	now: number,
	random: Random?,
	routeCheck: RouteCheck?,
	carryPlayerId: number?
): ActiveMicroEvent?
	local eventCfg = Config.Npc.MicroEvents
	if not eventCfg or not eventCfg.Enabled then
		return nil
	end
	local def = Rules.GetMicroEventDef(kind)
	if not def or #participants ~= def.participants or #participants < 1 or #participants > (eventCfg.MaxParticipants or 2) then
		return nil
	end
	local seenIds: { [string]: boolean } = {}
	local personalCdMax = 0
	for _, p in participants do
		if seenIds[p.id] or items[p.id] ~= p then
			return nil
		end
		seenIds[p.id] = true
		personalCdMax = math.max(personalCdMax, p.microEventCooldownUntil or 0)
	end
	local additionalSlots = Life.CountAdditionalSlots(participants)
	local roomOk = additionalSlots == 0 or Life.Room(items, additionalSlots)
	local canStart = Rules.CanStartMicroEvent(
		if self.activeEvent then 1 else 0,
		eventCfg.MaxActiveEvents or 1,
		self.globalEventCooldownUntil,
		self.kindCooldownUntil[kind] or 0,
		personalCdMax,
		roomOk,
		Life.Night(),
		def.nightAllowed,
		now
	)
	if not canStart then
		return nil
	end
	local seatPreserving = def.seatPreserving == true
	local pa: Vector3? = nil
	local pb: Vector3? = nil
	if def.requiresPoiKind then
		for _, p in participants do
			if not eligibleSeated(p, now, def.requiresPoiKind) then
				return nil
			end
		end
		if kind == "BenchChat" then
			if #participants ~= 2 or not Rules.IsSameSeatGroup(participants[1].poiId, participants[2].poiId) then
				return nil
			end
		end
	else
		for _, p in participants do
			if not eligible(p, now) then
				return nil
			end
		end
		if #participants == 2 then
			local a, b = participants[1], participants[2]
			local ra, rb = a.model.PrimaryPart, b.model.PrimaryPart
			if not ra or not rb or not Life.Visible(ra, rb) then
				return nil
			end
			local checkRoute: RouteCheck = routeCheck or Scene.StreetRoute
			local diff = Flat(rb.Position - ra.Position)
			if diff.Magnitude < 0.01 then
				return nil
			end
			local mid = (ra.Position + rb.Position) * 0.5
			local axis = diff.Unit * 2.0
			pa = checkRoute(ra.Position, mid - axis - Vector3.yAxis * RootStandingOffset)
			pb = checkRoute(rb.Position, mid + axis - Vector3.yAxis * RootStandingOffset)
			if not pa or not pb then
				return nil
			end
			for _, o in items do
				if o.pair or o.microEventId then
					return nil
				end
				local root = o.model.PrimaryPart
				if o ~= a and o ~= b and root and o.location == "Street" then
					if math.min(FlatDist(root.Position, pa), FlatDist(root.Position, pb)) < 4.0 then
						return nil
					end
				end
			end
			for _, pl in game:GetService("Players"):GetPlayers() do
				local root = pl.Character and pl.Character.PrimaryPart
				if root and math.min(FlatDist(root.Position, pa), FlatDist(root.Position, pb)) < 4.0 then
					return nil
				end
			end
		end
	end
	local prevPersonal: { [string]: number } = {}
	for _, p in participants do
		prevPersonal[p.id] = p.microEventCooldownUntil or 0
	end
	self.eventSeq += 1
	local eventId = self.eventSeq
	local gens: { [string]: number } = {}
	local handoffDeadline = now + (eventCfg.HandoffTimeoutSeconds or 6.0)
	local ev: ActiveMicroEvent = {
		id = eventId,
		kind = kind,
		phase = if seatPreserving then "Handoff" else "Reserved",
		participants = table.clone(participants),
		gens = gens,
		startedAt = now,
		endsAt = handoffDeadline,
		handoffDeadline = handoffDeadline,
		prevGlobalCooldown = self.globalEventCooldownUntil,
		prevKindCooldown = self.kindCooldownUntil[kind] or 0,
		prevPersonalCooldowns = prevPersonal,
		seatPreserving = seatPreserving,
		carryPlayerId = carryPlayerId,
		stepAt = nil,
		step = 0,
	}
	self.activeEvent = ev
	for idx, p in participants do
		local nextGen = (p.generation or 0) + 1
		p.generation = nextGen
		if seatPreserving and p.poiId ~= nil and p.poiGeneration ~= nil then
			p.poiGeneration = nextGen
		end
		gens[p.id] = nextGen
		p.microEventId = eventId
		p.microEventKind = kind
		p.microEventGen = nextGen
		p.microEventRole = if idx == 1 then "Lead" else "Reply"
		p.microEventPhase = ev.phase
		p.microEventStartedAt = now
		p.microEventUntil = handoffDeadline
		if #participants == 2 then
			local other = participants[if idx == 1 then 2 else 1]
			p.pair = other
			p.pairRole = if idx == 1 then "Lead" else "Reply"
			p.pairGeneration = nextGen
			p.pairKeepPoi = seatPreserving
			p.pairPoint = if idx == 1 then pa else pb
			p.pairUntil = handoffDeadline
		end
	end
	if seatPreserving then
		self:BeginMicroEventActive(eventId, now, random or self.random)
	end
	return ev
end

function StreetCrowd.StepMicroEvents(self: Crowd, items: { [string]: Types.Item }, now: number): ()
	local ev = self.activeEvent
	if not ev then
		return
	end
	local def = Rules.GetMicroEventDef(ev.kind)
	if not def then
		self:ReleaseMicroEvent(nil, items, ev.id, nil, now, false)
		return
	end
	local isActive = ev.phase == "Active" or ev.phase == "Ending"
	for _, p in ev.participants do
		if not EventParticipantValid(self, p, ev, items, now, true, def) then
			self:ReleaseMicroEvent(p, items, ev.id, ev.gens[p.id], now, isActive)
			return
		end
	end
	if ev.phase == "Reserved" then
		if now >= ev.handoffDeadline then
			self:ReleaseMicroEvent(ev.participants[1], items, ev.id, ev.gens[ev.participants[1].id], now, false)
			return
		end
		local eventCfg = Config.Npc.MicroEvents
		local arriveRadius = if eventCfg then eventCfg.ArriveRadius else 0.85
		local allArrived = true
		for _, p in ev.participants do
			local root = p.model.PrimaryPart
			local target = p.pairPoint
			if not root or not target or FlatDist(root.Position, target) > arriveRadius then
				allArrived = false
				break
			end
		end
		if allArrived then
			ev.phase = "Handoff"
			self:BeginMicroEventActive(ev.id, now, self.random)
		end
		return
	elseif ev.phase == "Handoff" then
		self:BeginMicroEventActive(ev.id, now, self.random)
		return
	elseif ev.phase == "Ending" then
		self:ReleaseMicroEvent(ev.participants[1], items, ev.id, ev.gens[ev.participants[1].id], now, true)
		return
	end
	if ev.step == 0 and ev.stepAt and now >= ev.stepAt then
		ev.step = 1
		if def.phase2Variant then
			local lead = ev.participants[1]
			Life.Action(lead, ev.kind, def.phase2Variant, now, if ev.seatPreserving then def.leadTrack else "", ev.seatPreserving)
			if def.phase2Bubble then
				Life.Say(lead, def.phase2Bubble, now, true)
			end
		end
		if def.replyBubble and ev.participants[2] then
			Life.Say(ev.participants[2], def.replyBubble, now, true)
		end
	end
	if now >= ev.endsAt then
		ev.phase = "Ending"
		self:ReleaseMicroEvent(ev.participants[1], items, ev.id, ev.gens[ev.participants[1].id], now, true)
	end
end

local function startPair(a:Types.Item,b:Types.Item,items:{[string]:Types.Item},now:number):boolean
	local ra,rb=a.model.PrimaryPart,b.model.PrimaryPart
	if not ra or not rb or not Life.Room(items,2) then return false end
	local mid=(ra.Position+rb.Position)*0.5
	local axis=Flat(rb.Position-ra.Position).Unit*2
	local pa,pb=Scene.StreetRoute(ra.Position,mid-axis-Vector3.yAxis*RootStandingOffset),Scene.StreetRoute(rb.Position,mid+axis-Vector3.yAxis*RootStandingOffset)
	if not pa or not pb or not Life.Visible(ra,rb) then return false end
	for _,o in items do
		if o.pair then return false end
		local root=o.model.PrimaryPart
		if o~=a and o~=b and root and o.location=="Street" and math.min(FlatDist(root.Position,pa),FlatDist(root.Position,pb))<4.5 then return false end
	end
	for _,p in game:GetService("Players"):GetPlayers() do
		local root=p.Character and p.Character.PrimaryPart
		if root and math.min(FlatDist(root.Position,pa),FlatDist(root.Position,pb))<4.5 then return false end
	end
	a.pair,b.pair=b,a
	a.pairRole,b.pairRole="Lead","Reply"
	a.pairPoint,b.pairPoint=pa,pb
	a.pairUntil,b.pairUntil=now+4,now+4
	return true
end

function StreetCrowd.Schedule(self:Crowd,items:{[string]:Types.Item},now:number)
	if now<self.nextSocial then return end
	self.nextSocial=now+0.4
	self:StepMicroEvents(items, now)
	for id,seen in self.seen do
		local body=items[id]
		if not body or not IsStreetDownedBody(body) then self.seen[id]=nil
		else for oid in seen do if not items[oid] then seen[oid]=nil end end end
	end
	local cfg=Config.Npc.Social
	for id,met in self.met do
		local root=items[id] and items[id].model.PrimaryPart
		if not root then self.met[id]=nil continue end
		for oid in met do
			local other=items[oid] and items[oid].model.PrimaryPart
			if not other or FlatDist(root.Position,other.Position)>cfg.ChatSearchRadius then met[oid]=nil end
		end
	end
	local eventCfg = Config.Npc.MicroEvents
	if eventCfg and eventCfg.Enabled and not self.activeEvent and now >= self.globalEventCooldownUntil then
		-- 优先尝试无道具小事件（共同目击扛人 -> 邻座交谈 -> 长椅瞌睡惊醒 -> 售货机轻拍 -> 迎面险撞道歉）
		local carryingPlayer: Player? = nil
		local carryRoot: BasePart? = nil
		for _, p in game:GetService("Players"):GetPlayers() do
			local pr = p.Character and p.Character.PrimaryPart
			if pr then
				for _, other in items do
					if other.holder == p then
						carryingPlayer = p
						carryRoot = pr
						break
					end
				end
				if carryingPlayer then
					break
				end
			end
		end
		if carryingPlayer and carryRoot then
			local carryPair: { Types.Item } = {}
			for _, o in items do
				local r = o.model.PrimaryPart
				if r and eligible(o, now) and FlatDist(r.Position, carryRoot.Position) <= 18 and Life.Visible(r, carryRoot) then
					table.insert(carryPair, o)
					if #carryPair == 2 then
						break
					end
				end
			end
			if #carryPair == 2 and self:ReserveMicroEvent("SharedWitnessCarry", carryPair, items, now, self.random, Scene.StreetRoute, carryingPlayer.UserId) then
				return
			end
		end
		local seated: { Types.Item } = {}
		local vending: { Types.Item } = {}
		for _, o in items do
			if eligibleSeated(o, now, "Sit") then
				table.insert(seated, o)
			elseif eligibleSeated(o, now, "InteractProp") then
				table.insert(vending, o)
			end
		end
		if not Life.Night() and #seated >= 2 then
			for aIdx = 1, #seated - 1 do
				for bIdx = aIdx + 1, #seated do
					if Rules.IsSameSeatGroup(seated[aIdx].poiId, seated[bIdx].poiId) then
						if self:ReserveMicroEvent("BenchChat", { seated[aIdx], seated[bIdx] }, items, now, self.random) then
							return
						end
					end
				end
			end
		end
		if not Life.Night() and #seated >= 1 then
			if self:ReserveMicroEvent("BenchDozeWake", { seated[1] }, items, now, self.random) then
				return
			end
		end
		if not Life.Night() and #vending >= 1 then
			if self:ReserveMicroEvent("VendingTap", { vending[1] }, items, now, self.random) then
				return
			end
		end
	end
	for id,i in items do
		local root=i.model.PrimaryPart
		if not root or not eligible(i,now) then continue end
		for oid,o in items do
			local other=o.model.PrimaryPart
			if not other or id==oid then continue end
			local delta=Flat(other.Position-root.Position)
			local d=delta.Magnitude
			if IsStreetDownedBody(o) and d<=Config.Npc.Reaction.WitnessRadius then
				local seen=self.seen[oid] or {}
				self.seen[oid]=seen
				if seen[id]==(o.downEpoch or 0) then continue end
				if d<=Config.Npc.Reaction.ImmediatePanicDistance then
					Rules.Mark(seen,id,o.downEpoch or 0)
					i.panicUntil=now+Config.Npc.Rvo.PanicDurationMin
					i.panicHeading=if d>0.01 then -delta.Unit else Vector3.xAxis
					i.reaction="Panic"
					i.walkTarget,i.nextWalk=nil,now
					break
				end
				if not Life.Room(items,1) or root.CFrame.LookVector:Dot(delta.Unit)<0 or not Life.Visible(root,other) then continue end
				Rules.Mark(seen,id,o.downEpoch or 0)
				i.witnessId,i.witnessUntil=oid,now+self.random:NextNumber(0.8,1.2)
				i.alertUntil=now+6
				i.walkTarget=nil
				Life.Action(i,"WitnessDowned","WitnessStepBack",now)
				break
			end
			if id>oid or d<3.0 or d>cfg.ChatSearchRadius or not eligible(o,now) then continue end
			local met=self.met[id] or {}
			self.met[id]=met
			if met[oid] then continue end
			met[oid]=true
			if eventCfg and eventCfg.Enabled and not self.activeEvent and now >= self.globalEventCooldownUntil then
				local headOn = d <= 6.2 and root.CFrame.LookVector:Dot(delta.Unit) > 0.55 and other.CFrame.LookVector:Dot(delta.Unit) < -0.55
				if headOn and self:ReserveMicroEvent("NearBumpApology", { i, o }, items, now, self.random, Scene.StreetRoute) then
					i.socialAt, o.socialAt = now + cfg.ChatPairCooldown, now + cfg.ChatPairCooldown
					break
				end
			end
			if Life.Night() or d<4 or math.max(i.socialAt or 0,o.socialAt or 0)>now then continue end
			local roll=self.random:NextNumber()
			local chance=cfg.ChatChance*(if i.temper==4 then 1.4 else 1)
			if roll<chance then
				if eventCfg and eventCfg.Enabled and not self.activeEvent and now >= self.globalEventCooldownUntil then
					local kinds = Rules.GetStandingPairKinds(Life.Night())
					if #kinds > 0 then
						local picked = kinds[math.clamp(math.floor(self.random:NextNumber() * #kinds) + 1, 1, #kinds)]
						if self:ReserveMicroEvent(picked, { i, o }, items, now, self.random, Scene.StreetRoute) then
							i.socialAt, o.socialAt = now + cfg.ChatPairCooldown, now + cfg.ChatPairCooldown
							break
						end
					end
				end
				if not startPair(i,o,items,now) then continue end
			elseif roll<chance+cfg.WaveGreetChance and d<=8 and root.CFrame.LookVector:Dot(delta.Unit)>0.4 and other.CFrame.LookVector:Dot(delta.Unit)<-0.4 then
				i.lookId,i.waveUntil="Item:"..oid,now+1.1
				Life.Action(i,"None","SocialWave",now)
				Life.Say(i,"Greet",now)
			else continue end
			i.socialAt,o.socialAt=now+cfg.ChatPairCooldown,now+cfg.ChatPairCooldown
			break
		end
	end
end

function StreetCrowd.Step(
	self: Crowd,
	items: { [string]: Types.Item },
	goals: { [string]: AgentGoal },
	obstacles: { DynamicObstacle },
	now: number,
	dt: number,
	boundaryPush: BoundaryPushFn?
): { [string]: Vector3 }
	self.lastItems = items
	local sim = self.sim

	for id, agent in self.npcAgents do
		if not goals[id] then
			self.npcAgents[id] = nil
			if agent.simulator == sim then
				sim:RemoveAgent(agent)
			end
			self:ReleasePoi(id, now, false)
		end
	end

	for id, goal in goals do
		local agent: RVO.AgentObject
		local existing = self.npcAgents[id]
		if existing then
			agent = existing
		else
			local created = sim:AddAgentFromWorld(Vector3.new(goal.position.X, goal.elevation, goal.position.Z))
			created.Radius = Config.Npc.Rvo.Radius
			created.Height = AgentVerticalHeight
			created.AgentTimeHorizon = Config.Npc.Rvo.TimeHorizon
			created.ObstacleTimeHorizon = Config.Npc.Rvo.TimeHorizon
			created.MaxNeighbours = Config.Npc.Rvo.MaxNeighbours
			self.npcAgents[id] = created
			agent = created
		end
		local pos3 = Vector3.new(goal.position.X, goal.elevation, goal.position.Z)
		sim:SetAgentPositionFromWorld(agent, pos3)
		sim:SetAgentVelocityFromWorld(agent, Flat(goal.velocity))
		agent.Priority = goal.priority
		agent.Locked = not goal.moving
		if goal.moving and goal.desiredSpeed > 0 then
			sim:SetAgentTargetFromWorld(agent, goal.target, goal.desiredSpeed, goal.maxSpeed)
		else
			sim:SetAgentTargetFromWorld(agent, pos3, 0, goal.maxSpeed)
		end
	end

	local activeProxyKeys: { [string]: boolean } = {}
	local function SyncProxy(key: string, pos: Vector3, elevation: number, vel: Vector3, radius: number, locked: boolean): ()
		activeProxyKeys[key] = true
		local proxy: RVO.AgentObject
		local existingProxy = self.proxyAgents[key]
		if existingProxy then
			proxy = existingProxy
		else
			local createdProxy = sim:AddAgentFromWorld(Vector3.new(pos.X, elevation, pos.Z))
			createdProxy.Height = AgentVerticalHeight
			createdProxy.MaxNeighbours = 4
			self.proxyAgents[key] = createdProxy
			proxy = createdProxy
		end
		proxy.Radius = radius
		proxy.Priority = 1.0
		sim:SetAgentPositionFromWorld(proxy, Vector3.new(pos.X, elevation, pos.Z))
		local flatVel = Flat(vel)
		if locked or flatVel.Magnitude < 0.25 then
			proxy.Locked = true
			sim:SetAgentTargetFromWorld(proxy, Vector3.new(pos.X, elevation, pos.Z), 0, 0)
		else
			proxy.Locked = false
			sim:ForceSetAgentVelocityFromWorld(proxy, flatVel)
		end
	end

	for _, obs in obstacles do
		SyncProxy("obs:" .. obs.id, obs.position, obs.position.Y - RootStandingOffset, obs.velocity, obs.radius, obs.locked)
	end

	for id, item in items do
		if IsStreetDownedBody(item) then
			local torso = item.model:FindFirstChild("UpperTorso") or item.model.PrimaryPart
			if torso and torso:IsA("BasePart") then
				SyncProxy("down:" .. id, torso.Position, torso.Position.Y - 1.5, Vector3.zero, Config.Npc.Rvo.DownedBodyRadius, true)
			end
		end
	end

	for key, proxy in self.proxyAgents do
		if not activeProxyKeys[key] then
			self.proxyAgents[key] = nil
			if proxy.simulator == sim then
				sim:RemoveAgent(proxy)
			end
		end
	end

	local stepDt = math.clamp(dt, 1 / 120, 0.2)
	sim:DoStep(stepDt)

	local pushFn: BoundaryPushFn = boundaryPush or Scene.StreetBoundaryPush
	local outputs: { [string]: Vector3 } = {}
	for id, goal in goals do
		local agent = self.npcAgents[id]
		if not agent then
			outputs[id] = Vector3.zero
			continue
		end
		local vel = sim:GetAgentVelocityWorld(agent, 0)
		if vel.X ~= vel.X or vel.Z ~= vel.Z then
			vel = Vector3.zero
		end
		local push = pushFn(goal.position, 1.4)
		if push.Magnitude > 0.01 then
			local outward = vel:Dot(-push)
			if outward > 0 then
				vel += push * (outward + 1.5)
			elseif vel.Magnitude > 0.25 then
				vel += push * 1.0
			end
		end
		if vel.Magnitude > goal.maxSpeed and goal.maxSpeed > 0 then
			vel = vel.Unit * goal.maxSpeed
		end
		outputs[id] = vel
	end
	return outputs
end

return StreetCrowd
