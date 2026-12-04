-- 观战防穿墙遮挡工具：仅在观战自由视角期间以原生 Poppercam 替代 Invisicam 透明化更新
--!strict

local Players = game:GetService("Players")

local SpectatorOcclusion = {}

type Invisicam = {
	Cleanup: (Invisicam) -> (),
}
type OcclusionUpdate = (Invisicam, number, CFrame, CFrame) -> (CFrame, CFrame)
type InvisicamClass = {
	Update: OcclusionUpdate,
}
type Poppercam = {
	Enable: (Poppercam, boolean) -> (),
	Update: (Poppercam, number, CFrame, CFrame) -> (CFrame, CFrame),
}

local originalUpdate: OcclusionUpdate? = nil
local lastInvisicam: Invisicam? = nil
local poppercam: Poppercam? = nil
local isEnabled = false
local didWarn = false

local function OnInvisicamUpdate(self: Invisicam, dt: number, cameraFrame: CFrame, focusFrame: CFrame): (CFrame, CFrame)
	local original = originalUpdate
	local resolver = poppercam
	if isEnabled and resolver ~= nil then
		if lastInvisicam ~= self then
			self:Cleanup()
		end
		lastInvisicam = self
		return resolver:Update(dt, cameraFrame, focusFrame)
	end
	lastInvisicam = self
	if original ~= nil then
		return original(self, dt, cameraFrame, focusFrame)
	end
	return cameraFrame, focusFrame
end

local function InstallHook(): boolean
	if originalUpdate ~= nil then
		return true
	end
	local localPlayer = Players.LocalPlayer
	if localPlayer == nil then
		return false
	end
	local playerScripts = localPlayer:FindFirstChild("PlayerScripts")
	local playerModule = if playerScripts ~= nil then playerScripts:FindFirstChild("PlayerModule") else nil
	local cameraModule = if playerModule ~= nil then playerModule:FindFirstChild("CameraModule") else nil
	local invisicamScript = if cameraModule ~= nil then cameraModule:FindFirstChild("Invisicam") else nil
	local poppercamScript = if cameraModule ~= nil then cameraModule:FindFirstChild("Poppercam") else nil
	if invisicamScript == nil
		or poppercamScript == nil
		or not invisicamScript:IsA("ModuleScript")
		or not poppercamScript:IsA("ModuleScript")
	then
		return false
	end

	local ok, result = pcall(function(): boolean
		local invisicamOk, invisicamClass = pcall(require, invisicamScript)
		local poppercamOk, poppercamClass = pcall(require, poppercamScript)
		if not invisicamOk
			or not poppercamOk
			or typeof(invisicamClass) ~= "table"
			or typeof(invisicamClass.Update) ~= "function"
			or typeof(invisicamClass.Cleanup) ~= "function"
			or typeof(poppercamClass) ~= "table"
			or typeof(poppercamClass.new) ~= "function"
		then
			return false
		end
		local resolver = poppercamClass.new()
		if typeof(resolver) ~= "table"
			or typeof(resolver.Update) ~= "function"
			or typeof(resolver.Enable) ~= "function"
		then
			return false
		end
		local class = invisicamClass :: InvisicamClass
		poppercam = resolver :: Poppercam
		originalUpdate = class.Update
		class.Update = OnInvisicamUpdate
		return true
	end)

	if not ok or result ~= true then
		originalUpdate = nil
		poppercam = nil
		if not didWarn then
			didWarn = true
			warn("[SpectatorOcclusion] Native occlusion hook is unavailable: " .. tostring(result))
		end
		return false
	end
	return true
end

function SpectatorOcclusion.SetEnabled(enabled: boolean): ()
	if isEnabled == enabled then
		return
	end
	if not enabled and originalUpdate == nil then
		return
	end
	if not InstallHook() then
		return
	end
	local resolver = poppercam
	if resolver == nil then
		return
	end
	if enabled and lastInvisicam ~= nil then
		lastInvisicam:Cleanup()
	end
	resolver:Enable(enabled)
	isEnabled = enabled
end

function SpectatorOcclusion.IsEnabled(): boolean
	return isEnabled
end

return SpectatorOcclusion
