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
export type TargetKind = "NearestStreetNpc" | "NearestStunnedBody" | "Pool" | "Table" | "Altar" | "Shelf" | "Sigil" | "PersonalShop"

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
	OpenPersonalShop = 5,
	FinalStunNpc = 6,
	FinalPickUpBody = 7,
}

local MAIN_ACTION_NEXT_STEP: { [ActionName]: StepId } = {
	BeginPaint = ManualTutorialRules.Step.FinishPaint,
	FinishPaint = ManualTutorialRules.Step.CollectPotion,
	CollectPotion = ManualTutorialRules.Step.SubmitPotion,
	SubmitPotion = ManualTutorialRules.Step.OpenPersonalShop,
}

function ManualTutorialRules.CreateInitialFlags(): ProgressFlags
	return {
		hasStunnedNpc = false,
		hasPickedUpNonPoolBody = false,
	}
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
	if currentStep == Step.OpenPersonalShop then
		if action == "OpenPersonalShop" then
			if nextFlags.hasStunnedNpc and nextFlags.hasPickedUpNonPoolBody then
				return Step.Completed, nextFlags
			end
			return Step.FinalStunNpc, nextFlags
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
			return Step.Completed, nextFlags
		end
		return Step.FinalPickUpBody, nextFlags
	end
	local targetStep = MAIN_ACTION_NEXT_STEP[action]
	if targetStep and targetStep > currentStep then
		return targetStep, nextFlags
	end
	return currentStep, nextFlags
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
	return {
		step = step,
		textId = "TutorialStep1Stun",
		targetKind = "NearestStreetNpc",
	}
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
	elseif input.tableHasOwnUnfinishedBody or input.carryingUnfinishedBody then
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
	if step <= Step.Completed or step > Step.FinalPickUpBody then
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
		return {
			step = step,
			textId = "TutorialStep7OpenPersonalShop",
			targetKind = "PersonalShop",
		}
	elseif step == Step.FinalStunNpc then
		return {
			step = step,
			textId = "TutorialStep1Stun",
			targetKind = "NearestStreetNpc",
		}
	else
		-- Step.FinalPickUpBody
		if input.hasStunnedBody then
			return {
				step = step,
				textId = "TutorialStep2PickUp",
				targetKind = "NearestStunnedBody",
			}
		end
		return {
			step = step,
			textId = "TutorialStep1Stun",
			targetKind = "NearestStreetNpc",
		}
	end
end

return ManualTutorialRules
