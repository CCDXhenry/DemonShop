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
	local isZombieIdle = key:sub(1, 10) == "ZombieIdle"
	local isZombieMove = key:sub(1, 10) == "ZombieWalk" or key:sub(1, 9) == "ZombieRun"
	track.Priority = if key == "SocialWave"
		then Enum.AnimationPriority.Action2
		elseif isZombieIdle then Enum.AnimationPriority.Idle
		elseif key == "LimpRun" or isWalk or isZombieMove then Enum.AnimationPriority.Movement
		else Enum.AnimationPriority.Action
	track.Looped = isWalk
		or isZombieIdle
		or isZombieMove
		or key == "LimpRun"
		or key == "SitBench"
		or key == "LeanWall"
		or key == "InspectShop"
		or key == "SocialChat"
		or key == "CowerLoop"
	tracks[key] = track
	return track
end

function Life.Action(i: Item, state: string, variant: string, now: number, trackKey: string?, keepTrack: boolean?)
	local resolvedTrack = if trackKey ~= nil then trackKey else variant
	if not keepTrack then
		if i.actionTrack then
			i.actionTrack:Stop(0.1)
		end
		i.actionTrack = nil
	end
	i.behavior, i.variant = if state == "None" then nil else state, variant
	Life.Set(i, "BehaviorState", state)
	Life.Set(i, "BehaviorVariant", variant)
	Life.Set(i, "BehaviorStartedAt", now)
	if keepTrack then
		local existing = i.actionTrack
		Life.Set(i, "HasStreetTrack", existing ~= nil and existing.Length > 0)
		return
	end
	local track = if resolvedTrack ~= "" then Life.Track(i, resolvedTrack) else nil
	i.actionTrack = track
	Life.Set(i, "HasStreetTrack", track ~= nil and track.Length > 0)
	if track then
		track:Play(0.12)
	end
end

function Life.IsBudgeted(o: Item): boolean
	return o.poiId ~= nil
		or (o.pair ~= nil and o.behavior ~= "WalkPair")
		or o.motionState == "LookAround"
		or o.microEventId ~= nil
end

function Life.CountAdditionalSlots(participants: { Item }): number
	local needed = 0
	for _, o in participants do
		if not Life.IsBudgeted(o) then
			needed += 1
		end
	end
	return needed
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
			if Life.IsBudgeted(o) then
				used += 1
			end
		end
	end
	return Rules.ComputeBudgetUsage(active, used, count)
end

function Life.RememberPlayer(
	i: Item,
	userId: number,
	kind: Rules.MemoryKind,
	now: number,
	duration: number,
	blockCooldown: number?
): Rules.MemoryEntry?
	if userId <= 0 or duration <= 0 then
		return nil
	end
	local memory = i.playerMemory
	if not memory then
		memory = {}
		i.playerMemory = memory
	end
	return Rules.RecordPlayerMemory(memory :: { [number]: Rules.MemoryEntry }, userId, kind, now, duration, blockCooldown)
end

function Life.RemovePlayerMemory(i: Item, userId: number): ()
	Rules.ClearPlayerMemory(i.playerMemory :: { [number]: Rules.MemoryEntry }?, userId)
	if i.recognizedUserId == userId then
		i.recognizedUserId = nil
		i.memoryPosture = nil
		i.pendingYieldFrom = nil
		Life.Set(i, "MemoryPosture", "None")
	end
end

function Life.ClearAllPlayerMemory(i: Item): ()
	i.playerMemory = nil
	i.recognizedUserId = nil
	i.recognizeSayAt = nil
	i.memoryYieldAt = nil
	i.pendingYieldFrom = nil
	i.memoryPosture = nil
	Life.Set(i, "MemoryPosture", "None")
end

-- 仅清理双人互动/微事件字段，保留个人座位与 POI 所有权（用于邻座交谈与原地小事件结束/被打断）。
function Life.ClearEventOnly(i: Item): ()
	i.pair, i.pairPoint, i.pairRole, i.pairUntil, i.pairGeneration, i.pairKeepPoi, i.replyAt = nil, nil, nil, nil, nil, nil, nil
	i.microEventId, i.microEventKind, i.microEventGen, i.microEventRole = nil, nil, nil, nil
	i.microEventPhase, i.microEventUntil, i.microEventStartedAt = nil, nil, nil
	i.microEventStepAt, i.microEventStep = nil, nil
	i.generation = (i.generation or 0) + 1
	if i.poiId ~= nil and i.poiGeneration ~= nil then
		i.poiGeneration = i.generation
	end
	if i.poiKind == "Sit" and i.alignFrom then
		i.behavior, i.variant = "Sit", "SitBench"
		Life.Set(i, "BehaviorState", "Sit")
		Life.Set(i, "BehaviorVariant", "SitBench")
		local track = i.actionTrack
		Life.Set(i, "HasStreetTrack", track ~= nil and track.Length > 0)
	elseif i.poiKind == "InteractProp" and i.poiId then
		i.behavior, i.variant = "InteractProp", "InteractVending"
		Life.Set(i, "BehaviorState", "InteractProp")
		Life.Set(i, "BehaviorVariant", "InteractVending")
		local track = i.actionTrack
		Life.Set(i, "HasStreetTrack", track ~= nil and track.Length > 0)
	else
		if i.actionTrack then
			i.actionTrack:Stop(0.08)
		end
		i.actionTrack = nil
		i.behavior, i.variant = nil, nil
		Life.Set(i, "HasStreetTrack", false)
		Life.Set(i, "BehaviorState", "None")
		Life.Set(i, "BehaviorVariant", "")
	end
	Life.Set(i, "LookTargetId", "")
end

function Life.Clear(i: Item)
	i.chained = nil
	local partner = i.pair
	local keepPoi = i.pairKeepPoi == true or (partner ~= nil and partner.pairKeepPoi == true)
	i.pair, i.pairPoint, i.pairRole, i.pairUntil, i.pairGeneration, i.pairKeepPoi, i.replyAt = nil, nil, nil, nil, nil, nil, nil
	i.microEventId, i.microEventKind, i.microEventGen, i.microEventRole = nil, nil, nil, nil
	i.microEventPhase, i.microEventUntil, i.microEventStartedAt = nil, nil, nil
	i.microEventStepAt, i.microEventStep = nil, nil
	if partner and Rules.Reciprocal(i.id, if partner.pair then partner.pair.id else nil) then
		if keepPoi then
			Life.ClearEventOnly(partner)
		else
			partner.pair = nil
			partner.walkTarget, partner.nextWalk = nil, 0
			Life.Clear(partner)
		end
	end
	i.witnessId, i.witnessUntil, i.waveUntil = nil, nil, nil
	i.cowerUntil, i.cowered, i.blockedCount = nil, nil, nil
	i.pendingYieldFrom, i.memoryPosture = nil, nil
	Life.Set(i, "StreetAlert", false)
	Life.Set(i, "MemoryPosture", "None")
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

function Life.Sense(
	i: Item,
	root: BasePart,
	pool: Pool?,
	now: number,
	escaping: boolean,
	isHoldingWeapon: ((Player) -> boolean)?
)
	local enabled = not i.tunnelProtected and i.streetPhase ~= "Entering"
	local alert = (i.alertUntil or 0) > now
	Rules.PrunePlayerMemory(i.playerMemory :: { [number]: Rules.MemoryEntry }?, now)
	Life.Set(i, "StreetAlert", enabled and alert and now >= (i.reactAt or 0))
	if not enabled or escaping then
		Life.Set(i, "MemoryPosture", "None")
		i.memoryPosture = nil
		Life.Set(i, "LookTargetId", if enabled and now >= (i.reactAt or 0) then i.threatId or "" else "")
		Life.Set(
			i,
			"ReactionKind",
			if enabled and escaping and now >= (i.reactAt or 0) then i.reaction or "None" else "None"
		)
		return
	end
	if i.witnessId or i.waveUntil or i.pair or i.microEventId then
		Life.Set(i, "MemoryPosture", "None")
		i.memoryPosture = nil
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
	local memCfg = Config.Npc.Memory
	local memEnabled = memCfg ~= nil and memCfg.Enabled == true
	local maxLookDist = Config.Npc.Behavior.LookPlayerMaxDistance * (if i.temper == 5
		then 0.65
		elseif i.temper == 2 then 0.8
		else 1)
	local recognizeRadius = if memCfg then memCfg.RecognizeRadius else 14.0
	local personalRadius = if memCfg then memCfg.PersonalSpaceRadius else 4.2
	local blockDist = if memCfg then memCfg.BlockDistance else 3.6
	local weaponRadius = if memCfg then memCfg.WeaponNoticeRadius else 11.0
	local carryRadius = if memCfg then memCfg.CarryNoticeRadius else 14.0
	local scanDist = math.max(maxLookDist, if memEnabled then math.max(recognizeRadius, carryRadius, weaponRadius) else 0)
	local best, chosen, carry = math.huge, "", false
	local visibleUserIds: { [number]: boolean } = {}
	local playerRoots: { [number]: BasePart } = {}
	local playerDists: { [number]: number } = {}
	local newBlockUserId: number? = nil
	local lookVec = root.CFrame.LookVector
	for _, p in Players:GetPlayers() do
		local target = p.Character and p.Character.PrimaryPart
		if not target then
			continue
		end
		local delta = target.Position - root.Position
		local dist = delta.Magnitude
		if dist > scanDist or dist <= 0.001 then
			continue
		end
		local dot = lookVec:Dot(delta.Unit)
		local hasActiveMem = memEnabled and i.playerMemory ~= nil and i.playerMemory[p.UserId] ~= nil
		if dot < -0.15 and not (hasActiveMem and dist <= recognizeRadius * 0.75) then
			continue
		end
		if not Life.Visible(root, target) then
			continue
		end
		visibleUserIds[p.UserId] = true
		playerRoots[p.UserId] = target
		playerDists[p.UserId] = dist
		local loaded = false
		if pool then
			for _, other in pool do
				if other.holder == p then
					loaded = true
					break
				end
			end
		end
		if memEnabled then
			if loaded and dist <= carryRadius then
				local dur = memCfg.CarryNearMinSeconds + math.random() * math.max(0, memCfg.CarryNearMaxSeconds - memCfg.CarryNearMinSeconds)
				Life.RememberPlayer(i, p.UserId, "CarryNear", now, dur)
			elseif isHoldingWeapon and isHoldingWeapon(p) and dist <= weaponRadius then
				local dur = memCfg.WeaponNearMinSeconds + math.random() * math.max(0, memCfg.WeaponNearMaxSeconds - memCfg.WeaponNearMinSeconds)
				Life.RememberPlayer(i, p.UserId, "WeaponNear", now, dur)
			end
			if i.motionState == "Walking" and dist <= blockDist and dot > 0.55 then
				local dur = memCfg.BlockMinSeconds + math.random() * math.max(0, memCfg.BlockMaxSeconds - memCfg.BlockMinSeconds)
				Life.RememberPlayer(i, p.UserId, "Block", now, dur, memCfg.BlockCooldownSeconds)
				newBlockUserId = p.UserId
			end
		end
		if dist <= maxLookDist and dot >= -0.15 then
			local key = "Player:" .. p.UserId
			local score = dist - (if loaded then 20 else 0) - (if i.lookId == key then 4 else 0)
			if score < best then
				best, chosen, carry = score, key, loaded
			end
		end
	end
	local reactionKind = if carry then "Witness" else "None"
	local posture = "None"
	if memEnabled and i.playerMemory then
		local memUid, memEntry = Rules.SelectActiveMemory(i.playerMemory :: { [number]: Rules.MemoryEntry }, now, visibleUserIds)
		local memDist = if memUid then playerDists[memUid] else nil
		if memUid and memEntry and memDist and memDist <= recognizeRadius then
			-- 短期记忆仅触发视觉与情绪反应（回头、台词、警惕姿态、小幅让道），严禁加速远离或触发二次惊逃。
			chosen = "Player:" .. memUid
			posture = Rules.MemoryPosture(memEntry.kind)
			reactionKind = if memEntry.rank >= 4
				then "Cautious"
				elseif memEntry.kind == "CarryNear" then "Witness"
				elseif memEntry.kind == "WeaponNear" or memEntry.kind == "Block" then "Notice"
				else "None"
			local sayCooldown = memCfg.RecognizeSayCooldownSeconds or 8.0
			local canSay = (i.recognizedUserId ~= memUid or newBlockUserId == memUid) and now >= (i.recognizeSayAt or 0)
			if canSay then
				local bubbleKey: string? = nil
				if memEntry.kind == "DirectHit" then
					bubbleKey = "RecognizeHit"
				elseif memEntry.kind == "WitnessHit" then
					bubbleKey = "RecognizeWitness"
				elseif memEntry.kind == "CarryNear" then
					bubbleKey = "WitnessCarry"
				elseif memEntry.kind == "WeaponNear" then
					bubbleKey = "NoticeWeapon"
				elseif memEntry.kind == "Block" then
					local blockAction = Rules.BlockReaction(memEntry.blockCount or 1)
					if blockAction == "Yield" then
						bubbleKey = "ExcuseMe"
					elseif blockAction == "Shrug" then
						bubbleKey = "BlockedShrug"
						if not i.behavior and not i.poiId and i.streetPhase == "Strolling" then
							Life.Action(i, "IdleAction", "IdleShrug", now, "")
						end
					end
				end
				if bubbleKey then
					Life.Say(i, bubbleKey, now, true)
					i.recognizeSayAt = now + sayCooldown
				end
				i.recognizedUserId = memUid
			end
			local shouldYield = (memEntry.kind == "Block" and memDist <= blockDist * 1.25)
				or (memEntry.rank >= 4 and memDist <= personalRadius * 1.8)
			if
				shouldYield
				and i.motionState == "Walking"
				and i.streetPhase == "Strolling"
				and not i.poiId
				and not i.behavior
				and now >= (i.memoryYieldAt or 0)
			then
				local targetPart = playerRoots[memUid]
				if targetPart then
					i.pendingYieldFrom = targetPart.Position
					i.memoryYieldAt = now + (memCfg.YieldCooldownSeconds or 4.0)
				end
			end
		else
			for uid, dist in playerDists do
				if dist <= personalRadius * 0.65 then
					chosen = "Player:" .. uid
					posture = "Yield"
					reactionKind = "Notice"
					break
				end
			end
		end
	end
	if carry and not memEnabled and chosen ~= i.lookId and not alert then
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
	i.memoryPosture = if posture == "None" then nil else posture
	Life.Set(i, "LookTargetId", chosen)
	Life.Set(i, "ReactionKind", reactionKind)
	Life.Set(i, "MemoryPosture", posture)
end
return Life
