"""Exercise production loop switching and monster attack deduplication with Lune."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
Horror = ROOT / "Scripts/ReplicatedStorage/Scripts/Client/Horror"


class HorrorAudioRuntimeTest(unittest.TestCase):
    def test_loops_and_duplicate_attack(self):
        helper = (Horror / "HorrorAudio.luau").read_text("utf-8")
        monsters = (Horror / "MonsterClientView.luau").read_text("utf-8")
        attack = monsters.split("function MonsterClientView.ApplyMonsterState(", 1)[1]
        attack = attack.split("function MonsterClientView.OnHorrorHit", 1)[0]
        harness = """
local played, positions, stopped = {}, {}, 0
local Sound = {}
function Sound.GetSoundTemplate(name) return name ~= "Missing" end
function Sound.Play(name) table.insert(played, name) end
function Sound.PlayHandle(name, position, _, looped)
    assert(looped)
    table.insert(played, name)
    table.insert(positions, position)
    return {
        SetPosition = function(_, nextPosition) table.insert(positions, nextPosition) end,
        Stop = function() stopped += 1 end,
    }
end
local Audio = (function()
""" + helper[helper.index("local HorrorAudio = {}"):] + """
end)()
local day = Audio.SyncLoop(nil, "DayAmbience", 1)
assert(Audio.SyncLoop(day, "DayAmbience", 2) == day)
assert(#played == 1 and positions[2] == 2 and stopped == 0)
local night = Audio.SyncLoop(day, "NightAmbience")
assert(night and night.name == "NightAmbience" and stopped == 1)
assert(Audio.SyncLoop(night, nil) == nil and stopped == 2)
Audio.Play("Missing", nil, "Fallback")
assert(played[3] == "Fallback")
table.clear(played)

local MonsterClientView = {}
local Config = {Horror={Sounds={MonsterDie="FallbackDie",MonsterAttack="FallbackAttack"}}}
local function RemoveBar() end
local function EnsureMonsterAnim() end
local function FindRuntimeModel() return nil end
function MonsterClientView.ApplyMonsterState(""" + attack + """
local state = {monsters={}, resolved={}}
local view = {monsterId="test", kind="MonsterC", cframe={Position=4}, state="Attack", hp=15, maxHp=15}
local apply = MonsterClientView.ApplyMonsterState
apply(state, view, false, nil, nil, true)
assert(#played == 0)
apply(state, view, false, nil, nil)
apply(state, view, false, nil, 1)
apply(state, view, false, nil, 1)
apply(state, view, false, nil, 2)
apply(state, view, true, "Killed", nil)
apply(state, view, true, "Killed", nil)
assert(table.concat(played, ",") == "MonsterCAttack,MonsterCAttack,MonsterCDie")
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "horror-audio.luau"
            script.write_text(harness, "utf-8")
            subprocess.run(["lune", "run", str(script)], check=True)

