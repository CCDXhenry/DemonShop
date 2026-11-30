-- 画符笔尖：笔尖钉在落笔点，左手斜握，按下时再倾斜
--!strict
local TweenService = game:GetService("TweenService")
local Pointer = {}
local RestRotation = -38
local PressedRotation = -56
local TiltInfo = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local tiltTween: Tween? = nil
local tilted: boolean? = nil
-- 界面旋转绕控件中心，不绕锚点。把笔尖相对中心的位移转回去，锚点才会留在落笔点上。
local function TipOnPoint(brush: ImageLabel, point: Vector2, scale: number): Vector2
	local width = brush.AbsoluteSize.X / scale
	local height = brush.AbsoluteSize.Y / scale
	if width < 1 or height < 1 then
		width = brush.Size.X.Offset
		height = brush.Size.Y.Offset
	end
	local anchor = brush.AnchorPoint
	local fromCenter = Vector2.new((anchor.X - 0.5) * width, (anchor.Y - 0.5) * height)
	local theta = math.rad(brush.Rotation)
	local cosine, sine = math.cos(theta), math.sin(theta)
	local rotated = Vector2.new(fromCenter.X * cosine - fromCenter.Y * sine, fromCenter.X * sine + fromCenter.Y * cosine)
	return point + fromCenter - rotated
end
local function SetTilt(brush: ImageLabel, pressed: boolean): ()
	if tilted == pressed then
		return
	end
	local previous = tilted
	tilted = pressed
	local goal = if pressed then PressedRotation else RestRotation
	if previous == nil then
		brush.Rotation = goal
		return
	end
	if tiltTween then
		tiltTween:Cancel()
		tiltTween:Destroy()
		tiltTween = nil
	end
	local created = TweenService:Create(brush, TiltInfo, { Rotation = goal })
	tiltTween = created
	created:Play()
end
local TIP_GLOW_DURATION = 0.16
local TIP_GLOW_COLOR = Color3.fromRGB(255, 240, 255)
local AMBIENT_CORE_COLOR = Color3.fromRGB(255, 244, 255)

local function CleanupLegacyEffects(root: Frame): ()
	local ambient = root:FindFirstChild("BrushTipAmbientGlow")
	if ambient then
		ambient:Destroy()
	end
	for _, child in root:GetChildren() do
		if string.sub(child.Name, 1, 18) == "BrushTrailSegment_" then
			child:Destroy()
		end
	end
end

local function EnsureTipDot(root: Frame, brush: ImageLabel?): Frame
	local existing = root:FindFirstChild("BrushTipSoftDot")
	if existing and existing:IsA("Frame") then
		return existing
	end
	local dot = Instance.new("Frame")
	dot.Name = "BrushTipSoftDot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(10, 10)
	dot.BackgroundColor3 = AMBIENT_CORE_COLOR
	dot.BackgroundTransparency = 0.45
	dot.BorderSizePixel = 0
	dot.ZIndex = if brush then math.max(1, brush.ZIndex - 1) else 9
	dot.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot
	dot.Parent = root
	return dot
end

local function EnsureTipGlow(root: Frame, brush: ImageLabel?): Frame
	local existing = root:FindFirstChild("BrushTipGlow")
	if existing and existing:IsA("Frame") then
		local stroke = existing:FindFirstChild("GlowStroke")
		if stroke then
			stroke:Destroy()
		end
		local star = existing:FindFirstChild("StarCore")
		if star then
			star:Destroy()
		end
		return existing
	end
	local glow = Instance.new("Frame")
	glow.Name = "BrushTipGlow"
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Size = UDim2.fromOffset(14, 14)
	glow.BackgroundColor3 = TIP_GLOW_COLOR
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.ZIndex = if brush then math.max(1, brush.ZIndex - 1) else 9
	glow.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = glow
	glow.Parent = root
	return glow
end

local function UpdateTipVisuals(root: Frame, brush: ImageLabel, point: Vector2, visible: boolean, pressed: boolean, now: number): ()
	CleanupLegacyEffects(root)
	local dot = EnsureTipDot(root, brush)
	local glow = root:FindFirstChild("BrushTipGlow")
	if not visible then
		dot.Visible = false
		if glow and glow:IsA("Frame") then
			glow.Visible = false
		end
		return
	end
	local baseZ = math.max(1, brush.ZIndex - 1)
	local dotSize = if pressed then 11 else 8
	dot.ZIndex = baseZ
	dot.Size = UDim2.fromOffset(dotSize, dotSize)
	dot.Position = UDim2.fromOffset(point.X, point.Y)
	dot.BackgroundTransparency = if pressed then 0.25 else 0.55
	dot.Visible = true

	if not glow or not glow:IsA("Frame") then
		return
	end
	local started = glow:GetAttribute("GlowStarted")
	if typeof(started) ~= "number" then
		glow.Visible = false
		return
	end
	local alpha = (now - started) / TIP_GLOW_DURATION
	if alpha >= 1 or alpha < 0 then
		glow.Visible = false
		return
	end
	local eased = 1 - (1 - alpha) * (1 - alpha)
	local size = 14 + 14 * eased
	glow.ZIndex = baseZ
	glow.Size = UDim2.fromOffset(size, size)
	glow.Position = UDim2.fromOffset(point.X, point.Y)
	glow.BackgroundTransparency = 0.45 + 0.55 * eased
	glow.Visible = true
end

function Pointer.TriggerTipGlow(root: Frame): ()
	local brushInst = root:FindFirstChild("PaintBrushCursorImage")
	local brush = if brushInst and brushInst:IsA("ImageLabel") then brushInst else nil
	local glow = EnsureTipGlow(root, brush)
	glow:SetAttribute("GlowStarted", os.clock())
end

function Pointer.PlaceBrush(root: Frame, screen: Vector2, visible: boolean, pressed: boolean): ()
	local now = os.clock()
	local brush = root:FindFirstChild("PaintBrushCursorImage")
	if not brush or not brush:IsA("ImageLabel") then
		CleanupLegacyEffects(root)
		return
	end
	if not visible then
		UpdateTipVisuals(root, brush, Vector2.zero, false, false, now)
	end
	brush.Visible = visible
	if not visible then
		if tiltTween then
			tiltTween:Cancel()
			tiltTween:Destroy()
			tiltTween = nil
		end
		tilted = nil
		brush.Rotation = RestRotation
		return
	end
	local scaleNode = root:FindFirstChild("UIScale")
	local scale = if scaleNode and scaleNode:IsA("UIScale") and scaleNode.Scale > 1e-4 then scaleNode.Scale else 1
	local point = (screen - root.AbsolutePosition) / scale
	SetTilt(brush, pressed)
	local position = TipOnPoint(brush, point, scale)
	brush.Position = UDim2.fromOffset(position.X, position.Y)
	UpdateTipVisuals(root, brush, point, visible, pressed, now)
end
function Pointer.HideLegacyCursor(root: Frame): ()
	local cursor = root:FindFirstChild("PaintCursorFrame")
	if cursor and cursor:IsA("GuiObject") then
		cursor.Visible = false
	end
end
return Pointer
