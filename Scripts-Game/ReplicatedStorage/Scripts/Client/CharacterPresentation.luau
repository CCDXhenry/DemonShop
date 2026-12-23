-- 玩家动作表现：肩扛原生动画与武器挥击动画；本地播放由引擎复制
--!strict
local Players = game:GetService("Players")
local Config = require(game:GetService("ReplicatedStorage").Scripts.Shared.GameConfig)
local PersonalRules = require(script.Parent.Parent.Shared.PersonalUpgradeRules)
local Presentation = {}
Presentation.__index = Presentation
type Joint = Motor6D | AnimationConstraint
type AttackCache = {
	character: Model,
	tool: Tool,
	humanoid: Humanoid,
	track: AnimationTrack?,
	tracks: { [string]: AnimationTrack },
	failedLoads: { [string]: boolean },
	boundTools: { [Tool]: boolean },
	activeAnimationId: string?,
	connections: { RBXScriptConnection },
	stopStarted: number?,
	stopEnds: number?,
	resumeSpeed: number?,
}
type CarryCache = { character: Model, humanoid: Humanoid, track: AnimationTrack?, connections: { RBXScriptConnection } }
type CharacterCache = { model: Model, joints: { Joint }, added: RBXScriptConnection }
export type Presentation = typeof(setmetatable({} :: {
	carriers: { [number]: boolean }, offsets: { [Joint]: CFrame },
	attack: AttackCache?, carry: CarryCache?, animations: { [string]: Animation }, carryAnimation: Animation,
	characters: { [Player]: CharacterCache },
}, Presentation))
local function GetAnimation(self: Presentation, animationId: string): Animation
	local cached = self.animations[animationId]
	if cached then
		return cached
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = animationId
	self.animations[animationId] = animation
	return animation
end
function Presentation.new(): Presentation
	local carryAnimation = Instance.new("Animation")
	carryAnimation.AnimationId = Config.Assets.Animations.R15.BodyCarry
	local self = setmetatable({
		carriers = {},
		offsets = {},
		characters = {},
		animations = {} :: { [string]: Animation },
		carryAnimation = carryAnimation,
		attack = nil :: AttackCache?,
		carry = nil :: CarryCache?,
	}, Presentation)
	return self
end
function Presentation.Joints(self: Presentation, player: Player, character: Model): { Joint }
	local cached = self.characters[player]
	if cached and cached.model == character then return cached.joints end
	if cached then cached.added:Disconnect() end
	local joints: { Joint } = {}
	local function OnJoint(instance: Instance): ()
		if instance:IsA("Motor6D") or instance:IsA("AnimationConstraint") then table.insert(joints, instance) end
	end
	for _, instance in character:GetDescendants() do OnJoint(instance) end
	self.characters[player] = {model=character,joints=joints,added=character.DescendantAdded:Connect(OnJoint)}
	return joints
end
function Presentation.Restore(self: Presentation): ()
	for joint, offset in self.offsets do
		if joint.Parent then
			if joint:IsA("Motor6D") then joint.Transform = offset:Inverse() * joint.Transform
			elseif joint:IsA("AnimationConstraint") then joint.Transform = offset:Inverse() * joint.Transform end
		end
	end
	table.clear(self.offsets)
end
function Presentation.StopSwing(self: Presentation): ()
	local attack = self.attack
	self.attack = nil
	if not attack then return end
	for _, connection in attack.connections do connection:Disconnect() end
	for _, track in attack.tracks do
		track:Stop(Config.Combat.Melee.AnimationFade)
		track:Destroy()
	end
	table.clear(attack.tracks)
	attack.track = nil
	attack.activeAnimationId = nil
end
function Presentation.StopCarry(self: Presentation): ()
	local carry = self.carry
	self.carry = nil
	if not carry then return end
	for _, connection in carry.connections do connection:Disconnect() end
	if carry.track then
		carry.track:Stop(Config.Player.Interaction.CarryAnimationFade)
		carry.track:Destroy()
	end
end
function Presentation.StartCarry(self: Presentation, character: Model, humanoid: Humanoid): ()
	local carry = self.carry
	if carry and carry.character == character and carry.track and carry.track.IsPlaying then return end
	self:StopCarry()
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then warn("[Carry] 缺少服务端 Animator，跳过肩扛动画"); return end
	local created: CarryCache = { character = character, humanoid = humanoid, track = nil, connections = {} }
	self.carry = created
	local function OnStop(): () self:StopCarry() end
	local player = Players.LocalPlayer
	table.insert(created.connections, humanoid.Died:Connect(OnStop))
	table.insert(created.connections, player.CharacterRemoving:Connect(OnStop))
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn("[Carry] 肩扛动画需要 R15，跳过肩扛动画")
		return
	end
	local ok, result = pcall(function(): AnimationTrack return animator:LoadAnimation(self.carryAnimation) end)
	if not ok then warn("[Carry] 无法加载肩扛动画", result); return end
	result.Priority = Enum.AnimationPriority.Action4
	result.Looped = true
	created.track = result
	result:Play(Config.Player.Interaction.CarryAnimationFade)
end
function Presentation.IsCarryingLocal(self: Presentation): boolean
	local carry = self.carry
	return carry ~= nil and carry.track ~= nil and carry.track.IsPlaying
end
function Presentation.Swing(self: Presentation, userId: number, _started: number, animationId: string?): ()
	local player = Players.LocalPlayer
	if userId ~= player.UserId then return end
	local character = player.Character
	local tool = PersonalRules.FindWeapon(character)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not tool or not tool:IsA("Tool") or not humanoid or humanoid.Health <= 0
		or player:GetAttribute("Painting") == true then return end
	local resolvedAnimId: string = if animationId and animationId ~= "" then animationId else Config.Assets.Animations.R15.WeaponSlash
	local attack = self.attack
	if attack and attack.character ~= character then
		self:StopSwing()
		attack = nil
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then warn("[Weapon] 缺少服务端 Animator，跳过攻击动画"); return end
	if not attack then
		local created: AttackCache = {
			character = character,
			tool = tool,
			humanoid = humanoid,
			track = nil,
			tracks = {},
			failedLoads = {},
			boundTools = {},
			activeAnimationId = nil,
			connections = {},
		}
		self.attack, attack = created, created
		local function OnStop(): () self:StopSwing() end
		table.insert(created.connections, humanoid.Died:Connect(OnStop))
		table.insert(created.connections, player.CharacterRemoving:Connect(OnStop))
		table.insert(created.connections, player:GetAttributeChangedSignal("Painting"):Connect(function(): ()
			if player:GetAttribute("Painting") == true then OnStop() end
		end))
	end
	assert(attack ~= nil)
	attack.tool = tool
	if not attack.boundTools[tool] then
		attack.boundTools[tool] = true
		local currentAttack = attack
		local currentTool = tool
		table.insert(attack.connections, currentTool.Unequipped:Connect(function(): ()
			if self.attack == currentAttack and currentAttack.tool == currentTool then
				self:StopSwing()
			end
		end))
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn("[Weapon] 武器挥击动画需要 R15，跳过攻击动画")
		return
	end
	local track = attack.tracks[resolvedAnimId]
	if not track and not attack.failedLoads[resolvedAnimId] then
		local animObj = GetAnimation(self, resolvedAnimId)
		local ok, result = pcall(function(): AnimationTrack return animator:LoadAnimation(animObj) end)
		if not ok then
			attack.failedLoads[resolvedAnimId] = true
			warn("[Weapon] 无法加载武器挥击动画", result)
		else
			result.Looped = false
			attack.tracks[resolvedAnimId] = result
			track = result
		end
	end
	if attack.activeAnimationId ~= resolvedAnimId and attack.track and attack.track ~= track and attack.track.IsPlaying then
		attack.track:Stop(Config.Combat.Melee.AnimationFade)
	end
	attack.activeAnimationId = resolvedAnimId
	attack.track = track
	if track then
		track.Priority = if self.carriers[userId] then Enum.AnimationPriority.Action2 else Enum.AnimationPriority.Action
		attack.stopStarted, attack.stopEnds = nil, nil
		track:AdjustSpeed(1)
		track:Play(Config.Combat.Melee.AnimationFade)
		track.TimePosition = 0
	end
end
function Presentation.HitStop(self: Presentation, now: number, final: boolean): ()
	local attack = self.attack
	local track = if attack then attack.track else nil
	if not attack or not track or not track.IsPlaying then return end
	if not attack.stopStarted then
		attack.stopStarted = now
		attack.resumeSpeed = track.Speed
	end
	local ends = (attack.stopStarted :: number) + (if final then Config.Combat.HitFeedback.FinalStopSeconds else Config.Combat.HitFeedback.StopSeconds)
	if ends <= now then return end
	attack.stopEnds = ends
	track:AdjustSpeed(0)
end
function Presentation.Apply(self: Presentation, now: number): ()
	local attack = self.attack
	if attack and attack.stopEnds and now >= attack.stopEnds then
		if attack.track then attack.track:AdjustSpeed(attack.resumeSpeed or 1) end
		attack.stopEnds = nil
	end
	local localPlayer = Players.LocalPlayer
	local localChar = localPlayer.Character
	local localHumanoid = localChar and localChar:FindFirstChildOfClass("Humanoid")
	local isCarrier = self.carriers[localPlayer.UserId] == true
	local carryLevelAttr = if localChar then localChar:GetAttribute("Upgrade_carryTool") else nil
	local carryLevel = if typeof(carryLevelAttr) == "number" then carryLevelAttr else 1
	local hasCarryRig = localChar ~= nil and localChar:FindFirstChild("CarryBackRig") ~= nil
	local shouldPlayCarry = isCarrier and carryLevel <= 1 and not hasCarryRig
	local swing = attack and attack.track
	if swing and swing.IsPlaying then
		-- 搬运状态也可能在挥击过程中改变，重叠关节由挥击优先控制。
		local priority = if shouldPlayCarry then Enum.AnimationPriority.Action2 else Enum.AnimationPriority.Action
		if swing.Priority ~= priority then swing.Priority = priority end
	end
	if shouldPlayCarry and localChar and localHumanoid and localHumanoid.Health > 0 then
		self:StartCarry(localChar, localHumanoid)
	else
		if self.carry then self:StopCarry() end
	end
	if attack and (localChar ~= attack.character or attack.tool.Parent ~= attack.character
		or attack.humanoid.Health <= 0) then self:StopSwing() end
	for player, cached in self.characters do
		if not player.Parent or player.Character ~= cached.model then
			cached.added:Disconnect()
			self.characters[player], self.carriers[player.UserId] = nil, nil
		end
	end
end
function Presentation.Destroy(self: Presentation): ()
	self:Restore()
	self:StopSwing()
	self:StopCarry()
	for _, animation in self.animations do
		animation:Destroy()
	end
	table.clear(self.animations)
	self.carryAnimation:Destroy()
	for _, cached in self.characters do cached.added:Disconnect() end
	table.clear(self.characters)
	table.clear(self.carriers)
end
return Presentation
