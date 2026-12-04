-- 玩家受击与死亡 3D 立方体爆发特效视图：对象池复用、纯数学抛物线与三轴翻滚（恶魔商店暗红/绯红霓虹配色）
--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)

local PlayerDamageVfxView = {}
PlayerDamageVfxView.__index = PlayerDamageVfxView

local VFX_FOLDER_NAME = "ClientPlayerDamageVfx"
local HIT_DEDUPE_SEC = 0.15
local DEATH_DEDUPE_SEC = 0.50

type CubeDescriptor = {
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	direction: Vector3,
	speed: number,
	rotSpeed: Vector3,
}

type StageConfig = {
	duration: number,
	gravity: Vector3,
	cubes: { CubeDescriptor },
}

type ActiveCube = {
	part: BasePart,
	initialSize: Vector3,
	direction: Vector3,
	speed: number,
	rotSpeed: Vector3,
}

type ActiveBurst = {
	instance: BasePart,
	stage: number,
	anchorPos: Vector3,
	startTime: number,
	duration: number,
	gravity: Vector3,
	cubes: { ActiveCube },
}

type StagePool = {
	template: BasePart,
	available: { BasePart },
	totalCreated: number,
}

export type View = typeof(setmetatable({} :: {
	folder: Folder,
	stageConfigs: { [number]: StageConfig },
	pools: { [number]: StagePool },
	activeBursts: { ActiveBurst },
	lastHitTime: { [Model]: number },
	lastDeathTime: { [Model]: number },
	remoteMaxDistance: number,
	poolMax: number,
	destroyed: boolean,
}, PlayerDamageVfxView))

local COLOR_PALETTE = {
	{ color = Color3.fromRGB(255, 55, 75), material = Enum.Material.Neon },
	{ color = Color3.fromRGB(95, 22, 32), material = Enum.Material.SmoothPlastic },
	{ color = Color3.fromRGB(255, 110, 95), material = Enum.Material.Neon },
	{ color = Color3.fromRGB(42, 18, 24), material = Enum.Material.SmoothPlastic },
}

local function BuildStageCubes(count: number, minSpeed: number, maxSpeed: number): { CubeDescriptor }
	local cubes: { CubeDescriptor } = {}
	local goldenRatio = 1.6180339887
	for i = 1, count do
		local y = 1 - ((i - 0.5) / count) * 1.7
		local radius = math.sqrt(math.max(0, 1 - y * y))
		local theta = (2 * math.pi * i) / goldenRatio
		local rawDir = Vector3.new(math.cos(theta) * radius, y + 0.35, math.sin(theta) * radius)
		local dir = if rawDir.Magnitude > 0.001 then rawDir.Unit else Vector3.new(0, 1, 0)
		local speedFrac = ((i * 7) % 11) / 10
		local speed = minSpeed + (maxSpeed - minSpeed) * speedFrac

		local sizeBase = if count <= 8 then
			(if i % 2 == 1 then 0.32 else 0.42)
		elseif count <= 16 then
			(if i % 3 == 1 then 0.30 elseif i % 3 == 2 then 0.45 else 0.58)
		else
			(if i % 3 == 1 then 0.35 elseif i % 3 == 2 then 0.50 else 0.72)

		local rotX = ((i % 5) - 2) * 4.5
		local rotY = (((i + 2) % 5) - 2) * 5.0
		local rotZ = (((i + 4) % 5) - 2) * 4.0
		if rotX == 0 then rotX = 3.5 end
		if rotY == 0 then rotY = -4.0 end
		if rotZ == 0 then rotZ = 3.0 end

		local pal = COLOR_PALETTE[((i - 1) % #COLOR_PALETTE) + 1]
		table.insert(cubes, {
			size = Vector3.new(sizeBase, sizeBase, sizeBase),
			color = pal.color,
			material = pal.material,
			direction = dir,
			speed = speed,
			rotSpeed = Vector3.new(rotX, rotY, rotZ),
		})
	end
	return cubes
end

local function BuildTemplate(stage: number, config: StageConfig): BasePart
	local root = Instance.new("Part")
	root.Name = string.format("PlayerHitVfxStage%d", stage)
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Massless = true
	root.CastShadow = false

	for i, cubeDef in config.cubes do
		local cube = Instance.new("Part")
		cube.Name = string.format("Cube_%d", i)
		cube.Shape = Enum.PartType.Block
		cube.Size = cubeDef.size
		cube.Color = cubeDef.color
		cube.Material = cubeDef.material
		cube.Transparency = 0
		cube.Anchored = true
		cube.CanCollide = false
		cube.CanTouch = false
		cube.CanQuery = false
		cube.Massless = true
		cube.CastShadow = false
		cube.CFrame = CFrame.new(0, 0, 0)
		cube.Parent = root
	end

	return root
end

local function PrepareInstance(instance: BasePart, cubes: { CubeDescriptor })
	instance.Transparency = 1
	instance.CFrame = CFrame.new(0, 0, 0)
	for i, cubeDef in cubes do
		local child = instance:FindFirstChild(string.format("Cube_%d", i))
		if child and child:IsA("BasePart") then
			child.Size = cubeDef.size
			child.Transparency = 0
			child.CFrame = CFrame.new(0, 0, 0)
		end
	end
end

local function GetCharacterAnchor(character: Model): (Vector3, boolean)
	local upperTorso = character:FindFirstChild("UpperTorso")
	if upperTorso and upperTorso:IsA("BasePart") then
		return upperTorso.Position, true
	end
	local torso = character:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso.Position, true
	end
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position + Vector3.new(0, 0.5, 0), true
	end
	return Vector3.zero, false
end

local function AcquireInstance(self: View, stage: number): BasePart?
	local pool = self.pools[stage]
	local stageConfig = self.stageConfigs[stage]
	if not pool or not stageConfig then
		return nil
	end
	local pooled = table.remove(pool.available)
	local instance: BasePart
	if pooled then
		instance = pooled
	else
		if pool.totalCreated >= self.poolMax then
			return nil
		end
		instance = pool.template:Clone()
		pool.totalCreated += 1
	end
	PrepareInstance(instance, stageConfig.cubes)
	return instance
end

local function ReleaseBurst(self: View, burst: ActiveBurst)
	burst.instance.Parent = nil
	local stageConfig = self.stageConfigs[burst.stage]
	if stageConfig then
		PrepareInstance(burst.instance, stageConfig.cubes)
	end
	local pool = self.pools[burst.stage]
	if pool and not self.destroyed then
		table.insert(pool.available, burst.instance)
	else
		burst.instance:Destroy()
	end
end

local function PlayStage(self: View, character: Model, stage: number)
	if self.destroyed then
		return
	end
	local position, hasAnchor = GetCharacterAnchor(character)
	if not hasAnchor then
		return
	end
	local localPlayer = Players.LocalPlayer
	if not localPlayer or localPlayer.Character ~= character then
		local camera = Workspace.CurrentCamera
		if camera and (camera.CFrame.Position - position).Magnitude > self.remoteMaxDistance then
			return
		end
	end

	local stageConfig = self.stageConfigs[stage]
	if not stageConfig then
		return
	end
	local instance = AcquireInstance(self, stage)
	if not instance then
		return
	end

	instance.CFrame = CFrame.new(position)
	instance.Parent = self.folder

	local cubeList: { ActiveCube } = {}
	for i, cubeDef in stageConfig.cubes do
		local child = instance:FindFirstChild(string.format("Cube_%d", i))
		if child and child:IsA("BasePart") then
			child.CFrame = CFrame.new(position)
			table.insert(cubeList, {
				part = child,
				initialSize = cubeDef.size,
				direction = cubeDef.direction,
				speed = cubeDef.speed,
				rotSpeed = cubeDef.rotSpeed,
			})
		end
	end

	table.insert(self.activeBursts, {
		instance = instance,
		stage = stage,
		anchorPos = position,
		startTime = os.clock(),
		duration = stageConfig.duration,
		gravity = stageConfig.gravity,
		cubes = cubeList,
	})
end

function PlayerDamageVfxView.new(): View
	local cfg = Config.PlayerDamagePresentation
	local vfxCfg = cfg.Vfx

	local existing = Workspace:FindFirstChild(VFX_FOLDER_NAME)
	local folder: Folder
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = VFX_FOLDER_NAME
		folder.Parent = Workspace
	end

	local stageConfigs: { [number]: StageConfig } = {
		[1] = {
			duration = vfxCfg.Stage1Duration,
			gravity = Vector3.new(0, -25, 0),
			cubes = BuildStageCubes(vfxCfg.Stage1Count, 13, 19),
		},
		[2] = {
			duration = vfxCfg.Stage2Duration,
			gravity = Vector3.new(0, -27, 0),
			cubes = BuildStageCubes(vfxCfg.Stage2Count, 17, 26),
		},
		[3] = {
			duration = vfxCfg.Stage3Duration,
			gravity = Vector3.new(0, -30, 0),
			cubes = BuildStageCubes(vfxCfg.Stage3Count, 21, 35),
		},
	}

	local pools: { [number]: StagePool } = {}
	for stage = 1, 3 do
		local sCfg = stageConfigs[stage]
		local template = BuildTemplate(stage, sCfg)
		local available: { BasePart } = {}
		for _ = 1, vfxCfg.PoolInitial do
			local clone = template:Clone()
			PrepareInstance(clone, sCfg.cubes)
			table.insert(available, clone)
		end
		pools[stage] = {
			template = template,
			available = available,
			totalCreated = vfxCfg.PoolInitial,
		}
	end

	return setmetatable({
		folder = folder,
		stageConfigs = stageConfigs,
		pools = pools,
		activeBursts = {},
		lastHitTime = {},
		lastDeathTime = {},
		remoteMaxDistance = cfg.RemoteMaxDistance,
		poolMax = vfxCfg.PoolMax,
		destroyed = false,
	}, PlayerDamageVfxView)
end

function PlayerDamageVfxView.GetFolder(self: View): Folder
	return self.folder
end

function PlayerDamageVfxView.PlayHit(self: View, character: Model?, stage: number?): ()
	if self.destroyed or not character or character.Parent == nil then
		return
	end
	local nowClock = os.clock()
	local prev = self.lastHitTime[character]
	if prev and nowClock - prev < HIT_DEDUPE_SEC then
		return
	end
	self.lastHitTime[character] = nowClock
	local targetStage = if typeof(stage) == "number" and stage >= 2 then 2 else 1
	PlayStage(self, character, targetStage)
end

function PlayerDamageVfxView.PlayDeath(self: View, character: Model?): ()
	if self.destroyed or not character or character.Parent == nil then
		return
	end
	local nowClock = os.clock()
	local prev = self.lastDeathTime[character]
	if prev and nowClock - prev < DEATH_DEDUPE_SEC then
		return
	end
	self.lastDeathTime[character] = nowClock
	PlayStage(self, character, 3)
end

function PlayerDamageVfxView.UnbindCharacter(self: View, character: Model): ()
	self.lastHitTime[character] = nil
	self.lastDeathTime[character] = nil
end

function PlayerDamageVfxView.Update(self: View, nowClock: number): ()
	if self.destroyed or #self.activeBursts == 0 then
		return
	end
	local remaining: { ActiveBurst } = {}
	for _, burst in self.activeBursts do
		local elapsed = nowClock - burst.startTime
		local progress = elapsed / math.max(0.01, burst.duration)
		if progress >= 1 then
			ReleaseBurst(self, burst)
		else
			local anchor = burst.anchorPos
			local gravity = burst.gravity
			local fade = progress > 0.65
			local alpha = if fade then (progress - 0.65) / 0.35 else 0
			local scale = 1 - alpha * 0.5
			for _, cube in burst.cubes do
				local pos = anchor + (cube.direction * (cube.speed * elapsed)) + (0.5 * gravity * (elapsed * elapsed))
				local rot = CFrame.Angles(cube.rotSpeed.X * elapsed, cube.rotSpeed.Y * elapsed, cube.rotSpeed.Z * elapsed)
				cube.part.CFrame = CFrame.new(pos) * rot
				cube.part.Size = cube.initialSize * scale
				cube.part.Transparency = math.clamp(alpha, 0, 1)
			end
			table.insert(remaining, burst)
		end
	end
	self.activeBursts = remaining
end

function PlayerDamageVfxView.Destroy(self: View): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, burst in self.activeBursts do
		burst.instance:Destroy()
	end
	table.clear(self.activeBursts)
	for _, pool in self.pools do
		for _, item in pool.available do
			item:Destroy()
		end
		table.clear(pool.available)
		pool.template:Destroy()
	end
	table.clear(self.pools)
	table.clear(self.lastHitTime)
	table.clear(self.lastDeathTime)
	self.folder:Destroy()
end

return PlayerDamageVfxView
