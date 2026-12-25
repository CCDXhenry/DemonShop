-- 游戏开场：独立播放、超时回收、电影字幕和仅 Studio 生效的逐镜调试。
--!strict
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local me = Players.LocalPlayer
local Actors = require(script.OpeningActors)
local OpeningCamera = require(script.OpeningCamera)
local Finale = require(script.Finale)
local Effects = require(script.OpeningEffects)
local Audio = require(script.OpeningAudio)
local Texts = require(RS.Scripts.Shared.GameTexts).Opening
local Translator = require(RS.Core.Scripts.Client.TranslationTool)
local Fit = require(script.Parent.UIManager.TextFitting)
local OpeningNet = require(RS.Scripts.Shared.OpeningNet)
local ease = Actors.ease
local studio = Run:IsStudio()
local FINALE_HOLD_TIME = 30
local FINALE_DURATION = 32

type PlayOptions = {
	count: number?,
	flags: { [string]: boolean }?,
	startTime: number?,
	pace: number?,
	paused: boolean?,
	loopShot: number?,
	autoStarted: boolean?,
	autoFinishVictory: boolean?,
}

type BridgeController = {
	getState: () -> { [string]: any },
	replay: () -> (),
	setPaused: (paused: boolean) -> (),
	togglePlay: () -> (),
	seekTime: (targetTime: number) -> (),
	seekShot: (shotIndex: number) -> (),
	setPace: (newPace: number) -> (),
	setLoopShot: (shotIndex: number | boolean | nil) -> (),
	setCastCount: (newCount: number) -> (),
	setFlag: (name: string, value: boolean) -> (),
	setDebugPanelVisible: (visible: boolean) -> (),
}

local DEFAULT_FLAGS: { [string]: boolean } = {
	Camera = true,
	Actors = true,
	FX = true,
	Music = true,
	SFX = true,
	Voice = true,
	Bars = true,
	Subs = true,
}

local function cloneFlags(source: { [string]: boolean }?): { [string]: boolean }
	local result: { [string]: boolean } = {}
	for key, defaultValue in DEFAULT_FLAGS do
		if source and source[key] ~= nil then
			result[key] = source[key] == true
		else
			result[key] = defaultValue
		end
	end
	return result
end

local function start(gui: ScreenGui): () -> ()
	local alive = true
	local stop: ((suppressFinish: boolean?) -> ())? = nil
	local count = 0
	local debugOpen = false
	local activeController: BridgeController? = nil
	local activeFinale = false
	local activeAutoStarted = false
	local victoryMode = false

	local function isLoadingScreenVisible(): boolean
		local playerGui = me:FindFirstChildOfClass("PlayerGui")
		return playerGui ~= nil and playerGui:FindFirstChild("LoadingScreenGui") ~= nil
	end
	local victoryFinaleFinished = Instance.new("BindableEvent")
	victoryFinaleFinished.Name = "VictoryFinaleFinished"
	victoryFinaleFinished.Parent = gui
	local openingFilmFinished = Instance.new("BindableEvent")
	openingFilmFinished.Name = "OpeningFilmFinished"
	openingFilmFinished.Parent = gui
	local closeVictoryFinale = Instance.new("BindableEvent")
	closeVictoryFinale.Name = "CloseVictoryFinale"
	closeVictoryFinale.Parent = gui
	closeVictoryFinale.Event:Connect(function()
		if stop and victoryMode then
			stop()
		end
	end)
	local lastFlags = cloneFlags(nil)
	for _, p in Players:GetPlayers() do
		Actors.prewarm(p.UserId)
	end
	local prewarmAdded = Players.PlayerAdded:Connect(function(p: Player)
		Actors.prewarm(p.UserId)
	end)

	local function play(finale: boolean?, options: PlayOptions?)
		local isFinale = finale == true
		local Camera: typeof(OpeningCamera) = if isFinale then Finale else OpeningCamera
		if stop or not alive then
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			warn("[OpeningFilm] CurrentCamera is nil; aborting cutscene playback")
			if isFinale and options and options.autoFinishVictory == true and victoryFinaleFinished.Parent then
				victoryFinaleFinished:Fire()
			end
			return
		end
		me:SetAttribute("CutsceneActive", true)
		victoryMode = isFinale and options ~= nil and options.autoFinishVictory == true
		if options and options.count ~= nil then
			count = math.clamp(math.floor(options.count), 0, 4)
		end
		activeFinale = isFinale
		activeAutoStarted = if options and options.autoStarted ~= nil then options.autoStarted else false
		local subject = camera.CameraSubject
		local kind, cf, fov, focus = camera.CameraType, camera.CFrame, camera.FieldOfView, camera.Focus
		local undo: { () -> () } = {}
		local victorySettlementOpen = false
		local skipRevealAt: number? = nil
		local suppressFinishOnClose = false
		local function clean(cb: () -> ())
			table.insert(undo, cb)
		end
		local function close(suppressFinish: boolean?)
			if stop ~= close then
				return
			end
			suppressFinishOnClose = suppressFinish == true
			stop = nil
			activeController = nil
			local wasVictory = isFinale and victoryMode
			victoryMode = false
			Run:UnbindFromRenderStep("OpeningFilm")
			CAS:UnbindAction("OpeningBlock")
			CAS:UnbindAction("OpeningSkip")
			for i = #undo, 1, -1 do
				pcall(undo[i])
			end
			me:SetAttribute("CutsceneActive", false)
			if isFinale then
				camera.CFrame = cf
				camera.Focus = focus
				camera.FieldOfView = fov
				if subject and subject.Parent then
					camera.CameraSubject = subject
				end
				if kind == Enum.CameraType.Scriptable or kind == Enum.CameraType.Fixed then
					local char = me.Character
					local hum = char and char:FindFirstChildOfClass("Humanoid")
					if hum then
						camera.CameraSubject = hum
					end
					camera.CameraType = Enum.CameraType.Custom
				else
					camera.CameraType = kind
				end
				if wasVictory and not victorySettlementOpen and victoryFinaleFinished.Parent then
					victoryFinaleFinished:Fire()
				end
				return
			end
			local restoredType = if kind == Enum.CameraType.Fixed or kind == Enum.CameraType.Scriptable
				then Enum.CameraType.Custom
				else kind
			camera.CameraType = restoredType
			local char = me.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			if hum then
				camera.CameraSubject = hum
			end
			camera.FieldOfView = if fov >= 40 and fov <= 100 then fov else 70
			if restoredType == Enum.CameraType.Custom then
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if hrp and hrp:IsA("BasePart") then
					camera.Focus = hrp.CFrame
				end
			else
				camera.CFrame = cf
				camera.Focus = focus
			end
			if not suppressFinishOnClose then
				OpeningNet.FireFinishOpening()
			end
		end
		stop = close
		local function setup()
			local holder = Instance.new("Folder", workspace)
			holder.Name = if isFinale then "FinaleLocal" else "OpeningLocal"
			clean(function()
				holder:Destroy()
			end)
			local wasEnabled = gui.Enabled
			local savedHudVisible: { [GuiObject]: boolean } = {}
			clean(function()
				for obj, prevVisible in savedHudVisible do
					if obj.Parent then
						obj.Visible = prevVisible
					end
				end
				gui.Enabled = wasEnabled
			end)
			local canvas =
				assert(RS.UI:FindFirstChild(if isFinale then "FinaleScreenGui" else "OpeningScreenGui")):Clone() :: ScreenGui
			local center = assert(canvas:FindFirstChild("CenterFrame"), "Missing Opening CenterFrame") :: Frame
			local frame: any = assert(center:FindFirstChild("OpeningFrame"), "Missing OpeningFrame")
			local hudCenter = gui:FindFirstChild("CenterFrame")
			local hudScale = if hudCenter then hudCenter:FindFirstChildOfClass("UIScale") else nil
			local scaleObject = center:FindFirstChildOfClass("UIScale")
			gui.Enabled = false
			if scaleObject and hudScale then
				scaleObject.Scale = hudScale.Scale
			end
			frame.Fade.Position = UDim2.fromOffset(-2000, -1500)
			frame.Fade.Size = UDim2.fromOffset(5920, 4080)
			frame.Fade.BackgroundTransparency = 0
			frame.Skip.Visible = false
			frame.Top.Visible = false
			frame.Bottom.Visible = false
			frame.Title.Visible = false
			frame.Subtitle.Visible = false
			frame.Line.Visible = false
			canvas.DisplayOrder = 500
			canvas.Parent = gui.Parent
			local returning = false
			local function setGameplayHudHidden(hide: boolean)
				if not hide then
					return
				end
				for _, containerName in { "CenterFrame", "OverlayCanvas", "HorrorOverlayCanvas" } do
					local obj = gui:FindFirstChild(containerName)
					if obj and obj:IsA("GuiObject") then
						if savedHudVisible[obj] == nil then
							savedHudVisible[obj] = obj.Visible
						end
						obj.Visible = false
					end
				end
			end
			clean(function()
				if returning and canvas.Parent then
					frame.Title.Visible = false
					if isFinale then
						frame.Relief.Visible = false
					end
					frame.Line.Visible = false
					frame.Subtitle.Visible = false
					frame.Fade.ZIndex = 4020
					frame.Skip.Visible = false
					frame.Panel.Visible = false
					frame.Top.Visible = false
					frame.Bottom.Visible = false
					local fade = frame.Fade
					fade.BackgroundTransparency = 0
					if not isFinale then
						me:SetAttribute("OpeningFadeActive", true)
					end
					local fadeTween = game:GetService("TweenService")
						:Create(fade, TweenInfo.new(0.42), { BackgroundTransparency = 1 })
					local fadeCompleted = false
					local function finishOpeningFade()
						if fadeCompleted then
							return
						end
						fadeCompleted = true
						if canvas.Parent then
							canvas:Destroy()
						end
						if not isFinale then
							me:SetAttribute("OpeningFadeActive", false)
							if not suppressFinishOnClose and alive and openingFilmFinished.Parent then
								openingFilmFinished:Fire()
							end
						end
					end
					fadeTween.Completed:Once(finishOpeningFade)
					task.delay(0.8, finishOpeningFade)
					fadeTween:Play()
				else
					canvas:Destroy()
					if not isFinale then
						me:SetAttribute("OpeningFadeActive", false)
						if not suppressFinishOnClose and alive and openingFilmFinished.Parent then
							openingFilmFinished:Fire()
						end
					end
				end
			end)
			if scaleObject and hudScale then
				scaleObject.Scale = hudScale.Scale
			end
			local prompts = game:GetService("ProximityPromptService")
			local prev = prompts.Enabled
			prompts.Enabled = false
			clean(function()
				prompts.Enabled = prev
			end)
			local function formatText(entry: any): string
				return Translator.FormatByKey(entry.source, entry.key, {})
			end
			local function text(obj: any, entry: any, max: number)
				obj.Text = formatText(entry)
				Fit.FitTextLabel(obj, { maxSize = max })
			end
			local line = if isFinale then Texts.FinaleVoice else Texts.OpeningVoice1
			local sub1 = formatText(line)
			local sub2 = formatText(Texts.OpeningVoice2)
			local lastVoicePart = 0
			text(frame.Title, if isFinale then Texts.FinaleTitle else Texts.OpeningTitle, 120)
			text(frame.Subtitle, line, 41)
			text(frame.Skip, Texts.OpeningSkip, 32)
			local hasLoading = isLoadingScreenVisible()
			local holdDuration = if hasLoading then 0.25 else 0.12
			local unveilAt: number? = if hasLoading
				then nil
				elseif options and options.startTime ~= nil then os.clock() - holdDuration
				else os.clock()
			local function tryUnveilNow()
				if not isLoadingScreenVisible() then
					unveilAt = os.clock() - holdDuration
				end
			end
			local skipAt: number? = nil
			local function skip()
				if victorySettlementOpen then
					return Enum.ContextActionResult.Sink
				end
				if unveilAt and os.clock() - unveilAt >= holdDuration and not skipAt then
					skipAt = os.clock()
				end
				return Enum.ContextActionResult.Sink
			end
			frame.Skip.Activated:Connect(skip)
			CAS:BindActionAtPriority("OpeningSkip", function(_, state)
				if state == Enum.UserInputState.Begin then
					skip()
				end
				return Enum.ContextActionResult.Sink
			end, false, 6000, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
			CAS:BindActionAtPriority("OpeningBlock", function()
				return Enum.ContextActionResult.Sink
			end, false, 5000, unpack(Enum.PlayerActions:GetEnumItems()))
			local sound = Audio.new(holder, isFinale)
			-- 其他玩家可能已开始经营，镜头内只保留剧情替身，同时遮罩打手、店员、白膜零件、附带特效、表情贴图及头顶UI。
			local maskedParts: { [BasePart]: number } = {}
			local maskedDecals: { [Instance]: number } = {}
			local maskedGuis: { [LayerCollector]: boolean } = {}
			local maskedEnabled: { [Instance]: boolean } = {}
			local watchedModels: { [Instance]: boolean } = {}
			local LOCAL_BODY_NAMES: { [string]: boolean } = {
				LocalWhiteBody = true,
				LocalRuneBody = true,
				LocalAltarBody = true,
				LocalBruteCarriedBody = true,
				LocalCageBody = true,
			}
			local function mask(v: Instance)
				if v:IsA("BasePart") then
					if maskedParts[v] == nil then
						maskedParts[v] = v.LocalTransparencyModifier
						v.LocalTransparencyModifier = 1
					end
				elseif v:IsA("Decal") or v:IsA("Texture") then
					if maskedDecals[v] == nil then
						maskedDecals[v] = (v :: any).LocalTransparencyModifier
						;(v :: any).LocalTransparencyModifier = 1
					end
				elseif v:IsA("BillboardGui") or v:IsA("SurfaceGui") then
					local guiObj: LayerCollector = v
					if maskedGuis[guiObj] == nil then
						maskedGuis[guiObj] = guiObj.Enabled
						guiObj.Enabled = false
					end
				elseif
					v:IsA("Highlight")
					or v:IsA("ParticleEmitter")
					or v:IsA("Beam")
					or v:IsA("Trail")
					or v:IsA("Light")
				then
					if maskedEnabled[v] == nil then
						maskedEnabled[v] = (v :: any).Enabled == true
						;(v :: any).Enabled = false
					end
				end
			end
			local function enforceMasks()
				for part in maskedParts do
					if part.Parent then
						part.LocalTransparencyModifier = 1
					end
				end
				for decal in maskedDecals do
					if decal.Parent then
						(decal :: any).LocalTransparencyModifier = 1
					end
				end
				for guiObj in maskedGuis do
					if guiObj.Parent then
						guiObj.Enabled = false
					end
				end
				for inst in maskedEnabled do
					if inst.Parent then
						(inst :: any).Enabled = false
					end
				end
			end
			local function watch(model: Instance)
				if watchedModels[model] then
					return
				end
				watchedModels[model] = true
				for _, v in model:GetDescendants() do
					mask(v)
				end
				local con = model.DescendantAdded:Connect(mask)
				clean(function()
					con:Disconnect()
				end)
			end
			if isFinale then
				local function isMaskedRuntimeChild(child: Instance): boolean
					if child:IsA("Folder") and child.Name == "AutomationAgents" then
						return true
					end
					if child:IsA("Model") then
						return child.Name == "WhiteNPC"
							or child:GetAttribute("AgentRole") ~= nil
							or child:GetAttribute("ItemId") ~= nil
					end
					return false
				end
				local function watchRuntime(runtime: Instance)
					for _, child in runtime:GetChildren() do
						if isMaskedRuntimeChild(child) then
							watch(child)
						end
					end
					local con = runtime.ChildAdded:Connect(function(child: Instance)
						if isMaskedRuntimeChild(child) then
							watch(child)
						end
					end)
					clean(function()
						con:Disconnect()
					end)
				end
				local function maskExtra(v: Instance)
					if v:IsA("Model") and LOCAL_BODY_NAMES[v.Name] then
						watch(v)
					elseif v:IsA("Folder") and v.Name == "GameRuntime" then
						watchRuntime(v)
					end
				end
				for _, v in workspace:GetChildren() do
					maskExtra(v)
				end
				local extra = workspace.ChildAdded:Connect(maskExtra)
				clean(function()
					extra:Disconnect()
				end)
			end
			local function join(p: Player)
				if p.Character then
					watch(p.Character)
				end
				local con = p.CharacterAdded:Connect(watch)
				clean(function()
					con:Disconnect()
				end)
			end
			local added = Players.PlayerAdded:Connect(join)
			clean(function()
				added:Disconnect()
				for v, value in maskedParts do
					if v.Parent then
						v.LocalTransparencyModifier = value
					end
				end
				for v, value in maskedDecals do
					if v.Parent then
						(v :: any).LocalTransparencyModifier = value
					end
				end
				for v, value in maskedGuis do
					if v.Parent then
						v.Enabled = value
					end
				end
				for v, value in maskedEnabled do
					if v.Parent then
						(v :: any).Enabled = value
					end
				end
			end)
			for _, p in Players:GetPlayers() do
				join(p)
			end
			local stage = Instance.new("Folder", holder)
			local cast = Actors.new(stage, count, isFinale)
			local fx = Effects.new(holder, cast, camera, clean)
			if isFinale then
				Finale.setup(holder, cast, fx, clean, frame)
			end
			local pace = if options and options.pace ~= nil then math.clamp(options.pace, 0.1, 4) else 1
			local speed = if options and options.paused then 0 else pace
			local t = if options and options.startTime ~= nil then math.max(0, options.startTime) else 0
			local flags: { [string]: boolean } = cloneFlags(if options then options.flags else lastFlags)
			lastFlags = cloneFlags(flags)
			local panel = frame.Panel
			local hidden = false
			if isFinale then
				text(frame.Restart, Texts.FinaleReplay, 32)
				text(frame.Leave, Texts.FinaleExit, 32)
				text(frame.Hide, Texts.FinaleHide, 32)
				text(frame.Relief, Texts.FinaleTitle, 120)
				frame.Relief.Visible = false
				frame.Restart.Activated:Connect(function()
					t = 0
					speed = pace
					hidden = false
				end)
				frame.Leave.Activated:Connect(function()
					sound.resolve(flags)
					close()
				end)
				frame.Hide.Activated:Connect(function()
					hidden = true
				end)
				local input = game:GetService("UserInputService").InputBegan:Connect(function()
					if hidden then
						hidden = false
					end
				end)
				clean(function()
					input:Disconnect()
				end)
			end
			local loop: number? = if options and options.loopShot ~= nil
				then math.clamp(math.floor(options.loopShot), 1, #Camera.cuts)
				else nil
			local lastSoul: Vector3? = nil
			local function getDuration(): number
				return if isFinale then FINALE_DURATION else Audio.openingEnding + 3.15
			end
			local function applyCameraFlag()
				if flags.Camera then
					camera.CameraType = Enum.CameraType.Scriptable
				else
					local freeType = if kind == Enum.CameraType.Scriptable or kind == Enum.CameraType.Fixed
						then Enum.CameraType.Custom
						else kind
					camera.CameraType = freeType
					if freeType == Enum.CameraType.Custom then
						local char = me.Character
						local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
						if hum then
							camera.CameraSubject = hum
						end
					end
				end
			end
			local function syncFlagButton(name: string)
				local btn = panel:FindFirstChild(name)
				if btn and btn:IsA("TextButton") then
					btn.TextTransparency = if flags[name] then 0 else 0.65
				end
			end
			local function button(n: string, cb: () -> ())
				panel[n].Activated:Connect(cb)
			end
			local function seek(i: number)
				local index = math.clamp(i, 1, #Camera.cuts)
				t = Camera.cuts[index]
				if loop then
					loop = index
				end
			end
			if studio then
				panel.Visible = debugOpen
				for name in DEFAULT_FLAGS do
					syncFlagButton(name)
				end
				button("Stop", function()
					close()
				end)
				button("Replay", function()
					t = 0
					speed = pace
					loop = nil
				end)
				button("Play", function()
					speed = if speed == 0 then pace else 0
				end)
				button("Prev", function()
					seek(Camera.shot(t) - 1)
				end)
				button("Next", function()
					seek(Camera.shot(t) + 1)
				end)
				button("Loop", function()
					loop = if loop then nil else Camera.shot(t)
				end)
				button("Speed", function()
					pace = if pace == 2 then 0.25 else pace * 2
					speed = pace
				end)
				button("Cast", function()
					count = #cast.team % 4 + 1
					close(true)
					task.defer(play, isFinale)
				end)
				for name in DEFAULT_FLAGS do
					button(name, function()
						flags[name] = not flags[name]
						lastFlags[name] = flags[name]
						syncFlagButton(name)
						if name == "Camera" then
							applyCameraFlag()
						end
					end)
				end
			end
			if studio then
				activeController = {
					getState = function()
						local hero = cast.team[1]
						local heroPos = if hero
							then (if isFinale then hero.root.Position else hero.torso.Position)
							else nil
						local dollPos = if cast.doll and cast.doll.torso then cast.doll.torso.Position else nil
						local camPos = camera.CFrame.Position
						local camTarget = if flags.Camera
							then camera.Focus.Position
							else camPos + camera.CFrame.LookVector * 12
						return {
							active = true,
							finale = isFinale,
							autoStarted = activeAutoStarted,
							waitingForLoading = isLoadingScreenVisible() or unveilAt == nil,
							t = t,
							duration = getDuration(),
							shot = Camera.shot(t),
							shotCount = #Camera.cuts,
							cuts = Camera.cuts,
							speed = speed,
							pace = pace,
							paused = speed == 0,
							loopShot = loop,
							castCount = #cast.team,
							requestedCount = count,
							debugPanelVisible = debugOpen,
							flags = cloneFlags(flags),
							camera = {
								pos = camPos,
								target = camTarget,
								fov = camera.FieldOfView,
								cframe = camera.CFrame,
							},
							anchors = {
								hero = heroPos,
								doll = dollPos,
								soul = lastSoul,
							},
						}
					end,
					replay = function()
						tryUnveilNow()
						t = 0
						speed = pace
						loop = nil
					end,
					setPaused = function(paused: boolean)
						tryUnveilNow()
						speed = if paused then 0 else pace
					end,
					togglePlay = function()
						tryUnveilNow()
						speed = if speed == 0 then pace else 0
					end,
					seekTime = function(targetTime: number)
						tryUnveilNow()
						t = math.clamp(targetTime, 0, getDuration())
						if loop then
							loop = Camera.shot(t)
						end
					end,
					seekShot = function(shotIndex: number)
						tryUnveilNow()
						seek(shotIndex)
					end,
					setPace = function(newPace: number)
						pace = math.clamp(newPace, 0.1, 4)
						if speed > 0 then
							speed = pace
						end
					end,
					setLoopShot = function(shotIndex: number | boolean | nil)
						if type(shotIndex) == "number" then
							loop = math.clamp(math.floor(shotIndex), 1, #Camera.cuts)
						elseif shotIndex == true then
							loop = Camera.shot(t)
						else
							loop = nil
						end
					end,
					setCastCount = function(newCount: number)
						local targetCount = math.clamp(math.floor(newCount), 0, 4)
						local savedTime = t
						local savedPace = pace
						local savedPaused = speed == 0
						local savedLoop = loop
						local savedFlags = cloneFlags(flags)
						local savedFinale = isFinale
						local savedAutoStarted = activeAutoStarted
						close(true)
						task.defer(play, savedFinale, {
							count = targetCount,
							startTime = if savedTime > 0 then savedTime else nil,
							pace = savedPace,
							paused = savedPaused,
							loopShot = savedLoop,
							flags = savedFlags,
							autoStarted = savedAutoStarted,
						})
					end,
					setFlag = function(name: string, value: boolean)
						if DEFAULT_FLAGS[name] == nil then
							return
						end
						flags[name] = value == true
						lastFlags[name] = flags[name]
						syncFlagButton(name)
						if name == "Camera" then
							applyCameraFlag()
						end
					end,
					setDebugPanelVisible = function(visible: boolean)
						debugOpen = visible == true
						panel.Visible = debugOpen
					end,
				}
				local command = Instance.new("BindableEvent", holder)
				command.Name = "Preview"
				command.Event:Connect(function(time: number, rate: number, simulated: number?)
					if isFinale and simulated then
						count = math.clamp(math.floor(simulated), 0, 4)
						close(true)
						task.defer(play, true)
						return
					end
					tryUnveilNow()
					t = time
					speed = rate
					debugOpen = false
				end)
			end
			local function poseHold()
				enforceMasks()
				frame.Fade.Position = UDim2.fromOffset(-2000, -1500)
				frame.Fade.Size = UDim2.fromOffset(5920, 4080)
				frame.Fade.BackgroundTransparency = 0
				frame.Skip.Visible = false
				frame.Top.Visible = false
				frame.Bottom.Visible = false
				sound.sample(t, 0, flags)
				if flags.Actors then
					cast.sample(t)
				end
				local endingHint = if isFinale then FINALE_HOLD_TIME else Audio.openingEnding
				local soul = fx.sample(t, endingHint, flags.FX)
				if flags.Camera and stop == close then
					camera.CameraType = Enum.CameraType.Scriptable
					Camera.film(camera, cast, fx, t, endingHint, soul)
				end
				lastSoul = soul
			end
			poseHold()
			local function enterVictorySettlementHold(withSkipReveal: boolean)
				if victorySettlementOpen then
					return
				end
				victorySettlementOpen = true
				t = math.max(t, FINALE_HOLD_TIME)
				CAS:UnbindAction("OpeningSkip")
				frame.Top.Visible = false
				frame.Bottom.Visible = false
				frame.Skip.Visible = false
				frame.Title.Visible = false
				if isFinale then
					frame.Relief.Visible = false
					frame.Restart.Visible = false
					frame.Leave.Visible = false
					frame.Hide.Visible = false
				end
				frame.Line.Visible = false
				frame.Subtitle.Visible = false
				for i = 1, 80 do
					frame["Spark" .. i].Visible = false
				end
				if withSkipReveal then
					skipRevealAt = os.clock()
					frame.Fade.Position = UDim2.fromOffset(-2000, -1500)
					frame.Fade.Size = UDim2.fromOffset(5920, 4080)
					frame.Fade.BackgroundColor3 = Color3.fromRGB(255, 249, 228)
					frame.Fade.BackgroundTransparency = 0
					frame.Fade.Visible = true
				else
					frame.Fade.Visible = false
					canvas.Enabled = false
				end
				setGameplayHudHidden(true)
				gui.Enabled = true
				if victoryFinaleFinished.Parent then
					victoryFinaleFinished:Fire()
				end
			end
			local function update(dt: number)
				if stop ~= close then
					return
				end
				if
					not canvas.Parent
					or not gui.Parent
					or workspace.CurrentCamera ~= camera
					or (not isFinale and not studio and me:GetAttribute("OpeningActive") == false)
				then
					close()
					return
				end
				if scaleObject and hudScale then
					scaleObject.Scale = hudScale.Scale
				end
				if skipAt then
					if victoryMode then
						enforceMasks()
						local elapsed = os.clock() - (skipAt :: number)
						frame.Fade.ZIndex = 4020
						frame.Fade.BackgroundColor3 = Color3.fromRGB(255, 249, 228)
						frame.Fade.BackgroundTransparency = 1 - ease(elapsed, 0, 0.20)
						if elapsed < 0.20 then
							sound.sample(t, 0, flags)
							return
						end
						skipAt = nil
						t = FINALE_HOLD_TIME
						enterVictorySettlementHold(true)
					else
						sound.sample(t, 0, flags)
						frame.Fade.ZIndex = 4020
						frame.Fade.BackgroundTransparency = 1 - ease(os.clock() - (skipAt :: number), 0, 0.24)
						if os.clock() - (skipAt :: number) >= 0.24 then
							returning = true
							close()
						end
						return
					end
				end
				if not unveilAt then
					if isLoadingScreenVisible() then
						poseHold()
						return
					end
					unveilAt = os.clock()
				end
				local avatarWaitLimit = 1.8
				local elapsedSinceUnveil = os.clock() - (unveilAt :: number)
				local waitingAvatar = not (options and options.startTime ~= nil)
					and not cast.isReady()
					and elapsedSinceUnveil < avatarWaitLimit
				if elapsedSinceUnveil < holdDuration or waitingAvatar then
					poseHold()
					return
				end
				frame.Skip.Visible = not victorySettlementOpen
				frame.Top.Visible = flags.Bars and not victorySettlementOpen
				frame.Bottom.Visible = flags.Bars and not victorySettlementOpen
				t += dt * speed
				if isFinale and t >= FINALE_HOLD_TIME and not loop then
					frame.Top.Visible = false
					frame.Bottom.Visible = false
				end
				local ending, voicePart = sound.sample(t, speed, flags)
				if loop and t >= (Camera.cuts[loop + 1] or (if isFinale then FINALE_HOLD_TIME else ending)) then
					t = Camera.cuts[loop]
				end
				local titleT = t - ending
				if not isFinale and speed > 0 and titleT >= 3.15 then
					returning = true
					close()
					return
				end
				enforceMasks()
				if flags.Actors then
					cast.sample(t)
				end
				local soul = fx.sample(t, ending, flags.FX)
				lastSoul = soul
				if flags.Camera and stop == close then
					camera.CameraType = Enum.CameraType.Scriptable
					Camera.film(camera, cast, fx, t, ending, soul)
				end
				if victorySettlementOpen then
					if skipRevealAt then
						local revealElapsed = os.clock() - (skipRevealAt :: number)
						frame.Fade.BackgroundTransparency = ease(revealElapsed, 0, 0.25)
						if revealElapsed >= 0.25 then
							skipRevealAt = nil
							frame.Fade.Visible = false
							canvas.Enabled = false
						end
					end
					return
				end
				local screen = camera.ViewportSize
				local bar = if flags.Bars then math.max(0, (screen.Y - screen.X / 2.35) * 0.5) * ease(t, 0, 0.52) else 0
				local scale = math.max(0.001, center.AbsoluteSize.Y / 1080)
				local y = center.AbsolutePosition.Y / math.max(scale, 0.001)
				frame.Top.Position = UDim2.fromOffset(-2000, -1080 - y + bar / scale)
				frame.Bottom.Position = UDim2.fromOffset(-2000, 1080 + y - bar / scale)
				frame.Fade.Position = UDim2.fromOffset(-2000, -1500)
				frame.Fade.Size = UDim2.fromOffset(5920, 4080)
				frame.Fade.BackgroundTransparency = ease(t, 0, 0.46) * (1 - ease(titleT, -0.1, 0.04))
				if isFinale then
					Finale.fade(frame, t)
				end
				if voicePart ~= lastVoicePart then
					lastVoicePart = voicePart
					if voicePart > 0 then
						frame.Subtitle.Text = if voicePart == 1 then sub1 else sub2
						Fit.FitTextLabel(frame.Subtitle, { maxSize = 41 })
					end
				end
				frame.Subtitle.Visible = flags.Subs and voicePart > 0 and titleT < 0
				local alpha = ease(titleT, 0.87, 1.49) * (1 - ease(titleT, 2.65, 3.18))
				if isFinale then
					alpha = ease(titleT, 0, 0.24)
					local hold = t >= FINALE_HOLD_TIME
					if victoryMode and hold then
						enterVictorySettlementHold(false)
						return
					end
					frame.Skip.Visible = not hold
					for _, btn in { frame.Restart, frame.Leave, frame.Hide } do
						btn.Visible = hold and not hidden and not victoryMode
					end
					frame.Relief.Visible = alpha > 0
					frame.Relief.TextTransparency = 1 - alpha
					frame.Title:FindFirstChildOfClass("UIStroke").Transparency = 1 - alpha
					frame.Relief:FindFirstChildOfClass("UIStroke").Transparency = 1 - alpha
					local bounce = math.sin(math.clamp(titleT, 0, 0.61) * 10.3) * math.exp(-math.max(0, titleT) * 4)
					local titleY = 150 - 42 * bounce
					frame.Title.Position = UDim2.fromOffset(160, titleY)
					frame.Relief.Position = UDim2.fromOffset(160, titleY + 9)
					frame.Title:FindFirstChildOfClass("UIGradient").Offset =
						Vector2.new(math.min(1, (titleT % 5) * 1.7) - 0.5, 0)
				end
				frame.Title.Visible = alpha > 0
				frame.Line.Visible = alpha > 0
				frame.Title.TextTransparency = 1 - alpha
				frame.Line.BackgroundTransparency = 1 - alpha * 0.65
				for i = 1, 80 do
					local p = frame["Spark" .. i]
					p.Visible = titleT > 0.22 and titleT < 3.3
					if p.Visible then
						local k = i * 2.4
						local spread = ease(titleT, 0.3, 1.25) + 0.42 * ease(titleT, 2.5, 3.4)
						local height = math.sin(k * 4) * spread * (145 - 95 * alpha)
						p.Position = UDim2.fromOffset(
							960 + math.cos(k) * spread * (120 + 5.8 * i),
							(if isFinale then 267 else 540) + height
						)
						p.BackgroundTransparency = 1
							- ease(titleT, 0.22, 0.48)
								* (1 - ease(titleT, 2.65, 3.32))
								* (0.6 + 0.37 * math.sin(k + titleT * 4))
					end
				end
				if studio then
					panel.Visible = debugOpen
					panel.Status.Text = string.format(
						"%02d / %02d   %.2fs   %.2fx   %dP   %s",
						Camera.shot(t),
						#Camera.cuts,
						t,
						speed,
						#cast.team,
						if loop then "LOOP" else ""
					)
					frame:SetAttribute("Shot", Camera.shot(t))
				end
			end
			Run:BindToRenderStep("OpeningFilm", Enum.RenderPriority.Last.Value + 100, function(dt)
				local ok, err = pcall(update :: any, dt)
				if not ok then
					warn("[Opening]", err)
					close()
				end
			end)
		end
		local ok, err = pcall(setup :: any)
		if not ok then
			warn("[Opening]", err)
			close()
		end
	end
	local previewFinale = Instance.new("BindableEvent")
	previewFinale.Name = "PreviewFinale"
	previewFinale.Parent = gui
	previewFinale.Event:Connect(function(simulate: number?)
		if stop then
			return
		end
		debugOpen = false
		count = if studio and simulate then math.clamp(math.floor(simulate), 0, 4) else 0
		play(true)
	end)
	local playVictoryFinale = Instance.new("BindableEvent")
	playVictoryFinale.Name = "PlayVictoryFinale"
	playVictoryFinale.Parent = gui
	playVictoryFinale.Event:Connect(function()
		if stop then
			stop()
		end
		debugOpen = false
		count = 0
		play(true, { autoFinishVictory = true })
	end)
	local preview = Instance.new("BindableEvent")
	preview.Name = "PreviewOpening"
	preview.Parent = gui
	preview.Event:Connect(function(simulate: number?)
		if stop then
			stop(true)
		end
		count = if studio and simulate then math.clamp(math.floor(simulate), 0, 4) else 0
		debugOpen = false
		play(false)
	end)
	local reset = me.CharacterRemoving:Connect(function()
		if stop and not victoryMode then
			stop()
		end
	end)
	local studioBridge: BindableFunction? = nil
	if studio then
		local existingBridge = RS:FindFirstChild("_StudioCutsceneBridge")
		if existingBridge then
			existingBridge:Destroy()
		end
		local bridge = Instance.new("BindableFunction")
		bridge.Name = "_StudioCutsceneBridge"
		bridge.Archivable = false
		bridge.OnInvoke = function(action: string, payload: any?): any
			if not alive then
				return { ok = false, message = "OpeningFilm is disposed" }
			end
			if action == "getState" then
				if activeController then
					return activeController.getState()
				end
				local cam = workspace.CurrentCamera
				local camPos = if cam then cam.CFrame.Position else Vector3.zero
				local camTarget = if cam then camPos + cam.CFrame.LookVector * 12 else Vector3.zero
				local camFov = if cam then cam.FieldOfView else 70
				return {
					active = false,
					finale = activeFinale,
					autoStarted = false,
					waitingForLoading = isLoadingScreenVisible(),
					t = 0,
					duration = if activeFinale then FINALE_DURATION else Audio.openingEnding + 3.15,
					shot = 1,
					shotCount = if activeFinale then #Finale.cuts else #OpeningCamera.cuts,
					cuts = if activeFinale then Finale.cuts else OpeningCamera.cuts,
					speed = 1,
					pace = 1,
					paused = false,
					loopShot = nil,
					castCount = count,
					requestedCount = count,
					debugPanelVisible = debugOpen,
					flags = cloneFlags(lastFlags),
					camera = {
						pos = camPos,
						target = camTarget,
						fov = camFov,
						cframe = if cam then cam.CFrame else CFrame.identity,
					},
					anchors = {},
				}
			elseif action == "play" then
				local opts = if type(payload) == "table" then payload else {}
				local targetFinale = opts.finale == true
				if stop then
					stop(true)
				end
				local playOpts: PlayOptions = {
					count = if type(opts.count) == "number" then opts.count else count,
					flags = if type(opts.flags) == "table" then opts.flags else lastFlags,
					startTime = if type(opts.startTime) == "number" then opts.startTime else nil,
					pace = if type(opts.pace) == "number" then opts.pace else nil,
					paused = if type(opts.paused) == "boolean" then opts.paused else nil,
					loopShot = if type(opts.loopShot) == "number" then opts.loopShot else nil,
					autoStarted = false,
				}
				task.defer(play, targetFinale, playOpts)
				return { ok = true }
			elseif action == "stop" then
				if stop then
					stop()
				end
				return { ok = true }
			elseif action == "setCastCount" and type(payload) == "number" then
				if activeController then
					activeController.setCastCount(payload)
				else
					count = math.clamp(math.floor(payload), 0, 4)
				end
				return { ok = true }
			elseif action == "setFlag" and type(payload) == "table" then
				local name = payload.name
				local value = payload.value == true
				if type(name) == "string" and DEFAULT_FLAGS[name] ~= nil then
					if activeController then
						activeController.setFlag(name, value)
					else
						lastFlags[name] = value
					end
				end
				return { ok = true }
			elseif action == "setDebugPanelVisible" then
				debugOpen = payload == true
				if activeController then
					activeController.setDebugPanelVisible(debugOpen)
				end
				return { ok = true }
			end

			if not activeController then
				return { ok = false, message = "No active cutscene" }
			end

			if action == "replay" then
				activeController.replay()
			elseif action == "setPaused" then
				activeController.setPaused(payload == true)
			elseif action == "togglePlay" then
				activeController.togglePlay()
			elseif action == "seekTime" and type(payload) == "number" then
				activeController.seekTime(payload)
			elseif action == "seekShot" and type(payload) == "number" then
				activeController.seekShot(payload)
			elseif action == "setPace" and type(payload) == "number" then
				activeController.setPace(payload)
			elseif action == "setLoopShot" then
				activeController.setLoopShot(payload)
			else
				return { ok = false, message = "Unknown action" }
			end
			return { ok = true }
		end
		bridge.Parent = RS
		studioBridge = bridge
	end
	if studio then
		CAS:BindAction("OpeningDebug", function(_, state)
			if state == Enum.UserInputState.Begin then
				if stop then
					debugOpen = not debugOpen
					if activeController then
						activeController.setDebugPanelVisible(debugOpen)
					end
				else
					debugOpen = true
					task.defer(play)
				end
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.J)
	end
	local function fireOpeningFinishedDeferred()
		task.defer(function()
			if alive and openingFilmFinished.Parent then
				openingFilmFinished:Fire()
			end
		end)
	end
	local openingActiveConn = me:GetAttributeChangedSignal("OpeningActive"):Connect(function()
		if alive and not victoryMode and stop and me:GetAttribute("OpeningActive") == false then
			stop()
		end
	end)
	local startupMode = if studio then RS:GetAttribute("_StudioCutsceneStartupMode") else nil
	if alive and startupMode == "skip" then
		OpeningNet.FireFinishOpening()
		fireOpeningFinishedDeferred()
	elseif alive and startupMode == "finale" then
		OpeningNet.FireFinishOpening()
		fireOpeningFinishedDeferred()
		play(true, { autoStarted = true })
	elseif alive and me:GetAttribute("OpeningActive") ~= false then
		play(false, { autoStarted = true })
	else
		OpeningNet.FireFinishOpening()
		fireOpeningFinishedDeferred()
	end
	return function()
		alive = false
		openingActiveConn:Disconnect()
		prewarmAdded:Disconnect()
		reset:Disconnect()
		previewFinale:Destroy()
		playVictoryFinale:Destroy()
		victoryFinaleFinished:Destroy()
		openingFilmFinished:Destroy()
		closeVictoryFinale:Destroy()
		if preview then
			preview:Destroy()
		end
		if studioBridge then
			studioBridge:Destroy()
		end
		if studio then
			CAS:UnbindAction("OpeningDebug")
		end
		if stop then
			stop()
		end
		me:SetAttribute("OpeningFadeActive", false)
		me:SetAttribute("CutsceneActive", false)
	end
end
return start
