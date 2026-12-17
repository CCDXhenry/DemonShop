-- 游戏场景 A05 独立验收模型，使用同目录生成的关节数据。
assert(game.PlaceId==91202462830255 and not game:GetService("RunService"):IsRunning())
assert(not workspace:FindFirstChild("A05_Phase2"))
local C,V=CFrame.new,Vector3.new
local rig=game:GetService("HttpService"):JSONDecode([==[{"colors":{"ink":"101122","frame":"292743","plate":"514F78","steel":"8991AE","shell":"DBE7F3","glass":"080E22","cyan":"12EED4","pink":"FF00BF","white":"B4FFFF","violet":"763AC2"},"joints":{"Hull":["Root",[0,1.65,0]],"Pan":["Hull",[0,2.51,0]],"Head":["Pan",[0,2.69,0]],"EyeL":["Head",[-0.378,3.211,-0.89]],"EyeR":["Head",[0.378,3.211,-0.89]],"Scanner":["Head",[1.06,3.21,-0.1]],"ShoulderL":["Hull",[-1.28,2.18,0]],"ElbowL":["ShoulderL",[-1.414,1.18,0.14]],"SlideL":["ElbowL",[-1.414,1.18,-0.59]],"WristL":["SlideL",[-1.414,1.18,-1.08]],"DigitL1":["WristL",[-1.414,0.888,-0.8130000000000001]],"TipL1":["DigitL1",[-1.414,0.593,-0.6620000000000001]],"DigitL2":["WristL",[-1.1827712171895548,0.888,-1.2135]],"TipL2":["DigitL2",[-1.0520013812181046,0.593,-1.289]],"DigitL3":["WristL",[-1.645228782810445,0.888,-1.2135000000000002]],"TipL3":["DigitL3",[-1.7759986187818952,0.593,-1.2890000000000001]],"VectorL":["Hull",[-0.464,0.794,0]],"TrimL":["Hull",[-0.856,0.995,0.22]],"ShoulderR":["Hull",[1.28,2.18,0]],"ElbowR":["ShoulderR",[1.414,1.18,0.14]],"SlideR":["ElbowR",[1.414,1.18,-0.59]],"WristR":["SlideR",[1.414,1.18,-1.08]],"DigitR1":["WristR",[1.414,0.888,-0.8130000000000001]],"TipR1":["DigitR1",[1.414,0.593,-0.6620000000000001]],"DigitR2":["WristR",[1.645228782810445,0.888,-1.2135]],"TipR2":["DigitR2",[1.7759986187818952,0.593,-1.289]],"DigitR3":["WristR",[1.1827712171895548,0.888,-1.2135000000000002]],"TipR3":["DigitR3",[1.0520013812181046,0.593,-1.2890000000000001]],"VectorR":["Hull",[0.464,0.794,0]],"TrimR":["Hull",[0.856,0.995,0.22]],"Rack":["Hull",[0,1.648,0.53]],"Latch1":["Rack",[-0.68,1.504,0.771]],"Latch2":["Rack",[0,1.504,0.771]],"Latch3":["Rack",[0.68,1.504,0.771]],"Latch4":["Rack",[-0.68,2.2640000000000002,0.771]],"Latch5":["Rack",[0,2.2640000000000002,0.771]],"Latch6":["Rack",[0.68,2.2640000000000002,0.771]]},"parts":{"Hull_frame":[[0,1.63,-0.1715,1.53,1.84,1.403],240],"Hull_ink":[[0,1.59,-0.1755,1.85,1.78,1.111],280],"Hull_plate":[[0,1.66125,-0.0375,1.96,1.7275,1.295],368],"Hull_cyan":[[0,1.065,-0.693,0.46,0.044,0.024],12],"Hull_shell":[[0,2.06,-0.715,1.7337,0.86,0.24],92],"Hull_pink":[[0,2.00877,-0.8415,1.55591,0.59055,0.026],100],"Hull_white":[[0,2.07,-0.881,0.782,0.298,0.022],216],"Hull_steel":[[0,1.29,-0.425,1.79922,1.09139,0.1584],56],"Hull_violet":[[0,1.59,-0.06,1.762,0.68,0.94],168],"Pan_ink":[[0,2.54,0,0.88,0.12,0.88],44],"Pan_pink":[[0,2.61,0,0.74,0.063,0.74],44],"Pan_steel":[[0,2.68,0,0.67,0.1,0.67],44],"Head_shell":[[0,3.223,-0.0925,1.91,1.15,1.475],184],"Head_plate":[[-0.0825,3.209,-0.327,2.127,1.075,0.868],116],"Head_ink":[[0,3.191,-0.07125,2.25,0.974,1.5275],516],"Head_glass":[[0,3.196,-0.807,1.748,0.854,0.137],92],"Head_frame":[[-0.0547,3.32853,0.13478,2.18241,0.95394,1.07644],524],"Head_steel":[[0,3.37053,-0.01997,2.184,0.88794,0.61694],436],"Head_pink":[[-0.22232,3.39346,-0.09725,1.86135,0.79009,1.5835],180],"Head_cyan":[[-1.128,3.217,-0.04,0.036,0.055,0.294],12],"EyeL_cyan":[[-0.378,3.211,-0.889,0.192,0.394,0.045],92],"EyeL_white":[[-0.378,3.304,-0.915,0.109,0.122,0.015],28],"EyeR_cyan":[[0.378,3.211,-0.889,0.192,0.394,0.045],92],"EyeR_white":[[0.378,3.304,-0.915,0.109,0.122,0.015],28],"Scanner_frame":[[1.042,3.238,-0.46,0.42366,0.42366,0.67],188],"Scanner_violet":[[1.042,3.238,-0.695,0.44766,0.44766,0.119],188],"Scanner_steel":[[1.042,3.238,-0.818,0.37566,0.37566,0.102],188],"Scanner_ink":[[1.042,3.238,-0.88,0.29966,0.29966,0.047],188],"Scanner_pink":[[1.042,3.238,-0.913,0.22366,0.22366,0.033],188],"Scanner_white":[[1.042,3.238,-0.936,0.10966,0.10966,0.027],188],"ShoulderL_frame":[[-1.165,2.18,0,0.51,0.85488,0.85488],188],"ShoulderL_shell":[[-1.46537,1.96487,0,0.35374,1.26913,0.83888],280],"ShoulderL_ink":[[-1.35223,1.82496,0.00201,0.52655,1.36296,0.6569],404],"ShoulderL_cyan":[[-1.537,2.18,0,0.032,0.52888,0.52888],188],"ShoulderL_plate":[[-1.50325,1.92872,0,0.1815,0.93144,0.42888],212],"ShoulderL_pink":[[-1.28,2.17,-0.424,0.256,0.093,0.026],12],"ShoulderL_steel":[[-1.347,1.6,-0.1375,0.26834,0.75671,0.28773],28],"ElbowL_plate":[[-1.414,1.18,0.14,0.53,0.578,0.578],44],"ElbowL_ink":[[-1.674,1.18,0.14,0.093,0.434,0.434],44],"ElbowL_pink":[[-1.73,1.18,0.14,0.04,0.286,0.286],44],"ElbowL_steel":[[-1.46975,1.225,-0.255,0.6115,0.252,0.952],132],"ElbowL_frame":[[-1.414,1.18,-0.245,0.549,0.51,0.775],92],"ElbowL_violet":[[-1.414,1.412,-0.236,0.437,0.131,0.638],92],"ElbowL_cyan":[[-1.414,1.48,-0.238,0.088,0.021,0.38],12],"SlideL_steel":[[-1.414,1.18,-0.4765,0.404,0.166,1.113],56],"SlideL_ink":[[-1.414,1.18,-0.884,0.402,0.318,0.598],92],"SlideL_shell":[[-1.414,1.18,-0.76,0.489,0.398,0.201],92],"WristL_steel":[[-1.414,1.17,-1.08,0.36941,0.308,0.36941],140],"WristL_ink":[[-1.414,1.042,-1.08,0.60741,0.135,0.60741],140],"WristL_pink":[[-1.414,0.958,-1.08,0.56341,0.061,0.56341],140],"WristL_plate":[[-1.414,0.884,-1.08,0.65941,0.13,0.65941],140],"WristL_cyan":[[-1.414,0.808,-1.08,0.36341,0.047,0.36341],140],"DigitL1_shell":[[-1.414,0.7405,-0.7375,0.208,0.37708,0.31135],20],"DigitL1_frame":[[-1.414,0.62,-0.675,0.181,0.17,0.174],92],"TipL1_plate":[[-1.414,0.46,-0.716,0.162,0.31878,0.23799],20],"TipL1_cyan":[[-1.414,0.351,-0.791,0.136,0.095,0.084],44],"DigitL2_shell":[[-1.11739,0.7405,-1.25125,0.29683,0.38962,0.27689],20],"DigitL2_frame":[[-1.06326,0.62,-1.2825,0.23219,0.17,0.23475],92],"TipL2_plate":[[-1.09877,0.46,-1.262,0.24106,0.3255,0.21038],20],"TipL2_cyan":[[-1.16372,0.351,-1.2245,0.13075,0.095,0.14978],44],"DigitL3_shell":[[-1.71061,0.7405,-1.25125,0.29683,0.38962,0.27689],20],"DigitL3_frame":[[-1.76474,0.62,-1.2825,0.23219,0.17,0.23475],92],"TipL3_plate":[[-1.72923,0.46,-1.262,0.24106,0.3255,0.21038],20],"TipL3_cyan":[[-1.66428,0.351,-1.2245,0.13075,0.095,0.14978],44],"VectorL_frame":[[-0.464,0.5775,0,0.876,0.576,0.876],492],"VectorL_pink":[[-0.464,0.552,0,0.74682,0.124,0.74682],140],"VectorL_plate":[[-0.464,0.39,0,0.83682,0.272,0.83682],140],"VectorL_steel":[[-0.464,0.26,0,0.90482,0.117,0.90482],140],"VectorL_ink":[[-0.464,0.156,0,0.82482,0.159,0.82482],140],"VectorL_cyan":[[-0.464,0.068,0,0.66482,0.085,0.66482],140],"VectorL_white":[[-0.464,0.031,0,0.46482,0.062,0.46482],140],"TrimL_steel":[[-0.856,0.934,0.22,0.34,0.371,0.34],44],"TrimL_frame":[[-0.856,0.746,0.22,0.362,0.122,0.362],44],"TrimL_pink":[[-0.856,0.659,0.22,0.24,0.07,0.24],44],"ShoulderR_frame":[[1.165,2.18,0,0.51,0.85488,0.85488],188],"ShoulderR_shell":[[1.46537,1.96487,0,0.35374,1.26913,0.83888],280],"ShoulderR_ink":[[1.35223,1.82496,0.00201,0.52655,1.36296,0.6569],404],"ShoulderR_cyan":[[1.537,2.18,0,0.032,0.52888,0.52888],188],"ShoulderR_plate":[[1.50325,1.92872,0,0.1815,0.93144,0.42888],212],"ShoulderR_pink":[[1.28,2.17,-0.424,0.256,0.093,0.026],12],"ShoulderR_steel":[[1.347,1.6,-0.1375,0.26834,0.75671,0.28773],28],"ElbowR_plate":[[1.414,1.18,0.14,0.53,0.578,0.578],44],"ElbowR_ink":[[1.674,1.18,0.14,0.093,0.434,0.434],44],"ElbowR_pink":[[1.73,1.18,0.14,0.04,0.286,0.286],44],"ElbowR_steel":[[1.46975,1.225,-0.255,0.6115,0.252,0.952],132],"ElbowR_frame":[[1.414,1.18,-0.245,0.549,0.51,0.775],92],"ElbowR_violet":[[1.414,1.412,-0.236,0.437,0.131,0.638],92],"ElbowR_cyan":[[1.414,1.48,-0.238,0.088,0.021,0.38],12],"SlideR_steel":[[1.414,1.18,-0.4765,0.404,0.166,1.113],56],"SlideR_ink":[[1.414,1.18,-0.884,0.402,0.318,0.598],92],"SlideR_shell":[[1.414,1.18,-0.76,0.489,0.398,0.201],92],"WristR_steel":[[1.414,1.17,-1.08,0.36941,0.308,0.36941],140],"WristR_ink":[[1.414,1.042,-1.08,0.60741,0.135,0.60741],140],"WristR_pink":[[1.414,0.958,-1.08,0.56341,0.061,0.56341],140],"WristR_plate":[[1.414,0.884,-1.08,0.65941,0.13,0.65941],140],"WristR_cyan":[[1.414,0.808,-1.08,0.36341,0.047,0.36341],140],"DigitR1_shell":[[1.414,0.7405,-0.7375,0.208,0.37708,0.31135],20],"DigitR1_frame":[[1.414,0.62,-0.675,0.181,0.17,0.174],92],"TipR1_plate":[[1.414,0.46,-0.716,0.162,0.31878,0.23799],20],"TipR1_cyan":[[1.414,0.351,-0.791,0.136,0.095,0.084],44],"DigitR2_shell":[[1.71061,0.7405,-1.25125,0.29683,0.38962,0.27689],20],"DigitR2_frame":[[1.76474,0.62,-1.2825,0.23219,0.17,0.23475],92],"TipR2_plate":[[1.72923,0.46,-1.262,0.24106,0.3255,0.21038],20],"TipR2_cyan":[[1.66428,0.351,-1.2245,0.13075,0.095,0.14978],44],"DigitR3_shell":[[1.11739,0.7405,-1.25125,0.29683,0.38962,0.27689],20],"DigitR3_frame":[[1.06326,0.62,-1.2825,0.23219,0.17,0.23475],92],"TipR3_plate":[[1.09877,0.46,-1.262,0.24106,0.3255,0.21038],20],"TipR3_cyan":[[1.16372,0.351,-1.2245,0.13075,0.095,0.14978],44],"VectorR_frame":[[0.464,0.5775,0,0.876,0.576,0.876],492],"VectorR_pink":[[0.464,0.552,0,0.74682,0.124,0.74682],140],"VectorR_plate":[[0.464,0.39,0,0.83682,0.272,0.83682],140],"VectorR_steel":[[0.464,0.26,0,0.90482,0.117,0.90482],140],"VectorR_ink":[[0.464,0.156,0,0.82482,0.159,0.82482],140],"VectorR_cyan":[[0.464,0.068,0,0.66482,0.085,0.66482],140],"VectorR_white":[[0.464,0.031,0,0.46482,0.062,0.46482],140],"TrimR_steel":[[0.856,0.934,0.22,0.34,0.371,0.34],44],"TrimR_frame":[[0.856,0.746,0.22,0.362,0.122,0.362],44],"TrimR_pink":[[0.856,0.659,0.22,0.24,0.07,0.24],44],"Rack_frame":[[0,1.648,0.62,2.209,1.714,0.221],92],"Rack_steel":[[0,1.65,0.878,2.244,1.455,0.49],688],"Rack_pink":[[0,1.65,1.025,2.197,0.837,0.027],24],"Rack_ink":[[0,1.65,0.93475,1.99,1.466,0.4365],1104],"Rack_plate":[[0,1.463,0.966,1.784,0.822,0.424],264],"Latch1_violet":[[-0.68,1.498,0.934,0.295,0.085,0.419],92],"Latch1_steel":[[-0.68,1.46,1.139,0.24,0.094,0.075],92],"Latch1_cyan":[[-0.68,1.46,1.182,0.126,0.052,0.022],12],"Latch2_violet":[[0,1.498,0.934,0.295,0.085,0.419],92],"Latch2_steel":[[0,1.46,1.139,0.24,0.094,0.075],92],"Latch2_cyan":[[0,1.46,1.182,0.126,0.052,0.022],12],"Latch3_violet":[[0.68,1.498,0.934,0.295,0.085,0.419],92],"Latch3_steel":[[0.68,1.46,1.139,0.24,0.094,0.075],92],"Latch3_cyan":[[0.68,1.46,1.182,0.126,0.052,0.022],12],"Latch4_violet":[[-0.68,2.258,0.934,0.295,0.085,0.419],92],"Latch4_steel":[[-0.68,2.22,1.139,0.24,0.094,0.075],92],"Latch4_cyan":[[-0.68,2.22,1.182,0.126,0.052,0.022],12],"Latch5_violet":[[0,2.258,0.934,0.295,0.085,0.419],92],"Latch5_steel":[[0,2.22,1.139,0.24,0.094,0.075],92],"Latch5_cyan":[[0,2.22,1.182,0.126,0.052,0.022],12],"Latch6_violet":[[0.68,2.258,0.934,0.295,0.085,0.419],92],"Latch6_steel":[[0.68,2.22,1.139,0.24,0.094,0.075],92],"Latch6_cyan":[[0.68,2.22,1.182,0.126,0.052,0.022],12]}}]==])
local src=game:GetService("InsertService"):LoadAsset(96458098998489)
local m=Instance.new("Model")
m.Name="A05_Phase2"
local function setup(p)
 p.Massless=true
 p.CanCollide=false
 p.CanTouch=false
 p.CanQuery=false
 p.Anchored=false
end
local root=Instance.new("Part")
root.Name="HumanoidRootPart"
setup(root)
root.Transparency=1
root.Size=V(.2,.2,.2)
root.CFrame=C()
root.Anchored=true
root.Parent=m
m.PrimaryPart=root
local nodes={Root=root}
local function attach(p,name,pose)
 local a=Instance.new("Attachment")
 a.Name=name
 a.CFrame=p.CFrame:ToObjectSpace(pose)
 a.Parent=p
end
local count=0
for name,desc in rig.joints do
 local g=Instance.new("Model")
 g.Name=name
 g.Parent=m
 local best=0
 for _,p in src:GetDescendants() do
  if not p:IsA("MeshPart") then continue end
  local key,finish=p.Name:match("^(.+)_(%w+)$")
  if key~=name then continue end
  local q=rig.parts[p.Name][1]
  assert((p.Size-V(q[4],q[5],q[6])).Magnitude<.002,p.Name)
  p.CFrame=CFrame.Angles(0,math.pi,0)*p.CFrame
  assert((p.Position-V(q[1],q[2],q[3])).Magnitude<.002,p.Name)
  -- 保留满行程时活塞与肘部的套接长度
  if p.Name=="SlideL_steel" or p.Name=="SlideR_steel" then
   p.Size+=V(0,0,.218)
   p.CFrame+=V(0,0,.109)
  end
  p:ClearAllChildren()
  setup(p)
  p.Color=Color3.fromHex(rig.colors[finish])
  local light=finish=="white" or finish=="cyan" or finish=="pink"
  p.Material=if light then Enum.Material.Neon elseif finish=="steel" or finish=="plate" then Enum.Material.Metal else Enum.Material.SmoothPlastic
  p.Reflectance=if finish=="glass" then .063 else 0
  p.CastShadow=not light
  p.Parent=g
  count+=1
  if p.Size.Magnitude>best then best=p.Size.Magnitude g.PrimaryPart=p end
 end
 local hub=assert(g.PrimaryPart,name)
 nodes[name]=hub
 for _,p in g:GetChildren() do
  if p~=hub then
   local w=Instance.new("WeldConstraint")
   w.Part0=hub w.Part1=p w.Parent=p
  end
 end
end
assert(count==141)
src:Destroy()
for name,desc in rig.joints do
 local p,q=nodes[desc[1]],nodes[name]
 local cf=C(table.unpack(desc[2]))
 local j=Instance.new("Motor6D")
 j.Name=name.."Joint"
 j.C0=p.CFrame:ToObjectSpace(cf)
 j.C1=q.CFrame:ToObjectSpace(cf)
 j.Part0=p j.Part1=q j.Parent=q
end
for i=1,6 do attach(nodes.Rack,"Slot"..i,C(((i-1)%3-1)*.68,1.259+.76*math.floor((i-1)/3),.966)) end
for _,k in {"L","R"} do
 local s=k=="L" and -1 or 1
 attach(nodes["Wrist"..k],"Grip"..k,C(s*1.414,.21,-1.08))
 attach(nodes["Wrist"..k],"Magnet"..k,C(s*1.414,.781,-1.08))
 attach(nodes["Vector"..k],"Exhaust"..k,C(s*.464,0,0)*CFrame.Angles(-math.pi/2,0,0))
 attach(nodes["Trim"..k],"Jet"..k,C(s*.856,.624,.22)*CFrame.Angles(-math.pi/2,0,0))
 nodes["Slide"..k]:SetAttribute("Stroke",.8)
end
attach(nodes.Scanner,"ScanOrigin",C(1.042,3.238,-.954))
m:SetAttribute("HoverHeight",1.2)
m:SetAttribute("DisplayScale",.3)
m:PivotTo(C(9.5,1.35,-18)*CFrame.Angles(0,math.pi,0))
assert(not workspace:FindFirstChild("A05_EditPreview"))
local stage=Instance.new("Folder")
stage.Name="A05_EditPreview"
stage.Archivable=false
stage.Parent=workspace
m.Parent=stage
game:GetService("ChangeHistoryService"):SetWaypoint("Assemble independent A05")
return {count,tostring(m:GetExtentsSize()),#root:GetConnectedParts(true)}
