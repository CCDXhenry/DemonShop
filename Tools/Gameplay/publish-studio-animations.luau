-- Studio 动画批量发布与版本覆盖工具：经 Studio MCP execute_luau 将 KeyframeSequence 直接发布为 Roblox 动画资源
--!strict

local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")

local DEFAULT_GROUP_ID = 33977495

export type CreatorKind = "Group" | "User"

export type PublishOptions = {
	creatorType: CreatorKind?,
	creatorId: number?,
	description: string?,
	existingAssetIds: { [string]: number | string }?,
	targetAnimationsFolder: Instance?,
}

export type PublishResultItem = {
	name: string,
	mode: "create" | "update",
	assetId: number?,
	uri: string?,
	version: number?,
	ok: boolean,
	detail: string,
}

local function ParseAssetId(raw: (number | string)?): number?
	if type(raw) == "number" then
		if raw > 0 then
			return math.floor(raw)
		end
		return nil
	end
	if type(raw) == "string" then
		local digits = string.match(raw, "%d+")
		if digits then
			local n = tonumber(digits)
			if n and n > 0 then
				return math.floor(n)
			end
		end
	end
	return nil
end

local function BuildRequestParams(name: string, options: PublishOptions?): { [string]: any }
	local opts: PublishOptions = options or {}
	local params: { [string]: any } = {
		Name = name,
		Description = opts.description or "Published from DemonShop Studio tooling",
	}
	local creatorType: CreatorKind = opts.creatorType or "Group"
	if creatorType == "Group" then
		params.CreatorType = Enum.AssetCreatorType.Group
		params.CreatorId = opts.creatorId or DEFAULT_GROUP_ID
	elseif opts.creatorId and opts.creatorId > 0 then
		params.CreatorType = Enum.AssetCreatorType.User
		params.CreatorId = opts.creatorId
	end
	return params
end

local function WriteTargetAnimation(folder: Instance, animName: string, uri: string): ()
	local existing = folder:FindFirstChild(animName)
	if existing and existing:IsA("Animation") then
		existing.AnimationId = uri
		return
	end
	if existing then
		existing:Destroy()
	end
	local anim = Instance.new("Animation")
	anim.Name = animName
	anim.AnimationId = uri
	anim.Parent = folder
end

local function PublishSingleSequence(seq: KeyframeSequence, options: PublishOptions?): PublishResultItem
	local opts: PublishOptions = options or {}
	local existingMap = opts.existingAssetIds
	local existingId = if existingMap then ParseAssetId(existingMap[seq.Name]) else nil
	local req = BuildRequestParams(seq.Name, opts)

	if existingId then
		local ok, result, versionOrErr = pcall(function(): (Enum.CreateAssetResult, any)
			return (AssetService :: any):CreateAssetVersionAsync(seq, Enum.AssetType.Animation, existingId, req)
		end)
		if ok and result == Enum.CreateAssetResult.Success then
			local uri = "rbxassetid://" .. tostring(existingId)
			if opts.targetAnimationsFolder then
				WriteTargetAnimation(opts.targetAnimationsFolder, seq.Name, uri)
			end
			return {
				name = seq.Name,
				mode = "update",
				assetId = existingId,
				uri = uri,
				version = if type(versionOrErr) == "number" then versionOrErr else nil,
				ok = true,
				detail = "Updated to version " .. tostring(versionOrErr),
			}
		end
		return {
			name = seq.Name,
			mode = "update",
			assetId = existingId,
			uri = nil,
			version = nil,
			ok = false,
			detail = string.format("result=%s err=%s", tostring(result), tostring(versionOrErr)),
		}
	end

	local ok, result, idOrErr = pcall(function(): (Enum.CreateAssetResult, any)
		return (AssetService :: any):CreateAssetAsync(seq, Enum.AssetType.Animation, req)
	end)
	if ok and result == Enum.CreateAssetResult.Success and type(idOrErr) == "number" then
		local uri = "rbxassetid://" .. tostring(idOrErr)
		if opts.targetAnimationsFolder then
			WriteTargetAnimation(opts.targetAnimationsFolder, seq.Name, uri)
		end
		return {
			name = seq.Name,
			mode = "create",
			assetId = idOrErr,
			uri = uri,
			version = 1,
			ok = true,
			detail = "Created " .. uri,
		}
	end
	return {
		name = seq.Name,
		mode = "create",
		assetId = nil,
		uri = nil,
		version = nil,
		ok = false,
		detail = string.format("result=%s err=%s", tostring(result), tostring(idOrErr)),
	}
end

local function PublishAnimations(container: Instance, options: PublishOptions?): ({ [string]: string }, { PublishResultItem })
	local uriMap: { [string]: string } = {}
	local items: { PublishResultItem } = {}
	local sequences: { KeyframeSequence } = {}

	if container:IsA("KeyframeSequence") then
		table.insert(sequences, container)
	else
		for _, child in container:GetChildren() do
			if child:IsA("KeyframeSequence") then
				table.insert(sequences, child)
			end
		end
		table.sort(sequences, function(a: KeyframeSequence, b: KeyframeSequence): boolean
			return a.Name < b.Name
		end)
	end

	for _, seq in sequences do
		local item = PublishSingleSequence(seq, options)
		table.insert(items, item)
		if item.ok and item.uri then
			uriMap[item.name] = item.uri
		end
	end

	return uriMap, items
end

local function FormatSummary(uriMap: { [string]: string }, items: { PublishResultItem }): string
	return HttpService:JSONEncode({
		uris = uriMap,
		results = items,
	})
end

return {
	DEFAULT_GROUP_ID = DEFAULT_GROUP_ID,
	PublishSingleSequence = PublishSingleSequence,
	PublishAnimations = PublishAnimations,
	FormatSummary = FormatSummary,
}
