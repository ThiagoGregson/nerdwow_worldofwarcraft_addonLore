local _,addon=...
-- Casas seguras das bolsas do personagem atual na aba Bolsas (0.53.0; Dev/Bolsa-e-Comércio.md, "Botões seguros").
-- Cada casa é um ContainerFrameItemButtonTemplate do jogo: o clique direito usa, equipa ou vende; arrastar, Shift+clique
-- (link) e Ctrl+clique (provador) são do próprio template. Regras (as mesmas da bolsa de antes):
--   * suporte com SetID(bagID) e botão com SetID(slot); nenhum campo Lua é gravado no botão (o que o NerdWow guarda de
--     cada botão fica em tabelas daqui, fora dele) e nenhum método do template é chamado;
--   * os botões nascem fora de combate, num pool que cobre a capacidade máxima de cada bolsa (B.CAPACITY), e nunca são
--     recriados nem reancorados em combate: Place recusa e devolve false (o layout espera o fim do combate);
--   * a aparência muda só pelas regiões do template (icon, Count, IconBorder, JunkIcon, NewItemTexture, flash,
--     searchOverlay; BattlepayItemTexture, BagIndicator e ExtendedSlot só para escondê-las) e por texturas próprias
--     guardadas aqui.
local B={TEMPLATE="ContainerFrameItemButtonTemplate",NATIVE=37}
addon.BagButtons=B
-- Maior bolsa do 12.x: 38 espaços; mochila com o autenticador: 24.
B.CAPACITY={[0]=24,[1]=38,[2]=38,[3]=38,[4]=38,[5]=38}
-- 0.57.1 (Dev/Bolsa-e-Comércio.md, "Brilho preso ao entrar no mundo"): regiões de brilho do template, conferidas no
-- ContainerFrame.xml da Blizzard 12.1.7 (71586):
--   * flash (alfa 0) e flashAnim: o piscar de item novo; NewItemTexture (alfa 0, só newitemglowAnim o acende);
--   * BattlepayItemTexture (store-item-highlight, azul) nasce VISÍVEL: a bolsa da Blizzard o esconde em UpdateNewItem,
--     que a bolsa do NerdWow não chama; até a 0.57.0 ele só sumia pelo OnEnter do template (mouse sobre a casa);
--   * BagIndicator e ExtendedSlot (escondidos), newitemglowAnim (repete sem fim).
-- A bolsa usa só NewItemTexture, flash e flashAnim, e só quando a regra autoriza; as demais ficam escondidas e paradas.
B.GLOW_REGIONS={"NewItemTexture","flash","BattlepayItemTexture","BagIndicator","ExtendedSlot"}
B.GLOW_ANIMATIONS={"flashAnim","newitemglowAnim"}
local UNUSED_REGIONS={"BattlepayItemTexture","BagIndicator","ExtendedSlot"}
local AUTHORIZED={NewItemTexture=true,flash=true,flashAnim=true}
-- Alfa abaixo disto não aparece na tela (o cliente guarda o alfa em passos de 1/255).
B.ALPHA_VISIBLE=1/255
-- Espera do GUID: a cada GUID_GAP segundos, no máximo GUID_TRIES vezes; depois, só os eventos de bolsa reconferem.
B.GUID_GAP=.5
B.GUID_TRIES=40
local st={holders={},pool={},skins={},where={},placed={},flashed={},seen={},lit={},cells={},pending={},count=0,placements=0}

local function G(name) return rawget(_G,name) end
local function combat() local f=G("InCombatLockdown"); return f==nil or f()==true end
local function shown(region,value) if region then region:SetShown(value==true) end end
local function rgb(hex)
    hex=hex or "ffffff"
    return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255
end
local function stopAnimation(group)
    if group and group:IsPlaying() then group:Stop() end
end
local function slots(bag)
    local C=G("C_Container")
    local n=C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)
    return type(n)=="number" and n or 0
end

function B.Ready() return st.parent~=nil end
function B.Parent() return st.parent end
function B.Count() return st.count end
function B.Button(bag,slot) local pool=st.pool[bag]; return pool and pool[slot] end
function B.Where(button) return st.where[button] end
function B.Placed(button) return st.placed[button]==true end
-- Quantas vezes uma casa foi ancorada (o autoteste confere que abrir e fechar em combate não reancora nada).
function B.Placements() return st.placements end
-- Itens novos (0.56.3 e 0.56.4; Dev/Bolsa-e-Comércio.md, "Itens novos"). Duas fontes:
--   * a marca do jogo (C_NewItems pela BagAPI): como a bolsa da Blizzard, ver o item chama RemoveNewItem;
--   * os itens já vistos lembrados pelo NerdWow por personagem (NewItemsAPI, chave = GUID do item): o jogo pode marcar de
--     novo como novo um item já visto ao entrar no personagem (0.56.3), e o brilho voltava.
-- O brilho aparece só quando o jogo diz que o item é novo e a chave dele não está entre os vistos. Ver = passar o mouse
-- ou fechar a bolsa (todos os caminhos: Esc, B, CloseAllBags, ×, troca de aba, saída do jogo com a bolsa aberta).
-- Só com a bolsa do NerdWow ligada (BagWindow.Enabled): com a bolsa padrão, quem marca é a própria Blizzard.
-- Nada disso é protegido: funciona em combate, sem taint. O autoteste troca as duas fontes por dados fictícios.
-- Key devolve a chave e se ela é GUID; Guids diz se o cliente dá GUID (sem ele, a reserva decide sem esperar).
local GAME={
    IsNew=function(bag,slot) local api=addon.BagAPI; return api~=nil and api.IsNewItem(bag,slot) end,
    Remove=function(bag,slot) local api=addon.BagAPI; if api then api.RemoveNewItem(bag,slot) end end,
    Key=function(bag,slot) local api=addon.BagAPI; if not api then return nil end; return api.ItemKey(bag,slot) end,
    Guids=function() local api=addon.BagAPI; return api~=nil and api.HasGuids~=nil and api.HasGuids()==true end,
}
-- Sem a memória (cliente sem inventário da conta): nada lembrado, nada gravado.
local NONE={Has=function() return false end,Add=function() return false end}
local function news() return st.news or GAME end
local function memory() return st.memory or addon.NewItemsAPI or NONE end
-- Troca a fonte da marca do jogo ({IsNew(bag,slot), Remove(bag,slot), Key(bag,slot)}); nil volta ao jogo.
function B.UseNewItems(source) st.news=source end
function B.NewItemsSource() return news() end
-- Troca a memória dos itens vistos ({Has(key), Add(key)}); nil volta à do personagem (NewItemsAPI).
function B.UseSeenMemory(source) st.memory=source end
function B.SeenMemory() return memory() end
-- Fonte ou memória trocadas (autoteste): a linha do tempo da entrada no mundo não registra (NewItemsAPI.Mark).
function B.Faked() return st.news~=nil or st.memory~=nil end
local function enabled()
    local window=addon.BagWindow
    return window~=nil and window.Enabled~=nil and window.Enabled()==true
end
-- Passar o mouse vale com a abertura feita com a troca ligada e a troca ainda ligada.
local function active() return st.open==true and enabled() end

-- Regra do brilho (0.56.4, com a espera do GUID da 0.57.1). Devolve o estado e a chave:
--   "off"  o jogo não diz que o item é novo;
--   "seen" o jogo diz novo, mas a chave (GUID ou reserva) está entre os vistos;
--   "wait" o jogo diz novo, o cliente dá GUID e esta casa ainda não tem o dela (entrada no mundo): nada acende até o
--          GUID chegar ou a reserva bater com a memória;
--   "on"   o jogo diz novo e o item não foi visto: acende.
local function decide(bag,slot)
    local source=news()
    if not source.IsNew(bag,slot) then return "off" end
    local key,isGuid=source.Key(bag,slot)
    if key and memory().Has(key) then return "seen",key end
    if isGuid~=true and source.Guids and source.Guids() then return "wait",key end
    return "on",key
end
-- Regiões que a bolsa não usa: sempre escondidas e paradas. newitemglowAnim (setToFinalAlpha) parado no meio deixaria
-- NewItemTexture com alfa parcial: volta ao alfa 0 do template, o mesmo de quando a animação nunca tocou.
local function quiet(button)
    for _,key in ipairs(UNUSED_REGIONS) do shown(button[key],false) end
    local group=button.newitemglowAnim
    if group and group:IsPlaying() then
        group:Stop()
        if button.NewItemTexture then button.NewItemTexture:SetAlpha(0) end
    end
end
-- Acende ou apaga o brilho de item novo de uma casa: a marca NewItemTexture e um piscar (flashAnim) por abertura.
-- Apagado, o flash volta ao alfa 0 (setToFinalAlpha pode deixá-lo no meio se a animação parar antes do fim).
local function light(button,on)
    quiet(button)
    shown(button.NewItemTexture,on)
    if on then
        if button.flashAnim and not st.flashed[button] then
            st.flashed[button]=true
            if not button.flashAnim:IsPlaying() then button.flashAnim:Play() end
        end
    else
        stopAnimation(button.flashAnim)
        if button.flash then button.flash:SetAlpha(0) end
    end
    st.lit[button]=on==true
end
local function unmark(button)
    if button then light(button,false) end
end
-- Espera do GUID: enquanto houver casa esperando, reconfere só as casas pintadas, a cada GUID_GAP segundos.
local watchGuids
function B.Waiting() local n=0; for _ in pairs(st.pending) do n=n+1 end; return n end
-- Item visto: lembra a chave e tira a marca do jogo, se a casa ainda tem o mesmo item.
local function see(bag,slot,key)
    local source=news()
    if key then memory().Add(key) end
    if source.IsNew(bag,slot) and (key==nil or source.Key(bag,slot)==key) then source.Remove(bag,slot) end
end
-- Nova abertura da bolsa: cada item novo volta a piscar uma vez (B.Paint).
function B.Opened()
    for button in pairs(st.flashed) do st.flashed[button]=nil end
    for button in pairs(st.seen) do st.seen[button]=nil end
    st.open=enabled()
end
-- Passar o mouse sobre a casa (gancho OnEnter, também em combate): o item novo deixa de ser novo.
function B.Seen(bag,slot)
    if not active() then return false end
    local button=B.Button(bag,slot)
    local key=button and st.seen[button]
    if key==true then key=nil end
    if button then st.seen[button]=nil end
    local source=news()
    if not key then
        if not source.IsNew(bag,slot) then return false end
        key=source.Key(bag,slot)
    end
    see(bag,slot,key)
    unmark(button)
    return true
end
-- Os itens novos mostrados nesta abertura passam a vistos; a bolsa continua aberta (troca de aba, saída do jogo).
-- Vale para uma abertura feita com a troca ligada, mesmo que ela tenha sido desligada com a bolsa aberta (a janela
-- fecha nessa hora). Devolve quantos foram marcados.
function B.Commit()
    local marked=0
    if st.open then
        for button,key in pairs(st.seen) do
            local w=st.where[button]
            if w then see(w.bag,w.slot,key~=true and key or nil); marked=marked+1 end
            unmark(button)
        end
    end
    for button in pairs(st.seen) do st.seen[button]=nil end
    return marked
end
-- Fechar a bolsa (OnHide da janela: Esc, B, CloseAllBags, ×): Commit e fim da abertura.
function B.Closed()
    local marked=B.Commit()
    st.open=false
    return marked
end
-- Casas com item novo mostradas nesta abertura (autoteste).
function B.SeenCount() local n=0; for _ in pairs(st.seen) do n=n+1 end; return n end
-- Reconfere a regra nas casas postas com item e acende ou apaga só as que mudaram (marca do jogo que mudou, GUID que
-- chegou). Também em combate: só regiões do template. Devolve quantas casas mudaram.
function B.Recheck()
    local changed=0
    for button,cell in pairs(st.cells) do
        if st.placed[button] then
            local state,key=decide(cell.bag,cell.slot)
            if state~="off" and st.open then st.seen[button]=key or true end
            if state=="wait" then st.pending[button]=true else st.pending[button]=nil end
            local on=state=="on" and cell.show
            if on~=(st.lit[button]==true) then light(button,on); changed=changed+1 end
        else st.pending[button]=nil end
    end
    watchGuids()
    return changed
end
-- As tentativas voltam a zero quando nenhuma casa espera mais ou quando uma pintura põe uma casa nova em espera.
watchGuids=function()
    if next(st.pending)==nil then st.guidTries=0; return end
    if st.watching or (st.guidTries or 0)>=B.GUID_TRIES then return end
    local timer=G("C_Timer")
    if not timer or not timer.After then return end
    st.watching=true
    addon.Performance.Timer("BagButtons.After",timer.After,B.GUID_GAP,function()
        st.watching=false
        st.guidTries=(st.guidTries or 0)+1
        B.Recheck()
    end)
end

-- O que está aceso de fato numa casa posta, lido do botão: região mostrada com alfa visível, animação tocando.
-- nil quando nada está aceso. Casa escondida (fora do layout) não conta; a janela fechada conta (acende ao abrir).
local function visible(region) return region~=nil and region:IsShown() and region:GetAlpha()>=B.ALPHA_VISIBLE end
local function litRegions(button)
    if not st.placed[button] or not button:IsShown() then return nil end
    local lit
    for _,key in ipairs(B.GLOW_REGIONS) do
        if visible(button[key]) then lit=lit or {}; lit[key]=true end
    end
    for _,key in ipairs(B.GLOW_ANIMATIONS) do
        local group=button[key]
        if group and group:IsPlaying() then lit=lit or {}; lit[key]=true end
    end
    return lit
end
-- Sem autorização: região que a bolsa não usa, ou região de item novo numa casa em que a regra não acende agora.
local function unauthorized(button,lit)
    local cell=st.cells[button]
    local allowed=false
    if cell then local state=decide(cell.bag,cell.slot); allowed=state=="on" and cell.show end
    for key in pairs(lit) do if not (allowed and AUTHORIZED[key]) then return true end end
    return false
end
-- Uma casa: regiões acesas ({região=true} ou nil) e se alguma está acesa sem autorização.
function B.GlowAt(bag,slot)
    local button=B.Button(bag,slot)
    local lit=button and litRegions(button)
    return lit,lit~=nil and unauthorized(button,lit)
end
local function poolBags()
    local list={}
    for bag in pairs(st.pool) do list[#list+1]=bag end
    table.sort(list)
    return list
end
-- Auditoria dos botões reais: casas com brilho visível, quantas sem autorização e quantas por região. bags nil: todas.
-- list: até 8 casas sem autorização, "bolsa:casa região,região".
function B.GlowAudit(bags)
    local audit={lit=0,unauthorized=0,regions={},list={}}
    for _,bag in ipairs(bags or poolBags()) do
        for slot,button in ipairs(st.pool[bag] or {}) do
            local lit=litRegions(button)
            if lit then
                audit.lit=audit.lit+1
                local keys={}
                for key in pairs(lit) do audit.regions[key]=(audit.regions[key] or 0)+1; keys[#keys+1]=key end
                if unauthorized(button,lit) then
                    audit.unauthorized=audit.unauthorized+1
                    table.sort(keys)
                    if #audit.list<8 then audit.list[#audit.list+1]=bag..":"..slot.." "..table.concat(keys,",") end
                end
            end
        end
    end
    return audit
end
-- /nerdwow novos: por bolsa, pela regra (novos para o jogo, já vistos, esperando GUID, com brilho autorizado) e pelo que
-- os botões mostram (casas com brilho visível, sem autorização e por região).
function B.NewItemsReport(bags)
    local list={}
    for _,bag in ipairs(bags or {}) do
        local row={bag=bag,game=0,seen=0,wait=0,glow=0}
        for slot=1,slots(bag) do
            local state=decide(bag,slot)
            if state~="off" then row.game=row.game+1 end
            if state=="seen" then row.seen=row.seen+1
            elseif state=="wait" then row.wait=row.wait+1
            elseif state=="on" then row.glow=row.glow+1 end
        end
        local audit=B.GlowAudit({bag})
        row.lit,row.unauthorized,row.regions,row.list=audit.lit,audit.unauthorized,audit.regions,audit.list
        list[#list+1]=row
    end
    return list
end
-- Animações tocando agora entre as casas (o autoteste exige zero com a bolsa parada: nada repete sem pedido).
function B.Animating()
    local n=0
    for _,pool in pairs(st.pool) do
        for _,button in ipairs(pool) do
            for _,key in ipairs({"newitemglowAnim","flashAnim"}) do
                local group=button[key]
                if group and group:IsPlaying() then n=n+1 end
            end
        end
    end
    return n
end

-- Cria o que falta (fora de combate). parent: o quadro rolável da grade. onEnter/onLeave(bag, slot, button): ganchos
-- posteriores (HookScript) para a seleção da janela; o script do template roda antes, intacto.
function B.Prime(parent,hooks)
    if combat() or not parent or not G("CreateFrame") then return false end
    st.parent=parent
    st.hooks=hooks or st.hooks
    local api=addon.BagAPI
    for _,bag in ipairs(api and api.BagIDs() or {0,1,2,3,4,5}) do
        local holder=st.holders[bag]
        if not holder then
            holder=CreateFrame("Frame",nil,parent)
            holder:SetID(bag)
            holder:SetAllPoints(parent)
            st.holders[bag]=holder; st.pool[bag]={}
        end
        local pool=st.pool[bag]
        local need=math.max(slots(bag),B.CAPACITY[bag] or 0)
        for slot=#pool+1,need do
            local button=CreateFrame("ItemButton",nil,holder,B.TEMPLATE)
            button:SetID(slot)
            button:Hide()
            local bg=button:CreateTexture(nil,"BACKGROUND",nil,-7)
            bg:SetAllPoints(button); bg:SetColorTexture(.08,.07,.06,.9)
            local level=button:CreateFontString(nil,"OVERLAY","NumberFontNormalSmall")
            level:SetPoint("TOPLEFT",button,"TOPLEFT",2,-2); level:SetJustifyH("LEFT")
            local ring=button:CreateTexture(nil,"OVERLAY",nil,6)
            ring:SetAllPoints(button); ring:SetColorTexture(1,1,1,.12); ring:Hide()
            st.skins[button]={bg=bg,level=level,ring=ring}
            st.where[button]={bag=bag,slot=slot}
            -- 0.57.1: o template nasce com BattlepayItemTexture visível; nada de brilho sem a regra autorizar, também
            -- quando a casa aparece (abrir a janela, rolar) sem ser repintada.
            light(button,false)
            button:HookScript("OnShow",addon.Performance.Wrap("BagButtons.OnShow",function(self)
                quiet(self)
                if not st.lit[self] then light(self,false) end
            end))
            button:HookScript("OnEnter",addon.Performance.Wrap("BagButtons.OnEnter",function(self)
                local w=st.where[self]
                if w then B.Seen(w.bag,w.slot) end
                if st.hooks and st.hooks.enter and w then st.hooks.enter(w.bag,w.slot,self) end
            end))
            button:HookScript("OnLeave",addon.Performance.Wrap("BagButtons.OnLeave",function(self)
                local w=st.where[self]
                if st.hooks and st.hooks.leave and w then st.hooks.leave(w.bag,w.slot,self) end
            end))
            -- 0.58.0: depois do clique do template (usar, equipar, vender, arrastar), o gancho da janela vê o botão do mouse
            -- (Alt+clique fixa o item no painel de detalhe). Pós-gancho: nada do template muda, sem taint.
            button:HookScript("OnClick",addon.Performance.Wrap("BagButtons.OnClick",function(self,mouse)
                local w=st.where[self]
                if st.hooks and st.hooks.click and w then st.hooks.click(w.bag,w.slot,mouse,self) end
            end))
            pool[slot]=button
            st.count=st.count+1
        end
    end
    return true
end

-- Casas do personagem atual sem botão (o autoteste exige lista vazia).
function B.Missing()
    local list={}
    local api=addon.BagAPI
    for _,bag in ipairs(api and api.BagIDs() or {}) do
        for slot=1,slots(bag) do if not B.Button(bag,slot) then list[#list+1]=bag..":"..slot end end
    end
    return list
end

-- Lugar de uma casa na grade (unidades do quadro rolável, origem no alto). Em combate: false, nada muda.
function B.Place(bag,slot,x,y,size)
    local button=B.Button(bag,slot)
    if not button then return false end
    if combat() then return false end
    local scale=math.max(.2,size/B.NATIVE)
    button:SetScale(scale)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT",st.holders[bag],"TOPLEFT",x/scale,-y/scale)
    button:Show()
    st.placed[button]=true
    st.placements=st.placements+1
    return true
end
-- Começo de um layout: marca todas como livres; Finish esconde as que não foram postas. Fora de combate.
function B.Begin()
    if combat() then return false end
    for button in pairs(st.placed) do st.placed[button]=false end
    return true
end
function B.Finish()
    if combat() then return false end
    for bag,pool in pairs(st.pool) do
        for _,button in ipairs(pool) do
            if not st.placed[button] then button:Hide() end
        end
    end
    return true
end
function B.HideAll()
    if combat() then return false end
    for _,pool in pairs(st.pool) do for _,button in ipairs(pool) do button:Hide(); st.placed[button]=false end end
    return true
end

-- Pintura (também em combate): entry nil = casa vazia. options = { dim, selected, itemLevel, newItems, junkMark,
-- accent }. Só regiões do template e as texturas próprias.
function B.Paint(bag,slot,entry,options)
    local button=B.Button(bag,slot)
    if not button then return end
    options=options or {}
    local skin=st.skins[button]
    local item=entry and entry.item
    if item then
        skin.bg:SetColorTexture(.10,.08,.07,.92)
        if button.icon then button.icon:SetTexture(item.icon); button.icon:Show()
            local tone=entry.locked and .45 or 1; button.icon:SetVertexColor(tone,tone,tone,1) end
        if button.Count then
            local count=entry.count or 1
            if count>1 then button.Count:SetText(count>=1000 and (math.floor(count/1000).."k") or tostring(count)) end
            shown(button.Count,count>1)
        end
        if button.IconBorder then
            local q=item.quality or 1
            if q>=2 then
                local hex=addon.ItemQuality.Color(q)
                button.IconBorder:SetTexture("Interface\\Common\\WhiteIconFrame")
                button.IconBorder:SetVertexColor(rgb(hex))
            end
            shown(button.IconBorder,q>=2)
        end
        shown(button.JunkIcon,entry.junk==true and options.junkMark~=false)
        -- A foto pode ser de antes do mouse passar: o jogo decide se o item é novo agora, e o NerdWow se já foi visto.
        local state,key=decide(bag,slot)
        if state~="off" and st.open then st.seen[button]=key or true end
        -- 0.57.1: a casa fica registrada para B.Recheck (marca do jogo que muda, GUID que chega) repintar só ela.
        st.cells[button]={bag=bag,slot=slot,show=options.newItems~=false}
        if state=="wait" then
            if not st.pending[button] then st.guidTries=0 end
            st.pending[button]=true
        else st.pending[button]=nil end
        -- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): o brilho do template (newitemglowAnim) repete sem fim e
        -- redesenha a casa a cada quadro; ele nunca toca. O item novo pisca uma vez por abertura (flashAnim, que não
        -- repete). NewItemTexture nasce com alfa 0 no template e só newitemglowAnim o acenderia: o que se vê é o piscar.
        light(button,state=="on" and options.newItems~=false)
        if state=="wait" then watchGuids() end
        -- Nível no canto de cima e pilha no de baixo dividem a mesma largura: com pilha, o nível sai.
        local stacked=(entry.count or 1)>1
        local level=not stacked and options.itemLevel~=false and entry.level and (item.classID==2 or item.classID==4) and tostring(entry.level) or ""
        skin.level:SetText(level); shown(skin.level,level~="")
    else
        skin.bg:SetColorTexture(.08,.07,.06,.35)
        if button.icon then button.icon:SetTexture(nil); button.icon:Hide() end
        shown(button.Count,false); shown(button.IconBorder,false); shown(button.JunkIcon,false)
        st.cells[button]=nil; st.pending[button]=nil
        light(button,false)
        skin.level:SetText(""); skin.level:Hide()
    end
    shown(button.searchOverlay,options.dim==true)
    if options.selected then
        skin.ring:SetColorTexture(1,1,1,.16); skin.ring:Show()
    else skin.ring:Hide() end
end
-- Só o anel de seleção (também em combate): passar o mouse não repinta nem reancora a casa.
function B.Select(bag,slot,selected)
    local button=B.Button(bag,slot)
    local skin=button and st.skins[button]
    if not skin then return end
    if selected then skin.ring:SetColorTexture(1,1,1,.16); skin.ring:Show() else skin.ring:Hide() end
end
-- Ícone visível da casa (auditoria do autoteste: toda casa ocupada tem ícone).
function B.Icon(bag,slot) local b=B.Button(bag,slot); return b and b.icon end
