"""Exercise production loop switching and monster attack deduplication with Lune."""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
Horror = ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/Horror"


class HorrorAudioRuntimeTest(unittest.TestCase):
    def test_model_audio_variants_loops_and_monster_cues(self):
        helper = (Horror / "HorrorAudio.luau").read_text("utf-8")
        monsters = (Horror / "MonsterClientView.luau").read_text("utf-8")
        apply_block = monsters.split("function MonsterClientView.ApplyMonsterState(", 1)[1]
        apply_block = apply_block.split("function MonsterClientView.PlayHitPlayerSound(", 1)[0]
        hit_player_block = monsters.split("function MonsterClientView.PlayHitPlayerSound(", 1)[1]
        hit_player_block = hit_player_block.split("function MonsterClientView.OnHorrorHit(", 1)[0]
        horror_hit_block = monsters.split("function MonsterClientView.OnHorrorHit(", 1)[1]
        horror_hit_block = horror_hit_block.split("function MonsterClientView.SyncEggBar(", 1)[0]

        reset = monsters.split("function MonsterClientView.ResetForRound(", 1)[1]
        reset = reset.split("function MonsterClientView.Destroy(", 1)[0]
        harness = """
local played, positions, stopped = {}, {}, 0
local function makeSound(name, soundId)
    local s
    s = {
        Name = name,
        SoundId = soundId,
        Volume = 1,
        PlaybackSpeed = 1,
        IsA = function(_, cls) return cls == "Sound" end,
        FindFirstChild = function() return nil end,
        GetChildren = function() return {} end,
    }
    return s
end
local function makeFolder(name, children)
    local f
    f = {
        Name = name,
        IsA = function(_, cls) return cls == "Folder" end,
        FindFirstChild = function(_, childName)
            for _, c in ipairs(children) do
                if c.Name == childName then return c end
            end
            return nil
        end,
        GetChildren = function() return children end,
    }
    return f
end
local function makeModel(name, cueNodes)
    local soundsFolder = makeFolder("Sounds", cueNodes)
    return {
        Name = name,
        IsA = function(_, cls) return cls == "Model" end,
        FindFirstChild = function(_, childName)
            if childName == "Sounds" then return soundsFolder end
            return nil
        end,
        GetAttribute = function() return nil end,
    }
end

local Sound = {}
function Sound.GetSoundTemplate(name) return name ~= "Missing" end
function Sound.Play(name) table.insert(played, name) end
function Sound.PlayHandle(name, position, _, looped)
    assert(looped == (not name:find("DeathFX")))
    table.insert(played, name)
    table.insert(positions, position)
    return {
        SetPosition = function(_, nextPosition) table.insert(positions, nextPosition) end,
        Stop = function() stopped += 1 end,
    }
end
function Sound.PlayTemplate(tpl, position, _, looped)
    assert(not looped)
    table.insert(played, tpl.Name .. "@" .. tpl.SoundId)
    return tpl
end
function Sound.PlayTemplateHandle(tpl, position, _, looped)
    assert(looped == (tpl.Name == "Breathing"))
    table.insert(played, tpl.Name .. "@" .. tpl.SoundId)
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
table.clear(positions)
stopped = 0

local modelC = makeModel("MonsterC_Hatch", {
    makeSound("Roar", "rbxassetid://101"),
    makeSound("Alert", "rbxassetid://102"),
    makeFolder("Attack", {
        makeSound("Attack_1", "rbxassetid://103"),
        makeSound("Attack_2", "rbxassetid://104"),
        makeSound("Attack_Empty", ""),
    }),
    makeSound("Die", "rbxassetid://105"),
    makeSound("Despawn", "rbxassetid://106"),
    makeSound("Hurt", "rbxassetid://107"),
    makeSound("HitPlayer", "rbxassetid://108"),
    makeSound("Breathing", "rbxassetid://109"),
    makeSound("Footstep", "rbxassetid://110"),
})

local lastPicked = {}
local a1 = Audio.ResolveModelSound(modelC, "Attack", lastPicked)
local a2 = Audio.ResolveModelSound(modelC, "Attack", lastPicked)
assert(a1 ~= nil and a2 ~= nil and a1 ~= a2)
assert(a1.SoundId ~= "" and a2.SoundId ~= "")
assert(Audio.ResolveModelSound(modelC, "MissingSlot", lastPicked) == nil)
assert(Audio.PlayModelCue(modelC, "MissingSlot", 1) == nil)
assert(#played == 0)

local breath = Audio.SyncModelLoop(nil, modelC, "Breathing", 10)
assert(Audio.SyncModelLoop(breath, modelC, "Breathing", 20) == breath)
assert(#played == 1 and positions[1] == 10 and positions[2] == 20 and stopped == 0)
assert(Audio.SyncModelLoop(breath, nil, nil) == nil and stopped == 1)
table.clear(played)

local workspace = { GetServerTimeNow = function() return 0 end }
local Config = { Horror = { Sounds = { EggHit = "EggHit" } } }
local ModelTemplates = {
    FindCharacter = function(name)
        if name == "MonsterC_Hatch" or name == "MonsterB_Ritual" or name == "MonsterA_Fog" then return modelC end
        return nil
    end
}
local function DefaultModelNameForKind(kind)
    if kind == "MonsterA" then return "MonsterA_Fog"
    elseif kind == "MonsterB" then return "MonsterB_Ritual" end
    return "MonsterC_Hatch"
end
local function ResolveMonsterTemplate(modelName, kind)
    local target = if modelName and modelName ~= "" then modelName elseif kind then DefaultModelNameForKind(kind) else nil
    return if target then ModelTemplates.FindCharacter(target) else nil
end
local function EnsureLocalMonsterModel() return { GetAttribute = function() return nil end } end
local function EnsureMonsterAnim() return false end
local function DestroyMonsterModel() end
local function RemoveBar() end
local function EnsureBar() return nil end
local function UpdateBarValues() end
local function UpdateMonsterAGlow() end
local function SyncMonsterHighlight() end
local function ResolveEggModel() return nil end
local function FindRuntimeModel() return nil end

local function ResolveAnimator() return nil end
local MonsterDeathFX = {start = function() return nil end}
local MonsterClientView = {}
function MonsterClientView.ResetForRound(""" + reset + """
function MonsterClientView.ApplyMonsterState(""" + apply_block + """
function MonsterClientView.PlayHitPlayerSound(""" + hit_player_block + """
function MonsterClientView.OnHorrorHit(""" + horror_hit_block + """

local state = setmetatable({ monsters = {}, resolved = {}, deaths = {}, bars = {}, deathSounds = {} }, { __index = MonsterClientView })
local view = { monsterId = "test", kind = "MonsterC", cframe = { Position = 4 }, state = "Attack", hp = 15, maxHp = 15 }
state:ApplyMonsterState(view, false, nil, nil, true)
assert(#played == 0)
state:ApplyMonsterState(view, false, nil, nil)
state:ApplyMonsterState(view, false, nil, 1)
state:ApplyMonsterState(view, false, nil, 1)
state:ApplyMonsterState(view, false, nil, 2)
state:OnHorrorHit("test", 10, 15, 5, false)
state:OnHorrorHit("Horror:Egg:1", 10, 15, 5, false)
state:PlayHitPlayerSound("test", "MonsterC", 6)
state:ApplyMonsterState(view, true, "Killed", nil)
state:ApplyMonsterState(view, true, "Killed", nil)
assert(played[1] == "Attack_1@rbxassetid://103" or played[1] == "Attack_2@rbxassetid://104")
assert(played[2] == "Attack_1@rbxassetid://103" or played[2] == "Attack_2@rbxassetid://104")
assert(played[1] ~= played[2])
assert(played[3] == "Hurt@rbxassetid://107")
assert(played[4] == "HitPlayer@rbxassetid://108")
assert(played[5] == "Die@rbxassetid://105")
assert(played[6] == "MonsterCDeathFX" and #played == 6)
view.monsterId, view.kind = "other", "MonsterB"
state:ApplyMonsterState(view, true, "Killed")
state:ApplyMonsterState(view, true, "Killed")
assert(played[7] == "Die@rbxassetid://105" and played[8] == "MonsterBDeathFX")
view.monsterId = "expired"
state:ApplyMonsterState(view, true, "Timeout")
assert(played[9] == "Despawn@rbxassetid://106")
view.monsterId = "reset"
state:ApplyMonsterState(view, true, "Reset")
view.monsterId, view.kind = "fog", "MonsterA"
state:ApplyMonsterState(view, true, "Killed")
assert(played[10] == "Die@rbxassetid://105" and #played == 10)
assert(#state.deathSounds == 4 and positions[#positions] == 4)
local before = stopped
state:ResetForRound()
state:ResetForRound()
assert(stopped == before + 4 and #state.deathSounds == 0)
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "horror-audio.luau"
            script.write_text(harness, "utf-8")
            subprocess.run(["lune", "run", str(script)], check=True)

