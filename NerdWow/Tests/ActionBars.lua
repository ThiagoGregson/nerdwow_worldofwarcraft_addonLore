local t=...
local equal=t.equal
local function noop() end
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
        f.GetName=function() return name end
        f.SetNormalTexture=noop; f.SetPushedTexture=noop; f.SetHighlightTexture=noop
        f.SetPopupDirection=noop; f.SetPopup=noop; f.Arrow={SetShown=noop}
        f.RegisterForDrag=noop; f.RegisterForClicks=noop
        if kind=="Cooldown" then
            f.SetDrawEdge=noop; f.SetDrawSwipe=noop; f.SetHideCountdownNumbers=noop; f.Clear=noop
            function f:SetCooldownFromDurationObject(duration) self.duration=duration end
            local label=f:CreateFontString()
            f.GetCountdownFontString=function() return label end
        end
        function f:CalculateAction() return (parent:GetAttribute("actionpage")-1)*12+self:GetID() end
        return f
    end
    e.Enum={EditModeActionBarSetting={AlwaysShowButtons=1}}
    e.MainActionBar={GetSettingValueBool=function() return true end}
    e.MultiBarBottomLeft=e.MainActionBar; e.MultiBarBottomRight=e.MainActionBar
    e.RegisterStateDriver=function(frame,key,rule) if key=="page" then driver={frame=frame,rule=rule} end end
    e.C_ActionBar={GetActionCooldownDuration=noop,HasAction=function() return false end}
    e.wipe=function(a) for k in pairs(a) do a[k]=nil end end
    e.print=noop; e.GetActionInfo=noop
    e.GetBindingKey=function(command) if command=="ACTIONBUTTON1" then return "1","SHIFT-F" end return command end
    n.NativeActions={Disable=function() assert(not s.combat) end}
    n.StatusBarsUI={ReferenceCorners=function() return false end,Dock=function() return {top=990,left=0,right=1920,foot=4,seam=1} end}
    n.DiagnosticAPI.Try=function(fn,...) return true,fn(...) end
    for _,name in ipairs({"ActionView","ActionBars"}) do t.loadModule("Integration/"..name..".lua",n,e) end
    local ui=n.ActionBarsUI
    ui.Initialize(s.settings)
    local fire=listener.scripts.OnEvent
    fire(listener,"PLAYER_ENTERING_WORLD")
    local view=assert(ui.Surface())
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
    A.GetActionCooldownDuration=function() return "recarga" end
    A.GetActionChargeDuration=function() return "carga" end
    A.HasRangeRequirements=function() return true end
    A.IsActionInRange=function() rangeReads=rangeReads+1; return false end
    e.UnitExists=function() return hasTarget end
    e.GetActionInfo=function() return "spell",123 end
    e.C_SpellActivationOverlay={IsSpellOverlayed=function() return true end}
    local before=#s.tickers
    fire(listener,"PLAYER_TARGET_CHANGED")
    fire(listener,"ACTIONBAR_UPDATE_COOLDOWN")
    equal(#s.tickers,before+1)
    equal(b.cd.duration,"recarga"); equal(b.charge.duration,"carga")
    equal(b.count:GetText(),"8"); assert(b.glow:IsShown())
    rangeReads=0; s.tick(); equal(rangeReads,2)
    hasTarget=false; fire(listener,"PLAYER_TARGET_CHANGED")
    assert(s.tickers[before+1].cancelled and not ui.Surface().ticking)
    local picked,placed,shift
    e.Settings.GetValue=function() return true end
    e.IsModifiedClick=function() return shift end
    e.PickupAction=function(slot) picked=slot end
    e.IsAnyIconSelectorPopupFrameShown=noop
    e.SpellFlyout={Hide=noop}
    e.GetCursorInfo=function() return "macro" end
    e.PlaceAction=function(slot) placed=slot end
    b.scripts.OnDragStart(b); equal(picked,nil)
    shift=true; b.scripts.OnDragStart(b); equal(picked,1)
    b.scripts.OnReceiveDrag(b); equal(placed,1)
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
        equal(view.rows[1].buttons[1]:CalculateAction(),1+(page-1)*12)
    end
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
            assert(b:GetWidth()>=scale.body*n.Typography.CLICK)
            equal(select(2,b.key:GetFont()),scale.number)
        end
    end
    s.combat=true
    s.settings.Set("actionRows","1"); fire(listener,"UPDATE_BINDINGS")
    assert(ui.Surface().pending and view.rows[3]:IsShown())
    s.combat=false; fire(listener,"PLAYER_REGEN_ENABLED")
    assert(not ui.Surface().pending and not view.rows[2]:IsShown())
    ui.UseFixture({[13]={icon=135812,key="A1",count="2",proc=true}},2)
    local b=view.rows[1].buttons[1]
    equal(b.key:GetText(),"A1"); assert(b.glow:IsShown())
    ui.UseFixture(nil)
    equal(b.key:GetText(),"1"); assert(not b.glow:IsShown())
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
        function f:EnableMouse(value) self.mouse=value end
        function f:EnableMouseWheel(value) self.wheel=value end
        function f:IsMouseEnabled() return self.mouse end
        function f:IsMouseWheelEnabled() return self.wheel end
        function f:UnregisterAllEvents() self.registered=false end
        function f:IsEventRegistered() return self.registered end
        function f:GetName() return "Botão" end
        return f
    end
    env.CreateFrame=frame
    env.InCombatLockdown=function() return combat end
    env.C_ActionBar={UnregisterActionUIButton=function(b) removed[b]=true end}
    local function distributor()
        return {frames={},UnregisterFrame=function(self,b) self.frames[b]=nil end}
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
    env.MainActionBar.actionButtons[1].registered=true
    n.NativeActions.Audit(noop,issues)
    equal(#issues,1)
end)
