-- 恐怖模式观战控制条视图：绑定底部观战切换按钮、Q/E/方向键快捷切换与复活倒计时显示
--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Scripts.Shared
local Lifecycle = require(Shared.LifecycleTool)
local ProcessingText = require(script.Parent.Parent.ProcessingTextTool)

local HorrorSpectatorView = {}
HorrorSpectatorView.__index = HorrorSpectatorView

export type View = typeof(setmetatable({} :: {
	scope: Lifecycle.Lifecycle,
	texts: ProcessingText.Controller,
	controls: GuiObject?,
	prevButton: TextButton?,
	nextButton: TextButton?,
	statusText: TextLabel?,
	respawnText: TextLabel?,
	visible: boolean,
	hasTarget: boolean,
	lastTargetName: string?,
	lastRespawnSec: number?,
}, HorrorSpectatorView))

function HorrorSpectatorView.new(gui: ScreenGui, onPrev: () -> (), onNext: () -> ()): View
	local scope = Lifecycle.new()
	local texts = ProcessingText.new()
	local horrorCanvas = gui:FindFirstChild("HorrorOverlayCanvas")
	local controlsNode = if horrorCanvas ~= nil then horrorCanvas:FindFirstChild("SpectatorControls") else nil
	local controls = if controlsNode ~= nil and controlsNode:IsA("GuiObject") then controlsNode else nil

	local prevNode = if controls ~= nil then controls:FindFirstChild("PreviousSpectatorButton") else nil
	local nextNode = if controls ~= nil then controls:FindFirstChild("NextSpectatorButton") else nil
	local statusNode = if controls ~= nil then controls:FindFirstChild("SpectatorStatusText") else nil
	local respawnNode = if controls ~= nil then controls:FindFirstChild("SpectatorRespawnText") else nil

	local prevButton = if prevNode ~= nil and prevNode:IsA("TextButton") then prevNode else nil
	local nextButton = if nextNode ~= nil and nextNode:IsA("TextButton") then nextNode else nil
	local statusText = if statusNode ~= nil and statusNode:IsA("TextLabel") then statusNode else nil
	local respawnText = if respawnNode ~= nil and respawnNode:IsA("TextLabel") then respawnNode else nil

	local self = setmetatable({
		scope = scope,
		texts = texts,
		controls = controls,
		prevButton = prevButton,
		nextButton = nextButton,
		statusText = statusText,
		respawnText = respawnText,
		visible = false,
		hasTarget = false,
		lastTargetName = nil :: string?,
		lastRespawnSec = nil :: number?,
	}, HorrorSpectatorView)

	if prevButton ~= nil then
		scope:Connect(prevButton.Activated:Connect(function(): ()
			if self.visible and self.hasTarget then
				onPrev()
			end
		end))
	end
	if nextButton ~= nil then
		scope:Connect(nextButton.Activated:Connect(function(): ()
			if self.visible and self.hasTarget then
				onNext()
			end
		end))
	end
	scope:Connect(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean): ()
		if processed or not self.visible or not self.hasTarget then
			return
		end
		local code = input.KeyCode
		if code == Enum.KeyCode.Q or code == Enum.KeyCode.Left then
			onPrev()
		elseif code == Enum.KeyCode.E or code == Enum.KeyCode.Right then
			onNext()
		end
	end))

	return self
end

function HorrorSpectatorView.Update(self: View, visible: boolean, targetName: string?, respawnRemainingSec: number?): ()
	self.visible = visible
	local hasTarget = targetName ~= nil and targetName ~= ""
	self.hasTarget = hasTarget

	if self.controls ~= nil and self.controls.Visible ~= visible then
		self.controls.Visible = visible
	end
	if not visible then
		self.lastTargetName = nil
		self.lastRespawnSec = nil
		return
	end

	if self.prevButton ~= nil then
		self.prevButton.Active = hasTarget
		self.prevButton.Interactable = hasTarget
	end
	if self.nextButton ~= nil then
		self.nextButton.Active = hasTarget
		self.nextButton.Interactable = hasTarget
	end

	if self.statusText ~= nil and self.lastTargetName ~= (targetName or "") then
		self.lastTargetName = targetName or ""
		if hasTarget then
			self.texts:Bind(self.statusText, {
				textId = "HorrorSpectatingPlayer",
				args = { targetName :: string },
			})
		else
			self.texts:Bind(self.statusText, { textId = "HorrorSpectateNoTarget" })
		end
	end

	if self.respawnText ~= nil then
		local sec = if respawnRemainingSec ~= nil then math.max(0, math.ceil(respawnRemainingSec)) else nil
		if sec ~= self.lastRespawnSec then
			self.lastRespawnSec = sec
			if sec ~= nil then
				self.texts:Bind(self.respawnText, {
					textId = "HorrorSpectateRespawnShort",
					args = { tostring(sec) },
				})
			else
				self.texts:Clear(self.respawnText)
			end
		end
	end
end

function HorrorSpectatorView.Destroy(self: View): ()
	self.visible = false
	self.hasTarget = false
	if self.controls ~= nil then
		self.controls.Visible = false
	end
	self.scope:Destroy()
	self.texts:Destroy()
end

return HorrorSpectatorView
