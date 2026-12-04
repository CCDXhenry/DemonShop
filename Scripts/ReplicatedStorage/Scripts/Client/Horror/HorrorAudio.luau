-- 恐怖事件专用音效的回退和循环生命周期
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Sound = require(ReplicatedStorage.Scripts.Shared.GameSoundTool)

local HorrorAudio = {}
export type Loop = { name: string, handle: Sound.SoundHandle }

function HorrorAudio.Cue(name: string, fallback: string): string
	return if Sound.GetSoundTemplate(name) then name else fallback
end

function HorrorAudio.Play(name: string, position: Vector3?, fallback: string?): ()
	Sound.Play(if fallback then HorrorAudio.Cue(name, fallback) else name, position, nil, false)
end

function HorrorAudio.PlayTuned(
	name: string,
	position: Vector3?,
	fallback: string?,
	playbackSpeed: number?,
	volumeMultiplier: number?
): ()
	local cue = if fallback then HorrorAudio.Cue(name, fallback) else name
	local sound = Sound.Play(cue, position, volumeMultiplier, false)
	if sound and playbackSpeed then
		sound.PlaybackSpeed = sound.PlaybackSpeed * playbackSpeed
	end
end

function HorrorAudio.SetLoopTuning(current: Loop?, playbackSpeed: number?, volumeMultiplier: number?): ()
	if current then
		local setTuning = current.handle.SetTuning
		if setTuning then
			setTuning(current.handle, playbackSpeed, volumeMultiplier)
		end
	end
end

function HorrorAudio.SyncLoop(current: Loop?, name: string?, position: Vector3?): Loop?
	if current then
		if current.name == name then
			if position then current.handle:SetPosition(position) end
			return current
		end
		current.handle:Stop()
	end
	if not name then return nil end
	local handle = Sound.PlayHandle(name, position, nil, true)
	return if handle then { name = name, handle = handle } else nil
end

return HorrorAudio

