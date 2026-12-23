-- 离线运行真实首遇时钟、分镜、操作恢复和单目标分流，模拟 Studio 服务边界。
--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local R = require("@lune/roblox")
local root = "Scripts-Game/"
local now = 10
local function noop() end
local function attrs()
	return {
		SetAttribute = function(self, k, v)
			self[k] = v
		end,
		GetAttribute = function(self, k)
			return self[k]
		end,
	}
end
local ws = attrs()
ws.GetServerTimeNow = function()
	return now
end
ws.Raycast = noop
local doorModel = R.Instance.new("Model")
local autoDoorPart = R.Instance.new("Part")
autoDoorPart.LocalTransparencyModifier = 0.5
autoDoorPart.Parent = doorModel
local doorFolder = {
	GetDescendants = function()
		return { autoDoorPart }
	end,
}
local houseModel = {
	FindFirstChild = function(_, name)
		return if name == "AutoDoor" then doorFolder else nil
	end,
}
local districtModel = {
	FindFirstChild = function(_, name)
		return if name == "StairEntranceHouse" then houseModel else nil
	end,
}
ws.FindFirstChild = function(_, name)
	return if name == "NeonContractDistrict" then districtModel else nil
end
local film = luau.load(
	fs.readFile(root .. "ServerStorage/Scripts/Horror/NightFilm.luau"),
	{ environment = { workspace = ws } }
)()
local V = R.Vector3.new
local cam = {
	CFrame = R.CFrame.identity,
	Focus = R.CFrame.identity,
	CameraType = R.Enum.CameraType.Custom,
	FieldOfView = 72,
	ViewportSize = R.Vector2.new(1920, 1080),
	WorldToViewportPoint = function(_, worldPos)
		return V(180 + worldPos.X * 10, 240 + worldPos.Y * 10, 1)
	end,
}
ws.CurrentCamera = cam
local player = attrs()
local actor = R.Instance.new("Model")
local body = R.Instance.new("Part")
body.CFrame = R.CFrame.new(-70, 3, 11)
body.Parent = actor
body.LocalTransparencyModifier = 0.25
local extras =
	{ Character = {
		GetPivot = function()
			return body.CFrame
		end,
		GetDescendants = function()
			return { body }
		end,
	} }
local prompts = { Enabled = true }
local renders: { [string]: (number) -> () } = {}
local run = {
	BindToRenderStep = function(_, key, _, fn)
		renders[key] = fn
	end,
	UnbindFromRenderStep = function(_, key)
		renders[key] = nil
	end,
}
local canvas = R.deserializeModel(fs.readFile("Assets/UI/NightFilm.rbxm"))[1]
local visual = { FindWeapon = noop, FindCharacter = noop }
local source = fs.readFile(root .. "ReplicatedStorage/Scripts/Client/Horror/NightDirector.luau")
local audioPlays = {}
local sounds = {}
local sound = {
	GetSoundTemplate = function()
		return true
	end,
	PlayHandle = function(id)
		table.insert(sounds, id)
	end,
}
local text = {
	new = function()
		return {
			Bind = function(_, label, desc)
				label.Text = desc.textId
			end,
			Clear = function(_, label)
				label.Text = ""
			end,
			Destroy = noop,
		}
	end,
}
local entry = source:find("local V = Vector3.new", 1, true)
local director = luau.load(source:sub(entry), {
	environment = {
		workspace = ws,
		me = player,
		Players = {
			GetPlayers = function()
				return { extras }
			end,
		},
		Run = run,
		CAS = { BindActionAtPriority = noop, UnbindAction = noop },
		Prompts = prompts,
		RS = { UI = {
			WaitForChild = function()
				return canvas
			end,
		} },
		Audio = {
			Play = function(name)
				table.insert(audioPlays, { name = name, kind = ws.NightFilmKind, t = if ws.NightFilmStart then now - ws.NightFilmStart else -1 })
			end,
			PlayModelCue = noop,
		},
		Sound = sound,
		Models = visual,
		Text = text,
		Enum = R.Enum,
		Vector3 = R.Vector3,
		UDim2 = R.UDim2,
		CFrame = R.CFrame,
		Color3 = R.Color3,
		RaycastParams = {
			new = function()
				return {}
			end,
		},
		os = {
			clock = function()
				return now
			end,
		},
	},
})()
local gui = { Enabled = true }
local view = director.new(gui)
assert(not view.film:FindFirstChild("Top") and not view.film:FindFirstChild("Bottom"))
assert(not view.guide:FindFirstChild("Action"))
assert(#view.pins == 2, "Only WallRitual and MonsterEgg guide pins should exist")
assert(renders["HorrorNightGuide"] ~= nil)
local pinTpl = view.guide:FindFirstChild("PinTemplate")
assert(pinTpl and pinTpl:FindFirstChild("OuterArrow") and pinTpl:FindFirstChild("Badge"))
local tplBadge = pinTpl:FindFirstChild("Badge")
assert(tplBadge:FindFirstChild("EventIcon") and tplBadge:FindFirstChild("RingStroke").StrokeSizingMode == R.Enum.StrokeSizingMode.ScaledSize)
assert(view.guide:GetAttribute("GuideRingArrowIcon") == "rbxassetid://108492612819322")
local wall = {
	demoCells = {},
	demoErase = 0,
	demoVisualProgress = nil :: number?,
	demoFlatRift = false,
	demoOcclude = false,
	progress = 0.3,
	DemoStroke = function(self, t)
		self.demoErase = t
		return V(t, 0, 0)
	end,
	TriggerDemoVocal = noop,
	ClearDemoEffects = function(self)
		self.demoPoint = nil
		self.demoErase = 0
		self.demoVisualProgress = nil
		self.demoFlatRift = false
		self.demoOcclude = false
		table.clear(self.demoCells)
	end,
}
local egg = { position = V(2, 0.4, 9), state = "Mutating", hp = 100, maxHp = 100 }
local hits = 0
local eggs = {
	OnEggHit = function(_, hp)
		assert(hp == 100 and math.abs(now - ws.NightFilmStart - 6.97) <= 0.04)
		hits += 1
	end,
}
local monsterAnchors: { [string]: Vector3? } = {}
local mons = {
	monsters = {},
	GetAliveMonsterAnchor = function(_, kind)
		return monsterAnchors[kind]
	end,
}
local function update(inside, below, dead)
	view:Update(V(0, 3, 0), inside, below, dead, true, wall, egg, eggs, mons, nil, false)
end
for i, k in { "Fog", "Seal", "Egg" } do
	local start = now
	film.Begin(k)
	assert(ws.NightFilmKind == k and ws.NightFilmEnd == start + 10)
	if i == 2 then
		wall.ritualId = "seal"
		wall.wallSurface = {
			CFrame = R.CFrame.new(-48.86, 0, 3.64) * R.CFrame.Angles(-math.pi / 2, 0, 0),
			Position = V(-48.86, 0, 3.64),
			Size = V(25, 25, 0.3),
		}
	else
		wall.ritualId = nil
	end
	if i == 3 then
		egg.position = V(2, 0.4, 9)
		egg.state = "Mutating"
	end
	local lastPose
	for frame = 0, 299 do
		local t = frame / 30
		now = start + t
		if i == 3 and t >= 2.7 then
			egg.position = V(2, 5.75, 9)
			egg.state = "EggActive"
		end
		assert(film.Step(true, true, true) and film.Protected())
		update(false, false, i == 2)
		assert(renders["HorrorNightFilm"] and not view.guide.Visible and not gui.Enabled and view.film.Visible)
		renders["HorrorNightFilm"](1 / 30)
		if i == 2 then
			assert(body.LocalTransparencyModifier == 1)
		end
		if i == 2 and lastPose then
			assert((cam.CFrame.Position - lastPose.Position).Magnitude < 1.5, "Seal camera jumped at t=" .. t)
			assert(cam.CFrame.LookVector:Dot(lastPose.LookVector) > 0.96, "Seal camera rotated sharply at t=" .. t)
		end
		if i == 3 and lastPose then
			assert((cam.CFrame.Position - lastPose.Position).Magnitude < 0.8, "Egg camera jumped at t=" .. t)
			assert(cam.CFrame.LookVector:Dot(lastPose.LookVector) > 0.99, "Egg camera rotated sharply at t=" .. t)
		end
		lastPose = cam.CFrame
		if i == 1 and frame == 255 then
			local wantDown = R.CFrame.lookAt(V(-74.3, 22, -28), V(-74, 12, -7.5)).LookVector
			assert(cam.CFrame.LookVector:Dot(wantDown) > 0.95, "Fog outside outro must look down stairs")
			assert(cam.CFrame.Position.Z > -45.5 and cam.CFrame.Position.Z < 0)
			assert(autoDoorPart.LocalTransparencyModifier == 1)
		end
		if i == 2 and frame == 60 then
			-- t = 2.0s: 已结束下楼进入低斜角特写区。
			assert((cam.CFrame.Position - wall.wallSurface.Position).Magnitude < 20, "Seal must finish stair approach by t=2s")
			assert(cam.CFrame.Position.Y < 8, "Seal low angle must stay under chandeliers")
		end
		if i == 2 and frame == 120 then
			assert(wall.demoVisualProgress and wall.demoVisualProgress >= 0.60, "Seal demo visual progress must ramp up")
		end
		if i == 2 and frame == 180 then
			local halfHeight = (cam.CFrame.Position - wall.wallSurface.Position).Magnitude * math.tan(math.rad(cam.FieldOfView * 0.5))
			assert(halfHeight >= 15.4, "The full 25-stud seal must fit above subtitles")
		end
		if i == 2 and frame == 220 then
			assert(wall.demoPoint and wall.demoErase > 0 and wall.demoErase < 1)
			assert(wall.demoVisualProgress and wall.demoVisualProgress < 0.55)
		end
		if i == 2 and frame == 270 then
			assert(wall.demoErase == 1 and not wall.demoPoint)
		end
		if i == 3 then
			assert(cam.CFrame.Position.Y <= 7.5, "Egg camera must stay below chandeliers")
		end
		assert(
			view.kind == k and cam.FieldOfView > 30 and cam.FieldOfView <= 100 and cam.CFrame.Position.Magnitude < 300
		)
	end
	if i == 2 then
		assert(wall.demoErase == 1)
	end
	now = start + 10
	assert(not film.Step(true, true, true) and film.Protected())
	update(false, false, i == 2)
	assert(
		not renders["HorrorNightFilm"]
			and not player.CutsceneActive
			and gui.Enabled
			and prompts.Enabled
			and cam.FieldOfView == 72
			and body.LocalTransparencyModifier == 0.25
			and autoDoorPart.LocalTransparencyModifier == 0.5
			and wall.demoErase == 0
			and wall.demoVisualProgress == nil
	)
	film.Begin(k)
	assert(not film.Active())
	now += 1.2
	assert(not film.Protected())
end
assert(hits == 1 and #sounds == 6)
local swingPlays = 0
for _, entry in audioPlays do
	if entry.name == "AttackSwing" then
		assert(entry.kind == "Egg" and math.abs(entry.t - 6.85) <= 0.05, "AttackSwing timing mismatch: " .. tostring(entry.t))
		swingPlays += 1
	end
end
assert(swingPlays == 1, "Expected exactly 1 AttackSwing play, got " .. tostring(swingPlays))

local function stepGuide(frames: number, dt: number?)
	local stepDt = dt or (1 / 60)
	for _ = 1, frames do
		renders["HorrorNightGuide"](stepDt)
	end
end
local function findPin(key: string)
	for _, slot in view.pins do
		if slot.key == key then
			return slot
		end
	end
	error("Missing pin slot: " .. key)
end

-- 1. 室外雾怪与 MonsterB/MonsterC 活跃但无法阵和怪物蛋时，不显示任何标识。
wall.ritualId = nil
egg.state = "None"
monsterAnchors.MonsterB = V(60, 0, 0)
monsterAnchors.MonsterC = V(80, 0, 0)
update(false, false, false)
stepGuide(10)
assert(not view.guide.Visible, "Fog/MonsterB/MonsterC must not show any guide pin")

-- 2. 法阵与怪物蛋同时存在（即使玩家在 1 楼 below=false）且全部在屏内。
wall.ritualId = "seal"
wall.outcome = nil
wall.wallSurface = { CFrame = R.CFrame.new(20, 0, 0), Position = V(20, 0, 0), Size = V(10, 10, 0.3) }
egg.state = "EggActive"
egg.position = V(40, 2, 0)
cam.WorldToViewportPoint = function(_, worldPos)
	return V(300 + worldPos.X * 10, 300 + worldPos.Y * 10, 1)
end
update(false, false, false)
stepGuide(25)
assert(view.guide.Visible, "Guide must be visible with seal/egg even from 1F")
local expectedIcons = {
	WallRitual = "rbxassetid://101868192295474",
	MonsterEgg = "rbxassetid://100224465851967",
}
for k, uri in expectedIcons do
	local slot = findPin(k)
	assert(slot.root.Visible, k .. " pin must be visible")
	assert(slot.eventIcon.Image == uri, k .. " icon mismatch: " .. tostring(slot.eventIcon.Image))
	assert(slot.eventIcon.Rotation == 0, k .. " inner icon must stay upright")
	assert(slot.outerArrow.ImageTransparency > 0.9, k .. " outer arrow must hide on-screen")
end
-- 在屏内 1:1 紧贴投影位置（检查 WallRitual）。
local ritualSlot = findPin("WallRitual")
local expectedPt = cam:WorldToViewportPoint(wall.wallSurface.Position + V(0, 2.8, 0))
assert(math.abs(ritualSlot.root.Position.X.Offset - expectedPt.X) < 1.5, "On-screen pin must track 1:1 X")
assert(math.abs(ritualSlot.root.Position.Y.Offset - expectedPt.Y) < 1.5, "On-screen pin must track 1:1 Y")

-- 3. 离屏与背后目标：外层箭头亮起、贴圆角安全边、旋转指向且内层图标保持正立。
cam.WorldToViewportPoint = function(_, worldPos)
	if worldPos.X < 30 then
		return V(2400, 540, 1) -- 右侧屏幕外
	elseif worldPos.X < 50 then
		return V(960, 200, -5) -- 相机背后偏上方
	else
		return V(960, 1400, 1) -- 正下方屏幕外
	end
end
stepGuide(40)
assert(ritualSlot.outerArrow.ImageTransparency < 0.15, "Off-screen arrow must show")
assert(math.abs(ritualSlot.root.Position.X.Offset - (960 + 820)) < 2, "Right off-screen must clamp to X=1780")
assert(math.abs(ritualSlot.outerArrow.Rotation - 90) < 2, "Right arrow must rotate to 90 deg")
assert(ritualSlot.eventIcon.Rotation == 0, "Inner icon must stay upright off-screen")
local eggSlot = findPin("MonsterEgg")
assert(eggSlot.outerArrow.ImageTransparency < 0.15, "Behind-camera arrow must show")
assert(eggSlot.root.Position.Y.Offset >= 540 + 100, "Behind-camera top projection must flip to bottom safe edge")

-- 4. 同屏两目标重叠时自动分离。
monsterAnchors.MonsterB = nil
monsterAnchors.MonsterC = nil
egg.position = V(20, 1, 0) -- 与 WallRitual 几乎重合
cam.WorldToViewportPoint = function(_, worldPos)
	return V(960, 540, 1)
end
stepGuide(30)
local sepDist = math.abs(ritualSlot.root.Position.X.Offset - eggSlot.root.Position.X.Offset)
	+ math.abs(ritualSlot.root.Position.Y.Offset - eggSlot.root.Position.Y.Offset)
assert(sepDist >= 70, "Overlapping pins must separate automatically, got " .. tostring(sepDist))

local function updateAt(pos, inside, below, dead)
	view:Update(pos, inside, below, dead, true, wall, egg, eggs, mons, nil, false)
end

-- 5. 近点隐藏：1 楼正上方不隐藏（below=false）。
updateAt(V(20, 22, 0), false, false, false)
stepGuide(30)
assert(ritualSlot.root.Visible and ritualSlot.eventIcon.ImageTransparency < 0.02, "1F above ritual must stay visible")
assert(eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency < 0.02, "1F above egg must stay visible")

-- 6. 地下室视野分层渐隐（屏内 44->32 / 38->26，背对屏外 24->18 / 20->14）与远离恢复。
wall.wallSurface = { CFrame = R.CFrame.new(0, 0, 0), Position = V(0, 0, 0), Size = V(25, 25, 0.3) }
egg.state = "EggActive"
egg.position = V(100, 0, 0)
cam.WorldToViewportPoint = function(_, worldPos)
	return V(360 + worldPos.X * 12, 540, 1)
end
-- 远距：双方各 50 studs（屏内），全亮可见。
updateAt(V(50, 3, 0), true, true, false)
stepGuide(40)
assert(ritualSlot.root.Visible and ritualSlot.eventIcon.ImageTransparency < 0.02, "Far ritual must stay opaque")
assert(eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency < 0.02, "Far egg must stay opaque")
-- 法阵屏内中段（38 studs = 44..32 中点）：半透明且微缩；怪物蛋（62 studs）保持全亮。
updateAt(V(38, 3, 0), true, true, false)
stepGuide(40)
assert(
	ritualSlot.root.Visible
		and ritualSlot.eventIcon.ImageTransparency > 0.35
		and ritualSlot.eventIcon.ImageTransparency < 0.65,
	"Mid-range on-screen ritual must fade around 50%, got " .. tostring(ritualSlot.eventIcon.ImageTransparency)
)
assert(ritualSlot.scale.Scale < 0.96, "Mid-range ritual must shrink slightly, got " .. tostring(ritualSlot.scale.Scale))
assert(eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency < 0.02, "Far egg must remain opaque during ritual fade")
-- 法阵屏内近距（30 studs <= 32）：完全隐藏，怪物蛋仍可见。
updateAt(V(30, 3, 0), true, true, false)
stepGuide(60)
assert(not ritualSlot.root.Visible and not ritualSlot.active, "Near on-screen ritual must hide completely")
assert(eggSlot.root.Visible and view.guide.Visible, "Egg must remain visible while ritual is near-hidden")
-- 法阵中距背对镜头（仍在 30 studs >= 24）：恢复全亮并显示外层箭头。
cam.WorldToViewportPoint = function(_, worldPos)
	if worldPos.X < 50 then
		return V(960, 200, -5)
	end
	return V(1360, 540, 1)
end
stepGuide(40)
assert(
	ritualSlot.root.Visible and ritualSlot.eventIcon.ImageTransparency < 0.02 and ritualSlot.outerArrow.ImageTransparency < 0.15,
	"Mid-range off-screen ritual at 30 studs must show arrow"
)
-- 法阵贴身背对镜头（16 studs <= 18）：完全隐藏，不弹出外层箭头。
updateAt(V(16, 3, 0), true, true, false)
stepGuide(60)
assert(not ritualSlot.root.Visible and not ritualSlot.active, "Close ritual behind camera must stay hidden")
-- 怪物蛋屏内中段（32 studs = 38..26 中点）：半透明；法阵（68 studs）恢复全亮。
cam.WorldToViewportPoint = function(_, worldPos)
	return V(360 + worldPos.X * 12, 540, 1)
end
updateAt(V(68, 3, 0), true, true, false)
stepGuide(40)
assert(
	eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency > 0.35 and eggSlot.eventIcon.ImageTransparency < 0.65,
	"Mid-range on-screen egg must fade around 50%, got " .. tostring(eggSlot.eventIcon.ImageTransparency)
)
assert(ritualSlot.root.Visible and ritualSlot.eventIcon.ImageTransparency < 0.02, "Far ritual must restore full opacity")
-- 怪物蛋屏内近距（24 studs <= 26）：完全隐藏。
updateAt(V(76, 3, 0), true, true, false)
stepGuide(60)
assert(not eggSlot.root.Visible and not eggSlot.active, "Near on-screen egg must hide completely")
-- 怪物蛋中距背对镜头（仍在 24 studs >= 20）：恢复全亮并显示外层箭头。
cam.WorldToViewportPoint = function(_, worldPos)
	if worldPos.X >= 50 then
		return V(960, 200, -5)
	end
	return V(360, 540, 1)
end
stepGuide(40)
assert(
	eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency < 0.02 and eggSlot.outerArrow.ImageTransparency < 0.15,
	"Mid-range off-screen egg at 24 studs must show arrow"
)
-- 怪物蛋贴身背对镜头（12 studs <= 14）：完全隐藏，不弹出外层箭头。
updateAt(V(88, 3, 0), true, true, false)
stepGuide(60)
assert(not eggSlot.root.Visible and not eggSlot.active, "Close egg behind camera must stay hidden")
-- 回到远距（50 studs 屏内）：双方平滑恢复全亮。
cam.WorldToViewportPoint = function(_, worldPos)
	return V(360 + worldPos.X * 12, 540, 1)
end
updateAt(V(50, 3, 0), true, true, false)
stepGuide(40)
assert(ritualSlot.root.Visible and ritualSlot.eventIcon.ImageTransparency < 0.02, "Ritual must restore after moving away")
assert(eggSlot.root.Visible and eggSlot.eventIcon.ImageTransparency < 0.02, "Egg must restore after moving away")

-- 7. 隐藏目标不推挤可见目标（重叠于 V(20,0,0) 屏内，玩家在 V(50,3,0)：水平距 30，法阵隐藏，蛋渐隐可见）。
wall.wallSurface = { CFrame = R.CFrame.new(20, 0, 0), Position = V(20, 0, 0), Size = V(25, 25, 0.3) }
egg.position = V(20, 0, 0)
cam.WorldToViewportPoint = function()
	return V(960, 540, 1)
end
updateAt(V(50, 3, 0), true, true, false)
stepGuide(60)
assert(not ritualSlot.root.Visible and not ritualSlot.active, "Overlapping near ritual must be hidden")
assert(eggSlot.root.Visible and eggSlot.active, "Overlapping egg at 30 studs must stay visible")
local eggCenterOffset = math.abs(eggSlot.root.Position.X.Offset - 960)
	+ math.abs(eggSlot.root.Position.Y.Offset - 540)
assert(eggCenterOffset < 2, "Hidden ritual must not separate visible egg, got offset " .. tostring(eggCenterOffset))

film.Stop(true)
film.Begin("Fog")
now += 8.5
update(true, true, false)
renders["HorrorNightFilm"](1 / 30)
assert(view.caption.Text == "NightMonsterAvoid")
local wantUp = R.CFrame.lookAt(V(-74, 5, 19), V(-74.2, 21.5, -25)).LookVector
assert(cam.CFrame.LookVector:Dot(wantUp) > 0.95, "Fog basement outro must look up closed stairs")
assert(cam.CFrame.Position.Z > 15 and cam.CFrame.Position.Y < 8)
assert(autoDoorPart.LocalTransparencyModifier == 0.5, "Fog basement outro must restore closed AutoDoor")
film.Stop(true)
update(true, false, false)
assert(not renders["HorrorNightFilm"] and not film.Protected())
view:Destroy()
assert(not renders["HorrorNightGuide"] and not renders["HorrorNightFilm"], "Destroy must unbind all render steps")
print("PASS: 900 cinematic frames, per-round dedupe, late join, spectator, attack preview, pure 2D multi-target guide and reset")
