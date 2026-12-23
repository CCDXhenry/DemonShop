"""Validate selected audio and emit Luau for explicit execution through Studio MCP."""
import argparse
import hashlib
import json
from pathlib import Path
from upload_roblox_audio import load_manifest


MONSTER_MODEL_BY_PREFIX = {
    "MonsterA": "MonsterA_Fog",
    "MonsterB": "MonsterB_Ritual",
    "MonsterC": "MonsterC_Hatch",
}
MONSTER_CUE_SLOTS = (
    "Footstep",
    "Breathing",
    "Roar",
    "SummonRoar",
    "RitualGrowl",
    "RitualStruggle",
    "RitualHiss",
    "Alert",
    "Attack",
    "Die",
    "Despawn",
    "Hurt",
    "HitPlayer",
)


def resolve_monster_sound_target(name):
    for prefix, model_name in MONSTER_MODEL_BY_PREFIX.items():
        if name.startswith(prefix):
            cue_name = name[len(prefix):]
            if cue_name in MONSTER_CUE_SLOTS:
                return model_name, cue_name
    return None


_HORROR_CATALOG = Path(__file__).with_name("horror_sfx_catalog.json")
_HORROR_NAMES = tuple(
    item["name"]
    for item in json.loads(_HORROR_CATALOG.read_text(encoding="utf-8"))
    if item["name"] != "BGMNight" and resolve_monster_sound_target(item["name"]) is None
) if _HORROR_CATALOG.is_file() else ()

SFX_GROUPS = {
    "Combat": ("AttackSwing", "BodyStun", "ExplosionSound", "HitImpact"),
    "Carry": ("BodyDrop", "BodyPickup"),
    "Pool": ("PoolDeposit", "PoolRetrieve"),
    "Painting": ("PaintComplete", "PaintStroke"),
    "Altar": ("AltarComplete", "AltarLoop", "AltarPlace"),
    "Potions": ("PotionPickup",),
    "Rewards": ("CoinReward",),
    "UI": ("UIClick", "UIClose", "UIInteractConfirm", "UIOpen", "UIUpgradeFail", "UIUpgradeMax", "UIUpgradeSuccess", "ToolEquip", "ToolUnequip"),
    "Horror": (*_HORROR_NAMES, "MonsterBDeathFX", "MonsterCDeathFX"),
}
SFX_CATEGORIES = {name: group for group, names in SFX_GROUPS.items() for name in names}


def build_setup_code(sounds, creator_type, creator_id, place_id=None):
    templates = {}
    for source_name, item in sounds.items():
        name = "BGMDay" if source_name == "BGM" else source_name
        if name in templates:
            raise ValueError(f"Duplicate Sound template: {name}")
        monster_target = resolve_monster_sound_target(name)
        if monster_target:
            model_name, cue_name = monster_target
            templates[name] = {**item, "category": None, "modelName": model_name, "cueName": cue_name}
        else:
            category = None if name in ("BGMDay", "BGMNight") else SFX_CATEGORIES.get(name, "Other")
            templates[name] = {**item, "category": category}
    payload = json.dumps(json.dumps(templates, ensure_ascii=True))
    enum = 'Group' if creator_type == 'group' else 'User'
    place_guard = ""
    if place_id is not None:
        if place_id <= 0:
            raise ValueError("place-id must be positive")
        place_guard = f'assert(game.PlaceId == {place_id}, "Place mismatch")\n'
    return f'''{place_guard}assert(not game:GetService("RunService"):IsRunning(), "Edit mode required")
assert(game.CreatorType == Enum.CreatorType.{enum} and game.CreatorId == {int(creator_id)}, "Creator mismatch")
local sounds = game:GetService("HttpService"):JSONDecode({payload})
local storage = game:GetService("ReplicatedStorage")
local service = game:GetService("SoundService")
local folder = storage:FindFirstChild("Sounds")
assert(not folder or folder:IsA("Folder"), "Sounds must be a Folder")
local modelsFolder = storage:FindFirstChild("Models")
local charsFolder = if modelsFolder then modelsFolder:FindFirstChild("Characters") else nil
local existingTemplates = {{}}
for name, item in pairs(sounds) do
    assert(item.assetId:match("^%d+$"), "Invalid asset ID")
    if item.modelName then
        local model = if charsFolder then charsFolder:FindFirstChild(item.modelName) else nil
        assert(model and model:IsA("Model"), "Missing monster model: " .. tostring(item.modelName))
        local modelSounds = model:FindFirstChild("Sounds")
        assert(not modelSounds or modelSounds:IsA("Folder"), "Invalid Sounds folder on " .. tostring(item.modelName))
        local existing = if modelSounds then modelSounds:FindFirstChild(item.cueName) else nil
        assert(not existing or existing:IsA("Sound"), "Invalid Sound template: " .. name)
        existingTemplates[name] = existing
    else
        local category = item.category
        local group = category and folder and folder:FindFirstChild(category)
        assert(not group or group:IsA("Folder"), "Invalid SFX folder: " .. tostring(category))
        local existing = if category then folder and folder:FindFirstChild(name, true) else service:FindFirstChild(name)
        assert(not existing or existing:IsA("Sound"), "Invalid Sound template: " .. name)
        existingTemplates[name] = existing
    end
end
for name, item in pairs(sounds) do
    local sound = existingTemplates[name]
    local parent = service
    if item.modelName then
        local model = charsFolder:FindFirstChild(item.modelName)
        local modelSounds = model:FindFirstChild("Sounds")
        if not modelSounds then
            modelSounds = Instance.new("Folder")
            modelSounds.Name = "Sounds"
            modelSounds.Parent = model
        end
        parent = modelSounds
        if not sound then
            sound = Instance.new("Sound")
            sound.Name = item.cueName
            sound.Looped = (item.cueName == "Breathing")
        end
    else
        local category = item.category
        if category then
            if not folder then
                folder = Instance.new("Folder")
                folder.Name = "Sounds"
                folder.Parent = storage
            end
            parent = folder:FindFirstChild(category)
            if not parent then
                parent = Instance.new("Folder")
                parent.Name = category
                parent.Parent = folder
            end
        end
        if not sound then
            sound = Instance.new("Sound")
            sound.Name = name
            sound.Looped = (not category) or (name == "RitualRiftLoop")
            if name == "MonsterBDeathFX" or name == "MonsterCDeathFX" then
                local isB = name == "MonsterBDeathFX"
                sound.Volume = if isB then 0.65 else 0.72
                sound.RollOffMode = Enum.RollOffMode.InverseTapered
                sound.RollOffMinDistance = if isB then 6 else 8
                sound.RollOffMaxDistance = if isB then 72 else 100
            end
        end
    end
    sound.SoundId = "rbxassetid://" .. item.assetId
    sound.Parent = parent
end
return "Selected Sound templates updated; tuning preserved"
'''


def build_audio_baseline_code(place_id=None):
    """Emit read-only Luau to inspect SoundService listener, SoundGroups, BGM, and SFX templates."""
    place_guard = ""
    if place_id is not None:
        if place_id <= 0:
            raise ValueError("place-id must be positive")
        place_guard = f'assert(game.PlaceId == {place_id}, "Place mismatch")\n'
    return f'''{place_guard}local http = game:GetService("HttpService")
local runService = game:GetService("RunService")
local soundService = game:GetService("SoundService")
local storage = game:GetService("ReplicatedStorage")

local okListener, listenerType, listenerTarget = pcall(function()
    return soundService:GetListener()
end)

local soundGroups = {{}}
for _, inst in ipairs(soundService:GetDescendants()) do
    if inst:IsA("SoundGroup") then
        table.insert(soundGroups, {{
            name = inst.Name,
            volume = inst.Volume,
            path = inst:GetFullName(),
        }})
    end
end
table.sort(soundGroups, function(a, b) return a.path < b.path end)

local bgmSounds = {{}}
for _, inst in ipairs(soundService:GetChildren()) do
    if inst:IsA("Sound") then
        table.insert(bgmSounds, {{
            name = inst.Name,
            soundId = inst.SoundId,
            volume = inst.Volume,
            looped = inst.Looped,
            playing = inst.IsPlaying,
            playbackSpeed = inst.PlaybackSpeed,
            soundGroup = if inst.SoundGroup then inst.SoundGroup.Name else nil,
        }})
    end
end
table.sort(bgmSounds, function(a, b) return a.name < b.name end)

local sfxTemplates = {{}}
local soundsFolder = storage:FindFirstChild("Sounds")
if soundsFolder then
    for _, inst in ipairs(soundsFolder:GetDescendants()) do
        if inst:IsA("Sound") then
            local category = if inst.Parent and inst.Parent ~= soundsFolder then inst.Parent.Name else nil
            table.insert(sfxTemplates, {{
                name = inst.Name,
                category = category,
                soundId = inst.SoundId,
                volume = inst.Volume,
                looped = inst.Looped,
                playbackSpeed = inst.PlaybackSpeed,
                rollOffMinDistance = inst.RollOffMinDistance,
                rollOffMaxDistance = inst.RollOffMaxDistance,
                rollOffMode = inst.RollOffMode.Name,
                soundGroup = if inst.SoundGroup then inst.SoundGroup.Name else nil,
            }})
        end
    end
end
table.sort(sfxTemplates, function(a, b) return a.name < b.name end)

local monsterSoundTemplates = {{}}
local modelsFolder = storage:FindFirstChild("Models")
local charsFolder = if modelsFolder then modelsFolder:FindFirstChild("Characters") else nil
if charsFolder then
    for _, model in ipairs(charsFolder:GetChildren()) do
        if model:IsA("Model") then
            local mSounds = model:FindFirstChild("Sounds")
            if mSounds and mSounds:IsA("Folder") then
                for _, inst in ipairs(mSounds:GetDescendants()) do
                    if inst:IsA("Sound") then
                        local slotName = if inst.Parent and inst.Parent ~= mSounds then inst.Parent.Name .. "/" .. inst.Name else inst.Name
                        table.insert(monsterSoundTemplates, {{
                            modelName = model.Name,
                            cueName = slotName,
                            soundId = inst.SoundId,
                            volume = inst.Volume,
                            looped = inst.Looped,
                            playbackSpeed = inst.PlaybackSpeed,
                            rollOffMinDistance = inst.RollOffMinDistance,
                            rollOffMaxDistance = inst.RollOffMaxDistance,
                            rollOffMode = inst.RollOffMode.Name,
                            soundGroup = if inst.SoundGroup then inst.SoundGroup.Name else nil,
                        }})
                    end
                end
            end
        end
    end
end
table.sort(monsterSoundTemplates, function(a, b)
    if a.modelName ~= b.modelName then return a.modelName < b.modelName end
    return a.cueName < b.cueName
end)

return http:JSONEncode({{
    placeId = game.PlaceId,
    isRunning = runService:IsRunning(),
    isClient = runService:IsClient(),
    isServer = runService:IsServer(),
    listener = {{
        ok = okListener,
        listenerType = if okListener and listenerType then listenerType.Name else nil,
        target = if okListener and typeof(listenerTarget) == "Instance" then listenerTarget:GetFullName() else nil,
    }},
    soundGroups = soundGroups,
    bgmSounds = bgmSounds,
    sfxTemplates = sfxTemplates,
    monsterSoundTemplates = monsterSoundTemplates,
}})
'''


def selected_sounds(names, sounds_dir, manifest_path, creator_type, creator_id):
    manifest = load_manifest(manifest_path, creator_type, creator_id)
    result = {}
    base = sounds_dir.resolve()
    for name in names:
        item = manifest['sounds'][name]
        path = (base / item['file']).resolve()
        if not path.is_relative_to(base) or not item.get('sha256'):
            raise ValueError('Invalid file or missing hash: ' + name)
        if hashlib.sha256(path.read_bytes()).hexdigest() != item['sha256']:
            raise ValueError('Local audio changed since upload: ' + name)
        result[name] = {'assetId': str(item['assetId'])}
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--names', nargs='+')
    parser.add_argument('--sounds-dir', type=Path)
    parser.add_argument('--manifest', type=Path)
    parser.add_argument('--creator-type', choices=['user', 'group'])
    parser.add_argument('--creator-id', type=int)
    parser.add_argument('--place-id', type=int)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--emit-code', action='store_true')
    mode.add_argument('--emit-baseline-code', action='store_true')
    args = parser.parse_args()
    if args.place_id is not None and args.place_id <= 0:
        parser.error('place-id must be positive')
    if args.emit_baseline_code:
        print(build_audio_baseline_code(args.place_id))
        return
    missing = [
        flag for flag, val in (
            ('--names', args.names),
            ('--sounds-dir', args.sounds_dir),
            ('--manifest', args.manifest),
            ('--creator-type', args.creator_type),
            ('--creator-id', args.creator_id),
        )
        if val is None
    ]
    if missing:
        parser.error('the following arguments are required with --emit-code: ' + ', '.join(missing))
    if args.creator_id <= 0:
        parser.error('creator-id must be positive')
    sounds = selected_sounds(args.names, args.sounds_dir, args.manifest, args.creator_type, args.creator_id)
    print(build_setup_code(sounds, args.creator_type, args.creator_id, args.place_id))


if __name__ == '__main__':
    main()
