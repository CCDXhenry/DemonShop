-- 客户端战斗控制器：管理近战连击、受击预测与回滚、打击反馈及攻击结果通知处理
--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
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
local ProfileRules = require(Shared:WaitForChild("PlayerProfileRules"))
local BulletHitbox = require(Shared.BulletHitbox)
local UIManager = require(script.Parent.Parent.UIManager)
local WhiteBodies = require(script.Parent.Parent.WhiteBodyPresentationManager)
local CharacterPresentation = require(script.Parent.Parent.CharacterPresentation)
local HitPresentation = require(script.Parent.Parent.HitPresentation)
local WorldInteractionManager = require(script.Parent.Parent.WorldInteractionManager)
local ClientGunController = require(script.Parent.Parent.ClientGunController)
local ClientHorrorManager = require(script.Parent.Parent.Horror.ClientHorrorManager)
local DamagePopupView = require(script.Parent.Parent.DamagePopupView)

export type Callbacks = {
	shoulderOccupied: () -> boolean,
	isCombatInputAllowed: () -> boolean,
	cancelHitFeedback: () -> (),
	hitFeedback: (now: number, final: boolean, upgrade: boolean, headshot: boolean?) -> (),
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
	damagePopup: DamagePopupView.View?,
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

local meleeRayParams = RaycastParams.new()
meleeRayParams.FilterType = Enum.RaycastFilterType.Include

local function ResolveMeleeVisualModel(state: CombatState, targetId: string): Model?
	if string.sub(targetId, 1, 7) == "Horror:" then
		return if state.horror then state.horror:GetTargetModel(targetId) else nil
	end
	local visual = state.bodies:GetVisualModel(targetId)
	if visual then
		return visual
	end
	local item = state.items[targetId]
	return if item then item.model else nil
end

local function ResolveMeleeHitPosition(
	state: CombatState,
	targetId: string,
	targetPos: Vector3,
	pose: CFrame,
	camRayOrigin: Vector3?,
	camRayDir: Vector3?,
	range: number
): (Vector3, boolean, boolean)
	local model = ResolveMeleeVisualModel(state, targetId)
	local upperTorso: BasePart? = state.bodies:GetVisualPart(targetId, "UpperTorso")
	if not upperTorso and model then
		local found = model:FindFirstChild("UpperTorso")
		if found and found:IsA("BasePart") then
			upperTorso = found
		end
	end
	local anchorPos = if upperTorso then upperTorso.Position else targetPos
	local minHitY = anchorPos.Y
	if model and model.Parent then
		meleeRayParams.FilterDescendantsInstances = { model }
		if camRayOrigin and camRayDir then
			local camHit = workspace:Raycast(camRayOrigin, camRayDir * (range + 16), meleeRayParams)
			if camHit then
				local hitHead = camHit.Instance ~= nil and camHit.Instance.Name == "Head"
				if hitHead then
					return camHit.Position, true, true
				end
				local clampedPos = Vector3.new(camHit.Position.X, math.max(camHit.Position.Y, minHitY), camHit.Position.Z)
				return clampedPos, false, true
			end
		end
		local swingOrigin = pose.Position + Vector3.new(0, 1.4, 0)
		local toTarget = anchorPos - swingOrigin
		if toTarget.Magnitude > 0.05 then
			local sideHit = workspace:Raycast(swingOrigin, toTarget.Unit * (toTarget.Magnitude + 4), meleeRayParams)
			if sideHit then
				local hitHead = sideHit.Instance ~= nil and sideHit.Instance.Name == "Head"
				if hitHead then
					return sideHit.Position, true, false
				end
				local clampedPos = Vector3.new(sideHit.Position.X, math.max(sideHit.Position.Y, minHitY), sideHit.Position.Z)
				return clampedPos, false, false
			end
		end
	end
	local flatDelta = pose.Position - anchorPos
	local flatHoriz = Vector3.new(flatDelta.X, 0, flatDelta.Z)
	local dir = if flatHoriz.Magnitude > 0.001 then flatHoriz.Unit else -pose.LookVector
	return anchorPos + dir * 0.7, false, false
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

function ClientCombatController.HitFeedback(state: CombatState, callbacks: Callbacks, now: number, final: boolean, upgrade: boolean, headshot: boolean?): ()
	if state.paintId or callbacks.shoulderOccupied() then return end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local weapon = PersonalRules.FindWeapon(character)
	if not humanoid or humanoid.Health <= 0 or not weapon then return end
	local level = PersonalRules.ResolveWeaponLevel(weapon, character)
	if level and PersonalRules.IsMeleeWeapon(level) then
		if not callbacks.isCombatInputAllowed() or now - state.lastAttack > Config.Combat.HitFeedback.Window then return end
		state.characterView:HitStop(now, final)
	end
	if not state.bodies.pureModel then state.hitView:Shake(now, final, upgrade) end
	if final then
		Sound.Play("BodyStun")
	elseif headshot and state.gun then
		state.gun:PlayHeadshotSound()
	else
		Sound.Play("HitImpact")
	end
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
	local level = PersonalRules.ResolveWeaponLevel(tool, player.Character)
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
	local character = player.Character
	local equippedTool = PersonalRules.FindWeapon(character)
	local equippedLevel = PersonalRules.ResolveWeaponLevel(equippedTool, character)
	local autoMeleeActive = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		and state.gun ~= nil and state.gun:IsAutoShootOn()
		and equippedTool ~= nil and equippedLevel ~= nil and PersonalRules.IsMeleeWeapon(equippedLevel)
		and callbacks.isCombatInputAllowed()
		and not (state.worldInteraction and state.worldInteraction:IsInputBlocked())
	if not state.meleeTool then
		if autoMeleeActive then
			state.meleeTool = equippedTool
		else
			return
		end
	end
	local tool = state.meleeTool
	if not tool then return end
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local level = PersonalRules.ResolveWeaponLevel(tool, character)
	if not callbacks.isCombatInputAllowed() or not character or tool.Parent ~= character
		or equippedTool ~= tool or not humanoid or humanoid.Health <= 0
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
		local tier = PersonalRules.GetWeaponTier(level)
		local rawDamageLevel = player:GetAttribute("Upgrade_BonusDamage")
		local bonusDamageLevel = if type(rawDamageLevel) == "number" then rawDamageLevel else 0
		local meleeDamage = ProfileRules.ApplyBonusAttackDamage(tier.damage, bonusDamageLevel)
		local matches = SelectMeleeTargets(state, pose, tier.range)
		local targetIds: { string } = {}
		local headshotTargets: { string } = {}
		local hitPositions: { [string]: Vector3 } = {}
		local hitHeads: { [string]: boolean } = {}
		local camera = workspace.CurrentCamera
		local camRayOrigin: Vector3? = nil
		local camRayDir: Vector3? = nil
		local camRayEnd: Vector3? = nil
		local weaponRange = tier.range
		if camera then
			local unitRay = camera:ViewportPointToRay(camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5)
			camRayOrigin = unitRay.Origin
			camRayDir = unitRay.Direction.Unit
			camRayEnd = unitRay.Origin + unitRay.Direction * (weaponRange + 16)
		end
		local horrorTargetMap: { [string]: BulletHitbox.TargetCandidate } = {}
		if state.horror then
			for _, hCand in state.horror:GetCombatTargets() do
				horrorTargetMap[hCand.id] = hCand
			end
		end
		for index = 1, math.min(#matches, Config.Combat.Melee.MaxTargets) do
			local targetId = matches[index].id
			local targetPos = matches[index].position
			table.insert(targetIds, targetId)
			local hitPos, hitHeadPart, hitBodyPart = ResolveMeleeHitPosition(state, targetId, targetPos, pose, camRayOrigin, camRayDir, weaponRange)
			local isHead = false
			local cand: BulletHitbox.TargetCandidate? = horrorTargetMap[targetId]
			if not cand then
				local headPart = state.bodies:GetVisualPart(targetId, "Head")
				if not headPart then
					local item = state.items[targetId]
					local found = if item and item.model then item.model:FindFirstChild("Head") else nil
					if found and found:IsA("BasePart") then
						headPart = found
					end
				end
				if headPart then
					cand = {
						id = targetId,
						position = targetPos,
						headPosition = headPart.Position,
						headRadius = math.max(0.85, math.max(headPart.Size.X, headPart.Size.Y, headPart.Size.Z) * 0.7),
						allowHeadshot = true,
					}
				end
			end
			if cand and cand.allowHeadshot ~= false then
				if hitHeadPart then
					isHead = true
				elseif camRayOrigin and camRayEnd then
					local headRadius = cand.headRadius or 0.85
					local nearHeadHeight = cand.headPosition ~= nil and hitPos.Y >= cand.headPosition.Y - headRadius
					if not hitBodyPart or nearHeadHeight then
						isHead = BulletHitbox.IsRayHeadshot(camRayOrigin, camRayEnd, hitPos, Config.Combat.Melee.HeadshotRayBuffer, cand)
					end
				end
			end
			if isHead and not hitHeadPart and cand and cand.headPosition then
				local toAttacker = pose.Position - cand.headPosition
				local flatToAttacker = Vector3.new(toAttacker.X, 0, toAttacker.Z)
				local faceDir = if flatToAttacker.Magnitude > 0.001 then flatToAttacker.Unit else -pose.LookVector
				hitPos = cand.headPosition + faceDir * 0.55
			end
			hitPositions[targetId] = hitPos
			if isHead then
				hitHeads[targetId] = true
				table.insert(headshotTargets, targetId)
			end
		end
		HitRules.SetTargets(state.hitState, sequence, targetIds)
		local predictedFinal = false
		for index, id in targetIds do
			local position = hitPositions[id] or matches[index].position
			local delta = position - pose.Position
			local flatDelta = Vector3.new(delta.X, 0, delta.Z)
			local direction = if flatDelta.Magnitude > 0.001 then flatDelta.Unit else pose.LookVector
			if string.sub(id, 1, 7) == "Horror:" then
				if not state.bodies.pureModel then state.hitView:Burst(id, position, direction, hitHeads[id] == true, now) end
				continue
			end
			local item = state.items[id]
			local model = item.model
			if not model then continue end
			local isHead = hitHeads[id] == true and tier.headshotMultiplier > 1
			local finalDamage = if isHead then math.max(1, math.round(meleeDamage * tier.headshotMultiplier)) else meleeDamage
			if PersonalRules.RemainingNpcHp(item.hp, item.hits, finalDamage, item.maxHp) <= 0 then
				predictedFinal = true
			end
			local predictedHits = math.min(item.hits + 1, Config.Npc.Street.StunHits - 1)
			state.bodies:TrackPrediction(id, sequence, prediction)
			if not state.bodies:Hit(id, player.UserId, sequence, item.version + 1, predictedHits, direction, position, now, false, true) then
				state.hitView:Play(id, model, predictedHits, direction, now)
			end
			if not state.bodies.pureModel then state.hitView:Burst(id, position, direction, hitHeads[id] == true, now) end
		end
		if #targetIds > 0 then
			prediction.hitSoundPlayed = true
			if predictedFinal then
				prediction.finalFeedbackPlayed = true
			end
			callbacks.hitFeedback(now, predictedFinal, false, #headshotTargets > 0)
		end
		Net.FireRequest({
			action = "Attack",
			attackSequence = sequence,
			attackPose = pose,
			target = targetIds[1],
			targets = if #targetIds > 0 then targetIds else nil,
			headshotTargets = if #headshotTargets > 0 then headshotTargets else nil,
			hitPositions = if #targetIds > 0 then hitPositions else nil,
		})
	end
	if state.meleeHeld then
		callbacks.attack(now, tool, level)
	elseif autoMeleeActive then
		local tier = PersonalRules.GetWeaponTier(level)
		if now >= state.lastAttack + tier.fireInterval then
			local matches = SelectMeleeTargets(state, root.CFrame, tier.range)
			if #matches > 0 then
				callbacks.attack(now, tool, level)
			end
		end
	end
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
	if state.damagePopup and notice.damage and notice.damage > 0 then
		state.damagePopup:Spawn(id, position, notice.damage, notice.isHeadshot == true, notice.damageSource, localActor)
	end
	if localActor and notice.isHeadshot == true and notice.damageSource == "Melee" and state.gun then
		state.gun:ShowHitmarker(true)
	end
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
		local isMeleeSource = notice.damageSource == nil or notice.damageSource == "Melee"
		if isMeleeSource and not state.bodies.pureModel and age < (if final then Config.Combat.HitFeedback.FinalEffectSeconds else Config.Combat.HitFeedback.EffectSeconds) then
			state.hitView:Burst(id, position, direction, final or notice.isHeadshot == true, started)
		end
	end
	if localActor then
		local alreadyPlayed = prediction ~= nil and prediction.hitSoundPlayed == true
		if not alreadyPlayed and replay then
			if prediction then
				prediction.hitSoundPlayed = true
				if final then
					prediction.finalFeedbackPlayed = true
				end
			end
			callbacks.hitFeedback(now, final, false, notice.isHeadshot == true)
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
