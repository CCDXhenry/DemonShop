-- 恐怖事件专用音效的回退和循环生命周期
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Sound = require(ReplicatedStorage.Scripts.Shared.GameSoundTool)

local HorrorAudio = {}
export type Loop = {
	name: string,
	handle: Sound.SoundHandle,
	alpha: number?,
	fadeToken: number?,
	stopping: boolean?,
}
export type DeathHandles = { Sound.SoundHandle }

local fadingOutLoops: { [Loop]: boolean } = {}

local function ApplyLoopAlpha(loop: Loop, alpha: number): ()
	local clamped = math.clamp(alpha, 0, 1)
	loop.alpha = clamped
	local setTuning = loop.handle.SetTuning
	if setTuning then
		setTuning(loop.handle, nil, clamped)
	end
end

local function CancelLoopFade(loop: Loop): ()
	loop.fadeToken = (loop.fadeToken or 0) + 1
	loop.stopping = false
	fadingOutLoops[loop] = nil
end

local function FadeLoop(loop: Loop, fromAlpha: number, toAlpha: number, duration: number, stopOnFinish: boolean): ()
	local token = (loop.fadeToken or 0) + 1
	loop.fadeToken = token
	loop.stopping = stopOnFinish
	if stopOnFinish then
		fadingOutLoops[loop] = true
	else
		fadingOutLoops[loop] = nil
	end
	if duration <= 0 then
		if stopOnFinish then
			fadingOutLoops[loop] = nil
			loop.handle:Stop()
		else
			ApplyLoopAlpha(loop, toAlpha)
		end
		return
	end
	ApplyLoopAlpha(loop, fromAlpha)
	local startAt = os.clock()
	task.spawn(function(): ()
		while true do
			RunService.Heartbeat:Wait()
			if loop.fadeToken ~= token or not loop.handle:IsPlaying() then
				if stopOnFinish and loop.fadeToken == token then
					fadingOutLoops[loop] = nil
				end
				return
			end
			local t = math.clamp((os.clock() - startAt) / duration, 0, 1)
			local eased = 1 - (1 - t) * (1 - t)
			local nextAlpha = fromAlpha + (toAlpha - fromAlpha) * eased
			ApplyLoopAlpha(loop, nextAlpha)
			if t >= 1 then
				break
			end
		end
		if stopOnFinish and loop.fadeToken == token then
			fadingOutLoops[loop] = nil
			loop.handle:Stop()
		end
	end)
end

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
			if current.stopping then
				CancelLoopFade(current)
				ApplyLoopAlpha(current, 1)
			end
			return current
		end
		CancelLoopFade(current)
		current.handle:Stop()
	end
	if not name then return nil end
	local handle = Sound.PlayHandle(name, position, nil, true)
	return if handle then { name = name, handle = handle, alpha = 1, fadeToken = 0, stopping = false } else nil
end

function HorrorAudio.SyncLoopFaded(
	current: Loop?,
	name: string?,
	position: Vector3?,
	fadeOut: number?,
	fadeIn: number?
): Loop?
	local outSec = if fadeOut ~= nil then math.max(0, fadeOut) else 0.18
	local inSec = if fadeIn ~= nil then math.max(0, fadeIn) else 0.22
	if current and current.name == name then
		if position then
			current.handle:SetPosition(position)
		end
		if current.handle:IsPlaying() then
			if current.stopping or (current.alpha or 1) < 0.999 then
				FadeLoop(current, current.alpha or 0, 1, inSec, false)
			end
			return current
		end
	elseif current then
		FadeLoop(current, current.alpha or 1, 0, outSec, true)
	end
	if not name then
		return nil
	end
	local initialAlpha = if inSec > 0 then 0 else 1
	local handle = Sound.PlayHandle(name, position, initialAlpha, true)
	if not handle then
		return nil
	end
	local nextLoop: Loop = {
		name = name,
		handle = handle,
		alpha = initialAlpha,
		fadeToken = 0,
		stopping = false,
	}
	if inSec > 0 then
		FadeLoop(nextLoop, 0, 1, inSec, false)
	end
	return nextLoop
end

function HorrorAudio.StopAllFading(): ()
	local pending: { Loop } = {}
	for loop in fadingOutLoops do
		table.insert(pending, loop)
	end
	table.clear(fadingOutLoops)
	for _, loop in pending do
		loop.fadeToken = (loop.fadeToken or 0) + 1
		loop.stopping = false
		loop.handle:Stop()
	end
end

function HorrorAudio.ResolveModelSound(modelTemplate: Instance?, cueName: string, lastPicked: { [string]: Sound }?): Sound?
	if not modelTemplate then
		return nil
	end
	local soundsFolder = modelTemplate:FindFirstChild("Sounds")
	if not soundsFolder then
		return nil
	end
	local target = soundsFolder:FindFirstChild(cueName)
	if not target then
		return nil
	end
	if target:IsA("Sound") then
		return if target.SoundId ~= "" then target else nil
	end
	if not target:IsA("Folder") then
		return nil
	end
	local variants: { Sound } = {}
	for _, child in target:GetChildren() do
		if child:IsA("Sound") and child.SoundId ~= "" then
			table.insert(variants, child)
		end
	end
	local count = #variants
	if count == 0 then
		return nil
	end
	if count == 1 then
		local only = variants[1]
		if lastPicked then
			lastPicked[cueName] = only
		end
		return only
	end
	local prev = if lastPicked then lastPicked[cueName] else nil
	local choices: { Sound } = {}
	for _, v in variants do
		if v ~= prev then
			table.insert(choices, v)
		end
	end
	local pool = if #choices > 0 then choices else variants
	local picked = pool[math.random(1, #pool)]
	if lastPicked then
		lastPicked[cueName] = picked
	end
	return picked
end

function HorrorAudio.PlayModelCue(
	modelTemplate: Instance?,
	cueName: string,
	position: Vector3?,
	multiplier: number?,
	lastPicked: { [string]: Sound }?
): Sound?
	local tpl = HorrorAudio.ResolveModelSound(modelTemplate, cueName, lastPicked)
	if not tpl then
		return nil
	end
	return Sound.PlayTemplate(tpl, position, multiplier, false)
end

-- 模型保留原叫声，拟音模板只含动作和环境声。两个句柄均由回合持有，回池后旧句柄自动失效。
function HorrorAudio.PlayDeath(
	handles: DeathHandles,
	kind: string,
	template: Instance?,
	position: Vector3,
	lastPicked: { [string]: Sound }?
): ()
	local voice = HorrorAudio.ResolveModelSound(template, "Die", lastPicked)
	if voice then
		local handle = Sound.PlayTemplateHandle(voice, position, if kind == "MonsterC" then 0.85 else 0.9, false)
		if handle then table.insert(handles, handle) end
	end
	local foley = Sound.PlayHandle(kind .. "DeathFX", position, nil, false)
	if foley then table.insert(handles, foley) end
end

function HorrorAudio.SyncModelLoop(current: Loop?, modelTemplate: Instance?, cueName: string?, position: Vector3?): Loop?
	if not modelTemplate or not cueName then
		if current then
			current.handle:Stop()
		end
		return nil
	end
	local loopKey = modelTemplate.Name .. ":" .. cueName
	if current then
		if current.name == loopKey then
			if position then
				current.handle:SetPosition(position)
			end
			return current
		end
		current.handle:Stop()
	end
	local tpl = HorrorAudio.ResolveModelSound(modelTemplate, cueName)
	if not tpl then
		return nil
	end
	local handle = Sound.PlayTemplateHandle(tpl, position, nil, true)
	return if handle then { name = loopKey, handle = handle } else nil
end

return HorrorAudio

