local _,addon=...
local N={}
addon.NativePlayer=N

-- Quadro do jogador do cliente 120107 (Blizzard_UnitFrame/Mainline/PlayerFrame.lua). Ele também abriga peças que o
-- NerdWow ainda não substitui: mascote, totens, runas, recursos de classe, segunda barra de recurso e conjuração presa.
-- Elas passam para um hospedeiro próprio, no mesmo lugar, e o quadro sai de uso.
-- O cliente não enumera inscrições: a lista é explícita e precisa ser revista a cada versão.
local events={"PLAYER_LEVEL_CHANGED","UNIT_FACTION","PLAYER_ENTERING_WORLD","PLAYER_ENTER_COMBAT","PLAYER_LEAVE_COMBAT",
    "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_UPDATE_RESTING","PARTY_LEADER_CHANGED","GROUP_ROSTER_UPDATE",
    "READY_CHECK","READY_CHECK_CONFIRM","READY_CHECK_FINISHED","UNIT_ENTERED_VEHICLE","UNIT_EXITING_VEHICLE",
    "UNIT_EXITED_VEHICLE","PVP_TIMER_UPDATE","PLAYER_ROLES_ASSIGNED","HONOR_LEVEL_UPDATE","PLAYER_PVP_FLAG_CHANGED",
    "UNIT_COMBAT","UNIT_MAXPOWER","PLAYTIME_CHANGED","UNIT_NAME_UPDATE","UNIT_DISPLAYPOWER","UNIT_PORTRAIT_UPDATE",
    "PORTRAITS_UPDATED","UNIT_HEAL_ABSORB_AMOUNT_CHANGED","UNIT_MAXHEALTH","UNIT_HEAL_PREDICTION","UNIT_ABSORB_AMOUNT_CHANGED",
    "UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_SUCCEEDED","UNIT_MAX_HEALTH_MODIFIERS_CHANGED",
    "UNIT_THREAT_SITUATION_UPDATE","UNIT_HEALTH","UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_POWER_POINT_CHARGE",
    "VARIABLES_LOADED","PLAYER_GAINS_VEHICLE_DATA","PLAYER_LOSES_VEHICLE_DATA","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST",
    "CVAR_UPDATE","PLAYER_TALENT_UPDATE","PLAYER_LEVEL_UP"}
-- Só na raiz: por estes eventos o cliente troca a unidade do mascote no veículo e refaz runas, recursos e auras.
local needed={PLAYER_ENTERING_WORLD=true,UNIT_ENTERED_VEHICLE=true,UNIT_EXITING_VEHICLE=true,UNIT_EXITED_VEHICLE=true}
local input={{"IsMouseClickEnabled","SetMouseClickEnabled"},{"IsMouseMotionEnabled","SetMouseMotionEnabled"},
    {"IsMouseWheelEnabled","EnableMouseWheel"}}
-- Os pontos de combo de Ladino e Druida têm equivalente na janela nova. As demais peças são preservadas, inclusive
-- estas duas barras nas outras classes: o cliente as usa em veículos com pontos.
local combo={"RogueComboPointBarFrame","DruidComboPointBarFrame"}
local kept={"PetFrame","TotemFrame","RuneFrame","PaladinPowerBarFrame","WarlockPowerFrame","MageArcaneChargesFrame",
    "MonkHarmonyBarFrame","EssencePlayerFrame"}
local hidden,host,owned,watching,waiting
local function G(name) return rawget(_G,name) end
local function replacesCombo()
    local token=select(2,UnitClass("player"))
    return token=="ROGUE" or token=="DRUID"
end

-- As âncoras apontam para o objeto, não para o pai: reaplicá-las mantém a peça onde o jogo a colocou.
local function move(frame,parent)
    local points={}
    for i=1,frame:GetNumPoints() do points[i]={frame:GetPoint(i)} end
    frame:SetParent(parent)
    if #points>0 then
        frame:ClearAllPoints()
        for _,point in ipairs(points) do frame:SetPoint(unpack(point)) end
    end
end
local function snapshot(frame,frames)
    if frames[frame] then return end
    local state={input={},events={}}
    frames[frame]=state
    for i,pair in ipairs(input) do state.input[i]=frame[pair[1]](frame) end
    for _,child in ipairs({frame:GetChildren()}) do snapshot(child,frames) end
end
local function mute(frame,state)
    if not frame:GetScript("OnEvent") then return end
    for _,name in ipairs(events) do
        if not (frame==PlayerFrame and needed[name]) then
            local registered={frame:IsEventRegistered(name)}
            if registered[1] then state.events[name]=registered; frame:UnregisterEvent(name) end
        end
    end
end
local function silence()
    if owned then for frame,state in pairs(owned.frames) do mute(frame,state) end end
end
local function adopt(frame)
    owned.guests[frame]=owned.guests[frame] or {parent=frame:GetParent(),level=frame:GetFrameLevel()}
    move(frame,host)
end
local function castbar()
    local bar=G("PlayerCastingBarFrame")
    if not owned or not bar or bar:GetParent()~=PlayerFrame then return end
    if InCombatLockdown() then waiting=true else adopt(bar) end
end
local function watch()
    if watching or not hooksecurefunc then return end
    watching=true
    local wrap=addon.Performance.Wrap
    hooksecurefunc("PlayerFrame_UpdateArt",wrap("NativePlayer.hook.UpdateArt",silence))
    if G("PlayerFrame_AttachCastBar") then hooksecurefunc("PlayerFrame_AttachCastBar",wrap("NativePlayer.hook.AttachCastBar",castbar)) end
    for _,name in ipairs(combo) do
        local bar=G(name)
        if bar and bar.Setup then hooksecurefunc(bar,"Setup",wrap("NativePlayer.hook."..name,silence)) end
    end
end

function N.Disable()
    if InCombatLockdown() then return end
    if not hidden then
        hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide()
        host=CreateFrame("Frame","NerdWowPlayerHost",UIParent,"SecureHandlerStateTemplate")
        host:SetAllPoints(UIParent)
        host:SetFrameStrata("LOW")
    end
    watch()
    local first=not owned
    if first then
        owned={parent=PlayerFrame:GetParent(),shown=PlayerFrame:IsShown(),level=PlayerFrame:GetFrameLevel(),guests={},combo={},frames={}}
        host:Show()
    end
    host:SetScale(PlayerFrame:GetScale())
    -- As peças preservadas saem com os dois pais visíveis: assim o cliente não dispara OnHide nem OnShow nelas.
    for _,frame in ipairs({PlayerBottomManagedFrameContainer,PlayerFrameAlternatePowerBarArea}) do
        if frame:GetParent()~=host then adopt(frame) end
    end
    for _,name in ipairs(kept) do
        local frame=G(name)
        if frame and frame:GetParent()==PlayerFrame then adopt(frame) end
    end
    castbar()
    local points=replacesCombo()
    for _,name in ipairs(points and {} or combo) do
        local bar=G(name)
        if bar and bar:GetParent()==PlayerFrame then adopt(bar) end
    end
    if first then
        snapshot(PlayerFrame,owned.frames)
        for _,name in ipairs(points and combo or {}) do
            local bar=G(name)
            if bar then owned.combo[bar]={parent=bar:GetParent()}; snapshot(bar,owned.frames) end
        end
    end
    for bar in pairs(owned.combo) do if bar:GetParent()~=hidden then bar:SetParent(hidden) end end
    if PlayerFrame:GetParent()~=hidden then PlayerFrame:SetParent(hidden) end
    PlayerFrame:Hide()
    silence()
    for frame in pairs(owned.frames) do
        for _,pair in ipairs(input) do if frame[pair[1]](frame) then frame[pair[2]](frame,false) end end
    end
    if first then RegisterStateDriver(host,"visibility","[petbattle] hide; show") end
    waiting=nil
end

local function verify(plan)
    if PlayerFrame:GetParent()~=plan.parent or PlayerFrame:IsShown()~=plan.shown then return false,"pai ou visibilidade" end
    for frame,state in pairs(plan.frames) do
        for name,args in pairs(state.events) do
            local actual={frame:IsEventRegistered(name)}
            for i,value in ipairs(args) do if actual[i]~=value then return false,name end end
        end
        for i,pair in ipairs(input) do if frame[pair[1]](frame)~=state.input[i] then return false,pair[1] end end
    end
    for frame in pairs(plan.guests) do if frame:GetParent()==host then return false,"peça preservada" end end
    for bar in pairs(plan.combo) do if bar:GetParent()==hidden then return false,"pontos de combo" end end
    return true
end
function N.Restore()
    if not owned or InCombatLockdown() then return end
    local plan=owned
    owned,waiting=nil,nil
    local ok,why=pcall(function()
        UnregisterStateDriver(host,"visibility")
        host:Show()
        PlayerFrame:SetParent(plan.parent)
        PlayerFrame:SetFrameLevel(plan.level)
        PlayerFrame:SetShown(plan.shown)
        for frame,state in pairs(plan.guests) do
            if frame:GetParent()==host then move(frame,state.parent); frame:SetFrameLevel(state.level) end
        end
        for bar,state in pairs(plan.combo) do bar:SetParent(state.parent) end
        for frame,state in pairs(plan.frames) do
            for name,args in pairs(state.events) do
                if #args>1 then frame:RegisterUnitEvent(name,unpack(args,2)) else frame:RegisterEvent(name) end
            end
            for i,pair in ipairs(input) do
                if frame[pair[1]](frame)~=state.input[i] then frame[pair[2]](frame,state.input[i]) end
            end
        end
        -- Vida e recurso o cliente relê sozinho. Nível e retrato podem ter mudado enquanto os eventos estavam desligados.
        -- As funções PlayerFrame_* não são chamadas daqui: executá-las contaminaria o caminho seguro.
        local unit=UnitHasVehiclePlayerFrameUI("player") and "vehicle" or "player"
        if PlayerLevelText then PlayerLevelText:SetText(UnitEffectiveLevel(unit)) end
        local container=PlayerFrame.PlayerFrameContainer
        if container and container.PlayerPortrait then SetPortraitTexture(container.PlayerPortrait,unit) end
        local valid,reason=verify(plan)
        assert(valid,"Falha na restauração do quadro do jogador: "..tostring(reason))
    end)
    if not ok then owned=plan; error(why,0) end
end
function N.Resume() if waiting and not InCombatLockdown() then N.Disable() end end
function N.Active() return owned~=nil end
function N.Host() return host end
function N.Audit(visit,issues)
    if not owned then return end
    visit(PlayerFrame,"hidden",true)
    if PlayerFrame:GetParent()~=hidden then issues[#issues+1]="PlayerFrame saiu do pai oculto" end
    for bar in pairs(owned.combo) do
        visit(bar,"hidden",true)
        if bar:GetParent()~=hidden then issues[#issues+1]=bar:GetName().." saiu do pai oculto" end
    end
    for frame in pairs(owned.frames) do
        for _,pair in ipairs(input) do
            if frame[pair[1]](frame) then issues[#issues+1]=(frame:GetName() or "filho do PlayerFrame").." mouse ativo" end
        end
        for _,name in ipairs(events) do
            if not (frame==PlayerFrame and needed[name]) and frame:IsEventRegistered(name) then
                issues[#issues+1]=(frame:GetName() or "filho do PlayerFrame").." "..name
            end
        end
    end
end
