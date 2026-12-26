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
local function sealed(frame) return frame.GetObjectType~=nil and frame:GetObjectType()=="AuraContainer" end
local function parts()
    local content=TargetFrame.TargetFrameContent
    return {TargetFrame.TargetFrameContainer,content},content.TargetFrameContentContextual.NumericalThreat
end

function N.Disable()
    if InCombatLockdown() then return end
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    local list,threat=parts()
    if not owned then
        owned={frames={},homes={}}
        -- A ameaça em número, opcional no jogo, continua na casca. O cliente a atualiza.
        if threat then
            owned.homes[threat]={parent=threat:GetParent(),level=threat:GetFrameLevel()}
            U.Move(threat,TargetFrame)
        end
        U.Snapshot(TargetFrame,owned.frames,function(frame) return frame:GetParent()==TargetFrame end)
        for _,frame in ipairs(list) do
            owned.homes[frame]={parent=frame:GetParent(),level=frame:GetFrameLevel()}
            U.Snapshot(frame,owned.frames,sealed)
        end
    end
    for _,frame in ipairs(list) do if frame:GetParent()~=hidden then U.Move(frame,hidden) end end
    U.Mute(owned.frames,events,keep)
    U.Deafen(owned.frames)
end
function N.Restore()
    if not owned or InCombatLockdown() then return end
    local plan=owned
    owned=nil
    local ok,why=pcall(function()
        -- A ameaça volta por último, com os dois pais visíveis. OnShow e OnHide dela fazem o cliente comparar a contagem
        -- de efeitos, que é protegida e daria erro a partir daqui.
        local list,threat=parts()
        list[#list+1]=threat
        for _,frame in ipairs(list) do
            local home=plan.homes[frame]
            U.Move(frame,home.parent); frame:SetFrameLevel(home.level)
        end
        U.Revive(plan.frames)
        local valid,reason=U.Verify(plan.frames)
        for frame,home in pairs(plan.homes) do if frame:GetParent()~=home.parent then valid,reason=false,"pai" end end
        assert(valid,"Falha na restauração do quadro do alvo: "..tostring(reason))
    end)
    if not ok then owned=plan; error(why,0) end
end
-- Nada fica à espera: em combate o cliente cuida da casca e nenhuma peça troca de pai.
function N.Resume() end
function N.Active() return owned~=nil end
function N.Audit(visit,issues)
    if not owned then return end
    for _,frame in ipairs((parts())) do
        visit(frame,"hidden",true)
        if frame:GetParent()~=hidden then issues[#issues+1]="peça do TargetFrame saiu do pai oculto" end
    end
    U.Audit(owned.frames,events,keep,issues,"TargetFrame")
end
