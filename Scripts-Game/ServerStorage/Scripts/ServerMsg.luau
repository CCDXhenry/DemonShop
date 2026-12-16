-- 服务端消息封装：统一玩家初始化通知
--!strict
local serverStorage: ServerStorage = game:GetService("ServerStorage")
local ServerMsg = {}

local bindableEventsFolder: Folder = serverStorage:FindFirstChild("BindableEvents") :: Folder
local playerInfoInitEvent: BindableEvent = bindableEventsFolder:FindFirstChild("PlayerInfoInit") :: BindableEvent
local playerPermanentDataChangedEvent: BindableEvent = (bindableEventsFolder:FindFirstChild("PlayerPermanentDataChanged") or Instance.new("BindableEvent")) :: BindableEvent
local playerDiamondDataChangedEvent: BindableEvent = (bindableEventsFolder:FindFirstChild("PlayerDiamondDataChanged") or Instance.new("BindableEvent")) :: BindableEvent

--玩家信息初始化
function ServerMsg.FirePlayerInfoInit(player: Player): ()
	playerInfoInitEvent:Fire(player)
end

function ServerMsg.ConnectPlayerInfoInit(callback: (player: Player) -> ()): RBXScriptConnection
	return playerInfoInitEvent.Event:Connect(callback)
end

-- 玩家永久道具数据或穿戴设置变更事件（用于大厅与局内实时生效）
function ServerMsg.FirePlayerPermanentDataChanged(player: Player, changedItemId: number?): ()
	playerPermanentDataChangedEvent:Fire(player, changedItemId)
end

function ServerMsg.ConnectPlayerPermanentDataChanged(callback: (player: Player, changedItemId: number?) -> ()): RBXScriptConnection
	return playerPermanentDataChangedEvent.Event:Connect(callback)
end

-- 玩家钻石货币或永久升级等级变更事件
function ServerMsg.FirePlayerDiamondDataChanged(player: Player): ()
	playerDiamondDataChangedEvent:Fire(player)
end

function ServerMsg.ConnectPlayerDiamondDataChanged(callback: (player: Player) -> ()): RBXScriptConnection
	return playerDiamondDataChangedEvent.Event:Connect(callback)
end

return ServerMsg
