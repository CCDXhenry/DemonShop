-- 大厅赛博背景客户端动效控制器：驱动 ElevatedMonorail 单轨列车巡航、HoverTraffic 高空悬浮车环绕及 SkySearchlights 夜空探照灯摆动
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Scripts.Shared
local LifecycleTool = require(Shared.LifecycleTool)

local MONORAIL_Y = 38.7
local MONORAIL_SPEED = 36
local MONORAIL_CORNERS = {
	Vector3.new(1470, MONORAIL_Y, -106),
	Vector3.new(1712, MONORAIL_Y, -106),
	Vector3.new(1712, MONORAIL_Y, 136),
	Vector3.new(1470, MONORAIL_Y, 136),
}
local MONORAIL_SEGMENT_LENGTH = 242
local MONORAIL_TOTAL_LENGTH = MONORAIL_SEGMENT_LENGTH * #MONORAIL_CORNERS
local MONORAIL_CORNER_BLEND = 16

local HOVER_CENTER_X = 1591
local HOVER_CENTER_Z = 15
local HOVER_THRUSTER_OFFSET = CFrame.new(0, -0.7, 0)

type MonorailState = {
	train: Model,
	localYawOffset: CFrame,
	distance: number,
}

type HoverCarState = {
	car: BasePart,
	thruster: BasePart?,
	radius: number,
	baseY: number,
	angle: number,
	angularSpeed: number,
	bobAmplitude: number,
	bobSpeed: number,
	bobPhase: number,
}

type SearchlightState = {
	lightCone: BasePart,
	pivotPos: Vector3,
	baseOffset: CFrame,
	yawAmplitude: number,
	pitchAmplitude: number,
	yawSpeed: number,
	pitchSpeed: number,
	phase: number,
}

local Controller = {}
Controller.__index = Controller

export type Controller = typeof(setmetatable(
	{} :: {
		scope: LifecycleTool.Lifecycle?,
		monorail: MonorailState?,
		hoverCars: { HoverCarState },
		searchlights: { SearchlightState },
		elapsed: number,
	},
	Controller
))

local function SampleMonorailPose(distance: number): (Vector3, Vector3)
	local wrapped = distance % MONORAIL_TOTAL_LENGTH
	local segIndex = math.floor(wrapped / MONORAIL_SEGMENT_LENGTH) + 1
	if segIndex > #MONORAIL_CORNERS then
		segIndex = 1
	end
	local segOffset = wrapped % MONORAIL_SEGMENT_LENGTH
	local startCorner = MONORAIL_CORNERS[segIndex]
	local endCorner = MONORAIL_CORNERS[(segIndex % #MONORAIL_CORNERS) + 1]
	local segDir = (endCorner - startCorner).Unit
	local pos = startCorner + segDir * segOffset

	local lookDir = segDir
	if segOffset > MONORAIL_SEGMENT_LENGTH - MONORAIL_CORNER_BLEND then
		local nextStart = endCorner
		local nextEnd = MONORAIL_CORNERS[((segIndex + 1) % #MONORAIL_CORNERS) + 1]
		local nextDir = (nextEnd - nextStart).Unit
		local alpha = (segOffset - (MONORAIL_SEGMENT_LENGTH - MONORAIL_CORNER_BLEND)) / MONORAIL_CORNER_BLEND
		lookDir = segDir:Lerp(nextDir, alpha * 0.5).Unit
	elseif segOffset < MONORAIL_CORNER_BLEND then
		local prevIndex = if segIndex == 1 then #MONORAIL_CORNERS else segIndex - 1
		local prevStart = MONORAIL_CORNERS[prevIndex]
		local prevDir = (startCorner - prevStart).Unit
		local alpha = 0.5 + (segOffset / MONORAIL_CORNER_BLEND) * 0.5
		lookDir = prevDir:Lerp(segDir, alpha).Unit
	end

	return pos, lookDir
end

local function ComputeMonorailYawOffset(train: Model): CFrame
	-- 初始列车位于北侧轨道（z = -106），沿 +X 方向行驶时以此校准局部车头偏航
	local pivot = train:GetPivot()
	local targetDir = Vector3.new(1, 0, 0)
	local baseLook = CFrame.lookAt(Vector3.zero, targetDir)
	local pivotRot = pivot.Rotation
	return baseLook:Inverse() * pivotRot
end

local function BuildMonorailState(background: Folder): MonorailState?
	local monoFolder = background:FindFirstChild("ElevatedMonorail")
	if not monoFolder then
		return nil
	end
	local train = monoFolder:FindFirstChild("CyberMonorailTrain")
	if not train or not train:IsA("Model") then
		return nil
	end
	local pivot = train:GetPivot()
	local initialOffset = math.clamp(pivot.Position.X - 1470, 0, MONORAIL_SEGMENT_LENGTH)
	return {
		train = train,
		localYawOffset = ComputeMonorailYawOffset(train),
		distance = initialOffset,
	}
end

local function BuildHoverCars(background: Folder): { HoverCarState }
	local cars: { HoverCarState } = {}
	local hoverFolder = background:FindFirstChild("HoverTraffic")
	if not hoverFolder then
		return cars
	end
	for index = 1, 10 do
		local carInst = hoverFolder:FindFirstChild("HoverCar_" .. tostring(index))
		if not carInst or not carInst:IsA("BasePart") then
			continue
		end
		local thrusterInst = hoverFolder:FindFirstChild("Thruster_" .. tostring(index))
		local thruster = if thrusterInst and thrusterInst:IsA("BasePart") then thrusterInst else nil
		local dx = carInst.Position.X - HOVER_CENTER_X
		local dz = carInst.Position.Z - HOVER_CENTER_Z
		local radius = math.max(80, math.sqrt(dx * dx + dz * dz))
		local angle = math.atan2(dz, dx)
		local direction = if index % 2 == 0 then 1 else -1
		local linearSpeed = 24 + (index % 4) * 5
		table.insert(cars, {
			car = carInst,
			thruster = thruster,
			radius = radius,
			baseY = carInst.Position.Y,
			angle = angle,
			angularSpeed = direction * (linearSpeed / radius),
			bobAmplitude = 1.2 + (index % 3) * 0.4,
			bobSpeed = 0.9 + (index % 4) * 0.2,
			bobPhase = index * 0.85,
		})
	end
	return cars
end

local function BuildSearchlights(background: Folder): { SearchlightState }
	local lights: { SearchlightState } = {}
	local slFolder = background:FindFirstChild("SkySearchlights")
	if not slFolder then
		return lights
	end
	local index = 0
	for _, child in slFolder:GetChildren() do
		if not child:IsA("Model") then
			continue
		end
		local cone = child:FindFirstChild("LightCone")
		local lens = child:FindFirstChild("EmitterLens")
		if not cone or not cone:IsA("BasePart") or not lens or not lens:IsA("BasePart") then
			continue
		end
		index += 1
		local pivotPos = lens.Position
		local baseOffset = CFrame.new(pivotPos):Inverse() * cone.CFrame
		table.insert(lights, {
			lightCone = cone,
			pivotPos = pivotPos,
			baseOffset = baseOffset,
			yawAmplitude = math.rad(16 + (index % 3) * 3),
			pitchAmplitude = math.rad(6 + (index % 2) * 3),
			yawSpeed = 0.28 + (index % 4) * 0.05,
			pitchSpeed = 0.41 + (index % 3) * 0.06,
			phase = index * 1.15,
		})
	end
	return lights
end

function Controller.new(): Controller
	return setmetatable({
		scope = nil,
		monorail = nil,
		hoverCars = {},
		searchlights = {},
		elapsed = 0,
	}, Controller)
end

function Controller.Init(self: Controller): ()
	if self.scope then
		return
	end
	local scope = LifecycleTool.new()
	self.scope = scope

	scope:Spawn(function(): ()
		local background = workspace:WaitForChild("CyberpunkBackground", 10)
		if self.scope ~= scope then
			return
		end
		if not background or not background:IsA("Folder") then
			warn("[ClientLobbyCyberpunkEffects] Workspace.CyberpunkBackground not found")
			return
		end

		self.monorail = BuildMonorailState(background)
		self.hoverCars = BuildHoverCars(background)
		self.searchlights = BuildSearchlights(background)

		scope:Connect(RunService.Heartbeat:Connect(function(dt: number): ()
			self.elapsed += dt
			local t = self.elapsed

			local mono = self.monorail
			if mono and mono.train.Parent then
				mono.distance = (mono.distance + MONORAIL_SPEED * dt) % MONORAIL_TOTAL_LENGTH
				local pos, lookDir = SampleMonorailPose(mono.distance)
				local targetCF = CFrame.lookAt(pos, pos + lookDir) * mono.localYawOffset
				mono.train:PivotTo(targetCF)
			end

			for _, state in self.hoverCars do
				if not state.car.Parent then
					continue
				end
				state.angle += state.angularSpeed * dt
				local cosA = math.cos(state.angle)
				local sinA = math.sin(state.angle)
				local posX = HOVER_CENTER_X + state.radius * cosA
				local posZ = HOVER_CENTER_Z + state.radius * sinA
				local posY = state.baseY + math.sin(t * state.bobSpeed + state.bobPhase) * state.bobAmplitude
				local tangentDir = Vector3.new(-sinA, 0, cosA) * (if state.angularSpeed >= 0 then 1 else -1)
				local pos = Vector3.new(posX, posY, posZ)
				local carCF = CFrame.lookAt(pos, pos + tangentDir)
				state.car.CFrame = carCF
				if state.thruster and state.thruster.Parent then
					state.thruster.CFrame = carCF * HOVER_THRUSTER_OFFSET
				end
			end

			for _, light in self.searchlights do
				if not light.lightCone.Parent then
					continue
				end
				local yaw = math.sin(t * light.yawSpeed + light.phase) * light.yawAmplitude
				local pitch = math.sin(t * light.pitchSpeed + light.phase * 1.7) * light.pitchAmplitude
				local swayCF = CFrame.new(light.pivotPos) * CFrame.Angles(pitch, yaw, 0) * light.baseOffset
				light.lightCone.CFrame = swayCF
			end
		end))
	end)
end

function Controller.Destroy(self: Controller): ()
	if self.scope then
		self.scope:Destroy()
		self.scope = nil
	end
	self.monorail = nil
	table.clear(self.hoverCars)
	table.clear(self.searchlights)
end

return Controller
