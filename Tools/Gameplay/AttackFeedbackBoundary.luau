-- 受击流程离线边界：时间、网络发送与服务端物理命中由测试控制
local B={now=10,notices={},broadcasts={},hits=0,raycastResult=nil}
B.workspace={
	GetServerTimeNow=function() return B.now end,
	Raycast=function(_self, _origin, _dir, _params) return B.raycastResult end,
}
B.RaycastParams={new=function() return {} end}
B.task={wait=function() end,delay=function(_,callback) B.delayed=callback end}
B.Net={
	FireNotify=function(_,notice) table.insert(B.notices,notice) end,
	Broadcast=function(notice) table.insert(B.broadcasts,notice) end,
	FireRequest=function(request) B.request = request end,
}
B.NPC={Hit=function(item, direction, damage, travel, attackerPosition)
	B.hitDirection, B.hitTravel, B.attackerPosition = direction, travel, attackerPosition
	item.maxHp = 30
	item.hp = math.max(0, (item.hp or (30 - item.hits * 10)) - (damage or 10))
	item.hits = 3 - math.ceil(item.hp / 10)
	item.version+=1; B.hits+=1
end}
B.workspace.Gravity = 196.2
B.Ground = { ThrowRotation = function() return require('@lune/roblox').CFrame.identity end }
B.Carry = {
	BeginManualToss = function(item, _, _, _, _, _, restoreTool)
		B.tossed, B.restoreTool = item, restoreTool
	end,
}
B.player={UserId=1}
B.Players={
	GetPlayers=function() return {B.player} end,
	GetPlayerByUserId=function(_,id) return B.remotePlayers and B.remotePlayers[id] end,
}
B.GuiService={MenuIsOpen=false}
B.healthHits={}
B.UIManager={HasShowingWindow=function() return B.windowOpen == true end,GetTargetGuiManager=function()
	return {ShowHit=function(_, id, version, hits) table.insert(B.healthHits, {id=id,version=version,hits=hits}) end}
end}
B.sounds={}
B.Sound={Play=function(name,position) table.insert(B.sounds,{name=name,position=position}) end}
return B
