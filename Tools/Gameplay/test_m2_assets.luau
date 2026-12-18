-- 阶段 M2 资产与 Edit 构建契约回归：反序列化分类后的 GameModels.rbxm 并核验 build-automation-assets.luau
local fs = require("@lune/fs")
local R = require("@lune/roblox")

local count = 0
local function check(value, label)
	assert(value, label)
	count += 1
end

local roots = R.deserializeModel(fs.readFile("Assets/Models/GameModels.rbxm"))
check(#roots == 1 and roots[1].Name == "Models", "GameModels.rbxm has Models root")
local models = roots[1]
local characters = models:FindFirstChild("Characters")
local items = models:FindFirstChild("Items")
check(characters ~= nil and characters:IsA("Folder"), "Models.Characters folder exists in GameModels.rbxm")
check(items ~= nil and items:IsA("Folder"), "Models.Items folder exists in GameModels.rbxm")
check(characters:FindFirstChild("WhiteR15") == nil, "Retired WhiteR15 removed from Characters in GameModels.rbxm")
local people = characters:FindFirstChild("WhiteR15-People")
check(people ~= nil and people:IsA("Model"), "WhiteR15-People template is archived")
check(people.PrimaryPart == people:FindFirstChild("HumanoidRootPart"), "WhiteR15-People has a rig root")
check(people:GetAttribute("SurfaceVersion") == 3, "WhiteR15-People uses its own paint geometry")
check(type(people:GetAttribute("PaintBaseTexture")) == "string", "WhiteR15-People has a base paint atlas")
local peopleParts, peopleJoints = 0, 0
for _, part in people:GetChildren() do
	if part:IsA("MeshPart") then
		peopleParts += 1
		check(part.Material == R.Enum.Material.Plastic, part.Name .. " retains the People material")
		check(part:GetAttribute("Paintable") == true and part:GetAttribute("SurfaceVersion") == 3, part.Name .. " is paintable")
	end
end
for _, joint in people:GetDescendants() do
	if joint:IsA("Motor6D") then
		peopleJoints += 1
		check(joint.Part0.Parent == people and joint.Part1.Parent == people, joint.Name .. " connects the People rig")
	end
end
check(peopleParts == 15 and peopleJoints == 15, "WhiteR15-People has a complete R15 mesh rig")
check(items:FindFirstChild("Potion") ~= nil, "Potion preserved under Items in GameModels.rbxm")
check(models:FindFirstChild("Club") == nil, "Retired Club removed from GameModels.rbxm")
check(models:FindFirstChild("UnlockPad") == nil, "Edit-only UnlockPad removed from GameModels.rbxm")
check(models:FindFirstChild("NeonContractDistrict") == nil, "Static NeonContractDistrict removed from GameModels.rbxm")
local function readUri(inst, legacyProp, contentProp)
	local contentOk, contentVal = pcall(function()
		return inst[contentProp]
	end)
	if contentOk and contentVal ~= nil then
		local uri = if type(contentVal) == "string" then contentVal else (contentVal.Uri or tostring(contentVal))
		if uri ~= "" then
			return uri
		end
	end
	local legacyOk, legacyVal = pcall(function()
		return inst[legacyProp]
	end)
	return if legacyOk and type(legacyVal) == "string" then legacyVal else ""
end

local bruteAppearances = {}
for _, bruteName in { "HellBrute_1", "HellBrute_2" } do
	local brute = characters:FindFirstChild(bruteName)
	check(brute ~= nil and brute:IsA("Model"), bruteName .. " template exists under Characters in GameModels.rbxm")
	local hrp = brute:FindFirstChild("HumanoidRootPart")
	local hum = brute:FindFirstChildOfClass("Humanoid")
	check(hrp ~= nil and brute.PrimaryPart == hrp, bruteName .. " uses HumanoidRootPart as PrimaryPart")
	check(hum ~= nil and hum.RigType == R.Enum.HumanoidRigType.R6, bruteName .. " uses an R6 Humanoid")
	check(hum ~= nil and hum:FindFirstChildOfClass("Animator") ~= nil, bruteName .. " has an Animator")
	local rootJoint = if hrp then hrp:FindFirstChild("RootJoint") else nil
	check(rootJoint ~= nil and rootJoint:IsA("Motor6D"), bruteName .. " has RootJoint Motor6D")
	local torso = brute:FindFirstChild("Torso")
	check(torso ~= nil, bruteName .. " has R6 Torso")
	for _, jointName in { "Neck", "Right Shoulder", "Left Shoulder", "Right Hip", "Left Hip" } do
		local joint = if torso then torso:FindFirstChild(jointName) else nil
		check(joint ~= nil and joint:IsA("Motor6D"), bruteName .. " Torso has Motor6D: " .. jointName)
	end
	local rightArm = brute:FindFirstChild("Right Arm")
	check(rightArm ~= nil and rightArm:FindFirstChild("RightGripAttachment") ~= nil, bruteName .. " has Right Arm with RightGripAttachment")
	check(brute:GetAttribute("Paintable") == nil and brute:GetAttribute("SurfaceVersion") == nil, bruteName .. " is not a paintable white body")
	for _, desc in brute:GetDescendants() do
		check(desc:GetAttribute("Paintable") == nil and desc:GetAttribute("SurfaceVersion") == nil, bruteName .. " descendant has no paint attribute: " .. desc.Name)
		check(not desc:IsA("LuaSourceContainer"), bruteName .. " contains no scripts: " .. desc.Name)
	end
	local shirt = brute:FindFirstChildOfClass("Shirt")
	local pants = brute:FindFirstChildOfClass("Pants")
	local bodyColors = brute:FindFirstChildOfClass("BodyColors")
	local shirtUri = if shirt then readUri(shirt, "ShirtTemplate", "ShirtTemplateContent") else ""
	local pantsUri = if pants then readUri(pants, "PantsTemplate", "PantsTemplateContent") else ""
	check(shirtUri == "http://www.roblox.com/asset/?id=14103162", bruteName .. " uses 32037358 shirt")
	check(pants == nil and pantsUri == "", bruteName .. " has no unapproved 14103237 pants")
	check(bodyColors ~= nil, bruteName .. " has BodyColors")
	local head = brute:FindFirstChild("Head")
	check(head ~= nil, bruteName .. " has Head")
	check(head:FindFirstChildOfClass("SpecialMesh") ~= nil, bruteName .. " Head has SpecialMesh")
	local decalsByFace = {}
	for _, child in head:GetChildren() do
		if child:IsA("Decal") then
			decalsByFace[child.Face.Name] = readUri(child, "Texture", "TextureContent")
		end
	end
	check(decalsByFace.Front == "rbxassetid://12132774", bruteName .. " head front uses 32037358 face decal")
	for _, faceName in { "Back", "Top", "Left", "Right" } do
		check(decalsByFace[faceName] == "rbxassetid://26497333", bruteName .. " head side/top uses 32037358 decal: " .. faceName)
	end
	bruteAppearances[bruteName] = {
		shirt = shirtUri,
		pants = pantsUri,
		head = bodyColors.HeadColor3,
		torso = bodyColors.TorsoColor3,
	}
end
check(
	bruteAppearances.HellBrute_1.shirt == bruteAppearances.HellBrute_2.shirt
		and bruteAppearances.HellBrute_1.pants == bruteAppearances.HellBrute_2.pants
		and bruteAppearances.HellBrute_1.head == bruteAppearances.HellBrute_2.head
		and bruteAppearances.HellBrute_1.torso == bruteAppearances.HellBrute_2.torso,
	"HellBrute variants keep unified 32037358 appearance"
)
local clerk = characters:FindFirstChild("AutoClerk")
check(clerk ~= nil and clerk:IsA("Model"), "AutoClerk template exists under Characters in GameModels.rbxm")
check(clerk:FindFirstChild("HumanoidRootPart") ~= nil, "AutoClerk has HumanoidRootPart")
check(clerk:FindFirstChildOfClass("Humanoid") == nil, "A05 is a mechanical rig")
check(clerk:GetAttribute("Paintable") == nil and clerk:GetAttribute("SurfaceVersion") == nil, "AutoClerk is not a paintable white body")
for _, partName in { "Head_glass", "Hull_white", "Rack_frame" } do
	local part = clerk:FindFirstChild(partName,true)
	check(part ~= nil and part:IsA("BasePart"), "AutoClerk has baked part: " .. partName)
end
for _, legacyName in { "Bottle", "Neck", "HeldPotionCore", "HeldPotionStopper" } do
	check(clerk:FindFirstChild(legacyName, true) == nil, "AutoClerk removes legacy potion placeholder: " .. legacyName)
end
for i = 1, 6 do
	check(clerk:FindFirstChild("Slot"..i,true):IsA("Attachment"),"A05 slot "..i)
end
for _, side in {"L","R"} do
	check(clerk:FindFirstChild("Wrist"..side.."Joint",true):GetAttribute("Reach") ~= nil,"A05 calibrated wrist "..side)
end
local mountedVfx = models.Effects and models.Effects:FindFirstChild("MountedVfx")
check(mountedVfx ~= nil and mountedVfx:FindFirstChild("AutoClerk_HeldPotionLight") == nil, "MountedVfx removes unused AutoClerk_HeldPotionLight")
check(clerk.Head.Head_glass.Transparency == 0, "AutoClerk shows the visor")

local builder = fs.readFile("Tools/Gameplay/build-automation-assets.luau")
check(string.find(builder, 'workspace:WaitForChild("NeonContractDistrict")', 1, true) ~= nil, "build-automation-assets targets static Workspace.NeonContractDistrict")
check(string.find(builder, "pad.Parent = modelsFolder", 1, true) == nil, "build-automation-assets does not persist UnlockPad into ReplicatedStorage.Models")
check(string.find(builder, "TextWrapped = false", 1, true) == nil, "build-automation-assets does not reset TextScaled via TextWrapped=false")
check(string.find(builder, "AutoClerkStation", 1, true) == nil, "build-automation-assets removes AutoClerkStation model")
for _, token in {
	"FastChuteCover",
	"FastChuteLanding",
	"BrutePost",
	"AutoRuneMachine",
	"AutoSmelterMachine",
	"AutoPotionRack",
	"ClerkSpawnAnchor",
	"Box_001_West",
	"Box_001_East",
	"Box_001_NorthStrip",
	"Box_001_SouthStrip",
	"SouthFoundation_Side",
	"PerimeterJumpBarrier",
	"FAST DROP CHUTE",
	"AutoLocalize = false",
	"A00_FastChute",
	"A01_Brute1",
	"A02_Brute2",
	"A03_AutoRune",
	"A04_AutoSmelter",
	"A05_AutoClerk",
} do
	check(string.find(builder, token, 1, true) ~= nil, "build-automation-assets contains: " .. token)
end

for _, monsterName in { "MonsterA_Fog", "MonsterB_Ritual", "MonsterC_Hatch" } do
	local monster = characters:FindFirstChild(monsterName)
	check(monster ~= nil and monster:IsA("Model"), monsterName .. " archived under Characters in GameModels.rbxm")
	local rootPart = if monster then monster:FindFirstChild("RootPart") else nil
	local vfxInst = if monster then monster:FindFirstChild("VfxInstance") else nil
	local triggerPart = if monster then monster:FindFirstChild("AttackTriggerRange") else nil
	local hitPart = if monster then monster:FindFirstChild("AttackHitRange") else nil
	check(monster ~= nil and monster.PrimaryPart == rootPart and rootPart ~= nil, monsterName .. " uses RootPart as PrimaryPart")
	check(vfxInst ~= nil and vfxInst:IsA("BasePart"), monsterName .. " has VfxInstance")
	check(triggerPart ~= nil and triggerPart:IsA("BasePart"), monsterName .. " has AttackTriggerRange")
	check(hitPart ~= nil and hitPart:IsA("BasePart"), monsterName .. " has AttackHitRange")
	if rootPart then
		for _, weldName in {
			"RootPart_To_VfxInstance",
			"RootPart_To_HumanoidRootPart",
			"RootPart_To_AttackTriggerRange",
			"RootPart_To_AttackHitRange",
		} do
			local w = rootPart:FindFirstChild(weldName)
			check(w ~= nil and w:IsA("WeldConstraint"), monsterName .. " has " .. weldName)
		end
	end
	local mSounds = if monster then monster:FindFirstChild("Sounds") else nil
	check(mSounds ~= nil and mSounds:IsA("Folder"), monsterName .. " has Sounds folder in archive")
	if mSounds then
		for _, cueName in { "Footstep", "Breathing", "Roar", "Alert", "Attack", "Die", "Despawn", "Hurt", "HitPlayer" } do
			local cue = mSounds:FindFirstChild(cueName)
			check(cue ~= nil and cue:IsA("Sound") and tostring((cue :: any).AudioContent):find("rbxassetid://", 1, true) ~= nil, monsterName .. " archives Sound cue " .. cueName)
		end
	end
end

print(string.format("PASS: %d M2 RBXM and Edit recovery builder assertions", count))
