-- UI 模板管理器回归：单例、动作重绑、1920×1080 触控区、双端画符按钮、翻译释放、标牌及参考层生命周期
local U=require('./FoundationUIBoundary')
local UI=require('./UIManager')
local R=require('@lune/roblox')
local checks=0
local function check(value,message) assert(value,message);checks+=1 end
local screen=UI.GetGameScreenGuiManager()
local gui=UI.CreateGameScreenGui()
local root=gui:WaitForChild('CenterFrame')
check(UI.CreateGameScreenGui()==gui and screen.gui==gui,'one main GUI belongs to its dedicated manager')
check(gui:FindFirstChild('TouchPaintFrame')==nil,'legacy TouchPaintFrame is removed')
local tc=root:WaitForChild('TouchControlsFrame')
check(screen.touchControls==tc and tc.Size==R.UDim2.fromOffset(1920,1080),'TouchControlsFrame lives inside CenterFrame at 1920x1080')
local calls=0
local heldStates={}
local autoShootToggles=0
local function onAction() calls+=1 end
local actions={
	attack=onAction,
	setFireHeld=function(held) table.insert(heldStates,held) end,
	toggleAutoShoot=function() autoShootToggles+=1 end,
	exitPaint=onAction,
}
local attack=screen.attackButton
local baseAttackInputs=attack.InputBegan:Count()
screen:BindActions(actions);screen:BindActions(actions)
local button=root:WaitForChild('ExitPaintButton')
button.Activated:Fire()
check(calls==1 and button.Activated:Count()==1,'rebinding actions disconnects previous handlers')
local pressInput={UserInputType=R.Enum.UserInputType.MouseButton1}
attack.InputBegan:Fire(pressInput)
check(calls==2 and #heldStates==1 and heldStates[1]==true and attack.InputBegan:Count()==baseAttackInputs+1,'touch attack presses once and sets fire held')
attack.InputEnded:Fire(pressInput)
check(#heldStates==2 and heldStates[2]==false,'releasing touch attack clears fire held')
screen.autoShootButton.Activated:Fire()
check(autoShootToggles==1,'auto shoot button toggles callback')
screen:SetAutoShootActive(true)
check(screen.autoShootSelectedImage.Visible,'SetAutoShootActive shows selected indicator')
screen:SetAutoShootActive(false)
check(not screen.autoShootSelectedImage.Visible,'SetAutoShootActive hides selected indicator')
local reticleNode,hitmarkerNode,reticleRoot=screen:GetReticleElements()
check(reticleNode~=nil and hitmarkerNode~=nil and reticleRoot==root,'manager exposes reticle, hitmarker, and center root')
U.UserInputService.MouseIconEnabled=true
screen:SetReticleActive(true)
check(not U.UserInputService.MouseIconEnabled,'active reticle hides system cursor')
screen:SetReticleActive(false)
check(U.UserInputService.MouseIconEnabled,'inactive reticle restores system cursor')
local touchJump=tc:WaitForChild('TouchJumpFrame')
local touchAttack=tc:WaitForChild('TouchAttackFrame')
local touchSprint=tc:WaitForChild('TouchSprintFrame')
local throwStick=tc:WaitForChild('ThrowStick')
check(screen:GetJumpButton()==touchJump:WaitForChild('JumpButton') and screen:GetSprintButton()==touchSprint:WaitForChild('SprintButton'),'manager exposes fixed jump and sprint buttons')
local jumpPos,attackPos,sprintPos,stickPos=touchJump.Position,touchAttack.Position,touchSprint.Position,throwStick.Position
local jumpSize,attackSize,sprintSize,stickSize=touchJump.Size,touchAttack.Size,touchSprint.Size,throwStick.Size
local beforeRefreshHeld=#heldStates
screen:Refresh({painting=false,hasTarget=true,canAttack=true})
check(not tc.Visible and not screen.touchAttack.Visible,'desktop keeps TouchControlsFrame hidden')
check(#heldStates==beforeRefreshHeld,'desktop Refresh does not clear mouse fireHeld when touch button was not pressed')
U.UserInputService.TouchEnabled=true
U.UserInputService.PreferredInput=R.Enum.PreferredInput.Touch
U.UserInputService.PreferredInputChanged:Fire()
check(tc.Visible and screen.touchJump.Visible and screen.touchAttack.Visible and screen.touchAutoShoot.Visible and screen.touchSprint.Visible and not screen.throwStick.Visible,'touch preferred input shows jump, attack, auto shoot and sprint and hides throw stick')
attack.InputBegan:Fire({UserInputType=R.Enum.UserInputType.Touch})
check(heldStates[#heldStates]==true,'touch press sets fireHeld')
screen:Refresh({painting=false,hasTarget=false,windowOpen=true,canAttack=true})
check(heldStates[#heldStates]==false,'hiding active touch attack releases touch fireHeld')
screen:Refresh({painting=false,hasTarget=false,canAttack=true})
check(touchJump.Position==jumpPos and touchAttack.Position==attackPos and touchSprint.Position==sprintPos and throwStick.Position==stickPos,'touch positions stay fixed in 1920x1080 canvas')
check(touchJump.Size==jumpSize and touchAttack.Size==attackSize and touchSprint.Size==sprintSize and throwStick.Size==stickSize,'touch sizes stay fixed in 1920x1080 canvas')
screen:Refresh({painting=false,hasTarget=false,canThrow=true})
check(tc.Visible and not screen.touchAttack.Visible and screen.throwStick.Visible and screen.touchJump.Visible,'carrying body swaps attack for throw stick while keeping jump visible')
screen:Refresh({painting=false,hasTarget=false,canAttack=true})
check(screen.touchAttack.Visible and not screen.throwStick.Visible,'weapon stays usable while carrying')
screen:Refresh({painting=false,hasTarget=false})
check(not screen.touchAttack.Visible and not screen.throwStick.Visible,'unarmed and empty hides both actions')
screen:Refresh({painting=false,hasTarget=false,windowOpen=true,canThrow=true})
check(not tc.Visible and not screen.touchAttack.Visible and not screen.touchSprint.Visible and not screen.throwStick.Visible,'an open window hides all touch controls')
screen:SetPainting(true)
check(screen.paintFrame.Visible and screen.buttons.ExitPaintButton.Visible and root:FindFirstChild('ResetViewButton')==nil and not tc.Visible,'touch painting uses shared ExitPaintButton without ResetViewButton and hides TouchControlsFrame')
screen:SetProgress(.375)
check(screen.labels.ProgressText.Text=='37%' and screen.fill.Size==R.UDim2.fromScale(.375,1),'paint progress updates number and fill')
local brush=root:WaitForChild('PaintBrushCursorImage')
screen:UpdatePointer(nil,false)
check(U.pointerRoot==root,'pointer uses the manager-owned root')
check(not brush.Visible and not screen.brushCursor,'the brush requires a valid surface contact')
screen:UpdatePointer(R.Vector2.zero,true)
check(not brush.Visible and screen.brushCursor,'3D brush keeps legacy 2D cursor hidden while active')
screen:Refresh({painting=true,hasTarget=false})
check(not brush.Visible and screen.brushCursor,'touch paint refresh keeps brushCursor active without 2D cursor')
screen:UpdatePointer(R.Vector2.zero,false)
check(not brush.Visible and screen.brushCursor,'lifting the finger keeps brushCursor attached without 2D cursor')
screen:SetPainting(false)
U.UserInputService.TouchEnabled=false
U.UserInputService.PreferredInput=R.Enum.PreferredInput.KeyboardAndMouse
U.UserInputService.MouseIconEnabled=true
U.GuiService.MenuIsOpen=false
screen:SetPainting(true)
screen:UpdatePointer(R.Vector2.zero,false)
check(not U.UserInputService.MouseIconEnabled,'desktop paint hides the system cursor')
check(screen.buttons.ExitPaintButton.Visible and root:FindFirstChild('ResetViewButton')==nil,'desktop painting exposes shared ExitPaintButton without ResetViewButton')
U.GuiService.MenuIsOpen=true
screen:Refresh({painting=true,hasTarget=false})
check(U.UserInputService.MouseIconEnabled,'the Roblox menu restores the system cursor')
U.GuiService.MenuIsOpen=false
screen:SetPainting(false)
check(U.UserInputService.MouseIconEnabled,'leaving paint keeps the system cursor')
U.UserInputService.TouchEnabled=true
screen:ShowNotice({kind='Message',textId='PaintSegmentLimit'})
local notice=screen.labels.NoticeText
check(notice.translationKey~=nil,'notices use translation controller')
check(notice.TextColor3==R.Color3.fromRGB(255,77,79),'blocked notice uses blocked red color')
local baseNoticePos=R.UDim2.new(0.5,0,0,792)
notice.Position=baseNoticePos
screen:ShowNotice({kind='Message',textId='HandsFull'})
check(notice.TextColor3==R.Color3.fromRGB(255,77,79) and notice.Position==baseNoticePos,'blocked notice shakes and returns to base position')
screen:ShowNotice({kind='Message',textId='CoinsAwarded',textArgs={'100'}})
check(notice.TextColor3==R.Color3.fromRGB(255,216,77),'success notice uses gold color')
screen:ShowNotice({kind='Message',textId='HitCount',textArgs={'1','3'}})
check(notice.TextColor3==R.Color3.fromRGB(245,238,255),'default notice uses light white color')
screen:SetText('NoticeText',{textId='PaintSegmentLimit'})
check(notice.TextColor3==R.Color3.fromRGB(255,77,79),'SetText blocked notice uses red color')
screen:SetText('NoticeText',nil)
check(notice.TextColor3==R.Color3.fromRGB(245,238,255),'clearing NoticeText restores default color')
local target=UI.GetTargetGuiManager()
local part=U.Node('Head','Part')
target:Refresh({adornee=part,visible=true,hits=1,touch=false})
local targetGui=target.gui
check(targetGui.Parent==U.playerGui and targetGui.Enabled and targetGui.Adornee==part,'target remains private in PlayerGui and shows the health bar')
check(targetGui.MaxDistance==45,'focus bar uses the template distance limit')
local fill=targetGui:FindFirstChild('FillImage',true)
check(fill and fill.Size==R.UDim2.fromScale(2/3,1),'one hit leaves two thirds of the health bar')
target:Refresh({adornee=part,visible=true,hits=999,touch=false})
check(not targetGui.Enabled,'target hides prompt when stunned')
target:Refresh({visible=false,hits=0,touch=true})
check(not targetGui.Enabled and targetGui.Adornee==nil,'lost target clears adornment and hides prompt')
local anotherHead=U.Node('Head','Part')
local visibleHeads={first=part,second=anotherHead}
local function resolveHead(id) return visibleHeads[id] end
target:ShowHit('first',2,1,10,part)
check(target.hitBars.first.gui.MaxDistance==0,'confirmed hit bar has no camera distance limit')
target:ShowHit('second',4,1,10,anotherHead)
target:ShowHit('first',3,2,10.65,part)
target:ShowHit('first',2,1,10.75,part)
target:RefreshHits(11.6,resolveHead)
target:Refresh({id='first',adornee=part,visible=true,hits=1,touch=false})
check(not targetGui.Enabled and target.hitBars.first.fill.Size==R.UDim2.fromScale(1/3,1),'confirmed hit takes precedence over focus and older hits')
check(target.hitBars.second==nil,'different targets expire independently')
visibleHeads.first=anotherHead
target:RefreshHits(11.7,resolveHead)
check(target.hitBars.first.gui.Adornee==anotherHead,'hit bar follows visual head replacement')
target:ShowHit('first',4,3,11.8,anotherHead)
check(target.hitBars.first==nil,'final hit removes the hit bar')
target:Refresh({id='first',adornee=anotherHead,visible=true,hits=2,touch=false})
target:ShowHit('first',3,2,11.7,anotherHead)
check(not targetGui.Enabled and target.hitBars.first==nil,'final hit blocks stale focus and delayed hit packets')
target:ShowHit('second',5,2,11.8,anotherHead)
visibleHeads.second=nil
target:RefreshHits(11.9,resolveHead)
check(target.hitBars.second==nil,'streaming out removes the hit bar')
target:ShowHit('second',6,1,12,nil)
target:RefreshHits(12.1,resolveHead)
check(not target.hitBars.second.gui.Enabled,'a head that has not streamed in keeps its hit bar hidden')
visibleHeads.second=anotherHead
target:RefreshHits(12.2,resolveHead)
check(target.hitBars.second.gui.Enabled and target.hitBars.second.gui.Adornee==anotherHead,'a late head binds within the hit window')
target:Destroy();target:Destroy()
check(targetGui.destroyed and target.gui==nil,'target teardown is idempotent')
target:Init()
check(target.gui~=targetGui,'target can initialize after teardown')
local guide=UI.GetScreenLayoutGuideFrameManager()
check(next(guide.frames)==nil,'normal startup creates no design guide')
local reference=guide:Create(root)
check(reference.Parent==root and guide.frames[reference]~=nil,'explicit design guide has a registered owner')
reference:Destroy()
check(next(guide.frames)==nil,'external guide destruction unregisters ownership')
guide:Create(root);guide:Destroy();guide:Destroy()
check(next(guide.frames)==nil,'guide bulk teardown is idempotent')
local textSignal=notice:GetPropertyChangedSignal('Text')
screen:UnbindActions();button.Activated:Fire();attack.InputBegan:Fire({UserInputType=R.Enum.UserInputType.MouseButton1})
check(calls==3 and button.Activated:Count()==0 and attack.InputBegan:Count()==baseAttackInputs,'stopped gameplay cannot receive UI actions')
UI.Destroy();UI.Destroy()
check(gui.destroyed and textSignal:Count()==0 and notice.translationKey==nil,'main teardown releases GUI, text listeners and translation registration')
U.UserInputService.TouchEnabled=false
local replacement=UI.CreateGameScreenGui()
check(replacement~=gui and replacement.Parent==U.playerGui,'whole UI can initialize again after repeated destruction')
UI.Destroy()
print('PASS: '..checks..' dedicated UI template manager assertions (production modules; engine signals and translation service mocked)')
