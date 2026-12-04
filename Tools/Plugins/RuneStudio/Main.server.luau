-- DemonShop RuneStudio Studio 插件入口：接入 ProjectToolsBridge_v2，紧凑侧边栏配合 Studio 3D 实景视口交互
--!strict
local CoreGui = game:GetService("CoreGui")
local RunService = game:GetService("RunService")

if RunService:IsRunning() then
	return
end

local Stage3D = require(script.Parent.Preview.Stage3D)
local ThemeHelper = require(script.Parent.UI.ThemeHelper)
local TotemPanel = require(script.Parent.UI.TotemPanel)
local RitualPanel = require(script.Parent.UI.RitualPanel)

local PROJECT_ID = "DemonShop"
local TOOL_ID = "rune-studio"

type InvokeResult = { ok: boolean, isOpen: boolean?, message: string? }
type PointerCb = (Vector3, Vector3, boolean, boolean) -> ()

local existingBridge = CoreGui:FindFirstChild("ProjectToolsBridge_v2")
local bridge = if existingBridge and existingBridge:IsA("Folder") then existingBridge else Instance.new("Folder")
bridge.Name = "ProjectToolsBridge_v2"
bridge.Parent = CoreGui

local endpoint = Instance.new("BindableFunction")
endpoint.Name = "Tool." .. PROJECT_ID .. "." .. TOOL_ID
endpoint:SetAttribute("IsOpen", false)

local active = true
local busy = false
local widget: DockWidgetPluginGui? = nil
local stage: Stage3D.Controller? = nil
local totemPanel: TotemPanel.Panel? = nil
local ritualPanel: RitualPanel.Panel? = nil
local activeTab: "Totem" | "Ritual" = "Totem"
local switchTabFn: (("Totem" | "Ritual", boolean?) -> ())? = nil

-- 3D 视口鼠标工具控制器（显式激活/释放，不抢占常规 Studio 编辑）
local viewportMouse: PluginMouse? = nil
local mouseDown = false
local activePointerCb: PointerCb? = nil
local activeReleaseCb: (() -> ())? = nil
local mouseConns: { RBXScriptConnection } = {}

local function ClearMouseConns(): ()
	for _, conn in mouseConns do
		conn:Disconnect()
	end
	table.clear(mouseConns)
	mouseDown = false
end

local function SetViewportToolActive(
	enabled: boolean,
	onPointer: PointerCb?,
	onRelease: (() -> ())?
): ()
	ClearMouseConns()
	activePointerCb = onPointer
	activeReleaseCb = onRelease
	if not enabled then
		pcall(function()
			plugin:Deactivate()
		end)
		return
	end
	plugin:Activate(true)
	local mouse = plugin:GetMouse()
	viewportMouse = mouse

	table.insert(mouseConns, mouse.Button1Down:Connect(function()
		mouseDown = true
		if activePointerCb and viewportMouse then
			local ray = viewportMouse.UnitRay
			activePointerCb(ray.Origin, ray.Direction, true, false)
		end
	end))
	table.insert(mouseConns, mouse.Button1Up:Connect(function()
		mouseDown = false
	end))
	table.insert(mouseConns, mouse.Button2Down:Connect(function()
		if activePointerCb and viewportMouse then
			local ray = viewportMouse.UnitRay
			activePointerCb(ray.Origin, ray.Direction, false, true)
		end
	end))
	table.insert(mouseConns, mouse.Move:Connect(function()
		if mouseDown and activePointerCb and viewportMouse then
			local ray = viewportMouse.UnitRay
			activePointerCb(ray.Origin, ray.Direction, true, false)
		end
	end))
end

plugin.Deactivation:Connect(function()
	ClearMouseConns()
	activePointerCb = nil
	local rel = activeReleaseCb
	activeReleaseCb = nil
	if rel then
		rel()
	end
end)

local viewportHooks = {
	SetActive = SetViewportToolActive,
}

local function SetOpenState(isOpen: boolean): ()
	if active and endpoint.Parent ~= nil then
		endpoint:SetAttribute("IsOpen", isOpen)
	end
end

local function CreateStudioWidget(): DockWidgetPluginGui
	local widgetInfo = DockWidgetPluginGuiInfo.new(
		Enum.InitialDockState.Right,
		false,
		true,
		390,
		720,
		340,
		460
	)
	local panel = plugin:CreateDockWidgetPluginGuiAsync("DemonShop_RuneStudio_Widget_v2", widgetInfo)
	panel.Title = "DemonShop · 符文与阵法调试"

	local pal = ThemeHelper.GetPalette()

	local container = Instance.new("Frame")
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundColor3 = pal.bg
	container.BorderSizePixel = 0
	container.Parent = panel

	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, -8, 0, 32)
	topBar.Position = UDim2.fromOffset(4, 4)
	topBar.BackgroundColor3 = pal.panel
	topBar.BorderSizePixel = 0
	topBar.Parent = container
	ThemeHelper.Corner(topBar, 6)
	ThemeHelper.Stroke(topBar, pal.border, 1)

	local tabTotemBtn = ThemeHelper.MakeButton(topBar, "🧬 白膜符文", pal.accent, pal.accentText, 24)
	tabTotemBtn.Size = UDim2.new(0.5, -6, 0, 24)
	tabTotemBtn.Position = UDim2.fromOffset(4, 4)

	local tabRitualBtn = ThemeHelper.MakeButton(topBar, "🩸 阵法符文", pal.card, pal.text, 24)
	tabRitualBtn.Size = UDim2.new(0.5, -6, 0, 24)
	tabRitualBtn.Position = UDim2.new(0.5, 2, 0, 4)

	local stg = Stage3D.new()
	stage = stg

	local bodyFrame = Instance.new("Frame")
	bodyFrame.Size = UDim2.new(1, 0, 1, -40)
	bodyFrame.Position = UDim2.fromOffset(0, 40)
	bodyFrame.BackgroundTransparency = 1
	bodyFrame.Parent = container

	local function EnsurePanels(): ()
		if not totemPanel then
			totemPanel = TotemPanel.new(bodyFrame, pal, stg, viewportHooks)
		end
		if not ritualPanel then
			ritualPanel = RitualPanel.new(bodyFrame, pal, stg, viewportHooks)
		end
	end

	local function SwitchTab(nextTab: "Totem" | "Ritual", autoFocus: boolean?): ()
		activeTab = nextTab
		local isTotem = nextTab == "Totem"
		tabTotemBtn.BackgroundColor3 = if isTotem then pal.accent else pal.card
		tabTotemBtn.TextColor3 = if isTotem then pal.accentText else pal.text
		tabRitualBtn.BackgroundColor3 = if not isTotem then pal.accent else pal.card
		tabRitualBtn.TextColor3 = if not isTotem then pal.accentText else pal.text

		if not panel.Enabled then
			return
		end
		EnsurePanels()
		if isTotem then
			if ritualPanel then ritualPanel:Deactivate() end
			if totemPanel then totemPanel:Activate(autoFocus) end
		else
			if totemPanel then totemPanel:Deactivate() end
			if ritualPanel then ritualPanel:Activate(autoFocus) end
		end
	end
	switchTabFn = SwitchTab

	tabTotemBtn.MouseButton1Click:Connect(function()
		SwitchTab("Totem", true)
	end)

	tabRitualBtn.MouseButton1Click:Connect(function()
		SwitchTab("Ritual", true)
	end)

	panel:GetPropertyChangedSignal("Enabled"):Connect(function()
		SetOpenState(panel.Enabled)
		if panel.Enabled then
			SwitchTab(activeTab, true)
		else
			SetViewportToolActive(false, nil, nil)
			if totemPanel then totemPanel:Deactivate() end
			if ritualPanel then ritualPanel:Deactivate() end
			stg:RestoreCamera()
			stg:Clear()
		end
	end)

	return panel
end

endpoint.OnInvoke = function(placeId: number, mode: string?, requestedTab: string?): InvokeResult
	if not active or game.PlaceId ~= placeId or RunService:IsRunning() then
		return { ok = false, message = "工具未处于有效 Edit 上下文" }
	end
	if mode ~= nil and mode ~= "edit" then
		return { ok = false, message = "符文与阵法调试仅支持 Edit 模式" }
	end
	if busy then
		return { ok = true }
	end

	busy = true
	local ok, result = pcall(function(): InvokeResult
		local panel = widget
		if not panel then
			panel = CreateStudioWidget()
			widget = panel
		end
		local nextEnabled: boolean
		if requestedTab == "Totem" or requestedTab == "Ritual" then
			activeTab = requestedTab :: "Totem" | "Ritual"
			nextEnabled = true
		else
			nextEnabled = not (panel :: DockWidgetPluginGui).Enabled
		end
		;(panel :: DockWidgetPluginGui).Enabled = nextEnabled
		if nextEnabled and switchTabFn then
			switchTabFn(activeTab, true)
		end
		SetOpenState(nextEnabled)
		return { ok = true, isOpen = nextEnabled }
	end)
	busy = false

	if not ok then
		warn(string.format("[项目工具] %s.%s: %s", PROJECT_ID, TOOL_ID, tostring(result)))
		return { ok = false, message = "打开符文与阵法调试失败，请查看输出" }
	end
	return result
end

local placeChanged = game:GetPropertyChangedSignal("PlaceId"):Connect(function()
	if widget then
		widget.Enabled = false
	end
	SetOpenState(false)
end)

plugin.Unloading:Connect(function()
	active = false
	placeChanged:Disconnect()
	SetViewportToolActive(false, nil, nil)
	if totemPanel then
		totemPanel:Destroy()
		totemPanel = nil
	end
	if ritualPanel then
		ritualPanel:Destroy()
		ritualPanel = nil
	end
	if stage then
		stage:RestoreCamera()
		stage:Clear()
		stage = nil
	end
	if widget then
		widget:Destroy()
		widget = nil
	end
	endpoint:Destroy()
	if #bridge:GetChildren() == 0 then
		bridge:Destroy()
	end
end)

endpoint.Parent = bridge
