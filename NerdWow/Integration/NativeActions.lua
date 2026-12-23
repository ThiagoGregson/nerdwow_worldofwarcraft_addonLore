local _,addon=...
local N={}
addon.NativeActions=N

-- Eventos diretos de ActionBar, MainActionBar, VehicleLeaveButton e dos
-- componentes de ActionButton em 120107. O cliente não enumera inscrições.
-- Nunca apagar indiscriminadamente eventos que não sabemos reconstituir.
local events={"ACTIONBAR_SHOWGRID","ACTIONBAR_HIDEGRID","ACTIONBAR_PAGE_CHANGED","PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","NEUTRAL_FACTION_SELECT_RESULT","UPDATE_BONUS_ACTIONBAR",
    "UPDATE_MULTI_CAST_ACTIONBAR","UNIT_ENTERED_VEHICLE","UNIT_EXITED_VEHICLE","VEHICLE_UPDATE",
    "ASSISTED_COMBAT_ACTION_SPELL_CAST","ACTIONBAR_SLOT_CHANGED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}
local input={{"IsMouseClickEnabled","SetMouseClickEnabled"},{"IsMouseMotionEnabled","SetMouseMotionEnabled"},
    {"IsMouseWheelEnabled","EnableMouseWheel"}}
local hidden,owned
local function snapshot(frame,frames)
    if frames[frame] then return end
    local state={input={},events={}}
    frames[frame]=state
    for i,pair in ipairs(input) do state.input[i]=frame[pair[1]](frame) end
    if frame:GetScript("OnEvent") then
        for _,name in ipairs(events) do
            local registered={frame:IsEventRegistered(name)}
            if registered[1] then state.events[name]=registered end
        end
    end
    for _,child in ipairs({frame:GetChildren()}) do snapshot(child,frames) end
end

local function capture()
    local plan={bars={},frames={},buttons={},indices={}}
    local roots={MainActionBar or MainMenuBar,MultiBarBottomLeft,MultiBarBottomRight}
    for i=1,3 do
        local bar=assert(roots[i],"Barra nativa ausente")
        plan.bars[bar]={parent=bar:GetParent(),shown=bar:IsShown()}
        snapshot(bar,plan.frames)
        for _,button in ipairs(bar.actionButtons) do
            plan.buttons[button]={action=ActionBarActionEventsFrame.frames[button],update=ActionBarButtonUpdateFrame.frames[button]}
        end
    end
    for index,button in pairs(ActionBarButtonEventsFrame.frames) do
        if plan.buttons[button] then plan.indices[index]=button end
    end
    return plan
end

-- Nos três distribuidores do Retail 120107 a lista geral é um vetor,
-- enquanto ações e atualização usam o próprio botão como chave.
local watching,restoring,waiting,last
local function detach(dispatcher,button)
    if dispatcher==ActionBarButtonEventsFrame then
        for i,entry in pairs(dispatcher.frames) do
            if entry==button then dispatcher.frames[i]=nil end
        end
    else dispatcher:UnregisterFrame(button) end
end
local function observe(dispatcher,button)
    if restoring or not owned or not owned.buttons[button] then return end
    local source=dispatcher==ActionBarButtonEventsFrame and "ActionBarButtonEventsFrame / OnLoad"
        or dispatcher==ActionBarActionEventsFrame and "ActionBarActionEventsFrame / Update"
        or "ActionBarButtonUpdateFrame / CheckNeedsUpdate"
    local stack=debugstack and debugstack(2,12,0) or ""
    local caller=""
    for _,name in ipairs({"UpdateAction","OnShow","OnEvent","UpdateShownButtons","OnHide"}) do
        if stack:find(name,1,true) then caller=" / "..name; break end
    end
    last=(button:GetName() or "Botão").." / "..source..caller
    if InCombatLockdown() then
        last=last.." / combate"
        waiting=true
        return
    end
    detach(dispatcher,button)
end
function N.LastRegistration() return last end
function N.Resume()
    if not waiting or InCombatLockdown() then return end
    waiting=nil
    if owned then N.Disable() end
end
function N.Disable()
    if InCombatLockdown() then return end
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    if not watching and hooksecurefunc then
        for _,d in ipairs({ActionBarButtonEventsFrame,ActionBarActionEventsFrame,ActionBarButtonUpdateFrame}) do
            hooksecurefunc(d,"RegisterFrame",observe)
        end
        watching=true
    end
    owned=owned or capture()
    for bar in pairs(owned.bars) do
        if bar:GetParent()~=hidden then bar:SetParent(hidden) end
        bar:Hide()
    end
    for frame,state in pairs(owned.frames) do
        for name in pairs(state.events) do frame:UnregisterEvent(name) end
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then frame[pair[2]](frame,false) end
        end
    end
    for button in pairs(owned.buttons) do
        if button.action then button:UnregisterActionBarButtonCheckFrames(button.action) end
        ActionBarActionEventsFrame:UnregisterFrame(button)
        ActionBarButtonUpdateFrame:UnregisterFrame(button)
        C_ActionBar.UnregisterActionUIButton(button)
    end
    -- Este distribuidor só oferece RegisterFrame e percorre a lista com pairs.
    local slots=ActionBarButtonEventsFrame.frames
    for index,button in pairs(slots) do
        if owned.buttons[button] then slots[index]=nil end
    end
    if addon.NativeStatusBars then addon.NativeStatusBars.Reconcile() end
end

local function registered(button)
    for _,entry in pairs(ActionBarButtonEventsFrame.frames) do if entry==button then return true end end
    return false
end
local function verify(plan)
    for bar,state in pairs(plan.bars) do
        if bar:GetParent()~=state.parent or bar:IsShown()~=state.shown then return false,"pai ou visibilidade" end
    end
    for frame,state in pairs(plan.frames) do
        for name,args in pairs(state.events) do
            local actual={frame:IsEventRegistered(name)}
            for i,value in ipairs(args) do if actual[i]~=value then return false,name end end
        end
        for i,pair in ipairs(input) do
            if frame[pair[1]](frame)~=state.input[i] then return false,pair[1] end
        end
    end
    for _,b in pairs(plan.indices) do if not registered(b) then return false,"distribuidor" end end
    for b,state in pairs(plan.buttons) do
        if (not not state.expected)~=(ActionBarActionEventsFrame.frames[b]~=nil) then return false,"ações" end
        if state.update and not ActionBarButtonUpdateFrame.frames[b] then return false,"atualização" end
    end
    return true
end

local function restore()
    local plan=owned
    local slots=ActionBarButtonEventsFrame.frames
    for index,b in pairs(plan.indices) do
        if not registered(b) then
            if slots[index]==nil then slots[index]=b else ActionBarButtonEventsFrame:RegisterFrame(b) end
        end
    end
    for b,state in pairs(plan.buttons) do
        if state.action then ActionBarActionEventsFrame:RegisterFrame(b) end
        C_ActionBar.RegisterActionUIButton(b,b:CalculateAction(),b.cooldown)
    end
    for bar,state in pairs(plan.bars) do
        bar:SetParent(state.parent)
        bar:SetShown(state.shown)
    end
    for frame,state in pairs(plan.frames) do
        for name,args in pairs(state.events) do
            if #args>1 then frame:RegisterUnitEvent(name,unpack(args,2)) else frame:RegisterEvent(name) end
        end
        for i,pair in ipairs(input) do
            if frame[pair[1]](frame)~=state.input[i] then frame[pair[2]](frame,state.input[i]) end
        end
    end
    for b,state in pairs(plan.buttons) do
        if state.update then ActionBarButtonUpdateFrame:RegisterFrame(b) end
        if b.action~=b:CalculateAction() then b:UpdateAction(true)
        elseif b.Update then b:Update() end
        state.expected=state.action
        if C_ActionBar.HasAction then state.expected=C_ActionBar.HasAction(b:CalculateAction()) end
        if state.expected then ActionBarActionEventsFrame:RegisterFrame(b)
        else ActionBarActionEventsFrame:UnregisterFrame(b) end
    end
    if addon.NativeStatusBars then addon.NativeStatusBars.Reconcile() end
    local ok,why=verify(plan)
    assert(ok,"Falha na restauração das barras: "..tostring(why))
    owned=nil
end

function N.Restore()
    if not owned or InCombatLockdown() then return end
    restoring=true
    local ok,why=pcall(restore)
    restoring,waiting=nil,nil
    if not ok then error(why,0) end
end

function N.Active() return owned~=nil end
function N.Audit(visit,issues)
    if not owned then return end
    for bar in pairs(owned.bars) do
        visit(bar,"hidden",true)
        if bar:GetParent()~=hidden then issues[#issues+1]=bar:GetName().." saiu do pai oculto" end
    end
    for frame,state in pairs(owned.frames) do
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then issues[#issues+1]=(frame:GetName() or "filho").." mouse ativo" end
        end
        for name in pairs(state.events) do
            if frame:IsEventRegistered(name) then issues[#issues+1]=name end
        end
    end
    for _,dispatcher in ipairs({ActionBarButtonEventsFrame,ActionBarActionEventsFrame,ActionBarButtonUpdateFrame}) do
        for _,button in pairs(dispatcher.frames) do
            if owned.buttons[button] then issues[#issues+1]=button:GetName().." ainda registrado em "..(dispatcher.GetName and dispatcher:GetName() or "distribuidor") end
        end
    end
end
