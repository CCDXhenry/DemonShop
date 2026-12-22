-- 进场加载界面：在 ReplicatedFirst 接管首屏，跟踪场景、档案和关键下载，并衔接跨场景传送。
--!strict
local startedAt = os.clock()
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local GAME_PLACE_IDS: { [number]: boolean } = {
	[91202462830255] = true, -- 开发环境游戏场景
	[107166315332853] = true, -- 正式环境游戏场景
}
local LOBBY_PLACE_IDS: { [number]: boolean } = {
	[110812537538556] = true, -- 开发环境大厅场景
	[109682318825761] = true, -- 正式环境大厅场景
}
local SKIP_AFTER = 6
local DEADLINE = startedAt + 12
local TIP_INTERVAL = 3.5
local CATCH_UP_TIME = 0.25
local FADE_TIME = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local HUD_READY = "PreloadHudReady"
local CRITICAL_PROGRESS = "PreloadCriticalProgress"
local CRITICAL_DONE = "PreloadCriticalDone"
local TEMPLATE_VERSION = "PreloadTemplateVersion"

type Entry = { source: string, key: string }
type LocalizeLabel = (TextLabel, string, string?, { string }?) -> ()
type ThemeMode = "Game" | "Lobby"
type Screen = {
	center: Frame,
	scale: UIScale,
	gameArtwork: ImageLabel,
	lobbyArtwork: ImageLabel,
	stage: TextLabel,
	percent: TextLabel,
	track: Frame,
	trackStroke: UIStroke?,
	fill: Frame,
	fillGradient: UIGradient?,
	glowBar: Frame?,
	tip: TextLabel,
	skip: TextButton,
	skipScale: UIScale,
	skipStroke: UIStroke?,
	skipText: TextLabel,
}
local LoadModule: (ModuleScript) -> any = require :: any

local function ResolveCurrentTheme(): ThemeMode
	if GAME_PLACE_IDS[game.PlaceId] then
		return "Game"
	end
	if LOBBY_PLACE_IDS[game.PlaceId] then
		return "Lobby"
	end
	return "Lobby"
end

local function ReadColorAttribute(container: Instance, name: string, fallback: Color3): Color3
	local value = container:GetAttribute(name)
	if typeof(value) == "Color3" then
		return value
	end
	return fallback
end

local function WaitForStartupChild(parent: Instance, name: string): Instance?
	return parent:WaitForChild(name, math.max(0, DEADLINE - os.clock()))
end

local function ReadScreen(gui: ScreenGui): Screen?
	local center = gui:FindFirstChild("CenterFrame")
	local backdrop = gui:FindFirstChild("BackdropFrame")
	if not center or not center:IsA("Frame") or not backdrop or not backdrop:IsA("Frame") then
		return nil
	end
	local scale = center:FindFirstChildOfClass("UIScale")
	local artwork = center:FindFirstChild("ArtworkGroup")
	local gameArtwork = if artwork then artwork:FindFirstChild("GameArtworkImage") else nil
	local lobbyArtwork = if artwork then artwork:FindFirstChild("LobbyArtworkImage") else nil
	local group = center:FindFirstChild("ProgressGroup")
	local skip = center:FindFirstChild("SkipButton")
	local tip = center:FindFirstChild("TipLabel")
	if not scale or not artwork or not artwork:IsA("Frame")
		or not gameArtwork or not gameArtwork:IsA("ImageLabel")
		or not lobbyArtwork or not lobbyArtwork:IsA("ImageLabel")
		or not group or not skip or not skip:IsA("TextButton")
		or not tip or not tip:IsA("TextLabel")
	then
		return nil
	end
	local skipText = skip:FindFirstChild("ButtonText")
	local skipScale = skip:FindFirstChildOfClass("UIScale")
	local skipStroke = skip:FindFirstChildOfClass("UIStroke")
	local stage = group:FindFirstChild("StageLabel")
	local percent = group:FindFirstChild("PercentLabel")
	local track = group:FindFirstChild("ProgressBarBg")
	local fill = if track then track:FindFirstChild("ProgressFill") else nil
	if not stage or not stage:IsA("TextLabel") or not percent or not percent:IsA("TextLabel")
		or not track or not track:IsA("Frame")
		or not fill or not fill:IsA("Frame")
		or not skipText or not skipText:IsA("TextLabel") or not skipScale
	then
		return nil
	end
	local trackStroke = track:FindFirstChildOfClass("UIStroke")
	local fillGradient = fill:FindFirstChildOfClass("UIGradient")
	local glowChild = fill:FindFirstChild("GlowBar")
	local glowBar = if glowChild and glowChild:IsA("Frame") then glowChild else nil
	return {
		center = center,
		scale = scale,
		gameArtwork = gameArtwork,
		lobbyArtwork = lobbyArtwork,
		stage = stage,
		percent = percent,
		track = track,
		trackStroke = trackStroke,
		fill = fill,
		fillGradient = fillGradient,
		glowBar = glowBar,
		tip = tip,
		skip = skip,
		skipScale = skipScale,
		skipStroke = skipStroke,
		skipText = skipText,
	}
end

local function ApplyTheme(targetGui: ScreenGui, targetScreen: Screen, theme: ThemeMode): ()
	targetScreen.gameArtwork.Visible = theme == "Game"
	targetScreen.gameArtwork.ImageTransparency = 0
	targetScreen.lobbyArtwork.Visible = theme == "Lobby"
	targetScreen.lobbyArtwork.ImageTransparency = 0

	targetScreen.track.BackgroundColor3 = ReadColorAttribute(targetGui, theme .. "TrackBgColor", targetScreen.track.BackgroundColor3)
	if targetScreen.trackStroke then
		targetScreen.trackStroke.Color = ReadColorAttribute(targetGui, theme .. "TrackStrokeColor", targetScreen.trackStroke.Color)
	end
	if targetScreen.fillGradient then
		local startColor = ReadColorAttribute(targetGui, theme .. "FillStartColor", Color3.fromRGB(232, 28, 56))
		local endColor = ReadColorAttribute(targetGui, theme .. "FillEndColor", Color3.fromRGB(255, 132, 42))
		targetScreen.fillGradient.Color = ColorSequence.new(startColor, endColor)
	end
	if targetScreen.glowBar then
		targetScreen.glowBar.BackgroundColor3 = ReadColorAttribute(targetGui, theme .. "GlowColor", targetScreen.glowBar.BackgroundColor3)
	end
	targetScreen.stage.TextColor3 = ReadColorAttribute(targetGui, theme .. "StageTextColor", targetScreen.stage.TextColor3)
	targetScreen.tip.TextColor3 = ReadColorAttribute(targetGui, theme .. "TipTextColor", targetScreen.tip.TextColor3)
	targetScreen.skip.BackgroundColor3 = ReadColorAttribute(targetGui, theme .. "SkipBgColor", targetScreen.skip.BackgroundColor3)
	if targetScreen.skipStroke then
		targetScreen.skipStroke.Color = ReadColorAttribute(targetGui, theme .. "SkipStrokeColor", targetScreen.skipStroke.Color)
	end
end

-- 先捕获引擎传入的界面，再等待 PlayerGui，避免错过接管时机。
local arrivedOk, arrived = pcall(function()
	return TeleportService:GetArrivingTeleportGui()
end)
local player = Players.LocalPlayer
local template = WaitForStartupChild(script.Parent, "LoadingScreenGui")
local playerGui = WaitForStartupChild(player, "PlayerGui")
if not playerGui or not template or not template:IsA("ScreenGui") then
	warn("[PreloadClient] Loading screen template or PlayerGui unavailable")
	return
end

local currentTheme: ThemeMode = ResolveCurrentTheme()
local teleportTheme: ThemeMode = if currentTheme == "Lobby" then "Game" else "Lobby"

local teleportGui = template:Clone()
local teleportScreen = ReadScreen(teleportGui)
if not teleportScreen then
	teleportGui:Destroy()
	warn("[PreloadClient] Invalid loading screen template")
	return
end
ApplyTheme(teleportGui, teleportScreen, teleportTheme)
teleportScreen.percent.Text = "0%"
teleportScreen.fill.Size = UDim2.fromScale(0, 1)
teleportScreen.fill.Visible = false
teleportScreen.skip.Visible = false
teleportScreen.skip.Active = false
teleportScreen.skip.Interactable = false
teleportScreen.skipScale.Scale = 1

local arrivingGui = if arrivedOk and typeof(arrived) == "Instance" and arrived:IsA("ScreenGui")
	and arrived.Name == template.Name and arrived:GetAttribute(TEMPLATE_VERSION) == template:GetAttribute(TEMPLATE_VERSION)
	then arrived else nil
local gui = if arrivingGui and ReadScreen(arrivingGui) then arrivingGui else template:Clone()
local screen = assert(ReadScreen(gui))
ApplyTheme(gui, screen, currentTheme)
screen.stage.Text = teleportScreen.stage.Text
screen.stage.AutoLocalize = true
screen.tip.AutoLocalize = false
screen.tip.Text = teleportScreen.tip.Text
screen.percent.Text = "0%"
screen.fill.Size = UDim2.fromScale(0, 1)
screen.fill.Visible = false
screen.skip.Visible = false
screen.skip.Active = false
screen.skip.Interactable = false
screen.skipScale.Scale = 1

local activeScale: UIScale? = screen.scale
local cameraConnection: RBXScriptConnection?
local function BindViewport(): ()
	if cameraConnection then
		cameraConnection:Disconnect()
		cameraConnection = nil
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local function Resize(): ()
		local size = camera.ViewportSize
		if size.X > 1 and size.Y > 1 then
			local scale = math.min(size.X / 1920, size.Y / 1080)
			teleportScreen.scale.Scale = scale
			if activeScale then
				activeScale.Scale = scale
			end
		end
	end
	Resize()
	cameraConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(Resize)
end

-- 注册副本与进场实例分开，离场时保留最新视口缩放和初始显示状态。
BindViewport()
local viewportConnection = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(BindViewport)
script.Destroying:Once(function()
	viewportConnection:Disconnect()
	if cameraConnection then
		cameraConnection:Disconnect()
	end
end)
gui.Enabled = true
gui.Parent = playerGui
ReplicatedFirst:RemoveDefaultLoadingScreen()
local registered, registerError = pcall(function()
	TeleportService:SetTeleportGui(teleportGui)
end)
if not registered then
	warn("[PreloadClient] Cannot register teleport screen:", registerError)
end
-- 提前预缓存双场景加载插画，确保跨场景传送接管瞬间贴图清晰无闪烁。
task.defer(function()
	pcall(function()
		ContentProvider:PreloadAsync({ teleportScreen.gameArtwork, teleportScreen.lobbyArtwork })
	end)
end)

local function FadeGoals(root: Instance): { [Instance]: { [string]: number } }
	local goals: { [Instance]: { [string]: number } } = {}
	for _, item in root:GetDescendants() do
		if item:IsA("GuiObject") then
			if item:IsA("ImageLabel") and not item.Visible then
				continue
			end
			local properties = { BackgroundTransparency = 1 }
			if item:IsA("TextLabel") or item:IsA("TextButton") then
				properties.TextTransparency = 1
				properties.TextStrokeTransparency = 1
			elseif item:IsA("ImageLabel") then
				properties.ImageTransparency = 1
			end
			goals[item] = properties
		elseif item:IsA("UIStroke") then
			goals[item] = { Transparency = 1 }
		end
	end
	return goals
end

local connections: { RBXScriptConnection } = {}
local function Keep(connection: RBXScriptConnection): ()
	table.insert(connections, connection)
end

local targetProgress = 0
local displayedProgress = 0
local percentShown = 0
local completionTime: number? = nil
local fading = false
local closed = false
local currentStage = "PreloadLoadingWorld"
local entries: { [string]: Entry }? = nil
local localize: LocalizeLabel? = nil
local tipKeys = { "PreloadTip01", "PreloadTip02", "PreloadTip03" }
local tipIndex = 0

local function UpdateText(label: TextLabel, key: string): ()
	local entry = if entries then entries[key] else nil
	if not entry or closed then
		return
	end
	label.AutoLocalize = false
	local translate = localize
	if translate then
		-- 无占位符的键同样传入空参数表，让 TranslationTool 使用 FormatByKey。
		translate(label, entry.source, entry.key, {})
	else
		label.Text = entry.source
	end
end

local function SetStage(stage: string): ()
	if currentStage ~= stage then
		currentStage = stage
		UpdateText(screen.stage, stage)
	end
end

local function ShowProgress(progress: number): ()
	displayedProgress = progress
	screen.fill.Visible = progress > 0
	screen.fill.Size = UDim2.fromScale(progress, 1)
	local percent = math.floor(progress * 100)
	if percent ~= percentShown then
		percentShown = percent
		screen.percent.Text = string.format("%d%%", percent)
	end
end

local function CloseScreen(): ()
	if closed then
		return
	end
	closed = true
	activeScale = nil
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	gui:Destroy()
end
script.Destroying:Once(CloseScreen)

-- 加载界面默认立即播放 SoundService.BGMDay，并命名为 ActiveBGM 供 GameSoundTool 无缝接管。
task.defer(function()
	local bgmDay = WaitForStartupChild(SoundService, "BGMDay")
	if closed or SoundService:FindFirstChild("ActiveBGM") then
		return
	end
	if bgmDay and bgmDay:IsA("Sound") and bgmDay.SoundId ~= "" then
		local sound = bgmDay:Clone()
		sound.Name = "ActiveBGM"
		sound.Looped = true
		sound:SetAttribute("BGMTemplateName", "BGMDay")
		local groups = SoundService:FindFirstChild("SoundGroups")
		local bgmGroup = if groups then groups:FindFirstChild("BGM") else nil
		if bgmGroup and bgmGroup:IsA("SoundGroup") then
			sound.SoundGroup = bgmGroup
		end
		sound.Parent = SoundService
		sound:Play()
	end
end)

local function FadeOut(): ()
	if fading then
		return
	end
	fading = true
	screen.skip.Active = false
	screen.skip.Interactable = false
	for item, properties in FadeGoals(gui) do
		TweenService:Create(item, FADE_TIME, properties):Play()
	end
	task.delay(FADE_TIME.Time, CloseScreen)
end

local function Finish(now: number, skip: boolean): ()
	if completionTime or closed then
		return
	end
	completionTime = now
	screen.skip.Active = false
	screen.skip.Interactable = false
	SetStage("PreloadReady")
	targetProgress = 1
	if skip then
		ShowProgress(1)
		FadeOut()
	end
end

local function RefreshReadiness(): ()
	if completionTime then
		return
	end
	local worldReady = game:IsLoaded()
	local hudReady = player:GetAttribute(HUD_READY) == true
	local criticalDone = player:GetAttribute(CRITICAL_DONE) == true
	local reported = player:GetAttribute(CRITICAL_PROGRESS)
	local criticalProgress = if criticalDone then 1
		elseif typeof(reported) == "number" and reported == reported then math.clamp(reported, 0, 1)
		else 0
	targetProgress = math.max(targetProgress, (if worldReady then 0.20 else 0) + (if hudReady then 0.25 else 0) + 0.55 * criticalProgress)
	if worldReady and hudReady and criticalDone then
		Finish(os.clock(), false)
	elseif worldReady then
		SetStage(if hudReady then "PreloadLoadingAssets" else "PreloadSyncingProfile")
	end
end

local function ShowSkip(): ()
	local buttonOpacity = screen.skip.BackgroundTransparency
	local textOpacity = screen.skipText.TextTransparency
	screen.skip.BackgroundTransparency = 1
	screen.skipText.TextTransparency = 1
	local border = screen.skip:FindFirstChildOfClass("UIStroke")
	local fadeIn = TweenInfo.new(0.2)
	if border then
		local borderOpacity = border.Transparency
		border.Transparency = 1
		TweenService:Create(border, fadeIn, { Transparency = borderOpacity }):Play()
	end
	screen.skip.Visible = true
	screen.skip.Active = true
	screen.skip.Interactable = true
	TweenService:Create(screen.skip, fadeIn, { BackgroundTransparency = buttonOpacity }):Play()
	TweenService:Create(screen.skipText, fadeIn, { TextTransparency = textOpacity }):Play()
end

local function AnimateSkip(scale: number): ()
	if screen.skip.Active and screen.skip:GetAttribute("HasInteractionEffect") == true then
		TweenService:Create(screen.skipScale, TweenInfo.new(0.12), { Scale = scale }):Play()
	end
end

Keep(screen.skip.MouseEnter:Connect(function() AnimateSkip(1.04) end))
Keep(screen.skip.MouseLeave:Connect(function() AnimateSkip(1) end))
Keep(screen.skip.MouseButton1Down:Connect(function() AnimateSkip(0.94) end))
Keep(screen.skip.MouseButton1Up:Connect(function() AnimateSkip(1) end))
Keep(screen.skip.Activated:Connect(function()
	local now = os.clock()
	if screen.skip.Active and game:IsLoaded() and now - startedAt >= SKIP_AFTER then
		Finish(now, true)
	end
end))

Keep(game.Loaded:Connect(RefreshReadiness))
for _, attribute in { HUD_READY, CRITICAL_PROGRESS, CRITICAL_DONE } do
	Keep(player:GetAttributeChangedSignal(attribute):Connect(RefreshReadiness))
end
RefreshReadiness()

local nextTipAt = startedAt
Keep(RunService.RenderStepped:Connect(function(dt)
	if fading then
		return
	end
	local now = os.clock()
	if not completionTime and now >= DEADLINE then
		warn("[PreloadClient] Startup timed out", "world", game:IsLoaded(), "HUD", player:GetAttribute(HUD_READY),
			"critical progress", player:GetAttribute(CRITICAL_PROGRESS))
		Finish(now, false)
	end
	if completionTime and (now - completionTime >= CATCH_UP_TIME or displayedProgress >= 0.99) then
		ShowProgress(1)
		FadeOut()
		return
	end
	if not completionTime then
		if not screen.skip.Visible and now - startedAt >= SKIP_AFTER and game:IsLoaded() then
			ShowSkip()
		end
		if entries and now >= nextTipAt then
			tipIndex = tipIndex % #tipKeys + 1
			UpdateText(screen.tip, tipKeys[tipIndex])
			nextTipAt = now + TIP_INTERVAL
		end
	end
	if displayedProgress < targetProgress then
		ShowProgress(displayedProgress + (targetProgress - displayedProgress) * (1 - math.exp(-18 * dt)))
	end
end))

local function FindStartupModule(parent: Instance?, name: string): ModuleScript?
	local child = if parent then WaitForStartupChild(parent, name) else nil
	return if child and child:IsA("ModuleScript") then child else nil
end

task.defer(function()
	local scripts = WaitForStartupChild(ReplicatedStorage, "Scripts")
	local shared = if scripts then WaitForStartupChild(scripts, "Shared") else nil
	local textsModule = FindStartupModule(shared, "GameTexts")
	if textsModule and not closed then
		local ok, texts = pcall(LoadModule, textsModule)
		if ok and not closed then
			entries = texts.Preload
			UpdateText(screen.stage, currentStage)
		end
	end
end)

task.defer(function()
	local core = WaitForStartupChild(ReplicatedStorage, "Core")
	local scripts = if core then WaitForStartupChild(core, "Scripts") else nil
	local client = if scripts then WaitForStartupChild(scripts, "Client") else nil
	local module = FindStartupModule(client, "TranslationTool")
	if module and not closed then
		local ok, translation = pcall(LoadModule, module)
		if ok and not closed then
			localize = translation.CustomAutoLocalizeTextLabel
			UpdateText(screen.stage, currentStage)
			if tipIndex > 0 then
				UpdateText(screen.tip, tipKeys[tipIndex])
			end
		end
	end
end)

task.defer(function()
	local scripts = WaitForStartupChild(ReplicatedStorage, "Scripts")
	local client = if scripts then WaitForStartupChild(scripts, "Client") else nil
	local manager = FindStartupModule(client, "UIManager")
	local module = FindStartupModule(manager, "TextFitting")
	if not module or closed then
		return
	end
	local ok, fitting = pcall(LoadModule, module)
	if ok and not closed then
		local brand = screen.center:FindFirstChild("BrandGroup")
		local labels: { TextLabel } = { screen.stage, screen.percent, screen.skipText }
		if brand and brand:IsA("GuiObject") and brand.Visible then
			for _, name in { "TitleLabel", "SubtitleLabel" } do
				local label = brand:FindFirstChild(name)
				if label and label:IsA("TextLabel") then
					table.insert(labels, label)
				end
			end
		end
		for _, label in labels do
			Keep(label:GetPropertyChangedSignal("ContentText"):Connect(function()
				fitting.FitTextLabel(label)
			end))
			fitting.FitTextLabel(label)
		end
	end
end)

-- 等初始复制结束再探测大厅，避免把尚未复制到客户端的游戏调度器判成缺失。
task.defer(function()
	if GAME_PLACE_IDS[game.PlaceId] then
		return
	end
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	local scripts = ReplicatedStorage:FindFirstChild("Scripts")
	local client = if scripts then scripts:FindFirstChild("Client") else nil
	if client and client:FindFirstChild("ClientPreloadManager") then
		return
	end

	local roots: { Instance } = {}
	local ui = ReplicatedStorage:FindFirstChild("UI")
	if ui then
		for _, name in { "GameScreenGui", "CreateTeamWindow", "LobbyFrame", "PermanentShopWindow" } do
			local root = ui:FindFirstChild(name)
			if root then
				table.insert(roots, root)
			end
		end
	end
	local sounds = ReplicatedStorage:FindFirstChild("Sounds")
	local uiSounds = if sounds then sounds:FindFirstChild("UI") else nil
	if uiSounds then
		table.insert(roots, uiSounds)
	end

	-- 以模板组的下载终态计数；单组失败不阻止其余下载和界面收尾。
	for index, root in roots do
		local ok, reason = pcall(function()
			ContentProvider:PreloadAsync({ root })
		end)
		if not ok then
			warn("[PreloadClient] Lobby preload failed for", root.Name, reason)
		end
		player:SetAttribute(CRITICAL_PROGRESS, index / #roots)
	end
	player:SetAttribute(CRITICAL_PROGRESS, 1)
	player:SetAttribute(CRITICAL_DONE, true)
end)
