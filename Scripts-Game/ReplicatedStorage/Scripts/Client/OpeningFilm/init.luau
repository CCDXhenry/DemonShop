-- 游戏开场：独立播放、超时回收、电影字幕和仅 Studio 生效的逐镜调试。
--!strict
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local me = Players.LocalPlayer
local Actors = require(script.OpeningActors)
local Camera = require(script.OpeningCamera)
local Effects = require(script.OpeningEffects)
local Audio = require(script.OpeningAudio)
local Texts = require(RS.Scripts.Shared.GameTexts).Opening
local Translator = require(RS.Core.Scripts.Client.TranslationTool)
local Fit = require(script.Parent.UIManager.TextFitting)
local ease = Actors.ease
local studio = Run:IsStudio()
local finish = assert(RS:WaitForChild("FinishOpening", 10), "Opening assets missing") :: RemoteEvent
local function start(gui: ScreenGui): () -> ()
	local alive = true
	local stop: (() -> ())? = nil
	local count = 0
	local debugOpen = false
	local function play()
		if stop or not alive then
			return
		end
		local camera = workspace.CurrentCamera :: Camera
		local kind, cf, fov, focus = camera.CameraType, camera.CFrame, camera.FieldOfView, camera.Focus
		local undo: { () -> () } = {}
		local function clean(cb: () -> ())
			table.insert(undo, cb)
		end
		local function close()
			if stop ~= close then
				return
			end
			stop = nil
			Run:UnbindFromRenderStep("OpeningFilm")
			CAS:UnbindAction("OpeningBlock")
			CAS:UnbindAction("OpeningSkip")
			for i = #undo, 1, -1 do
				pcall(undo[i])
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
			finish:FireServer()
		end
		stop = close
		local function setup()
			local holder = Instance.new("Folder", workspace)
			holder.Name = "OpeningLocal"
			clean(function()
				holder:Destroy()
			end)
			local canvas = assert(RS.UI:FindFirstChild("OpeningScreenGui")):Clone() :: ScreenGui
			local center = canvas:FindFirstChild("CenterFrame") :: Frame
			local frame: any = center:FindFirstChild("OpeningFrame")
			local hudScale = (gui:FindFirstChild("CenterFrame") :: Frame):FindFirstChildOfClass("UIScale") :: UIScale
			local scaleObject = center:FindFirstChildOfClass("UIScale") :: UIScale
			local wasEnabled = gui.Enabled
			gui.Enabled = false
			scaleObject.Scale = hudScale.Scale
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
			clean(function()
				gui.Enabled = wasEnabled
				if returning and canvas.Parent then
					frame.Skip.Visible = false
					frame.Panel.Visible = false
					frame.Top.Visible = false
					frame.Bottom.Visible = false
					local fade = frame.Fade
					fade.BackgroundTransparency = 0
					game:GetService("TweenService")
						:Create(fade, TweenInfo.new(0.42), { BackgroundTransparency = 1 })
						:Play()
					game:GetService("Debris"):AddItem(canvas, 0.46)
				else
					canvas:Destroy()
				end
			end)
			scaleObject.Scale = hudScale.Scale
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
			local sub1 = formatText(Texts.OpeningVoice1)
			local sub2 = formatText(Texts.OpeningVoice2)
			local lastVoicePart = 0
			text(frame.Title, Texts.OpeningTitle, 120)
			text(frame.Subtitle, Texts.OpeningVoice1, 41)
			text(frame.Skip, Texts.OpeningSkip, 32)
			local pg = me:FindFirstChildOfClass("PlayerGui")
			local hasLoading = pg ~= nil and pg:FindFirstChild("LoadingScreenGui") ~= nil
			local unveilAt: number? = if hasLoading then nil else os.clock()
			local holdDuration = if hasLoading then 0.25 else 0.12
			local skipAt: number? = nil
			local function skip()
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
			local sound = Audio(holder, Texts.OpeningVoice1.source, Texts.OpeningVoice2.source)
			-- 其他玩家可能已开始经营，镜头内只保留剧情替身。
			local masked: { [BasePart]: number } = {}
			local function mask(v: Instance)
				if v:IsA("BasePart") and masked[v] == nil then
					masked[v] = v.LocalTransparencyModifier
					v.LocalTransparencyModifier = 1
				end
			end
			local function watch(char: Model)
				for _, v in char:GetDescendants() do
					mask(v)
				end
				local con = char.DescendantAdded:Connect(mask)
				clean(function()
					con:Disconnect()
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
				for v, value in masked do
					if v.Parent then
						v.LocalTransparencyModifier = value
					end
				end
			end)
			for _, p in Players:GetPlayers() do
				join(p)
			end
			local stage = Instance.new("Folder", holder)
			local cast = Actors.new(stage, count)
			local fx = Effects(holder, cast, camera, clean)
			local t, speed, pace = 0, 1, 1
			local flags: any =
				{ Camera = true, Actors = true, FX = true, Music = true, SFX = true, Voice = true, Bars = true, Subs = true }
			local panel = frame.Panel
			local loop: number? = nil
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
				button("Stop", close)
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
					close()
					task.defer(play)
				end)
				for name in flags do
					button(name, function()
						flags[name] = not flags[name]
						panel[name].TextTransparency = if flags[name] then 0 else 0.65
						if name == "Camera" then
							camera.CameraType = if flags.Camera then Enum.CameraType.Scriptable else kind
						end
					end)
				end
			end
			if studio then
				local command = Instance.new("BindableEvent", holder)
				command.Name = "Preview"
				command.Event:Connect(function(time: number, rate: number)
					t = time
					speed = rate
					debugOpen = false
				end)
			end
			local function poseHold()
				frame.Fade.Position = UDim2.fromOffset(-2000, -1500)
				frame.Fade.Size = UDim2.fromOffset(5920, 4080)
				frame.Fade.BackgroundTransparency = 0
				frame.Skip.Visible = false
				frame.Top.Visible = false
				frame.Bottom.Visible = false
				sound.sample(0, 0, flags)
				if flags.Actors then
					cast.sample(0)
				end
				local soul = fx.sample(0, 22.5, flags.FX)
				if flags.Camera then
					camera.CameraType = Enum.CameraType.Scriptable
					Camera.film(camera, cast, fx, 0, 22.5, soul)
				end
			end
			poseHold()
			local function update(dt: number)
				if
					not canvas.Parent
					or not gui.Parent
					or workspace.CurrentCamera ~= camera
					or (not studio and me:GetAttribute("OpeningActive") == false)
				then
					close()
					return
				end
				scaleObject.Scale = hudScale.Scale
				if skipAt then
					sound.sample(t, 0, flags)
					frame.Fade.ZIndex = 4020
					frame.Fade.BackgroundTransparency = 1 - ease(os.clock() - (skipAt :: number), 0, 0.24)
					if os.clock() - (skipAt :: number) >= 0.24 then
						returning = true
						close()
					end
					return
				end
				if not unveilAt then
					local loadingNow = pg ~= nil and pg:FindFirstChild("LoadingScreenGui") ~= nil
					if loadingNow then
						poseHold()
						return
					end
					unveilAt = os.clock()
				end
				if os.clock() - (unveilAt :: number) < holdDuration then
					poseHold()
					return
				end
				frame.Skip.Visible = true
				frame.Top.Visible = flags.Bars
				frame.Bottom.Visible = flags.Bars
				t += dt * speed
				if t > 1.6 and not stage:GetAttribute("Locked") then
					stage:SetAttribute("Locked", true)
				end
				local ending, voicePart = sound.sample(t, speed, flags)
				if loop and t >= (Camera.cuts[loop + 1] or ending) then
					t = Camera.cuts[loop]
				end
				local titleT = t - ending
				if titleT >= 3.15 then
					returning = true
					close()
					return
				end
				if flags.Actors then
					cast.sample(t)
				end
				local soul = fx.sample(t, ending, flags.FX)
				if flags.Camera then
					camera.CameraType = Enum.CameraType.Scriptable
					Camera.film(camera, cast, fx, t, ending, soul)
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
				if voicePart ~= lastVoicePart then
					lastVoicePart = voicePart
					if voicePart > 0 then
						frame.Subtitle.Text = if voicePart == 1 then sub1 else sub2
						Fit.FitTextLabel(frame.Subtitle, { maxSize = 41 })
					end
				end
				frame.Subtitle.Visible = flags.Subs and voicePart > 0 and titleT < 0
				local alpha = ease(titleT, 0.87, 1.49) * (1 - ease(titleT, 2.65, 3.18))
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
						p.Position = UDim2.fromOffset(960 + math.cos(k) * spread * (120 + 5.8 * i), 540 + height)
						p.BackgroundTransparency = 1
							- ease(titleT, 0.22, 0.48) * (1 - ease(titleT, 2.65, 3.32)) * (0.6 + 0.37 * math.sin(k + titleT * 4))
					end
				end
				if studio then
					panel.Visible = debugOpen
					panel.Status.Text = string.format(
						"%02d / 17   %.2fs   %.2fx   %dP   %s",
						Camera.shot(t),
						t,
						speed,
						#cast.team,
						if loop then "LOOP" else ""
					)
					frame:SetAttribute("Shot", Camera.shot(t))
				end
			end
			Run:BindToRenderStep("OpeningFilm", Enum.RenderPriority.Last.Value, function(dt)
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
	local preview: BindableEvent? = nil
	if studio then
		local ev = Instance.new("BindableEvent", gui)
		ev.Name = "PreviewOpening"
		preview = ev
		ev.Event:Connect(function(n: number)
			if stop then
				stop()
			end
			count = math.clamp(n, 0, 4)
			debugOpen = false
			play()
		end)
	end
	local reset = me.CharacterRemoving:Connect(function()
		if stop then
			stop()
		end
	end)
	if studio then
		CAS:BindAction("OpeningDebug", function(_, state)
			if state == Enum.UserInputState.Begin then
				if stop then
					debugOpen = not debugOpen
				else
					debugOpen = true
					task.defer(play)
				end
			end
			return Enum.ContextActionResult.Sink
		end, false, Enum.KeyCode.J)
	end
	if alive and me:GetAttribute("OpeningActive") ~= false then
		play()
	else
		finish:FireServer()
	end
	return function()
		alive = false
		reset:Disconnect()
		if preview then
			preview:Destroy()
		end
		if studio then
			CAS:UnbindAction("OpeningDebug")
		end
		if stop then
			stop()
		end
	end
end
return start
