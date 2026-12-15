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
						TimeLength = 4,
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
check(o, 17.49, 0)
check(o, 17.5, 1, "OpeningVoice1")
check(o, 18, 1, nil, 0)
check(o, 18, 1, "OpeningVoice1")
assert(clones.OpeningVoice1.TimePosition == 0.5)
check(o, 20.74, 0)
check(o, 21.22, 0)
check(o, 21.24, 2, "OpeningVoice2")
check(o, 22, 2, nil, 1, true)
check(o, 22, 2, "OpeningVoice2", 2)
assert(clones.OpeningVoice2.PlaybackSpeed == 2)
assert(math.abs(check(o, 23.68, 0) - 24.02964) < 1e-6)
clones.OpeningVoice1.TimeLength = 0
check(o, 18, 1)
clones = {}
local f = audio.new(folder, true)
check(f, 4.82, 0)
check(f, 4.83, 1, "FinaleVoice")
check(f, 6.47, 1, "FinaleVoice")
assert(check(f, 6.48, 0) == 20.32)
check(f, 17.51, 0)
print("PASS audio cues and subtitles")
