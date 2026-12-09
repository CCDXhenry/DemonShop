-- 服务端枪械战斗与装备绑定模块：管理枪械附件焊接、开火校验、防穿墙命中与榴弹爆炸
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NumberExtension = require(ReplicatedStorage.Core.Scripts.Shared.NumberExtension)
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local Types = require(Shared.GameTypes)
local Net = require(Shared.ProcessingNet)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local NPC = require(script.Parent.NPC)

local ServerGunCombat = {}
ServerGunCombat.__index = ServerGunCombat

type PendingBullet = {
	weaponLevel: number,
	origin: Vector3,
	direction: Vector3,
	scatterIndex: number,
	firedAt: number,
	consumed: boolean,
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
	getHorrorTarget: ((id: string) -> { position: Vector3, alive: boolean, radius: number?, halfHeight: number? }?)?,
	damageHorrorTarget: ((player: Player, id: string, damage: number, hitPos: Vector3, weaponLevel: number) -> boolean)?,
	getHorrorTargetsInRadius: ((center: Vector3, radius: number, heightTol: number) -> { HorrorTargetRef })?,
}

export type Controller = typeof(setmetatable({} :: {
	host: Host,
	lastFireTimeByUser: { [number]: number },
	pendingBulletsByUser: { [number]: { [number]: PendingBullet } },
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
	local minInterval = tier.fireInterval * Config.Combat.Gun.FireIntervalTolerance
	if now - lastFire < minInterval then
		return
	end
	local bucket = self.pendingBulletsByUser[userId]
	local cutoff = now - Config.Combat.Gun.PendingLifetime
	local pendingBatch: { [number]: PendingBullet } = {}
	local scatterIndices: { [number]: boolean } = {}
	local sanitized: { Types.FireBulletNetInfo } = {}
	for _, info in bullets do
		local bulletId, scatterIndex = info.bulletId, info.scatterIndex
		if bulletId <= 0 or bulletId % 1 ~= 0 or pendingBatch[bulletId] then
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
		pendingBatch[bulletId] = {
			weaponLevel = level,
			origin = info.origin,
			direction = unitDir,
			scatterIndex = scatterIndex,
			firedAt = now,
			consumed = false,
		}
		scatterIndices[scatterIndex] = true
		table.insert(sanitized, {
			bulletId = bulletId,
			origin = info.origin,
			direction = unitDir,
			scatterIndex = scatterIndex,
		})
	end

	if bucket then
		PruneExpiredBullets(bucket, cutoff)
		for bulletId, info in pendingBatch do
			bucket[bulletId] = info
		end
	else
		self.pendingBulletsByUser[userId] = pendingBatch
	end
	self.lastFireTimeByUser[userId] = now
	Net.Broadcast({
		kind = "RemoteBulletsFired",
		actor = player.UserId,
		weaponLevel = level,
		started = now,
		bullets = sanitized,
	})
end

local function ApplyHitToItem(
	self: Controller,
	player: Player,
	item: Types.Item,
	direction: Vector3,
	applyKnockback: boolean,
	damage: number,
	attackerPos: Vector3,
	now: number,
	showToast: boolean
): ()
	local hitPos = TargetPosition(item) or attackerPos
	local flatDirection = FlatDirection(direction)
	local pushDir = if applyKnockback then flatDirection else nil
	NPC.Hit(item, pushDir, damage, nil, attackerPos, self.host.items)
	Net.Broadcast({
		kind = "Hit",
		actor = player.UserId,
		id = item.id,
		version = item.version,
		hits = item.hits,
		hp = item.hp,
		maxHp = item.maxHp,
		started = now,
		direction = flatDirection or FlatDirection(hitPos - attackerPos) or Vector3.zero,
		position = hitPos,
	})
	if showToast then
		if item.hits >= Config.Npc.Street.StunHits then
			self.host.tell(player, "StunnedCarry", nil)
		else
			self.host.tell(player, "HitCount", {
				NumberExtension.FormatBigNumberAA(item.hits),
				NumberExtension.FormatBigNumberAA(Config.Npc.Street.StunHits),
			})
		end
	end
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
	local item = self.host.items[targetId]
	local horrorTarget = if not item and self.host.getHorrorTarget then self.host.getHorrorTarget(targetId) else nil
	local targetPos: Vector3? = nil
	if item then
		if item.kind ~= "Body" or item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then
			return
		end
		targetPos = TargetPosition(item)
	elseif horrorTarget and horrorTarget.alive then
		targetPos = horrorTarget.position
	else
		return
	end
	if not targetPos then
		return
	end
	local tier = PersonalRules.GetWeaponTier(pending.weaponLevel)
	local targetRadius = if horrorTarget and horrorTarget.radius then horrorTarget.radius else 0
	local targetHalfHeight = if horrorTarget and horrorTarget.halfHeight then horrorTarget.halfHeight else 0
	if math.max(0, (targetPos - pending.origin).Magnitude - targetRadius) > tier.range + Config.Combat.Gun.ServerRangeBuffer then
		return
	end
	local hitTolerance = math.max(12, targetRadius + targetHalfHeight + 6)
	local validRequestHit = if request.hitPosition and (request.hitPosition - targetPos).Magnitude <= hitTolerance
		then request.hitPosition
		else nil
	local losStart = if HasClearLineOfSight(root.Position + Vector3.new(0, 1.5, 0), pending.origin, self.host.runtime)
		then pending.origin
		else root.Position + Vector3.new(0, 1.5, 0)
	local losTarget = validRequestHit or targetPos
	if not HasClearLineOfSight(losStart, losTarget, self.host.runtime) then
		if losTarget == targetPos or not HasClearLineOfSight(losStart, targetPos, self.host.runtime) then
			return
		end
	end
	pending.consumed = true

	local damage = PersonalRules.GetBulletDamage(pending.weaponLevel, pending.scatterIndex)
	if item then
		local willStun = PersonalRules.RemainingNpcHp(item.hp, item.hits, damage) <= 0
		ApplyHitToItem(self, player, item, pending.direction, tier.knockback > 0 or willStun, damage, root.Position, now, true)
	elseif self.host.damageHorrorTarget then
		local hitPos = validRequestHit or targetPos
		self.host.damageHorrorTarget(player, targetId, damage, hitPos, pending.weaponLevel)
	end

	if tier.explosionRadius > 0 then
		local explosionCenter = validRequestHit or targetPos
		Net.Broadcast({
			kind = "BulletExplosion",
			actor = player.UserId,
			position = explosionCenter,
			explosionRadius = tier.explosionRadius,
		})
		local radiusSq = tier.explosionRadius * tier.explosionRadius
		local aoeTargets: { Types.Item } = {}
		for _, candidate in self.host.items do
			if candidate ~= item and candidate.kind == "Body" and candidate.location == "Street" and candidate.hits < Config.Npc.Street.StunHits then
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
		for _, aoeItem in aoeTargets do
			local aoePos = TargetPosition(aoeItem) or explosionCenter
			ApplyHitToItem(self, player, aoeItem, aoePos - explosionCenter, true, tier.damage, explosionCenter, now, false)
		end
		if self.host.getHorrorTargetsInRadius and self.host.damageHorrorTarget then
			local horrorAoe = self.host.getHorrorTargetsInRadius(explosionCenter, tier.explosionRadius, Config.Combat.Gun.HitboxHeight)
			for _, hCandidate in horrorAoe do
				if hCandidate.id ~= targetId and HasClearLineOfSight(explosionCenter + Vector3.new(0, 0.5, 0), hCandidate.position, self.host.runtime) then
					self.host.damageHorrorTarget(player, hCandidate.id, tier.damage, hCandidate.position, pending.weaponLevel)
				end
			end
		end
	end

	if item then
		self.host.changed()
	end
end

function ServerGunCombat.OnPlayerRemoving(self: Controller, player: Player): ()
	self.lastFireTimeByUser[player.UserId] = nil
	self.pendingBulletsByUser[player.UserId] = nil
end

return ServerGunCombat
