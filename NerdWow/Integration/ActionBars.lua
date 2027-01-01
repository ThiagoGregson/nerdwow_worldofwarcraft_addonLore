local _,addon=...
local UI,V,A={},addon.ActionView,rawget(_G,"C_ActionBar")
addon.ActionBarsUI=UI
local dock,listener,entered,queuedMenus
local root,settings,fixture,timer,ready,pending,queued
local samplePage,simulatedCombat,restoreLayer,warned
local rows,range,grid={}, {},0
local commands={"ACTIONBUTTON","MULTIACTIONBAR1BUTTON","MULTIACTIONBAR2BUTTON"}
local pageRule="[vehicleui] vehicle; [overridebar] override; [possessbar] possess; [shapeshift] temp; "
    .."[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; "
    .."[bonusbar:1] b1; [bonusbar:2] b2; [bonusbar:3] b3; [bonusbar:4] b4; [bonusbar:5] b5; [stealth] stealth; 1"
-- Executado no ambiente restrito, inclusive em combate. As teclas ACTIONPAGE
-- (inclusive combinações com modificadores) continuam sendo as do jogo.
local pageHandler=[[
    local page=tonumber(newstate) or GetActionBarPage()
    if HasVehicleActionBar() then page=GetVehicleBarIndex()
    elseif HasOverrideActionBar() then page=GetOverrideBarIndex()
    elseif HasTempShapeshiftActionBar() then page=GetTempShapeshiftBarIndex()
    elseif page==1 and HasBonusActionBar() then page=GetBonusBarIndex() end
    self:SetAttribute("actionpage",page>0 and page or 1)
]]
-- As barras de mascote e de posturas são isoladas: uma falha delas é registrada e as barras 1 a 3 continuam.
local function isolated(code,stage,fn,...)
    if not fn then return end
    local ok,fault=addon.DiagnosticAPI.Try(fn,...)
    if ok then return fault end
    if type(fault)=="table" and fault.message=="font_pending" then error("font_pending",0) end
    addon.DiagnosticAPI.Record("interface",code,fault,{stage=stage})
end
local function pet(name,...)
    local ui=addon.PetBarUI
    if ui then return isolated("pet_bar_failed",name,ui[name],...) end
end
local function stance(name,...)
    local ui=addon.StanceBarUI
    if ui then return isolated("stance_bar_failed",name,ui[name],...) end
end
local function natives(name)
    if addon.NativePet then isolated("pet_bar_failed","native_"..name,addon.NativePet[name]) end
    if addon.NativeStance then isolated("stance_bar_failed","native_"..name,addon.NativeStance[name]) end
end

local function short(key)
    if not key then return "" end
    return (key:gsub("SHIFT%-","S"):gsub("CTRL%-","C"):gsub("ALT%-","A"):gsub("NUMPAD","N")
        :gsub("MOUSEWHEELUP","R+"):gsub("MOUSEWHEELDOWN","R-"):gsub("BUTTON","M")
        :gsub("BACKSPACE","Bk"):gsub("SPACE","Esp"):gsub("PAGEUP","Pg+"):gsub("PAGEDOWN","Pg-"))
end
local function unchanged()
    for _,row in ipairs(rows) do
        for _,b in ipairs(row.buttons) do
            local first,second=GetBindingKey(b.command)
            if first~=b.first or second~=b.second then return false end
        end
    end
    return pet("Unchanged")~=false and stance("Unchanged")~=false
end
local function bind()

    ClearOverrideBindings(root)
    pet("Bind",root)
    stance("Bind")
    for _,row in ipairs(rows) do
        for _,b in ipairs(row.buttons) do
            local keys={GetBindingKey(b.command)}
            b.first,b.second=keys[1],keys[2]
            b.keyText=short(keys[1])
            for _,key in ipairs(keys) do
                SetOverrideBindingClick(root,false,key,b.frame:GetName(),"LeftButton")
            end
        end
    end
end

local function guarded(b,stage,fn,...)
    local ok,fault=pcall(fn,...)
    if ok then b[stage]=nil
    elseif not b[stage] then
        b[stage]=true
        addon.DiagnosticAPI.Record("interface","action_button_failed",addon.DiagnosticAPI.Capture(fault),
            {stage=stage,field=b.command.." / "..tostring(b.slot)})
    end
    return ok
end

-- Um único retorno, mesmo se a API devolver outros valores. O cliente
-- valida a identidade do objeto opaco. Não consultar seus segundos em Lua.
local function applyDuration(cd,read,slot)
    local duration=read(slot)
    if duration==nil then cd:Clear(); return end
    cd:SetCooldownFromDurationObject(duration,true)
end
local function duration(b,stage,cd,read)
    if not guarded(b,stage,applyDuration,cd,read,b.slot) then cd:Clear() end
end
local function tint(b,force)
    local far=b.range and A.IsActionInRange(b.slot,"target")==false or false
    if force or b.far~=far then
        V.Tint(b,far,b.mana,b.usable)
        b.far=far
    end
end
local function cooldown(b)
    duration(b,"cooldown",b.cd,A.GetActionCooldownDuration)
    duration(b,"chargeDuration",b.charge,A.GetActionChargeDuration)
end
local occupied={}
local function update(b,showGrid)
    local slot=b.frame:CalculateAction("LeftButton")
    if fixture and b.frame:GetParent()==rows[1].frame then slot=(samplePage-1)*12+b.frame:GetID() end
    b.slot=slot
    local kind,id
    if not fixture then kind,id=GetActionInfo(slot) end
    if fixture then
        local sample=fixture[slot] or {}
        V.Arrow(b,sample.flyout,sample.open)
        b.cd:Clear(); b.charge:Clear()
        V.Paint(b,sample.icon,sample.key or "",sample.count or "",sample.active,sample.proc,sample.auto,showGrid,sample.seconds)
        V.Tint(b,sample.far,sample.mana,true)
        return
    end
    V.Arrow(b,kind=="flyout",addon.ActionFlyouts.IsOpen(b))
    if not A.HasAction(slot) then
        b.cd:Clear(); b.charge:Clear()
        V.Paint(b,nil,b.keyText,"",false,false,false,showGrid)
        return
    end
    local proc=(kind=="spell" or kind=="macro") and id and C_SpellActivationOverlay.IsSpellOverlayed(id)
    -- Contagens e durações restritas vão diretamente aos widgets do cliente.
    V.Paint(b,A.GetActionTexture(slot) or 134400,b.keyText,A.GetActionDisplayCount(slot,999),A.IsCurrentAction(slot),
        proc,A.IsAutoRepeatAction(slot) or A.IsEnabledAutoCastPetAction(slot),showGrid)
    occupied[#occupied+1]=b
    cooldown(b)
    b.usable,b.mana=A.IsUsableAction(slot)
    b.range=UnitExists("target") and A.HasRangeRequirements(slot)
    if b.range then range[#range+1]=b end
    tint(b,true)
end
local function pollRange()
    for _,b in ipairs(range) do guarded(b,"rangeCheck",tint,b) end
end
local function refresh(onlyCooldown)
    if onlyCooldown then
        if not fixture and root and root:IsVisible() then
            for _,b in ipairs(occupied) do cooldown(b) end
        end
        return
    end
    wipe(range); wipe(occupied)
    if root and root:IsVisible() then
        dock.page:SetText(samplePage or rows[1].frame:GetAttribute("actionpage") or 1)
        for _,row in ipairs(rows) do
            if row.frame:IsShown() then
                local showGrid = fixture and row.fixtureGrid or not fixture and (grid>0 or row.always)
                for _,b in ipairs(row.buttons) do guarded(b,"paint",update,b,showGrid) end
            end
        end
    end
    if #range>0 and not timer then
        timer=addon.Performance.Timer("ActionBars.NewTicker",C_Timer.NewTicker,.2,pollRange)
    elseif #range==0 and timer then timer:Cancel(); timer=nil end
end
local function flush()
    local partial=queued=="cooldown"
    queued=nil
    if ready then refresh(partial) end
end
local function schedule(onlyCooldown)
    if not ready then return end
    if queued then
        if onlyCooldown~=true then queued="all" end
        return
    end
    queued=onlyCooldown==true and "cooldown" or "all"
    addon.Performance.Timer("ActionBars.After",C_Timer.After,0,flush)
end

local function pickup(b)
    if fixture or InCombatLockdown() or Settings.GetValue("lockActionBars") and not IsModifiedClick("PICKUPACTION") then return end
    PickupAction(b:CalculateAction(),IsAnyIconSelectorPopupFrameShown())
    SpellFlyout:Hide()
end
local function place(b)
    if fixture or InCombatLockdown() then return end
    local kind,_,_,spell=GetCursorInfo()
    local slot=b:CalculateAction()
    if kind and (kind~="spell" or A.SpellMatchesActionSpellTypeRestriction(spell,slot)) then PlaceAction(slot) end
end
local function leave()
    if addon.CenterFade then addon.CenterFade.Hover(false) end
    GameTooltip:Hide()
end
local function enter(b)
    if addon.CenterFade then addon.CenterFade.Hover(true) end
    if fixture then return end
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    local slot=b:CalculateAction()
    local kind,id=GetActionInfo(slot)
    if kind=="flyout" then
        GameTooltip:SetText(GetFlyoutInfo(id) or "Menu de magias")
        GameTooltip:AddLine("Clique para ver as opções.",1,1,1)
        GameTooltip:Show()
    else GameTooltip:SetAction(slot) end
end
local function button(row,n,i)
    local b=CreateFrame("CheckButton","NerdWowAction"..n.."Key"..i,row,"SecureActionButtonTemplate",i)
    local view={frame=b,command=commands[n]..i}
    b:SetAttribute("type","action")
    b:SetAttribute("typerelease","actionrelease")
    for _,attr in ipairs({"checkselfcast","checkfocuscast","checkmouseovercast","useparent-actionpage"}) do b:SetAttribute(attr,true) end
    b:RegisterForClicks("AnyDown","AnyUp")
    b:RegisterForDrag("LeftButton","RightButton")
    b:SetScript("OnDragStart",pickup)
    b:SetScript("OnReceiveDrag",place)
    b:HookScript("OnEnter",addon.Performance.Wrap("ActionBars.OnEnter",enter))
    b:HookScript("OnLeave",addon.Performance.Wrap("ActionBars.OnLeave",leave))
    addon.ActionFlyouts.Attach(root,view)
    V.Button(view)
    return view
end
local function build()
    root=CreateFrame("Frame","NerdWowActionBars",UIParent,"SecureHandlerStateTemplate")
    root:SetFrameStrata("LOW")
    root:Hide()
    dock={frame=root}
    V.Dock(dock)
    for n,page in ipairs({1,6,5}) do
        local row=CreateFrame("Frame",nil,root,"SecureHandlerStateTemplate")
        rows[n]={frame=row,buttons={}}
        row:SetAttribute("actionpage",page)
        V.Tray(rows[n])
        for i=1,12 do rows[n].buttons[i]=button(row,n,i) end
    end
    local first=rows[1].frame
    first:SetAttribute("_onstate-page",pageHandler)
    first:HookScript("OnAttributeChanged",addon.Performance.Wrap("ActionBars.OnAttributeChanged",function(_,name) if name=="actionpage" then schedule() end end))
    dock.exit=CreateFrame("Button","NerdWowLeaveVehicle",root,"SecureActionButtonTemplate")
    dock.exit:SetNormalTexture("Interface\\Vehicles\\UI-Vehicles-Button-Exit-Up")
    dock.exit:SetPushedTexture("Interface\\Vehicles\\UI-Vehicles-Button-Exit-Down")
    dock.exit:SetAttribute("type","macro")
    dock.exit:SetAttribute("macrotext","/leavevehicle")
    dock.exit:RegisterForClicks("AnyUp","AnyDown")
    root:SetScript("OnHide",schedule)
    root:SetScript("OnShow",schedule)
    pet("Build",root,settings,{short=short,guarded=guarded})
    stance("Build",root,settings,{short=short,guarded=guarded,layout=UI.Layout})
end

local adopting
local function layout()
    -- A leitura grava no perfil e avisa os assinantes: o desenho já está em andamento.
    adopting=true
    pet("AdoptEmpty")
    adopting=nil
    local bars={MainActionBar or MainMenuBar,MultiBarBottomLeft,MultiBarBottomRight}
    for n,row in ipairs(rows) do
        local key="actionRow"..n
        local empty=settings.Read(key.."Empty")
        row.always=empty=="show" or empty=="game" and bars[n]:GetSettingValueBool(Enum.EditModeActionBarSetting.AlwaysShowButtons)
        row.fixed=settings.Read(key.."Fade")=="pin"
        row.fixtureGrid=empty~="hide"
        local keys=settings.Read(key.."Keys")
        for _,b in ipairs(row.buttons) do b.showKeys=keys end
    end
    dock.pet=pet("View")
    dock.stance=stance("View")
    V.Layout(dock,rows,tonumber(settings.Read("actionRows")),settings,addon.StatusBarsUI.Dock(),
        addon.PlayerFrameUI and addon.PlayerFrameUI.Place,addon.TargetFrameUI and addon.TargetFrameUI.Place)
end
local events={"PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED","UPDATE_BINDINGS","EDIT_MODE_LAYOUTS_UPDATED",
    "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","ZONE_CHANGED_NEW_AREA","ACTIONBAR_SLOT_CHANGED","ACTIONBAR_UPDATE_STATE",
    "ACTIONBAR_UPDATE_USABLE","ACTIONBAR_UPDATE_COOLDOWN","ACTIONBAR_SHOWGRID","ACTIONBAR_HIDEGRID","SPELL_UPDATE_CHARGES",
    "ACTION_USABLE_CHANGED","PLAYER_TARGET_CHANGED","START_AUTOREPEAT_SPELL","STOP_AUTOREPEAT_SPELL","SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",
    "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE","SPELL_FLYOUT_UPDATE","SPELLS_CHANGED","CVAR_UPDATE","UPDATE_MACROS","BAG_UPDATE_DELAYED","SPELL_UPDATE_ICON","PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_ENTER_COMBAT","PLAYER_LEAVE_COMBAT","UPDATE_BONUS_ACTIONBAR","ACTIONBAR_PAGE_CHANGED"}
local function disable()
    ready,pending,grid=false,false,0
    fixture,samplePage=nil,nil
    listener:UnregisterAllEvents()
    if not entered then listener:RegisterEvent("PLAYER_ENTERING_WORLD") end
    addon.FontAPI.Watch(nil,"action_bars")
    if root then
        addon.ActionFlyouts.Close()
        ClearOverrideBindings(root)
        UnregisterStateDriver(rows[1].frame,"page")
        UnregisterStateDriver(dock.exit,"visibility")
        UnregisterStateDriver(root,"visibility")
        root:Hide()
        root:SetFrameStrata("LOW")
        wipe(range); wipe(occupied)
        if timer then timer:Cancel(); timer=nil end
        pet("Disable")
        stance("Disable")
        natives("Restore")
        addon.NativeActions.Restore()
    end
    if addon.UnitFrame then addon.UnitFrame.Follow() end
    if addon.CenterFade then addon.CenterFade.Refresh() end
end
local function apply()
    if not settings.Read("actionBarsEnabled") then disable(); return end
    if not ready then
        for _,name in ipairs(events) do listener:RegisterEvent(name) end
        if not entered then return end
        if not root then build() end
    end
    if restoreLayer then root:SetFrameStrata("LOW"); restoreLayer=nil end
    layout()
    if not ready then
        RegisterStateDriver(rows[1].frame,"page",pageRule)
        RegisterStateDriver(dock.exit,"visibility","[canexitvehicle] show; hide")
        RegisterStateDriver(root,"visibility","[petbattle] hide; show")
    end
    if not ready or pending then
        bind()
        addon.NativeActions.Disable()
        natives("Disable")
    end
    ready,pending=true,false
    pet("Apply")
    stance("Apply")
    refresh()
    if addon.UnitFrame then addon.UnitFrame.Follow() end
    if addon.CenterFade then addon.CenterFade.Refresh() end
end
function UI.Layout(notify)
    if not settings or not (notify or ready or pending) then return end
    if InCombatLockdown() or simulatedCombat then
        pending=true
        listener:RegisterEvent("PLAYER_REGEN_ENABLED")
        if notify and not simulatedCombat and not warned then warned=true; addon.Wow.Print("As barras de ação serão ajustadas ao sair do combate.") end
        return
    end
    warned=nil
    local ok,fault=addon.DiagnosticAPI.Try(apply)
    if not ok then
        if fault.message=="font_pending" then
            pending=true
            addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,"action_bars"); UI.Layout() end,"action_bars")
        else
            addon.DiagnosticAPI.Record("interface","action_bars_failed",fault,{stage="layout"})
            local restored,why=addon.DiagnosticAPI.Try(disable)
            if not restored then addon.DiagnosticAPI.Record("interface","action_restore_failed",why,{stage="rollback"}) end
            addon.Wow.Print("Falha ao ajustar as barras de ação. Use /nerdwow barras nativas e /reload.")
        end
    end
end
local function configure()
    pending=true
    UI.Layout()
end
local function event(_,name,key)
    if name=="CVAR_UPDATE" and key~="ActionButtonUseKeyDown" then return end
    if name=="PLAYER_ENTERING_WORLD" then entered=true end
    if name=="PLAYER_REGEN_ENABLED" and addon.NativeActions.Resume then addon.NativeActions.Resume() end
    if name=="PLAYER_ENTERING_WORLD" or name=="EDIT_MODE_LAYOUTS_UPDATED" or name=="PLAYER_REGEN_ENABLED" and pending then
        configure()
    elseif ready and (name=="ACTIONBAR_SLOT_CHANGED" or name=="SPELL_FLYOUT_UPDATE" or name=="SPELLS_CHANGED" or name=="CVAR_UPDATE") then
        if name=="ACTIONBAR_SLOT_CHANGED" and type(key)=="number" and key>0 and not addon.ActionFlyouts.NeedsRefresh(key) then
            if not fixture then schedule() end
            return
        end
        if InCombatLockdown() then pending=true; schedule(); return end
        if not queuedMenus then
            queuedMenus=true
            addon.Performance.Timer("ActionBars.After2",C_Timer.After,0,function()
                queuedMenus=nil
                if not ready then return end
                if InCombatLockdown() then pending=true; schedule(); return end
                local ok,fault=addon.DiagnosticAPI.Try(V.RefreshMenus,dock)
                if not ok then
                    if fault.message=="font_pending" then UI.Layout(); return end
                    addon.DiagnosticAPI.Record("interface","action_button_failed",fault,{stage="flyout"})
                end
                schedule()
            end)
        end
    elseif name=="UPDATE_BINDINGS" then
        if InCombatLockdown() then pending=true
        elseif ready and not unchanged() then bind(); refresh() end
    elseif name=="DISPLAY_SIZE_CHANGED" or name=="UI_SCALE_CHANGED" or name=="ZONE_CHANGED_NEW_AREA" then UI.Layout()
    else
        if name=="ACTIONBAR_SHOWGRID" then grid=grid+1
        elseif name=="ACTIONBAR_HIDEGRID" then grid=math.max(0,grid-1) end
        if ready and not fixture then schedule(name=="ACTIONBAR_UPDATE_COOLDOWN") end
    end
end
function UI.Initialize(handle)
    if not A or not A.GetActionCooldownDuration or not RegisterStateDriver then return end
    settings=handle
    listener=CreateFrame("Frame")
    listener:SetScript("OnEvent",addon.Performance.Wrap("ActionBars.OnEvent",event))
    listener:RegisterEvent("PLAYER_ENTERING_WORLD")
    handle.Subscribe(function(keys)
        if adopting then return end
        for _,key in ipairs(keys) do
            if key=="reduceMotion" and ready then pet("Refresh") end
            if (key=="petBar" or key=="stanceBar" or key:match("^petRow")) and settings.Read("actionBarsEnabled") then UI.Layout(true); return end
            if key=="actionBarsEnabled" or settings.Read("actionBarsEnabled") and (key:match("^actionRow") or key=="textSize" or key=="interfaceScale" or key=="theme" or key=="themeAuto" or key=="profile") then
                UI.Layout(true); return
            end
        end
    end)
end

-- Medidas do último desenho, para a janela do jogador pousar ao lado do bloco.
function UI.Block() return ready and dock.block or nil end
-- Aviso da linha Mascote quando a escala pede um botão menor que o piso.
function UI.RowFloor()
    local size=ready and dock.block and dock.block.stopped
    if not size then return nil end
    return "O botão parou em "..math.floor(size*UIParent:GetEffectiveScale()+.5).." px, "
        ..(settings.Read("petRowKeys") and "o menor tamanho em que a tecla cabe sem encolher. Desligue Teclas para diminuir mais."
            or "a menor área de clique.")
end
function UI.Surface() return ready and {root=root,art=dock.art,sign=dock.sign,page=dock.page,exit=dock.exit,rows=rows,pending=pending,ticking=timer~=nil,
    pet=addon.PetBarUI and addon.PetBarUI.Surface() or nil,stance=addon.StanceBarUI and addon.StanceBarUI.Surface() or nil} end
function UI.UseFixture(sample,page)
    if not ready then return end
    if InCombatLockdown() then
        if not sample then
            fixture,samplePage=nil,nil
            restoreLayer,pending=true,true
            refresh()
        end
        return
    end
    fixture,samplePage=sample,sample and (page or 1)
    root:SetFrameStrata(sample and "DIALOG" or "LOW")
    refresh()
end

-- A prova usa um botão sem atalho, sem disparar ações nem suspender o driver real.
local probe,probeKey
function UI.CheckPage()
    if InCombatLockdown() then return false end
    if not probe then
        probe=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
        probe:Hide()
        probe:SetAttribute("_onstate-page",pageHandler)
        probeKey=CreateFrame("Button",nil,probe,"SecureActionButtonTemplate",12)
        probeKey:SetAttribute("useparent-actionpage",true)
    end
    probe:SetAttribute("state-page","3")
    local last=probeKey:CalculateAction()
    probe:SetAttribute("state-page","2")
    return last==36 and probeKey:CalculateAction()==24
end
-- Não executar UseAction nem tocar no cursor. Verificar diretamente os
-- campos consultados pelo modelo seguro (SecureTemplates.lua, 120107).
function UI.SecureFields()
    if not ready then return false,"barras inativas" end
    local frames={root,dock.exit}
    addon.ActionFlyouts.Frames(frames)
    pet("Frames",frames)
    stance("Frames",frames)
    if probe then frames[#frames+1]=probe; frames[#frames+1]=probeKey end
    for _,row in ipairs(rows) do
        frames[#frames+1]=row.frame
        for _,b in ipairs(row.buttons) do frames[#frames+1]=b.frame end
    end
    for i,frame in ipairs(frames) do
        for _,field in ipairs({"popup","bar","buttonType","isExtra","CalculateAction","GetAttribute","GetParent","GetID"}) do
            if not issecurevariable(frame,field) then return false,(frame:GetName() or tostring(i)).."."..field end
        end
    end
    return true
end
function UI.Off()
    if ready or pending or timer or addon.NativeActions.Active() then return false end
    if root and root:IsVisible() then return false end
    if pet("Off")==false or stance("Off")==false then return false end
    for _,name in ipairs(events) do if listener:IsEventRegistered(name) then return false end end
    for _,row in ipairs(rows) do
        for _,b in ipairs(row.buttons) do
            for _,key in ipairs({GetBindingKey(b.command)}) do
                if GetBindingAction(key,true)=="CLICK "..b.frame:GetName()..":LeftButton" then return false end
            end
        end
    end
    return true
end
function UI.TestCombat(value) simulatedCombat=value end
