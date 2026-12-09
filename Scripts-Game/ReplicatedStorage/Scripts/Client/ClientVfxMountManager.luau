-- 客户端 VFX 统一挂载管理器：监听工作区内的 ClientVfxAnchor 锚点并按 VfxId 自动挂载/同步/清理本地视觉表现
--!strict
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Scripts.Shared
local ModelTemplates = require(Shared.ModelTemplates)

local ClientVfxMountManager = {}
ClientVfxMountManager.__index = ClientVfxMountManager

ClientVfxMountManager.TAG_ANCHOR = "ClientVfxAnchor"
ClientVfxMountManager.ATTR_VFX_ID = "VfxId"
ClientVfxMountManager.ATTR_MOUNT_TARGET = "MountTarget"
ClientVfxMountManager.ATTR_VFX_ACTIVE = "VfxActive"
ClientVfxMountManager.ATTR_TRAIL_ATT0 = "TrailAttachment0"
ClientVfxMountManager.ATTR_TRAIL_ATT1 = "TrailAttachment1"

type AnchorEntry = {
	anchor: Instance,
	mounted: { Instance },
	conns: { RBXScriptConnection },
}

export type Manager = typeof(setmetatable(
	{} :: {
		destroyed: boolean,
		entries: { [Instance]: AnchorEntry },
		globalConns: { RBXScriptConnection },
	},
	ClientVfxMountManager
))

local function SetVfxNodeEnabled(inst: Instance, enabled: boolean): ()
	if inst:IsA("ParticleEmitter") then
		inst.Enabled = enabled
	elseif inst:IsA("Trail") then
		inst.Enabled = enabled
	elseif inst:IsA("Beam") then
		inst.Enabled = enabled
	elseif inst:IsA("Light") then
		inst.Enabled = enabled
	elseif inst:IsA("Fire") then
		inst.Enabled = enabled
	elseif inst:IsA("Smoke") then
		inst.Enabled = enabled
	elseif inst:IsA("Sparkles") then
		inst.Enabled = enabled
	elseif inst:IsA("Highlight") then
		inst.Enabled = enabled
	end
end

local function ApplyActiveToNodes(nodes: { Instance }, activeAttr: unknown): ()
	if typeof(activeAttr) ~= "boolean" then
		return
	end
	local enabled = activeAttr :: boolean
	for _, node in ipairs(nodes) do
		if node.Parent ~= nil then
			SetVfxNodeEnabled(node, enabled)
		end
	end
end

local function ResolveTrailAttachment(targetParent: Instance, anchor: Instance, attrName: string): Attachment?
	local attName = anchor:GetAttribute(attrName)
	if typeof(attName) ~= "string" or attName == "" then
		return nil
	end
	local found = targetParent:FindFirstChild(attName)
	if not found and anchor.Parent then
		found = anchor.Parent:FindFirstChild(attName, true)
	end
	return if found and found:IsA("Attachment") then found else nil
end

local function UnmountEntry(entry: AnchorEntry): ()
	for _, inst in ipairs(entry.mounted) do
		if inst.Parent ~= nil then
			inst:Destroy()
		end
	end
	table.clear(entry.mounted)
end

local function ResolveTargetParent(anchor: Instance): Instance?
	local mountTarget = anchor:GetAttribute(ClientVfxMountManager.ATTR_MOUNT_TARGET)
	if mountTarget == "Parent" then
		return anchor.Parent
	end
	return anchor
end

local function SyncEntryMount(manager: Manager, entry: AnchorEntry): ()
	if manager.destroyed then
		return
	end
	local anchor = entry.anchor
	if not anchor.Parent or not anchor:IsDescendantOf(workspace) then
		UnmountEntry(entry)
		return
	end

	local vfxId = anchor:GetAttribute(ClientVfxMountManager.ATTR_VFX_ID)
	if typeof(vfxId) ~= "string" or vfxId == "" then
		UnmountEntry(entry)
		return
	end

	local targetParent = ResolveTargetParent(anchor)
	if not targetParent then
		UnmountEntry(entry)
		return
	end

	local template = ModelTemplates.FindMountedVfx(vfxId)
	if not template then
		UnmountEntry(entry)
		return
	end

	UnmountEntry(entry)
	local activeAttr = anchor:GetAttribute(ClientVfxMountManager.ATTR_VFX_ACTIVE)
	for _, child in ipairs(template:GetChildren()) do
		local cloned = child:Clone()
		if cloned:IsA("Trail") then
			local att0 = ResolveTrailAttachment(targetParent, anchor, ClientVfxMountManager.ATTR_TRAIL_ATT0)
			local att1 = ResolveTrailAttachment(targetParent, anchor, ClientVfxMountManager.ATTR_TRAIL_ATT1)
			cloned.Attachment0 = att0
			cloned.Attachment1 = att1
		end
		if typeof(activeAttr) == "boolean" then
			SetVfxNodeEnabled(cloned, activeAttr :: boolean)
		end
		cloned.Parent = targetParent
		table.insert(entry.mounted, cloned)
	end
end

local function UntrackAnchor(manager: Manager, anchor: Instance): ()
	local entry = manager.entries[anchor]
	if not entry then
		return
	end
	manager.entries[anchor] = nil
	for _, conn in ipairs(entry.conns) do
		conn:Disconnect()
	end
	table.clear(entry.conns)
	UnmountEntry(entry)
end

local function TrackAnchor(manager: Manager, anchor: Instance): ()
	if manager.destroyed or manager.entries[anchor] then
		return
	end
	local entry: AnchorEntry = {
		anchor = anchor,
		mounted = {},
		conns = {},
	}
	manager.entries[anchor] = entry

	table.insert(entry.conns, anchor.AncestryChanged:Connect(function(): ()
		SyncEntryMount(manager, entry)
	end))
	table.insert(entry.conns, anchor:GetAttributeChangedSignal(ClientVfxMountManager.ATTR_VFX_ACTIVE):Connect(function(): ()
		if #entry.mounted == 0 then
			SyncEntryMount(manager, entry)
		else
			ApplyActiveToNodes(entry.mounted, anchor:GetAttribute(ClientVfxMountManager.ATTR_VFX_ACTIVE))
		end
	end))
	table.insert(entry.conns, anchor:GetAttributeChangedSignal(ClientVfxMountManager.ATTR_VFX_ID):Connect(function(): ()
		SyncEntryMount(manager, entry)
	end))
	table.insert(entry.conns, anchor:GetAttributeChangedSignal(ClientVfxMountManager.ATTR_MOUNT_TARGET):Connect(function(): ()
		SyncEntryMount(manager, entry)
	end))
	table.insert(entry.conns, anchor.Destroying:Connect(function(): ()
		UntrackAnchor(manager, anchor)
	end))

	SyncEntryMount(manager, entry)
end

function ClientVfxMountManager.New(): Manager
	local self = setmetatable({
		destroyed = false,
		entries = {} :: { [Instance]: AnchorEntry },
		globalConns = {} :: { RBXScriptConnection },
	}, ClientVfxMountManager)

	table.insert(
		self.globalConns,
		CollectionService:GetInstanceAddedSignal(ClientVfxMountManager.TAG_ANCHOR):Connect(function(inst: Instance): ()
			TrackAnchor(self, inst)
		end)
	)
	table.insert(
		self.globalConns,
		CollectionService:GetInstanceRemovedSignal(ClientVfxMountManager.TAG_ANCHOR):Connect(function(inst: Instance): ()
			UntrackAnchor(self, inst)
		end)
	)

	for _, inst in ipairs(CollectionService:GetTagged(ClientVfxMountManager.TAG_ANCHOR)) do
		TrackAnchor(self, inst)
	end

	return self
end

function ClientVfxMountManager.SetAnchorActive(_self: Manager, anchor: Instance, active: boolean): ()
	anchor:SetAttribute(ClientVfxMountManager.ATTR_VFX_ACTIVE, active)
end

function ClientVfxMountManager.GetMountedInstances(self: Manager, anchor: Instance): { Instance }?
	local entry = self.entries[anchor]
	return if entry then entry.mounted else nil
end

function ClientVfxMountManager.Destroy(self: Manager): ()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, conn in ipairs(self.globalConns) do
		conn:Disconnect()
	end
	table.clear(self.globalConns)

	local tracked: { Instance } = {}
	for anchor in self.entries do
		table.insert(tracked, anchor)
	end
	for _, anchor in ipairs(tracked) do
		UntrackAnchor(self, anchor)
	end
end

return ClientVfxMountManager
