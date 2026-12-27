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
function N.Disable()
    if InCombatLockdown() or owned then return end
    local content=assert(TargetFrame.TargetFrameContent)
    local container=assert(TargetFrame.TargetFrameContainer)
    local threat=content.TargetFrameContentContextual.NumericalThreat
    local plan={frames={},roots={[container]=true,[content]=true},shell=TargetFrame}
    assert(not U.Restricted(TargetFrame),"TargetFrame restrito")
    U.Collect(TargetFrame,plan.frames,function(frame) return frame~=TargetFrame end)
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    local moves={}
    if threat then moves[1]=U.PlanMove(threat,TargetFrame) end
    for _,frame in ipairs({container,content}) do
        U.Collect(frame,plan.frames,function(child) return child==threat end,"filho do TargetFrame")
        moves[#moves+1]=U.PlanMove(frame,hidden)
    end
    owned=plan
    U.MoveAll(moves)
    U.Mute(plan.frames,events,keep,TargetFrame)
    U.Deafen(plan.frames,TargetFrame)
end
function N.Resume()
    if not owned or InCombatLockdown() then return end
    -- O cliente pode reativar o clique da casca após a instalação inicial.
    U.Deafen({[TargetFrame]=owned.frames[TargetFrame]},TargetFrame)
end
function N.Active() return owned~=nil end
function N.Audit(_,issues,unknown)
    if owned then U.Audit(owned,hidden,issues,unknown or {},"TargetFrame") end
end
