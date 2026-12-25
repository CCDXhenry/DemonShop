-- 通用声音工具：模板播放、音量设置、空间音效池和退出清理
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Config = require(script.Parent.GameConfig)
local Lifecycle = require(script.Parent.LifecycleTool)
local DEFAULT_BGM_FADE_OUT = 0.18
local DEFAULT_BGM_FADE_IN = 0.22
type BgmLayerState = {
 key: string,
 priority: number,
 order: number,
 template: Sound?,
 looped: boolean,
 volume: number?,
 playbackSpeed: number?,
 timePosition: number?,
 syncTolerance: number?,
 playing: boolean,
 fadeOut: number,
 fadeIn: number,
}
export type BgmLayerOptions = {
 looped: boolean?,
 volume: number?,
 playbackSpeed: number?,
 timePosition: number?,
 syncTolerance: number?,
 playing: boolean?,
 fadeOut: number?,
 fadeIn: number?,
 allowSilent: boolean?,
}
export type BgmOverrideOptions = BgmLayerOptions
export type BgmOverrideUpdateOptions = {
 templateOrName: (Sound | string)?,
 looped: boolean?,
 volume: number?,
 playbackSpeed: number?,
 timePosition: number?,
 syncTolerance: number?,
 playing: boolean?,
 fadeOut: number?,
 fadeIn: number?,
}
local soundsPools: { [Sound]: { Sound } } = {}
local sounds: { [Sound]: boolean } = {}
local active: { [Sound]: boolean } = {}
local tokens: { [Sound]: number } = {}
local unpooled: { [Sound]: boolean } = {}
local dynamicTemplates: { [string]: Sound } = {}
local attachments: { Attachment } = {}
local scope: Lifecycle.Lifecycle? = nil
local stopCharacterListener: (() -> ())? = nil
local carrier: Part? = nil
local bgm: Sound? = nil
local bgmTemplate: Sound? = nil
local bgmLayers: { [string]: BgmLayerState } = {}
local bgmLayerOrder = 0
local activeOverrideToken: number? = nil
local nextOverrideToken = 0
local bgmTransitionId = 0
local bgmFadeTween: Tween? = nil
local bgmSwitchingOut = false
local vibrationOn = true
local Tool = {}
Tool.BGMPriority = {
 Default = 0,
 Night = 50,
 Paint = 60,
 Event = 80,
 Cutscene = 100,
}
export type SoundHandle = {
 Stop: (self: SoundHandle) -> (),
 IsPlaying: (self: SoundHandle) -> boolean,
 SetPosition: (self: SoundHandle, position: Vector3) -> (),
 SetTuning: ((self: SoundHandle, playbackSpeed: number?, volumeMultiplier: number?) -> ())?,
}
local function Group(name: string): SoundGroup?
 local folder = SoundService:FindFirstChild("SoundGroups")
 local value = folder and folder:FindFirstChild(name)
 return if value and value:IsA("SoundGroup") then value else nil
end
local function BindCharacterListener(player: Player, lifetime: Lifecycle.Lifecycle): () -> ()
 local activeCharacter: Model? = nil
 local characterScope: Lifecycle.Lifecycle? = nil

 local function BindCharacter(character: Model?): ()
  if characterScope then characterScope:Destroy() end
  activeCharacter, characterScope = character, nil
  if not character then
   SoundService:SetListener(Enum.ListenerType.Camera, nil)
   return
  end

  local currentScope = Lifecycle.new()
  characterScope = currentScope
  local function RefreshListener(): ()
   local root = character:FindFirstChild("HumanoidRootPart")
   if root and root:IsA("BasePart") then
    SoundService:SetListener(Enum.ListenerType.ObjectPosition, root)
   else
    SoundService:SetListener(Enum.ListenerType.Camera, nil)
   end
  end
  local function OnCharacterChildChanged(child: Instance): ()
   if characterScope == currentScope and child.Name == "HumanoidRootPart" then RefreshListener() end
  end
  currentScope:Connect(character.ChildAdded:Connect(OnCharacterChildChanged))
  currentScope:Connect(character.ChildRemoved:Connect(OnCharacterChildChanged))
  RefreshListener()
 end

 lifetime:Connect(player.CharacterAdded:Connect(BindCharacter))
 lifetime:Connect(player.CharacterRemoving:Connect(function(character: Model): ()
  if character == activeCharacter then BindCharacter(nil) end
 end))
 BindCharacter(player.Character)
 return function(): () BindCharacter(nil) end
end

local AdoptExistingBGM: () -> ()

function Tool.Init(): ()
 if scope then return end
 local lifetime = Lifecycle.new()
 scope = lifetime
 local player = Players.LocalPlayer
 if player then stopCharacterListener = BindCharacterListener(player, lifetime) end
 AdoptExistingBGM()
end
function Tool.GetSoundTemplate(name: string): Sound?
 local folder = ReplicatedStorage:FindFirstChild("Sounds")
 local value = folder and folder:FindFirstChild(name, true)
 return if value and value:IsA("Sound") and value.SoundId ~= "" then value else nil
end
local function Recycle(sound: Sound, template: Sound): ()
 if not active[sound] then return end
 active[sound] = nil
 if bgm == sound then
  bgm = nil
  bgmTemplate = nil
 end
 local parent = sound.Parent
 sound.Parent = nil
 if parent and parent:IsA("Attachment") then parent.Parent = nil; table.insert(attachments, parent) end
 if unpooled[sound] then
  unpooled[sound] = nil
  sounds[sound] = nil
  tokens[sound] = nil
  sound:Destroy()
  return
 end
 sound.Looped = false
 local pool = soundsPools[template]
 if pool then table.insert(pool, sound) else sound:Destroy(); sounds[sound] = nil; tokens[sound] = nil end
end
local function Acquire(template: Sound, poolable: boolean?): Sound
 Tool.Init()
 local allowPool = poolable ~= false
 local pool = soundsPools[template]
 if allowPool and not pool then
  pool = {}
  soundsPools[template] = pool
 end
 local recycled = if allowPool and pool then table.remove(pool) else nil
 local sound: Sound
 if recycled then
  sound = recycled
 else
  local cloned = template:Clone()
  sound = cloned
  sounds[cloned] = true
  if not allowPool then
   unpooled[cloned] = true
  end
  local currentScope = scope
  assert(currentScope)
  currentScope:Connect(cloned.Ended:Connect(function(): () Recycle(cloned, template) end))
  currentScope:Connect(cloned.Stopped:Connect(function(): () Recycle(cloned, template) end))
 end
 tokens[sound] = (tokens[sound] or 0) + 1
 sound.Volume, sound.PlaybackSpeed, sound.TimePosition = template.Volume, template.PlaybackSpeed, 0
 active[sound] = true
 return sound
end

function Tool.PlayGlobal(template: Sound, looped: boolean?, soundGroup: SoundGroup?): Sound?
 local isLooped = looped == true
 local sound = Acquire(template, not isLooped)
 sound.SoundGroup = soundGroup or template.SoundGroup or Group("SoundEffects")
 sound.Looped = isLooped
 sound.Parent = SoundService
 sound:Play()
 return sound
end
function Tool.PlayLocal(template: Sound, position: Vector3, looped: boolean?, soundGroup: SoundGroup?): Sound?
 if not carrier then
  local part = Instance.new("Part")
  part.Name = "LocalSoundEffects"
  part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.Transparency = true, false, false, false, 1
  part.Parent = workspace
  carrier = part
 end
 local attachment = table.remove(attachments) or Instance.new("Attachment")
 attachment.Parent = carrier
 attachment.WorldCFrame = CFrame.new(position)
 local isLooped = looped == true
 local sound = Acquire(template, not isLooped)
 sound.SoundGroup = soundGroup or template.SoundGroup or Group("SoundEffects")
 sound.Looped = isLooped
 sound.Parent = attachment
 sound:Play()
 return sound
end
function Tool.PlayTemplate(template: Sound, position: Vector3?, multiplier: number?, looped: boolean?): Sound?
 if not template:IsA("Sound") or template.SoundId == "" then
  return nil
 end
 local isLooped = if looped ~= nil then looped else template.Looped
 local sound = if position then Tool.PlayLocal(template, position, isLooped) else Tool.PlayGlobal(template, isLooped)
 if sound then sound.Volume = template.Volume * (multiplier or 1) end
 return sound
end
function Tool.Play(name: string, position: Vector3?, multiplier: number?, looped: boolean?): Sound?
 local template = Tool.GetSoundTemplate(name)
 if not template then return nil end
 return Tool.PlayTemplate(template, position, multiplier, looped)
end
function Tool.PlaySoundId(soundId: string, position: Vector3?, templateName: string?, multiplier: number?, looped: boolean?): Sound?
 local baseName = templateName or "AttackSwing"
 if soundId == "" then
  return Tool.Play(baseName, position, multiplier, looped)
 end
 local baseTemplate = Tool.GetSoundTemplate(baseName)
 if baseTemplate and baseTemplate.SoundId == soundId then
  return Tool.Play(baseName, position, multiplier, looped)
 end
 local cacheKey = baseName .. "\0" .. soundId
 local cached = dynamicTemplates[cacheKey]
 local template: Sound
 if cached then
  template = cached
 else
  local created: Sound = if baseTemplate then baseTemplate:Clone() else Instance.new("Sound")
  created.Name = baseName .. "_Dynamic"
  created.SoundId = soundId
  dynamicTemplates[cacheKey] = created
  template = created
 end
 local isLooped = if looped ~= nil then looped else template.Looped
 local sound = if position then Tool.PlayLocal(template, position, isLooped) else Tool.PlayGlobal(template, isLooped)
 if sound then sound.Volume = template.Volume * (multiplier or 1) end
 return sound
end
function Tool.Stop(sound: Sound?): ()
 if sound and active[sound] then
  sound:Stop()
 end
end
function Tool.StopAllEffects(): ()
 local toStop: { Sound } = {}
 for sound in active do
  if sound ~= bgm then
   table.insert(toStop, sound)
  end
 end
 for _, sound in toStop do
  sound:Stop()
 end
end
function Tool.PlayTemplateHandle(template: Sound, position: Vector3?, multiplier: number?, looped: boolean?): SoundHandle?
 local sound = Tool.PlayTemplate(template, position, multiplier, looped)
 if not sound then return nil end
 local baseSpeed = template.PlaybackSpeed
 local baseVolume = template.Volume
 local token = tokens[sound]
 local released = false
 return {
  Stop = function(_self: SoundHandle): ()
   if released then return end
   released = true
   if active[sound] and tokens[sound] == token then
    sound:Stop()
   end
  end,
  SetPosition = function(_self: SoundHandle, nextPosition: Vector3): ()
   if released or not active[sound] or tokens[sound] ~= token then return end
   local parent = sound.Parent
   if parent and parent:IsA("Attachment") then parent.WorldPosition = nextPosition end
  end,
  IsPlaying = function(_self: SoundHandle): boolean
   return not released and active[sound] == true and tokens[sound] == token and sound.IsPlaying
  end,
  SetTuning = function(_self: SoundHandle, playbackSpeed: number?, volumeMultiplier: number?): ()
   if released or not active[sound] or tokens[sound] ~= token then return end
   if playbackSpeed then
    sound.PlaybackSpeed = baseSpeed * playbackSpeed
   end
   if volumeMultiplier then
    sound.Volume = baseVolume * volumeMultiplier
   end
  end,
 }
end
function Tool.PlayHandle(name: string, position: Vector3?, multiplier: number?, looped: boolean?): SoundHandle?
 local template = Tool.GetSoundTemplate(name)
 if not template then return nil end
 return Tool.PlayTemplateHandle(template, position, multiplier, looped)
end
local function CancelBGMFade(): ()
 if bgmFadeTween then
  bgmFadeTween:Cancel()
  bgmFadeTween = nil
 end
end

local function StopActiveBGMImmediate(): ()
 local current = bgm
 bgm = nil
 bgmTemplate = nil
 bgmSwitchingOut = false
 if current and active[current] then
  current:Stop()
 end
end

local function GetMusicTemplate(name: string): Sound?
 local value = SoundService:FindFirstChild(name)
 return if value and value:IsA("Sound") and value.SoundId ~= "" then value else nil
end

local function ResolveBGMTemplate(templateOrName: Sound | string): Sound?
 if typeof(templateOrName) == "Instance" then
  return if templateOrName:IsA("Sound") and templateOrName.SoundId ~= "" then templateOrName else nil
 end
 if templateOrName == "" then
  return nil
 end
 local bgmFolder = SoundService:FindFirstChild("BGM")
 local nested = if bgmFolder then bgmFolder:FindFirstChild(templateOrName, true) else nil
 if nested and nested:IsA("Sound") and nested.SoundId ~= "" then
  return nested
 end
 return GetMusicTemplate(templateOrName) or Tool.GetSoundTemplate(templateOrName)
end

function Tool.GetBGMTemplate(name: string): Sound?
 return ResolveBGMTemplate(name)
end

local function ApplyTimePosition(sound: Sound, timePosition: number?, looped: boolean): ()
 if timePosition ~= nil and sound.TimeLength > 0 then
  sound.TimePosition = if looped
   then timePosition % sound.TimeLength
   else math.clamp(timePosition, 0, sound.TimeLength)
 end
end

local function ApplyInPlaceBGM(
 sound: Sound,
 template: Sound,
 looped: boolean,
 volume: number?,
 playbackSpeed: number?,
 timePosition: number?,
 syncTolerance: number?,
 playing: boolean
): ()
 sound.Looped = looped
 sound.PlaybackSpeed = if playbackSpeed ~= nil then playbackSpeed else template.PlaybackSpeed
 if volume ~= nil then
  CancelBGMFade()
  sound.Volume = math.max(0, volume)
 end
 if not playing then
  if sound.IsPlaying then
   sound:Pause()
  end
  return
 end
 if timePosition ~= nil and sound.TimeLength > 0 then
  local targetPos = if looped then timePosition % sound.TimeLength else math.clamp(timePosition, 0, sound.TimeLength)
  local tolerance = syncTolerance or 0.17
  if not sound.IsPlaying or math.abs(targetPos - sound.TimePosition) > tolerance then
   sound.TimePosition = targetPos
  end
 end
 if not sound.IsPlaying then
  sound:Play()
 end
end

local function ResolveBaseBGMTemplate(isNight: boolean?): Sound?
 local dayName = Config.System.BGMTemplate
 if dayName == "" then
  return nil
 end
 local template = if isNight then GetMusicTemplate(Config.System.NightBGMTemplate) else nil
 return template or GetMusicTemplate(dayName) or Tool.GetSoundTemplate("BGM")
end

local function PickTopBGMLayer(): BgmLayerState?
 local best: BgmLayerState? = nil
 for _, layer in bgmLayers do
  if not best or layer.priority > best.priority or (layer.priority == best.priority and layer.order > best.order) then
   best = layer
  end
 end
 return best
end

local function EnsureDefaultBGMLayer(preferredTemplate: Sound?): ()
 if bgmLayers["Default"] then
  return
 end
 local template = preferredTemplate or ResolveBaseBGMTemplate(false)
 if not template then
  return
 end
 bgmLayerOrder += 1
 bgmLayers["Default"] = {
  key = "Default",
  priority = Tool.BGMPriority.Default,
  order = bgmLayerOrder,
  template = template,
  looped = true,
  volume = nil,
  playbackSpeed = nil,
  timePosition = nil,
  syncTolerance = nil,
  playing = true,
  fadeOut = DEFAULT_BGM_FADE_OUT,
  fadeIn = DEFAULT_BGM_FADE_IN,
 }
end

local function StartOrSwitchBGM(fadeOut: number, fadeIn: number): Sound?
 bgmTransitionId += 1
 local expectedId = bgmTransitionId
 CancelBGMFade()

 local function startTarget(): Sound?
  if bgmTransitionId ~= expectedId then
   return bgm
  end
  StopActiveBGMImmediate()
  local top = PickTopBGMLayer()
  if not top or not top.playing or not top.template then
   return nil
  end
  local finalTemplate = top.template
  local finalLooped = top.looped
  local finalFadeIn = if top.fadeIn ~= nil then top.fadeIn else fadeIn
  local sound = Acquire(finalTemplate, false)
  sound.Name = "ActiveBGM"
  sound.SoundGroup = Group("BGM")
  sound.Looped = finalLooped
  sound.PlaybackSpeed = if top.playbackSpeed ~= nil then top.playbackSpeed else finalTemplate.PlaybackSpeed
  sound:SetAttribute("BGMTemplateName", finalTemplate.Name)
  sound.Parent = SoundService
  ApplyTimePosition(sound, top.timePosition, finalLooped)
  local targetVol = math.max(0, if top.volume ~= nil then top.volume else finalTemplate.Volume)
  bgm = sound
  bgmTemplate = finalTemplate
  bgmSwitchingOut = false
  if finalFadeIn > 0 and targetVol > 0 then
   sound.Volume = 0
   sound:Play()
   local tween = TweenService:Create(
    sound,
    TweenInfo.new(finalFadeIn, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    { Volume = targetVol }
   )
   bgmFadeTween = tween
   tween.Completed:Once(function(): ()
    if bgmFadeTween == tween then
     bgmFadeTween = nil
    end
   end)
   tween:Play()
  else
   sound.Volume = targetVol
   sound:Play()
  end
  return sound
 end

 local current = bgm
 if current and active[current] then
  if fadeOut > 0 and current.IsPlaying and current.Volume > 0.005 then
   bgmSwitchingOut = true
   local tween = TweenService:Create(
    current,
    TweenInfo.new(fadeOut, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
    { Volume = 0 }
   )
   bgmFadeTween = tween
   tween.Completed:Once(function(): ()
    if bgmFadeTween == tween then
     bgmFadeTween = nil
    end
    if bgmTransitionId ~= expectedId then
     return
    end
    startTarget()
   end)
   tween:Play()
   return current
  end
  return startTarget()
 end
 return startTarget()
end

local function ReconcileBGM(fadeOutOverride: number?, fadeInOverride: number?): Sound?
 local top = PickTopBGMLayer()
 if not top then
  bgmTransitionId += 1
  CancelBGMFade()
  StopActiveBGMImmediate()
  return nil
 end
 if bgmSwitchingOut then
  return bgm
 end
 local current = bgm
 if not top.template then
  if not current then
   return nil
  end
  return StartOrSwitchBGM(fadeOutOverride or top.fadeOut, fadeInOverride or top.fadeIn)
 end
 if current and active[current] and bgmTemplate == top.template then
  ApplyInPlaceBGM(
   current,
   top.template,
   top.looped,
   top.volume,
   top.playbackSpeed,
   top.timePosition,
   top.syncTolerance,
   top.playing
  )
  return current
 end
 return StartOrSwitchBGM(fadeOutOverride or top.fadeOut, fadeInOverride or top.fadeIn)
end

AdoptExistingBGM = function(): ()
 if bgm or not scope then
  return
 end
 local existing = SoundService:FindFirstChild("ActiveBGM")
 if not existing or not existing:IsA("Sound") then
  return
 end
 local attrName = existing:GetAttribute("BGMTemplateName")
 local matchedTemplate = if type(attrName) == "string" and attrName ~= ""
  then ResolveBGMTemplate(attrName)
  else nil
 matchedTemplate = matchedTemplate or ResolveBaseBGMTemplate(false)
 local bindTemplate = matchedTemplate or existing
 sounds[existing] = true
 unpooled[existing] = true
 active[existing] = true
 tokens[existing] = (tokens[existing] or 0) + 1
 local currentScope = scope
 assert(currentScope)
 currentScope:Connect(existing.Ended:Connect(function(): () Recycle(existing, bindTemplate) end))
 currentScope:Connect(existing.Stopped:Connect(function(): () Recycle(existing, bindTemplate) end))
 existing.SoundGroup = Group("BGM")
 bgm = existing
 bgmTemplate = matchedTemplate
 EnsureDefaultBGMLayer(matchedTemplate)
end

function Tool.SetBGMLayer(key: string, priority: number, templateOrName: (Sound | string)?, opts: BgmLayerOptions?): ()
 Tool.Init()
 AdoptExistingBGM()
 EnsureDefaultBGMLayer(nil)
 local template = if templateOrName ~= nil then ResolveBGMTemplate(templateOrName) else nil
 if not template and not (opts and opts.allowSilent) then
  return
 end
 local prev = bgmLayers[key]
 if not prev or prev.template ~= template then
  bgmLayerOrder += 1
 end
 local order = if prev and prev.template == template then prev.order else bgmLayerOrder
 bgmLayers[key] = {
  key = key,
  priority = priority,
  order = order,
  template = template,
  looped = if opts and opts.looped ~= nil then opts.looped elseif template then template.Looped else true,
  volume = if opts then opts.volume else nil,
  playbackSpeed = if opts then opts.playbackSpeed else nil,
  timePosition = if opts then opts.timePosition else nil,
  syncTolerance = if opts then opts.syncTolerance else nil,
  playing = if template == nil then false elseif opts and opts.playing ~= nil then opts.playing else true,
  fadeOut = if opts and opts.fadeOut ~= nil then opts.fadeOut else DEFAULT_BGM_FADE_OUT,
  fadeIn = if opts and opts.fadeIn ~= nil then opts.fadeIn else DEFAULT_BGM_FADE_IN,
 }
 ReconcileBGM(opts and opts.fadeOut, opts and opts.fadeIn)
end

function Tool.ClearBGMLayer(key: string, opts: { fadeOut: number?, fadeIn: number? }?): ()
 Tool.Init()
 AdoptExistingBGM()
 if bgmLayers[key] == nil then
  return
 end
 bgmLayers[key] = nil
 if key ~= "Default" then
  EnsureDefaultBGMLayer(nil)
 end
 ReconcileBGM(opts and opts.fadeOut, opts and opts.fadeIn)
end

function Tool.PlayBGM(isNight: boolean?): Sound?
 Tool.Init()
 AdoptExistingBGM()
 EnsureDefaultBGMLayer(nil)
 if isNight == true then
  local nightTemplate = GetMusicTemplate(Config.System.NightBGMTemplate)
  if nightTemplate then
   Tool.SetBGMLayer("Night", Tool.BGMPriority.Night, nightTemplate, { looped = true })
  else
   Tool.ClearBGMLayer("Night")
  end
 elseif isNight == false then
  Tool.ClearBGMLayer("Night")
 else
  ReconcileBGM(nil, nil)
 end
 return bgm
end

function Tool.AcquireBGMOverride(templateOrName: Sound | string, opts: BgmOverrideOptions?): number
 Tool.Init()
 AdoptExistingBGM()
 nextOverrideToken += 1
 local token = nextOverrideToken
 activeOverrideToken = token
 Tool.SetBGMLayer("Cutscene", Tool.BGMPriority.Cutscene, templateOrName, opts)
 return token
end

function Tool.UpdateBGMOverride(token: number, opts: BgmOverrideUpdateOptions): ()
 if activeOverrideToken ~= token then
  return
 end
 local current = bgmLayers["Cutscene"]
 local target = opts.templateOrName or (if current then current.template else nil)
 if not target then
  return
 end
 local merged: BgmLayerOptions = {
  looped = if opts.looped ~= nil then opts.looped elseif current then current.looped else nil,
  volume = if opts.volume ~= nil then opts.volume elseif current then current.volume else nil,
  playbackSpeed = if opts.playbackSpeed ~= nil
   then opts.playbackSpeed
   elseif current then current.playbackSpeed
   else nil,
  timePosition = if opts.timePosition ~= nil
   then opts.timePosition
   elseif current then current.timePosition
   else nil,
  syncTolerance = if opts.syncTolerance ~= nil
   then opts.syncTolerance
   elseif current then current.syncTolerance
   else nil,
  playing = if opts.playing ~= nil then opts.playing elseif current then current.playing else nil,
  fadeOut = if opts.fadeOut ~= nil then opts.fadeOut elseif current then current.fadeOut else nil,
  fadeIn = if opts.fadeIn ~= nil then opts.fadeIn elseif current then current.fadeIn else nil,
 }
 Tool.SetBGMLayer("Cutscene", Tool.BGMPriority.Cutscene, target, merged)
end

function Tool.ReleaseBGMOverride(token: number, opts: { fadeOut: number?, fadeIn: number? }?): ()
 if activeOverrideToken ~= token then
  return
 end
 activeOverrideToken = nil
 Tool.ClearBGMLayer("Cutscene", opts)
end

function Tool.StopBGM(): ()
 Tool.Init()
 AdoptExistingBGM()
 bgmTransitionId += 1
 CancelBGMFade()
 table.clear(bgmLayers)
 activeOverrideToken = nil
 StopActiveBGMImmediate()
end
function Tool.SetBGMVolume(volume: number): () local group = Group("BGM"); if group then group.Volume = math.clamp(volume, 0, 1) end end
function Tool.SetSoundEffectVolume(volume: number): () local group = Group("SoundEffects"); if group then group.Volume = math.clamp(volume, 0, 1) end end
function Tool.SetVibrationsOnOffState(value: boolean): () vibrationOn = value end
function Tool.IsVibrationEnabled(): boolean return vibrationOn end
function Tool.Destroy(): ()
 if scope then scope:Destroy(); scope = nil end
 if stopCharacterListener then
  stopCharacterListener()
  stopCharacterListener = nil
 end
 for sound in sounds do sound:Destroy() end
 for _, template in dynamicTemplates do template:Destroy() end
 for _, attachment in attachments do attachment:Destroy() end
 if carrier then carrier:Destroy(); carrier = nil end
 table.clear(sounds); table.clear(active); table.clear(tokens); table.clear(unpooled); table.clear(dynamicTemplates); table.clear(soundsPools); table.clear(attachments)
 bgmTransitionId += 1
 CancelBGMFade()
 bgm = nil
 bgmTemplate = nil
 table.clear(bgmLayers)
 bgmLayerOrder = 0
 activeOverrideToken = nil
 bgmSwitchingOut = false
 vibrationOn = true
end
return Tool
