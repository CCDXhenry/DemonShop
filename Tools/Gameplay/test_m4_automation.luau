-- M4 AI 代理闭环回归测试：A01/A02 打手互锁防抢怪与节拍、A05 自动售货员结算、MaximumBodies 解耦及双线严格隔离
local R = require('@lune/roblox')
local CFrame, Vector3 = R.CFrame, R.Vector3
local B = require('./StationPotionBoundary')
local Config = require('./GameConfig')
local NumberExtension = require('./NumberExtension')
local GameData = require('./GameData')
local F = GameData.FacilityId
local baselineAgentSpeed = 20
local bruteWindowScale = math.max(1, baselineAgentSpeed / Config.Automation.Brute.WalkSpeed)
local clerkWindowScale = math.max(1, baselineAgentSpeed / Config.Automation.Clerk.WalkSpeed)
local Scene = require('./StationScene')
local Manager = require('./StationProcessingManager')
local Replication = require('./StationReplication')
local InteractionRules = require('./WorldInteractionRules')

R.implementMethod('Animator', 'LoadAnimation', function(_, animation)
	return {
		id = animation.AnimationId,
		playCount = 0,
		IsPlaying = false,
		Play = function(self)
			self.playCount += 1
			self.IsPlaying = true
		end,
		Stop = function(self)
			self.IsPlaying = false
		end,
		Destroy = function() end,
	}
end)

local checks = 0
local function check(cond, msg)
	assert(cond, msg)
	checks += 1
end

local function makeStreetBody(manager, pos, hits)
	local model = B.ModelsFolder.Characters["WhiteR15-People"]:Clone()
	local id = B.HttpService.GenerateGUID(false)
	model.Name = 'WhiteNPC'
	model:SetAttribute('ItemId', id)
	model.Parent = manager.runtime
	B.PivotTo(model, CFrame.new(pos))
	local item = {
		id = id,
		kind = 'Body',
		stage = 'Unpainted',
		location = 'Street',
		version = 1,
		model = model,
		holder = nil,
		hits = hits or 0,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 10,
		progress = 0,
		paintSeconds = 0,
		streetSlot = true,
		nextWalk = 0,
	}
	manager.items[id] = item
	return item
end

local function makeManualBody(manager, stage, location)
	local model = B.ModelsFolder.Characters["WhiteR15-People"]:Clone()
	local id = B.HttpService.GenerateGUID(false)
	model:SetAttribute('ItemId', id)
	model.Parent = manager.runtime
	local item = {
		id = id,
		kind = 'Body',
		stage = stage or 'Unpainted',
		location = location or 'Pool',
		version = 1,
		model = model,
		holder = nil,
		hits = Config.Npc.Street.StunHits,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 10,
		progress = if stage == 'Painted' then 1 else 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
	}
	manager.items[id] = item
	return item
end

local function makeTestManager(isActiveFn)
	B.ResetPlayers()
	table.clear(B.broadcasts)
	table.clear(B.notices)
	local coinsEarned = {}
	local manager = Manager.new({
		IsActive = isActiveFn or function() return true end,
		CanAddCoins = function() return true end,
		AddCoins = function(player, amount)
			coinsEarned[player] = (coinsEarned[player] or 0) + amount
			player:SetAttribute('Coins', (player:GetAttribute('Coins') or 0) + amount)
			return true
		end,
		CanSpendCoins = B.Info.CanSpendCoins,
		SpendCoins = B.Info.SpendCoins,
		TrySpendCoins = B.Info.TrySpendCoins,
	})
	manager.replication = Replication.new()
	manager.initialized = true
	return manager, coinsEarned
end

local function stepSeconds(manager, seconds, stepDt)
	local dt = stepDt or 0.1
	local steps = math.floor(seconds / dt + 0.5)
	for _ = 1, steps do
		B.now += dt
		manager:Update()
	end
end

-- 1. 配置参数与 M2 场景锚点契约
local bruteLv1 = GameData.GetBruteWeaponByLevel(1)
check(Config.Automation.Brute.WalkSpeed > 0 and bruteLv1.fireInterval > 0 and bruteLv1.range > 0, 'Brute AI config parameters present')
check(Config.Automation.Clerk.WalkSpeed > 0 and Config.Automation.Clerk.PickupRange > 0 and Config.Automation.Clerk.SubmitRange > 0, 'AutoClerk AI config parameters present')
check(Scene.Brute1Spawn ~= nil and Scene.Brute2Spawn ~= nil, 'Scene exposes BrutePost spawn anchors')
check(Scene.ClerkSpawn ~= nil and Scene.AutoShelfPickup ~= nil and Scene.ChuteTopDrop ~= nil, 'Scene exposes ClerkSpawnAnchor, AutoShelfPickup and ChuteTopDrop anchors')

-- 2. A01 地狱打手 1 号生成、模型碰撞隔离、击晕搬运、防玩家抢夺与合法穿过 NewShop_Noodles 投料入 chuteQueue
do
	B.now = 100
	local manager = makeTestManager()
	local p1, _, _, root1 = B.CreatePlayer(101, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	p1:SetAttribute('Coins', 10000)
	manager:AddPlayer(p1)

	check(manager:TryUnlockFacility(p1, F.FastChute), 'unlock A00')
	root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute1].TriggerZone.Position)
	root1.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	check(manager:TryUnlockFacility(p1, F.Brute1), 'unlock A01')

	check(manager.agents ~= nil and manager.agents.brutes.Brute1 ~= nil, 'Brute1 spawns upon unlocking A01')
	local brute1 = manager.agents.brutes.Brute1
	check(brute1.model.Parent == manager.agents.folder and manager.agents.folder.Parent == manager.runtime, 'Brute1 model resides inside AutomationAgents folder')
	check((brute1.floorPos - Scene.Brute1Spawn.Position).Magnitude < 1.0, 'Brute1 spawns at Brute1SpawnAnchor')
	for _, desc in brute1.model:GetDescendants() do
		if desc:IsA('BasePart') then
			check(desc.CanCollide == false and desc.CanTouch == false and desc.CanQuery == false, 'Brute1 part disables CanCollide/CanTouch/CanQuery: ' .. desc.Name)
			if desc == brute1.root then
				check(desc.Anchored == false and desc.Massless == false, 'Brute1 root is unanchored and has mass for KinematicMover')
			else
				check(desc.Anchored == false and desc.Massless == true, 'Brute1 limb/accessory unanchored & massless: ' .. desc.Name)
			end
		end
	end
	local moverAtt = brute1.root:FindFirstChild('KinematicMoverAttachment')
	local moverPos = brute1.root:FindFirstChild('KinematicMoverPosition')
	local moverOri = brute1.root:FindFirstChild('KinematicMoverOrientation')
	local moverAntiG = brute1.root:FindFirstChild('KinematicMoverAntiGravity')
	check(moverAtt ~= nil and moverAtt:IsA('Attachment'), 'Brute1 root has KinematicMoverAttachment')
	check(moverPos ~= nil and moverPos:IsA('AlignPosition') and moverPos.Mode == R.Enum.PositionAlignmentMode.OneAttachment and moverPos.RigidityEnabled == false, 'Brute1 root has soft OneAttachment AlignPosition')
	check(moverOri ~= nil and moverOri:IsA('AlignOrientation') and moverOri.Mode == R.Enum.OrientationAlignmentMode.OneAttachment and moverOri.RigidityEnabled == false, 'Brute1 root has soft OneAttachment AlignOrientation')
	check(moverAntiG ~= nil and moverAntiG:IsA('VectorForce'), 'Brute1 root has KinematicMoverAntiGravity VectorForce')

	-- 放置街区目标，验证击晕、搬运锁定防抢、合法路径进店门与投料入 chuteQueue
	local npc1 = makeStreetBody(manager, Vector3.new(-35, 23.0, -60), 0)
	local observedCarried = false
	local observedDoorway = false
	local observedChuteStand = false
	local rejectedPlayerSteal = false
	local liftStart: Vector3? = nil
	local liftFeet: Vector3? = nil
	local observedIntermediateLift = false
	local observedShoulderHandoff = false
	local observedBend = false

	local observedCarryWeaponIdle = false
	for _ = 1, 200 do
		B.now += 0.1
		manager:Update()
		if (brute1.state == 'LiftBody' or brute1.state == 'CarryToChute') and brute1.weaponIdleTrack and brute1.weaponIdleTrack.IsPlaying then
			observedCarryWeaponIdle = true
		end
		if npc1.location == 'BruteCarried' and not observedCarried then
			observedCarried = true
			check(brute1.state == 'LiftBody', 'Brute claims the body before walking to the chute')
			check((npc1.model.WorldPivot.Position - Vector3.new(-35, 23, -60)).Magnitude < 0.01, 'lift begins at the current world pose without a snap')
			liftStart = npc1.model.WorldPivot.Position
			liftFeet = brute1.floorPos
			check(npc1.hits >= Config.Npc.Street.StunHits and npc1.model:GetAttribute('BruteCarrier') == 'Brute1', 'Brute1 marks carried body with BruteCarrier')
			-- 确认客户端提示规则和服务端交互请求均拒绝玩家抢夺打手搬运中的白膜
			local snap = manager:Snapshot()
			local snapItems = {}
			for _, iv in snap.items do
				snapItems[iv.id] = iv
			end
			check(InteractionRules.Resolve(npc1.id, snap, snapItems, nil, { stored = 0, equipped = false }, {}) == nil, 'WorldInteractionRules hides pickup prompt while Brute carries body')
			root1.CFrame = CFrame.new(npc1.model.PrimaryPart.Position)
			root1.Position = npc1.model.PrimaryPart.Position
			table.clear(B.notices)
			manager:OnRequest(p1, { action = 'Interact', target = npc1.id, version = npc1.version })
			rejectedPlayerSteal = #B.notices == 1 and B.notices[1].notice.textId == 'ItemUnavailable'
		end
		if brute1.state == 'LiftBody' and liftStart and liftFeet then
			check(brute1.floorPos == liftFeet, 'Brute stays planted until the body reaches its shoulder')
			if brute1.model.WorldPivot.Position.Y < liftFeet.Y + Config.Automation.AgentRootHeight - 0.05 then observedBend = true end
			if npc1.carrySlot then
				check(npc1.model.WorldPivot.Position == liftStart, 'logical lift leaves authority stationary')
			end
			local liftHeight = B.Carry.LogicalPivot(npc1).Position.Y - liftStart.Y
			if liftHeight > 0.05 then observedIntermediateLift = true end
		end
		if brute1.state == 'CarryToChute' then
			if not observedShoulderHandoff then
				check(brute1.floorPos == liftFeet and B.Carry.LogicalPivot(npc1).Position.Y > (liftStart :: Vector3).Y, 'first carry frame has already completed the lift')
				observedShoulderHandoff = true
			end
			local p = brute1.floorPos
			if math.abs(p.Z - (-39.0)) < 1 and p.X >= -62.5 and p.X <= -55.5 then
				observedDoorway = true
			end
			if (p - Vector3.new(-58.8, 21.397, -37.25)).Magnitude < 0.75 then
				observedChuteStand = true
			end
		end
		if manager:ChuteCount() == 1 then
			break
		end
	end

	check(brute1.state == 'PostPickupCooldown' or brute1.state == 'CarryToChute' or manager:ChuteCount() == 1, 'Brute1 transitions cleanly after pickup')
	check(observedCarried and rejectedPlayerSteal, 'Brute1 stuns, carries and blocks player steal attempt')
	check(observedCarryWeaponIdle, 'Brute1 keeps right-hand weaponIdleTrack playing during LiftBody/CarryToChute')
	check(observedBend and observedIntermediateLift and observedShoulderHandoff, 'Brute1 bends, lifts the body across simulation steps and then carries it')
	check(observedDoorway and observedChuteStand, 'Brute1 carries body legally through NewShop_Noodles doorway to the new standing strip')
	check(manager:ChuteCount() == 1 and manager:PoolCount() == 0 and manager:ShelfCount() == 0, 'Brute1 deposits directly into chuteQueue with zero manual pool/shelf touch')
	check(manager.agents.targetLocks[npc1.id] == nil, 'Brute1 releases target lock after deposit')

	local hitBroadcasts = 0
	for _, n in B.broadcasts do
		if n.kind == 'Hit' and n.id == npc1.id then
			hitBroadcasts += 1
		end
	end
	check(hitBroadcasts == Config.Npc.Street.StunHits, 'Brute1 emits 3 authoritative Hit broadcasts during stun')
	manager:Destroy()
end

-- 木棍主目标与附带目标统一受距离、高度、朝向和遮挡限制。
do
	B.now = 180
	local manager = makeTestManager()
	local player, _, _, root = B.CreatePlayer(106, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	player:SetAttribute('Coins', 10000)
	manager:AddPlayer(player)
	check(manager:TryUnlockFacility(player, F.FastChute), 'unlock chute for Brute melee')
	root.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	check(manager:TryUnlockFacility(player, F.Brute1), 'unlock Brute for melee')
	local brute = manager.agents.brutes.Brute1
	local floor = Vector3.new(-20, 20, -60)
	local origin = floor + Vector3.new(0, Config.Automation.AgentRootHeight, 0)
	local function body(offset)
		return makeStreetBody(manager, origin + offset, 0)
	end
	local main = body(Vector3.new(0, 0, -6))
	local edge = body(Vector3.new(0, 0, -8))
	local far = body(Vector3.new(0, 0, -12))
	local high = body(Vector3.new(0, 7, -4))
	local behind = body(Vector3.new(0, 0, 4))
	local close = body(Vector3.new(0, 0, 2))
	local blocked = body(Vector3.new(2, 0, -4))
	local raycast = B.workspace.Raycast
	B.workspace.Raycast = function(self, start, direction, params)
		if (start + direction - blocked.model.UpperTorso.Position).Magnitude < 0.01 then
			return { Distance = 1 }
		end
		return raycast(self, start, direction, params)
	end
	brute.floorPos, brute.facing = floor, -Vector3.zAxis
	brute.state, brute.targetId = 'SeekTarget', main.id
	brute.waypoints, brute.waypointIndex = {}, 1
	brute.retargetAt = B.now + 10
	manager.agents.targetLocks[main.id] = brute.id
	local Agents = require('./AutomationAgents')
	Agents.Step(manager.agents, B.now)
	check(main.hits == 1 and edge.hits == 1, 'Brute hits its main target and a white body at exactly eight studs')
	check(far.hits == 0, 'Brute melee does not turn the player latency allowance into splash range')
	check(high.hits == 0 and behind.hits == 0, 'Brute melee rejects targets above the height limit or behind the swing')
	check(close.hits == 1 and blocked.hits == 0, 'Brute melee retains close all-direction hits and respects cover')

	B.PivotTo(main.model, CFrame.new(origin + Vector3.new(0, 0, -8.2)))
	Agents.Step(manager.agents, B.now + 0.1)
	check(main.hits == 1 and brute.floorPos.Z < floor.Z and not brute.isShootingTarget,
		'Brute immediately resumes chasing a target that retreats past eight studs during recovery')
	B.PivotTo(main.model, CFrame.new(origin + Vector3.new(0, 7, -4)))
	brute.floorPos, brute.facing = floor, -Vector3.zAxis
	brute.nextHitAt, brute.shootLockUntil = 0, 0
	Agents.Step(manager.agents, B.now + 0.2)
	check(main.hits == 1, 'Brute applies the height limit to the locked main target')
	B.workspace.Raycast = raycast
	manager:Destroy()
end

-- 3. A01 + A02 目标互锁防抢怪 & 玩家先手拾取让渡测试
do
	B.now = 200
	local manager = makeTestManager()
	local r6Arms = {}
	for _, name in { 'HellBrute_1', 'HellBrute_2' } do
		local template = B.ModelsFolder.Characters[name]
		template:FindFirstChildOfClass('Humanoid').RigType = R.Enum.HumanoidRigType.R6
		template.UpperTorso.Name = 'Torso'
		local arm = R.Instance.new('Part')
		arm.Name = 'Right Arm'
		arm.Parent = template
		table.insert(r6Arms, arm)
	end
	local p1, _, _, root1 = B.CreatePlayer(102, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	p1:SetAttribute('Coins', 20000)
	manager:AddPlayer(p1)
	manager:TryUnlockFacility(p1, F.FastChute)
	root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute1].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	manager:TryUnlockFacility(p1, F.Brute1)
	root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute2].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute2].TriggerZone.Position
	manager:TryUnlockFacility(p1, F.Brute2)
	for _, arm in r6Arms do
		local template = arm.Parent
		template:FindFirstChildOfClass('Humanoid').RigType = R.Enum.HumanoidRigType.R15
		template.Torso.Name = 'UpperTorso'
		arm:Destroy()
	end

	check(manager.agents.brutes.Brute1 ~= nil and manager.agents.brutes.Brute2 ~= nil, 'Both Brute1 and Brute2 spawned')
	check((manager.agents.brutes.Brute2.floorPos - Scene.Brute2Spawn.Position).Magnitude < 1.0, 'Brute2 spawns at Brute2SpawnAnchor')

	-- 3a. 唯一 1 名街区市民：只能由 1 名打手锁定追击，另一名待命，禁止双打手抢怪
	local solo = makeStreetBody(manager, Vector3.new(-20, 23.0, -62), 0)
	stepSeconds(manager, 0.2, 0.1)
	local b1, b2 = manager.agents.brutes.Brute1, manager.agents.brutes.Brute2
	for _, brute in { b1, b2 } do
		local slash = brute.tracks.slash
		check(slash and slash.id == 'rbxassetid://129967390', brute.id .. ' loads the R6 slash track')
		check(slash.Looped == false and slash.Priority == R.Enum.AnimationPriority.Action2,
			brute.id .. ' slash is a one-shot above the weapon hold')
	end
	local claimedCount = (if b1.targetId == solo.id then 1 else 0) + (if b2.targetId == solo.id then 1 else 0)
	check(claimedCount == 1, 'only one Brute claims solo street NPC while the other stays idle/unclaimed')
	local idleBrute = if b1.targetId == solo.id then b2 else b1
	check(idleBrute.targetId == nil and idleBrute.state == 'IdleAtPost', 'second Brute stays at post without contesting locked solo target')

	-- 3b. 玩家抢先击晕并扛起正在被追击的目标 -> 打手立刻释放互锁、绝不从玩家肩上抢人
	local activeBrute = if b1.targetId == solo.id then b1 else b2
	solo.hits = Config.Npc.Street.StunHits
	B.Carry.Take(solo, p1)
	stepSeconds(manager, 0.2, 0.1)
	check(solo.holder == p1 and solo.location == 'Carried', 'player retains carried body')
	check(activeBrute.targetId == nil and manager.agents.targetLocks[solo.id] == nil, 'Brute immediately releases lock when player picks up target')

	-- 3c. 两名街区市民同时存在：两名打手互锁分配不同目标，并行协同送入快速通道
	local tA = makeStreetBody(manager, Vector3.new(-30, 23.0, -60), 0)
	local tB = makeStreetBody(manager, Vector3.new(-10, 23.0, -62), 0)
	stepSeconds(manager, 0.2, 0.1)
	check(b1.targetId ~= nil and b2.targetId ~= nil and b1.targetId ~= b2.targetId, 'Brute1 and Brute2 lock distinct targets via interlock table')
	check(manager.agents.targetLocks[tA.id] ~= nil and manager.agents.targetLocks[tB.id] ~= nil, 'targetLocks tracks both distinct claims')

	stepSeconds(manager, 16.0 * bruteWindowScale, 0.1)
	check(manager:ChuteCount() == 2 and manager:PoolCount() == 0, 'both Brutes deposit their distinct targets into chuteQueue cleanly')

	local gun = R.Instance.new('Tool')
	gun.Name = GameData.GetBruteWeaponByLevel(2).model
	local handle = R.Instance.new('Part')
	handle.Name = 'Handle'
	handle.Parent = gun
	gun.Parent = B.ModelsFolder.Weapons
	for _, brute in { b1, b2 } do
		local swings = 0
		for _, notice in B.broadcasts do
			if notice.kind == 'Swing' and notice.actor == -brute.variant then
				swings += 1
			end
		end
		check(swings > 1 and brute.tracks.slash.playCount == swings, brute.id .. ' plays one slash per melee attack')
		manager:OnRequest(p1, {
			action = 'BruteUpgrade',
			bruteVariant = brute.variant,
			category = 'weapon',
			expectedNextLevel = 2,
		})
		check(brute.weaponLevel == 2, brute.id .. ' equips the upgraded ranged weapon')
		B.now += 0.2 -- 等待同一玩家的升级请求冷却
	end

	local b1Slashes, b2Slashes = b1.tracks.slash.playCount, b2.tracks.slash.playCount
	table.clear(B.broadcasts)
	makeStreetBody(manager, Vector3.new(-30, 23.0, -60), 0)
	makeStreetBody(manager, Vector3.new(-10, 23.0, -62), 0)
	stepSeconds(manager, 16.0 * bruteWindowScale, 0.1)
	local fired = {}
	for _, notice in B.broadcasts do
		if notice.kind == 'RemoteBulletsFired' and notice.bruteWeapon then
			fired[notice.actor] = true
		end
	end
	check(fired[-1] and fired[-2], 'both upgraded Brutes fire their ranged weapons')
	check(b1.tracks.slash.playCount == b1Slashes and b2.tracks.slash.playCount == b2Slashes,
		'ranged attacks do not play the R6 slash')
	gun:Destroy()
	manager:Destroy()
end

-- 4. 效率节拍对比：单打手 (~12s/人) vs 双打手并行协同 (~6s/人)
do
	local function simulateThroughput(enableSecondBrute)
		B.now = 300
		local manager = makeTestManager()
		local p1, _, _, root1 = B.CreatePlayer(103, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
		p1:SetAttribute('Coins', 20000)
		manager:AddPlayer(p1)
		manager:TryUnlockFacility(p1, F.FastChute)
		root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute1].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
		manager:TryUnlockFacility(p1, F.Brute1)
		if enableSecondBrute then
			root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute2].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute2].TriggerZone.Position
			manager:TryUnlockFacility(p1, F.Brute2)
		end

		local spawnOffsets = {
			Vector3.new(10, 23.0, -63),
			Vector3.new(10, 23.0, -63),
			Vector3.new(5, 23.0, -63),
			Vector3.new(15, 23.0, -63),
			Vector3.new(0, 23.0, -63),
			Vector3.new(20, 23.0, -63),
		}
		local spawnCursor = 0
		local prevSpawn = B.NPC.Spawn
		B.NPC.Spawn = function()
			spawnCursor = (spawnCursor % #spawnOffsets) + 1
			return makeStreetBody(manager, spawnOffsets[spawnCursor], 0)
		end

		for i = 1, Config.Npc.Street.Population do
			makeStreetBody(manager, spawnOffsets[(i - 1) % #spawnOffsets + 1], 0)
		end

		local duration = 48.0
		stepSeconds(manager, duration, 0.1)
		local produced = manager:ChuteCount()
		B.NPC.Spawn = prevSpawn
		manager:Destroy()
		return produced, duration / math.max(1, produced)
	end

	-- 固定旧节拍基准，仅在本段比较单双打手吞吐量。
	local walkSpeed = Config.Automation.Brute.WalkSpeed
	Config.Automation.Brute.WalkSpeed = baselineAgentSpeed
	local singleCount, singleSecPerBody = simulateThroughput(false)
	local dualCount, dualSecPerBody = simulateThroughput(true)
	Config.Automation.Brute.WalkSpeed = walkSpeed
	check(singleCount >= 3 and singleSecPerBody >= 9.0 and singleSecPerBody <= 15.0,
		'single Brute cadence matches ~12s/person (got ' .. string.format('%.2fs/body, count=%d', singleSecPerBody, singleCount) .. ')')
	check(dualCount >= 6 and dualSecPerBody >= 4.0 and dualSecPerBody <= 8.0 and dualCount >= singleCount * 1.7,
		'dual Brutes parallel synergy matches ~6s/person (got ' .. string.format('%.2fs/body, count=%d', dualSecPerBody, dualCount) .. ')')
end

local function unlockClerkLine(manager, player, root)
	for _, facilityId in { F.FastChute, F.AutoRune, F.AutoSmelter, F.AutoClerk } do
		if not manager:IsFacilityUnlocked(facilityId) then
			local position = Scene.UnlockPads[facilityId].TriggerZone.Position
			root.CFrame = CFrame.new(position)
			root.Position = position
			check(manager:TryUnlockFacility(player, facilityId), 'unlock clerk production line facility ' .. facilityId)
		end
	end
end

-- 5. MaximumBodies 配额隔离 + Destroy / scope:Destroy() 彻底清理模型与连接
do
	B.now = 400
	local manager = makeTestManager()
	local p1, _, _, root1 = B.CreatePlayer(104, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	p1:SetAttribute('Coins', 30000)
	manager:AddPlayer(p1)
	manager:TryUnlockFacility(p1, F.FastChute)
	root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute1].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	manager:TryUnlockFacility(p1, F.Brute1)
	root1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute2].TriggerZone.Position); root1.Position = Scene.UnlockPads[F.Brute2].TriggerZone.Position
	manager:TryUnlockFacility(p1, F.Brute2)
	unlockClerkLine(manager, p1, root1)

	local agentsState = manager.agents
	local b1Model = agentsState.brutes.Brute1.model
	local b2Model = agentsState.brutes.Brute2.model
	local clerkModel = agentsState.clerk.model

	-- 创建 2 具 BruteCarried 态白膜 + (MaximumBodies - 1) 具普通白膜 -> 仍应允许街区刷怪
	for _ = 1, 2 do
		makeManualBody(manager, 'Unpainted', 'BruteCarried')
	end
	for _ = 1, Config.Npc.Street.MaximumBodies - 1 do
		makeManualBody(manager, 'Unpainted', 'Ground')
	end
	local spawned = 0
	local prevSpawn = B.NPC.Spawn
	B.NPC.Spawn = function()
		spawned += 1
		return nil
	end
	B.now += 5
	manager.nextUpdate = 0
	manager.nextSpawn = 0
	manager:Update()
	B.NPC.Spawn = prevSpawn
	check(spawned == 1, 'AI models and BruteCarried bodies do not consume Config.Npc.Street.MaximumBodies street spawn quota')

	manager:Destroy()
	check(agentsState.destroyed == true and b1Model.Parent == nil and b2Model.Parent == nil and clerkModel.Parent == nil,
		'ProcessingManager.Destroy destroys all AI models and marks state destroyed')
	check(next(agentsState.targetLocks) == nil and next(agentsState.brutes) == nil and agentsState.clerk == nil,
		'ProcessingManager.Destroy clears all AI references and targetLocks')

	-- 单独验证直接销毁 manager.scope 时也能彻底销毁 AI 模型
	B.now = 450
	local mScope = makeTestManager()
	local ps, _, _, roots = B.CreatePlayer(105, Scene.UnlockPads[F.AutoClerk].TriggerZone.Position)
	ps:SetAttribute('Coins', 20000)
	mScope:AddPlayer(ps)
	unlockClerkLine(mScope, ps, roots)
	local clerkRef = mScope.agents.clerk.model
	check(clerkRef.Parent ~= nil, 'AutoClerk spawned before scope destroy')
	mScope.scope:Destroy()
	check(clerkRef.Parent == nil, 'scope:Destroy() destroys owned AI models cleanly')
end

-- A05 混合批次与延迟提交
do
	B.now = 450
	local manager, coinsEarned = makeTestManager()
	local pActive1, _, _, root = B.CreatePlayer(207, Scene.UnlockPads[F.AutoClerk].TriggerZone.Position)
	pActive1:SetAttribute('Coins', 25000)
	manager:AddPlayer(pActive1)
	unlockClerkLine(manager, pActive1, root)
	local clerk = manager.agents.clerk
	manager.shelfCounts[1] = 5
	-- 交付被拒绝时保持整个批次，恢复后只结算一次。
	local host = manager.agents.host
	local original = host.beginCustomerTrade
	local attempts = 0
	host.beginCustomerTrade = function()
		attempts += 1
		return false
	end
	manager.customer.phase = "Ready"
	local before = coinsEarned[pActive1] or 0
	manager.autoShelfCounts[1] = 7
	manager.autoShelfCounts[2] = 2
	manager.autoShelfCounts[3] = 1
	stepSeconds(manager, 17)
	local token = clerk.model:GetAttribute("ClerkCargo")
	check(attempts >= 2 and clerk.carryingPotions == 10, "A05 retries the original ten-item batch")
	check(token and token:match(":10:1,2,3,1,2,1$"), "six display slots preserve minority qualities")
	check(manager:AutoShelfCount() == 0 and (coinsEarned[pActive1] or 0) == before, "no payment during retries")
	host.beginCustomerTrade = original
	stepSeconds(manager, 16)
	local expected = 7 * GameData.GetPotionSellPrice(1) + 2 * GameData.GetPotionSellPrice(2) + GameData.GetPotionSellPrice(3)
	check(coinsEarned[pActive1] == before + expected, "one payment for all ten mixed items")
	check(not clerk.model:GetAttribute("ClerkCargo") and clerk.carryingPotions == 0, "cargo clears after acceptance")
	check(manager:ShelfCount() == 5 and manager:PoolCount() == 0, "retry does not consume manual inventory")
	manager.scope:Destroy()
end

-- 6. A05 自动售货员自动全额结算、活跃玩家过滤 & 严格双线隔离（全链路联动）
do
	B.now = 500
	local inactivePlayer = nil
	local manager, coinsEarned = makeTestManager(function(p)
		return p ~= inactivePlayer
	end)
	local pActive1, _, _, rootA1 = B.CreatePlayer(201, Scene.UnlockPads[F.AutoClerk].TriggerZone.Position)
	local pActive2 = B.CreatePlayer(202, Vector3.zero)
	local pLeft = B.CreatePlayer(203, Vector3.zero)
	inactivePlayer = pLeft
	pActive1:SetAttribute('Coins', 25000)
	manager:AddPlayer(pActive1)
	manager:AddPlayer(pActive2)
	manager.players[pActive2].levels.sellBonus = 5
	manager:AddPlayer(pLeft)

	unlockClerkLine(manager, pActive1, rootA1)
	local clerk = manager.agents.clerk
	check(clerk ~= nil and (clerk.floorPos - Scene.ClerkSpawn.Position).Magnitude < 1.0, 'AutoClerk spawns at ClerkSpawnAnchor')
	check(not clerk.model:FindFirstChildOfClass("Humanoid") and math.abs(clerk.hoverHeight-1.2)<.001, "A05 uses hover rig")
	for _, desc in clerk.model:GetDescendants() do
		if desc:IsA('BasePart') then
			check(desc.CanCollide == false and desc.CanTouch == false and desc.CanQuery == false, 'AutoClerk parts disable collision/query: ' .. desc.Name)
		end
	end

	-- 手动线放 2 具存放池白膜 + 5 瓶手动药水架库存，自动药水架为空 -> AutoClerk 绝不触碰手动线
	makeManualBody(manager, 'Unpainted', 'Pool')
	table.insert(manager.pool, 'manual-p1')
	table.insert(manager.poolOverflowQualities, GameData.DefaultWhiteBodyId)
	manager.shelfCounts[GameData.DefaultWhiteBodyId] = 5

	stepSeconds(manager, 10.0, 0.1)
	check(clerk.state == 'IdleAtStation' and clerk.carryingPotions == 0, 'AutoClerk stays idle when autoShelfCount == 0 despite manual shelf having 5 potions')
	check(manager:ShelfCount() == 5 and manager:PoolCount() == 2, 'manual shelf and pool remain untouched')
	check((coinsEarned[pActive1] or 0) == 0 and (coinsEarned[pActive2] or 0) == 0, 'no coins awarded from manual shelf')

	-- 往自动药水架放入 4 瓶自动药水 -> AutoClerk 前往取走全部 4 瓶并在 Sigil 结算给全服活跃玩家，随后返回待命
	manager.autoShelfCounts[GameData.DefaultWhiteBodyId] = 4
	local autoShelfVerBefore = manager.stationVersions.AutoShelf
	table.clear(B.notices)

	check(B.ModelsFolder.Items:FindFirstChild('Potion') ~= nil, 'Models.Items.Potion exists for AutoClerk dynamic cloning')
	local sawZeroRack = false
	local sawHeldPotion = false
	local sawReturnedIdle = false
	for _ = 1, math.ceil(150 * clerkWindowScale) do
		B.now += 0.1
		manager:Update()
		if manager:AutoShelfCount() == 0 and next(manager:Snapshot().autoShelfItems or {}) == nil and clerk.state == 'GoToSigil' then
			sawZeroRack = true
			local cargo = clerk.model:GetAttribute("ClerkCargo")
			if cargo and cargo:match(":4:1,1,1,1$") and not clerk.model:FindFirstChild("HeldPotion") then
				sawHeldPotion = true
			end
		end
		if sawZeroRack and clerk.state == 'IdleAtStation' and (clerk.floorPos - Scene.ClerkSpawn.Position).Magnitude < 1.0 then
			sawReturnedIdle = true
			break
		end
	end

	check(sawZeroRack, 'AutoClerk clears the auto shelf count and presentation at AutoShelfPickupAnchor')
	check(sawHeldPotion, 'A05 replicates the four item cargo without server props')
	check(clerk.model:GetAttribute('ClerkCargo') == nil and clerk.model:FindFirstChild('HeldPotion') == nil, 'AutoClerk clears cargo after delivery')
	check(manager.stationVersions.AutoShelf > autoShelfVerBefore, 'AutoClerk pickup increments AutoShelf station version and broadcasts Changed')
	check(sawReturnedIdle, 'AutoClerk returns to ClerkSpawnAnchor IdleAtStation after delivery')
	local rewardPrice = GameData.GetPotionSellPrice()
	check(coinsEarned[pActive1] == 4 * rewardPrice and coinsEarned[pActive2] == 8 * rewardPrice,
		'AutoClerk applies each recipient multiplier via AddCoins')
	check((coinsEarned[pLeft] or 0) == 0, 'AutoClerk skips inactive player')
	check(manager:ShelfCount() == 5 and manager:PoolCount() == 2, 'strict isolation: manual ShelfCount(5) and PoolCount(2) remain untouched')

	local awardedCount1, awardedCount2 = 0, 0
	for _, entry in B.notices do
		if entry.notice.kind == 'Message' and entry.notice.textId == 'CoinsAwarded' and entry.notice.textArgs then
			if entry.player == pActive1 and entry.notice.textArgs[1] == NumberExtension.FormatBigNumberAA(4 * rewardPrice) then
				awardedCount1 += 1
			elseif entry.player == pActive2 and entry.notice.textArgs[1] == NumberExtension.FormatBigNumberAA(8 * rewardPrice) then
				awardedCount2 += 1
			end
		end
	end
	check(awardedCount1 == 1 and awardedCount2 == 1, 'AutoClerk sends CoinsAwarded notification to every active player')

	-- 6b. A00~A05 全套全自动流水线端到端闭环验证（打手抓人 -> 井口 -> 自动画符 -> 自动炼化 -> 自动售货员发钱，手动线全程零损耗）
	rootA1.CFrame = CFrame.new(Scene.UnlockPads[F.Brute1].TriggerZone.Position); rootA1.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	check(manager:TryUnlockFacility(pActive1, F.Brute1), 'unlock A01 for full pipeline')

	makeStreetBody(manager, Vector3.new(-35, 23.0, -60), 0)
	stepSeconds(manager, 26.0 * math.max(bruteWindowScale, clerkWindowScale), 0.1)
	check(coinsEarned[pActive1] == 5 * rewardPrice and coinsEarned[pActive2] == 10 * rewardPrice,
		'full A00->A01->A03->A04->A05 pipeline applies personal payout for one street NPC')
	check(manager:ShelfCount() == 5 and manager:PoolCount() == 2,
		'manual shelf and pool remain completely untouched across full automation pipeline')
	-- 6c. 补齐打手 Trail 拖车锚定与客户端统一驱动车轮回归（ISSUE-20261202-01）
	local trailTemplate = R.Instance.new('Model')
	trailTemplate.Name = 'CarryRig_T2'
	trailTemplate:SetAttribute('CarryMode', 'Trail')
	trailTemplate:SetAttribute('TrailDistance', 4.5)
	trailTemplate:SetAttribute('GroundOffset', 0)
	trailTemplate:SetAttribute('WheelRadius', 0.5)
	local trailRoot = R.Instance.new('Part')
	trailRoot.Name = 'RootPart'
	trailRoot.Anchored = true
	trailRoot.Parent = trailTemplate
	trailTemplate.PrimaryPart = trailRoot
	local wheelPart = R.Instance.new('Part')
	wheelPart.Name = 'Wheel_1'
	wheelPart.Anchored = true
	wheelPart.Parent = trailTemplate
	local wheelMotor = R.Instance.new('Motor6D')
	wheelMotor.Name = 'WheelMotor_1'
	wheelMotor.Part0 = trailRoot
	wheelMotor.Part1 = wheelPart
	wheelMotor.C1 = CFrame.identity
	wheelMotor.Parent = trailRoot
	trailTemplate.Parent = B.ModelsFolder.CarryRigs

	local carryToolLevel = 3
	check(GameData.GetBruteCarryToolByLevel(carryToolLevel).model == 'CarryRig_T2', 'Brute carry lv3 uses Trail CarryRig_T2')
	pActive1:SetAttribute('Coins', 100000)
	manager:OnRequest(pActive1, {
		action = 'BruteUpgrade',
		bruteVariant = 1,
		category = 'carryTool',
		expectedNextLevel = 2,
	})
	B.now += 0.2
	manager:OnRequest(pActive1, {
		action = 'BruteUpgrade',
		bruteVariant = 1,
		category = 'carryTool',
		expectedNextLevel = 3,
	})
	local brute1Rig = manager.agents.brutes.Brute1.carryRig
	check(brute1Rig ~= nil and brute1Rig.PrimaryPart ~= nil, 'Brute1 spawns Trail carryRig at level 3')
	check(brute1Rig.PrimaryPart.Anchored == false and brute1Rig.PrimaryPart.Massless == false, 'Trail carryRig PrimaryPart uses unanchored KinematicMover root')
	check(brute1Rig.PrimaryPart:FindFirstChild('KinematicMoverPosition') ~= nil and brute1Rig.PrimaryPart:FindFirstChild('KinematicMoverOrientation') ~= nil, 'Trail carryRig PrimaryPart attaches KinematicMoverPosition and KinematicMoverOrientation')
	local rigWheel = brute1Rig:FindFirstChild('Wheel_1')
	check(rigWheel ~= nil and rigWheel.Anchored == false and rigWheel.Massless == true, 'Trail carryRig wheel parts stay unanchored & massless for Motor6D spin')
	local rigMotor = brute1Rig.PrimaryPart:FindFirstChild('WheelMotor_1')
	check(rigMotor ~= nil and rigMotor.C1 == CFrame.identity, 'Trail carryRig WheelMotor_1 starts at identity')

	makeStreetBody(manager, Vector3.new(-35, 23.0, -60), 0)
	stepSeconds(manager, 1.0, 0.1)
	check(rigMotor.C1 == CFrame.identity, 'Server AutomationAgents.Step does not write WheelMotor_1.C1')

	local ClientCarryCart = require('./ClientCarryCart')
	local prevFindFirstChild = B.workspace.FindFirstChild
	B.workspace.FindFirstChild = function(_, name, recursive)
		if recursive and name == 'AutomationAgents' then
			return manager.agents.folder
		end
		return prevFindFirstChild(B.workspace, name)
	end
	ClientCarryCart.Step(0.05) -- 首帧记录位置，不旋转
	check(rigMotor.C1 == CFrame.identity, 'ClientCarryCart first sample records initial Brute cart position without spinning')
	local rootCFrame = brute1Rig.PrimaryPart.CFrame
	brute1Rig.PrimaryPart.CFrame = rootCFrame + rootCFrame.LookVector * 1.0
	ClientCarryCart.Step(0.05)
	local spunC1 = rigMotor.C1
	check(spunC1 ~= CFrame.identity, 'ClientCarryCart spins Brute Trail wheel on movement')
	ClientCarryCart.Step(0.05)
	check(rigMotor.C1 == spunC1, 'ClientCarryCart does not rewrite WheelMotor_1.C1 when Brute cart is stationary')
	B.workspace.FindFirstChild = prevFindFirstChild

	trailTemplate:Destroy()
	manager:Destroy()
end

-- 7. KinematicMover 单元测试：普通步进更新目标、超阈值瞬切清零速度、销毁释放约束
do
	local KinematicMover = require('./KinematicMover')
	local m = R.Instance.new('Model')
	local p = R.Instance.new('Part')
	p.Name = 'Root'
	p.Anchored = true
	p.Parent = m
	m.PrimaryPart = p
	m.Parent = B.district

	local startCf = CFrame.new(0, 5, 0)
	local mover = KinematicMover.Attach(m, p, startCf, { snapDistance = 12 })
	check(p.Anchored == false and p.Massless == false, 'KinematicMover.Attach sets root unanchored and non-massless')
	check(mover.alignPos.Position == startCf.Position, 'KinematicMover.Attach initializes alignPos')

	local nearCf = CFrame.new(3, 5, 0) * CFrame.Angles(0, 0.5, 0)
	mover:SetTarget(nearCf)
	check((mover.alignPos.Position - nearCf.Position).Magnitude < 1e-4, 'KinematicMover.SetTarget updates alignPos within snapDistance')
	check((mover.alignOri.CFrame.LookVector - nearCf.LookVector).Magnitude < 1e-4 and (mover.alignOri.CFrame.RightVector - nearCf.RightVector).Magnitude < 1e-4, 'KinematicMover.SetTarget updates alignOri within snapDistance')

	pcall(function()
		p.AssemblyLinearVelocity = Vector3.new(10, 0, 0)
	end)
	local farCf = CFrame.new(50, 5, 0)
	mover:SetTarget(farCf)
	check((p.Position - farCf.Position).Magnitude < 0.01, 'KinematicMover.SetTarget snaps immediately beyond snapDistance')
	local okVel, linVel = pcall(function()
		return p.AssemblyLinearVelocity
	end)
	if okVel then
		check(linVel == Vector3.zero, 'KinematicMover.Snap zeroes AssemblyLinearVelocity')
	end

	mover:Destroy()
	check(p:FindFirstChild('KinematicMoverPosition') == nil and p:FindFirstChild('KinematicMoverOrientation') == nil and p:FindFirstChild('KinematicMoverAntiGravity') == nil and p:FindFirstChild('KinematicMoverAttachment') == nil, 'KinematicMover.Destroy removes all constraints')
	m:Destroy()
end

-- 打手商店在首个打手解锁后出现，重开后可再次解锁。
do
	local shop = R.Instance.new('Model')
	shop.Name = 'BruteShop'
	shop.Parent = Scene.AutomationLine
	local facade = R.Instance.new('Part')
	facade.Transparency = 0.25
	facade.CanCollide = true
	facade.Parent = shop
	local anchor = R.Instance.new('Part')
	anchor.Name = 'InteractionAnchor'
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor.Parent = shop
	local prompt = R.Instance.new('ProximityPrompt')
	prompt.Name = 'ShopPrompt'
	prompt.Enabled = true
	prompt.Parent = anchor

	local manager = makeTestManager()
	local player, _, _, root = B.CreatePlayer(651, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	player:SetAttribute('Coins', 10000)
	manager:AddPlayer(player)
	local function unlock(facilityId)
		root.Position = Scene.UnlockPads[facilityId].TriggerZone.Position
		root.CFrame = CFrame.new(root.Position)
		check(manager:TryUnlockFacility(player, facilityId), 'unlock facility for BruteShop: ' .. facilityId)
	end

	manager:InitFacilityWorldState()
	check(facade.Transparency == 1 and not facade.CanCollide and not prompt.Enabled, 'BruteShop starts hidden and disabled')
	unlock(F.FastChute)
	check(facade.Transparency == 1 and not prompt.Enabled, 'non-brute facility does not reveal BruteShop')
	unlock(F.Brute1)
	check(facade.Transparency == 0.25 and facade.CanCollide and prompt.Enabled, 'first brute restores BruteShop appearance and interaction')
	check(anchor.Transparency == 1 and not anchor.CanCollide, 'revealing BruteShop preserves its invisible anchor')
	unlock(F.Brute2)
	check(facade.Transparency == 0.25 and prompt.Enabled, 'second brute keeps BruteShop visible')
	local resetDoor = B.Door.Reset
	B.Door.Reset = function() end
	manager:ResetSession()
	B.Door.Reset = resetDoor
	check(facade.Transparency == 1 and not facade.CanCollide and not prompt.Enabled, 'reset hides and disables BruteShop again')
	unlock(F.FastChute)
	unlock(F.Brute1)
	check(facade.Transparency == 0.25 and facade.CanCollide and prompt.Enabled, 'BruteShop can be unlocked again after reset')
	shop:Destroy()
end

-- 8. 打手拾取后冷却状态机与配置开关回归测试
do
	B.now = 500
	local origCd = Config.Automation.Brute.PickupCooldownSeconds
	Config.Automation.Brute.PickupCooldownSeconds = 3.0
	local manager = makeTestManager()
	local player, _, _, root = B.CreatePlayer(701, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	player:SetAttribute('Coins', 10000)
	manager:AddPlayer(player)
	check(manager:TryUnlockFacility(player, F.FastChute), 'unlock chute for cooldown test')
	root.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	check(manager:TryUnlockFacility(player, F.Brute1), 'unlock Brute1 for cooldown test')
	local brute = manager.agents.brutes.Brute1
	local body1 = makeStreetBody(manager, Vector3.new(-35, 23.0, -60), Config.Npc.Street.StunHits)
	local body2 = makeStreetBody(manager, Vector3.new(-33, 23.0, -60), 0)
	local Agents = require('./AutomationAgents')
	brute.floorPos = Vector3.new(-35, 20.08, -60)
	brute.facing = -Vector3.zAxis
	brute.waypoints, brute.waypointIndex = {}, 1
	brute.state = 'SeekTarget'
	brute.targetId = body1.id
	brute.pickupReadyAt = 0
	manager.agents.targetLocks[body1.id] = brute.id

	Agents.Step(manager.agents, B.now)
	check(brute.state == 'LiftBody', 'cooldown test enters LiftBody first')
	local planted = brute.floorPos
	local enteredCd = false
	for _ = 1, 20 do
		B.now += 0.1
		Agents.Step(manager.agents, B.now)
		if brute.state == 'PostPickupCooldown' then
			enteredCd = true
			break
		end
	end
	check(enteredCd, 'Brute1 enters PostPickupCooldown after lift finishes')
	check(brute.targetId == nil and body2.hits == 0, 'Brute1 holds no lock and does not attack next body when entering cooldown')
	local cdStartedAt = B.now
	while B.now < cdStartedAt + 2.5 do
		B.now += 0.1
		Agents.Step(manager.agents, B.now)
		check(brute.state == 'PostPickupCooldown', 'Brute1 stays in PostPickupCooldown before timer expires')
		check((brute.floorPos - planted).Magnitude < 0.01, 'Brute1 stays stationary during cooldown')
		check(brute.targetId == nil and body2.hits == 0, 'Brute1 does not target or hit next body during cooldown')
	end
	for _ = 1, 10 do
		B.now += 0.1
		Agents.Step(manager.agents, B.now)
		if brute.state ~= 'PostPickupCooldown' then
			break
		end
	end
	check(brute.state == 'CarryToChute', 'Lv1 full-capacity Brute1 leaves cooldown to CarryToChute')
	manager:Destroy()

	-- 验证 PickupCooldownSeconds = 0 时跳过冷却直接衔接后续状态
	B.now = 600
	Config.Automation.Brute.PickupCooldownSeconds = 0
	local manager2 = makeTestManager()
	local p2, _, _, root2 = B.CreatePlayer(702, Scene.UnlockPads[F.FastChute].TriggerZone.Position)
	p2:SetAttribute('Coins', 10000)
	manager2:AddPlayer(p2)
	check(manager2:TryUnlockFacility(p2, F.FastChute), 'unlock chute for zero cooldown test')
	root2.Position = Scene.UnlockPads[F.Brute1].TriggerZone.Position
	check(manager2:TryUnlockFacility(p2, F.Brute1), 'unlock Brute1 for zero cooldown test')
	local brute2 = manager2.agents.brutes.Brute1
	local bZero = makeStreetBody(manager2, Vector3.new(-35, 23.0, -60), Config.Npc.Street.StunHits)
	brute2.floorPos = Vector3.new(-35, 20.08, -60)
	brute2.facing = -Vector3.zAxis
	brute2.waypoints, brute2.waypointIndex = {}, 1
	brute2.state = 'SeekTarget'
	brute2.targetId = bZero.id
	brute2.pickupReadyAt = 0
	manager2.agents.targetLocks[bZero.id] = brute2.id
	for _ = 1, 20 do
		B.now += 0.1
		Agents.Step(manager2.agents, B.now)
		check(brute2.state ~= 'PostPickupCooldown', 'zero cooldown skips PostPickupCooldown')
		if brute2.state == 'CarryToChute' then
			break
		end
	end
	check(brute2.state == 'CarryToChute', 'zero cooldown directly transitions to CarryToChute')
	manager2:Destroy()
	Config.Automation.Brute.PickupCooldownSeconds = origCd
end

-- 9. A05 自动售货员仅在商人就绪时出发取货、携货返航与合并补拿回归测试
do
	B.now = 700
	local manager, coinsEarned = makeTestManager()
	local p1, _, _, root1 = B.CreatePlayer(801, Scene.UnlockPads[F.AutoClerk].TriggerZone.Position)
	p1:SetAttribute('Coins', 25000)
	manager:AddPlayer(p1)
	unlockClerkLine(manager, p1, root1)
	local clerk = manager.agents.clerk
	local Agents = require('./AutomationAgents')

	-- 9a. 商人未就绪且自动货架有货时，机器人停留在 IdleAtStation，不取货
	manager.customer.phase = 'Waiting'
	manager.customer.phaseEnds = B.now + 30
	manager.autoShelfCounts[1] = 2
	stepSeconds(manager, 2.0, 0.1)
	check(clerk.state == 'IdleAtStation' and clerk.carryingPotions == 0 and manager:AutoShelfCount() == 2,
		'A05 stays IdleAtStation while customer is not Ready')

	-- 9b. 商人就绪后进入 GoToAutoShelf；途中商人离开仍完成取货，随后直接携货 ReturnToStation -> IdleAtStation
	manager.customer.phase = 'Ready'
	manager.customer.phaseEnds = 0
	B.now += 0.1
	Agents.Step(manager.agents, B.now)
	check(clerk.state == 'GoToAutoShelf', 'A05 departs to auto shelf once customer is Ready')
	manager.customer.phase = 'Leaving'
	manager.customer.phaseEnds = B.now + 30
	local sawReturnWithCargo = false
	local returnedIdleWithCargo = false
	for _ = 1, math.ceil(100 * clerkWindowScale) do
		B.now += 0.1
		Agents.Step(manager.agents, B.now)
		if clerk.state == 'ReturnToStation' and clerk.carryingPotions == 2 then
			sawReturnWithCargo = true
		end
		if sawReturnWithCargo and clerk.state == 'IdleAtStation' then
			returnedIdleWithCargo = true
			break
		end
	end
	local firstBatchValue = 2 * GameData.GetPotionSellPrice(1)
	check(sawReturnWithCargo and returnedIdleWithCargo, 'A05 finishes pickup after customer leaves and returns home carrying cargo')
	check(manager:AutoShelfCount() == 0 and clerk.carryingPotions == 2 and clerk.carryingBaseValue == firstBatchValue,
		'A05 keeps first batch value and clears shelf after mid-approach departure')
	local firstCargo = clerk.model:GetAttribute('ClerkCargo')
	check(firstCargo ~= nil and firstCargo:match(':2:'), 'A05 keeps ClerkCargo attribute while waiting with cargo')
	check((coinsEarned[p1] or 0) == 0, 'A05 does not submit while customer is not Ready')

	-- 9c. 携货待机期间新商人就绪且货架有新药水时，先补拿合并再一次性提交全额
	manager.autoShelfCounts[2] = 3
	manager.customer.phase = 'Waiting'
	manager.customer.phaseEnds = B.now + 30
	stepSeconds(manager, 1.0, 0.1)
	check(clerk.state == 'IdleAtStation' and clerk.carryingPotions == 2 and manager:AutoShelfCount() == 3,
		'A05 keeps waiting with cargo when new stock arrives while customer is absent')

	manager.customer.phase = 'Ready'
	manager.customer.phaseEnds = 0
	B.now += 0.1
	Agents.Step(manager.agents, B.now)
	check(clerk.state == 'GoToAutoShelf', 'A05 goes to shelf to merge new stock before submitting')
	local sawMerged = false
	for _ = 1, math.ceil(150 * clerkWindowScale) do
		B.now += 0.1
		manager:Update()
		if clerk.state == 'GoToSigil' and clerk.carryingPotions == 5 then
			local mergedValue = 2 * GameData.GetPotionSellPrice(1) + 3 * GameData.GetPotionSellPrice(2)
			check(clerk.carryingBaseValue == mergedValue, 'A05 merges base value across batches')
			local mergedCargo = clerk.model:GetAttribute('ClerkCargo')
			check(mergedCargo ~= nil and mergedCargo:match(':5:'), 'A05 updates ClerkCargo total count after merge')
			sawMerged = true
			break
		end
	end
	check(sawMerged, 'A05 merged both batches and headed to sigil')

	-- 9d. 在 GoToSigil 飞往召唤阵途中商人离开时，立即切回 ReturnToStation 携货返航，不提交、不清空货物
	manager.customer.phase = 'Leaving'
	manager.customer.phaseEnds = B.now + 30
	B.now += 0.1
	Agents.Step(manager.agents, B.now)
	check(clerk.state == 'ReturnToStation' and clerk.carryingPotions == 5, 'A05 immediately aborts GoToSigil to ReturnToStation when customer leaves')
	check(clerk.model:GetAttribute('ClerkCargo') ~= nil and (coinsEarned[p1] or 0) == 0,
		'A05 keeps cargo intact and skips payout on GoToSigil abort')
	for _ = 1, math.ceil(100 * clerkWindowScale) do
		B.now += 0.1
		Agents.Step(manager.agents, B.now)
		if clerk.state == 'IdleAtStation' then
			break
		end
	end
	check(clerk.state == 'IdleAtStation' and clerk.carryingPotions == 5, 'A05 returns to IdleAtStation still holding merged cargo')

	-- 再次就绪且货架为空时，直接携带合并存货前往召唤阵一次性结算全额
	manager.customer.phase = 'Ready'
	manager.customer.phaseEnds = 0
	B.now += 0.1
	Agents.Step(manager.agents, B.now)
	check(clerk.state == 'GoToSigil', 'A05 goes straight to sigil when customer is Ready and shelf is empty')
	stepSeconds(manager, 15.0 * clerkWindowScale, 0.1)
	local expectedTotal = 2 * GameData.GetPotionSellPrice(1) + 3 * GameData.GetPotionSellPrice(2)
	check(coinsEarned[p1] == expectedTotal and clerk.carryingPotions == 0 and clerk.model:GetAttribute('ClerkCargo') == nil,
		'A05 submits full merged batch once customer returns')
	manager:Destroy()
end

print('PASS: M4 automation checks =', checks)
