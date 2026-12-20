local _,addon=...
-- Casas seguras das bolsas do personagem atual na aba Bolsas (0.53.0; Dev/Bolsa-e-Comércio.md, "Botões seguros").
-- Cada casa é um ContainerFrameItemButtonTemplate do jogo: o clique direito usa, equipa ou vende; arrastar, Shift+clique
-- (link) e Ctrl+clique (provador) são do próprio template. Regras (as mesmas da bolsa de antes):
--   * suporte com SetID(bagID) e botão com SetID(slot); nenhum campo Lua é gravado no botão (o que o NerdWow guarda de
--     cada botão fica em tabelas daqui, fora dele) e nenhum método do template é chamado;
--   * os botões nascem fora de combate, num pool que cobre a capacidade máxima de cada bolsa (B.CAPACITY), e nunca são
--     recriados nem reancorados em combate: Place recusa e devolve false (o layout espera o fim do combate);
--   * a aparência muda só pelas regiões do template (icon, Count, IconBorder, JunkIcon, NewItemTexture, searchOverlay)
--     e por texturas próprias guardadas aqui.
local B={TEMPLATE="ContainerFrameItemButtonTemplate",NATIVE=37}
addon.BagButtons=B
-- Maior bolsa do 12.x: 38 espaços; mochila com o autenticador: 24.
B.CAPACITY={[0]=24,[1]=38,[2]=38,[3]=38,[4]=38,[5]=38}
local st={holders={},pool={},skins={},where={},placed={},flashed={},seen={},count=0,placements=0}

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
-- Itens novos (0.56.3; Dev/Bolsa-e-Comércio.md, "Itens novos"). A marca de item novo é do jogo (C_NewItems) e vale
-- entre sessões; o NerdWow não guarda nada próprio. Como a bolsa da Blizzard: passar o mouse sobre um item novo o
-- marca como visto (RemoveNewItem daquela casa) e fechar a bolsa marca todos os itens novos vistos naquela abertura.
-- Só com a bolsa do NerdWow ligada (BagWindow.Enabled): com a bolsa padrão, quem marca é a própria Blizzard.
-- C_NewItems não é protegida: funciona em combate, sem taint. A fonte pode ser trocada pelo autoteste (dados fictícios).
local GAME={
    IsNew=function(bag,slot)
        local api=G("C_NewItems")
        return api~=nil and type(api.IsNewItem)=="function" and api.IsNewItem(bag,slot)==true
    end,
    Remove=function(bag,slot)
        local api=G("C_NewItems")
        if api and type(api.RemoveNewItem)=="function" then api.RemoveNewItem(bag,slot) end
    end,
}
local function news() return st.news or GAME end
-- Troca a fonte dos itens novos ({IsNew(bag,slot), Remove(bag,slot)}); nil volta ao jogo.
function B.UseNewItems(source) st.news=source end
function B.NewItemsSource() return news() end
local function active()
    local window=addon.BagWindow
    return st.open==true and window~=nil and window.Enabled~=nil and window.Enabled()
end
local function unmark(button)
    if not button then return end
    shown(button.NewItemTexture,false)
    stopAnimation(button.flashAnim)
end
-- Nova abertura da bolsa: cada item novo volta a piscar uma vez (B.Paint).
function B.Opened()
    for button in pairs(st.flashed) do st.flashed[button]=nil end
    for button in pairs(st.seen) do st.seen[button]=nil end
    st.open=true
end
-- Passar o mouse sobre a casa (gancho OnEnter, também em combate): o item novo deixa de ser novo.
function B.Seen(bag,slot)
    if not active() then return false end
    local button=B.Button(bag,slot)
    if button then st.seen[button]=nil end
    local source=news()
    if not source.IsNew(bag,slot) then return false end
    source.Remove(bag,slot)
    unmark(button)
    return true
end
-- Fechar a bolsa: todos os itens novos vistos nesta abertura deixam de ser novos. Devolve quantos foram marcados.
function B.Closed()
    local marked=0
    if active() then
        local source=news()
        for button in pairs(st.seen) do
            local w=st.where[button]
            if w and source.IsNew(w.bag,w.slot) then source.Remove(w.bag,w.slot); marked=marked+1 end
            unmark(button)
        end
    end
    for button in pairs(st.seen) do st.seen[button]=nil end
    st.open=false
    return marked
end
-- Casas com item novo vistas nesta abertura (autoteste).
function B.SeenCount() local n=0; for _ in pairs(st.seen) do n=n+1 end; return n end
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
            button:HookScript("OnEnter",function(self)
                local w=st.where[self]
                if w then B.Seen(w.bag,w.slot) end
                if st.hooks and st.hooks.enter and w then st.hooks.enter(w.bag,w.slot,self) end
            end)
            button:HookScript("OnLeave",function(self)
                local w=st.where[self]
                if st.hooks and st.hooks.leave and w then st.hooks.leave(w.bag,w.slot,self) end
            end)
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
        -- A foto pode ser de antes do mouse passar: o jogo decide se o item ainda é novo.
        local fresh=entry.isNew==true and news().IsNew(bag,slot)
        if fresh and st.open then st.seen[button]=true end
        local isNew=fresh and options.newItems~=false
        shown(button.NewItemTexture,isNew)
        -- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): o brilho do template (newitemglowAnim) repete sem fim e
        -- redesenha a casa a cada quadro; ele nunca toca. O item novo pisca uma vez por abertura (flashAnim, que não
        -- repete) e fica marcado pela textura parada NewItemTexture.
        stopAnimation(button.newitemglowAnim)
        if button.flashAnim then
            if isNew and not st.flashed[button] then
                st.flashed[button]=true
                if not button.flashAnim:IsPlaying() then button.flashAnim:Play() end
            elseif not isNew then stopAnimation(button.flashAnim) end
        end
        -- Nível no canto de cima e pilha no de baixo dividem a mesma largura: com pilha, o nível sai.
        local stacked=(entry.count or 1)>1
        local level=not stacked and options.itemLevel~=false and entry.level and (item.classID==2 or item.classID==4) and tostring(entry.level) or ""
        skin.level:SetText(level); shown(skin.level,level~="")
    else
        skin.bg:SetColorTexture(.08,.07,.06,.35)
        if button.icon then button.icon:SetTexture(nil); button.icon:Hide() end
        shown(button.Count,false); shown(button.IconBorder,false); shown(button.JunkIcon,false); shown(button.NewItemTexture,false)
        stopAnimation(button.newitemglowAnim); stopAnimation(button.flashAnim)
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
