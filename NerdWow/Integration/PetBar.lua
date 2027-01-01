local _,addon=...
-- Barra de mascote na aba de cima do bloco central. ActionBars é o dono do ciclo: mede, liga e desliga fora de combate.
-- Em combate, só o driver seguro alterna a aba e a tampa. O resto da luta muda apenas texturas, textos e recargas.
local P,V={},addon.ActionView
addon.PetBarUI=P
P.SLOTS=10
P.COMMAND="BONUSACTIONBUTTON"
-- Sem mascote vivo, em veículo, com barra de controle ou batalha de mascotes, a aba some e a tampa fecha o contorno.
local away="[petbattle][vehicleui][overridebar][possessbar] "
P.TAB_RULE=away.."hide; [@pet,exists,nodead] show; hide"
P.LID_RULE=away.."show; [@pet,exists,nodead] hide; show"

local view,listener,tools,settings
local mode,fixture,queued,timer,warned,stale
local grid,range=0,{}
local events={"PET_BAR_UPDATE","PET_BAR_UPDATE_COOLDOWN","PET_BAR_UPDATE_USABLE","PET_UI_UPDATE","PLAYER_TARGET_CHANGED",
    "PLAYER_CONTROL_LOST","PLAYER_CONTROL_GAINED","PLAYER_FARSIGHT_FOCUS_CHANGED","UPDATE_VEHICLE_ACTIONBAR",
    "PLAYER_MOUNT_DISPLAY_CHANGED","PET_BAR_SHOWGRID","PET_BAR_HIDEGRID","PLAYER_REGEN_ENABLED"}
local unitEvents={UNIT_PET="player",UNIT_FLAGS="pet",UNIT_AURA="pet"}

local function secret(value) return issecretvalue~=nil and issecretvalue(value) end
local function plain(value) if not secret(value) then return value end end
local function cooldown(b)
    if fixture then return end
    local start,duration,enable=GetPetActionCooldown(b.slot)
    if not (secret(start) or secret(duration) or secret(enable)) then
        if start and duration and start>0 and duration>0 and enable~=0 and enable~=false then b.cd:SetCooldown(start,duration)
        else b.cd:Clear() end
        return
    end
    -- Valor restrito: a duração opaca da magia vai direto ao widget. Comandos não têm magia nem recarga.
    local object=b.spell and C_Spell.GetSpellCooldownDuration(b.spell)
    if object then b.cd:SetCooldownFromDurationObject(object,true) else b.cd:Clear() end
end
local function tint(b,inRange,force)
    local far=b.checks and plain(inRange)==false or false
    if force or b.far~=far then
        V.Tint(b,far,false,b.usable)
        b.far=far
    end
end
local function pollRange()
    for _,b in ipairs(range) do
        tools.guarded(b,"rangeCheck",function() tint(b,(select(9,GetPetActionInfo(b.slot)))) end)
    end
end
-- O jogo não oferece clique seguro por espaço para a ação automática. O comando seguro usa o nome da habilidade,
-- gravado fora de combate: com a troca de mascote no meio da luta, o clique direito se atualiza ao fim dela.
local function autocast(b,name)
    if InCombatLockdown() then stale=true; return end
    local text=name and (rawget(_G,"SLASH_PET_AUTOCASTTOGGLE1") or "/petautocasttoggle").." "..name or ""
    if b.macro==text then return end
    b.macro=text
    for index=2,5 do b.frame:SetAttribute("*macrotext"..index,text) end
end
local function update(b,showGrid)
    local still=settings.Read("reduceMotion")
    if fixture then
        local sample=fixture[b.slot] or {}
        b.cd:Clear()
        V.Paint(b,sample.icon,sample.key or "","",false,false,false,showGrid,sample.seconds)
        V.Tint(b,sample.far,false,not sample.unusable)
        V.PetState(b,sample.active,sample.auto,true)
        return
    end
    local name,texture,token,active,allowed,auto,spell,checks,inRange=GetPetActionInfo(b.slot)
    token=plain(token)
    if token and plain(texture) then texture=rawget(_G,texture) or 134400 end
    b.spell=plain(spell)
    autocast(b,plain(allowed) and not token and plain(name) or nil)
    if not secret(texture) and not texture then
        b.checks,b.far=false,nil
        b.cd:Clear()
        V.Paint(b,nil,b.keyText,"",false,false,false,showGrid)
        V.PetState(b,false,false,still)
        return
    end
    V.Paint(b,texture,b.keyText,"",false,false,false,showGrid)
    -- Um estado restrito mantém o último valor público, sem inventar outro.
    if not secret(active) then b.active=active and true or false end
    if not secret(auto) then b.autoOn=auto and true or false end
    V.PetState(b,b.active,b.autoOn,still)
    b.usable=plain(GetPetActionSlotUsable(b.slot))
    b.checks=plain(checks) and true or false
    tint(b,inRange,true)
    if b.checks and UnitExists("target") then range[#range+1]=b end
    cooldown(b)
end
function P.Refresh(onlyCooldown)
    if not mode then return end
    local visible=view.tab:IsVisible()
    if onlyCooldown then
        if visible then for _,b in ipairs(view.row.buttons) do tools.guarded(b,"cooldown",cooldown,b) end end
        return
    end
    wipe(range)
    if not InCombatLockdown() then stale=nil end
    if visible then
        local showGrid=grid>0 or view.row.always or fixture and fixture.grid
        for _,b in ipairs(view.row.buttons) do tools.guarded(b,"paint",update,b,showGrid==true) end
    else
        for _,b in ipairs(view.row.buttons) do V.PetState(b,false,false,true) end
    end
    if #range>0 and not timer then
        timer=addon.Performance.Timer("PetBar.NewTicker",C_Timer.NewTicker,.2,pollRange)
    elseif #range==0 and timer then timer:Cancel(); timer=nil end
end
local function schedule(onlyCooldown)
    if not mode or fixture then return end
    if queued then
        if onlyCooldown~=true then queued="all" end
        return
    end
    queued=onlyCooldown==true and "cooldown" or "all"
    addon.Performance.Timer("PetBar.After",C_Timer.After,0,function()
        local partial=queued=="cooldown"
        queued=nil
        P.Refresh(partial)
    end)
end
-- Ocultar não devolve a barra do jogo e mantém os atalhos. O jogador precisa saber disso ao ter um mascote.
local function notice()
    if mode~="hidden" or warned or fixture or addon.SelfTestAPI and addon.SelfTestAPI.Running() then return end
    if plain(PetHasActionBar())~=true then return end
    warned=true
    addon.Wow.Print("A barra de mascote está oculta neste perfil. Os atalhos dela continuam funcionando. Para mostrar: Configurações, página Barra de mascote.")
end
local function event(_,name)
    if name=="PET_BAR_SHOWGRID" then grid=grid+1
    elseif name=="PET_BAR_HIDEGRID" then grid=math.max(0,grid-1)
    elseif name=="PLAYER_REGEN_ENABLED" and not stale then return end
    if name=="UNIT_PET" or name=="PET_BAR_UPDATE" then notice() end
    schedule(name=="PET_BAR_UPDATE_COOLDOWN")
end

local function pickup(b)
    if fixture or InCombatLockdown() or Settings.GetValue("lockActionBars") and not IsModifiedClick("PICKUPACTION") then return end
    PickupPetAction(b:GetID())
    schedule()
end
local function place(b)
    if fixture or InCombatLockdown() then return end
    if GetCursorInfo()~="petaction" then return end
    PickupPetAction(b:GetID())
    schedule()
end
-- Clique com o modificador de pegar ações: os atributos seguros anulam a conjuração e a habilidade vai para o cursor.
local function take(b,button,down)
    if down or button=="Key" or fixture or InCombatLockdown() then return end
    if not (IsModifiedClick() and IsModifiedClick("PICKUPACTION")) then return end
    PickupPetAction(b:GetID())
    schedule()
end
local function leave()
    if addon.CenterFade then addon.CenterFade.Hover(false) end
    GameTooltip:Hide()
end
local function enter(b)
    if addon.CenterFade then addon.CenterFade.Hover(true) end
    if fixture then return end
    local name,_,token=GetPetActionInfo(b:GetID())
    if not secret(name) and not name then return end
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    if GetCVar("UberTooltips")=="0" then
        if plain(token) and plain(name) then name=rawget(_G,name) or name end
        GameTooltip:SetText(name,1,1,1)
        local key=GetBindingKey(P.COMMAND..b:GetID())
        if key then GameTooltip:AddLine(GetBindingText(key),1,.82,0) end
        GameTooltip:Show()
    else
        GameTooltip:SetPetAction(b:GetID())
        -- Tecla cortada no botão aparece inteira aqui.
        if view.row.buttons[b:GetID()].cut then
            GameTooltip:AddLine("Tecla: "..GetBindingText((GetBindingKey(P.COMMAND..b:GetID()))),1,.82,0)
            GameTooltip:Show()
        end
    end
end
local function button(row,i)
    local b=CreateFrame("CheckButton","NerdWowPetKey"..i,row,"SecureActionButtonTemplate",i)
    local own={frame=b,slot=i,showKeys=true}
    b:SetAttribute("type","pet")
    b:SetAttribute("action",i)
    for index=2,5 do b:SetAttribute("*type"..index,"macro") end
    b:RegisterForClicks("AnyDown","AnyUp")
    b:RegisterForDrag("LeftButton","RightButton")
    b:SetScript("OnDragStart",pickup)
    b:SetScript("OnReceiveDrag",place)
    b:HookScript("PostClick",addon.Performance.Wrap("PetBar.PostClick",take))
    b:HookScript("OnEnter",addon.Performance.Wrap("PetBar.OnEnter",enter))
    b:HookScript("OnLeave",addon.Performance.Wrap("PetBar.OnLeave",leave))
    -- Sem command aqui: a seta de menu de magias não existe na barra de mascote.
    V.Button(own)
    V.PetButton(own)
    own.command=P.COMMAND..i
    return own
end
function P.Build(root,handle,helpers)
    if view then return end
    settings,tools=handle,helpers
    local tab=CreateFrame("Frame","NerdWowPetBar",root,"SecureHandlerStateTemplate")
    local lid=CreateFrame("Frame",nil,root,"SecureHandlerStateTemplate")
    tab:Hide(); lid:Hide()
    local own={tab=tab,lid=lid}
    V.PetTab(own)
    local row=CreateFrame("Frame",nil,tab,"SecureHandlerStateTemplate")
    own.row={frame=row,buttons={}}
    V.Tray(own.row)
    for i=1,P.SLOTS do own.row.buttons[i]=button(row,i) end
    tab:SetScript("OnShow",function() schedule() end)
    tab:SetScript("OnHide",function() schedule() end)
    listener=CreateFrame("Frame",nil,root)
    listener:SetScript("OnEvent",addon.Performance.Wrap("PetBar.OnEvent",event))
    view=own
end
-- O contorno do bloco só abre o vão quando esta barra está escolhida e construída.
function P.View()
    if not view or settings.Read("petBar")~="on" then return nil end
    view.row.always=settings.Read("petRowEmpty")=="show"
    view.row.fixed=settings.Read("petRowFade")=="pin"
    for _,b in ipairs(view.row.buttons) do b.showKeys=settings.Read("petRowKeys") end
    return view
end
-- Até a 0.84.0, Vazios vinha do Modo de Edição do jogo. O valor atual é lido uma vez por perfil, como ponto de partida.
-- Com a barra do jogo ainda sem dados, a leitura fica para o próximo desenho.
function P.AdoptEmpty()
    if settings.Read("petEmptyRead") then return end
    local bar=rawget(_G,"PetActionBar")
    local option=rawget(_G,"Enum") and Enum.EditModeActionBarSetting
    if not (bar and option and bar.GetSettingValueBool and bar.IsInitialized and bar:IsInitialized()) then return end
    local shown=plain(bar:GetSettingValueBool(option.AlwaysShowButtons))
    if type(shown)~="boolean" then return end
    settings.Apply({petRowEmpty=shown and "show" or "hide",petEmptyRead=true})
end
function P.Bind(root)
    if not view then return end
    local modifier=rawget(_G,"GetModifiedClick") and GetModifiedClick("PICKUPACTION") or "SHIFT"
    modifier=(modifier=="ALT" or modifier=="CTRL" or modifier=="SHIFT") and modifier:lower() or nil
    for _,b in ipairs(view.row.buttons) do
        if view.modifier and view.modifier~=modifier then
            for index=1,5 do b.frame:SetAttribute(view.modifier.."-type"..index,nil) end
        end
        -- "none" não é uma ação segura. O clique não conjura e PostClick pega a habilidade.
        if modifier then for index=1,5 do b.frame:SetAttribute(modifier.."-type"..index,"none") end end
        local keys={GetBindingKey(b.command)}
        b.first,b.second=keys[1],keys[2]
        b.keyText=tools.short(keys[1])
        -- Botão virtual próprio: um atalho com Shift conjura em vez de pegar a habilidade.
        for _,key in ipairs(keys) do SetOverrideBindingClick(root,false,key,b.frame:GetName(),"Key") end
    end
    view.modifier=modifier
end
function P.Unchanged()
    if not view then return true end
    for _,b in ipairs(view.row.buttons) do
        local first,second=GetBindingKey(b.command)
        if first~=b.first or second~=b.second then return false end
    end
    return true
end
local function undrive()
    UnregisterStateDriver(view.tab,"visibility")
    UnregisterStateDriver(view.lid,"visibility")
end
local function listen()
    for _,name in ipairs(events) do listener:RegisterEvent(name) end
    for name,unit in pairs(unitEvents) do listener:RegisterUnitEvent(name,unit) end
end
-- Chamado por ActionBars fora de combate, depois de medir. Mostrar ou Ocultar vale para o perfil ativo.
function P.Apply()
    if not view or InCombatLockdown() then return end
    if not mode then listen() end
    local shown=settings.Read("petBar")=="on"
    local before=mode
    mode=shown and "shown" or "hidden"
    if shown then warned=nil end
    if not fixture and before~=mode then
        if shown then
            -- O gerenciador do jogo varre os estados a cada 0,2 s. O estado inicial evita um quadro sem contorno.
            local state=SecureCmdOptionParse(P.TAB_RULE)
            view.tab:SetShown(state=="show")
            view.lid:SetShown(state~="show")
            RegisterStateDriver(view.tab,"visibility",P.TAB_RULE)
            RegisterStateDriver(view.lid,"visibility",P.LID_RULE)
        else
            undrive()
            view.tab:Hide(); view.lid:Hide()
        end
    elseif fixture then
        view.tab:SetShown(shown and not fixture.none)
        view.lid:SetShown(shown and fixture.none==true)
    end
    P.Refresh()
    notice()
end
function P.Disable()
    if not view then return end
    listener:UnregisterAllEvents()
    if timer then timer:Cancel(); timer=nil end
    if mode or fixture then undrive() end
    mode,fixture,grid,stale=nil,nil,0,nil
    wipe(range)
    for _,b in ipairs(view.row.buttons) do V.PetState(b,false,false,true) end
    view.tab:Hide(); view.lid:Hide()
end
-- Amostra do autoteste: sem driver, para mostrar a aba sem depender do mascote. nil devolve o controle ao jogo.
-- Se a luta começar no meio, a amostra sai na hora e os drivers voltam por ActionBars ao fim dela.
function P.UseFixture(sample)
    if not mode or sample==fixture then return true end
    if InCombatLockdown() then
        if not sample then fixture=nil; mode="restore"; P.Refresh() end
        return false
    end
    if sample and not fixture then undrive() end
    fixture=sample
    if not sample then mode="restore" end
    P.Apply()
    return true
end
function P.Surface()
    if not mode or mode=="hidden" then return nil end
    return {tab=view.tab,lid=view.lid,row=view.row,art=view.art,lidArt=view.lidArt}
end
function P.State() return {mode=mode,ticking=timer~=nil,fixture=fixture~=nil,view=view,stale=stale==true} end
function P.Frames(list)
    if not view then return end
    list[#list+1]=view.tab; list[#list+1]=view.lid; list[#list+1]=view.row.frame
    for _,b in ipairs(view.row.buttons) do list[#list+1]=b.frame end
end
function P.Off()
    if mode or fixture or timer or addon.NativePet.Active() then return false end
    if not view then return true end
    if view.tab:IsShown() or view.lid:IsShown() then return false end
    for _,name in ipairs(events) do if listener:IsEventRegistered(name) then return false end end
    for name in pairs(unitEvents) do if listener:IsEventRegistered(name) then return false end end
    for _,b in ipairs(view.row.buttons) do
        for _,key in ipairs({GetBindingKey(b.command)}) do
            if GetBindingAction(key,true)=="CLICK "..b.frame:GetName()..":Key" then return false end
        end
    end
    return true
end
