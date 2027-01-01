local _,addon=...
-- Barra de posturas na aba de cima do bloco central, à esquerda. ActionBars é o dono do ciclo: mede, liga e desliga fora
-- de combate. Em combate, só os drivers seguros alternam a aba e os contornos. O resto muda texturas, textos e recargas.
-- As teclas são as SHAPESHIFTBUTTON do jogo, sem substituição: o comando nativo usa CastShapeshiftForm(n) em qualquer
-- situação, com a barra à mostra ou oculta. Aqui a tecla só aparece escrita.
local S,V={},addon.ActionView
addon.StanceBarUI=S
S.SLOTS=10
S.COMMAND="SHAPESHIFTBUTTON"
-- Veículo, barra de controle e batalha de mascotes: as posturas saem e o contorno fecha.
local away="[petbattle][vehicleui][overridebar][possessbar] "
S.TAB_RULE=away.."hide; show"
S.RULES={
    none=away.."show; hide",
    solo=away.."hide; [@pet,exists,nodead] hide; show",
    both=away.."hide; [@pet,exists,nodead] show; hide",
}

local view,listener,tools,settings
local mode,fixture,queued,stale
local events={"UPDATE_SHAPESHIFT_FORM","UPDATE_SHAPESHIFT_FORMS","UPDATE_SHAPESHIFT_USABLE","UPDATE_SHAPESHIFT_COOLDOWN",
    "SPELLS_CHANGED","PLAYER_REGEN_ENABLED"}

local function secret(value) return issecretvalue~=nil and issecretvalue(value) end
local function plain(value) if not secret(value) then return value end end
-- Quantidade informada pelo jogo. Um valor restrito mantém a última quantidade pública.
local function forms()
    if fixture then return #fixture end
    local count=plain(GetNumShapeshiftForms())
    if type(count)~="number" then return view.count or 0 end
    return math.max(0,math.min(S.SLOTS,count))
end
-- O jogo não oferece ação segura de postura. O clique conjura a magia da forma, gravada fora de combate. Com a lista
-- trocada no meio da luta, o clique se atualiza ao fim dela. A tecla do jogo segue a lista nova na hora.
local function assign(b,spell)
    if not spell or b.assigned==spell then return end
    if InCombatLockdown() then stale=true; return end
    b.assigned=spell
    b.frame:SetAttribute("spell",spell)
end
local function cooldown(b)
    if fixture or b.slot>view.count then return end
    local start,duration,enable=GetShapeshiftFormCooldown(b.slot)
    if plain(start)~=nil and plain(duration)~=nil then
        if start>0 and duration>0 and plain(enable)~=0 and plain(enable)~=false then b.cd:SetCooldown(start,duration)
        else b.cd:Clear() end
        return
    end
    -- Valor restrito: a duração opaca da magia vai direto ao widget.
    local object=b.spell and C_Spell.GetSpellCooldownDuration(b.spell)
    if object then b.cd:SetCooldownFromDurationObject(object,true) else b.cd:Clear() end
end
local function update(b)
    if fixture then
        local sample=fixture[b.slot]
        b.cd:Clear()
        V.Paint(b,sample.icon,sample.key or "","",false,false,false,false,sample.seconds)
        V.StanceState(b,sample.active,sample.blocked)
        return
    end
    local texture,active,castable,spell=GetShapeshiftFormInfo(b.slot)
    b.spell=plain(spell) or b.spell
    assign(b,plain(spell))
    -- Postura que saiu da lista em combate: o lugar fica vazio até o fim da luta.
    if secret(texture) then texture=b.texture else b.texture=texture end
    if texture==nil then
        b.cd:Clear()
        V.Paint(b,nil,"","",false,false,false,false)
        V.StanceState(b,false,false)
        return
    end
    V.Paint(b,texture,b.keyText,"",false,false,false,false)
    -- Estado restrito mantém o último valor público, sem inventar outro.
    if not secret(active) then b.active=active and true or false end
    if not secret(castable) then b.castable=castable and true or false end
    V.StanceState(b,b.active,b.castable==false and not b.active)
    cooldown(b)
end
function S.Refresh(onlyCooldown)
    if not mode or mode=="hidden" then return end
    if not InCombatLockdown() then stale=nil end
    for _,b in ipairs(view.row.buttons) do
        if b.slot<=view.count then
            if onlyCooldown then tools.guarded(b,"cooldown",cooldown,b) else tools.guarded(b,"paint",update,b) end
        end
    end
end
local function schedule(onlyCooldown)
    if not mode or mode=="hidden" or fixture then return end
    if queued then
        if onlyCooldown~=true then queued="all" end
        return
    end
    queued=onlyCooldown==true and "cooldown" or "all"
    addon.Performance.Timer("StanceBar.After",C_Timer.After,0,function()
        local partial=queued=="cooldown"
        queued=nil
        S.Refresh(partial)
    end)
end
local function event(_,name)
    if name=="PLAYER_REGEN_ENABLED" then
        if stale then schedule() end
        return
    end
    -- Troca de especialização, talento ou nível: a quantidade muda a largura da aba. Em combate, o novo desenho espera.
    if not fixture and settings.Read("stanceBar")=="on" and forms()~=view.count then tools.layout() end
    if name~="SPELLS_CHANGED" then schedule(name=="UPDATE_SHAPESHIFT_COOLDOWN") end
end

local function leave()
    if addon.CenterFade then addon.CenterFade.Hover(false) end
    GameTooltip:Hide()
end
local function enter(b)
    if addon.CenterFade then addon.CenterFade.Hover(true) end
    if fixture then return end
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    GameTooltip:SetShapeshift(b:GetID())
    local key=GetBindingKey(S.COMMAND..b:GetID())
    if key then GameTooltip:AddLine("Tecla: "..GetBindingText(key),1,.82,0) end
    GameTooltip:Show()
end
local function button(row,i)
    local b=CreateFrame("CheckButton","NerdWowStanceKey"..i,row,"SecureActionButtonTemplate",i)
    local own={frame=b,slot=i,showKeys=true}
    b:SetAttribute("type","spell")
    b:RegisterForClicks("AnyDown","AnyUp")
    b:HookScript("OnEnter",addon.Performance.Wrap("StanceBar.OnEnter",enter))
    b:HookScript("OnLeave",addon.Performance.Wrap("StanceBar.OnLeave",leave))
    V.Button(own)
    V.StanceButton(own)
    own.command=S.COMMAND..i
    return own
end
function S.Build(root,handle,helpers)
    if view then return end
    settings,tools=handle,helpers
    local tab=CreateFrame("Frame","NerdWowStanceBar",root,"SecureHandlerStateTemplate")
    tab:Hide()
    local own={tab=tab,count=0}
    V.StanceTab(own,root)
    local row=CreateFrame("Frame",nil,tab,"SecureHandlerStateTemplate")
    own.row={frame=row,buttons={}}
    V.Tray(own.row)
    for i=1,S.SLOTS do own.row.buttons[i]=button(row,i) end
    listener=CreateFrame("Frame",nil,root)
    listener:SetScript("OnEvent",addon.Performance.Wrap("StanceBar.OnEvent",event))
    view=own
end
-- nil quando não há o que mostrar: o contorno segue sem a aba das posturas e sem reservar espaço.
function S.View()
    if not view then return nil end
    view.count=settings.Read("stanceBar")=="on" and forms() or 0
    view.row.fixed=settings.Read("petRowFade")=="pin"
    for _,b in ipairs(view.row.buttons) do b.showKeys=settings.Read("petRowKeys") end
    return view.count>0 and view or nil
end
-- Só o texto: a tecla continua no comando do jogo.
function S.Bind()
    if not view then return end
    for _,b in ipairs(view.row.buttons) do
        b.first,b.second=GetBindingKey(b.command)
        b.keyText=tools.short(b.first)
    end
end
function S.Unchanged()
    if not view then return true end
    for _,b in ipairs(view.row.buttons) do
        local first,second=GetBindingKey(b.command)
        if first~=b.first or second~=b.second then return false end
    end
    return true
end
local function undrive()
    UnregisterStateDriver(view.tab,"visibility")
    for _,shape in pairs(view.shapes) do UnregisterStateDriver(shape.host,"visibility") end
end
local function drive(frame,rule)
    -- O gerenciador do jogo varre os estados a cada 0,2 s. O estado inicial evita um quadro sem contorno.
    frame:SetShown(SecureCmdOptionParse(rule)=="show")
    RegisterStateDriver(frame,"visibility",rule)
end
local function hide()
    view.tab:Hide()
    for _,shape in pairs(view.shapes) do shape.host:Hide() end
end
-- Chamado por ActionBars fora de combate, depois de medir.
function S.Apply()
    if not view or InCombatLockdown() then return end
    if not mode then
        for _,name in ipairs(events) do listener:RegisterEvent(name) end
    end
    local pet=settings.Read("petBar")=="on"
    local wanted=view.count==0 and "hidden" or pet and "both" or "solo"
    if fixture then
        local shape=fixture.pet and pet and "both" or "solo"
        view.tab:SetShown(view.count>0)
        for name,item in pairs(view.shapes) do item.host:SetShown(view.count>0 and name==shape) end
    elseif mode~=wanted then
        undrive()
        if wanted=="hidden" then hide()
        else
            drive(view.tab,S.TAB_RULE)
            drive(view.shapes.none.host,S.RULES.none)
            -- Com a barra de mascote oculta, o mascote não muda o contorno.
            drive(view.shapes.solo.host,pet and S.RULES.solo or S.TAB_RULE)
            if pet then drive(view.shapes.both.host,S.RULES.both) else view.shapes.both.host:Hide() end
        end
    end
    mode=wanted
    S.Refresh()
end
function S.Disable()
    if not view then return end
    listener:UnregisterAllEvents()
    if mode or fixture then undrive() end
    mode,fixture,stale=nil,nil,nil
    view.count=0
    hide()
end
-- Amostra do autoteste: posturas do mockup, sem depender da classe. nil devolve o controle ao jogo. Se a luta começar no
-- meio, a amostra sai na hora e os drivers voltam por ActionBars ao fim dela.
function S.UseFixture(sample)
    if not mode or sample==fixture then return true end
    local busy=InCombatLockdown()
    if sample and busy then return false end
    if sample and not fixture then undrive() end
    fixture=sample
    if not sample then mode="restore" end
    tools.layout()
    if busy then S.Refresh() end
    return not busy
end
function S.Surface()
    if not mode or mode=="hidden" then return nil end
    return {tab=view.tab,row=view.row,shapes=view.shapes,count=view.count}
end
function S.State() return {mode=mode,fixture=fixture~=nil,view=view,stale=stale==true} end
function S.Frames(list)
    if not view then return end
    list[#list+1]=view.tab; list[#list+1]=view.row.frame
    for _,name in ipairs(V.SHAPES) do list[#list+1]=view.shapes[name].host end
    for _,b in ipairs(view.row.buttons) do list[#list+1]=b.frame end
end
function S.Off()
    if mode or fixture or addon.NativeStance.Active() then return false end
    if not view then return true end
    if view.tab:IsShown() then return false end
    for _,shape in pairs(view.shapes) do if shape.host:IsShown() then return false end end
    for _,name in ipairs(events) do if listener:IsEventRegistered(name) then return false end end
    return true
end
