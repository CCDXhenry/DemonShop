-- 恢复资产契约：离线重新反序列化正式导出，核验模板和基础事件可恢复
local fs=require('@lune/fs')
local R=require('@lune/roblox')
local count=0
local function check(value,label)assert(value,label);count+=1 end
local function load(path)
 local map={}
 for _,node in R.deserializeModel(fs.readFile(path)) do check(map[node.Name]==nil,'no duplicate exported root');map[node.Name]=node end
 return map
end
local ui=load('Assets/UI/ProjectTemplates.rbxm')
check(ui.GameScreenGui and ui.PaintFaceGui and ui.PaintCellFrame and ui.TargetGui,'all gameplay UI roots restored')
check(ui.GameScreenGui.ScreenInsets==R.Enum.ScreenInsets.None,'GameScreenGui spans full physical viewport')
check(ui.GameScreenGui:FindFirstChild('TouchPaintFrame')==nil,'legacy TouchPaintFrame removed')
check(ui.TouchAttackFrame==nil and ui.ThrowStick==nil and ui.TouchSprintFrame==nil,'top-level touch templates consolidated into CenterFrame')
local brute = ui.BruteNameGui
check(brute and brute:IsA('BillboardGui') and brute.MaxDistance==45 and brute.AlwaysOnTop and brute.LightInfluence==0,'brute nameplate restored as a world billboard')
local title=brute.ContentFrame.NameText
check(title.TextScaled and not title.AutoLocalize and title.UIStroke.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,'brute title scales and accepts the existing localized names')
for _,name in {'CenterFrame','WindowCanvas','OverlayCanvas'} do
 local frame=ui.GameScreenGui:FindFirstChild(name)
 check(frame and frame.Size==R.UDim2.fromOffset(1920,1080) and frame.AnchorPoint==R.Vector2.new(.5,.5),'fixed root canvas restored')
 check(frame:FindFirstChildOfClass('UIScale')~=nil,'canvas scale template restored')
end
check(ui.GameScreenGui.ModalButton:IsA('ImageButton') and not ui.GameScreenGui.ModalButton.Visible,'global backdrop restored')
local center=ui.GameScreenGui.CenterFrame
local overlay=ui.GameScreenGui:FindFirstChild('OverlayCanvas')
local coins=overlay.CoinsFrame
check(overlay.ZIndex==900 and coins.ZIndex>=overlay.ZIndex and coins.CoinsText.ZIndex>coins.ZIndex,'coins render above the modal')
check(coins:IsA('ImageLabel') and coins.ScaleType==R.Enum.ScaleType.Slice and coins.SliceCenter==R.Rect.new(32,16,178,49),'coins capsule uses its nine-slice artwork')
check(coins.MoneyIcon.ScaleType==R.Enum.ScaleType.Fit and coins.CoinsText:GetAttribute('DesignTextSize')==56 and coins.CoinsText.Size==R.UDim2.fromOffset(140,75) and coins.CoinsText.UIStroke.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,'coins icon and amount use fitted artwork and text')
local coinLabels=0
for _, node in ui.GameScreenGui:GetDescendants() do
 if node.Name=='CoinsText' then coinLabels+=1 end
end
check(coinLabels==1 and not center:FindFirstChild('StatusFrame'),'only the overlay coin label remains')
local slot=center.BottomButtonsFrame.ToolButton.VisualFrame
check(slot.IconImage:IsA('ImageLabel') and slot.IconImage.ScaleType==R.Enum.ScaleType.Fit and not slot:FindFirstChild('ToolViewport'),'toolbar uses a fitted 2D image')
check(center:FindFirstChild('ResetViewButton')==nil,'ResetViewButton removed from GameScreenGui')
check(center.ExitPaintButton.Size==R.UDim2.fromOffset(320,68) and center.ExitPaintButton.Position==R.UDim2.fromOffset(960,1002) and center.ExitPaintButton.AnchorPoint==R.Vector2.new(.5,.5),'ExitPaintButton centered at 320x68')
do
 local visual=center.ExitPaintButton.VisualFrame
 local label=visual.LabelText
 check(label:IsA('TextLabel') and label.Text=='EXIT' and label.Visible and label.TextTransparency<1
  and label.ZIndex>visual.ButtonImage.ZIndex,'paint button text renders above the opaque artwork: ExitPaintButton')
end
local tc=center:FindFirstChild('TouchControlsFrame')
check(tc and tc:IsA('Frame') and tc.Size==R.UDim2.fromOffset(1920,1080) and tc.AnchorPoint==R.Vector2.new(.5,.5) and not tc.Visible,'TouchControlsFrame restored inside CenterFrame')
local jumpSlot,attackSlot,stickSlot,sprintSlot,autoSlot=tc.TouchJumpFrame,tc.TouchAttackFrame,tc.ThrowStick,tc.TouchSprintFrame,tc:FindFirstChild('TouchAutoShootFrame')
check(center:FindFirstChild('ReticleFrame')~=nil and center:FindFirstChild('HitmarkerFrame')~=nil,'CenterFrame includes ReticleFrame and HitmarkerFrame')
check(autoSlot~=nil and autoSlot:FindFirstChild('AutoShootButton')~=nil,'TouchControlsFrame includes TouchAutoShootFrame')
for _, entry in {
 {jumpSlot,1765,920,188}, {attackSlot,1555,790,176}, {stickSlot,1555,790,176},
 {sprintSlot,1796,710,126}, {autoSlot,1590,995,126},
} do
 local slot,x,y,diameter=table.unpack(entry)
 check(slot.Position==R.UDim2.fromOffset(x,y) and slot.Size==R.UDim2.fromOffset(diameter,diameter)
  and slot.AnchorPoint==R.Vector2.new(.5,.5),'fixed touch layout restored: '..slot.Name)
 check(slot:GetAttribute('MinimumTouchSize')==nil and slot:GetAttribute('JumpGap')==nil
  and slot:GetAttribute('JumpSizeRatio')==nil,'legacy dynamic layout attributes removed: '..slot.Name)
end
check(not stickSlot.Visible,'ThrowStick is hidden by default')
local autoButton=autoSlot.AutoShootButton
for _,button in {jumpSlot.JumpButton,attackSlot.AttackButton,sprintSlot.SprintButton,autoButton} do
 local visual=button:FindFirstChild('VisualFrame')
 local art=if visual then visual.ButtonImage else button
 check(button.Size==R.UDim2.fromScale(1,1) and art.BackgroundTransparency>0
  and art.BackgroundTransparency<1 and art.UICorner.TopLeftRadius==R.UDim.new(.5,0)
  and art.UICorner.TopRightRadius==R.UDim.new(.5,0) and art.UICorner.BottomLeftRadius==R.UDim.new(.5,0)
  and art.UICorner.BottomRightRadius==R.UDim.new(.5,0),
  'touch button uses a translucent circular background: '..button.Name)
end
for button, image in {
 [jumpSlot.JumpButton]='rbxassetid://81287590563159',
 [attackSlot.AttackButton]='rbxassetid://131504299932737',
 [sprintSlot.SprintButton]='rbxassetid://135258929001686',
} do
 local visual=button:FindFirstChild('VisualFrame') or button
 local icon=visual:FindFirstChild('IconImage')
 check(visual:FindFirstChild('ActionText')==nil and visual:FindFirstChild('IconGroup')==nil
  and icon and icon:IsA('ImageLabel') and tostring(icon.ImageContent)==tostring(R.Content.fromUri(image)) and icon.ScaleType==R.Enum.ScaleType.Fit,
  'button uses the uploaded image asset: '..button.Name)
end
check(jumpSlot.JumpButton.UIStroke.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,'jump has a scaled ring')
check(autoButton.VisualFrame.ActionText.Text=='AUTO' and autoButton.VisualFrame.ActionText:GetAttribute('DesignTextSize')==32,'auto attack keeps its fitted label')
check(not autoButton.VisualFrame.SelectedImage.Visible and autoButton.VisualFrame.SelectedImage.UIStroke.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,
 'auto attack selection uses a scaled ring that starts hidden')

local personal = load('Assets/UI/PersonalShopTemplates.rbxm')
local shop, hud = personal.PersonalShopFrame, personal.PersonalHudFrame
check(personal.TouchSprintFrame==nil,'TouchSprintFrame removed from PersonalShopTemplates root')
for _, canvas in {shop,hud} do
 check(canvas.Size == R.UDim2.fromOffset(1920,1080) and canvas.AnchorPoint == R.Vector2.new(.5,.5), 'M5 canvas matches parent scaling contract')
 check(canvas:FindFirstChildOfClass('UIScale') == nil, 'M5 canvas inherits scale once')
end
local panel = shop.PanelFrame
local hitTest = require('../../Scripts/ReplicatedStorage/Scripts/Client/UIManager/ModalImageHitTest')
local function mockRegion(image, x, y, w, h)
 return {
  Visible = true,
  AbsolutePosition = R.Vector2.new(x, y),
  AbsoluteSize = R.Vector2.new(w, h),
  GetAttribute = function(_, key) return image:GetAttribute(key) end,
 }
end
local panelHit = mockRegion(panel, 266, 120, 1389 / 2, 943 / 2)
check(panel:GetAttribute('ModalContentHeight')==nil and panel:GetAttribute('ModalAlphaRows')~=nil,'shop restores an alpha mask instead of the fixed height cutoff')
check(hitTest.ContainsImage(panelHit, R.Vector2.new(266 + 350, 120 + 425)),'scaled skull near the bottom remains clickable')
check(not hitTest.ContainsImage(panelHit, R.Vector2.new(269, 123)),'scaled transparent corner is backdrop')
check(not hitTest.ContainsImage(panelHit, R.Vector2.new(600, 580)),'scaled transparent bottom margin is backdrop')
local coinHit = mockRegion(coins, 100, 100, 210, 65)
check(hitTest.ContainsImage(coinHit, R.Vector2.new(200, 130)),'foreground coin capsule has a visible hit region')
check(coins.CoinsText.FontFace.Weight==R.Enum.FontWeight.ExtraBold and panel.HeaderFrame.TitleText.FontFace.Weight==R.Enum.FontWeight.ExtraBold,'shop typography uses the prototype weight fallback')
check(panel.AbilitiesButton.VisualFrame.ButtonImage.ScaleType==R.Enum.ScaleType.Stretch and panel.ToolsButton.VisualFrame.ButtonImage.ScaleType==R.Enum.ScaleType.Stretch,'tabs use full authored artwork')
check(panel.HeaderFrame.TitleText:GetAttribute('DesignTextSize')==88 and panel.AbilitiesButton.VisualFrame.TitleText:GetAttribute('DesignTextSize')==56,'shop heading and tabs restore with larger type')
check(panel.AbilitiesFrame.runeRange.TitleText:GetAttribute('DesignTextSize')==56 and panel.AbilitiesFrame.runeRange.CompareFrame.PrimaryText:GetAttribute('DesignTextSize')==44,'shop ability headings and figures restore with larger type')
check(panel.ToolsFrame.weapon.CompareFrame.PrimaryText:GetAttribute('DesignTextSize')==32 and panel.ToolsFrame.weapon.CompareFrame.SecondaryText:GetAttribute('DesignTextSize')==36,'tool comparisons preserve distinct larger type roles')
check(panel.ToolsFrame.weapon.BuyButton.VisualFrame.ContentFrame.TitleText:GetAttribute('DesignTextSize')==56,'shop prices use larger type')
check(panel:IsA('ImageLabel') and panel.Size==R.UDim2.fromOffset(1389,943),'shop uses the full-size panel artwork')
for _, name in {'ActiveTabImage','InactiveTabImage'} do
 check(type(panel:GetAttribute(name))=='string','shop declares tab artwork: '..name)
end
check(#panel.AbilitiesFrame:GetChildren() == 3 and #panel.ToolsFrame:GetChildren() == 2, 'shop contains all five purchase cards')
check(not panel.AbilitiesButton.VisualFrame.AlertFrame.Visible and not panel.ToolsButton.VisualFrame.AlertFrame.Visible and not hud:FindFirstChild('ShopButton') and hud:FindFirstChild('StaminaFrame'),'purchase badges default hidden and only the stamina HUD is retained')
for _, page in {panel.AbilitiesFrame,panel.ToolsFrame} do
 for _, card in page:GetChildren() do
  check(card.IconImage:IsA('ImageLabel') and card.IconImage.ImageContent.Uri~=nil and card.IconImage.ScaleType==R.Enum.ScaleType.Fit and not card:FindFirstChild('ProgressFrame') and not card:FindFirstChildOfClass('ViewportFrame'),'shop card uses a 2D icon without legacy progress markers')
  check(card.CompareFrame.ScaleType==R.Enum.ScaleType.Slice and card.CompareFrame.SliceCenter==R.Rect.new(24,24,64,64),'comparison uses nine-slice artwork')
  local secondary=card.CompareFrame:FindFirstChild('SecondaryText')
  check((secondary~=nil)==(page==panel.ToolsFrame),'tools alone show a second comparison line')
  if secondary then
   check(secondary.TextColor3==R.Color3.fromRGB(253,215,5) and secondary.UIStroke.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,'next tool uses outlined gold text')
  end
  local buy=card.BuyButton
  check(buy.VisualFrame.ButtonImage.ScaleType==R.Enum.ScaleType.Stretch and buy.VisualFrame.ContentFrame.MoneyIcon:IsA('ImageLabel'),'purchase button uses artwork and a separate money icon')
  for _, name in {'AvailableImage','LockedImage','MaxImage'} do
   check(type(buy:GetAttribute(name))=='string','purchase button declares state artwork: '..name)
  end
 end
end
local models = load('Assets/Models/GameModels.rbxm').Models
local expectedCategories = {
	Characters = true,
	Weapons = true,
	CarryRigs = true,
	Items = true,
	Effects = true,
	Previews = true,
}
local categoryCount = 0
for _, child in models:GetChildren() do
	check(child:IsA('Folder') and expectedCategories[child.Name] == true, 'Models root only contains semantic category folders: ' .. child.Name)
	categoryCount += 1
end
check(categoryCount == 6, 'Models contains all 6 semantic category folders')
check(models:FindFirstChild('NeonContractDistrict') == nil and models:FindFirstChild('UnlockPad') == nil and models:FindFirstChild('Club') == nil and models:FindFirstChild('PersonalShopPreviews') == nil, 'Models excludes static district, edit-only UnlockPad, retired Club and legacy preview folder')

local characters = models.Characters
check(characters:FindFirstChild('WhiteR15') == nil, 'retired WhiteR15 excluded from Characters')
for _, name in {'WhiteR15-People', 'HellBrute_1', 'HellBrute_2', 'AutoClerk'} do
	local rig = characters:FindFirstChild(name)
	check(rig and rig:IsA('Model'), 'character template restores under Characters: ' .. name)
end

local weapons = models.Weapons
local gunNames = {
	'Gun4_0', 'Gun4_2', 'Gun4_3', 'Gun31_0', 'Gun30_0', 'Gun5_3',
	'Gun9_2', 'Gun25_0', 'Gun8_2', 'Gun12_1', 'Gun19_1', 'Gun17_3',
}
for _, legacyName in {'W01_RustyPan', 'W02_IronCrowbar', 'W03_DemonScimitar', 'W04_ReaperScythe', 'W05_VoidCannon', 'W06_AbyssalHammer'} do
	check(weapons:FindFirstChild(legacyName) == nil, 'legacy melee weapon excluded: ' .. legacyName)
end
local starterStick = weapons:FindFirstChild('Melee_WoodStick')
check(starterStick and starterStick:IsA('Tool') and not starterStick.CanBeDropped, 'starter melee stick template under Weapons')
check(starterStick and starterStick:FindFirstChild('Handle') and starterStick.Handle:IsA('BasePart'), 'starter stick has Handle')
local stickTrailAnchor = starterStick and starterStick.Handle:FindFirstChild('SwingTrailAnchor')
check(
	stickTrailAnchor ~= nil
		and stickTrailAnchor:HasTag('ClientVfxAnchor')
		and stickTrailAnchor:GetAttribute('VfxId') == 'Melee_WoodStick_SwingTrail',
	'starter stick has SwingTrailAnchor'
)
local mountedVfx = models.Effects:FindFirstChild('MountedVfx')
local stickTrailBucket = mountedVfx and mountedVfx:FindFirstChild('Melee_WoodStick_SwingTrail')
check(stickTrailBucket ~= nil and stickTrailBucket:FindFirstChild('SwingTrail') ~= nil, 'MountedVfx contains SwingTrail')
for _, name in gunNames do
	local tool = weapons:FindFirstChild(name)
	check(tool and tool:IsA('Tool') and not tool.CanBeDropped, 'restored gun tool template under Weapons: ' .. name)
	check(tool:FindFirstChild('Handle') and tool.Handle:IsA('BasePart'), 'gun has Handle: ' .. name)
	check(tool.Handle:FindFirstChild('SoundsAttachment') ~= nil, 'gun has SoundsAttachment: ' .. name)
	check(tool:FindFirstChild('MuzzleAttachment', true) ~= nil, 'gun has MuzzleAttachment: ' .. name)
	check(tool:FindFirstChild('Animations') ~= nil, 'gun has Animations: ' .. name)
	local hasPackageLink = false
	for _, desc in tool:GetDescendants() do
		if desc:IsA('PackageLink') then
			hasPackageLink = true
			break
		end
	end
	check(not hasPackageLink, 'gun has no PackageLink: ' .. name)
end

local carryRigs = models.CarryRigs
local previews = models.Previews
for tier = 1, 4 do
 local id = 'T' .. tier
 local rig = carryRigs:FindFirstChild('CarryRig_' .. id)
 check(rig and rig:IsA('Model') and rig.PrimaryPart == rig.RootPart, 'carry rig restores under CarryRigs with a primary part: ' .. id)
 local mode = rig:GetAttribute('CarryMode')
 if mode == 'Trail' then
  check(typeof(rig:GetAttribute('TrailDistance')) == 'number' and typeof(rig:GetAttribute('WheelRadius')) == 'number' and not previews:FindFirstChild(id), 'trail carry rig has trail attributes and single source: ' .. id)
 else
  check(typeof(rig:GetAttribute('MountOffset')) == 'CFrame' and not previews:FindFirstChild(id), 'carry rig has exactly one source: ' .. id)
 end
 for _, part in rig:GetChildren() do
  check(part:IsA('BasePart') and part.Massless and part.Anchored and not part.CanCollide and not part.CanQuery and not part.CanTouch, 'carry rig restores passive parts: ' .. id)
  if part ~= rig.PrimaryPart then
   local weld = rig.RootPart:FindFirstChild('Weld_' .. part.Name)
   local bound = weld and weld.Part0 == rig.RootPart and weld.Part1 == part
   if not bound and mode == 'Trail' then
    for _, inst in rig:GetDescendants() do
     if inst:IsA('Motor6D') and inst.Part0 == rig.RootPart and inst.Part1 == part then
      bound = true
      break
     elseif inst:IsA('WeldConstraint') and inst.Part1 == part and inst.Part0 and inst.Part0:IsA('BasePart') and inst.Part0 ~= rig.RootPart then
      bound = true
      break
     end
    end
   end
   check(bound, 'visible part weld or wheel motor restores: ' .. part.Name)
  end
 end
end

local items = models.Items
check(items:FindFirstChild('Potion') and items.Potion:IsA('Tool'), 'Potion tool template restores under Items')
local effects = models.Effects
for _, fxName in {'ThrowAim', 'Bullet1', 'Bullet2', 'LivingOrganismImpact', 'NonLivingThingImpact', 'ExplosionEffect'} do
	check(effects:FindFirstChild(fxName) ~= nil, 'effect template restores under Effects: ' .. fxName)
end
check(previews:FindFirstChild('T0') and previews.T0:IsA('Model'), 'T0 unarmed preview restores under Previews')
check(previews.ViewportWorld:IsA('WorldModel') and #previews.ViewportWorld:GetChildren()==0, 'viewport containers clone the empty Previews.ViewportWorld template')
for _, templates in {ui, personal} do
 for _, template in templates do
  for _, node in template:GetDescendants() do
   check(not node:IsA('Model') and not node:IsA('WorldModel'), 'UI recovery packages contain no models or viewport containers')
  end
 end
end
check(ui.BruteShopFrame~=nil,'brute shop is included in the gameplay recovery package')
for _, template in {ui.GameScreenGui, ui.BruteShopFrame, shop, hud} do
 for _, node in template:GetDescendants() do
  if node:IsA('GuiButton') and node.Name ~= 'ModalButton' then
   check(node.AnchorPoint==R.Vector2.new(0.5,0.5) and node:GetAttribute('HasInteractionEffect')==true,
    'button is centered and marked for effects: '..node.Name)
   local visual=node:FindFirstChild('VisualFrame')
   local special=node==jumpSlot.JumpButton or node==attackSlot.AttackButton or node==stickSlot.StickButton
   if special then
    check(visual==nil and node:FindFirstChildOfClass('UIScale')~=nil,'held control keeps its scale on the input node: '..node.Name)
    if node~=stickSlot.StickButton then
     check(node:GetAttribute('PressedScale')==0.86 and node:GetAttribute('PressTweenSeconds')==0.1,'hold tween settings restored: '..node.Name)
    end
   else
    check(node:FindFirstChildOfClass('UIScale')==nil and visual and visual:IsA('Frame')
     and visual.AnchorPoint==R.Vector2.new(.5,.5) and visual.Position==R.UDim2.fromScale(.5,.5)
     and visual.Size==R.UDim2.fromScale(1,1) and not visual.Interactable
     and visual:FindFirstChildOfClass('UIScale')~=nil and node.BackgroundTransparency==1,
     'ordinary button has a fixed hit region and a passive visual layer: '..node.Name)
   end
  end
 end
end
for _, template in {shop,hud} do
 for _, instance in template:GetDescendants() do
  if instance:IsA('UIStroke') then check(instance.StrokeSizingMode==R.Enum.StrokeSizingMode.ScaledSize,'shop uses scaled outlines') end
  if instance:IsA('TextLabel') and instance.Name~='ShadowText' then check(not instance.TextWrapped and not instance.TextScaled and type(instance:GetAttribute('DesignTextSize'))=='number','shop single-line labels have a design font size') end
 end
end
local rs=load('Assets/Foundation/ReplicatedStorage.rbxm')
for _,name in {'NotifyPlayerInfoInit','NotifyPlayersOtherPlayerInfoInit','NotifyPlayerAcquiredGamePass','NotifyPlayerLeft','RequestSetBGMVolume','RequestSetSoundEffectVolume','RequestSetVibrationsOnOffState','FoundationRequest','GameRequest','GameNotify'} do
 check(rs.RemoteEvents:FindFirstChild(name) and rs.RemoteEvents[name]:IsA('RemoteEvent'),'remote restored: '..name)
end
check(rs.RemoteEvents:FindFirstChild('FoundationNotify')==nil,'retired remote excluded from recovery')
for _,name in {'CloseWindow','OpenWindow','LocalPlayerInfoInit','OtherPlayerInfoInit','LocalPlayerAcquiredGamePass'} do
 check(rs.BindableEvents:FindFirstChild(name)~=nil,'client message restored: '..name)
end
local ss=load('Assets/Foundation/ServerStorage.rbxm')
check(ss.BindableEvents.PlayerInfoInit:IsA('BindableEvent'),'server message restored')
local sounds=load('Assets/Foundation/SoundService.rbxm')
check(sounds.SoundGroups.BGM:IsA('SoundGroup') and sounds.SoundGroups.SoundEffects:IsA('SoundGroup'),'sound groups restored')
for _,roots in {ui,rs,ss,sounds} do
 for _,root in roots do for _,node in root:GetDescendants() do check(not node:IsA('LuaSourceContainer'),'recovery resources contain no script source') end end
end
print(string.format('PASS: %d restored asset assertions (actual RBXM deserialize)',count))
