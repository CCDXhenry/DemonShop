"""Run the presentation lifecycle on the exported WhiteR15 with Lune service/signal boundaries."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".cache" / "white-presentation-tests"
CLIENT = ROOT / "Scripts/ReplicatedStorage/Scripts/Client"
SHARED = CLIENT.parent / "Shared"
OUT.mkdir(parents=True, exist_ok=True)


def module(name, path, start, prefix, replacements=()):
    source = (path / (name + ".luau")).read_text(encoding="utf-8")
    source = prefix + "\n" + source[source.index(start):]
    for before, after in replacements:
        assert before in source, before
        source = source.replace(before, after)
    (OUT / (name + ".luau")).write_text(source, encoding="utf-8")


roblox = "local R=require('@lune/roblox')\nlocal Vector3,CFrame,Instance,Color3=R.Vector3,R.CFrame,R.Instance,R.Color3"
module("PhysicsConfig", SHARED, "export type Joint", roblox)
module("CarryLayoutRules", SHARED, "local CarryLayoutRules =", roblox + "\nlocal PhysicsConfig=require('./PhysicsConfig')")
module("ThrowArc", SHARED, "local Config =", roblox + "\nlocal Physics=require('./PhysicsConfig')")
module("ManualThrowPresentation", CLIENT, "local Visual =", roblox + """
local Arc=require('./ThrowArc')
local workspace=require('./Boundary').world
""")
module("JointAdapter", CLIENT, "local Adapter =", "local Physics=require('./PhysicsConfig')")
module("PresentationTuning", CLIENT, "local Tuning =", "local Physics=require('./PhysicsConfig')\nlocal RunService=require('./Boundary').run")
for name,marker,dependencies in (
    ("Spring","local Spring =",()),
    ("LocalRagdoll","local Fall =",("Spring","PhysicsConfig","JointAdapter")),
    ("SoftContact","local Contact =",("Spring",)),
    ("ImpactReaction","local Impact =",("Spring",)),
    ("PoseMixer","local Mixer =",("Spring","JointAdapter")),
):
    aliases={"JointAdapter":"Adapter","PhysicsConfig":"Physics"}
    imports="\n".join(f"local {aliases.get(dep, dep)}=require('./{dep}')" for dep in dependencies)
    if name == "ImpactReaction":
        imports += "\nlocal GameConfig={Npc={Street={StunHits=3}}}"
    module(name,CLIENT,marker,roblox+"\n"+imports)
module("WhiteBodyPresentationManager", CLIENT, "local StreetPositionResponse", """
local B=require('./Boundary')
local workspace,RunService=B.world,B.run
local Adapter=require('./JointAdapter')
local Tuning=require('./PresentationTuning')
local Impact=require('./ImpactReaction')
local Mixer=require('./PoseMixer')
local Contact=require('./SoftContact')
local Fall=require('./LocalRagdoll')
local ManualThrow=require('./ManualThrowPresentation')
local CarryLayoutRules=require('./CarryLayoutRules')
local CageGeometry={Contains=function() return false end,ApplySoftBounceToModel=function() return nil end,DetectSoftImpact=function() return nil end}
local CageImpactView={Play=function() end,PlayAt=function() end}
local Sound={Play=function() end}
local Physics=require('./PhysicsConfig')
local BodyPlacementMarkers={RestoreModel=function() end,ApplyToModel=function() end,TransformBatchPart=function(c) return c end,ResolveForModel=function(_,spec) return spec.pose, spec.bodyPose end}
local Input={TouchEnabled=false}
local Players=B.Players
local R=require('@lune/roblox')
local Vector3,Vector2,CFrame,Instance=R.Vector3,R.Vector2,R.CFrame,R.Instance
local GameConfig={
	Npc={
		Street={StunHits=3},
		Face={
			TransitionSeconds=0.3,
			TremorSeconds=0.24,
			TremorOffset=0.022,
			TremorRoll=0.08,
			PaintingThresholds={Panic=1/3, Numb=2/3},
			Textures={
				Normal="rbxassetid://78350979935544",
				Panic="rbxassetid://139784704663645",
				Hit="rbxassetid://109580485818132",
				Stunned="rbxassetid://77684885960227",
				Painting="rbxassetid://131720148652101",
				PaintingPanic="rbxassetid://83467318617114",
				PaintingNumb="rbxassetid://106926481235759",
			},
		},
	},
	Combat={HitFeedback={PredictionLifetime=2}},
	Processing={Storage={KinematicCageEnabled=true}},
	Paint={Flip={FlySeconds=1.2,FlyHeight=6}},
	Assets={Animations={R15={HitStagger=""}}},
}
""", [
    ("workspace:GetServerTimeNow()", '(B.now or 0)'),
    ("model:PivotTo(arrival.from", "B.PivotTo(model, arrival.from"),
    ("local camera=workspace.CurrentCamera", 'local camera=B.camera'),
    ("source.DescendantAdded", 'B.signal(source,"added")'),
    ("source.DescendantRemoving", 'B.signal(source,"removing")'),
    ('source:GetPropertyChangedSignal("PrimaryPart")', 'B.signal(source,"root")'),
    ("torso.AssemblyMass", "1"),
    ("visual:GetPivot()", "visual.PrimaryPart.CFrame"),
    ("visual:PivotTo(", "B.PivotTo(visual, "),
    ("(torso.Position - desiredWorld.Position)", "(torso.CFrame.Position - desiredWorld.Position)"),
])
(OUT / "Boundary.luau").write_text("""
local R=require('@lune/roblox')
local B={world=R.Instance.new('Folder'),run={IsStudio=function() return true end,IsClient=function() return true end},Players={LocalPlayer=nil,GetPlayers=function() return {} end,GetPlayerByUserId=function() return nil end}}
function B.PivotTo(model, frame)
    local origin=model.PrimaryPart.CFrame
    for _,part in model:GetChildren() do
        if part:IsA("BasePart") then
            local cf=frame*origin:ToObjectSpace(part.CFrame)
            part.CFrame=cf
            part.Position=cf.Position
        end
    end
end
B.signals={}
function B.signal(source,key)
    local signals=B.signals[source] or {}
    B.signals[source]=signals
    if not signals[key] then
        signals[key]={Connect=function(self,callback)
            self.last=callback
            return {Connected=true,Disconnect=function(c) c.Connected=false end}
        end}
    end
    return signals[key]
end
return B
""", encoding="utf-8")
module("HitFeedbackRules", SHARED, "local Rules =", "")
source=(CLIENT/"ClientProcessingManager.luau").read_text(encoding="utf-8")
methods=source[source.index("function Client.OnHit("):source.index("function Client.RequestPaintEnd(")]
(OUT/"FeedbackClient.luau").write_text("""
local CFrame=require('@lune/roblox').CFrame
local Client={}
local player={UserId=1}
local HitRules=require('./HitFeedbackRules')
local Config={Npc={Street={StunHits=3}},Combat={HitFeedback={SecondPoseSeconds=0.45,HealthSeconds=1.5,EffectSeconds=0.12,FinalEffectSeconds=0.18}},Paint={Flip={PhysicsEnabled=false,RotationEnabled=false}},System={DebugAttackLog=false}}
local UIManager={GetTargetGuiManager=function() return {ShowHit=function() end} end}
local workspace={GetServerTimeNow=function() return 0.04 end}
local CFrame=require('@lune/roblox').CFrame
local Rotation={IsFlipped=function() return false end}
"""+methods+"\nreturn Client",encoding="utf-8")
test = (ROOT / "Tools/Gameplay/test_white_presentation.luau").read_text(encoding="utf-8")
(OUT / "test.luau").write_text(test, encoding="utf-8")
subprocess.run(["lune", "run", str(OUT / "test.luau")], cwd=ROOT, check=True)

server = ROOT / "Scripts/ServerStorage/Scripts"
module("Carry", server, "local Carry = {}", roblox + """
local B=require('./Boundary')
local workspace={GetServerTimeNow=function() return B.now end}
local Vector2=R.Vector2
local Random={new=function()
    local state = 1337
    return {
        NextNumber = function(_, a, b)
            state = (state * 1103515245 + 12345) % 2147483648
            local u = state / 2147483648
            if a ~= nil and b ~= nil then return a + (b - a) * u end
            return u
        end,
    }
end}
local Config=require('./PhysicsConfig')
local GameConfig={Paint={Camera={LiePitch=math.pi/2}},Automation={Line={ChuteDwellSeconds=0.65}}}
local PersonalRules={FindWeapon=function(container) return container:FindFirstChild("Gun4_0") end}
local ThrowArc=require('./ThrowArc')
local BodyPlacementMarkers={RestoreModel=function() end}
local CarryLayoutRules=require('./CarryLayoutRules')
local NPC={StopMotion=function() end}
local Scene=require('./AltarScene')
local function GetPivot(model)
    return model.PrimaryPart.CFrame
end
local function PivotTo(model, frame)
    local from=GetPivot(model)
    for _,part in model:GetDescendants() do
        if part:IsA("BasePart") then part.CFrame=frame*from:ToObjectSpace(part.CFrame) end
    end
end
local Ragdoll={SetCarryPose=function(model,pose) model:SetAttribute("CarryPose",pose or "Loose") end,SetThrowPhysics=function() end,LimitVelocity=function() end,SetMode=function(model,mode,owner)
    model:SetAttribute("PhysicsMode",mode)
    if mode == "Loose" then
        B.altarOwner=owner
        for _,part in model:GetChildren() do
            if part:IsA("BasePart") then
                part.Anchored=false
                part.CanCollide=part.Name~="HumanoidRootPart"
            end
        end
    end
end}
""", [
    ("humanoid:UnequipTools()", "B.unequip(humanoid)"),
    ("humanoid:EquipTool(weapon)", "B.equip(humanoid, weapon)"),
    ("support.AssemblyLinearVelocity", "Vector3.zero"),
    ("torso.AssemblyMass", "1"),
    ("item.model:GetPivot()", "GetPivot(item.model)"),
    ("model:GetPivot()", "GetPivot(model)"),
    ("item.model:PivotTo(", "PivotTo(item.model, "),
    ("model:PivotTo(", "PivotTo(model, "),
])
(OUT / "AltarScene.luau").write_text(roblox + """
local mouth=CFrame.new(-12,6,-9)
return {AltarMouth={WorldCFrame=mouth}}
""", encoding="utf-8")
processing = (server / "ProcessingManager.luau").read_text(encoding="utf-8")
update = processing[processing.index("function Manager.Update("):processing.index("function Manager.Close(")]
(OUT / "AltarProcessing.luau").write_text("""
local B=require('./Boundary')
local workspace=B.world
local Carry=require('./Carry')
local Config={Processing={Altar={ConversionSeconds=5},Storage={KinematicCageEnabled=true}},Npc={Street={MaximumBodies=60,Population=18,SpawnInterval=2,StunHits=3},Rvo={CrowdStepInterval=0.05,DynamicObstacleRadius=2.0}},Automation={Brute={WalkSpeed=8}}}
local function FlushAutoRuneVisuals(_self) end
local Manager={}
""" + update.replace("workspace:GetServerTimeNow()", "B.now") + "\nreturn Manager", encoding="utf-8")
for name in ("test_carry_stack", "test_altar_toss"):
    test = (ROOT / "Tools/Gameplay" / f"{name}.luau").read_text(encoding="utf-8")
    (OUT / f"{name}.luau").write_text(test, encoding="utf-8")
    subprocess.run(["lune", "run", str(OUT / f"{name}.luau")], cwd=ROOT, check=True)
