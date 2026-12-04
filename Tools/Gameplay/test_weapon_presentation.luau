-- 官方剑模板契约及正式动作模块的缓存、复制边界、失败与生命周期回归
local fs = require("@lune/fs")
local Roblox = require("@lune/roblox")
local Boundary = require("./WeaponPresentationBoundary")
local Presentation = require("./CharacterPresentation")
local Config = require("./GameConfig")
local assertions = 0
local function Check(value, message)
	assert(value, message)
	assertions += 1
end
local function CheckSword(sword)
	Check(sword and sword:IsA("Tool") and sword.Name == "Club", "stable tool contract")
	Check(sword:GetAttribute("SourceAssetId") == 47433, "official source")
	Check(tostring(sword.Handle.Mesh.MeshContent):find("rbxasset://fonts/sword.mesh", 1, true), "official mesh")
	Check(tostring(sword.Handle.SwordSlash.AudioContent):find("rbxassetid://12222216", 1, true), "archived classic sword sound")
	Check(not sword.CanBeDropped and not sword.Handle.CanTouch and not sword.Handle.CanCollide, "non-physical weapon")
	for _, child in sword:GetDescendants() do
		Check(not child:IsA("LuaSourceContainer") and not child:IsA("Camera"), "sanitized prefab")
	end
end
local single = Roblox.deserializeModel(fs.readFile("Assets/Models/ClassicSword.rbxm"))
local full = Roblox.deserializeModel(fs.readFile("Assets/Models/GameModels.rbxm"))
CheckSword(single[1])
local audioManifest = require("@lune/serde").decode("json", fs.readFile("Assets/Sounds/audio_manifest.json"))
Check(Config.Assets.Sounds.WeaponSlash == "rbxassetid://" .. audioManifest.sounds.AttackSwing.assetId, "active fallback uses the project swing")
Check(full[1]:FindFirstChild("Club") == nil, "retired Club excluded from GameModels.rbxm")
local weapons = full[1]:FindFirstChild("Weapons")
Check(weapons ~= nil and weapons:IsA("Folder"), "GameModels.rbxm contains Weapons folder")
local gunNames = {
	"Gun4_0", "Gun4_2", "Gun4_3", "Gun31_0", "Gun30_0", "Gun5_3",
	"Gun9_2", "Gun25_0", "Gun8_2", "Gun12_1", "Gun19_1", "Gun17_3",
}
for _, legacyName in { "W01_RustyPan", "W02_IronCrowbar", "W03_DemonScimitar", "W04_ReaperScythe", "W05_VoidCannon", "W06_AbyssalHammer" } do
	Check(weapons and weapons:FindFirstChild(legacyName) == nil, "legacy melee weapon removed: " .. legacyName)
end
local starterStick = weapons and weapons:FindFirstChild("Melee_WoodStick")
Check(starterStick and starterStick:IsA("Tool") and not starterStick.CanBeDropped, "starter melee stick exists under Weapons")
local stickHandle = starterStick and starterStick:FindFirstChild("Handle")
local stickTrailAnchor = stickHandle and stickHandle:FindFirstChild("SwingTrailAnchor")
Check(
	stickTrailAnchor ~= nil
		and stickTrailAnchor:HasTag("ClientVfxAnchor")
		and stickTrailAnchor:GetAttribute("VfxId") == "Melee_WoodStick_SwingTrail",
	"starter stick has Handle and SwingTrailAnchor"
)
for _, name in gunNames do
	local tool = weapons and weapons:FindFirstChild(name)
	Check(tool and tool:IsA("Tool") and not tool.CanBeDropped, "active gun template exists under Weapons: " .. name)
	local handle = tool and tool:FindFirstChild("Handle")
	Check(handle and handle:IsA("BasePart"), "gun has Handle: " .. name)
	Check(handle and handle:FindFirstChild("SoundsAttachment") ~= nil, "gun has SoundsAttachment: " .. name)
	Check(tool and tool:FindFirstChild("MuzzleAttachment", true) ~= nil, "gun has MuzzleAttachment: " .. name)
	local anims = tool and tool:FindFirstChild("Animations")
	local idle = anims and anims:FindFirstChild("Idle")
	local shoot = anims and anims:FindFirstChild("Shoot")
	Check(idle and idle:IsA("Animation") and shoot and shoot:IsA("Animation"), "gun has Idle and Shoot animations: " .. name)
	local hasPackageLink = false
	for _, desc in (if tool then tool:GetDescendants() else {}) do
		if desc:IsA("PackageLink") then
			hasPackageLink = true
			break
		end
	end
	Check(not hasPackageLink, "gun has no PackageLink: " .. name)
end
local effects = full[1]:FindFirstChild("Effects")
Check(effects and effects:IsA("Folder") and effects:FindFirstChild("ThrowAim"), "existing ThrowAim effect stays archived")
for _, legacyEffect in { "W03_DemonScimitar", "W04_ReaperScythe", "W05_VoidCannon", "W06_AbyssalHammer" } do
	Check(effects and effects:FindFirstChild(legacyEffect) == nil, "legacy slash effect removed: " .. legacyEffect)
end
for _, fxName in { "Bullet1", "Bullet2", "LivingOrganismImpact", "NonLivingThingImpact", "ExplosionEffect" } do
	local fx = effects and effects:FindFirstChild(fxName)
	Check(fx ~= nil, "gun effect template exists under Effects: " .. fxName)
end

local mountedVfx = effects and effects:FindFirstChild("MountedVfx")
local stickTrailBucket = mountedVfx and mountedVfx:FindFirstChild("Melee_WoodStick_SwingTrail")
Check(stickTrailBucket ~= nil and stickTrailBucket:FindFirstChild("SwingTrail") ~= nil, "MountedVfx contains Melee_WoodStick_SwingTrail")

local character = Boundary.Character()
local view = Presentation.new()
view:Swing(2, 0)
Check(Boundary.loads == 0, "observers rely on animation replication")
view:Swing(1, 0)
local track = view.attack.track
Check(Boundary.loads == 1 and Boundary.plays == 1, "one immediate local playback")
view:HitStop(0.16,false)
Check(track.Speed==0,"predicted hit pauses swing")
view:Apply(0.16+Config.Combat.HitFeedback.StopSeconds)
Check(track.Speed==1,"swing resumes original speed")
view:HitStop(0.16+Config.Combat.HitFeedback.StopSeconds,true)
Check(track.Speed==0,"confirmed final can extend same stop")
view:Apply(0.16+Config.Combat.HitFeedback.FinalStopSeconds)
Check(track.Speed==1,"extended stop restores speed")
Check(track.Priority == Roblox.Enum.AnimationPriority.Action and not track.Looped, "one-shot action priority")
view:Swing(1, 0.6)
Check(Boundary.loads == 1 and Boundary.plays == 2, "reuse track across attacks")
character.tool.Unequipped:Fire()
Check(view.attack == nil and not track.IsPlaying and Boundary.destroyed == 1, "unequip releases attack")
view:Swing(1, 1)
Boundary.Players.LocalPlayer.painting = true
Boundary.Players.LocalPlayer.paintingChanged:Fire()
Check(view.attack == nil, "painting interrupts attack")
local plays = Boundary.plays
view:Swing(1, 2)
Check(Boundary.plays == plays, "painting blocks prediction")
Boundary.Players.LocalPlayer.painting = false
view:Swing(1, 3)
character.humanoid.Health = 0
character.humanoid.Died:Fire()
Check(view.attack == nil, "death releases attack")
character = Boundary.Character()
view:Swing(1, 4)
Boundary.Players.LocalPlayer.CharacterRemoving:Fire()
Check(view.attack == nil, "respawn releases old track")
view:Swing(1, 5)
view.carriers[1] = true
view:Apply(5)
Check(view.attack and view.attack.track.IsPlaying, "starting carry keeps the current swing")
Check(view.attack.track.Priority == Roblox.Enum.AnimationPriority.Action2, "carry lifts swing priority above idle")
Check(view.carry and view.carry.track and view.carry.track.IsPlaying, "bare-hand carrying with weapon still plays left-hand carry animation")
Check(view.carry.track.Priority == Roblox.Enum.AnimationPriority.Action4 and view.carry.track.Looped, "carry track is looping Action4")
character.tool.Parent = nil
character:SetAttribute("Upgrade_carryTool", 2)
character.carryRig = {}
view:Apply(5.2)
Check(view.carry == nil, "carrying with Lv.2+ rig does not play bare-hand carry animation")
character:SetAttribute("Upgrade_carryTool", 1)
character.carryRig = nil
view:Apply(5.5)
Check(view.carry and view.carry.track and view.carry.track.IsPlaying, "bare-hand carrying without weapon loads and plays carry animation")
Check(view.carry.track.Priority == Roblox.Enum.AnimationPriority.Action4 and view.carry.track.Looped, "carry track remains looping Action4")
character.tool.Parent = character
plays = Boundary.plays
view:Swing(1, 6)
view:Apply(6)
Check(Boundary.plays == plays + 1 and view.carry and view.carry.track and view.carry.track.IsPlaying, "equipping weapon and swinging keeps bare-hand left-hand carry animation")
Check(view.attack.track.Priority == Roblox.Enum.AnimationPriority.Action2, "swing stays Action2 below Action4 left-hand carry")
view.carriers[1] = nil
view:Apply(6.5)
Check(view.carry == nil, "releasing carry keeps carry track cleared")
Check(view.attack.track.Priority == Roblox.Enum.AnimationPriority.Action, "releasing carry restores normal swing priority")
view:StopSwing()
Boundary.failLoad = true
local ok = pcall(function() view:Swing(1, 7) end)
Check(ok and view.attack.track == nil, "unavailable animation does not block request caller")
local loads = Boundary.loads
view:Swing(1, 8)
Check(Boundary.loads == loads, "failed loads do not retry every attack")
Boundary.failLoad = false
view:Swing(1, 9, "rbxassetid://111111")
local loadsAfterFirstCustom = Boundary.loads
Check(loadsAfterFirstCustom == loads + 1, "loads first custom weapon animationId")
view:Swing(1, 10, "rbxassetid://222222")
Check(Boundary.loads == loadsAfterFirstCustom + 1, "loads second custom weapon animationId")
view:Swing(1, 11, "rbxassetid://111111")
Check(Boundary.loads == loadsAfterFirstCustom + 1, "reuses cached AnimationTrack when switching back")
local destroyedBeforeCleanup = Boundary.destroyed
view:Destroy()
Check(Boundary.destroyed == destroyedBeforeCleanup + 2, "releases all cached weapon tracks on destroy")
Check(view.attack == nil and view.preload == nil, "owner releases resources")
print(string.format("PASS: %d sword asset and presentation assertions (production module; mocked animator/events)", assertions))
