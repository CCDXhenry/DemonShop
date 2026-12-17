-- 开场与通关的静态配音、字幕和音效共用镜头时间轴。
--!strict
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("SoundService")
-- 剪辑后的开场单条配音（Seven_Days_Abyss 裁剪校准版）实际时长与双段字幕时间轴。
local VOICE_START = 23.20
local VOICE_DURATION = 12.44000
local SECOND_SUBTITLE_START = VOICE_START + 6.010
local OPENING_ENDING = VOICE_START + VOICE_DURATION + 0.36
local FINALE_START = 6.75
local FINALE_DURATION = 1.64569
local FINALE_ENDING = 28.25
local cues: { { any } } = {
	{ 0, "OpeningDarkDrone", "Music" },
	{ 1.24, "OpeningDemonEyes" },
	{ 2.89, "OpeningSoulExtract" },
	{ 4.46, "OpeningSoulTheme", "Music" },
	{ 5.89, "OpeningSoulThreadBreak" },
	{ 7.00, "BodyDrop" },
	{ 8.10, "OpeningSoulMerge" },
	{ 10.24, "OpeningSoulDive" },
	{ 11.92, "OpeningSoulImpact" },
	{ 12.94, "OpeningDollAwaken" },
	{ 12.89, "ChaseHeartbeat", nil, 1.95 },
	{ 16.23, "OpeningDemonEyes" },
	{ 16.99, "OpeningEscapePulse", "Music" },
	{ 17.30, "OpeningDollEscape" },
	{ 23.08, "ChaseHeartbeat", nil, 1.65 },
	{ 25.46, "OpeningSoulFade" },
	{ 28.51, "OpeningDemonEyes" },
	{ VOICE_START, "OpeningVoice1", "Voice", VOICE_DURATION },
	{ -1, "OpeningTitleReveal", "Music" },
}
local finaleCues: { { any } } = {
	{ 0, "FinaleScore", "Music", 30 },
	{ 0, "FinaleAir", nil, 30 },
	{ 0, "FinaleFoley", nil, 30 },
	{ 30, "FinaleVictoryLoop", "Music" },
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
	local music = groups and groups:FindFirstChild("BGM") :: SoundGroup?
	local fx = groups and groups:FindFirstChild("SoundEffects") :: SoundGroup?
	local mutedBg: Sound? = nil
	local oldBgVolume = 0.5
	local function muteBg()
		local bg = SS:FindFirstChild("ActiveBGM")
		if bg and bg:IsA("Sound") then
			if mutedBg ~= bg then
				mutedBg = bg
				oldBgVolume = bg.Volume
			end
			if bg.Volume ~= 0 then
				bg.Volume = 0
			end
		end
	end
	muteBg()
	folder.Destroying:Once(function()
		if mutedBg and mutedBg.Parent then
			mutedBg.Volume = oldBgVolume
		end
	end)
	for _, entry in (if finale then finaleCues else cues) :: any do
		local isMusic = entry[3] == "Music"
		local source = if finale and isMusic then SS:FindFirstChild("BGM") else RS.Sounds
		local sound = if source then source:FindFirstChild(entry[2], true) else nil
		if not sound or not sound:IsA("Sound") then
			if entry[3] == "Voice" then
				warn("[Opening] Missing voice template", entry[2])
			end
			continue
		end
		local s = sound:Clone()
		s.SoundGroup = if isMusic then music else fx
		s.Looped = s.Name == "FinaleVictoryLoop"
		if entry[3] ~= "Voice" then
			s.Volume = if isMusic then 0.32 else 0.52
		end
		s.Parent = folder
		table.insert(bank, { s = s, start = entry[1], kind = entry[3] or "SFX", limit = entry[4] })
	end
	local function sample(t: number, speed: number, flags: any): (number, number)
		muteBg()
		for _, item in bank do
			local s: Sound = item.s
			local pos = t - (if item.start == -1 then ending + 0.28 else item.start)
			if finale and item.kind ~= "Voice" then
				if s.Looped and pos >= 0 and s.TimeLength > 0 then
					pos %= s.TimeLength
				end
				s.Volume = if item.kind == "Music"
					then (if t > 6.50 and t < 8.65 then 0.16 else 0.48)
					elseif s.Name == "FinaleAir" then 0.11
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
		elseif t >= SECOND_SUBTITLE_START and t < VOICE_START + VOICE_DURATION then
			voicePart = 2
		end
		return ending, voicePart
	end
	local function resolve(flags: any)
		local bg = SS:FindFirstChild("BGM")
		local template = bg and bg:FindFirstChild("FinaleResolve", true)
		if template and template:IsA("Sound") and flags.Music then
			local tail = template:Clone()
			tail.SoundGroup = music
			tail.Volume = 0.28
			tail.Parent = SS
			tail:Play()
			game:GetService("Debris"):AddItem(tail, 2.2)
		end
	end
	return { sample = sample, resolve = resolve }
end
return { new = new, openingEnding = OPENING_ENDING }
