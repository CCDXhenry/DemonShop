-- 工位距离、药水隔离、重生保护与循环音效离线边界
local R = require('@lune/roblox')
local CFrame, Vector3, Color3, Instance, Enum = R.CFrame, R.Vector3, R.Color3, R.Instance, R.Enum

local B = {
	now = 100,
	clock = 10,
	occluded = false,
	broadcasts = {},
	notices = {},
	requests = {},
	soundPlays = {},
	stoppedSounds = 0,
	waitOverride = nil :: ((any, string, number?) -> any)?,
	playerList = {},
	extraWorld = {},
	soundRoot = Instance.new('Folder'),
	_signals = setmetatable({}, { __mode = 'k' }),
	_attrs = setmetatable({}, { __mode = 'k' }),
}

function B.NewSignal()
	local listeners = {}
	local s = {}
	function s:Connect(callback)
		local c = { Connected = true }
		function c:Disconnect()
			self.Connected = false
		end
		table.insert(listeners, { callback = callback, connection = c, once = false })
		return c
	end
	function s:Once(callback)
		local c = { Connected = true }
		function c:Disconnect()
			self.Connected = false
		end
		table.insert(listeners, { callback = callback, connection = c, once = true })
		return c
	end
	function s:Fire(...)
		for _, entry in table.clone(listeners) do
			if entry.connection.Connected then
				if entry.once then
					entry.connection.Connected = false
				end
				entry.callback(...)
			end
		end
	end
	function s:Count()
		local n = 0
		for _, entry in listeners do
			if entry.connection.Connected then
				n += 1
			end
		end
		return n
	end
	return s
end

function B.Signal(obj, name)
	local map = B._signals[obj]
	if not map then
		map = {}
		B._signals[obj] = map
	end
	if not map[name] then
		map[name] = B.NewSignal()
	end
	return map[name]
end

function B.WaitForChild(obj, name, timeout)
	if B.waitOverride then
		return B.waitOverride(obj, name, timeout)
	end
	return obj:FindFirstChild(name)
end

function B.EquipTool(humanoid, tool)
	local character = humanoid and humanoid.Parent
	if not character then
		return
	end
	for _, child in character:GetChildren() do
		if child:IsA('Tool') and child ~= tool then
			local ownerId = child:GetAttribute('OwnerUserId')
			for _, player in B.playerList do
				if not ownerId or player.UserId == ownerId then
					local bp = player:FindFirstChildOfClass('Backpack')
					if bp then
						child.Parent = bp
						B.Signal(child, 'Unequipped'):Fire()
						break
					end
				end
			end
		end
	end
	if tool then
		tool.Parent = character
	end
end

function B.UnequipTools(humanoid)
	local character = humanoid and humanoid.Parent
	if not character then
		return
	end
	for _, child in character:GetChildren() do
		if child:IsA('Tool') then
			local owner = nil
			for _, p in B.playerList do
				if p.Character == character then
					owner = p
					break
				end
			end
			local bp = owner and owner:FindFirstChildOfClass('Backpack')
			if bp then
				child.Parent = bp
				B.Signal(child, 'Unequipped'):Fire()
			end
		end
	end
end

function B.StopSound(_sound)
	B.stoppedSounds += 1
end

function B.PivotTo(model, pose)
	model.WorldPivot = pose
	local primary = model.PrimaryPart
	if primary then
		primary.CFrame = pose
		primary.Position = pose.Position
	end
	local torso = model:FindFirstChild('UpperTorso')
	if torso and torso:IsA('BasePart') then
		torso.CFrame = pose
		torso.Position = pose.Position
	end
end

local function makePart(parent, name, pos, size)
	local p = Instance.new('Part')
	p.Name = name
	p.Size = size or Vector3.new(2, 2, 2)
	p.Position = pos
	p.CFrame = CFrame.new(pos)
	p.Parent = parent
	return p
end

local function attachPrompt(part, distance)
	if distance == nil then
		return nil
	end
	local prompt = Instance.new('ProximityPrompt')
	prompt.Name = 'WorldInteractionPrompt'
	prompt.MaxActivationDistance = distance
	prompt.Parent = part
	return prompt
end

function B.BuildDistrict(ranges)
	ranges = ranges or {}
	local d = Instance.new('Folder')
	d.Name = 'NeonContractDistrict'

	local pool = Instance.new('Folder')
	pool.Name = 'SoulHoldingPool'
	pool.Parent = d
	makePart(pool, 'DropPointAnchor', Vector3.new(-20, 2, 0))
	local poolPickup = makePart(pool, 'PickupPointAnchor', Vector3.new(-20, 2, 0))
	attachPrompt(poolPickup, ranges.Pool)
	makePart(pool, 'PoolFloor', Vector3.new(-20, 0, 0), Vector3.new(12, 1, 12))
	local poolWalls = Instance.new('Folder')
	poolWalls.Name, poolWalls.Parent = 'AirWalls', pool
	makePart(poolWalls, 'West', Vector3.new(-26.5, 7.5, 0), Vector3.new(1, 16, 12))

	local tableFolder = Instance.new('Folder')
	tableFolder.Name = 'RuneBodyTable'
	tableFolder.Parent = d
	makePart(tableFolder, 'BodyPlacementAnchor', Vector3.new(0, 2, 0))
	local tableInteract = makePart(tableFolder, 'TransferStartAnchor', Vector3.new(0, 2, 0))
	attachPrompt(tableInteract, ranges.Table)

	local altar = Instance.new('Folder')
	altar.Name = 'SoulConversionAltar'
	altar.Parent = d
	local altarAnchor = makePart(altar, 'BodyArrivalAnchor', Vector3.new(20, 2, 0))
	attachPrompt(altarAnchor, ranges.Altar)
	local rest = makePart(altar, 'BodyRest', Vector3.new(20, 1.25, 0), Vector3.new(9, 0.5, 5))
	local mouth = Instance.new('Attachment')
	mouth.Name = 'FurnaceMouth'
	mouth.Position = Vector3.new(0, 4, 0)
	mouth.Parent = rest

	local display = Instance.new('Folder')
	display.Name = 'SoulCrystalDisplay'
	display.Parent = d
	local shelfAnchor = makePart(display, 'StockPickupAnchor', Vector3.new(40, 2, 0))
	attachPrompt(shelfAnchor, ranges.Shelf)
	local points = Instance.new('Folder')
	points.Name = 'PotionPoints'
	points.Parent = display
	makePart(points, 'Point1', Vector3.new(40, 3, 0))
	makePart(points, 'Point2', Vector3.new(43, 3, 0))

	local sigil = makePart(d, 'SummoningSubmitAnchor', Vector3.new(60, 2, 0))
	attachPrompt(sigil, ranges.Sigil)

	makePart(d, 'StreetSpawn', Vector3.new(0, 2, 20))

	local deck = Instance.new('Folder'); deck.Name = 'deck'; deck.Parent = d
	local gen = Instance.new('Folder'); gen.Name = 'Generated'; gen.Parent = deck
	local street = Instance.new('Folder'); street.Name = 'Street'; street.Parent = gen
	local void = Instance.new('Folder'); void.Name = 'Raised Street Deck With Stair Void'; void.Parent = street
	makePart(void, 'Box_005', Vector3.new(0, 20.04, -63), Vector3.new(180, 0.08, 26))

	local autoLine = Instance.new('Folder')
	autoLine.Name = 'AutomationLine'
	autoLine.Parent = d

	local brutePost = Instance.new('Model')
	brutePost.Name = 'BrutePost'
	brutePost.Parent = autoLine
	makePart(brutePost, 'Brute1SpawnAnchor', Vector3.new(-54.0, 20.445, -41.0), Vector3.new(0.1, 0.1, 0.1))
	makePart(brutePost, 'Brute2SpawnAnchor', Vector3.new(-50.2, 20.445, -41.0), Vector3.new(0.1, 0.1, 0.1))

	local cover = Instance.new('Model')
	cover.Name = 'FastChuteCover'
	cover.Parent = autoLine
	local coverPlate = makePart(cover, 'CoverPlate', Vector3.new(-58.8, 21.22, -28.75), Vector3.new(18, 0.35, 13.5))
	coverPlate.CanCollide = true
	coverPlate.CanQuery = true
	coverPlate.CanTouch = true

	local opening = makePart(autoLine, 'FastChuteOpening', Vector3.new(-58.8, 21.397, -28.75), Vector3.new(18, 1, 13.5))
	opening.CanCollide = false
	opening.CanQuery = false
	local baffles = Instance.new('Folder')
	baffles.Name, baffles.Parent = 'ChuteThrowBaffles', autoLine
	for _, name in { 'West', 'East', 'Back' } do
		local wall = makePart(baffles, name, Vector3.new(-58.8, 28.5, -28.75))
		wall.CanCollide, wall.CanQuery = false, false
	end
	makePart(autoLine, 'ChuteTopDropAnchor', Vector3.new(-58.8, 21.797, -37.25))
	local chutePrompt = makePart(autoLine, 'ChutePromptAnchor', Vector3.new(-53.6, 22.397, -37.25))
	attachPrompt(chutePrompt, ranges.Chute or 8)

	local landing = Instance.new('Model')
	landing.Name = 'FastChuteLanding'
	landing.Parent = autoLine
	local dropZone = makePart(landing, 'DropZone', Vector3.new(-58.8, 1.0, -28.5), Vector3.new(24, 1.4, 16))
	dropZone.CanCollide = false
	local landingWalls = Instance.new('Folder')
	landingWalls.Name, landingWalls.Parent = 'AirWalls', landing
	makePart(landingWalls, 'West', Vector3.new(-71.3, 8.3, -28.5), Vector3.new(1, 16, 16))
	makePart(landing, 'LandingAnchor', Vector3.new(-58.8, 1.15, -28.5))
	local chutePickup = makePart(landing, 'ChutePickupAnchor', Vector3.new(-58.8, 1.8, -20.1))
	attachPrompt(chutePickup, ranges.ChutePickup or 8)

	local autoRune = Instance.new('Model')
	autoRune.Name = 'AutoRuneMachine'
	autoRune.Parent = autoLine
	makePart(autoRune, 'WorkBedAnchor', Vector3.new(-19.0, 4.4, -27.0))
	makePart(autoRune, 'OutputPadAnchor', Vector3.new(-12, 4.25, -27.0))
	local outputPrompt = makePart(autoRune, 'OutputPromptAnchor', Vector3.new(-12, 3.0, -22.2))
	attachPrompt(outputPrompt, ranges.AutoOutput or 8)

	local autoSmelter = Instance.new('Model')
	autoSmelter.Name = 'AutoSmelterMachine'
	autoSmelter.Parent = autoLine
	makePart(autoRune, 'TransferRampAnchor', Vector3.new(-16, 2.5, -27))
	makePart(autoRune, 'TransferRampTopAnchor', Vector3.new(-14, 4.5, -27))
	local pass = makePart(autoRune, 'TransferPassAnchor', Vector3.new(-12, 4.5, -27))
	local passLight = Instance.new('PointLight')
	passLight.Name, passLight.Enabled, passLight.Parent = 'TransferPassLight', false, pass
	makePart(autoSmelter, 'FurnaceInletAnchor', Vector3.new(-5, 4.5, -27))
	makePart(autoSmelter, 'MachineCenterAnchor', Vector3.new(-1.0, 4.5, -27.0))
	local autoRack = Instance.new('Model')
	autoRack.Name = 'AutoPotionRack'
	autoRack.Parent = autoSmelter
	local autoPoints = Instance.new('Folder')
	autoPoints.Name = 'PotionPoints'
	autoPoints.Parent = autoRack
	for idx, pt in {
		Vector3.new(7.4, 4.9, -31.0),
		Vector3.new(10.0, 4.9, -31.0),
		Vector3.new(12.6, 4.9, -31.0),
		Vector3.new(7.4, 1.45, -31.0),
		Vector3.new(10.0, 1.45, -31.0),
		Vector3.new(12.6, 1.45, -31.0),
	} do
		makePart(autoPoints, 'PotionPoint' .. tostring(idx), pt)
	end
	local autoShelfPickup = makePart(autoRack, 'AutoShelfPickupAnchor', Vector3.new(10.0, 2.0, -27.2))
	attachPrompt(autoShelfPickup, ranges.AutoShelf or 8)

	makePart(autoLine, 'ClerkSpawnAnchor', Vector3.new(22.0, 0.15, -27.25), Vector3.new(0.1, 0.1, 0.1))

	local padsFolder = Instance.new('Folder')
	padsFolder.Name = 'UnlockPads'
	padsFolder.Parent = autoLine
	local function makePad(name, facilityId, prereqId, prereqLabel, cost, pos)
		local pad = Instance.new('Model')
		pad.Name = name
		pad:SetAttribute('FacilityId', facilityId)
		pad:SetAttribute('PrerequisiteId', prereqId)
		pad:SetAttribute('PrerequisiteLabel', prereqLabel)
		pad:SetAttribute('Cost', cost)
		pad:SetAttribute('PadState', if prereqId == '' then 'Insufficient' else 'Locked')
		pad:SetAttribute('LockedColor', Color3.fromRGB(130, 136, 150))
		pad:SetAttribute('InsufficientColor', Color3.fromRGB(228, 68, 82))
		pad:SetAttribute('ReadyColor', Color3.fromRGB(46, 229, 145))
		local padRoot = makePart(pad, 'RootPart', pos, Vector3.new(0.2, 0.2, 0.2))
		pad.PrimaryPart = padRoot
		makePart(pad, 'OuterRim', pos, Vector3.new(3.4, 0.12, 3.4))
		makePart(pad, 'GlowRing', pos, Vector3.new(3.12, 0.15, 3.12))
		makePart(pad, 'InnerDisc', pos, Vector3.new(2.66, 0.17, 2.66))
		local core = makePart(pad, 'CenterGlyph', pos, Vector3.new(1.15, 0.185, 1.15))
		local light = Instance.new('PointLight')
		light.Name = 'StateLight'
		light.Parent = core
		local tz = makePart(pad, 'TriggerZone', pos + Vector3.new(0, 1.5, 0), Vector3.new(3.4, 3.0, 3.4))
		tz.CanTouch = true
		local guiAnchor = makePart(pad, 'GuiAnchor', pos + Vector3.new(0, 2.55, 0), Vector3.new(0.2, 0.2, 0.2))
		local bb = Instance.new('BillboardGui')
		bb.Name = 'PadGui'
		bb.Enabled = true
		bb.Parent = guiAnchor
		local card = Instance.new('Frame')
		card.Name = 'CardFrame'
		card.Parent = bb
		local stroke = Instance.new('UIStroke')
		stroke.Name = 'BorderStroke'
		stroke.Parent = card
		local accent = Instance.new('Frame')
		accent.Name = 'AccentBarFrame'
		accent.Parent = card
		local prereqText = Instance.new('TextLabel')
		prereqText.Name = 'PrereqText'
		prereqText.Text = prereqLabel
		prereqText.Parent = card
		local priceFrame = Instance.new('Frame')
		priceFrame.Name = 'PriceFrame'
		priceFrame.Parent = card
		local priceStroke = Instance.new('UIStroke')
		priceStroke.Name = 'PriceStroke'
		priceStroke.Parent = priceFrame
		pad.Parent = padsFolder
	end
	makePad('A00_FastChute', 1, 0, 'PRE-REQ: NONE', 250, Vector3.new(-65.8, 21.4, -37.25))
	makePad('A01_Brute1', 2, 1, 'REQUIRES: FAST DROP CHUTE', 1000, Vector3.new(-54.0, 20.345, -44.2))
	makePad('A02_Brute2', 3, 2, 'REQUIRES: HELL BRUTE #1', 2500, Vector3.new(-50.2, 20.345, -44.2))
	makePad('A03_AutoRune', 4, 1, 'REQUIRES: FAST DROP CHUTE', 2000, Vector3.new(-19.0, 0.0, -19.25))
	makePad('A04_AutoSmelter', 5, 4, 'REQUIRES: AUTO RUNE TABLE', 4500, Vector3.new(-1.0, 0.0, -17.25))
	makePad('A05_AutoClerk', 6, 5, 'REQUIRES: AUTO SMELTER', 9000, Vector3.new(22.0, 0.0, -19.25))

	B.district = d
	B.wallPart = makePart(d, 'OccludingWall', Vector3.new(0, 100, 0), Vector3.new(4, 4, 4))
	return d
end

B.BuildDistrict({ Pool = 12, Table = 6, Altar = 10, Shelf = 5, Sigil = 14 })

B.workspace = {
	Gravity = 196.2,
	GetServerTimeNow = function()
		return B.now
	end,
	Blockcast = function()
		return nil
	end,
	FindFirstChild = function(_, name)
		if name == 'NeonContractDistrict' then
			return B.district
		end
		return B.extraWorld[name]
	end,
	WaitForChild = function(_, name)
		if name == 'NeonContractDistrict' then
			return B.district
		end
		return B.extraWorld[name]
	end,
	Raycast = function(_, origin, direction, params)
		local occluder = if B.occluded then B.wallPart else B.cageOccluder
		if occluder then
			for _, excluded in (params and params.FilterDescendantsInstances or {}) do
				if occluder == excluded or occluder:IsDescendantOf(excluded) then return nil end
			end
			return {
				Instance = occluder,
				Position = origin + direction * 0.5,
				Normal = if direction.Magnitude > 0 then -direction.Unit else Vector3.yAxis,
			}
		end
		return nil
	end,
	GetPartBoundsInBox = function()
		return {}
	end,
	GetPartsInPart = function()
		return {}
	end,
}

B.os = {
	clock = function()
		return B.clock
	end,
}

B.RaycastParams = {
	new = function()
		return {}
	end,
}

B.OverlapParams = {
	new = function()
		return {}
	end,
}

B.PhysicsService = {
	IsCollisionGroupRegistered = function()
		return false
	end,
	CollisionGroupSetCollidable = function() end,
}

local modelsFolder = Instance.new('Folder')
modelsFolder.Name = 'Models'
local charactersFolder = Instance.new('Folder')
charactersFolder.Name = 'Characters'
charactersFolder.Parent = modelsFolder
local weaponsFolder = Instance.new('Folder')
weaponsFolder.Name = 'Weapons'
weaponsFolder.Parent = modelsFolder
local carryRigsFolder = Instance.new('Folder')
carryRigsFolder.Name = 'CarryRigs'
carryRigsFolder.Parent = modelsFolder
local itemsFolder = Instance.new('Folder')
itemsFolder.Name = 'Items'
itemsFolder.Parent = modelsFolder
local effectsFolder = Instance.new('Folder')
effectsFolder.Name = 'Effects'
effectsFolder.Parent = modelsFolder
local previewsFolder = Instance.new('Folder')
previewsFolder.Name = 'Previews'
previewsFolder.Parent = modelsFolder

local potionTemplate = Instance.new('Tool')
potionTemplate.Name = 'Potion'
local potionHandle = Instance.new('Part')
potionHandle.Name = 'Handle'
potionHandle.Parent = potionTemplate
potionTemplate.Parent = itemsFolder

local clubTemplate = Instance.new('Tool')
clubTemplate.Name = 'Melee_WoodStick'
local clubHandle = Instance.new('Part')
clubHandle.Name = 'Handle'
clubHandle.Parent = clubTemplate
local soundsAttachment = Instance.new('Attachment')
soundsAttachment.Name = 'SoundsAttachment'
soundsAttachment.Parent = clubHandle
local muzzleAttachment = Instance.new('Attachment')
muzzleAttachment.Name = 'MuzzleAttachment'
muzzleAttachment.Parent = clubHandle
clubTemplate.Parent = weaponsFolder

local whiteTemplate = Instance.new('Model')
whiteTemplate.Name = 'WhiteR15-People'
local whiteHrp = Instance.new('Part')
whiteHrp.Name = 'HumanoidRootPart'
whiteHrp.Size = Vector3.new(2, 2, 1)
whiteHrp.Position = Vector3.new(-20, 2, 0)
whiteHrp.CFrame = CFrame.new(-20, 2, 0)
whiteHrp.Parent = whiteTemplate
local whiteTorso = Instance.new('Part')
whiteTorso.Name = 'UpperTorso'
whiteTorso.Size = Vector3.new(2, 2, 1)
whiteTorso.Position = Vector3.new(-20, 2, 0)
whiteTorso.CFrame = CFrame.new(-20, 2, 0)
whiteTorso:SetAttribute('Paintable', true)
whiteTorso.Parent = whiteTemplate
local whiteHum = Instance.new('Humanoid')
whiteHum.Parent = whiteTemplate
whiteTemplate.PrimaryPart = whiteHrp
whiteTemplate.Parent = charactersFolder
for _, bruteName in { 'HellBrute_1', 'HellBrute_2', 'AutoClerk' } do
	local brute = whiteTemplate:Clone()
	if bruteName == "AutoClerk" then
		brute:FindFirstChildOfClass("Humanoid"):Destroy()
		brute:SetAttribute("HoverHeight",1.2)
	end
	brute.Name = bruteName
	brute.Parent = charactersFolder
end

B.ModelsFolder = modelsFolder

local sounds = {}
function B.MakeSoundTemplate(name, looped)
	local s = {
		Name = name,
		ClassName = 'Sound',
		SoundId = 'rbxassetid://123456',
		Volume = 0.8,
		PlaybackSpeed = 1,
		TimePosition = 0,
		Looped = looped == true,
		SoundGroup = nil,
		Parent = nil,
		Playing = false,
		Ended = B.NewSignal(),
		Stopped = B.NewSignal(),
	}
	local attrs = {}
	function s:SetAttribute(key, value)
		attrs[key] = value
	end
	function s:GetAttribute(key)
		return attrs[key]
	end
	function s:IsA(cls)
		return cls == 'Sound'
	end
	function s:Play()
		self.Playing = true
	end
	function s:Stop()
		if self.Playing then
			self.Playing = false
			self.Stopped:Fire()
		end
	end
	function s:Destroy()
		self.Playing = false
		self.Parent = nil
	end
	function s:Clone()
		local c = B.MakeSoundTemplate(self.Name, self.Looped)
		c.SoundId = self.SoundId
		c.Volume = self.Volume
		c.PlaybackSpeed = self.PlaybackSpeed
		return c
	end
	sounds[name] = s
	return s
end

B.MakeSoundTemplate('AltarLoop', false)
B.MakeSoundTemplate('AltarComplete', false)
B.MakeSoundTemplate('OneShot', false)
B.MakeSoundTemplate('PresetLoop', true)
local dayBGM = B.MakeSoundTemplate('BGMDay', true)
local nightBGM = B.MakeSoundTemplate('BGMNight', true)
nightBGM.SoundId = ''
local paintBGM = B.MakeSoundTemplate('BGMPaint', true)
paintBGM.SoundId = ''

B.SoundsFolder = {
	FindFirstChild = function(_, name, recursive)
		if name == 'AltarLoop' and not recursive then return nil end
		return sounds[name]
	end,
}

local bgmGroup = { Name = 'BGM', Volume = 1 }
function bgmGroup:IsA(cls) return cls == 'SoundGroup' end
local sfxGroup = { Name = 'SoundEffects', Volume = 1 }
function sfxGroup:IsA(cls) return cls == 'SoundGroup' end
local soundGroupsFolder = {
	FindFirstChild = function(_, name)
		if name == 'BGM' then return bgmGroup elseif name == 'SoundEffects' then return sfxGroup end
		return nil
	end,
}
B.SoundService = {
	SetListener = function(_, listenerType, target)
		B.listenerType, B.listenerTarget = listenerType, target
	end,
	IsA = function(_, cls)
		return cls == 'SoundService'
	end,
	FindFirstChild = function(_, name)
		if name == 'BGMDay' then return dayBGM end
		if name == 'BGMNight' then return nightBGM end
		if name == 'BGMPaint' then return paintBGM end
		return if name == 'SoundGroups' then soundGroupsFolder else nil
	end,
}

B.ReplicatedStorage = {
	Models = modelsFolder,
	FindFirstChild = function(_, name)
		if name == 'Models' then
			return modelsFolder
		elseif name == 'Sounds' then
			return B.SoundsFolder
		end
		return nil
	end,
}

local guidCounter = 0
B.HttpService = {
	GenerateGUID = function()
		guidCounter += 1
		return 'guid-' .. tostring(guidCounter)
	end,
}

B.RunService = {
	Heartbeat = B.NewSignal(),
	IsStudio = function()
		return true
	end,
}

B.Players = {
	LocalPlayer = nil,
	GetPlayers = function()
		return B.playerList
	end,
	GetPlayerByUserId = function(_, userId)
		for _, p in B.playerList do
			if p.UserId == userId then
				return p
			end
		end
		return nil
	end,
	GetPlayerFromCharacter = function(_, char)
		for _, p in B.playerList do
			if p.Character == char then
				return p
			end
		end
		return nil
	end,
}

function B.CreateCharacter(player, pos)
	local char = Instance.new('Model')
	char.Name = 'Char_' .. tostring(player.UserId)
	local root = makePart(char, 'HumanoidRootPart', pos)
	makePart(char, 'Head', pos + Vector3.new(0, 1.5, 0))
	makePart(char, 'UpperTorso', pos)
	local hum = Instance.new('Humanoid')
	hum.Health = 100
	hum.WalkSpeed = 16
	hum.JumpPower = 50
	hum.JumpHeight = 7.2
	hum.Parent = char
	char.PrimaryPart = root
	player.Character = char
	return char, hum, root
end

function B.CreatePlayer(userId, pos)
	local player = Instance.new('Player')
	player.Name = 'Player_' .. tostring(userId)
	player.UserId = userId
	local backpack = Instance.new('Backpack')
	backpack.Parent = player
	table.insert(B.playerList, player)
	local char, hum, root = B.CreateCharacter(player, pos or Vector3.zero)
	return player, char, hum, root, backpack
end

function B.ResetPlayers()
	table.clear(B.playerList)
end

B.Net = {
	Broadcast = function(notice)
		table.insert(B.broadcasts, notice)
	end,
	FireNotify = function(player, notice)
		table.insert(B.notices, { player = player, notice = notice })
	end,
	FireRequest = function(request)
		table.insert(B.requests, request)
	end,
	ConnectRequest = function(cb)
		B.requestHandler = cb
		return { Connected = true, Disconnect = function() end }
	end,
}

B.Info = {
	IsActive = function() return true end,
	CanAddCoins = function() return true end,
	AddCoins = function() return true end,
	CanSpendCoins = function(player, amount)
		local coins = player:GetAttribute('Coins') or 0
		return typeof(amount) == 'number' and amount >= 0 and amount % 1 == 0 and coins >= amount
	end,
	SpendCoins = function(player, amount)
		local coins = player:GetAttribute('Coins') or 0
		if typeof(amount) ~= 'number' or amount < 0 or amount % 1 ~= 0 or coins < amount then
			return false
		end
		player:SetAttribute('Coins', coins - amount)
		return true
	end,
	TrySpendCoins = function(player, amount)
		return B.Info.SpendCoins(player, amount)
	end,
}

B.NPC = {
	StopMotion = function() end,
	Update = function() end,
	StepCrowd = function() end,
	ResetCrowd = function() end,
	Hit = function(item)
		item.hits += 1
		item.version += 1
		if item.hits >= 3 then
			item.motionState = 'Down'
		end
	end,
	Spawn = function() return nil end,
}

B.Ragdoll = {
	SetCageContained = function(model, cage)
		model:SetAttribute('CageContained', cage)
	end,
	SetCageStatic = function(model, cage, torsoCollide, preservePose)
		local Physics = require('./PhysicsConfig')
		model:SetAttribute('PhysicsMode', 'CageStatic')
		model:SetAttribute('CageContained', cage)
		for _, p in model:GetDescendants() do
			if p:IsA('BasePart') then
				p.Anchored = true
				if p.Name == 'UpperTorso' then
					p.CollisionGroup = Physics.SceneryGroup
					p.CanCollide = (torsoCollide == true)
				else
					p.CollisionGroup = Physics.CageContainedGroup
					p.CanCollide = false
				end
			end
		end
	end,
	SetCageTorsoCollide = function(model, enabled)
		local torso = model:FindFirstChild('UpperTorso')
		if torso and torso:IsA('BasePart') then
			torso.CanCollide = enabled
		end
	end,
	Init = function() end,
	Setup = function() end,
	SetMode = function() end,
	LimitVelocity = function() end,
}

B.Ground = {
	Init = function() end,
	Place = function() end,
	ThrowRotation = function() return CFrame.identity end,
	ThrowBounds = function() return Vector3.zero, Vector3.new(3, 5, 2) end,
	FindThrowPose = function(_, landing)
		if B.rejectThrowLanding then return nil, nil end
		return CFrame.new(landing), landing
	end,
}

B.Door = {
	Init = function() end,
}

B.Carry = {
	LogicalPivot = function(item)
		if not item.carrySlot then return item.model.WorldPivot end
		return require('./CarryLayoutRules').Torso(item.carrySlot, item.carrySupport.CFrame, B.now)
	end,
	SetSlot = function(item, support, scale, level, layer, now, brute, drop, duration)
		local from = B.Carry.LogicalPivot(item)
		if item.carrySlot then item.version += 1 end
		item.carrySupport = support
		item.carrySlot = {
			offset = require('./CarryLayoutRules').SlotOffset(level, layer, scale),
			level = level, layer = layer, brute = brute, from = from, started = now,
			duration = duration or require('./PhysicsConfig').Presentation.Carry.LiftSeconds,
			lift = item.carrySlot == nil, drop = drop,
		}
		return true
	end,
	Contain = function(item, cage)
		B.Ragdoll.SetCageContained(item.model, cage)
	end,
	Take = function(item, player)
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass('Humanoid')
		if hum and item.kind ~= "Body" then
			B.UnequipTools(hum)
		end
		item.holder = player
		item.location = 'Carried'
		item.model:SetAttribute('CageContained', nil)
		item.version += 1
		return true
	end,
	Static = function(item, pose)
		item.holder = nil
		if item.model then
			item.model.WorldPivot = pose
			if item.model.PrimaryPart then
				item.model.PrimaryPart.CFrame = pose
			end
		end
	end,
	ReleaseIntoChute = function(item, pose)
		item.holder = nil
		B.PivotTo(item.model, pose)
		B.Carry.Contain(item, 'Chute')
		item.poolToss = nil
		item.model:SetAttribute('PhysicsMode', 'Loose')
	end,
	Detach = function(item)
		if item.carrySlot then
			B.PivotTo(item.model, B.Carry.LogicalPivot(item))
			item.carrySlot, item.carrySupport = nil, nil
		end
		item.holder = nil
		item.carryTarget = nil
		item.carryTransition = nil
		item.carrySupport = nil
		item.carryBaseOffset = nil
		item.cageState = nil
		item.pendingCageCollide = nil
	end,
	TakeBySupport = function(item, support, scale, carryLevel, bodyLayer, now)
		local CarryLayoutRules = require('./CarryLayoutRules')
		local Physics = require('./PhysicsConfig')
		local tNow = now or B.now
		item.holder = nil
		item.location = 'BruteCarried'
		item.motionState = 'Carried'
		item.streetSlot = false
		item.carryLevel = carryLevel
		item.carryLayer = bodyLayer
		item.carrySupport = support
		item.carryBaseOffset = CarryLayoutRules.SlotOffset(carryLevel, bodyLayer, scale)
		item.carryTransition = {
			kind = 'Lift',
			from = item.model.WorldPivot,
			started = tNow,
			ends = tNow + Physics.Presentation.Carry.LiftSeconds,
		}
		item.version += 1
		item.model:SetAttribute('PhysicsMode', 'Carried')
		item.model:SetAttribute('MotionState', 'Carried')
		return true
	end,
	Restack = function() end,
	RestackForSupport = function(items, support, scale, carryLevel)
		local CarryLayoutRules = require('./CarryLayoutRules')
		for index, item in items do
			item.carryLevel = carryLevel
			item.carryLayer = index - 1
			item.carrySupport = support
			item.carryBaseOffset = CarryLayoutRules.SlotOffset(carryLevel, index - 1, scale)
		end
	end,
	UpdateSupport = function(item, now)
		local support = item.carrySupport
		local base = item.carryBaseOffset
		if not support or not base or not item.model then
			return
		end
		local dest = support.CFrame * base
		local transition = item.carryTransition
		if transition then
			local span = math.max(transition.ends - transition.started, 1e-4)
			local t = math.clamp((now - transition.started) / span, 0, 1)
			if t >= 1 then
				item.carryTransition = nil
				B.PivotTo(item.model, dest)
			else
				local arc = 4 * 0.42 * t * (1 - t)
				local pos = transition.from.Position:Lerp(dest.Position, t) + Vector3.yAxis * arc
				B.PivotTo(item.model, CFrame.new(pos) * transition.from.Rotation:Lerp(dest.Rotation, t))
			end
		else
			B.PivotTo(item.model, dest)
		end
	end,
	TossIntoPool = function(item)
		item.holder = nil
		item.location = 'Pool'
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', 'Pool')
	end,
	TossIntoChute = function(item)
		item.holder = nil
		item.location = 'Chute'
		item.stage = 'Unpainted'
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', 'ChutePile')
	end,
	SleepInCage = function(item, cage)
		item.model:SetAttribute('CageContained', cage)
		item.model:SetAttribute('PhysicsMode', 'CageSleep')
		for _, p in item.model:GetDescendants() do
			if p:IsA('BasePart') then
				p.Anchored = true
			end
		end
	end,
	WakeInCage = function(item, cage, now)
		item.model:SetAttribute('CageContained', cage)
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.cageEnteredAt = now
		item.cageStableSince = nil
		for _, p in item.model:GetDescendants() do
			if p:IsA('BasePart') then
				p.Anchored = false
			end
		end
	end,
	RecoverInCage = function(item, cage, target, now)
		item.poolToss = nil
		item.fall = nil
		B.PivotTo(item.model, target)
		B.Carry.Contain(item, cage)
		local motion = if cage == 'Chute' then 'ChutePile' else 'Pool'
		item.location = cage
		item.motionState = motion
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', motion)
		item.cageEnteredAt = now
		item.cageStableSince = nil
		item.version += 1
	end,
	FinishPool = function(item)
		B.Carry.Contain(item, 'Pool')
		item.fall = nil
		item.poolToss = nil
		item.location = 'Pool'
		item.stage = 'Unpainted'
		item.streetSlot = false
		item.motionState = 'Pool'
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', 'Pool')
		item.version += 1
	end,
	FinishChute = function(item)
		B.Carry.Contain(item, 'Chute')
		item.fall = nil
		item.poolToss = nil
		item.location = 'Chute'
		item.stage = 'Unpainted'
		item.streetSlot = false
		item.motionState = 'ChutePile'
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', 'ChutePile')
		item.version += 1
	end,
	FinishGround = function(item, keepCage)
		if not keepCage then item.model:SetAttribute('CageContained', nil) end
		item.fall = nil
		item.poolToss = nil
		item.location = 'Ground'
		item.motionState = 'Down'
		item.model:SetAttribute('PhysicsMode', 'Loose')
		item.model:SetAttribute('MotionState', 'Down')
		item.version += 1
	end,
	BeginManualToss = function(item, from, velocity, duration, target, thrower, _, dropFrom, contact, canEnterChute)
		item.holder = nil
		item.location = 'Thrown'
		item.version += 1
		item.poolToss = {
			kind = 'Manual', from = from, velocity = velocity, duration = duration, target = target,
			owner = thrower.UserId, started = B.now, chuteDropFrom = dropFrom, contact = contact, canEnterChute = canEnterChute,
		}
	end,
	BeginKinematicCageToss = function(item, cage, from, targetSlot, duration, ownerUserId, poseSeed, overflowRecycle, segments, locationOverride, _restoreTool, floorTopY, chuteDropFrom)
		local Physics = require('./PhysicsConfig')
		item.holder = nil
		item.carryTarget = nil
		item.carryTransition = nil
		item.carrySupport = nil
		item.carryBaseOffset = nil
		local span = math.max(0, duration or 0)
		local arriveAt = B.now + span
		B.PivotTo(item.model, targetSlot)
		B.Ragdoll.SetCageStatic(item.model, cage, false, false)
		item.cageState = {
			cage = cage,
			slotCFrame = targetSlot,
			poseSeed = poseSeed,
			arriveAt = arriveAt,
			floorTopY = floorTopY,
			preservePose = false,
			overflowRecycle = overflowRecycle,
			recycleAt = if overflowRecycle then arriveAt + Physics.CageStack.OverflowRecycleDelay else nil,
		}
		item.pendingCageCollide = not overflowRecycle
		local loc = locationOverride or cage
		local motion = if loc == 'Thrown' then 'ManualToss' elseif cage == 'Chute' then 'ChutePile' else 'Pool'
		item.location = loc
		item.stage = 'Unpainted'
		item.streetSlot = false
		item.motionState = motion
		item.model:SetAttribute('MotionState', motion)
		item.cageEnteredAt = arriveAt
		if cage == 'Chute' then
			item.chuteEnteredAt = arriveAt
			item.chuteSettledSince = nil
		end
		if span > 0 then
			item.poolToss = {
				kind = if loc == 'Thrown' then 'Manual' else cage,
				kinematic = true,
				from = from,
				target = targetSlot,
				started = B.now,
				owner = ownerUserId,
				duration = span,
				chuteDropFrom = chuteDropFrom,
				segments = segments,
				arriveAt = arriveAt,
				destKind = cage,
				poseSeed = poseSeed,
				overflowRecycle = overflowRecycle,
			}
		else
			item.poolToss = nil
		end
		item.version += 1
	end,
	FreezeManualCageBody = function(item, cage, poseSeed, floorTopY, overflowRecycle)
		local Physics = require('./PhysicsConfig')
		item.fall = nil
		item.poolToss = nil
		B.Ragdoll.SetCageStatic(item.model, cage, false, true)
		local okPivot, pivot = pcall(function() return item.model.WorldPivot end)
		local slotPose = if okPivot then pivot elseif item.model.PrimaryPart then item.model.PrimaryPart.CFrame else CFrame.identity
		item.cageState = {
			cage = cage,
			slotCFrame = slotPose,
			poseSeed = poseSeed,
			arriveAt = B.now,
			floorTopY = floorTopY,
			preservePose = true,
			overflowRecycle = overflowRecycle,
			recycleAt = if overflowRecycle then B.now + Physics.CageStack.OverflowRecycleDelay else nil,
		}
		item.pendingCageCollide = not overflowRecycle
		local motion = if cage == 'Chute' then 'ChutePile' else 'Pool'
		item.location = cage
		item.stage = 'Unpainted'
		item.streetSlot = false
		item.motionState = motion
		item.model:SetAttribute('MotionState', motion)
		item.cageEnteredAt = B.now
		if cage == 'Chute' then
			item.chuteEnteredAt = B.now
			item.chuteSettledSince = nil
		end
		item.version += 1
	end,
	BeginAltarToss = function(item, _fromTable, now)
		item.holder = nil
		item.altarToss = {
			from = CFrame.identity,
			mouth = CFrame.identity,
			rest = CFrame.identity,
			started = now,
			flightStarts = now,
			landEnds = now + 1,
		}
	end,
	Drop = function(item)
		item.holder = nil
		item.location = 'Ground'
		item.version += 1
	end,
	AdvanceTransition = function() end,
	AdvanceAltarToss = function() return false end,
	AdvanceManualToss = function(item, now, onSettled)
		local toss = item.poolToss
		if toss and toss.kinematic and now >= (toss.arriveAt or (toss.started + (toss.duration or 0))) then
			onSettled(item)
			return true
		end
		return false
	end,
	AdvancePoolToss = function(item, now)
		local toss = item.poolToss
		if toss and toss.kinematic and now >= (toss.arriveAt or (toss.started + (toss.duration or 0))) then
			item.poolToss = nil
			item.version += 1
			return true
		end
		return false
	end,
	RecoverPool = function() end,
	Update = function() return false end,
}

B.Random = {
	NextInteger = function(_, first, last)
		return math.random(first, last)
	end,
	NextNumber = function(_, a, b)
		return (a + b) * 0.5
	end,
}

B.SoundMock = {
	Stop = function(sound) sound:Stop() end,
	Play = function(name, position, multiplier, looped)
		local entry = {
			name = name,
			position = position,
			multiplier = multiplier,
			looped = looped,
			stopped = false,
		}
		function entry:Stop()
			self.stopped = true
		end
		table.insert(B.soundPlays, entry)
		return entry
	end,
}

return B
