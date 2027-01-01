local _,addon=...
-- Barra de posturas do jogo desligada por inteiro (ADR-017): pai oculto, sem eventos e sem mouse.
-- Show, Hide, SetShown, Update e Select de StanceBar gravam campos lidos por código seguro. Nenhum deles é chamado aqui.
-- ActionBarController continua chamando StanceBar:Update() pelo próprio código do jogo. É trabalho seguro e invisível:
-- cortá-lo exigiria gravar na barra ou no controlador.
local N,T={},addon.NativeTree
addon.NativeStance=N
-- Eventos de StanceBar, EditModeActionBar e StanceButton em 120107.
local events={"UPDATE_SHAPESHIFT_COOLDOWN","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","UPDATE_BINDINGS","GAME_PAD_ACTIVE_CHANGED"}
local hidden,host,owned

function N.Active() return owned~=nil end
function N.Disable()
    local bar=rawget(_G,"StanceBar")
    if InCombatLockdown() or not bar then return end
    if not hidden then
        hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide()
        -- Hospedeiro da devolução. O gerenciador seguro o mantém visível e o reabre sozinho depois de Restore ocultá-lo.
        host=CreateFrame("Frame",nil,UIParent,"SecureHandlerStateTemplate")
        host:SetAllPoints(UIParent)
        RegisterStateDriver(host,"visibility","show")
    end
    if not owned then owned={bar=bar,frames=T.Snapshot(bar,events)} end
    if bar:GetParent()~=hidden then bar:SetParent(hidden) end
    T.Silence(owned.frames)
end
-- OnShow de StanceBar chama Update(), que grava numForms e outros campos. Se a barra reaparecesse por um SetParent nosso,
-- esses campos sairiam contaminados. Ela volta dentro do hospedeiro oculto, e quem o mostra, em até 0,2 s, é o
-- gerenciador de estados do jogo. Até o próximo /reload, a barra continua nesse hospedeiro, do tamanho do UIParent.
function N.Restore()
    if not owned or InCombatLockdown() then return end
    local plan=owned
    host:Hide()
    plan.bar:SetParent(host)
    T.Wake(plan.frames)
    T.Verify(plan.frames,"barra de posturas")
    assert(plan.bar:GetParent()==host,"Falha na restauração da barra de posturas: pai")
    owned=nil
end
function N.Audit(visit,issues)
    if not owned then return end
    visit(owned.bar,"hidden",true)
    if owned.bar:GetParent()~=hidden then issues[#issues+1]="StanceBar saiu do pai oculto" end
    T.Audit(owned.frames,"StanceBar",issues)
end
