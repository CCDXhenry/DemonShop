-- 为游戏场景 A05 独立装配件烘焙伸臂姿态与可复用的局部光束。
assert(game.PlaceId==91202462830255 and not game:GetService("RunService"):IsRunning())
local C,V=CFrame.new,Vector3.new
local stage=workspace.A05_EditPreview
assert(not stage:FindFirstChild("A05_Runtime"))
local bot=stage.A05_Phase2:Clone()
bot.Name="A05_Runtime"
bot:PivotTo(C())
bot.ModelStreamingMode=Enum.ModelStreamingMode.Atomic
local poses=game:GetService("HttpService"):JSONDecode([==[{"ShoulderL":[-1.1602379,1.3464079,-2.3836069,0.6891922,0.3497266,-0.6345909,-0.6736805,-0.0131738,-0.7389053,-0.2667747,0.9367592,0.2265247],"ElbowL":[-0.4631729,1.0000001,-1.3193767,0.9751019,0,0.221757,0,1,0,-0.221757,0,0.9751019],"SlideL":[-0.6317082,1.0000001,-2.0604544,0.9751019,0,0.221757,0,1,0,-0.221757,0,0.9751019],"WristL":[-0.6076925,1.0000001,-3.48456,0.5,0,0.8660254,0,1,0,-0.8660254,0,0.5],"DigitL1":[-0.2980271,1.6064385,-3.3057747,0.5,-0.4842753,0.7179677,0,0.8290376,0.5591929,-0.8660254,-0.2795964,0.4145188],"TipL1":[-0.3238657,1.4702048,-3.3206925,0.5,-0.3659981,0.7848856,0,0.9063078,0.4226182,-0.8660254,-0.211309,0.4531539],"DigitL2":[-0.6076924,1.3853111,-3.9097359,0.5000002,-1e-7,0.8660254,0.4842753,0.8290376,-0.2795965,-0.7179676,0.5591929,0.414519],"TipL2":[-0.6076922,1.3030844,-3.849344,0.5000004,0,0.8660253,0.365998,0.9063078,-0.2113092,-0.7848855,0.4226182,0.4531542],"DigitL3":[-1.3385171,0.0157808,-3.0626178,0.3717781,0.4842752,0.7919967,-0.4842753,0.8290376,-0.2795964,-0.7919965,-0.2795966,0.5427406],"TipL3":[-1.1223261,0.268042,-3.1874359,0.4297308,0.3659981,0.8254557,-0.3659981,0.9063078,-0.211309,-0.8254555,-0.2113092,0.5234231],"ShoulderR":[1.1602379,1.3464079,-2.3836069,0.6891922,-0.3497266,0.6345909,0.6736805,-0.0131738,-0.7389053,0.2667747,0.9367592,0.2265247],"ElbowR":[0.4631729,1.0000001,-1.3193767,0.9751019,0,-0.221757,0,1,0,0.221757,0,0.9751019],"SlideR":[0.6317082,1.0000001,-2.0604544,0.9751019,0,-0.221757,0,1,0,0.221757,0,0.9751019],"WristR":[2.4783075,1.0000001,-1.03544,0.5,0,0.8660254,0,1,0,-0.8660254,0,0.5],"DigitR1":[2.7879729,1.6064385,-0.8566545,0.5,-0.4842753,0.7179677,0,0.8290376,0.5591929,-0.8660254,-0.2795964,0.4145188],"TipR1":[2.7621343,1.4702048,-0.8715725,0.5,-0.3659981,0.7848856,0,0.9063078,0.4226182,-0.8660254,-0.211309,0.4531539],"DigitR2":[2.478307,0.0157808,-1.8793236,0.5000002,-1e-7,0.8660254,0.4842753,0.8290376,-0.2795965,-0.7179676,0.5591929,0.414519],"TipR2":[2.4783065,0.2680421,-1.6296879,0.5000004,0,0.8660253,0.365998,0.9063078,-0.2113092,-0.7848855,0.4226182,0.4531542],"DigitR3":[2.1100943,1.3853114,-0.8228517,0.3717781,0.4842752,0.7919967,-0.4842753,0.8290376,-0.2795964,-0.7919965,-0.2795966,0.5427406],"TipR3":[2.162395,1.3030847,-0.8530475,0.4297308,0.3659981,0.8254557,-0.3659981,0.9063078,-0.211309,-0.8254555,-0.2113092,0.5234231]}]==])
local function delta(g)
 local v=poses[g.Name]
 return if v then C(table.unpack(v)) else C()
end
local n=0
for _,j in bot:GetDescendants() do
 if j:IsA("Motor6D") and poses[j.Part1.Parent.Name] then
  local pivot=j.Part0.CFrame*j.C0
  j:SetAttribute("Reach",pivot:Inverse()*delta(j.Part0.Parent):Inverse()*delta(j.Part1.Parent)*pivot)
  n+=1
 end
end
assert(n==20)
local function beam(name,length,width,color,down)
 local a=assert(bot:FindFirstChild(name,true))
 local b=Instance.new("Attachment")
 b.Name=name.."End"
 b.CFrame=a.CFrame*C(0,0,-length)
 b.Parent=a.Parent
 local ray=Instance.new("Beam")
 ray.Name=name.."Beam"
 ray.Attachment0=a ray.Attachment1=b
 ray.Enabled=false ray.FaceCamera=true ray.LightEmission=.85 ray.LightInfluence=0
 ray.Width0=width ray.Width1=down and .025 or width*4
 ray.Color=ColorSequence.new(Color3.fromHex(color))
 ray.Transparency=NumberSequence.new(.18,1)
 ray.Parent=a
end
beam("ScanOrigin",2.6,.075,"FF00BF",false)
for _,side in {"L","R"} do
 beam("Exhaust"..side,.74,.42,"12EED4",true)
 beam("Jet"..side,.29,.14,"FF00BF",true)
 local a=bot:FindFirstChild("Magnet"..side,true)
 a.CFrame*=CFrame.Angles(-math.pi/2,0,0)
 beam("Magnet"..side,.42,.16,"12EED4",true)
 local eye=bot["Eye"..side]
 for _,sign in {-1,1} do
  local p=Instance.new("Part")
  p.Name="Smile"..side..(sign==1 and "A" or "B")
  p.Size=V(.158,.056,.026)
  p.CFrame=C((side=="L" and -.378 or .378)+sign*.062,3.211,-.899)*CFrame.Angles(0,0,-sign*.52)
  p.Massless=true p.CanCollide=false p.CanQuery=false p.CanTouch=false p.CastShadow=false
  p.Material=Enum.Material.Neon p.Color=Color3.fromHex("12EED4") p.Transparency=1
  p.Parent=eye
  local w=Instance.new("WeldConstraint") w.Part0=eye.PrimaryPart w.Part1=p w.Parent=p
 end
end
bot.Parent=stage
game:GetService("ChangeHistoryService"):SetWaypoint("Bake A05 presentation")
return {n,#bot.PrimaryPart:GetConnectedParts(true),tostring(bot:FindFirstChild("ExhaustL",true).WorldCFrame.LookVector)}
