-- 服务端枪械战斗与装备绑定模块：管理枪械附件焊接、开火校验、防穿墙命中与榴弹爆炸
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameData = require(Shared.GameData)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local BulletPassiveRules = require(Shared.BulletPassiveRules)
local ProfileRules = require(Shared.PlayerProfileRules)
local NPC = require(script.Parent.NPC)

local function ScalePlayerDirectDamage(actorPlayer: Player?, baseDamage: number): number
	if not actorPlayer then
		return baseDamage
	end
	local rawLv = actorPlayer:GetAttribute("Upgrade_BonusDamage")
	local lv = if type(rawLv) == "number" then rawLv else 0
	return ProfileRules.ApplyBonusAttackDamage(baseDamage, lv)
end

local ServerGunCombat = {}
ServerGunCombat.__index = ServerGunCombat

type PendingBullet = {
	weaponLevel: number,
	origin: Vector3,
	direction: Vector3,
	scatterIndex: number,
	firedAt: number,
	pierceRemaining: number,
	hitCount: number,
	hitTargets: { [string]: boolean },
	consumed: boolean,
}

type BurnEntry = {
	targetId: string,
	actorPlayer: Player?,
	actorUserId: number,
	damagePerTick: number,
	tickInterval: number,
	nextTickAt: number,
	expiresAt: number,
	weaponLevel: number,
}

type ToolBinding = {
	tool: Tool,
	handle: BasePart,
	playerEffectWeld: Weld?,
	bagHandleWeld: Weld?,
	baseWeld: Weld?,
	baseIdleTrack: AnimationTrack?,
	connections: { RBXScriptConnection },
}

export type HorrorTargetRef = {
	id: string,
	position: Vector3,
}

export type Host = {
	runtime: Folder,
	items: { [string]: Types.Item },
	isClosing: () -> boolean,
	isPlayerActive: (player: Player) -> boolean,
	isPainting: (player: Player) -> boolean,
	isShoulderOccupied: (player: Player) -> boolean,
	getWeaponLevel: (player: Player) -> number?,
	getRoot: (player: Player) -> BasePart?,
	tell: (player: Player, textId: any, args: { string }?) -> (),
	changed: () -> (),
	getHorrorTarget: ((id: string) -> { position: Vector3, alive: boolean, radius: number?, halfHeight: number?, headY: number?, allowHeadshot: boolean? }?)?,
	damageHorrorTarget: ((player: Player?, id: string, damage: number, hitPos: Vector3, weaponLevel: number, isHeadshot: boolean?, damageSource: string?) -> boolean)?,
	freezeHorrorTarget: ((id: string, duration: number, slowFactor: number) -> boolean)?,
	getHorrorTargetsInRadius: ((center: Vector3, radius: number, heightTol: number) -> { HorrorTargetRef })?,
}

export type Controller = typeof(setmetatable({} :: {
	host: Host,
	lastFireTimeByUser: { [number]: number },
	pendingBulletsByUser: { [number]: { [number]: PendingBullet } },
	activeBurns: { [string]: BurnEntry },
	toolBindings: { [Tool]: ToolBinding },
}, ServerGunCombat))

local function FlatDirection(dir: Vector3): Vector3?
	local flat = Vector3.new(dir.X, 0, dir.Z)
	if flat.Magnitude < 0.0001 then
		return nil
	end
	return flat.Unit
end

local function TargetPosition(item: Types.Item): Vector3?
	local torso = item.model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso.Position
	end
	local primary = item.model.PrimaryPart
	return if primary then primary.Position else nil
end

local function BuildStaticLineOfSightParams(runtime: Folder): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local excluded: { Instance } = { runtime }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(excluded, p.Character)
		end
	end
	params.FilterDescendantsInstances = excluded
	return params
end

local function HasClearLineOfSight(origin: Vector3, targetPos: Vector3, runtime: Folder): boolean
	local delta = targetPos - origin
	local dist = delta.Magnitude
	if dist <= 1.5 then
		return true
	end
	local params = BuildStaticLineOfSightParams(runtime)
	local hit = workspace:Raycast(origin, delta, params)
	if not hit then
		return true
	end
	return hit.Distance >= dist - 1.5
end

local function CollectToolBinding(tool: Tool): ToolBinding?
	local handle = tool:FindFirstChild("Handle")
	if not handle or not handle:IsA("BasePart") then
		return nil
	end
	local binding: ToolBinding = {
		tool = tool,
		handle = handle,
		playerEffectWeld = nil,
		bagHandleWeld = nil,
		baseWeld = nil,
		baseIdleTrack = nil,
		connections = {},
	}
	local playerEffect = tool:FindFirstChild("PlayerEffect")
	if playerEffect then
		local weld = playerEffect:FindFirstChild("Weld")
		if weld and weld:IsA("Weld") then
			binding.playerEffectWeld = weld
		end
	end
	local bag = tool:FindFirstChild("Bag")
	if bag then
		local bagHandle = bag:FindFirstChild("Handle")
		local weld = if bagHandle then bagHandle:FindFirstChild("Weld") else nil
		if weld and weld:IsA("Weld") then
			binding.bagHandleWeld = weld
		end
	end
	local base = tool:FindFirstChild("Base")
	if base then
		local baseRoot = base:FindFirstChild("RootPart")
		local weld = if baseRoot then baseRoot:FindFirstChild("Weld") else nil
		if weld and weld:IsA("Weld") then
			binding.baseWeld = weld
		end
		local animController = base:FindFirstChild("AnimationController")
		local animator = if animController then animController:FindFirstChild("Animator") else nil
		local anims = base:FindFirstChild("Animations")
		local idle = if anims then anims:FindFirstChild("IdleAnimation") else nil
		if animator and animator:IsA("Animator") and idle and idle:IsA("Animation") then
			local ok, track = pcall(function(): AnimationTrack
				return animator:LoadAnimation(idle)
			end)
			if ok then
				binding.baseIdleTrack = track
			end
		end
	end
	return binding
end

local function ApplyEquippedWelds(character: Model, binding: ToolBinding): ()
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local upperTorso = character:FindFirstChild("UpperTorso")
	if binding.playerEffectWeld and humanoid and root and root:IsA("BasePart") then
		binding.playerEffectWeld.C0 = CFrame.new(0, humanoid.HipHeight + root.Size.Y * 0.5, 0)
		binding.playerEffectWeld.Part1 = root
	end
	if binding.bagHandleWeld and upperTorso and upperTorso:IsA("BasePart") then
		binding.bagHandleWeld.Part1 = upperTorso
	end
	if binding.baseWeld and humanoid and root and root:IsA("BasePart") then
		binding.baseWeld.C1 = CFrame.new(0, -root.Size.Y * 0.5 - humanoid.HipHeight, 0)
		binding.baseWeld.Part1 = root
		if binding.baseIdleTrack then
			binding.baseIdleTrack:Play()
		end
	end
end

local function ApplyUnequippedWelds(binding: ToolBinding): ()
	if binding.playerEffectWeld then
		binding.playerEffectWeld.Part1 = binding.handle
	end
	if binding.bagHandleWeld then
		binding.bagHandleWeld.Part1 = binding.handle
	end
	if binding.baseIdleTrack and binding.baseIdleTrack.IsPlaying then
		binding.baseIdleTrack:Stop()
	end
	if binding.baseWeld then
		binding.baseWeld.Part1 = binding.handle
	end
end

function ServerGunCombat.new(host: Host): Controller
	return setmetatable({
		host = host,
		lastFireTimeByUser = {},
		pendingBulletsByUser = {},
		activeBurns = {},
		toolBindings = {},
	}, ServerGunCombat)
end

function ServerGunCombat.BindWeaponTool(self: Controller, tool: Tool): ()
	if self.toolBindings[tool] then
		return
	end
	local binding = CollectToolBinding(tool)
	if not binding then
		return
	end
	self.toolBindings[tool] = binding
	table.insert(binding.connections, tool.Equipped:Connect(function(): ()
		local character = tool.Parent
		if character and character:IsA("Model") then
			ApplyEquippedWelds(character, binding)
		end
	end))
	table.insert(binding.connections, tool.Unequipped:Connect(function(): ()
		tool:SetAttribute("IsShooting", false)
		ApplyUnequippedWelds(binding)
	end))
	table.insert(binding.connections, tool.Destroying:Connect(function(): ()
		for _, conn in binding.connections do
			conn:Disconnect()
		end
		table.clear(binding.connections)
		if binding.baseIdleTrack then
			if binding.baseIdleTrack.IsPlaying then
				binding.baseIdleTrack:Stop()
			end
			binding.baseIdleTrack:Destroy()
			binding.baseIdleTrack = nil
		end
		self.toolBindings[tool] = nil
	end))
end

function ServerGunCombat.SetShootingState(self: Controller, player: Player, request: Types.Request): ()
	local character = player.Character
	local level = self.host.getWeaponLevel(player)
	if not character or not level or self.host.isClosing() or not self.host.isPlayerActive(player) then
		return
	end
	local tier = PersonalRules.GetWeaponTier(level)
	local tool = character:FindFirstChild(tier.model)
	if not tool or not tool:IsA("Tool") then
		return
	end
	local shooting = request.shooting == true
		and not self.host.isPainting(player)
		and not self.host.isShoulderOccupied(player)
	tool:SetAttribute("IsShooting", shooting)
end

local function PruneExpiredBullets(bucket: { [number]: PendingBullet }, cutoff: number): ()
	for bulletId, info in bucket do
		if info.firedAt < cutoff then
			bucket[bulletId] = nil
		end
	end
end

local function ItemHeadPosition(item: Types.Item): Vector3?
	local head = item.model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end
	local torso = TargetPosition(item)
	if torso then
		return torso + Vector3.new(0, 1.4, 0)
	end
	return nil
end

local function VerifyHeadshot(
	item: Types.Item?,
	horrorTarget: { position: Vector3, alive: boolean, radius: number?, halfHeight: number?, headY: number?, allowHeadshot: boolean? }?,
	hitPos: Vector3,
	tier: GameData.WeaponConfig,
	claimedHeadshot: boolean?
): boolean
	if claimedHeadshot ~= true or tier.headshotMultiplier <= 1 then
		return false
	end
	if item then
		local headPos = ItemHeadPosition(item)
		if not headPos then
			return false
		end
		if (hitPos - headPos).Magnitude <= Config.Combat.Headshot.ServerHeadRadiusTolerance then
			return true
		end
		local dx = hitPos.X - headPos.X
		local dz = hitPos.Z - headPos.Z
		return (dx * dx + dz * dz) <= 9.0 and hitPos.Y >= headPos.Y - 1.2
	end
	if horrorTarget and horrorTarget.allowHeadshot == true and horrorTarget.headY ~= nil then
		return hitPos.Y >= horrorTarget.headY - Config.Combat.Headshot.ServerMonsterHeadMargin
	end
	return false
end

local ApplyVerifiedHit: (
	self: Controller,
	player: Player,
	root: BasePart,
	tier: GameData.WeaponConfig,
	weaponLevel: number,
	origin: Vector3,
	direction: Vector3,
	scatterIndex: number,
	pierceHitIndex: number,
	targetId: string,
	requestHitPosition: Vector3?,
	now: number,
	allowExplosion: boolean,
	claimedHeadshot: boolean?
) -> (boolean, boolean)

function ServerGunCombat.OnFireBullets(self: Controller, player: Player, request: Types.Request): ()
	if self.host.isClosing() or not self.host.isPlayerActive(player) then
		return
	end
	if self.host.isPainting(player) or self.host.isShoulderOccupied(player) then
		return
	end
	local root = self.host.getRoot(player)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local level = self.host.getWeaponLevel(player)
	if not root or not character or not humanoid or humanoid.Health <= 0 or not level then
		return
	end
	local tier = PersonalRules.GetWeaponTier(level)
	if PersonalRules.IsMeleeWeapon(level) then
		return
	end
	local weapon = character:FindFirstChild(tier.model)
	if not weapon or not weapon:IsA("Tool") then
		return
	end
	local bullets = request.bullets
	if not bullets or #bullets == 0 then
		return
	end
	local maxPellets = PersonalRules.GetWeaponPelletCount(level)
	if #bullets > maxPellets then
		return
	end
	local now = workspace:GetServerTimeNow()
	local userId = player.UserId
	local lastFire = self.lastFireTimeByUser[userId] or 0
	local effectiveInterval = BulletPassiveRules.GetEffectiveFireInterval(tier)
	local minInterval = effectiveInterval * Config.Combat.Gun.FireIntervalTolerance
	if now - lastFire < minInterval then
		return
	end
	local pierceRemaining = BulletPassiveRules.GetPierceCount(tier)
	local bucket = self.pendingBulletsByUser[userId]
	local cutoff = now - Config.Combat.Gun.PendingLifetime
	local isHitscan = PersonalRules.IsHitscanWeapon(level)
	local seenBulletIds: { [number]: boolean } = {}
	local pendingBatch: { [number]: PendingBullet } = {}
	local scatterIndices: { [number]: boolean } = {}
	local sanitized: { Types.FireBulletNetInfo } = {}
	local maxEndRange = tier.range + Config.Combat.Gun.ServerRangeBuffer
	for _, info in bullets do
		local bulletId, scatterIndex = info.bulletId, info.scatterIndex
		if bulletId <= 0 or bulletId % 1 ~= 0 or seenBulletIds[bulletId] then
			return
		end
		local existing = if bucket then bucket[bulletId] else nil
		if existing and existing.firedAt >= cutoff then
			return
		end
		if scatterIndex < 0 or scatterIndex >= maxPellets or scatterIndex % 1 ~= 0 or scatterIndices[scatterIndex] then
			return
		end
		if (info.origin - root.Position).Magnitude > Config.Combat.Gun.MuzzleOriginTolerance then
			return
		end
		if info.direction.Magnitude < 0.0001 then
			return
		end
		local unitDir = info.direction.Unit
		seenBulletIds[bulletId] = true
		scatterIndices[scatterIndex] = true
		if isHitscan then
			local endPos = if info.endPosition and (info.endPosition - info.origin).Magnitude <= maxEndRange
				then info.endPosition
				else info.origin + unitDir * tier.range
			table.insert(sanitized, {
				bulletId = bulletId,
				origin = info.origin,
				direction = unitDir,
				scatterIndex = scatterIndex,
				endPosition = endPos,
			})
		else
			pendingBatch[bulletId] = {
				weaponLevel = level,
				origin = info.origin,
				direction = unitDir,
				scatterIndex = scatterIndex,
				firedAt = now,
				pierceRemaining = pierceRemaining,
				hitCount = 0,
				hitTargets = {},
				consumed = false,
			}
			table.insert(sanitized, {
				bulletId = bulletId,
				origin = info.origin,
				direction = unitDir,
				scatterIndex = scatterIndex,
			})
		end
	end

	if not isHitscan then
		if bucket then
			PruneExpiredBullets(bucket, cutoff)
			for bulletId, info in pendingBatch do
				bucket[bulletId] = info
			end
		else
			self.pendingBulletsByUser[userId] = pendingBatch
		end
	end
	self.lastFireTimeByUser[userId] = now
	Net.Broadcast({
		kind = "RemoteBulletsFired",
		actor = player.UserId,
		weaponLevel = level,
		started = now,
		bullets = sanitized,
	})

	if isHitscan then
		local maxHitsPerBullet = if pierceRemaining < 0 then Config.Combat.Melee.MaxTargets else (1 + pierceRemaining)
		local anyItemChanged = false
		for _, info in bullets do
			local hitList = info.hits
			if not hitList or #hitList == 0 then
				continue
			end
			local unitDir = info.direction.Unit
			local hitTargets: { [string]: boolean } = {}
			local acceptedCount = 0
			for _, hitEntry in hitList do
				if acceptedCount >= maxHitsPerBullet then
					break
				end
				local targetId = hitEntry.target
				if hitTargets[targetId] then
					continue
				end
				local accepted, itemChanged = ApplyVerifiedHit(
					self,
					player,
					root,
					tier,
					level,
					info.origin,
					unitDir,
					info.scatterIndex,
					acceptedCount,
					targetId,
					hitEntry.hitPosition,
					now,
					false,
					hitEntry.isHeadshot
				)
				if accepted then
					hitTargets[targetId] = true
					acceptedCount += 1
					if itemChanged then
						anyItemChanged = true
					end
				end
			end
		end
		if anyItemChanged then
			self.host.changed()
		end
	end
end

local function ApplyHitToItem(
	self: Controller,
	_actorPlayer: Player?,
	actorUserId: number,
	item: Types.Item,
	direction: Vector3,
	applyKnockback: boolean,
	damage: number,
	attackerPos: Vector3,
	now: number,
	_showToast: boolean,
	isHeadshot: boolean?,
	damageSource: string?,
	impactPos: Vector3?
): ()
	local hitPos = impactPos or TargetPosition(item) or attackerPos
	local flatDirection = FlatDirection(direction)
	local pushDir = if applyKnockback then flatDirection else nil
	NPC.Hit(item, pushDir, damage, nil, attackerPos, self.host.items, "Gun", if actorUserId > 0 then actorUserId else nil)
	Net.Broadcast({
		kind = "Hit",
		actor = actorUserId,
		id = item.id,
		version = item.version,
		hits = item.hits,
		hp = item.hp,
		maxHp = item.maxHp,
		damage = damage,
		isHeadshot = isHeadshot == true,
		damageSource = damageSource or "Direct",
		started = now,
		direction = flatDirection or FlatDirection(hitPos - attackerPos) or Vector3.zero,
		position = hitPos,
	})
end

local function IsTargetAliveAfterHit(self: Controller, targetId: string, item: Types.Item?): boolean
	if item then
		return NPC.IsTargetable(item)
	end
	if self.host.getHorrorTarget then
		local ht = self.host.getHorrorTarget(targetId)
		return ht ~= nil and ht.alive
	end
	return false
end

local function ApplyHitPassives(
	self: Controller,
	actorPlayer: Player?,
	actorUserId: number,
	tier: GameData.WeaponConfig,
	primaryTargetId: string,
	primaryItem: Types.Item?,
	hitPos: Vector3,
	now: number
): ()
	local stillAlive = IsTargetAliveAfterHit(self, primaryTargetId, primaryItem)
	if stillAlive then
		local dmgPerTick, tickInterval, burnDuration = BulletPassiveRules.GetFireBurnParams(tier)
		if dmgPerTick and tickInterval and burnDuration then
			self.activeBurns[primaryTargetId] = {
				targetId = primaryTargetId,
				actorPlayer = actorPlayer,
				actorUserId = actorUserId,
				damagePerTick = ScalePlayerDirectDamage(actorPlayer, dmgPerTick),
				tickInterval = tickInterval,
				nextTickAt = now + tickInterval,
				expiresAt = now + burnDuration,
				weaponLevel = tier.level,
			}
			Net.Broadcast({
				kind = "StatusEffect",
				actor = actorUserId,
				targetId = primaryTargetId,
				statusKind = "Burn",
				statusDuration = burnDuration,
			})
		end

		local freezeDuration, slowFactor = BulletPassiveRules.GetFreezeParams(tier)
		if freezeDuration and slowFactor then
			local frozen = false
			if primaryItem then
				NPC.ApplyFreeze(primaryItem, freezeDuration, slowFactor, now)
				frozen = true
			elseif self.host.freezeHorrorTarget then
				frozen = self.host.freezeHorrorTarget(primaryTargetId, freezeDuration, slowFactor)
			end
			if frozen then
				Net.Broadcast({
					kind = "StatusEffect",
					actor = actorUserId,
					targetId = primaryTargetId,
					statusKind = "Freeze",
					statusDuration = freezeDuration,
				})
			end
		end
	end

	local maxJumps, baseChainDamage, jumpRadius, decayPerJump, minRatio = BulletPassiveRules.GetChainLightningParams(tier)
	if maxJumps and baseChainDamage and jumpRadius and decayPerJump and minRatio then
		local visited: { [string]: boolean } = { [primaryTargetId] = true }
		local chainPoints: { Vector3 } = { hitPos }
		local curPos = hitPos
		local anyItemChanged = false
		local radiusSq = jumpRadius * jumpRadius
		for jumpIndex = 1, maxJumps do
			local bestId: string? = nil
			local bestItem: Types.Item? = nil
			local bestPos: Vector3? = nil
			local bestDistSq = radiusSq
			for id, candidate in self.host.items do
				if not visited[id] and NPC.IsTargetable(candidate) then
					local cPos = TargetPosition(candidate)
					if cPos then
						local dx = cPos.X - curPos.X
						local dz = cPos.Z - curPos.Z
						local dSq = dx * dx + dz * dz
						if dSq <= bestDistSq and math.abs(cPos.Y - curPos.Y) <= Config.Combat.Gun.HitboxHeight then
							if HasClearLineOfSight(curPos + Vector3.new(0, 0.5, 0), cPos, self.host.runtime) then
								bestDistSq = dSq
								bestId = id
								bestItem = candidate
								bestPos = cPos
							end
						end
					end
				end
			end
			if self.host.getHorrorTargetsInRadius then
				local horrorList = self.host.getHorrorTargetsInRadius(curPos, jumpRadius, Config.Combat.Gun.HitboxHeight)
				for _, hCand in horrorList do
					if not visited[hCand.id] then
						local dx = hCand.position.X - curPos.X
						local dz = hCand.position.Z - curPos.Z
						local dSq = dx * dx + dz * dz
						if dSq <= bestDistSq and HasClearLineOfSight(curPos + Vector3.new(0, 0.5, 0), hCand.position, self.host.runtime) then
							bestDistSq = dSq
							bestId = hCand.id
							bestItem = nil
							bestPos = hCand.position
						end
					end
				end
			end
			if not bestId or not bestPos then
				break
			end
			visited[bestId] = true
			local jumpDamage = ScalePlayerDirectDamage(
				actorPlayer,
				math.max(1, math.round(baseChainDamage * math.max(minRatio, 1 - (jumpIndex - 1) * decayPerJump)))
			)
			if bestItem then
				ApplyHitToItem(self, actorPlayer, actorUserId, bestItem, bestPos - curPos, false, jumpDamage, curPos, now, false, false, "Lightning", bestPos)
				anyItemChanged = true
			elseif self.host.damageHorrorTarget then
				self.host.damageHorrorTarget(actorPlayer, bestId, jumpDamage, bestPos, tier.level, false, "Lightning")
			end
			table.insert(chainPoints, bestPos)
			curPos = bestPos
		end
		if #chainPoints >= 2 then
			Net.Broadcast({
				kind = "ChainLightning",
				actor = actorUserId,
				chainPoints = chainPoints,
				chainLevel = math.clamp(tier.passiveLightning, 1, 3),
			})
		end
		if anyItemChanged then
			self.host.changed()
		end
	end
end

local function TriggerExplosionAt(
	self: Controller,
	player: Player,
	tier: GameData.WeaponConfig,
	weaponLevel: number,
	explosionCenter: Vector3,
	excludeTargetId: string?,
	excludeItem: Types.Item?,
	now: number
): boolean
	Net.Broadcast({
		kind = "BulletExplosion",
		actor = player.UserId,
		position = explosionCenter,
		explosionRadius = tier.explosionRadius,
	})
	local radiusSq = tier.explosionRadius * tier.explosionRadius
	local aoeTargets: { Types.Item } = {}
	for _, candidate in self.host.items do
		if candidate ~= excludeItem and NPC.IsTargetable(candidate) then
			local candidatePos = TargetPosition(candidate)
			if candidatePos then
				local dx = candidatePos.X - explosionCenter.X
				local dz = candidatePos.Z - explosionCenter.Z
				if dx * dx + dz * dz <= radiusSq and math.abs(candidatePos.Y - explosionCenter.Y) <= Config.Combat.Gun.HitboxHeight then
					if HasClearLineOfSight(explosionCenter + Vector3.new(0, 0.5, 0), candidatePos, self.host.runtime) then
						table.insert(aoeTargets, candidate)
					end
				end
			end
		end
	end
	local explosionDamage = ScalePlayerDirectDamage(player, tier.damage)
	local anyItemChanged = false
	for _, aoeItem in aoeTargets do
		local aoePos = TargetPosition(aoeItem) or explosionCenter
		ApplyHitToItem(self, player, player.UserId, aoeItem, aoePos - explosionCenter, true, explosionDamage, explosionCenter, now, false, false, "Explosion", aoePos)
		anyItemChanged = true
	end
	if self.host.getHorrorTargetsInRadius and self.host.damageHorrorTarget then
		local horrorAoe = self.host.getHorrorTargetsInRadius(explosionCenter, tier.explosionRadius, Config.Combat.Gun.HitboxHeight)
		for _, hCandidate in horrorAoe do
			if (excludeTargetId == nil or hCandidate.id ~= excludeTargetId)
				and HasClearLineOfSight(explosionCenter + Vector3.new(0, 0.5, 0), hCandidate.position, self.host.runtime)
			then
				self.host.damageHorrorTarget(player, hCandidate.id, explosionDamage, hCandidate.position, weaponLevel, false, "Explosion")
			end
		end
	end
	return anyItemChanged
end

ApplyVerifiedHit = function(
	self: Controller,
	player: Player,
	root: BasePart,
	tier: GameData.WeaponConfig,
	weaponLevel: number,
	origin: Vector3,
	direction: Vector3,
	scatterIndex: number,
	pierceHitIndex: number,
	targetId: string,
	requestHitPosition: Vector3?,
	now: number,
	allowExplosion: boolean,
	claimedHeadshot: boolean?
): (boolean, boolean)
	local item = self.host.items[targetId]
	local horrorTarget = if not item and self.host.getHorrorTarget then self.host.getHorrorTarget(targetId) else nil
	local targetPos: Vector3? = nil
	if item then
		if not NPC.IsTargetable(item) then
			return false, false
		end
		targetPos = TargetPosition(item)
	elseif horrorTarget and horrorTarget.alive then
		targetPos = horrorTarget.position
	else
		return false, false
	end
	if not targetPos then
		return false, false
	end
	local targetRadius = if horrorTarget and horrorTarget.radius then horrorTarget.radius else 0
	local targetHalfHeight = if horrorTarget and horrorTarget.halfHeight then horrorTarget.halfHeight else 0
	if math.max(0, (targetPos - origin).Magnitude - targetRadius) > tier.range + Config.Combat.Gun.ServerRangeBuffer then
		return false, false
	end
	if not allowExplosion then
		local toTarget = targetPos - origin
		local proj = toTarget:Dot(direction)
		if proj < -targetRadius - 4 then
			return false, false
		end
		local clampedProj = math.max(0, proj)
		local perpDist = (toTarget - direction * clampedProj).Magnitude
		if perpDist > math.max(14, targetRadius + targetHalfHeight + 8) then
			return false, false
		end
	end
	local hitTolerance = math.max(12, targetRadius + targetHalfHeight + 6)
	local validRequestHit = if requestHitPosition and (requestHitPosition - targetPos).Magnitude <= hitTolerance
		then requestHitPosition
		else nil
	local losStart = if HasClearLineOfSight(root.Position + Vector3.new(0, 1.5, 0), origin, self.host.runtime)
		then origin
		else root.Position + Vector3.new(0, 1.5, 0)
	local losTarget = validRequestHit or targetPos
	if not HasClearLineOfSight(losStart, losTarget, self.host.runtime) then
		if losTarget == targetPos or not HasClearLineOfSight(losStart, targetPos, self.host.runtime) then
			return false, false
		end
	end

	local baseDamage = ScalePlayerDirectDamage(player, BulletPassiveRules.GetBulletHitDamage(tier, scatterIndex, pierceHitIndex))
	local hitPos = validRequestHit or targetPos
	local isHeadshot = VerifyHeadshot(item, horrorTarget, hitPos, tier, claimedHeadshot)
	local damage = if isHeadshot then math.max(1, math.round(baseDamage * tier.headshotMultiplier)) else baseDamage
	if item then
		local willStun = PersonalRules.RemainingNpcHp(item.hp, item.hits, damage, item.maxHp) <= 0
		ApplyHitToItem(self, player, player.UserId, item, direction, tier.knockback > 0 or willStun, damage, root.Position, now, true, isHeadshot, "Direct", hitPos)
	elseif self.host.damageHorrorTarget then
		self.host.damageHorrorTarget(player, targetId, damage, hitPos, weaponLevel, isHeadshot, "Direct")
	end

	ApplyHitPassives(self, player, player.UserId, tier, targetId, item, hitPos, now)

	local explosionChanged = false
	if allowExplosion and tier.explosionRadius > 0 then
		explosionChanged = TriggerExplosionAt(self, player, tier, weaponLevel, hitPos, targetId, item, now)
	end

	return true, (item ~= nil) or explosionChanged
end

function ServerGunCombat.OnBulletHit(self: Controller, player: Player, request: Types.Request): ()
	if self.host.isClosing() or not self.host.isPlayerActive(player) then
		return
	end
	if self.host.isPainting(player) or self.host.isShoulderOccupied(player) then
		return
	end
	local root = self.host.getRoot(player)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local bulletId = request.bulletId
	local targetId = request.target
	if not root or not character or not humanoid or humanoid.Health <= 0 or not bulletId or not targetId then
		return
	end
	local bucket = self.pendingBulletsByUser[player.UserId]
	local pending = if bucket then bucket[bulletId] else nil
	if not pending or pending.consumed or pending.hitTargets[targetId] then
		return
	end
	if pending.pierceRemaining >= 0 and pending.hitCount > pending.pierceRemaining then
		pending.consumed = true
		return
	end
	local now = workspace:GetServerTimeNow()
	if now - pending.firedAt > Config.Combat.Gun.PendingLifetime then
		if bucket then
			bucket[bulletId] = nil
		end
		return
	end
	local tier = PersonalRules.GetWeaponTier(pending.weaponLevel)
	local pierceHitIndex = pending.hitCount
	local accepted, itemChanged = ApplyVerifiedHit(
		self,
		player,
		root,
		tier,
		pending.weaponLevel,
		pending.origin,
		pending.direction,
		pending.scatterIndex,
		pierceHitIndex,
		targetId,
		request.hitPosition,
		now,
		true,
		request.isHeadshot
	)
	if not accepted then
		return
	end
	pending.hitTargets[targetId] = true
	pending.hitCount += 1
	if pending.pierceRemaining >= 0 and pending.hitCount > pending.pierceRemaining then
		pending.consumed = true
	end
	if itemChanged then
		self.host.changed()
	end
end

function ServerGunCombat.OnBulletExplode(self: Controller, player: Player, request: Types.Request): ()
	if self.host.isClosing() or not self.host.isPlayerActive(player) then
		return
	end
	if self.host.isPainting(player) or self.host.isShoulderOccupied(player) then
		return
	end
	local root = self.host.getRoot(player)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local bulletId = request.bulletId
	local hitPosition = request.hitPosition
	if not root or not character or not humanoid or humanoid.Health <= 0 or not bulletId or not hitPosition then
		return
	end
	local bucket = self.pendingBulletsByUser[player.UserId]
	local pending = if bucket then bucket[bulletId] else nil
	if not pending or pending.consumed then
		return
	end
	local now = workspace:GetServerTimeNow()
	if now - pending.firedAt > Config.Combat.Gun.PendingLifetime then
		if bucket then
			bucket[bulletId] = nil
		end
		return
	end
	local tier = PersonalRules.GetWeaponTier(pending.weaponLevel)
	if tier.explosionRadius <= 0 then
		return
	end
	if (hitPosition - pending.origin).Magnitude > tier.range + Config.Combat.Gun.ServerRangeBuffer then
		return
	end
	local toHit = hitPosition - pending.origin
	local proj = toHit:Dot(pending.direction)
	if proj < -4 then
		return
	end
	local perpDist = (toHit - pending.direction * math.max(0, proj)).Magnitude
	if perpDist > 14 then
		return
	end
	local losStart = if HasClearLineOfSight(root.Position + Vector3.new(0, 1.5, 0), pending.origin, self.host.runtime)
		then pending.origin
		else root.Position + Vector3.new(0, 1.5, 0)
	if not HasClearLineOfSight(losStart, hitPosition, self.host.runtime) then
		return
	end
	pending.consumed = true
	local anyItemChanged = TriggerExplosionAt(self, player, tier, pending.weaponLevel, hitPosition, nil, nil, now)
	if anyItemChanged then
		self.host.changed()
	end
end

function ServerGunCombat.ApplyBruteHitPassives(
	self: Controller,
	bruteActorId: number,
	tier: GameData.WeaponConfig,
	targetId: string,
	item: Types.Item?,
	hitPos: Vector3,
	now: number
): ()
	if self.host.isClosing() then
		return
	end
	ApplyHitPassives(self, nil, bruteActorId, tier, targetId, item, hitPos, now)
end

function ServerGunCombat.Step(self: Controller, now: number): ()
	if self.host.isClosing() then
		return
	end
	local toRemove: { string } = {}
	local anyChanged = false
	for targetId, entry in self.activeBurns do
		if now >= entry.expiresAt then
			table.insert(toRemove, targetId)
			continue
		end
		local item = self.host.items[targetId]
		local horrorTarget = if not item and self.host.getHorrorTarget then self.host.getHorrorTarget(targetId) else nil
		if item then
			if not NPC.IsTargetable(item) then
				table.insert(toRemove, targetId)
				continue
			end
		elseif not horrorTarget or not horrorTarget.alive then
			table.insert(toRemove, targetId)
			continue
		end
		if now >= entry.nextTickAt then
			entry.nextTickAt += entry.tickInterval
			local actorPlayer = if entry.actorPlayer and entry.actorPlayer.Parent then entry.actorPlayer else nil
			if item then
				local pos = TargetPosition(item) or Vector3.zero
				ApplyHitToItem(self, actorPlayer, entry.actorUserId, item, Vector3.zero, false, entry.damagePerTick, pos, now, false, false, "Burn", pos)
				if item.hits >= Config.Npc.Street.StunHits then
					anyChanged = true
					table.insert(toRemove, targetId)
				end
			elseif horrorTarget and self.host.damageHorrorTarget then
				self.host.damageHorrorTarget(actorPlayer, targetId, entry.damagePerTick, horrorTarget.position, entry.weaponLevel, false, "Burn")
			end
		end
	end
	for _, targetId in toRemove do
		self.activeBurns[targetId] = nil
	end
	if anyChanged then
		self.host.changed()
	end
end

function ServerGunCombat.OnPlayerRemoving(self: Controller, player: Player): ()
	self.lastFireTimeByUser[player.UserId] = nil
	self.pendingBulletsByUser[player.UserId] = nil
end

return ServerGunCombat
