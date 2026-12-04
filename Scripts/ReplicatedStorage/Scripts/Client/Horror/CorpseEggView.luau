-- 客户端尸体变异与怪物蛋表现视图：区分「耐久裂纹」与「孵化脉动」双视觉通道，管理变异紫膜与残骸清理
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local ModelTemplates = require(Shared.ModelTemplates)
local HorrorTypes = require(Shared.HorrorTypes)
local Audio = require(script.Parent.HorrorAudio)

local CorpseEggView = {}
CorpseEggView.__index = CorpseEggView

export type View = typeof(setmetatable({} :: {
	eggSnapshot: HorrorTypes.CorpseEggSnapshot?,
	auraPart: BasePart?,
	mutatingItemId: string?,
	mutatingModel: Model?,
	lastAuraPos: Vector3?,
	baseShellSize: Vector3?,
	baseInnerSize: Vector3?,
	hitShakeUntil: number,
	pulsePhase: number,
	heartbeat: Audio.Loop?,
}, CorpseEggView))

local function ClearAura(self: View): ()
	if self.auraPart then
		self.auraPart:Destroy()
		self.auraPart = nil
	end
	self.mutatingItemId = nil
	self.mutatingModel = nil
	self.lastAuraPos = nil
end

local function ResolveMutatingModel(self: View, itemId: string): Model?
	if itemId == "" then
		return nil
	end
	if self.mutatingItemId == itemId and self.mutatingModel and self.mutatingModel.Parent then
		return self.mutatingModel
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return nil
	end
	for _, desc in runtime:GetDescendants() do
		if desc:IsA("Model") and desc:GetAttribute("ItemId") == itemId then
			self.mutatingItemId = itemId
			self.mutatingModel = desc
			return desc
		end
	end
	return nil
end

local function SpawnDebris(kind: "EggDebris_Broken" | "EggDebris_Hatched", pos: Vector3): ()
	local tpl = ModelTemplates.FindEffect(kind)
	if not tpl then
		return
	end
	local clone = tpl:Clone()
	clone.Name = kind .. "_ClientDebris"
	clone.Archivable = false
	clone:PivotTo(CFrame.new(pos.X, 0.4, pos.Z))
	clone.Parent = workspace
	task.delay(Config.Horror.CorpseEgg.DebrisLifetimeSeconds, function(): ()
		if clone.Parent then
			clone:Destroy()
		end
	end)
end

function CorpseEggView.new(): View
	return setmetatable({
		eggSnapshot = nil,
		auraPart = nil,
		mutatingItemId = nil,
		mutatingModel = nil,
		lastAuraPos = nil,
		baseShellSize = nil,
		baseInnerSize = nil,
		hitShakeUntil = 0,
		pulsePhase = 0,
	}, CorpseEggView)
end

function CorpseEggView.ApplyState(self: View, snap: HorrorTypes.CorpseEggSnapshot?, silent: boolean?): ()
	if not snap then
		self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
		self.eggSnapshot = nil
		ClearAura(self)
		self.baseShellSize = nil
		self.baseInnerSize = nil
		return
	end
	if snap.state == "Broken" or snap.state == "Hatched" then
		self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
		ClearAura(self)
		if not silent then
			SpawnDebris(if snap.state == "Broken" then "EggDebris_Broken" else "EggDebris_Hatched", snap.position)
		end
		self.eggSnapshot = nil
		self.baseShellSize = nil
		self.baseInnerSize = nil
		return
	end

	if not self.eggSnapshot or self.eggSnapshot.eggId ~= snap.eggId then self.pulsePhase = 0 end
	self.eggSnapshot = snap
	self.heartbeat = Audio.SyncLoop(self.heartbeat, if snap.state == "EggActive" then "EggHeartbeat" else nil, snap.position)
	if snap.state == "Mutating" then
		if not self.auraPart or not self.auraPart.Parent then
			local tpl = ModelTemplates.FindEffectInstance("MutatingAura")
			if tpl and tpl:IsA("BasePart") then
				local clone = tpl:Clone()
				clone.Name = "ClientMutatingAura"
				clone.Archivable = false
				clone.Parent = workspace
				self.auraPart = clone
			end
		end
		if self.auraPart then
			self.auraPart.Position = snap.position
		end
	else
		ClearAura(self)
	end
end

function CorpseEggView.OnEggHit(self: View, hp: number, maxHp: number): ()
	self.hitShakeUntil = os.clock() + 0.18
	if self.eggSnapshot then
		self.eggSnapshot.hp = hp
		self.eggSnapshot.maxHp = maxHp
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return
	end
	for _, child in runtime:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 11) == "MonsterEgg_" then
			local shell = child:FindFirstChild("ShellMesh")
			local att = if shell then shell:FindFirstChild("HitSparkAttachment") else nil
			local sparks = if att then att:FindFirstChild("HitSparks") else nil
			if sparks and sparks:IsA("ParticleEmitter") then
				sparks:Emit(10)
			end
		end
	end
end

function CorpseEggView.Update(self: View, dt: number): ()
	local snap = self.eggSnapshot
	if not snap then
		return
	end
	if snap.state == "Mutating" then
		if self.auraPart and self.auraPart.Parent then
			local model = ResolveMutatingModel(self, snap.sourceItemId)
			local bodyPart = if model
				then (model:FindFirstChild("UpperTorso") or model.PrimaryPart or model:FindFirstChild("HumanoidRootPart"))
				else nil
			if bodyPart and bodyPart:IsA("BasePart") then
				self.auraPart.Position = bodyPart.Position
			else
				self.auraPart.Position = snap.position
			end
		end
		return
	end
	if snap.state ~= "EggActive" then
		return
	end

	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return
	end
	local eggModel: Model? = nil
	for _, child in runtime:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 11) == "MonsterEgg_" then
			eggModel = child
			break
		end
	end
	if not eggModel then
		return
	end

	-- 轨道 A（耐久 -> 4 档物理裂纹）
	local hpRatio = if snap.maxHp > 0 then math.clamp(snap.hp / snap.maxHp, 0, 1) else 1
	local crackCount = if hpRatio <= 0.25 then 4 elseif hpRatio <= 0.50 then 3 elseif hpRatio <= 0.75 then 2 elseif hpRatio < 0.99 then 1 else 0
	for stage = 1, 4 do
		local crack = eggModel:FindFirstChild("CrackStage" .. stage)
		if crack and crack:IsA("BasePart") then
			crack.Transparency = if stage <= crackCount then 0.05 else 1
		end
	end

	-- 轨道 B（孵化进度 -> 心跳脉动与内部晃动，不与裂纹混用）
	local hatchRatio = if snap.hatchDuration > 0 then math.clamp(snap.hatchElapsed / snap.hatchDuration, 0, 1) else 0
	local previousCycle = math.floor(self.pulsePhase / (2 * math.pi))
	self.pulsePhase += dt * (3.0 + hatchRatio * 10.0)
	if math.floor(self.pulsePhase / (2 * math.pi)) > previousCycle then
		Audio.Play("EggShellKnock", snap.position)
	end
	local pulse = 0.5 + 0.5 * math.sin(self.pulsePhase)

	local shell = eggModel:FindFirstChild("ShellMesh")
	if shell and shell:IsA("BasePart") then
		if not self.baseShellSize then
			self.baseShellSize = shell.Size
		end
		local baseS = self.baseShellSize :: Vector3
		local swell = 1 + pulse * (0.02 + hatchRatio * 0.09)
		shell.Size = Vector3.new(baseS.X * swell, baseS.Y * (1 + (swell - 1) * 0.6), baseS.Z * swell)

		local light = shell:FindFirstChild("PulseLight")
		if light and light:IsA("PointLight") then
			light.Brightness = 1.2 + hatchRatio * 2.4 + pulse * 1.2
			light.Range = 12 + hatchRatio * 10
		end
	end

	local inner = eggModel:FindFirstChild("InnerSilhouette")
	if inner and inner:IsA("BasePart") and shell and shell:IsA("BasePart") then
		local jitter = (0.04 + hatchRatio * 0.28) * math.sin(self.pulsePhase * 2.3)
		local hitOffset = if os.clock() < self.hitShakeUntil then Vector3.new(math.sin(os.clock() * 80) * 0.14, 0, 0) else Vector3.zero
		inner.Position = shell.Position + Vector3.new(jitter, -0.2 + math.abs(jitter) * 0.5, 0) + hitOffset
	end
end

function CorpseEggView.ResetForRound(self: View): ()
	self.heartbeat = Audio.SyncLoop(self.heartbeat, nil)
	ClearAura(self)
	self.eggSnapshot = nil
	self.baseShellSize = nil
	self.baseInnerSize = nil
	self.hitShakeUntil = 0
end

function CorpseEggView.Destroy(self: View): ()
	self:ResetForRound()
end

return CorpseEggView
