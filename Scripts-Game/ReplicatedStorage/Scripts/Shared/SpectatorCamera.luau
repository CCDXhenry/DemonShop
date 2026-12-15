-- 通用观战相机控制器：提供死亡定格、最近无遮挡智能选点、携带式平滑转场与观战防穿墙遮挡
--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SpectatorOcclusion = require(script.Parent.SpectatorOcclusion)

export type TargetInfo = {
	id: number,
	displayName: string,
	character: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
}

export type StateSnapshot = {
	isSpectating: boolean,
	isDeathHold: boolean,
	currentTarget: TargetInfo?,
	targetCount: number,
}

export type Options = {
	deathHoldSec: number?,
	transitionSec: number?,
	cameraDistanceStuds: number?,
	cameraHeightStuds: number?,
	cameraClearanceStuds: number?,
	refreshIntervalSec: number?,
	enablePopperOcclusion: boolean?,
	getTargets: () -> { TargetInfo },
	getLocalTarget: (() -> TargetInfo?)?,
	canControlCamera: (() -> boolean)?,
	onBeforeEnter: (() -> ())?,
	onStateChanged: ((state: StateSnapshot) -> ())?,
}

export type Controller = {
	Enter: (self: Controller, withDeathHold: boolean?) -> (),
	Exit: (self: Controller, smoothReturn: boolean?) -> (),
	SelectNext: (self: Controller) -> (),
	SelectPrevious: (self: Controller) -> (),
	SelectTarget: (self: Controller, targetId: number) -> (),
	Refresh: (self: Controller) -> (),
	GetState: (self: Controller) -> StateSnapshot,
	Destroy: (self: Controller) -> (),
}

type DeathHoldState = {
	camera: Camera?,
	cframe: CFrame?,
	focus: CFrame?,
	endsAt: number,
	ownsCamera: boolean,
}

local DEFAULT_DEATH_HOLD_SEC = 1.1
local DEFAULT_TRANSITION_SEC = 0.45
local DEFAULT_CAMERA_DISTANCE_STUDS = 12
local DEFAULT_CAMERA_HEIGHT_STUDS = 4.5
local DEFAULT_CAMERA_CLEARANCE_STUDS = 0.8
local DEFAULT_REFRESH_INTERVAL_SEC = 0.25

local SpectatorCamera = {}

local function IsFinitePositive(value: number?): boolean
	return typeof(value) == "number" and value == value and value > 0 and value < math.huge
end

local function IsFiniteNonNegative(value: number?): boolean
	return typeof(value) == "number" and value == value and value >= 0 and value < math.huge
end

local function IsTargetAlive(target: TargetInfo?): boolean
	if target == nil then
		return false
	end
	return target.character.Parent ~= nil
		and target.humanoid.Parent ~= nil
		and target.rootPart.Parent ~= nil
		and target.humanoid.Health > 0
end

local function DefaultGetLocalTarget(): TargetInfo?
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return nil
	end
	local character = localPlayer.Character
	if character == nil or character.Parent == nil then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or rootPart == nil or not rootPart:IsA("BasePart") then
		return nil
	end
	return {
		id = localPlayer.UserId,
		displayName = localPlayer.DisplayName,
		character = character,
		humanoid = humanoid,
		rootPart = rootPart,
	}
end

function SpectatorCamera.CreateController(options: Options): Controller
	local deathHoldSec = if IsFiniteNonNegative(options.deathHoldSec) then options.deathHoldSec :: number else DEFAULT_DEATH_HOLD_SEC
	local transitionSec = if IsFinitePositive(options.transitionSec) then options.transitionSec :: number else DEFAULT_TRANSITION_SEC
	local distanceStuds = if IsFinitePositive(options.cameraDistanceStuds)
		then options.cameraDistanceStuds :: number
		else DEFAULT_CAMERA_DISTANCE_STUDS
	local heightStuds = if IsFiniteNonNegative(options.cameraHeightStuds)
		then options.cameraHeightStuds :: number
		else DEFAULT_CAMERA_HEIGHT_STUDS
	local clearanceStuds = if IsFinitePositive(options.cameraClearanceStuds)
		then options.cameraClearanceStuds :: number
		else DEFAULT_CAMERA_CLEARANCE_STUDS
	local refreshIntervalSec = if IsFinitePositive(options.refreshIntervalSec)
		then options.refreshIntervalSec :: number
		else DEFAULT_REFRESH_INTERVAL_SEC
	local enablePopperOcclusion = options.enablePopperOcclusion ~= false

	local isSpectating = false
	local currentTarget: TargetInfo? = nil
	local lastTargetCount = 0
	local deathHoldState: DeathHoldState? = nil
	local transitionConn: RBXScriptConnection? = nil
	local transitionCamera: Camera? = nil
	local transitionCFrame: CFrame? = nil
	local transitionTargetId: number? = nil
	local deferredTargetId: number? = nil
	local isDestroyed = false

	local function CanControlCamera(): boolean
		if isDestroyed then
			return false
		end
		if options.canControlCamera ~= nil then
			return options.canControlCamera()
		end
		return true
	end

	local function GetLocalTarget(): TargetInfo?
		if options.getLocalTarget ~= nil then
			return options.getLocalTarget()
		end
		return DefaultGetLocalTarget()
	end

	local function GetEligibleTargets(): { TargetInfo }
		local raw = options.getTargets()
		local valid: { TargetInfo } = {}
		for _, target in raw do
			if IsTargetAlive(target) then
				table.insert(valid, target)
			end
		end
		lastTargetCount = #valid
		return valid
	end

	local function FindTargetById(targets: { TargetInfo }, id: number): TargetInfo?
		for _, target in targets do
			if target.id == id then
				return target
			end
		end
		return nil
	end

	local function RefreshOcclusion(): ()
		if not enablePopperOcclusion then
			return
		end
		local active = isSpectating
			and not isDestroyed
			and deathHoldState == nil
			and transitionConn == nil
			and currentTarget ~= nil
			and CanControlCamera()
		SpectatorOcclusion.SetEnabled(active)
	end

	local function NotifyStateChanged(): ()
		if options.onStateChanged ~= nil then
			options.onStateChanged({
				isSpectating = isSpectating,
				isDeathHold = deathHoldState ~= nil,
				currentTarget = currentTarget,
				targetCount = lastTargetCount,
			})
		end
	end

	local function CollectRaycastExclude(targets: { TargetInfo }): { Instance }
		local excludeList: { Instance } = {}
		local localPlayer = Players.LocalPlayer
		if localPlayer ~= nil and localPlayer.Character ~= nil then
			table.insert(excludeList, localPlayer.Character)
		end
		for _, player in Players:GetPlayers() do
			if player.Character ~= nil and not table.find(excludeList, player.Character) then
				table.insert(excludeList, player.Character)
			end
		end
		for _, target in targets do
			if target.character.Parent ~= nil and not table.find(excludeList, target.character) then
				table.insert(excludeList, target.character)
			end
		end
		return excludeList
	end

	local function ComputeClearSpectateCFrame(root: BasePart, excludeList: { Instance }): (CFrame, Vector3, number, boolean)
		local focus = root.Position + Vector3.new(0, 2, 0)
		local look = root.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude < 0.05 then
			flatLook = Vector3.new(0, 0, -1)
		else
			flatLook = flatLook.Unit
		end
		local desired = focus - flatLook * distanceStuds + Vector3.new(0, heightStuds, 0)
		local delta = desired - focus
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = excludeList
		local result = Workspace:Raycast(focus, delta, rayParams)
		local cameraPos = desired
		local isClear = result == nil
		if result ~= nil and delta.Magnitude > 0.05 then
			local travel = math.max(clearanceStuds, result.Distance - clearanceStuds)
			cameraPos = focus + delta.Unit * travel
			isClear = result.Distance >= delta.Magnitude - clearanceStuds
		end
		local dist = math.max(0.5, (cameraPos - focus).Magnitude)
		return CFrame.lookAt(cameraPos, focus), focus, dist, isClear
	end

	local function StopTransition(): ()
		if transitionConn ~= nil then
			transitionConn:Disconnect()
			transitionConn = nil
		end
		transitionCamera = nil
		transitionCFrame = nil
		transitionTargetId = nil
	end

	local function CancelTransition(): ()
		local camera = transitionCamera
		local heldCFrame = transitionCFrame
		StopTransition()
		if camera ~= nil
			and Workspace.CurrentCamera == camera
			and camera.CameraType == Enum.CameraType.Scriptable
			and camera.CFrame == heldCFrame
			and CanControlCamera()
		then
			camera.CameraType = Enum.CameraType.Custom
			local localTarget = GetLocalTarget()
			if localTarget ~= nil then
				camera.CameraSubject = localTarget.humanoid
			end
		end
	end

	local function CancelDeathHold(preserveFrame: boolean?): ()
		local state = deathHoldState
		deathHoldState = nil
		if state ~= nil then
			local camera = state.camera
			if not preserveFrame
				and state.ownsCamera
				and camera ~= nil
				and Workspace.CurrentCamera == camera
				and camera.CameraType == Enum.CameraType.Scriptable
				and camera.CFrame == state.cframe
				and CanControlCamera()
			then
				camera.CameraType = Enum.CameraType.Custom
			end
			state.ownsCamera = false
		end
	end

	local function ApplyCameraSubject(target: TargetInfo): ()
		if deathHoldState ~= nil or transitionConn ~= nil or not IsTargetAlive(target) then
			return
		end
		if not CanControlCamera() then
			deferredTargetId = target.id
			return
		end
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		if camera.CameraType ~= Enum.CameraType.Custom then
			camera.CameraType = Enum.CameraType.Custom
		end
		if camera.CameraSubject ~= target.humanoid then
			camera.CameraSubject = target.humanoid
		end
	end

	local function ClearUnavailableTarget(): ()
		if deathHoldState ~= nil then
			return
		end
		local hadTarget = currentTarget ~= nil
		CancelTransition()
		deferredTargetId = nil
		currentTarget = nil
		local camera = Workspace.CurrentCamera
		if camera ~= nil and CanControlCamera() then
			-- Roblox 会忽略 CameraSubject = nil；用 Terrain 解除已死亡/离开角色的引用。
			camera.CameraSubject = Workspace.Terrain
			camera.CameraType = Enum.CameraType.Scriptable
		end
		RefreshOcclusion()
		if hadTarget then
			NotifyStateChanged()
		end
	end

	local function BeginCameraTransition(target: TargetInfo, targetsForExclude: { TargetInfo }): ()
		if deathHoldState ~= nil or not IsTargetAlive(target) then
			return
		end
		if not CanControlCamera() then
			CancelTransition()
			deferredTargetId = target.id
			return
		end
		deferredTargetId = nil
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		StopTransition()
		RefreshOcclusion()

		local excludeList = CollectRaycastExclude(targetsForExclude)
		local previousCFrame = camera.CFrame
		local originRootCFrame = target.rootPart.CFrame
		local carriedLocalCFrame = originRootCFrame:ToObjectSpace(previousCFrame)
		local started = Workspace:GetServerTimeNow()

		camera.CameraType = Enum.CameraType.Scriptable
		camera.CameraSubject = target.humanoid
		transitionCamera = camera
		transitionCFrame = camera.CFrame
		transitionTargetId = target.id

		local function OnStep(): ()
			if isDestroyed or Workspace.CurrentCamera ~= camera or not CanControlCamera() then
				CancelTransition()
				if not isDestroyed and not CanControlCamera() then
					deferredTargetId = target.id
				end
				return
			end
			if not IsTargetAlive(target) then
				CancelTransition()
				return
			end
			local alpha = math.clamp((Workspace:GetServerTimeNow() - started) / transitionSec, 0, 1)
			local eased = 1 - (1 - alpha) * (1 - alpha) * (1 - alpha)
			local liveCFrame, liveLookAt = ComputeClearSpectateCFrame(target.rootPart, excludeList)
			local carriedCFrame = target.rootPart.CFrame:ToWorldSpace(carriedLocalCFrame)
			camera.CFrame = carriedCFrame:Lerp(liveCFrame, eased)
			transitionCFrame = camera.CFrame
			if alpha >= 1 then
				StopTransition()
				camera.CameraType = Enum.CameraType.Custom
				camera.CameraSubject = target.humanoid
				camera.CFrame = liveCFrame
				camera.Focus = CFrame.new(liveLookAt)
				RefreshOcclusion()
			end
		end

		transitionConn = RunService.RenderStepped:Connect(OnStep)
	end

	local function SelectNearestClearTarget(): ()
		if deathHoldState ~= nil then
			return
		end
		local targets = GetEligibleTargets()
		if #targets == 0 then
			local prevHadTarget = currentTarget ~= nil
			ClearUnavailableTarget()
			if not prevHadTarget then
				NotifyStateChanged()
			end
			return
		end
		local localPlayer = Players.LocalPlayer
		local origin = if localPlayer ~= nil and localPlayer.Character ~= nil
			then localPlayer.Character:GetPivot().Position
			else Vector3.zero
		table.sort(targets, function(a: TargetInfo, b: TargetInfo): boolean
			return (a.rootPart.Position - origin).Magnitude < (b.rootPart.Position - origin).Magnitude
		end)
		local excludeList = CollectRaycastExclude(targets)
		local chosen = targets[1]
		for _, candidate in targets do
			local _, _, _, isClear = ComputeClearSpectateCFrame(candidate.rootPart, excludeList)
			if isClear then
				chosen = candidate
				break
			end
		end
		currentTarget = chosen
		BeginCameraTransition(chosen, targets)
		RefreshOcclusion()
		NotifyStateChanged()
	end

	local function UpdateDeathHoldStep(): ()
		local state = deathHoldState
		if state == nil then
			return
		end
		local camera = state.camera
		local canControl = CanControlCamera()
		if state.ownsCamera and (not canControl or camera == nil or Workspace.CurrentCamera ~= camera or camera.CameraType ~= Enum.CameraType.Scriptable) then
			state.ownsCamera = false
		end
		if state.ownsCamera and camera ~= nil then
			if state.cframe ~= nil then
				camera.CFrame = state.cframe
			end
			if state.focus ~= nil then
				camera.Focus = state.focus
			end
		end
		if os.clock() >= state.endsAt and canControl then
			-- 同帧交接至目标选择与转场，避免插入跟随死亡角色摔落的渲染帧。
			CancelDeathHold(true)
			SelectNearestClearTarget()
		end
	end

	local controller = {} :: Controller

	function controller.Enter(_self: Controller, withDeathHold: boolean?): ()
		if isDestroyed then
			return
		end
		if isSpectating then
			controller:Refresh()
			return
		end
		if options.onBeforeEnter ~= nil then
			options.onBeforeEnter()
		end
		local targets = GetEligibleTargets()
		isSpectating = true
		if withDeathHold == true and deathHoldSec > 0 then
			local camera = Workspace.CurrentCamera
			local state: DeathHoldState = {
				camera = camera,
				cframe = if camera ~= nil then camera.CFrame else nil,
				focus = if camera ~= nil then camera.Focus else nil,
				endsAt = os.clock() + deathHoldSec,
				ownsCamera = false,
			}
			CancelTransition()
			deferredTargetId = nil
			currentTarget = nil
			deathHoldState = state
			if camera ~= nil and CanControlCamera() then
				state.ownsCamera = true
				camera.CameraType = Enum.CameraType.Scriptable
			end
			RefreshOcclusion()
			NotifyStateChanged()
			return
		end
		if #targets == 0 then
			ClearUnavailableTarget()
			NotifyStateChanged()
			return
		end
		SelectNearestClearTarget()
	end

	function controller.Exit(_self: Controller, smoothReturn: boolean?): ()
		if isDestroyed then
			return
		end
		local wasActive = isSpectating or deathHoldState ~= nil or transitionConn ~= nil or currentTarget ~= nil
		local hadCameraControl = isSpectating or (deathHoldState ~= nil and deathHoldState.ownsCamera) or transitionConn ~= nil
		CancelDeathHold()
		StopTransition()
		deferredTargetId = nil
		isSpectating = false
		currentTarget = nil
		lastTargetCount = 0
		SpectatorOcclusion.SetEnabled(false)

		local localTarget = GetLocalTarget()
		if wasActive and localTarget ~= nil then
			if smoothReturn ~= false and CanControlCamera() then
				BeginCameraTransition(localTarget, { localTarget })
			else
				ApplyCameraSubject(localTarget)
			end
		elseif wasActive and (CanControlCamera() or hadCameraControl) then
			local camera = Workspace.CurrentCamera
			if camera ~= nil and camera.CameraType == Enum.CameraType.Scriptable then
				camera.CameraType = Enum.CameraType.Custom
			end
		end
		if wasActive then
			NotifyStateChanged()
		end
	end

	function controller.SelectTarget(_self: Controller, targetId: number): ()
		if isDestroyed or not isSpectating or deathHoldState ~= nil or not CanControlCamera() then
			return
		end
		local targets = GetEligibleTargets()
		local chosen = FindTargetById(targets, targetId)
		if chosen == nil then
			return
		end
		if currentTarget ~= nil and currentTarget.id == targetId and transitionTargetId == targetId then
			return
		end
		currentTarget = chosen
		BeginCameraTransition(chosen, targets)
		RefreshOcclusion()
		NotifyStateChanged()
	end

	local function StepTargetByDelta(delta: number): ()
		if isDestroyed or not isSpectating or deathHoldState ~= nil or not CanControlCamera() then
			return
		end
		local targets = GetEligibleTargets()
		if #targets == 0 then
			ClearUnavailableTarget()
			return
		end
		local currentIdx = 0
		if currentTarget ~= nil then
			for idx, target in targets do
				if target.id == currentTarget.id then
					currentIdx = idx
					break
				end
			end
		end
		local nextIdx: number
		if currentIdx == 0 then
			nextIdx = if delta >= 0 then 1 else #targets
		else
			nextIdx = ((currentIdx - 1 + delta) % #targets) + 1
		end
		local chosen = targets[nextIdx]
		if currentTarget ~= nil and currentTarget.id == chosen.id and transitionConn == nil then
			currentTarget = chosen
			ApplyCameraSubject(chosen)
			RefreshOcclusion()
			NotifyStateChanged()
			return
		end
		currentTarget = chosen
		BeginCameraTransition(chosen, targets)
		RefreshOcclusion()
		NotifyStateChanged()
	end

	function controller.SelectNext(_self: Controller): ()
		StepTargetByDelta(1)
	end

	function controller.SelectPrevious(_self: Controller): ()
		StepTargetByDelta(-1)
	end

	function controller.Refresh(_self: Controller): ()
		if isDestroyed then
			return
		end
		if deathHoldState ~= nil then
			return
		end
		if not isSpectating then
			if deferredTargetId ~= nil and CanControlCamera() then
				local localTarget = GetLocalTarget()
				if localTarget ~= nil and localTarget.id == deferredTargetId then
					BeginCameraTransition(localTarget, { localTarget })
				else
					deferredTargetId = nil
				end
			end
			return
		end

		local targets = GetEligibleTargets()
		if #targets == 0 then
			ClearUnavailableTarget()
			return
		end

		local prevId = if currentTarget ~= nil then currentTarget.id else nil
		local matched = if prevId ~= nil then FindTargetById(targets, prevId) else nil
		if matched == nil then
			SelectNearestClearTarget()
			return
		end

		local humanoidChanged = currentTarget == nil or currentTarget.humanoid ~= matched.humanoid
		currentTarget = matched
		if transitionConn == nil then
			ApplyCameraSubject(matched)
		end
		RefreshOcclusion()
		if humanoidChanged then
			NotifyStateChanged()
		end
	end

	function controller.GetState(_self: Controller): StateSnapshot
		return {
			isSpectating = isSpectating,
			isDeathHold = deathHoldState ~= nil,
			currentTarget = currentTarget,
			targetCount = lastTargetCount,
		}
	end

	local renderConn = RunService.RenderStepped:Connect(function(): ()
		if deathHoldState ~= nil then
			UpdateDeathHoldStep()
		end
	end)

	local elapsed = 0
	local heartbeatConn = RunService.Heartbeat:Connect(function(dt: number): ()
		elapsed += dt
		if elapsed < refreshIntervalSec then
			return
		end
		elapsed = 0
		controller:Refresh()
	end)

	function controller.Destroy(_self: Controller): ()
		if isDestroyed then
			return
		end
		isDestroyed = true
		renderConn:Disconnect()
		heartbeatConn:Disconnect()
		CancelDeathHold()
		StopTransition()
		isSpectating = false
		currentTarget = nil
		lastTargetCount = 0
		deferredTargetId = nil
		SpectatorOcclusion.SetEnabled(false)
	end

	return controller
end

return SpectatorCamera
