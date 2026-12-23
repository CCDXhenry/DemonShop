-- 客户端战斗控制器：管理近战连击、受击预测与回滚、打击反馈及攻击结果通知处理
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Scripts"):WaitForChild("Shared")
local Config = require(Shared:WaitForChild("GameConfig"))
local Types = require(Shared:WaitForChild("GameTypes"))
local Sound = require(Shared:WaitForChild("GameSoundTool"))
local Net = require(Shared:WaitForChild("ProcessingNet"))
local HitRules = require(Shared.HitFeedbackRules)
local HorrorRules = require(Shared.HorrorRules)
local MeleeHitbox = require(Shared.MeleeHitbox)
local PersonalRules = require(Shared.PersonalUpgradeRules)
local UIManager = require(script.Parent.Parent.UIManager)
local WhiteBodies = require(script.Parent.Parent.WhiteBodyPresentationManager)
local CharacterPresentation = require(script.Parent.Parent.CharacterPresentation)
local HitPresentation = require(script.Parent.Parent.HitPresentation)
local WorldInteractionManager = require(script.Parent.Parent.WorldInteractionManager)
local ClientGunController = require(script.Parent.Parent.ClientGunController)
local ClientHorrorManager = require(script.Parent.Parent.Horror.ClientHorrorManager)

export type Callbacks = {
	shoulderOccupied: () -> boolean,
	isCombatInputAllowed: () -> boolean,
	cancelHitFeedback: () -> (),
	hitFeedback: (now: number, final: boolean, upgrade: boolean) -> (),
	attack: (now: number, tool: Tool, level: number) -> (),
	updateMelee: (now: number) -> (),
}

export type CombatState = {
	initialized: boolean,
	paintId: string?,
	visualClosing: boolean,
	combatModal: GuiObject?,
	horror: ClientHorrorManager.Manager?,
	worldInteraction: WorldInteractionManager.Manager?,
	gun: ClientGunController.Controller?,
	bodies: WhiteBodies.Manager,
	hitView: HitPresentation.Presentation,
	hitState: HitRules.State,
	waitingHits: { Types.Notice },
	attackSequence: number,
	meleeHeld: boolean,
	meleeTool: Tool?,
	lastAttack: number,
	characterView: CharacterPresentation.Presentation,
	items: { [string]: Types.ItemView },
}

local ClientCombatController = {}
local player = Players.LocalPlayer

local function PulseSwingTrail(tool: Tool?): ()
	local trail = tool and tool:FindFirstChild("SwingTrail", true)
	if trail and trail:IsA("Trail") then
		trail.Enabled = true
		task.delay(Config.Combat.Melee.SwingTrailSeconds, function(): ()
			if trail.Parent then trail.Enabled = false end
		end)
	end
end

local function RejectMeleeTarget(state: CombatState, id: string, sequence: number, prediction: HitRules.Prediction): ()
	state.bodies:Reject(id, player.UserId, sequence)
	if prediction.playedAt then
		state.hitView:RejectPose(id, prediction.playedAt)
	end
end

local function SelectMeleeTargets(state: CombatState, pose: CFrame, range: number): { { id: string, position: Vector3, distance: number } }
	local matches: { { id: string, position: Vector3, distance: number } } = {}
	for id, item in state.items do
		if item.kind ~= "Body" or item.location ~= "Street" or item.hits >= Config.Npc.Street.StunHits then continue end
		local model = item.model
		if not model or not model.Parent then continue end
		local part = state.bodies:GetVisualPart(id, "UpperTorso")
			or state.bodies:GetVisualPart(id, "HumanoidRootPart") or model.PrimaryPart
		if not part then continue end
		local position = part.Position
		local distance = MeleeHitbox.GetTargetDistance(pose, position, range)
		if distance ~= nil then
			table.insert(matches, { id = id, position = position, distance = distance })
		end
	end
	if state.horror then
		local look = pose.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		local facing = if flatLook.Magnitude > 0.001 then flatLook.Unit else -Vector3.zAxis
		for _, hTarget in state.horror:GetCombatTargets() do
			local targetRadius = hTarget.radius or 0
			local targetHalfHeight = hTarget.halfHeight or 0
			local distance: number? = nil
			if targetRadius > 0 then
				local surfaceHoriz, surfaceVert = HorrorRules.ComputeEggSurfaceDistance(
					pose.Position,
					hTarget.position,
					targetRadius,
					targetHalfHeight
				)
				if surfaceHoriz <= range and surfaceVert <= Config.Combat.Melee.HitboxHeight then
					if surfaceHoriz <= Config.Combat.Melee.CloseHitRadius then
						distance = surfaceHoriz
					else
						local dx = hTarget.position.X - pose.Position.X
						local dz = hTarget.position.Z - pose.Position.Z
						local centerDist = math.sqrt(dx * dx + dz * dz)
						if centerDist <= targetRadius + 0.01 then
							distance = surfaceHoriz
						else
							local dot = (dx * facing.X + dz * facing.Z) / centerDist
							local theta = math.acos(math.clamp(dot, -1, 1))
							local alpha = math.asin(math.clamp(targetRadius / centerDist, 0, 1))
							if math.cos(math.max(0, theta - alpha)) >= Config.Combat.Melee.SwingConeDot then
								distance = surfaceHoriz
							end
						end
					end
				end
			else
				distance = MeleeHitbox.GetTargetDistance(pose, hTarget.position, range)
			end
			if distance ~= nil then
				table.insert(matches, { id = hTarget.id, position = hTarget.position, distance = distance })
			end
		end
	end
	table.sort(matches, function(a, b): boolean
		if a.distance == b.distance then return a.id < b.id end
		return a.distance < b.distance
	end)
	return matches
end

function ClientCombatController.IsCombatInputAllowed(state: CombatState, callbacks: Callbacks): boolean
	return state.initialized and not state.paintId and not state.visualClosing and not callbacks.shoulderOccupied()
		and player:GetAttribute("OpeningActive") ~= true and player:GetAttribute("CutsceneActive") ~= true
		and not UIManager.HasShowingWindow() and not UIManager.IsMouseUnlocked() and not GuiService.MenuIsOpen
		and not (state.combatModal and state.combatModal.Visible)
		and not (state.horror and state.horror:IsActionBlocked())
end

function ClientCombatController.CancelHitFeedback(state: CombatState): ()
	state.meleeHeld, state.meleeTool = false, nil
	for sequence, prediction in state.hitState.pending do
		if not prediction.resolved then
			if prediction.targets then
				for id in prediction.targets do
					RejectMeleeTarget(state, id, sequence, prediction)
				end
			elseif prediction.target then
				RejectMeleeTarget(state, prediction.target, sequence, prediction)
			end
			prediction.resolved = true
		end
	end
	state.hitView:ResetCamera()
end

function ClientCombatController.HitFeedback(state: CombatState, callbacks: Callbacks, now: number, final: boolean, upgrade: boolean): ()
	if state.paintId or callbacks.shoulderOccupied() then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local weapon = PersonalRules.FindWeapon(character)
	if not humanoid or humanoid.Health <= 0 or not weapon then return end
	local level = PersonalRules.WeaponLevel(weapon.Name)
	if level and PersonalRules.IsMeleeWeapon(level) then
		if not callbacks.isCombatInputAllowed() or now - state.lastAttack > Config.Combat.HitFeedback.Window then return end
		state.characterView:HitStop(now, final)
	end
	if not state.bodies.pureModel then state.hitView:Shake(now, final, upgrade) end
	Sound.Play(if final then "BodyStun" else "HitImpact")
end

function ClientCombatController.Attack(state: CombatState, now: number, tool: Tool, level: number): ()
	local tier = PersonalRules.GetWeaponTier(level)
	if now < state.lastAttack + tier.fireInterval then return end
	state.lastAttack = now
	state.characterView:Swing(player.UserId, now, Config.Assets.Animations.R15.WeaponSlash)
	PulseSwingTrail(tool)
	Sound.Play("AttackSwing")
	state.attackSequence += 1
	HitRules.Begin(state.hitState, state.attackSequence, nil, now + Config.Combat.Melee.Windup, now + Config.Combat.HitFeedback.PredictionLifetime, true, level)
end

function ClientCombatController.SetAttackHeld(state: CombatState, callbacks: Callbacks, held: boolean): ()
	if not held then
		state.meleeHeld = false
		if state.gun then state.gun:SetFireHeld(false) end
		return
	end
	local tool = PersonalRules.FindWeapon(player.Character)
	local level = if tool then PersonalRules.WeaponLevel(tool.Name) else nil
	if not tool or not level or not callbacks.isCombatInputAllowed()
		or (state.worldInteraction and state.worldInteraction:IsInputBlocked())
	then
		return
	end
	if state.meleeTool and state.meleeTool ~= tool then callbacks.cancelHitFeedback() end
	if PersonalRules.IsMeleeWeapon(level) then
		if state.gun then state.gun:SetFireHeld(false) end
		state.meleeHeld, state.meleeTool = true, tool
		callbacks.updateMelee(workspace:GetServerTimeNow())
	elseif state.gun then
		state.gun:SetFireHeld(true)
	end
end

function ClientCombatController.UpdateMelee(state: CombatState, callbacks: Callbacks, now: number): ()
	HitRules.Prune(state.hitState, now)
	local tool = state.meleeTool
	if not tool then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local level = PersonalRules.WeaponLevel(tool.Name)
	if not callbacks.isCombatInputAllowed() or not character or tool.Parent ~= character
		or PersonalRules.FindWeapon(character) ~= tool or not humanoid or humanoid.Health <= 0
		or not root or not root:IsA("BasePart") or not level or not PersonalRules.IsMeleeWeapon(level)
	then
		callbacks.cancelHitFeedback()
		return
	end
	for sequence, prediction in state.hitState.pending do
		if prediction.resolved or not prediction.deferred or prediction.played or now < prediction.due then continue end
		if prediction.weaponLevel ~= level then
			prediction.resolved = true
			continue
		end
		prediction.played, prediction.playedAt = true, now
		local pose = root.CFrame
		local matches = SelectMeleeTargets(state, pose, PersonalRules.GetWeaponTier(level).range)
		local targetIds: { string } = {}
		for index = 1, math.min(#matches, Config.Combat.Melee.MaxTargets) do
			table.insert(targetIds, matches[index].id)
		end
		HitRules.SetTargets(state.hitState, sequence, targetIds)
		for index, id in targetIds do
			local position = matches[index].position
			local delta = position - pose.Position
			local flatDelta = Vector3.new(delta.X, 0, delta.Z)
			local direction = if flatDelta.Magnitude > 0.001 then flatDelta.Unit else pose.LookVector
			if string.sub(id, 1, 7) == "Horror:" then
				if not state.bodies.pureModel then state.hitView:Burst(id, position, direction, false, now) end
				continue
			end
			local item = state.items[id]
			local model = item.model
			if not model then continue end
			local predictedHits = math.min(item.hits + 1, Config.Npc.Street.StunHits - 1)
			state.bodies:TrackPrediction(id, sequence, prediction)
			if not state.bodies:Hit(id, player.UserId, sequence, item.version + 1, predictedHits, direction, position, now, false, true) then
				state.hitView:Play(id, model, predictedHits, direction, now)
			end
			if not state.bodies.pureModel then state.hitView:Burst(id, position, direction, false, now) end
		end
		if #targetIds > 0 then callbacks.hitFeedback(now, false, false) end
		Net.FireRequest({
			action = "Attack",
			attackSequence = sequence,
			attackPose = pose,
			target = targetIds[1],
			targets = if #targetIds > 0 then targetIds else nil,
		})
	end
	if state.meleeHeld then callbacks.attack(now, tool, level) end
end

function ClientCombatController.OnHit(state: CombatState, callbacks: Callbacks, notice: Types.Notice): ()
	local id, version, hits, started, direction, position = notice.id, notice.version, notice.hits, notice.started, notice.direction, notice.position
	if not id or not version or not hits or not started or not direction or not position then return end
	local item = state.items[id]
	local now = workspace:GetServerTimeNow()
	local age = now - started
	if not item or not item.model or not item.model.Parent then
		if age < Config.Combat.HitFeedback.HealthSeconds and #state.waitingHits < 32 then
			table.insert(state.waitingHits, notice)
		end
		return
	end
	if age >= 0 and age < Config.Combat.HitFeedback.HealthSeconds and item.location == "Street"
		and item.hits < Config.Npc.Street.StunHits and (item.version <= version or (item.hits == hits and item.hp == notice.hp))
	then
		UIManager.GetTargetGuiManager():ShowHit(id, version, hits, started, state.bodies:GetVisualPart(id, "Head"), notice.hp, notice.maxHp)
	end
	if not state.bodies:AcceptNotice(id, version, hits, started) then return end
	local localActor = notice.actor == player.UserId
	local prediction = if localActor and notice.attackSequence then state.hitState.pending[notice.attackSequence] else nil
	local predictedTarget = prediction ~= nil and HitRules.MatchesTarget(prediction, id)
	if prediction and prediction.retired and predictedTarget and hits < Config.Npc.Street.StunHits then return end
	if prediction and not predictedTarget and not prediction.targets and notice.attackSequence then
		state.bodies:Reject(prediction.target, player.UserId, notice.attackSequence)
	end
	local previous = state.hitState.versions[id] or 0
	local replay = HitRules.Confirm(state.hitState, id, version, if localActor then notice.attackSequence else nil)
	if version <= previous then return end
	if Config.System.DebugAttackLog and localActor then
		print(string.format("[Attack][Client] HitConfirm seq=%s id=%s hp=%s/%s hits=%d replay=%s",
			tostring(notice.attackSequence), id, tostring(notice.hp), tostring(notice.maxHp), hits, tostring(replay)))
	end
	-- 正确目标修正现有脉冲；地面交接由含落点的权威 ItemView 启动。
	local final = hits >= Config.Npc.Street.StunHits
	if final then state.hitView:Remove(id) end
	if age < 0 or age > Config.Combat.HitFeedback.SecondPoseSeconds then return end
	if item.location == "Street" and item.hits < Config.Npc.Street.StunHits and item.version <= version then
		local managed = state.bodies:Hit(id, notice.actor or 0, notice.attackSequence, version, hits, direction, position, started, true, replay)
		if not managed and replay and not final then state.hitView:Play(id, item.model, hits, direction, started) end
	end
	if replay then
		if not state.bodies.pureModel and age < (if final then Config.Combat.HitFeedback.FinalEffectSeconds else Config.Combat.HitFeedback.EffectSeconds) then
			state.hitView:Burst(id, position, direction, final, started)
		end
	end
	if localActor then
		if final and prediction and prediction.deferred then
			if state.meleeTool and not prediction.finalFeedbackPlayed then
				prediction.finalFeedbackPlayed = true
				callbacks.hitFeedback(now, true, false)
			end
		elseif replay then
			callbacks.hitFeedback(now, final, false)
		end
	end
end

function ClientCombatController.HandleAttackResult(state: CombatState, notice: Types.Notice): ()
	local sequence = notice.attackSequence
	local prediction = if sequence then state.hitState.pending[sequence] else nil
	if sequence and prediction then
		if notice.hit ~= true or notice.acceptedTargets then
			local accepted: { [string]: boolean } = {}
			if notice.hit and notice.acceptedTargets then
				for _, id in notice.acceptedTargets do accepted[id] = true end
			end
			if prediction.targets then
				for id in prediction.targets do
					if not accepted[id] then RejectMeleeTarget(state, id, sequence, prediction) end
				end
			elseif prediction.target and not accepted[prediction.target] then
				RejectMeleeTarget(state, prediction.target, sequence, prediction)
			end
		end
		if notice.hit == true then prediction.resolved = true end
		HitRules.Result(state.hitState, sequence, notice.hit == true)
	end
end

function ClientCombatController.HandleSwing(notice: Types.Notice): ()
	local actor = notice.actor
	if not actor or actor == player.UserId then return end
	if actor <= 0 then
		if notice.position then Sound.Play("AttackSwing", notice.position) end
		return
	end
	local other = Players:GetPlayerByUserId(actor)
	local character = other and other.Character
	PulseSwingTrail(PersonalRules.FindWeapon(character))
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then Sound.Play("AttackSwing", root.Position) end
end

return ClientCombatController
