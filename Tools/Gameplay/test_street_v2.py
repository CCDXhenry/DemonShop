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
    Reaction={ImmediatePanicDistance=8,ObserveRadius=24,WitnessRadius=14},Speech={IncidentMaxSpeakers=2},
    Social={ChatChance=1,ChatSearchRadius=9,ChatPairCooldown=14,WaveGreetChance=0}}}
local Players={GetPlayers=function() return {} end}
local game={GetService=function() return Players end}
local workspace={GetAttribute=function() return 'Day' end}
local Scene={StreetRoute=function(_,target) return target end}
local Life={}
""" + life[life.index('function Life.Set'):life.rindex('return Life')].replace(
    'local Rules = require(Shared.StreetRules)', '') + """
Life.Visible=function() return true end
local StreetCrowd={}
""" + crowd[crowd.index('StreetCrowd.__index'):crowd.rindex('return StreetCrowd')] + """
local rng={NextNumber=function(_,lo,hi) return lo or 0 end}
local sim=setmetatable({met={},seen={},nextSocial=0,random=rng,itemPoi={},poiOccupant={},poiCooldownUntil={}},StreetCrowd)
local function body(id,x)
    local model={Parent=true,PrimaryPart={Position=Vector3.new(x,3,0),CFrame=CFrame.lookAlong(Vector3.zero,-Vector3.xAxis)}}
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
sim:NotifyIncident(Vector3.zero,"victim",actors,10,rng,true)
assert(actors.near.panicUntil and not actors.near.witnessId)
assert(actors.mid.witnessId=="victim" and actors.mid.panicUntil)
assert(actors.far.witnessId=="victim" and not actors.far.panicUntil)
assert(not actors.blocked.panicUntil)
sim:NotifyIncident(Vector3.zero,"victim",actors,10.1,rng,false)
assert(not actors.mid.witnessId and actors.mid.speechSeq==1)
actors.victim.location="Carry"
sim:Schedule(actors,10.5)
assert(not sim.seen.victim)

print("PASS production pairing, cancellation, competing seats, cooldown, witness and cleanup")
"""
test = out / 'scheduler.luau'
test.write_text(harness,encoding='utf8')
subprocess.run(['lune','run',str(test)],cwd=root,check=True)
