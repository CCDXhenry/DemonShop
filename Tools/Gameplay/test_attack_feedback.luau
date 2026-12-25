-- 提取正式客户端和服务端枪械/受击方法，验证弹道校验、服务端伤害与榴弹爆炸、防穿墙、Hitbox 扫描及投掷互斥
local R = require("@lune/roblox")
local B = require("./AttackFeedbackBoundary")
local Rules = require("./HitFeedbackRules")
local Client = require("./AttackFeedbackClient")
local Server = require("./AttackFeedbackServer")
local GameData = require("./GameData")
local Config = require("./GameConfig")
local BulletHitbox = require("./BulletHitbox")
local checks = 0
local function Check(value, message)
	assert(value, message)
	checks += 1
end

local Protocol = require("./VisualProtocol")
Check(
	Protocol.Validate({
		action = "FireBullets",
		bullets = {
			{
				bulletId = 1,
				origin = R.Vector3.new(0, 3, 0),
				direction = R.Vector3.new(0, 0, -1),
				scatterIndex = 0,
			},
		},
	}),
	"valid FireBullets packet accepted"
)
Check(not Protocol.Validate({ action = "FireBullets", bullets = {} }), "empty FireBullets rejected")
local tooManyBullets = {}
for i = 1, 13 do
	tooManyBullets[i] = { bulletId = i, origin = R.Vector3.zero, direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 }
end
Check(not Protocol.Validate({ action = "FireBullets", bullets = tooManyBullets }), ">12 bullets in FireBullets rejected")
Check(
	not Protocol.Validate({
		action = "FireBullets",
		bullets = { { bulletId = 0, origin = R.Vector3.zero, direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
	}),
	"non-positive bulletId rejected"
)
Check(
	not Protocol.Validate({
		action = "FireBullets",
		bullets = { { bulletId = 1, origin = R.Vector3.new(0 / 0, 0, 0), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
	}),
	"NaN origin rejected"
)
Check(
	not Protocol.Validate({
		action = "FireBullets",
		bullets = { { bulletId = 1, origin = R.Vector3.zero, direction = R.Vector3.zero, scatterIndex = 0 } },
	}),
	"zero direction rejected"
)
Check(
	Protocol.Validate({ action = "BulletHit", bulletId = 1, target = "A", hitPosition = R.Vector3.new(1, 2, 3) }),
	"valid BulletHit accepted"
)
Check(not Protocol.Validate({ action = "BulletHit", bulletId = 0, target = "A" }), "invalid BulletHit bulletId rejected")
Check(not Protocol.Validate({ action = "BulletHit", bulletId = 1, target = "" }), "empty BulletHit target rejected")
Check(Protocol.Validate({ action = "ShootingState", shooting = true }), "valid ShootingState accepted")
Check(not Protocol.Validate({ action = "ShootingState", shooting = 1 }), "non-boolean ShootingState rejected")
Check(Protocol.Validate({ action = "PersonalUpgrade", category = "weapon", expectedNextLevel = 13 }), "tier 13 weapon accepted")
Check(not Protocol.Validate({ action = "PersonalUpgrade", category = "weapon", expectedNextLevel = 14 }), "tier 14 weapon rejected")
Check(Protocol.Validate({ action = "Attack", attackSequence = 1, attackPose = R.CFrame.identity, targets = { "A", "B" } }), "valid Attack accepted")
Check(not Protocol.Validate({ action = "Attack", attackSequence = 0 }), "invalid Attack sequence rejected")
Check(not Protocol.Validate({ action = "PersonalUpgrade", category = "runeRange", expectedNextLevel = 6 }), "tier is bounded by category")
Check(not Protocol.Validate({ action = "PersonalUpgrade", category = "unknown", expectedNextLevel = 2 }), "unknown upgrade category is rejected")
Check(Protocol.Validate({ action = "Sprint", sprint = false }), "sprint release is accepted")
Check(not Protocol.Validate({ action = "Sprint", sprint = 1 }), "non-boolean sprint intent is rejected")

local world = R.Instance.new("Folder")
local function Body(name, position)
	local model = R.Instance.new("Model")
	model.Name = name
	model.Parent = world
	local root = R.Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = R.CFrame.new(position)
	root.Position = position
	root.Parent = model
	model.PrimaryPart = root
	local torso = R.Instance.new("Part")
	torso.Name = "UpperTorso"
	torso.CFrame = root.CFrame
	torso.Position = position
	torso.Parent = model
	return model
end

local character = Body("Character", R.Vector3.zero)
local humanoid = R.Instance.new("Humanoid")
humanoid.Parent = character
humanoid.Health = 100
local tool = R.Instance.new("Tool")
tool.Name = "Gun4_0"
tool.Parent = character
B.player.Character = character

local item = { id = "A", model = Body("WhiteNPC", R.Vector3.new(0, 0, -10)), kind = "Body", location = "Street", hits = 0, version = 1 }
local calls = { pose = 0, burst = 0, shake = 0, remove = 0 }
local client = setmetatable({ hitState = Rules.New(), items = { A = item } }, { __index = Client })
client.bodies = {
	AcceptNotice = function() return true end,
	Hit = function() return false end,
	Reject = function() end,
	GetVisualPart = function() return item.model.PrimaryPart end,
	pureModel = false,
}
local carriedBody = { kind = "Body" }
local clientHeld = carriedBody
function client:Held() return clientHeld end
function client:ShoulderOccupied() return clientHeld ~= nil and clientHeld.kind ~= "Body" end
client.hitView = {
	ResetCamera = function() end,
	RejectPose = function() end,
	Apply = function() end,
	Play = function() calls.pose += 1 end,
	Burst = function() calls.burst += 1 end,
	Shake = function() calls.shake += 1 end,
	Remove = function() calls.remove += 1 end,
}

local notice = {
	id = "A",
	version = 2,
	hits = 1,
	hp = 15,
	maxHp = 30,
	started = 10.1,
	direction = R.Vector3.new(0, 0, -1),
	position = R.Vector3.new(0, 0, -10),
	actor = 1,
}
B.now = 10.1
client:OnHit(notice)
client:OnHit(notice)
Check(calls.pose == 1 and calls.burst == 1 and calls.shake == 1, "local confirmed hit plays feedback once and deduplicates")
notice = table.clone(notice)
notice.actor = 2
notice.version = 3
notice.hits = 2
client:OnHit(notice)
Check(calls.pose == 2 and calls.burst == 2 and calls.shake == 1, "other actor animates target only")
notice.version = 2
client:OnHit(notice)
Check(calls.burst == 2, "out of order hit ignored")
notice.version = 4
notice.started = 8
client:OnHit(notice)
Check(calls.burst == 2, "expired observer event ignored")
B.now = 10.9
notice.actor = 0
notice.version = 4
notice.started = 10.1
client:OnHit(notice)
Check(B.healthHits[#B.healthHits].version == 4 and calls.burst == 2, "brute damage updates health beyond pose replay window")
B.now = 11.0
client:OnHit({
	id = "A",
	version = 5,
	hits = 3,
	hp = 0,
	maxHp = 30,
	started = 11.0,
	direction = R.Vector3.new(0, 0, -1),
	position = R.Vector3.new(0, 0, -10),
	actor = 1,
})
Check(calls.remove >= 1 and calls.burst == 3, "final stun hit removes pose and plays final burst")

-- BulletHitbox segment scan checks
local segHits = BulletHitbox.QuerySegmentTargets(
	R.Vector3.new(0, 3, 0),
	R.Vector3.new(0, 3, -30),
	1.5,
	nil,
	{
		{ id = "far", position = R.Vector3.new(0, 3, -20), radius = 1.5 },
		{ id = "near", position = R.Vector3.new(0.5, 3, -8), radius = 1.5 },
		{ id = "miss", position = R.Vector3.new(6, 3, -10), radius = 1.5 },
		{ id = "upstairs", position = R.Vector3.new(0, 3 + Config.Combat.Gun.HitboxHeight, -12), radius = 1.5 },
	}
)
Check(#segHits == 2 and segHits[1].id == "near" and segHits[2].id == "far", "segment scan orders nearest hits and skips miss/other floor")

-- ServerGunCombat checks
local serverHeld = carriedBody
local server = setmetatable({
	closing = false,
	runtime = world,
	data = { IsActive = function() return true end },
	players = { [B.player] = { closing = false, lastThrow = 0, levels = { weapon = 2 } } },
	items = { A = item },
}, { __index = Server })
function server:Root() return character.PrimaryPart end
function server:Held() return serverHeld end
function server:ShoulderOccupied() return serverHeld ~= nil and serverHeld.kind ~= "Body" end
function server:Tell() end
function server:Changed() end

local function Citizen(id, position)
	return { id = id, model = Body(id, position), kind = "Body", location = "Street", hits = 0, hp = 30, version = 1 }
end

local function SetItems(map)
	table.clear(server.items)
	for k, v in map do
		server.items[k] = v
	end
end

local target1 = Citizen("T1", R.Vector3.new(0, 0, -15))
SetItems({ T1 = target1 })
B.raycastResult = nil
B.now = 20
local prevBroadcasts = #B.broadcasts
server:SetShootingState(B.player, { shooting = true })
Check(tool:GetAttribute("IsShooting") == true, "SetShootingState sets IsShooting attribute on equipped gun")
server:FireBullets(B.player, {
	bullets = { { bulletId = 1, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == prevBroadcasts + 1 and B.broadcasts[#B.broadcasts].kind == "RemoteBulletsFired", "valid FireBullets broadcasts RemoteBulletsFired")

-- Too-fast fire rejected
B.now = 20.05
local afterFirstFire = #B.broadcasts
server:FireBullets(B.player, {
	bullets = { { bulletId = 2, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == afterFirstFire, "fire faster than fireInterval * tolerance rejected")

-- Valid BulletHit deals 10 dmg (Gun4_0); three shots stun (30 -> 20 -> 10 -> 0)
B.now = 20.1
server:BulletHit(B.player, { bulletId = 1, target = "T1", hitPosition = target1.model.PrimaryPart.Position })
Check(target1.hp == 20 and target1.hits == 1, "Gun4_0 bullet hit deals 10 damage")
server:BulletHit(B.player, { bulletId = 1, target = "T1" })
Check(target1.hp == 20, "consumed bulletId cannot hit twice")

B.now = 21
server:FireBullets(B.player, {
	bullets = { { bulletId = 2, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
server:BulletHit(B.player, { bulletId = 2, target = "T1" })
Check(target1.hp == 10 and target1.hits == 2, "second Gun4_0 hit leaves 10 HP")
B.now = 21.6
server:FireBullets(B.player, {
	bullets = { { bulletId = 20, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
server:BulletHit(B.player, { bulletId = 20, target = "T1" })
Check(target1.hp == 0 and target1.hits == 3, "third Gun4_0 hit stuns 30 HP NPC")

-- Muzzle distance guard & pellet limit
local target2 = Citizen("T2", R.Vector3.new(0, 0, -15))
SetItems({ T2 = target2 })
B.now = 22
local beforeInvalidFire = #B.broadcasts
server:FireBullets(B.player, {
	bullets = { { bulletId = 3, origin = R.Vector3.new(0, 2, -50), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == beforeInvalidFire, "distant muzzle origin rejected")
server:FireBullets(B.player, {
	bullets = {
		{ bulletId = 4, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 },
		{ bulletId = 5, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 1 },
	},
})
Check(#B.broadcasts == beforeInvalidFire, "extra pellets beyond weapon tier rejected")

-- Wall LoS blocks BulletHit
B.now = 23
server:FireBullets(B.player, {
	bullets = { { bulletId = 6, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
B.raycastResult = { Distance = 2 }
server:BulletHit(B.player, { bulletId = 6, target = "T2" })
Check(target2.hp == 30, "wall obstruction rejects server BulletHit")
B.raycastResult = nil

-- Out of range BulletHit rejected
local farTarget = Citizen("Far", R.Vector3.new(0, 0, -(GameData.GetWeaponByLevel(2).range + Config.Combat.Gun.ServerRangeBuffer + 5)))
SetItems({ T2 = target2, Far = farTarget })
server:BulletHit(B.player, { bulletId = 6, target = "Far" })
Check(farTarget.hp == 30, "beyond range + server buffer rejected")
server:BulletHit(B.player, { bulletId = 6, target = "T2" })
Check(target2.hp == 20, "unconsumed bullet hits valid target once wall cleared")

-- GrenadeLauncher (tier 12 Gun19_1) AOE + BulletExplosion broadcast
local record = server.players[B.player]
record.levels.weapon = 10
tool.Name = GameData.GetWeaponByLevel(10).model
local lightTarget = Citizen("LightShot", R.Vector3.new(12, 0, -16))
SetItems({ LightShot = lightTarget })
B.now = 24
local lightDirection = R.Vector3.new(0.6, 0, -0.8)
server:FireBullets(B.player, {
	bullets = { { bulletId = 10, origin = R.Vector3.new(0, 2, -1), direction = lightDirection, scatterIndex = 0 } },
})
server:BulletHit(B.player, { bulletId = 10, target = "LightShot" })
local lightHit = B.broadcasts[#B.broadcasts]
Check(lightHit.kind == "Hit" and lightHit.id == "LightShot" and (lightHit.direction - lightDirection).Magnitude < 0.0001
	and B.hitDirection == nil and lightTarget.hp == 12, "no-knockback gun uses the projectile heading for presentation only")

record.levels.weapon = 12
tool.Name = GameData.GetWeaponByLevel(12).model
local mainG = Citizen("G1", R.Vector3.new(0, 0, -25))
local nearG = Citizen("G2", R.Vector3.new(8, 0, -25))
local farG = Citizen("G3", R.Vector3.new(30, 0, -25))
SetItems({ G1 = mainG, G2 = nearG, G3 = farG })
B.now = 25
server:FireBullets(B.player, {
	bullets = { { bulletId = 7, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
local beforeExplode = #B.broadcasts
server:BulletHit(B.player, { bulletId = 7, target = "G1", hitPosition = R.Vector3.new(0, 0, -25) })
local sawExplosion = false
for idx = beforeExplode + 1, #B.broadcasts do
	if B.broadcasts[idx].kind == "BulletExplosion" then
		sawExplosion = true
	end
end
Check(sawExplosion and mainG.hp == 0 and nearG.hp == 0 and farG.hp == 30, "Gun19_1 explosion hits within radius and skips outside")

-- A rejected shotgun batch must leave pending bullets, cooldown and observers untouched.
do
	record.levels.weapon = 5
	tool.Name = GameData.GetWeaponByLevel(5).model
	B.now = 26
	local beforeBatch = #B.broadcasts
	local combat = server.gunCombat
	local userId = B.player.UserId
	local pending = combat.pendingBulletsByUser[userId]
	local lastFire = combat.lastFireTimeByUser[userId]
	local function Pellet(bulletId, scatterIndex)
		return {
			bulletId = bulletId,
			origin = R.Vector3.new(0, 2, -1),
			direction = R.Vector3.new(0, 0, -2),
			scatterIndex = scatterIndex,
		}
	end

	for _, invalidPellet in { Pellet(101, 3), Pellet(100, 1), Pellet(101, 0) } do
		server:FireBullets(B.player, { bullets = { Pellet(100, 0), invalidPellet } })
		Check(pending[100] == nil and pending[101] == nil, "rejected batch adds no pending pellets")
		Check(combat.lastFireTimeByUser[userId] == lastFire and #B.broadcasts == beforeBatch,
			"rejected batch neither consumes cooldown nor broadcasts")
	end

	server:FireBullets(B.player, { bullets = { Pellet(100, 0), Pellet(101, 1), Pellet(102, 2) } })
	Check(pending[100] and pending[101] and pending[102] and combat.lastFireTimeByUser[userId] == B.now,
		"valid batch commits all pellets and the cooldown together")
	local fired = B.broadcasts[#B.broadcasts]
	Check(#B.broadcasts == beforeBatch + 1 and fired.kind == "RemoteBulletsFired" and #fired.bullets == 3
		and fired.bullets[2].bulletId == 101 and fired.bullets[2].direction == R.Vector3.new(0, 0, -1),
		"valid batch broadcasts one ordered, normalized notice")
end

-- Wood stick uses the original Attack route and reports the accepted subset.
record.levels.weapon = 1
record.lastAttack = 0
tool.Name = "Melee_WoodStick"
local mFront = Citizen("M1", R.Vector3.new(0, 0, -5))
local mCone = Citizen("M2", R.Vector3.new(3, 0, -5))
local mBehind = Citizen("M3", R.Vector3.new(0, 0, 6))
local mFar = Citizen("M4", R.Vector3.new(0, 0, -30))
local mHigh = Citizen("M5", R.Vector3.new(0, 20, -2))
local mClose = Citizen("M6", R.Vector3.new(0, 0, 0.1))
local meleeItems = { M1 = mFront, M2 = mCone, M3 = mBehind, M4 = mFar, M5 = mHigh, M6 = mClose }
SetItems(meleeItems)
B.now = 26
local beforeMeleeFire = #B.broadcasts
server:FireBullets(B.player, {
	bullets = { { bulletId = 90, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == beforeMeleeFire, "melee weapon rejects FireBullets")
server.players[B.player].lastRequest = B.now
server:OnRequest(B.player, { action = "Attack", attackSequence = 10, targets = { "M1", "M1", "M2", "M4" }, attackPose = R.CFrame.new(0, 0, 500) })
local result = B.notices[#B.notices]
Check(B.broadcasts[beforeMeleeFire + 1].kind == "Swing" and result.kind == "AttackResult" and result.attackSequence == 10, "Attack broadcasts swing and replies with the sequence")
Check(result.hit and table.concat(result.acceptedTargets, ",") == "M1,M2", "Attack returns only unique, eligible target IDs")
Check(mFront.hp == 20 and mCone.hp == 20 and mFar.hp == 30, "wood stick applies one hit per valid target")
Check(B.attackerPosition == character.PrimaryPart.Position, "melee damage uses the authoritative attacker origin")
B.now = 26.1
local beforeCooldown = #B.broadcasts
server:Attack(B.player, { attackSequence = 11, target = "M1" })
Check(#B.broadcasts == beforeCooldown and B.notices[#B.notices].hit == false and mFront.hp == 20, "melee cooldown rejects a swing")
B.now = 26.7
B.raycastResult = { Distance = 2 }
server:Attack(B.player, { attackSequence = 12, target = "M1" })
B.raycastResult = nil
Check(mFront.hp == 10, "range-valid player melee is independent of wall raycasts")
B.now = 27.3
server:Attack(B.player, { attackSequence = 13, target = "M1" })
Check(mFront.hp == 0 and mFront.hits == 3, "three wood-stick hits stun a 30 HP NPC")
B.now = 27.9
server:Attack(B.player, { attackSequence = 14 })
Check(B.broadcasts[#B.broadcasts].kind == "Swing" and B.notices[#B.notices].hit == false, "empty swing still broadcasts")
B.now = 28.5
server:Attack(B.player, { attackSequence = 15, target = "M4" })
Check(B.notices[#B.notices].hit == false and mFar.hp == 30, "out-of-range only swing rejects all targets")

local fullTargetList = table.create(Config.Combat.Melee.MaxTargets, "M1")
Check(Protocol.Validate({ action = "Attack", targets = fullTargetList }), "protocol accepts the target limit")
table.insert(fullTargetList, "M2")
Check(not Protocol.Validate({ action = "Attack", targets = fullTargetList }), "protocol rejects more than the target limit")

-- The input entry point starts a prediction, but only the windup boundary sends it.
local rejected, tracked, hitStops, swings = {}, {}, {}, 0
client.items = meleeItems
client.lastAttack, client.attackSequence = 0, 0
client.initialized = true
client.characterView = {
	Swing = function() swings += 1 end,
	HitStop = function(_, _, final) table.insert(hitStops, final) end,
}
client.bodies.GetVisualPart = function(_, id, partName)
	return meleeItems[id].model:FindFirstChild(partName)
end
client.bodies.TrackPrediction = function(_, id) table.insert(tracked, id) end
client.bodies.Reject = function(_, id) table.insert(rejected, id) end
B.now = 40
B.request = nil
local click = { UserInputType = R.Enum.UserInputType.MouseButton1, Position = R.Vector3.zero }
client:OnInput(click, false)
Check(client.meleeHeld and swings == 1 and B.request == nil, "mouse press starts the local swing without sending damage")
client:UpdateMelee(B.now + Config.Combat.Melee.Windup - 0.001)
Check(B.request == nil and #hitStops == 0, "windup delays hit prediction and request")
B.now += Config.Combat.Melee.Windup
client:UpdateMelee(B.now)
Check(B.request and B.request.action == "Attack" and B.request.attackSequence == 1, "windup sends the Attack sequence once")
Check(table.concat(tracked, ",") == "M6,M2" and #hitStops == 1, "prediction includes close and front targets, skips rear, height, distance and stunned targets")
client:OnNotice({ kind = "AttackResult", attackSequence = 1, hit = true, acceptedTargets = { "M2" } })
Check(table.concat(rejected, ",") == "M6", "partial result rolls back only the rejected prediction")
for index, id in { "M2", "M6" } do
	client:OnHit({ id = id, version = 20 + index, hits = 3, hp = 0, maxHp = 30, started = B.now,
		direction = R.Vector3.zAxis, position = meleeItems[id].model.PrimaryPart.Position, actor = 1, attackSequence = 1 })
end
Check(#hitStops == 2 and hitStops[2] == true, "two confirmed final hits play one final feedback")
B.now = 40.55
client:UpdateMelee(B.now)
Check(swings == 2, "holding the mouse repeats after a weapon interval")
client:OnRelease(click)
B.now = 40.75
client:UpdateMelee(B.now)
client:OnNotice({ kind = "AttackResult", attackSequence = 2, hit = false })
Check(not client.meleeHeld and #rejected == 3 and client.hitState.pending[2] == nil, "release stops repeat and a total rejection rolls back all predicted targets")
B.now = 41.2
client:SetAttackHeld(true)
Check(swings == 3 and client.meleeHeld, "touch binding starts a swing through the shared input method")
tool.Name = "Gun4_0"
B.request = nil
B.now = 41.5
client:UpdateMelee(B.now)
Check(not client.meleeHeld and B.request == nil, "switching to a gun cancels an unfinished swing")
tool.Name = "Melee_WoodStick"

B.now = 42
client:SetAttackHeld(true)
B.windowOpen = true
B.request = nil
B.now = 42.2
client:UpdateMelee(B.now)
B.windowOpen = false
Check(not client.meleeHeld and B.request == nil, "opening a window cancels held melee and the outstanding windup")
B.now = 43
client:SetAttackHeld(true)
character.PrimaryPart.CFrame = R.CFrame.Angles(0, math.pi, 0)
B.now += Config.Combat.Melee.Windup
client:UpdateMelee(B.now)
local turnedTargets = table.concat(B.request.targets, ",")
Check(turnedTargets == "M6,M3", "hit scan should use the facing at the end of windup, got " .. turnedTargets)
client:SetAttackHeld(false)
client:CancelHitFeedback()
character.PrimaryPart.CFrame = R.CFrame.identity

local remote = Body("Remote", R.Vector3.new(8, 0, 2))
local remoteTool = R.Instance.new("Tool")
remoteTool.Name, remoteTool.Parent = "Melee_WoodStick", remote
local trail = R.Instance.new("Trail")
trail.Name, trail.Enabled, trail.Parent = "SwingTrail", false, remoteTool
B.remotePlayers = { [2] = { Character = remote } }
local soundsBefore = #B.sounds
client:OnNotice({ kind = "Swing", actor = 1 })
Check(#B.sounds == soundsBefore, "the local client ignores its own swing broadcast")
client:OnNotice({ kind = "Swing", actor = 2 })
Check(trail.Enabled and B.sounds[#B.sounds].position == remote.PrimaryPart.Position, "remote player swing plays trail and positional audio")
B.delayed()
Check(not trail.Enabled, "remote trail ends after the pulse")
local brutePosition = R.Vector3.new(5, 0, 8)
client:OnNotice({ kind = "Swing", actor = -1, bruteWeapon = true, position = brutePosition })
Check(B.sounds[#B.sounds].name == "AttackSwing" and B.sounds[#B.sounds].position == brutePosition, "brute swing plays positional audio")

local GunView = require("./AttackFeedbackGunView")
local facing = { Health = 100, AutoRotate = true, CameraOffset = R.Vector3.zero, GetState = function() return R.Enum.HumanoidStateType.Running end }
B.player.Character = {
	FindFirstChildOfClass = function() return facing end,
	FindFirstChild = function() return character.PrimaryPart end,
	GetChildren = function() return { tool } end,
}
local aimIndicators, fired = {}, 0
local gunView = setmetatable({
	host = { isAimAllowed = function() return true end, ui = { SetReticleActive = function(_, active) table.insert(aimIndicators, active) end } },
	reticleFrame = { Visible = false },
	fireHeld = true,
	weaponStates = {},
	SyncShootingState = function() end,
	TryFire = function() fired += 1 end,
	UpdateBullets = function() end,
}, { __index = GunView })
tool.Name = "Gun4_0"
gunView:Update(0.016)
Check(not facing.AutoRotate and facing.CameraOffset == Config.Combat.Gun.TouchCameraOffset and gunView.reticleFrame.Visible and fired == 1, "equipped firearm still aims and fires")
tool.Name = "Melee_WoodStick"
gunView:Update(0.016)
Check(facing.AutoRotate and facing.CameraOffset == R.Vector3.zero and not gunView.reticleFrame.Visible and not aimIndicators[#aimIndicators] and not gunView.fireHeld and fired == 1, "switching to a stick restores free third person and hides the reticle")
B.player.Character = character

-- Holster/painting/shoulder guards + armed throw block
record.levels.weapon = 2
tool.Name = "Gun4_0"
SetItems({ T2 = target2 })
tool.Parent = nil
B.now = 29
local beforeGuard = #B.broadcasts
server:FireBullets(B.player, {
	bullets = { { bulletId = 8, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == beforeGuard, "unequipped weapon rejects FireBullets")
tool.Parent = character
serverHeld = { kind = "Potion" }
B.now = 30
server:FireBullets(B.player, {
	bullets = { { bulletId = 8, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == beforeGuard, "non-body shoulder load blocks FireBullets")
serverHeld = carriedBody
server.paint = { player = B.player }
B.now = 31
server:FireBullets(B.player, {
	bullets = { { bulletId = 8, origin = R.Vector3.new(0, 2, -1), direction = R.Vector3.new(0, 0, -1), scatterIndex = 0 } },
})
Check(#B.broadcasts == beforeGuard, "painting blocks FireBullets")
server.paint = nil

local top = { id = "Top", version = 7, kind = "Body", stage = "Painted" }
local stack = { top, carriedBody }
function server:Carried() return stack end
function server:Restack() end
record.lastThrow = 0
local throw = { target = top.id, version = top.version, direction = R.Vector3.zAxis }
B.now = 32
server:Throw(B.player, throw)
Check(B.tossed == nil and record.lastThrow == 0, "equipped weapon blocks throw without spending cooldown")
tool.Parent = nil
server:Throw(B.player, throw)
Check(B.tossed == top and B.restoreTool == false and record.lastThrow == B.now, "holstering allows throwing top body")
table.remove(stack, 2)
B.tossed = nil
B.now += 2
server:Throw(B.player, throw)
Check(B.tossed == top and B.restoreTool == false, "last manual throw leaves weapon holstered")

-- ManualThrowController equip cancellation check
B.request = nil
local ThrowController = require("./ManualThrowController")
local function signal()
	local listener = nil
	return {
		Connect = function(_, callback)
			listener = callback
			return { Disconnect = function() listener = nil end }
		end,
		Fire = function(_, ...)
			if listener then listener(...) end
		end,
	}
end
local equipped = false
local hidden = 0
local equippedSignal = signal()
local inputSignal = signal()
B.player.Character = { ChildAdded = equippedSignal }
local mouse = {
	UserInputType = R.Enum.UserInputType.MouseButton1,
	UserInputState = R.Enum.UserInputState.Begin,
	GetPropertyChangedSignal = function() return inputSignal end,
}
local controller = setmetatable({
	host = { TopBody = function() return top end, CanAim = function() return not equipped end },
	preview = { Hide = function() hidden += 1 end },
	aimPreviewEnabled = true,
	AimDirection = function() return R.Vector3.zAxis end,
	nextThrow = 0,
}, ThrowController)
Check(controller:OnMouseBegan(mouse) and controller.input == mouse, "holstered weapon permits starting throw aim")
equipped = true
equippedSignal:Fire(tool)
equipped = false
Check(controller.input == nil and hidden == 1, "weapon equip cancels throw aim")
controller:OnInputEnded(mouse)
Check(B.request == nil, "releasing cancelled aim never sends throw")
controller:OnMouseBegan(mouse)
equipped = true
controller:OnInputEnded(mouse)
Check(B.request == nil, "release checks equipment state before event delivery")
equipped = false
controller:OnMouseBegan(mouse)
controller:OnInputEnded(mouse)
Check(B.request and B.request.action == "Throw" and B.request.target == top.id, "new throw aim works after holstering")

-- ManualThrowController direct throw mode (AimPreviewEnabled == false by default)
B.now = 10
B.request = nil
local directController = setmetatable({
	host = { TopBody = function() return top end, CanAim = function() return not equipped end },
	preview = nil,
	AimDirection = function() return R.Vector3.zAxis end,
	nextThrow = 0,
}, ThrowController)
Check(directController:OnMouseBegan(mouse) and directController.input == nil, "direct throw fires on click without entering aim state")
Check(B.request and B.request.action == "Throw" and B.request.target == top.id and B.request.version == top.version, "direct throw dispatches Throw request immediately")
B.request = nil
Check(directController:OnMouseBegan(mouse) == true and B.request == nil, "cooldown blocks repeated direct throw")
Check(not directController:OnInputEnded(mouse) and B.request == nil, "mouse release does not double-throw in direct mode")
B.now = 11
local touch = {
	UserInputType = R.Enum.UserInputType.Touch,
	UserInputState = R.Enum.UserInputState.Begin,
	GetPropertyChangedSignal = function() return inputSignal end,
}
directController:OnStickBegan(touch)
Check(B.request and B.request.action == "Throw" and B.request.target == top.id, "mobile stick tap throws immediately in direct mode")
Check(directController.stickOrigin == nil and directController.input == nil, "direct throw skips stick drag state")
B.now = 12
B.request = nil
equipped = true
Check(directController:OnMouseBegan(mouse) == true and B.request == nil, "equipped weapon blocks direct throw")
equipped = false
directController:Update(B.now)
Check(directController.input == nil, "direct throw Update is safe without preview")

-- Hitscan 3D cylinder intersection tests
local BulletHitbox = require("./BulletHitbox")
local cands = {
	{ id = "Far", position = R.Vector3.new(0, 2, -20), radius = 1.6, halfHeight = 3.0 },
	{ id = "Near", position = R.Vector3.new(0, 2, -10), radius = 1.6, halfHeight = 3.0 },
	{ id = "High", position = R.Vector3.new(0, 12, -10), radius = 1.6, halfHeight = 3.0 },
}
local rayHits = BulletHitbox.QueryRayTargets3D(R.Vector3.new(0, 10, 0), R.Vector3.new(0, 1, -25), 0.2, 6, cands)
Check(#rayHits == 1 and rayHits[1].id == "Far", "3D angled ray passes over Near (y=6.4>5) and hits Far (y=2.8)")
local lowRayHits = BulletHitbox.QueryRayTargets3D(R.Vector3.new(0, 4, 0), R.Vector3.new(0, 1, -25), 0.2, 6, cands)
Check(#lowRayHits == 2 and lowRayHits[1].id == "Near" and lowRayHits[2].id == "Far", "3D low ray hits Near before Far")
local missHits = BulletHitbox.QueryRayTargets3D(R.Vector3.new(10, 10, 0), R.Vector3.new(10, 1, -25), 0.2, 6, cands)
Check(#missHits == 0, "3D ray misses cylinders outside radius")
local vertHits = BulletHitbox.QueryRayTargets3D(R.Vector3.new(0, 10, -10), R.Vector3.new(0, -2, -10), 0.1, 6, { cands[2] })
Check(#vertHits == 1 and vertHits[1].hitNormal.Y > 0.9, "near-vertical ray hits cylinder top cap")

-- Headshot precision tests (head center, edge buffer, chest exclusion, tall monster head above halfHeight)
local headTarget = {
	id = "HeadTarget",
	position = R.Vector3.new(0, 2, -10),
	radius = 1.6,
	halfHeight = 3.0,
	headPosition = R.Vector3.new(0, 3.8, -10),
	headRadius = 0.65,
	allowHeadshot = true,
}
local centerHeadHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 3.8, 0),
	R.Vector3.new(0, 3.8, -20),
	0,
	6,
	{ headTarget }
)
Check(
	#centerHeadHits == 1 and centerHeadHits[1].isHeadshot == true and (centerHeadHits[1].hitPosition - headTarget.headPosition).Magnitude < 0.05,
	"headshot center ray hits headPosition directly rather than outer cylinder wall"
)
local edgeOffset = headTarget.headRadius + 0.25 -- within ClientHeadEdgeBuffer (0.28)
local edgeHeadHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(edgeOffset, 3.8, 0),
	R.Vector3.new(edgeOffset, 3.8, -20),
	0,
	6,
	{ headTarget }
)
Check(#edgeHeadHits == 1 and edgeHeadHits[1].isHeadshot == true, "ray grazing head edge within buffer counts as headshot")
local chestHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 2.4, 0),
	R.Vector3.new(0, 2.4, -20),
	0,
	6,
	{ headTarget }
)
Check(#chestHits == 1 and chestHits[1].isHeadshot == false, "ray hitting chest must not count as headshot")
local shoulderHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(1.1, 3.5, 0),
	R.Vector3.new(1.1, 3.5, -20),
	0,
	6,
	{ headTarget }
)
Check(#shoulderHits == 1 and shoulderHits[1].isHeadshot == false, "ray hitting shoulder outside head buffer must not count as headshot")
local tallMonster = {
	id = "TallMonster",
	position = R.Vector3.new(0, 3, -15),
	radius = 2.0,
	halfHeight = 3.0, -- top cap = 6.0, below headPosition.Y = 7.5
	headPosition = R.Vector3.new(0, 7.5, -15),
	headRadius = 0.85,
	allowHeadshot = true,
}
local tallHeadHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 7.5, 0),
	R.Vector3.new(0, 7.5, -25),
	0,
	6,
	{ tallMonster }
)
Check(#tallHeadHits == 1 and tallHeadHits[1].isHeadshot == true, "tall monster head above default halfHeight is still hittable as headshot")

-- Hit-reaction headshot precision tests (leaning back beyond cylinder, standing head capsule, midpoint, chest exclusion)
local hitReactTarget = {
	id = "HitReactNpc",
	position = R.Vector3.new(0, 2, -10),
	radius = 1.6,
	halfHeight = 3.0,
	headPosition = R.Vector3.new(0, 3.2, -11.4), -- leaned back 1.4 studs and crouched during hit-reaction
	secondaryHeadPosition = R.Vector3.new(0, 3.8, -10), -- original standing head reference
	headRadius = 0.65,
	allowHeadshot = true,
}
local leanBackHeadHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 3.2, 0),
	R.Vector3.new(0, 3.2, -20),
	0,
	6,
	{ hitReactTarget }
)
Check(#leanBackHeadHits == 1 and leanBackHeadHits[1].isHeadshot == true, "hit-reaction leaning-back head position counts as headshot")
local standingHeadHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 3.8, 0),
	R.Vector3.new(0, 3.8, -20),
	0,
	6,
	{ hitReactTarget }
)
Check(#standingHeadHits == 1 and standingHeadHits[1].isHeadshot == true, "follow-up shot staying on standing head counts as headshot during hit-reaction")
local capsuleMidHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(-10, 3.5, -10.7),
	R.Vector3.new(10, 3.5, -10.7),
	0,
	6,
	{ hitReactTarget }
)
Check(#capsuleMidHits == 1 and capsuleMidHits[1].isHeadshot == true, "ray passing midpoint of hit-reaction head capsule counts as headshot")
local hitReactChestHits = BulletHitbox.QueryRayTargets3D(
	R.Vector3.new(0, 2.0, 0),
	R.Vector3.new(0, 2.0, -20),
	0,
	6,
	{ hitReactTarget }
)
Check(#hitReactChestHits == 1 and hitReactChestHits[1].isHeadshot == false, "chest hit during hit-reaction must not count as headshot")

-- ProcessingNet hitscan FireBullets validation
local NetValidate = require("./VisualProtocol").Validate
Check(NetValidate({
	action = "FireBullets",
	bullets = {
		{
			bulletId = 1,
			origin = R.Vector3.new(0, 2, 0),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
			endPosition = R.Vector3.new(0, 2, -15),
			hits = { { target = "T1", hitPosition = R.Vector3.new(0, 2, -10) } },
		},
	},
}), "valid hitscan FireBullets payload passes net validation")
Check(not NetValidate({
	action = "FireBullets",
	bullets = {
		{
			bulletId = 1,
			origin = R.Vector3.new(0, 2, 0),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
			hits = {},
		},
	},
}), "empty hits array fails net validation")
Check(not NetValidate({
	action = "FireBullets",
	bullets = {
		{
			bulletId = 1,
			origin = R.Vector3.new(0, 2, 0),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
			endPosition = R.Vector3.new(0 / 0, 0, 0),
		},
	},
}), "non-finite endPosition fails net validation")

-- ServerGunCombat hitscan instant damage, duplicate BulletHit ignored, wall LOS blocking, and rocket launcher unchanged
B.NPC.IsTargetable = function(item) return item.kind == "Body" and item.location == "Street" and item.hits < Config.Npc.Street.StunHits end
local hitTarget = Body("HT1", R.Vector3.new(0, 2, -12))
hitTarget.kind, hitTarget.location, hitTarget.hits, hitTarget.hp, hitTarget.maxHp, hitTarget.version = "Body", "Street", 0, 30, 30, 1
record.levels.weapon = 2
tool.Name = "Gun4_0"
tool.Parent = character
SetItems({ HT1 = hitTarget })
server.gunCombat = nil
B.raycastResult = nil
B.broadcasts = {}
B.now = 40
server:FireBullets(B.player, {
	bullets = {
		{
			bulletId = 101,
			origin = R.Vector3.new(0, 2, -1),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
			endPosition = R.Vector3.new(0, 2, -12),
			hits = { { target = "HT1", hitPosition = R.Vector3.new(0, 2, -12) } },
		},
	},
})
Check(hitTarget.hp == 15 and #B.broadcasts >= 2 and B.broadcasts[1].kind == "RemoteBulletsFired" and B.broadcasts[1].bullets[1].endPosition ~= nil, "hitscan FireBullets deals damage immediately and broadcasts endPosition")
local hpAfterHitscan = hitTarget.hp
server:BulletHit(B.player, { bulletId = 101, target = "HT1", hitPosition = R.Vector3.new(0, 2, -12) })
Check(hitTarget.hp == hpAfterHitscan, "forged BulletHit for hitscan bulletId is ignored")

-- Wall LOS blocks hitscan damage
B.raycastResult = { Distance = 3, Position = R.Vector3.new(0, 2, -4), Normal = R.Vector3.new(0, 0, 1) }
B.now = 42
server:FireBullets(B.player, {
	bullets = {
		{
			bulletId = 102,
			origin = R.Vector3.new(0, 2, -1),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
			endPosition = R.Vector3.new(0, 2, -12),
			hits = { { target = "HT1", hitPosition = R.Vector3.new(0, 2, -12) } },
		},
	},
})
Check(hitTarget.hp == hpAfterHitscan, "wall obstruction blocks hitscan damage")
B.raycastResult = nil

-- Rocket launcher (Lv5 GrenadeLauncher) keeps two-stage projectile flow + explosion AOE
local rTarget1 = Body("RT1", R.Vector3.new(0, 2, -15))
rTarget1.kind, rTarget1.location, rTarget1.hits, rTarget1.hp, rTarget1.maxHp, rTarget1.version = "Body", "Street", 0, 30, 30, 1
local rTarget2 = Body("RT2", R.Vector3.new(4, 2, -15))
rTarget2.kind, rTarget2.location, rTarget2.hits, rTarget2.hp, rTarget2.maxHp, rTarget2.version = "Body", "Street", 0, 30, 30, 1
record.levels.weapon = 5
tool.Name = "Gun19_1"
SetItems({ RT1 = rTarget1, RT2 = rTarget2 })
B.broadcasts = {}
B.now = 45
server:FireBullets(B.player, {
	bullets = {
		{
			bulletId = 201,
			origin = R.Vector3.new(0, 2, -1),
			direction = R.Vector3.new(0, 0, -1),
			scatterIndex = 0,
		},
	},
})
Check(rTarget1.hp == 30 and rTarget2.hp == 30 and B.broadcasts[1].kind == "RemoteBulletsFired" and B.broadcasts[1].bullets[1].endPosition == nil, "rocket launcher FireBullets stays pending without instant hit")
server:BulletHit(B.player, { bulletId = 201, target = "RT1", hitPosition = R.Vector3.new(0, 2, -15) })
local sawExplosion = false
for _, b in B.broadcasts do
	if b.kind == "BulletExplosion" then sawExplosion = true end
end
Check(rTarget1.hp == 0 and rTarget2.hp == 0 and sawExplosion, "rocket launcher BulletHit triggers damage and AOE explosion")

print(string.format("PASS: %d melee, gun combat and hit feedback assertions (production methods; network/clock/physics mocked)", checks))
