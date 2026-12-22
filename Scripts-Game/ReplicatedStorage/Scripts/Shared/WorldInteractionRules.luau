-- 世界交互纯规则：按携带物与共享工位状态生成原生提示及长按状态签名
--!strict
local Config = require(script.Parent.GameConfig)
local GameData = require(script.Parent.GameData)
local Types = require(script.Parent.GameTypes)
local GameTexts = require(script.Parent.GameTexts)
local Rules = {}
export type Action = { target: string, version: number, action: GameTexts.TextId, object: GameTexts.TextId, signature: string, instant: boolean }
export type Potions = { stored: number, equipped: boolean }
export type CarryOverflow = { unpainted: number, painted: number }
type CarryLoad = { unfinished: boolean, painted: boolean, body: boolean, other: boolean }
local function ReadCarry(held: Types.ItemView?, stack: { Types.ItemView }?, overflow: CarryOverflow?): CarryLoad
	local list: { Types.ItemView } = {}
	if stack then
		for _, item in stack do
			table.insert(list, item)
		end
	elseif held then
		table.insert(list, held)
	end
	local load: CarryLoad = { unfinished = false, painted = false, body = false, other = false }
	for _, item in list do
		if item.kind == "Body" then
			load.body = true
			if item.stage == "Painted" then
				load.painted = true
			else
				load.unfinished = true
			end
		else
			load.other = true
		end
	end
	if overflow then
		if overflow.unpainted > 0 then
			load.body = true
			load.unfinished = true
		end
		if overflow.painted > 0 then
			load.body = true
			load.painted = true
		end
	end
	if stack and held and held.kind ~= "Body" then
		load.other = true
	end
	return load
end
function Rules.IsPickupLocation(item: Types.ItemView): boolean
	if item.stage == "Mutating" then
		return false
	end
	return item.location == "Ground"
		or (item.location == "Street" and item.hits >= Config.Npc.Street.StunHits)
		or (item.kind == "Body" and item.toss == nil and (item.location == "Pool" or item.location == "Chute"))
end
function Rules.Resolve(target: string, snapshot: Types.Snapshot?, items: {[string]: Types.ItemView}, held: Types.ItemView?, potions: Potions?, stack: { Types.ItemView }?, overflow: CarryOverflow?): Action?
	if not snapshot then return nil end
	local action: GameTexts.TextId? = nil
	local object: GameTexts.TextId = "PromptBody"
	local version = snapshot.stationVersions[target]
	local load = ReadCarry(held, stack, overflow)
	local carrying = load.body or load.other or held ~= nil
	if target == "Pool" then
		object = "PromptPool"
		if load.unfinished then action = "StoreBody" end
	elseif target == "Table" then
		object = "PromptTable"
		if not snapshot.painter then
			if snapshot.tableId then
				local item = items[snapshot.tableId]
				if item then
					if item.stage ~= "Painted" then action = "ContinuePainting"
					elseif not carrying then action = "CollectRuneBody" end
				end
			elseif load.unfinished then action = "PlaceBody"
			elseif not carrying and snapshot.pool > 0 then action = "FetchAndPaint" end
		end
	elseif target == "Altar" then
		object = "PromptAltar"
		if load.painted then action = "InsertRuneBody" end
	elseif target == "Shelf" then
		object = "PromptShelf"
		if snapshot.shelf > 0 then action = "CollectPotion" end
	elseif target == "Sigil" then
		object = "PromptSigil"
		local customerReady = snapshot.customer == nil or snapshot.customer.phase == "Ready"
		if customerReady and potions and (potions.equipped or potions.stored > 0) then action = "PromptOffer" end
	elseif target == "Chute" then
		object = "PromptChute"
		if snapshot.unlockedFacilities and snapshot.unlockedFacilities[GameData.FacilityId.FastChute] and load.unfinished then action = "DepositBodies" end
	elseif target == "ChutePickup" then
		return nil
	elseif target == "AutoOutput" then
		object = "PromptAutoOutput"
		if not load.other and (snapshot.autoPaintedQueue or 0) > 0 then action = "TakeAutoRuneBody" end
	elseif target == "AutoShelf" then
		object = "PromptAutoShelf"
		if (snapshot.autoShelfCount or 0) > 0 then action = "CollectAutoPotion" end
	else
		local item = items[target]
		local reachable = item and not item.holder and Rules.IsPickupLocation(item)
		if reachable and item then
			if item.kind == "Body" and not load.other then
				version = item.version
				object = "PromptBody"
				action = "PromptPickUp"
			elseif item.kind ~= "Body" and not load.other then
				version = item.version
				object = "PromptPotion"
				action = "PromptPickUp"
			end
		end
	end
	if not action or not version then return nil end
	local tableItem = if target == "Table" and snapshot.tableId then items[snapshot.tableId] else nil
	local customerKey = if target == "Sigil" and snapshot.customer then snapshot.customer.phase .. ":" .. tostring(snapshot.customer.serial) else ""
	local signature = table.concat({
		target,
		tostring(version),
		action,
		if held then held.id else "",
		tostring(if held then held.version else 0),
		tostring(if tableItem then tableItem.version else 0),
		tostring(if target == "Table" then snapshot.stationVersions.Pool else 0),
		if potions and (potions.equipped or potions.stored > 0) then "1" else "0",
		customerKey,
		if load.unfinished then "1" else "0",
		if load.painted then "1" else "0",
	}, ":")
	return {target=target, version=version, action=action, object=object, signature=signature, instant=action == "PromptPickUp" and object == "PromptBody"}
end
return Rules
