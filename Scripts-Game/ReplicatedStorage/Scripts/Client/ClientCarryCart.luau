-- 客户端搬运拖车：本地正后方平滑跟随与全员车轮自转
--!strict
local Players = game:GetService("Players")

local ClientCarryCart = {}

local wheelAngles: { [Model]: number } = {}
local lastBruteCartPos: { [Model]: Vector3 } = {}
local smoothedRig: Model? = nil
local smoothedLook: Vector3? = nil

local LOOK_DAMPING = 10
local BRUTE_CART_TELEPORT_THRESHOLD = 20

local function FindAutomationFolder(): Instance?
	-- 服务端只在 GameRuntime 下建目录。逐级直查也能立即识别晚创建、重建和整局替换。
	debug.profilebegin("Processing.FindAutomation")
	local runtime = workspace:FindFirstChild("GameRuntime")
	local folder = if runtime then runtime:FindFirstChild("AutomationAgents") else nil
	debug.profileend()
	return folder
end

local function ApplyWheelSpin(rig: Model, cartRoot: BasePart, deltaAngle: number): ()
	if math.abs(deltaAngle) <= 1e-5 then
		return
	end
	local angle = ((wheelAngles[rig] or 0) + deltaAngle) % (math.pi * 2)
	wheelAngles[rig] = angle
	local spinCf = CFrame.Angles(angle, 0, 0)
	for _, child in cartRoot:GetChildren() do
		if child:IsA("Motor6D") and string.sub(child.Name, 1, 11) == "WheelMotor_" then
			child.C1 = spinCf
		end
	end
end

local function HorizontalUnit(v: Vector3, fallback: Vector3): Vector3
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude > 1e-4 then
		return flat.Unit
	end
	return fallback
end

local function StepLocalTrail(dt: number): ()
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		smoothedRig = nil
		smoothedLook = nil
		return
	end
	local character = localPlayer.Character
	local rig = if character then character:FindFirstChild("CarryBackRig") else nil
	if not character or not rig or not rig:IsA("Model") or rig:GetAttribute("CarryMode") ~= "Trail" then
		smoothedRig = nil
		smoothedLook = nil
		return
	end
	local cartRoot = rig.PrimaryPart
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not cartRoot or not hrp or not hrp:IsA("BasePart") then
		return
	end
	local followTarget = hrp:FindFirstChild("CartFollowTarget")
	if not followTarget or not followTarget:IsA("Attachment") then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local hipHeight = if humanoid then humanoid.HipHeight else 2.0
	local groundDrop = hipHeight + hrp.Size.Y * 0.5
	local trailDist = (rig:GetAttribute("TrailDistance") :: number?) or 4.5
	local groundOffset = (rig:GetAttribute("GroundOffset") :: number?) or 0

	local targetLook = HorizontalUnit(hrp.CFrame.LookVector, smoothedLook or Vector3.new(0, 0, -1))
	local currentLook: Vector3
	if smoothedRig ~= rig or not smoothedLook then
		smoothedRig = rig
		currentLook = targetLook
	else
		local baseLook = smoothedLook
		if baseLook:Dot(targetLook) < -0.98 then
			local side = HorizontalUnit(hrp.CFrame.RightVector, Vector3.xAxis)
			baseLook = (baseLook + side * 0.08).Unit
		end
		local alpha = 1 - math.exp(-LOOK_DAMPING * dt)
		local blended = baseLook:Lerp(targetLook, alpha)
		currentLook = if blended.Magnitude > 1e-4 then blended.Unit else targetLook
	end
	smoothedLook = currentLook

	local playerPos = hrp.Position
	local targetY = playerPos.Y - groundDrop + groundOffset
	local desiredPos = Vector3.new(playerPos.X, targetY, playerPos.Z) - currentLook * trailDist
	local desiredCf = CFrame.lookAt(desiredPos, desiredPos + currentLook, Vector3.yAxis)

	if (cartRoot.Position - desiredPos).Magnitude > trailDist * 3.5 or math.abs(cartRoot.Position.Y - targetY) > 12 then
		rig:PivotTo(desiredCf)
	end
	followTarget.WorldCFrame = desiredCf
end

local function StepWheelSpin(dt: number): ()
	for rig in wheelAngles do
		if not rig.Parent then
			wheelAngles[rig] = nil
		end
	end
	for rig in lastBruteCartPos do
		if not rig.Parent then
			lastBruteCartPos[rig] = nil
		end
	end

	for _, player in Players:GetPlayers() do
		local character = player.Character
		local rig = if character then character:FindFirstChild("CarryBackRig") else nil
		if rig and rig:IsA("Model") and rig:GetAttribute("CarryMode") == "Trail" and rig.PrimaryPart then
			local cartRoot = rig.PrimaryPart :: BasePart
			local radius = math.max(0.1, (rig:GetAttribute("WheelRadius") :: number?) or 0.4)
			local forwardSpeed = cartRoot.AssemblyLinearVelocity:Dot(cartRoot.CFrame.LookVector)
			ApplyWheelSpin(rig, cartRoot, forwardSpeed * dt / radius)
		end
	end

	local automationFolder = FindAutomationFolder()
	if automationFolder then
		for _, child in automationFolder:GetChildren() do
			if child:IsA("Model") and child:GetAttribute("CarryMode") == "Trail" and child.PrimaryPart then
				local cartRoot = child.PrimaryPart :: BasePart
				local curCf = cartRoot.CFrame
				local curPos = curCf.Position
				local prevPos = lastBruteCartPos[child]
				lastBruteCartPos[child] = curPos
				if prevPos then
					local forwardDist = (curPos - prevPos):Dot(curCf.LookVector)
					if math.abs(forwardDist) > 1e-4 and math.abs(forwardDist) < BRUTE_CART_TELEPORT_THRESHOLD then
						local radius = math.max(0.1, (child:GetAttribute("WheelRadius") :: number?) or 0.4)
						ApplyWheelSpin(child, cartRoot, forwardDist / radius)
					end
				end
			end
		end
	end
end

function ClientCarryCart.Step(dt: number): ()
	if dt <= 0 then
		return
	end
	local clampedDt = math.min(dt, 0.1)
	StepLocalTrail(clampedDt)
	StepWheelSpin(clampedDt)
end

return ClientCarryCart
