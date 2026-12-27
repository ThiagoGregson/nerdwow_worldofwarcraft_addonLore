local _,addon=...
local N,U={},addon.NativeUnit
addon.NativeTarget=N

-- Quadro do alvo do cliente 120107 (Blizzard_UnitFrame/Mainline/TargetFrame.lua). A barra de conjuração, o alvo do alvo
-- e a barra especial de chefe ainda não têm equivalente e leem métodos e campos do quadro pai. Trocar o pai deles, ou
-- escrever esses campos aqui, contaminaria o cálculo da conjuração, que usa valores protegidos.
-- Por isso TargetFrame continua como casca vazia, sem mouse e só com os eventos que servem a essas peças. Retrato,
-- nome, barras e efeitos vão para um pai oculto. O próprio cliente mostra e esconde a casca, inclusive em combate.
-- O cliente não enumera inscrições: a lista é explícita e precisa ser revista a cada versão.
local events={"PLAYER_ENTERING_WORLD","PLAYER_TARGET_CHANGED","UNIT_TARGET","GROUP_ROSTER_UPDATE","UNIT_HEALTH","UNIT_LEVEL",
    "UNIT_FACTION","UNIT_CLASSIFICATION_CHANGED","PLAYER_FLAGS_CHANGED","RAID_TARGET_UPDATE","UNIT_NAME_UPDATE",
    "UNIT_DISPLAYPOWER","UNIT_PORTRAIT_UPDATE","PORTRAITS_UPDATED","UNIT_HEAL_ABSORB_AMOUNT_CHANGED","UNIT_MAXHEALTH",
    "UNIT_HEAL_PREDICTION","UNIT_ABSORB_AMOUNT_CHANGED","UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_SUCCEEDED","UNIT_MAX_HEALTH_MODIFIERS_CHANGED","UNIT_THREAT_SITUATION_UPDATE","UNIT_POWER_UPDATE",
    "UNIT_POWER_FREQUENT","UNIT_MAXPOWER","VARIABLES_LOADED","CVAR_UPDATE","PLAYER_GAINS_VEHICLE_DATA","PLAYER_LOSES_VEHICLE_DATA",
    "PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST"}
-- Só na casca: mostrar e esconder, sons de seleção, conjuração e alvo do alvo.
local needed={PLAYER_ENTERING_WORLD=true,PLAYER_TARGET_CHANGED=true,UNIT_TARGET=true,GROUP_ROSTER_UPDATE=true}
local hidden,owned
local function keep(frame,name) return frame==TargetFrame and needed[name]==true end
-- O contêiner de efeitos do cliente para sozinho ao ficar invisível, e os botões dele têm acesso restrito.
local function keepNone() return false end
local extra={"UNIT_SPELLCAST_DELAYED","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_FAILED_QUIET",
    "UNIT_SPELLCAST_INTERRUPTIBLE","UNIT_SPELLCAST_NOT_INTERRUPTIBLE","UNIT_SPELLCAST_CHANNEL_START",
    "UNIT_SPELLCAST_CHANNEL_UPDATE","UNIT_SPELLCAST_CHANNEL_STOP","UNIT_SPELLCAST_EMPOWER_START",
    "UNIT_SPELLCAST_EMPOWER_UPDATE","UNIT_SPELLCAST_EMPOWER_STOP","UNIT_TARGETABLE_CHANGED",
    "PLAYER_FOCUS_CHANGED","INSTANCE_ENCOUNTER_ENGAGE_UNIT","PLAYER_DIFFICULTY_CHANGED"}
local allEvents={}
for _,list in ipairs({events,extra}) do for _,event in ipairs(list) do allEvents[#allEvents+1]=event end end
function N.Disable(full)
    if InCombatLockdown() or owned then return end
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    if full then
        local plan={frames={},roots={[TargetFrame]=true},full=true}
        U.Collect(TargetFrame,plan.frames,nil,"filho do TargetFrame")
        local move=U.PlanMove(TargetFrame,hidden,true)
        U.MoveAll({move})
        owned=plan
        U.Mute(plan.frames,allEvents,keepNone,nil,true)
        U.Deafen(plan.frames)
        return
    end
    local content=assert(TargetFrame.TargetFrameContent)
    local container=assert(TargetFrame.TargetFrameContainer)
    local threat=content.TargetFrameContentContextual.NumericalThreat
    local plan={frames={},roots={[container]=true,[content]=true},shell=TargetFrame}
    assert(not U.Restricted(TargetFrame),"TargetFrame restrito")
    U.Collect(TargetFrame,plan.frames,function(frame) return frame~=TargetFrame end)
    local moves={}
    if threat then moves[1]=U.PlanMove(threat,TargetFrame) end
    for _,frame in ipairs({container,content}) do
        local label=frame==container and "TargetFrameContainer" or "TargetFrameContent"
        U.Collect(frame,plan.frames,function(child) return child==threat end,label)
        moves[#moves+1]=U.PlanMove(frame,hidden)
    end
    U.MoveAll(moves,function() owned=plan end)
    owned=plan
    U.Mute(plan.frames,events,keep,TargetFrame)
    U.Deafen(plan.frames,TargetFrame)
end
function N.Resume()
    if not owned or InCombatLockdown() then return end
    -- O cliente pode reativar o clique da casca após a instalação inicial.
    if owned.full then
        U.Mute(owned.frames,allEvents,keepNone,nil,true)
        U.Deafen(owned.frames)
    else U.Deafen({[TargetFrame]=owned.frames[TargetFrame]},TargetFrame) end
end
function N.Full() return owned~=nil and owned.full==true end
function N.Active() return owned~=nil end
function N.Audit(_,issues,unknown)
    if owned then U.Audit(owned,hidden,issues,unknown or {},"TargetFrame") end
end
