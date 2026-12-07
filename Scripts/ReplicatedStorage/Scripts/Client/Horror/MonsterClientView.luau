-- 客户端怪物表现视图：本地缓存动画、受击闪白、事件驱动维护 PlayerGui 本地怪物头顶血条
--!strict
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Scripts.Shared
local Config = require(Shared.GameConfig)
local GameTexts = require(Shared.GameTexts)
local ModelTemplates = require(Shared.ModelTemplates)
local Audio = require(script.Parent.HorrorAudio)
local HorrorTypes = require(Shared.HorrorTypes)
local HorrorRules = require(Shared.HorrorRules)
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)

local MonsterClientView = {}
MonsterClientView.__index = MonsterClientView

local POSE_SNAP_DIST = 14
local POSE_POS_RATE = 26
local POSE_ROT_RATE = 22

type TargetBar = {
	billboard: BillboardGui,
	nameText: TextLabel?,
	hpText: TextLabel?,
	barFill: Frame?,
	hatchBarBg: Frame?,
	hatchBarFill: Frame?,
	hatchText: TextLabel?,
}

type MonsterRuntime = {
	view: HorrorTypes.MonsterView,
	model: Model?,
	renderCFrame: CFrame,
	targetCFrame: CFrame,
	tracks: { [string]: AnimationTrack },
	locomotionAnim: string?,
	lastAttackPlayAt: number,
	lastAttackSequence: number,
	lastAttackSeq: number,
	lastSwingSoundSeq: number,
	breathing: Audio.Loop?,
	lastFootPosition: Vector3?,
	stepDistance: number,
	lastStepAt: number,
	flashUntil: number,
	savedColors: { [BasePart]: Color3 },
	emergeStartedAt: number?,
	emergeOrigTrans: { { part: BasePart, orig: number } }?,
	emergeRoarPlayed: boolean?,
}

export type View = typeof(setmetatable({} :: {
	texts: ProcessingText.Controller,
	monsters: { [string]: MonsterRuntime },
	bars: { [string]: TargetBar },
	resolved: { [string]: boolean },
	localFolder: Folder?,
	cachedEggId: string?,
	cachedEggModel: Model?,
	debugHitboxEnabled: boolean,
	debugFolder: Folder?,
	debugVisuals: { [string]: { folder: Folder, triggerRing: Part, closeDisc: Part, sectorWedges: { Part } } },
}, MonsterClientView))

local function BindMonsterName(texts: ProcessingText.Controller, label: TextLabel, kind: string): ()
	if kind == "MonsterA" then
		texts:Bind(label, { textId = "HorrorMonsterA" })
	elseif kind == "MonsterB" then
		texts:Bind(label, { textId = "HorrorMonsterB" })
	elseif kind == "MonsterC" then
		texts:Bind(label, { textId = "HorrorMonsterC" })
	elseif kind == "MonsterEgg" then
		texts:Bind(label, { textId = "HorrorMonsterEgg" })
	else
		label.Text = kind
	end
end

local function DefaultModelNameForKind(kind: HorrorTypes.MonsterKind): string
	if kind == "MonsterA" then
		return "MonsterA_Fog"
	elseif kind == "MonsterB" then
		return "MonsterB_Ritual"
	end
	return "MonsterC_Hatch"
end

local function EnsureLocalFolder(self: View): Folder
	local existing = self.localFolder
	if existing and existing.Parent then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "LocalHorrorMonsters"
	folder.Parent = workspace
	self.localFolder = folder
	return folder
end

local function EnsureLocalMonsterModel(self: View, entry: MonsterRuntime): Model
	local existing = entry.model
	if existing and existing.Parent then
		return existing
	end
	local modelName = entry.view.modelName or DefaultModelNameForKind(entry.view.kind)
	local template = ModelTemplates.FindCharacter(modelName)
	local model: Model
	if template then
		model = template:Clone()
	else
		model = Instance.new("Model")
		local fallbackRoot = Instance.new("Part")
		fallbackRoot.Name = "HumanoidRootPart"
		fallbackRoot.Size = Vector3.new(2, 2, 1)
		fallbackRoot.Transparency = 1
		fallbackRoot.Parent = model
		model.PrimaryPart = fallbackRoot
	end
	model.Name = entry.view.kind .. "_" .. entry.view.monsterId
	model:SetAttribute("ItemId", entry.view.monsterId)
	model:SetAttribute("MonsterKind", entry.view.kind)
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("RootPart") or model:FindFirstChildWhichIsA("BasePart")
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			-- 仅根部件锚定供客户端 PivotTo 平滑插值，其余肢体保持非锚定确保 Animator 骨骼动画正常驱动
			desc.Anchored = (desc == root)
			desc.Massless = (desc ~= root)
			desc.CanCollide = false
			desc.CanTouch = false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.EvaluateStateMachine = false
		hum.PlatformStand = true
		hum.AutoRotate = false
		hum.WalkSpeed = 0
	end
	model:PivotTo(entry.renderCFrame)
	model.Parent = EnsureLocalFolder(self)
	entry.model = model
	return model
end

local function DestroyMonsterModel(entry: MonsterRuntime): ()
	for _, track in entry.tracks do
		if track.IsPlaying then
			track:Stop(0)
		end
	end
	table.clear(entry.tracks)
	entry.locomotionAnim = nil
	if entry.model and entry.model.Parent then
		entry.model:Destroy()
	end
	entry.model = nil
end

local function FindRuntimeModel(id: string): Model?
	local runtime = workspace:FindFirstChild("GameRuntime")
	if not runtime then
		return nil
	end
	for _, desc in runtime:GetDescendants() do
		if desc:IsA("Model") and desc:GetAttribute("ItemId") == id then
			return desc
		end
	end
	return nil
end

local function EnsureBar(self: View, id: string, kind: string, model: Model): TargetBar?
	local adornee: Instance? = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	local existing = self.bars[id]
	if existing and existing.billboard.Parent then
		if adornee then
			existing.billboard.Adornee = adornee
		end
		return existing
	end
	local uiRoot = ReplicatedStorage:FindFirstChild("UI")
	local tpl = if uiRoot then uiRoot:FindFirstChild("MonsterHealthBillboard") else nil
	local playerGui = Players.LocalPlayer and Players.LocalPlayer:FindFirstChild("PlayerGui")
	if not tpl or not tpl:IsA("BillboardGui") or not playerGui then
		return nil
	end
	local bb = tpl:Clone()
	bb.Name = "HorrorHp_" .. id
	bb.Adornee = adornee
	local offsetY = model:GetAttribute("BillboardOffsetY")
	if type(offsetY) == "number" then
		bb.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
	end
	bb.Parent = playerGui

	local panel = bb:FindFirstChild("PanelFrame")
	local nameText = if panel then panel:FindFirstChild("NameText") else nil
	local barBg = if panel then panel:FindFirstChild("BarBg") else nil
	local barFill = if barBg then barBg:FindFirstChild("BarFill") else nil
	local hpText = if barBg then barBg:FindFirstChild("HpText") else nil
	local hatchBarBg = if panel then panel:FindFirstChild("HatchBarBg") else nil
	local hatchBarFill = if hatchBarBg then hatchBarBg:FindFirstChild("HatchBarFill") else nil
	local hatchText = if hatchBarBg then hatchBarBg:FindFirstChild("HatchText") else nil

	if kind == "MonsterEgg" and hatchBarBg and hatchBarBg:IsA("Frame") then
		bb.Size = UDim2.fromScale(4.6, 1.62)
		if nameText and nameText:IsA("GuiObject") then
			nameText.Position = UDim2.fromScale(0.06, 0.04)
			nameText.Size = UDim2.fromScale(0.88, 0.28)
		end
		if barBg and barBg:IsA("GuiObject") then
			barBg.Position = UDim2.fromScale(0.07, 0.35)
			barBg.Size = UDim2.fromScale(0.86, 0.26)
		end
		hatchBarBg.Position = UDim2.fromScale(0.07, 0.66)
		hatchBarBg.Size = UDim2.fromScale(0.86, 0.25)
		hatchBarBg.Visible = true
	elseif hatchBarBg and hatchBarBg:IsA("Frame") then
		hatchBarBg.Visible = false
	end

	if nameText and nameText:IsA("TextLabel") then
		BindMonsterName(self.texts, nameText, kind)
	end

	local entry: TargetBar = {
		billboard = bb,
		nameText = if nameText and nameText:IsA("TextLabel") then nameText else nil,
		hpText = if hpText and hpText:IsA("TextLabel") then hpText else nil,
		barFill = if barFill and barFill:IsA("Frame") then barFill else nil,
		hatchBarBg = if hatchBarBg and hatchBarBg:IsA("Frame") then hatchBarBg else nil,
		hatchBarFill = if hatchBarFill and hatchBarFill:IsA("Frame") then hatchBarFill else nil,
		hatchText = if hatchText and hatchText:IsA("TextLabel") then hatchText else nil,
	}
	self.bars[id] = entry
	return entry
end

local function UpdateBarValues(bar: TargetBar, hp: number, maxHp: number): ()
	local ratio = if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0
	if bar.barFill then
		bar.barFill.Size = UDim2.fromScale(ratio, 1)
	end
	if bar.hpText then
		bar.hpText.Text = string.format("%d / %d", math.ceil(hp), math.ceil(maxHp))
	end
end

local function UpdateHatchBarValues(bar: TargetBar, hatchElapsed: number, hatchDuration: number, warning: boolean): ()
	if not bar.hatchBarBg then
		return
	end
	local ratio = if hatchDuration > 0 then math.clamp(hatchElapsed / hatchDuration, 0, 1) else 0
	local rem = math.max(0, math.ceil(hatchDuration - hatchElapsed))
	if bar.hatchBarFill then
		bar.hatchBarFill.Size = UDim2.fromScale(ratio, 1)
		local baseCol = Color3.fromRGB(245, 165, 55):Lerp(Color3.fromRGB(255, 50, 75), ratio)
		if warning then
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 12)
			baseCol = baseCol:Lerp(Color3.fromRGB(255, 210, 210), pulse * 0.45)
		end
		bar.hatchBarFill.BackgroundColor3 = baseCol
	end
	if bar.hatchText then
		bar.hatchText.Text = string.format("%ds", rem)
	end
end

local function RemoveBar(self: View, id: string): ()
	local bar = self.bars[id]
	if bar then
		if bar.nameText then
			self.texts:Clear(bar.nameText)
		end
		bar.billboard:Destroy()
		self.bars[id] = nil
	end
end

local function ResolveAnimator(model: Model): Animator?
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		local anim = hum:FindFirstChildOfClass("Animator")
		if anim then
			return anim
		end
	end
	local ac = model:FindFirstChildOfClass("AnimationController")
	if ac then
		local anim = ac:FindFirstChildOfClass("Animator")
		if anim then
			return anim
		end
	end
	return model:FindFirstChildWhichIsA("Animator", true)
end

local function LoadAnimTrack(entry: MonsterRuntime, model: Model, animator: Animator, animName: string): AnimationTrack?
	local existing = entry.tracks[animName]
	if existing then
		return existing
	end
	local animFolder = model:FindFirstChild("Animations")
	local animObj = if animFolder then animFolder:FindFirstChild(animName) else nil
	if (not animObj or not animObj:IsA("Animation") or animObj.AnimationId == "") and animName == "Chase" then
		animObj = if animFolder then animFolder:FindFirstChild("Walk") else nil
	end
	if not animObj or not animObj:IsA("Animation") or animObj.AnimationId == "" then
		return nil
	end
	local ok, loaded = pcall(function(): AnimationTrack
		return animator:LoadAnimation(animObj)
	end)
	if ok and loaded then
		local isAttack = animName == "Attack"
		loaded.Looped = not isAttack
		loaded.Priority = if isAttack then Enum.AnimationPriority.Action else Enum.AnimationPriority.Movement
		entry.tracks[animName] = loaded
		return loaded
	end
	return nil
end

local function ResolveChaseAnimSpeed(model: Model, enraged: boolean?): number
	if enraged then
		local enragedAttr = model:GetAttribute("EnragedChaseAnimSpeed")
		if type(enragedAttr) == "number" then
			return enragedAttr
		end
		return 1.25
	end
	local chaseAttr = model:GetAttribute("ChaseAnimSpeed")
	if type(chaseAttr) == "number" then
		return chaseAttr
	end
	return 1.0
end

local function PlayAttackTrack(entry: MonsterRuntime, model: Model, animator: Animator, animSpeed: number): ()
	local atkTrack = LoadAnimTrack(entry, model, animator, "Attack")
	if atkTrack then
		atkTrack:Stop(0)
		atkTrack:Play(0.05)
		atkTrack:AdjustSpeed(animSpeed)
	end
end

local function PlayLocomotionAnim(entry: MonsterRuntime, model: Model, animator: Animator, state: string): ()
	local locoName = if state == "PatrolPause" or state == "Emerging"
		then "Idle"
		elseif state == "Chase" then "Chase"
		else "Walk"
	local speedMult = if locoName == "Chase" then ResolveChaseAnimSpeed(model, entry.view.enraged) else 1.0
	local track = LoadAnimTrack(entry, model, animator, locoName)
	if entry.locomotionAnim == locoName then
		if track and track.IsPlaying then
			track:AdjustSpeed(speedMult)
		elseif track then
			track:Play(0.12)
			track:AdjustSpeed(speedMult)
		end
		return
	end
	for name, t in entry.tracks do
		if name ~= "Attack" and name ~= locoName and t.IsPlaying then
			t:Stop(0.12)
		end
	end
	if track then
		if not track.IsPlaying then
			track:Play(0.12)
		end
		track:AdjustSpeed(speedMult)
	end
	entry.locomotionAnim = locoName
end

local function EnsureMonsterAnim(entry: MonsterRuntime, model: Model, state: string, view: HorrorTypes.MonsterView): boolean
	local animator = ResolveAnimator(model)
	if not animator then
		return false
	end
	if state == "Attack" then
		local seq = view.attackSeq
		if seq ~= nil and seq > 0 then
			if seq ~= entry.lastAttackSeq then
				entry.lastAttackSeq = seq
				PlayAttackTrack(entry, model, animator, view.attackAnimSpeed or 1.0)
			end
			if view.attackPhase == "Active" and entry.lastSwingSoundSeq ~= seq then
				entry.lastSwingSoundSeq = seq
				return true
			end
			return false
		end
		local now = os.clock()
		local atkTrack = LoadAnimTrack(entry, model, animator, "Attack")
		if now - entry.lastAttackPlayAt >= 0.45 or (atkTrack ~= nil and not atkTrack.IsPlaying) then
			entry.lastAttackPlayAt = now
			PlayAttackTrack(entry, model, animator, view.attackAnimSpeed or 1.0)
			return true
		end
		return false
	end

	if state == "Emerging" and entry.view.kind == "MonsterB" then
		if not entry.emergeRoarPlayed then
			entry.emergeRoarPlayed = true
			PlayAttackTrack(entry, model, animator, 0.72)
		end
		PlayLocomotionAnim(entry, model, animator, state)
		return false
	end

	PlayLocomotionAnim(entry, model, animator, state)
	return false
end

local function ResolveGlowHost(model: Model): BasePart?
	local hostName = model:GetAttribute("GlowHostPart")
	if type(hostName) == "string" and hostName ~= "" then
		local host = model:FindFirstChild(hostName)
		if host and host:IsA("BasePart") then
			return host
		end
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return model.PrimaryPart
end

local function EnsureMonsterHighlight(model: Model): Highlight
	local existing = model:FindFirstChild("MonsterHighlight")
	if existing and existing:IsA("Highlight") then
		return existing
	end
	local hl = Instance.new("Highlight")
	hl.Name = "MonsterHighlight"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Adornee = model
	hl.Enabled = false
	hl.Parent = model
	return hl
end

local function SyncMonsterHighlight(entry: MonsterRuntime, model: Model, now: number): ()
	local hl = model:FindFirstChild("MonsterHighlight")
	local isFlashing = entry.flashUntil > 0 and now < entry.flashUntil
	local isEnragedA = entry.view.kind == "MonsterA" and entry.view.enraged == true
	local isEmerging = entry.view.state == "Emerging"
	if isFlashing then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		target.FillColor = Color3.new(1, 1, 1)
		target.FillTransparency = 0.25
		target.OutlineColor = Color3.new(1, 0.92, 0.92)
		target.OutlineTransparency = 0
		target.Enabled = true
	elseif isEnragedA then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		local pulse = 0.5 + 0.5 * math.sin(now * 8)
		target.FillColor = Color3.fromRGB(255, 35, 55)
		target.FillTransparency = 0.80 + 0.12 * (1 - pulse)
		target.OutlineColor = Color3.fromRGB(255, 55, 80)
		target.OutlineTransparency = 0.05 + 0.45 * (1 - pulse)
		target.Enabled = true
	elseif isEmerging then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		local pulse = 0.5 + 0.5 * math.sin(now * 14)
		if entry.view.kind == "MonsterB" then
			target.FillColor = Color3.fromRGB(220, 24, 34)
			target.FillTransparency = 0.42 + 0.28 * (1 - pulse)
			target.OutlineColor = Color3.fromRGB(255, 95, 85)
			target.OutlineTransparency = 0.05 + 0.30 * (1 - pulse)
		else
			target.FillColor = Color3.fromRGB(205, 70, 255)
			target.FillTransparency = 0.55 + 0.25 * (1 - pulse)
			target.OutlineColor = Color3.fromRGB(245, 160, 255)
			target.OutlineTransparency = 0.1 + 0.35 * (1 - pulse)
		end
		target.Enabled = true
	elseif hl and hl:IsA("Highlight") then
		hl.Enabled = false
	end
end

local function UpdateMonsterAGlow(entry: MonsterRuntime, model: Model, now: number): ()
	if entry.view.kind ~= "MonsterA" then
		return
	end
	local state = entry.view.state
	local enraged = entry.view.enraged == true
	local glowColor: Color3
	local brightness: number
	local rate: number
	if enraged then
		local pulse = 0.5 + 0.5 * math.sin(now * 10)
		glowColor = Color3.fromRGB(255, 35, 55):Lerp(Color3.fromRGB(255, 190, 200), pulse * 0.55)
		brightness = 2.4 + 1.2 * pulse
		rate = 28
	elseif state == "Chase" or state == "Attack" then
		glowColor = Color3.fromRGB(255, 55, 75)
		brightness = 2.2
		rate = 22
	elseif state == "Search" or state == "Approach" then
		glowColor = Color3.fromRGB(255, 165, 55)
		brightness = 1.8
		rate = 18
	else
		glowColor = Color3.fromRGB(115, 205, 255)
		brightness = 1.4
		rate = 14
	end

	local host = ResolveGlowHost(model)
	if host then
		local light = host:FindFirstChild("MonsterGlow")
		if light and light:IsA("PointLight") then
			light.Color = glowColor
			light.Brightness = brightness
		end
		local aura = host:FindFirstChild("FogAura")
		if aura and aura:IsA("ParticleEmitter") then
			aura.Color = ColorSequence.new(glowColor)
			aura.Rate = rate
		end
	end
	if entry.flashUntil == 0 then
		for _, desc in model:GetDescendants() do
			if desc.Name == "HorrorEye" and desc:IsA("BasePart") then
				desc.Color = glowColor
			end
		end
	end
end

local HITBOX_SECTOR_SEGMENTS = 8

local function MakeDebugPart(name: string, shape: Enum.PartType?, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Parent = parent
	return p
end

local function ClearDebugVisuals(self: View): ()
	for id, vis in self.debugVisuals do
		vis.folder:Destroy()
		self.debugVisuals[id] = nil
	end
	if self.debugFolder then
		self.debugFolder:Destroy()
		self.debugFolder = nil
	end
end

local function UpdateDebugHitboxes(self: View): ()
	if not self.debugHitboxEnabled then
		if self.debugFolder then
			ClearDebugVisuals(self)
		end
		return
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local rootFolder = self.debugFolder
	if not rootFolder or not rootFolder.Parent then
		local created = Instance.new("Folder")
		created.Name = "HorrorDebugHitboxes"
		created.Parent = cam
		rootFolder = created
		self.debugFolder = created
	end
	if not rootFolder then
		return
	end

	local aliveIds: { [string]: boolean } = {}
	for id, entry in self.monsters do
		if entry.view.hp <= 0 then
			continue
		end
		local model = entry.model
		if not model or not model.Parent then
			continue
		end
		aliveIds[id] = true
		local vis = self.debugVisuals[id]
		if not vis then
			local mFolder = Instance.new("Folder")
			mFolder.Name = id
			mFolder.Parent = rootFolder
			local triggerRing = MakeDebugPart("TriggerRing", Enum.PartType.Cylinder, mFolder)
			local closeDisc = MakeDebugPart("CloseDisc", Enum.PartType.Cylinder, mFolder)
			local wedges: { Part } = {}
			for i = 1, HITBOX_SECTOR_SEGMENTS do
				table.insert(wedges, MakeDebugPart("Sector_" .. i, Enum.PartType.Block, mFolder))
			end
			vis = {
				folder = mFolder,
				triggerRing = triggerRing,
				closeDisc = closeDisc,
				sectorWedges = wedges,
			}
			self.debugVisuals[id] = vis
		end

		local baseCfg: { [string]: any } = (Config.Horror.Monsters :: any)[entry.view.kind] or {}
		local cfg = HorrorRules.ResolveMonsterAttackConfig(baseCfg, nil)
		local pivot = model:GetPivot()
		local look = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z)
		local facing = if look.Magnitude > 0.001 then look.Unit else -Vector3.zAxis
		local rootHeightOffset = model:GetAttribute("RootHeightOffset")
		local footHeight: number
		if type(rootHeightOffset) == "number" then
			footHeight = rootHeightOffset
		else
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
			if hum and hum.HipHeight > 0 and root and root:IsA("BasePart") then
				footHeight = hum.HipHeight + root.Size.Y * 0.5
			else
				footHeight = 3.01
			end
		end
		local baseY = pivot.Position.Y - footHeight + 0.15
		local baseCf = CFrame.lookAlong(Vector3.new(pivot.Position.X, baseY, pivot.Position.Z), facing)

		local phase = entry.view.attackPhase
		local sectorColor: Color3
		local sectorTrans: number
		if phase == "Active" then
			sectorColor = Color3.fromRGB(255, 45, 65)
			sectorTrans = 0.35
		elseif phase == "Windup" then
			sectorColor = Color3.fromRGB(255, 185, 45)
			sectorTrans = 0.55
		elseif phase == "Recovery" then
			sectorColor = Color3.fromRGB(160, 175, 200)
			sectorTrans = 0.72
		else
			sectorColor = Color3.fromRGB(80, 215, 255)
			sectorTrans = 0.75
		end

		vis.triggerRing.Color = Color3.fromRGB(255, 240, 110)
		vis.triggerRing.Transparency = 0.84
		vis.triggerRing.Size = Vector3.new(0.05, cfg.triggerRange * 2, cfg.triggerRange * 2)
		vis.triggerRing.CFrame = CFrame.new(pivot.Position.X, baseY - 0.04, pivot.Position.Z) * CFrame.Angles(0, 0, math.pi * 0.5)

		vis.closeDisc.Color = sectorColor
		vis.closeDisc.Transparency = math.max(0.25, sectorTrans - 0.1)
		vis.closeDisc.Size = Vector3.new(0.08, cfg.closeRadius * 2, cfg.closeRadius * 2)
		vis.closeDisc.CFrame = CFrame.new(pivot.Position.X, baseY, pivot.Position.Z) * CFrame.Angles(0, 0, math.pi * 0.5)

		local totalRad = math.rad(cfg.halfAngleDeg * 2)
		local segRad = totalRad / HITBOX_SECTOR_SEGMENTS
		local arcChord = math.max(0.25, 2 * cfg.hitRange * math.sin(segRad * 0.5))
		for i, wedge in vis.sectorWedges do
			local angle = -math.rad(cfg.halfAngleDeg) + (i - 0.5) * segRad
			wedge.Color = sectorColor
			wedge.Transparency = sectorTrans
			wedge.Size = Vector3.new(arcChord, 0.07, cfg.hitRange)
			wedge.CFrame = baseCf * CFrame.Angles(0, -angle, 0) * CFrame.new(0, 0, -cfg.hitRange * 0.5)
		end
	end

	for id, vis in self.debugVisuals do
		if not aliveIds[id] then
			vis.folder:Destroy()
			self.debugVisuals[id] = nil
		end
	end
end

function MonsterClientView.new(): View
	return setmetatable({
		texts = ProcessingText.new(),
		monsters = {},
		bars = {},
		resolved = {},
		localFolder = nil,
		cachedEggId = nil,
		cachedEggModel = nil,
		debugHitboxEnabled = false,
		debugFolder = nil,
		debugVisuals = {},
	}, MonsterClientView)
end

function MonsterClientView.SetDebugHitboxEnabled(self: View, enabled: boolean): ()
	self.debugHitboxEnabled = enabled
	if not enabled then
		ClearDebugVisuals(self)
	end
end

function MonsterClientView.ApplyMonstersList(self: View, list: { HorrorTypes.MonsterView }): ()
	local seen: { [string]: boolean } = {}
	for _, view in list do
		seen[view.monsterId] = true
		self:ApplyMonsterState(view, false, nil, nil, true)
	end
	for id, entry in self.monsters do
		if not seen[id] then
			entry.breathing = Audio.SyncLoop(entry.breathing, nil)
			DestroyMonsterModel(entry)
			self.monsters[id] = nil
			RemoveBar(self, id)
		end
	end
end

function MonsterClientView.ApplyMonsterPoses(self: View, poses: { HorrorTypes.MonsterPosePacket }): ()
	for _, pkt in poses do
		local entry = self.monsters[pkt.id]
		if entry and not self.resolved[pkt.id] then
			entry.targetCFrame = pkt.cframe
			entry.view.cframe = pkt.cframe
		end
	end
end

function MonsterClientView.ApplyMonsterState(
	self: View, view: HorrorTypes.MonsterView, despawned: boolean, reason: string?, attackSequence: number?, silent: boolean?
): ()
	local id = view.monsterId
	local entry = self.monsters[id]
	if despawned then
		if self.resolved[id] then return end
		self.resolved[id] = true
		if entry then
			entry.breathing = Audio.SyncLoop(entry.breathing, nil)
			DestroyMonsterModel(entry)
		end
		if reason == "Killed" then
			Audio.Play(view.kind .. "Die", view.cframe.Position, Config.Horror.Sounds.MonsterDie)
		elseif reason ~= "Reset" then
			Audio.Play(view.kind .. "Despawn", view.cframe.Position)
		end
		self.monsters[id] = nil
		RemoveBar(self, id)
		return
	end
	if self.resolved[id] then return end
	local previous = if entry then entry.view else nil
	if not entry then
		entry = {
			view = view,
			model = nil,
			renderCFrame = view.cframe,
			targetCFrame = view.cframe,
			tracks = {},
			locomotionAnim = nil,
			lastAttackPlayAt = 0,
			lastAttackSequence = 0,
			lastAttackSeq = 0,
			lastSwingSoundSeq = 0,
			stepDistance = 0,
			lastStepAt = 0,
			flashUntil = 0,
			savedColors = {},
			emergeStartedAt = nil,
			emergeOrigTrans = nil,
			emergeRoarPlayed = nil,
		}
		self.monsters[view.monsterId] = entry
	else
		entry.view = view
		entry.targetCFrame = view.cframe
	end
	local model = EnsureLocalMonsterModel(self, entry)
	local triggeredSwing = EnsureMonsterAnim(entry, model, view.state, view)
	if not silent then
		if not previous then
			Audio.Play(view.kind .. "Roar", view.cframe.Position)
		elseif (view.state == "Chase" and previous.state ~= "Chase" and previous.state ~= "Attack")
			or (view.enraged and not previous.enraged) then
			Audio.Play(view.kind .. "Alert", view.cframe.Position, Config.Horror.Sounds.MonsterAlert)
		end
		if triggeredSwing then
			Audio.Play(view.kind .. "Attack", view.cframe.Position, Config.Horror.Sounds.MonsterAttack)
		elseif attackSequence and attackSequence > entry.lastAttackSequence and (view.attackSeq == nil or view.attackSeq <= 0) then
			entry.lastAttackSequence = attackSequence
			Audio.Play(view.kind .. "Attack", view.cframe.Position, Config.Horror.Sounds.MonsterAttack)
		end
	end
	local now = os.clock()
	UpdateMonsterAGlow(entry, model, now)
	SyncMonsterHighlight(entry, model, now)
	if view.hp < view.maxHp then
		local bar = EnsureBar(self, view.monsterId, view.kind, model)
		if bar then
			UpdateBarValues(bar, view.hp, view.maxHp)
		end
	end
end

local function ResolveEggModel(self: View, id: string): Model?
	if self.cachedEggId == id and self.cachedEggModel and self.cachedEggModel.Parent then
		return self.cachedEggModel
	end
	local model = FindRuntimeModel(id)
	self.cachedEggId = id
	self.cachedEggModel = model
	return model
end

function MonsterClientView.OnHorrorHit(self: View, targetId: string, hp: number, maxHp: number, hitPos: Vector3?, killed: boolean): ()
	if killed then
		RemoveBar(self, targetId)
		return
	end
	if string.sub(targetId, 1, 10) ~= "Horror:Egg" then
		Audio.Play(Config.Horror.Sounds.EggHit, hitPos)
	end
	local entry = self.monsters[targetId]
	local model = if string.sub(targetId, 1, 10) == "Horror:Egg"
		then ResolveEggModel(self, targetId)
		elseif entry and entry.model and entry.model.Parent then entry.model
		else FindRuntimeModel(targetId)
	if model then
		local kind = if string.find(targetId, "Egg", 1, true) then "MonsterEgg" else (model:GetAttribute("MonsterKind") :: string? or "Monster")
		local bar = EnsureBar(self, targetId, kind, model)
		if bar then
			UpdateBarValues(bar, hp, maxHp)
		end
		if entry then
			local now = os.clock()
			entry.flashUntil = now + 0.12
			SyncMonsterHighlight(entry, model, now)
			for _, desc in model:GetDescendants() do
				if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" and desc.Name ~= "RootPart" then
					if desc:IsA("MeshPart") and desc.TextureID ~= "" then
						continue
					end
					if not entry.savedColors[desc] then
						entry.savedColors[desc] = desc.Color
					end
					(desc :: BasePart).Color = Color3.new(1, 0.85, 0.85)
				end
			end
		end
	end
end

function MonsterClientView.SyncEggBar(self: View, eggSnap: HorrorTypes.CorpseEggSnapshot?): ()
	if not eggSnap or eggSnap.state ~= "EggActive" then
		self.cachedEggId = nil
		self.cachedEggModel = nil
		for id in self.bars do
			if string.sub(id, 1, 10) == "Horror:Egg" then
				RemoveBar(self, id)
			end
		end
		return
	end
	local id = "Horror:Egg:" .. eggSnap.eggId
	local model = ResolveEggModel(self, id)
	if model then
		local bar = EnsureBar(self, id, "MonsterEgg", model)
		if bar then
			UpdateBarValues(bar, eggSnap.hp, eggSnap.maxHp)
			UpdateHatchBarValues(bar, eggSnap.hatchElapsed, eggSnap.hatchDuration, eggSnap.warning)
		end
	end
end

function MonsterClientView.GetCombatTargets(self: View, eggSnap: HorrorTypes.CorpseEggSnapshot?): { { id: string, position: Vector3, radius: number, model: Model? } }
	local out: { { id: string, position: Vector3, radius: number, model: Model? } } = {}
	for id, entry in self.monsters do
		if entry.view.hp > 0 then
			local model = entry.model
			local pos = entry.renderCFrame.Position
			local radius = 2.2
			if model and model.Parent then
				local centerName = model:GetAttribute("CombatCenterPart")
				local centerPart = if type(centerName) == "string" and centerName ~= ""
					then model:FindFirstChild(centerName)
					else nil
				if centerPart and centerPart:IsA("BasePart") then
					pos = centerPart.Position
				else
					local torso = model:FindFirstChild("UpperTorso")
					if torso and torso:IsA("BasePart") then
						pos = torso.Position
					elseif model.PrimaryPart then
						pos = model.PrimaryPart.Position
					end
				end
				local hitRadiusAttr = model:GetAttribute("CombatHitRadius")
				if type(hitRadiusAttr) == "number" then
					radius = hitRadiusAttr
				end
			end
			table.insert(out, {
				id = id,
				position = pos,
				radius = radius,
				model = model,
			})
		end
	end
	if eggSnap and eggSnap.state == "EggActive" and eggSnap.hp > 0 then
		local eggCombatId = "Horror:Egg:" .. eggSnap.eggId
		local model = ResolveEggModel(self, eggCombatId)
		table.insert(out, {
			id = eggCombatId,
			position = eggSnap.position,
			radius = 2.6,
			model = model,
		})
	end
	return out
end

function MonsterClientView.Update(self: View, dt: number?): ()
	local now = os.clock()
	local safeDt = math.clamp(dt or (1 / 60), 0, 0.1)
	local posAlpha = 1 - math.exp(-POSE_POS_RATE * safeDt)
	local rotAlpha = 1 - math.exp(-POSE_ROT_RATE * safeDt)
	for _, entry in self.monsters do
		if entry.flashUntil > 0 and now >= entry.flashUntil then
			entry.flashUntil = 0
			for part, col in entry.savedColors do
				if part.Parent then
					part.Color = col
				end
			end
			table.clear(entry.savedColors)
		end
		local model = EnsureLocalMonsterModel(self, entry)
		local targetCf = entry.targetCFrame
		local dist = (targetCf.Position - entry.renderCFrame.Position).Magnitude
		if dist > POSE_SNAP_DIST then
			entry.renderCFrame = targetCf
		else
			local nextPos = entry.renderCFrame.Position:Lerp(targetCf.Position, posAlpha)
			local nextRot = entry.renderCFrame.Rotation:Lerp(targetCf.Rotation, rotAlpha)
			entry.renderCFrame = CFrame.new(nextPos) * nextRot
		end

		local pivotCf = entry.renderCFrame
		if entry.view.kind == "MonsterB" and entry.view.state == "Emerging" then
			if not entry.emergeStartedAt then
				entry.emergeStartedAt = now
				local list: { { part: BasePart, orig: number } } = {}
				for _, desc in model:GetDescendants() do
					if desc:IsA("BasePart") and desc.Transparency < 0.99 then
						table.insert(list, { part = desc, orig = desc.Transparency })
					end
				end
				entry.emergeOrigTrans = list

				local vfxTpl = ModelTemplates.FindEffectInstance("WallRitualVfx")
				local okTerrain, terrain = pcall(function(): Instance?
					return workspace.Terrain
				end)
				if vfxTpl and okTerrain and terrain then
					local att = Instance.new("Attachment")
					att.Name = "MonsterBEmergeBurst"
					att.WorldPosition = entry.renderCFrame.Position - Vector3.new(0, 1.5, 0)
					att.Parent = terrain
					local burst = vfxTpl:FindFirstChild("SummonBurst")
					if burst and burst:IsA("ParticleEmitter") then
						local c = burst:Clone()
						c.Parent = att
						c:Emit(24)
					end
					local pulseFx = vfxTpl:FindFirstChild("DangerPulse")
					if pulseFx and pulseFx:IsA("ParticleEmitter") then
						local c = pulseFx:Clone()
						c.Parent = att
						c:Emit(2)
					end
					Debris:AddItem(att, 1.6)
				end
			end
			local emergeDur = math.max(0.1, Config.Horror.WallRitual.MonsterBEmergeStunSeconds)
			local t = math.clamp((now - (entry.emergeStartedAt :: number)) / emergeDur, 0, 1)
			local riseT = math.clamp(t / 0.38, 0, 1)
			local riseEase = 1 - (1 - riseT) ^ 3
			local yOffset = -1.8 * (1 - riseEase)
			local tremor = if t < 0.55 then (1 - t / 0.55) * 0.14 else 0
			local jx = math.sin(now * 42) * tremor
			local jz = math.cos(now * 47) * tremor
			pivotCf = entry.renderCFrame * CFrame.new(jx, yOffset, jz)

			local solidT = math.clamp(t / 0.45, 0, 1)
			local bodyTrans = 0.55 * (1 - solidT)
			if entry.emergeOrigTrans then
				for _, item in entry.emergeOrigTrans do
					if item.part.Parent then
						item.part.Transparency = math.max(item.orig, bodyTrans)
					end
				end
			end
		elseif entry.emergeOrigTrans then
			for _, item in entry.emergeOrigTrans do
				if item.part.Parent then
					item.part.Transparency = item.orig
				end
			end
			entry.emergeOrigTrans = nil
			entry.emergeStartedAt = nil
			entry.emergeRoarPlayed = nil
		end

		model:PivotTo(pivotCf)
		local position = entry.renderCFrame.Position
		local kind = entry.view.kind
		entry.breathing = Audio.SyncLoop(entry.breathing, kind .. "Breathing", position)
		local previous = entry.lastFootPosition
		entry.lastFootPosition = position
		if previous then
			local delta = position - previous
			local distance = Vector3.new(delta.X, 0, delta.Z).Magnitude
			if distance < 12 and (entry.view.state == "Patrol" or entry.view.state == "Approach"
				or entry.view.state == "Chase" or entry.view.state == "Search") then
				entry.stepDistance += distance
				local stride = if kind == "MonsterB" then 3 elseif kind == "MonsterC" then 6 else 4.5
				if entry.stepDistance >= stride and now - entry.lastStepAt >= 0.24 then
					entry.lastStepAt = now
					entry.stepDistance = 0
					Audio.Play(kind .. "Footstep", position)
				end
			else
				entry.stepDistance = 0
			end
		end
		SyncMonsterHighlight(entry, model, now)
		if entry.view.kind == "MonsterA" then
			UpdateMonsterAGlow(entry, model, now)
		end
	end
	UpdateDebugHitboxes(self)
end

function MonsterClientView.ResetForRound(self: View): ()
	ClearDebugVisuals(self)
	for _, entry in self.monsters do
		entry.breathing = Audio.SyncLoop(entry.breathing, nil)
		DestroyMonsterModel(entry)
		for part, col in entry.savedColors do
			if part.Parent then
				part.Color = col
			end
		end
		table.clear(entry.savedColors)
	end
	for id in table.clone(self.bars) do
		RemoveBar(self, id)
	end
	table.clear(self.monsters)
	table.clear(self.resolved)
	self.cachedEggId = nil
	self.cachedEggModel = nil
end

function MonsterClientView.Destroy(self: View): ()
	self:ResetForRound()
	if self.localFolder and self.localFolder.Parent then
		self.localFolder:Destroy()
		self.localFolder = nil
	end
	self.texts:Destroy()
end

return MonsterClientView
