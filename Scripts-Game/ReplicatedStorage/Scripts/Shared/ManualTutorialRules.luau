-- 白膜手动全流程新手引导纯规则：定义画符优先状态机、自身白膜前置条件与击晕拾取必做补做解析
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
	| "OpenPersonalShop"
	| "PurchasePersonalUpgrade"
export type TargetKind = "NearestStreetNpc" | "NearestStunnedBody" | "Pool" | "Table" | "Altar" | "Shelf" | "Sigil" | "PersonalShop"

export type ProgressFlags = {
	hasStunnedNpc: boolean,
	hasPickedUpNonPoolBody: boolean,
	hasPurchasedPersonalUpgrade: boolean,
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
	canAffordWeaponUpgrade: boolean,
	needsEquipWeapon: boolean,
}

export type Objective = {
	step: StepId,
	textId: GameTexts.TextId,
	targetKind: TargetKind,
}

ManualTutorialRules.Step = {
	Completed = 0,
	GoToTable = 1,
	FinishPaint = 2,
	CollectPotion = 3,
	SubmitPotion = 4,
	FinalStunNpc = 5,
	FinalPickUpBody = 6,
	OpenPersonalShop = 7,
}

local MAIN_ACTION_NEXT_STEP: { [ActionName]: StepId } = {
	BeginPaint = ManualTutorialRules.Step.FinishPaint,
	FinishPaint = ManualTutorialRules.Step.CollectPotion,
	CollectPotion = ManualTutorialRules.Step.SubmitPotion,
}

function ManualTutorialRules.CreateInitialFlags(): ProgressFlags
	return {
		hasStunnedNpc = false,
		hasPickedUpNonPoolBody = false,
		hasPurchasedPersonalUpgrade = false,
	}
end

local function ResolvePostCoreStep(flags: ProgressFlags): StepId
	local Step = ManualTutorialRules.Step
	if flags.hasPurchasedPersonalUpgrade then
		return Step.Completed
	end
	return Step.OpenPersonalShop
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
		hasPurchasedPersonalUpgrade = if flags then flags.hasPurchasedPersonalUpgrade else false,
	}
	if action == "StunNpc" then
		nextFlags.hasStunnedNpc = true
	elseif action == "PickUpNonPoolBody" then
		nextFlags.hasPickedUpNonPoolBody = true
	elseif action == "PurchasePersonalUpgrade" then
		nextFlags.hasPurchasedPersonalUpgrade = true
	end
	if currentStep <= Step.Completed then
		return Step.Completed, nextFlags
	end
	if currentStep == Step.OpenPersonalShop then
		if nextFlags.hasPurchasedPersonalUpgrade or action == "OpenPersonalShop" then
			return Step.Completed, nextFlags
		end
		return Step.OpenPersonalShop, nextFlags
	end
	if currentStep == Step.FinalStunNpc then
		if action == "StunNpc" then
			return Step.FinalPickUpBody, nextFlags
		end
		return Step.FinalStunNpc, nextFlags
	end
	if currentStep == Step.FinalPickUpBody then
		if action == "PickUpNonPoolBody" then
			return ResolvePostCoreStep(nextFlags), nextFlags
		end
		return Step.FinalPickUpBody, nextFlags
	end
	if action == "SubmitPotion" then
		if nextFlags.hasStunnedNpc and nextFlags.hasPickedUpNonPoolBody then
			return ResolvePostCoreStep(nextFlags), nextFlags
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
	if step <= Step.Completed or step > Step.OpenPersonalShop then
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
	elseif step == Step.OpenPersonalShop then
		if input.canAffordWeaponUpgrade then
			return {
				step = step,
				textId = "TutorialStep7OpenPersonalShop",
				targetKind = "PersonalShop",
			}
		end
		-- 钱不够升级武器时，继续循环引导赚钱流程直至攒够或已完成升级
		if input.playerPotionCount > 0 then
			return {
				step = step,
				textId = "TutorialStep6SubmitPotion",
				targetKind = "Sigil",
			}
		end
		return ResolveSupplyFallback(step, input)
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
	end
	return nil
end

return ManualTutorialRules
