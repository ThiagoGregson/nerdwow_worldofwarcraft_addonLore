local _,addon=...
-- Barra de mascote do jogo desligada por inteiro (ADR-017): pai oculto, sem eventos e sem mouse.
-- Hide, Show e SetShown de PetActionBar gravam isShownExternal, lido depois por código seguro.
-- Aqui só entram métodos de quadro. Nenhum campo nativo é escrito.
local N,T={},addon.NativeTree
addon.NativePet=N

-- Eventos de PetActionBar, EditModeActionBar e PetActionButton em 120107. O cliente não enumera inscrições.
local events={"PLAYER_CONTROL_LOST","PLAYER_CONTROL_GAINED","PLAYER_FARSIGHT_FOCUS_CHANGED","UNIT_PET","UNIT_FLAGS",
    "PET_BAR_UPDATE","PET_BAR_UPDATE_COOLDOWN","PET_BAR_UPDATE_USABLE","PET_UI_UPDATE","PLAYER_TARGET_CHANGED",
    "UPDATE_VEHICLE_ACTIONBAR","PLAYER_MOUNT_DISPLAY_CHANGED","UNIT_AURA","PET_BAR_SHOWGRID","PET_BAR_HIDEGRID",
    "PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED","UPDATE_BINDINGS","GAME_PAD_ACTIVE_CHANGED"}
local hidden,owned

local function plain(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end
function N.Active() return owned~=nil end
function N.Disable()
    local bar=rawget(_G,"PetActionBar")
    if InCombatLockdown() or not bar then return end
    if not hidden then hidden=CreateFrame("Frame",nil,UIParent); hidden:Hide() end
    if not owned then
        owned={bar=bar,parent=bar:GetParent(),frames=T.Snapshot(bar,events)}
    end
    if bar:GetParent()~=hidden then bar:SetParent(hidden) end
    T.Silence(owned.frames)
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
    T.Wake(plan.frames)
    -- O mascote pode ter surgido ou sumido com a barra desligada. SetShownBase não passa pelo Modo de Edição.
    local shown=plain(PetHasActionBar())==true and plain(UnitIsVisible("pet"))==true
    ;(bar.SetShownBase or bar.SetShown)(bar,shown)
    repaint(bar)
    T.Verify(plan.frames,"barra de mascote")
    assert(bar:GetParent()==plan.parent,"Falha na restauração da barra de mascote: pai")
    owned=nil
end
function N.Audit(visit,issues)
    if not owned then return end
    visit(owned.bar,"hidden",true)
    if owned.bar:GetParent()~=hidden then issues[#issues+1]="PetActionBar saiu do pai oculto" end
    T.Audit(owned.frames,"PetActionBar",issues)
end
