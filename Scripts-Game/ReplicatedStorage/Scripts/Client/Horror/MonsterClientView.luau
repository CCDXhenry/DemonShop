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
local MonsterBRitualPose = require(script.Parent.MonsterBRitualPose)
local MonsterAInferno = require(script.Parent.MonsterAInferno)
local MonsterDeathFX = require(script.Parent.MonsterDeathFX)
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)

local MonsterClientView = {}
MonsterClientView.__index = MonsterClientView

local POSE_SNAP_DIST = 14
local POSE_POS_RATE = 26
local POSE_ROT_RATE = 22
local DEFAULT_OUTLINE_FILL_COLOR = Color3.fromRGB(210, 40, 60)
local DEFAULT_OUTLINE_FILL_TRANSPARENCY = 0.88
local DEFAULT_OUTLINE_COLOR = Color3.fromRGB(235, 55, 75)
local DEFAULT_OUTLINE_TRANSPARENCY = 0.25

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
	modelName: string,
	model: Model?,
	renderCFrame: CFrame,
	targetCFrame: CFrame,
	tracks: { [string]: AnimationTrack },
	locomotionAnim: string?,
	lastAttackPlayAt: number,
	lastAttackSequence: number,
	lastAttackSeq: number,
	lastSwingSoundSeq: number,
	lastSoundPicked: { [string]: Sound },
	breathing: Audio.Loop?,
	lastFootPosition: Vector3?,
	stepDistance: number,
	lastStepAt: number,
	flashUntil: number,
	savedColors: { [BasePart]: Color3 },
	emergeStartedAt: number?,
	ritualSummonTrack: AnimationTrack?,
	emergeOrigTrans: { { part: BasePart, orig: number } }?,
	emergeRoarPlayed: boolean?,
	ritualHandoffNotified: boolean?,
	summonRoarPlayed: boolean?,
	emergeLanded: boolean?,
	emergeBaseScale: number?,
	liveGroundLift: number?,
	filmJoints: {[Motor6D]: CFrame}?,
	triggerVolumeLocalCF: CFrame?,
	hitVolumeLocalCF: CFrame?,
	templateRootSize: Vector3?,
	templateVfxSize: Vector3?,
	templateTriggerSize: Vector3?,
	templateHitSize: Vector3?,
	smoothedSpeed: number,
}

local function RestoreLogicalPartSizes(model: Model, entry: MonsterRuntime): ()
	if entry.templateRootSize then
		local rootPart = model:FindFirstChild("RootPart")
		if rootPart and rootPart:IsA("BasePart") then
			rootPart.Size = entry.templateRootSize
		end
	end
	if entry.templateVfxSize then
		local vfx = model:FindFirstChild("VfxInstance")
		if vfx and vfx:IsA("BasePart") then
			vfx.Size = entry.templateVfxSize
		end
	end
	if entry.templateTriggerSize then
		local trig = model:FindFirstChild("AttackTriggerRange")
		if trig and trig:IsA("BasePart") then
			trig.Size = entry.templateTriggerSize
		end
	end
	if entry.templateHitSize then
		local hit = model:FindFirstChild("AttackHitRange")
		if hit and hit:IsA("BasePart") then
			hit.Size = entry.templateHitSize
		end
	end
end

local function ResolveModelScaleRatio(model: Model?): number
	if not model then
		return 1.0
	end
	local baseScale = model:GetAttribute("BaseScale")
	if type(baseScale) == "number" and baseScale > 0 then
		return math.clamp(model:GetScale() / baseScale, 0.25, 5.0)
	end
	return 1.0
end

local function ComputePartObbMinMaxY(part: BasePart): (number, number)
	local cf = part.CFrame
	local sz = part.Size
	local _, _, _, _, _, _, r10, r11, r12 = cf:GetComponents()
	local halfExtentY = (math.abs(r10) * sz.X + math.abs(r11) * sz.Y + math.abs(r12) * sz.Z) * 0.5
	local py = cf.Position.Y
	return py - halfExtentY, py + halfExtentY
end

export type View = typeof(setmetatable({} :: {
	texts: ProcessingText.Controller,
	monsters: { [string]: MonsterRuntime },
	bars: { [string]: TargetBar },
	resolved: { [string]: boolean },
	deaths: { [string]: MonsterAInferno.Playback },
	deathSounds: Audio.DeathHandles,
	localFolder: Folder?,
	cachedEggId: string?,
	cachedEggModel: Model?,
	eggBarVisible: boolean,
	debugHitboxEnabled: boolean,
	onMonsterBRitualReady: (() -> ())?,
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

local function DefaultModelNameForKind(kind: string): string
	if kind == "MonsterA" then
		return "MonsterA_Fog"
	elseif kind == "MonsterB" then
		return "MonsterB_Ritual"
	end
	return "MonsterC_Hatch"
end

local function ResolveMonsterTemplate(modelName: string?, kind: string?): Model?
	local targetName = if modelName and modelName ~= ""
		then modelName
		elseif kind then DefaultModelNameForKind(kind)
		else nil
	return if targetName then ModelTemplates.FindCharacter(targetName) else nil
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
	local modelName = entry.modelName
	local template = ModelTemplates.FindCharacter(modelName)
	local model: Model
	if template then
		model = template:Clone()
		local clonedSounds = model:FindFirstChild("Sounds")
		if clonedSounds then
			clonedSounds:Destroy()
		end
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
	local root = model:FindFirstChild("RootPart") or model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart")
	local useLiveGrounding = model:GetAttribute("UseLiveGrounding") == true
	if root and root:IsA("BasePart") then
		if root.Name == "RootPart" then
			entry.templateRootSize = root.Size
		end
		local vfxInst = model:FindFirstChild("VfxInstance")
		if vfxInst and vfxInst:IsA("BasePart") then
			entry.templateVfxSize = vfxInst.Size
		end
		for _, partName in { "AttackTriggerRange", "AttackHitRange" } do
			local vol = model:FindFirstChild(partName)
			if vol and vol:IsA("BasePart") then
				local localCf = root.CFrame:ToObjectSpace(vol.CFrame)
				if partName == "AttackTriggerRange" then
					entry.triggerVolumeLocalCF = localCf
					entry.templateTriggerSize = vol.Size
				else
					entry.hitVolumeLocalCF = localCf
					entry.templateHitSize = vol.Size
				end
				if useLiveGrounding then
					-- UseLiveGrounding 怪物由客户端抬升视觉骨骼，将调试框解焊以便开启 hitbox 时按服务端逻辑根高真实对齐
					local w = root:FindFirstChild("RootPart_To_" .. partName)
					if w then
						w:Destroy()
					end
				end
			end
		end
	end
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			local isDetachedDebugVol = useLiveGrounding and (desc.Name == "AttackTriggerRange" or desc.Name == "AttackHitRange")
			-- 仅根部件锚定供客户端 PivotTo 平滑插值，其余肢体保持非锚定确保 Animator 骨骼动画正常驱动
			desc.Anchored = (desc == root) or isDetachedDebugVol
			desc.Massless = (desc ~= root)
			desc.CanCollide = false
			desc.CanTouch = false
			if desc.Name == "RootPart" or desc.Name == "VfxInstance" or desc.Name == "AttackTriggerRange" or desc.Name == "AttackHitRange" then
				desc.CanQuery = false
			end
			if desc.Name == "AttackTriggerRange" or desc.Name == "AttackHitRange" then
				desc.CastShadow = false
				desc.Transparency = 1
			end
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

local function StopRitualSummonTrack(entry: MonsterRuntime): ()
	local track = entry.ritualSummonTrack
	if track then
		track:Stop(0)
		track:Destroy()
		entry.ritualSummonTrack = nil
	end
end

local function DestroyMonsterModel(entry: MonsterRuntime): ()
	StopRitualSummonTrack(entry)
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
	local vfx = model:FindFirstChild("VfxInstance")
	local adornee: Instance? = if vfx and vfx:IsA("BasePart") then vfx else (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart"))
	local existing = self.bars[id]
	if existing and existing.billboard.Parent then
		if adornee then
			existing.billboard.Adornee = adornee
		end
		if kind == "MonsterEgg" then
			existing.billboard.Enabled = self.eggBarVisible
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
	if kind == "MonsterEgg" then
		bb.Enabled = self.eggBarVisible
	end
	local offsetY = model:GetAttribute("BillboardOffsetY")
	if type(offsetY) == "number" then
		bb.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
	elseif vfx and vfx:IsA("BasePart") then
		bb.StudsOffsetWorldSpace = Vector3.new(0, vfx.Size.Y * 0.5 + 1.2, 0)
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
		-- 死亡轨道随演出单独释放，不放入即将清空的移动/攻击缓存。
		if animName == "Death" then return loaded end
		local isAction = animName == "Attack" or animName == "Emerge"
		loaded.Looped = not isAction
		loaded.Priority = if isAction then Enum.AnimationPriority.Action else Enum.AnimationPriority.Movement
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

local function PlayEmergeTrack(entry: MonsterRuntime, model: Model, animator: Animator, animSpeed: number): ()
	local emergeTrack = LoadAnimTrack(entry, model, animator, "Emerge") or LoadAnimTrack(entry, model, animator, "Attack")
	if emergeTrack then
		emergeTrack:Stop(0)
		emergeTrack:Play(0.05)
		emergeTrack:AdjustSpeed(animSpeed)
	end
end

local function ResolveLocomotionSpeed(entry: MonsterRuntime, model: Model, locoName: string): number
	if entry.view.kind == "MonsterC" and (locoName == "Walk" or locoName == "Chase") then
		local weightMult = 1 / math.sqrt(ResolveModelScaleRatio(model))
		if entry.smoothedSpeed > 0.5 then
			local mcCfg = Config.Horror.Monsters.MonsterC
			local refSpeed = if locoName == "Chase" then mcCfg.ChaseSpeed else mcCfg.PatrolSpeed
			local ratio = entry.smoothedSpeed / math.max(1, refSpeed)
			return math.clamp(ratio * weightMult, 0.42, 1.35)
		end
		return math.clamp(weightMult, 0.42, 1.0)
	end
	if locoName == "Chase" then
		return ResolveChaseAnimSpeed(model, entry.view.enraged)
	end
	return 1.0
end

local function PlayLocomotionAnim(entry: MonsterRuntime, model: Model, animator: Animator, state: string): ()
	local locoName = if state == "PatrolPause" or state == "Emerging"
		then "Idle"
		elseif state == "Chase" then "Chase"
		else "Walk"
	local speedMult = ResolveLocomotionSpeed(entry, model, locoName)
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
		if name ~= "Attack" and name ~= "Emerge" and name ~= locoName and t.IsPlaying then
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
	if state ~= "Emerging" then
		StopRitualSummonTrack(entry)
	end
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

	if state == "Emerging" and (entry.view.kind == "MonsterB" or entry.view.kind == "MonsterC") then
		if not entry.emergeRoarPlayed then
			entry.emergeRoarPlayed = true
			if view.kind == "MonsterB" and view.summonRitual then
				entry.ritualSummonTrack = MonsterBRitualPose.Load(animator)
			else
				PlayEmergeTrack(entry, model, animator, 1.0)
			end
		end
		PlayLocomotionAnim(entry, model, animator, state)
		return false
	end

	entry.emergeRoarPlayed = nil
	PlayLocomotionAnim(entry, model, animator, state)
	return false
end

local function ResolveGroundRitualSummonPivot(
	self: View,
	entry: MonsterRuntime,
	model: Model,
	summon: HorrorTypes.MonsterRitualSummon,
	serverNow: number
): CFrame
	local track = entry.ritualSummonTrack
	if not track or not MonsterBRitualPose.Seek(track, 1) then
		if not entry.ritualHandoffNotified then
			-- 动画首帧未流式就绪前先让位给预览虚影，避免直立闪烁
			return entry.renderCFrame * CFrame.new(0, -80, 0)
		end
		return entry.renderCFrame
	end
	if not entry.ritualHandoffNotified then
		entry.ritualHandoffNotified = true
		if self.onMonsterBRitualReady then
			self.onMonsterBRitualReady()
		end
	end
	local config = Config.Horror.WallRitual.MonsterBSummon
	local collapseSec = config.CollapseSeconds or 0.25
	local elapsed = serverNow - summon.startedAt
	if elapsed >= collapseSec and not entry.summonRoarPlayed then
		entry.summonRoarPlayed = true
		local template = ResolveMonsterTemplate(entry.modelName, entry.view.kind)
		local cue = if Audio.ResolveModelSound(template, "SummonRoar", entry.lastSoundPicked) then "SummonRoar" else "Roar"
		Audio.PlayModelCue(template, cue, entry.renderCFrame.Position, nil, entry.lastSoundPicked)
	end
	local t = math.clamp((elapsed - collapseSec - config.TailHoldSeconds) / config.BlendSeconds, 0, 1)
	local blend = t * t * (3 - 2 * t)
	local currentScale = model:GetScale()
	local baseScale = entry.emergeBaseScale or currentScale
	entry.emergeBaseScale = baseScale
	local initialScale = MonsterBRitualPose.ResolveScale(baseScale, summon.surfaceSize)
	local scale = initialScale + (baseScale - initialScale) * blend
	if math.abs(currentScale - scale) > 0.005 or (t == 1 and currentScale ~= baseScale) then
		model:ScaleTo(scale)
		RestoreLogicalPartSizes(model, entry)
	end
	if t == 1 then
		StopRitualSummonTrack(entry)
		return entry.renderCFrame
	end
	track:AdjustWeight(1 - blend, 0)
	local grounded = MonsterBRitualPose.GetGroundPivot(model, summon.surfaceCFrame, summon.surfaceSize)
	return grounded:Lerp(entry.renderCFrame, blend)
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

local function HasPassiveStatusHighlight(model: Model): boolean
	local burn = model:FindFirstChild("PassiveStatusHighlight_Burn")
	if burn and burn:IsA("Highlight") then
		return true
	end
	local freeze = model:FindFirstChild("PassiveStatusHighlight_Freeze")
	if freeze and freeze:IsA("Highlight") then
		return true
	end
	return false
end

local function SyncMonsterHighlight(entry: MonsterRuntime, model: Model, now: number): ()
	local hl = model:FindFirstChild("MonsterHighlight")
	local isFlashing = entry.flashUntil > 0 and now < entry.flashUntil
	local isEnragedA = entry.view.kind == "MonsterA" and entry.view.enraged == true
	local isPatrollingA = entry.view.kind == "MonsterA"
		and (entry.view.state == "Patrol" or entry.view.state == "PatrolPause")
	local isEmerging = entry.view.state == "Emerging"
	if isFlashing then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		target.DepthMode = Enum.HighlightDepthMode.Occluded
		target.FillColor = Color3.new(1, 1, 1)
		target.FillTransparency = 0.25
		target.OutlineColor = Color3.new(1, 0.92, 0.92)
		target.OutlineTransparency = 0
		target.Enabled = true
	elseif isEnragedA then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		local pulse = 0.5 + 0.5 * math.sin(now * 8)
		target.DepthMode = Enum.HighlightDepthMode.Occluded
		target.FillColor = Color3.fromRGB(255, 35, 55)
		target.FillTransparency = 0.80 + 0.12 * (1 - pulse)
		target.OutlineColor = Color3.fromRGB(255, 55, 80)
		target.OutlineTransparency = 0.05 + 0.45 * (1 - pulse)
		target.Enabled = true
	elseif isEmerging then
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		local pulse = 0.5 + 0.5 * math.sin(now * 14)
		target.DepthMode = Enum.HighlightDepthMode.Occluded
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
	elseif isPatrollingA or HasPassiveStatusHighlight(model) then
		if hl and hl:IsA("Highlight") then
			hl.Enabled = false
		end
	else
		local target = if hl and hl:IsA("Highlight") then hl else EnsureMonsterHighlight(model)
		target.DepthMode = Enum.HighlightDepthMode.Occluded
		target.FillColor = DEFAULT_OUTLINE_FILL_COLOR
		target.FillTransparency = DEFAULT_OUTLINE_FILL_TRANSPARENCY
		target.OutlineColor = DEFAULT_OUTLINE_COLOR
		target.OutlineTransparency = DEFAULT_OUTLINE_TRANSPARENCY
		target.Enabled = true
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

	if entry.filmJoints then
		brightness *= 0.24
		rate = 2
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

local function UpdateDebugHitboxes(self: View): ()
	local show = self.debugHitboxEnabled
	for _, entry in self.monsters do
		local model = entry.model
		if not model or not model.Parent then
			continue
		end
		local alive = entry.view.hp > 0
		local triggerPart = model:FindFirstChild("AttackTriggerRange")
		if triggerPart and triggerPart:IsA("BasePart") then
			if show and alive then
				triggerPart.Color = Color3.fromRGB(255, 235, 95)
				triggerPart.Transparency = 0.80
				if model:GetAttribute("UseLiveGrounding") == true and entry.triggerVolumeLocalCF then
					triggerPart.CFrame = entry.renderCFrame * entry.triggerVolumeLocalCF
				end
			else
				triggerPart.Transparency = 1
			end
		end

		local hitPart = model:FindFirstChild("AttackHitRange")
		if hitPart and hitPart:IsA("BasePart") then
			if show and alive then
				local phase = entry.view.attackPhase
				if phase == "Active" then
					hitPart.Color = Color3.fromRGB(255, 45, 65)
					hitPart.Transparency = 0.38
				elseif phase == "Windup" then
					hitPart.Color = Color3.fromRGB(255, 185, 45)
					hitPart.Transparency = 0.55
				elseif phase == "Recovery" then
					hitPart.Color = Color3.fromRGB(160, 175, 200)
					hitPart.Transparency = 0.72
				else
					hitPart.Color = Color3.fromRGB(80, 215, 255)
					hitPart.Transparency = 0.75
				end
				if model:GetAttribute("UseLiveGrounding") == true and entry.hitVolumeLocalCF then
					hitPart.CFrame = entry.renderCFrame * entry.hitVolumeLocalCF
				end
			else
				hitPart.Transparency = 1
			end
		end
	end
end

function MonsterClientView.new(): View
	return setmetatable({
		texts = ProcessingText.new(),
		monsters = {},
		bars = {},
		resolved = {},
		deaths = {},
		deathSounds = {},
		localFolder = nil,
		cachedEggId = nil,
		cachedEggModel = nil,
		eggBarVisible = false,
		debugHitboxEnabled = false,
		onMonsterBRitualReady = nil,
	}, MonsterClientView)
end

function MonsterClientView.SetOnMonsterBRitualReady(self: View, callback: (() -> ())?): ()
	self.onMonsterBRitualReady = callback
end

function MonsterClientView.SetDebugHitboxEnabled(self: View, enabled: boolean): ()
	self.debugHitboxEnabled = enabled
	UpdateDebugHitboxes(self)
end

function MonsterClientView.ApplyMonstersList(self: View, list: { HorrorTypes.MonsterView }): ()
	local seen: { [string]: boolean } = {}
	for _, view in list do
		seen[view.monsterId] = true
		self:ApplyMonsterState(view, false, nil, nil, true)
	end
	for id, entry in self.monsters do
		if not seen[id] then
			entry.breathing = Audio.SyncModelLoop(entry.breathing, nil, nil)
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
			entry.breathing = Audio.SyncModelLoop(entry.breathing, nil, nil)
			-- 将模型交给死亡演出，避免后续快照和位姿插值干扰。
			if reason == "Killed" then
				local model = EnsureLocalMonsterModel(self, entry)
				for part, color in entry.savedColors do
					if part.Parent then part.Color = color end
				end
				local animator = ResolveAnimator(model)
				local track = if animator then LoadAnimTrack(entry, model, animator, "Death") else nil
				local playback = if view.kind == "MonsterA"
					then MonsterAInferno.start(model, track)
					else MonsterDeathFX.start(model, track, view.kind, entry.renderCFrame)
				if playback then
					entry.model = nil
					self.deaths[id] = playback
				elseif track then
					track:Destroy()
				end
			end
			DestroyMonsterModel(entry)
		end
		local template = ResolveMonsterTemplate(if entry then entry.modelName else view.modelName, view.kind)
		local lastPicked = if entry then entry.lastSoundPicked else nil
		if reason == "Killed" then
			if view.kind == "MonsterB" or view.kind == "MonsterC" then
				local origin = if entry then entry.renderCFrame.Position else view.cframe.Position
				Audio.PlayDeath(self.deathSounds, view.kind, template, origin, lastPicked)
			else
				Audio.PlayModelCue(template, "Die", view.cframe.Position, nil, lastPicked)
			end
		elseif reason ~= "Reset" then
			Audio.PlayModelCue(template, "Despawn", view.cframe.Position, nil, lastPicked)
		end
		self.monsters[id] = nil
		RemoveBar(self, id)
		return
	end
	if self.resolved[id] then return end
	local previous = if entry then entry.view else nil
	local resolvedModelName = view.modelName or DefaultModelNameForKind(view.kind)
	if not entry then
		entry = {
			view = view,
			modelName = resolvedModelName,
			model = nil,
			renderCFrame = view.cframe,
			targetCFrame = view.cframe,
			tracks = {},
			locomotionAnim = nil,
			lastAttackPlayAt = 0,
			lastAttackSequence = 0,
			lastAttackSeq = 0,
			lastSwingSoundSeq = 0,
			lastSoundPicked = {},
			stepDistance = 0,
			lastStepAt = 0,
			flashUntil = 0,
			savedColors = {},
			emergeStartedAt = nil,
			ritualSummonTrack = nil,
			emergeOrigTrans = nil,
			emergeRoarPlayed = nil,
			ritualHandoffNotified = nil,
			summonRoarPlayed = nil,
			emergeLanded = nil,
			emergeBaseScale = nil,
			liveGroundLift = nil,
			triggerVolumeLocalCF = nil,
			hitVolumeLocalCF = nil,
			templateRootSize = nil,
			templateVfxSize = nil,
			templateTriggerSize = nil,
			templateHitSize = nil,
			smoothedSpeed = 0,
		}
		self.monsters[view.monsterId] = entry
	else
		entry.view = view
		entry.modelName = resolvedModelName
		entry.targetCFrame = view.cframe
	end
	local model = EnsureLocalMonsterModel(self, entry)
	local triggeredSwing = EnsureMonsterAnim(entry, model, view.state, view)
	local summon = view.summonRitual
	if not previous and view.kind == "MonsterB" and view.state == "Emerging" and summon then
		model:PivotTo(ResolveGroundRitualSummonPivot(self, entry, model, summon, workspace:GetServerTimeNow()))
	end
	if not silent then
		local template = ResolveMonsterTemplate(entry.modelName, view.kind)
		if not previous then
			if not (view.kind == "MonsterB" and view.summonRitual ~= nil) and not (view.kind == "MonsterA" and workspace:GetAttribute("NightFilmKind") == "Fog") then
				Audio.PlayModelCue(template, "Roar", view.cframe.Position, nil, entry.lastSoundPicked)
			end
		elseif (view.state == "Chase" and previous.state ~= "Chase" and previous.state ~= "Attack")
			or (view.enraged and not previous.enraged) then
			Audio.PlayModelCue(template, "Alert", view.cframe.Position, nil, entry.lastSoundPicked)
		end
		if triggeredSwing then
			Audio.PlayModelCue(template, "Attack", view.cframe.Position, nil, entry.lastSoundPicked)
		elseif attackSequence and attackSequence > entry.lastAttackSequence and (view.attackSeq == nil or view.attackSeq <= 0) then
			entry.lastAttackSequence = attackSequence
			Audio.PlayModelCue(template, "Attack", view.cframe.Position, nil, entry.lastSoundPicked)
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

function MonsterClientView.PlayHitPlayerSound(
	self: View,
	monsterId: string?,
	monsterKind: string?,
	hitPos: Vector3?
): ()
	local entry = if monsterId then self.monsters[monsterId] else nil
	local template = ResolveMonsterTemplate(
		if entry then entry.modelName else nil,
		if entry then entry.view.kind else monsterKind
	)
	Audio.PlayModelCue(template, "HitPlayer", hitPos, 0.95, if entry then entry.lastSoundPicked else nil)
end

function MonsterClientView.OnHorrorHit(self: View, targetId: string, hp: number, maxHp: number, hitPos: Vector3?, killed: boolean): ()
	if killed then
		RemoveBar(self, targetId)
		return
	end
	local entry = self.monsters[targetId]
	local isEgg = string.sub(targetId, 1, 10) == "Horror:Egg"
	local model = if isEgg
		then ResolveEggModel(self, targetId)
		elseif entry and entry.model and entry.model.Parent then entry.model
		else FindRuntimeModel(targetId)
	if not isEgg then
		local kindAttr = if model then model:GetAttribute("MonsterKind") else nil
		local kind: HorrorTypes.MonsterKind? = if entry
			then entry.view.kind
			elseif type(kindAttr) == "string" then kindAttr :: HorrorTypes.MonsterKind
			else nil
		local template = ResolveMonsterTemplate(if entry then entry.modelName else nil, kind)
		Audio.PlayModelCue(template, "Hurt", hitPos, nil, if entry then entry.lastSoundPicked else nil)
	end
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

function MonsterClientView.SetEggBarVisible(self: View, visible: boolean): ()
	if self.eggBarVisible == visible then
		return
	end
	self.eggBarVisible = visible
	for id, bar in self.bars do
		if string.sub(id, 1, 10) == "Horror:Egg" and bar.billboard.Parent then
			bar.billboard.Enabled = visible
		end
	end
end

function MonsterClientView.SyncEggBar(self: View, eggSnap: HorrorTypes.CorpseEggSnapshot?, visible: boolean?): ()
	if visible ~= nil then
		self.eggBarVisible = visible
	end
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
			bar.billboard.Enabled = self.eggBarVisible
			UpdateBarValues(bar, eggSnap.hp, eggSnap.maxHp)
			UpdateHatchBarValues(bar, eggSnap.hatchElapsed, eggSnap.hatchDuration, eggSnap.warning)
		end
	end
end

function MonsterClientView.GetCombatTargets(self: View, eggSnap: HorrorTypes.CorpseEggSnapshot?): { { id: string, position: Vector3, radius: number, halfHeight: number?, headPosition: Vector3?, headRadius: number?, headMinY: number?, headPart: BasePart?, allowHeadshot: boolean?, model: Model? } }
	local out: { { id: string, position: Vector3, radius: number, halfHeight: number?, headPosition: Vector3?, headRadius: number?, headMinY: number?, headPart: BasePart?, allowHeadshot: boolean?, model: Model? } } = {}
	for id, entry in self.monsters do
		if entry.view.hp > 0 then
			local model = entry.model
			local pos = entry.renderCFrame.Position
			local radius = 2.2
			local halfHeight = 3.0
			if model and model.Parent then
				local vfx = model:FindFirstChild("VfxInstance")
				if vfx and vfx:IsA("BasePart") then
					if model:GetAttribute("UseLiveGrounding") == true then
						local torso = model:FindFirstChild("UpperTorso")
						if torso and torso:IsA("BasePart") then
							pos = torso.Position
						elseif model.PrimaryPart then
							pos = model.PrimaryPart.Position + Vector3.new(0, math.clamp(vfx.Size.Y * 0.25, 2.0, 5.0), 0)
						end
					else
						pos = vfx.Position
					end
					radius = math.clamp(math.max(vfx.Size.X, vfx.Size.Z) * 0.65, 2.2, 8.0)
					halfHeight = math.clamp(vfx.Size.Y * 0.5, 3.0, 7.0)
				else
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
					halfHeight = math.max(3.0, model:GetExtentsSize().Y * 0.5)
				end
			end
			local headPosition: Vector3? = nil
			local headRadius: number? = nil
			local headMinY: number? = nil
			local headPart: BasePart? = nil
			if model and model.Parent then
				local headInst = model:FindFirstChild("Head")
				if headInst and headInst:IsA("BasePart") then
					headPart = headInst
					headPosition = headInst.Position
					headRadius = math.max(
						Config.Combat.Headshot.MinHeadRadius,
						math.max(headInst.Size.X, headInst.Size.Y, headInst.Size.Z) * Config.Combat.Headshot.HeadRadiusScale
					)
				else
					local topRatio = Config.Combat.Headshot.FallbackTopRatio
					local maxY = pos.Y + halfHeight
					headMinY = maxY - (halfHeight * 2) * topRatio
				end
			else
				local topRatio = Config.Combat.Headshot.FallbackTopRatio
				local maxY = pos.Y + halfHeight
				headMinY = maxY - (halfHeight * 2) * topRatio
			end
			table.insert(out, {
				id = id,
				position = pos,
				radius = radius,
				halfHeight = halfHeight,
				headPosition = headPosition,
				headRadius = headRadius,
				headMinY = headMinY,
				headPart = headPart,
				allowHeadshot = true,
				model = model,
			})
		end
	end
	if eggSnap and eggSnap.state == "EggActive" and eggSnap.hp > 0 then
		local eggCombatId = "Horror:Egg:" .. eggSnap.eggId
		local model = ResolveEggModel(self, eggCombatId)
		local radius = 3.9
		local halfHeight = 6.05
		local pos = eggSnap.position
		local metricsSource = model or ModelTemplates.FindEffect("MonsterEgg")
		if metricsSource and metricsSource:IsA("Model") then
			local shell = metricsSource:FindFirstChild("ShellMesh") or metricsSource.PrimaryPart
			if shell and shell:IsA("BasePart") then
				radius = math.max(shell.Size.X, shell.Size.Z) * 0.5
				halfHeight = shell.Size.Y * 0.5 + 1.0
				if model then
					pos = shell.Position
				end
			end
		end
		table.insert(out, {
			id = eggCombatId,
			position = pos,
			radius = radius,
			halfHeight = halfHeight,
			allowHeadshot = false,
			model = model,
		})
	end
	return out
end

-- 叠加在本地步行动画之上，回望先于转肩，离镜时恢复绑定姿态。
local function PoseFogHunter(entry: MonsterRuntime, model: Model, t: number): ()
	local joints = entry.filmJoints
	if t < 1.3 or t >= 7.15 then
		if joints then
			for motor, original in joints do
				if motor.Parent then motor.C0 = original end
			end
			entry.filmJoints = nil
		end
		return
	end
	if not joints then
		local bindings: {[Motor6D]: CFrame} = {}
		for _, motor in model:GetDescendants() do
			if motor:IsA("Motor6D") then
				bindings[motor] = motor.C0
			end
		end
		entry.filmJoints = bindings
		joints = bindings
	end
	local function ramp(start: number, duration: number): number
		local x = math.clamp((t - start) / duration, 0, 1)
		return x * x * (3 - 2 * x)
	end
	local walk = ramp(1.3, 3)
	local listen = ramp(3.4, 1.1)
	local glance = ramp(4.95, 0.65)
	local turn = ramp(4.35, 2.45)
	local breath = math.sin(t * 3.1)
	local yaw = math.rad(106 - 35 * walk - 48 * turn)
	local root = model:GetPivot() * CFrame.new(4 * (1 - walk), 0, 0) * CFrame.Angles(0, yaw, 0)
	model:PivotTo(root)
	for motor, original in (joints :: {[Motor6D]: CFrame}) do
		if motor.Name == "Head" then
			motor.C0 = original * CFrame.Angles(-0.32 + 0.22 * listen + 0.04 * breath,
				-0.2 * listen - 0.65 * glance + 0.34 * turn, 0.31 * listen - 0.5 * glance + 0.05 * breath)
		elseif motor.Name == "Torso" then
			motor.C0 = original * CFrame.Angles(-0.08 - 0.08 * glance + 0.035 * breath, -0.1 * listen, 0.045 * math.sin(t * 2))
		elseif motor.Name == "LeftArm" or motor.Name == "RightArm" then
			local side = if motor.Name == "LeftArm" then 1 else -1
			motor.C0 = original * CFrame.Angles(side * (0.14 * breath + 0.32 * listen), 0, side * 0.12 * turn)
		end
	end
end

function MonsterClientView.Update(self: View, dt: number?): ()
	local now = os.clock()
	for id, playback in self.deaths do
		if not playback.update(now) then
			playback.destroy()
			self.deaths[id] = nil
		end
	end
	local serverNow = workspace:GetServerTimeNow()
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
		local summon = entry.view.summonRitual
		if entry.view.kind == "MonsterB" and entry.view.state == "Emerging" and summon then
			pivotCf = ResolveGroundRitualSummonPivot(self, entry, model, summon, serverNow)
		elseif entry.view.kind == "MonsterB" and entry.view.state == "Emerging" then
			if not entry.emergeStartedAt then
				entry.emergeStartedAt = now
				local list: { { part: BasePart, orig: number } } = {}
				for _, desc in model:GetDescendants() do
					if desc:IsA("BasePart")
						and desc.Name ~= "AttackTriggerRange"
						and desc.Name ~= "AttackHitRange"
						and desc.Transparency < 0.99
					then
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
		elseif entry.view.kind == "MonsterC" and entry.view.state == "Emerging" then
			if not entry.emergeStartedAt then
				entry.emergeStartedAt = now
				entry.emergeLanded = false
				entry.emergeBaseScale = model:GetScale()
			end
			local elapsed = now - (entry.emergeStartedAt :: number)
			local ceCfg = Config.Horror.CorpseEgg
			local chargeSec = ceCfg.MonsterCEmergeChargeSeconds or 0.25
			local leapSec = ceCfg.MonsterCEmergeLeapSeconds or 0.80
			local baseScale = entry.emergeBaseScale or model:GetScale()
			local swellDur = 0.65
			if elapsed < swellDur then
				local sFrac = math.clamp(elapsed / swellDur, 0, 1)
				local ease = 1 - (1 - sFrac) * (1 - sFrac)
				local scaleFactor = 0.5 + 0.5 * ease
				model:ScaleTo(baseScale * scaleFactor)
				RestoreLogicalPartSizes(model, entry)
			elseif math.abs(model:GetScale() - baseScale) > 0.005 then
				model:ScaleTo(baseScale)
				RestoreLogicalPartSizes(model, entry)
			end
			if elapsed < chargeSec then
				local tremor = 0.12
				pivotCf = entry.renderCFrame * CFrame.new(math.sin(now * 56) * tremor, 0, math.cos(now * 61) * tremor)
			elseif elapsed < chargeSec + leapSec then
				local u = math.clamp((elapsed - chargeSec) / math.max(0.05, leapSec), 0, 1)
				local pitchDeg = 14 - 32 * u
				pivotCf = entry.renderCFrame * CFrame.Angles(math.rad(pitchDeg), 0, 0)
			else
				if not entry.emergeLanded then
					entry.emergeLanded = true
					local emergeTemplate = ResolveMonsterTemplate(entry.modelName, entry.view.kind)
					Audio.PlayModelCue(emergeTemplate, "Roar", entry.renderCFrame.Position, nil, entry.lastSoundPicked)
					local vfxTpl = ModelTemplates.FindEffectInstance("WallRitualVfx")
					local okTerrain, terrain = pcall(function(): Instance?
						return workspace.Terrain
					end)
					if vfxTpl and okTerrain and terrain then
						local att = Instance.new("Attachment")
						att.Name = "MonsterCLandBurst"
						att.WorldPosition = Vector3.new(entry.renderCFrame.Position.X, 0.45, entry.renderCFrame.Position.Z)
						att.Parent = terrain
						local burst = vfxTpl:FindFirstChild("SummonBurst")
						if burst and burst:IsA("ParticleEmitter") then
							local c = burst:Clone()
							c.Color = ColorSequence.new(Color3.fromRGB(220, 85, 255), Color3.fromRGB(255, 70, 110))
							c.Parent = att
							c:Emit(20)
						end
						local pulseFx = vfxTpl:FindFirstChild("DangerPulse")
						if pulseFx and pulseFx:IsA("ParticleEmitter") then
							local c = pulseFx:Clone()
							c.Parent = att
							c:Emit(2)
						end
						Debris:AddItem(att, 1.4)
					end
				end
			end
		else
			if entry.emergeOrigTrans then
				for _, item in entry.emergeOrigTrans do
					if item.part.Parent then
						item.part.Transparency = item.orig
					end
				end
				entry.emergeOrigTrans = nil
			end
			if entry.emergeBaseScale then
				if math.abs(model:GetScale() - entry.emergeBaseScale) > 0.005 then
					model:ScaleTo(entry.emergeBaseScale)
					RestoreLogicalPartSizes(model, entry)
				end
				entry.emergeBaseScale = nil
			end
			entry.emergeStartedAt = nil
			entry.emergeRoarPlayed = nil
			entry.ritualHandoffNotified = nil
			entry.summonRoarPlayed = nil
			entry.emergeLanded = nil
		end
		model:PivotTo(pivotCf)
		if model:GetAttribute("UseLiveGrounding") == true then
			local liveMinY = math.huge
			local liveMaxY = -math.huge
			for _, desc in model:GetDescendants() do
				if desc:IsA("BasePart")
					and desc.Name ~= "RootPart"
					and desc.Name ~= "VfxInstance"
					and desc.Name ~= "AttackTriggerRange"
					and desc.Name ~= "AttackHitRange"
					and desc.Name ~= "HumanoidRootPart"
					and desc.Name ~= "Head"
					and desc.Transparency < 0.95
				then
					local pMinY, pMaxY = ComputePartObbMinMaxY(desc)
					if pMinY < liveMinY then
						liveMinY = pMinY
					end
					if pMaxY > liveMaxY then
						liveMaxY = pMaxY
					end
				end
			end
			if liveMinY < math.huge then
				local rootPart = model.PrimaryPart
				local rootHalfY = if rootPart and rootPart:IsA("BasePart") then rootPart.Size.Y * 0.5 else 0.1
				local desiredGroundY = entry.renderCFrame.Position.Y - rootHalfY
				local rawLift = desiredGroundY - liveMinY
				if entry.liveGroundLift == nil then
					entry.liveGroundLift = rawLift
				else
					local curLift = entry.liveGroundLift :: number
					if rawLift >= curLift then
						-- 向上防穿模瞬时响应：保证最低肢体绝不陷入地面之下
						entry.liveGroundLift = rawLift
					else
						-- 向下回落平滑阻尼：攻击抬爪等短时离地动作不瞬间拉低躯干
						local downRate = if entry.view.state == "Attack" or entry.view.state == "Emerging" then 6 else 18
						local alpha = 1 - math.exp(-downRate * safeDt)
						entry.liveGroundLift = curLift + (rawLift - curLift) * alpha
					end
				end
				local appliedLift = entry.liveGroundLift :: number
				model:PivotTo(pivotCf + Vector3.new(0, appliedLift, 0))
				local bar = self.bars[entry.view.monsterId]
				if bar and bar.billboard.Adornee and bar.billboard.Adornee:IsA("BasePart") then
					local shiftedMaxY = liveMaxY + appliedLift
					local adorneeY = bar.billboard.Adornee.Position.Y
					bar.billboard.StudsOffsetWorldSpace = Vector3.new(0, (shiftedMaxY - adorneeY) + 1.4, 0)
				end
			end
		else
			entry.liveGroundLift = nil
		end
		local position = entry.renderCFrame.Position
		local kind = entry.view.kind
		if kind == "MonsterA" then
			local startTime = workspace:GetAttribute("NightFilmStart")
			local playing = workspace:GetAttribute("NightFilmKind") == "Fog" and Players.LocalPlayer
				and Players.LocalPlayer:GetAttribute("NightFilmActive")
			local elapsed = if playing and typeof(startTime) == "number" then serverNow - startTime else -1
			PoseFogHunter(entry, model, elapsed)
			if elapsed >= 0 then
				local animator = ResolveAnimator(model)
				if animator then
					PlayLocomotionAnim(entry, model, animator, if elapsed < 4.1 then "Patrol" else "PatrolPause")
				end
			end
		end
		local modelTemplate = ResolveMonsterTemplate(entry.modelName, kind)
		entry.breathing = Audio.SyncModelLoop(entry.breathing, modelTemplate, "Breathing", position)
		local previous = entry.lastFootPosition
		entry.lastFootPosition = position
		if previous then
			local delta = position - previous
			local distance = Vector3.new(delta.X, 0, delta.Z).Magnitude
			local isMovingState = entry.view.state == "Patrol" or entry.view.state == "Approach"
				or entry.view.state == "Chase" or entry.view.state == "Search"
			local instSpeed = if distance < 12 and isMovingState then distance / math.max(safeDt, 1e-4) else 0
			local spdAlpha = 1 - math.exp(-10 * safeDt)
			entry.smoothedSpeed = entry.smoothedSpeed + (instSpeed - entry.smoothedSpeed) * spdAlpha
			if kind == "MonsterC" and (entry.locomotionAnim == "Walk" or entry.locomotionAnim == "Chase") then
				local activeTrack = entry.tracks[entry.locomotionAnim :: string]
				if activeTrack and activeTrack.IsPlaying then
					activeTrack:AdjustSpeed(ResolveLocomotionSpeed(entry, model, entry.locomotionAnim :: string))
				end
			end
			if distance < 12 and isMovingState then
				entry.stepDistance += distance
				local scaleRatio = ResolveModelScaleRatio(model)
				local stride = if kind == "MonsterB" then 3 * scaleRatio elseif kind == "MonsterC" then 3.4 * scaleRatio else 4.5 * scaleRatio
				local minStepInterval = if kind == "MonsterC" then math.clamp(0.16 * math.sqrt(scaleRatio), 0.14, 0.35) else 0.24
				if entry.stepDistance >= stride and now - entry.lastStepAt >= minStepInterval then
					entry.lastStepAt = now
					entry.stepDistance = 0
					Audio.PlayModelCue(modelTemplate, "Footstep", position, nil, entry.lastSoundPicked)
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

function MonsterClientView.GetTensionSources(self: View, refPos: Vector3?): (number?, boolean)
	local nearestMonsterADist: number? = nil
	local hasBasementMonster = false
	for id, entry in self.monsters do
		if self.resolved[id] or entry.view.hp <= 0 then
			continue
		end
		local kind = entry.view.kind
		if kind == "MonsterA" then
			if refPos then
				local d = (entry.renderCFrame.Position - refPos).Magnitude
				if nearestMonsterADist == nil or d < nearestMonsterADist then
					nearestMonsterADist = d
				end
			end
		elseif kind == "MonsterB" or kind == "MonsterC" then
			hasBasementMonster = true
		end
	end
	return nearestMonsterADist, hasBasementMonster
end

function MonsterClientView.GetAliveMonsterAnchor(self: View, kind: HorrorTypes.MonsterKind): Vector3?
	for id, entry in self.monsters do
		if not self.resolved[id] and entry.view.hp > 0 and entry.view.kind == kind then
			return entry.renderCFrame.Position
		end
	end
	return nil
end

function MonsterClientView.GetAliveMonsterHp(self: View, kind: HorrorTypes.MonsterKind): (number?, number?)
	for id, entry in self.monsters do
		if not self.resolved[id] and entry.view.state ~= "Despawned" and entry.view.hp > 0 and entry.view.kind == kind then
			return entry.view.hp, entry.view.maxHp
		end
	end
	return nil, nil
end

function MonsterClientView.ResetForRound(self: View): ()
	for _, handle in self.deathSounds do
		handle:Stop()
	end
	table.clear(self.deathSounds)
	for _, playback in self.deaths do
		playback.destroy()
	end
	table.clear(self.deaths)
	for _, entry in self.monsters do
		entry.breathing = Audio.SyncModelLoop(entry.breathing, nil, nil)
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
