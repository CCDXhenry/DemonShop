-- 第一人称准星环绕方向指示器：沿 3D 引导路径采样并结合视口内缩滞回与视线遮挡判定显隐，驱动霓虹箭头环绕准星旋转与背后脉冲
--!strict
local Players = game:GetService("Players")

local GameScreenGuiManager = require(script.Parent.UIManager.GameScreenGuiManager)

local localPlayer = Players.LocalPlayer

local FIRST_PERSON_ZOOM_THRESHOLD = 1.0
local DEFAULT_MIN_DISTANCE = 4.2
local DEFAULT_BACK_PULSE_ANGLE_DEG = 110
local DEFAULT_FADE_IN_SPEED = 10
local DEFAULT_FADE_OUT_SPEED = 12
local DEFAULT_ROTATION_SMOOTH_SPEED = 16
local PATH_SAMPLE_START_DIST = 2.0
local PATH_SAMPLE_MIN_STEP = 4.0
local PATH_SAMPLE_MAX_COUNT = 12
local SAMPLE_HEIGHT_OFFSET = 0.35
local OCCLUSION_HIT_MARGIN = 0.8
local VISIBILITY_CHECK_INTERVAL = 0.08
local VIEWPORT_HIDE_MARGIN = 0.05
local VIEWPORT_SHOW_MARGIN = 0.025
local MIN_HORIZONTAL_TARGET_DIST = 0.15
local BACK_PULSE_AMPLITUDE = 0.14
local BACK_PULSE_FREQUENCY = 6.5
local SCALE_RETURN_SPEED = 10

export type UpdateInput = {
	targetPos: Vector3,
	finalTargetPos: Vector3?,
	pathPoints: { Vector3 }?,
	sameFloor: boolean?,
	totalDistance: number?,
	minDistance: number?,
	ignoreObstacles: { Instance }?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ui: GameScreenGuiManager.Manager,
		currentAlpha: number,
		currentRotation: number,
		currentScale: number,
		routeVisible: boolean,
		nextVisibilityCheckAt: number,
		samplePoints: { Vector3 },
		raycastParams: RaycastParams,
		destroyed: boolean,
	},
	{} :: { __index: any }
))

local ScreenDirectionIndicator = {}
ScreenDirectionIndicator.__index = ScreenDirectionIndicator

local function ReadNumberAttr(inst: Instance, name: string, fallback: number): number
	local raw = inst:GetAttribute(name)
	if typeof(raw) == "number" and raw == raw then
		return raw
	end
	return fallback
end

local function IsFirstPersonActive(camera: Camera): boolean
	if camera.CameraType ~= Enum.CameraType.Custom then
		return false
	end
	if localPlayer.CameraMode == Enum.CameraMode.LockFirstPerson then
		return true
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON_ZOOM_THRESHOLD
end

local function DeltaAngleDeg(current: number, target: number): number
	return ((target - current + 540) % 360) - 180
end

local function ComputeCameraHorizontalAxes(camera: Camera): (Vector3, Vector3)
	local look = camera.CFrame.LookVector
	local flatForward = Vector3.new(look.X, 0, look.Z)
	if flatForward.Magnitude < 1e-4 then
		local alt = camera.CFrame.RightVector:Cross(Vector3.yAxis)
		flatForward = Vector3.new(alt.X, 0, alt.Z)
		if flatForward.Magnitude < 1e-4 then
			local up = -camera.CFrame.UpVector
			flatForward = Vector3.new(up.X, 0, up.Z)
		end
	end
	if flatForward.Magnitude < 1e-4 then
		flatForward = Vector3.new(0, 0, -1)
	else
		flatForward = flatForward.Unit
	end
	local camRight = flatForward:Cross(Vector3.yAxis)
	if camRight.Magnitude < 1e-4 then
		camRight = Vector3.xAxis
	else
		camRight = camRight.Unit
	end
	return flatForward, camRight
end

local function CollectPathSamples(points: { Vector3 }?, fallbackPos: Vector3, outSamples: { Vector3 }): ()
	table.clear(outSamples)
	if points == nil or #points < 2 then
		table.insert(outSamples, fallbackPos)
		return
	end

	local totalLen = 0
	for i = 1, #points - 1 do
		totalLen += (points[i + 1] - points[i]).Magnitude
	end

	if totalLen < PATH_SAMPLE_START_DIST then
		table.insert(outSamples, points[#points])
		return
	end

	local step = math.max(
		PATH_SAMPLE_MIN_STEP,
		math.max(0, totalLen - PATH_SAMPLE_START_DIST) / math.max(1, PATH_SAMPLE_MAX_COUNT - 2)
	)
	local accDist = 0
	local nextSampleDist = PATH_SAMPLE_START_DIST

	for i = 1, #points - 1 do
		local a = points[i]
		local b = points[i + 1]
		local segLen = (b - a).Magnitude
		if segLen > 1e-4 then
			while nextSampleDist <= accDist + segLen and #outSamples < PATH_SAMPLE_MAX_COUNT - 1 do
				local t = math.clamp((nextSampleDist - accDist) / segLen, 0, 1)
				table.insert(outSamples, a:Lerp(b, t))
				nextSampleDist += step
			end
			accDist += segLen
			if accDist >= PATH_SAMPLE_START_DIST and #outSamples < PATH_SAMPLE_MAX_COUNT then
				local last = outSamples[#outSamples]
				if not last or (b - last).Magnitude > 1.5 then
					table.insert(outSamples, b)
				end
			end
		end
	end

	local goalPt = points[#points]
	local lastPt = outSamples[#outSamples]
	if not lastPt or (goalPt - lastPt).Magnitude > 0.5 then
		if #outSamples >= PATH_SAMPLE_MAX_COUNT then
			outSamples[#outSamples] = goalPt
		else
			table.insert(outSamples, goalPt)
		end
	end
end

local function BuildExcludeList(ignoreObstacles: { Instance }?): { Instance }
	local exclude: { Instance } = {}
	if localPlayer.Character then
		table.insert(exclude, localPlayer.Character)
	end
	local tutorialVisuals = workspace:FindFirstChild("LocalManualTutorialVisuals")
	if tutorialVisuals then
		table.insert(exclude, tutorialVisuals)
	end
	local runtime = workspace:FindFirstChild("GameRuntime")
	if runtime then
		table.insert(exclude, runtime)
	end
	if ignoreObstacles then
		for _, inst in ignoreObstacles do
			table.insert(exclude, inst)
		end
	end
	return exclude
end

local function IsRouteVisibleInViewport(
	self: Controller,
	camera: Camera,
	now: number,
	input: UpdateInput
): boolean
	if now < self.nextVisibilityCheckAt then
		return self.routeVisible
	end
	self.nextVisibilityCheckAt = now + VISIBILITY_CHECK_INTERVAL

	local vp = camera.ViewportSize
	if vp.X <= 0 or vp.Y <= 0 then
		self.routeVisible = false
		return false
	end

	local margin = if self.routeVisible then VIEWPORT_SHOW_MARGIN else VIEWPORT_HIDE_MARGIN
	local maxCoord = 1 - margin
	local fallbackPos = input.finalTargetPos or input.targetPos
	CollectPathSamples(input.pathPoints, fallbackPos, self.samplePoints)

	local camPos = camera.CFrame.Position
	local rayFilterBuilt = false

	for _, samplePos in self.samplePoints do
		local worldPt = samplePos + Vector3.new(0, SAMPLE_HEIGHT_OFFSET, 0)
		local screenPt = camera:WorldToViewportPoint(worldPt)
		if screenPt.Z <= 0 then
			continue
		end
		local nx = screenPt.X / vp.X
		local ny = screenPt.Y / vp.Y
		if nx < margin or nx > maxCoord or ny < margin or ny > maxCoord then
			continue
		end

		local rayVec = worldPt - camPos
		local rayLen = rayVec.Magnitude
		if rayLen <= OCCLUSION_HIT_MARGIN + 0.3 then
			self.routeVisible = true
			return true
		end

		if not rayFilterBuilt then
			self.raycastParams.FilterDescendantsInstances = BuildExcludeList(input.ignoreObstacles)
			rayFilterBuilt = true
		end

		local hit = workspace:Raycast(camPos, rayVec, self.raycastParams)
		if hit == nil or hit.Distance >= (rayLen - OCCLUSION_HIT_MARGIN) then
			self.routeVisible = true
			return true
		end
	end

	self.routeVisible = false
	return false
end

local function ApplyVisuals(
	self: Controller,
	frame: CanvasGroup,
	pivot: Frame?,
	scaleObj: UIScale?
): ()
	local alpha = math.clamp(self.currentAlpha, 0, 1)
	frame.GroupTransparency = 1 - alpha
	frame.Visible = alpha > 0.01
	if pivot then
		pivot.Rotation = self.currentRotation
	end
	if scaleObj then
		scaleObj.Scale = self.currentScale
	end
end

function ScreenDirectionIndicator.new(ui: GameScreenGuiManager.Manager): Controller
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.IgnoreWater = true

	local self: Controller = setmetatable({
		ui = ui,
		currentAlpha = 0,
		currentRotation = 0,
		currentScale = 1,
		routeVisible = false,
		nextVisibilityCheckAt = 0,
		samplePoints = {},
		raycastParams = params,
		destroyed = false,
	}, ScreenDirectionIndicator) :: any

	return self
end

function ScreenDirectionIndicator.Hide(self: Controller, immediate: boolean?): ()
	if self.destroyed then
		return
	end
	local frame, pivot, scaleObj = self.ui:GetDirectionIndicatorElements()
	self.currentAlpha = 0
	self.currentScale = 1
	if immediate then
		self.routeVisible = false
		self.nextVisibilityCheckAt = 0
	end
	if frame then
		ApplyVisuals(self, frame, pivot, scaleObj)
	end
end

function ScreenDirectionIndicator.Update(self: Controller, dt: number, now: number, input: UpdateInput): ()
	if self.destroyed then
		return
	end
	local frame, pivot, scaleObj = self.ui:GetDirectionIndicatorElements()
	if not frame then
		return
	end

	local clampedDt = math.clamp(dt, 0, 0.1)
	local fadeOutSpeed = ReadNumberAttr(frame, "FadeOutSpeed", DEFAULT_FADE_OUT_SPEED)

	local camera = workspace.CurrentCamera
	if not camera or not IsFirstPersonActive(camera) then
		if self.currentAlpha > 0 then
			self.currentAlpha = math.max(0, self.currentAlpha - clampedDt * fadeOutSpeed)
			self.currentScale += (1 - self.currentScale) * math.min(1, clampedDt * SCALE_RETURN_SPEED)
			ApplyVisuals(self, frame, pivot, scaleObj)
		end
		return
	end

	local camPos = camera.CFrame.Position
	local minDist = input.minDistance or DEFAULT_MIN_DISTANCE
	local totalDist = input.totalDistance or (input.targetPos - camPos).Magnitude
	local toTarget = Vector3.new(input.targetPos.X - camPos.X, 0, input.targetPos.Z - camPos.Z)
	if totalDist <= minDist or toTarget.Magnitude < MIN_HORIZONTAL_TARGET_DIST then
		if self.currentAlpha > 0 then
			self.currentAlpha = math.max(0, self.currentAlpha - clampedDt * fadeOutSpeed)
			self.currentScale += (1 - self.currentScale) * math.min(1, clampedDt * SCALE_RETURN_SPEED)
			ApplyVisuals(self, frame, pivot, scaleObj)
		end
		return
	end

	local camForward, camRight = ComputeCameraHorizontalAxes(camera)
	local dirXZ = toTarget.Unit
	local yawDeg = math.deg(math.atan2(dirXZ:Dot(camRight), dirXZ:Dot(camForward)))

	local backPulseAngleDeg = ReadNumberAttr(frame, "BackPulseAngleDegrees", DEFAULT_BACK_PULSE_ANGLE_DEG)
	local fadeInSpeed = ReadNumberAttr(frame, "FadeInSpeed", DEFAULT_FADE_IN_SPEED)
	local rotSmoothSpeed = ReadNumberAttr(frame, "RotationSmoothSpeed", DEFAULT_ROTATION_SMOOTH_SPEED)

	local shouldShow = not IsRouteVisibleInViewport(self, camera, now, input)

	local wasHidden = self.currentAlpha < 0.02
	if shouldShow then
		self.currentAlpha = math.min(1, self.currentAlpha + clampedDt * fadeInSpeed)
	else
		self.currentAlpha = math.max(0, self.currentAlpha - clampedDt * fadeOutSpeed)
	end

	if wasHidden and shouldShow then
		self.currentRotation = yawDeg
	else
		local delta = DeltaAngleDeg(self.currentRotation, yawDeg)
		local alphaRot = math.min(1, clampedDt * rotSmoothSpeed)
		self.currentRotation = ((self.currentRotation + delta * alphaRot + 180) % 360) - 180
	end

	if shouldShow and math.abs(yawDeg) >= backPulseAngleDeg then
		self.currentScale = 1.0 + BACK_PULSE_AMPLITUDE * (0.5 + 0.5 * math.sin(now * BACK_PULSE_FREQUENCY))
	else
		self.currentScale += (1 - self.currentScale) * math.min(1, clampedDt * SCALE_RETURN_SPEED)
	end

	ApplyVisuals(self, frame, pivot, scaleObj)
end

function ScreenDirectionIndicator.Destroy(self: Controller): ()
	if self.destroyed then
		return
	end
	self:Hide(true)
	self.destroyed = true
	table.clear(self.samplePoints)
end

return ScreenDirectionIndicator
