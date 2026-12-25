-- 冒险岛风格伤害漂屏视图：基于 1920×1080 画布 2D 投影与对象池实现连击堆叠、回弹上浮与爆头分级
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))

local DamagePopupView = {}
DamagePopupView.__index = DamagePopupView

type PopupEntry = {
	frame: Frame,
	scale: UIScale,
	damageText: TextLabel,
	gradient: UIGradient,
	stroke: UIStroke,
	critBadge: ImageLabel,
	active: boolean,
	targetId: string,
	worldPos: Vector3,
	age: number,
	duration: number,
	baseScale: number,
	baseAlpha: number,
	jitterX: number,
	stackTargetY: number,
	stackCurrentY: number,
	spawnOrder: number,
}

export type View = typeof(setmetatable({} :: {
	layer: Frame?,
	pool: { PopupEntry },
	nextOrder: number,
	destroyed: boolean,
}, DamagePopupView))

local NORMAL_GRADIENT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 246, 170)),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 190, 58)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(240, 118, 22)),
})
local NORMAL_STROKE = Color3.fromRGB(58, 22, 6)

local HEADSHOT_GRADIENT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 165)),
	ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 108, 42)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 22, 22)),
})
local HEADSHOT_STROKE = Color3.fromRGB(88, 10, 10)

local BURN_GRADIENT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 214, 140)),
	ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 120, 32)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 54, 16)),
})
local BURN_STROKE = Color3.fromRGB(64, 18, 6)

local LIGHTNING_GRADIENT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(245, 252, 255)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(110, 220, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(48, 128, 255)),
})
local LIGHTNING_STROKE = Color3.fromRGB(12, 32, 72)

local function BuildEntry(template: Frame, parent: Frame): PopupEntry?
	local clone = template:Clone()
	local scale = clone:FindFirstChild("PopupScale")
	local contentRow = clone:FindFirstChild("ContentRow")
	local damageText = if contentRow then contentRow:FindFirstChild("DamageText") else nil
	local critBadge = if contentRow then contentRow:FindFirstChild("CritBadge") else nil
	local gradient = if damageText then damageText:FindFirstChildOfClass("UIGradient") else nil
	local stroke = if damageText then damageText:FindFirstChildOfClass("UIStroke") else nil
	if not (scale and scale:IsA("UIScale"))
		or not (damageText and damageText:IsA("TextLabel"))
		or not (critBadge and critBadge:IsA("ImageLabel"))
		or not gradient
		or not stroke
	then
		clone:Destroy()
		return nil
	end
	clone.Visible = false
	clone.Parent = parent
	return {
		frame = clone,
		scale = scale,
		damageText = damageText,
		gradient = gradient,
		stroke = stroke,
		critBadge = critBadge,
		active = false,
		targetId = "",
		worldPos = Vector3.zero,
		age = 0,
		duration = 0.85,
		baseScale = 1,
		baseAlpha = 0,
		jitterX = 0,
		stackTargetY = 0,
		stackCurrentY = 0,
		spawnOrder = 0,
	}
end

function DamagePopupView.new(layer: Frame?): View
	local pool: { PopupEntry } = {}
	if layer then
		local uiFolder = ReplicatedStorage:FindFirstChild("UI")
		local tplInst = if uiFolder then uiFolder:FindFirstChild("DamagePopupTemplate") else nil
		if tplInst and tplInst:IsA("Frame") then
			local poolSize = math.max(1, Config.Combat.DamagePopup.PoolSize)
			for _ = 1, poolSize do
				local entry = BuildEntry(tplInst, layer)
				if entry then
					table.insert(pool, entry)
				end
			end
		end
	end
	return setmetatable({
		layer = layer,
		pool = pool,
		nextOrder = 0,
		destroyed = false,
	}, DamagePopupView)
end

local function AcquireEntry(self: View): PopupEntry?
	local pool = self.pool
	if #pool == 0 then
		return nil
	end
	local oldest: PopupEntry = pool[1]
	for _, entry in pool do
		if not entry.active then
			return entry
		end
		if entry.spawnOrder < oldest.spawnOrder then
			oldest = entry
		end
	end
	return oldest
end

local function ComputePopScale(age: number, popInSeconds: number): number
	if popInSeconds <= 0 or age >= popInSeconds then
		return 1.0
	end
	local t = math.clamp(age / popInSeconds, 0, 1)
	if t < 0.45 then
		local k = t / 0.45
		return 0.45 + (1.28 - 0.45) * (1 - (1 - k) * (1 - k))
	else
		local k = (t - 0.45) / 0.55
		return 1.28 + (1.0 - 1.28) * (k * k)
	end
end

function DamagePopupView.Spawn(
	self: View,
	targetId: string,
	worldPos: Vector3,
	damage: number,
	isHeadshot: boolean,
	damageSource: string?,
	isLocalActor: boolean
): ()
	if self.destroyed or not self.layer or damage <= 0 then
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local cfg = Config.Combat.DamagePopup
	local dist = (worldPos - camera.CFrame.Position).Magnitude
	if dist > cfg.MaxDisplayDistance then
		return
	end

	local entry = AcquireEntry(self)
	if not entry then
		return
	end

	-- 同一目标连击垂直错层堆叠：把时间窗内仍在活跃的旧数字向上推高
	for _, other in self.pool do
		if other.active and other ~= entry and other.targetId == targetId and other.age <= cfg.StackWindowSeconds then
			other.stackTargetY += cfg.StackOffsetY
		end
	end

	self.nextOrder += 1
	local source = damageSource or "Direct"
	local isDot = source == "Burn" or source == "Lightning"
	local showHeadshot = isHeadshot and not isDot

	local styleScale: number
	if showHeadshot then
		entry.gradient.Color = HEADSHOT_GRADIENT
		entry.stroke.Color = HEADSHOT_STROKE
		entry.critBadge.Visible = true
		entry.frame.ZIndex = 25
		styleScale = cfg.HeadshotScale
	elseif source == "Burn" then
		entry.gradient.Color = BURN_GRADIENT
		entry.stroke.Color = BURN_STROKE
		entry.critBadge.Visible = false
		entry.frame.ZIndex = 12
		styleScale = cfg.DotScale
	elseif source == "Lightning" then
		entry.gradient.Color = LIGHTNING_GRADIENT
		entry.stroke.Color = LIGHTNING_STROKE
		entry.critBadge.Visible = false
		entry.frame.ZIndex = 14
		styleScale = cfg.DotScale
	else
		entry.gradient.Color = NORMAL_GRADIENT
		entry.stroke.Color = NORMAL_STROKE
		entry.critBadge.Visible = false
		entry.frame.ZIndex = 18
		styleScale = cfg.NormalScale
	end

	local distRatio = math.clamp(dist / math.max(1, cfg.MaxDisplayDistance), 0, 1)
	local distScale = 1.0 - (1.0 - cfg.MinDistanceScale) * distRatio
	local actorScale = if isLocalActor then 1.0 else cfg.RemoteScale
	local baseAlpha = if isLocalActor then 0 else cfg.RemoteTransparencyOffset

	entry.active = true
	entry.targetId = targetId
	entry.worldPos = worldPos + Vector3.new(0, cfg.WorldOffsetY, 0)
	entry.age = 0
	entry.duration = cfg.DurationSeconds
	entry.baseScale = styleScale * distScale * actorScale
	entry.baseAlpha = baseAlpha
	entry.jitterX = (math.random() * 2 - 1) * cfg.HorizontalJitter
	entry.stackTargetY = 0
	entry.stackCurrentY = 0
	entry.spawnOrder = self.nextOrder

	entry.damageText.Text = tostring(math.max(1, math.round(damage)))
	entry.damageText.TextTransparency = baseAlpha
	entry.stroke.Transparency = baseAlpha
	if entry.critBadge.Visible then
		entry.critBadge.ImageTransparency = baseAlpha
	end
	entry.scale.Scale = entry.baseScale * 0.45
	entry.frame.Visible = false
end

function DamagePopupView.Step(self: View, dt: number): ()
	if self.destroyed then
		return
	end
	local layer = self.layer
	local camera = workspace.CurrentCamera
	if not layer or not camera then
		return
	end
	local absSize = layer.AbsoluteSize
	local absPos = layer.AbsolutePosition
	if absSize.X <= 0 or absSize.Y <= 0 then
		return
	end
	local designW = 1920
	local designH = 1080
	local cfg = Config.Combat.DamagePopup
	local stackLerp = 1 - math.exp(-16 * math.max(0, dt))

	for _, entry in self.pool do
		if not entry.active then
			continue
		end
		entry.age += dt
		if entry.age >= entry.duration then
			entry.active = false
			entry.frame.Visible = false
			continue
		end

		entry.stackCurrentY += (entry.stackTargetY - entry.stackCurrentY) * stackLerp

		local screenPos, onScreen = camera:WorldToViewportPoint(entry.worldPos)
		if not onScreen or screenPos.Z <= 0 then
			entry.frame.Visible = false
			continue
		end

		local relX = (screenPos.X - absPos.X) / absSize.X
		local relY = (screenPos.Y - absPos.Y) / absSize.Y
		local lifeT = math.clamp(entry.age / entry.duration, 0, 1)
		local floatEase = 1 - (1 - lifeT) * (1 - lifeT)
		local offsetX = entry.jitterX
		local offsetY = -entry.stackCurrentY - cfg.FloatDistance * floatEase

		local rawX = relX * designW + offsetX
		local rawY = relY * designH + offsetY
		local clampedX = math.clamp(rawX, designW * cfg.SafeMinXRatio, designW * cfg.SafeMaxXRatio)
		local clampedY = math.clamp(rawY, designH * cfg.SafeMinYRatio, designH * cfg.SafeMaxYRatio)
		entry.frame.Position = UDim2.fromOffset(clampedX, clampedY)
		entry.scale.Scale = entry.baseScale * ComputePopScale(entry.age, cfg.PopInSeconds)

		local fadeT = 0
		if lifeT > cfg.FadeStartRatio then
			fadeT = math.clamp((lifeT - cfg.FadeStartRatio) / math.max(0.01, 1 - cfg.FadeStartRatio), 0, 1)
		end
		local alpha = math.clamp(entry.baseAlpha + (1 - entry.baseAlpha) * fadeT, 0, 1)
		entry.damageText.TextTransparency = alpha
		entry.stroke.Transparency = alpha
		if entry.critBadge.Visible then
			entry.critBadge.ImageTransparency = alpha
		end
		entry.frame.Visible = true
	end
end

function DamagePopupView.Destroy(self: View): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, entry in self.pool do
		if entry.frame.Parent then
			entry.frame:Destroy()
		end
	end
	table.clear(self.pool)
	self.layer = nil
end

return DamagePopupView
