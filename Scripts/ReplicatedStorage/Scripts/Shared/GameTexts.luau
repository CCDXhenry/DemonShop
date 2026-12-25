-- 加工多语言文案：业务分组、TextId 查询、插件扁平采集及旧通知解析
--!strict
export type TextId = "NightFog" | "NightInside" | "NightStay" | "NightMonsterAvoid" | "NightSeal" | "NightWipe" | "NightAlive" | "NightSmash" | "NpcBubbleChatAlt" | "NpcBubbleGreetAlt" | "NpcBubbleChat" | "NpcBubbleChatReply" | "NpcBubbleGreet" | "NpcBubbleInspect" | "NpcBubbleWitness" | "NpcBubbleWitnessCarry" | "NpcBubbleHit" | "NpcBubbleHitSeat" | "NpcBubbleLimp" | "NpcBubbleNight" | "NpcBubbleRecognizeHit" | "NpcBubbleRecognizeWitness" | "NpcBubbleNoticeWeapon" | "NpcBubbleExcuseMe" | "NpcBubbleBlockedShrug" | "NpcBubbleApologize" | "NpcBubbleHighFive" | "NpcBubbleHandshake" | "NpcBubbleDirections" | "NpcBubbleVendingTap" | "NpcBubbleDozeWake" | "NpcBubbleWaitPeer" | "NpcBubbleSharedLook" | "PaintBubbleStage1_1" | "PaintBubbleStage1_2" | "PaintBubbleStage1_3" | "PaintBubbleStage1_4" | "PaintBubbleStage2_1" | "PaintBubbleStage2_2" | "PaintBubbleStage2_3" | "PaintBubbleStage2_4" | "PaintBubbleStage3_1" | "PaintBubbleStage3_2" | "PaintBubbleStage3_3" | "PaintBubbleStage3_4" | "PaintBubbleSilent" | "FinaleReplay" | "FinaleExit" | "FinaleHide" | "FinalePreview" | "FinaleTitle" | "FinaleVoice" | "OpeningTitle" | "OpeningVoice" | "OpeningVoice1" | "OpeningVoice2" | "OpeningSkip" | "PreloadLoadingWorld" | "PreloadSyncingProfile" | "PreloadLoadingAssets" | "PreloadReady" | "PreloadTip01" | "PreloadTip02" | "PreloadTip03" | "ShopTitle" | "ShopAbilities" | "ShopTools" | "ShopBrushes" | "ShopBrushDescDefault1" | "ShopBrushDescDefault2" | "ShopBrushDescBloodMoon1" | "ShopBrushDescBloodMoon2" | "ShopBrushDescMasterAbyss1" | "ShopBrushDescMasterAbyss2" | "ShopRuneRange" | "ShopRunes" | "ShopSales" | "ShopSprint" | "ShopStamina" | "ShopAutoShoot" | "ShopEquipped" | "ShopMax" | "ShopPrice" | "ShopNotEnoughCash" | "ShopRuneRangeCompare" | "ShopRuneRangeValue" | "ShopRuneCompare" | "ShopRuneValue" | "ShopSellCompare" | "ShopSellValue" | "ShopCurrentWeapon" | "ShopNextWeapon" | "ShopNextWeaponStat" | "ShopCurrentCarry" | "ShopNextCarry" | "ShopNextCarryStat" | "ShopWeaponMelee" | "ShopWeaponPistol" | "ShopWeaponShotgun" | "ShopWeaponRifle" | "ShopWeaponMachineGun" | "ShopWeaponGrenadeLauncher" | "ShopWeaponGatling" | "BruteShopTitle" | "BruteShopTab1" | "BruteShopTab2" | "BruteShopLocked" | "BruteShopUnlockFirst" | "ToolbarPotion" | "ToolbarReviveTalisman" | "PromptPickUp" | "PromptPool" | "PromptTable" | "PromptAltar" | "PromptShelf" | "PromptSigil" | "PromptBody" | "PromptPotion" | "PromptOffer" | "PromptChute" | "PromptChuteLanding" | "PromptAutoOutput" | "PromptAutoShelf" | "PromptTouchHold" | "PromptTouchTap" | "DepositBodies" | "TakeChuteBody" | "TakeAutoRuneBody" | "CollectAutoPotion" | "TakePotion" | "TakeRuneBody" | "TakeBody" | "PotionReady" | "AltarWorking" | "ReturnTable" | "FetchPool" | "StunNpc" | "PoolUnfinishedOnly" | "StoreBody" | "TakeSharedBody" | "PoolEmpty" | "TableOtherPainter" | "TableOccupied" | "PlaceBody" | "TableNeedsBody" | "CollectRuneBody" | "ContinuePainting" | "FetchAndPaint" | "TableEmpty" | "ShelfFull" | "AltarBusy" | "InsertRuneBody" | "AltarNeedsRuneBody" | "HandsFullHint" | "CollectPotion" | "NoPotion" | "OfferPotion" | "EquipPotion" | "BringPotion" | "CarryBody" | "ChuteLocked" | "ChuteUnfinishedOnly" | "ChuteNeedsBody" | "ChuteEmpty" | "AutoOutputEmpty" | "NoAutoPotion" | "TableInUse" | "NoEnabledRuneTotem" | "StoreUnfinished" | "PoolFull" | "PoolIsEmpty" | "TableIsOccupied" | "BringUnfinished" | "BringStunned" | "AltarOccupied" | "AltarNeedsCompleted" | "HandsFull" | "CarryLimitUpgrade" | "PotionsNotReady" | "BringPotionSigil" | "CustomerNotReady" | "CoinLimit" | "RuneComplete" | "StationChanged" | "StationTooFar" | "ItemChanged" | "ItemUnavailable" | "PaintOutOfSequence" | "PaintRateExceeded" | "InvalidPaintPart" | "PaintVersionMismatch" | "PaintRejected" | "InvalidVisualSegment" | "DuplicateVisualSegment" | "SegmentOriginChanged" | "PaintBudgetReached" | "Coins" | "Stock" | "AltarCountdown" | "AltarShelfFull" | "CityPopulation" | "CarryingPotion" | "CarryingRuneBody" | "CarryingBody" | "CarryingBodies" | "HandsEmpty" | "Painting" | "PaintingFlat" | "PaintAssistFill" | "PaintAssistSweep" | "PaintAssistConfirm" | "PaintFlipped" | "TakeTableBody" | "ExitPaint" | "ExitPaintPc" | "ThrowAim" | "ThrowDirect" | "HolsterToThrow" | "TargetStunned" | "HitCount" | "StunnedCarry" | "CoinsAwarded" | "FacilityUnlocked" | "PaintSyncFailed" | "PaintSurfaceUnavailable" | "PaintSegmentLimit" | "UnknownNotice" | "PadPrereqNone" | "PadPrereqUnlocked" | "PadPrereqRequires" | "PadPrice" | "HorrorDayLabel" | "HorrorNightLabel" | "HorrorDawnBlocked" | "HorrorBlockedPrefix" | "HorrorBlockWallRitual" | "HorrorBlockMonsterB" | "HorrorBlockMutatingCorpse" | "HorrorBlockMonsterEgg" | "HorrorBlockMonsterC" | "HorrorNightBegin" | "HorrorSurvivalDay" | "HorrorSurvivalComplete" | "HorrorSurvivalGoal" | "HorrorSurvivalDayMain" | "HorrorSurvivalCompleteMain" | "HorrorDawnArrive" | "HorrorFogCleared" | "HorrorFogWarn" | "HorrorFogApproach" | "HorrorFogChase" | "HorrorFogDangerSafe" | "HorrorFogDangerWarn" | "HorrorFogDangerApproach" | "HorrorFogDangerChase" | "HorrorFogDangerResetting" | "HorrorFogSpotted" | "HorrorMonsterAEnraged" | "HorrorWallPromptAction" | "HorrorWallPromptObject" | "HorrorWallPersistentAlert" | "HorrorWallLockHint" | "HorrorWallCleared" | "HorrorWallSummon" | "HorrorEggMutating" | "HorrorEggSpawned" | "HorrorEggPersistentAlert" | "HorrorEggDanger" | "HorrorEggBroken" | "HorrorEggHatched" | "HorrorRespawnTitle" | "HorrorRespawnCountdown" | "ReviveTalismanDesc" | "ReviveTalismanConfirm" | "ReviveTalismanDecline" | "HorrorWipeBanner" | "HorrorWipeResetting" | "HorrorSpectatingPlayer" | "HorrorSpectateNoTarget" | "HorrorSpectateRespawnShort" | "HorrorSpectatePrev" | "HorrorSpectateNext" | "HorrorMonsterA" | "HorrorMonsterAPersistentAlert" | "HorrorMonsterB" | "HorrorMonsterC" | "HorrorMonsterEgg" | "HorrorHudWallRitual" | "HorrorHudMonsterB" | "HorrorHudMutating" | "HorrorHudCocooning" | "HorrorHudMonsterEgg" | "HorrorHudMonsterC" | "HorrorHudDawnBlockedWrap" | "HorrorSoulSearchOpen" | "LobbyWaitingForPlayers" | "LobbyCreatingTeam" | "LobbyStartCountdown" | "LobbyFriendsOnlyTag" | "LobbyTeamFull" | "LobbyNotFriend" | "LobbyInTeamStatus" | "LobbyTeleporting" | "LobbyCreateCountdown" | "GameWaitingForTeam" | "GameReturningToLobby" | "ReconnectDayTag" | "ReconnectCoinsTag" | "ReconnectTimerTag" | "ReconnectLookupFailed" | "ReconnectTeleportFailed" | "ReconnectJoining" | "ReconnectRetryButton" | "ReconnectRejoinButton" | "ReconnectAbandonedNotice" | "ReconnectExpiredNotice" | "ReconnectBlockedTeamZone" | "ReconnectMaxDiamonds" | "ReconnectAbandonDiamonds" | "ReconnectAbandonZero" | "ReconnectAbandonedClaimedNotice" | "ReconnectExpiredClaimedNotice" | "PermShopPriceTag" | "PermShopOrigPriceTag" | "PermShopBuyAction" | "PermShopStandBuyAction" | "PermShopGiftAction" | "PermShopGiftModeOn" | "PermShopGiftModeOff" | "PermShopOwnedTag" | "PermShopNotOwnedTag" | "PermShopCrossMatchTag" | "PermShopTalismanStock" | "PermShopGiftTargetEmpty" | "PermShopVisibleState" | "PermShopHiddenState" | "PermShopShowAction" | "PermShopHideAction" | "PermShopLockedState" | "PermShopEquippedState" | "PermShopEquipAction" | "PermShopNoOtherPlayers" | "PermShopGiftNoticeReceived" | "PermShopGiftNoticeSent" | "PermShopGiftUnavailable" | "PermItemName_PERM01" | "PermItemSlot_PERM01" | "PermItemDesc_PERM01" | "PermItemName_PERM02" | "PermItemSlot_PERM02" | "PermItemDesc_PERM02" | "PermItemName_PERM03" | "PermItemSlot_PERM03" | "PermItemDesc_PERM03" | "PermItemName_PERM04" | "PermItemSlot_PERM04" | "PermItemDesc_PERM04" | "PermItemName_PERM05" | "PermItemSlot_PERM05" | "PermItemDesc_PERM05" | "PermBrushName_Default" | "PermBrushName_BloodMoon" | "PermBrushName_MasterAbyss" | "TutorialStepPoolPickUp" | "TutorialStepEquipWeapon" | "TutorialStep1Stun" | "TutorialStep2PickUp" | "TutorialStep3CarryToTable" | "TutorialStep3NeedBody" | "TutorialStep4FinishPaint" | "TutorialStep5WaitAltar" | "TutorialStep5CollectPotion" | "TutorialStep6SubmitPotion" | "TutorialStep7OpenPersonalShop" | "TutorialStepUpgradeWeapon" | "TutorialStepUpgradeCarryTool" | "TutorialStepUnlockFastChute" | "SettlementVictoryTitle" | "SettlementDefeatTitle" | "SettlementPersonalDefeatTitle" | "SettlementDaysLabel" | "SettlementDaysValue" | "SettlementTimeLabel" | "SettlementProducedLabel" | "SettlementProducedValue" | "SettlementTeammatesTitle" | "SettlementAddFriend" | "SettlementAlreadyFriend" | "SettlementRequestSent" | "SettlementReturnLobby" | "SettlementRematch" | "SettlementRematchSolo" | "SettlementCancelVote" | "SettlementVoteCount" | "SettlementVoteCountTimer" | "SettlementResetting" | "SettlementResetFailed" | "SettlementDiamondEarned" | "SettlementDiamondSyncing" | "SettlementDiamondSyncFailed" | "SettlementDiamondRetry" | "SettlementFallbackPlayerName" | "LobbyPermanentUpgradeBtn" | "PermUpgradeTitle" | "PermUpgradeFooterHint" | "PermUpgradeName_startingCoins" | "PermUpgradeName_brushSpeed" | "PermUpgradeName_bonusDamage" | "PermUpgradeMaxed" | "PermUpgradeEffectCoinsCompare" | "PermUpgradeEffectCoinsMax" | "PermUpgradeEffectPercentCompare" | "PermUpgradeEffectPercentMax" | "PermUpgradeNeedMore" | "PermUpgradeSuccess" | "PermUpgradeSyncing" | "PermUpgradeErrorGeneric" | "PermUpgradePendingClaimed" | "PermUpgradeBillboardSubtitle" | "PermUpgradePromptAction" | "PersonalShopBillboardTitle" | "PersonalShopBillboardSubtitle" | "ShopBillboardUpgradeAvailable" | "BruteShopBillboardSubtitle"
export type Description = { textId: TextId, args: {string}?, argTextIds: {[number]: TextId}?, argSources: {[number]: string}? }
export type Entry = { source: string, key: string }
export type NoticeTone = "Default" | "Blocked" | "Success"

-- 常规 UI 模板位于 ReplicatedStorage.UI；进场加载模板位于 ReplicatedFirst.PreloadSystem。
-- WorldInteractionPrompt 为 ProximityPrompt 模板，运行时克隆到工位锚点或物品模型，使用 Roblox 原生提示界面。
local GameTexts = {
	NpcBubbles = {
		NpcBubbleChatAlt = {source = "Long shift?", key = "NpcBubble.ChatAlt"},
		NpcBubbleGreetAlt = {source = "Morning!", key = "NpcBubble.GreetAlt"},
		NpcBubbleChat = {source = "Busy night...", key = "NpcBubble.Chat"},
		NpcBubbleChatReply = {source = "Always is.", key = "NpcBubble.ChatReply"},
		NpcBubbleGreet = {source = "Hey!", key = "NpcBubble.Greet"},
		NpcBubbleInspect = {source = "Sold out?!", key = "NpcBubble.Inspect"},
		NpcBubbleWitness = {source = "Not again!", key = "NpcBubble.Witness"},
		NpcBubbleWitnessCarry = {source = "There he goes...", key = "NpcBubble.WitnessCarry"},
		NpcBubbleHit = {source = "Ow!", key = "NpcBubble.Hit"},
		NpcBubbleHitSeat = {source = "I just sat down!", key = "NpcBubble.HitSeat"},
		NpcBubbleLimp = {source = "My knees!", key = "NpcBubble.Limp"},
		NpcBubbleNight = {source = "Time to go.", key = "NpcBubble.Night"},
		NpcBubbleRecognizeHit = {source = "You again?!", key = "NpcBubble.RecognizeHit"},
		NpcBubbleRecognizeWitness = {source = "Stay back...", key = "NpcBubble.RecognizeWitness"},
		NpcBubbleNoticeWeapon = {source = "Easy with that!", key = "NpcBubble.NoticeWeapon"},
		NpcBubbleExcuseMe = {source = "Excuse me!", key = "NpcBubble.ExcuseMe"},
		NpcBubbleBlockedShrug = {source = "Mind moving?", key = "NpcBubble.BlockedShrug"},
		NpcBubbleApologize = {source = "Sorry!", key = "NpcBubble.Apologize"},
		NpcBubbleHighFive = {source = "Nice!", key = "NpcBubble.HighFive"},
		NpcBubbleHandshake = {source = "Good to see you.", key = "NpcBubble.Handshake"},
		NpcBubbleDirections = {source = "That way.", key = "NpcBubble.Directions"},
		NpcBubbleVendingTap = {source = "Come on...", key = "NpcBubble.VendingTap"},
		NpcBubbleDozeWake = {source = "Huh? Oh!", key = "NpcBubble.DozeWake"},
		NpcBubbleWaitPeer = {source = "Over here!", key = "NpcBubble.WaitPeer"},
		NpcBubbleSharedLook = {source = "Whoa, look!", key = "NpcBubble.SharedLook"},
		PaintBubbleStage1_1 = {source = "Hey, stop that!", key = "PaintBubble.Stage1_1"},
		PaintBubbleStage1_2 = {source = "What are you drawing?!", key = "PaintBubble.Stage1_2"},
		PaintBubbleStage1_3 = {source = "Wait—that tickles—no, it burns!", key = "PaintBubble.Stage1_3"},
		PaintBubbleStage1_4 = {source = "Let me go!", key = "PaintBubble.Stage1_4"},
		PaintBubbleStage2_1 = {source = "P-please... stop...", key = "PaintBubble.Stage2_1"},
		PaintBubbleStage2_2 = {source = "Why... can't I move...", key = "PaintBubble.Stage2_2"},
		PaintBubbleStage2_3 = {source = "My head... feels heavy...", key = "PaintBubble.Stage2_3"},
		PaintBubbleStage2_4 = {source = "No... not the runes...", key = "PaintBubble.Stage2_4"},
		PaintBubbleStage3_1 = {source = "So... cold...", key = "PaintBubble.Stage3_1"},
		PaintBubbleStage3_2 = {source = "Who... am I...", key = "PaintBubble.Stage3_2"},
		PaintBubbleStage3_3 = {source = "Can't... speak...", key = "PaintBubble.Stage3_3"},
		PaintBubbleStage3_4 = {source = "M-mm...", key = "PaintBubble.Stage3_4"},
		PaintBubbleSilent = {source = "......", key = "PaintBubble.Silent"},
	},
	Opening = {
		FinaleReplay = {source = "Replay", key = "Finale.Replay"},
		FinaleExit = {source = "Exit", key = "Finale.Exit"},
		FinaleHide = {source = "Hide", key = "Finale.Hide"},
		FinalePreview = {source = "Preview Finale", key = "Finale.Preview"},
		FinaleTitle = {source = "You're free!", key = "Finale.Title"},
		FinaleVoice = {source = "No! That's mine!", key = "Finale.Voice"},
		OpeningSkip = {source = "SKIP", key = "Opening.Skip"},
		OpeningTitle = {source = "Survive 7 Days and Find Your Souls", key = "Opening.Title"},
		OpeningVoice = {source = "Take your time, all of you, and keep working for me. Survive seven days... until you find your souls.", key = "Opening.Voice"},
		OpeningVoice1 = {source = "Take your time, all of you, and keep working for me.", key = "Opening.Voice1"},
		OpeningVoice2 = {source = "Survive seven days... until you find your souls.", key = "Opening.Voice2"},
	},
	Preload = {
		PreloadLoadingWorld = { source = "LOADING THE DISTRICT...", key = "Preload.LoadingWorld" },
		PreloadSyncingProfile = { source = "SYNCING YOUR PROFILE...", key = "Preload.SyncingProfile" },
		PreloadLoadingAssets = { source = "LOADING ESSENTIAL ASSETS...", key = "Preload.LoadingAssets" },
		PreloadReady = { source = "ENTERING THE DISTRICT...", key = "Preload.Ready" },
		PreloadTip01 = { source = "Your souls are all hidden in the same ragdoll. Start by stunning a ragdoll on the street.", key = "Preload.Tip01" },
		PreloadTip02 = { source = "Paint runes on a ragdoll at the Rune Table, then use the Soul Cauldron to turn it into a Soul Stone.", key = "Preload.Tip02" },
		PreloadTip03 = { source = "Take the Soul Stones to the Summoning Circle and sell them to a customer.", key = "Preload.Tip03" },
	},
	Prompts = {
		PromptPickUp = { source = "Pick Up", key = "" }, -- 用途：拾取地面物品或已击晕布娃娃的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		PromptPool = { source = "Ragdoll Cage", key = "" }, -- 用途：存放池的交互对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptTable = { source = "Rune Table", key = "" }, -- 用途：画符工作台的交互对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptAltar = { source = "Soul Cauldron", key = "" }, -- 用途：转化祭坛的交互对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptShelf = { source = "Soul Stone Rack", key = "" }, -- 用途：药水架的交互对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptSigil = { source = "Summoning Circle", key = "" }, -- 用途：召唤法阵的交互对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptBody = { source = "Ragdoll", key = "" }, -- 用途：可搬运布娃娃的对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptPotion = { source = "Soul Stone", key = "" }, -- 用途：可拾取药水的对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptOffer = { source = "Sell", key = "" }, -- 用途：向召唤法阵提交药水的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		PromptChute = { source = "Express Chute", key = "" }, -- 用途：快速通道井口的对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptChuteLanding = { source = "Chute Landing", key = "" }, -- 用途：地下快速通道缓冲垫的对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptAutoOutput = { source = "Auto Rune Table Output", key = "" }, -- 用途：中间装置的自动符文白膜取料提示对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		PromptAutoShelf = { source = "Auto Soul Stone Rack", key = "" }, -- 用途：自动药水暂存架的对象名称；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ObjectText
		DepositBodies = { source = "Drop In", key = "" }, -- 用途：向快速通道井口整批倒入未画符白膜的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		TakeChuteBody = { source = "Take", key = "" }, -- 用途：从快速通道缓冲垫取走白膜的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		TakeAutoRuneBody = { source = "Take", key = "" }, -- 用途：从自动符文台出料断点垫取走已画符白膜的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		CollectAutoPotion = { source = "Collect", key = "" }, -- 用途：从自动药水架领走全部自动药水的动作；UI：ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		PromptTouchHold = { source = "HOLD", key = "Prompt.TouchHold" }, -- 用途：第一人称触控端长按交互圆形按钮中心文案
		PromptTouchTap = { source = "TAP", key = "Prompt.TouchTap" }, -- 用途：第一人称触控端点击交互圆形按钮中心文案
	},
	Guidance = {
		TakePotion = { source = "Sell Soul Stones at the Summoning Circle (+{1} Cash)", key = "Processing.TakePotion" }, -- 用途：携带药水时引导前往召唤法阵；{1} 为提交奖励金币；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		TakeRuneBody = { source = "Put the runed ragdoll in the Soul Cauldron", key = "" }, -- 用途：携带完成画符的布娃娃时引导前往祭坛；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		TakeBody = { source = "Take the ragdoll to the Rune Table or Ragdoll Cage in the basement", key = "" }, -- 用途：携带未完成布娃娃时引导前往楼下工作台或存放池；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		HolsterToThrow = { source = "Put your weapon away before throwing", key = "" }, -- 用途：肩扛白膜且手持武器时提示先收回武器；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ThrowAim = { source = "Hold the left mouse button to aim, then release to throw", key = "" }, -- 用途：肩扛白膜时提示按住左键瞄准后松手丢出；移动端使用同位置的丢置摇杆；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ThrowDirect = { source = "Left-click to throw", key = "" }, -- 用途：关闭抛物线预览时肩扛白膜提示直接点击丢出；移动端点击丢置按钮；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		PotionReady = { source = "Soul Stones are ready! Collect them from the rack.", key = "" }, -- 用途：成品架有药水时引导领取；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		AltarWorking = { source = "A Soul Stone is forming in the cauldron. Watch the timer.", key = "" }, -- 用途：祭坛转化中引导查看倒计时；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ReturnTable = { source = "Return to the Rune Table to finish painting or take the ragdoll", key = "" }, -- 用途：工作台有布娃娃时引导返回继续绘制或取走；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		FetchPool = { source = "You can take ragdolls from the cage directly at the Rune Table", key = "" }, -- 用途：共享池有库存时提示通过工作台取出布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		StunNpc = { source = "Stun a ragdoll", key = "" }, -- 引导玩家用当前武器击晕白色 NPC
		TutorialStepPoolPickUp = { source = "Pick up a ragdoll from the Ragdoll Cage", key = "" }, -- 新手引导优先步骤：存放池有白膜时优先引导去存放池拾取；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStepEquipWeapon = { source = "Equip your weapon", key = "" }, -- 新手引导前置提示：引导攻击街道白膜但未装备武器时提示先拿出武器；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep1Stun = { source = "Stun a ragdoll on the street", key = "" }, -- 新手引导第1步：击晕街道白膜 NPC；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep2PickUp = { source = "Pick up the stunned ragdoll", key = "" }, -- 新手引导第2步：拾取已击晕白膜；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep3CarryToTable = { source = "Bring the ragdoll to the Rune Table in the basement", key = "" }, -- 新手引导第3步：携带白膜前往画符台开始画符；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep3NeedBody = { source = "Pick up a ragdoll and take it to the Rune Table", key = "" }, -- 新手引导第3步防卡死兜底：丢失白膜时重新拾取；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep4FinishPaint = { source = "Finish painting the runes on the ragdoll", key = "" }, -- 新手引导第4步：完成画符；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep5WaitAltar = { source = "Wait for a Soul Stone to form in the Soul Cauldron", key = "" }, -- 新手引导第5步：等待祭坛转化药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep5CollectPotion = { source = "Collect Soul Stones from the rack", key = "" }, -- 新手引导第5步：从药水架领取成品药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep6SubmitPotion = { source = "Sell Soul Stones at the Summoning Circle for Cash", key = "" }, -- 新手引导第6步：前往召唤法阵提交药水换金币；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStep7OpenPersonalShop = { source = "Open the Personal Shop to view upgrades", key = "" }, -- 新手引导第7步：前往并打开个人升级商店；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStepUpgradeWeapon = { source = "Upgrade your Weapon at the Personal Shop", key = "" }, -- 新手升级引导：钱够时引导前往个人商店升级武器；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStepUpgradeCarryTool = { source = "Upgrade your Carry Rig at the Personal Shop", key = "" }, -- 新手升级引导：钱够时引导前往个人商店升级背包；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
		TutorialStepUnlockFastChute = { source = "Unlock the Fast Drop Chute", key = "" }, -- 新手升级引导：钱够时引导前往解锁快速通道；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.TutorialGuideText
	},
	Interactions = {
		PoolUnfinishedOnly = { source = "The cage only accepts ragdolls with unfinished or missing runes.", key = "" }, -- 用途：解释存放池仅接收未完成布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		StoreBody = { source = "Store", key = "" }, -- 用途：提示将未完成布娃娃存入共享池；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		TakeSharedBody = { source = "Take", key = "WorldPrompt.TakeFromCage" }, -- 用途：提示取出共享池中的首个布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		PoolEmpty = { source = "The cage is empty. Bring a ragdoll first.", key = "" }, -- 用途：共享池为空时引导先带来布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		TableOtherPainter = { source = "A teammate is painting. Please wait.", key = "" }, -- 用途：其他玩家正在绘制时说明工作台被占用；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		TableOccupied = { source = "There's already a ragdoll on the Rune Table. Put down what you're carrying first.", key = "" }, -- 用途：携物靠近已占用工作台时提示先放下物品；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		PlaceBody = { source = "Place", key = "" }, -- 用途：提示将未完成布娃娃放到工作台；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		TableNeedsBody = { source = "Place a ragdoll that still needs runes.", key = "" }, -- 用途：说明工作台需要未完成布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		CollectRuneBody = { source = "Take", key = "" }, -- 用途：提示从工作台领取完成画符的布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		ContinuePainting = { source = "Resume Painting", key = "" }, -- 用途：提示继续绘制工作台上的布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		FetchAndPaint = { source = "Start Painting", key = "" }, -- 用途：工作台空闲且池有库存时提示取出并绘制；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		TableEmpty = { source = "The Rune Table is empty. Bring a ragdoll first.", key = "" }, -- 用途：工作台及共享池均无布娃娃时引导带来布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ShelfFull = { source = "The rack is full. Collect the Soul Stones first.", key = "" }, -- 用途：祭坛占用且药水架已满时引导领取药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		AltarBusy = { source = "A Soul Stone is forming in the cauldron. Please wait.", key = "" }, -- 用途：祭坛转化中提示等待；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		InsertRuneBody = { source = "Drop In", key = "" }, -- 用途：提示将完成画符的布娃娃投入祭坛；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		AltarNeedsRuneBody = { source = "Finish painting the runes before putting the ragdoll in the Soul Cauldron.", key = "" }, -- 用途：解释祭坛需要完成画符的布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		HandsFullHint = { source = "Free up your hands first.", key = "" }, -- 用途：携物靠近药水架时提示先腾出双手；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		CollectPotion = { source = "Collect", key = "" }, -- 用途：提示从药水架领取成品药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText、ReplicatedStorage.UI.WorldInteractionPrompt.ActionText
		NoPotion = { source = "No Soul Stones yet. Make one in the Soul Cauldron first.", key = "" }, -- 用途：药水架为空时引导先使用祭坛；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		OfferPotion = { source = "Sell (+{1} Cash)", key = "Processing.OfferPotion" }, -- 用途：提交药水的收益提示；{1} 为奖励金币；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		EquipPotion = { source = "Equip a Soul Stone to sell it.", key = "" }, -- 用途：提交药水前提示先装备药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		BringPotion = { source = "Come back with a Soul Stone.", key = "" }, -- 用途：未携药水靠近召唤法阵时引导带来药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		CarryBody = { source = "Pick Up", key = "WorldPrompt.CarryRagdoll" }, -- 用途：靠近可搬运布娃娃时显示肩扛引导；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ChuteLocked = { source = "Unlock the Express Chute first.", key = "" }, -- 用途：快速通道未解锁时的井口提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ChuteUnfinishedOnly = { source = "Only unmarked ragdolls can go down the Express Chute.", key = "" }, -- 用途：快速通道仅接收未画符白膜时的提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ChuteNeedsBody = { source = "Bring an unmarked ragdoll to the Express Chute.", key = "" }, -- 用途：空手靠近快速通道井口时的引导；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		ChuteEmpty = { source = "No ragdolls at the Chute Landing.", key = "" }, -- 用途：快速通道落料垫为空时的提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		AutoOutputEmpty = { source = "No runed ragdolls ready yet.", key = "" }, -- 用途：自动符文台出料断点垫为空时的提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		NoAutoPotion = { source = "No Soul Stones on the auto rack yet.", key = "" }, -- 用途：自动药水架为空时的提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
	},
	Hud = {
		Coins = { source = "{1}", key = "Processing.Coins" }, -- 金币胶囊只显示余额数字。
		Stock = { source = "Cage {1}  |  Soul Stones {2}", key = "Processing.Stock" }, -- 用途：状态栏显示共享库存；{1} 为池内数量，{2} 为药水数量；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.StockText
		AltarCountdown = { source = "Cauldron {1}s  |  Soul Stones {2}", key = "Processing.AltarCountdown" }, -- 用途：显示转化进度；{1} 为剩余秒数，{2} 为药水数量；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.StockText
		AltarShelfFull = { source = "The Soul Cauldron is ready. Make room on the Soul Stone Rack first.", key = "" }, -- 用途：转化结束但药水架已满时显示阻塞状态；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.StockText
		CarryingPotion = { source = "Carrying Soul Stones", key = "" }, -- 用途：状态栏显示正在携带药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.CarryText
		CarryingRuneBody = { source = "Carrying a runed ragdoll", key = "" }, -- 用途：状态栏显示正在携带完成画符的布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.CarryText
		CarryingBody = { source = "Carrying a ragdoll", key = "" }, -- 用途：状态栏显示正在携带未完成布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.CarryText
		CarryingBodies = { source = "Carrying {1}/{2} ragdolls", key = "Processing.CarryingBodies" }, -- 用途：显示携带总量和当前搬运上限；{1} 为具数，{2} 为上限；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.CarryText
		HandsEmpty = { source = "Hands free", key = "" }, -- 用途：状态栏显示双手空闲；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.StatusFrame.CarryText
		Painting = { source = "Hold and drag to rotate the ragdoll and paint runes", key = "" }, -- 用途：绘制模式下提示按住拖动旋转白膜并自动连续涂画；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		PaintingFlat = { source = "Hold and drag to paint runes on the ragdoll", key = "" }, -- 用途：非旋转绘制模式下提示按住拖动在躯体上绘制符文；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		PaintAssistFill = { source = "Paint over the glowing areas", key = "" },
		PaintAssistSweep = { source = "Finish painting the remaining glowing areas", key = "" },
		PaintAssistConfirm = { source = "Checking runes…", key = "" },
		TakeTableBody = { source = "Take", key = "" }, -- 用途：空手靠近已占用工作台时按 Q 取回台上的身体；没有对应屏幕按钮
		ExitPaint = { source = "EXIT", key = "" }, -- 用途：画符或墙壁法阵模式下移动端退出按钮文案；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.ExitPaintButton.LabelText
		ExitPaintPc = { source = "EXIT [X]", key = "" }, -- 用途：画符或墙壁法阵模式下 PC 端退出按钮文案（含 X 键提示）；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.ExitPaintButton.LabelText
		ToolbarPotion = { source = "{1} x{2}", key = "Processing.ToolbarPotion" }, -- 用途：底部工具栏显示药水名称与堆叠数；{1} 为晶石名称，{2} 为当前堆叠数量；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.BottomButtonsFrame.ToolButton.ToolNameText
		ToolbarReviveTalisman = { source = "Talisman x{1}", key = "Toolbar.ReviveTalisman" }, -- 用途：底部工具栏显示替身护符名称与堆叠数；{1} 为当前护符库存数量；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.BottomButtonsFrame.ToolButton.ToolNameText
		CityPopulation = { source = "City Population: {1}/{2}", key = "Hud.CityPopulation" }, -- 用途：玩家位于一楼时顶部居中显示城市剩余人口；{1} 为当前剩余人口，{2} 为初始总人口；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.CityPopulationFrame.PopulationText
	},
	Combat = {
		TargetStunned = { source = "Stunned", key = "" }, -- 用途：击晕状态文案；头顶标牌在击晕后直接隐藏，不再显示这段文字
		HitCount = { source = "HIT {1} / {2}", key = "Processing.HitCount" }, -- 用途：命中通知显示击打进度；{1} 为已命中次数，{2} 为击晕所需次数；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		StunnedCarry = { source = "Ragdoll stunned! Pick it up now.", key = "" }, -- 用途：击晕成功后通知玩家搬运布娃娃，同时兼容旧通知文本；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
	},
	Notices = {
		NoEnabledRuneTotem = { source = "No rune designs are enabled.", key = "" }, -- 用途：手动画符随机池为空且无法续画。
		TableInUse = { source = "The table is in use.", key = "" }, -- 用途：操作失败通知：工作台正被使用；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		StoreUnfinished = { source = "Only ragdolls that still need runes can go here.", key = "" }, -- 用途：存放失败通知：存放池仅接收未完成布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PoolFull = { source = "The Ragdoll Cage is full.", key = "" }, -- 用途：存放失败通知及靠近满池的引导：共享池已满；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText、ReplicatedStorage.UI.GameScreenGui.CenterFrame.HintText
		PoolIsEmpty = { source = "The Ragdoll Cage is empty.", key = "" }, -- 用途：取出失败通知：共享池为空；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		TableIsOccupied = { source = "The table is occupied.", key = "" }, -- 用途：放置失败通知：工作台已被占用；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		BringUnfinished = { source = "Bring a ragdoll that still needs runes.", key = "" }, -- 用途：放置失败通知：需要未完成布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		BringStunned = { source = "Bring a stunned ragdoll or restock the Ragdoll Cage.", key = "" }, -- 用途：开始绘制失败通知：需要击晕的布娃娃或共享池库存；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		AltarOccupied = { source = "The Soul Cauldron is occupied.", key = "" }, -- 用途：转化失败通知：祭坛已被占用；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		AltarNeedsCompleted = { source = "Only fully runed ragdolls can go in the Soul Cauldron.", key = "" }, -- 用途：转化失败通知：需要完成画符的布娃娃；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		HandsFull = { source = "Your hands are full.", key = "" }, -- 用途：拾取失败通知：双手已有携带物；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		CarryLimitUpgrade = { source = "Upgrade to carry more ragdolls!", key = "" }, -- 用途：搬运工具未满级且达到当前搬运上限时的拾取失败通知；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PotionsNotReady = { source = "No Soul Stones are ready.", key = "" }, -- 用途：领取失败通知：没有成品药水；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		BringPotionSigil = { source = "Take the Soul Stones to the Summoning Circle.", key = "" }, -- 用途：提交失败通知：需要将药水带到召唤法阵；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		CustomerNotReady = { source = "Wait for the next customer", key = "" }, -- 用途：提交失败通知：当前客人已离开或尚未就位，需等待下一位客人；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		CoinLimit = { source = "Cash limit reached.", key = "" }, -- 用途：提交失败通知：金币已达到上限；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		RuneComplete = { source = "Runes complete! The ragdoll is flying to the Soul Cauldron.", key = "" }, -- 用途：画符完成通知：白膜飞向祭坛；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		StationChanged = { source = "Station changed. Try interacting again.", key = "" }, -- 用途：交互失效通知：工位版本变化，需要重新操作；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		StationTooFar = { source = "Move closer to the station and try again.", key = "" }, -- 用途：超出工位交互距离时提醒玩家靠近重试；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		ItemChanged = { source = "Item changed or was taken. Choose it again.", key = "" }, -- 用途：物品交互失效通知：状态变化或已被取走；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		ItemUnavailable = { source = "This item is occupied or cannot be carried yet.", key = "" }, -- 用途：拾取失败通知：物品被占用或尚不可搬运；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintOutOfSequence = { source = "Paint batch out of sequence.", key = "" }, -- 用途：绘制上传失败通知：批次序号不连续；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintRateExceeded = { source = "Paint upload rate exceeded.", key = "" }, -- 用途：绘制上传失败通知：上传频率超过限制；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		InvalidPaintPart = { source = "Invalid paint ragdoll part.", key = "" }, -- 用途：绘制上传失败通知：身体部位不合法；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintVersionMismatch = { source = "Paint surface version mismatch.", key = "" }, -- 用途：绘制上传失败通知：绘制表面版本不一致；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintRejected = { source = "Paint upload rejected.", key = "" }, -- 用途：绘制上传失败通知：服务端拒绝该批笔迹；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		InvalidVisualSegment = { source = "Invalid visual segment.", key = "" }, -- 用途：笔迹同步失败通知：可视笔段数据不合法；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		DuplicateVisualSegment = { source = "Duplicate visual segment in batch.", key = "" }, -- 用途：笔迹同步失败通知：批次包含重复笔段；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		SegmentOriginChanged = { source = "Segment origin changed.", key = "" }, -- 用途：笔迹同步失败通知：笔段起点发生变化；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintBudgetReached = { source = "Paint segment budget reached.", key = "" }, -- 用途：绘制上传失败通知：服务端笔段预算耗尽；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		CoinsAwarded = { source = "+{1} CASH", key = "Processing.CoinsAwarded" }, -- 用途：提交药水成功后显示所得金币；{1} 为奖励数量；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		FacilityUnlocked = { source = "{1} UNLOCKED {2}", key = "Processing.FacilityUnlocked" }, -- 用途：全房广播玩家解锁自动化设施横幅；{1} 为玩家名，{2} 为设施名；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintSyncFailed = { source = "Paint sync failed. Please reconnect.", key = "" }, -- 用途：笔迹同步失败且无具体原因时提示重新连接；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintSurfaceUnavailable = { source = "PAINT SURFACE UNAVAILABLE. PLEASE TRY AGAIN.", key = "" }, -- 用途：进入绘制失败时提示绘制表面不可用；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintSegmentLimit = { source = "PAINT SEGMENT LIMIT REACHED", key = "" }, -- 用途：本地笔迹数量达到上限时提示停止追加；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		PaintFlipped = { source = "50% complete — Flipping the ragdoll over", key = "" }, -- 用途：进度达到 50% 自动翻面白膜时的提示文案；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
		UnknownNotice = { source = "Unable to complete this action. Please try again.", key = "" }, -- 用途：未知通知或未知文案 ID 的统一失败回退提示；UI：ReplicatedStorage.UI.GameScreenGui.CenterFrame.NoticeText
	},
	Automation = {
		PadPrereqNone = { source = "PRE-REQ: NONE", key = "" }, -- 用途：无前置条件解锁底盘的前置状态标签；UI：Workspace.NeonContractDistrict.AutomationLine.UnlockPads.<Pad>.GuiAnchor.PadGui.CardFrame.PrereqText
		PadPrereqUnlocked = { source = "PRE-REQ: UNLOCKED", key = "" }, -- 用途：前置设施已解锁时显示的前置状态标签；UI：Workspace.NeonContractDistrict.AutomationLine.UnlockPads.<Pad>.GuiAnchor.PadGui.CardFrame.PrereqText
		PadPrereqRequires = { source = "REQUIRES: {1}", key = "Processing.PadPrereqRequires" }, -- 用途：前置未解锁时提示需先解锁的目标设施；{1} 为前置设施名称；UI：Workspace.NeonContractDistrict.AutomationLine.UnlockPads.<Pad>.GuiAnchor.PadGui.CardFrame.PrereqText
		PadPrice = { source = "{1} CASH", key = "Processing.PadPrice" }, -- 用途：解锁底盘价格胶囊文本；{1} 为格式化金币数值；UI：Workspace.NeonContractDistrict.AutomationLine.UnlockPads.<Pad>.GuiAnchor.PadGui.CardFrame.PriceFrame.PriceText
	},
	PersonalShop = {
		ShopTitle = { source = "SHOP", key = "" },
		ShopAbilities = { source = "ABILITY UPGRADES", key = "" },
		ShopTools = { source = "TOOL EVOLUTION", key = "" },
		ShopBrushes = { source = "BRUSHES", key = "" },
		ShopBrushDescDefault1 = { source = "STANDARD RUNE BRUSH", key = "" },
		ShopBrushDescDefault2 = { source = "DEFAULT APPEARANCE", key = "" },
		ShopBrushDescBloodMoon1 = { source = "STARTER BOX BUNDLE", key = "" },
		ShopBrushDescBloodMoon2 = { source = "+60 CASH • SKIN • 2 TALISMANS", key = "" },
		ShopBrushDescMasterAbyss1 = { source = "+1 RUNE BATCH SLOT", key = "" },
		ShopBrushDescMasterAbyss2 = { source = "+30% NIGHT ERASE • +35% RADIUS", key = "" },
		ShopRuneRange = { source = "RUNE RANGE", key = "" },
		ShopRunes = { source = "RUNE BATCH", key = "" },
		ShopSales = { source = "SALE BONUS", key = "" },
		ShopSprint = { source = "SPRINT", key = "" },
		ShopStamina = { source = "STAMINA", key = "" },
		ShopAutoShoot = { source = "AUTO", key = "" },
		ShopEquipped = { source = "EQUIPPED", key = "" },
		ShopMax = { source = "MAX", key = "" },
		ShopPrice = { source = "{1}", key = "Processing.ShopPrice" },
		ShopNotEnoughCash = { source = "Not enough Cash", key = "" }, -- 用途：商店金币不足点击购买时的漂屏提示；UI：ReplicatedStorage.UI.GameScreenGui.OverlayCanvas.FloatingToastText
		ShopRuneRangeCompare = { source = "+{1}% → +{2}%", key = "Processing.ShopRuneRangeCompare" },
		ShopRuneRangeValue = { source = "+{1}%", key = "Processing.ShopRuneRangeValue" },
		ShopRuneCompare = { source = "{1} → {2} ragdolls", key = "Processing.ShopRuneCompare" },
		ShopRuneValue = { source = "{1} ragdolls", key = "Processing.ShopRuneValue" },
		ShopSellCompare = { source = "+{1}% → +{2}%", key = "Processing.ShopSellCompare" },
		ShopSellValue = { source = "+{1}%", key = "Processing.ShopSellValue" },
		ShopCurrentWeapon = { source = "{1} DPS", key = "Processing.ShopCurrentWeapon" },
		ShopNextWeapon = { source = "NEXT: {1} | {2} DPS", key = "Processing.ShopNextWeapon" },
		ShopNextWeaponStat = { source = "NEXT: {1} DPS", key = "Processing.ShopNextWeaponStat" },
		ShopCurrentCarry = { source = "HOLDS {1}", key = "Processing.ShopCurrentCarry" },
		ShopNextCarry = { source = "NEXT: {1} | HOLDS {2}", key = "Processing.ShopNextCarry" },
		ShopNextCarryStat = { source = "NEXT: HOLDS {1}", key = "Processing.ShopNextCarryStat" },
		ShopWeaponMelee = { source = "MELEE", key = "" },
		ShopWeaponPistol = { source = "PISTOL", key = "" },
		ShopWeaponShotgun = { source = "SHOTGUN", key = "" },
		ShopWeaponRifle = { source = "RIFLE", key = "" },
		ShopWeaponMachineGun = { source = "MG", key = "" },
		ShopWeaponGrenadeLauncher = { source = "GRENADE", key = "" },
		ShopWeaponGatling = { source = "GATLING", key = "" },
		PersonalShopBillboardTitle = { source = "PERSONAL SHOP", key = "Processing.PersonalShopBillboardTitle" }, -- 用途：游戏内个人商店 3D 标牌主标题；UI：ReplicatedStorage.UI.ShopBillboardGui.CardFrame.TextContainer.TitleText
		PersonalShopBillboardSubtitle = { source = "Upgrade Abilities & Tools", key = "Processing.PersonalShopBillboardSubtitle" }, -- 用途：游戏内个人商店 3D 标牌副标题；UI：ReplicatedStorage.UI.ShopBillboardGui.CardFrame.TextContainer.SubtitleText
		ShopBillboardUpgradeAvailable = { source = "UPGRADE AVAILABLE", key = "Processing.ShopBillboardUpgradeAvailable" }, -- 用途：商店 3D 标牌有可购升级时的状态徽章文案；UI：ReplicatedStorage.UI.ShopBillboardGui.CardFrame.StatusBadge.BadgeText
	},
	BruteShop = {
		BruteShopTitle = { source = "BRUTE SHOP", key = "" },
		BruteShopTab1 = { source = "BRUTE #1", key = "" },
		BruteShopTab2 = { source = "BRUTE #2", key = "" },
		BruteShopLocked = { source = "LOCKED", key = "" },
		BruteShopUnlockFirst = { source = "UNLOCK BRUTE FIRST", key = "" },
		BruteShopBillboardSubtitle = { source = "Upgrade Brute Weapons & Carry", key = "Processing.BruteShopBillboardSubtitle" }, -- 用途：游戏内打手商店 3D 标牌副标题；UI：ReplicatedStorage.UI.ShopBillboardGui.CardFrame.TextContainer.SubtitleText
	},
	Horror = {
		HorrorDayLabel = { source = "DAY {1}  •  {2}", key = "Horror.DayLabel" },
		HorrorNightLabel = { source = "NIGHT {1}  •  {2}", key = "Horror.NightLabel" },
		HorrorDawnBlocked = { source = "NIGHT {1}  •  DAWN BLOCKED", key = "Horror.DawnBlocked" },
		HorrorBlockedPrefix = { source = "BLOCKED: {1}", key = "Horror.BlockedPrefix" },
		HorrorBlockWallRitual = { source = "WALL SIGIL", key = "Horror.BlockWallRitual" },
		HorrorBlockMonsterB = { source = "RITUAL FIEND", key = "Horror.BlockMonsterB" },
		HorrorBlockMutatingCorpse = { source = "Mutated Ragdoll", key = "Horror.BlockMutatingCorpse" },
		HorrorBlockMonsterEgg = { source = "MONSTER EGG", key = "Horror.BlockMonsterEgg" },
		HorrorBlockMonsterC = { source = "ABYSSAL HATCHLING", key = "Horror.BlockMonsterC" },
		HorrorNightBegin = { source = "NIGHT FALLS — FOG COVERS THE FIRST FLOOR", key = "Horror.NightBegin" },
		HorrorSurvivalDay = { source = "Survive 7 Days • Day {1}/7", key = "Horror.SurvivalDay" },
		HorrorSurvivalComplete = { source = "You survived 7 days!", key = "Horror.SurvivalComplete" },
		HorrorSurvivalGoal = { source = "Survive 7 Days", key = "Horror.SurvivalGoal" },
		HorrorSurvivalDayMain = { source = "Day {1}/7", key = "Horror.SurvivalDayMain" },
		HorrorSurvivalCompleteMain = { source = "You survived 7 days!", key = "Horror.SurvivalCompleteMain" },
		HorrorDawnArrive = { source = "DAWN BREAKS — THE FOG DISSIPATES", key = "Horror.DawnArrive" },
		HorrorFogCleared = { source = "FOG MONSTER SLAIN — FIRST FLOOR CLEAR TONIGHT", key = "Horror.FogCleared" },
		HorrorFogWarn = { source = "Danger is closing in! Hide in the basement until the alert clears.", key = "Horror.FogWarn" },
		HorrorFogApproach = { source = "SOMETHING IN THE FOG IS APPROACHING!", key = "Horror.FogApproach" },
		HorrorFogChase = { source = "Hurry through the front door on the ground floor!", key = "Horror.FogChaseEnterDoor" },
		HorrorFogDangerSafe = { source = "FOG DANGER  {1}%", key = "Horror.FogDangerSafe" },
		HorrorFogDangerWarn = { source = "STALKER SENSING  {1}%", key = "Horror.FogDangerWarn" },
		HorrorFogDangerApproach = { source = "STALKER CLOSING IN  {1}%", key = "Horror.FogDangerApproach" },
		HorrorFogDangerChase = { source = "HUNTED!  {1}%", key = "Horror.FogDangerChase" },
		HorrorFogDangerResetting = { source = "SAFE ZONE — RESETTING IN {1}s", key = "Horror.FogDangerResetting" },
		HorrorFogSpotted = { source = "SPOTTED BY FOG STALKER!", key = "Horror.FogSpotted" },
		HorrorMonsterAEnraged = { source = "FOG STALKER ENRAGED!", key = "Horror.MonsterAEnraged" },
		HorrorWallPromptAction = { source = "Erase", key = "Horror.WallPromptAction" },
		HorrorWallPromptObject = { source = "Wall Summoning Sigil", key = "Horror.WallPromptObject" },
		HorrorWallPersistentAlert = { source = "Clear the Sigil Now!", key = "Horror.WallPersistentAlert" }, -- 用途：法阵激活期间画面中上方常驻危机提醒条文案
		HorrorWallLockHint = { source = "Hold and drag to erase the glowing sigil. Select Exit to leave.", key = "Horror.WallLockHint" },
		HorrorWallCleared = { source = "WALL SIGIL BANISHED!", key = "Horror.WallCleared" },
		HorrorWallSummon = { source = "SIGIL COMPLETE — BASEMENT STALKER SUMMONED!", key = "Horror.WallSummon" },
		NightFog = { source = "It hunts in the fog.", key = "Horror.NightFog" },
		NightInside = { source = "Get inside! Now!", key = "Horror.NightInside" },
		NightStay = { source = "Stay inside!", key = "Horror.NightStay" },
		NightMonsterAvoid = { source = "The night beast is loose... don't let it catch you!", key = "Horror.NightMonsterAvoid" }, -- 用途：怪物 A 入夜演出第二段龙头警告字幕与配音键
		NightSeal = { source = "That seal is summoning a monster!", key = "Horror.NightSeal" },
		NightWipe = { source = "Wipe it off!", key = "Horror.NightWipe" },
		NightAlive = { source = "It's alive...", key = "Horror.NightAlive" },
		NightSmash = { source = "Smash it before it hatches!", key = "Horror.NightSmash" },
		HorrorEggMutating = { source = "A ragdoll mutated and broke out of its cage!", key = "Horror.EggMutating" },
		HorrorEggSpawned = { source = "MONSTER EGG SPAWNED — DESTROY IT BEFORE IT HATCHES!", key = "Horror.EggSpawned" },
		HorrorEggPersistentAlert = { source = "Destroy the Monster Egg!", key = "Horror.EggPersistentAlert" }, -- 用途：怪物蛋生成可攻击期间画面中上方常驻危机提醒条文案
		HorrorEggDanger = { source = "EGG HATCHING SOON! ({1}s)", key = "Horror.EggDanger" },
		HorrorEggBroken = { source = "MONSTER EGG DESTROYED!", key = "Horror.EggBroken" },
		HorrorEggHatched = { source = "THE EGG HATCHED — ALL FLOORS COMPROMISED!", key = "Horror.EggHatched" },
		HorrorRespawnTitle = { source = "FALLEN IN THE DARK", key = "Horror.RespawnTitle" },
		HorrorRespawnCountdown = { source = "RESPAWNING IN BASEMENT: {1}s", key = "Horror.RespawnCountdown" },
		ReviveTalismanDesc = { source = "Revive on the spot with {1}s invulnerability", key = "Horror.ReviveTalismanDesc" }, -- 用途：替身护符复活弹窗效果说明；{1} 为无敌秒数
		ReviveTalismanConfirm = { source = "REVIVE NOW", key = "Horror.ReviveTalismanConfirm" }, -- 用途：替身护符复活弹窗主确认按钮文案
		ReviveTalismanDecline = { source = "GIVE UP", key = "Horror.ReviveTalismanDecline" }, -- 用途：替身护符复活弹窗放弃按钮文案
		HorrorWipeBanner = { source = "ALL SURVIVORS FALLEN", key = "Horror.WipeBanner" },
		HorrorWipeResetting = { source = "RESETTING SHIFT TO DAY 1...", key = "Horror.WipeResetting" },
		HorrorSpectatingPlayer = { source = "SPECTATING: {1}", key = "Horror.SpectatingPlayer" },
		HorrorSpectateNoTarget = { source = "WAITING FOR SURVIVORS...", key = "Horror.SpectateNoTarget" },
		HorrorSpectateRespawnShort = { source = "RESPAWN: {1}s", key = "Horror.SpectateRespawnShort" },
		HorrorSpectatePrev = { source = "<", key = "" },
		HorrorSpectateNext = { source = ">", key = "" },
		HorrorMonsterA = { source = "FOG STALKER", key = "Horror.MonsterA" },
		HorrorMonsterAPersistentAlert = { source = "Watch Your Back While Catching Ragdolls — It's Out There!", key = "Horror.MonsterAPersistentAlert" }, -- 用途：夜间怪物 A 活跃且无地下怪物事件时的顶部常驻提醒条文案
		HorrorMonsterB = { source = "RITUAL FIEND", key = "Horror.MonsterB" },
		HorrorMonsterC = { source = "ABYSSAL HATCHLING", key = "Horror.MonsterC" },
		HorrorMonsterEgg = { source = "MONSTER EGG", key = "Horror.MonsterEgg" },
		HorrorHudWallRitual = { source = "BASEMENT SIGIL  {1}%", key = "Horror.HudWallRitual" },
		HorrorHudMonsterB = { source = "RITUAL FIEND  {1}%", key = "Horror.HudMonsterB" },
		HorrorHudMutating = { source = "A ragdoll is mutating in the basement!", key = "Horror.HudMutating" },
		HorrorHudCocooning = { source = "BASEMENT: COCOONING  {1}%", key = "Horror.HudCocooning" },
		HorrorHudMonsterEgg = { source = "MONSTER EGG  {1}s", key = "Horror.HudMonsterEgg" },
		HorrorHudMonsterC = { source = "ABYSSAL HATCHLING  {1}%", key = "Horror.HudMonsterC" },
		HorrorHudDawnBlockedWrap = { source = "DAWN BLOCKED • {1}", key = "Horror.HudDawnBlockedWrap" },
		HorrorSoulSearchOpen = { source = "Day 7 — Put ragdolls in the Soul Cauldron to find your souls!", key = "Horror.SoulSearchOpen" }, -- 用途：进入第 7 天时全员横幅提示，告知祭坛/自动炼化台转化白膜有几率找到灵魂获胜
	},
	Lobby = {
		LobbyWaitingForPlayers = { source = "WAITING FOR PLAYERS", key = "" }, -- 用途：组队区空闲状态提示；UI：Workspace.TeamAreas.TeamArea*.RangePart.GuiAttachment.BillboardGui.TeamFrame.StateText
		LobbyCreatingTeam = { source = "CREATING TEAM...", key = "" }, -- 用途：组队区正在被配置时的头顶状态提示
		LobbyStartCountdown = { source = "STARTING IN {1}s", key = "Lobby.StartCountdown" }, -- 用途：队伍等待发车倒计时；{1} 为剩余秒数
		LobbyFriendsOnlyTag = { source = "FRIENDS ONLY", key = "" }, -- 用途：仅好友可加入标识
		LobbyTeamFull = { source = "This team is full.", key = "" }, -- 用途：玩家尝试加入已满员队伍时的提示
		LobbyNotFriend = { source = "This team is friends only.", key = "" }, -- 用途：非好友玩家尝试加入仅好友队伍时的提示
		LobbyInTeamStatus = { source = "TEAM {1}/{2}", key = "Lobby.InTeamStatus" }, -- 用途：玩家在大厅队列中顶部 HUD 展示当前队伍人数；{1} 当前人数，{2} 上限
		LobbyCreateCountdown = { source = "AUTO-CANCEL IN {1}s", key = "Lobby.CreateCountdown" }, -- 用途：建队弹窗内自动取消倒计时提示；{1} 为剩余秒数
		LobbyTeleporting = { source = "TELEPORTING TO SHOP...", key = "" }, -- 用途：队伍倒计时结束开始跨服传送时的提示
		GameWaitingForTeam = { source = "WAITING FOR TEAM ({1}/{2})...", key = "Game.WaitingForTeam" }, -- 用途：游戏服等待组队全员加载完成横幅；{1} 当前人数，{2} 预期人数
		GameReturningToLobby = { source = "RETURNING TO LOBBY...", key = "" }, -- 用途：游戏内点击返回大厅按钮后的提示
		ReconnectDayTag = { source = "Day {1}", key = "Lobby.ReconnectDayTag" }, -- 用途：大厅重连弹窗天数信息胶囊；{1} 为当前天数
		ReconnectCoinsTag = { source = "${1}", key = "Lobby.ReconnectCoinsTag" }, -- 用途：大厅重连弹窗金币信息胶囊；{1} 为格式化金币数
		ReconnectTimerTag = { source = "{1} left", key = "Lobby.ReconnectTimerTag" }, -- 用途：大厅重连弹窗倒计时信息胶囊；{1} 为 M:SS 剩余时间
		ReconnectLookupFailed = { source = "Connection issue. Tap Retry or abandon this match.", key = "Lobby.ReconnectLookupFailed" }, -- 用途：大厅重连查表失败时的兜底提示文案
		ReconnectTeleportFailed = { source = "Failed to rejoin. Please try again.", key = "Lobby.ReconnectTeleportFailed" }, -- 用途：大厅重连传送失败时的提示文案
		ReconnectJoining = { source = "Rejoining your match...", key = "Lobby.ReconnectJoining" }, -- 用途：大厅点击重连后的状态提示文案
		ReconnectRetryButton = { source = "Retry", key = "Lobby.ReconnectRetryButton" }, -- 用途：查表失败时重连弹窗主按钮切换文案
		ReconnectRejoinButton = { source = "Rejoin", key = "Lobby.ReconnectRejoinButton" }, -- 用途：正常态重连弹窗主按钮文案
		ReconnectAbandonedNotice = { source = "Match abandoned.", key = "Lobby.ReconnectAbandonedNotice" }, -- 用途：放弃重连对局后的大厅提示
		ReconnectExpiredNotice = { source = "Reconnect window expired.", key = "Lobby.ReconnectExpiredNotice" }, -- 用途：重连窗口超时关闭后的大厅提示
		ReconnectBlockedTeamZone = { source = "Resolve your previous match before joining a team.", key = "Lobby.ReconnectBlockedTeamZone" }, -- 用途：存在未决重连状态时尝试进入组队区的拦截提示
		ReconnectMaxDiamonds = { source = "Up to +{1}", key = "Lobby.ReconnectMaxDiamonds" }, -- 用途：大厅重连弹窗最高可得钻石；{1} 为最高钻石数
		ReconnectAbandonDiamonds = { source = "Leave now: +{1}", key = "Lobby.ReconnectAbandonDiamonds" }, -- 用途：大厅重连弹窗立即放弃可领钻石；{1} 为大于 0 的钻石数
		ReconnectAbandonZero = { source = "Leave now: 0", key = "Lobby.ReconnectAbandonZero" }, -- 用途：大厅重连弹窗第 1 天立即放弃 0 钻提示
		ReconnectAbandonedClaimedNotice = { source = "Match abandoned. +{1} Diamonds claimed!", key = "Lobby.ReconnectAbandonedClaimedNotice" }, -- 用途：放弃重连并领取提前离场钻后的大厅提示；{1} 为实得钻石数
		ReconnectExpiredClaimedNotice = { source = "Reconnect expired. +{1} Diamonds claimed!", key = "Lobby.ReconnectExpiredClaimedNotice" }, -- 用途：重连超时并领取提前离场钻后的大厅提示；{1} 为实得钻石数
	},
	PermanentShop = {
		PermShopPriceTag = { source = "{1} R$", key = "PermanentShop.PriceTag" }, -- 用途：永久道具价格标签；{1} Robux 数量
		PermShopOrigPriceTag = { source = "WAS {1} R$", key = "PermanentShop.OrigPriceTag" }, -- 用途：折扣前原价标签；{1} 原价
		PermShopBuyAction = { source = "BUY {1} R$", key = "PermanentShop.BuyAction" }, -- 用途：商城购买按钮文案；{1} Robux 价格
		PermShopStandBuyAction = { source = "BUY", key = "" }, -- 用途：大厅永久商品展台未购买时的 ProximityPrompt 购买操作文案
		PermShopGiftAction = { source = "GIFT {1} R$", key = "PermanentShop.GiftAction" }, -- 用途：赠礼模式下按钮文案；{1} Robux 价格
		PermShopGiftModeOn = { source = "GIFT MODE: ON", key = "" },
		PermShopGiftModeOff = { source = "GIFT MODE: OFF", key = "" },
		PermShopOwnedTag = { source = "OWNED", key = "" },
		PermShopNotOwnedTag = { source = "NOT OWNED", key = "" },
		PermShopCrossMatchTag = { source = "CROSS-MATCH PERMANENT", key = "" },
		PermShopTalismanStock = { source = "REVIVE TALISMAN STOCK: {1}", key = "PermanentShop.TalismanStock" }, -- 用途：装备库护符库存；{1} 剩余枚数
		PermShopGiftTargetEmpty = { source = "NO ELIGIBLE ONLINE TEAMMATE", key = "" },
		PermShopNoOtherPlayers = { source = "NO OTHER PLAYER IN SERVER", key = "" },
		PermShopVisibleState = { source = "VISIBLE", key = "" },
		PermShopHiddenState = { source = "HIDDEN", key = "" },
		PermShopShowAction = { source = "SHOW", key = "" },
		PermShopHideAction = { source = "HIDE", key = "" },
		PermShopLockedState = { source = "LOCKED", key = "" },
		PermShopEquippedState = { source = "EQUIPPED", key = "" },
		PermShopEquipAction = { source = "EQUIP", key = "" },
		PermShopGiftNoticeReceived = { source = "{1} GIFTED YOU {2}!", key = "PermanentShop.GiftReceived" }, -- 用途：收到同服赠礼；{1} 赠礼者，{2} 道具名
		PermShopGiftNoticeSent = { source = "GIFT SENT TO {1}!", key = "PermanentShop.GiftSent" }, -- 用途：成功送出赠礼；{1} 受赠人
		PermShopGiftUnavailable = { source = "Product ID not configured yet.", key = "" },
		PermItemName_PERM01 = { source = "STARTER GEAR BOX", key = "" },
		PermItemSlot_PERM01 = { source = "BUNDLE: WALLET + BRUSH + 2 TALISMANS", key = "" },
		PermItemDesc_PERM01 = { source = "Unlock Blood Moon Brush skin, start every match with +300 Cash, and receive 2 Demon Revive Talismans (revive on spot with 5s invulnerability).", key = "" },
		PermItemName_PERM02 = { source = "GOLDEN GREED POUCH", key = "" },
		PermItemSlot_PERM02 = { source = "WAIST ACCESSORY (NO HANDS USED)", key = "" },
		PermItemDesc_PERM02 = { source = "Permanent x2 independent Cash multiplier on all Soul Stone sales (yours, teammates', or Auto Clerk).", key = "" },
		PermItemName_PERM03 = { source = "MASTER RUNE BRUSH", key = "" },
		PermItemSlot_PERM03 = { source = "AUTO BRUSH (TABLE & NIGHT SIGIL)", key = "" },
		PermItemDesc_PERM03 = { source = "+1 max ragdolls painted per batch (up to 6!) and +35% radius / +30% speed when erasing night sigils.", key = "" },
		PermItemName_PERM04 = { source = "HYPER MAGNET BELT & TURBO BOOTS", key = "" },
		PermItemSlot_PERM04 = { source = "WAIST + ANKLE ACCESSORY", key = "" },
		PermItemDesc_PERM04 = { source = "Auto-magnetize stunned ragdolls within 16 studs, cut cage/chute deposit time in half, and gain unlimited sprint stamina from Lv.1.", key = "" },
		PermItemName_PERM05 = { source = "DEMON NIGHT GOGGLES", key = "" },
		PermItemSlot_PERM05 = { source = "HEAD ACCESSORY (AUTO DAY/NIGHT)", key = "" },
		PermItemDesc_PERM05 = { source = "Increase first-floor fog visibility by +40% at night and highlight Fog Stalker in crimson outline.", key = "" },
		PermBrushName_Default = { source = "STANDARD RUNE BRUSH", key = "" },
		PermBrushName_BloodMoon = { source = "BLOOD MOON BRUSH", key = "" },
		PermBrushName_MasterAbyss = { source = "MASTER ABYSS BRUSH", key = "" },
	},
	Settlement = {
		SettlementVictoryTitle = { source = "VICTORY", key = "Settlement.VictoryTitle" }, -- 用途：通关胜利结算页主标题
		SettlementDefeatTitle = { source = "TEAM WIPED", key = "Settlement.DefeatTitle" }, -- 用途：全员阵亡结算页主标题
		SettlementPersonalDefeatTitle = { source = "YOU DIED", key = "Settlement.PersonalDefeatTitle" }, -- 用途：多人局仍有队友存活时个人阵亡结算页主标题
		SettlementDaysLabel = { source = "DAYS SURVIVED", key = "Settlement.DaysLabel" }, -- 用途：团队统计-生存天数标题
		SettlementDaysValue = { source = "{1} DAYS", key = "Settlement.DaysValue" }, -- 用途：团队统计-生存天数值；{1} 为完整度过的夜晚数
		SettlementTimeLabel = { source = "PLAY TIME", key = "Settlement.TimeLabel" }, -- 用途：团队统计-游戏时间标题
		SettlementProducedLabel = { source = "SOUL STONES", key = "Settlement.ProducedLabel" }, -- 用途：团队统计-生产数量标题
		SettlementProducedValue = { source = "{1}", key = "Settlement.ProducedValue" }, -- 用途：团队统计-生产数量数值；{1} 为全队产出灵魂石数量
		SettlementTeammatesTitle = { source = "TEAMMATES", key = "Settlement.TeammatesTitle" }, -- 用途：本局队友区域标题
		SettlementAddFriend = { source = "ADD FRIEND", key = "Settlement.AddFriend" }, -- 用途：队友卡片加好友按钮初始态
		SettlementAlreadyFriend = { source = "FRIENDS", key = "Settlement.AlreadyFriend" }, -- 用途：队友已是好友状态
		SettlementRequestSent = { source = "REQUESTED", key = "Settlement.RequestSent" }, -- 用途：已发送好友申请状态
		SettlementReturnLobby = { source = "RETURN TO LOBBY", key = "Settlement.ReturnLobby" }, -- 用途：返回大厅按钮
		SettlementRematch = { source = "PLAY AGAIN WITH TEAM", key = "Settlement.Rematch" }, -- 用途：多人局同队再次挑战主按钮第一行
		SettlementRematchSolo = { source = "PLAY AGAIN", key = "Settlement.RematchSolo" }, -- 用途：单人局再次挑战主按钮
		SettlementCancelVote = { source = "CANCEL READY", key = "Settlement.CancelVote" }, -- 用途：已同意投票后主按钮第一行取消文案
		SettlementVoteCount = { source = "AGREED {1}/{2}", key = "Settlement.VoteCount" }, -- 用途：主按钮第二行投票进度；{1} 已同意，{2} 在队人数
		SettlementVoteCountTimer = { source = "AGREED {1}/{2} · {3}s", key = "Settlement.VoteCountTimer" }, -- 用途：带自动倒计时；{1} 已同意，{2} 在队人数，{3} 剩余秒数
		SettlementResetting = { source = "RESETTING SHIFT TO DAY 1...", key = "Settlement.Resetting" }, -- 用途：达成重开条件后锁定界面的重置提示
		SettlementResetFailed = { source = "RESET FAILED, PLEASE RETRY", key = "Settlement.ResetFailed" }, -- 用途：重置失败后的恢复提示
		SettlementDiamondEarned = { source = "MATCH DIAMONDS +{1}", key = "Settlement.DiamondEarned" }, -- 用途：结算页本局获得钻石展示；{1} 为个人实得钻石数
		SettlementDiamondSyncing = { source = "SYNCING REWARD...", key = "Settlement.DiamondSyncing" }, -- 用途：结算页等待钻石存档落盘确认中的提示
		SettlementDiamondSyncFailed = { source = "REWARD SYNC DELAYED - TAP TO RETRY", key = "Settlement.DiamondSyncFailed" }, -- 用途：结算钻石落盘确认超时或失败提示
		SettlementDiamondRetry = { source = "RETRY", key = "Settlement.DiamondRetry" }, -- 用途：结算钻石重试确认按钮文案
		SettlementFallbackPlayerName = { source = "Player {1}", key = "Settlement.FallbackPlayerName" }, -- 用途：结算页队友昵称拉取前的占位兜底显示；{1} 为用户 ID
	},
	DiamondUpgrade = {
		LobbyPermanentUpgradeBtn = { source = "UPGRADES", key = "DiamondUpgrade.LobbyBtn" }, -- 用途：大厅 HUD 永久升级入口按钮文案
		PermUpgradeTitle = { source = "PERMANENT UPGRADES", key = "DiamondUpgrade.Title" }, -- 用途：大厅永久升级弹窗主标题
		PermUpgradeFooterHint = { source = "Permanent upgrades take effect from your next match.", key = "DiamondUpgrade.FooterHint" }, -- 用途：永久升级弹窗底部生效说明
		PermUpgradeName_startingCoins = { source = "STARTING CASH", key = "DiamondUpgrade.NameStartingCoins" }, -- 用途：升级卡片-初始资金名称
		PermUpgradeName_brushSpeed = { source = "BRUSH SPEED", key = "DiamondUpgrade.NameBrushSpeed" }, -- 用途：升级卡片-笔刷速度名称
		PermUpgradeName_bonusDamage = { source = "BONUS DAMAGE", key = "DiamondUpgrade.NameBonusDamage" }, -- 用途：升级卡片-额外攻击伤害名称
		PermUpgradeMaxed = { source = "MAXED", key = "DiamondUpgrade.Maxed" }, -- 用途：永久升级满级按钮金色状态文案
		PermUpgradeEffectCoinsCompare = { source = "+{1} Cash -> +{2} Cash", key = "DiamondUpgrade.EffectCoinsCompare" }, -- 用途：初始资金当前到下级效果对比；{1} 当前 DC，{2} 下级 DC
		PermUpgradeEffectCoinsMax = { source = "+{1} Cash", key = "DiamondUpgrade.EffectCoinsMax" }, -- 用途：初始资金满级效果展示；{1} 满级 DC
		PermUpgradeEffectPercentCompare = { source = "+{1}% -> +{2}%", key = "DiamondUpgrade.EffectPercentCompare" }, -- 用途：百分比属性当前到下级效果对比；{1} 当前百分比，{2} 下级百分比
		PermUpgradeEffectPercentMax = { source = "+{1}%", key = "DiamondUpgrade.EffectPercentMax" }, -- 用途：百分比属性满级效果展示；{1} 满级百分比
		PermUpgradeNeedMore = { source = "Need {1} more Diamonds", key = "DiamondUpgrade.NeedMore" }, -- 用途：钻石不足点击提示；{1} 为所差钻石数
		PermUpgradeSuccess = { source = "Upgrade complete!", key = "DiamondUpgrade.Success" }, -- 用途：购买成功提示
		PermUpgradeSyncing = { source = "UPGRADING...", key = "DiamondUpgrade.Syncing" }, -- 用途：等待服务端回执锁定态按钮文案
		PermUpgradeErrorGeneric = { source = "Upgrade failed. Please try again.", key = "DiamondUpgrade.ErrorGeneric" }, -- 用途：升级请求失败通用提示
		PermUpgradePendingClaimed = { source = "Synced +{1} pending Diamonds", key = "DiamondUpgrade.PendingClaimed" }, -- 用途：回大厅自动核销待补发钻石提示；{1} 为补发总数
		PermUpgradeBillboardSubtitle = { source = "Spend Diamonds for Permanent Buffs", key = "DiamondUpgrade.BillboardSubtitle" }, -- 用途：大厅局外成长商店 3D 标牌副标题；UI：ReplicatedStorage.UI.ShopBillboardGui.CardFrame.TextContainer.SubtitleText
		PermUpgradePromptAction = { source = "UPGRADES", key = "DiamondUpgrade.PromptAction" }, -- 用途：大厅局外成长商店交互提示动作文案；UI：Workspace.PersonalShop.InteractionAnchor.ShopPrompt.ActionText
	},
}

-- 分组是词条唯一来源；索引和采集顺序均由它们构建。
local entryById: {[TextId]: Entry} = {}
local orderedIds: {TextId} = {}
local legacy: {[string]: TextId} = {}
local noticeTones: {[TextId]: NoticeTone} = {
	CoinsAwarded = "Success",
	FacilityUnlocked = "Success",
	RuneComplete = "Success",
	HandsFull = "Blocked",
	CarryLimitUpgrade = "Blocked",
	PoolFull = "Blocked",
	PoolIsEmpty = "Blocked",
	StoreUnfinished = "Blocked",
	TableInUse = "Blocked",
	TableIsOccupied = "Blocked",
	BringUnfinished = "Blocked",
	BringStunned = "Blocked",
	NoEnabledRuneTotem = "Blocked",
	AltarOccupied = "Blocked",
	AltarNeedsCompleted = "Blocked",
	PotionsNotReady = "Blocked",
	BringPotionSigil = "Blocked",
	CustomerNotReady = "Blocked",
	CoinLimit = "Blocked",
	StationChanged = "Blocked",
	StationTooFar = "Blocked",
	ItemChanged = "Blocked",
	ItemUnavailable = "Blocked",
	ChuteLocked = "Blocked",
	ChuteUnfinishedOnly = "Blocked",
	ChuteNeedsBody = "Blocked",
	ChuteEmpty = "Blocked",
	AutoOutputEmpty = "Blocked",
	NoAutoPotion = "Blocked",
	BruteShopUnlockFirst = "Blocked",
	ShopNotEnoughCash = "Blocked",
	PaintOutOfSequence = "Blocked",
	PaintRateExceeded = "Blocked",
	InvalidPaintPart = "Blocked",
	PaintVersionMismatch = "Blocked",
	PaintRejected = "Blocked",
	InvalidVisualSegment = "Blocked",
	DuplicateVisualSegment = "Blocked",
	SegmentOriginChanged = "Blocked",
	PaintBudgetReached = "Blocked",
	PaintSyncFailed = "Blocked",
	PaintSurfaceUnavailable = "Blocked",
	PaintSegmentLimit = "Blocked",
	UnknownNotice = "Blocked",
}
function GameTexts.GetEntry(textId: TextId): Entry?
	return entryById[textId]
end
function GameTexts.GetNoticeTone(textId: TextId?): NoticeTone
	if not textId then
		return "Default"
	end
	return noticeTones[textId] or "Default"
end

function GameTexts.ResolveLegacy(text: string): Description?
	local textId: TextId? = legacy[text]
	if textId then return { textId = textId } end
	local coins = string.match(text, "^%+(%d+) COINS$") or string.match(text, "^%+(%d+) CASH$")
	if coins then return {textId = "CoinsAwarded", args = {coins}} end
	local hits, total = string.match(text, "^HIT (%d+)/(%d+)$")
	if hits and total then return {textId = "HitCount", args = {hits, total}} end
	if text == "STUNNED - E TO CARRY" then return {textId = "StunnedCarry"} end
	return nil
end

local groups: {{[string]: Entry}} = {
	GameTexts.NpcBubbles, GameTexts.Opening, GameTexts.Prompts, GameTexts.Guidance, GameTexts.Interactions,
	GameTexts.Hud, GameTexts.Combat, GameTexts.Notices, GameTexts.Automation, GameTexts.PersonalShop, GameTexts.BruteShop, GameTexts.Horror, GameTexts.Lobby, GameTexts.PermanentShop, GameTexts.Preload, GameTexts.Settlement, GameTexts.DiamondUpgrade,
}
for _, group in groups do
	local names: {string} = {}
	for name in group do table.insert(names, name) end
	table.sort(names)
	for _, name in names do
		local textId: TextId = name :: TextId
		local entry = group[name]
		entryById[textId] = entry
		table.insert(orderedIds, textId)
		if not string.find(entry.source, "{", 1, true) then
			legacy[entry.source] = textId
		end
	end
end

-- LocalizationExtension 直接遍历模块；每次遍历持有自己的游标。
return setmetatable(GameTexts, {
	__iter = function()
		local index = 0
		return function(): (string?, Entry?)
			index += 1
			local textId: TextId? = orderedIds[index]
			if textId then
				local entry = entryById[textId]
				return if entry.key ~= "" then entry.key else textId, entry
			end
			return nil, nil
		end
	end,
})
