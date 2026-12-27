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
local function castbar()
    local bar=G("PlayerCastingBarFrame")
    if not owned or not bar or bar:GetParent()~=PlayerFrame then return end
    if InCombatLockdown() then waiting=true else U.PlanMove(bar,host)() end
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
    if owned then return end
    assert(not U.Restricted(PlayerFrame) and type(PlayerFrame.Hide)=="function","PlayerFrame indisponível")
    local plan={frames={},roots={[PlayerFrame]=true}}
    local preserve,moves={},{}
    local function preservePiece(frame)
        if not frame or preserve[frame] then return end
        preserve[frame]=true
        moves[#moves+1]=U.PlanMove(frame,host)
    end
    preservePiece(assert(PlayerBottomManagedFrameContainer))
    preservePiece(assert(PlayerFrameAlternatePowerBarArea))
    for _,name in ipairs(kept) do
        local frame=G(name)
        if frame and frame:GetParent()==PlayerFrame then preservePiece(frame) end
    end
    local cast=G("PlayerCastingBarFrame")
    if cast and cast:GetParent()==PlayerFrame then preservePiece(cast) end
    local points=replacesCombo()
    for _,name in ipairs(combo) do
        local bar=G(name)
        if bar then
            if points then
                plan.roots[bar]=true
                U.Collect(bar,plan.frames,nil,"PlayerFrame/"..name)
                moves[#moves+1]=U.PlanMove(bar,hidden,true)
            elseif bar:GetParent()==PlayerFrame then preservePiece(bar) end
        end
    end
    U.Collect(PlayerFrame,plan.frames,function(frame) return preserve[frame] end,"filho do PlayerFrame")
    moves[#moves+1]=U.PlanMove(PlayerFrame,hidden,true)
    host:SetScale(PlayerFrame:GetScale())
    watch()
    host:Show()
    RegisterStateDriver(host,"visibility","[petbattle] hide; show")
    U.MoveAll(moves,function() owned=plan end)
    owned=plan
    PlayerFrame:Hide()
    silence()
    U.Deafen(plan.frames)
end

function N.Resume()
    if owned and not InCombatLockdown() then
        if waiting then waiting=nil; castbar() end
        silence()
    end
end
function N.Active() return owned~=nil end
function N.Host() return host end
function N.Audit(_,issues,unknown)
    if owned then U.Audit(owned,hidden,issues,unknown or {},"PlayerFrame") end
end
