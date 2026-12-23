-- 白膜手动全流程新手引导纯规则：定义画符优先状态机、击晕拾取必做补做与指定项目升级引导队列
--!strict
local GameTexts = require(script.Parent.GameTexts)

local ManualTutorialRules = {}

export type StepId = number
export type ActionName =
	"StunNpc"
	| "PickUpBody"
	| "PickUpNonPoolBody"
	| "BeginPaint"
	| "FinishPaint"
	| "CollectPotion"
	| "SubmitPotion"
	| "DeliverBodyToBasement"
	| "CompleteUpgradeTargets"
export type TargetKind = "NearestStreetNpc" | "NearestStunnedBody" | "Pool" | "Table" | "Altar" | "Shelf" | "Sigil" | "PersonalShop" | "UnlockPad"
export type UpgradeTargetKind = "PersonalUpgrade" | "AutomationFacility"

export type UpgradeTargetSpec = {
	id: string,
	kind: UpgradeTargetKind,
	category: string?,
	targetLevel: number?,
	facilityId: number?,
	textId: GameTexts.TextId,
}

export type ProgressFlags = {
	hasStunnedNpc: boolean,
	hasPickedUpNonPoolBody: boolean,
}

export type ResolveInput = {
	hasStreetNpc: boolean,
	hasStunnedBody: boolean,
	carryingUnfinishedBody: boolean,
	tableHasOwnUnfinishedBody: boolean,
	poolCount: number,
	altarBusy: boolean,
	shelfCount: number,
	playerPotionCount: number,
	needsEquipWeapon: boolean,
	personalLevels: { [string]: number }?,
	unlockedFacilities: { [number]: boolean }?,
	affordableTargetIds: { [string]: boolean }?,
}

export type Objective = {
	step: StepId,
	textId: GameTexts.TextId,
	targetKind: TargetKind,
	shopCategory: string?,
	facilityId: number?,
}

ManualTutorialRules.Step = {
	Completed = 0,
	GoToTable = 1,
	FinishPaint = 2,
	CollectPotion = 3,
	SubmitPotion = 4,
	FinalStunNpc = 5,
	FinalPickUpBody = 6,
	FinalCarryToTable = 7,
	UpgradeTargets = 8,
}

-- 指定升级引导有序队列：严格按顺序引导，已提前购买/解锁的项目自动跳过
ManualTutorialRules.UpgradeTargets = {
	{
		id = "WeaponLv2",
		kind = "PersonalUpgrade",
		category = "weapon",
		targetLevel = 2,
		textId = "TutorialStepUpgradeWeapon",
	},
	{
		id = "CarryToolLv2",
		kind = "PersonalUpgrade",
		category = "carryTool",
		targetLevel = 2,
		textId = "TutorialStepUpgradeCarryTool",
	},
	{
		id = "FastChute",
		kind = "AutomationFacility",
		facilityId = 1,
		textId = "TutorialStepUnlockFastChute",
	},
} :: { UpgradeTargetSpec }

local MAIN_ACTION_NEXT_STEP: { [ActionName]: StepId } = {
	BeginPaint = ManualTutorialRules.Step.FinishPaint,
	FinishPaint = ManualTutorialRules.Step.CollectPotion,
	CollectPotion = ManualTutorialRules.Step.SubmitPotion,
}

function ManualTutorialRules.CreateInitialFlags(): ProgressFlags
	return {
		hasStunnedNpc = false,
		hasPickedUpNonPoolBody = false,
	}
end

function ManualTutorialRules.IsUpgradeTargetCompleted(
	spec: UpgradeTargetSpec,
	personalLevels: { [string]: number }?,
	unlockedFacilities: { [number]: boolean }?
): boolean
	if spec.kind == "PersonalUpgrade" then
		local category = spec.category
		if not category then
			return true
		end
		local currentLevel = if personalLevels then (personalLevels[category] or 1) else 1
		local targetLevel = spec.targetLevel or 2
		return currentLevel >= targetLevel
	elseif spec.kind == "AutomationFacility" then
		local facilityId = spec.facilityId
		if not facilityId then
			return true
		end
		return unlockedFacilities ~= nil and unlockedFacilities[facilityId] == true
	end
	return true
end

function ManualTutorialRules.GetNextPendingUpgradeTarget(
	personalLevels: { [string]: number }?,
	unlockedFacilities: { [number]: boolean }?
): UpgradeTargetSpec?
	for _, spec in ManualTutorialRules.UpgradeTargets do
		if not ManualTutorialRules.IsUpgradeTargetCompleted(spec, personalLevels, unlockedFacilities) then
			return spec
		end
	end
	return nil
end

function ManualTutorialRules.AdvanceStep(
	currentStep: StepId,
	action: ActionName,
	flags: ProgressFlags?
): (StepId, ProgressFlags)
	local Step = ManualTutorialRules.Step
	local nextFlags: ProgressFlags = {
		hasStunnedNpc = if flags then flags.hasStunnedNpc else false,
		hasPickedUpNonPoolBody = if flags then flags.hasPickedUpNonPoolBody else false,
	}
	if action == "StunNpc" then
		nextFlags.hasStunnedNpc = true
	elseif action == "PickUpNonPoolBody" then
		nextFlags.hasPickedUpNonPoolBody = true
	end
	if currentStep <= Step.Completed then
		return Step.Completed, nextFlags
	end
	if currentStep == Step.UpgradeTargets then
		if action == "CompleteUpgradeTargets" then
			return Step.Completed, nextFlags
		end
		return Step.UpgradeTargets, nextFlags
	end
	if currentStep == Step.FinalStunNpc then
		if action == "StunNpc" then
			return Step.FinalPickUpBody, nextFlags
		end
		return Step.FinalStunNpc, nextFlags
	end
	if currentStep == Step.FinalPickUpBody then
		if action == "PickUpNonPoolBody" then
			return Step.FinalCarryToTable, nextFlags
		end
		return Step.FinalPickUpBody, nextFlags
	end
	if currentStep == Step.FinalCarryToTable then
		if action == "BeginPaint" or action == "DeliverBodyToBasement" then
			return Step.UpgradeTargets, nextFlags
		end
		return Step.FinalCarryToTable, nextFlags
	end
	if action == "SubmitPotion" then
		if nextFlags.hasStunnedNpc and nextFlags.hasPickedUpNonPoolBody then
			return Step.UpgradeTargets, nextFlags
		end
		return Step.FinalStunNpc, nextFlags
	end
	local targetStep = MAIN_ACTION_NEXT_STEP[action]
	if targetStep and targetStep > currentStep then
		return targetStep, nextFlags
	end
	return currentStep, nextFlags
end

local function MakeStunNpcObjective(step: StepId, input: ResolveInput): Objective
	return {
		step = step,
		textId = if input.needsEquipWeapon then "TutorialStepEquipWeapon" else "TutorialStep1Stun",
		targetKind = "NearestStreetNpc",
	}
end

local function ResolveAcquireBody(step: StepId, input: ResolveInput): Objective
	if input.poolCount > 0 then
		return {
			step = step,
			textId = "TutorialStepPoolPickUp",
			targetKind = "Pool",
		}
	elseif input.hasStunnedBody then
		return {
			step = step,
			textId = "TutorialStep2PickUp",
			targetKind = "NearestStunnedBody",
		}
	end
	return MakeStunNpcObjective(step, input)
end

local function ResolveSupplyFallback(step: StepId, input: ResolveInput): Objective
	if input.shelfCount > 0 then
		return {
			step = step,
			textId = "TutorialStep5CollectPotion",
			targetKind = "Shelf",
		}
	elseif input.altarBusy then
		return {
			step = step,
			textId = "TutorialStep5WaitAltar",
			targetKind = "Shelf",
		}
	elseif input.tableHasOwnUnfinishedBody then
		return {
			step = step,
			textId = "TutorialStep4FinishPaint",
			targetKind = "Table",
		}
	elseif input.carryingUnfinishedBody then
		return {
			step = step,
			textId = "TutorialStep3CarryToTable",
			targetKind = "Table",
		}
	end
	return ResolveAcquireBody(step, input)
end

function ManualTutorialRules.ResolveObjective(step: StepId, input: ResolveInput): Objective?
	local Step = ManualTutorialRules.Step
	if step <= Step.Completed or step > Step.UpgradeTargets then
		return nil
	end
	if step == Step.GoToTable then
		if input.carryingUnfinishedBody or input.tableHasOwnUnfinishedBody then
			return {
				step = step,
				textId = "TutorialStep3CarryToTable",
				targetKind = "Table",
			}
		end
		return ResolveAcquireBody(step, input)
	elseif step == Step.FinishPaint then
		if input.tableHasOwnUnfinishedBody then
			return {
				step = step,
				textId = "TutorialStep4FinishPaint",
				targetKind = "Table",
			}
		elseif input.carryingUnfinishedBody then
			return {
				step = step,
				textId = "TutorialStep3CarryToTable",
				targetKind = "Table",
			}
		end
		return ResolveAcquireBody(step, input)
	elseif step == Step.CollectPotion then
		return ResolveSupplyFallback(step, input)
	elseif step == Step.SubmitPotion then
		if input.playerPotionCount > 0 then
			return {
				step = step,
				textId = "TutorialStep6SubmitPotion",
				targetKind = "Sigil",
			}
		end
		return ResolveSupplyFallback(step, input)
	elseif step == Step.UpgradeTargets then
		local pending = ManualTutorialRules.GetNextPendingUpgradeTarget(input.personalLevels, input.unlockedFacilities)
		if not pending then
			return nil
		end
		-- 钱不够时静默隐藏，不再引导赚钱流程
		if not (input.affordableTargetIds and input.affordableTargetIds[pending.id] == true) then
			return nil
		end
		if pending.kind == "PersonalUpgrade" then
			return {
				step = step,
				textId = pending.textId,
				targetKind = "PersonalShop",
				shopCategory = pending.category,
			}
		end
		return {
			step = step,
			textId = pending.textId,
			targetKind = "UnlockPad",
			facilityId = pending.facilityId,
		}
	elseif step == Step.FinalStunNpc then
		return MakeStunNpcObjective(step, input)
	elseif step == Step.FinalPickUpBody then
		if input.hasStunnedBody then
			return {
				step = step,
				textId = "TutorialStep2PickUp",
				targetKind = "NearestStunnedBody",
			}
		end
		return MakeStunNpcObjective(step, input)
	elseif step == Step.FinalCarryToTable then
		if input.carryingUnfinishedBody or input.tableHasOwnUnfinishedBody then
			return {
				step = step,
				textId = "TutorialStep3CarryToTable",
				targetKind = "Table",
			}
		elseif input.hasStunnedBody then
			return {
				step = step,
				textId = "TutorialStep2PickUp",
				targetKind = "NearestStunnedBody",
			}
		end
		return MakeStunNpcObjective(step, input)
	end
	return nil
end

return ManualTutorialRules
