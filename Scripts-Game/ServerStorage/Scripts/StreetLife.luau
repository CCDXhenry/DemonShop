-- 街道生命周期、注视与表现属性，所有计时由人群更新驱动
--!strict
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local Types = require(Shared.GameTypes)
local Config = require(Shared.GameConfig)
local Life = {}
type Item = Types.Item
type Pool = { [string]: Item }

function Life.Set(i: Item, key: string, value: string | number | boolean)
	if i.model:GetAttribute(key) ~= value then
		i.model:SetAttribute(key, value)
	end
end

local Rules = require(Shared.StreetRules)
function Life.Night(): boolean
	return Rules.Night(workspace:GetAttribute("HorrorPhase"))
end

function Life.Say(i: Item, key: string, now: number, event: boolean?)
	local cfg = Config.Npc.Speech
	if event then
		if now < (i.nextEvent or 0) then
			return
		end
		i.nextEvent = now + 2
	else
		if now < math.max(i.nextAmbient or 0, i.nextEvent or 0) then
			return
		end
		i.nextAmbient = now + math.random(cfg.AmbientCooldownMin, cfg.AmbientCooldownMax)
		if Life.Night() then
			key = "Night"
		end
	end
	local line = if (key == "Chat" or key == "Greet") and math.random() < 0.4 then key .. "Alt" else key
	i.speechSeq = (i.speechSeq or 0) + 1
	Life.Set(i, "SpeechEvent", string.format("%d|%.3f|%s", i.speechSeq or 0, now, line))
end

function Life.Track(i: Item, key: string): AnimationTrack?
	local assets: { [string]: string } = Config.Assets.Animations.R15 :: any
	local uri = assets[key]
	if not uri or uri == "" then
		return nil
	end
	local tracks: { [string]: AnimationTrack } = i.tracks or {}
	i.tracks = tracks
	if tracks[key] then
		return tracks[key]
	end
	local animator = i.model:FindFirstChildWhichIsA("Animator", true)
	if not animator then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = uri
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	animation:Destroy()
	if not ok then
		return nil
	end
	local isWalk = key:sub(1, 4) == "Walk"
	track.Priority = if key == "SocialWave"
		then Enum.AnimationPriority.Action2
		elseif key == "LimpRun" or isWalk then Enum.AnimationPriority.Movement
		else Enum.AnimationPriority.Action
	track.Looped = isWalk
		or key == "LimpRun"
		or key == "SitBench"
		or key == "LeanWall"
		or key == "InspectShop"
		or key == "SocialChat"
		or key == "CowerLoop"
	tracks[key] = track
	return track
end

function Life.Action(i: Item, state: string, variant: string, now: number)
	if i.actionTrack then
		i.actionTrack:Stop(0.1)
	end
	i.behavior, i.variant = if state == "None" then nil else state, variant
	Life.Set(i, "BehaviorState", state)
	Life.Set(i, "BehaviorVariant", variant)
	Life.Set(i, "BehaviorStartedAt", now)
	local track = Life.Track(i, variant)
	i.actionTrack = track
	Life.Set(i, "HasStreetTrack", track ~= nil and track.Length > 0)
	if track then
		track:Play(0.12)
	end
end

function Life.Room(pool: Pool?, count: number): boolean
	if not pool then
		return false
	end
	local active, used = 0, 0
	for _, o in pool do
		if
			o.kind == "Body"
			and o.location == "Street"
			and o.streetPhase == "Strolling"
			and not o.tunnelProtected
			and o.hits < Config.Npc.Street.StunHits
		then
			active += 1
			if o.poiId or (o.pair and o.behavior ~= "WalkPair") or o.motionState == "LookAround" then
				used += 1
			end
		end
	end
	return used + count <= math.floor(active / 3)
end

function Life.Clear(i: Item)
	i.chained = nil
	local partner = i.pair
	i.pair, i.pairPoint, i.pairRole, i.pairUntil, i.replyAt = nil, nil, nil, nil, nil
	if partner and Rules.Reciprocal(i.id, if partner.pair then partner.pair.id else nil) then
		partner.pair = nil
		partner.walkTarget, partner.nextWalk = nil, 0
		Life.Clear(partner)
	end
	i.witnessId, i.witnessUntil, i.waveUntil = nil, nil, nil
	i.cowerUntil, i.cowered, i.blockedCount = nil, nil, nil
	Life.Set(i, "StreetAlert", false)
	if i.actionTrack then
		i.actionTrack:Stop(0.08)
	end
	i.actionTrack = nil
	Life.Set(i, "HasStreetTrack", false)
	local root = i.model.PrimaryPart
	if i.alignFrom and root then
		root.Anchored = false
		if root:IsDescendantOf(workspace) and root:CanSetNetworkOwnership() then
			root:SetNetworkOwner(nil)
		end
	end
	i.alignFrom, i.alignStart, i.exitAt = nil, nil, nil
	i.poiAlign, i.poiKind, i.poiNight, i.poiGeneration = nil, nil, nil, nil
	i.generation = (i.generation or 0) + 1
	i.behavior, i.variant, i.reaction = nil, nil, nil
	i.lookId, i.reactAt, i.threatId = nil, nil, nil
	Life.Set(i, "BehaviorState", "None")
	Life.Set(i, "BehaviorVariant", "")
	Life.Set(i, "LookTargetId", "")
	Life.Set(i, "ReactionKind", "None")
end

function Life.Visible(root: BasePart, target: BasePart): boolean
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { root.Parent :: Instance, target.Parent :: Instance }
	params.RespectCanCollide = true
	local eye = root.Position + Vector3.yAxis
	return not workspace:Raycast(eye, target.Position + Vector3.yAxis - eye, params)
end

function Life.Attacker(position: Vector3?): string?
	if not position then
		return nil
	end
	local best, id = 3, nil :: string?
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character.PrimaryPart
		if root and (root.Position - position).Magnitude < best then
			best, id = (root.Position - position).Magnitude, "Player:" .. p.UserId
		end
	end
	return id
end

function Life.Sense(i: Item, root: BasePart, pool: Pool?, now: number, escaping: boolean)
	local enabled = not i.tunnelProtected and i.streetPhase ~= "Entering"
	local alert = (i.alertUntil or 0) > now
	Life.Set(i, "StreetAlert", enabled and alert and now >= (i.reactAt or 0))
	if not enabled or escaping then
		Life.Set(i, "LookTargetId", if enabled and now >= (i.reactAt or 0) then i.threatId or "" else "")
		Life.Set(
			i,
			"ReactionKind",
			if enabled and escaping and now >= (i.reactAt or 0) then i.reaction or "None" else "None"
		)
		return
	end
	if i.witnessId or i.waveUntil or i.pair then
		Life.Set(
			i,
			"LookTargetId",
			if now < (i.reactAt or 0)
				then ""
				elseif i.witnessId then "Item:" .. i.witnessId
				elseif i.pair and i.behavior ~= "WalkPair" then "Item:" .. i.pair.id
				else i.lookId or ""
		)
		return
	end
	if now < (i.nextSense or 0) then
		return
	end
	i.nextSense = now + (if i.temper == 3 then 0.32 else 0.45) + math.random() * 0.25
	local best, chosen, carry = math.huge, "", false
	for _, p in Players:GetPlayers() do
		local target = p.Character and p.Character.PrimaryPart
		if not target then
			continue
		end
		local delta = target.Position - root.Position
		if
			delta.Magnitude
				> Config.Npc.Behavior.LookPlayerMaxDistance * (if i.temper == 5
					then 0.65
					elseif i.temper == 2 then 0.8
					else 1)
			or root.CFrame.LookVector:Dot(delta.Unit) < -0.15
		then
			continue
		end
		local loaded = false
		if pool then
			for _, other in pool do
				if other.holder == p then
					loaded = true
					break
				end
			end
		end
		local key = "Player:" .. p.UserId
		local score = delta.Magnitude - (if loaded then 20 else 0) - (if i.lookId == key then 4 else 0)
		if score < best and Life.Visible(root, target) then
			best, chosen, carry = score, key, loaded
		end
	end
	if carry and chosen ~= i.lookId and not alert then
		Life.Say(i, "WitnessCarry", now, true)
		if
			not i.behavior
			and not i.poiId
			and i.motionState == "Walking"
			and i.streetPhase == "Strolling"
			and i.temper == 3
			and Life.Room(pool, 1)
		then
			i.walkTarget = nil
			i.nextWalk = now + 0.6
			Life.Action(i, "IdleAction", "InspectShop", now)
		end
	end
	i.lookId = chosen
	Life.Set(i, "LookTargetId", chosen)
	Life.Set(i, "ReactionKind", if carry then "Witness" else "None")
end
return Life
