local _,addon=...
-- Barra de mascote do jogo desligada por inteiro (ADR-017): pai oculto, sem eventos e sem mouse.
-- Hide, Show e SetShown de PetActionBar gravam isShownExternal, lido depois por código seguro.
-- Aqui só entram métodos de quadro. Nenhum campo nativo é escrito.
local N={}
addon.NativePet=N

-- Eventos de PetActionBar, EditModeActionBar e PetActionButton em 120107. O cliente não enumera inscrições.
local events={"PLAYER_CONTROL_LOST","PLAYER_CONTROL_GAINED","PLAYER_FARSIGHT_FOCUS_CHANGED","UNIT_PET","UNIT_FLAGS",
    "PET_BAR_UPDATE","PET_BAR_UPDATE_COOLDOWN","PET_BAR_UPDATE_USABLE","PET_UI_UPDATE","PLAYER_TARGET_CHANGED",
    "UPDATE_VEHICLE_ACTIONBAR","PLAYER_MOUNT_DISPLAY_CHANGED","UNIT_AURA","PET_BAR_SHOWGRID","PET_BAR_HIDEGRID",
    "PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","UPDATE_BINDINGS","GAME_PAD_ACTIVE_CHANGED"}
local input={{"IsMouseClickEnabled","SetMouseClickEnabled"},{"IsMouseMotionEnabled","SetMouseMotionEnabled"},
    {"IsMouseWheelEnabled","EnableMouseWheel"}}
local hidden,owned

local function plain(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end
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
function N.Active() return owned~=nil end
function N.Disable()
    local bar=rawget(_G,"PetActionBar")
    if InCombatLockdown() or not bar then return end
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    if not owned then
        owned={bar=bar,parent=bar:GetParent(),frames={}}
        snapshot(bar,owned.frames)
    end
    if bar:GetParent()~=hidden then bar:SetParent(hidden) end
    for frame,state in pairs(owned.frames) do
        for name in pairs(state.events) do frame:UnregisterEvent(name) end
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then frame[pair[2]](frame,false) end
        end
    end
end
-- O jogo só redesenha os espaços no próximo evento. Até lá, ícone e tecla vêm dos mesmos widgets, sem gravar campos.
local function repaint(bar)
    for i,button in ipairs(bar.actionButtons or {}) do
        local _,texture,token=GetPetActionInfo(i)
        texture,token=plain(texture),plain(token)
        if token and texture then texture=rawget(_G,texture) end
        if button.icon then
            button.icon:SetTexture(texture)
            button.icon:SetShown(texture~=nil)
        end
        if button.SetHotkeys then button:SetHotkeys() end
    end
end
function N.Restore()
    if not owned or InCombatLockdown() then return end
    local plan=owned
    local bar=plan.bar
    bar:SetParent(plan.parent)
    for frame,state in pairs(plan.frames) do
        for name,args in pairs(state.events) do
            if #args>1 then frame:RegisterUnitEvent(name,unpack(args,2)) else frame:RegisterEvent(name) end
        end
        for i,pair in ipairs(input) do
            if frame[pair[1]](frame)~=state.input[i] then frame[pair[2]](frame,state.input[i]) end
        end
    end
    -- O mascote pode ter surgido ou sumido com a barra desligada. SetShownBase não passa pelo Modo de Edição.
    local shown=plain(PetHasActionBar())==true and plain(UnitIsVisible("pet"))==true
    ;(bar.SetShownBase or bar.SetShown)(bar,shown)
    repaint(bar)
    for frame,state in pairs(plan.frames) do
        for name in pairs(state.events) do
            assert(frame:IsEventRegistered(name),"Falha na restauração da barra de mascote: "..name)
        end
    end
    assert(bar:GetParent()==plan.parent,"Falha na restauração da barra de mascote: pai")
    owned=nil
end
function N.Audit(visit,issues)
    if not owned then return end
    visit(owned.bar,"hidden",true)
    if owned.bar:GetParent()~=hidden then issues[#issues+1]="PetActionBar saiu do pai oculto" end
    for frame,state in pairs(owned.frames) do
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then issues[#issues+1]=(frame:GetName() or "filho de PetActionBar").." mouse ativo" end
        end
        for name in pairs(state.events) do
            if frame:IsEventRegistered(name) then issues[#issues+1]="PetActionBar "..name end
        end
    end
end
