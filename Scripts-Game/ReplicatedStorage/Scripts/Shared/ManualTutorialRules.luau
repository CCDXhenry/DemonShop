-- 白膜手动全流程新手引导纯规则：定义线性里程碑状态机与防卡死目标解析
--!strict
local GameTexts = require(script.Parent.GameTexts)

local ManualTutorialRules = {}

export type StepId = number
export type ActionName = "StunNpc" | "PickUpBody" | "BeginPaint" | "FinishPaint" | "CollectPotion" | "SubmitPotion" | "OpenPersonalShop"
export type TargetKind = "NearestStreetNpc" | "NearestStunnedBody" | "Pool" | "Table" | "Altar" | "Shelf" | "Sigil" | "PersonalShop"

export type ResolveInput = {
	hasStreetNpc: boolean,
	hasStunnedBody: boolean,
	carryingUnfinishedBody: boolean,
	tableHasUnfinishedBody: boolean,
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
	StunNpc = 1,
	PickUpBody = 2,
	GoToTable = 3,
	FinishPaint = 4,
	CollectPotion = 5,
	SubmitPotion = 6,
	OpenPersonalShop = 7,
}

local ACTION_NEXT_STEP: { [ActionName]: StepId } = {
	StunNpc = ManualTutorialRules.Step.PickUpBody,
	PickUpBody = ManualTutorialRules.Step.GoToTable,
	BeginPaint = ManualTutorialRules.Step.FinishPaint,
	FinishPaint = ManualTutorialRules.Step.CollectPotion,
	CollectPotion = ManualTutorialRules.Step.SubmitPotion,
	SubmitPotion = ManualTutorialRules.Step.OpenPersonalShop,
}

function ManualTutorialRules.AdvanceStep(currentStep: StepId, action: ActionName): StepId
	local Step = ManualTutorialRules.Step
	if currentStep <= Step.Completed then
		return Step.Completed
	end
	if action == "OpenPersonalShop" then
		if currentStep == Step.OpenPersonalShop then
			return Step.Completed
		end
		return currentStep
	end
	local targetStep = ACTION_NEXT_STEP[action]
	if targetStep and targetStep > currentStep then
		return targetStep
	end
	return currentStep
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
	elseif input.tableHasUnfinishedBody or input.carryingUnfinishedBody or input.poolCount > 0 then
		return {
			step = step,
			textId = "TutorialStep3CarryToTable",
			targetKind = "Table",
		}
	elseif input.hasStunnedBody then
		return {
			step = step,
			textId = "TutorialStep3NeedBody",
			targetKind = "NearestStunnedBody",
		}
	end
	return {
		step = step,
		textId = "TutorialStep1Stun",
		targetKind = "NearestStreetNpc",
	}
end

function ManualTutorialRules.ResolveObjective(step: StepId, input: ResolveInput): Objective?
	local Step = ManualTutorialRules.Step
	if step <= Step.Completed or step > Step.OpenPersonalShop then
		return nil
	end
	if step == Step.StunNpc then
		if input.poolCount > 0 then
			return {
				step = step,
				textId = "TutorialStepPoolPickUp",
				targetKind = "Pool",
			}
		end
		return {
			step = step,
			textId = "TutorialStep1Stun",
			targetKind = "NearestStreetNpc",
		}
	elseif step == Step.PickUpBody then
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
	elseif step == Step.GoToTable then
		if input.carryingUnfinishedBody or input.tableHasUnfinishedBody or input.poolCount > 0 then
			return {
				step = step,
				textId = "TutorialStep3CarryToTable",
				targetKind = "Table",
			}
		elseif input.hasStunnedBody then
			return {
				step = step,
				textId = "TutorialStep3NeedBody",
				targetKind = "NearestStunnedBody",
			}
		end
		return {
			step = step,
			textId = "TutorialStep1Stun",
			targetKind = "NearestStreetNpc",
		}
	elseif step == Step.FinishPaint then
		if input.tableHasUnfinishedBody then
			return {
				step = step,
				textId = "TutorialStep4FinishPaint",
				targetKind = "Table",
			}
		elseif input.carryingUnfinishedBody or input.poolCount > 0 then
			return {
				step = step,
				textId = "TutorialStep3CarryToTable",
				targetKind = "Table",
			}
		elseif input.hasStunnedBody then
			return {
				step = step,
				textId = "TutorialStep3NeedBody",
				targetKind = "NearestStunnedBody",
			}
		end
		return {
			step = step,
			textId = "TutorialStep1Stun",
			targetKind = "NearestStreetNpc",
		}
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
	else
		-- Step.OpenPersonalShop
		return {
			step = step,
			textId = "TutorialStep7OpenPersonalShop",
			targetKind = "PersonalShop",
		}
	end
end

return ManualTutorialRules
