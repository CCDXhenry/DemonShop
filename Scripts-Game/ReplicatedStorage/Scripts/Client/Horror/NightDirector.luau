-- 夜间事件共用镜头时间轴，镜头最终写入晚于角色、观战和画符相机。
--!strict
local Players = game:GetService("Players")
local Run = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local Prompts = game:GetService("ProximityPromptService")
local RS = game:GetService("ReplicatedStorage")
local Shared = RS.Scripts.Shared
local Sound = require(Shared.GameSoundTool)
local Models = require(Shared.ModelTemplates)
local Texts = require(Shared.GameTexts)
local Types = require(Shared.HorrorTypes)
local Text = require(script.Parent.Parent.ProcessingTextTool)
local Audio = require(script.Parent.HorrorAudio)
local Monsters = require(script.Parent.MonsterClientView)
local Egg = require(script.Parent.CorpseEggView)
local Ritual = require(script.Parent.WallRitualClient)
local me = Players.LocalPlayer
local V = Vector3.new
local name = "HorrorNightFilm"
local guideStepName = "HorrorNightGuide"
local SAFE_MIN_X = -820
local SAFE_MAX_X = 820
local SAFE_MIN_Y = -355
local SAFE_MAX_Y = 335
local SAFE_CORNER_R = 140
local PIN_SEPARATE_DIST = 96
local NEAR_VISIBLE_EPS = 0.015
local NEAR_FLOOR_MAX_DY = 12
local function anchor(id: string, fallback: Vector3): Vector3
	local d = workspace:FindFirstChild("NeonContractDistrict")
	local p = d and d:FindFirstChild(id, true)
	return if p and p:IsA("BasePart") then p.Position else fallback
end
local function ease(t: number): number
	local u = math.clamp(t, 0, 1)
	return u * u * (3 - 2 * u)
end
type SlashKey = { t: number, cf: CFrame }
type PropPartEntry = { part: BasePart, origTrans: number }

-- 实测 R15 WeaponSlash（rbxassetid://18297503195）中 Melee_WoodStick.Visual 相对 HRP 的关键帧轨迹
local SLASH_KEYS: { SlashKey } = {
	{ t = 0.1000, cf = CFrame.new(2.1832, 2.2744, 1.1832, -0.1370, -0.7520, -0.6448, 0.6910, 0.3938, -0.6061, 0.7097, -0.5286, 0.4657) },
	{ t = 0.1167, cf = CFrame.new(2.8977, 2.0360, -0.0319, 0.2828, -0.7529, -0.5943, 0.7777, 0.5426, -0.3174, 0.5614, -0.3724, 0.7390) },
	{ t = 0.1333, cf = CFrame.new(3.1056, 1.5124, -1.1835, 0.5705, -0.6733, -0.4702, 0.7515, 0.6590, -0.0317, 0.3312, -0.3353, 0.8820) },
	{ t = 0.1450, cf = CFrame.new(2.3448, 0.8982, -2.6903, 0.6760, -0.7285, 0.1113, 0.6796, 0.6746, 0.2880, -0.2849, -0.1191, 0.9511) },
	{ t = 0.1560, cf = CFrame.new(1.1293, 0.0437, -3.3964, 0.4398, -0.7113, 0.5484, 0.4414, 0.7029, 0.5578, -0.7822, -0.0033, 0.6230) },
	{ t = 0.1667, cf = CFrame.new(-0.0461, -0.8494, -3.2768, 0.0313, -0.7204, 0.6928, 0.1032, 0.6918, 0.7147, -0.9942, 0.0491, 0.0961) },
	{ t = 0.1750, cf = CFrame.new(-0.6656, -1.4205, -2.7843, -0.2325, -0.7299, 0.6428, -0.1045, 0.6759, 0.7296, -0.9670, 0.1024, -0.2334) },
	{ t = 0.1850, cf = CFrame.new(-1.2392, -1.8435, -1.8846, -0.5447, -0.6983, 0.4644, -0.3067, 0.6812, 0.6647, -0.7806, 0.2197, -0.5852) },
	{ t = 0.2000, cf = CFrame.new(-1.4629, -1.9166, -0.2861, -0.8492, -0.5278, 0.0123, -0.4611, 0.7528, 0.4699, -0.2573, 0.3934, -0.8826) },
	{ t = 0.2333, cf = CFrame.new(-1.5077, -1.8881, -0.1856, -0.8729, -0.4866, -0.0346, -0.4448, 0.7647, 0.4662, -0.2004, 0.4224, -0.8840) },
	{ t = 0.3333, cf = CFrame.new(-1.5426, -1.8661, -0.0365, -0.8928, -0.4406, -0.0939, -0.4337, 0.7842, 0.4437, -0.1219, 0.4368, -0.8913) },
}
-- 命中帧（t=0.1667）木棒铁箍/棒头打击点（Visual local X=+1.35）在虚拟 HRP 局部空间中的坐标
local SLASH_IMPACT_STRIKE = V(-0.0038, -0.7100, -4.6189)

local function sampleSlashCF(animT: number): CFrame
	local count = #SLASH_KEYS
	if animT <= SLASH_KEYS[1].t then
		return SLASH_KEYS[1].cf
	end
	if animT >= SLASH_KEYS[count].t then
		return SLASH_KEYS[count].cf
	end
	for i = 1, count - 1 do
		local a = SLASH_KEYS[i]
		local b = SLASH_KEYS[i + 1]
		if animT >= a.t and animT <= b.t then
			local alpha = (animT - a.t) / math.max(1e-6, b.t - a.t)
			return a.cf:Lerp(b.cf, alpha)
		end
	end
	return SLASH_KEYS[count].cf
end

local function swingProp(): (Model?, { PropPartEntry }, Trail?)
	local tool = Models.FindWeapon("Melee_WoodStick")
	local visual = tool and tool:FindFirstChild("Visual")
	if not visual or not visual:IsA("Model") then
		return nil, {}, nil
	end
	local copy = visual:Clone()
	local parts: { PropPartEntry } = {}
	for _, part in copy:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			if part.Transparency < 0.99 then
				table.insert(parts, { part = part, origTrans = part.Transparency })
				part.Transparency = 1
			end
		end
	end
	local trail: Trail? = nil
	local shaft = copy:FindFirstChild("ShaftUpper") or copy:FindFirstChildWhichIsA("BasePart", true)
	if shaft and shaft:IsA("BasePart") then
		local startLocal = V(-0.93, 0, 0)
		local endLocal = V(0.54, 0, 0)
		local handle = tool and tool:FindFirstChild("Handle")
		local origShaft = visual:FindFirstChild(shaft.Name)
		if handle and handle:IsA("BasePart") and origShaft and origShaft:IsA("BasePart") then
			local origStart = handle:FindFirstChild("TrailStart")
			local origEnd = handle:FindFirstChild("TrailEnd")
			if origStart and origStart:IsA("Attachment") and origEnd and origEnd:IsA("Attachment") then
				startLocal = origShaft.CFrame:PointToObjectSpace(origStart.WorldPosition)
				endLocal = origShaft.CFrame:PointToObjectSpace(origEnd.WorldPosition)
			end
		end
		local att0 = Instance.new("Attachment")
		att0.Name = "NightFilmTrailStart"
		att0.Position = startLocal
		att0.Parent = shaft
		local att1 = Instance.new("Attachment")
		att1.Name = "NightFilmTrailEnd"
		att1.Position = endLocal
		att1.Parent = shaft
		local findVfx = (Models :: any).FindMountedVfx
		local vfxTpl = if typeof(findVfx) == "function" then findVfx("Melee_WoodStick_SwingTrail") else nil
		local srcTrail = if vfxTpl then vfxTpl:FindFirstChildWhichIsA("Trail", true) else nil
		if srcTrail then
			local cloned = srcTrail:Clone()
			if cloned:IsA("Trail") then
				cloned.Attachment0 = att0
				cloned.Attachment1 = att1
				cloned.Enabled = false
				cloned.Parent = shaft
				trail = cloned
			else
				cloned:Destroy()
			end
		end
	end
	copy.Parent = workspace.CurrentCamera
	return copy, parts, trail
end

type PinSlotKey = "WallRitual" | "MonsterEgg"
type PinSlot = {
	key: PinSlotKey,
	color: Color3,
	root: Frame,
	scale: UIScale,
	outerArrow: ImageLabel,
	badge: Frame,
	stroke: UIStroke,
	eventIcon: ImageLabel,
	active: boolean,
	wasActive: boolean,
	wasEdge: boolean,
	nearHideDist: number,
	nearFadeDist: number,
	offscreenNearHideDist: number,
	offscreenNearFadeDist: number,
	baseBadgeTrans: number,
	baseIconTrans: number,
	nearVis: number,
	nearHidden: boolean,
	x: number,
	y: number,
	sepX: number,
	sepY: number,
	arrowAlpha: number,
	angleDeg: number,
	popScale: number,
}
type PinSpec = {
	key: PinSlotKey,
	attr: string,
	fallbackIcon: string,
	color: Color3,
	nearHideDist: number,
	nearFadeDist: number,
	offscreenNearHideDist: number,
	offscreenNearFadeDist: number,
}
local PIN_SPECS: { PinSpec } = {
	{
		key = "WallRitual",
		attr = "WallRitualIcon",
		fallbackIcon = "rbxassetid://101868192295474",
		color = Color3.fromRGB(245, 85, 115),
		nearHideDist = 32,
		nearFadeDist = 44,
		offscreenNearHideDist = 18,
		offscreenNearFadeDist = 24,
	},
	{
		key = "MonsterEgg",
		attr = "MonsterEggIcon",
		fallbackIcon = "rbxassetid://100224465851967",
		color = Color3.fromRGB(255, 95, 195),
		nearHideDist = 26,
		nearFadeDist = 38,
		offscreenNearHideDist = 14,
		offscreenNearFadeDist = 20,
	},
}

local Director = {}
Director.__index = Director
export type View = typeof(setmetatable(
	{} :: {
		gui: ScreenGui,
		canvas: ScreenGui,
		center: Frame,
		centerScale: UIScale?,
		film: Frame,
		guide: Frame,
		pinTemplate: Frame,
		pins: { PinSlot },
		caption: TextLabel,

		texts: Text.Controller,
		top: Vector3,
		bottom: Vector3,
		outside: Vector3,
		kind: string?,
		deadline: number,
		startTime: number,
		savedCF: CFrame,
		savedFocus: CFrame,
		savedFov: number,
		savedType: Enum.CameraType,
		savedEnabled: boolean,
		savedPrompts: boolean,
		savedChar: Model?,
		wasDead: boolean,
		dead: boolean,
		ended: boolean,
		inside: boolean,
		below: boolean,
		playerPos: Vector3?,
		prop: Model?,
		propParts: { PropPartEntry },
		propTrail: Trail?,
		propTrailActive: boolean,
		voice: Sound.SoundHandle?,
		line: Texts.TextId?,
		cues: { [string]: boolean },
		wall: Ritual.View?,
		monsters: Monsters.View?,
		eggs: Egg.View?,
		egg: Types.CorpseEggSnapshot?,
		cachedEggPart: BasePart?,
		hiddenParts: { [BasePart]: number },
		doorParts: { [BasePart]: number },
		eggDir: Vector3,
		fogBase: CFrame?,
		pulseClock: number,
		destroyed: boolean,
	},
	Director
))

local updateGuide: (self: View, dt: number) -> ()

local function createPinSlots(guide: Frame, template: Frame): { PinSlot }
	local ringAttr = guide:GetAttribute("GuideRingArrowIcon")
	local ringUri = if typeof(ringAttr) == "string" and ringAttr ~= ""
		then ringAttr
		else "rbxassetid://108492612819322"
	template.Visible = false
	local slots: { PinSlot } = {}
	for _, spec in PIN_SPECS do
		local root = template:Clone()
		root.Name = "Pin_" .. spec.key
		root.Visible = false
		local animScale = root:FindFirstChild("AnimScale") :: UIScale
		local outerArrow = root:FindFirstChild("OuterArrow") :: ImageLabel
		local badge = root:FindFirstChild("Badge") :: Frame
		local stroke = badge:FindFirstChild("RingStroke") :: UIStroke
		local eventIcon = badge:FindFirstChild("EventIcon") :: ImageLabel
		local iconAttr = guide:GetAttribute(spec.attr)
		eventIcon.Image = if typeof(iconAttr) == "string" and iconAttr ~= "" then iconAttr else spec.fallbackIcon
		eventIcon.Rotation = 0
		outerArrow.Image = ringUri
		outerArrow.ImageColor3 = spec.color
		outerArrow.ImageTransparency = 1
		outerArrow.Rotation = 0
		stroke.Color = spec.color
		root.Parent = guide
		table.insert(slots, {
			key = spec.key,
			color = spec.color,
			root = root,
			scale = animScale,
			outerArrow = outerArrow,
			badge = badge,
			stroke = stroke,
			eventIcon = eventIcon,
			active = false,
			wasActive = false,
			wasEdge = false,
			nearHideDist = spec.nearHideDist,
			nearFadeDist = spec.nearFadeDist,
			offscreenNearHideDist = spec.offscreenNearHideDist,
			offscreenNearFadeDist = spec.offscreenNearFadeDist,
			baseBadgeTrans = badge.BackgroundTransparency,
			baseIconTrans = eventIcon.ImageTransparency,
			nearVis = 1,
			nearHidden = false,
			x = 0,
			y = 0,
			sepX = 0,
			sepY = 0,
			arrowAlpha = 1,
			angleDeg = 0,
			popScale = 1,
		})
	end
	return slots
end

function Director.new(gui: ScreenGui): View
	local canvas = RS.UI:WaitForChild("NightFilm"):Clone() :: ScreenGui
	local center = canvas:FindFirstChild("CenterFrame") :: Frame
	local centerScale = center:FindFirstChildOfClass("UIScale")
	local film = center:FindFirstChild("Film") :: Frame
	local guide = center:FindFirstChild("Guide") :: Frame
	local pinTemplate = guide:FindFirstChild("PinTemplate") :: Frame
	local pins = createPinSlots(guide, pinTemplate)
	local self = setmetatable({
		gui = gui,
		canvas = canvas,
		center = center,
		centerScale = centerScale,
		film = film,
		guide = guide,
		pinTemplate = pinTemplate,
		pins = pins,
		caption = film:FindFirstChild("Subtitle") :: TextLabel,

		top = anchor("StairBridgeTop", V(-74.3, 20.3, -31.5)),
		bottom = anchor("StairBridgeBottom", V(-74, 0.4, 11.5)),
		outside = anchor("StairBridgeOutside", V(-74.3, 20.3, -45.5)),
		texts = Text.new(),
		hiddenParts = {},
		doorParts = {},
		propParts = {},
		propTrail = nil,
		propTrailActive = false,
		eggDir = V(0.45, 0, 0.89).Unit,
		cues = {},
		deadline = 0,
		startTime = 0,
		inside = false,
		below = false,
		playerPos = nil :: Vector3?,
		dead = false,
		ended = false,
		cachedEggPart = nil :: BasePart?,
		pulseClock = 0,
		destroyed = false,
	}, Director) :: any
	canvas.Parent = gui.Parent
	canvas.Enabled = true
	Run:BindToRenderStep(guideStepName, Enum.RenderPriority.Last.Value, function(dt: number)
		if self.destroyed then
			return
		end
		local ok, err = pcall(function(): boolean
			updateGuide(self, dt)
			return true
		end)
		if not ok then
			warn("[NightGuide]", err)
		end
	end)
	return self
end

local function say(self: View, id: Texts.TextId?, offset: number)
	if self.line == id then
		return
	end
	self.line = id
	if self.voice then
		self.voice:Stop()
		self.voice = nil
	end
	if id then
		self.texts:Bind(self.caption, { textId = id })
		if offset < 0.4 and Sound.GetSoundTemplate(id) then
			self.voice = Sound.PlayHandle(id, nil, nil, false)
		end
	else
		self.texts:Clear(self.caption)
	end
end

local function setDoorHidden(self: View, hidden: boolean)
	for part, original in self.doorParts do
		if part.Parent then
			part.LocalTransparencyModifier = if hidden then 1 else original
		end
	end
end

local function destroyProp(self: View)
	if self.prop then
		self.prop:Destroy()
		self.prop = nil
	end
	self.propTrail = nil
	self.propTrailActive = false
	table.clear(self.propParts)
end

local function release(self: View)
	if not self.kind then
		return
	end
	self.kind = nil
	if self.wall then
		if self.wall.ClearDemoEffects then
			self.wall:ClearDemoEffects()
		else
			self.wall.demoPoint = nil
			self.wall.demoErase = 0
			self.wall.demoVisualProgress = nil
			self.wall.demoFlatRift = false
			self.wall.demoOcclude = false
			table.clear(self.wall.demoCells)
		end
	end
	Run:UnbindFromRenderStep(name)
	CAS:UnbindAction(name)
	self.film.Visible = false
	self.gui.Enabled = self.savedEnabled
	Prompts.Enabled = self.savedPrompts
	me:SetAttribute("NightFilmActive", nil)
	if me:GetAttribute("OpeningActive") ~= true then
		me:SetAttribute("CutsceneActive", false)
	end
	local cam = workspace.CurrentCamera
	if cam then
		cam.FieldOfView = self.savedFov
		if self.wasDead == self.dead and self.savedChar == me.Character then
			cam.CameraType = self.savedType
			cam.CFrame = self.savedCF
			cam.Focus = self.savedFocus
		elseif not self.dead then
			cam.CameraType = Enum.CameraType.Custom
			local char = me.Character
			if char then
				cam.CameraSubject = char:FindFirstChildOfClass("Humanoid")
			end
		end
	end
	destroyProp(self)
	say(self, nil, 0)
	setDoorHidden(self, false)
	table.clear(self.doorParts)
	for part, original in self.hiddenParts do
		if part.Parent then
			part.LocalTransparencyModifier = original
		end
	end
	table.clear(self.hiddenParts)
	self.fogBase = nil
	table.clear(self.cues)
end

local function once(self: View, key: string, elapsed: number): boolean
	if elapsed < 0 or self.cues[key] then
		return false
	end
	self.cues[key] = true
	return elapsed < 0.35
end

local function fog(self: View, t: number): (CFrame, number)
	local door = self.top:Lerp(self.outside, 0.5) + V(0, 3, 0)
	local outward = (self.outside - self.top).Unit
	if t < 1.5 then
		setDoorHidden(self, true)
		local push = ease(t / 1.5)
		return CFrame.lookAt(door - outward * (6 - 2 * push) + V(0, 1, 0), door + outward * 5), 70 - 9 * push
	end
	if t >= 7.1 then
		local u = ease((t - 7.1) / 2.6)
		if self.below then
			-- 已在地下安全区：恢复一楼自动门可见，从地下楼梯口向上回望封闭阶梯。
			setDoorHidden(self, false)
			local eye = self.bottom - outward * (6.5 + 4 * u) + V(0, 4.2 + 0.6 * u, 0)
			local target = self.top:Lerp(self.bottom, 0.15) + V(0, 4.2, 0)
			return CFrame.lookAt(eye, target), 62 + 4 * u
		end
		-- 尚在地下安全区外：保持门扇隐藏，从门外穿门压低避开地下室楼板横梁，直指地下安全区。
		setDoorHidden(self, true)
		local p0 = self.outside + V(0, 3.8, 0)
		local p1 = self.top + V(0, 3.6, 0)
		local p2 = self.top:Lerp(self.bottom, 0.62) + V(0, 3.4, 0)
		local eye = p0:Lerp(p1, u):Lerp(p1:Lerp(p2, u), u)
		local target = (self.top + V(0, 1.5, 0)):Lerp(self.bottom + V(0, 3.2, 0), ease((t - 7.1) / 2.2))
		return CFrame.lookAt(eye, target), 66 - 6 * u
	end
	setDoorHidden(self, true)
	local model: Model? = nil
	if self.monsters then
		for _, entry in self.monsters.monsters do
			if entry.view.kind == "MonsterA" and entry.model then
				model = entry.model
				self.fogBase = self.fogBase or entry.renderCFrame
				break
			end
		end
	end
	local base = self.fogBase or CFrame.new(self.outside + outward * 10)
	local template = Models.FindCharacter("MonsterA_Fog")
	if once(self, "step", t - 1.5) or once(self, "step2", t - 3.05) then
		Audio.PlayModelCue(template, "Footstep", nil, nil, nil)
	end
	if once(self, "roar", t - 5.65) then
		Audio.PlayModelCue(template, "Roar", nil, nil, nil)
	end
	local head = model and model:FindFirstChild("head")
	local face = if head and head:IsA("BasePart") then head.Position else base.Position + V(0, 3, 0)
	-- 适度抬高机位并加大侧向偏角，避开商铺屋檐与人行道亮柱。
	local floor = V(base.X, self.outside.Y, base.Z)
	local h = math.max(6, face.Y - floor.Y)
	local rise = ease((t - 1.5) / 3.35)
	local close = ease((t - 3.9) / 2.7)
	local drift = ease((t - 1.5) / 5.6)
	local eye = floor
		+ base.LookVector * (12.5 - 4.8 * drift)
		+ base.RightVector * (7 - 8.5 * drift)
		+ V(0, 3.8 + rise * 1.8 + close * 1.8, 0)
	local focus = floor + V(0, 4.2 + rise * 1.8 + close * (h - 7.4), 0)
	return CFrame.lookAt(eye, focus:Lerp(face - V(0, 1.35, 0), close * 0.65)), 62 - 9 * close
end

local function seal(self: View, t: number): (CFrame, number)
	local stairStart = self.top:Lerp(self.bottom, 0.68) + V(0, 3.6, 0)
	local landing = self.bottom + V(0, 3.8, 0)
	local dir = (self.bottom - self.top).Unit
	local wall = self.wall
	local part = wall and wall.wallSurface
	if not part or not wall then
		local fast = ease(t / 1.8)
		local fallbackEye = stairStart:Lerp(landing, fast)
		return CFrame.lookAt(fallbackEye, fallbackEye + dir * 9), 66
	end
	local cf = part.CFrame
	local baseProg = math.clamp(wall.progress or 0.3, 0.15, 0.9)
	local retreatProg = math.max(0.12, baseProg * 0.42)
	local flat = V(cf.X - landing.X, 0, cf.Z - landing.Z)
	local approachDir = if flat.Magnitude > 1 then flat.Unit else V(0, 0, 1)
	local side = approachDir:Cross(V(0, 1, 0))
	if side.Magnitude > 0.01 then
		side = side.Unit
	else
		side = V(1, 0, 0)
	end
	local lowStart = cf.Position - approachDir * 16.5 + V(0, 4.6, 0)
	local lowPeak = cf.Position - approachDir * 11.2 + V(0, 5.4, 0)
	local span = math.min(part.Size.X, part.Size.Y)
	local dist = math.min(15.8, span * 1.3)
	local dest = cf.Position + cf.LookVector * dist
	local cam = workspace.CurrentCamera
	local viewport = if cam then cam.ViewportSize else Vector2.new(1920, 1080)
	local widthFactor = math.max(1, viewport.Y / math.max(1, viewport.X))
	local fit = math.clamp(math.deg(2 * math.atan(span * 0.62 * widthFactor / dist)), 56, 100)
	local lowStartPose = CFrame.lookAt(lowStart, cf.Position + V(0, 1.2, 0))
	local lowPeakPose = CFrame.lookAt(lowPeak, cf.Position + V(0, 2.8, 0))
	local topPose = CFrame.lookAt(dest, cf.Position, cf.UpVector)

	local pose: CFrame
	local fov: number
	if t < 1.8 then
		-- 极速从楼梯下段滑入地下大厅，压低高度避开吊灯火焰。
		local u = ease(t / 1.8)
		local pos = stairStart:Lerp(landing, u):Lerp(landing:Lerp(lowStart, u), u)
		local stairLook = CFrame.lookAt(stairStart, stairStart + dir * 9)
		pose = CFrame.new(pos) * stairLook.Rotation:Lerp(lowStartPose.Rotation, ease(t / 1.65))
		fov = 66 - 2 * u
		wall.demoVisualProgress = baseProg + (0.5 - baseProg) * u
		wall.demoFlatRift = false
		wall.demoOcclude = false
		wall.demoPoint = nil
	elseif t < 5 then
		-- 低斜角弧线推进，突出深渊触须与爬出的怪物轮廓。
		local pushU = ease((t - 1.8) / 3.2)
		local arc = math.sin(pushU * math.pi) * 2.2
		local pos = lowStart:Lerp(lowPeak, pushU) + side * arc
		pose = CFrame.lookAt(pos, cf.Position + V(0, 1.2 + 1.6 * pushU, 0))
		fov = 64 - 10 * pushU
		local growU = ease((t - 1.8) / 2.6)
		wall.demoVisualProgress = 0.5 + 0.16 * growU
		wall.demoFlatRift = false
		wall.demoOcclude = false
		wall.demoPoint = nil
		if once(self, "sealGrowl", t - 2.25) and wall.TriggerDemoVocal then
			wall:TriggerDemoVocal(false)
		end
	elseif t < 6 then
		-- 平滑抬升至完整俯视教学机位，并轻微压低触须防止遮挡符文。
		local u = ease((t - 5) / 1)
		local pos = lowPeak:Lerp(dest, u)
		pose = CFrame.new(pos) * lowPeakPose.Rotation:Lerp(topPose.Rotation, u)
		fov = 54 + (fit - 54) * u
		wall.demoVisualProgress = 0.66
		wall.demoFlatRift = t >= 5.3
		wall.demoOcclude = true
		wall.demoPoint = nil
	else
		-- 画笔弧线大扫擦与退缩余韵。
		local drift = ease((t - 8.6) / 1.4)
		pose = CFrame.new(dest + cf.LookVector * (drift * 0.8)) * topPose.Rotation
		fov = fit
		wall.demoFlatRift = t < 9.2
		wall.demoOcclude = true
		if t < 8.6 then
			local v = ease((t - 6.15) / 2.4)
			if t >= 6.15 then
				wall.demoPoint = wall:DemoStroke(v)
				if once(self, "erase", t - 6.2) or once(self, "erase2", t - 7.35) then
					Audio.Play("RitualErase", nil)
				end
				if once(self, "sealResist", t - 6.75) and wall.TriggerDemoVocal then
					wall:TriggerDemoVocal(true)
				end
			else
				wall.demoPoint = nil
			end
			wall.demoVisualProgress = 0.66 + (retreatProg - 0.66) * v
		else
			wall.demoPoint = nil
			if t < 9.2 then
				wall.demoVisualProgress = retreatProg
			else
				local r = ease((t - 9.2) / 0.8)
				wall.demoVisualProgress = retreatProg + (baseProg - retreatProg) * r
			end
		end
	end
	return pose, fov
end

local function resolveEggDir(floor: Vector3, snapModelPos: Vector3): Vector3
	local candidates = {
		V(0.45, 0, 0.89).Unit,
		V(-0.45, 0, 0.89).Unit,
		V(0.89, 0, 0.45).Unit,
		V(-0.89, 0, -0.45).Unit,
		V(0, 0, -1),
	}
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local excluded: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(excluded, player.Character)
		end
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if runtime then
		table.insert(excluded, runtime)
	end
	rp.FilterDescendantsInstances = excluded
	local origin = floor + V(0, 5.2, 0)
	for _, dir in candidates do
		local hit = workspace:Raycast(origin, dir * 18, rp)
		if not hit or (hit.Position - origin).Magnitude >= 17 then
			return dir
		end
	end
	local _ = snapModelPos
	return candidates[1]
end

local function eggShot(self: View, t: number): (CFrame, number)
	local snap = self.egg
	local p = if snap then snap.position else self.bottom
	-- 统一锁定地面基准高度，消除结茧期与成蛋期坐标切换导致的垂直跳变。
	local floor = V(p.X, 0.4, p.Z)
	local dir = self.eggDir
	local side = dir:Cross(V(0, 1, 0))
	if side.Magnitude > 0.01 then
		side = side.Unit
	else
		side = V(1, 0, 0)
	end
	local dist: number
	local eyeY: number
	local focusY: number
	local sideOff: number
	local fov: number
	if t < 2.8 then
		local u = ease(t / 2.7)
		dist = 15.6 - 1.4 * u
		eyeY = 4.8 + 0.6 * u
		focusY = 4.5 + 0.1 * u
		sideOff = 2.4 * (1 - u)
		fov = 58 - 4 * u
	elseif t < 5.3 then
		local u = ease((t - 2.8) / 2.5)
		local beat = math.exp(-9 * ((t - 2.8) % 0.8))
		if once(self, "beat", t - 2.82) then
			Audio.Play("EggHeartbeat", nil)
		end
		dist = 14.2 - 0.18 * beat
		eyeY = 5.4 + 0.2 * math.sin(u * math.pi)
		focusY = 4.6
		sideOff = 0.9 * math.sin(u * math.pi)
		fov = 54 - 1.2 * beat
	elseif t < 8.1 then
		local pullBack = ease((t - 5.3) / 0.8)
		dist = 14.2 + 3.4 * pullBack
		eyeY = 5.4 + 0.4 * pullBack
		focusY = 4.6
		sideOff = 0
		fov = 54 + 2 * pullBack
	else
		local pull = ease((t - 8.1) / 1.6)
		dist = 17.6 + 0.6 * pull
		eyeY = 5.8 + 0.8 * pull
		focusY = 4.6
		sideOff = 0
		fov = 56 + 4 * pull
	end
	local focus = floor + V(0, focusY, 0)
	local eye = floor + dir * dist + side * sideOff + V(0, eyeY, 0)
	local cf = CFrame.lookAt(eye, focus)
	if t >= 6.32 and t < 7.66 then
		if not self.prop then
			local created, parts, trail = swingProp()
			self.prop = created
			self.propParts = parts
			self.propTrail = trail
			self.propTrailActive = false
		end
		local flatToCam = V(eye.X - focus.X, 0, eye.Z - focus.Z)
		local toCam = if flatToCam.Magnitude > 0.01 then flatToCam.Unit else dir
		local flatRight = V(cf.RightVector.X, 0, cf.RightVector.Z)
		local camRight = if flatRight.Magnitude > 0.01 then flatRight.Unit else side
		local shellNormal = (toCam * math.cos(math.rad(20)) + camRight * math.sin(math.rad(20))).Unit
		local shellHit = floor + V(0, 4.2, 0) + shellNormal * 3.75
		local hitterFromEgg = (toCam * math.cos(math.rad(35)) + camRight * math.sin(math.rad(35))).Unit
		local hitterRot = CFrame.lookAt(Vector3.zero, -hitterFromEgg, Vector3.yAxis)
		local hitterOrigin = CFrame.new(shellHit - hitterRot:VectorToWorldSpace(SLASH_IMPACT_STRIKE)) * hitterRot

		local localCF: CFrame
		local alpha = 1
		local trailOn = false
		if t < 6.48 then
			local u = ease((t - 6.32) / 0.16)
			alpha = u
			localCF = sampleSlashCF(0.1000)
				* CFrame.new(0, -0.55 * (1 - u), 0.35 * (1 - u))
				* CFrame.Angles(0, 0, math.rad(-14 * (1 - u)))
		elseif t < 6.85 then
			local u = ease((t - 6.48) / 0.37)
			localCF = sampleSlashCF(0.1000)
				* CFrame.new(-0.12 * u, 0.14 * u, 0.16 * u)
				* CFrame.Angles(0, 0, math.rad(6 * u))
		elseif t < 6.97 then
			if once(self, "swing", t - 6.85) then
				Audio.Play("AttackSwing", nil)
			end
			local u = math.clamp((t - 6.85) / 0.12, 0, 1)
			local s = u ^ 1.45
			localCF = sampleSlashCF(0.1000 + (0.1667 - 0.1000) * s)
			trailOn = true
		elseif t < 7.02 then
			local jitter = math.sin((t - 6.97) * 260) * 0.05
			localCF = sampleSlashCF(0.1667) * CFrame.new(jitter, 0, 0)
			trailOn = true
		elseif t < 7.36 then
			local u = math.clamp((t - 7.02) / 0.34, 0, 1)
			local s = 1 - (1 - u) * (1 - u)
			localCF = sampleSlashCF(0.1667 + (0.3333 - 0.1667) * s)
			trailOn = t < 7.18
		else
			local u = ease((t - 7.36) / 0.30)
			alpha = 1 - u
			localCF = sampleSlashCF(0.3333) * CFrame.new(0, -0.25 * u, 0)
		end

		if self.propTrail then
			if trailOn and not self.propTrailActive then
				self.propTrail:Clear()
				self.propTrail.Enabled = true
				self.propTrailActive = true
			elseif not trailOn and self.propTrailActive then
				self.propTrail.Enabled = false
				self.propTrailActive = false
			end
		end
		if self.prop then
			self.prop:PivotTo(hitterOrigin * localCF)
			for _, entry in self.propParts do
				entry.part.Transparency = 1 - (1 - entry.origTrans) * alpha
			end
		end
		if once(self, "hit", t - 6.97) and snap and snap.state == "EggActive" and self.eggs then
			self.eggs:OnEggHit(snap.hp, snap.maxHp, shellHit, hitterOrigin.Position)
		end
	elseif self.prop then
		destroyProp(self)
	end
	return cf, fov
end

local function draw(self: View)
	local cam = workspace.CurrentCamera
	local now = workspace:GetServerTimeNow()
	local t = math.max(0, now - self.startTime)
	local remaining = self.deadline - now
	if not cam or remaining <= 0 or not self.kind then
		release(self)
		return
	end
	local pose: CFrame
	local fov: number
	if self.kind == "Fog" then
		pose, fov = fog(self, t)
		if t >= 7.1 then
			say(self, if self.inside then "NightStay" else "NightInside", t - 7.1)
		elseif t >= 1.05 and t < 4.15 then
			say(self, "NightFog", t - 1.05)
		else
			say(self, nil, 0)
		end
	elseif self.kind == "Seal" then
		pose, fov = seal(self, t)
		if t >= 6.05 then
			say(self, "NightWipe", t - 6.05)
		elseif t >= 1.6 and t < 5.35 then
			say(self, "NightSeal", t - 1.6)
		else
			say(self, nil, 0)
		end
	else
		pose, fov = eggShot(self, t)
		if t >= 5.6 then
			say(self, "NightSmash", t - 5.6)
		elseif t >= 2.35 and t < 4.6 then
			say(self, "NightAlive", t - 2.35)
		else
			say(self, nil, 0)
		end
	end
	local fade = math.min(ease(t / 0.28), ease(remaining / 0.36))
	self.film.BackgroundTransparency = math.min(ease(t / 0.22), ease(remaining / 0.24))
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = self.savedFov + (fov - self.savedFov) * fade
	-- 脚步落地、低吼、法阵怪物吼叫与蛋壳受击给短促的小幅震动。
	local hit = if self.kind == "Fog"
		then (if t < 3.05 then 1.5 elseif t < 5.65 then 3.05 else 5.65)
		elseif self.kind == "Seal" then (if t < 6.75 then 2.25 else 6.75)
		elseif self.kind == "Egg" then 6.97
		else 0.28
	local age = t - hit
	local amp = if self.kind == "Seal" then 0.14 elseif self.kind == "Egg" then 0.18 else 0.115
	local kick = if age >= 0 and age < 0.3 then math.sin(age * 54) * math.exp(-12 * age) else 0
	cam.CFrame = pose * CFrame.new(0, amp * kick, 0)
	cam.Focus = pose * CFrame.new(0, 0, -8)
end

local function begin(self: View, cam: Camera, kind: string, startTime: number, deadline: number)
	-- 正门平时由角色靠近触发，镜头在门内或穿门时临时隐藏本机门扇，回望地下楼梯时按段恢复可见。
	if kind == "Fog" then
		local district = workspace:FindFirstChild("NeonContractDistrict")
		local house = district and district:FindFirstChild("StairEntranceHouse")
		local leaf = house and house:FindFirstChild("AutoDoor")
		if leaf then
			for _, part in leaf:GetDescendants() do
				if part:IsA("BasePart") then
					self.doorParts[part] = part.LocalTransparencyModifier
					part.LocalTransparencyModifier = 1
				end
			end
		end
	end
	-- 出生点正处于楼梯至阵面的取景路径，只在本机隐藏沿线角色。
	if kind == "Seal" then
		local surface = self.wall and self.wall.wallSurface
		if surface then
			local path = surface.Position - self.bottom
			for _, player in Players:GetPlayers() do
				local character = player.Character
				if character then
					local delta = character:GetPivot().Position - self.bottom
					local fraction = math.clamp(delta:Dot(path) / math.max(1, path:Dot(path)), 0, 1)
					if (delta - path * fraction).Magnitude < 10 then
						for _, part in character:GetDescendants() do
							if part:IsA("BasePart") then
								self.hiddenParts[part] = part.LocalTransparencyModifier
								part.LocalTransparencyModifier = 1
							end
						end
					end
				end
			end
		end
	end
	-- 怪物蛋取景范围较大，临时隐藏附近角色避免站桩入镜，并选择无遮挡水平机位方向。
	if kind == "Egg" then
		local eggPos = if self.egg then self.egg.position else self.bottom
		local floor = V(eggPos.X, 0.4, eggPos.Z)
		self.eggDir = resolveEggDir(floor, eggPos)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if character and (character:GetPivot().Position - eggPos).Magnitude < 24 then
				for _, part in character:GetDescendants() do
					if part:IsA("BasePart") then
						self.hiddenParts[part] = part.LocalTransparencyModifier
						part.LocalTransparencyModifier = 1
					end
				end
			end
		end
	end
	self.kind = kind
	self.deadline = deadline
	self.startTime = startTime
	self.savedCF = cam.CFrame
	self.savedFocus = cam.Focus
	self.savedType = cam.CameraType
	self.savedFov = cam.FieldOfView
	self.savedChar = me.Character
	self.wasDead = self.dead
	self.savedEnabled = self.gui.Enabled
	self.savedPrompts = Prompts.Enabled
	self.gui.Enabled = false
	self.guide.Visible = false
	self.film.Visible = true
	Prompts.Enabled = false
	me:SetAttribute("NightFilmActive", true)
	me:SetAttribute("CutsceneActive", true)
	CAS:BindActionAtPriority(
		name,
		function()
			return Enum.ContextActionResult.Sink
		end,
		false,
		5000,
		Enum.PlayerActions.CharacterForward,
		Enum.PlayerActions.CharacterBackward,
		Enum.PlayerActions.CharacterLeft,
		Enum.PlayerActions.CharacterRight,
		Enum.PlayerActions.CharacterJump,
		Enum.UserInputType.MouseButton1,
		Enum.UserInputType.Touch,
		Enum.KeyCode.Thumbstick1,
		Enum.KeyCode.ButtonR2,
		Enum.KeyCode.E
	)
	Run:BindToRenderStep(name, Enum.RenderPriority.Last.Value + 1, function()
		local ok, err = pcall(function(): boolean
			draw(self)
			return true
		end)
		if not ok then
			release(self)
			warn("[NightFilm]", err)
		end
	end)
end

local function resetGuideSlots(self: View)
	self.guide.Visible = false
	for _, slot in self.pins do
		slot.active = false
		slot.wasActive = false
		slot.wasEdge = false
		slot.nearVis = 1
		slot.nearHidden = false
		slot.sepX = 0
		slot.sepY = 0
		slot.badge.BackgroundTransparency = slot.baseBadgeTrans
		slot.eventIcon.ImageTransparency = slot.baseIconTrans
		slot.outerArrow.ImageTransparency = 1
		slot.root.Visible = false
	end
end

-- 将屏幕偏移夹取到圆角安全矩形边界，四角沿射线平滑走圆弧。
local function projectToRoundedSafeBox(rawX: number, rawY: number, behind: boolean): (number, number, boolean, number, number)
	local dx = if behind then -rawX else rawX
	local dy = if behind then -rawY else rawY
	if behind and math.abs(dx) + math.abs(dy) < 1 then
		dy = 1
	end
	local cx = (SAFE_MIN_X + SAFE_MAX_X) * 0.5
	local cy = (SAFE_MIN_Y + SAFE_MAX_Y) * 0.5
	local halfW = (SAFE_MAX_X - SAFE_MIN_X) * 0.5
	local halfH = (SAFE_MAX_Y - SAFE_MIN_Y) * 0.5
	local innerW = halfW - SAFE_CORNER_R
	local innerH = halfH - SAFE_CORNER_R
	local lx = dx - cx
	local ly = dy - cy
	local ox = math.max(0, math.abs(lx) - innerW)
	local oy = math.max(0, math.abs(ly) - innerH)
	local insideBox = not behind and math.abs(lx) <= halfW and math.abs(ly) <= halfH and (ox * ox + oy * oy <= SAFE_CORNER_R * SAFE_CORNER_R)
	if insideBox then
		return dx, dy, false, 0, -1
	end
	local len = math.sqrt(lx * lx + ly * ly)
	if len < 0.001 then
		return cx, SAFE_MAX_Y, true, 0, 1
	end
	local ux = lx / len
	local uy = ly / len
	-- 二分求射线与圆角矩形边界精确交点（6 次足够亚像素精度，零分支畸变）。
	local lo = 0
	local hi = halfW + halfH
	for _ = 1, 10 do
		local mid = (lo + hi) * 0.5
		local px = ux * mid
		local py = uy * mid
		local mx = math.max(0, math.abs(px) - innerW)
		local my = math.max(0, math.abs(py) - innerH)
		if math.abs(px) <= halfW and math.abs(py) <= halfH and (mx * mx + my * my <= SAFE_CORNER_R * SAFE_CORNER_R) then
			lo = mid
		else
			hi = mid
		end
	end
	local clX = cx + ux * lo
	local clY = cy + uy * lo
	-- 避开移动端左下/右下触控操作区。
	if clY > 165 and math.abs(clX) > 520 then
		clY = 165
	end
	return clX, clY, true, ux, uy
end

local function resolveEggAnchor(self: View, snap: Types.CorpseEggSnapshot?): Vector3?
	if not snap or snap.state ~= "EggActive" then
		self.cachedEggPart = nil
		return nil
	end
	local cached = self.cachedEggPart
	if cached and cached.Parent then
		return cached.Position + V(0, 1.8, 0)
	end
	self.cachedEggPart = nil
	local runtime = workspace:FindFirstChild("GameRuntime")
	if runtime then
		for _, child in runtime:GetChildren() do
			if child:IsA("Model") and string.sub(child.Name, 1, 11) == "MonsterEgg_" then
				local shell = child:FindFirstChild("ShellMesh")
				if shell and shell:IsA("BasePart") then
					self.cachedEggPart = shell
					return shell.Position + V(0, 1.8, 0)
				end
			end
		end
	end
	return snap.position + V(0, 1.8, 0)
end

local function resolveTargetPos(self: View, key: PinSlotKey): Vector3?
	if key == "WallRitual" then
		local wall = self.wall
		local surf = wall and wall.wallSurface
		if wall and wall.ritualId and not wall.outcome and surf then
			return surf.Position + V(0, 2.8, 0)
		end
		return nil
	end
	return resolveEggAnchor(self, self.egg)
end

local function resolveObserverPos(self: View): Vector3?
	local char = me.Character
	if char then
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		return char:GetPivot().Position
	end
	return self.playerPos
end

local function shortestAngleDelta(fromDeg: number, toDeg: number): number
	return ((toDeg - fromDeg + 180) % 360) - 180
end

updateGuide = function(self: View, dt: number)
	local cam = workspace.CurrentCamera
	if not cam then
		resetGuideSlots(self)
		return
	end
	local viewport = cam.ViewportSize
	local scale = math.max(0.01, math.min(viewport.X / 1920, viewport.Y / 1080))
	if self.centerScale then
		self.centerScale.Scale = scale
	end
	local wallLocked = self.wall ~= nil and self.wall.locked == true
	if self.kind ~= nil or self.ended or self.dead or me:GetAttribute("CutsceneActive") == true or wallLocked then
		resetGuideSlots(self)
		return
	end
	local safeDt = math.clamp(dt, 0, 0.1)
	self.pulseClock += safeDt
	local posAlpha = 1 - math.exp(-safeDt * 24)
	local sepAlpha = 1 - math.exp(-safeDt * 14)
	local arrowFadeAlpha = 1 - math.exp(-safeDt * 18)
	local rotAlpha = 1 - math.exp(-safeDt * 26)
	local popAlpha = 1 - math.exp(-safeDt * 18)
	local nearVisAlpha = 1 - math.exp(-safeDt * 18)
	local obsPos = resolveObserverPos(self)
	local halfVpX = viewport.X * 0.5
	local halfVpY = viewport.Y * 0.5
	local anyVisible = false

	for _, slot in self.pins do
		local worldPos = resolveTargetPos(self, slot.key)
		if not worldPos then
			slot.active = false
			slot.wasActive = false
			slot.wasEdge = false
			slot.nearVis = 1
			slot.nearHidden = false
			slot.sepX = 0
			slot.sepY = 0
			slot.badge.BackgroundTransparency = slot.baseBadgeTrans
			slot.eventIcon.ImageTransparency = slot.baseIconTrans
			slot.outerArrow.ImageTransparency = 1
			slot.root.Visible = false
			continue
		end
		-- 先做屏幕投影判定是否屏内/屏外，再按视野分层计算地下室同楼层平滑渐隐阈值。
		local pt = cam:WorldToViewportPoint(worldPos)
		local rawX = (pt.X - halfVpX) / scale
		local rawY = (pt.Y - halfVpY) / scale
		local clX, clY, edge, dirX, dirY = projectToRoundedSafeBox(rawX, rawY, pt.Z <= 0)
		local hideDist = if edge then slot.offscreenNearHideDist else slot.nearHideDist
		local fadeDist = if edge then slot.offscreenNearFadeDist else slot.nearFadeDist
		local targetNearVis = 1
		if self.below and obsPos ~= nil and math.abs(obsPos.Y - worldPos.Y) <= NEAR_FLOOR_MAX_DY then
			local ddx = obsPos.X - worldPos.X
			local ddz = obsPos.Z - worldPos.Z
			local horizDist = math.sqrt(ddx * ddx + ddz * ddz)
			targetNearVis = ease((horizDist - hideDist) / math.max(0.01, fadeDist - hideDist))
		end
		if not slot.wasActive then
			slot.nearVis = targetNearVis
		else
			slot.nearVis += (targetNearVis - slot.nearVis) * nearVisAlpha
		end
		if slot.nearVis <= NEAR_VISIBLE_EPS and targetNearVis <= NEAR_VISIBLE_EPS then
			slot.nearVis = 0
			slot.active = false
			slot.wasActive = true
			slot.nearHidden = true
			slot.wasEdge = false
			slot.sepX = 0
			slot.sepY = 0
			slot.root.Visible = false
			continue
		end
		anyVisible = true
		slot.active = true
		if not slot.wasActive or slot.nearHidden then
			slot.x = clX
			slot.y = clY
			slot.sepX = 0
			slot.sepY = 0
			slot.popScale = if slot.nearHidden then 1 else 0.72
			slot.arrowAlpha = if edge then 0.04 else 1
			if edge then
				slot.angleDeg = math.deg(math.atan2(dirY, dirX)) + 90
			end
			slot.wasActive = true
			slot.nearHidden = false
		elseif not edge and not slot.wasEdge then
			-- 在屏内 1:1 零延迟紧锁真实世界位置。
			slot.x = clX
			slot.y = clY
		else
			-- 离屏贴边与切屏瞬间平滑过渡，防止角点跃迁跳闪。
			slot.x += (clX - slot.x) * posAlpha
			slot.y += (clY - slot.y) * posAlpha
		end
		slot.wasEdge = edge
		slot.popScale += (1 - slot.popScale) * popAlpha

		local vis = math.clamp(slot.nearVis, 0, 1)
		local nearScale = 0.78 + 0.22 * vis
		local targetArrowAlpha = if edge then 0.04 else 1
		slot.arrowAlpha += (targetArrowAlpha - slot.arrowAlpha) * arrowFadeAlpha
		slot.badge.BackgroundTransparency = 1 - (1 - slot.baseBadgeTrans) * vis
		slot.eventIcon.ImageTransparency = 1 - (1 - slot.baseIconTrans) * vis
		slot.outerArrow.ImageTransparency = 1 - (1 - slot.arrowAlpha) * vis
		local baseStroke: number
		if edge then
			local targetDeg = math.deg(math.atan2(dirY, dirX)) + 90
			slot.angleDeg += shortestAngleDelta(slot.angleDeg, targetDeg) * rotAlpha
			slot.outerArrow.Rotation = slot.angleDeg
			baseStroke = 0.35
			slot.scale.Scale = slot.popScale * nearScale
		else
			baseStroke = 0.08
			slot.scale.Scale = slot.popScale * nearScale * (1 + 0.03 * math.sin(self.pulseClock * 3.8))
		end
		slot.stroke.Transparency = 1 - (1 - baseStroke) * vis
		slot.eventIcon.Rotation = 0
		slot.root.Visible = true
	end

	if not anyVisible then
		self.guide.Visible = false
		return
	end
	self.guide.Visible = true

	-- 法阵与怪物蛋同时存在且位置重叠时两两轻量分离，防止互相遮挡。
	local targetSepX = { 0, 0 }
	local targetSepY = { 0, 0 }
	for i = 1, #self.pins do
		local a = self.pins[i]
		if not a.active then
			continue
		end
		for j = i + 1, #self.pins do
			local b = self.pins[j]
			if not b.active then
				continue
			end
			local ddx = b.x - a.x
			local ddy = b.y - a.y
			local dist = math.sqrt(ddx * ddx + ddy * ddy)
			if dist < PIN_SEPARATE_DIST then
				local nx, ny = 1, 0
				if dist > 0.001 then
					nx, ny = ddx / dist, ddy / dist
				elseif j % 2 == 0 then
					nx, ny = 0, 1
				end
				local push = (PIN_SEPARATE_DIST - dist) * 0.55
				targetSepX[i] -= nx * push
				targetSepY[i] -= ny * push
				targetSepX[j] += nx * push
				targetSepY[j] += ny * push
			end
		end
	end
	for i, slot in self.pins do
		if slot.active then
			slot.sepX += (targetSepX[i] - slot.sepX) * sepAlpha
			slot.sepY += (targetSepY[i] - slot.sepY) * sepAlpha
			local fx = math.clamp(slot.x + slot.sepX, SAFE_MIN_X, SAFE_MAX_X)
			local fy = math.clamp(slot.y + slot.sepY, SAFE_MIN_Y, SAFE_MAX_Y)
			slot.root.Position = UDim2.fromOffset(960 + fx, 540 + fy)
		end
	end
end

function Director.Update(
	self: View,
	pos: Vector3?,
	inside: boolean,
	below: boolean,
	dead: boolean,
	_fogActive: boolean,
	wall: Ritual.View,
	snap: Types.CorpseEggSnapshot?,
	eggs: Egg.View,
	monsters: Monsters.View,
	_enemy: Vector3?,
	ended: boolean
)
	local cam = workspace.CurrentCamera
	local kind = workspace:GetAttribute("NightFilmKind")
	local startTime = workspace:GetAttribute("NightFilmStart")
	local deadline = workspace:GetAttribute("NightFilmEnd")
	self.dead = dead
	self.ended = ended
	self.inside = inside
	self.below = below
	self.playerPos = pos
	self.wall = wall
	self.egg = snap
	self.eggs = eggs
	self.monsters = monsters
	local valid = not ended
		and typeof(kind) == "string"
		and typeof(startTime) == "number"
		and typeof(deadline) == "number"
		and deadline > startTime
		and deadline > workspace:GetServerTimeNow()
	if self.kind and (not valid or deadline ~= self.deadline) then
		release(self)
	end
	if not cam then
		return
	end
	if self.centerScale then
		self.centerScale.Scale = math.min(cam.ViewportSize.X / 1920, cam.ViewportSize.Y / 1080)
	end
	if valid and self.deadline ~= deadline and not me:GetAttribute("CutsceneActive") then
		begin(self, cam, kind, startTime, deadline)
	end
	if self.kind then
		resetGuideSlots(self)
		local char = me.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:Move(Vector3.zero)
			hum.Jump = false
		end
		return
	end
	if ended or dead or me:GetAttribute("CutsceneActive") or wall.locked then
		resetGuideSlots(self)
	end
end

function Director.Destroy(self: View)
	self.destroyed = true
	Run:UnbindFromRenderStep(guideStepName)
	release(self)
	self.texts:Destroy()
	self.canvas:Destroy()
end
return Director
