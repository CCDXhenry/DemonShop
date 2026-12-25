-- 仅操作者可见的契约收印：纯 2D 轻量叠加层直接投影到真实主相机与白膜上，避免同步克隆模型与离屏 ViewportFrame 双倍渲染。
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Effects = require(script.Parent.PaintEffects2D)

local Director = {}
local stop: (() -> ())? = nil
local gold = Color3.fromRGB(255, 204, 113)
local ember = Color3.fromRGB(255, 47, 26)
local crimson = Color3.fromRGB(188, 8, 43)

local function ease(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Director.Cancel(): ()
	if stop then
		stop()
	end
end

function Director.Play(model: Model, full: boolean, accentColor: Color3?): number?
	Director.Cancel()
	local source = workspace.CurrentCamera
	local canvas = Effects.Canvas()
	local template = ReplicatedStorage.UI:FindFirstChild("PaintRitual")
	if not source or not canvas or not template or canvas.AbsoluteSize.Y < 1 then
		return nil
	end
	local emberTpl = template:FindFirstChild("Ember")
	local strokeTpl = template:FindFirstChild("Stroke")
	if not emberTpl or not emberTpl:IsA("ImageLabel") or not strokeTpl or not strokeTpl:IsA("Frame") then
		return nil
	end
	local torso = model:FindFirstChild("UpperTorso")
	local head = model:FindFirstChild("Head")
	if not torso or not torso:IsA("BasePart") or not head or not head:IsA("BasePart") then
		return nil
	end

	local sealAccent = if accentColor then accentColor:Lerp(ember, 0.45) else ember
	local sealHaze = if accentColor then accentColor:Lerp(crimson, 0.65) else crimson

	local overlay = Instance.new("Frame")
	overlay.Name = "PaintRitualOverlay"
	overlay.AnchorPoint = Vector2.new(0.5, 0.5)
	overlay.Position = UDim2.fromScale(0.5, 0.5)
	overlay.Size = UDim2.fromScale(1.4, 1.4)
	overlay.BackgroundColor3 = Color3.fromRGB(14, 4, 24)
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.ZIndex = 921
	overlay.Parent = canvas

	local stage = Instance.new("Frame")
	stage.Name = "PaintRitualStage"
	stage.AnchorPoint = Vector2.zero
	stage.Position = UDim2.fromScale(0, 0)
	stage.Size = UDim2.fromScale(1, 1)
	stage.BackgroundTransparency = 1
	stage.BorderSizePixel = 0
	stage.ZIndex = 922
	stage.Parent = canvas

	local cachedChest = torso.Position
	local cachedFace = head.Position
	local cachedRight = source.CFrame.RightVector
	local headRadius = math.max(0.1, head.Size.X)

	local function project(worldPoint: Vector3): Vector2
		local uiScale = math.max(canvas.AbsoluteSize.Y / 1080, 0.001)
		local sp = source:WorldToScreenPoint(worldPoint)
		local rel = Vector2.new(sp.X, sp.Y) - canvas.AbsolutePosition
		return rel / uiScale
	end

	local function glow(color: Color3): ImageLabel
		local sprite = emberTpl:Clone()
		sprite.ImageColor3 = color
		sprite.ImageTransparency = 1
		sprite.ZIndex = 923
		sprite.Parent = stage
		return sprite
	end

	local function show(sprite: ImageLabel, p: Vector2, diameter: number, alpha: number): ()
		sprite.Position = UDim2.fromOffset(p.X, p.Y)
		sprite.Size = UDim2.fromOffset(diameter, diameter)
		sprite.ImageTransparency = 1 - math.clamp(alpha, 0, 1)
	end

	local limbs: { { part: BasePart, origin: Vector3, light: ImageLabel, tail: ImageLabel } } = {}
	for _, name in { "LeftFoot", "RightFoot", "LeftHand", "RightHand" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			table.insert(limbs, {
				part = part,
				origin = part.Position,
				light = glow(gold),
				tail = glow(sealAccent),
			})
		end
	end

	local haze = glow(sealHaze)
	local core = glow(gold)
	local eyes = { glow(ember), glow(ember) }
	local lines: { Frame } = {}
	for i = 1, 24 do
		local line = strokeTpl:Clone()
		line.BackgroundColor3 = if i <= 12 then gold else sealAccent
		line.BackgroundTransparency = 1
		line.ZIndex = 923
		line.Parent = stage
		lines[i] = line
	end

	local function polar(angle: number): Vector2
		return Vector2.new(math.cos(angle), math.sin(angle))
	end

	local started = os.clock()
	local duration = if full then 1.35 else 0.55
	local impact = if full then 0.72 else 0.26
	local fired = false
	local connection: RBXScriptConnection? = nil

	stop = function(): ()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		if overlay.Parent then
			overlay:Destroy()
		end
		if stage.Parent then
			stage:Destroy()
		end
		stop = nil
	end

	connection = RunService.RenderStepped:Connect(function(): ()
		local t = os.clock() - started
		if t >= duration or not stage.Parent or not overlay.Parent or workspace.CurrentCamera ~= source then
			Director.Cancel()
			return
		end
		if torso:IsDescendantOf(workspace) then
			cachedChest = torso.Position
		end
		if head:IsDescendantOf(workspace) then
			cachedFace = head.Position
		end
		cachedRight = source.CFrame.RightVector

		local progress = t / impact
		local after = t - impact
		local fade = ease(t / 0.085) * ease((duration - t) / (if full then 0.24 else 0.14))
		local charge = ease(progress)
		local flash = math.max(0, 1 - math.abs(after) / 0.14)
		overlay.BackgroundTransparency = 1 - fade * 0.38

		local p = project(cachedChest)
		local facePos = project(cachedFace)
		local scale = math.clamp((project(cachedFace + cachedRight * headRadius) - facePos).Magnitude, 48, 340)

		for i, limb in limbs do
			if limb.part:IsDescendantOf(workspace) then
				limb.origin = limb.part.Position
			end
			local u = ease((progress - 0.055 * i) / 0.74)
			local alpha = fade * (1 - ease((u - 0.88) / 0.12))
			show(limb.tail, project(limb.origin:Lerp(cachedChest, u * u)), scale * 0.78, alpha * 0.85)
			show(limb.light, project(limb.origin:Lerp(cachedChest, u)), scale * 0.35, alpha)
		end

		local expand = ease(after / 0.32)
		local sealAlpha = fade * ease((progress - 0.2) / 0.45) * (1 - expand)
		show(haze, p, scale * (2.7 + flash), fade * charge * 0.84)
		show(core, p, scale * (0.45 + flash * 1.45), sealAlpha)

		for i, line in lines do
			local outer = i > 12
			local angle = (i % 12) * math.pi / 6 + (if outer then t else -t) * 1.65
			local r = scale * (if outer then 0.89 + expand * 1.6 else 0.69 - flash * 0.2) * (0.6 + charge * 0.4)
			local a = p + polar(angle) * r
			local b = p + polar(angle + (if outer then 0.44 else math.pi * 2 / 3)) * r
			line.Position = UDim2.fromOffset((a.X + b.X) * 0.5, (a.Y + b.Y) * 0.5)
			line.Rotation = math.deg(math.atan2(b.Y - a.Y, b.X - a.X))
			line.Size = UDim2.fromOffset((b - a).Magnitude, if outer then 4 else 2)
			line.BackgroundTransparency = 1 - sealAlpha * (if outer then 1 else 0.8)
		end

		if after >= 0 and not fired then
			fired = true
			Effects.BurstAt(canvas, p, sealAccent, true)
		end

		for i, eye in eyes do
			show(
				eye,
				facePos + Vector2.new(if i == 1 then -0.17 else 0.17, -0.07) * scale,
				scale * 0.28,
				fade * ease(after / 0.085)
			)
		end
	end)

	return duration
end

return Director
