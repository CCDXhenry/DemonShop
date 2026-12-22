-- 开场与通关的静态配音、字幕和音效共用镜头时间轴，主 BGM 统一交由 GameSoundTool 唯一仲裁。
--!strict
local Debris = game:GetService("Debris")
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("SoundService")
local SoundTool = require(RS.Scripts.Shared.GameSoundTool)
-- 剪辑后的开场单条配音（Seven_Days_Abyss 裁剪校准版）实际时长与双段字幕时间轴。
local VOICE_START = 23.20
local VOICE_DURATION = 12.44000
local VOICE_END = VOICE_START + VOICE_DURATION
local SECOND_SUBTITLE_START = VOICE_START + 6.010
local OPENING_ENDING = VOICE_END + 0.36
local OPENING_BGM_BASE_VOLUME = 0.42
local OPENING_BGM_DUCK_VOLUME = 0.16
local OPENING_BGM_FADE_IN_END = 0.45
local OPENING_BGM_DUCK_IN_START = VOICE_START - 0.25
local OPENING_BGM_DUCK_IN_END = VOICE_START + 0.20
local OPENING_BGM_DUCK_OUT_START = VOICE_END - 0.15
local OPENING_BGM_DUCK_OUT_END = VOICE_END + 0.35
local OPENING_BGM_FADE_OUT_START = OPENING_ENDING + 2.40
local OPENING_BGM_FADE_OUT_END = OPENING_ENDING + 3.15
local FINALE_START = 6.75
local FINALE_DURATION = 1.64569
local FINALE_ENDING = 28.25

local function lerpNumber(a: number, b: number, alpha: number): number
	return a + (b - a) * math.clamp(alpha, 0, 1)
end

local function computeOpeningBgmVolume(t: number): number
	local volume = OPENING_BGM_BASE_VOLUME
	if t < OPENING_BGM_FADE_IN_END then
		volume *= math.clamp(t / OPENING_BGM_FADE_IN_END, 0, 1)
	end
	if t >= OPENING_BGM_DUCK_IN_START and t < OPENING_BGM_DUCK_IN_END then
		local alpha = (t - OPENING_BGM_DUCK_IN_START) / (OPENING_BGM_DUCK_IN_END - OPENING_BGM_DUCK_IN_START)
		volume = math.min(volume, lerpNumber(OPENING_BGM_BASE_VOLUME, OPENING_BGM_DUCK_VOLUME, alpha))
	elseif t >= OPENING_BGM_DUCK_IN_END and t < OPENING_BGM_DUCK_OUT_START then
		volume = math.min(volume, OPENING_BGM_DUCK_VOLUME)
	elseif t >= OPENING_BGM_DUCK_OUT_START and t < OPENING_BGM_DUCK_OUT_END then
		local alpha = (t - OPENING_BGM_DUCK_OUT_START) / (OPENING_BGM_DUCK_OUT_END - OPENING_BGM_DUCK_OUT_START)
		volume = math.min(volume, lerpNumber(OPENING_BGM_DUCK_VOLUME, OPENING_BGM_BASE_VOLUME, alpha))
	end
	if t >= OPENING_BGM_FADE_OUT_START then
		local alpha = (t - OPENING_BGM_FADE_OUT_START) / (OPENING_BGM_FADE_OUT_END - OPENING_BGM_FADE_OUT_START)
		volume *= 1 - math.clamp(alpha, 0, 1)
	end
	return math.max(0, volume)
end

local cues: { { any } } = {
	{ 1.24, "OpeningDemonEyes" },
	{ 2.89, "OpeningSoulExtract" },
	{ 5.89, "OpeningSoulThreadBreak" },
	{ 7.00, "BodyDrop" },
	{ 8.10, "OpeningSoulMerge" },
	{ 10.24, "OpeningSoulDive" },
	{ 11.92, "OpeningSoulImpact" },
	{ 12.94, "OpeningDollAwaken" },
	{ 12.89, "ChaseHeartbeat", nil, 1.95 },
	{ 16.23, "OpeningDemonEyes" },
	{ 17.30, "OpeningDollEscape" },
	{ 23.08, "ChaseHeartbeat", nil, 1.65 },
	{ 25.46, "OpeningSoulFade" },
	{ 28.51, "OpeningDemonEyes" },
	{ VOICE_START, "OpeningVoice1", "Voice", VOICE_DURATION },
	{ -1, "OpeningTitleReveal" },
}
local finaleCues: { { any } } = {
	{ 0, "FinaleAir", nil, 30 },
	{ 0, "FinaleFoley", nil, 30 },
	{ 0, "AltarLoop", nil, 2.94 },
	{ 3.00, "OpeningSoulMerge" },
	{ 6.10, "OpeningDemonEyes", nil, 1.2 },
	{ FINALE_START, "FinaleVoice", "Voice", FINALE_DURATION },
	{ 9.30, "RitualCollapse", nil, 1.65 },
	{ 12.20, "OpeningSoulImpact" },
	{ 15.10, "OpeningSoulThreadBreak" },
	{ 18.73, "ChaseHeartbeat", nil, 1.58 },
	{ 20.84, "DayAmbience", nil, 6.50 },
	{ 24.99, "OpeningDollEscape", nil, 2.35 },
	{ 28.25, "RitualComplete" },
}
local function new(folder: Folder, finale: boolean?)
	local ending = if finale then FINALE_ENDING else OPENING_ENDING
	local bank: { any } = {}
	local groups = SS:FindFirstChild("SoundGroups")
	local fx = groups and groups:FindFirstChild("SoundEffects") :: SoundGroup?
	local cutsceneLayerActive = false
	folder.Destroying:Once(function()
		if cutsceneLayerActive then
			SoundTool.ClearBGMLayer("Cutscene", {
				fadeOut = 0.20,
				fadeIn = 0.25,
			})
			cutsceneLayerActive = false
		end
	end)
	for _, entry in (if finale then finaleCues else cues) :: any do
		local sound = RS.Sounds:FindFirstChild(entry[2], true)
		if not sound or not sound:IsA("Sound") then
			if entry[3] == "Voice" then
				warn("[Opening] Missing voice template", entry[2])
			end
			continue
		end
		local s = sound:Clone()
		s.SoundGroup = fx
		s.Looped = false
		if entry[3] ~= "Voice" then
			s.Volume = if entry[2] == "OpeningTitleReveal" then 0.32 else 0.52
		end
		s.Parent = folder
		table.insert(bank, { s = s, start = entry[1], kind = entry[3] or "SFX", limit = entry[4] })
	end
	local function sample(t: number, speed: number, flags: any): (number, number)
		local musicPlaying = speed > 0 and flags.Music == true
		if cutsceneLayerActive or speed > 0 then
			local firstEnter = not cutsceneLayerActive
			cutsceneLayerActive = true
			if finale then
				local isVictoryLoop = t >= 30
				local trackName = if isVictoryLoop then "FinaleVictoryLoop" else "FinaleScore"
				local trackPos = if isVictoryLoop then (t - 30) else math.max(0, t)
				local trackVol = if t > 6.50 and t < 8.65 then 0.16 else 0.48
				SoundTool.SetBGMLayer("Cutscene", SoundTool.BGMPriority.Cutscene, trackName, {
					looped = isVictoryLoop,
					volume = trackVol,
					playbackSpeed = if speed > 0 then speed else 1,
					timePosition = trackPos,
					syncTolerance = 0.17,
					playing = musicPlaying,
					fadeOut = if firstEnter then 0.15 else 0.12,
					fadeIn = 0.18,
				})
			else
				SoundTool.SetBGMLayer("Cutscene", SoundTool.BGMPriority.Cutscene, "OpeningBGM", {
					looped = true,
					volume = computeOpeningBgmVolume(t),
					playbackSpeed = if speed > 0 then speed else 1,
					timePosition = math.max(0, t),
					syncTolerance = 0.17,
					playing = musicPlaying,
					fadeOut = 0.15,
					fadeIn = 0,
				})
			end
		end
		for _, item in bank do
			local s: Sound = item.s
			local pos = t - (if item.start == -1 then ending + 0.28 else item.start)
			if finale and item.kind ~= "Voice" then
				s.Volume = if s.Name == "FinaleAir"
					then 0.11
					elseif s.Name == "FinaleFoley" then 0.52
					else 0.31
			end
			if speed > 0 and flags[item.kind] and pos >= 0 and pos < math.min(item.limit or 99, s.TimeLength) then
				if finale and s.Name == "AltarLoop" then
					s.PlaybackSpeed = speed * (1 - 0.42 * pos)
					pos *= 1 - 0.21 * pos
				else
					s.PlaybackSpeed = speed
				end
				if not s.IsPlaying or math.abs(pos - s.TimePosition) > 0.17 then
					s.TimePosition = pos
				end
				if not s.IsPlaying then
					s:Play()
				end
			elseif s.IsPlaying then
				s:Pause()
			end
		end
		local voicePart = 0
		if finale then
			voicePart = if t >= FINALE_START and t < FINALE_START + FINALE_DURATION then 1 else 0
		elseif t >= VOICE_START and t < SECOND_SUBTITLE_START then
			voicePart = 1
		elseif t >= SECOND_SUBTITLE_START and t < VOICE_END then
			voicePart = 2
		end
		return ending, voicePart
	end
	local function resolve(flags: any)
		local bg = SS:FindFirstChild("BGM")
		local template = bg and bg:FindFirstChild("FinaleResolve", true)
		if template and template:IsA("Sound") and flags.Music then
			local tail = template:Clone()
			tail.SoundGroup = fx
			tail.Volume = 0.28
			tail.Parent = SS
			tail:Play()
			Debris:AddItem(tail, 2.2)
		end
	end
	return { sample = sample, resolve = resolve }
end
return { new = new, openingEnding = OPENING_ENDING }
