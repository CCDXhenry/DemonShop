-- 工位可视距离、跨玩家药水隔离、死亡重生保护、重生连接作用域与循环音效回归
local R = require('@lune/roblox')
local fs = require('@lune/fs')
local CFrame, Vector3, Instance, Enum = R.CFrame, R.Vector3, R.Instance, R.Enum
local B = require('./StationPotionBoundary')
local AltarFurnace = require('./AltarFurnaceView')
local Config = require('./GameConfig')
local GameData = require('./GameData')
local Physics = require('./PhysicsConfig')
local Scene = require('./StationScene')
local Manager = require('./StationProcessingManager')
local CorpseEggEvent = require('./StationCorpseEggEvent')
local HorrorZones = require('./StationHorrorZoneService')
local Movement = require('./PersonalMovement')
local Replication = require('./StationReplication')
local SoundTool = require('./StationSoundTool')

local checks = 0
local function check(cond, msg)
	assert(cond, msg)
	checks += 1
end

-- M5：直接执行权威角色移动规则，仅替换物理和属性边界。
do
	local hum = {Health = 100, WalkSpeed = 999}
	local root = {
		Anchored = false, Position = Vector3.zero, CFrame = CFrame.identity,
		AssemblyLinearVelocity = Vector3.new(16, 0, 0),
		IsA = function(_, name) return name == 'BasePart' end,
	}
	local attrs = {}
	local character = {
		FindFirstChildOfClass = function() return hum end,
		FindFirstChild = function() return root end,
		SetAttribute = function(_, key, value) attrs[key] = value end,
	}
	local state = Movement.New()
	Movement.Step(state, character, 1, false, 0, 0)
	check(hum.WalkSpeed == 16, 'server restores the lawful walk speed')
	state.wanted = true
	Movement.Step(state, character, 1, false, 0.1, 0.1)
	check(hum.WalkSpeed == 22 and attrs.PersonalSprinting and state.stamina < 100, 'sprint moves faster and consumes stamina')
	for tick = 2, 41 do Movement.Step(state, character, 1, false, tick * 0.1, 0.1) end
	check(state.exhausted and hum.WalkSpeed == 16, 'exhaustion forces walking')
	state.wanted = false
	for tick = 42, 60 do Movement.Step(state, character, 1, false, tick * 0.1, 0.1) end
	check(not state.exhausted and state.stamina >= Config.Player.Sprint.restartStamina, 'stamina recharges and permits another sprint')
	state.wanted = true
	Movement.Step(state, character, 5, false, 6.1, 0.1)
	check(hum.WalkSpeed == 38 and state.stamina == Config.Player.Sprint.stamina, 'maximum tier sprints without stamina cost')
	Movement.Step(state, character, 5, true, 6.2, 0.1)
	check(hum.WalkSpeed == 0 and not state.wanted, 'painting stops sprint and locks movement')
	Movement.Step(state, character, 5, false, 6.5, 0.1)
	check(hum.WalkSpeed == 28, 'leaving paint restores the latest tier speed')
	root.Position = Vector3.new(50, 0, 0)
	root.CFrame = CFrame.new(root.Position)
	Movement.Step(state, character, 5, false, 6.8, 0.3)
	check(root.CFrame.X < 20 and root.AssemblyLinearVelocity.X == 0, 'server bounds excessive horizontal displacement')
end

-- 1. P1-01 & P3: Scene.StationRange 读取各工位 WorldInteractionPrompt.MaxActivationDistance 及缺省回退与托位中心
check(Scene.StationRange('Pool') == 12, 'Pool station reads MaxActivationDistance = 12 from prompt')
check(Scene.StationRange('Table') == 6, 'Table station reads MaxActivationDistance = 6 from prompt')
check(Scene.StationRange('Altar') == 10, 'Altar station reads MaxActivationDistance = 10 from prompt')
check(Scene.StationRange('Shelf') == 5, 'Shelf station reads MaxActivationDistance = 5 from prompt')
check(Scene.StationRange('Sigil') == 14, 'Sigil station reads MaxActivationDistance = 14 from prompt')
check(Scene.StationRange('UnknownStation') == Config.Player.Interaction.Range, 'unknown station falls back to Config.Player.Interaction.Range')

B.BuildDistrict({ Pool = 12, Table = 6, Altar = nil, Shelf = 0, Sigil = -5 })
local FallbackScene = require('./StationSceneFallback')
check(FallbackScene.StationRange('Pool') == 12 and FallbackScene.StationRange('Table') == 6, 'valid station prompt distances preserved')
check(FallbackScene.StationRange('Altar') == Config.Player.Interaction.Range, 'missing WorldInteractionPrompt falls back to Config.Player.Interaction.Range')
check(FallbackScene.StationRange('Shelf') == Config.Player.Interaction.Range, 'zero MaxActivationDistance falls back to Config.Player.Interaction.Range')
check(FallbackScene.StationRange('Sigil') == Config.Player.Interaction.Range, 'negative MaxActivationDistance falls back to Config.Player.Interaction.Range')

local firstShelfPoint = Scene.District.SoulCrystalDisplay.PotionPoints.Point1
local firstShelfPose = Scene.ShelfPose(1)
check((firstShelfPose.Position - (firstShelfPoint.Position - Vector3.yAxis * 0.125)).Magnitude < 0.001,
	'first potion quality uses the center of its tray and preserves its pivot height')

-- 表现快照按品质投影真实库存，空档不占货位。
do
	local manager = Manager.new()
	for index = 1, 8 do
		local body = { id = tostring(index), model = Instance.new("Model") }
		manager.items[body.id] = body
		manager:SpawnAltarPotion(body)
	end
	manager.shelfCounts[2] = 3
	manager.shelfCounts[3] = 0
	local snapshot = manager:Snapshot()
	local normalStock = snapshot.shelfItems['1']
	local otherStock = snapshot.shelfItems['2']
	check(normalStock.count == 8 and normalStock.pose == firstShelfPose and otherStock.count == 3
		and (otherStock.pose.Position - Vector3.new(43, 2.875, 0)).Magnitude < 0.001
		and snapshot.shelfItems['3'] == nil and snapshot.shelf == 11,
		'manual shelf sends its centered representative once per stocked quality and preserves actual quantities')
	check(next(snapshot.autoShelfItems or {}) == nil, 'manual shelf stock stays independent from the auto rack')
	manager:Destroy()
end

-- 尸蛋调试允许在无可用白膜时补生成一具，自动事件仍要求库存。
do
	local eggManager = Manager.new()
	check(eggManager:ReserveMutatingBody() == nil and next(eggManager.items) == nil,
		'natural corpse egg event does not create a body')
	local body = eggManager:ReserveMutatingBody(true)
	check(body ~= nil and body.stage == 'Mutating' and body.location == 'Mutating' and body.mutatedOnce,
		'debug corpse egg event creates a white body already reserved for mutation')
	check(eggManager.items[body.id] == body and #eggManager.runtime:GetChildren() == 1,
		'debug fallback registers exactly one body')
	check(#eggManager.pool == 0 and #eggManager.chuteVisible == 0,
		'debug fallback does not leave a body in storage')
	eggManager:DestroyMutatingBody(body.id)

	local stored = assert(eggManager:SpawnPoolBody())
	table.insert(eggManager.pool, stored.id)
	check(eggManager:ReserveMutatingBody(true) == stored and #eggManager.runtime:GetChildren() == 1,
		'debug event reuses an available pool body without creating another')
	eggManager.runtime:Destroy()
end

-- 地下池外白膜受正式事件抽取，地上白膜留在原状态。
do
	local eggManager = Manager.new()
	local surface = assert(eggManager:SpawnPoolBody())
	surface.location = 'Ground'
	B.PivotTo(surface.model, CFrame.new(0, 20, 0))
	check(eggManager:ReserveMutatingBody() == nil, 'natural mutation excludes surface bodies')

	local basement = assert(eggManager:SpawnPoolBody())
	basement.location = 'AutoSmelter'
	B.PivotTo(basement.model, CFrame.new(0, 2, 0))
	eggManager.autoSmelterItemId = basement.id
	eggManager.autoSmelterEnds = 10
	local selected, cage = eggManager:ReserveMutatingBody()
	check(selected == basement and cage == nil and basement.location == 'Mutating',
		'natural mutation draws a basement furnace body without a cage exit')
	check(eggManager.autoSmelterItemId == nil and eggManager.autoSmelterEnds == 0,
		'mutation cancels the furnace job')
	check(surface.location == 'Ground' and eggManager:ReserveMutatingBody() == nil,
		'mutation does not disturb surface bodies or draw the same body twice')
	local pooled = assert(eggManager:SpawnPoolBody())
	table.insert(eggManager.pool, pooled.id)
	local loose = assert(eggManager:SpawnPoolBody())
	loose.location = 'Ground'
	B.PivotTo(loose.model, CFrame.new(-20, 2, 6))
	local nextInteger = B.Random.NextInteger
	B.Random.NextInteger = function(_, first, last)
		check(first == 1 and last == 2, 'pool and loose body share one uniform draw')
		return last
	end
	local firstDraw = eggManager:ReserveMutatingBody()
	B.Random.NextInteger = nextInteger
	local secondDraw = eggManager:ReserveMutatingBody()
	check((firstDraw == pooled and secondDraw == loose) or (firstDraw == loose and secondDraw == pooled),
		'both basement candidates can be reserved while surface bodies remain excluded')
	local thrown = assert(eggManager:SpawnPoolBody())
	local target = thrown.model.WorldPivot
	table.insert(eggManager.pool, thrown.id)
	thrown.poolToss = { kind = 'Pool', kinematic = true, started = B.now, duration = 1,
		from = CFrame.new(0, 20, 0), target = target }
	check(eggManager:ReserveMutatingBody() == nil, 'a body still airborne upstairs is excluded even when its reserved slot is underground')
	local undergroundOrigin = CFrame.new(-5, 2, 6)
	thrown.poolToss.from = undergroundOrigin
	local caught, exit = eggManager:ReserveMutatingBody()
	check(caught == thrown and exit == nil and thrown.model.WorldPivot.Position == undergroundOrigin.Position,
		'an airborne basement body awakens at its current flight position without a cage detour')
	eggManager.runtime:Destroy()
end

-- 白膜提交祭坛后，从排队到落地献祭都不会被尸化抽取。
do
	local eggManager = Manager.new()
	local body = assert(eggManager:SpawnPoolBody())
	B.PivotTo(body.model, CFrame.new(0, 2, 0))
	local originalNow = B.now
	eggManager:LaunchToAltar(body, originalNow + 1)
	local toss = assert(body.altarToss)
	check(eggManager:ReserveMutatingBody() == nil, 'mutation skips a submitted body waiting for altar flight')

	B.now = (toss.flightStarts + toss.landEnds) / 2
	check(eggManager:ReserveMutatingBody() == nil, 'mutation skips a submitted body in altar flight')

	B.now = toss.landEnds
	body.altarToss = nil
	body.convertEnds = B.now + Config.Processing.Altar.ConversionSeconds
	check(eggManager:ReserveMutatingBody() == nil, 'mutation skips a landed body converting at the altar')
	local fallback = eggManager:ReserveMutatingBody(true)
	check(fallback ~= nil and fallback ~= body and body.location == 'Altar' and not body.mutatedOnce,
		'debug mutation uses a separate body when the only existing body is at the altar')
	B.now = originalNow
	eggManager.runtime:Destroy()
end

-- 池外直接走最近产蛋点，两个储存区分别走自己的出口。
do
	local eggManager = Manager.new()
	for _, case in { { location = 'Ground' }, { cage = 'Pool' }, { cage = 'Chute' } } do
		local body = assert(eggManager:SpawnPoolBody())
		body.location = case.location or case.cage
		B.PivotTo(body.model, CFrame.new(-20, 3.1, 6))
		local event = CorpseEggEvent.new(eggManager.runtime, {}, function() return {} end, function() return false end,
			function() return body, case.cage end, function() end)
		check(event:TryStart(0), 'mutation starts with a reserved body')
		local route = event.mutating.waypoints
		if case.cage then
			check(#route == 2 and route[1] == HorrorZones.GetCageExitNode(case.cage),
				'caged mutation uses the matching exit')
		else
			check(#route == 1 and route[1] == Vector3.new(-20, 0.5, 6),
				'uncaged mutation takes a direct route to its nearest egg point')
		end
	end
	eggManager.runtime:Destroy()
end

-- 2. P1-01 & P2-11: 5 大工位与 TakeTable 距离/视线校验，拒绝分支零冗余 Delta 广播
do
	local debugManager = Manager.new()
	local player = B.CreatePlayer(303, Vector3.zero)
	debugManager:AddPlayer(player)
	local record = debugManager.players[player]
	local capacity = require('./PersonalUpgradeRules').GetCarryTier(record.levels.carryTool).capacity
	for expected = 1, capacity do
		local ok = debugManager:GiveDebugBody(player)
		local body = debugManager:Held(player)
		check(ok and debugManager:CarryCount(player, record) == expected and body ~= nil
			and body.holder == player and body.location == 'Carried' and body.stage == 'Unpainted',
			'debug command adds exactly one fresh body to the invoking player')
	end
	local visible = #debugManager.runtime:GetChildren()
	local revision = debugManager.revision
	local ok, message = debugManager:GiveDebugBody(player)
	check(not ok and string.find(message, '搬运已满', 1, true) ~= nil
		and debugManager:CarryCount(player, record) == capacity
		and #debugManager.runtime:GetChildren() == visible and debugManager.revision == revision,
		'full carry blocks creation and state replication')
	debugManager:RemovePlayer(player)
	debugManager.runtime:Destroy()
end

B.ResetPlayers()
table.clear(B.broadcasts)
table.clear(B.notices)
local manager = Manager.new({
	IsActive = function() return true end,
	CanAddCoins = function() return true end,
	AddCoins = function() return true end,
})
manager.replication = Replication.new()
local playerA, charA, humA, rootA, backpackA = B.CreatePlayer(101, Vector3.zero)
local playerB, charB, _humB, _rootB, _backpackB = B.CreatePlayer(202, Vector3.zero)
manager:AddPlayer(playerA)
manager:AddPlayer(playerB)
manager:Changed() -- 建立初始 State 基线，后续 Changed() 均产生 Delta
table.clear(B.broadcasts)
table.clear(B.notices)

local function movePlayer(root, pos)
	root.Position = pos
	root.CFrame = CFrame.new(pos)
	local char = root.Parent
	local head = char and char:FindFirstChild('Head')
	if head then
		head.Position = pos + Vector3.new(0, 1.5, 0)
		head.CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0))
	end
end

local function makeBodyItem(id, stage, location)
	local m = Instance.new('Model')
	m.Name = id
	local rp = Instance.new('Part')
	rp.Name = 'HumanoidRootPart'
	rp.Size = Vector3.new(2, 2, 1)
	rp.Position = Vector3.zero
	rp.CFrame = CFrame.identity
	rp.Parent = m
	local ut = Instance.new('Part')
	ut.Name = 'UpperTorso'
	ut.Size = Vector3.new(2, 2, 1)
	ut.Position = Vector3.zero
	ut.CFrame = CFrame.identity
	ut.Parent = m
	m.PrimaryPart = rp
	local item = {
		id = id,
		kind = 'Body',
		stage = stage or 'Raw',
		location = location or 'Pool',
		version = 1,
		model = m,
		holder = nil,
		hits = Config.Npc.Street.StunHits,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 100,
		progress = if stage == 'Painted' then 1 else 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
	}
	manager.items[id] = item
	return item
end

local function sendRequest(player, req)
	B.now += 0.2
	manager:OnRequest(player, req)
end

-- 2a. 超距拒绝（含 <= Config.Player.Interaction.Range(8) 但 > 工位专属距离如 Table=6、Shelf=5 的边界！）
local stationPositions = {
	Pool = Scene.PoolPickup.Position,
	Table = Scene.TableInteract.Position,
	Altar = Scene.Altar.Position,
	Shelf = Scene.Shelf.Position,
	Sigil = Scene.SigilPosition,
}
local outOfRangeOffsets = {
	Pool = Vector3.new(0, 0, 12.5),  -- > 12
	Table = Vector3.new(0, 0, 7.0),  -- <= 8 但 > 6
	Altar = Vector3.new(0, 0, 10.5), -- > 10
	Shelf = Vector3.new(0, 0, 5.5),  -- <= 8 但 > 5
	Sigil = Vector3.new(0, 0, 14.5), -- > 14
}
for _, station in { 'Pool', 'Table', 'Altar', 'Shelf', 'Sigil' } do
	table.clear(B.broadcasts)
	table.clear(B.notices)
	movePlayer(rootA, stationPositions[station] + outOfRangeOffsets[station])
	sendRequest(playerA, {
		action = 'Interact',
		target = station,
		version = manager.stationVersions[station],
	})
	check(#B.notices == 1 and B.notices[1].notice.textId == 'StationTooFar', station .. ' out-of-range rejected with StationTooFar')
	check(#B.broadcasts == 0, station .. ' out-of-range rejection emits zero Delta broadcasts')
end

-- TakeTable 超距（距离 7 > Table 距离 6）
local tableBody = makeBodyItem('body-on-table', 'Painted', 'Table')
manager.tableId = tableBody.id
table.clear(B.broadcasts)
table.clear(B.notices)
movePlayer(rootA, stationPositions.Table + Vector3.new(0, 0, 7.0))
sendRequest(playerA, { action = 'TakeTable' })
check(#B.notices == 1 and B.notices[1].notice.textId == 'StationTooFar', 'TakeTable at 7 studs (> 6) rejected with StationTooFar')
check(#B.broadcasts == 0 and manager.tableId == tableBody.id, 'TakeTable rejection leaves tableId intact and emits zero Delta broadcasts')

-- 2b. 模拟碰撞体遮挡，检查范围内的请求仍按工位业务条件处理。
B.occluded = true

-- 2c. 版本不匹配或业务条件不满足时同样不发出冗余 Delta 广播
table.clear(B.broadcasts)
table.clear(B.notices)
movePlayer(rootA, stationPositions.Pool + Vector3.new(0, 0, 4))
sendRequest(playerA, { action = 'Interact', target = 'Pool', version = 999 })
check(#B.notices == 1 and B.notices[1].notice.textId == 'StationChanged' and #B.broadcasts == 0, 'StationChanged emits zero Delta broadcasts')

table.clear(B.broadcasts)
table.clear(B.notices)
sendRequest(playerA, { action = 'Interact', target = 'Pool', version = manager.stationVersions.Pool })
check(#B.notices == 1 and B.notices[1].notice.textId == 'PoolIsEmpty' and #B.broadcasts == 0, 'empty Pool rejection emits zero Delta broadcasts')

-- 2d. 遮挡时，工位专属距离内的有效请求仍可正常执行。
-- TakeTable 在 5.5 studs (<= 6) 取走台上已完成白膜
table.clear(B.broadcasts)
table.clear(B.notices)
movePlayer(rootA, stationPositions.Table + Vector3.new(0, 0, 5.5))
sendRequest(playerA, { action = 'TakeTable' })
check(manager.tableId == nil and tableBody.holder == playerA and #B.broadcasts == 1, 'TakeTable within 6 studs succeeds and broadcasts Delta once')

-- Altar 在 9.5 studs (<= 10) 一次投入整批已完成白膜
local secondPainted = makeBodyItem('second-painted-body', 'Painted', 'Carried')
secondPainted.holder = playerA
local rawBody = makeBodyItem('raw-pool-body', 'Raw', 'Carried')
rawBody.holder = playerA
table.clear(B.broadcasts)
table.clear(B.notices)
movePlayer(rootA, stationPositions.Altar + Vector3.new(0, 0, 9.5))
sendRequest(playerA, { action = 'Interact', target = 'Altar', version = manager.stationVersions.Altar })
check(tableBody.location == 'Altar' and tableBody.stage == 'Converting', 'Altar within 10 studs accepts painted body')
check(secondPainted.location == 'Altar' and secondPainted.stage == 'Converting' and #B.broadcasts == 1,
	'one Altar interaction submits every painted body in one update')
check(rawBody.holder == playerA and rawBody.location == 'Carried', 'Altar leaves unfinished bodies carried')
manager.items[secondPainted.id] = nil
secondPainted.model:Destroy()

-- Pool 在 11 studs (<= 12) 存入并取出未完成白膜
table.clear(B.broadcasts)
movePlayer(rootA, stationPositions.Pool + Vector3.new(0, 0, 11))
sendRequest(playerA, { action = 'Interact', target = 'Pool', version = manager.stationVersions.Pool })
check(#manager.pool == 1 and rawBody.location == 'Pool' and #B.broadcasts == 1, 'Pool within 12 studs stores unfinished body')

-- Table 在 5.5 studs (<= 6) 从共享池拉取白膜上台
local Totems = require('./RuneTotemConfig')
B.Random.NextInteger = function(_, first) return first end
for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = false end
movePlayer(rootA, stationPositions.Table + Vector3.new(0, 0, 5.5))
check(not manager:Table(playerA) and manager.pool[1] == rawBody.id and manager.tableId == nil,
	'an empty totem pool refuses a fresh body without removing it from the pool')
Totems.Get('WatcherMark').enabled = true
check(Totems.PickRandom().id == 'WatcherMark', 'single enabled totem is selected and disabled entries stay addressable')
for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = true end
B.Random.NextInteger = function(_, first, last)
	check(first == 1 and last == 9, 'manual table draws from all nine totems')
	return last
end
table.clear(B.broadcasts)
movePlayer(rootA, stationPositions.Table + Vector3.new(0, 0, 5.5))
sendRequest(playerA, { action = 'Interact', target = 'Table', version = manager.stationVersions.Table })
check(manager.tableId == rawBody.id and rawBody.location == 'Table' and #B.broadcasts == 1, 'Table within 6 studs fetches body from pool and begins paint')
check(rawBody.totemId == 'WatcherMark', 'manual table uses the selected totem')
manager:EndPaint(playerA)
B.Random.NextInteger = function() error('disabled or resumed painting must not draw again') end

-- M6：已有中心白膜仍按接手者等级，从肩扛和共享池补料。
do
	local carried = makeBodyItem('batch-carried', 'Unpainted', 'Carried')
	carried.holder = playerA
	local pooled = makeBodyItem('batch-pooled', 'Unpainted', 'Pool')
	table.insert(manager.pool, pooled.id)
	manager.players[playerA].levels.runeBatch = 5
	for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = false end
	check(manager:Table(playerA), 'batch resumes the center while carrying a body when the random pool is empty')
	check(rawBody.totemId == 'WatcherMark', 'resuming a body preserves its disabled totem')
	for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = true end
	Config.Paint.Rune.Totems.randomEnabled = false
	check(manager.tableId == rawBody.id and carried.paintSlot == 2 and pooled.paintSlot == 3, 'batch fills from carry before pool')
	check(manager:PoolCount() == 0, 'batch works with fewer bodies than the upgrade allows')
	rawBody.model.UpperTorso:SetAttribute('Paintable', true)
	local token = manager.paint.token
	local stroke = {key = token .. ':1:1', version = 1, gesture = 1, part = 'UpperTorso', face = 1, u = 0.5, v = 0.5, glyph = 1, angle = 0, scale = 1}
	manager:PaintVisual(playerA, {session = token, sequence = 1, segments = {stroke}})
	check(rawBody.visualState.count == 1 and pooled.visualState == rawBody.visualState and carried.visualState == rawBody.visualState, 'one accepted network stroke mirrors to all tables')
	rawBody.progress = 0.55
	manager:EndPaint(playerA)
	check(rawBody.progress == 0.55 and rawBody.visualState.count == 1 and manager.tableId == rawBody.id and manager:PoolCount() == 2, 'abort keeps center progress and ink and returns both followers')
	check(pooled.paintSlot == nil and pooled.visualState == nil, 'abort clears temporary follower paint')
	manager.players[playerA].levels.runeBatch = 1
	check(manager:Table(playerA) and #manager.paint.batch == 0, 'level one resumes only the center')
	manager:EndPaint(playerA)
	manager.players[playerA].levels.runeBatch = 3
	check(manager:Table(playerA) and #manager.paint.batch == 2, 'level three reserves both returned bodies')
	manager:ReleasePlayer(playerA)
	check(manager.paint == nil and manager:PoolCount() == 2 and rawBody.progress == 0.55, 'player release clears the batch and keeps center progress')
	check(manager:Table(playerA) and #manager.paint.batch == 2, 'the returned batch can be reserved again')
	rawBody.progress = 1
	manager:EndPaint(playerA)
	check(manager.tableId == nil and rawBody.location == 'Altar' and carried.location == 'Altar' and pooled.location == 'Altar', 'completion launches every body to the altar')
	check(carried.progress == 1 and pooled.visualState == rawBody.visualState and manager:PoolCount() == 0, 'finish retains center ink on every body')
	check(carried.totemId == 'WatcherMark' and pooled.totemId == 'WatcherMark', 'all completed batch bodies retain the same totem')
	check(rawBody.altarToss.started < carried.altarToss.started and carried.altarToss.started < pooled.altarToss.started,
		'batch staggers individual launches and landings')
	manager.players[playerA].levels.runeBatch = 1
	manager.items[carried.id], manager.items[pooled.id], manager.items[rawBody.id] = nil, nil, nil
	carried.model:Destroy()
	pooled.model:Destroy()
	rawBody.model:Destroy()
end

-- 中心白膜变异后，原批次接手进度；同一名玩家继续画符。
do
	local eggManager = Manager.new()
	eggManager:AddPlayer(playerA)
	eggManager.players[playerA].levels.runeBatch = 3
	local center = assert(eggManager:SpawnPoolBody())
	local nextCenter = assert(eggManager:SpawnPoolBody())
	local follower = assert(eggManager:SpawnPoolBody())
	table.insert(eggManager.pool, nextCenter.id)
	table.insert(eggManager.pool, follower.id)
	center.totemId = 'WatcherMark'
	check(eggManager:BeginPaint(playerA, center), 'starts the batch before mutation')
	center.progress = 0.55
	local previousSession = eggManager.paint.token
	B.PivotTo(center.model, CFrame.new(-20, 2, 6))
	B.PivotTo(nextCenter.model, CFrame.new(0, 20, 0))
	B.PivotTo(follower.model, CFrame.new(0, 20, 0))
	local nextInteger = B.Random.NextInteger
	B.Random.NextInteger = function(_, first, last)
		check(first == 1 and last == 1, 'the basement center is the only eligible body')
		return first
	end
	local selected = eggManager:ReserveMutatingBody()
	check(selected == center, 'the active center can mutate')
	check(eggManager.tableId == nextCenter.id and eggManager.paint.token ~= previousSession and nextCenter.progress == 0.55,
		'the next body takes the center and inherits the paint progress')
	check(eggManager.paint.player == playerA and follower.paintSlot == 2 and center.paintSlot == nil and eggManager:PoolCount() == 0,
		'mutation keeps the operator and remaining follower on the same batch')
	nextCenter.progress = 1
	B.PivotTo(nextCenter.model, CFrame.new(-20, 2, 6))
	B.PivotTo(follower.model, CFrame.new(0, 20, 0))
	check(eggManager:ReserveMutatingBody() == nextCenter and eggManager.tableId == follower.id
		and eggManager.paint.finishing and follower.progress == 1,
		'a replacement at full progress continues the batch completion flow')
	B.Random.NextInteger = nextInteger
	eggManager:EndPaint(playerA)
	eggManager.runtime:Destroy()
end

-- 连续画符只消耗地下池白膜，并在最后一批入炉后才解除操作者锁定。
do
	local first = makeBodyItem('continue-first', 'Unpainted', 'Pool')
	table.insert(manager.pool, first.id)
	local human = playerA.Character:FindFirstChildOfClass('Humanoid')
	local originalJumpPower, originalJumpHeight = human.JumpPower, human.JumpHeight
	manager.players[playerA].levels.runeBatch = 3
	check(manager:Table(playerA) and manager.tableId == first.id, 'initial action begins painting the first batch')
	check(first.totemId == 'DemonCrest', 'disabled randomization uses the default on a new body')
	local nextCenter = makeBodyItem('continue-center', 'Unpainted', 'Pool')
	local nextFollower = makeBodyItem('continue-follower', 'Unpainted', 'Pool')
	local spare = makeBodyItem('continue-carried', 'Unpainted', 'Carried')
	local inTransit = makeBodyItem('continue-deposit', 'Unpainted', 'Pool')
	inTransit.poolToss = {kind = 'Pool'}
	spare.holder = playerA
	nextCenter.model.WorldPivot = CFrame.new(15, 3, -4)
	nextFollower.model.WorldPivot = CFrame.new(16, 3, -4)
	table.insert(manager.pool, inTransit.id)
	table.insert(manager.pool, nextCenter.id)
	table.insert(manager.pool, nextFollower.id)
	local oldSession = manager.paint
	first.progress, oldSession.finishing = 1, true
	sendRequest(playerA, {action = 'EndPaint', session = oldSession.token, sequence = 0, continuePaint = true})
	local continued = manager.paint
	check(continued.token ~= oldSession.token and manager.tableId == nextCenter.id and rootA.Anchored
		and playerA:GetAttribute('Painting'), 'new token replaces the session without releasing the player')
	check(continued.jumpPower == originalJumpPower and continued.jumpHeight == originalJumpHeight, 'handoff preserves jumping settings from before painting')
	check(#continued.batch == 1 and continued.batch[1] == nextFollower and spare.holder == playerA
		and #manager.pool == 1 and manager.pool[1] == inTransit.id, 'continuation takes only the two settled bodies from the pool')
	check(nextCenter.paintArrival.from.Position == Vector3.new(15, 3, -4) and nextCenter.paintArrival.ends == continued.readyAt
		and nextFollower.paintArrival.ends == continued.readyAt, 'both bodies fly from their pool origins to a shared input-ready timestamp')
	check(nextCenter.paintArrival.started == first.altarToss.flightStarts and nextCenter.paintArrival.started < first.altarToss.landEnds,
		'incoming flight starts after the outgoing lift and overlaps travel to the altar')
	sendRequest(playerA, {action = 'EndPaint', session = oldSession.token, sequence = 0, continuePaint = true})
	check(manager.paint == continued and manager.tableId == nextCenter.id, 'repeating the old request cannot close the new batch')

	local originalNow = B.now
	B.now = continued.readyAt
	local pausedBody = makeBodyItem('paused-next-batch', 'Unpainted', 'Pool')
	table.insert(manager.pool, pausedBody.id)
	for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = false end
	Config.Paint.Rune.Totems.randomEnabled = true
	nextCenter.progress, continued.finishing = 1, true
	sendRequest(playerA, {action = 'EndPaint', session = continued.token, sequence = 0, continuePaint = true})
	check(manager.paint == continued and continued.releaseAt == nextFollower.altarToss.landEnds and rootA.Anchored
		and B.notices[#B.notices - 1].notice.kind == 'PaintDepart', 'paused next batch still holds the player until the final offering reaches the altar')
	check(manager.pool[2] == pausedBody.id and pausedBody.totemId == nil,
		'continuation leaves the fresh pool body untouched when no totem is enabled')
	for _, totem in Config.Paint.Rune.Totems.entries do totem.enabled = true end
	B.now = continued.releaseAt - 0.01
	manager:Update()
	check(manager.paint == continued and rootA.Anchored, 'the player stays locked until the last landing time')
	B.now = continued.releaseAt
	manager:Update()
	check(not manager.paint and not rootA.Anchored and not playerA:GetAttribute('Painting') and human.JumpPower == originalJumpPower
		and human.JumpHeight == originalJumpHeight and nextFollower.location == 'Altar', 'release restores controls without launching the batch twice')
	B.now = originalNow
	Config.Paint.Rune.Totems.randomEnabled = true
	B.Random.NextInteger = function(_, first) return first end
	manager.players[playerA].levels.runeBatch = 1
	table.clear(manager.pool)
	for _, body in { first, nextCenter, nextFollower, spare, inTransit, pausedBody } do
		manager.items[body.id] = nil
		body.model:Destroy()
	end
end

-- Shelf 在 4.5 studs (<= 5) 领取成品药水
manager:SpawnAltarPotion(tableBody)
check(manager:ShelfCount() == 1, 'SpawnAltarPotion places potion on shelf')
table.clear(B.broadcasts)
movePlayer(rootA, stationPositions.Shelf + Vector3.new(0, 0, 4.5))
sendRequest(playerA, { action = 'Interact', target = 'Shelf', version = manager.stationVersions.Shelf })
check(manager:ShelfCount() == 0 and manager:EquippedPotion(playerA) ~= nil and #B.broadcasts == 1, 'Shelf within 5 studs grants and equips potion')

-- 3. P1-02: 跨玩家 Toolbar 药水隔离（服务端 Snapshot 与客户端 Potions / missingModel）
local snap = manager:Snapshot()
local hasToolbarOrShelf = false
for _, item in snap.items do
	if item.location == 'Toolbar' or item.location == 'Shelf' then
		hasToolbarOrShelf = true
	end
end
check(not hasToolbarOrShelf, 'Server Snapshot() excludes all Toolbar and Shelf items')

-- 遮挡时仍拒绝超距，并允许范围内提交。
table.clear(B.broadcasts)
table.clear(B.notices)
movePlayer(rootA, stationPositions.Sigil + outOfRangeOffsets.Sigil)
sendRequest(playerA, { action = 'Interact', target = 'Sigil', version = manager.stationVersions.Sigil })
check(manager:EquippedPotion(playerA) ~= nil and #B.broadcasts == 0 and #B.notices == 1
	and B.notices[1].notice.textId == 'StationTooFar', 'Sigil still rejects out-of-range requests when obstructed')
table.clear(B.notices)
movePlayer(rootA, stationPositions.Sigil + Vector3.new(0, 0, 13))
sendRequest(playerA, { action = 'Interact', target = 'Sigil', version = manager.stationVersions.Sigil })
check(manager:EquippedPotion(playerA) == nil and #B.broadcasts == 1,
	'Sigil within 14 studs consumes equipped potion through an obstruction')
B.occluded = false

-- 客户端 Potions() 仅统计本地 Backpack / Character，忽略 self.items 中他人药水；missingModel 跳过 Toolbar/Shelf
local Client = nil
do
	playerA:SetAttribute('GameReady', true)
	B.Players.LocalPlayer = playerA
	Client = require('./StationClient')
	local foreignTool = B.ModelsFolder.Items.Potion:Clone()
	foreignTool:SetAttribute('StackCount', 4)
	foreignTool:SetAttribute('OwnerUserId', playerB.UserId)
	foreignTool.Parent = charB

	local client = setmetatable({
		items = {
			foreignToolbar = { id = 'foreignToolbar', kind = 'Potion', location = 'Toolbar', model = foreignTool },
			nilToolbar = { id = 'nilToolbar', kind = 'Potion', location = 'Toolbar', model = nil },
			nilShelf = { id = 'nilShelf', kind = 'Potion', location = 'Shelf', model = nil },
		},
		synced = true,
		lastSync = 0,
		lastHint = 10,
		messageEnds = math.huge,
		view = { Update = function() end },
		paintCamera = { follow = nil },
		Text = function() end,
	}, Client)

	local p0 = client:Potions()
	check(p0.stored == 0 and p0.equipped == false, 'Client:Potions() ignores other players Toolbar potions in self.items')

	local localPotion = B.ModelsFolder.Items.Potion:Clone()
	localPotion:SetAttribute('StackCount', 3)
	localPotion.Parent = backpackA
	local p1 = client:Potions()
	check(p1.stored == 3 and p1.equipped == false, 'Client:Potions() counts unequipped local Backpack potion stack')

	localPotion.Parent = charA
	local p2 = client:Potions()
	check(p2.stored == 3 and p2.equipped == true, 'Client:Potions() detects equipped local Character potion')
	localPotion:Destroy()

	table.clear(B.requests)
	B.clock = 10
	client:Update(1 / 60)
	check(#B.requests == 0, 'missingModel in Client:Update() skips Toolbar and Shelf items without firing Sync')

	client.items.missingStreet = { id = 'missingStreet', kind = 'Body', location = 'Street', model = nil }
	client:Update(1 / 60)
	check(#B.requests == 1 and B.requests[1].action == 'Sync', 'missingModel still fires Sync when a world body model is missing')
end

-- 4. P1-03 & P2-08: 死亡重生 Backpack 药水保护、僵尸 OwnedPotion 清理与 characterScope 连接不泄漏
do
	-- 先给 playerA 发放 2 瓶药水并切回木棒（使药水处于 Backpack 未装备状态）
	local grantedTool = manager:GrantStack(playerA, GameData.DefaultWhiteBodyId, 2)
	check(grantedTool ~= nil and grantedTool.Parent == backpackA and grantedTool:GetAttribute('StackCount') == 2, 'potion granted into Backpack')

	-- 首次 OnCharacter 建立角色作用域
	manager:OnCharacter(playerA, charA)
	local record = manager.players[playerA]
	local baseConnCount = #record.scope.connections
	check(record.characterScope ~= nil and record.characterScope.alive, 'OnCharacter creates dedicated characterScope')

	-- 确认药水在 Backpack 中（OnCharacter 自动装备了新 Club）
	check(grantedTool.Parent == backpackA, 'unequipped potion resides in Backpack before death')

	-- 模拟角色死亡移除：触发 CharacterRemoving -> RescuePotions，随后旧 Character 与旧 Backpack 被引擎销毁
	local firstCharScope = record.characterScope
	B.Signal(playerA, 'CharacterRemoving'):Fire(charA)
	check(not firstCharScope.alive, 'CharacterRemoving destroys previous characterScope')
	charA:Destroy()
	backpackA:Destroy()

	local reserve = playerA:FindFirstChild('PotionReserve')
	check(reserve ~= nil and grantedTool.Parent == reserve, 'RescuePotions rescues unequipped Backpack potion into PotionReserve before Backpack destruction')

	-- 重生新角色与新 Backpack
	local newBackpack = Instance.new('Backpack')
	newBackpack.Parent = playerA
	backpackA = newBackpack
	charA, humA, rootA = B.CreateCharacter(playerA, Vector3.zero)
	manager:OnCharacter(playerA, charA)
	check(grantedTool.Parent == backpackA and grantedTool:GetAttribute('StackCount') == 2, 'OnCharacter restores rescued potion back to new Backpack')

	-- 连续多次重生，验证 record.scope.connections 不随重生累加泄漏
	for _ = 1, 5 do
		local prevScope = record.characterScope
		B.Signal(playerA, 'CharacterRemoving'):Fire(charA)
		check(prevScope ~= nil and not prevScope.alive, 'each respawn disposes old characterScope')
		charA:Destroy()
		backpackA:Destroy()
		backpackA = Instance.new('Backpack')
		backpackA.Parent = playerA
		charA, humA, rootA = B.CreateCharacter(playerA, Vector3.zero)
		manager:OnCharacter(playerA, charA)
	end
	check(#record.scope.connections == baseConnCount, 'repeated respawns do not leak connections into player record.scope')
	check(grantedTool.Parent == backpackA and grantedTool:GetAttribute('StackCount') == 2, 'potion survives 5 consecutive respawns')

	-- 外部意外销毁 OwnedPotion 模型（模拟锁定 Parent = nil 僵尸实例），再次从 Shelf 领同品质药水不抛错
	local zombieId = grantedTool:GetAttribute('ItemId')
	grantedTool:Destroy()
	check(manager.items[zombieId] ~= nil, 'item entry exists before OwnedPotion cleanup')
	check(manager:OwnedPotion(playerA, GameData.DefaultWhiteBodyId) == nil, 'OwnedPotion returns nil for destroyed tool')
	check(manager.items[zombieId] == nil, 'OwnedPotion cleans destroyed zombie entry from manager.items')

	local bodyForShelf = makeBodyItem('body-for-shelf-2', 'Converting', 'Altar')
	manager:SpawnAltarPotion(bodyForShelf)
	movePlayer(rootA, stationPositions.Shelf + Vector3.new(0, 0, 3))
	local ok, err = pcall(function()
		sendRequest(playerA, { action = 'Interact', target = 'Shelf', version = manager.stationVersions.Shelf })
	end)
	check(ok, 'collecting same-quality potion from Shelf after zombie destruction does not throw: ' .. tostring(err))
	local freshPotion = manager:OwnedPotion(playerA, GameData.DefaultWhiteBodyId)
	check(freshPotion ~= nil and freshPotion.model.Parent == charA and freshPotion.stack == 1, 'fresh potion granted and equipped cleanly after zombie cleanup')
end

-- 5. P2-09: GameSoundTool.Play 支持 looped = true 且不强改 Looped = false，Client.UpdateAltar 多尸体单具完成即播音效
do
	local loopedLocal = SoundTool.Play('AltarLoop', Vector3.new(1, 2, 3), nil, true)
	check(loopedLocal ~= nil and loopedLocal.Looped == true and loopedLocal.Playing == true, 'GameSoundTool.Play(name, pos, nil, true) preserves Looped = true')
	check(B.listenerType == Enum.ListenerType.ObjectPosition and B.listenerTarget == playerA.Character.PrimaryPart,
		'first sound playback binds the local listener to the current character')

	local loopedGlobal = SoundTool.Play('AltarLoop', nil, 0.5, true)
	check(loopedGlobal ~= nil and loopedGlobal.Looped == true and math.abs(loopedGlobal.Volume - 0.4) < 1e-6, 'GameSoundTool.Play global looped sound applies volume multiplier and Looped = true')

	local inheritedLoop = SoundTool.Play('PresetLoop', Vector3.zero)
	check(inheritedLoop ~= nil and inheritedLoop.Looped == true, 'GameSoundTool.Play 3-arg call inherits template.Looped == true when looped is nil')

	local forcedNonLoop = SoundTool.Play('PresetLoop', Vector3.zero, 1, false)
	check(forcedNonLoop ~= nil and forcedNonLoop.Looped == false, 'GameSoundTool.Play explicit looped = false overrides template.Looped')

	local defaultOneShot = SoundTool.Play('OneShot', Vector3.zero)
	check(defaultOneShot ~= nil and defaultOneShot.Looped == false, 'GameSoundTool.Play one-shot template defaults to Looped = false')

	local bgmSound = SoundTool.PlayBGM()
	local loopA = SoundTool.Play('PresetLoop', Vector3.zero, 1, true)
	local loopB = SoundTool.Play('AltarLoop', nil, 1, true)
	check(bgmSound ~= nil and bgmSound.Playing == true, 'PlayBGM starts BGM')
	check(loopA ~= nil and loopA.Playing == true and loopB ~= nil and loopB.Playing == true, 'active looped effects playing before StopAllEffects')
	SoundTool.StopAllEffects()
	check(loopA.Playing == false and loopB.Playing == false, 'StopAllEffects stops all active non-BGM sound effects')
	check(bgmSound.Playing == true, 'StopAllEffects preserves BGM playback')
	check(SoundTool.PlayBGM(true) == bgmSound, 'empty night template keeps the day track playing')
	B.SoundService:FindFirstChild('BGMNight').SoundId = 'rbxassetid://2'
	local nightSound = SoundTool.PlayBGM(true)
	check(nightSound ~= nil and nightSound.SoundId == 'rbxassetid://2' and not bgmSound.Playing, 'night starts its track and stops day music')
	check(SoundTool.PlayBGM(true) == nightSound, 'repeated night state does not restart the track')
	check(SoundTool.PlayBGM() == nightSound, 'startup call preserves an already-selected night track')
	check(SoundTool.PlayBGM(false) ~= nightSound and not nightSound.Playing, 'dawn switches back to the day track')
	-- 工作台画符 BGM：空模板静音并覆盖昼夜，填入资源后覆盖昼夜且让位于 Cutscene。
	local dayTemplate = B.SoundService:FindFirstChild('BGMDay')
	local dayBeforePaint = SoundTool.PlayBGM(false)
	check(dayBeforePaint ~= nil and dayBeforePaint.Playing == true, 'day BGM active before entering paint')
	SoundTool.SetBGMLayer('Paint', SoundTool.BGMPriority.Paint, 'BGMPaint', { looped = true, allowSilent = true })
	check(not dayBeforePaint.Playing, 'empty paint BGM silences day track')
	SoundTool.ClearBGMLayer('Paint')
	local dayAfterPaint = SoundTool.PlayBGM()
	check(dayAfterPaint ~= nil and dayAfterPaint.Playing == true and dayAfterPaint.SoundId == dayTemplate.SoundId, 'clearing silent paint layer restores day track')
	local nightBeforePaint = SoundTool.PlayBGM(true)
	check(nightBeforePaint ~= nil and nightBeforePaint.Playing == true, 'night BGM active before entering paint')
	SoundTool.SetBGMLayer('Paint', SoundTool.BGMPriority.Paint, 'BGMPaint', { looped = true, allowSilent = true })
	check(not nightBeforePaint.Playing, 'empty paint BGM silences night track')
	SoundTool.ClearBGMLayer('Paint')
	local nightAfterPaint = SoundTool.PlayBGM()
	check(nightAfterPaint ~= nil and nightAfterPaint.Playing == true and nightAfterPaint.SoundId == 'rbxassetid://2', 'clearing silent paint layer restores night track')
	local paintTemplate = B.SoundService:FindFirstChild('BGMPaint')
	paintTemplate.SoundId = 'rbxassetid://3'
	SoundTool.SetBGMLayer('Paint', SoundTool.BGMPriority.Paint, 'BGMPaint', { looped = true, allowSilent = true })
	local paintSound = SoundTool.PlayBGM()
	check(paintSound ~= nil and paintSound.Playing == true and paintSound.SoundId == 'rbxassetid://3' and not nightAfterPaint.Playing, 'populated paint BGM overrides night track')
	local cutsceneToken = SoundTool.AcquireBGMOverride(dayTemplate, { looped = true })
	local cutsceneSound = SoundTool.PlayBGM()
	check(cutsceneSound ~= nil and cutsceneSound.Playing == true and not paintSound.Playing, 'cutscene override takes priority over paint BGM')
	SoundTool.ReleaseBGMOverride(cutsceneToken)
	local paintAfterCutscene = SoundTool.PlayBGM()
	check(paintAfterCutscene ~= nil and paintAfterCutscene.Playing == true and paintAfterCutscene.SoundId == 'rbxassetid://3', 'releasing cutscene returns to paint BGM')
	SoundTool.ClearBGMLayer('Paint')
	local nightAfterPopulatedPaint = SoundTool.PlayBGM()
	check(nightAfterPopulatedPaint ~= nil and nightAfterPopulatedPaint.Playing == true and nightAfterPopulatedPaint.SoundId == 'rbxassetid://2', 'clearing paint BGM restores night track')
	paintTemplate.SoundId = ''
	SoundTool.Destroy()
end

-- 炉口反馈使用实际表现模块，只有一条落位光迹和完成音。
do
	table.clear(B.soundPlays)
	local sign = Instance.new('Part')
	sign.Position = Vector3.new(40, 3, 0)
	local mouthFrame = CFrame.new(20, 5.25, 0)
	local mouth = { WorldCFrame = mouthFrame, WorldPosition = mouthFrame.Position }
	local fx = AltarFurnace.new(mouth, sign)
	local oldNow = B.now
	local altarClient = setmetatable({
		items = {
			a1 = { id = 'a1', kind = 'Body', location = 'Altar', convertEnds = 20 },
			a2 = { id = 'a2', kind = 'Body', location = 'Altar', convertEnds = 25 },
		},
		altarFx = fx,
		bodies = { GetAltarRuneState = function() return nil, nil end },
		snapshot = { shelfItems = {} },
	}, Client)
	fx:ScheduleIntake('a1', 10)
	fx:ScheduleIntake('a2', 10)
	altarClient:UpdateAltar(9.95)
	check(#B.soundPlays == 1 and B.soundPlays[1].name == 'AltarLoop' and B.soundPlays[1].looped == true,
		'UpdateAltar starts one loop for active conversion')
	altarClient:UpdateAltar(10)
	altarClient:UpdateAltar(10.01)
	check(#B.soundPlays == 2 and B.soundPlays[2].name == 'AltarPlace', 'simultaneous intake plays exactly one place sound')
	local firstSlot = CFrame.new(42, 3, 0)
	local slots = { ['1'] = { pose = firstSlot, count = 2 } }
	altarClient.snapshot.shelfItems = slots
	altarClient.items.a1 = nil
	B.now = 20
	local firstOutput = { bodyIds = { 'a1' }, shelfKey = '1' }
	altarClient:PlayAltarOutput(firstOutput, slots)
	altarClient:PlayAltarOutput(firstOutput, slots)
	check(#fx.flights == 1 and fx.flights[1].targetId == '1' and #B.soundPlays == 3 and B.soundPlays[3].name == 'AltarComplete',
		'output starts one trajectory to the quality tray center and rejects duplicate completion audio')
	altarClient:UpdateAltar(20.34)
	check(#fx.impacts == 1 and altarClient.altarLoopSound and not altarClient.altarLoopSound.stopped,
		'the representative tray flashes while remaining conversion keeps the same loop')
	local loop = altarClient.altarLoopSound
	altarClient.items.a2 = nil
	B.now = 25
	local secondOutput = { bodyIds = { 'a2' }, shelfKey = '1' }
	altarClient:PlayAltarOutput(secondOutput, slots)
	altarClient.snapshot.shelfItems = {}
	altarClient:UpdateAltar(25.1)
	check(fx.flights[1] and fx.flights[1].targetId == nil, 'picking up output in flight redirects the trail to the shelf sign')
	altarClient:UpdateAltar(25.5)
	check(#fx.impacts == 1 and (fx.impacts[1].part.Position - (sign.Position + Vector3.yAxis * 0.55)).Magnitude < 0.001,
		'collected or hidden output flashes the shelf sign')
	check(loop.stopped and altarClient.altarLoopSound == nil, 'final output stops the shared altar loop')
	fx:Destroy()
	check(fx.folder.Parent == nil, 'altar effect view cleans up its pooled scene parts')
	sign:Destroy()
	B.now = oldNow
end

-- 6. P2-10: 校验 build-game-assets.luau 严禁在 legacy 表中包含任何基础框架事件或共享 UI 音效
do
	local buildSource = fs.readFile('Tools/Gameplay/build-game-assets.luau')
	local legacySection = string.sub(buildSource, string.find(buildSource, 'local legacy=', 1, true) or 1)
	local forbidden = {
		'NotifyPlayerInfoInit',
		'NotifyPlayersOtherPlayerInfoInit',
		'NotifyPlayerAcquiredGamePass',
		'RequestSetBGMVolume',
		'RequestSetSoundEffectVolume',
		'RequestSetVibrationsOnOffState',
		'CloseWindow',
		'OpenWindow',
		'LocalPlayerInfoInit',
		'OtherPlayerInfoInit',
		'LocalPlayerAcquiredGamePass',
		'PlayerInfoInit',
		'UIClick',
		'UIOpen',
		'UIClose',
	}
	for _, name in forbidden do
		check(not string.find(legacySection, '"' .. name .. '"', 1, true), 'build-game-assets legacy cleanup must not destroy foundation asset: ' .. name)
	end
end

-- 7. M1: 无限存放池(8可见+补位+MaximumBodies解耦)、无限药水架(6可见+不卡祭坛)、召唤法阵一键全卖
do
	B.ResetPlayers()
	table.clear(B.broadcasts)
	table.clear(B.notices)
	local coinTotals = {}
	local spendable = {}
	local m1 = Manager.new({
		IsActive = function() return true end,
		CanAddCoins = function() return true end,
		AddCoins = function(p, amount)
			coinTotals[p] = (coinTotals[p] or 0) + amount
			return true
		end,
		TrySpendCoins = function(p, amount)
			local balance = spendable[p] or 0
			if balance < amount then return false end
			spendable[p] = balance - amount
			return true
		end,
	})
	m1.replication = Replication.new()
	local p1, p1Char, _, p1Root, p1Bp = B.CreatePlayer(301, Vector3.zero)
	local p2, _, _, p2Root, _ = B.CreatePlayer(302, Vector3.zero)
	m1:AddPlayer(p1)
	m1:AddPlayer(p2)
	local function Buy(player, level)
		B.now += 0.2
		m1:OnRequest(player, {action = 'PersonalUpgrade', category = 'sellBonus', expectedNextLevel = level})
	end
	spendable[p2] = 150
	Buy(p2, 3)
	check(spendable[p2] == 150 and m1.players[p2].levels.sellBonus == 1, 'out-of-sequence purchase is rejected before debit')
	Buy(p2, 2)
	Buy(p2, 2)
	Buy(p2, 3)
	check(spendable[p2] == 0 and m1.players[p2].levels.sellBonus == 2, 'purchase charges once, replay and insufficient funds are rejected')
	check(m1.players[p1].levels.sellBonus == 1 and p1Char:GetAttribute('Upgrade_sellBonus') == 1, 'purchase leaves teammate at level one')
	check(p2.Character:GetAttribute('Upgrade_sellBonus') == 2, 'successful upgrade mirrors to the current character')
	for _, entry in B.notices do
		if entry.notice.kind == 'PersonalUpgrades' and entry.notice.personalLevels.sellBonus == 2 then
			check(entry.player == p2, 'upgraded state is sent only to the buyer')
		end
	end
	m1:Changed()
	table.clear(B.broadcasts)
	table.clear(B.notices)

	local function makeWorldBody(id, stage, location)
		local m = Instance.new('Model')
		m.Name = id
		local rp = Instance.new('Part')
		rp.Name = 'HumanoidRootPart'
		rp.Size = Vector3.new(2, 2, 1)
		rp.Position = Vector3.new(-20, 2, 0)
		rp.CFrame = CFrame.new(-20, 2, 0)
		rp.Parent = m
		local ut = Instance.new('Part')
		ut.Name = 'UpperTorso'
		ut.Size = Vector3.new(2, 2, 1)
		ut.Position = Vector3.new(-20, 2, 0)
		ut.CFrame = CFrame.new(-20, 2, 0)
		ut.Parent = m
		m.PrimaryPart = rp
		m.WorldPivot = rp.CFrame
		m.Parent = m1.runtime
		local item = {
			id = id,
			kind = 'Body',
			stage = stage or 'Unpainted',
			location = location or 'Carried',
			version = 1,
			model = m,
			holder = nil,
			hits = Config.Npc.Street.StunHits,
			covered = {},
			strokes = {},
			strokePoints = 0,
			area = 0,
			totalArea = 100,
			progress = if stage == 'Painted' then 1 else 0,
			paintSeconds = 0,
			streetSlot = false,
			nextWalk = 0,
		}
		m1.items[id] = item
		return item
	end

	local function sendM1(player, req)
		B.now += 0.2
		m1:OnRequest(player, req)
	end

	-- M7: use the same server pickup and station requests as a player.
	local function pickUp(id)
		local body = makeWorldBody(id, 'Unpainted', 'Ground')
		movePlayer(p1Root, body.model.PrimaryPart.Position + Vector3.new(0, 0, 2))
		sendM1(p1, {action = 'Interact', target = id, version = body.version})
		return body
	end
	pickUp('m7-first')
	local extra = pickUp('m7-over-capacity')
	check(#m1:Carried(p1) == 1 and extra.holder == nil, 'T0 refuses a second white body')
	m1.items[extra.id] = nil
	extra.model:Destroy()
	m1.players[p1].levels.carryTool = 4
	local rapidFirst = pickUp('m7-tier3-2')
	local rapidSecond = makeWorldBody('m7-tier3-3', 'Unpainted', 'Ground')
	local beforeRapid = #m1:Carried(p1)
	m1:OnRequest(p1, { action = 'Interact', target = rapidFirst.id, version = rapidFirst.version - 1 })
	movePlayer(p1Root, rapidSecond.model.PrimaryPart.Position + Vector3.new(0, 0, 2))
	B.now += 0.05
	m1:OnRequest(p1, { action = 'Interact', target = rapidSecond.id, version = rapidSecond.version })
	check(#m1:Carried(p1) == beforeRapid + 1 and rapidSecond.holder == p1, 'rapid pickup of a different body succeeds even after a duplicate')
	for i = 4, 14 do pickUp('m7-tier3-' .. i) end
	local extraT3 = pickUp('m7-tier3-15')
	check(#m1:Carried(p1) == 14 and extraT3.holder == nil and m1.players[p1].carryOverflowCount == 0, 'T3 caps at fourteen visible bodies within limit')
	m1.items[extraT3.id] = nil
	extraT3.model:Destroy()
	local top = m1:Carried(p1)[1]
	local weapon = p1Char:FindFirstChild('Melee_WoodStick')
	check(weapon ~= nil, 'pickup and stack preserve the equipped weapon')
	local previousThrow = m1.players[p1].lastThrow
	sendM1(p1, {action = 'Throw', target = top.id, version = top.version, direction = Vector3.zAxis})
	check(top.holder == p1 and m1.players[p1].lastThrow == previousThrow, 'armed throw keeps the body and cooldown')
	B.UnequipTools(p1Char:FindFirstChildOfClass('Humanoid'))
	sendM1(p1, {action = 'Throw', target = top.id, version = top.version, direction = Vector3.zero})
	check(top.holder == p1 and top.poolToss == nil, 'invalid throw keeps the top body in hand')
	B.now += 1
	sendM1(p1, {action = 'Throw', target = top.id, version = top.version, direction = Vector3.zAxis})
	check(top.holder == nil and #m1:Carried(p1) == 13 and m1.players[p1].carryOverflowCount == 0, 'throw removes one body from visible stack')
	check(weapon.Parent == p1Bp, 'throwing keeps the weapon holstered')
	movePlayer(p1Root, stationPositions.Pool + Vector3.new(0, 0, 4))
	sendM1(p1, {action = 'Interact', target = 'Pool', version = m1.stationVersions.Pool})
	check(m1:PoolCount() == 1 and m1:CarryCount(p1) == 12 and #m1:Carried(p1) == 12, 'first body launches immediately while remaining bodies stay visible')
	-- 玩家走远且中途新拾取 1 具白膜：原批次不中断继续甩完 13 具，新拾取白膜留在车上不被误甩
	movePlayer(p1Root, stationPositions.Pool + Vector3.new(0, 0, 40))
	for _ = 1, 8 do
		B.now += 0.1
		m1:Update()
	end
	local midWalkPicked = pickUp('m7-mid-walk')
	for _ = 1, 30 do
		if not m1.players[p1].depositQueue then break end
		B.now += 0.1
		m1:Update()
	end
	check(m1.players[p1].depositQueue == nil and m1:PoolCount() == 13 and #m1.pool == 13 and m1.poolOverflowCount == 0, 'staggered batch finishes depositing all 13 bodies into pool without interruption')
	check(midWalkPicked.holder == p1 and m1:CarryCount(p1) == 1, 'newly picked up body during walk is not tossed by previous batch')
	m1:ReleasePlayer(p1)
	m1.items[midWalkPicked.id] = nil
	midWalkPicked.model:Destroy()
	check(p1:GetAttribute('CarryBodyCount') == 0, 'HUD count resets after releasing remaining carried body')
	for _, item in m1.items do item.model:Destroy() end
	table.clear(m1.items)
	table.clear(m1.pool)
	m1.poolOverflowCount = 0
	m1.players[p1].levels.carryTool = 4
	for i = 1, 12 do pickUp('m7-death-' .. i) end
	spendable[p1] = 6000
	sendM1(p1, {action = 'PersonalUpgrade', category = 'carryTool', expectedNextLevel = 5})
	check(p1:GetAttribute('CarryCapacity') == 20 and m1:CarryCount(p1) == 12, 'upgrading keeps carried bodies while increasing capacity')
	for i = 13, 21 do pickUp('m7-death-' .. i) end
	check(m1:CarryCount(p1) == 20 and #m1:Carried(p1) == 20 and p1:GetAttribute('CarryBodyCount') == 20, 'T4 caps pickup at twenty and replicates the visible count')
	m1:ReleasePlayer(p1)
	local released = 0
	for id, item in m1.items do
		if id ~= 'm7-death-21' and item.location == 'Ground' and item.holder == nil then released += 1 end
		item.model:Destroy()
	end
	check(released == 20 and m1:CarryCount(p1) == 0, 'death release restores all carried bodies as ground items exactly once')
	table.clear(m1.items)
	m1.players[p1].levels.carryTool = 1
	m1:Changed()

	-- 7a. 存放池不限制实体显示数量、全程 Loose 活布娃娃堆叠、边界双向归属、且不阻塞街道刷怪
	movePlayer(p1Root, stationPositions.Pool + Vector3.new(0, 0, 4))
	local poolBodies = {}
	for i = 1, 10 do
		local b = makeWorldBody('m1-pool-' .. tostring(i), 'Unpainted', 'Carried')
		b.holder = p1
		sendM1(p1, { action = 'Interact', target = 'Pool', version = m1.stationVersions.Pool })
		table.insert(poolBodies, b)
		if b.model.UpperTorso then
			b.model.UpperTorso.Position = stationPositions.Pool
			b.model.UpperTorso.CFrame = CFrame.new(stationPositions.Pool)
		end
	end
	check(#m1.pool == 10 and m1.poolOverflowCount == 0, 'pool renders all 10 deposited entities without visible cap')
	check(m1:PoolCount() == 10 and m1:Snapshot().pool == 10, 'Snapshot reports total logical pool count (10)')
	for _, pb in poolBodies do
		check(pb.model.Parent ~= nil and m1.items[pb.id] == pb, 'pool body model remains in workspace and m1.items')
	end

	-- 斜抛入池第 11 具：同样保持 Loose 活布娃娃实体存入池中，不销毁、不锚定
	local thrownBody = makeWorldBody('m1-thrown-11', 'Unpainted', 'Thrown')
	B.PivotTo(thrownBody.model, CFrame.new(stationPositions.Pool))
	local thrownTorso = thrownBody.model:FindFirstChild('UpperTorso')
	if thrownTorso and thrownTorso:IsA('BasePart') then
		thrownTorso.Position = stationPositions.Pool
		thrownTorso.CFrame = CFrame.new(stationPositions.Pool)
	end
	thrownBody.poolToss = { kind = 'Manual', from = CFrame.identity, target = CFrame.new(stationPositions.Pool), started = B.now, owner = p1.UserId }
	m1:SettleThrown(thrownBody)
	check(#m1.pool == 11 and m1.poolOverflowCount == 0 and m1:PoolCount() == 11, 'SettleThrown keeps 11th body in pool without overflow destroy')
	check(thrownBody.model.Parent ~= nil and m1.items[thrownBody.id] == thrownBody and thrownBody.model:GetAttribute('PhysicsMode') == 'CageStatic' and thrownBody.model.UpperTorso.Anchored == true, 'SettleThrown stores body as anchored kinematic CageStatic')

	-- 池锚点只存入。按 ID 拾取非队首白膜，保留队首给画符台。
	local poolHead = m1.pool[1]
	m1.poolOverflowCount = 1
	m1:Changed()
	sendM1(p1, { action = 'Interact', target = 'Pool', version = m1.stationVersions.Pool })
	check(m1:PoolCount() == 12 and #m1:Carried(p1) == 0, 'stocked Pool anchor cannot take a body')
	local pickup = { action = 'Interact', target = thrownBody.id, version = thrownBody.version }
	local pickupRange = Config.Player.Interaction.Range + (Config.Player.Interaction.PickupServerRangeBuffer or 0)
	movePlayer(p1Root, thrownBody.model.PrimaryPart.Position + Vector3.new(0, 0, pickupRange + 1))
	sendM1(p1, pickup)
	check(m1:PoolCount() == 12 and #m1:Carried(p1) == 0, 'out-of-range pickup leaves the pool intact')
	movePlayer(p1Root, thrownBody.model.PrimaryPart.Position + Vector3.new(0, 0, Config.Player.Interaction.Range + 1))
	thrownBody.poolToss = { kind = 'Pool', from = CFrame.identity, target = CFrame.identity, started = B.now, owner = p1.UserId }
	sendM1(p1, pickup)
	check(m1:PoolCount() == 12 and #m1:Carried(p1) == 0, 'in-flight pool deposit is unavailable until settled')
	thrownBody.poolToss = nil
	local poolVersion = m1.stationVersions.Pool
	B.occluded = true
	sendM1(p1, pickup)
	B.occluded = false
	local carriedFromPool = m1:Carried(p1)[1]
	check(carriedFromPool == thrownBody and m1.pool[1] == poolHead and not table.find(m1.pool, thrownBody.id), 'occluded pickup within server range buffer removes only the chosen body')
	check(m1:PoolCount() == 11 and m1.stationVersions.Pool > poolVersion, 'specific pool pickup updates count and station version')
	local replenishedPoolId = m1.pool[#m1.pool]
	local replenishedPoolItem = m1.items[replenishedPoolId]
	check(m1.poolOverflowCount == 0 and #m1.pool == 11 and replenishedPoolItem and replenishedPoolItem.location == 'Pool', 'pool overflow materializes after successful pickup')
	movePlayer(p2Root, thrownBody.model.PrimaryPart.Position + Vector3.new(0, 0, 3))
	sendM1(p2, pickup)
	check(m1:PoolCount() == 11 and #m1:Carried(p2) == 0, 'second player cannot pick up the same body with a stale version')
	-- 即使 PrimaryPart 超过容差，UpperTorso 在容差内且存在遮挡时仍可拾取
	local torsoReachBody = makeWorldBody('m1-torso-reach', 'Unpainted', 'Ground')
	torsoReachBody.model.PrimaryPart.Position = stationPositions.Pool + Vector3.new(0, 0, pickupRange + 3)
	torsoReachBody.model.PrimaryPart.CFrame = CFrame.new(torsoReachBody.model.PrimaryPart.Position)
	torsoReachBody.model.UpperTorso.Position = stationPositions.Pool + Vector3.new(0, 0, Config.Player.Interaction.Range + 1)
	torsoReachBody.model.UpperTorso.CFrame = CFrame.new(torsoReachBody.model.UpperTorso.Position)
	movePlayer(p2Root, stationPositions.Pool)
	B.occluded = true
	sendM1(p2, { action = 'Interact', target = torsoReachBody.id, version = torsoReachBody.version })
	B.occluded = false
	check(#m1:Carried(p2) == 1 and m1:Carried(p2)[1] == torsoReachBody, 'occluded pickup succeeds when UpperTorso is within pickup range buffer')
	m1:ReleasePlayer(p2)
	m1.items[torsoReachBody.id] = nil
	torsoReachBody.model:Destroy()
	-- 清理本用例额外补出的白膜，继续原有的画符台与滚落回归。
	table.remove(m1.pool)
	m1.items[replenishedPoolId] = nil
	replenishedPoolItem.model:Destroy()

	-- 另一名玩家从工作台取料
	movePlayer(p2Root, stationPositions.Table + Vector3.new(0, 0, 3))
	sendM1(p2, { action = 'Interact', target = 'Table', version = m1.stationVersions.Table })
	check(m1:PoolCount() == 9 and #m1.pool == 9 and m1.poolOverflowCount == 0, 'Table fetch takes directly from pool list')
	m1:EndPaint(p2)

	-- 静态入池：未涂符 Ground 落入池内自动吸纳为 CageStatic；抽走底层时上方重合白膜保持静态并触发局部塌落
	local knockedOut = m1.items[m1.pool[#m1.pool]]
	m1.nextUpdate = 0
	m1:Update()
	check(knockedOut.location == 'Pool' and knockedOut.model:GetAttribute('CageContained') == 'Pool' and knockedOut.model:GetAttribute('PhysicsMode') == 'CageStatic' and m1:PoolCount() == 9, 'pool body remains anchored CageStatic inside pool')
	local groundSettled = makeWorldBody('m1-ground-settled', 'Unpainted', 'Ground')
	groundSettled.model.UpperTorso.Position = stationPositions.Pool
	m1.nextUpdate = 0
	m1:Update()
	check(groundSettled.location == 'Pool' and groundSettled.model:GetAttribute('PhysicsMode') == 'CageStatic' and m1:PoolCount() == 10, 'unpainted Ground body settled inside pool is absorbed into pool as CageStatic')
	-- 2.5D 叠压 + 抽底触发局部塌落（不唤醒物理）
	B.now += Physics.PoolTossSeconds + 0.1
	m1:Update()
	local bottomSleep = m1.items[m1.pool[1]]
	local topSleep = m1.items[m1.pool[2]]
	local stackRef = nil
	for _, n in m1.poolStack do
		if n.id == bottomSleep.id then stackRef = n break end
	end
	if stackRef then
		stackRef.baseY += 5.0
		stackRef.topY = stackRef.baseY + stackRef.thickness
		for _, n in m1.poolStack do
			if n.id == topSleep.id then
				n.localX = stackRef.localX
				n.localZ = stackRef.localZ
				n.baseY = stackRef.topY
				n.topY = n.baseY + n.thickness
				n.layer = stackRef.layer + 1
				break
			end
		end
	end
	movePlayer(p2Root, bottomSleep.model.PrimaryPart.Position + Vector3.new(0, 0, 2))
	sendM1(p2, { action = 'Interact', target = bottomSleep.id, version = bottomSleep.version })
	check(bottomSleep.holder == p2 and topSleep.model:GetAttribute('PhysicsMode') == 'CageStatic' and topSleep.model.UpperTorso.Anchored == true, 'picking bottom body keeps upper body anchored without physics wake')
	if stackRef then
		check(topSleep.cageState ~= nil and topSleep.cageState.drop ~= nil and topSleep.cageState.drop.to.Position.Y < topSleep.cageState.drop.from.Position.Y, 'picking bottom body triggers local kinematic collapse for stacked body above it')
	end
	m1:ReleasePlayer(p2)
	m1.items[bottomSleep.id] = nil
	bottomSleep.model:Destroy()

	-- 池内大量实体白膜（>= 40 具）不占用 MaximumBodies(32) 街道刷怪配额
	for i = 1, 35 do
		local extra = makeWorldBody('m1-pool-extra-' .. tostring(i), 'Unpainted', 'Pool')
		extra.model.UpperTorso.Position = stationPositions.Pool
		table.insert(m1.pool, extra.id)
	end
	local spawnCalls = 0
	local prevSpawn = B.NPC.Spawn
	B.NPC.Spawn = function()
		spawnCalls += 1
		return nil
	end
	m1.nextUpdate = 0
	m1.nextSpawn = 0
	m1:Update()
	B.NPC.Spawn = prevSpawn
	check(spawnCalls == 1, '44 real Pool bodies do not block street NPC spawn under MaximumBodies=32')

	-- 7b. 手动药水架每档展示一瓶，真实库存无限，祭坛不阻塞
	for i = 1, 8 do
		local altarBody = makeWorldBody('m1-altar-' .. tostring(i), 'Converting', 'Altar')
		altarBody.convertEnds = B.now - 1
	end
	m1:Changed()
	table.clear(B.broadcasts)
	m1.nextUpdate = 0
	m1:Update()
	local snapShelf = m1:Snapshot()
	local output
	for _, notice in B.broadcasts do
		if notice.altarOutput then
			check(output == nil and notice.kind == 'Delta', 'altar completion publishes one transient Delta per batch')
			output = notice.altarOutput
		end
	end
	check(output ~= nil, 'altar completion includes a batch output notification')
	check(#output.bodyIds == 8 and output.shelfKey == '1', 'one output batch targets the produced quality and includes every consumed body')
	local seenBodies = {}
	for _, id in output.bodyIds do
		check(not seenBodies[id] and m1.items[id] == nil, 'output lists each consumed body once')
		seenBodies[id] = true
	end
	local stock = snapShelf.shelfItems[output.shelfKey]
	check(stock ~= nil and stock.count == 8 and stock.pose == Scene.ShelfPose(1),
		'altar output targets the centered stock entry and carries the full count')
	m1:Changed()
	check(B.broadcasts[#B.broadcasts].altarOutput == nil, 'later deltas do not replay a completed batch')
	local visibleShelfCount = 0
	for _ in snapShelf.shelfItems do
		visibleShelfCount += 1
	end
	check(m1:ShelfCount() == 8 and m1:QualityCount(GameData.DefaultWhiteBodyId) == 8 and snapShelf.shelf == 8, 'shelf counts all 8 potions past the previous display limit without blocking altar')
	check(visibleShelfCount == 1, 'manual shelf snapshot contains one representative for eight potions')
	check(m1.altarId == nil, 'no altar body left waiting or held when shelf exceeds 6')

	-- p1 先丢掉肩上白膜再去药水架领取全部 8 瓶
	B.Carry.Drop(carriedFromPool)
	movePlayer(p1Root, stationPositions.Shelf + Vector3.new(0, 0, 3))
	sendM1(p1, { action = 'Interact', target = 'Shelf', version = m1.stationVersions.Shelf })
	check(m1:ShelfCount() == 0 and next(m1:Snapshot().shelfItems) == nil, 'Shelf collect empties inventory and presentation')
	local eqPotion = m1:EquippedPotion(p1)
	check(eqPotion ~= nil and eqPotion.stack == 8, 'Shelf grants full 8-stack potion to player')

	-- 7c. 召唤法阵一键全卖（同时包含手持与背包多格药水，以及仅背包未装备药水）
	local bpExtra = m1:GrantStack(p1, 2, 3)
	check(bpExtra ~= nil and bpExtra.Parent == p1Bp, 'extra quality stack placed in Backpack')
	table.clear(coinTotals)
	table.clear(B.notices)
	movePlayer(p1Root, stationPositions.Sigil + Vector3.new(0, 0, 4))
	sendM1(p1, { action = 'Interact', target = 'Sigil', version = m1.stationVersions.Sigil })
	local remList, remCount = m1:OwnedPotions(p1)
	check(#remList == 0 and remCount == 0, 'Sigil sell-all consumes both equipped Character potion and unequipped Backpack potion')
	local defaultPrice = GameData.GetPotionSellPrice()
	local goldPrice = GameData.GetPotionSellPrice(2)
	check(coinTotals[p1] == 8 * defaultPrice + 3 * goldPrice and coinTotals[p2] == 2 * (8 * defaultPrice + 3 * goldPrice) * 1.1, 'Sigil sell-all applies each recipient multiplier')

	-- 仅背包未装备药水（不需先切出）直接靠近法阵一键全卖
	local bpOnly = m1:GrantStack(p1, GameData.DefaultWhiteBodyId, 4)
	check(bpOnly ~= nil and bpOnly.Parent == p1Bp and m1:EquippedPotion(p1) == nil, 'Backpack-only potion is unequipped')
	table.clear(coinTotals)
	sendM1(p1, { action = 'Interact', target = 'Sigil', version = m1.stationVersions.Sigil })
	local remList2, remCount2 = m1:OwnedPotions(p1)
	check(#remList2 == 0 and remCount2 == 0, 'Sigil sell-all consumes unequipped Backpack potions directly')
	check(coinTotals[p1] == 4 * defaultPrice and coinTotals[p2] == 2 * (4 * defaultPrice) * 1.1, 'Backpack-only sale applies each recipient multiplier')
end

-- 8. 多白膜肩扛堆叠 carryOrder 同步、Delta 增量检测与抛掷一致性
do
	B.ResetPlayers()
	table.clear(B.broadcasts)
	table.clear(B.notices)
	local m2 = Manager.new({
		IsActive = function() return true end,
		CanAddCoins = function() return true end,
		AddCoins = function() return true end,
	})
	m2.replication = Replication.new()
	local tp = B.CreatePlayer(101, Vector3.zero)
	m2:AddPlayer(tp)
	m2:Changed()
	table.clear(B.broadcasts)
	table.clear(B.notices)

	local function makeCarried(id, order)
		local m = Instance.new('Model')
		m.Name = id
		m.WorldPivot = CFrame.identity
		local rp = Instance.new('Part')
		rp.Name = 'HumanoidRootPart'
		rp.Size = Vector3.new(2, 2, 1)
		rp.Position = Vector3.zero
		rp.CFrame = CFrame.identity
		rp.Parent = m
		local ut = Instance.new('Part')
		ut.Name = 'UpperTorso'
		ut.Size = Vector3.new(2, 2, 1)
		ut.Position = Vector3.zero
		ut.CFrame = CFrame.identity
		ut.Parent = m
		m.PrimaryPart = rp
		m.Parent = m2.runtime
		local item = {
			id = id,
			kind = 'Body',
			stage = 'Unpainted',
			location = 'Carried',
			version = 1,
			model = m,
			holder = tp,
			carryOrder = order,
			hits = Config.Npc.Street.StunHits,
			covered = {},
			strokes = {},
			strokePoints = 0,
			area = 0,
			totalArea = 100,
			progress = 0,
			paintSeconds = 0,
			streetSlot = false,
			nextWalk = 0,
		}
		m2.items[id] = item
		return item
	end

	local b1 = makeCarried('aaa-first', 1)
	local b2 = makeCarried('mmm-second', 2)
	local b3 = makeCarried('zzz-third', 3)

	-- 验证 Replication.Broadcast 对 carryOrder 变更敏感
	local rep = Replication.new()
	rep:Broadcast(m2:Snapshot())
	table.clear(B.broadcasts)
	b2.carryOrder = 5
	rep:Broadcast(m2:Snapshot())
	check(#B.broadcasts == 1 and B.broadcasts[1].kind == 'Delta' and #B.broadcasts[1].snapshot.items == 1 and B.broadcasts[1].snapshot.items[1].id == b2.id and B.broadcasts[1].snapshot.items[1].carryOrder == 5,
		'Replication.Broadcast emits Delta when carryOrder changes')
	b2.carryOrder = 2

	-- 验证 Client:Carried() 与服务端 Manager:Carried() 顶层顺序一致且抛掷不被 ItemChanged 拒绝
	local snap = m2:Snapshot()
	local clientItems = {}
	for _, iv in snap.items do
		clientItems[iv.id] = iv
	end
	check(clientItems[b1.id].carryOrder == 1 and clientItems[b2.id].carryOrder == 2 and clientItems[b3.id].carryOrder == 3,
		'Snapshot replicates carryOrder for carried bodies')

	B.Players.LocalPlayer = tp
	local Client = require('./StationClient')
	local client2 = setmetatable({ items = clientItems }, Client)
	local clientCarried = client2:Carried()
	local serverCarried = m2:Carried(tp)
	check(#clientCarried == 3 and #serverCarried == 3, 'both client and server see 3 carried bodies')
	check(clientCarried[1].id == b3.id and serverCarried[1].id == b3.id, 'top carried body matches highest carryOrder on both peers')
	check(clientCarried[2].id == b2.id and clientCarried[3].id == b1.id, 'remaining carried stack order matches carryOrder descending')

	B.UnequipTools(tp.Character:FindFirstChildOfClass('Humanoid'))
	table.clear(B.notices)
	B.now += 1
	m2:OnRequest(tp, {
		action = 'Throw',
		target = clientCarried[1].id,
		version = clientCarried[1].version,
		direction = Vector3.zAxis,
	})
	check(#B.notices == 0, 'Throw using Client:Carried()[1] succeeds without ItemChanged rejection')
	check(b3.location == 'Thrown' and b3.holder == nil, 'top carried body transitions to Thrown on server')
	check(m2:Carried(tp)[1].id == b2.id, 'next highest carryOrder body becomes top of shoulder stack')
end

do
	local player, _, _, root = B.CreatePlayer(503, Scene.AutoRuneOutputPrompt.Position)
	manager:AddPlayer(player)
	manager.players[player].levels.carryTool = 4 -- 14 具
	local unfinished = makeBodyItem('auto-output-carried-raw', 'Unpainted', 'Carried')
	unfinished.holder = player
	for index = 1, 15 do
		local body = makeBodyItem('auto-output-batch-' .. tostring(index), 'Painted', 'AutoOutput')
		body.model.Parent = manager.runtime
		manager:PushAutoPaintedItem(body)
	end
	manager:Changed()
	movePlayer(root, Scene.AutoRuneOutputPrompt.Position)
	table.clear(B.notices)
	local outputVersion = manager.stationVersions.AutoOutput
	sendRequest(player, { action = 'Interact', target = 'AutoOutput', version = outputVersion })
	check(manager:CarryCount(player) == 14 and manager:AutoPaintedCount() == 2
		and manager.stationVersions.AutoOutput == outputVersion + 1 and #B.notices == 0,
		'one AutoOutput interaction fills remaining capacity across visible and overflow stock')
	for _, body in manager:Carried(player) do
		check(body == unfinished or (body.stage == 'Painted' and body.progress == 1), 'AutoOutput carries completed rune bodies')
	end
	sendRequest(player, { action = 'Interact', target = 'AutoOutput', version = manager.stationVersions.AutoOutput })
	check(manager:AutoPaintedCount() == 2 and B.notices[1].notice.textId == 'CarryLimitUpgrade', 'full load below max tier prompts upgrade and leaves output stock intact')
	do
		local maxPlayer, _, _, maxRoot = B.CreatePlayer(504, Scene.AutoRuneOutputPrompt.Position)
		manager:AddPlayer(maxPlayer)
		manager.players[maxPlayer].levels.carryTool = 5 -- 满级 20 具
		for index = 1, 20 do
			local body = makeBodyItem('max-carry-body-' .. tostring(index), 'Unpainted', 'Carried')
			body.holder = maxPlayer
		end
		local extraBody = makeBodyItem('max-carry-extra', 'Unpainted', 'Ground')
		movePlayer(maxRoot, extraBody.model:GetPivot().Position)
		table.clear(B.notices)
		local taken = manager:TakeBody(maxPlayer, extraBody)
		check(not taken and B.notices[1] and B.notices[1].notice.textId == 'HandsFull', 'full load at max carry tier keeps HandsFull notice')
		manager.items[extraBody.id] = nil
		extraBody.model:Destroy()
		for index = 1, 20 do
			local id = 'max-carry-body-' .. tostring(index)
			local item = manager.items[id]
			if item then
				manager.items[id] = nil
				item.model:Destroy()
			end
		end
	end
	movePlayer(root, Scene.Altar.Position)
	sendRequest(player, { action = 'Interact', target = 'Altar', version = manager.stationVersions.Altar })
	check(manager:CarryCount(player) == 1 and unfinished.holder == player, 'Altar takes all painted bodies from a mixed load')
	movePlayer(root, Scene.AutoRuneOutputPrompt.Position)
	sendRequest(player, { action = 'Interact', target = 'AutoOutput', version = manager.stationVersions.AutoOutput })
	check(manager:CarryCount(player) == 3 and manager:AutoPaintedCount() == 0, 'AutoOutput takes all stock when it is below remaining capacity')
end

-- 9. 背负躯体时允许从手动/自动药水架领药水，且手上装备任何工具（含药水）时禁止投掷躯体，收起后恢复投掷
do
	B.ResetPlayers()
	table.clear(B.broadcasts)
	table.clear(B.notices)
	local m3 = Manager.new({
		IsActive = function() return true end,
		CanAddCoins = function() return true end,
		AddCoins = function() return true end,
	})
	local tp, tpChar, _, tpRoot, tpBp = B.CreatePlayer(504, Scene.Shelf.Position)
	m3:AddPlayer(tp)
	local body1 = {
		id = 'carry-throw-body-1',
		kind = 'Body',
		stage = 'Unpainted',
		location = 'Carried',
		version = 1,
		model = Instance.new('Model'),
		holder = tp,
		carryOrder = 1,
		hits = Config.Npc.Street.StunHits,
		covered = {},
		strokes = {},
		strokePoints = 0,
		area = 0,
		totalArea = 100,
		progress = 0,
		paintSeconds = 0,
		streetSlot = false,
		nextWalk = 0,
	}
	local rp1 = Instance.new('Part')
	rp1.Name = 'HumanoidRootPart'
	rp1.Parent = body1.model
	local ut1 = Instance.new('Part')
	ut1.Name = 'UpperTorso'
	ut1.Parent = body1.model
	body1.model.PrimaryPart = rp1
	body1.model.Parent = m3.runtime
	m3.items[body1.id] = body1

	m3.shelfCounts[GameData.DefaultWhiteBodyId] = 2
	m3:Changed()
	movePlayer(tpRoot, Scene.Shelf.Position)
	m3:OnRequest(tp, { action = 'Interact', target = 'Shelf', version = m3.stationVersions.Shelf })
	local eqAfterShelf = m3:EquippedPotion(tp)
	check(m3:ShelfCount() == 0 and m3:CarryCount(tp) == 1 and eqAfterShelf ~= nil and eqAfterShelf.stack == 2,
		'player carrying a body can collect manual shelf potions and keeps carried body')

	m3.autoShelfCount = 3
	m3:Changed()
	movePlayer(tpRoot, Scene.AutoShelfPickup.Position)
	m3:OnRequest(tp, { action = 'Interact', target = 'AutoShelf', version = m3.stationVersions.AutoShelf })
	local eqAfterAuto = m3:EquippedPotion(tp)
	check(m3:AutoShelfCount() == 0 and m3:CarryCount(tp) == 1 and eqAfterAuto ~= nil and eqAfterAuto.stack == 5,
		'player carrying a body can collect auto shelf potions and keeps carried body')

	B.now += 1
	m3:OnRequest(tp, {
		action = 'Throw',
		target = body1.id,
		version = body1.version,
		direction = Vector3.zAxis,
	})
	check(body1.location == 'Carried' and body1.holder == tp,
		'ThrowBody is rejected while player has a potion Tool equipped in hand')

	B.UnequipTools(tpChar:FindFirstChildOfClass('Humanoid'))
	check(tpChar:FindFirstChildOfClass('Tool') == nil and m3:EquippedPotion(tp) == nil and eqAfterAuto.model.Parent == tpBp,
		'unequipping tool holsters potion into Backpack')

	B.now += 1
	m3:OnRequest(tp, {
		action = 'Throw',
		target = body1.id,
		version = body1.version,
		direction = Vector3.zAxis,
	})
	check(body1.location == 'Thrown' and body1.holder == nil,
		'ThrowBody succeeds once no tool is equipped in hand')
	m3:Destroy()
end

print(string.format('PASS: %d station distance, toolbar potion isolation, respawn rescue and audio loop assertions', checks))
