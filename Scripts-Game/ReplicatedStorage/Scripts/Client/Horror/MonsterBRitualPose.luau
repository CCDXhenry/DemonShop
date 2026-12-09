-- 怪物 B 地面召唤剪辑的进度定位、阵心对齐及预览比例换算
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)

local MonsterBRitualPose = {}
local ritualConfig = Config.Horror.WallRitual
local summonConfig = ritualConfig.MonsterBSummon
local animation = Instance.new("Animation")
animation.Name = "MonsterB_RitualCrawl"
animation.AnimationId = summonConfig.AnimationId

function MonsterBRitualPose.ResolveScale(modelScale: number, surfaceSize: Vector3): number
	local span = math.min(surfaceSize.X, surfaceSize.Y)
	return math.min(modelScale, summonConfig.ReferenceRigScale * span / summonConfig.ReferenceSealSpan)
end

function MonsterBRitualPose.GetGroundPivot(model: Model, surfaceCFrame: CFrame, surfaceSize: Vector3): CFrame
	local position = surfaceCFrame.Position + Vector3.yAxis * (surfaceSize.Z * 0.5 - ritualConfig.GroundSurfaceOffset)
	local root = model:FindFirstChild("HumanoidRootPart")
	-- 正式怪物的模型基准在碰撞根，剪辑坐标则以动画根为准。
	return if root and root:IsA("BasePart")
		then CFrame.new(position) * root.CFrame:ToObjectSpace(model:GetPivot())
		else CFrame.new(position)
end

function MonsterBRitualPose.Load(animator: Animator): AnimationTrack?
	local ok, track = pcall(function(): AnimationTrack
		return animator:LoadAnimation(animation)
	end)
	if not ok then
		warn("[MonsterBRitualPose]", track)
		return nil
	end
	track.Looped = false
	track.Priority = Enum.AnimationPriority.Action
	track:Play(0, 1, 0)
	return track
end

function MonsterBRitualPose.Seek(track: AnimationTrack, progress: number): boolean
	local length = track.Length
	if length <= 0 then
		return false
	end
	if not track.IsPlaying then
		track:Play(0, 1, 0)
	end
	-- 留在结束位置内侧，非循环轨道可以停住并继续反向定位。
	track.TimePosition = math.clamp(progress, 0, 0.9999) * length
	return true
end

return MonsterBRitualPose
