-- 特殊恐怖事件共享类型契约：昼夜状态、区域归属、三大事件视图及双端协议载荷
--!strict

export type PhaseKind = "Day" | "Night" | "DawnBlocked" | "WipeResetting" | "Settling"
export type SettlementOutcome = "Victory" | "Defeat"
export type SettlementStage = "Waiting" | "Resetting"
export type DiamondRewardSyncState = "Syncing" | "Confirmed" | "Failed"

export type SettlementSnapshot = {
	roundId: number,
	outcome: SettlementOutcome,
	stage: SettlementStage,
	survivedDays: number,
	durationSeconds: number,
	producedCount: number,
	memberUserIds: { number },
	agreedUserIds: { number },
	countdownEndsAt: number?,
	serverNow: number,
	settlementRoundKey: string?,
	diamondReward: number?,
	rewardSyncState: DiamondRewardSyncState?,
	isPersonalDefeat: boolean?,
}
export type ZoneKind = "BasementSafe" | "Stair" | "FirstFloorDoor" | "FirstFloor"
export type DangerStage = "Safe" | "Warn" | "Approach" | "Chase"
export type MonsterKind = "MonsterA" | "MonsterB" | "MonsterC"
export type AttackPhase = "Windup" | "Active" | "Recovery"
export type BlockReason = "WallRitual" | "MonsterB" | "MutatingCorpse" | "MonsterEgg" | "MonsterC"
export type BasementEventKind = "WallRitual" | "MonsterB" | "MutatingCorpse" | "MonsterEgg" | "MonsterC" | "MonsterA"

export type BasementEventHudState = {
	kind: BasementEventKind,
	ratio: number,
	valueText: string?,
	urgent: boolean?,
	mutatingPhase: MutatingPhaseKind?,
}

export type FogPlayerState = {
	dangerSeconds: number,
	safeHideSeconds: number,
	stage: DangerStage,
}

export type WallRitualEraseDot = { u: number, v: number, radiusScale: number? }

export type WallRitualSnapshot = {
	ritualId: string,
	ritualStartedAt: number?,
	wallId: string,
	templateId: string?,
	ritualCFrame: CFrame?,
	ritualSize: Vector3?,
	state: "Active" | "Cleared" | "Summoned",
	totalCells: number,
	litCount: number,
	litIndices: { number },
	litBits: buffer?,
	progress: number,
	activePainterIds: { number },
}

export type MutatingPhaseKind = "Awakening" | "Escaping" | "Cocooning"

export type CorpseEggSnapshot = {
	eggId: string,
	state: "Mutating" | "EggActive" | "Broken" | "Hatched",
	sourceItemId: string,
	position: Vector3,
	hp: number,
	maxHp: number,
	hatchElapsed: number,
	hatchDuration: number,
	warning: boolean,
	mutatingPhase: MutatingPhaseKind?,
	mutatingProgress: number?,
	cocoonDuration: number?,
}

export type MonsterRitualSummon = {
	surfaceCFrame: CFrame,
	surfaceSize: Vector3,
	startedAt: number,
}

export type MonsterView = {
	monsterId: string,
	kind: MonsterKind,
	modelName: string?,
	state: string,
	summonRitual: MonsterRitualSummon?,
	hp: number,
	maxHp: number,
	cframe: CFrame,
	targetUserId: number?,
	enraged: boolean?,
	attackSeq: number?,
	attackPhase: AttackPhase?,
	attackAnimSpeed: number?,
	attackStartedAt: number?,
	attackWindupEndsAt: number?,
}

export type MonsterPosePacket = {
	id: string,
	cframe: CFrame,
}

export type CombatTargetInfo = {
	id: string,
	kind: string,
	model: Model?,
	position: Vector3,
	radius: number,
	hp: number,
	maxHp: number,
	alive: boolean,
}

export type DebugMonitorEntry = {
	userId: number,
	name: string,
	zone: ZoneKind,
	danger: number,
	safeHide: number,
	dead: boolean,
}

export type HorrorSnapshot = {
	dayIndex: number,
	phase: PhaseKind,
	phaseEndsAt: number,
	serverNow: number,
	blockedReasons: { BlockReason },
	fogActive: boolean,
	fogClearedByKill: boolean,
	myFogState: FogPlayerState,
	activeRitual: WallRitualSnapshot?,
	activeEgg: CorpseEggSnapshot?,
	monsters: { MonsterView },
	respawnEndsAt: number?,
	deadUserIds: { number }?,
	playerFogStates: { [number]: FogPlayerState }?,
	soloNoWipe: boolean,
	canUseDebug: boolean,
	debugPlayers: { DebugMonitorEntry }?,
	settlement: SettlementSnapshot?,
}

export type HorrorRequest = {
	action: string,
	ritualId: string?,
	cellIds: { number }?,
	eraseDots: { WallRitualEraseDot }?,
	sequence: number?,
	u: number?,
	v: number?,
	pressed: boolean?,
	agree: boolean?,
	cmd: string?,
	args: { string }?,
}

export type HorrorNotify = {
	kind: string,
	snapshot: HorrorSnapshot?,
	dayIndex: number?,
	phase: PhaseKind?,
	phaseEndsAt: number?,
	serverNow: number?,
	blockedReasons: { BlockReason }?,
	reason: string?,
	bannerKind: string?,
	bannerArg: string?,
	fogActive: boolean?,
	fogClearedByKill: boolean?,
	fogUserId: number?,
	dangerSeconds: number?,
	safeHideSeconds: number?,
	stage: DangerStage?,
	ritualId: string?,
	ritualStartedAt: number?,
	wallId: string?,
	templateId: string?,
	ritualCFrame: CFrame?,
	ritualSize: Vector3?,
	ritualState: string?,
	litIndices: { number }?,
	litBits: buffer?,
	addedCells: { number }?,
	erasedCells: { number }?,
	eraseDots: { WallRitualEraseDot }?,
	progress: number?,
	activePainterIds: { number }?,
	actorUserId: number?,
	u: number?,
	v: number?,
	pressed: boolean?,
	locked: boolean?,
	eggId: string?,
	eggState: string?,
	sourceItemId: string?,
	position: Vector3?,
	hp: number?,
	maxHp: number?,
	hatchElapsed: number?,
	hatchDuration: number?,
	warning: boolean?,
	mutatingPhase: MutatingPhaseKind?,
	mutatingProgress: number?,
	cocoonDuration: number?,
	attackerPos: Vector3?,
	monsterId: string?,
	monsterKind: MonsterKind?,
	modelName: string?,
	monsterState: string?,
	cframe: CFrame?,
	targetUserId: number?,
	enraged: boolean?,
	attackSeq: number?,
	attackPhase: AttackPhase?,
	attackAnimSpeed: number?,
	attackStartedAt: number?,
	attackWindupEndsAt: number?,
	visionAlert: boolean?,
	summonRitual: MonsterRitualSummon?,
	attackSequence: number?,
	escapeStarted: boolean?,
	targetId: string?,
	hitPos: Vector3?,
	damage: number?,
	isHeadshot: boolean?,
	damageSource: string?,
	knockbackDir: Vector3?,
	pushSpeed: number?,
	lethal: boolean?,
	killed: boolean?,
	userId: number?,
	dead: boolean?,
	respawnEndsAt: number?,
	wipeState: string?,
	wipeDuration: number?,
	soloNoWipe: boolean?,
	talismanPendingEndsAt: number?,
	talismanStock: number?,
	invulnerableUntil: number?,
	showHitbox: boolean?,
	debugMessage: string?,
	debugPlayers: { DebugMonitorEntry }?,
	settlement: SettlementSnapshot?,
}

return {}
