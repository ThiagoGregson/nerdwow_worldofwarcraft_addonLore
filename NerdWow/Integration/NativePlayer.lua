local _,addon=...
local N,U={},addon.NativeUnit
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

local function keep(frame,name) return frame==PlayerFrame and needed[name]==true end
local function silence()
    if owned then U.Mute(owned.frames,events,keep) end
end
local function adopt(frame)
    owned.guests[frame]=owned.guests[frame] or {parent=frame:GetParent(),level=frame:GetFrameLevel()}
    U.Move(frame,host)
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
    local first=not owned
    local points=replacesCombo()
    if first then
        local plan={parent=PlayerFrame:GetParent(),shown=PlayerFrame:IsShown(),level=PlayerFrame:GetFrameLevel(),guests={},combo={},frames={}}
        local preserve={[PlayerBottomManagedFrameContainer]=true,[PlayerFrameAlternatePowerBarArea]=true}
        for _,name in ipairs(kept) do
            local frame=G(name)
            if frame and frame:GetParent()==PlayerFrame then preserve[frame]=true end
        end
        local cast=G("PlayerCastingBarFrame")
        if cast and cast:GetParent()==PlayerFrame then preserve[cast]=true end
        for _,name in ipairs(combo) do
            local bar=G(name)
            if bar then
                if points then plan.combo[bar]={parent=bar:GetParent()}; U.Snapshot(bar,plan.frames)
                else preserve[bar]=true end
            end
        end
        U.Snapshot(PlayerFrame,plan.frames,function(frame) return preserve[frame] end)
        -- Um cliente que esconde a inscrição não permite restaurar esse quadro com segurança.
        U.MutePlan(plan.frames,events,keep)
        owned=plan
        host:Show()
    end
    watch()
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
    for _,name in ipairs(points and {} or combo) do
        local bar=G(name)
        if bar and bar:GetParent()==PlayerFrame then adopt(bar) end
    end
    for bar in pairs(owned.combo) do if bar:GetParent()~=hidden then bar:SetParent(hidden) end end
    if PlayerFrame:GetParent()~=hidden then PlayerFrame:SetParent(hidden) end
    PlayerFrame:Hide()
    silence()
    U.Deafen(owned.frames)
    if first then RegisterStateDriver(host,"visibility","[petbattle] hide; show") end
    waiting=nil
end

local function verify(plan)
    if PlayerFrame:GetParent()~=plan.parent or PlayerFrame:IsShown()~=plan.shown then return false,"pai ou visibilidade" end
    local same,why=U.Verify(plan.frames)
    if not same then return false,why end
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
            if frame:GetParent()==host then U.Move(frame,state.parent); frame:SetFrameLevel(state.level) end
        end
        for bar,state in pairs(plan.combo) do bar:SetParent(state.parent) end
        U.Revive(plan.frames)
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
    U.Audit(owned.frames,events,keep,issues,"PlayerFrame")
end
