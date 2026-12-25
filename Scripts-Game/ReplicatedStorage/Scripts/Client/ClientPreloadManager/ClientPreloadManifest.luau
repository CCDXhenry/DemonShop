-- 客户端资产预加载与预热清单：按优先级分档集中声明业务资源规则，供调度层统一收集。
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Scripts.Shared.GameConfig)
local GameData = require(ReplicatedStorage.Scripts.Shared.GameData)
local ModelTemplates = require(ReplicatedStorage.Scripts.Shared.ModelTemplates)
local TotemConfig = require(ReplicatedStorage.Scripts.Shared.RuneTotemConfig)

local Manifest = {}

export type UnitWarmupKind = "Model" | "Effect" | "Sky"
export type UriKind = "Image" | "Decal" | "Animation" | "Sound"

export type TreeEntry = {
	root: Instance,
	priority: number,
	groups: { string }?,
	filter: ((Instance) -> boolean)?,
	warmupKind: UnitWarmupKind?,
}

export type UriEntry = {
	uri: string,
	kind: UriKind,
	priority: number,
	groups: { string }?,
	sourcePath: string?,
}

export type Bundle = {
	trees: { TreeEntry },
	uris: { UriEntry },
}

type ScopedRule = {
	name: string,
	groups: { string }?,
}

type UriRule = {
	uri: string,
	groups: { string }?,
}

type CompiledRule = {
	priority: number,
	groups: { string }?,
}

Manifest.Priority = {
	Critical = 1, -- P1 首屏核心：进场立即可见/播放
	High = 2, -- P2 常用功能：交互、商店、加工等高频切换模块
	Normal = 3, -- P3 兜底延迟：其余未命中目录节点及高阶装备
}

Manifest.Groups = {
	Shop = "Shop",
	Processing = "Processing",
	EquipmentPrefix = "Equipment:",
}

Manifest.IgnoredUi = {
	ScreenLayoutGuideFrame = true,
}

local function BuildCriticalCharacters(): { string }
	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, entry in GameData.GetAllWhiteBodies() do
		if entry.model ~= "" and not seen[entry.model] then
			seen[entry.model] = true
			table.insert(list, entry.model)
		end
	end
	return list
end

-- 按优先级分档集中声明所有业务资产规则；未命中 Critical/High 的目录节点自动落入 Normal 兜底。
Manifest.Tiers = {
	Critical = {
		characters = BuildCriticalCharacters(),
		effects = { "Bullet1", "Bullet2", "LivingOrganismImpact", "NonLivingThingImpact" },
		ui = {
			{ name = "GameScreenGui" },
			{ name = "PersonalHudFrame" },
			{ name = "TargetGui" },
			{ name = "WorldInteractionPrompt" },
			{ name = "GamePlayerHeadGui" },
		} :: { ScopedRule },
		sounds = {
			{ name = "UIClick" },
			{ name = "UIInteractConfirm" },
			{ name = "ToolEquip" },
			{ name = "ToolUnequip" },
			{ name = "UIOpen" },
			{ name = "UIClose" },
			{ name = "BGM" },
			{ name = "AttackSwing" },
			{ name = "HitImpact" },
			{ name = "BodyStun" },
			{ name = "ExplosionSound" },
		} :: { ScopedRule },
		animations = {
			Config.Assets.Animations.R15.WeaponSlash,
			Config.Assets.Animations.R15.BodyCarry,
			Config.Assets.Animations.R15.ClerkCarry,
			Config.Assets.Animations.R15.Idle,
			Config.Assets.Animations.R15.Walk,
			Config.Assets.Animations.R15.Run,
			Config.Assets.Animations.R15.HitStagger,
			Config.Assets.Animations.R6.Idle,
			Config.Assets.Animations.R6.RestAlert,
			Config.Assets.Animations.R6.Walk,
			Config.Assets.Animations.R6.ToolHold,
			Config.Assets.Animations.R6.ToolSlash,
			Config.Assets.Animations.R6.BodyCarry,
			Config.Assets.Animations.R6.BruteRest,
		},
		configSounds = {
			Config.Assets.Sounds.WeaponSlash,
		},
		configImages = {
			-- 常驻被动 Buff HUD 图标
			{ uri = "rbxassetid://138072742205915" },
			{ uri = "rbxassetid://88813927619308" },
		} :: { UriRule },
	},
	High = {
		-- 街道可选动作后台预热，不阻塞首屏和交互。
		animations = {
			Config.Assets.Animations.R15.SurpriseRise,
			Config.Assets.Animations.R15.CowerLoop,
			Config.Assets.Animations.R15.SitExit,
			Config.Assets.Animations.R15.SocialWave,
			Config.Assets.Animations.R15.LimpRun,
			Config.Assets.Animations.R15.IdleStretch,
			Config.Assets.Animations.R15.IdleAdjustCoat,
			Config.Assets.Animations.R15.WitnessStepBack,
			Config.Assets.Animations.R15.LeanWall,
			Config.Assets.Animations.R15.SitBench,
			Config.Assets.Animations.R15.InspectShop,
			Config.Assets.Animations.R15.SocialChat,
			Config.Assets.Animations.R15.InteractVending,
			Config.Assets.Animations.R15.SitEnter,
			Config.Assets.Animations.R15.ZombieIdle1,
			Config.Assets.Animations.R15.ZombieIdle2,
			Config.Assets.Animations.R15.ZombieIdle3,
			Config.Assets.Animations.R15.ZombieWalk1,
			Config.Assets.Animations.R15.ZombieWalk2,
			Config.Assets.Animations.R15.ZombieWalk3,
			Config.Assets.Animations.R15.ZombieRun1,
		},
		effects = {
			"ThrowAim",
			"ExplosionEffect",
			"BulletIce",
			"BulletFire2",
			"BulletLightningWithPiercement",
			"IonCannon3",
			"ChainLightning1",
			"ChainLightning2",
			"ChainLightning3",
			"PlayerOverloadEffect",
		},
		ui = {
			{ name = "PersonalShopFrame", groups = { Manifest.Groups.Shop } },
			{ name = "BruteShopFrame", groups = { Manifest.Groups.Shop } },
			{ name = "PaintFaceGui", groups = { Manifest.Groups.Processing } },
			{ name = "PaintCellFrame", groups = { Manifest.Groups.Processing } },
			{ name = "PaintRuneImage", groups = { Manifest.Groups.Processing } },
			{ name = "PaintRitual", groups = { Manifest.Groups.Processing } },
		} :: { ScopedRule },
		sounds = {
			{ name = "BodyPickup" },
			{ name = "BodyDrop" },
			{ name = "PotionPickup" },
			{ name = "PaintComplete", groups = { Manifest.Groups.Processing } },
			{ name = "PaintStroke", groups = { Manifest.Groups.Processing } },
			{ name = "PaintWhisper", groups = { Manifest.Groups.Processing } },
			{ name = "PoolRetrieve", groups = { Manifest.Groups.Processing } },
			{ name = "PoolDeposit", groups = { Manifest.Groups.Processing } },
			{ name = "AltarLoop", groups = { Manifest.Groups.Processing } },
			{ name = "AltarComplete", groups = { Manifest.Groups.Processing } },
			{ name = "AltarPlace", groups = { Manifest.Groups.Processing } },
			{ name = "CoinReward", groups = { Manifest.Groups.Processing } },
		} :: { ScopedRule },
		paintingFaces = { "Painting", "PaintingPanic", "PaintingNumb" },
		configImages = {
			{ uri = Config.Assets.Icons.Potion, groups = { Manifest.Groups.EquipmentPrefix .. "Potion" } },
			{ uri = Config.Assets.Icons.StarLit, groups = { Manifest.Groups.Shop } },
			{ uri = Config.Assets.Icons.StarEmpty, groups = { Manifest.Groups.Shop } },
			{ uri = Config.Assets.Icons.StarSpark, groups = { Manifest.Groups.Shop } },
			-- 随身商店画笔皮肤图标
			{ uri = "rbxassetid://118323335608246", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://87799771525900", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://129481996027233", groups = { Manifest.Groups.Shop } },
			-- 永久商店商品图标（与 P1 重复项会自动去重并保留 P1）
			{ uri = "rbxassetid://88813927619308", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://138072742205915", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://123970560332014", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://84143860639238", groups = { Manifest.Groups.Shop } },
			{ uri = "rbxassetid://114993430318504", groups = { Manifest.Groups.Shop } },
			-- 升级反馈发光贴图
			{ uri = "rbxassetid://138956535013725", groups = { Manifest.Groups.Shop } },
		} :: { UriRule },
	},
}

local function BuildPriorityIndex(tierList: { { priority: number, names: { string } } }): { [string]: number }
	local index: { [string]: number } = {}
	for _, tier in tierList do
		for _, name in tier.names do
			index[name] = tier.priority
		end
	end
	return index
end

local function BuildScopedIndex(tierList: { { priority: number, entries: { ScopedRule } } }): { [string]: CompiledRule }
	local index: { [string]: CompiledRule } = {}
	for _, tier in tierList do
		for _, entry in tier.entries do
			index[entry.name] = {
				priority = tier.priority,
				groups = entry.groups,
			}
		end
	end
	return index
end

local function BuildNameSet(names: { string }): { [string]: boolean }
	local set: { [string]: boolean } = {}
	for _, name in names do
		set[name] = true
	end
	return set
end

local characterPriority = BuildPriorityIndex({
	{ priority = Manifest.Priority.Critical, names = Manifest.Tiers.Critical.characters },
})

local effectPriority = BuildPriorityIndex({
	{ priority = Manifest.Priority.Critical, names = Manifest.Tiers.Critical.effects },
	{ priority = Manifest.Priority.High, names = Manifest.Tiers.High.effects },
})

local uiRules = BuildScopedIndex({
	{ priority = Manifest.Priority.Critical, entries = Manifest.Tiers.Critical.ui },
	{ priority = Manifest.Priority.High, entries = Manifest.Tiers.High.ui },
})

local soundRules = BuildScopedIndex({
	{ priority = Manifest.Priority.Critical, entries = Manifest.Tiers.Critical.sounds },
	{ priority = Manifest.Priority.High, entries = Manifest.Tiers.High.sounds },
})

local paintingFaceSet = BuildNameSet(Manifest.Tiers.High.paintingFaces)

local function SkipLayoutGuide(node: Instance): boolean
	return not Manifest.IgnoredUi[node.Name]
end

local function ResolveModelWarmupKind(root: Instance): UnitWarmupKind?
	if not (root:IsA("Model") or root:IsA("Tool") or root:IsA("BasePart") or root:IsA("Attachment")) then
		return nil
	end
	for _, node in root:GetDescendants() do
		if node:IsA("ParticleEmitter") or node:IsA("Beam") or node:IsA("Trail") then
			return "Effect" :: UnitWarmupKind
		end
	end
	return "Model" :: UnitWarmupKind
end

local function ResolveModelRule(category: string, name: string, starterWeapon: string): (number, { string }?)
	if category == "Weapons" or category == "CarryRigs" then
		local priority = if name == starterWeapon then Manifest.Priority.Critical else Manifest.Priority.High
		return priority, { Manifest.Groups.Shop, Manifest.Groups.EquipmentPrefix .. name }
	elseif category == "Effects" then
		local priority = effectPriority[name] or Manifest.Priority.Normal
		return priority, { Manifest.Groups.EquipmentPrefix .. name }
	elseif category == "Items" then
		return Manifest.Priority.High, { Manifest.Groups.EquipmentPrefix .. name }
	elseif category == "Previews" then
		return Manifest.Priority.High, { Manifest.Groups.Shop }
	elseif category == "Characters" then
		return characterPriority[name] or Manifest.Priority.Normal, nil
	end
	return Manifest.Priority.Normal, nil
end

local function AddModelTemplates(bundle: Bundle): ()
	local starterWeapon = GameData.GetWeaponByLevel(1).model
	for _, category in ModelTemplates.Categories do
		local folder = ModelTemplates.GetCategory(category :: ModelTemplates.Category)
		if not folder or not folder.Archivable then
			continue
		end
		for _, root in folder:GetChildren() do
			if not root.Archivable then
				continue
			end
			local priority, groups = ResolveModelRule(category, root.Name, starterWeapon)
			if category == "Characters" then
				local baseTex = root:GetAttribute("PaintBaseTexture")
				if type(baseTex) == "string" and baseTex ~= "" then
					table.insert(bundle.uris, {
						uri = baseTex,
						kind = "Image",
						priority = Manifest.Priority.Critical,
						groups = { Manifest.Groups.Processing },
						sourcePath = root:GetFullName() .. " [Attribute: PaintBaseTexture]",
					})
				end
			end
			table.insert(bundle.trees, {
				root = root,
				priority = priority,
				groups = groups,
				warmupKind = ResolveModelWarmupKind(root),
			})
		end
	end
end

local function AddUiTemplates(bundle: Bundle): ()
	local ui = ReplicatedStorage:FindFirstChild("UI")
	if not ui then
		return
	end
	for _, root in ui:GetChildren() do
		if Manifest.IgnoredUi[root.Name] then
			continue
		end
		local rule = uiRules[root.Name]
		table.insert(bundle.trees, {
			root = root,
			priority = if rule then rule.priority else Manifest.Priority.Normal,
			groups = if rule then rule.groups else nil,
			filter = SkipLayoutGuide,
		})
	end
end

local function AddSounds(bundle: Bundle): ()
	local sounds = ReplicatedStorage:FindFirstChild("Sounds")
	if sounds then
		for _, root in sounds:GetDescendants() do
			if root:IsA("Sound") then
				local rule = soundRules[root.Name]
				table.insert(bundle.trees, {
					root = root,
					priority = if rule then rule.priority else Manifest.Priority.Normal,
					groups = if rule then rule.groups else nil,
				})
			end
		end
	end
	if Config.System.BGMTemplate ~= "" then
		for _, name in { Config.System.BGMTemplate, Config.System.NightBGMTemplate, Config.System.PaintBGMTemplate } do
			if name ~= "" then
				local root = SoundService:FindFirstChild(name)
				if root and root:IsA("Sound") and root.SoundId ~= "" then
					table.insert(bundle.trees, { root = root, priority = Manifest.Priority.Critical })
				end
			end
		end
	end
	local bgmFolder = SoundService:FindFirstChild("BGM")
	local openingBgm = if bgmFolder then bgmFolder:FindFirstChild("OpeningBGM", true) else nil
	if openingBgm and openingBgm:IsA("Sound") and openingBgm.SoundId ~= "" then
		table.insert(bundle.trees, { root = openingBgm, priority = Manifest.Priority.Critical })
	end
end

local function AddSkies(bundle: Bundle): ()
	for _, root in Lighting:GetChildren() do
		if root:IsA("Sky") and root.Archivable then
			table.insert(bundle.trees, {
				root = root,
				priority = Manifest.Priority.Critical,
				warmupKind = "Sky",
			})
		end
	end
end

local function AddConfigAssets(bundle: Bundle): ()
	table.insert(bundle.uris, {
		uri = Config.Horror.WallRitual.MonsterBSummon.AnimationId,
		kind = "Animation",
		priority = Manifest.Priority.High,
	})
	local faces = Config.Npc.Face.Textures :: { [string]: string }?
	if faces then
		for key, uri in faces do
			local isPainting = paintingFaceSet[key] == true
			table.insert(bundle.uris, {
				uri = uri,
				kind = "Decal",
				priority = if isPainting then Manifest.Priority.High else Manifest.Priority.Critical,
				groups = if isPainting then { Manifest.Groups.Processing } else nil,
			})
		end
	end

	for _, uri in Manifest.Tiers.Critical.animations do
		if uri ~= "" then
			table.insert(bundle.uris, {
				uri = uri,
				kind = "Animation",
				priority = Manifest.Priority.Critical,
			})
		end
	end

	for _, uri in Manifest.Tiers.High.animations do
		if uri ~= "" then
			table.insert(bundle.uris, { uri = uri, kind = "Animation", priority = Manifest.Priority.High })
		end
	end

	for _, uri in Manifest.Tiers.Critical.configSounds do
		if uri ~= "" then
			table.insert(bundle.uris, {
				uri = uri,
				kind = "Sound",
				priority = Manifest.Priority.Critical,
			})
		end
	end

	for _, item in Manifest.Tiers.Critical.configImages do
		if item.uri ~= "" then
			table.insert(bundle.uris, {
				uri = item.uri,
				kind = "Image",
				priority = Manifest.Priority.Critical,
				groups = item.groups,
			})
		end
	end

	for _, item in Manifest.Tiers.High.configImages do
		if item.uri ~= "" then
			table.insert(bundle.uris, {
				uri = item.uri,
				kind = "Image",
				priority = Manifest.Priority.High,
				groups = item.groups,
			})
		end
	end

	for _, totem in TotemConfig.GetAll() do
		table.insert(bundle.uris, {
			uri = totem.maskTextureUri,
			kind = "Image",
			priority = Manifest.Priority.Critical,
			groups = { Manifest.Groups.Processing },
		})
	end

	local hpCfg = Config.PlayerHealthBar
	for _, uri in { hpCfg.BarImageHigh, hpCfg.BarImageMedium, hpCfg.BarImageLow } do
		if uri ~= "" then
			table.insert(bundle.uris, {
				uri = uri,
				kind = "Image",
				priority = Manifest.Priority.Critical,
			})
		end
	end

	-- 恐怖事件 HUD 图标（一楼怪物 A、楼下 5 阶段事件卡及纯 2D 外层圆形箭头指引）
	for _, uri in {
		"rbxassetid://125823120305631",
		"rbxassetid://101868192295474",
		"rbxassetid://110243012577481",
		"rbxassetid://95303758206925",
		"rbxassetid://100224465851967",
		"rbxassetid://80333521810363",
		"rbxassetid://108492612819322",
	} do
		table.insert(bundle.uris, {
			uri = uri,
			kind = "Image",
			priority = Manifest.Priority.High,
		})
	end
end

local function AddCatalogAssets(bundle: Bundle): ()
	local shopGroup = { Manifest.Groups.Shop }
	for _, weapon in GameData.GetAllWeapons() do
		local weaponPriority = if weapon.level == 1 then Manifest.Priority.Critical else Manifest.Priority.Normal
		local weaponGroups = { Manifest.Groups.EquipmentPrefix .. weapon.model }
		if weapon.idleAnim ~= "" then
			table.insert(bundle.uris, {
				uri = weapon.idleAnim,
				kind = "Animation",
				priority = weaponPriority,
				groups = weaponGroups,
			})
		end
		if weapon.shootAnim ~= "" then
			table.insert(bundle.uris, {
				uri = weapon.shootAnim,
				kind = "Animation",
				priority = weaponPriority,
				groups = weaponGroups,
			})
		end
		if weapon.equipSound ~= "" then
			table.insert(bundle.uris, {
				uri = weapon.equipSound,
				kind = "Sound",
				priority = weaponPriority,
				groups = weaponGroups,
			})
		end
		for _, soundUri in weapon.shootSounds do
			if soundUri ~= "" then
				table.insert(bundle.uris, {
					uri = soundUri,
					kind = "Sound",
					priority = weaponPriority,
					groups = weaponGroups,
				})
			end
		end
		table.insert(bundle.uris, {
			uri = weapon.icon,
			kind = "Image",
			priority = Manifest.Priority.High,
			groups = shopGroup,
		})
	end

	for _, carryTool in GameData.GetAllCarryTools() do
		table.insert(bundle.uris, {
			uri = carryTool.icon,
			kind = "Image",
			priority = Manifest.Priority.High,
			groups = shopGroup,
		})
	end
end

function Manifest.Collect(): Bundle
	local bundle: Bundle = {
		trees = {},
		uris = {},
	}
	AddUiTemplates(bundle)
	AddConfigAssets(bundle)
	AddCatalogAssets(bundle)
	AddModelTemplates(bundle)
	AddSounds(bundle)
	AddSkies(bundle)
	return bundle
end

return Manifest
