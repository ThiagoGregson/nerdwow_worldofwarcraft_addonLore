local _,addon=...
-- Janela Bolsas e profissões (0.53.0). Referência: Identidade/tela-1-jogo.html, .is-bags (section.chars.bags), abas tab-bag
-- e tab-item (nerdwow.js bgRenderBags, bgSum, bgRenderItems, bgItemHTML). Substitui a bolsa do jogo (Integration/
-- BagWindow.lua cuida dos atalhos, dos ganchos e das bolsas padrão escondidas) e a janela Itens da conta (aba Itens).
-- Regras:
--   * kit visual das janelas da conta (Integration/Window.lua, AccountControls e AccountComponents);
--   * as casas das bolsas do personagem atual são os botões seguros de Integration/BagButtons.lua: abrir, fechar, usar,
--     equipar, vender e arrastar funcionam em combate; o layout (âncoras) só muda fora de combate, e uma mudança que chega
--     em combate espera o fim dele, com aviso discreto;
--   * outros personagens, banco e Bando de Guerra fora da visita vêm das fotos do inventário da conta: só consulta, com aviso;
--   * Reunir e Vender lixo agem só por clique do jogador, um passo por clique (ou o lote que a própria API oferece);
--   * o que depende de partes que ainda não existem (Profissões, receitas, projetos, meta de estoque, correio, QR code)
--     aparece desativado com "Em breve", nunca com dado falso.
local UI={ROOT="NerdWowAccountItems"}
addon.BagsWindowUI=UI
local Kit=addon.Window.Kit
local S,M,BB=addon.ItemSearch,addon.BagsModel,addon.BagButtons
local PV,PA=addon.ProfessionsView,addon.ProfessionsAPI
local TITLE,PIECE="Bolsas e profissões","accountItems"
local st={tab="bags",query="",owner=nil,place="bags",exp=nil,itemWho="all",itemState="all",offset=0,focus=1,keyboard=false,
    controls={},rows={},suggestions={},suggestion=1,scroll=0,generation=0,tooltipOpen=nil,waitingIDs={},refreshes=0,skipped=0}
st.prof=PV.New()
local ui={}
local WARBAND_ICON="Interface\\Icons\\Achievement_GuildPerk_MobileBanking"
local BAG_ICON="Interface\\Icons\\INV_Misc_Bag_08"
local BAG_TITLES={[0]="Mochila",[5]="Bolsa de reagentes"}
-- Altura mínima do corpo (px do mockup): busca, três linhas de filtros, a grade e o resumo com as ações. Menor que isso,
-- a página rola (Window.Render, minBody).
UI.MIN_BODY=610
-- Intervalo mínimo entre redesenhos pedidos por eventos das bolsas (s).
UI.EVENT_GAP=.2

local function G(name) return rawget(_G,name) end
-- simulated: combate simulado do autoteste (sem combate real), pelo mesmo caminho do combate de verdade.
local function combat()
    if st.simulated then return true end
    local f=G("InCombatLockdown"); return f~=nil and f()==true
end
local function read(key) return st.settings and st.settings.Read(key) end
local function speak(value) addon.Window.SpeakFocus(read("orgSpeak"),value) end
-- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): com a Noto Sans ainda carregando, cada evento da bolsa redesenhava,
-- errava com font_pending e gravava o erro com pilha (vários por quadro). Agora a espera é um estado: o primeiro
-- font_pending arma UMA nova tentativa no próximo aviso de carga da FontAPI; enquanto espera, nada redesenha nem grava.
-- Passado o limite de tentativas, o erro é registrado uma vez (nunca silenciado) e a bolsa para de tentar até reabrir.
UI.FONT_RETRIES=3
local function pendingFont(fault)
    return type(fault)=="table" and fault.message=="font_pending" or fault=="font_pending"
end
local function safe(fn,...)
    if st.fontWait then return false end
    local ok,fault=addon.DiagnosticAPI.Try(fn,...)
    if ok then
        if st.fontTries and st.fontTries>0 then st.fontTries=0 end
        return true
    end
    if not pendingFont(fault) then
        addon.DiagnosticAPI.Record("interface","bags_window_failed",fault,{stage="bags"})
        return false
    end
    st.fontTries=(st.fontTries or 0)+1
    st.fontWaits=(st.fontWaits or 0)+1
    if st.fontTries>UI.FONT_RETRIES then
        st.fontWait="limit"
        addon.DiagnosticAPI.Record("interface","bags_font_pending_limit",fault,{stage="bags",tries=st.fontTries-1})
        return false
    end
    st.fontWait="font"
    addon.FontAPI.Watch(function()
        addon.FontAPI.Watch(nil,"bagsFont")
        if st.fontWait~="font" then return end
        st.fontWait=nil
        if UI.IsShown() then safe(UI.Layout) else st.layoutDone=false end
    end,"bagsFont")
    return false
end
-- Estado da espera pela fonte (autoteste e testes): nil, "font" ou "limit"; tentativas seguidas e esperas no total.
function UI.FontWait() return st.fontWait,st.fontTries or 0,st.fontWaits or 0 end
local function api() return addon.AccountInventoryAPI end
local function count(n) local f=G("BreakUpLargeNumbers"); return f and f(n) or tostring(n) end
local function money(copper)
    copper=math.max(0,math.floor(copper or 0))
    local gold,silver,bronze=math.floor(copper/10000),math.floor(copper/100)%100,copper%100
    if gold>0 then return count(gold).." po "..silver.." pp" end
    if silver>0 then return silver.." pp "..bronze.." pc" end
    return bronze.." pc"
end

local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)
local parts=Kit.AccountComponents(st,ui,button,fit,label,panel)

-- Dados ---------------------------------------------------------------------------------------------------------------
local function me()
    if st.fixture then return st.fixture.me end
    local a=api(); return a and a.Me() or nil
end
local function characters()
    if st.fixture then return st.fixture.chars end
    local list={}
    local mine=me()
    for _,c in ipairs(api() and api().Characters() or {}) do list[#list+1]=c end
    table.sort(list,function(a,b)
        if mine and (a.guid==mine.guid)~=(b.guid==mine.guid) then return a.guid==mine.guid end
        return (a.name or "")<(b.name or "")
    end)
    return list
end
local function info(itemString)
    if st.fixture then return st.fixture.info[itemString] or {pending=true} end
    local data=api().Info(itemString)
    -- 0.55.0: item ainda sem dados que a janela mostra; só a chegada dele (GET_ITEM_INFO_RECEIVED) pede redesenho.
    if data and data.pending and data.itemID and not data.failed then st.waitingIDs[data.itemID]=true end
    return data
end
local function holdings()
    if st.fixture then return st.fixture.tabs end
    if st.holdCache then return st.holdCache end
    local out={}
    local store=api() and api().Store()
    if store then store.Each(function(h) out[#out+1]=h end) end
    st.holdCache=out
    return out
end
local function charOf(guid) for _,c in ipairs(characters()) do if c.guid==guid then return c end end end
local function ownerName(holder)
    if holder.kind=="warband" then return "Bando de Guerra" end
    if holder.kind=="guild" then
        if st.fixture then return st.fixture.guildName or "Guilda" end
        return api() and api().OwnerName(holder) or "Guilda"
    end
    local c=charOf(holder.owner)
    return c and c.name or "?"
end
local function vocab()
    local chars={}
    for _,c in ipairs(characters()) do chars[#chars+1]={key=c.guid,name=c.name,description=c.realm or ""} end
    return {chars=chars}
end

-- Rastreio (lista compacta de IDs nas Configurações da conta).
local function trackedSet()
    local set,n={},0
    for id in tostring(read("invTracked") or ""):gmatch("%d+") do set[tonumber(id)]=true; n=n+1 end
    return set,n
end
local function toggleTrack(itemID)
    if not itemID or not st.settings then return end
    if st.fixture then st.fixtureTracked=st.fixtureTracked or {}; st.fixtureTracked[itemID]=not st.fixtureTracked[itemID] or nil; UI.Refresh(); return end
    local set=trackedSet()
    set[itemID]=not set[itemID] or nil
    local ids={}
    for id in pairs(set) do ids[#ids+1]=id end
    table.sort(ids)
    st.settings.Set("invTracked",table.concat(ids,","))
end
local function isTracked(itemID)
    if st.fixture then return (st.fixture.tracked and st.fixture.tracked[itemID] or st.fixtureTracked and st.fixtureTracked[itemID])==true end
    return trackedSet()[itemID]==true
end
local function trackedCount()
    if st.fixture then local n=0; for _ in pairs(st.fixture.tracked or {}) do n=n+1 end; for _ in pairs(st.fixtureTracked or {}) do n=n+1 end; return n end
    local _,n=trackedSet(); return n
end

-- Bolsas do personagem atual pela API de contêineres (casas seguras).
local function liveBlocks(fresh)
    if st.fixture then return st.fixture.live end
    if st.liveCache and not fresh then return st.liveCache end
    local bag=addon.BagAPI
    if not bag or not bag.Available() then return nil end
    local raw=bag.Read()
    -- 0.56.4: leitura completa das bolsas: os itens vistos que saíram delas são esquecidos (NewItemsAPI.Prune).
    if raw and addon.NewItemsAPI then addon.NewItemsAPI.Prune() end
    local model=raw and addon.Bag.Snapshot(raw)
    if not model then return nil end
    local blocks,by={},{}
    for _,b in ipairs(model.bags) do
        local block={key="bag:"..b.id,title=b.name or BAG_TITLES[b.id] or ("Bolsa "..b.id),icon=b.icon,size=b.size,bag=b.id,cells={}}
        blocks[#blocks+1]=block; by[b.id]=block
    end
    local A=addon.AccountInventory
    for _,item in ipairs(model.items) do
        local block=by[item.bag]
        if block then
            local data=item.link and info(A.ItemString(item.link)) or nil
            if not data or data.pending or not data.name then
                data={itemID=item.itemID,name=item.name,icon=item.icon,quality=item.quality,classID=item.classID,link=item.link,pending=data and data.pending}
            end
            block.cells[item.slot]={item=data,count=item.count,bag=item.bag,slot=item.slot,junk=item.junk,
                value=(item.sellPrice or 0)*(item.count or 1),isNew=item.isNew,locked=item.locked,level=item.level,link=item.link}
        end
    end
    st.liveCache=blocks
    return blocks
end

local function placeTitle(place,tab)
    if place=="bags" then return tab==2 and "Bolsa de reagentes" or "Bolsas" end
    if place=="bank" then return "Banco · aba "..tab end
    return "Aba "..tab.." · Bando de Guerra"
end
-- Blocos de um dono num lugar; devolve blocos, casas seguras (bool) e se a foto é ao vivo.
local function blocksFor(owner,place)
    local mine=me()
    if place=="bags" and mine and owner==mine.guid then
        local blocks=liveBlocks()
        if blocks then return blocks,not st.fixture,true end
    end
    local list={}
    for _,h in ipairs(holdings()) do
        if place=="warband" then if h.kind=="warband" then list[#list+1]=h end
        elseif h.kind=="char" and h.owner==owner and h.place==place then list[#list+1]=h end
    end
    local live=not st.fixture and api() and api().BankOpen() and (place=="warband" or mine and owner==mine.guid)
    return M.FromPhotos(list,info,function(tab) return placeTitle(place,tab) end),false,live==true
end

local function holderOf(entry,owner,place)
    if entry.holder then
        entry.holder.ownerName=entry.holder.ownerName or ownerName(entry.holder)
        return entry.holder
    end
    return {kind=place=="warband" and "warband" or "char",owner=owner,place=place,tab=entry.bag==5 and 2 or 1,ownerName=ownerName({kind="char",owner=owner})}
end

-- Aba Bolsas: estado calculado ----------------------------------------------------------------------------------------
local function refreshBags()
    local chars=characters()
    local mine=me()
    if not st.owner then st.owner=mine and mine.guid or (chars[1] and chars[1].guid) or "all" end
    local tree,err=S.Parse(st.query or "",vocab())
    st.error=err and err.message or nil
    local function hitFor(owner,place,useExp)
        return function(entry)
            if not tree then return false end
            if useExp and st.exp~=nil and M.Exp(entry)~=st.exp then return false end
            return S.Match(tree,entry.item,holderOf(entry,owner,place))~=false
        end
    end
    local owners={}
    if st.place=="warband" then owners={"warband"}
    elseif st.owner=="all" then for _,c in ipairs(chars) do owners[#owners+1]=c.guid end
    else owners={st.owner} end
    local view={mode=read("bagView") or "bag",sort=read("bagSort") or "pos",empty=read("bagEmpty")~=false,
        oneTitle=st.place=="bank" and "Banco combinado" or st.place=="warband" and "Bando de Guerra" or "Bolsas combinadas"}
    st.layouts,st.entries={},{}
    local hits,total,used,capacity,junk=0,0,0,0,{stacks=0,count=0,value=0}
    local types,exps={},{}
    for _,owner in ipairs(owners) do
        local blocks,secure,live=blocksFor(owner,st.place)
        view.hit=hitFor(owner,st.place,false)
        view.exp=st.exp
        local layout=M.Layout(blocks,view)
        layout.owner,layout.secure,layout.live,layout.blocks=owner,secure,live,blocks
        layout.char=owner~="warband" and charOf(owner) or nil
        st.layouts[#st.layouts+1]=layout
        hits,total,used=hits+layout.hits,total+layout.total,used+layout.used
        if capacity and layout.capacity then capacity=capacity+layout.capacity else capacity=nil end
        for k,v in pairs(layout.types) do types[k]=(types[k] or 0)+v end
        for k,v in pairs(layout.exps) do exps[k]=(exps[k] or 0)+v end
        for _,e in ipairs(layout.entries) do e.owner=owner; st.entries[#st.entries+1]=e end
        if secure or (st.fixture and owner==(mine and mine.guid) and st.place=="bags") then
            local j=layout.junk
            junk.stacks,junk.count,junk.value=junk.stacks+j.stacks,junk.count+j.count,junk.value+j.value
        end
    end
    st.summary={hits=hits,total=total,used=used,capacity=capacity,types=types,exps=exps,junk=junk}
    -- Contagens dos filtros: personagens (no lugar), lugares (do dono escolhido) e expansões (com a busca, sem o filtro).
    st.whoCounts,st.placeCounts={},{}
    local function hitsOf(owner,place)
        local blocks=blocksFor(owner,place)
        local n=0
        local fn=hitFor(owner,place,true)
        for _,b in ipairs(blocks) do for _,e in pairs(b.cells) do if e and fn(e) then n=n+1 end end end
        return n
    end
    local allCount=0
    local wherePlace=st.place=="warband" and "bags" or st.place
    for _,c in ipairs(chars) do local n=hitsOf(c.guid,wherePlace); st.whoCounts[c.guid]=n; allCount=allCount+n end
    st.whoCounts.all=allCount
    for _,p in ipairs(M.PLACES) do
        if p.key=="warband" then st.placeCounts.warband=hitsOf("warband","warband")
        elseif st.owner=="all" then
            local n=0; for _,c in ipairs(chars) do n=n+hitsOf(c.guid,p.key) end; st.placeCounts[p.key]=n
        else st.placeCounts[p.key]=hitsOf(st.owner,p.key) end
    end
    st.expCounts,st.expTotal={},0
    do
        local counts,totalExp={},0
        for _,layout in ipairs(st.layouts) do
            local c,t=M.ExpCounts(layout.entries,hitFor(layout.owner,st.place,false))
            for k,v in pairs(c) do counts[k]=(counts[k] or 0)+v end
            totalExp=totalExp+t
        end
        st.expCounts,st.expTotal=counts,totalExp
    end
    -- Seleção estável: a mesma entrada, senão a primeira que bate com a busca.
    local found
    for _,e in ipairs(st.entries) do if e==st.selectedEntry then found=e end end
    if not found and st.selectedKey then
        for _,e in ipairs(st.entries) do
            local key=(e.bag and e.slot) and (e.owner.."|"..e.bag..":"..e.slot) or nil
            if key==st.selectedKey then found=e end
        end
    end
    if not found then
        for _,layout in ipairs(st.layouts) do
            for _,section in ipairs(layout.sections) do
                for _,cell in ipairs(section.cells) do if not found and cell.entry and cell.hit then found=cell.entry end end
            end
        end
    end
    st.selectedEntry=found
    st.selectedKey=found and found.bag and found.slot and (found.owner.."|"..found.bag..":"..found.slot) or nil
end

-- Aba Itens: estado calculado -----------------------------------------------------------------------------------------
local ITEM_STATES={{key="all",name="Todos"},{key="ap",name="Aparências novas",icon="icon_n_eye"},{key="rc",name="Para receitas"},
    {key="pj",name="Para projetos",soon=true},{key="track",name="Rastreados",icon="icon_i_nd_star"},{key="miss",name="Em falta"},
    {key="junk",name="Lixo"}}
local ITEM_SORTS={{key="type",name="Por tipo"},{key="name",name="Nome"},{key="total",name="Quantidade na conta"},
    {key="q",name="Qualidade"},{key="exp",name="Expansão"}}
local function itemSort() local v=read("invSort"); for _,s in ipairs(ITEM_SORTS) do if s.key==v then return s end end; return ITEM_SORTS[1] end
local function groups()
    if st.fixture then
        st.fixtureGroups=st.fixtureGroups or S.Group(holdings(),info,ownerName)
        return st.fixtureGroups
    end
    return api() and api().Groups() or {}
end
local function demandOf(id) return st.profModel and st.profModel.demand[id] end
-- Itens usa somente contagem, uso dos materiais e demanda rastreada. A conclusão
-- de outro cálculo com esses dados iguais não exige repintar a lista.
local function sameItemDemand(a,b)
    if not a or not b or a.count~=b.count then return false end
    for id in pairs(a.usage) do if not b.usage[id] then return false end end
    for id in pairs(b.usage) do if not a.usage[id] then return false end end
    for id,demand in pairs(a.demand) do
        local other=b.demand[id]
        if not other or demand.need~=other.need or demand.missing~=other.missing or demand.alternative~=other.alternative then return false end
        for key,title in pairs(demand.recipes) do if other.recipes[key]~=title then return false end end
        for key in pairs(other.recipes) do if demand.recipes[key]==nil then return false end end
    end
    for id in pairs(b.demand) do if not a.demand[id] then return false end end
    return true
end
local function stateOf(row,key)
    if key=="all" then return not row.missingOnly end
    if key=="ap" then return not row.missingOnly and row.item.appearance=="faltando" end
    if key=="track" then return not row.missingOnly and isTracked(row.item.itemID) end
    if key=="junk" then return not row.missingOnly and row.item.quality==0 end
    local demand=demandOf(row.item.itemID)
    if key=="rc" then return st.profModel~=nil and st.profModel.usage[row.item.itemID]==true end
    if key=="miss" then return demand~=nil and demand.missing>0 end
    return false
end
local function holds(row,who)
    if who=="all" then return true end
    for _,h in ipairs(row.all or row.holders) do
        if who=="warband" and h.kind=="warband" or h.kind=="char" and h.owner==who then return true end
    end
    return false
end
local function refreshItems()
    local tree,err=S.Parse(st.query or "",vocab())
    st.error=err and err.message or nil
    local rows=tree and S.Run(tree,groups()) or {}
    if tree and st.profModel and st.itemWho=="all" then
        local owned={}; for _,record in ipairs(groups()) do owned[record.item.itemID or record.key]=true end
        for id in pairs(st.profModel.usage) do
            if not owned[id] then
                local item=info(tostring(id)); item.itemID=item.itemID or id
                if S.Match(tree,item,{})==true then rows[#rows+1]={key=tostring(id),item=item,holders={},all={},total=0,missingOnly=true} end
            end
        end
    end
    st.itemWhoCounts={all=0,warband=0}
    for _,c in ipairs(characters()) do st.itemWhoCounts[c.guid]=0 end
    for _,row in ipairs(rows) do
        if not row.missingOnly then st.itemWhoCounts.all=st.itemWhoCounts.all+1 end
        local seen={}
        for _,h in ipairs(row.all or row.holders) do
            local key=h.kind=="warband" and "warband" or h.kind=="char" and h.owner or nil
            if key and not seen[key] and st.itemWhoCounts[key] then seen[key]=true; st.itemWhoCounts[key]=st.itemWhoCounts[key]+1 end
        end
    end
    local mine={}
    for _,row in ipairs(rows) do if holds(row,st.itemWho) then mine[#mine+1]=row end end
    st.itemStateCounts={}
    for _,s in ipairs(ITEM_STATES) do
        if not s.soon then
            local n=0; for _,row in ipairs(mine) do if stateOf(row,s.key) then n=n+1 end end
            st.itemStateCounts[s.key]=n
        end
    end
    local list={}
    for _,row in ipairs(mine) do if stateOf(row,st.itemState) then list[#list+1]=row end end
    local by=itemSort().key
    local TYPE={}
    for i,k in ipairs(M.TYPE_ORDER) do TYPE[k]=i end
    table.sort(list,function(a,b)
        local na,nb=S.Fold(a.item.name or ""),S.Fold(b.item.name or "")
        if by=="type" then
            local x,y=TYPE[S.Type(a.item) or "diversos"] or 99,TYPE[S.Type(b.item) or "diversos"] or 99
            if x~=y then return x<y end
            if (a.item.quality or 1)~=(b.item.quality or 1) then return (a.item.quality or 1)>(b.item.quality or 1) end
        elseif by=="total" and a.total~=b.total then return a.total>b.total
        elseif by=="q" and (a.item.quality or 1)~=(b.item.quality or 1) then return (a.item.quality or 1)>(b.item.quality or 1)
        elseif by=="exp" and (a.item.expansion or 99)~=(b.item.expansion or 99) then return (a.item.expansion or 99)<(b.item.expansion or 99) end
        if na~=nb then return na<nb end
        return tostring(a.key)<tostring(b.key)
    end)
    st.rows=list
    local found
    for i,row in ipairs(list) do if row.key==st.itemKey then found=i end end
    st.selected=found or (list[1] and 1 or nil)
    st.itemKey=st.selected and list[st.selected].key or nil
    -- A lista rolada pela roda fica onde está num Refresh (evento); só sai do fim quando a lista encolheu.
    st.offset=math.max(0,math.min(st.offset,math.max(0,#list-(st.visible or 1))))
    st.suggestions=S.Suggest(st.query,vocab()) or {}
end

-- Casas da grade (consulta) --------------------------------------------------------------------------------------------
-- Declarado à frente: as casas usam o seletor por permanência definido mais abaixo (com o temporizador e o Alt).
local dwellPick
local function cellButton(index)
    ui.cells=ui.cells or {}
    local c=ui.cells[index]
    if c then return c end
    c=CreateFrame("Button",nil,ui.gridContent)
    c.bg=c:CreateTexture(nil,"BACKGROUND",nil,-6)
    c.icon=c:CreateTexture(nil,"ARTWORK")
    c.border=c:CreateTexture(nil,"OVERLAY",nil,1)
    c.count=Kit.label(c,"OVERLAY"); c.count:SetWordWrap(false)
    c.dim=c:CreateTexture(nil,"OVERLAY",nil,3)
    c.ring=c:CreateTexture(nil,"OVERLAY",nil,4)
    c.bg:SetAllPoints(c); c.icon:SetPoint("TOPLEFT",c,"TOPLEFT",1,-1); c.icon:SetPoint("BOTTOMRIGHT",c,"BOTTOMRIGHT",-1,1)
    c.border:SetAllPoints(c); c.dim:SetAllPoints(c); c.ring:SetAllPoints(c)
    c.dim:SetColorTexture(0,0,0,.62); c.ring:SetColorTexture(1,1,1,.16)
    c.count:SetPoint("BOTTOMRIGHT",c,"BOTTOMRIGHT",-2,2); c.count:SetJustifyH("RIGHT")
    -- 0.58.0: casa de consulta com o detalhe por permanência (clique escolhe, Alt+clique fixa, parar o mouse escolhe).
    local function apply(entry) return function()
        if combat() or not entry then return end
        st.selectedEntry=entry
        st.selectedKey=nil
        UI.Render()
    end end
    c:SetScript("OnClick",function(self)
        if combat() or not self.entry then return end
        local pick=dwellPick(self.entry,apply(self.entry))
        pick()
    end)
    c:SetScript("OnEnter",function(self)
        if self.entry and not combat() then st.dwell.Enter(self.entry,apply(self.entry)) end
        local tip=G("GameTooltip")
        if not tip or not self.entry then return end
        tip:SetOwner(self,"ANCHOR_RIGHT")
        local item=self.entry.item
        if not st.fixture and item.link and tip.SetHyperlink then tip:SetHyperlink(item.link)
        else tip:SetText(item.name or "?",1,1,1) end
        tip:AddLine(self.note or "Só consulta: as ações ficam no lugar do item.",.7,.7,.7,true)
        tip:Show()
    end)
    c:SetScript("OnLeave",function(self)
        st.dwell.Leave(self.entry)
        local tip=G("GameTooltip"); if tip and tip:IsOwned(self) then tip:Hide() end
    end)
    ui.cells[index]=c
    return c
end
local function gridText(index)
    ui.gridTexts=ui.gridTexts or {}
    local fs=ui.gridTexts[index]
    if not fs then fs=Kit.label(ui.gridContent,"OVERLAY"); fs:SetWordWrap(false); ui.gridTexts[index]=fs end
    return fs
end
local function gridIcon(index)
    ui.gridIcons=ui.gridIcons or {}
    local t=ui.gridIcons[index]
    if not t then t=ui.gridContent:CreateTexture(nil,"ARTWORK"); ui.gridIcons[index]=t end
    return t
end

local function rgb(hex) return Kit.rgb(hex) end
local function qualityColor(q) return addon.ItemQuality.Color(q or 1,"ffffff") end

-- Detalhe por permanência do mouse (0.58.0; Interface/Dwell.lua): nas casas e nas linhas com painel de detalhe, o item só
-- vira o selecionado depois que o mouse fica parado sobre ele pelo tempo de detailDwell (padrão 0,6 s). Passar a caminho
-- do painel não troca o item (antes, a casa segura trocava em 0,15 s e só as das bordas deixavam chegar ao painel).
-- Alt+clique fixa o item no painel; Alt+clique no mesmo desfaz. O temporizador (C_Timer.NewTimer) só existe com o mouse
-- sobre a casa: sair o cancela. A dica do jogo continua imediata (é do template ou do OnEnter da casa).
local function dwellTimer(seconds,callback)
    local timer=G("C_Timer")
    if timer and timer.NewTimer then return addon.Performance.Timer("BagsWindow.NewTimer",timer.NewTimer,seconds,callback) end
    -- Sem NewTimer, After sem cancelamento: o seletor ignora o disparo de uma espera que já acabou.
    if timer and timer.After then addon.Performance.Timer("BagsWindow.After",timer.After,seconds,callback) end
    return {}
end
local PINNED
local function altDown() local f=G("IsAltKeyDown"); return f~=nil and f()==true end
st.dwell=addon.Dwell.New({timer=dwellTimer,delay=function() return read("detailDwell") end,
    select=function(_,apply,reason)
        if reason=="unpin" then if ui.root and ui.root:IsShown() then UI.Render() end; return end
        if type(apply)=="function" then safe(apply) end
    end})
-- Linha ou casa com painel de detalhe: o clique escolhe na hora, Alt+clique fixa, parar o mouse escolhe depois do tempo.
-- Devolve a ação do clique e a do mouse (on: entrou; falso: saiu).
function dwellPick(key,apply)
    return function() if altDown() then st.dwell.Pin(key,apply) else st.dwell.Click(key,apply) end end,
        function(on) if on then st.dwell.Enter(key,apply) else st.dwell.Leave(key) end end
end
UI.DwellPick=dwellPick
-- Marca do item fixado no estado do painel de detalhe.
PINNED="fixado · Alt+clique solta"
-- Item fixado no painel (chave do seletor) ou nil.
function UI.Pinned() return (st.dwell.Pinned()) end

-- Seleção pela casa segura sob o ponteiro (o clique é do template: usar, equipar, vender, arrastar; Alt+clique fixa).
local function secureKey(bag,slot)
    local mine=me()
    return mine and (mine.guid.."|"..bag..":"..slot),mine
end
local function secureApply(bag,slot)
    return function()
        if combat() or st.tab~="bags" or not ui.root or not ui.root:IsShown() then return end
        local key,mine=secureKey(bag,slot)
        if not key or key==st.selectedKey then return end
        st.selectedKey,st.selectedEntry=key,nil
        for _,e in ipairs(st.entries or {}) do if e.bag==bag and e.slot==slot and e.owner==mine.guid then st.selectedEntry=e end end
        if st.selectedEntry then UI.Render() end
    end
end
local function hoverSecure(bag,slot)
    if combat() or st.tab~="bags" or not ui.root or not ui.root:IsShown() then return end
    local key=secureKey(bag,slot)
    if key then st.dwell.Enter(key,secureApply(bag,slot)) end
end
local function leaveSecure(bag,slot)
    local key=secureKey(bag,slot)
    st.dwell.Leave(key)
end
-- Gancho do clique (depois do template, que já usou, equipou ou vendeu): só Alt+clique esquerdo fixa.
local function clickSecure(bag,slot,mouse)
    if mouse~="LeftButton" or not altDown() or st.tab~="bags" or not ui.root or not ui.root:IsShown() then return end
    local key=secureKey(bag,slot)
    if key then st.dwell.Pin(key,secureApply(bag,slot)) end
end

-- Cabeçalho fixo da seção (0.56.3): quando o título de uma seção já saiu pelo alto da grade e as casas dela ainda estão
-- visíveis (bolsa mais alta que a parte visível: texto grande na janela mínima), o título fica preso no alto da grade
-- enquanto ela rola. Assim o jogador sempre sabe qual bolsa está vendo. Quadro comum, filho da grade (não das casas):
-- mostrar, esconder e trocar o texto valem também em combate, sem tocar nas casas seguras.
-- 0.58.0: o título fica preso até o fim da seção (qualquer pedaço dela à vista no alto). Na última faixa, mais baixa que
-- o cabeçalho, o título da seção seguinte empurra o fixo para cima; o recorte (ui.stickClip, quadro comum sem casas
-- seguras) corta a parte que sai pelo alto da grade. Antes, o fixo sumia quando restava menos que um cabeçalho da seção
-- e o título ficava escondido (bags_sticky_header no fim da rolagem da janela mínima).
local function updateStick()
    local stick,clip=ui.stick,ui.stickClip
    if not stick or not clip then return end
    local geo=st.stickGeom
    local scroll=st.scroll or 0
    local found
    if geo and scroll>.5 then
        for index,section in ipairs(st.gridSections or {}) do
            if section.top<scroll-.5 and section.bottom>scroll+.5 then found=index end
        end
    end
    st.stickIndex=found
    if not found then clip:Hide(); stick:Hide(); return end
    local section=st.gridSections[found]
    Kit.anchor(clip,ui.gridScroll,0,0,geo.w,geo.headH)
    Kit.anchor(stick,clip,0,math.min(0,section.bottom-scroll-geo.headH),geo.w,geo.headH)
    stick.bg:SetColorTexture(1,1,1,1)
    local r,g,b=rgb(st.theme and st.theme.cover2 or "1a1410"); stick.bg:SetVertexColor(r,g,b,.97)
    local tx=geo.inset
    if section.color then
        stick.icon:SetTexture(nil); stick.icon:SetColorTexture(1,1,1,1)
        local ir,ig,ib=rgb(section.color); stick.icon:SetVertexColor(ir,ig,ib,1)
        Kit.anchor(stick.icon,stick,geo.inset,geo.headH*.3,geo.headH*.42,geo.headH*.42); stick.icon:Show(); tx=geo.inset+geo.headH*.62
    elseif section.icon then
        if not tostring(section.icon):find("\\",1,true) and type(section.icon)=="string" then Kit.symbol(stick.icon,section.icon)
        else stick.icon:SetTexture(section.icon); stick.icon:SetTexCoord(.08,.92,.08,.92) end
        stick.icon:SetVertexColor(1,1,1,1)
        Kit.anchor(stick.icon,stick,geo.inset,geo.headH*.08,geo.headH*.84,geo.headH*.84); stick.icon:Show(); tx=geo.inset+geo.headH
    else stick.icon:Hide() end
    fit(stick.label,section.title,"winGroup",geo.w*.55,st.theme and st.theme.ink)
    Kit.anchor(stick.label,stick,tx,geo.headH*.12)
    clip:SetFrameLevel(ui.gridContent:GetFrameLevel()+40)
    stick:SetFrameLevel(clip:GetFrameLevel()+1)
    clip:Show(); stick:Show()
end

-- Grade ---------------------------------------------------------------------------------------------------------------
-- h: altura pedida (até o fim da parte visível do corpo); most (0.56.2): o máximo, a tela do corpo; view: a altura da
-- parte visível. Em Por bolsa (cada seção é uma bolsa), a grade cresce até o bloco da bolsa mais alta (título, casas e
-- espaçamento), sem passar da parte visível, para a última bolsa caber inteira no fim da rolagem; se a grade não cabe
-- abaixo dos controles (janela reduzida), a página rola até ela. Nos outros modos a seção é um grupo (Bolsa única é uma
-- seção só) e vale a altura pedida. Devolve a altura usada.
local function layoutGrid(x,y,w,h,most,view)
    local g=st.geometry
    local k=g.scale
    local cell=math.max(14,math.floor((read("bagSlotSize") or 100)/100*M.SIZE.default*13.2*k))
    -- 0.54.0: a casa cabe a pilha de três algarismos no papel winCount (escala única) com folga dos dois lados; sem isso,
    -- com texto grande, o número de uma casa invadia a vizinha.
    cell=math.max(cell,math.ceil(parts.measure("999","winCount")*1.7))
    local gap=math.max(2,math.floor(3*k))
    local inset=g.pad*.55
    local columns=math.max(1,math.floor((w-2*inset+gap)/(cell+gap)))
    local headH=g.group*1.35
    local tallest=0
    local byBag=(read("bagView") or "bag")=="bag"
    for _,layout in ipairs(byBag and st.layouts or {}) do
        for _,section in ipairs(layout.sections) do
            if #section.cells>0 or section.free then
                tallest=math.max(tallest,headH+math.ceil(#section.cells/columns)*(cell+gap)+gap*2)
            end
        end
    end
    if byBag and #st.layouts==1 then tallest=tallest+g.group*1.2 end
    st.gridTallest=byBag and tallest+2*inset or 0
    h=math.min(most or h,math.max(h,math.min(st.gridTallest,view or h)))
    Kit.anchor(ui.gridScroll,ui.win.body,x,y,w,h)
    ui.gridScroll:Show()
    ui.gridContent:SetWidth(w)
    st.gridTop,st.gridHeight=y,h
    local prefs={itemLevel=read("bagItemLevel")~=false,newItems=read("bagNewItems")~=false,junkMark=read("bagJunkMark")~=false}
    -- 0.54.0: a mesma grade (mesmas fotos de Refresh, mesma caixa, mesmas preferências) não é refeita: um Render pedido
    -- só pela seleção (passar o mouse) troca os anéis. Refresh cria st.layouts novo, o que invalida a marca.
    local stamp=table.concat({tostring(st.layouts),x,y,w,h,cell,tostring(prefs.itemLevel),tostring(prefs.newItems),
        tostring(prefs.junkMark),tostring(st.theme),tostring(BB.Ready())},"|")
    if st.gridStamp==stamp and st.cellList then
        for _,c in ipairs(st.cellList) do
            local selected=c.entry~=nil and c.entry==st.selectedEntry
            if c.secure then BB.Select(c.bag,c.slot,selected) else c.frame.ring:SetShown(selected) end
        end
        st.gridReused=(st.gridReused or 0)+1
        ui.win.bagCells=st.cellList
        updateStick()
        return h
    end
    st.gridStamp=stamp
    local cy=inset
    local nCell,nText,nIcon=0,0,0
    local secureUsed=false
    st.cellList={}
    st.gridLastHeader=nil
    st.gridSections={}
    st.stickGeom={headH=headH,inset=inset,w=w}
    if BB.Ready() then BB.Begin() end
    local function text(value,tx,ty,tw,role,color)
        nText=nText+1
        local fs=gridText(nText)
        fs:Show()
        fit(fs,value,role,tw,color)
        Kit.anchor(fs,ui.gridContent,tx,ty)
        return fs
    end
    local function icon(path,tx,ty,size,hex)
        nIcon=nIcon+1
        local t=gridIcon(nIcon)
        if path and not tostring(path):find("\\",1,true) and type(path)=="string" then Kit.symbol(t,path); t:SetVertexColor(1,1,1,1)
        elseif path then t:SetTexture(path); t:SetTexCoord(.08,.92,.08,.92); t:SetVertexColor(1,1,1,1)
        else t:SetColorTexture(1,1,1,1); local r,gg,b=rgb(hex or "ffffff"); t:SetVertexColor(r,gg,b,1) end
        Kit.anchor(t,ui.gridContent,tx,ty,size,size)
        t:Show()
        return t
    end
    for _,layout in ipairs(st.layouts) do
        local multi=#st.layouts>1
        if multi then
            local name=layout.owner=="warband" and "Bando de Guerra" or (layout.char and layout.char.name or "?")
            local color=layout.char and Kit.classColor(layout.char.class) or st.theme.ink
            icon(layout.owner=="warband" and WARBAND_ICON or Kit.classIcon(layout.char and layout.char.class),inset,cy,headH*.9)
            text(name,inset+headH,cy+headH*.08,w*.4,"winNav",color)
            local note=layout.capacity and ((layout.capacity-layout.used).." livres de "..layout.capacity) or (layout.used.." pilhas · só consulta")
            text(note,inset+headH+w*.42,cy+headH*.16,w*.5-2*inset,"winRowNote",st.theme.inkSoft)
            cy=cy+headH+gap
        end
        do
            for _,section in ipairs(layout.sections) do
                if #section.cells>0 or section.free then
                    local tx=inset
                    if section.color then icon(nil,inset,cy+headH*.3,headH*.42,section.color); tx=inset+headH*.62
                    elseif section.icon then icon(section.icon,inset,cy+headH*.08,headH*.84); tx=inset+headH end
                    local title=text(section.title,tx,cy+headH*.12,w*.55,"winGroup",st.theme.ink)
                    st.gridLastHeader=title
                    local entry={top=cy,title=section.title,icon=section.icon,color=section.color,label=title}
                    st.gridSections[#st.gridSections+1]=entry
                    text(section.note,tx+math.min(w*.55,title:GetWidth())+g.pad*.5,cy+headH*.14,w*.3,"winRowNote",st.theme.inkSoft)
                    cy=cy+headH
                    for i,c in ipairs(section.cells) do
                        local col=(i-1)%columns
                        local row=math.floor((i-1)/columns)
                        local cx,cyy=inset+col*(cell+gap),cy+row*(cell+gap)
                        local selected=c.entry~=nil and c.entry==st.selectedEntry
                        if layout.secure and c.bag and c.slot and BB.Button(c.bag,c.slot) then
                            BB.Place(c.bag,c.slot,cx,cyy,cell)
                            BB.Paint(c.bag,c.slot,c.entry,{dim=c.entry~=nil and not c.hit,selected=selected,itemLevel=prefs.itemLevel,newItems=prefs.newItems,junkMark=prefs.junkMark})
                            secureUsed=true
                            st.cellList[#st.cellList+1]={frame=BB.Button(c.bag,c.slot),icon=BB.Icon(c.bag,c.slot),filled=c.entry~=nil,secure=true,bag=c.bag,slot=c.slot,entry=c.entry}
                        else
                            nCell=nCell+1
                            local b=cellButton(nCell)
                            b.entry=c.entry
                            b.note=layout.live and "Banco aberto: use a janela do banco para mover." or "Só consulta: foto do inventário da conta."
                            Kit.anchor(b,ui.gridContent,cx,cyy,cell,cell)
                            b:Show()
                            local item=c.entry and c.entry.item
                            if item then
                                b.bg:SetColorTexture(.10,.08,.07,.92)
                                b.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark"); b.icon:SetTexCoord(.08,.92,.08,.92); b.icon:Show()
                                local q=item.quality or 1
                                b.border:SetColorTexture(1,1,1,1)
                                local r,gg,bb=rgb(qualityColor(q)); b.border:SetVertexColor(r,gg,bb,q>=2 and .35 or 0)
                                b.border:SetShown(q>=2)
                                local n=c.entry.count or 1
                                -- Contagem pelo tipógrafo da janela (escala física das fontes), como o resto do kit.
                                if n>1 and st.typeset then
                                    st.typeset.line(b.count,n>=1000 and (math.floor(n/1000).."k") or tostring(n),"winCount",st.theme and st.theme.ink)
                                    b.count:ClearAllPoints(); b.count:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",-2,2)
                                end
                                b.count:SetShown(n>1)
                                b.dim:SetShown(not c.hit)
                            else
                                b.bg:SetColorTexture(.08,.07,.06,.35)
                                b.icon:Hide(); b.border:Hide(); b.count:Hide(); b.dim:Hide()
                            end
                            b.ring:SetShown(selected)
                            b:EnableMouse(item~=nil)
                            st.cellList[#st.cellList+1]={frame=b,icon=b.icon,filled=item~=nil,entry=c.entry}
                        end
                    end
                    cy=cy+math.ceil(#section.cells/columns)*(cell+gap)+gap*2
                    entry.bottom=cy
                    st.gridLastBlock=headH+math.ceil(#section.cells/columns)*(cell+gap)+gap*2
                end
            end
        end
        if not multi then
            local note=layout.capacity and ((layout.capacity-layout.used).." espaços livres de "..layout.capacity)
                or (layout.used..(layout.used==1 and " pilha" or " pilhas").." · capacidade não registrada na foto")
            text(note,inset,cy,w-2*inset,"winRowNote",st.theme.inkSoft)
            cy=cy+g.group*1.2
        end
    end
    for i=nCell+1,#(ui.cells or {}) do ui.cells[i]:Hide(); ui.cells[i].entry=nil end
    for i=nText+1,#(ui.gridTexts or {}) do ui.gridTexts[i]:Hide() end
    for i=nIcon+1,#(ui.gridIcons or {}) do ui.gridIcons[i]:Hide() end
    if BB.Ready() then BB.Finish() end
    st.secureShown=secureUsed
    st.contentHeight=cy+inset
    ui.gridContent:SetHeight(math.max(h,st.contentHeight))
    st.scrollMax=math.max(0,st.contentHeight-h)
    st.scroll=math.min(st.scroll or 0,st.scrollMax)
    ui.gridScroll:SetVerticalScroll(st.scroll)
    ui.win.bagCells=st.cellList
    updateStick()
    return h
end

-- Barra empilhada (ocupação) e legenda que filtra. limit: base do painel; a legenda que não cabe nela fica de fora (a
-- barra continua com todas as cores; a busca tipo: e exp: segue filtrando).
local function stacked(segments,free,x,y,w,h,activeKey,pick,limit)
    local totalN=free or 0
    for _,s in ipairs(segments) do totalN=totalN+s.count end
    local cx=x
    local gapW=math.max(1,st.geometry.scale*2)
    local list={}
    for _,s in ipairs(segments) do list[#list+1]={s.count,s.color,1} end
    if free and free>0 then list[#list+1]={free,st.theme.metal,.28} end
    for i,s in ipairs(list) do
        local width=totalN>0 and (w-gapW*(#list-1))*s[1]/totalN or 0
        local t=object("bar")
        t:SetColorTexture(1,1,1,1); Kit.tint(t,s[2],s[3])
        Kit.anchor(t,ui.win.body,cx,y,math.max(1,width),h)
        t:Show()
        cx=cx+width+(i<#list and gapW or 0)
    end
    local g=st.geometry
    local lx,ly=x,y+h+g.rowGap*1.4
    for _,s in ipairs(segments) do
        local maxW=w*.48
        if lx>x and lx+maxW*.5>x+w then lx=x; ly=ly+g.chip+g.rowGap end
        if limit and ly+g.chip>limit then return ly-g.rowGap-y end
        lx=lx+parts.chip(s.name,s.count,lx,ly,maxW,g.chip,pick and function() pick(s.key) end,activeKey==s.key,s.color)
    end
    if free and free>0 then
        if lx>x and lx+w*.24>x+w then lx=x; ly=ly+g.chip+g.rowGap end
        if limit and ly+g.chip>limit then return ly-g.rowGap-y end
        lx=lx+parts.chip("Livres",free,lx,ly,w*.3,g.chip,nil,false)
    end
    return ly+g.chip-y
end

-- Acrescenta um termo no fim da busca (o texto continua sendo a verdade); accept troca a palavra em digitação.
-- Filtros salvos (0.54.0, de volta da janela Itens da conta): campo invFilters do perfil, no formato de
-- ItemSearch.EncodeSaved. Abrir, salvar e apagar só por clique do jogador.
local function savedList() return S.DecodeSaved(read("invFilters") or "") end
local function setSaved(list) if st.settings then st.settings.Set("invFilters",S.EncodeSaved(list)) end end
local function activeSaved()
    local query=S.Fold(st.query or "")
    if query:match("^%s*$") then return nil end
    for i,f in ipairs(savedList()) do if S.Fold(f.query)==query then return i,f end end
end
function UI.ApplySaved(index)
    local f=savedList()[index]
    if not f or combat() then return false end
    st.query,st.offset=f.query,0
    if ui.search then ui.search:SetText(f.query) end
    UI.Refresh()
    return true
end
function UI.FinishSave(name)
    name=(name or ""):match("^%s*(.-)%s*$")
    if name=="" or (st.query or ""):match("^%s*$") or combat() then return false end
    local list=savedList()
    local replaced=false
    for _,f in ipairs(list) do if f.name==name then f.query=st.query; replaced=true end end
    if not replaced then
        if #list>=S.SAVED_MAX then return false,"limit" end
        list[#list+1]={name=name,query=st.query}
    end
    setSaved(list)
    return true
end
function UI.DeleteSaved(index)
    local list=savedList()
    if not list[index] or combat() then return false end
    table.remove(list,index)
    setSaved(list)
    return true
end
-- Nome do filtro: janela de texto do jogo (StaticPopup), como o "Copiar link".
local function askSaveName()
    if not StaticPopup_Show or not StaticPopupDialogs then return end
    if not StaticPopupDialogs.NERDWOW_SAVE_FILTER then
        StaticPopupDialogs.NERDWOW_SAVE_FILTER={text="Nome do filtro (até "..S.SAVED_NAME.." letras)",button1=SAVE or "Salvar",
            button2=CANCEL or "Cancelar",hasEditBox=true,maxLetters=S.SAVED_NAME,timeout=0,whileDead=true,hideOnEscape=true,
            OnAccept=function(self)
                local edit=self.EditBox or self.editBox
                safe(UI.FinishSave,edit and edit:GetText() or "")
            end,
            EditBoxOnEnterPressed=function(self)
                local parent=self:GetParent()
                safe(UI.FinishSave,self:GetText() or "")
                if parent then parent:Hide() end
            end,
            OnShow=function(self) local edit=self.EditBox or self.editBox; if edit then edit:SetText(""); edit:SetFocus() end end}
    end
    StaticPopup_Show("NERDWOW_SAVE_FILTER")
end
local function addToken(token,accept)
    local base=(st.query or ""):match("^%s*(.-)%s*$")
    if accept then st.query=S.Apply(st.query or "",token) else st.query=base=="" and token or (base.." "..token) end
    ui.search:SetText(st.query)
    UI.Refresh()
end
local function dropToken(kind)
    st.query=S.Drop(st.query or "",kind) or ""
    ui.search:SetText(st.query)
end

local function merchantOpen()
    if st.fixture then return st.fixture.merchant==true end
    local f=G("MerchantFrame")
    return f~=nil and f:IsShown()
end

local function summaryBags(x,y,w,bottom)
    local g,r,p=st.geometry,st.geometry.row,st.geometry.pad
    local inner,content=x+p,w-2*p
    parts.panel(x,y,w,bottom-y)
    local top=y+p*.6
    local e=st.selectedEntry
    if e then
        local item=e.item
        local color=qualityColor(item.quality)
        local typeKey=M.Type(e)
        local holder=holderOf(e,e.owner,st.place)
        local where=e.owner=="warband" and "banco do Bando de Guerra" or (ownerName(holder).." · "..(st.place=="bags" and "bolsas" or st.place=="bank" and "banco" or "Bando de Guerra"))
        local totalN=0
        local others={}
        for _,row in ipairs(groups()) do
            if row.item.itemID and row.item.itemID==item.itemID then
                for _,h in ipairs(row.holders) do
                    totalN=totalN+(h.count or 0)
                    if not (h.owner==e.owner and h.place==st.place) then others[#others+1]=h end
                end
            end
        end
        local status=(e.count or 1).." neste espaço · "..where..(totalN>(e.count or 1) and (" · "..totalN.." na conta") or "")
        local pinned=UI.Pinned()
        if pinned~=nil and (pinned==e or pinned==st.selectedKey) then status=status.." · "..PINNED end
        local detail=parts.detail(item.name or "Carregando…",item.subclassName or item.className or M.TypeName(typeKey),status,item.icon or BAG_ICON,color,inner,top,content,r*1.6)
        detail.itemLink=not st.fixture and item.link or nil
        top=parts.flow(top,detail.detailHeight)+g.rowGap
        local expID=M.Exp(e)
        local tw=content*.3
        parts.tag(M.ExpName(expID,true),inner,top,tw,g.chip,function() st.exp=expID; UI.Refresh() end,M.ExpColor(expID))
        parts.tag(M.TypeName(typeKey),inner+tw+p*.4,top,tw,g.chip,function() dropToken("tipo"); addToken("tipo:"..typeKey) end,M.TypeColor(typeKey))
        if item.appearance=="faltando" then parts.tag("Aparência nova",inner+2*(tw+p*.4),top,content-2*(tw+p*.4),g.chip,nil,"ff7ad9") end
        top=parts.flow(top,g.chip)+g.rowGap
        if #others>0 then
            label("Também em:",inner,top,content*.25,"winRowNote",st.theme.inkSoft)
            local tx=inner+content*.25
            for i,h in ipairs(others) do
                if i>3 then break end
                local name=(h.kind=="warband" and "Bando de Guerra" or ownerName(h)).." · "..(h.count or 0)
                local tagW=math.min(content*.36,content*.75/math.min(3,#others))
                parts.tag(name,tx,top,tagW-p*.3,g.chip,function()
                    st.owner=h.kind=="warband" and st.owner or h.owner
                    st.place=h.kind=="warband" and "warband" or (h.place=="equip" and "bags" or h.place)
                    UI.Refresh()
                end)
                tx=tx+tagW
            end
            top=parts.flow(top,g.chip)+g.rowGap
        end
        local half=(content-p*.4)/2
        parts.action("Gerenciar em Itens",inner,top,half,g.action,function() st.itemKey=nil; st.itemFocusID=item.itemID; UI.SetTab("items") end)
        local tracked=isTracked(item.itemID)
        parts.action(tracked and "Rastreando" or "Rastrear",inner+half+p*.4,top,half,g.action,function() toggleTrack(item.itemID) end,tracked,"icon_i_nd_star")
        top=parts.flow(top,g.action)+g.rowGap*2
    else
        parts.empty("Nenhum item aqui. Troque o personagem, o lugar, a expansão ou a busca.",inner,top,content,"details")
        top=top+r
    end
    local sum=st.summary
    -- Capacidade.
    local capText=sum.capacity and ("CAPACIDADE · "..sum.used.." / "..sum.capacity) or ("OCUPAÇÃO · "..sum.used.." pilhas")
    label(capText,inner,top,content,"winGroup",st.theme.inkSoft)
    top=parts.flow(top,r*.75)
    local rows={}
    if #st.layouts==1 then
        for _,b in ipairs(st.layouts[1].blocks or {}) do
            local used=0; for _,c in pairs(b.cells) do if c then used=used+1 end end
            rows[#rows+1]={b.title,b.icon or BAG_ICON,used,b.size}
        end
    else
        for _,layout in ipairs(st.layouts) do
            rows[#rows+1]={layout.char and layout.char.name or "Bando de Guerra",layout.char and Kit.classIcon(layout.char.class) or WARBAND_ICON,layout.used,layout.capacity,
                layout.char and Kit.classColor(layout.char.class)}
        end
    end
    local personH=g.person*.82
    local cellW=(content-p*.35)/2
    local maxRows=math.max(2,math.floor((bottom-top-r*4.6)/(personH+g.rowGap))*2)
    for i,row in ipairs(rows) do
        if i>maxRows then break end
        local status=row[4] and (row[3].." / "..row[4]) or (row[3].." pilhas")
        parts.person(row[1],"",status,row[5],inner+((i-1)%2)*(cellW+p*.35),top+math.floor((i-1)/2)*(personH+g.rowGap),cellW,personH,nil,false,row[2],row[4] and row[4]>0 and row[3]/row[4] or nil)
    end
    top=parts.flow(top,math.ceil(math.min(#rows,maxRows)/2)*(personH+g.rowGap))+g.rowGap
    local free=sum.capacity and math.max(0,sum.capacity-sum.used) or nil
    local typeKey
    do local facets=S.Facets(S.Parse(st.query or "",vocab())); typeKey=facets and facets.tipo and next(facets.tipo) end
    if top+r*2.2<bottom then
        label("OCUPAÇÃO POR TIPO",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local used=stacked(M.Segments(sum.types,"type"),free,inner,top,content,math.max(4,r*.22),typeKey,function(key)
            local had=typeKey==key
            dropToken("tipo")
            if not had then addToken("tipo:"..key) else UI.Refresh() end
        end,bottom-p*.4)
        top=parts.flow(top,used)+g.rowGap
    end
    if top+r*2.2<bottom then
        label("POR EXPANSÃO",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local used=stacked(M.Segments(sum.exps,"exp"),free,inner,top,content,math.max(4,r*.22),st.exp,function(key)
            st.exp=st.exp~=key and (key~=-1 and key or nil) or nil; UI.Refresh()
        end,bottom-p*.4)
        top=parts.flow(top,used)+g.rowGap
    end
    -- Lixo: só nas bolsas do personagem atual. "Vender lixo" só com um vendedor aberto.
    local j=sum.junk
    if j.stacks>0 and st.place=="bags" and top+r*1.6<bottom then
        label("LIXO",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local note=j.count..(j.count==1 and " item de lixo · " or " itens de lixo · ")..j.stacks..(j.stacks==1 and " espaço a liberar" or " espaços a liberar")
            ..(j.value>0 and (" · rende "..money(j.value)) or "")
        if merchantOpen() then
            label(note,inner,top+g.action*.15,content*.66,"winRowNote",st.theme.ink)
            parts.action("Vender lixo",inner+content*.68,top,content*.32,g.action,function()
                if st.fixture then return end
                if combat() then return end
                addon.BagAPI.SellJunk()
            end,false,nil,true)
            top=parts.flow(top,g.action)
        else
            local used=parts.quote(note.." · venda num vendedor.",inner,top,content,r*1.6,"winRowNote",st.theme.inkSoft)
            top=parts.flow(top,used)
        end
    end
end

-- Reunir e guardar: passos por clique do jogador, só com o banco e o Bando de Guerra abertos.
local function bankBags(kind)
    local bank,enum=G("C_Bank"),G("Enum")
    if not bank or not bank.FetchPurchasedBankTabIDs or not enum or not enum.BankType then return {} end
    local ok,list=pcall(bank.FetchPurchasedBankTabIDs,kind=="warband" and enum.BankType.Account or enum.BankType.Character)
    return ok and type(list)=="table" and list or {}
end
local function myBags() return addon.BagAPI and addon.BagAPI.BagIDs() or {0,1,2,3,4} end
local function findStack(bags,itemID)
    local C=G("C_Container")
    for _,bag in ipairs(bags) do
        for slot=1,(C.GetContainerNumSlots(bag) or 0) do
            local i=C.GetContainerItemInfo(bag,slot)
            if i and i.itemID==itemID and not i.isLocked then return bag,slot,i.stackCount end
        end
    end
end
local function findFree(bags)
    local C=G("C_Container")
    for _,bag in ipairs(bags) do
        if bag~=5 then
            for slot=1,(C.GetContainerNumSlots(bag) or 0) do
                if not C.GetContainerItemInfo(bag,slot) then return bag,slot end
            end
        end
    end
end
local function moveStack(from,to,itemID)
    if combat() or st.fixture then return false end
    local C=G("C_Container")
    if (G("GetCursorInfo") and GetCursorInfo()) then st.gatherNote="Solte o item do cursor antes."; UI.Render(); return false end
    local fb,fs=findStack(from,itemID)
    local tb,ts=findFree(to)
    if not fb then st.gatherNote="Nada mais a trazer daí."; UI.Render(); return false end
    if not tb then st.gatherNote="Sem espaço livre no destino."; UI.Render(); return false end
    C.PickupContainerItem(fb,fs)
    C.PickupContainerItem(tb,ts)
    if G("GetCursorInfo") and GetCursorInfo() then
        if G("ClearCursor") then ClearCursor() end
        st.gatherNote="O jogo recusou o destino (vínculo ou tipo de bolsa)."
    else st.gatherNote="1 pilha movida." end
    UI.Render()
    return true
end

local function holderPlace(h)
    if h.kind=="warband" then return "Bando de Guerra" end
    if h.place=="bags" then return h.tab==2 and "bolsa de reagentes" or "bolsas" end
    if h.place=="bank" then return "banco" end
    if h.place=="equip" then return "equipado" end
    return h.place or ""
end

-- 0.54.0: a leitura da dica (C_TooltipInfo) fica guardada por link até o próximo Refresh; rolar e passar o mouse não a
-- refazem a cada desenho.
local function tooltipLines(item)
    if st.fixture then return st.fixture.tooltips and st.fixture.tooltips[item.itemID] or nil end
    local T=G("C_TooltipInfo")
    if not T or not T.GetHyperlink or not item.link then return nil end
    st.tipCache=st.tipCache or {}
    local cached=st.tipCache[item.link]
    if cached~=nil then return cached or nil end
    local ok,data=pcall(T.GetHyperlink,item.link)
    if not ok then addon.DiagnosticAPI.Record("interface","bags_tooltip_failed",data,{stage="bags"}) end
    if not ok or type(data)~="table" or type(data.lines)~="table" then st.tipCache[item.link]=false; return nil end
    local out={}
    for i,line in ipairs(data.lines) do
        if i>1 and type(line.leftText)=="string" and line.leftText~="" then out[#out+1]=line.leftText end
    end
    st.tipCache[item.link]=out
    return out
end

local function summaryItems(x,y,w,bottom)
    local g,r,p=st.geometry,st.geometry.row,st.geometry.pad
    local inner,content=x+p,w-2*p
    parts.panel(x,y,w,bottom-y)
    local row=st.selected and st.rows[st.selected]
    local top=y+p*.6
    if not row then
        parts.empty("Nenhum item com estes filtros.",inner,(y+bottom)/2-r,content,"details",true)
        return
    end
    local item=row.item
    local holdersAll=row.all or row.holders
    local total,places=0,0
    for _,h in ipairs(holdersAll) do total=total+(h.count or 0); places=places+1 end
    local typeKey=S.Type(item) or "diversos"
    local status=total>0 and (total.." na conta · "..places..(places==1 and " lugar" or " lugares")) or "Ninguém da conta tem"
    if UI.Pinned()=="item:"..tostring(row.key) then status=status.." · "..PINNED end
    local detail=parts.detail(item.name or "Carregando…",item.subclassName or item.className or M.TypeName(typeKey),status,item.icon or BAG_ICON,qualityColor(item.quality),inner,top,content,r*1.6)
    detail.itemLink=not st.fixture and item.link or nil
    top=parts.flow(top,detail.detailHeight)+g.rowGap
    local tags={{M.ExpName(S.Expansion(item.expansion) and item.expansion or nil,true),M.ExpColor(S.Expansion(item.expansion) and S.Expansion(item.expansion).id or nil)},
        {M.TypeName(typeKey),M.TypeColor(typeKey)}}
    for _,q in ipairs(S.QUALITIES) do if q.id==item.quality then tags[#tags+1]={q.name,qualityColor(item.quality)} end end
    local tw=(content-p*.8)/3
    for i,t in ipairs(tags) do parts.tag(t[1],inner+(i-1)*(tw+p*.4),top,tw,g.chip,nil,t[2]) end
    top=parts.flow(top,g.chip)+g.rowGap
    -- Dica do jogo, recolhível (aberta quando é curta).
    local lines=tooltipLines(item)
    if lines and #lines>0 then
        local open=st.tooltipOpen
        if open==nil then open=#lines<=8 end
        parts.action(open and "Dica do jogo · recolher" or "Dica do jogo · abrir",inner,top,content*.5,g.action*.9,function() st.tooltipOpen=not open; UI.Render() end,open)
        top=parts.flow(top,g.action*.9)+g.rowGap
        if open then
            local used=parts.quote(table.concat(lines,"\n"),inner,top,content,math.min(r*4,bottom-top-r*6),"winRowNote",st.theme.ink)
            top=parts.flow(top,used)+g.rowGap
        end
    end
    -- Distribuição por quem guarda (cor da classe) e atalho para o espaço na aba Bolsas.
    if total>0 and top+r*2<bottom then
        label("DISTRIBUIÇÃO · "..total,inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local cx=inner
        local gapW=math.max(1,g.scale*2)
        for i,h in ipairs(holdersAll) do
            local width=(content-gapW*(#holdersAll-1))*(h.count or 0)/total
            local t=object("bar"); t:SetColorTexture(1,1,1,1)
            local c=h.kind=="char" and charOf(h.owner)
            Kit.tint(t,c and Kit.classColor(c.class) or st.theme.fx2 or st.theme.glow,1)
            Kit.anchor(t,ui.win.body,cx,top,math.max(1,width),math.max(4,r*.22)); t:Show()
            cx=cx+width+(i<#holdersAll and gapW or 0)
        end
        top=top+math.max(4,r*.22)+g.rowGap*1.5
        local personH=g.person*.82
        local cellW=(content-p*.35)/2
        local shown=0
        for i,h in ipairs(holdersAll) do
            if top+math.floor((i-1)/2)*(personH+g.rowGap)+personH>bottom-r*3.4 then break end
            local c=h.kind=="char" and charOf(h.owner)
            parts.person(h.kind=="warband" and "Bando de Guerra" or (c and c.name or ownerName(h)),holderPlace(h).." · ver na bolsa",tostring(h.count or 0),
                c and Kit.classColor(c.class) or nil,inner+((i-1)%2)*(cellW+p*.35),top+math.floor((i-1)/2)*(personH+g.rowGap),cellW,personH,function()
                    if h.place=="equip" or h.kind=="guild" then return end
                    st.place=h.kind=="warband" and "warband" or h.place
                    if h.kind=="char" then st.owner=h.owner end
                    st.query=""; ui.search:SetText(""); st.exp=nil
                    UI.SetTab("bags")
                end,false,h.kind=="warband" and WARBAND_ICON or c and Kit.classIcon(c.class) or nil)
            shown=i
        end
        top=parts.flow(top,math.ceil(shown/2)*(personH+g.rowGap))+g.rowGap
    end
    -- Demanda das receitas rastreadas; projetos e metas ainda dependem de seus próprios módulos.
    if top+r*2.2<bottom then
        label("DEMANDA E ESTOQUE",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local demand=demandOf(item.itemID)
        local note
        if not st.profModel then note="Calculando receitas…"
        elseif not demand then note="Nenhuma receita rastreada pede este item."
        else
            local names={}; for _,name in pairs(demand.recipes) do names[#names+1]=name end; table.sort(names)
            note=table.concat(names,", ").." · precisa "..demand.need.." · falta "..demand.missing..(demand.alternative and " · aceita alternativas" or "")
        end
        local used=parts.quote(note.." · Projetos e meta de estoque: Em breve.",inner,top,content,r*1.4,"winRowNote",st.theme.inkSoft)
        top=parts.flow(top,used)+g.rowGap
    end
    -- Reunir e guardar.
    if top+r*2.4<bottom then
        label("REUNIR E GUARDAR",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local visit=not st.fixture and api() and api().BankOpen()
        local third=(content-p*.8)/3
        local id=item.itemID
        local fromBank=visit and function() moveStack(bankBags("bank"),myBags(),id) end or nil
        local fromWarband=visit and function() moveStack(bankBags("warband"),myBags(),id) end or nil
        local toWarband=visit and function() moveStack(myBags(),bankBags("warband"),id) end or nil
        parts.action("Trazer do banco",inner,top,third,g.action,fromBank)
        parts.action("Trazer do Bando",inner+third+p*.4,top,third,g.action,fromWarband)
        parts.action("Guardar no Bando",inner+2*(third+p*.4),top,third,g.action,toWarband)
        top=parts.flow(top,g.action)+g.rowGap*.6
        local note=visit and (st.gatherNote or "Uma pilha por clique.") or "Abra o banco para reunir e guardar. Correio: em breve."
        label(note,inner,top,content,"winRowNote",st.theme.inkSoft)
        top=parts.flow(top,r*.7)+g.rowGap
    end
    -- Ações.
    local actionY=bottom-g.action-p*.5
    local quarter=(content-p*.6)/3
    local tracked=isTracked(item.itemID)
    parts.action(tracked and "Rastreando" or "Rastrear",inner,actionY,quarter,g.action,function() toggleTrack(item.itemID) end,tracked,"icon_i_nd_star")
    parts.action("Copiar link",inner+quarter+p*.3,actionY,quarter,g.action,item.itemID and function() Kit.copyLink("https://www.wowhead.com/pt/item="..item.itemID) end,false,"icon_i_ch_copy")
    parts.action("QR code",inner+2*(quarter+p*.3),actionY,quarter,g.action,nil)
end

-- Desenho -------------------------------------------------------------------------------------------------------------
local function heading()
    local chars=characters()
    -- 0.54.0: a soma das pilhas percorre todos os grupos; vale até o próximo Refresh (rolar só redesenha).
    local stacks=st.stackTotal
    if not stacks then
        stacks=0
        for _,row in ipairs(groups()) do stacks=stacks+#(row.holders or {}) end
        st.stackTotal=stacks
    end
    local recipes=st.fixture and (st.fixtureProfModel and st.fixtureProfModel.count or 0) or PA.Count()
    return stacks.." pilhas de itens em "..#chars.." personagens e no Bando de Guerra · "..recipes.." receitas",trackedCount()
end

local function renderBags()
    local g=st.geometry
    local p,w,r=g.pad,g.w,g.row
    parts.search(p,g.searchY,w,g.search,"Buscar…  @personagem  q:  tipo:  lugar:  exp:  /",M.Sort(read("bagSort")).name,function()
        local list,cur=M.SORTS,read("bagSort") or "pos"
        for i,s in ipairs(list) do if s.key==cur then st.settings.Set("bagSort",list[i%#list+1].key); return end end
        st.settings.Set("bagSort","pos")
    end,function() st.help=not st.help; UI.Render() end)
    -- Personagens.
    local chars=characters()
    local x=p
    local chipMax=w*.2
    x=x+parts.chip("Todos",st.whoCounts.all or 0,x,g.chipY,chipMax,g.chip,function() st.owner="all"; if st.place=="warband" then st.place="bags" end; dropToken("who"); UI.Refresh() end,
        st.owner=="all" and st.place~="warband")
    for _,c in ipairs(chars) do
        if x+chipMax*.55>p+w then break end
        local guid=c.guid
        x=x+parts.chip(c.name,st.whoCounts[guid] or 0,x,g.chipY,chipMax,g.chip,function()
            st.owner=guid; if st.place=="warband" then st.place="bags" end; dropToken("who"); UI.Refresh()
        end,st.owner==guid and st.place~="warband",Kit.classColor(c.class),Kit.classIcon(c.class))
    end
    -- Lugares e expansões.
    local y2=g.chipY+g.chip+g.rowGap*1.6
    x=p
    for _,place in ipairs(M.PLACES) do
        local key=place.key
        x=x+parts.chip(place.name,st.placeCounts[key] or 0,x,y2,w*.2,g.chip,function() st.place=key; dropToken("lugar"); UI.Refresh() end,st.place==key)
    end
    x=x+g.pad*.6
    x=x+parts.chip("Todas",st.expTotal or 0,x,y2,w*.14,g.chip,function() st.exp=nil; UI.Refresh() end,st.exp==nil)
    for id=0,11 do
        local n=st.expCounts[id]
        if n and n>0 or st.exp==id then
            if x+w*.08>p+w then break end
            local exp=id
            x=x+parts.chip(M.ExpName(id,true),n or 0,x,y2,w*.14,g.chip,function() st.exp=st.exp~=exp and exp or nil; UI.Refresh() end,st.exp==id,M.ExpColor(id))
        end
    end
    -- Exibição, espaços vazios e tamanho.
    local y3=y2+g.chip+g.rowGap*1.6
    local mode=read("bagView") or "bag"
    local segW=w*.6/#M.MODES
    for i,m in ipairs(M.MODES) do
        local key=m.key
        parts.action(m.name,p+(i-1)*segW,y3,segW-p*.25,g.action,function() st.settings.Set("bagView",key) end,mode==key)
    end
    local empty=read("bagEmpty")~=false
    parts.action("Espaços vazios",p+w*.61,y3,w*.18,g.action,function() st.settings.Set("bagEmpty",not empty) end,empty)
    local size=read("bagSlotSize") or 100
    parts.action("−",p+w*.80,y3,w*.05,g.action,size>80 and function() st.settings.Set("bagSlotSize",math.max(80,size-10)) end or nil)
    label(size.."%",p+w*.855,y3+g.action*.12,w*.085,"winRowNote",st.theme.inkSoft)
    parts.action("+",p+w*.95,y3,w*.05,g.action,size<150 and function() st.settings.Set("bagSlotSize",math.min(150,size+10)) end or nil)
    -- Resultado e avisos.
    local y4=y3+g.action+g.rowGap*1.2
    local sum=st.summary
    local layout=st.layouts[1]
    local notice
    if st.deferred then notice="Combate: a nova arrumação aparece quando o combate acabar."
    elseif layout and not layout.secure and not st.fixture then
        notice=layout.live and "Banco aberto: aqui é consulta; mova pelas janelas do banco." or "Só consulta: foto do inventário da conta."
    end
    label(sum.hits.." de "..sum.total..(sum.total==1 and " item" or " itens")..(st.error and (" · "..st.error) or ""),p,y4,w*.4,"winRowNote",st.theme.inkSoft)
    if notice then label(notice,p+w*.42,y4,w*.58,"winRowNote",st.theme.inkSoft) end
    -- Grade e resumo.
    local top=y4+r*.8
    local bottom=g.height-r*.55
    -- 0.56.2: a grade termina na parte visível do corpo. Medida pela tela inteira do corpo, o fim da rolagem da grade
    -- caía abaixo do visível e a última bolsa aparecia cortada (Por bolsa, texto grande, janela reduzida). O resumo ao
    -- lado continua na tela inteira, que rola pela roda fora da grade.
    local gridBottom=math.max(top+r*3,math.min(bottom,(g.view or g.height)-r*.55))
    local left=w*.62
    st.listRight=p+left
    local gridHeight=layoutGrid(p+1,top+1,left-2,gridBottom-top-2,bottom-top-2,(g.view or g.height)-2)
    parts.panel(p,top,left,gridHeight+2)
    summaryBags(p+left+p,top,w-left-p,bottom)
end

local function renderItemRows()
    local g,viewport=st.geometry,st.itemViewport
    local p,top,left,rowH=g.pad,viewport.top,viewport.left,g.rowHeight
    -- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): lista virtual. Só as linhas visíveis existem, num pool de
    -- st.visible posições; o item n fica sempre na posição (n-1) % st.visible + 1, então rolar a roda move as linhas
    -- que continuam na tela (mesmo texto, nada é medido de novo) e refaz só as que entram.
    local cap=st.visible
    local used={}
    for i=1,cap do
        local n=st.offset+i
        local row=st.rows[n]
        if row then
            local item=row.item
            local typeKey=S.Type(item) or "diversos"
            local subtitle=(item.appearance=="faltando" and "Aparência nova · " or "")..M.TypeName(typeKey).." · "..M.ExpName(item.expansion,true)
            local rowKey=row.key
            local pickRow,hoverRow=dwellPick("item:"..tostring(rowKey),function()
                for index,r in ipairs(st.rows) do if r.key==rowKey then st.selected,st.itemKey=index,rowKey end end
                st.tooltipOpen=nil; st.gatherNote=nil; UI.Render()
            end)
            local slot=(n-1)%cap+1
            used[slot]=true
            st.nextButtons={ui.objectAt("rowButton",slot),ui.objectAt("rowStar",slot)}
            parts.row({title=item.name or "Carregando…",subtitle=subtitle,icon=item.icon or BAG_ICON,value="×"..count(row.total),
                color=qualityColor(item.quality),fraction=0,tracked=isTracked(item.itemID),selected=n==st.selected,
                select=pickRow,hover=hoverRow,
                track=function() toggleTrack(item.itemID) end},p,top+(i-1)*(rowH+g.rowGap),left,rowH)
            st.nextButtons=nil
        end
    end
    for _,kind in ipairs({"rowButton","rowStar"}) do
        local list=ui.objects[kind] or {}
        for slot,o in ipairs(list) do if not used[slot] then o:Hide() end end
        ui.used[kind]=#list
    end
end

local function renderItems()
    st.itemViewport=nil
    local g=st.geometry
    local p,w,r=g.pad,g.w,g.row
    ui.gridScroll:Hide()
    if BB.Ready() then BB.HideAll() end
    st.gridStamp=nil
    ui.win.bagCells=nil
    parts.search(p,g.searchY,w,g.search,"Buscar item…  @  q:  tipo:  lugar:  exp:  aparencia  /",itemSort().name,function()
        local cur=itemSort().key
        for i,s in ipairs(ITEM_SORTS) do if s.key==cur then st.settings.Set("invSort",ITEM_SORTS[i%#ITEM_SORTS+1].key); return end end
    end,function() st.help=not st.help; UI.Render() end)
    -- Quem guarda.
    local x=p
    local chipMax=w*.18
    x=x+parts.chip("Todos",st.itemWhoCounts.all or 0,x,g.chipY,chipMax,g.chip,function() st.itemWho="all"; UI.Refresh() end,st.itemWho=="all")
    for _,c in ipairs(characters()) do
        if x+chipMax*.6>p+w*.8 then break end
        local guid=c.guid
        x=x+parts.chip(c.name,st.itemWhoCounts[guid] or 0,x,g.chipY,chipMax,g.chip,function() st.itemWho=guid; UI.Refresh() end,st.itemWho==guid,Kit.classColor(c.class),Kit.classIcon(c.class))
    end
    x=x+parts.chip("Bando de Guerra",st.itemWhoCounts.warband or 0,x,g.chipY,chipMax,g.chip,function() st.itemWho="warband"; UI.Refresh() end,st.itemWho=="warband",nil,WARBAND_ICON)
    -- Estado.
    local y2=g.chipY+g.chip+g.rowGap*1.6
    x=p
    for _,s in ipairs(ITEM_STATES) do
        local key=s.key
        if s.soon then
            local _,b=parts.chip(s.name,nil,x,y2,w*.2,g.chip,nil,false)
            b.accountDisabled=true; b.description=s.name.." · Em breve"
            if b.SetEnabled then b:SetEnabled(false) end
            x=x+b:GetWidth()+g.chip*.17
        else
            x=x+parts.chip(s.name,st.itemStateCounts[key] or 0,x,y2,w*.22,g.chip,function() st.itemState=key; UI.Refresh() end,st.itemState==key,nil,s.icon)
        end
        if x>p+w then break end
    end
    -- Filtros salvos do perfil: um filtro por botão (abre a busca dele); Salvar e Apagar à direita.
    local ySaved=y2+g.chip+g.rowGap*1.2
    local active=activeSaved()
    local actionW=w*.13
    local hasQuery=not (st.query or ""):match("^%s*$")
    local right=p+w-actionW
    parts.action("Salvar busca",right,ySaved,actionW,g.chip,hasQuery and askSaveName or nil,false)
    if active then
        right=right-actionW-g.chip*.17
        parts.action("Apagar filtro",right,ySaved,actionW,g.chip,function() UI.DeleteSaved(active) end,false)
    end
    local saved=savedList()
    x=p
    if #saved==0 then
        label("Filtros salvos: escreva uma busca e use Salvar busca.",p,ySaved+g.chip*.18,right-p-g.chip*.3,"winRowNote",st.theme.inkSoft)
    else
        local limit=parts.right
        parts.right=right-g.chip*.3
        for i,f in ipairs(saved) do
            local used=parts.chip(f.name,nil,x,ySaved,w*.2,g.chip,function() UI.ApplySaved(i) end,i==active,nil,"icon_i_nd_star")
            if used==0 then break end
            x=x+used
        end
        parts.right=limit
    end
    local y3=ySaved+g.chip+g.rowGap*1.2
    label(#st.rows..(#st.rows==1 and " item" or " itens")..(st.error and (" · "..st.error) or ""),p,y3,w*.5,"winRowNote",st.theme.inkSoft)
    local top=y3+r*.8
    local bottom=g.height-r*.55
    local left=w*.46
    st.listRight=p+left
    local rowH=g.rowHeight
    st.visible=math.max(1,math.floor((bottom-top+g.rowGap)/(rowH+g.rowGap)))
    if st.help then
        local tips={"@nome · quem guarda","q:raro · qualidade","tipo:reagente · tipo","lugar:banco · lugar","exp:tww · expansão","aparencia · aparência a coletar","-palavra · excluir"}
        for i,v in ipairs(tips) do label(v,p,top+(i-1)*r,left,"winRowNote",st.theme.inkSoft) end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(st.visible,#st.suggestions) do
            local s=st.suggestions[i]
            local token=type(s)=="table" and (s.token or s[1]) or s
            local desc=type(s)=="table" and (s.description or s[2]) or ""
            parts.action(token..(desc~="" and ("  ·  "..desc) or ""),p,top+(i-1)*(g.action+g.rowGap),left,g.action,function() addToken(token,true); ui.search:SetFocus() end,i==st.suggestion)
        end
    elseif #st.rows==0 then
        parts.empty("Nenhum item com estes filtros.",p,top+p,left,"rows")
    else
        st.itemViewport={top=top,left=left,first=#st.controls+1}
        renderItemRows()
    end
    summaryItems(p+left+p,top,w-left-p,bottom)
end

local function professionModel()
    if not st.fixture then return PA.Model() end
    if not st.fixtureProfModel then
        local data=st.fixture.professions or {characters={},cache={}}
        st.fixtureProfModel=addon.Professions.Build(data,holdings(),function(id) return info(tostring(id)) end,
            function(id) return st.fixture.recipeNames and st.fixture.recipeNames[id] end,
            function(id) return st.fixture.skillNames and st.fixture.skillNames[id] end)
    end
    return st.fixtureProfModel
end
local function openRecipeItem(id)
    st.itemFocusID=id; st.itemWho="all"; st.itemState="rc"
    if not (st.profModel and st.profModel.usage[id]) then st.itemState="all" end
    st.normalQuery=""; UI.SetTab("items"); UI.Query("")
end
local function renderProfessions()
    local theme=st.theme
    local palette=st.prof.qualityColors
    if not palette or palette.theme~=theme.key then palette={theme=theme.key}; st.prof.qualityColors=palette end
    local function quality(q)
        q=q or 1
        if not palette[q] then palette[q]=addon.DialogueThemes.Readable(qualityColor(q),addon.DialogueThemes.Surface(theme)) end
        return palette[q]
    end
    PV.Render({st=st,ui=ui,parts=parts,label=label,me=me,characters=characters,ownerName=ownerName,holderPlace=holderPlace,
        quality=quality,combat=combat,itemInfo=function(id) return info(tostring(id)) or {} end,
        openItem=openRecipeItem,render=UI.Render,refresh=UI.Refresh,dwell=dwellPick,pinned=UI.Pinned,pinnedNote=PINNED})
end
function UI.Render()
    if not ui.root or not st.geometry or not st.theme then return end
    if combat() then st.deferred=true; UI.Notice(); return end
    st.deferred=false
    ui.used,st.controls={},{}
    parts.begin()
    local g=st.geometry
    ui.win.accountFlowMargin=g.pad
    local summary,tracked=heading()
    ui.win.AccountHeading(summary,tracked)
    local tab=st.tab=="professions" and 3 or st.tab=="items" and 2 or 1
    parts.tabs({{title="Bolsas",action=function() UI.SetTab("bags") end},
        {title="Itens",count=st.itemTotal or #groups(),action=function() UI.SetTab("items") end},
        {title="Profissões",count=st.fixture and (st.fixtureProfModel and st.fixtureProfModel.count or 0) or PA.Count(),action=function() UI.SetTab("professions") end}},g.pad,0,g.w,g.tab,tab,read("reduceMotion")~=true)
    if st.tab=="items" then renderItems() elseif st.tab=="professions" then renderProfessions() else renderBags() end
    for kind,list in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#list do
            if kind=="panel" or kind=="plainPanel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    if ui.notice then ui.notice:Hide() end
    paintFocus(false)
end
-- Aviso discreto de combate (texto próprio, fora do pool do kit: pode mudar em combate).
function UI.Notice()
    if not ui.notice or not st.geometry then return end
    local g=st.geometry
    if st.deferred and st.typeset then
        st.typeset.line(ui.notice,"Combate: a arrumação nova espera o fim do combate.","winCount",st.theme and st.theme.inkSoft)
    end
    ui.notice:SetShown(st.deferred==true)
    Kit.anchor(ui.notice,ui.win.body,g.pad+g.w*.42,g.height-g.row*.5)
end

-- 0.57.1: momentos da linha do tempo dos itens novos (NewItemsAPI.Mark grava só a primeira vez depois da entrada no
-- mundo e nada durante o autoteste).
-- Falha vira diagnóstico e não impede abrir a bolsa.
local function markTimeline(stage)
    local items=addon.NewItemsAPI
    if not items or not items.Mark then return end
    local ok,fault=addon.DiagnosticAPI.Try(items.Mark,stage)
    if not ok then addon.DiagnosticAPI.Record("interface","new_items_timeline_failed",fault,{stage="new_items"}) end
end
-- Repintura em combate: só as casas seguras já postas, pelas regiões do template; a posição não muda.
local function repaintSecure()
    if not st.layouts then return end
    local blocks=liveBlocks(true)
    if not blocks then return end
    local by={}
    for _,b in ipairs(blocks) do for slot,e in pairs(b.cells) do if e then by[b.bag..":"..slot]=e end end end
    local prefs={itemLevel=read("bagItemLevel")~=false,newItems=read("bagNewItems")~=false,junkMark=read("bagJunkMark")~=false}
    local moved=false
    for _,cell in ipairs(st.cellList or {}) do
        if cell.secure then
            local e=by[cell.bag..":"..cell.slot]
            BB.Paint(cell.bag,cell.slot,e,prefs)
            if (e~=nil)~=cell.filled then moved=true end
            cell.filled=e~=nil
        end
    end
    -- Agrupado ou organizado: a casa pode ter de mudar de grupo; a nova arrumação espera o fim do combate.
    local mode,sort=read("bagView") or "bag",read("bagSort") or "pos"
    if moved and (mode=="cat" or mode=="exp" or sort~="pos" or read("bagEmpty")==false) then st.deferred=true; UI.Notice() end
end

function UI.Refresh()
    if not ui.root or not st.geometry then return end
    if combat() then
        if ui.root:IsShown() and st.tab=="bags" then repaintSecure() end
        st.dirty=true
        return
    end
    st.dirty=false
    st.refreshes=st.refreshes+1
    st.liveSig=addon.BagAPI and addon.BagAPI.Signature and addon.BagAPI.Signature() or nil
    st.liveCache,st.holdCache,st.stackTotal,st.tipCache=nil,nil,nil,nil
    st.itemTotal=#groups()
    if st.tab=="items" or st.tab=="professions" then
        local model=professionModel()
        if model or st.fixture then st.profModel=model end
    end
    if st.tab=="professions" then
        st.suggestions={}; st.error=nil; st.prof.query=st.query
        PV.Refresh(st.prof,st.profModel,st.query)
    elseif st.tab=="items" then
        if st.itemFocusID then
            st.itemKey=tostring(st.itemFocusID)
            for _,row in ipairs(groups()) do if row.item.itemID==st.itemFocusID then st.itemKey=row.key end end
            st.itemFocusID=nil
        end
        refreshItems()
    else refreshBags() end
    UI.Render()
end

local function changeTab(key)
    if key==st.tab then return end
    -- 0.56.4: sair da aba Bolsas conta como fechar a bolsa para os itens novos mostrados (a janela segue aberta).
    if st.tab=="bags" then BB.Commit() end
    if st.tab=="professions" then
        st.prof.query=st.query; st.query=st.normalQuery or ""
    elseif key=="professions" then
        st.normalQuery=st.query; st.query=st.prof.query or ""
    end
    st.tab=key
    st.offset,st.help=0,false
    if ui.search then ui.search:SetText(st.query) end
end
function UI.SetTab(key)
    if key=="organize" then local w=addon.BankOrganizerWindow; return w~=nil and w.Open("mapa") end
    if key~="bags" and key~="items" and key~="professions" then return false end
    if combat() then return false end
    if key~=st.tab then st.dwell.Clear() end
    changeTab(key)
    if ui.search then ui.search:ClearFocus() end
    UI.Refresh()
    return true
end
function UI.OpenProfession(guid,base)
    if combat() or not addon.Professions.ID(base) or type(guid)~="string" then return false end
    if not UI.Toggle(true,"professions") then return false end
    st.dwell.Clear()
    st.prof.who,st.prof.base,st.prof.state=guid,base,"all"
    st.prof.selected,st.prof.offset,st.prof.detailOffset="g:"..guid..":"..base,0,0
    st.query=""
    if ui.search then ui.search:SetText(""); ui.search:ClearFocus() end
    UI.Refresh()
    return true
end
function UI.Tab() return st.tab end
function UI.Query(value)
    st.query=value or ""
    if st.tab=="professions" then st.prof.offset=0 end
    if ui.search then ui.search:SetText(st.query) end
    UI.Refresh()
end
function UI.Scroll(delta)
    if combat() and st.tab~="bags" then return end
    -- A linha ou casa sob o mouse muda ao rolar: a espera de permanência acaba (o OnLeave não vem).
    st.dwell.Leave()
    if st.tab=="bags" then
        if not ui.gridScroll then return end
        local step=(st.geometry and st.geometry.row or 20)*1.2
        st.scroll=math.max(0,math.min(st.scrollMax or 0,(st.scroll or 0)+delta/3*step))
        ui.gridScroll:SetVerticalScroll(st.scroll)
        updateStick()
        return
    end
    if st.tab=="professions" then
        local v=st.prof
        local offset=math.max(0,math.min(math.max(0,#v.rows-(v.visible or 1)),v.offset+delta))
        if offset~=v.offset then v.offset=offset; UI.Render() end
        return
    end
    -- 0.54.0: a roda rola a lista (só a janela de linhas visíveis muda); a seleção fica onde o jogador a pôs.
    if #st.rows==0 then return end
    local last=math.max(0,#st.rows-(st.visible or 1))
    local offset=math.max(0,math.min(last,st.offset+delta))
    if offset==st.offset then return end
    st.offset=offset
    local viewport=st.itemViewport
    if not viewport or st.deferred or not UI.IsShown() then UI.Render(); return end
    -- O deslocamento não troca a seleção. Conservar filtros e detalhes, inclusive
    -- os botões após a lista, e recompor a ordem de teclado do pool circular.
    local first=viewport.first
    local last=first+2*st.visible-1
    local tail={}
    for i=last+1,#st.controls do tail[#tail+1]=st.controls[i] end
    for i=#st.controls,first,-1 do st.controls[i]=nil end
    ui.win.accountRegions.rows=nil
    renderItemRows()
    for i=last+1,last+#tail do st.controls[i]=tail[i-last] end
    paintFocus(false,first,last)
end
-- Teclado (setas e páginas): move a seleção e rola o necessário para mostrá-la.
function UI.Move(delta)
    if combat() or st.tab~="items" or #st.rows==0 then return end
    -- As setas são escolha explícita: soltam o item fixado.
    st.dwell.Clear()
    st.selected=math.max(1,math.min(#st.rows,(st.selected or 1)+delta))
    st.itemKey=st.rows[st.selected].key
    st.offset=math.max(st.selected-(st.visible or 1),math.min(st.offset,st.selected-1))
    UI.Render()
    speak(st.rows[st.selected].item.name or "")
end
function UI.Key(self,key)
    if combat() then return end
    if ui.search:HasFocus() then return end
    st.keyboard=true
    local handled=true
    if key=="ESCAPE" then UI.Toggle(false)
    elseif key=="SLASH" or key=="/" then ui.search:SetFocus()
    elseif key=="TAB" or key=="LEFT" or key=="RIGHT" then
        local back=key=="LEFT" or (key=="TAB" and IsShiftKeyDown and IsShiftKeyDown())
        for _=1,#st.controls do
            st.focus=(st.focus-1+(back and -1 or 1))%math.max(1,#st.controls)+1
            if st.controls[st.focus] and not st.controls[st.focus].accountDisabled then break end
        end
        paintFocus(true)
    elseif key=="ENTER" or key=="SPACE" then local b=st.controls[st.focus]; if b and not b.accountDisabled and b.action then b.action() end
    elseif key=="UP" or key=="DOWN" then
        if st.tab=="items" then UI.Move(key=="UP" and -1 or 1) else UI.Scroll(key=="UP" and -1 or 1) end
    elseif key=="PAGEUP" or key=="PAGEDOWN" then
        local delta=(key=="PAGEUP" and -1 or 1)*(st.visible or 8)
        if st.tab=="items" then UI.Move(delta) else UI.Scroll(delta) end
    else handled=false end
    self:SetPropagateKeyboardInput(not handled)
end

-- Peça, escala e tema.
function UI.Layout()
    if combat() or not ui.root then return end
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    local size=read("textSize")
    local sizes=addon.FontAPI.Scale(size)
    local placed=addon.Pieces.Place(PIECE,d.viewportWidth,d.viewportHeight,sizes,st.pieces and st.pieces() or {},
        {scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    if not placed then return end
    local k=placed.scale
    ui.root:SetScale(k)
    ui.root:SetAlpha(placed.alpha or 1)
    local L=addon.WindowLayout.Window(d.viewportWidth/k,d.viewportHeight/k)
    L.x,L.top,L.width,L.height=placed.left/k,placed.top/k,placed.width/k,placed.height/k
    local faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    st.theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=faction},addon.DialogueThemes.Fixed(st.settings.Get()))
    local layout=ui.win.Render({layout=L,theme=st.theme,sizes=sizes,accountTextSize=size,title=TITLE,minBody=UI.MIN_BODY,
        subtitle="0000 pilhas de itens em 00 personagens e no Bando de Guerra · 0000 receitas"})
    st.typeset=layout.typesetter
    ui.win.SetMotion(false,false)
    st.geometry=Kit.AccountGeometry(layout.innerWidth,layout.bodyHeight,layout.accountScale or sizes.winRow/12.6)
    -- 0.56.2: parte visível do corpo. Com a composição maior que a janela (texto grande ou janela reduzida), o corpo vira
    -- tela rolável mais alta que o visível (bodyHeight > viewHeight); a grade das bolsas cabe na parte visível.
    st.geometry.view=layout.viewHeight
    ui.search:SetScript("OnTextChanged",function(self,user)
        if user and not combat() then st.query=self:GetText(); st.offset=0; st.scroll=0; if st.tab=="professions" then st.prof.offset=0 end; UI.Refresh() end
    end)
    ui.search:SetScript("OnEditFocusGained",function() st.help=false; UI.Render(); speak("Buscar em "..TITLE) end)
    ui.search:SetScript("OnEditFocusLost",function() if ui.root:IsShown() then UI.Render() end end)
    ui.search:SetScript("OnTabPressed",function()
        local s=st.suggestions[st.suggestion]
        local token=type(s)=="table" and (s.token or s[1]) or s
        if token then addToken(token,true); ui.search:SetFocus() else ui.search:ClearFocus() end
    end)
    st.layoutDone=true
    UI.Refresh()
end

-- Quadros próprios além do kit: grade rolável (as casas seguras são filhas dela) e o aviso de combate.
local function buildExtras()
    if ui.gridScroll then return end
    local scroll=CreateFrame("ScrollFrame",nil,ui.win.body)
    local content=CreateFrame("Frame",nil,scroll)
    content:SetSize(1,1)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(_,delta) UI.Scroll(-delta*3) end)
    ui.gridScroll,ui.gridContent=scroll,content
    addon.Window.TrackScroll(scroll,"bolsas",function() return scroll:GetVerticalScroll() end,function(value)
        st.scroll=value
        scroll:SetVerticalScroll(value)
        if ui.root:IsShown() then updateStick() end
    end,function()
        local value=st.scroll
        return function() st.scroll=value; scroll:SetVerticalScroll(value) end
    end)
    addon.Window.TrackScroll(ui.win.frame,"itens",function() if st.tab=="items" then return st.offset end end,function(value)
        st.offset=value; UI.Render()
    end,function()
        local value=st.offset
        return function() st.offset=value end
    end)
    addon.Window.TrackScroll(ui.win.frame,"profissões",function() if st.tab=="professions" then return st.prof.offset end end,function(value)
        st.prof.offset=value; UI.Render()
    end,function()
        local value=st.prof.offset
        return function() st.prof.offset=value end
    end)
    -- Cabeçalho fixo (updateStick): recebe o mouse para que a casa escondida embaixo dele não seja clicada às cegas; a
    -- roda continua rolando a grade.
    local clip=CreateFrame("Frame",nil,scroll); clip:SetClipsChildren(true); clip:EnableMouse(false); clip:Hide()
    ui.stickClip=clip
    local stick=CreateFrame("Frame",nil,clip)
    stick.bg=stick:CreateTexture(nil,"BACKGROUND"); stick.bg:SetAllPoints(stick)
    stick.icon=stick:CreateTexture(nil,"ARTWORK")
    stick.label=Kit.label(stick,"OVERLAY"); stick.label:SetWordWrap(false)
    stick:EnableMouse(true); stick:EnableMouseWheel(true)
    stick:SetScript("OnMouseWheel",function(_,delta) UI.Scroll(-delta*3) end)
    stick:Hide()
    ui.stick=stick
    ui.notice=Kit.label(ui.win.body,"OVERLAY"); ui.notice:SetWordWrap(false); ui.notice:Hide()
    ui.root:HookScript("OnShow",addon.Performance.Wrap("BagsWindow.OnShow",function() if addon.NativeBags and addon.NativeBags.Notify then addon.NativeBags.Notify() end end))
    ui.root:HookScript("OnHide",addon.Performance.Wrap("BagsWindow.OnHide",function()
        if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
        if addon.NativeBags and addon.NativeBags.Notify then addon.NativeBags.Notify() end
        -- Itens novos vistos nesta abertura deixam de ser novos, como ao fechar a bolsa da Blizzard (BagButtons.Closed).
        BB.Closed()
        if UI.OnClose then UI.OnClose() end
        addon.Window.Save(PIECE)
    end))
    UI.Prime()
end
-- Casas seguras: só com a API de contêineres e fora de combate.
function UI.Prime()
    if ui.gridContent and addon.BagAPI and addon.BagAPI.Available() and not combat() then BB.Prime(ui.gridContent,{enter=hoverSecure,leave=leaveSecure,click=clickSecure}) end
end

-- Abrir e fechar: também em combate (só mostra e esconde; o layout feito antes fica).
function UI.Toggle(force,tab)
    if not st.settings or not G("CreateFrame") then return false end
    local open=force
    if open==nil then open=not (ui.root and ui.root:IsShown()) end
    if not open then
        st.dwell.Clear()
        if ui.root and ui.root:IsShown() then ui.root:Hide() end
        return true
    end
    if not ui.root then
        if combat() then return false end
        build(); buildExtras()
    end
    -- 0.55.0: estado lembrado do perfil (primeira abertura e depois de trocar de perfil); a aba pedida vale mais.
    if not combat() and addon.Window.Recall(PIECE) and ui.search then ui.search:SetText(st.query or "") end
    if tab and (tab=="bags" or tab=="items" or tab=="professions") and tab~=st.tab then
        if combat() then st.pendingTab=tab else changeTab(tab) end
    end
    local was=ui.root:IsShown()
    if not was then BB.Opened() end
    ui.root:Show(); ui.win.Show()
    if combat() then
        if not st.layoutDone then ui.root:Hide(); return false end
        if st.tab=="bags" then repaintSecure() end
        if not was then markTimeline("abertura") end
        return true
    end
    if not ui.gridScroll then buildExtras() end
    UI.Prime()
    st.keyboard,st.focus=false,1
    ui.root:EnableKeyboard(true)
    ui.root:SetPropagateKeyboardInput(true)
    -- Reabrir é um novo pedido do jogador: libera a bolsa que desistiu da fonte (o aviso de carga continua armado).
    if not was and st.fontWait=="limit" then st.fontWait,st.fontTries=nil,0 end
    if not was or not st.layoutDone or st.dirty then safe(UI.Layout)
    else safe(UI.Refresh) end
    if st.tab=="bags" then markTimeline("pintura") end
    if not was then markTimeline("abertura") end
    return true
end
function UI.IsShown() return ui.root~=nil and ui.root:IsShown() end
-- 0.56.4: saída do jogo, troca de personagem ou /reload com a bolsa aberta (PLAYER_LOGOUT, antes de o jogo gravar os
-- SavedVariables): a janela não recebe OnHide, então os itens novos mostrados passam a vistos aqui.
function UI.LoggingOut()
    if UI.IsShown() and st.tab=="bags" then return BB.Commit() end
    return 0
end

-- Desenho prévio fora de combate (entrada no mundo): as casas seguras ficam ancoradas para abrir em combate.
function UI.Prelayout()
    if combat() or not st.settings or not G("CreateFrame") then return false end
    if ui.root and ui.root:IsShown() then return true end
    if not ui.root then build(); buildExtras() end
    ui.root:Show(); ui.win.Show()
    local ok=safe(UI.Layout)
    if st.tab=="bags" then markTimeline("pintura") end
    ui.root:Hide()
    return ok
end

-- 0.55.0 (Roadmap 3.12): o que a janela lembra por perfil (Window.Keep). Valor que não vale mais (personagem que saiu,
-- expansão, lugar ou estado desconhecido) é ignorado; deslocamento e rolagem passam pelo limite do Refresh; item que não
-- está mais na lista cai no primeiro.
function UI.SaveState()
    local query=st.tab=="professions" and (st.normalQuery or "") or st.query
    local profQuery=st.tab=="professions" and st.query or st.prof.query
    return {tab=st.tab,place=st.place,owner=st.owner,exp=st.exp,who=st.itemWho,state=st.itemState,
        query=query~="" and query or nil,item=st.itemKey~=nil and tostring(st.itemKey) or nil,
        offset=st.offset>0 and st.offset or nil,scroll=(st.scroll or 0)>0 and st.scroll or nil,
        profQuery=profQuery~="" and profQuery or nil,profWho=st.prof.who~="all" and st.prof.who or nil,profState=st.prof.state~="all" and st.prof.state or nil,
        profRecipe=st.prof.selected,profOffset=st.prof.offset>0 and st.prof.offset or nil}
end
function UI.LoadState(map)
    local function known(list,value) for _,v in ipairs(list) do if v.key==value and not v.soon then return true end end; return false end
    local guids={}
    for _,c in ipairs(characters()) do guids[c.guid]=true end
    if map.tab=="bags" or map.tab=="items" or map.tab=="professions" then st.tab=map.tab end
    if known(M.PLACES,map.place) then st.place=map.place end
    if map.owner=="all" or guids[map.owner] then st.owner=map.owner end
    if type(map.exp)=="number" and S.Expansion(map.exp) then st.exp=map.exp end
    if map.who=="all" or map.who=="warband" or guids[map.who] then st.itemWho=map.who end
    if known(ITEM_STATES,map.state) then st.itemState=map.state end
    if type(map.query)=="string" then st.query=map.query:sub(1,64) end
    if type(map.item)=="string" then st.itemKey=map.item end
    if type(map.offset)=="number" and map.offset>=0 then st.offset=math.floor(map.offset) end
    if type(map.scroll)=="number" and map.scroll>=0 then st.scroll=map.scroll end
    st.prof=PV.New()
    if map.profWho=="all" or guids[map.profWho] then st.prof.who=map.profWho end
    for _,state in ipairs(PV.states) do if state[1]==map.profState then st.prof.state=map.profState end end
    if type(map.profQuery)=="string" then st.prof.query=map.profQuery:sub(1,64) end
    if type(map.profRecipe)=="string" then st.prof.selected=map.profRecipe end
    if type(map.profOffset)=="number" and map.profOffset>=0 then st.prof.offset=math.floor(map.profOffset) end
    if st.tab=="professions" then st.normalQuery=st.query; st.query=st.prof.query end
end
function UI.Initialize(settings,options)
    st.settings,st.pieces=settings,(options or {}).Pieces
    addon.Window.Keep(PIECE,{settings=settings,save=UI.SaveState,load=UI.LoadState,shown=function() return UI.IsShown() end})
    local a=api()
    if a then a.Listen("bagsWindow",function(changed)
        st.fixtureGroups=nil
        if changed~=false and ui.root and ui.root:IsShown() then safe(UI.Refresh) end
    end) end
    PA.Listen("bagsWindow",function(reason)
        if st.fixture or not UI.IsShown() then return end
        if st.tab=="professions" or st.tab=="items" then
            -- A invalidação pode cancelar um cálculo em lotes. Só redesenha quando
            -- há um modelo publicado; o cálculo cancelado nunca altera a janela.
            local model=PA.Model()
            if model and model~=st.profModel then
                if st.tab=="items" and sameItemDemand(st.profModel,model) then
                    st.profModel=model
                else safe(UI.Refresh) end
            end
        elseif reason~="model" then safe(UI.Render) end
    end)
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha" or key=="pieces"
                or key=="profile" or key=="reduceMotion" then
                if ui.root and ui.root:IsShown() then safe(UI.Layout) else st.layoutDone=false end
                return
            end
            if key:match("^bag") or key=="invSort" or key=="invTracked" or key=="invFilters" then
                if ui.root and ui.root:IsShown() then safe(UI.Refresh) end
                return
            end
        end
    end)
    if not G("CreateFrame") or not G("C_Container") then return end
    local events=CreateFrame("Frame")
    for _,name in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED",
        "BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED","BAG_NEW_ITEMS_UPDATED","BAG_CONTAINER_UPDATE","MERCHANT_SHOW","MERCHANT_CLOSED",
        "BANKFRAME_OPENED","BANKFRAME_CLOSED","GET_ITEM_INFO_RECEIVED","PLAYER_LOGOUT"}) do pcall(events.RegisterEvent,events,name) end
    -- 0.54.0: rajadas viram um Refresh a cada UI.EVENT_GAP segundos no máximo; o primeiro evento de uma calmaria ainda
    -- redesenha no quadro seguinte. Esperando a fonte, nada é agendado (safe devolve na hora).
    -- 0.55.0 (Dev/Medição-de-desempenho.md, "Bolsa no autoteste"): evento sem mudança real não redesenha.
    --   * casas (BAG_UPDATE_DELAYED, ITEM_LOCK_CHANGED, BAG_NEW_ITEMS_UPDATED, BAG_CONTAINER_UPDATE): a assinatura das casas
    --     (BagAPI.Signature) é comparada com a do último Refresh; igual, nada roda;
    --   * GET_ITEM_INFO_RECEIVED: só o item que a janela mostra sem dados (st.waitingIDs) e que chegou com sucesso; os
    --     pedidos de outras partes do jogo e de outros addons são ignorados;
    --   * vendedor e banco abrindo ou fechando mudam o que a janela oferece: redesenham sempre.
    local queued,last,forced=false,-math.huge,false
    local function now() local f=G("GetTime"); return f and f() or 0 end
    local function schedule(force)
        if force then forced=true end
        if queued or st.fontWait then return end
        queued=true
        addon.Performance.Timer("BagsWindow.After2",C_Timer.After,math.max(0,last+UI.EVENT_GAP-now()),function()
            queued=false; last=now()
            local must=forced; forced=false
            if not (ui.root and ui.root:IsShown()) then return end
            if not must and st.tab=="bags" and addon.BagAPI and addon.BagAPI.Signature and st.liveSig~=nil
                and addon.BagAPI.Signature()==st.liveSig then st.skipped=st.skipped+1; return end
            safe(UI.Refresh)
        end)
    end
    local CONTENT={BAG_UPDATE_DELAYED=true,ITEM_LOCK_CHANGED=true,BAG_NEW_ITEMS_UPDATED=true,BAG_CONTAINER_UPDATE=true}
    events:SetScript("OnEvent",addon.Performance.Wrap("BagsWindow.OnEvent",function(_,name,a,b)
        if name=="PLAYER_LOGOUT" then UI.LoggingOut(); return end
        if name=="PLAYER_ENTERING_WORLD" then
            addon.Performance.Timer("BagsWindow.After3",C_Timer.After,1,function() if not combat() then safe(UI.Prelayout) end end)
            return
        end
        if name=="PLAYER_REGEN_DISABLED" then if ui.root then ui.root:EnableKeyboard(false) end; return end
        if name=="PLAYER_REGEN_ENABLED" then
            if st.pendingTab then changeTab(st.pendingTab); st.pendingTab=nil end
            if ui.root and ui.root:IsShown() then
                ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true)
                if st.deferred or st.dirty then safe(UI.Refresh) end
            elseif st.dirty or st.deferred then st.layoutDone=st.layoutDone and not st.deferred; safe(UI.Prelayout) end
            UI.Prime()
            return
        end
        if name=="BAG_CONTAINER_UPDATE" then UI.Prime() end
        if name=="DISPLAY_SIZE_CHANGED" or name=="UI_SCALE_CHANGED" then
            if ui.root and ui.root:IsShown() then safe(UI.Layout) else st.layoutDone=false end
            return
        end
        if name=="GET_ITEM_INFO_RECEIVED" then
            local id=type(a)=="number" and a or tonumber(a)
            if not id or not st.waitingIDs[id] or b==false then return end
            st.waitingIDs[id]=nil
            if ui.root and ui.root:IsShown() then schedule(true) else st.dirty=true end
            return
        end
        if ui.root and ui.root:IsShown() then
            -- Na aba Itens as casas não aparecem: só a foto da conta (aviso do inventário) muda a lista.
            if CONTENT[name] and st.tab~="bags" then return end
            schedule(not CONTENT[name])
        else st.dirty=true end
    end))
end

-- Autoteste e testes -------------------------------------------------------------------------------------------------
-- data = Diagnostics/SelfTestFixtures.lua Fixtures.Bags() (nil devolve os dados reais).
function UI.UseFixture(data)
    st.fixture=data
    st.fixtureGroups,st.fixtureTracked,st.fixtureProfModel,st.profModel=nil,nil,nil,nil
    st.prof=PV.New(); st.normalQuery=""
    if data then st.prof.selected=data.profSelected end
    st.owner=data and data.me and data.me.guid or nil
    st.place,st.exp,st.itemWho,st.itemState="bags",nil,"all","all"
    st.query,st.offset,st.scroll,st.help,st.selectedEntry,st.selectedKey,st.itemKey,st.tooltipOpen=
        "",0,0,false,nil,nil,nil,nil
    if ui.search then ui.search:SetText("") end
end
-- Combate simulado (autoteste): abrir e fechar seguem o caminho do combate; ao sair, o adiado é aplicado.
function UI.SimulateCombatForTest(on)
    st.simulated=on==true or nil
    if not on and ui.root and ui.root:IsShown() and (st.deferred or st.dirty) then safe(UI.Refresh) end
end
function UI.SetPlace(place,owner) st.place=place or "bags"; if owner then st.owner=owner end; UI.Refresh() end
-- 0.56.2 (autoteste): rola a grade das bolsas até o fim e confere que a última bolsa aparece inteira: o título da última
-- seção e a casa ou o texto mais baixo da grade ficam dentro da parte visível (a grade recortada pelo corpo visível da
-- janela). Medido na tela (lugar × escala efetiva). Devolve passou e o detalhe.
function UI.ScrollEndAudit()
    if st.tab~="bags" or not ui.gridScroll or not ui.gridScroll:IsVisible() then return false,"grade das bolsas fechada" end
    UI.Scroll(1e9)
    -- Como o jogador: se a grade não cabe na parte visível, a página rola até ela.
    if ui.win.CanvasReveal and st.gridTop then ui.win.CanvasReveal(st.gridTop,st.gridTop+st.gridHeight) end
    local function box(region)
        if not region or not region.IsShown or not region:IsShown() or not region.GetTop then return nil end
        local top,bottom,scale=region:GetTop(),region:GetBottom(),region:GetEffectiveScale()
        if type(top)~="number" or type(bottom)~="number" or type(scale)~="number" then return nil end
        return top*scale,bottom*scale
    end
    local viewTop,viewBottom=box(ui.gridScroll)
    if not viewTop then return false,"grade sem retângulo" end
    local p=ui.win.Parts()
    for _,clip in ipairs({p.bodyView,p.frame}) do
        local t,b=box(clip)
        if t then viewTop,viewBottom=math.min(viewTop,t),math.max(viewBottom,b) end
    end
    local lowest
    for _,c in ipairs(st.cellList or {}) do
        local _,b=box(c.frame)
        if b and (not lowest or b<lowest) then lowest=b end
    end
    for _,fs in ipairs(ui.gridTexts or {}) do
        local _,b=box(fs)
        if b and (not lowest or b<lowest) then lowest=b end
    end
    -- 0.56.3: bolsa mais alta que a parte visível (texto grande na janela mínima): o título dela vem do cabeçalho fixo.
    local sections=st.gridSections or {}
    local stuck=ui.stick and ui.stick:IsShown() and st.stickIndex~=nil and st.stickIndex==#sections
    local headerTop=box(stuck and ui.stick.label or st.gridLastHeader)
    if not lowest or not headerTop then return false,"grade sem casas ou sem título de seção" end
    -- O título da última seção conta em Por bolsa (a seção é a bolsa): no lugar dele ou no cabeçalho fixo.
    local byBag=(read("bagView") or "bag")=="bag"
    local tolerance=1
    local passed=lowest>=viewBottom-tolerance and (not byBag or headerTop<=viewTop+tolerance)
    if ui.win.CanvasReveal then ui.win.CanvasReveal(0,0) end
    return passed,string.format("rolagem %.0f de %.0f; fim da grade %.1f, visível até %.1f; título da última seção %.1f, visível desde %.1f%s",
        st.scroll or 0,st.scrollMax or 0,lowest,viewBottom,headerTop,viewTop,
        stuck and "; título no cabeçalho fixo (a última bolsa é mais alta que a parte visível)" or "")
end
-- Autoteste (0.56.3): a seção que ocupa o alto da grade tem o título à vista, no lugar dele ou no cabeçalho fixo, e
-- nunca nos dois (título repetido).
function UI.StickyAudit()
    if st.tab~="bags" or not ui.gridScroll or not ui.gridScroll:IsVisible() or not ui.stick then return false,"grade das bolsas fechada" end
    local scroll=st.scroll or 0
    local current
    for _,section in ipairs(st.gridSections or {}) do
        if section.top<=scroll+.5 and (section.bottom or section.top)>scroll then current=section end
    end
    if not current then return true,string.format("rolagem %.0f: nenhuma seção no alto da grade",scroll) end
    local gridTop=ui.gridScroll:GetTop()
    local labelTop=current.label and current.label:IsShown() and current.label:GetTop()
    local inPlace=type(gridTop)=="number" and type(labelTop)=="number" and labelTop<=gridTop+.5
    local stuck=ui.stick:IsShown() and current.label~=nil and ui.stick.label:GetText()==current.label:GetText()
    local where=inPlace and stuck and "no lugar e no cabeçalho fixo" or inPlace and "no lugar" or stuck and "no cabeçalho fixo" or "escondido"
    return inPlace~=stuck,string.format("rolagem %.0f de %.0f: título de %s %s",scroll,st.scrollMax or 0,tostring(current.title),where)
end
function UI.Surface()
    if not ui.root then return {} end
    local p=ui.win.Parts()
    return {root=ui.root,window=p,frame=p.frame,theme=st.theme and st.theme.key,shown=ui.root:IsShown(),tab=st.tab,
        geometry=st.geometry,controls=st.controls,regions=addon.Window.AccountRegions(ui.win),cells=st.cellList,
        layouts=st.layouts,summary=st.summary,rows=st.rows,selected=st.selected,secure=st.secureShown==true,
        gridReused=st.gridReused or 0,offset=st.offset,refreshes=st.refreshes,skipped=st.skipped,
        deferred=st.deferred==true,grid=ui.gridScroll,content=ui.gridContent,query=st.query,place=st.place,owner=st.owner,
        visible=st.visible,itemState=st.itemState,itemWho=st.itemWho,error=st.error,layoutDone=st.layoutDone==true,
        professions=st.prof,professionModel=st.profModel,scroll=st.scroll,scrollMax=st.scrollMax,contentHeight=st.contentHeight,
        gridTallest=st.gridTallest,stick=ui.stick,stickIndex=st.stickIndex,sections=st.gridSections,
        selectedEntry=st.selectedEntry,pinned=UI.Pinned(),
        -- 0.59.3: casas desenhadas da grade (consulta e composição fictícia do autoteste): os botões de item da janela
        -- quando as casas não são os ItemButton seguros do jogo.
        cellButtons=ui.cells or {}}
end
BINDING_NAME_NERDWOW_ACCOUNT_ITEMS="Abrir os itens da conta"
-- Atalho "Abrir os itens da conta" (Bindings.xml): pela fachada (Integration/AccountItems.lua), na aba Itens.
function NerdWow_ToggleAccountItems() return addon.AccountItemsUI.Toggle() end
