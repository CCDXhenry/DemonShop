-- 统一注册加工物理碰撞组及其碰撞矩阵
--!strict
local PhysicsService = game:GetService("PhysicsService")
local Physics = require(game:GetService("ReplicatedStorage").Scripts.Shared.PhysicsConfig)
local CollisionGroups = {}
local Body, Contained = Physics.BodyGroup, Physics.CageContainedGroup
local Release = Physics.ReleaseGroup
local Cage, Baffle = Physics.CageWallGroup, Physics.ChuteBaffleGroup
local Fall, Scenery = Physics.FallGroup, Physics.SceneryGroup
local Walking = Physics.WalkingNpcGroup
local TunnelBarrier = Physics.TunnelBarrierGroup
local HorrorMonster, HorrorEscape = Physics.HorrorMonsterGroup, Physics.HorrorEscapeGroup

function CollisionGroups.Init(): ()
	for _, name in { Body, Release, Contained, Cage, Baffle, Fall, Scenery, Walking, TunnelBarrier } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	PhysicsService:CollisionGroupSetCollidable(Body, Body, true)
	PhysicsService:CollisionGroupSetCollidable(Release, Release, true)
	PhysicsService:CollisionGroupSetCollidable(Contained, Contained, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Walking, false)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, TunnelBarrier, false)
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		local name = group.name
		if name ~= Contained and name ~= Release and name ~= Cage and name ~= Baffle and name ~= Fall and name ~= Scenery and name ~= Walking and name ~= TunnelBarrier then
			PhysicsService:CollisionGroupSetCollidable(Contained, name, PhysicsService:CollisionGroupsAreCollidable(Body, name))
			PhysicsService:CollisionGroupSetCollidable(Scenery, name, PhysicsService:CollisionGroupsAreCollidable("Default", name))
			PhysicsService:CollisionGroupSetCollidable(Walking, name, PhysicsService:CollisionGroupsAreCollidable(Body, name))
		end
		PhysicsService:CollisionGroupSetCollidable(Cage, name, false)
		PhysicsService:CollisionGroupSetCollidable(Baffle, name, name == Body or name == Contained or name == Release)
		PhysicsService:CollisionGroupSetCollidable(Fall, name, name == Scenery)
		PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, name, name ~= Walking and name ~= Cage and name ~= Baffle and name ~= TunnelBarrier)
	end
	PhysicsService:CollisionGroupSetCollidable(Release, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(Release, Body, true)
	PhysicsService:CollisionGroupSetCollidable(Release, Contained, false)
	PhysicsService:CollisionGroupSetCollidable(Release, Walking, false)
	PhysicsService:CollisionGroupSetCollidable(Release, Cage, false)
	PhysicsService:CollisionGroupSetCollidable(Release, Baffle, true)
	PhysicsService:CollisionGroupSetCollidable(Release, Fall, false)
	PhysicsService:CollisionGroupSetCollidable(Release, Scenery, PhysicsService:CollisionGroupsAreCollidable(Body, Scenery))
	PhysicsService:CollisionGroupSetCollidable(Walking, Body, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Contained, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Cage, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Baffle, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Fall, false)
	PhysicsService:CollisionGroupSetCollidable(Walking, Scenery, PhysicsService:CollisionGroupsAreCollidable(Body, Scenery))
	PhysicsService:CollisionGroupSetCollidable(Walking, TunnelBarrier, false)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, "Default", true)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, Body, true)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, Release, true)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, Contained, true)
	PhysicsService:CollisionGroupSetCollidable(TunnelBarrier, Fall, true)
	PhysicsService:CollisionGroupSetCollidable(Scenery, Contained, PhysicsService:CollisionGroupsAreCollidable(Scenery, Body))
	PhysicsService:CollisionGroupSetCollidable(Scenery, Scenery, PhysicsService:CollisionGroupsAreCollidable("Default", Scenery))
end

function CollisionGroups.InitHorror(): ()
	for _, name in { HorrorMonster, HorrorEscape } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	PhysicsService:CollisionGroupSetCollidable(HorrorMonster, HorrorMonster, false)
	PhysicsService:CollisionGroupSetCollidable(HorrorEscape, HorrorEscape, false)
	PhysicsService:CollisionGroupSetCollidable(HorrorMonster, HorrorEscape, false)
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		local name = group.name
		if name ~= HorrorMonster and name ~= HorrorEscape then
			local defaultCol = PhysicsService:CollisionGroupsAreCollidable("Default", name)
			PhysicsService:CollisionGroupSetCollidable(HorrorMonster, name, defaultCol)
			PhysicsService:CollisionGroupSetCollidable(HorrorEscape, name, defaultCol)
		end
	end
	for _, hGroup in { HorrorMonster, HorrorEscape } do
		for _, isolated in { Body, Release, Contained, Walking, Cage, Baffle, Fall } do
			PhysicsService:CollisionGroupSetCollidable(hGroup, isolated, false)
		end
		PhysicsService:CollisionGroupSetCollidable(hGroup, Scenery, PhysicsService:CollisionGroupsAreCollidable("Default", Scenery))
	end
end

return CollisionGroups
