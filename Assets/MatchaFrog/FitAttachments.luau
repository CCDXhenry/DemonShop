-- 仅用于重新导入 MatchaFrog_v3.fbx 后，在独立的 Studio 编辑场景创建修正副本。已验证的 RBXM 无需执行。
assert(not game:GetService("RunService"):IsRunning())
local src=workspace.MatchaFrog_v3
local folder=Instance.new("Folder")
folder.Name=src.Name.."_fixed"
assert(not workspace:FindFirstChild(folder.Name))
local m=src:Clone()
m.Parent=folder
local pt={Hat={0,3.60,0},Hair={0,3.57,-.29},FaceFront={0,2.90,-.98},FaceCenter={0,2.92,-.93},BodyFront={0,1.46,-.58},BodyBack={0,1.46,.58},Neck={0,1.91,0},WaistFront={0,1.05,-.56},WaistBack={0,1.05,.56},WaistCenter={0,1.05,0}}
for t,d in pairs({Left=-1,Right=1}) do
 pt[t.."Collar"]={.52*d,1.76,0}
 pt[t.."Shoulder"]={.80*d,1.747,0}
 pt[t.."Foot"]={.46*d,.02,0}
 pt[t.."Grip"]={1.11*d,.96,0}
end
local bb=m:GetBoundingBox()
local base=bb.Position-Vector3.new(0,2.05,0)
local log={}
for n,p in pairs(pt) do
 local a=assert(m:FindFirstChild(n.."Attachment",true),n)
 local prev=a.CFrame
 a.CFrame=CFrame.new(base+Vector3.new(table.unpack(p))-a.Parent.Position)*(n:find("Grip") and CFrame.Angles(math.rad(-90),0,0) or CFrame.identity)
 a.OriginalPosition.Value=a.Position table.insert(log,a.Name.." "..tostring(prev).." => "..tostring(a.CFrame))
end
local colors=Instance.new("BodyColors")
for _,part in {"Head","Torso","LeftArm","RightArm","LeftLeg","RightLeg"} do colors[part.."Color3"]=Color3.new(1,1,1) end
colors.Parent=m
m:PivotTo(m:GetPivot()+Vector3.new(5,2.05-bb.Position.Y,0))
folder.Parent=workspace
game.Selection:Set({m})
game:GetService('ChangeHistoryService'):SetWaypoint('Matcha Frog attachment fit')
return table.concat(log,"\n")
