local _,addon=...
-- Inventário da conta no jogo (Roadmap 3.8, Dev/Inventário-da-conta.md): fotografa as bolsas, o banco do personagem, o
-- banco do Bando de Guerra, o banco da guilda e o equipado, e entrega os dados dos itens ao motor de filtros.
-- Código da Blizzard conferido na 12.1.7.71423 (espelho Gethe):
--   * BagIndex: 0 a 4 bolsas, 5 bolsa de reagentes, 6 a 14 abas do banco do personagem, 15 a 23 abas do Bando de Guerra
--     (BagIndexConstantsDocumentation); abas compradas por C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.*).
--   * Banco da guilda (Blizzard_GuildBankUI): QueryGuildBankTab(aba) pede a aba ao servidor, GUILDBANKBAGSLOTS_CHANGED
--     avisa a chegada, GetGuildBankItemLink e GetGuildBankItemInfo leem os 98 espaços; só abas com isViewable
--     (GetGuildBankTabInfo). O registro de transações (QueryGuildBankLog) nunca é pedido nem lido: tem nomes de outros
--     jogadores.
--   * Dados do item: C_Item.GetItemInfo (classe, subclasse, vínculo, expansão, reagente, nível exigido),
--     C_Item.GetDetailedItemLevelInfo (nível real com bônus), C_Item.RequestLoadItemDataByID e ITEM_DATA_LOAD_RESULT.
-- Regras: só leitura (nada é movido nem usado); nenhum frame seguro; fotos esperam o fim do combate; custo medido.
local API={}
addon.AccountInventoryAPI=API
local Acc,S=addon.AccountInventory,addon.ItemSearch
local st={store=nil,settings=nil,dirty={},combat=false,queued=false,bankOpen=false,guild=nil,version=0,listeners={},
    infos={},waiting={},perf={scans=0,totalMs=0,maxMs=0,last=nil},photographed={},testInfo=nil,realStore=nil,appear={},
    requested={},failed={},appearPending={},notices=0}
API.SETTLE=.4
API.GUILD_SLOTS=98

local function G(name) return rawget(_G,name) end
local function readable(value)
    local check=G("issecretvalue")
    if check and check(value) then return nil end
    return value
end
local function call(fn,...)
    if type(fn)~="function" then return nil end
    local result={pcall(fn,...)}
    if not result[1] then return nil end
    for i=2,#result do result[i]=readable(result[i]) end
    return unpack(result,2,#result)
end
local function now() local f=G("GetServerTime"); return f and readable(f()) or 0 end
local function clock() local f=G("debugprofilestop"); return f and f() or 0 end
local function combat() local f=G("InCombatLockdown"); return st.combat or (f and f()==true) or false end
local function after(delay,fn) local t=G("C_Timer"); if t and t.After then t.After(delay,fn) end end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","inventory_failed",fault,{stage=stage}) end
        return ok
    end
end
local function enum(group,name,fallback)
    local e=G("Enum"); local t=e and e[group]
    return t and t[name] or fallback
end

-- Quem é o personagem atual ------------------------------------------------------------------------------------------
local function realm()
    return call(G("GetNormalizedRealmName")) or call(G("GetRealmName")) or "?"
end
function API.Me()
    local guid=call(G("UnitGUID"),"player")
    if type(guid)~="string" then return nil end
    local _,class=call(G("UnitClass"),"player")
    local guild=call(G("GetGuildInfo"),"player")
    return {guid=guid,name=call(G("UnitName"),"player"),realm=realm(),class=class,level=call(G("UnitLevel"),"player"),
        faction=call(G("UnitFactionGroup"),"player"),guild=type(guild)=="string" and guild~="" and (guild.."-"..realm()) or nil,
        guildName=type(guild)=="string" and guild~="" and guild or nil}
end

-- Leitura dos espaços ------------------------------------------------------------------------------------------------
local function bagEntries(bag,list)
    local C=G("C_Container")
    if not C or not C.GetContainerNumSlots then return list end
    local slots=call(C.GetContainerNumSlots,bag) or 0
    local Loc=G("ItemLocation")
    for slot=1,slots do
        local info=call(C.GetContainerItemInfo,bag,slot)
        if type(info)=="table" and type(info.hyperlink)=="string" then
            local untilEquip=false
            local item=G("C_Item")
            if Loc and Loc.CreateFromBagAndSlot and item and item.IsBoundToAccountUntilEquip then
                local location=Loc:CreateFromBagAndSlot(bag,slot)
                untilEquip=call(item.IsBoundToAccountUntilEquip,location)==true
            end
            list[#list+1]={item=info.hyperlink,count=info.stackCount or 1,bound=info.isBound==true,untilEquip=untilEquip}
        end
    end
    return list
end
local function slotsOf(bags) local n=0; local C=G("C_Container"); for _,b in ipairs(bags) do n=n+(C and call(C.GetContainerNumSlots,b) or 0) end; return n end

-- Fotos ---------------------------------------------------------------------------------------------------------------
local function notify(changed)
    st.version=st.version+1
    for _,fn in pairs(st.listeners) do
        local ok,fault=addon.DiagnosticAPI.Try(fn,changed)
        if not ok then addon.DiagnosticAPI.Record("interface","inventory_listener_failed",fault,{stage="inventory_notify"}) end
    end
end
local function photographed(place,slots,ms)
    if st.photographed[place] then return end
    st.photographed[place]=true
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.InventoryPhoto then pcall(sentinel.InventoryPhoto,place,slots,ms) end
end
local function measure(place,fn)
    local t0=clock()
    local slots,changed=fn()
    local ms=clock()-t0
    local p=st.perf
    p.scans=p.scans+1; p.totalMs=p.totalMs+ms; if ms>p.maxMs then p.maxMs=ms end
    p.last={place=place,ms=ms,slots=slots}
    photographed(place,slots,ms)
    return changed
end
-- Base que recebe as fotos: sempre a da conta (no autoteste a consulta usa uma base de exemplo; as fotos reais não
-- vão para ela).
local function photos() return st.realStore or st.store end
local function scanCharacter()
    local me=API.Me()
    if not me or not photos() then return nil end
    photos().SetCharacter(me.guid,me,now())
    if me.guild then photos().SetGuild(me.guild,{name=me.guildName,realm=me.realm}) end
    return me
end
local SCANS={}
function SCANS.bags(me)
    return measure("bags",function()
        local t=now()
        local first=photos().SetTab(me.guid,"bags",1,(function() local l={}; for b=0,4 do bagEntries(b,l) end; return l end)(),t)
        local second=photos().SetTab(me.guid,"bags",2,bagEntries(5,{}),t)
        return slotsOf({0,1,2,3,4,5}),first or second
    end)
end
function SCANS.equip(me)
    return measure("equip",function()
        local list={}
        local Loc,item=G("ItemLocation"),G("C_Item")
        for slot=1,19 do
            local link=call(G("GetInventoryItemLink"),"player",slot)
            if type(link)=="string" then
                local bound=true
                if Loc and Loc.CreateFromEquipmentSlot and item and item.IsBound then bound=call(item.IsBound,Loc:CreateFromEquipmentSlot(slot))==true end
                list[#list+1]={item=link,count=1,bound=bound}
            end
        end
        return 19,photos().SetTab(me.guid,"equip",1,list,now())
    end)
end
local function bankTabs(kind)
    local bank=G("C_Bank")
    if not bank or not bank.FetchPurchasedBankTabIDs then return {} end
    local typeValue=enum("BankType",kind,kind=="Account" and 2 or 0)
    if bank.CanViewBank and call(bank.CanViewBank,typeValue)==false then return nil end
    local ids=call(bank.FetchPurchasedBankTabIDs,typeValue)
    return type(ids)=="table" and ids or {}
end
function SCANS.bank(me)
    if not st.bankOpen then return end
    local changed=false
    local ids=bankTabs("Character")
    if ids then
        changed=measure("bank",function()
            local keep,t,slots,updated={},now(),0,false
            for _,bag in ipairs(ids) do
                local tab=bag-Acc.BANK_FIRST+1
                if tab>=1 and tab<=Acc.MAX_TABS then keep[tab]=true; updated=photos().SetTab(me.guid,"bank",tab,bagEntries(bag,{}),t) or updated; slots=slots+slotsOf({bag}) end
            end
            updated=photos().KeepTabs(me.guid,"bank",keep) or updated
            return slots,updated
        end)
    end
    local account=bankTabs("Account")
    if account then
        changed=measure("warband",function()
            local keep,t,slots,updated={},now(),0,false
            for _,bag in ipairs(account) do
                local tab=bag-Acc.WARBAND_FIRST+1
                if tab>=1 and tab<=Acc.MAX_TABS then keep[tab]=true; updated=photos().SetTab("warband","warband",tab,bagEntries(bag,{}),t) or updated; slots=slots+slotsOf({bag}) end
            end
            updated=photos().KeepTabs("warband","warband",keep) or updated
            return slots,updated
        end) or changed
    end
    return changed
end

-- Fila: cada lugar sujo é fotografado depois de API.SETTLE s; em combate espera o fim dele.
local function flush()
    st.queued=false
    if not photos() or photos().ReadOnly() then return end
    if combat() then st.waitingCombat=true; return end
    local me=scanCharacter()
    if not me then return end
    local changed,scanned=st.forceNotify==true,false
    st.forceNotify=nil
    for place in pairs(st.dirty) do
        st.dirty[place]=nil
        if SCANS[place] then changed=SCANS[place](me) or changed; scanned=true end
    end
    if scanned then API.Invalidate(changed==true) end
end
-- 0.30.0: durante a organização dos bancos, cada movimento dispara BAG_UPDATE_DELAYED; a foto inteira do banco a cada um
-- deles pesava no quadro. Hold(lugar, true) adia as fotos do lugar; Hold(lugar, false) tira uma só no fim.
st.hold,st.deferred={},{}
local function mark(place)
    if st.hold[place] then st.deferred[place]=true; return end
    st.dirty[place]=true
    if st.queued then return end
    st.queued=true
    addon.Performance.Timer("AccountInventory.After",after,API.SETTLE,safe(flush,"inventory_flush"))
end
API.Mark=mark
function API.Hold(place,on)
    if on then st.hold[place]=true; return end
    st.hold[place]=nil
    if st.deferred[place] then st.deferred[place]=nil; mark(place) end
end

-- Banco da guilda (0.32.0) ------------------------------------------------------------------------------------------
-- Defeito real (0.30.0, 14/12/2026): com o NerdWow ativo, a janela da Blizzard mostrava todas as abas vazias, e a foto da
-- guilda foi gravada com as 7 abas vazias. Evidência no SavedVariables: às 13h20 os "vistos em" das 7 abas saíram a cada
-- 1 a 2 s, o prazo API.GUILD_WAIT (1,5 s) vencendo em todas, sem GUILDBANKBAGSLOTS_CHANGED: o servidor não respondeu a
-- nenhuma das consultas do NerdWow (às 11h07, com o mesmo código, cada aba respondeu em ~0,66 s). Código da Blizzard
-- 12.1.7.71423 (Blizzard_GuildBankUI.lua): a janela mostra GetGuildBankItemInfo(GetCurrentGuildBankTab(), i)
-- (GuildBankFrameMixin:Update) e só consulta a aba atual ao abrir (GuildBankFrameTabMixin:OnClick) e ao trocar de aba
-- (GuildBankTabMixin:OnClick); GUILDBANKBAGSLOTS_CHANGED só redesenha. A leitura da 0.28.0 a 0.31.0 consultava todas as
-- abas em rajada (0,35 s entre elas) logo na abertura, junto com a consulta da própria janela, sem trocar a aba atual: sem
-- resposta, a janela ficou sem dados, e a leitura gravou cada aba vazia por cima da foto (o "não esvazia a base" só
-- protegia o KeepTabs).
-- Agora:
--   * na abertura, nenhuma consulta: a leitura é passiva, da aba que a janela mostra, quando GUILDBANKBAGSLOTS_CHANGED chega
--     para ela (a consulta é a da Blizzard);
--   * leitura de todas as abas só por pedido (API.GuildSweep, pelo Organizar): uma aba por vez, como a Blizzard (aba atual
--     trocada e consultada), esperando a resposta e API.GUILD_QUERY_GAP s entre consultas, e no fim devolve a aba que a
--     janela mostrava, com a consulta dela; aba sem resposta não é gravada;
--   * resposta vazia não apaga foto com itens: só grava "aba vazia" depois de duas leituras vazias de eventos diferentes, a
--     API.GUILD_CONFIRM_GAP s uma da outra (ou se a foto já era vazia);
--   * conferência da janela (sentinela guild_window): depois de ler itens na aba atual, a janela visível no modo banco tem de
--     mostrar os mesmos itens, pela mesma chamada que ela usa para desenhar.
API.GUILD_QUERY_GAP=1        -- consultas do NerdWow: no mínimo 1 s entre elas (o organizador da 0.30.0 respondeu a todas com 1,08 s)
API.GUILD_SWEEP_WAIT=4       -- espera pela resposta de uma aba na leitura guiada
API.GUILD_CONFIRM_GAP=2      -- duas leituras vazias a esta distância confirmam a aba vazia
API.GUILD_READ_DELAY=.2      -- eventos em rajada: uma leitura só
API.GUILD_CHECK_DELAY=.3     -- a janela redesenha no mesmo evento; a conferência vem depois
API.GUILD_RECENT=15            -- cache de espaços confirmado nesta visita, em segundos
local function guildTabInfo(tab)
    local name,_,viewable=call(G("GetGuildBankTabInfo"),tab)
    return viewable==true,name
end
local function currentGuildTab() return call(G("GetCurrentGuildBankTab")) end
local function storedGuildTab(key,tab)
    local root=photos() and photos().Root()
    local g=root and root.guilds and root.guilds[key]
    local place=g and g.place
    return place and place.tabs and place.tabs[tab]
end
-- Lê a aba; devolve quantas pilhas e se gravou. Vazia por cima de foto com itens: só na segunda leitura vazia confirmada.
local function readGuildTab(g,tab)
    local list={}
    for slot=1,API.GUILD_SLOTS do
        local link=call(G("GetGuildBankItemLink"),tab,slot)
        if type(link)=="string" then
            local _,itemCount=call(G("GetGuildBankItemInfo"),tab,slot)
            list[#list+1]={item=link,count=itemCount or 1}
        end
    end
    if #list==0 then
        local stored=storedGuildTab(g.key,tab)
        if type(stored)=="string" and stored~="" then
            g.empties=g.empties or {}
            local first=g.empties[tab]
            if not first or clock()-first<API.GUILD_CONFIRM_GAP*1000 then
                g.empties[tab]=first or clock()
                g.suspect=(g.suspect or 0)+1
                return 0,false
            end
        end
    end
    if g.empties then g.empties[tab]=nil end
    g.items=(g.items or 0)+#list
    g.read[tab]=#list
    photos().SetTab(g.key,"guild",tab,list,now())
    return #list,true
end
-- Itens que a janela da Blizzard desenha na aba atual (a mesma chamada de GuildBankFrameMixin:Update); nil sem a janela
-- visível no modo banco.
function API.GuildWindowTab()
    local frame=G("GuildBankFrame")
    if not (frame and frame.IsVisible and frame:IsVisible()) then return nil end
    if frame.mode and frame.mode~="bank" then return nil end
    return currentGuildTab()
end
-- Devolve os itens desenhados (ícone de GetGuildBankItemInfo), a aba e, no mesmo instante, os itens que o jogo tem nela
-- (GetGuildBankItemLink), mais os IDs deles para carregar os dados.
local function guildWindowItems()
    local tab=API.GuildWindowTab()
    if not tab then return nil end
    local n,links,ids,complete=0,0,{},true
    for slot=1,API.GUILD_SLOTS do
        local icon=call(G("GetGuildBankItemInfo"),tab,slot)
        if icon~=nil then n=n+1 end
        local link=call(G("GetGuildBankItemLink"),tab,slot)
        if (icon~=nil)~=(type(link)=="string") then complete=false end
        if type(link)=="string" then
            links=links+1
            local id=tonumber(link:match("item:(%d+)"))
            if id then ids[#ids+1]=id end
        end
    end
    return n,tab,links,ids,complete
end
API.GuildWindowItems=guildWindowItems
-- 0.28.0: a abertura do banco da guilda que termina sem nenhuma aba gravada vira registro no diagnóstico, com o motivo
-- (no_guild, combat, read_only, no_tabs, no_viewable, no_slots; 0.32.0: no_answer). Uma vez por motivo e sessão.
local GUILD_REASONS={
    no_guild="o jogo ainda não informou a guilda do personagem (GetGuildInfo vazio)",
    combat="o banco abriu em combate; a leitura fica para a próxima abertura",
    read_only="a base da conta está só para leitura (esquema mais novo)",
    no_tabs="o jogo não informou nenhuma aba (GetNumGuildBankTabs = 0) nem depois de GUILDBANK_UPDATE_TABS",
    no_viewable="nenhuma aba pode ser vista por este posto (isViewable falso em todas)",
    no_slots="as abas visíveis responderam sem nenhum item",
    select="o jogo não selecionou a aba solicitada",
    query="não foi possível executar a consulta no cliente",
    no_answer="a leitura não confirmou nenhuma aba (a foto anterior ficou)",
}
API.GUILD_REASONS=GUILD_REASONS
local function guildEmpty(reason,detail)
    st.guildEmpty=st.guildEmpty or {}
    st.lastGuildEmpty=reason
    if st.guildEmpty[reason] then return end
    st.guildEmpty[reason]=true
    addon.DiagnosticAPI.Record("interface","inventory_guild_empty",{message=(GUILD_REASONS[reason] or reason)..(detail and (" ("..detail..")") or "")},
        {stage=reason,gameEvent=st.guildEvent})
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.InventoryGuildEmpty then pcall(sentinel.InventoryGuildEmpty,reason) end
end
API.LastGuildEmpty=function() return st.lastGuildEmpty end
-- Conferência da janela depois de uma leitura com itens (source: "open" na leitura passiva, "sweep" depois da leitura guiada).
-- 0.58.0: a conferência compara a janela com o que o jogo tem na aba no mesmo instante, e não com a leitura feita
-- API.GUILD_CHECK_DELAY s antes. Defeito da 0.56.3 (sentinela guild_window: 1 item lido, 0 desenhados, 1 resposta vazia
-- que não apagou a foto): o item saiu da aba entre a leitura e a conferência (o jogador o tirou), e a janela, certa,
-- mostrava a aba vazia. Agora:
--   * a aba ficou sem itens no jogo depois da leitura: nada a conferir (a próxima leitura confere de novo; não é falha);
--   * o jogo tem itens e a janela não desenha nenhum (ícone ainda sem dados): o NerdWow pede os dados dos itens e redesenha
--     a janela uma vez (GuildBankFrame:Update, a mesma de API.SelectGuildTab); só então grava, com o que a janela mostra.
API.GUILD_REDRAW_WAIT=1
local function guildWindowCheck(g,tab,read,source,redrawn)
    addon.Performance.Timer("AccountInventory.After2",after,redrawn and API.GUILD_REDRAW_WAIT or API.GUILD_CHECK_DELAY,safe(function()
        if st.guild~=g or g.closed then return end
        local shown,current,links,ids=guildWindowItems()
        if shown==nil or current~=tab or links==0 then return end
        if shown<links and not redrawn then
            local item=G("C_Item")
            for _,id in ipairs(ids) do if item and item.RequestLoadItemDataByID then pcall(item.RequestLoadItemDataByID,id) end end
            local frame=G("GuildBankFrame")
            if frame and frame.Update and frame.mode=="bank" then pcall(frame.Update,frame) end
            g.redraws=(g.redraws or 0)+1
            guildWindowCheck(g,tab,links,source,true)
            return
        end
        local sentinel=addon.SentinelAPI
        if sentinel and sentinel.GuildWindow then
            pcall(sentinel.GuildWindow,{source=source,read=links,shown=shown,queries=g.queries or 0,suspect=g.suspect or 0,redraws=g.redraws or 0})
        end
        st.lastGuildWindow={source=source,read=links,shown=shown,queries=g.queries or 0,redraws=g.redraws or 0}
    end,"inventory_guild"))
end
API.LastGuildWindow=function() return st.lastGuildWindow end
function API.SelectGuildTab(tab)
    if currentGuildTab()==tab then return end
    local set=G("SetCurrentGuildBankTab")
    if set then pcall(set,tab) end
    local frame=G("GuildBankFrame")
    if frame and frame.Update and frame.mode=="bank" then pcall(frame.Update,frame) end
end
-- Consulta do NerdWow: troca a aba atual (como a Blizzard) e consulta, contando.
local function guildQuery(g,tab)
    if not st.guildOpen or st.guild~=g or g.closed or combat() or not g.keep[tab] then return end
    local set,query=G("SetCurrentGuildBankTab"),G("QueryGuildBankTab")
    if currentGuildTab()~=tab then
        if not set or not safe(set,"guild_select")(tab) or currentGuildTab()~=tab then
            guildEmpty("select","aba "..tab)
            return false
        end
    end
    if g.confirmed then g.confirmed[tab]=nil end
    g.readToken=nil
    local sent=query and safe(query,"guild_query")(tab)
    if not sent then guildEmpty("query","aba "..tab) end
    g.queries=(g.queries or 0)+1
    st.guildQueries=(st.guildQueries or 0)+1
    st.lastGuildQuery=clock()
    return sent==true
end
-- Abertura (0.28.0). No Retail 12.1.7 a janela do banco da guilda abre pelo gerenciador de interação
-- (Blizzard_GuildBankUI_Bootstrap: RegisterPlayerInteraction(Enum.PlayerInteractionType.GuildBanker = 10), evento
-- PLAYER_INTERACTION_MANAGER_FRAME_SHOW). GUILDBANKFRAME_OPENED só é roteado no código do Classic (Blizzard_Game/TBC/
-- EventRouting.lua): escutar só ele deixava a guilda sem nenhuma aba, em silêncio. Os dois caminhos chegam aqui; a
-- segunda chegada com a leitura em andamento é ignorada. As abas podem chegar depois da abertura (GUILDBANK_UPDATE_TABS,
-- o mesmo evento em que GuildBankFrameMixin escolhe a aba): sem abas, espera esse evento ou API.GUILD_TABS_WAIT s e
-- tenta uma vez mais. 0.32.0: a abertura não consulta nada (leitura passiva).
API.GUILD_TABS_WAIT=3
local function guildOpened(retry)
    if st.guild and not st.guild.closed and not retry then return end
    st.guildOpen=true
    if st.events and G("GetMouseFoci") then st.events:RegisterEvent("GLOBAL_MOUSE_UP") end
    local opened=retry and st.guild and st.guild.started or clock()
    if combat() then guildEmpty("combat"); return end
    if not photos() or photos().ReadOnly() then guildEmpty("read_only"); return end
    local me=scanCharacter()
    if not me then return end
    if not me.guild then guildEmpty("no_guild"); return end
    local tabs,keep={},{}
    local n=call(G("GetNumGuildBankTabs")) or 0
    for tab=1,math.min(n,Acc.MAX_TABS) do
        if guildTabInfo(tab) then tabs[#tabs+1]=tab; keep[tab]=true end
    end
    if #tabs==0 then
        if not retry then
            local g={key=me.guild,tabs={},keep={},read={},started=opened,waitingTabs=true}
            st.guild=g
            addon.Performance.Timer("AccountInventory.After3",after,API.GUILD_TABS_WAIT,safe(function() if st.guild==g and g.waitingTabs then g.waitingTabs=false; guildOpened(true) end end,"inventory_guild"))
            return
        end
        st.guild={key=me.guild,tabs={},keep={},read={},started=opened,done=true}
        guildEmpty(n==0 and "no_tabs" or "no_viewable",n.." abas")
        return
    end
    -- Abas que o posto não vê mais saem da foto (só a lista de abas, nunca o conteúdo das que continuam).
    photos().KeepTabs(me.guild,"guild",keep)
    st.guild={key=me.guild,tabs=tabs,keep=keep,read={},started=opened,done=true,queries=0}
    API.Invalidate()
end
local function guildTabsArrived()
    local g=st.guild
    local q=g and g.sweep and g.sweep.pending
    local tab=q and currentGuildTab()
    if tab and tab~=q.tab then q.otherTabs=1 end
    if g and g.waitingTabs then g.waitingTabs=false; guildOpened(true); return end
end
local function guildClick(button)
    local g=st.guild
    if not g or button~="LeftButton" or not G("GetMouseFoci") or combat() then return end
    local focus=readable(GetMouseFoci()[1])
    if not focus then return end
    local selected
    for _,id in ipairs(g.tabs) do
        local tab=G("GuildBankTab"..id)
        if tab and (focus==tab or focus==tab.Button) then selected=id; break end
    end
    if not selected then return end
    if g.sweep and g.sweep.assist then g.sweep.finish("tab_changed") end
    -- Uma troca manual pode atualizar a janela sem outro evento de espaços.
    -- Não repetir a consulta da Blizzard nem confirmar abas vazias pelo cache.
    if g.sweep or g.holdDepositPhotos or not g.keep[selected] then return end
    local token={}
    g.tabToken=token
    addon.Performance.Timer("AccountInventory.After4",after,API.GUILD_READ_DELAY,safe(function()
        if st.guild~=g or g.tabToken~=token or g.sweep or g.holdDepositPhotos or combat() then return end
        local shown,current,links,_,complete=guildWindowItems()
        if current~=selected or not complete or shown==0 or shown~=links then return end
        local _,written=readGuildTab(g,current)
        if written then
            g.confirmed=g.confirmed or {}
            g.confirmed[current]=clock()
            API.Invalidate()
        end
    end,"inventory_guild"))
end
local function guildClosed()
    st.guildOpen=false
    if st.events and st.events.UnregisterEvent then st.events:UnregisterEvent("GLOBAL_MOUSE_UP") end
    if st.guild then
        local g=st.guild
        if g.sweep then g.sweep.finish("closed") end
        g.closed=true; st.guild=nil
    end
    API.Invalidate()
end
-- Leitura passiva: a aba que a janela mostra, quando a resposta dela chega.
local function guildPassive(g,tab,received)
    if not tab or tab~=currentGuildTab() or not g.keep[tab] or combat() then return end
    local n,written=readGuildTab(g,tab)
    g.confirmed=g.confirmed or {}
    g.confirmed[tab]=written and received or nil
    if written then
        API.Invalidate()
        if n>0 then
            photographed("guild",API.GUILD_SLOTS,clock()-g.started)
            guildWindowCheck(g,tab,n,"open")
        end
    end
end
-- Na etapa Guardar, os eventos ainda confirmam movimentos e trocas de aba.
-- A foto da aba ativa é atualizada ao fim; as demais voltam a ser lidas
-- passivamente ao serem exibidas.
function API.HoldGuildDepositPhotos(on)
    local g=st.guild
    if not g or g.closed then return end
    g.holdDepositPhotos=on or nil
    if on then return end
    local tab=currentGuildTab()
    local received=g.depositPhoto and g.depositPhoto[tab]
    g.depositPhoto=nil
    if received then
        addon.Performance.Timer("AccountInventory.After5",after,API.GUILD_READ_DELAY,safe(function()
            if st.guild==g and not g.holdDepositPhotos and not g.sweep then guildPassive(g,tab,received) end
        end,"inventory_guild"))
    end
end
local function guildSlotsChanged()
    local g=st.guild
    if not g or g.closed or g.waitingTabs then return end
    local tab=currentGuildTab()
    if g.sweep then
        local sw=g.sweep
        if sw.pending then
            if tab==sw.pending.tab then sw.answer(); return end
            if not tab then return end
            sw.pending.otherSlots=1
            if sw.assist then sw.finish("tab_changed") else return end
        end
    end
    local token={}
    local received=clock()
    g.readToken=token
    if g.holdDepositPhotos and tab then
        g.depositPhoto=g.depositPhoto or {}
        g.depositPhoto[tab]=received
        return
    end
    addon.Performance.Timer("AccountInventory.After6",after,API.GUILD_READ_DELAY,safe(function()
        if st.guild~=g or g.readToken~=token then return end
        if g.sweep and g.sweep.pending and g.sweep.pending.attempt==0 and g.sweep.pending.tab==tab then
            g.sweep.answer()
        elseif not g.sweep then guildPassive(g,tab,received) end
    end,"inventory_guild"))
end
-- onDone(ok, motivo, respondidas, total, relatório). Somente abas confirmadas entram em relatório.read.
function API.GuildSweep(onDone,options)
    local g=st.guild
    if not g or g.closed or not g.done then return false,"guild_reading" end
    if g.sweep then return false,"running" end
    if combat() then return false,"combat" end
    local origin=currentGuildTab()
    if not origin or not g.keep[origin] then return false,"guild_reading" end
    options=options or {}
    local sw={index=0,total=#g.tabs,read={},missing={},failed={},trace={},origin=origin,activeTab=origin,assist=options.assist}
    g.sweep=sw
    local order={origin}
    for _,tab in ipairs(g.tabs) do if tab~=origin then order[#order+1]=tab end end
    local function alive() return st.guild==g and g.sweep==sw end
    local step
    local function defer(delay,callback)
        addon.Performance.Timer("AccountInventory.After7",after,delay,safe(function() if alive() then callback() end end,"inventory_guild"))
    end
    local function guard()
        if combat() then return "combat" end
        if currentGuildTab()~=sw.activeTab then return "tab_changed" end
        return options.stop and options.stop()
    end
    local function evidence(request,answered)
        request.ms=math.floor(clock()-request.time+.5)
        request.answered=answered and 1 or 0
        sw.trace[#sw.trace+1]=request
    end
    local function restoreVisibleTab()
        if not st.guildOpen or currentGuildTab()==origin then return end
        API.SelectGuildTab(origin)
        sw.activeTab=origin
    end
    function sw.finish(reason)
        if not alive() then return end
        if sw.pending and not sw.pending.answered then evidence(sw.pending,false) end
        sw.pending=nil
        g.sweep=nil
        for _,tab in ipairs(g.tabs) do if not sw.read[tab] then sw.missing[#sw.missing+1]=tab end end
        if reason~="closed" and reason~="tab_changed" then restoreVisibleTab() end
        local read=g.read[origin]
        if read and read>0 and reason~="closed" then guildWindowCheck(g,origin,read,"sweep") end
        local count=#g.tabs-#sw.missing
        reason=reason or (#sw.missing>0 and "no_answer" or nil)
        st.lastGuildSweep=sw
        local sentinel=addon.SentinelAPI
        if sentinel and sentinel.GuildRead then pcall(sentinel.GuildRead,sw.trace,count,#g.tabs,reason==nil) end
        if count==0 and reason=="no_answer" then guildEmpty("no_answer",#sw.missing.." abas") end
        API.Invalidate()
        onDone(reason==nil,reason,count,#g.tabs,sw)
    end
    local function request(tab,attempt,restoring)
        local reason=guard()
        if reason then return sw.finish(reason) end
        local wait=API.GuildQueryWait()
        if wait>0 and attempt~=0 then return defer(math.max(.05,wait),function() request(tab,attempt,restoring) end) end
        local time=clock()
        local q={tab=tab,attempt=attempt,time=time,openedMs=math.floor(time-g.started+.5),
            previousMs=st.lastGuildQuery and math.floor(time-st.lastGuildQuery+.5) or -1,
            queries=(st.guildQueries or 0)+(attempt==0 and 0 or 1),otherSlots=0,otherTabs=0}
        sw.pending=q
        sw.answer=function()
            if sw.pending~=q or q.answered then return end
            evidence(q,true)
            defer(API.GUILD_READ_DELAY,function()
                if sw.pending~=q then return end
                sw.pending=nil
                local interrupted=guard()
                if interrupted then return sw.finish(interrupted) end
                if currentGuildTab()~=tab then return sw.finish("tab_changed") end
                local _,written=readGuildTab(g,tab)
                if written then
                    g.confirmed=g.confirmed or {}
                    g.confirmed[tab]=clock()
                    if not restoring then sw.read[tab]=true end
                elseif not restoring and attempt<2 then
                    return defer(API.GUILD_QUERY_GAP*(attempt+1),function() request(tab,attempt+1,false) end)
                elseif not written then
                    sw.failed[tab]=true
                    if sw.assist then return sw.finish("no_answer") end
                end
                if restoring then
                    if written then return sw.finish() end
                    return sw.finish("no_answer")
                end
                step()
            end)
        end
        if attempt~=0 then sw.activeTab=tab; guildQuery(g,tab) end
        defer(API.GUILD_SWEEP_WAIT+math.max(0,attempt-1)*2,function()
            if sw.pending~=q or q.answered then return end
            local interrupted=guard()
            if interrupted then return sw.finish(interrupted) end
            sw.pending=nil
            evidence(q,false)
            if tab~=origin then restoreVisibleTab() end
            if attempt<(restoring and 2 or tab==origin and 1 or 2) then
                return defer(API.GUILD_QUERY_GAP*(attempt+1),function() request(tab,attempt+1,restoring) end)
            end
            sw.failed[tab]=true
            if sw.assist or restoring or tab==origin then return sw.finish("no_answer") end
            step()
        end)
    end
    step=function()
        local reason=guard()
        if reason then return sw.finish(reason) end
        sw.index=sw.index+1
        local tab=order[sw.index]
        if not tab then
            if currentGuildTab()~=origin then return request(origin,1,true) end
            return sw.finish()
        end
        if options.progress then options.progress(sw.index,#order,tab) end
        local confirmed=g.confirmed and g.confirmed[tab]
        if confirmed and clock()-confirmed<=API.GUILD_RECENT*1000 then
            sw.read[tab]=true
            return step()
        end
        -- A janela pode ter recebido os espaços antes da inscrição do
        -- inventário. Só aproveitar a aba aberta, com ícones e links completos.
        if sw.assist and tab==origin and sw.index==1 then
            local shown,current,links,_,complete=guildWindowItems()
            if current==tab and complete and shown>0 and shown==links then
                local _,written=readGuildTab(g,tab)
                if written then
                    g.confirmed=g.confirmed or {}
                    g.confirmed[tab]=clock()
                    sw.read[tab]=true
                    return step()
                end
            end
        end
        request(tab,tab==origin and 0 or 1,false)
    end
    step()
    return true
end
function API.GuildSweeping() local g=st.guild; return g~=nil and g.sweep~=nil end
function API.GuildTabConfirmed(tab)
    local g=st.guild
    return g and not g.closed and g.confirmed and g.confirmed[tab]~=nil
end
-- Confirmações da mesma visita, sem aproveitar fotos persistidas nem consultar o servidor.
function API.GuildConfirmedTabs(visit)
    if not visit or st.guild~=visit or visit.closed then return end
    local read,missing={},{}
    for _,tab in ipairs(visit.tabs) do
        if visit.confirmed and visit.confirmed[tab] then read[tab]=true
        else missing[#missing+1]=tab end
    end
    return read,missing,#visit.tabs-#missing
end
function API.LastGuildSweep() return st.lastGuildSweep end
function API.CancelGuildSweep(reason)
    local g=st.guild
    if g and g.sweep then g.sweep.finish(reason or "cancel") end
end
-- Para o organizador da guilda: a mesma consulta (aba atual trocada e consultada, contada) e quanto falta para o intervalo
-- seguro desde a última consulta do NerdWow.
function API.GuildShow(tab)
    local g=st.guild
    if not st.guildOpen or not g or g.closed or combat() or not g.keep[tab] then return false end
    return guildQuery(g,tab)
end
function API.GuildQueryWait() return math.max(0,API.GUILD_QUERY_GAP*1000-(clock()-(st.lastGuildQuery or -1e9)))/1000 end
function API.CurrentGuildTab() return currentGuildTab() end

-- A foto persistida não tem posições. Reutilize o cache de espaços do cliente
-- apenas quando um evento confirmou a aba nesta visita.
function API.PrepareGuildDeposit(tabs,canContinue,onDone)
    local visit=st.guild
    local waitingForTabs=visit and visit.waitingTabs
    local origin,tab,queue,index,tries,sent=nil,nil,{},0,0,nil
    local began=clock()
    local function restore()
        if origin and st.guild==visit and not visit.closed and currentGuildTab()~=origin then
            local set=G("SetCurrentGuildBankTab")
            if set then pcall(set,origin) end
            addon.Performance.Timer("AccountInventory.After8",after,API.GuildQueryWait(),function()
                if st.guild==visit and not combat() and not visit.sweep and currentGuildTab()==origin then guildQuery(visit,origin) end
            end)
        end
    end
    local function finish(ok,reason)
        if not ok then restore() end
        onDone(ok,reason,origin,restore)
    end
    local function step()
        local reason=canContinue()
        if reason then return finish(false,reason) end
        if waitingForTabs and st.guild and st.guild~=visit and not visit.closed then
            visit=st.guild
            waitingForTabs=false
        end
        if not visit or st.guild~=visit or visit.closed then return finish(false,"closed") end
        if visit.sweep then return finish(false,"running") end
        if not origin then
            local current=currentGuildTab()
            if not (current and visit.keep[current]) then
                if clock()-began>=API.GUILD_SWEEP_WAIT*1000 then return finish(false,"no_answer") end
                return addon.Performance.Timer("AccountInventory.After9",after,.1,step)
            end
            origin,tab=current,current
            for id in pairs(tabs or {}) do
                if not visit.keep[id] then return finish(false,"no_view") end
            end
            for _,id in ipairs(visit.tabs) do if tabs and tabs[id] and id~=origin then queue[#queue+1]=id end end
        end
        while tab do
            local confirmed=visit.confirmed and visit.confirmed[tab]
            local active=currentGuildTab()==tab
            local time=clock()
            if confirmed and time-confirmed<=API.GUILD_RECENT*1000 then
                index=index+1
                tab,tries,sent=queue[index],0,nil
            else
                local since=sent or (index==0 and began)
                if since and time-since<API.GUILD_SWEEP_WAIT*1000 then return addon.Performance.Timer("AccountInventory.After10",after,.1,step) end
                if tries>=(index==0 and 1 or 2) then return finish(false,"no_answer") end
                local wait=API.GuildQueryWait()
                if wait>0 then return addon.Performance.Timer("AccountInventory.After11",after,math.max(.05,wait),step) end
                if index==0 and not active then return finish(false,"no_answer") end
                tries,sent=tries+1,time
                guildQuery(visit,tab)
                return addon.Performance.Timer("AccountInventory.After12",after,.1,step)
            end
        end
        finish(true)
    end
    step()
end

-- Dados do item (cache) ---------------------------------------------------------------------------------------------
local function expansionOf(id)
    if type(id)~="number" then return nil end
    -- Fora de 0..11 (o jogo às vezes informa 254 ou outro valor): "sem expansão", nunca inventada.
    if not S.Expansion(id) then return nil end
    return id
end
-- Aparência pela coleção da conta (0.29.0, filtro aparencia: do motor). Código e documentação da 12.1.7.71423:
--   C_Item.IsDressableItemByID(link): o item vira aparência? (falso: "nenhuma");
--   C_TransmogCollection.GetItemInfo(link) -> appearanceID, sourceID (itemModifiedAppearanceID);
--   C_TransmogCollection.AccountCanCollectSource(sourceID) -> hasItemData, canCollect (sem dados: pede e espera; não coletável:
--   "nenhuma");
--   a conta tem a aparência se tem esta fonte ou qualquer outra da mesma aparência: PlayerHasTransmogItemModifiedAppearance
--   em GetAllAppearanceSources(appearanceID).
-- O jogo não informa (devolve nil): item sem dados ainda (pedido com RequestLoadItemDataByID; ITEM_DATA_LOAD_RESULT e
-- TRANSMOG_COLLECTION_ITEM_UPDATE refazem), itens antigos sem aparência registrada e armas/armaduras de missão que não
-- entram na coleção. Nesses casos a resposta fica desconhecida (nil) e o item não é movido por regra de aparência.
-- Cache por itemString, limpo por TRANSMOG_COLLECTION_SOURCE_ADDED, _REMOVED e _UPDATED.
-- Um pedido de dados por item na sessão (RequestLoadItemDataByID); item que o jogo recusou (ITEM_DATA_LOAD_RESULT com
-- falha) não é pedido de novo. Devolve true quando pediu agora.
local function request(itemID)
    local C=G("C_Item")
    if not itemID or st.requested[itemID] or st.failed[itemID] or not (C and C.RequestLoadItemDataByID) then return false end
    st.requested[itemID]=true; st.waiting[itemID]=true
    pcall(C.RequestLoadItemDataByID,itemID)
    return true
end
local function appearanceOf(itemString,item)
    if item.classID~=2 and item.classID~=4 then return "nenhuma" end
    local cached=st.appear[itemString]
    if cached then return cached end
    local T,C=G("C_TransmogCollection"),G("C_Item")
    if not T or not T.GetItemInfo then return nil end
    local link=Acc.Link(itemString)
    if C and C.IsDressableItemByID and call(C.IsDressableItemByID,link)==false then st.appear[itemString]="nenhuma"; return "nenhuma" end
    local appearanceID,sourceID=call(T.GetItemInfo,link)
    if type(appearanceID)~="number" or type(sourceID)~="number" then
        -- 0.55.0 (Dev/Medição-de-desempenho.md, "Bolsa no autoteste"): item de missão ou antigo, sem aparência registrada,
        -- continua sem ela depois de carregar. O pedido sai uma vez por item na sessão; antes, cada ITEM_DATA_LOAD_RESULT
        -- refazia Groups() inteiro e pedia de novo, num laço sem fim (Refresh completo a cada ~0,25 s com a bolsa aberta).
        if request(item.itemID) then st.appearPending[itemString]=item.itemID end
        return nil
    end
    if T.AccountCanCollectSource then
        local hasData,canCollect=call(T.AccountCanCollectSource,sourceID)
        if hasData==false then st.appearPending[itemString]=item.itemID or true; return nil end
        if canCollect==false then st.appear[itemString]="nenhuma"; return "nenhuma" end
    end
    local known=T.PlayerHasTransmogItemModifiedAppearance and call(T.PlayerHasTransmogItemModifiedAppearance,sourceID)==true
    if not known and T.GetAllAppearanceSources then
        for _,other in ipairs(call(T.GetAllAppearanceSources,appearanceID) or {}) do
            if not known and call(T.PlayerHasTransmogItemModifiedAppearance,other)==true then known=true end
        end
    end
    st.appear[itemString]=known and "tenho" or "faltando"
    return st.appear[itemString]
end
API.Appearance=function(itemString) local item=API.Info(itemString); return item and item.appearance end
function API.Info(itemString, noRequest)
    if st.testInfo and st.testInfo[itemString] then return st.testInfo[itemString] end
    local cached=st.infos[itemString]
    if cached and not cached.pending then
        if cached.appearance==nil then cached.appearance=appearanceOf(itemString,cached) end
        return cached
    end
    local link=Acc.Link(itemString)
    local itemID=Acc.ItemID(itemString)
    local C=G("C_Item")
    if not C or not C.GetItemInfo then return {pending=true,itemID=itemID,link=link} end
    -- 0.28.0: itemLevel (4º, nível básico) e itemStackCount (8º, pilha máxima) para a ordem e o juntar da organização.
    local name,_,quality,baseLevel,reqLevel,_,_,stack,_,icon,_,classID,subclassID,bindType,expansionID,_,reagent=call(C.GetItemInfo,link)
    if type(name)~="string" then
        if not noRequest then request(itemID) end
        local item=cached or {pending=true,itemID=itemID,link=link,failed=itemID and st.failed[itemID] or nil}
        st.infos[itemString]=item
        return item
    end
    local ilvl=C.GetDetailedItemLevelInfo and call(C.GetDetailedItemLevelInfo,link)
    local item={itemID=itemID,link=link,name=name,quality=quality,reqLevel=reqLevel,icon=icon or (C.GetItemIconByID and call(C.GetItemIconByID,itemID)),
        classID=classID,subclassID=subclassID,bindType=bindType,expansion=expansionOf(expansionID),reagent=reagent==true,
        ilvl=(classID==2 or classID==4) and ilvl or nil,
        baseLevel=type(baseLevel)=="number" and baseLevel or nil,stack=type(stack)=="number" and stack or nil,
        className=C.GetItemClassInfo and call(C.GetItemClassInfo,classID) or nil,
        subclassName=C.GetItemSubClassInfo and call(C.GetItemSubClassInfo,classID,subclassID) or nil}
    item.appearance=appearanceOf(itemString,item)
    st.infos[itemString]=item
    return item
end
-- 0.55.0: aviso só com mudança real. Um aviso agendado por vez (0,25 s junta a rajada); st.notices conta os avisos de
-- dados de item e de aparência (o teste confere que um item que nunca carrega não gera aviso sem fim).
local function noticeSoon()
    if st.loadQueued then return end
    st.loadQueued=true
    addon.Performance.Timer("AccountInventory.After13",after,.25,function() st.loadQueued=false; st.notices=st.notices+1; notify() end)
end
-- Coleção mudou de verdade (fonte ganha ou perdida, coleção refeita): todas as aparências guardadas caem.
-- TRANSMOG_COLLECTION_ITEM_UPDATE só avisa que chegaram dados de transmog de algum item: refaz apenas as aparências
-- pendentes e avisa se alguma passou a ter resposta.
local function appearanceChanged(event)
    if event=="TRANSMOG_COLLECTION_ITEM_UPDATE" then
        local resolved=false
        for itemString in pairs(st.appearPending) do
            st.appearPending[itemString]=nil
            local item=st.infos[itemString]
            if item and not item.pending then
                item.appearance=appearanceOf(itemString,item)
                if item.appearance~=nil then resolved=true end
            end
        end
        if resolved then noticeSoon() end
        return
    end
    st.appear={}
    for _,item in pairs(st.infos) do item.appearance=nil end
    noticeSoon()
end
API.AppearanceChanged=appearanceChanged
-- ITEM_DATA_LOAD_RESULT(itemID, sucesso). Falha: o item não existe para o jogo (ausência permitida, não erro); fica
-- pendente na sessão, sem novo pedido nem aviso. Sucesso: avisa só se algum dado ou aparência esperava por ele.
local function dataLoaded(itemID,success)
    if not itemID then return end
    st.waiting[itemID]=nil
    if success==false then st.failed[itemID]=true; return end
    local changed=false
    for key,item in pairs(st.infos) do if item.pending and item.itemID==itemID then st.infos[key]=nil; changed=true end end
    for key,id in pairs(st.appearPending) do
        if id==itemID then
            st.appearPending[key]=nil
            local item=st.infos[key]
            if item and not item.pending then item.appearance=nil; changed=true end
        end
    end
    if changed then noticeSoon() end
end

-- Grupos para a busca e a dica ---------------------------------------------------------------------------------------
local PLACE_NAMES={bags="bolsas",bank="banco",warband="Bando de Guerra",guild="guilda",equip="equipado"}
API.PLACE_NAMES=PLACE_NAMES
function API.OwnerName(holder)
    if holder.kind=="warband" then return "Bando de Guerra" end
    if holder.kind=="guild" then
        for _,g in ipairs(st.store and st.store.Guilds() or {}) do if g.key==holder.owner then return g.name end end
        return holder.owner
    end
    local char=st.names and st.names[holder.owner]
    return char or holder.owner
end
-- "Thalyss, banco: 40" · "Bando de Guerra, aba 2: 120" · "Guilda, aba 3: 200".
function API.Where(holder)
    local owner=API.OwnerName(holder)
    if holder.kind=="warband" then return string.format("%s, aba %d",owner,holder.tab) end
    if holder.kind=="guild" then return string.format("%s (guilda), aba %d",owner,holder.tab) end
    local place=PLACE_NAMES[holder.place] or holder.place
    if holder.place=="bags" and holder.tab==2 then place="bolsa de reagentes" end
    if holder.place=="bank" then place="banco, aba "..holder.tab end
    return owner..", "..place
end
-- Lugar atual (sem "visto em"): as bolsas e o equipado do personagem em uso, e os bancos abertos agora.
function API.Live(holder)
    local me=st.me
    if holder.kind=="char" and me and holder.owner==me then return holder.place~="bank" or st.bankOpen end
    if holder.kind=="warband" then return st.bankOpen end
    if holder.kind=="guild" then return st.guild~=nil and not st.guild.closed end
    return false
end
function API.Groups()
    if st.groupsVersion==st.version and st.groups then return st.groups end
    local holdings={}
    if st.store then
        st.names={}
        for _,c in ipairs(st.store.Characters()) do st.names[c.guid]=c.name end
        st.store.Each(function(h) holdings[#holdings+1]=h end)
    end
    st.groups=S.Group(holdings,API.Info,API.OwnerName)
    st.groupsVersion=st.version
    -- Índice por itemID para a dica.
    st.byID={}
    for _,g in ipairs(st.groups) do
        local id=g.item.itemID or Acc.ItemID(g.holders[1] and g.holders[1].item)
        if id then st.byID[id]=st.byID[id] or {}; for _,h in ipairs(g.holders) do table.insert(st.byID[id],h) end end
    end
    return st.groups
end
function API.Holders(itemID)
    API.Groups()
    return st.byID and st.byID[itemID] or {}
end
function API.Characters() return st.store and st.store.Characters() or {} end
function API.Vocab()
    local chars={}
    for _,c in ipairs(API.Characters()) do chars[#chars+1]={key=c.guid,name=c.name,description=(c.realm or "")..(c.level and (" · nível "..c.level) or "")} end
    return {chars=chars}
end
function API.Invalidate(changed) notify(changed) end
function API.Listen(key,fn) st.listeners[key]=fn end
function API.Version() return st.version end
-- Avisos de dados de item e de aparência desde o início (testes e autoteste: parada, nenhum aviso sem mudança).
function API.Notices() return st.notices end
function API.Perf() return st.perf end
function API.BankOpen() return st.bankOpen end
function API.GuildOpen() return st.guildOpen==true end
function API.ResumeVisibleGuildVisit()
    local frame=G("GuildBankFrame")
    if not st.guildOpen and frame and frame.IsShown and frame:IsShown() then
        st.guildEvent="janela visível"
        guildOpened()
    end
end
function API.GuildKey() local me=API.Me(); return me and me.guild end
function API.Store() return st.store end
-- 0.56.4: a base real da conta, mesmo com a do teste em uso (UseStoreForTest). Itens novos já vistos (NewItemsAPI).
function API.RealStore() return st.realStore end
function API.Forget(guid)
    if not st.store or not st.store.Forget(guid) then return false end
    notify(); return true
end

-- Linha na dica dos itens ("Na conta: N" e quem tem) ------------------------------------------------------------------
API.TIP_LINES=6
function API.TooltipLines(itemID)
    local holders=API.Holders(itemID)
    if #holders==0 then return nil end
    local total=0
    local rows={}
    for _,h in ipairs(holders) do total=total+(h.count or 0); rows[#rows+1]=h end
    table.sort(rows,function(a,b) return (a.count or 0)>(b.count or 0) end)
    local limit=st.settings and st.settings.Read("invTipLines") or API.TIP_LINES
    local lines={{text=string.format("Na conta: %d",total),head=true}}
    for i,h in ipairs(rows) do
        if i>limit then lines[#lines+1]={text=string.format("+ %d lugares",#rows-limit)}; break end
        lines[#lines+1]={text=API.Where(h)..": "..(h.count or 0)}
    end
    return lines,total
end
local function onTooltip(tooltip,data)
    if not st.settings or st.settings.Read("invTooltip")==false then return end
    if type(tooltip)~="table" or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    local id=type(data)=="table" and readable(data.id)
    if type(id)~="number" then return end
    local lines=API.TooltipLines(id)
    if not lines then return end
    tooltip:AddLine(" ")
    for _,line in ipairs(lines) do
        if line.head then tooltip:AddLine(line.text,1,.82,0) else tooltip:AddLine(line.text,.85,.85,.85) end
    end
end
API.OnTooltip=onTooltip

-- Contrato ----------------------------------------------------------------------------------------------------------
-- options = { Store = handle de AccountInventory, Settings }
function API.Initialize(options)
    st.store,st.settings=options.Store,options.Settings
    st.realStore=st.store
    -- Sem a API de contêineres (cliente simulado ou restrito) não há o que fotografar: nenhum receptor é criado.
    if not rawget(_G,"CreateFrame") or not G("C_Container") then return end
    local events=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","BAG_UPDATE_DELAYED","PLAYER_EQUIPMENT_CHANGED","PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED","BANKFRAME_OPENED","BANKFRAME_CLOSED","PLAYERBANKSLOTS_CHANGED","PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",
        "BANK_TABS_CHANGED","GUILDBANKFRAME_OPENED","GUILDBANKFRAME_CLOSED","GUILDBANKBAGSLOTS_CHANGED","ITEM_DATA_LOAD_RESULT",
        "PLAYER_LEVEL_UP","PLAYER_GUILD_UPDATE","PLAYER_INTERACTION_MANAGER_FRAME_SHOW","PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
        "GUILDBANK_UPDATE_TABS","TRANSMOG_COLLECTION_SOURCE_ADDED","TRANSMOG_COLLECTION_SOURCE_REMOVED","TRANSMOG_COLLECTION_UPDATED",
        "TRANSMOG_COLLECTION_ITEM_UPDATE"}) do pcall(events.RegisterEvent,events,event) end
    local guildBanker=enum("PlayerInteractionType","GuildBanker",10)
    events:SetScript("OnEvent",addon.Performance.Wrap("AccountInventory.OnEvent",function(_,event,a,b)
        safe(function()
            if event=="PLAYER_ENTERING_WORLD" then local me=API.Me(); st.me=me and me.guid; st.forceNotify=true; mark("bags"); mark("equip"); return end
            if event=="PLAYER_REGEN_DISABLED" then st.combat=true; return end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false; if st.waitingCombat then st.waitingCombat=false; mark("bags") end; return end
            if event=="BAG_UPDATE_DELAYED" then mark("bags"); if st.bankOpen then mark("bank") end; return end
            if event=="PLAYER_EQUIPMENT_CHANGED" then mark("equip"); return end
            if event=="BANKFRAME_OPENED" then st.bankOpen=true; st.forceNotify=true; mark("bank"); return end
            if event=="BANKFRAME_CLOSED" then st.bankOpen=false; API.Invalidate(); return end
            if event=="PLAYERBANKSLOTS_CHANGED" or event=="PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" or event=="BANK_TABS_CHANGED" then
                if st.bankOpen then if event=="BANK_TABS_CHANGED" then st.forceNotify=true end; mark("bank") end; return end
            if event=="GUILDBANKFRAME_OPENED" then st.guildEvent=event; guildOpened(); return end
            if event=="GUILDBANKFRAME_CLOSED" then guildClosed(); return end
            if event=="PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and readable(a)==guildBanker then st.guildEvent="interaction_show"; guildOpened(); return end
            if event=="PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and readable(a)==guildBanker then guildClosed(); return end
            if event=="GLOBAL_MOUSE_UP" then guildClick(readable(a)); return end
            if event=="GUILDBANK_UPDATE_TABS" then guildTabsArrived(); return end
            if event=="GUILDBANKBAGSLOTS_CHANGED" then guildSlotsChanged(); return end
            if event=="ITEM_DATA_LOAD_RESULT" then dataLoaded(readable(a),readable(b)); return end
            if event:find("^TRANSMOG_COLLECTION_") then appearanceChanged(event); return end
            if event=="PLAYER_LEVEL_UP" or event=="PLAYER_GUILD_UPDATE" then st.forceNotify=true; mark("equip") end
        end,"inventory_event")()
    end))
    st.events=events
    -- Dica: pós-chamada do processador de dados da dica (não toca em frame seguro; vale para a bolsa da Blizzard, a do
    -- NerdWow, os bancos e os links do chat).
    local processor=G("TooltipDataProcessor")
    local kind=enum("TooltipDataType","Item",0)
    if processor and processor.AddTooltipPostCall then
        pcall(processor.AddTooltipPostCall,kind,function(tooltip,data) safe(onTooltip,"inventory_tooltip")(tooltip,data) end)
    end
end

-- Testes e autoteste: base em memória com dados fictícios (nada da conta real é tocado) e dados de item fixos.
function API.UseStoreForTest(store,info)
    if store then st.store=store; st.testInfo=info else st.store=st.realStore; st.testInfo=nil end
    st.groups=nil
    notify()
end
function API.SetBankOpenForTest(value) st.bankOpen=value==true end
function API.SetMeForTest(guid) st.me=guid end
function API.Flush() safe(flush,"inventory_flush")() end
function API.GuildState() return st.guild end
