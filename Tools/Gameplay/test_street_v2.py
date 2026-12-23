"""Run the production street decisions using Lune without a Studio session."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[2]
out = root / '.cache/street-v2'
out.mkdir(parents=True, exist_ok=True)
test = out / 'street.luau'
test.write_text("""
local R = require('../../Scripts-Game/ReplicatedStorage/Scripts/Shared/StreetRules')
for _,row in {{30,22,'Hurt'},{30,14,'Hurt'},{30,6,'Limping'},{30,0,'Down'},
    {50,50,'Healthy'},{50,22,'Limping'},{50,23,'Hurt'},{120,54,'Limping'},
    {120,55,'Hurt'},{120,-100,'Down'}} do
    assert(R.Injury(row[2],row[1],0.45)==row[3])
end
for _,action in {'Sit','Lean','Inspect','Chat'} do
    assert(R.Surprised(action,1) and not R.Surprised(action,0))
end
assert(not R.Surprised(nil,10))
assert(R.Owns("A","A",2,2) and not R.Owns("B","A",2,2) and not R.Owns("A","A",1,2))
assert(R.Night("Night") and R.Night("DawnBlocked") and not R.Night("Day"))
local function incident(d,down,visible,count) return R.Incident(d,16,8,24,down,visible,count) end
assert(incident(6,true,true,2)=="Panic" and incident(12,true,true,1)=="Witness")
assert(incident(12,false,true,1)=="Panic" and incident(12,true,false,1)=="Panic")
assert(incident(12,true,true,0)=="Panic" and incident(22,true,true,2)=="Observe")
assert(incident(22,true,false,2)=="None")
local seen={}
assert(R.Mark(seen,"A",1) and not R.Mark(seen,"A",1) and R.Mark(seen,"B",1) and R.Mark(seen,"A",2))
assert(R.Reciprocal("A","A") and not R.Reciprocal("A","C"))
assert(R.Available("Strolling",false,nil,nil,nil,1))
for _,values in {{2,0,0},{0,2,0},{0,0,2}} do assert(not R.Available("Strolling",false,values[1],values[2],values[3],1)) end
assert(R.PairWalk(true,false,8,false,true))
assert(not R.PairWalk(false,false,4,false,true) and not R.PairWalk(true,true,4,false,true))
assert(not R.PairWalk(true,false,9,false,true) and not R.PairWalk(true,false,4,true,true) and not R.PairWalk(true,false,4,false,false))
assert(not R.Fresh(nil,3,10,10,1.4) and not R.Fresh(3,3,10,10,1.4))
assert(R.Fresh(3,4,10,10.5,1.4) and not R.Fresh(3,4,10,12,1.4))

-- S0: 3D bubble rect, overlap & projection scaling
local rA = R.BubbleRect(500, 300, 120, 30)
assert(rA.left == 440 and rA.right == 560 and rA.top == 270 and rA.bottom == 300)
local rB = R.BubbleRect(590, 300, 80, 20)
assert(R.RectsOverlap(rA, rB, 0))
local rC = R.BubbleRect(622, 300, 100, 20)
assert(not R.RectsOverlap(rA, rC, 0) and not R.RectsOverlap(rA, rC, 4))
local rD = R.BubbleRect(612, 300, 100, 20)
assert(not R.RectsOverlap(rA, rD, 0) and R.RectsOverlap(rA, rD, 4))
local rTall = R.BubbleRect(500, 260, 60, 80)
assert(not R.RectsOverlap(rA, rTall, 4))
local rTallOverlap = R.BubbleRect(500, 275, 60, 80)
assert(R.RectsOverlap(rA, rTallOverlap, 0))

local w10, h10 = R.EstimateBubblePixels(4.8, 1.1, 10, 70, 1080)
local w20, h20 = R.EstimateBubblePixels(4.8, 1.1, 20, 70, 1080)
assert(w10 > 0 and math.abs(w20 * 2 - w10) < 1e-4 and math.abs(h20 * 2 - h10) < 1e-4)
local wFov50, _ = R.EstimateBubblePixels(4.8, 1.1, 10, 50, 1080)
assert(wFov50 > w10)
local wPhone, hPhone = R.EstimateBubblePixels(4.8, 1.1, 10, 70, 390)
assert(math.abs(wPhone / w10 - 390 / 1080) < 1e-4 and math.abs(hPhone / h10 - 390 / 1080) < 1e-4)
local wZero, hZero = R.EstimateBubblePixels(4.8, 1.1, 0, 70, 1080)
assert(wZero == 0 and hZero == 0)

-- S1: gaits (no phone/props), expressiveness weights, trip purposes, abandon & overtake
local gaits = {
	'WalkSleepy', 'WalkHandsBack', 'WalkPocket', 'WalkCurious',
	'WalkShy', 'Walk', 'WalkSocial', 'WalkConfident', 'WalkBrisk',
}
for _, key in gaits do
	local spec = R.GetGaitSpec(key)
	assert(spec.minSpeed >= 2.8 and spec.maxSpeed <= 6.5 and spec.minSpeed < spec.maxSpeed)
	assert(math.abs(R.GaitSpeed(key, 0) - spec.minSpeed) < 1e-4)
	assert(math.abs(R.GaitSpeed(key, 1) - spec.maxSpeed) < 1e-4)
	assert(R.GaitSpeed(key, 0.5) >= spec.minSpeed and R.GaitSpeed(key, 0.5) <= spec.maxSpeed)
end
assert(R.PickExpressiveness(0.0) == 'Natural' and R.PickExpressiveness(0.49) == 'Natural')
assert(R.PickExpressiveness(0.50) == 'Expressive' and R.PickExpressiveness(0.84) == 'Expressive')
assert(R.PickExpressiveness(0.85) == 'Exaggerated' and R.PickExpressiveness(0.99) == 'Exaggerated')
assert(R.PickExpressiveness(0.2, 0, 100, 0) == 'Expressive')
assert(R.PickExpressiveness(0.6, 80, 10, 10) == 'Natural')
assert(R.PickExpressiveness(0.95, 80, 10, 10) == 'Exaggerated')
assert(R.PickExpressiveness(0.49, 0, 0, 0) == 'Natural' and R.PickExpressiveness(0.85, 0, 0, 0) == 'Exaggerated')
assert(R.PickTripPurpose(0.1) == 'PassBy' and R.PickTripPurpose(0.35) == 'Commute')
assert(R.PickTripPurpose(0.5) == 'Shop' and R.PickTripPurpose(0.65) == 'BuyFood')
assert(R.PickTripPurpose(0.75) == 'BuyDrink' and R.PickTripPurpose(0.88) == 'Leisure')
assert(R.PickTripPurpose(0.99) == 'Social')
for temper = 1, 6 do
	local g = R.PickGaitForTemper(temper, 0.2, 'PassBy')
	assert(R.GetGaitSpec(g) ~= nil and g ~= 'WalkPhone')
end
assert(R.PickGaitForTemper(5, 0.1, 'Commute') == 'WalkBrisk')
assert(not R.ShouldAbandonTrip(10, 50, 0, 3))
assert(R.ShouldAbandonTrip(50, 50, 0, 3))
assert(R.ShouldAbandonTrip(10, 50, 3, 3))
assert(R.EvaluateOvertake(0, 1, 0.5, 4.0, 5.8, 3.0, 6.5, 0.8) ~= 0)
assert(R.EvaluateOvertake(0, 1, 0.5, 4.0, 4.0, 3.8, 6.5, 0.8) == 0)
assert(R.EvaluateOvertake(0, 1, 0.5, -3.0, 5.8, 3.0, 6.5, 0.8) == 0)

-- S3: trusted attack attribution, short-term memory (no stacking), personal space & propless micro-event defs
assert(R.ResolveTrustedAttacker('Melee', 101) == 101)
assert(R.ResolveTrustedAttacker('Heavy', 102) == 102)
assert(R.ResolveTrustedAttacker('Gun', 103) == 103)
assert(R.ResolveTrustedAttacker('Automation', 101) == nil)
assert(R.ResolveTrustedAttacker('Automation', nil) == nil)
assert(R.ResolveTrustedAttacker(nil, 101) == nil)
assert(R.ResolveTrustedAttacker('', 101) == nil)
assert(R.ResolveTrustedAttacker('Melee', 0) == nil)
assert(R.ResolveTrustedAttacker('Melee', -5) == nil)
assert(R.ResolveTrustedAttacker('Melee', nil) == nil)

local mem = {}
local e1 = R.RecordPlayerMemory(mem, 11, 'DirectHit', 100, 16)
assert(e1.kind == 'DirectHit' and e1.rank == 5 and e1.expiresAt == 116)
-- Hit again 1s later with 20s duration: later deadline wins (121), NOT stacked (136)!
local e2 = R.RecordPlayerMemory(mem, 11, 'DirectHit', 101, 20)
assert(e2.expiresAt == 121 and e2.kind == 'DirectHit')
-- Lower rank stimulus must not downgrade kind or shorten deadline.
local e3 = R.RecordPlayerMemory(mem, 11, 'Block', 102, 4, 1.5)
assert(e3.expiresAt == 121 and e3.kind == 'DirectHit' and e3.rank == 5)
-- Player 22 memory is isolated from player 11.
local e4 = R.RecordPlayerMemory(mem, 22, 'Block', 102, 4, 1.5)
assert(e4.blockCount == 1 and R.BlockReaction(e4.blockCount or 0) == 'Yield')
local e5 = R.RecordPlayerMemory(mem, 22, 'Block', 102.5, 4, 1.5)
assert(e5.blockCount == 1) -- cooldown prevents per-frame increment
local e6 = R.RecordPlayerMemory(mem, 22, 'Block', 104.0, 4, 1.5)
assert(e6.blockCount == 2 and R.BlockReaction(e6.blockCount or 0) == 'Shrug')
local e7 = R.RecordPlayerMemory(mem, 22, 'Block', 106.0, 4, 1.5)
assert(e7.blockCount == 3 and R.BlockReaction(e7.blockCount or 0) == 'Reroute')
-- SelectActiveMemory picks highest rank visible player.
local uidPick, memPick = R.SelectActiveMemory(mem, 107, { [11] = true, [22] = true })
assert(uidPick == 11 and memPick and memPick.kind == 'DirectHit')
local uidPickOnly22, memPickOnly22 = R.SelectActiveMemory(mem, 107, { [22] = true })
assert(uidPickOnly22 == 22 and memPickOnly22 and memPickOnly22.kind == 'Block')
R.ClearPlayerMemory(mem, 11)
assert(mem[11] == nil and mem[22] ~= nil)
R.PrunePlayerMemory(mem, 111)
assert(mem[22] == nil)

assert(R.MemoryPosture('DirectHit') == 'Shy' and R.MemoryPosture('WitnessHit') == 'Shy')
assert(R.MemoryPosture('WeaponNear') == 'Wary' and R.MemoryPosture('CarryNear') == 'Wary')
assert(R.MemoryPosture('Block') == 'Yield' and R.MemoryPosture(nil) == 'None')
-- Right-handed Y-up: forward=(0,1) => right=(-1,0), so delta=(+1,3) is left; yield +1 moves along right (-X) away.
assert(R.EvaluateYieldSide(0, 1, 1, 3) == 1 and R.EvaluateYieldSide(0, 1, -1, 3) == -1)

local defs = R.GetMicroEventDefs()
local expectedDefs = {
	'HighFive', 'Handshake', 'GiveDirections', 'Apologize', 'SharedObserve', 'BenchChat', 'WaitCompanion',
	'NearBumpApology', 'VendingTap', 'BenchDozeWake', 'SharedWitnessCarry',
}
for _, k in expectedDefs do
	local d = defs[k]
	assert(d ~= nil, 'Missing def: ' .. k)
	assert(d.participants >= 1 and d.participants <= 2)
	assert(d.minDuration >= 2.0 and d.maxDuration <= 6.0 and d.minDuration <= d.maxDuration)
end
assert(R.ClampEventDuration(0.5) == 2.0 and R.ClampEventDuration(9.0) == 6.0 and R.ClampEventDuration(4.2) == 4.2)
assert(R.IsSameSeatGroup('Bench1/L', 'Bench1/R'))
assert(not R.IsSameSeatGroup('Bench1/L', 'Bench1/L'))
assert(not R.IsSameSeatGroup('Bench1/L', 'Bench2/R'))
assert(not R.IsSameSeatGroup('Vending1', 'Vending2'))
local okB, usedB, limB = R.ComputeBudgetUsage(9, 1, 2)
assert(okB and usedB == 3 and limB == 3)
local okB2 = R.ComputeBudgetUsage(9, 2, 2)
assert(not okB2)
assert(R.CanStartMicroEvent(0, 1, 10, 10, 10, true, false, false, 10))
assert(not R.CanStartMicroEvent(1, 1, 10, 10, 10, true, false, false, 10))
assert(not R.CanStartMicroEvent(0, 1, 12, 10, 10, true, false, false, 10))
assert(not R.CanStartMicroEvent(0, 1, 10, 12, 10, true, false, false, 10))
assert(not R.CanStartMicroEvent(0, 1, 10, 10, 12, true, false, false, 10))
assert(not R.CanStartMicroEvent(0, 1, 10, 10, 10, false, false, false, 10))
assert(not R.CanStartMicroEvent(0, 1, 10, 10, 10, true, true, false, 10))
assert(R.CanStartMicroEvent(0, 1, 10, 10, 10, true, true, true, 10))
assert(R.TokenMatches(5, 2, 5, 2) and not R.TokenMatches(6, 2, 5, 2) and not R.TokenMatches(5, 3, 5, 2))

print('PASS street decisions')
""", encoding='utf8')
subprocess.run(['lune','run',str(test)],cwd=root,check=True)

bubble_src = (root / 'Scripts-Game/ReplicatedStorage/Scripts/Client/NpcSpeechBubble.luau').read_text(encoding='utf8')
assert 'TextFitting' not in bubble_src and 'FitTextLabel' not in bubble_src, 'NpcSpeechBubble must not call TextFitting'

# Exercise the actual scheduler and cleanup functions with deterministic engine doubles.
server = root / 'Scripts-Game/ServerStorage/Scripts'
life = (server / 'StreetLife.luau').read_text(encoding='utf8')
crowd = (server / 'StreetCrowd.luau').read_text(encoding='utf8')
harness = """
local roblox=require('@lune/roblox')
local Vector3,CFrame=roblox.Vector3,roblox.CFrame
local Rules=require('../../Scripts-Game/ReplicatedStorage/Scripts/Shared/StreetRules')
local Config={Assets={Animations={R15={}}},Npc={
    Street={StunHits=3},Rvo={Radius=1.8,PanicRadius=16,PanicDurationMin=2,PanicDurationMax=3,PoiCooldownSeconds=5,TargetCandidateCount=6,TargetMinSpacing=7,StrollMinDistance=12},
    Trip={Enabled=true,MaxDurationSeconds=55,MaxRetries=3,OvertakeCheckDistance=6.5,OvertakeSpeedDelta=0.8,OvertakeLateralOffset=2.4,YieldSideHoldSeconds=2.2},
    Memory={Enabled=true,BlockMinSeconds=3,BlockMaxSeconds=5,WeaponNearMinSeconds=3,WeaponNearMaxSeconds=6,CarryNearMinSeconds=5,CarryNearMaxSeconds=8,
        WitnessHitMinSeconds=10,WitnessHitMaxSeconds=15,DirectHitMinSeconds=15,DirectHitMaxSeconds=25,PersonalSpaceRadius=4.2,BlockDistance=3.6,
        BlockCooldownSeconds=1.6,WeaponNoticeRadius=11,CarryNoticeRadius=14,RecognizeRadius=14,RecognizeSayCooldownSeconds=8,YieldOffset=2,YieldCooldownSeconds=4},
    MicroEvents={Enabled=true,MaxActiveEvents=1,MaxParticipants=2,MinDurationSeconds=2,MaxDurationSeconds=6,
        GlobalCooldownMin=15,GlobalCooldownMax=30,PersonalCooldownMin=30,PersonalCooldownMax=60,KindCooldownMin=60,KindCooldownMax=120,
        SearchRadius=9,HandoffTimeoutSeconds=6,ArriveRadius=0.85,RetryBackoffSeconds=4},
    Reaction={ImmediatePanicDistance=8,ObserveRadius=24,WitnessRadius=14},Speech={IncidentMaxSpeakers=2,AmbientCooldownMin=15,AmbientCooldownMax=25},
    Behavior={LookPlayerMaxDistance=12},
    Social={ChatChance=1,ChatSearchRadius=9,ChatPairCooldown=14,WaveGreetChance=0}}}
local activePlayers={}
local Players={GetPlayers=function() return activePlayers end}
local game={GetService=function() return Players end}
local phaseNow='Day'
local workspace={GetAttribute=function() return phaseNow end}
local Scene={StreetRoute=function(_,target) return target end}
local Life={}
""" + life[life.index('function Life.Set'):life.rindex('return Life')].replace(
    'local Rules = require(Shared.StreetRules)', '') + """
local visibleOverride=true
Life.Visible=function() return visibleOverride end
local StreetCrowd={}
""" + crowd[crowd.index('StreetCrowd.__index'):crowd.rindex('return StreetCrowd')] + """
local rng={NextNumber=function(_,lo,hi) return lo or 0 end}
local function makeSim()
    return setmetatable({met={},seen={},nextSocial=0,eventSeq=0,activeEvent=nil,globalEventCooldownUntil=0,kindCooldownUntil={},random=rng,itemPoi={},poiOccupant={},poiCooldownUntil={}},StreetCrowd)
end
local sim=makeSim()
local function body(id,x,lookDir)
    local model={Parent=true,PrimaryPart={Position=Vector3.new(x,3,0),CFrame=CFrame.lookAlong(Vector3.zero,lookDir or -Vector3.xAxis),IsDescendantOf=function() return false end}}
    function model:GetAttribute(k) return self[k] end
    function model:SetAttribute(k,v) self[k]=v end
    return {model=model,location='Street',kind='Body',streetPhase='Strolling',id=id,hits=0,motionState='Walking'}
end
local pool={}
for i=1,6 do pool[i]=body(i,if i==1 then 0 elseif i==2 then 6 else 100*i) end
assert(Life.Room(pool,2) and not Life.Room(pool,3))
sim:Schedule(pool,1)
assert(pool[1].pair==pool[2] and pool[2].pair==pool[1])
Life.Clear(pool[1])
Life.Clear(pool[1])
assert(not pool[1].pair and not pool[2].pair and not pool[2].pairPoint)
local function seat(id,x) return {id=id,position=Vector3.new(x,0,0)} end
local left,right=seat('bench/L',20),seat('bench/R',24)
assert(sim:ReservePoi(1,Vector3.zero,nil,{left},pool,2,rng,Scene.StreetRoute)==left)
assert(not sim:ReservePoi(2,Vector3.zero,nil,{left},pool,2,rng,Scene.StreetRoute))
assert(sim:ReservePoi(2,Vector3.zero,nil,{right},pool,2,rng,Scene.StreetRoute)==right)
sim:ReleasePoi(1,3,true)
assert(sim.poiOccupant[right.id]==2 and not sim.poiCooldownUntil[right.id])
assert(not sim:ReservePoi(1,Vector3.zero,nil,{left},pool,4,rng,Scene.StreetRoute))
local actors={victim=body("victim",0),near=body("near",6),mid=body("mid",12),far=body("far",22),blocked=body("blocked",9)}
actors.victim.hits=3
actors.blocked.fleeUntil=11
sim:NotifyIncident(Vector3.zero,"victim",actors,10,rng,true,nil)
assert(actors.near.panicUntil and not actors.near.witnessId)
assert(actors.mid.witnessId=="victim" and actors.mid.panicUntil)
assert(actors.far.witnessId=="victim" and not actors.far.panicUntil)
assert(not actors.blocked.panicUntil)
assert(not actors.near.playerMemory and not actors.mid.playerMemory and not actors.far.playerMemory)
sim:NotifyIncident(Vector3.zero,"victim",actors,10.1,rng,false,nil)
assert(not actors.mid.witnessId and actors.mid.speechSeq==1)
actors.victim.location="Carry"
sim:Schedule(actors,10.5)
assert(not sim.seen.victim)

-- S3 harness 1: trusted vs automation/missing attribution in NotifyIncident & LOS gating
local s3Actors={
    v=body("v",0),
    watcher=body("w",10,-Vector3.xAxis),
    away=body("a",10,Vector3.xAxis),
}
local s3Sim=makeSim()
-- Automation (nil attackerUserId): triggers panic/witness reaction but NEVER records player memory.
s3Sim:NotifyIncident(Vector3.zero,"v",s3Actors,20,rng,true,nil)
assert(s3Actors.watcher.panicUntil and not s3Actors.watcher.playerMemory)
-- Trusted player 777 hit: watcher facing victim with LOS records WitnessHit; away facing opposite does NOT.
s3Actors.watcher.panicUntil,s3Actors.watcher.witnessId=nil,nil
s3Actors.away.panicUntil,s3Actors.away.witnessId=nil,nil
s3Sim:NotifyIncident(Vector3.zero,"v",s3Actors,30,rng,false,777)
assert(s3Actors.watcher.playerMemory and s3Actors.watcher.playerMemory[777] and s3Actors.watcher.playerMemory[777].kind=="WitnessHit")
assert(not s3Actors.away.playerMemory)
-- Occluded witness does not record WitnessHit.
local s3Occ={v2=body("v2",0),occ=body("occ",12,-Vector3.xAxis)}
visibleOverride=false
s3Sim:NotifyIncident(Vector3.zero,"v2",s3Occ,40,rng,false,888)
assert(not s3Occ.occ.playerMemory)
visibleOverride=true

-- S3 harness 2: memory triggers visual reaction ONLY (no fleeUntil/panicUntil/speed boost) and cleans on player leave
local memNpc=body("m",0,Vector3.xAxis)
local p777={UserId=777,Character={PrimaryPart={Position=Vector3.new(8,3,0)}}}
local p999={UserId=999,Character={PrimaryPart={Position=Vector3.new(9,3,0)}}}
activePlayers={p777,p999}
Life.RememberPlayer(memNpc,777,"DirectHit",50,20)
Life.Sense(memNpc,memNpc.model.PrimaryPart,{m=memNpc},51,false,function() return false end)
assert(memNpc.model:GetAttribute("LookTargetId")=="Player:777")
assert(memNpc.model:GetAttribute("ReactionKind")=="Cautious")
assert(memNpc.model:GetAttribute("MemoryPosture")=="Shy")
assert(memNpc.fleeUntil==nil and memNpc.panicUntil==nil and memNpc.staggerEnds==nil)
assert(memNpc.speechSeq==1)
-- Player 777 leaves: memory cleared immediately, NPC no longer reacts cautiously to player 999.
Life.RemovePlayerMemory(memNpc,777)
assert(memNpc.playerMemory[777]==nil and memNpc.recognizedUserId==nil)
memNpc.nextSense=0
activePlayers={p999}
Life.Sense(memNpc,memNpc.model.PrimaryPart,{m=memNpc},52,false,function() return false end)
assert(memNpc.model:GetAttribute("ReactionKind")=="None" and memNpc.model:GetAttribute("MemoryPosture")=="None")
activePlayers={}

-- S3 harness 3: shared 1/3 budget, single active event cap, reservation abort restores cooldowns & stale token guard
local evSim=makeSim()
local ep={}
for i=1,6 do ep["n"..i]=body("n"..i,if i==1 then 0 elseif i==2 then 5 elseif i==3 then 20 elseif i==4 then 25 else 200*i) end
local ev1=evSim:ReserveMicroEvent("HighFive",{ep.n1,ep.n2},ep,10,rng,Scene.StreetRoute)
assert(ev1 and ev1.phase=="Reserved" and evSim.activeEvent==ev1)
local oldEventId,oldGen=ev1.id,ev1.gens.n1
assert(not Life.Room(ep,1)) -- 2 of 6 active already reserved (1/3 budget full)
-- Cannot start a second concurrent event.
assert(not evSim:ReserveMicroEvent("Handshake",{ep.n3,ep.n4},ep,10,rng,Scene.StreetRoute))
-- Abort during Reserved phase restores cooldowns and releases partner completely.
assert(evSim:ReleaseMicroEvent(ep.n1,ep,oldEventId,oldGen,11,false))
assert(evSim.activeEvent==nil and not ep.n1.pair and not ep.n2.pair and not ep.n1.microEventId and not ep.n2.microEventId)
assert(evSim.globalEventCooldownUntil==0 and evSim.kindCooldownUntil.HighFive==nil and not ep.n1.microEventCooldownUntil)
-- Reserve a newer event; stale callback with oldEventId/oldGen MUST NOT release it!
local ev2=evSim:ReserveMicroEvent("Handshake",{ep.n1,ep.n2},ep,12,rng,Scene.StreetRoute)
assert(ev2 and ev2.id~=oldEventId)
assert(not evSim:ReleaseMicroEvent(ep.n1,ep,oldEventId,oldGen,13,false))
assert(evSim.activeEvent==ev2 and ep.n1.microEventId==ev2.id and ep.n2.pair==ep.n1)
-- Move both to handoff points, transition Reserved -> Handoff -> Active, then interrupt mid-Active.
ep.n1.model.PrimaryPart.Position=ep.n1.pairPoint
ep.n2.model.PrimaryPart.Position=ep.n2.pairPoint
evSim:StepMicroEvents(ep,13)
assert(ev2.phase=="Active" and ep.n1.microEventPhase=="Active" and ev2.endsAt>=15 and ev2.endsAt<=19)
-- Interrupt during Active releases slot & partner and applies finite cooldowns.
assert(evSim:ReleaseMicroEvent(ep.n2,ep,ev2.id,ev2.gens.n2,14,true))
assert(evSim.activeEvent==nil and not ep.n1.pair and not ep.n2.pair)
assert(evSim.globalEventCooldownUntil>=29 and evSim.globalEventCooldownUntil<=44)
assert(evSim.kindCooldownUntil.Handshake>=74 and evSim.kindCooldownUntil.Handshake<=134)
assert(ep.n1.microEventCooldownUntil>=44 and ep.n1.microEventCooldownUntil<=74)

-- S3 harness 4: Ending phase auto-release and stale guard
local endSim=makeSim()
local endEv=endSim:ReserveMicroEvent("GiveDirections",{ep.n1,ep.n2},ep,200,rng,Scene.StreetRoute)
assert(endEv)
ep.n1.model.PrimaryPart.Position=ep.n1.pairPoint
ep.n2.model.PrimaryPart.Position=ep.n2.pairPoint
endSim:StepMicroEvents(ep,201)
assert(endEv.phase=="Active")
endSim:StepMicroEvents(ep,endEv.endsAt+0.1)
assert(endSim.activeEvent==nil and not ep.n1.microEventId and not ep.n2.microEventId and not ep.n1.pair and not ep.n2.pair)

-- S3 harness 5: BenchChat adjacent seats keep independent ownership (exiting/clearing one never releases other seat!)
local bSim=makeSim()
local bPool={}
for i=1,6 do bPool["b"..i]=body("b"..i,100*i) end
local sA=seat("bench1/L",20)
local sB=seat("bench1/R",24)
assert(bSim:ReservePoi("b1",Vector3.zero,nil,{sA},bPool,10,rng,Scene.StreetRoute)==sA)
assert(bSim:ReservePoi("b2",Vector3.zero,nil,{sB},bPool,10,rng,Scene.StreetRoute)==sB)
for _,k in {"b1","b2"} do
    local actor=bPool[k]
    actor.poiId=if k=="b1" then sA.id else sB.id
    actor.poiKind="Sit"
    actor.generation=1
    actor.poiGeneration=1
    actor.alignFrom=CFrame.new()
    actor.poiAlign=CFrame.new()
    actor.motionState="LookAround"
    actor.behavior="Sit"
    actor.variant="SitBench"
end
local benchEv=bSim:ReserveMicroEvent("BenchChat",{bPool.b1,bPool.b2},bPool,12,rng)
assert(benchEv and benchEv.phase=="Active" and benchEv.seatPreserving)
assert(bPool.b1.poiGeneration==bPool.b1.generation and bPool.b2.poiGeneration==bPool.b2.generation)
-- b1 gets interrupted/leaves chat via Life.Clear; b2 MUST KEEP its seat ownership, alignFrom, and SitBench!
Life.Clear(bPool.b1)
bSim:ReleasePoi("b1",13,false)
assert(bSim.poiOccupant["bench1/L"]==nil)
assert(bSim.poiOccupant["bench1/R"]=="b2")
assert(bPool.b2.poiId=="bench1/R" and bPool.b2.alignFrom~=nil and bPool.b2.behavior=="Sit" and bPool.b2.variant=="SitBench")
assert(Rules.Owns(bSim.poiOccupant[bPool.b2.poiId],bPool.b2.id,bPool.b2.poiGeneration,bPool.b2.generation))
-- Release stale bench event slot safely without touching b2's seat.
assert(bSim:ReleaseMicroEvent(bPool.b1,bPool,benchEv.id,benchEv.gens.b1,13,true))
assert(bSim.activeEvent==nil and bSim.poiOccupant["bench1/R"]=="b2" and bPool.b2.alignFrom~=nil)

-- S3 harness 6: VendingTap & BenchDozeWake preserve POI ownership when completed
local pSim=makeSim()
local vPool={}
for i=1,6 do vPool["v"..i]=body("v"..i,100*i) end
local vend=seat("Vending1",10)
assert(pSim:ReservePoi("v1",Vector3.zero,nil,{vend},vPool,10,rng,Scene.StreetRoute)==vend)
vPool.v1.poiId="Vending1"
vPool.v1.poiKind="InteractProp"
vPool.v1.generation=1
vPool.v1.poiGeneration=1
vPool.v1.motionState="LookAround"
local vEv=pSim:ReserveMicroEvent("VendingTap",{vPool.v1},vPool,12,rng)
assert(vEv and vEv.phase=="Active" and vEv.seatPreserving)
pSim:StepMicroEvents(vPool,vEv.stepAt+0.1)
assert(vPool.v1.variant=="VendingTap")
pSim:StepMicroEvents(vPool,vEv.endsAt+0.1)
assert(pSim.activeEvent==nil and pSim.poiOccupant["Vending1"]=="v1" and vPool.v1.variant=="InteractVending")

print("PASS production pairing, cancellation, competing seats, cooldown, witness and cleanup")
print("PASS S3 memory attribution, non-stacking, visual-only reactions, shared budget, seat preservation and stale guards")
"""
test = out / 'scheduler.luau'
test.write_text(harness,encoding='utf8')
subprocess.run(['lune','run',str(test)],cwd=root,check=True)
