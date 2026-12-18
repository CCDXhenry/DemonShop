-- 类型契约：物品、画符采样、玩家请求及共享状态快照
--!strict
local GameTexts = require(script.Parent.GameTexts)
local SaveRules = require(script.Parent.SaveRules)
export type PlayerSaveInfo = SaveRules.Profile
export type PlayerSettingInfo = SaveRules.Settings
export type ClientLocalPlayerSaveInfo = SaveRules.Profile
export type PlayerConfigInfo = { gameVersion: string }
export type BodyPose = { [string]: CFrame }
export type Sample = { part: string, face: number, u: number, v: number, breakBefore: boolean?, packedInk: boolean?, slice: boolean?, triangle: number?, surfaceVersion: number?, orientation: CFrame? }
export type PaintAssist = { samples: { Sample }?, sweep: boolean, coveredCount: number }
export type Stroke = { key: string, samples: { Sample } }
export type VisualSegment = {
	key: string,
	version: number,
	gesture: number,
	part: string,
	face: number,
	u: number,
	v: number,
	glyph: number,
	angle: number,
	scale: number,
	triangle: number?,
	surfaceVersion: number?,
	side: number?,
	mode: ("Stamp" | "Dot" | "Wave")?,
	dotX: number?,
	dotY: number?,
	dotRadius: number?,
	waveProgress: number?,
	totemId: string?,
}
export type VisualState = { segments: { [string]: VisualSegment }, count: number, revision: number }
export type FireBulletNetInfo = {
	bulletId: number,
	origin: Vector3,
	direction: Vector3,
	scatterIndex: number,
}
export type Request = { assistIndex: number?, assistCoverage: number?, action: string, category: string?, expectedNextLevel: number?, bruteVariant: number?, facilityId: number?, sprint: boolean?, attackSequence: number?, target: string?, targets: { string }?, attackPose: CFrame?, version: number?, session: string?, samples: { Sample }?, orientation: CFrame?, sequence: number?, segments: { VisualSegment }?, started: number?, bodyPose: BodyPose?, direction: Vector3?, continuePaint: boolean?, bullets: { FireBulletNetInfo }?, bulletId: number?, hitPosition: Vector3?, shooting: boolean?, brushTip: Vector3?, brushNormal: Vector3?, brushPressed: boolean?, brushVisible: boolean?, brushGlow: boolean? }
export type GroundFall = {target: CFrame, started: number, velocity: Vector3}
export type TossSegment = {
	from: Vector3,
	velocity: Vector3,
	started: number,
	duration: number,
}
export type CageDrop = {
	from: CFrame,
	to: CFrame,
	started: number,
	duration: number,
	seed: number,
}
export type CageState = {
	cage: "Pool" | "Chute",
	slotCFrame: CFrame,
	poseSeed: number,
	arriveAt: number,
	floorTopY: number?,
	preservePose: boolean?,
	overflowRecycle: boolean?,
	recycleAt: number?,
	drop: CageDrop?,
}
export type CageStateView = {
	cage: "Pool" | "Chute",
	slotCFrame: CFrame,
	poseSeed: number,
	arriveAt: number,
	floorTopY: number?,
	preservePose: boolean?,
	overflowRecycle: boolean?,
	drop: CageDrop?,
}
export type PoolToss = {
	from: CFrame,
	target: CFrame,
	started: number,
	owner: number,
	collision: boolean?,
	kind: ("Pool" | "Chute" | "Manual")?,
	velocity: Vector3?,
	duration: number?,
	chuteDropFrom: Vector3?,
	releaseRotation: CFrame?,
	contact: Vector3?,
	spin: Vector3?,
	groundedAt: number?,
	canEnterChute: boolean?,
	poolStableSince: number?,
	chuteStableSince: number?,
	segments: { TossSegment }?,
	arriveAt: number?,
	destKind: ("Pool" | "Chute" | "Ground")?,
	kinematic: boolean?,
	poseSeed: number?,
	overflowRecycle: boolean?,
}
export type AltarToss = {
	from: CFrame,
	mouth: CFrame,
	rest: CFrame,
	started: number,
	flightStarts: number,
	landEnds: number,
	released: number?,
	stableSince: number?,
	recovery: { started: number, parts: { { part: BasePart, from: CFrame, target: CFrame } } }?,
}
export type AltarTossView = {
	from: CFrame,
	mouth: CFrame,
	rest: CFrame,
	started: number,
	flightStarts: number,
	landEnds: number,
}
export type CarryTransition = { kind: "Lift" | "Restack", from: CFrame, started: number, ends: number }
export type PaintArrival = { from: CFrame, target: CFrame, started: number, ends: number }
export type CarrySlot = {
	level: number, layer: number, brute: string?, offset: CFrame, from: CFrame, started: number, duration: number,
	drop: Vector3?, lift: boolean,
}
export type Item = {
	fall: GroundFall?,
	id: string,
	kind: string,
	stage: string,
	location: string,
	version: number,
	model: Model,
	holder: Player?,
	owner: Player?,
	quality: number?,
	stack: number?,
	hits: number, hp: number?, maxHp: number?,
	covered: { [string]: boolean },
	strokes: { Stroke },
	strokePoints: number,
	visualState: VisualState?,
	area: number,
	frontArea: number?,
	backArea: number?,
	totalArea: number,
	frontTotalArea: number?,
	backTotalArea: number?,
	exteriorMeasured: boolean?,
	progress: number,
	paintSeconds: number,
	paintSlot: number?,
	paintArrival: PaintArrival?,
	paintOrientation: CFrame?,
	paintFlipped: boolean?,
	totemId: string?,
	totemCovered: { [number]: boolean }?,
	totemCoveredCount: number?,
	mutatedOnce: boolean?,
	poseBody: BodyPose?,
	streetSlot: boolean,
	streetPhase: ("Entering" | "Strolling" | "Exiting")?,
	entryTunnel: ("East" | "West")?,
	exitTunnel: ("East" | "West")?,
	strollStopsRemaining: number?,
	tunnelApproachTarget: Vector3?,
	tunnelTarget: Vector3?,
	tunnelPhaseStartedAt: number?,
	tunnelProtected: boolean?,
	strollSpeedScale: number?,
	nextWalk: number,
	carryWeld: Weld?,
	carryTween: Tween?,
	walkTrack: AnimationTrack?,
	runTrack: AnimationTrack?,
	runRequestedAt: number?,
	walkTarget: Vector3?,
	fleeUntil: number?,
	fleeHeading: Vector3?,
	panicUntil: number?,
	panicHeading: Vector3?,
	poiId: string?,
	poiLookDir: Vector3?,
	lastPoiId: string?,
	stuckAnchor: Vector3?,
	stuckSince: number?,
	streetSafePoint: Vector3?,
	idleTrack: AnimationTrack?,
	staggerTrack: AnimationTrack?,
	motionState: string?,
	staggerEnds: number?,
	freezeUntil: number?,
	freezeFactor: number?,
	pushConnection: RBXScriptConnection?,
	carryResources: Folder?,
	carryTarget: Attachment?,
	carryErrorSince: number?,
	carryBaseOffset: CFrame?,
	carryTransition: CarryTransition?,
	carrySlot: CarrySlot?, carrySupport: BasePart?,
	carryLayer: number?,
	carryLevel: number?,
	carryVelocity: Vector3?,
	carryUpdated: number?,
	carrySway: Vector2?,
	carryJitter: CFrame?,
	carryImpactSway: Vector2?,
	carryOrder: number?,
	releaseUntil: number?,
	releaseCharacter: Model?,
	poolToss: PoolToss?,
	cageState: CageState?,
	pendingCageCollide: boolean?,
	altarToss: AltarToss?,
	poolRecoverAt: number?,
	cageEnteredAt: number?,
	cageStableSince: number?,
	chuteRecoverAt: number?,
	chuteEnteredAt: number?,
	chuteSettledSince: number?,
	flyEnds: number?,
	convertEnds: number?,
	altarHeld: boolean?,
}
export type ItemView =
	{ id: string, kind: string, stage: string, location: string, version: number, model: Model, quality: number?, hits: number, hp: number?, maxHp: number?, progress: number, holder: number?, carrySlot: CarrySlot?, carryOrder: number?, paintSlot: number?, paintArrival: PaintArrival?, visualCount: number?, paintFlipped: boolean?, totemId: string?, fall: GroundFall?, flyEnds: number?, convertEnds: number?, toss: PoolToss?, cageState: CageStateView?, altarToss: AltarTossView?, altarTossStarted: number? }
export type PotionShelfStock = { [string]: { count: number, pose: CFrame } }

export type CustomerPhase = "Ready" | "Trading" | "Leaving" | "Waiting" | "Entering"
export type CustomerState = {
	phase: CustomerPhase,
	templateName: string,
	serial: number,
	phaseStarted: number,
	phaseEnds: number,
}
export type CustomerTrade = {
	tradeId: number,
	templateName: string,
	submitterUserId: number?,
	fromPosition: Vector3,
	potionCount: number,
	qualities: { number }?,
	started: number,
}

export type Snapshot = {
	bodyPose: BodyPose?,
	revision: number,
	paintOrientation: CFrame?,
	paintFlipped: boolean?,
	stationVersions: { [string]: number },
	items: { ItemView },
	pool: number,
	shelf: number,
	shelfItems: PotionShelfStock,
	tableId: string?,
	altarId: string?,
	altarEnds: number,
	painter: number?,
	session: string?,
	unlockedFacilities: { [number]: boolean }?,
	chuteQueue: number?,
	autoPaintedQueue: number?,
	autoShelfCount: number?,
	autoShelfItems: PotionShelfStock?,
	autoRuneEnds: number?,
	autoSmelterEnds: number?,
	bruteUpgrades: { [number]: { [string]: number } }?,
	customer: CustomerState?,
}
export type AltarOutput = { bodyIds: { string }, shelfKey: string, quality: number? }
export type Notice = { customerTrade: CustomerTrade?, paintAssist: PaintAssist?, wall: BasePart?, altarOutput: AltarOutput?, kind: string, paintBatch: { string }?, readyAt: number?, altarBatchEnds: number?, personalLevels: { [string]: number }?, bruteUpgrades: { [number]: { [string]: number } }?, bruteWeapon: boolean?, attackSequence: number?, hit: boolean?, acceptedTargets: { string }?, version: number?, hits: number?, hp: number?, maxHp: number?, weaponLevel: number?, attackPose: CFrame?, direction: Vector3?, position: Vector3?, removed: { string }?, actor: number?, started: number?, altarToss: AltarTossView?, text: string?, textId: GameTexts.TextId?, textArgs: {string}?, snapshot: Snapshot?, id: string?, totemId: string?, cells: { string }?, session: string?, orientation: CFrame?, flipped: boolean?, progress: number?, sequence: number?, stroke: Stroke?, strokes: { Stroke }?, segments: { VisualSegment }?, visualRevision: number?, bodyPose: BodyPose?, bullets: { FireBulletNetInfo }?, explosionRadius: number?, chainPoints: { Vector3 }?, chainLevel: number?, statusKind: ("Burn" | "Freeze")?, statusDuration: number?, targetId: string?, brushTip: Vector3?, brushNormal: Vector3?, brushPressed: boolean?, brushVisible: boolean?, brushGlow: boolean? }
return {}
