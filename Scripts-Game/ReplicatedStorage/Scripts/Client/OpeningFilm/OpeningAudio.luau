-- 开场声音随镜头定位，独立生成玩家语言的恶魔对白。
--!strict
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("SoundService")
local VOICE_START = 17.5
local VOICE_GAP = 0.5
local cues: { { any } } = {
	{ 0, "OpeningDarkDrone", "Music" },
	{ 1, "OpeningDemonEyes" },
	{ 2.3, "OpeningSoulExtract" },
	{ 3.4, "OpeningSoulTheme", "Music" },
	{ 4.12, "OpeningSoulThreadBreak" },
	{ 4.8, "BodyDrop" },
	{ 5.54, "OpeningSoulMerge" },
	{ 7.1, "OpeningSoulDive" },
	{ 8.05, "OpeningSoulImpact" },
	{ 8.52, "OpeningDollAwaken" },
	{ 8.5, "ChaseHeartbeat", nil, 1.95 },
	{ 10.68, "OpeningDemonEyes" },
	{ 11.26, "OpeningEscapePulse", "Music" },
	{ 11.5, "OpeningDollEscape" },
	{ 14.54, "ChaseHeartbeat", nil, 1.65 },
	{ 15.76, "OpeningSoulFade" },
	{ 17.27, "OpeningDemonEyes" },
	{ -1, "OpeningTitleReveal", "Music" },
}
local function makeSpeech(folder: Folder, text: string, volume: number): AudioTextToSpeech
	local speech = Instance.new("AudioTextToSpeech", folder)
	speech.VoiceId = "1"
	speech.Speed = 0.82
	local localized: any = speech
	localized.AutoLocalize = false
	speech.Text = text
	speech.Volume = volume
	task.spawn(function()
		pcall(function()
			speech:LoadAsync()
		end)
	end)
	return speech
end
local function driveSpeech(speech: AudioTextToSpeech?, active: boolean, pos: number, speed: number)
	if not speech then
		return
	end
	if active and speed > 0 and speech.IsLoaded and pos >= 0 and pos < speech.TimeLength then
		speech.PlaybackSpeed = speed
		if not speech.IsPlaying or math.abs(speech.TimePosition - pos) > 0.18 then
			speech.TimePosition = pos
		end
		if not speech.IsPlaying then
			speech:Play()
		end
	elseif speech.IsPlaying then
		speech:Pause()
	end
end
local function new(folder: Folder, line1: string, line2: string): any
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
	for _, entry in cues :: any do
		local sound = RS.Sounds:FindFirstChild(entry[2], true) :: Sound?
		if not sound then
			continue
		end
		local s = sound:Clone()
		s.SoundGroup = if entry[3] then music else fx
		s.Looped = false
		s.Volume = if entry[3] then 0.32 else 0.52
		s.Parent = folder
		table.insert(bank, { s = s, start = entry[1], kind = entry[3] or "SFX", limit = entry[4] })
	end
	local speech1: AudioTextToSpeech? = nil
	local speech2: AudioTextToSpeech? = nil
	local ok, why = pcall(function()
		local vol = if fx then fx.Volume else 1
		local s1 = makeSpeech(folder, line1, vol)
		local s2 = makeSpeech(folder, line2, vol)
		speech1 = s1
		speech2 = s2
		local pitch = Instance.new("AudioPitchShifter", folder)
		pitch.Pitch = 0.78
		local eq = Instance.new("AudioEqualizer", folder)
		eq.LowGain = 4
		eq.HighGain = -2
		local reverb = Instance.new("AudioReverb", folder)
		reverb.DecayTime = 2
		reverb.WetLevel = -12
		local echo = Instance.new("AudioEcho", folder)
		echo.DelayTime = 0.22
		echo.WetLevel = -17
		for _, src: Instance in { s1, s2 } do
			local wire = Instance.new("Wire", folder)
			wire.SourceInstance = src
			wire.TargetInstance = pitch
		end
		local last: Instance = pitch
		local chain: { Instance } = { eq, reverb, echo, Instance.new("AudioDeviceOutput", folder) }
		for _, node in chain do
			local wire = Instance.new("Wire", folder)
			wire.SourceInstance = last
			wire.TargetInstance = node
			last = node
		end
	end)
	if not ok then
		warn("[Opening] Voice unavailable", why)
	end
	local d1Latched: number? = nil
	local d2Latched: number? = nil
	local function sample(t: number, speed: number, flags: any): (number, number)
		muteBg()
		if t < VOICE_START then
			d1Latched = nil
			d2Latched = nil
		end
		if t >= VOICE_START and not d1Latched then
			d1Latched = if speech1 and speech1.IsLoaded then math.clamp(speech1.TimeLength, 1.2, 7) else 2.4
		end
		local d1 = d1Latched or 2.4
		local part2Start = VOICE_START + d1 + VOICE_GAP
		if t >= part2Start and not d2Latched then
			d2Latched = if speech2 and speech2.IsLoaded then math.clamp(speech2.TimeLength, 1.2, 7) else 2.2
		end
		local d2 = d2Latched or 2.2
		local part2End = part2Start + d2
		local ending = part2End + 0.35
		for _, item in bank do
			local s: Sound = item.s
			local pos = t - (if item.start == -1 then ending + 0.28 else item.start)
			if speed > 0 and flags[item.kind] and pos >= 0 and pos < math.min(item.limit or 99, s.TimeLength) then
				s.PlaybackSpeed = speed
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
		if t >= VOICE_START and t < VOICE_START + d1 then
			voicePart = 1
		elseif t >= part2Start and t < part2End then
			voicePart = 2
		end
		driveSpeech(speech1, flags.Voice and voicePart == 1, t - VOICE_START, speed)
		driveSpeech(speech2, flags.Voice and voicePart == 2, t - part2Start, speed)
		return ending, voicePart
	end
	return { sample = sample, speech1 = speech1, speech2 = speech2 }
end
return new
