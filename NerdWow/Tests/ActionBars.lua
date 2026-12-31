local t=...
local equal=t.equal
local function noop() end
t.test("bloco central: Bandos de Guerra e menu de classe em ambiente restrito",function()
    local n,e={},{}
    e.GetFlyoutInfo=function(id) return id==1 and "Bandos de Guerra" or "Portais",nil,3,true end
    e.GetFlyoutSlotInfo=function(id,i) return id*10+i,i+100,i~=3,"Opção "..i end
    t.loadModule("Integration/ActionFlyouts.lua",n,e)
    local F=n.ActionFlyouts
    local click=assert(loadstring("return function(self,button,down) "..F.click.." end"))
    local page,id=1,1
    local menu={Hide=function(m) m.on=false end,Show=function(m) m.on=true end,IsShown=function(m) return m.on end,
        GetAttribute=function() return true end,ClearAllPoints=noop,SetPoint=noop}
    local key={GetParent=function() return {GetAttribute=function() return page end} end,GetID=function() return 2 end}
    local env={control={GetAttribute=function() return true end,GetFrameRef=function(_,k) equal(k,"fly"..id); return menu end},
        GetActionInfo=function(slot) equal(slot,12*(page-1)+2); if id then return "flyout",id end end}
    setfenv(click,env)
    local press=click()
    for i=1,2 do
        id,page=i,i
        equal(#F.Spells(id),2); equal(F.Spells(id)[1].id,10*i+1)
        equal(press(key,"LeftButton",true),false); assert(menu.on)
        press(key,"LeftButton",false); assert(menu.on)
        press(key,"LeftButton",true); assert(not menu.on)
    end
    id=nil; equal(press(key,"LeftButton",true),nil)
end)
t.test("bloco central: páginas, teclas, piso, pouso, combate e restauração",function()
    local s=t.configuration.cornersScene(1920,1080)
    local e,n=s.r.env,s.n
    local create=e.CreateFrame
    local listener,driver
    e.CreateFrame=function(kind,name,parent,template,id)
        assert(not s.combat)
        local f=create(kind,name,parent,template)
        if id then f:SetID(id) end
        if not parent then listener=f end
        function f:UnregisterAllEvents() self.events={} end
        function f:IsEventRegistered(name) return self.events[name] end
        f.GetName=function() return name end
        f.SetNormalTexture=noop; f.SetPushedTexture=noop; f.SetHighlightTexture=noop
        if kind=="CheckButton" then
            equal(template,"SecureActionButtonTemplate")
            function f:secureClick()
                local popup=self.popup or e.SpellFlyout
                assert(self.popup==nil and popup==e.SpellFlyout,"UseAction bloqueada por popup")
                equal(self:GetAttribute("type"),"action")
                return self:CalculateAction()
            end
        end
        f.RegisterForDrag=noop; f.RegisterForClicks=noop
        if kind=="Cooldown" then
            f.SetDrawEdge=noop; f.SetDrawSwipe=noop; f.SetHideCountdownNumbers=noop; function f:Clear() self.duration=nil end
            function f:SetCooldownFromDurationObject(duration,clear)
                assert(type(duration)=="table" and duration.valid and clear==true,"bad duration")
                self.duration=duration.value
            end
            local label=f:CreateFontString()
            f.GetCountdownFontString=function() return label end
        end
        function f:CalculateAction() return (parent:GetAttribute("actionpage")-1)*12+self:GetID() end
        return f
    end
    e.Enum={EditModeActionBarSetting={AlwaysShowButtons=1}}
    e.MainActionBar={GetSettingValueBool=function() return true end}
    e.MultiBarBottomLeft=e.MainActionBar; e.MultiBarBottomRight=e.MainActionBar
    e.RegisterStateDriver=function(frame,key,rule) if key=="page" then driver={frame=frame,rule=rule} else frame:SetShown(frame.name=="NerdWowActionBars") end end
    e.UnregisterStateDriver=function() assert(not s.combat) end
    e.C_ActionBar={GetActionCooldownDuration=noop,HasAction=function() return false end}
    e.wipe=function(a) for k in pairs(a) do a[k]=nil end end
    e.print=noop
    local refs,wrapped={},{}
    e.SecureHandlerWrapScript=function(frame,script,header,pre,post)
        assert(not s.combat and script=="OnClick")
        wrapped[frame]={pre=pre,post=post}
    end
    e.SecureHandlerSetFrameRef=function(root,key,menu) assert(not s.combat); refs[key]=menu end
    e.GetCVarBool=function() return true end
    e.GetActionInfo=function(slot) if slot==60 then return "flyout",31 end end
    e.GetFlyoutInfo=function() return "Bandos de Guerra",nil,2,true end
    e.GetFlyoutSlotInfo=function(_,i) return i,i,true,"Magia "..i end
    e.C_Spell={GetSpellTexture=function() return 135812 end}
    e.GetBindingKey=function(command) if command=="ACTIONBUTTON1" then return "1","SHIFT-F" end return command end
    local native=true
    e.issecurevariable=function(frame,key) return key~="popup" or frame.popup==nil end
    e.GetBindingAction=function(key) return s.bindings[key] and ("CLICK "..s.bindings[key]..":LeftButton") or key end
    n.NativeActions={Active=function() return not native end,Disable=function() assert(not s.combat); native=false end,Restore=function() assert(not s.combat); native=true end}
    local faults={}
    n.DiagnosticAPI.Record=function(_,code,_,context) faults[#faults+1]=code.."/"..context.stage end
    n.DiagnosticAPI.Capture=function(fault) return fault end
    n.StatusBarsUI={ReferenceCorners=function() return false end,Dock=function() return {top=990,left=0,right=1920,foot=4,seam=1} end}
    n.DiagnosticAPI.Try=function(fn,...) return true,fn(...) end
    for _,name in ipairs({"ActionView","ActionFlyouts","ActionBars"}) do t.loadModule("Integration/"..name..".lua",n,e) end
    local ui=n.ActionBarsUI
    ui.Initialize(s.settings)
    local fire=listener.scripts.OnEvent
    fire(listener,"PLAYER_ENTERING_WORLD")
    local view=assert(ui.Surface())
    local flyButton=view.rows[3].buttons[12]
    assert(flyButton.arrow:IsShown() and not view.rows[1].buttons[1].arrow:IsShown())
    assert(flyButton.arrow:GetWidth()*e.UIParent:GetEffectiveScale()>=13)
    local tooltip={}
    e.GameTooltip={SetOwner=noop,Show=noop,SetText=function(_,text) tooltip.name=text end,
        AddLine=function(_,text) tooltip.help=text end}
    flyButton.frame.scripts.OnEnter(flyButton.frame)
    equal(tooltip.name,"Bandos de Guerra")
    assert(tooltip.help:find("opções"))
    local fly={}
    n.ActionFlyouts.Frames(fly)
    equal(#fly,3)
    equal(fly[1],refs.fly31)
    fly[1].GetPoint=function() return "BOTTOM",flyButton.frame end
    fly[1].scripts.OnShow(fly[1]); assert(flyButton.arrowOpen)
    fly[1].scripts.OnHide(fly[1]); assert(not flyButton.arrowOpen)
    assert(wrapped[view.rows[3].buttons[12].frame].pre==n.ActionFlyouts.click)
    for i=1,2 do
        local spell=fly[i+1]
        equal(spell:GetAttribute("type"),"spell")
        equal(spell:GetAttribute("spell"),i)
        assert(wrapped[spell].post and spell.popup==nil)
    end
    s.combat=true
    fire(listener,"SPELL_FLYOUT_UPDATE")
    assert(ui.Surface().pending)
    s.combat=false
    fire(listener,"PLAYER_REGEN_ENABLED")
    equal(s.bindings["SHIFT-F"],"NerdWowAction1Key1")
    equal(s.bindings["MULTIACTIONBAR2BUTTON12"],"NerdWowAction3Key12")
    equal(view.rows[2].buttons[1].slot,61); equal(view.rows[3].buttons[12].slot,60)
    local b=view.rows[1].buttons[1]
    local hasTarget,rangeReads=true,0
    local A=e.C_ActionBar
    A.HasAction=function(slot) return slot==1 or slot==2 end
    A.GetActionTexture=function() return 135812 end
    A.GetActionDisplayCount=function() return "8" end
    A.IsCurrentAction=noop; A.IsAutoRepeatAction=noop; A.IsEnabledAutoCastPetAction=noop
    A.IsUsableAction=function() return true,false end
    A.GetActionCooldownDuration=function() return {valid=true,value="recarga"} end
    A.GetActionChargeDuration=function() return {valid=true,value="carga"} end
    A.HasRangeRequirements=function() return true end
    A.IsActionInRange=function() rangeReads=rangeReads+1; return false end
    e.UnitExists=function() return hasTarget end
    e.GetActionInfo=function() return "spell",123 end
    e.C_SpellActivationOverlay={IsSpellOverlayed=function() return true end}
    local before=#s.tickers
    fire(listener,"PLAYER_TARGET_CHANGED")
    local reads=rangeReads
    fire(listener,"ACTIONBAR_UPDATE_COOLDOWN")
    equal(rangeReads,reads)
    equal(#s.tickers,before+1)
    equal(b.cd.duration,"recarga"); equal(b.charge.duration,"carga")
    equal(b.count:GetText(),"8"); assert(b.glow:IsShown())
    rangeReads=0; s.tick(); equal(rangeReads,2)
    hasTarget=false; fire(listener,"PLAYER_TARGET_CHANGED")
    assert(s.tickers[before+1].cancelled and not ui.Surface().ticking)
    equal(#faults,0)
    e.SpellFlyout={Hide=noop}
    equal(b.frame:secureClick(),1)
    assert(ui.SecureFields())
    -- Controle negativo: o valor é o mesmo, a gravação é que contamina.
    b.frame.popup=e.SpellFlyout
    assert(not pcall(b.frame.secureClick,b.frame))
    assert(not ui.SecureFields())
    b.frame.popup=nil
    assert(not pcall(b.charge.SetCooldownFromDurationObject,b.charge,nil,true))
    local second=view.rows[1].buttons[2]
    A.GetActionChargeDuration=function() return nil end
    A.GetActionCooldownDuration=function(slot) if slot==2 then return {valid=true,value="válida"} end end
    fire(listener,"ACTIONBAR_UPDATE_COOLDOWN")
    equal(b.cd.duration,nil); equal(b.charge.duration,nil); equal(#faults,0)
    A.GetActionChargeDuration=function(slot) if slot==1 then return {} end end
    fire(listener,"ACTIONBAR_UPDATE_COOLDOWN")
    equal(faults[1],"action_button_failed/chargeDuration"); equal(b.charge.duration,nil)
    equal(second.cd.duration,"válida")
    A.GetActionChargeDuration=noop
    A.GetActionCooldownDuration=function(slot) if slot==1 then error("API indisponível") end end
    fire(listener,"ACTIONBAR_UPDATE_COOLDOWN")
    equal(faults[2],"action_button_failed/cooldown"); equal(b.cd.duration,nil)
    A.GetActionCooldownDuration=noop
    local texture=A.GetActionTexture
    A.GetActionTexture=function(slot) if slot==1 then error("ícone inválido") end return 123456 end
    fire(listener,"ACTIONBAR_SLOT_CHANGED")
    equal(faults[3],"action_button_failed/paint"); equal(second.icon:GetTexture(),123456)
    A.GetActionTexture=texture
    local scans=0
    e.GetActionInfo=function() scans=scans+1; return "spell",123 end
    fire(listener,"ACTIONBAR_SLOT_CHANGED",1)
    assert(scans<40,"espaço comum refez menus")
    scans=0
    fire(listener,"UPDATE_BINDINGS")
    equal(scans,0)
    local picked,placed,shift
    e.Settings.GetValue=function() return true end
    e.IsModifiedClick=function() return shift end
    e.PickupAction=function(slot) picked=slot end
    e.IsAnyIconSelectorPopupFrameShown=noop
    e.SpellFlyout={Hide=noop}
    e.GetCursorInfo=function() return "macro" end
    e.PlaceAction=function(slot) placed=slot end
    b.frame.scripts.OnDragStart(b.frame); equal(picked,nil)
    shift=true; b.frame.scripts.OnDragStart(b.frame); equal(picked,1)
    b.frame.scripts.OnReceiveDrag(b.frame); equal(placed,1)
    local mode
    local env={tonumber=tonumber,self=driver.frame,GetActionBarPage=function() return 1 end}
    for key,page in pairs({Vehicle=16,Override=18,TempShapeshift=17,Bonus=11}) do
        env["Has"..key.."ActionBar"]=function() return mode==key end
        env["Get"..key.."BarIndex"]=function() return page end
    end
    local change=setfenv(assert(loadstring(driver.frame:GetAttribute("_onstate-page"))),env)
    for key,page in pairs({vehicleui=16,overridebar=18,shapeshift=17,["bonusbar:5"]=11,["bar:2"]=2}) do
        env.newstate=assert(driver.rule:match("%["..key.."%] (%w+)"))
        mode=({vehicleui="Vehicle",overridebar="Override",shapeshift="TempShapeshift",["bonusbar:5"]="Bonus"})[key]
        change()
        equal(view.rows[1].buttons[1].frame:CalculateAction(),1+(page-1)*12)
    end
    local priorPage=driver.frame:GetAttribute("actionpage")
    driver.frame:SetAttribute("actionpage",1)
    local empty=view.rows[1].buttons[12]
    local game=e.MainActionBar
    game.GetSettingValueBool=function() return false end
    fire(listener,"EDIT_MODE_LAYOUTS_UPDATED")
    assert(not empty.grid:IsShown())
    s.settings.Set("actionRow1Empty","show")
    assert(empty.grid:IsShown())
    s.settings.Set("actionRow1Empty","hide")
    assert(not empty.grid:IsShown() and b.icon:IsShown())
    fire(listener,"ACTIONBAR_SHOWGRID")
    s.r.advance(.01)
    assert(empty.grid:IsShown())
    ui.UseFixture({[1]={icon=135812,key="1"}},1)
    assert(not empty.grid:IsShown())
    ui.UseFixture(nil)
    assert(empty.grid:IsShown())
    e.GetCursorInfo=function() return "spell",nil,nil,123 end
    A.SpellMatchesActionSpellTypeRestriction=function(spell,slot) return spell==123 and slot==12 end
    empty.frame.scripts.OnReceiveDrag(empty.frame)
    equal(placed,12)
    fire(listener,"ACTIONBAR_HIDEGRID")
    s.r.advance(.01)
    assert(not empty.grid:IsShown())
    s.settings.Set("actionRow1Keys",false)
    equal(b.key:GetText(),"")
    equal(s.bindings["SHIFT-F"],"NerdWowAction1Key1")
    equal(b.frame:secureClick(),1)
    local beforeSize=b.frame:GetWidth()
    local distance=view.rows[1].buttons[2].frame.points[1][4]-b.frame.points[1][4]
    assert(math.abs(distance-beforeSize*1.08)<.0001)
    local beforePoint=b.frame.points[1]
    local notices=0
    n.Wow.Print=function() notices=notices+1 end
    s.combat=true
    s.settings.Set("actionRow1Scale",70)
    s.settings.Set("actionRow1Gap",0)
    equal(notices,1)
    equal(b.frame:GetWidth(),beforeSize)
    equal(b.frame.points[1],beforePoint)
    assert(ui.Surface().pending)
    s.combat=false
    fire(listener,"PLAYER_REGEN_ENABLED")
    assert(b.frame:GetWidth()<beforeSize and not ui.Surface().pending)
    local after=view.rows[1].buttons[2].frame.points[1][4]-b.frame.points[1][4]
    assert(math.abs(after-b.frame:GetWidth())<.0001)
    game.GetSettingValueBool=function() return true end
    s.settings.Apply({actionRow1Scale=100,actionRow1Gap=100,actionRow1Empty="game",actionRow1Keys=true})
    assert(empty.grid:IsShown())
    driver.frame:SetAttribute("actionpage",priorPage)
    for _,size in ipairs({85,100,130}) do
        s.settings.Set("textSize",size)
        local last=0
        for count=1,3 do
            s.settings.Set("actionRows",tostring(count))
            local box=s.box(view.root)
            assert(math.abs(box.top+box.height-990)<.1 and box.height>last and box.left>0)
            last=box.height
            local b=view.rows[count].buttons[1]
            local scale=n.FontAPI.Scale(size)
            assert(b.frame:GetWidth()>=scale.body*n.Typography.CLICK)
            equal(select(2,b.key:GetFont()),scale.number)
        end
    end
    s.settings.Apply({actionRows="3",actionRow3Fade="pin"})
    local page=ui.Surface().page
    assert(page)
    local function group()
        return {SetToFinalAlpha=noop,CreateAnimation=noop,Stop=noop,IsPlaying=function() return false end}
    end
    for _,row in ipairs(view.rows) do row.frame.CreateAnimationGroup=group end
    local surface=ui.Surface()
    for _,frame in ipairs({surface.art,surface.sign}) do frame.CreateAnimationGroup=group end
    equal(page.parent,surface.sign)
    -- O jogo ignora SetAlpha em textura com degradê: couro e pedra só esmaecem pelo quadro de arte.
    local shaded=0
    for _,region in ipairs(s.r.regions) do
        assert(region.parent~=view.root,"desenho do suporte fora do quadro de arte")
        if region.parent==surface.art and region.gradient then shaded=shaded+1 end
    end
    assert(shaded>0,"suporte sem degradê")
    n.UnitFrame={list={},Follow=noop}
    t.loadModule("Integration/CenterFade.lua",n,e)
    n.CenterFade.Initialize(s.settings)
    n.CenterFade.Preview("all")
    equal(surface.sign:GetAlpha(),1); equal(surface.art:GetAlpha(),.25)
    equal(view.rows[1].frame:GetAlpha(),.25)
    equal(view.rows[3].frame:GetAlpha(),1)
    n.CenterFade.Preview(nil)
    s.settings.Set("actionRow3Fade","follow")
    n.CenterFade.Preview("all")
    equal(surface.sign:GetAlpha(),.25)
    n.CenterFade.Preview(nil)
    s.combat=true
    s.settings.Set("actionRows","1"); fire(listener,"UPDATE_BINDINGS")
    assert(ui.Surface().pending and view.rows[3].frame:IsShown())
    s.combat=false; fire(listener,"PLAYER_REGEN_ENABLED")
    assert(not ui.Surface().pending and not view.rows[2].frame:IsShown())
    ui.UseFixture({[13]={icon=135812,key="A1",count="2",proc=true}},2)
    local b=view.rows[1].buttons[1]
    equal(b.key:GetText(),"A1"); assert(b.glow:IsShown())
    ui.UseFixture(nil)
    equal(b.key:GetText(),"1"); assert(not b.glow:IsShown())
    s.combat=true; s.settings.Set("actionBarsEnabled",false)
    assert(not native and ui.Surface().pending)
    s.combat=false; fire(listener,"PLAYER_REGEN_ENABLED")
    assert(native and not ui.Surface() and not next(s.bindings) and not next(listener.events))
    assert(not view.root:IsVisible() and ui.Off())
    s.settings.Set("actionBarsEnabled",true)
    assert(not native and ui.Surface() and s.bindings["1"])
end)

t.test("bloco central: retira somente as três barras dos distribuidores",function()
    local env=setmetatable({},{__index=_G})
    local n,combat,removed={},true,{}
    local function frame()
        local f={mouse=true,wheel=true,registered=true}
        function f:SetParent(p) assert(not combat); self.parent=p end
        function f:GetParent() return self.parent end
        function f:Hide() self.hidden=true end
        function f:GetChildren() return unpack(self.actionButtons or {}) end
        function f:SetShown(value) self.hidden=not value end
        function f:IsShown() return not self.hidden end
        function f:GetScript() return noop end
        function f:SetMouseClickEnabled(value) self.mouse=value end
        function f:IsMouseClickEnabled() return self.mouse end
        function f:SetMouseMotionEnabled(value) self.motion=value end
        function f:IsMouseMotionEnabled() return self.motion==true end
        function f:CalculateAction() return self.action end
        function f:EnableMouseWheel(value) self.wheel=value end
        function f:IsMouseEnabled() return self.mouse end
        function f:IsMouseWheelEnabled() return self.wheel end
        function f:UnregisterEvent() self.registered=false end
        function f:RegisterEvent() self.registered=true end
        function f:IsEventRegistered(name) return name=="PLAYER_ENTERING_WORLD" and self.registered end
        function f:GetName() return "Botão" end
        return f
    end
    env.CreateFrame=frame
    env.InCombatLockdown=function() return combat end
    env.C_ActionBar={RegisterActionUIButton=function(b) removed[b]=nil end,UnregisterActionUIButton=function(b) removed[b]=true end}
    local function distributor()
        return {frames={},RegisterFrame=function(self,b) self.frames[b]=b end,UnregisterFrame=function(self,b) self.frames[b]=nil end}
    end
    env.ActionBarActionEventsFrame=distributor()
    env.ActionBarButtonUpdateFrame=distributor()
    env.ActionBarButtonEventsFrame=distributor()
    for _,name in ipairs({"MainActionBar","MultiBarBottomLeft","MultiBarBottomRight","MultiBarRight","PetActionBar","StanceBar"}) do
        local b=frame()
        env[name]=frame(); env[name].actionButtons={b}
        table.insert(env.ActionBarButtonEventsFrame.frames,b)
        env.ActionBarActionEventsFrame.frames[b]=b
        env.ActionBarButtonUpdateFrame.frames[b]=b
    end
    env.MultiBarBottomLeft:Hide()
    env.MultiBarBottomRight.mouse=false
    env.hooksecurefunc=function(d,method,post)
        local register=d[method]
        d[method]=function(self,b) register(self,b); post(self,b) end
    end
    t.loadModule("Integration/NativeActions.lua",n,env)
    n.NativeActions.Disable()
    assert(env.MainActionBar.mouse and not next(removed))
    combat=false; n.NativeActions.Disable(); n.NativeActions.Disable()
    local issues={}
    n.NativeActions.Audit(noop,issues)
    equal(#issues,0)
    for _,bar in ipairs({env.MainActionBar,env.MultiBarBottomLeft,env.MultiBarBottomRight}) do
        assert(bar.parent.hidden and not bar.mouse and removed[bar.actionButtons[1]])
    end
    for _,bar in ipairs({env.MultiBarRight,env.PetActionBar,env.StanceBar}) do
        assert(bar.registered and bar.mouse and env.ActionBarButtonUpdateFrame.frames[bar.actionButtons[1]])
    end
    local fourth=env.MainActionBar.actionButtons[1]
    env.ActionBarActionEventsFrame:RegisterFrame(fourth)
    assert(not env.ActionBarActionEventsFrame.frames[fourth])
    assert(n.NativeActions.LastRegistration():find("Update"))
    combat=true
    env.ActionBarButtonUpdateFrame:RegisterFrame(fourth)
    assert(env.ActionBarButtonUpdateFrame.frames[fourth])
    combat=false
    n.NativeActions.Resume()
    assert(not env.ActionBarButtonUpdateFrame.frames[fourth])
    env.MainActionBar.actionButtons[1].registered=true
    n.NativeActions.Audit(noop,issues)
    equal(#issues,1)
    local empty=env.MainActionBar.actionButtons[1]
    empty.action=42
    env.C_ActionBar.HasAction=function(slot) return slot~=42 end
    empty.Update=function(self) env.ActionBarActionEventsFrame:UnregisterFrame(self) end
    n.NativeActions.Restore()
    assert(not env.ActionBarActionEventsFrame.frames[empty])
    assert(not n.NativeActions.Active() and not next(removed))
    assert(env.MainActionBar.mouse and not env.MultiBarBottomRight.mouse)
    assert(env.MainActionBar:IsShown() and not env.MultiBarBottomLeft:IsShown())
    equal(#env.ActionBarButtonEventsFrame.frames,6)
    assert(env.MainActionBar.registered and env.MainActionBar:GetParent()==nil)
end)
