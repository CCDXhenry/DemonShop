-- 用模拟声音验证开场与通关的配音时间轴和字幕同步。
--!strict
local process = require("@lune/process")
local luau = require("@lune/luau")
local fs = require("@lune/fs")
local clones = {}
local fx = {}
local groups = {
	FindFirstChild = function(_, name)
		if name == "SoundEffects" then
			return fx
		end
	end,
}
local ss = {
	FindFirstChild = function(_, name)
		if name == "SoundGroups" then
			return groups
		end
	end,
}
local rs = {
	Sounds = {
		FindFirstChild = function(_, name)
			if not name:find("Voice") then
				return nil
			end
			return {
				IsA = function(_, c)
					return c == "Sound"
				end,
				Clone = function()
					local s = {
						Name = name,
						Volume = 0.9,
						IsPlaying = false,
						TimeLength = 20,
						TimePosition = 0,
						Play = function(self)
							self.IsPlaying = true
						end,
						Pause = function(self)
							self.IsPlaying = false
						end,
					}
					clones[name] = s
					return s
				end,
			}
		end,
	},
}
local stub = {
	GetService = function(_, name)
		return if name == "SoundService" then ss else rs
	end,
}
local audio = luau.load(fs.readFile(process.args[1]), { environment = { game = stub } })()
local folder = { Destroying = { Once = function() end } }
local o = audio.new(folder, false)
local function check(obj, t, part, name, speed, mute)
	local ending, actual = obj.sample(t, speed or 1, { Voice = not mute, Music = false, SFX = false })
	assert(actual == part, tostring(t))
	for key, v in clones do
		assert(v.IsPlaying == (key == name), key .. tostring(t))
		assert(v.SoundGroup == fx and v.Volume == 0.9 and not v.Looped)
	end
	return ending
end
check(o, 23.19, 0)
check(o, 23.20, 1, "OpeningVoice1")
check(o, 23.7, 1, nil, 0)
check(o, 23.7, 1, "OpeningVoice1")
assert(clones.OpeningVoice1.TimePosition == 0.5)
check(o, 29.20, 1, "OpeningVoice1")
check(o, 29.22, 2, "OpeningVoice1")
check(o, 30.7, 2, nil, 1, true)
check(o, 30.7, 2, "OpeningVoice1", 2)
assert(clones.OpeningVoice1.PlaybackSpeed == 2)
assert(math.abs(check(o, 35.65, 0) - 36.00) < 1e-6)
clones.OpeningVoice1.TimeLength = 0
check(o, 23.7, 1)
clones = {}
local f = audio.new(folder, true)
check(f, 6.74, 0)
check(f, 6.75, 1, "FinaleVoice")
check(f, 8.39, 1, "FinaleVoice")
assert(check(f, 8.40, 0) == 28.25)
check(f, 24.99, 0)
print("PASS audio cues and subtitles")
