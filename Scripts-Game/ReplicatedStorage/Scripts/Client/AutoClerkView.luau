-- A05 客户端悬浮、抓取和背架表现，仅读取服务端批次，不参与库存或交付判定。
--!strict
local Shared = game:GetService("ReplicatedStorage").Scripts.Shared
local Templates = require(Shared.ModelTemplates)
local VisualRules = require(Shared.VisualRules)
local Sound = require(Shared.GameSoundTool)
local Config = require(Shared.GameConfig)

local View = {}
local C, A = CFrame.new, CFrame.Angles
local Identity = CFrame.identity
local Round, Stagger, Approach = 1.45, 0.12, 0.65
local Near = 85
-- 位置两级低通的响应率（每秒），匀速 8 studs/s 时跟随滞后约 0.7 studs。
local FollowRate = 22
local SpeedRate = 11
local TrimRate = 5
-- 离架时先旋身，随后平缓加速。上限只约束客户端追赶，单位为 studs/s。
local LaunchSeconds = 0.42
local CatchUpSpeed = 18.5
local Sides = { "L", "R" }
type Cargo = { model: Tool, quality: number, wave: number, lead: boolean, origin: CFrame, scale: number }
type Arm = { motor: Motor6D, reach: CFrame, side: string, fold: CFrame }
export type State = {
	folder: Folder,
	model: Model?,
	root: BasePart?,
	visual: Model?,
	visualRoot: BasePart?,
	joints: { [string]: Motor6D },
	arms: { Arm },
	markers: { [string]: Attachment },
	beams: { Beam },
	eyes: { BasePart },
	lights: { BasePart },
	cargo: { Cargo },
	token: string?,
	started: number,
	delivered: number,
	waves: { CFrame },
	last: number,
	sample: Vector3,
	filtered: Vector3,
	position: Vector3,
	rotation: CFrame,
	trimSpeed: number,
	speed: number,
	roll: number,
	phase: string,
	changed: number,
	lastLock: number,
	dockFrom: CFrame,
	shelf: { [number]: CFrame },
	trail: { Vector3 },
	catchingUp: boolean,
}
local function Ease(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function View.new(folder: Folder): State
	return {
		folder = folder,
		model = nil,
		root = nil,
		visual = nil,
		visualRoot = nil,
		joints = {},
		arms = {},
		markers = {},
		beams = {},
		eyes = {},
		lights = {},
		cargo = {},
		token = nil,
		started = 0,
		delivered = -10,
		waves = {},
		last = 0,
		position = Vector3.zero,
		sample = Vector3.zero,
		filtered = Vector3.zero,
		rotation = Identity,
		trimSpeed = 0,
		speed = 0,
		roll = 0,
		phase = "",
		changed = 0,
		lastLock = 0,
		dockFrom = Identity,
		shelf = {},
		trail = {},
		catchingUp = false,
	}
end

-- 快照先于或晚于批次属性到达均保留最后一次有货时的世界坐标。
function View.Remember(self: State, quality: number, pose: CFrame)
	self.shelf[quality] = pose
end

local function ClearCargo(self: State)
	for _, item in self.cargo do
		item.model:Destroy()
	end
	table.clear(self.cargo)
	table.clear(self.waves)
	table.clear(self.trail)
	self.catchingUp = false
	self.token = nil
end

function View.Destroy(self: State)
	ClearCargo(self)
	if self.visual then
		self.visual:Destroy()
	end
	self.visual = nil
	self.visualRoot = nil
	table.clear(self.joints)
	table.clear(self.arms)
	table.clear(self.markers)
	table.clear(self.beams)
	table.clear(self.eyes)
	table.clear(self.lights)
	self.model = nil
	self.root = nil
end

local function Bind(self: State, bot: Model, root: BasePart)
	-- 服务器只移动逻辑根。独立的客户端装配件不受复制插值和抓取动画时差影响。
	local template = Templates.FindCharacter("AutoClerk")
	if not template then
		return
	end
	local visual = template:Clone()
	local anchor = visual.PrimaryPart
	if not anchor then
		visual:Destroy()
		return
	end
	self.visual = visual
	self.visualRoot = anchor
	visual.Name = "A05Visual"
	anchor.Anchored = true
	anchor.CFrame = root.CFrame
	for _, p in visual:GetDescendants() do
		if p:IsA("Motor6D") then
			local key = p.Name:gsub("Joint$", "")
			self.joints[key] = p
			local reach = p:GetAttribute("Reach")
			if typeof(reach) == "CFrame" then
				local side = string.match(key, "([LR])%d?$") or "L"
				local fold = Identity
				if key:match("^Shoulder") then
					fold = A(-0.31, 0, 0)
				elseif key:match("^Elbow") then
					fold = A(0.52, 0, 0)
				elseif key:match("^Tip") then
					local angle = ((tonumber(key:sub(-1)) or 1) - 1) * math.pi * 2 / 3
					fold = A(0, angle, 0) * A(0.54, 0, 0) * A(0, -angle, 0)
				end
				table.insert(self.arms, { motor = p, reach = reach, side = side, fold = fold })
			end
		elseif p:IsA("Attachment") then
			self.markers[p.Name] = p
		elseif p:IsA("Beam") then
			table.insert(self.beams, p)
		elseif p:IsA("BasePart") then
			if p.Name:match("^Eye[LR]_") or p.Name:match("^Smile") then
				table.insert(self.eyes, p)
			elseif p.Name:match("^Latch%d_cyan") then
				self.lights[tonumber(p.Name:sub(6, 6)) or 1] = p
			end
		end
	end
	if not self.joints.Hull or #self.arms ~= 20 or not self.markers.Slot6 then
		View.Destroy(self)
		return
	end
	self.joints.Hull.Transform = Identity
	visual.Parent = bot
	self.model = bot
	self.root = root
	self.position = root.Position
	self.sample = root.Position
	self.filtered = root.Position
	self.rotation = root.CFrame.Rotation
	self.trimSpeed = 0
	self.speed = 0
	self.roll = 0
	self.phase = ""
	self.delivered = -10
	self.last = 0
	table.clear(self.trail)
	self.catchingUp = false
end

local function Source(self: State, q: number): CFrame
	if self.shelf[q] then
		return self.shelf[q]
	end
	local district = workspace:FindFirstChild("NeonContractDistrict")
	local line = district and district:FindFirstChild("AutomationLine")
	local rack = line and line:FindFirstChild("AutoPotionRack", true)
	local point = rack and rack:FindFirstChild("PotionPoint" .. q, true)
	if point and point:IsA("BasePart") then
		return point.CFrame * C(0, 0.57, 0)
	end
	local row = math.ceil(q / 2)
	return C(if q % 2 == 1 then 7.25 else 11.75, ({ 9.13, 6.27, 3.78 })[row] or 9.13, -29.5)
end

local function Sync(self: State, token: string?, now: number, base: CFrame)
	if token == self.token then
		return
	end
	ClearCargo(self)
	if not token then
		self.delivered = now
		return
	end
	local template = Templates.FindItem("Potion")
	if not template then
		return
	end
	local fields = token:split(":")
	self.started = tonumber(fields[1]) or now
	self.token = token
	self.dockFrom = base
	self.lastLock = 0
	local rows: { [number]: number } = {}
	local seen: { [number]: boolean } = {}
	for _, str in fields[3]:split(",") do
		local q = tonumber(str)
		if not q or #self.cargo >= 6 then
			continue
		end
		local pose = Source(self, q)
		local row = math.ceil(q / 2)
		if not rows[row] then
			table.insert(self.waves, pose * C(if q % 2 == 1 then 2.25 else -2.25, -1.21, 3.35))
			rows[row] = #self.waves
		end
		local bottle = template:Clone()
		VisualRules.ApplyPotionColor(bottle, q)
		for _, p in bottle:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
				p.CanTouch = false
				p.CanQuery = false
			elseif p:IsA("PointLight") then
				p.Enabled = false
			elseif p:IsA("ParticleEmitter") then
				p.Enabled = false
			end
		end
		table.insert(
			self.cargo,
			{ model = bottle, quality = q, wave = rows[row], lead = not seen[q], origin = pose, scale = 1 }
		)
		seen[q] = true
	end
end

-- 第二只手闭合后整机同步抬升，避免药芯上穿仍静止的手腕。
local function Lift(t: number): number
	return 0.17 * Ease((t - 0.64) / 0.14) * (1 - Ease((t - 1.04) / 0.36))
end

local function Reach(t: number): number
	return Ease((t - 0.14) / 0.37) * (1 - Ease((t - 0.82) / 0.46))
end

local function MoveCargo(self: State, elapsed: number, body: CFrame, display: number, near: boolean)
	local rack = self.joints.Rack
	local rackFrame = body * self.joints.Hull.C0 * self.joints.Hull.C1:Inverse() * rack.C0 * rack.C1:Inverse()
	for i = 1, 6 do
		local item = self.cargo[i]
		local t = if item
			then elapsed - (item.wave - 1) * Round - (if item.quality % 2 == 0 then Stagger else 0)
			else -1
		local opened = Ease((t - 0.78) / 0.17) * (1 - Ease((t - 1.14) / 0.17))
		self.joints["Latch" .. i].Transform = A(-0.65 * opened, 0, 0)
		local lamp = self.lights[i]
		if lamp then
			lamp.Color = if t >= 1.2
				then Color3.fromRGB(18, 238, 212)
				elseif opened > 0 then Color3.fromRGB(255, 0, 191)
				else Color3.fromRGB(48, 62, 88)
		end
		if not item or (not item.lead and t < 0.91) then
			continue
		end
		local slot = rackFrame * self.markers["Slot" .. i].CFrame
		local pose = slot
		local scale = display
		if t < 1.22 then
			local sign = if item.quality % 2 == 1 then -1 else 1
			local grip = item.origin.Position
				+ Vector3.new(0, Lift(elapsed - (item.wave - 1) * Round), 0.55 * Ease((t - 0.26) / 0.25))
			local transfer = Ease((t - 0.78) / 0.44)
			local via = body:PointToWorldSpace(Vector3.new(sign * 3.85, 1.98, 1.54))
			local pos = grip:Lerp(via, transfer):Lerp(via:Lerp(slot.Position, transfer), transfer)
			pose = C(pos)
			scale = 1 - (1 - display) * Ease((t - 0.79) / 0.36)
			if not item.lead then
				scale *= math.max(0.01, Ease((t - 0.91) / 0.18))
			end
		end
		if math.abs(scale - item.scale) > 0.001 then
			item.model:ScaleTo(scale)
			item.scale = scale
		end
		item.model:PivotTo(pose)
		if not item.model.Parent then
			item.model.Parent = self.folder
		end
		if near and t >= 1.19 and t < 1.34 and item.wave > self.lastLock then
			self.lastLock = item.wave
			Sound.Play("PotionPickup", slot.Position, 0.45)
		end
	end
end

-- 在相邻复制采样间按线性运动积分，避免同一个位置停留几帧后一次跳到下一点。
local function Follow(previous: Vector3, start: Vector3, goal: Vector3, dt: number): Vector3
	local step = dt * FollowRate
	local weight = 1 - math.exp(-step)
	return previous:Lerp(start, weight) + (goal - start) * (1 - weight / step)
end

local function Flight(self: State, base: CFrame, dt: number): (CFrame, number, number)
	local filtered = Follow(self.filtered, self.sample, base.Position, dt)
	local position = Follow(self.position, self.filtered, filtered, dt)
	local velocity = (position - self.position) / dt
	self.sample = base.Position
	self.filtered = filtered
	self.position = position

	-- 起步与刹车取快慢两条速度曲线的差，不对单帧速度做差分。
	local speed = math.min(1, Vector3.new(velocity.X, 0, velocity.Z).Magnitude / Config.Automation.Clerk.WalkSpeed)
	local response = 1 - math.exp(-SpeedRate * dt)
	self.speed += (speed - self.speed) * response
	self.trimSpeed += (self.speed - self.trimSpeed) * (1 - math.exp(-TrimRate * dt))
	local thrust = math.clamp((self.speed - self.trimSpeed) * 2, -1, 1)

	local rotation = self.rotation:Lerp(base.Rotation, 1 - math.exp(-14 * dt))
	local turn = self.rotation.LookVector:Cross(rotation.LookVector).Y / dt
	self.rotation = rotation
	self.roll += (math.clamp(-turn * 0.08, -0.23, 0.23) - self.roll) * response
	return C(position) * rotation, thrust, turn
end

function View.Step(self: State, now: number)
	local runtime = workspace:FindFirstChild("GameRuntime")
	local agents = runtime and runtime:FindFirstChild("AutomationAgents")
	local bot = agents and agents:FindFirstChild("AutoClerk")
	if self.model ~= bot then
		View.Destroy(self)
		if bot and bot:IsA("Model") and bot.PrimaryPart then
			Bind(self, bot, bot.PrimaryPart)
		end
	end
	local root = self.root
	local anchor = self.visualRoot
	if not root or not bot or not anchor then
		return
	end
	local base = root.CFrame
	local camera = workspace.CurrentCamera
	local distance = if camera then (anchor.CFrame.Position - camera.CFrame.Position).Magnitude else math.huge
	local near = distance < Near
	local dt = now - self.last
	local token = bot:GetAttribute("ClerkCargo")
	if
		not near
		and dt < 0.12
		and not token
		and not self.token
		and bot:GetAttribute("ClerkPhase") == "IdleAtStation"
		and self.phase == "IdleAtStation"
	then
		return
	end
	dt = math.clamp(dt, 0.001, 0.25)
	self.last = now
	Sync(self, token, now, anchor.CFrame)
	local phase = bot:GetAttribute("ClerkPhase")
	if phase ~= self.phase then
		self.phase = phase
		self.changed = now
	end
	local age = now - self.changed
	local elapsed = now - self.started - Approach
	local finish = #self.waves * Round + Stagger
	local pickup = #self.waves > 0 and elapsed < finish
	local wave = math.clamp(math.floor(elapsed / Round) + 1, 1, math.max(1, #self.waves))
	local clock = elapsed - (wave - 1) * Round
	local flight, accel, turn = Flight(self, base, dt)
	local flying = if pickup
		then self.speed * (1 - Ease((elapsed + Approach) / Approach))
		elseif self.token then self.speed * Ease((elapsed - finish) / 0.35)
		else self.speed
	local bob = 0.08 * math.sin(now * 3.6) - 0.08 * math.max(accel, 0)
	local body = flight * C(0, bob, 0) * A(math.rad(-5 * flying - 6 * accel), 0, self.roll)
	if #self.waves > 0 then
		local target = self.waves[wave] * C(0, Lift(clock), 0)
		local from = self.waves[wave - 1] or self.dockFrom
		if wave == 1 then
			target = from:Lerp(target, Ease((elapsed + Approach) / Approach))
		else
			target = from:Lerp(target, Ease(clock / 0.31))
		end
		-- 客户端追上持续移动的服务端根，取货表演不阻塞支付或重试；沿轨迹点追赶防止切穿障碍。
		local travel = math.max(0, elapsed - finish)
		local trailSpacing = Config.Automation.Navigation.ClerkCatchUpTrailSpacing
		if travel == 0 or self.catchingUp then
			if #self.trail == 0 or (base.Position - self.trail[#self.trail]).Magnitude >= trailSpacing then
				if #self.trail >= 64 then
					table.remove(self.trail, 1)
				end
				table.insert(self.trail, base.Position)
			end
		end
		if travel == 0 then
			self.catchingUp = true
			body = target
		elseif self.catchingUp then
			local launch = Ease(travel / LaunchSeconds)
			local budget = CatchUpSpeed * dt * launch
			local curPos = anchor.CFrame.Position
			local moveDir: Vector3? = nil
			while #self.trail > 0 and budget > 0 do
				local offset = self.trail[1] - curPos
				local dist = offset.Magnitude
				if dist <= math.max(0.5, budget) then
					if dist > 0.01 then
						moveDir = offset / dist
					end
					curPos = self.trail[1]
					budget -= dist
					table.remove(self.trail, 1)
				else
					local dir = offset / dist
					moveDir = dir
					curPos += dir * budget
					budget = 0
				end
			end
			if #self.trail == 0 then
				local offset = body.Position - curPos
				local distanceLeft = offset.Magnitude
				if distanceLeft <= math.max(0.15, budget) then
					curPos = body.Position
					self.catchingUp = false
				elseif budget > 0 then
					local dir = offset / distanceLeft
					moveDir = dir
					curPos += dir * budget
				end
			end
			local desiredRot = body.Rotation
			if self.catchingUp and moveDir then
				local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
				if flatDir.Magnitude > 0.01 then
					local yaw = math.atan2(-flatDir.X, -flatDir.Z)
					desiredRot = CFrame.Angles(0, yaw, 0)
				end
			end
			local rotation = if travel < 0.64
				then target.Rotation:Lerp(desiredRot, Ease(travel / 0.64))
				else anchor.CFrame.Rotation:Lerp(desiredRot, 1 - math.exp(-10 * dt))
			body = C(curPos) * rotation
		end
	end
	local j = self.joints
	anchor.CFrame = body
	local focus = phase == "GoToAutoShelf"
	local happy = now - self.delivered < 0.72
	local blink = not focus and not pickup and now % 3.67 < 0.113
	for _, p in self.eyes do
		if p.Name:match("^Smile") then
			p.Transparency = if happy then 0 else 1
		else
			p.Transparency = if happy or blink then 1 else 0
		end
	end
	local yaw = if focus
		then math.clamp(turn * 0.14, -0.5, 0.5) * (1 - Ease(age / 0.65))
		elseif pickup then 0
		else math.sin(now * 1.56) * 0.19
	j.Pan.Transform = A(0, yaw, 0)
	j.Head.Transform = A(
		if happy
			then -0.24 * math.sin((now - self.delivered) * 8.72)
			elseif pickup then -0.16
			else 0.05 * math.sin(now * 2.2),
		0,
		0
	)
	j.Scanner.Transform = A(if focus or pickup then -0.16 + 0.13 * math.sin(now * 8) else 0, 0, 0)
	for _, side in Sides do
		j["Vector" .. side].Transform = A(0.25 * flying, 0, -self.roll * 0.5)
	end
	local left, right = 0, 0
	if pickup then
		for _, item in self.cargo do
			if not item.lead then
				continue
			end
			local t = elapsed - (item.wave - 1) * Round
			if item.quality % 2 == 1 then
				left = math.max(left, Reach(t))
			else
				right = math.max(right, Reach(t - Stagger))
			end
		end
	end
	for _, arm in self.arms do
		arm.motor.Transform = Identity:Lerp(arm.fold, flying):Lerp(arm.reach, if arm.side == "L" then left else right)
	end
	for _, b in self.beams do
		local active = true
		if b.Name == "ScanOriginBeam" then
			active = focus or pickup
		elseif b.Name == "MagnetLBeam" then
			active = left > 0.86
		elseif b.Name == "MagnetRBeam" then
			active = right > 0.86
		elseif b.Name:match("^Jet") then
			active = flying > 0.24 or pickup
		end
		b.Enabled = near and active
	end
	MoveCargo(self, elapsed, body, bot:GetAttribute("DisplayScale") or 0.3, near)
end
return View
