local _,addon=...
-- 120107: os botões também recebem eventos por distribuidores compartilhados.
local N={}
addon.NativeActions=N
local jail,roots,targets,buttons=nil,{},{},{}
local function stop(frame)
    if targets[frame] then return end
    targets[frame]=true
    frame:UnregisterAllEvents()
    frame:EnableMouse(false)
    frame:EnableMouseWheel(false)
    for _,child in ipairs({frame:GetChildren()}) do stop(child) end
end

function N.Disable()
    if InCombatLockdown() then return end
    if not jail then
        jail=CreateFrame("Frame",nil,UIParent)
        jail:Hide()
        roots={MainActionBar or MainMenuBar,MultiBarBottomLeft,MultiBarBottomRight}
    end
    targets={}
    for _,bar in ipairs(roots) do
        if bar:GetParent()~=jail then bar:SetParent(jail) end
        bar:Hide()
        stop(bar)
        for _,button in ipairs(bar.actionButtons) do
            buttons[button]=true
            if button.action then button:UnregisterActionBarButtonCheckFrames(button.action) end
            ActionBarActionEventsFrame:UnregisterFrame(button)
            ActionBarButtonUpdateFrame:UnregisterFrame(button)
            C_ActionBar.UnregisterActionUIButton(button)
        end
    end
    -- RegisterFrame faz tinsert mas o distribuidor lê com pairs e não oferece
    -- UnregisterFrame. Retirar só as entradas próprias, sem reindexar as demais.
    for index,button in pairs(ActionBarButtonEventsFrame.frames) do
        if buttons[button] then ActionBarButtonEventsFrame.frames[index]=nil end
    end
end

function N.Audit(visit,issues)
    if not jail then return end
    if #roots~=3 then issues[#issues+1]="Faltam barras de ação nativas" end
    for _,bar in ipairs(roots) do
        visit(bar,"hidden",true)
        if bar:GetParent()~=jail then issues[#issues+1]=bar:GetName().." saiu do pai oculto" end
    end
    for frame in pairs(targets) do
        if frame:IsMouseEnabled() or frame:IsMouseWheelEnabled() or frame:IsEventRegistered("ACTIONBAR_SLOT_CHANGED")
            or frame:IsEventRegistered("ACTIONBAR_PAGE_CHANGED") or frame:IsEventRegistered("ACTIONBAR_SHOWGRID") then
            issues[#issues+1]=(frame:GetName() or "filho").." ainda ativo"
        end
    end
    for _,dispatcher in ipairs({ActionBarButtonEventsFrame,ActionBarActionEventsFrame,ActionBarButtonUpdateFrame}) do
        for _,button in pairs(dispatcher.frames) do
            if buttons[button] then issues[#issues+1]=button:GetName().." ainda registrado" end
        end
    end
end
