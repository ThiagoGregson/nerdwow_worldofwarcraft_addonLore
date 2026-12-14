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
    infos={},waiting={},perf={scans=0,totalMs=0,maxMs=0,last=nil},photographed={},testInfo=nil,realStore=nil,appear={}}
API.SETTLE=.4
API.GUILD_WAIT=1.5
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
local function notify()
    st.version=st.version+1
    for _,fn in pairs(st.listeners) do pcall(fn) end
end
local function photographed(place,slots,ms)
    if st.photographed[place] then return end
    st.photographed[place]=true
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.InventoryPhoto then pcall(sentinel.InventoryPhoto,place,slots,ms) end
end
local function measure(place,fn)
    local t0=clock()
    local slots=fn()
    local ms=clock()-t0
    local p=st.perf
    p.scans=p.scans+1; p.totalMs=p.totalMs+ms; if ms>p.maxMs then p.maxMs=ms end
    p.last={place=place,ms=ms,slots=slots}
    photographed(place,slots,ms)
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
    measure("bags",function()
        local t=now()
        photos().SetTab(me.guid,"bags",1,(function() local l={}; for b=0,4 do bagEntries(b,l) end; return l end)(),t)
        photos().SetTab(me.guid,"bags",2,bagEntries(5,{}),t)
        return slotsOf({0,1,2,3,4,5})
    end)
end
function SCANS.equip(me)
    measure("equip",function()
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
        photos().SetTab(me.guid,"equip",1,list,now())
        return 19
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
    local ids=bankTabs("Character")
    if ids then
        measure("bank",function()
            local keep,t,slots={},now(),0
            for _,bag in ipairs(ids) do
                local tab=bag-Acc.BANK_FIRST+1
                if tab>=1 and tab<=Acc.MAX_TABS then keep[tab]=true; photos().SetTab(me.guid,"bank",tab,bagEntries(bag,{}),t); slots=slots+slotsOf({bag}) end
            end
            photos().KeepTabs(me.guid,"bank",keep)
            return slots
        end)
    end
    local account=bankTabs("Account")
    if account then
        measure("warband",function()
            local keep,t,slots={},now(),0
            for _,bag in ipairs(account) do
                local tab=bag-Acc.WARBAND_FIRST+1
                if tab>=1 and tab<=Acc.MAX_TABS then keep[tab]=true; photos().SetTab("warband","warband",tab,bagEntries(bag,{}),t); slots=slots+slotsOf({bag}) end
            end
            photos().KeepTabs("warband","warband",keep)
            return slots
        end)
    end
end

-- Fila: cada lugar sujo é fotografado depois de API.SETTLE s; em combate espera o fim dele.
local function flush()
    st.queued=false
    if not photos() or photos().ReadOnly() then return end
    if combat() then st.waitingCombat=true; return end
    local me=scanCharacter()
    if not me then return end
    local changed=false
    for place in pairs(st.dirty) do
        st.dirty[place]=nil
        if SCANS[place] then SCANS[place](me); changed=true end
    end
    if changed then API.Invalidate() end
end
-- 0.30.0: durante a organização dos bancos, cada movimento dispara BAG_UPDATE_DELAYED; a foto inteira do banco a cada um
-- deles pesava no quadro. Hold(lugar, true) adia as fotos do lugar; Hold(lugar, false) tira uma só no fim.
st.hold,st.deferred={},{}
local function mark(place)
    if st.hold[place] then st.deferred[place]=true; return end
    st.dirty[place]=true
    if st.queued then return end
    st.queued=true
    after(API.SETTLE,safe(flush,"inventory_flush"))
end
API.Mark=mark
function API.Hold(place,on)
    if on then st.hold[place]=true; return end
    st.hold[place]=nil
    if st.deferred[place] then st.deferred[place]=nil; mark(place) end
end

-- Banco da guilda: aba por aba, só as que o personagem vê. ----------------------------------------------------------
local function guildTabInfo(tab)
    local name,_,viewable=call(G("GetGuildBankTabInfo"),tab)
    return viewable==true,name
end
local function readGuildTab(g,tab)
    local list={}
    for slot=1,API.GUILD_SLOTS do
        local link=call(G("GetGuildBankItemLink"),tab,slot)
        if type(link)=="string" then
            local _,itemCount=call(G("GetGuildBankItemInfo"),tab,slot)
            list[#list+1]={item=link,count=itemCount or 1}
        end
    end
    g.items=(g.items or 0)+#list
    photos().SetTab(g.key,"guild",tab,list,now())
end
-- 0.28.0: a abertura do banco da guilda que termina sem nenhuma aba gravada vira registro no diagnóstico, com o motivo
-- (no_guild, combat, read_only, no_tabs, no_viewable, no_slots). Uma vez por motivo e sessão.
local GUILD_REASONS={
    no_guild="o jogo ainda não informou a guilda do personagem (GetGuildInfo vazio)",
    combat="o banco abriu em combate; a leitura fica para a próxima abertura",
    read_only="a base da conta está só para leitura (esquema mais novo)",
    no_tabs="o jogo não informou nenhuma aba (GetNumGuildBankTabs = 0) nem depois de GUILDBANK_UPDATE_TABS",
    no_viewable="nenhuma aba pode ser vista por este posto (isViewable falso em todas)",
    no_slots="as abas visíveis responderam sem nenhum item",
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
local function guildNext()
    local g=st.guild
    if not g or not photos() then return end
    g.index=g.index+1
    local tab=g.tabs[g.index]
    if not tab then
        -- Só apaga abas antigas quando alguma foi lida agora: resposta vazia do servidor não esvazia a base.
        if #g.tabs>0 then photos().KeepTabs(g.key,"guild",g.keep) end
        g.done=true
        local ms=clock()-g.started
        if (g.items or 0)>0 then photographed("guild",#g.tabs*API.GUILD_SLOTS,ms) else guildEmpty("no_slots",#g.tabs.." abas") end
        API.Invalidate()
        return
    end
    g.current=tab
    local token={}
    g.token=token
    local query=G("QueryGuildBankTab")
    if query then pcall(query,tab) end
    -- Sem resposta a tempo: lê o que o cliente já tem e segue.
    after(API.GUILD_WAIT,function() if st.guild==g and g.token==token then safe(function() readGuildTab(g,tab); guildNext() end,"inventory_guild")() end end)
end
-- Abertura (0.28.0). No Retail 12.1.7 a janela do banco da guilda abre pelo gerenciador de interação
-- (Blizzard_GuildBankUI_Bootstrap: RegisterPlayerInteraction(Enum.PlayerInteractionType.GuildBanker = 10), evento
-- PLAYER_INTERACTION_MANAGER_FRAME_SHOW). GUILDBANKFRAME_OPENED só é roteado no código do Classic (Blizzard_Game/TBC/
-- EventRouting.lua): escutar só ele deixava a guilda sem nenhuma aba, em silêncio. Os dois caminhos chegam aqui; a
-- segunda chegada com a leitura em andamento é ignorada. As abas podem chegar depois da abertura (GUILDBANK_UPDATE_TABS,
-- o mesmo evento em que GuildBankFrameMixin escolhe a aba): sem abas, espera esse evento ou API.GUILD_TABS_WAIT s e
-- tenta uma vez mais.
API.GUILD_TABS_WAIT=3
local function guildOpened(retry)
    if st.guild and not st.guild.closed and not retry then return end
    st.guildOpen=true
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
            local g={key=me.guild,tabs={},keep={},index=0,started=clock(),waitingTabs=true}
            st.guild=g
            after(API.GUILD_TABS_WAIT,safe(function() if st.guild==g and g.waitingTabs then g.waitingTabs=false; guildOpened(true) end end,"inventory_guild"))
            return
        end
        st.guild={key=me.guild,tabs={},keep={},index=0,started=clock(),done=true}
        guildEmpty(n==0 and "no_tabs" or "no_viewable",n.." abas")
        return
    end
    st.guild={key=me.guild,tabs=tabs,keep=keep,index=0,started=clock()}
    guildNext()
end
local function guildTabsArrived()
    local g=st.guild
    if g and g.waitingTabs then g.waitingTabs=false; guildOpened(true) end
end
local function guildClosed()
    st.guildOpen=false
    if st.guild then st.guild.closed=true; st.guild=nil end
    API.Invalidate()
end
local function guildSlotsChanged()
    local g=st.guild
    if not g or g.done or not g.current then return end
    local tab=g.current
    g.current=nil; g.token=nil
    readGuildTab(g,tab)
    after(.35,safe(guildNext,"inventory_guild"))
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
        if item.itemID and not st.waiting[item.itemID] and C and C.RequestLoadItemDataByID then st.waiting[item.itemID]=true; pcall(C.RequestLoadItemDataByID,item.itemID) end
        return nil
    end
    if T.AccountCanCollectSource then
        local hasData,canCollect=call(T.AccountCanCollectSource,sourceID)
        if hasData==false then return nil end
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
function API.Info(itemString)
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
        if itemID and not st.waiting[itemID] and C.RequestLoadItemDataByID then st.waiting[itemID]=true; pcall(C.RequestLoadItemDataByID,itemID) end
        local item=cached or {pending=true,itemID=itemID,link=link}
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
local function appearanceChanged()
    st.appear={}
    for _,item in pairs(st.infos) do item.appearance=nil end
    if not st.appearQueued then
        st.appearQueued=true
        after(.25,function() st.appearQueued=false; notify() end)
    end
end
API.AppearanceChanged=appearanceChanged
local function dataLoaded(itemID)
    if not itemID then return end
    st.waiting[itemID]=nil
    for key,item in pairs(st.infos) do if item.pending and item.itemID==itemID then st.infos[key]=nil end end
    if not st.loadQueued then
        st.loadQueued=true
        after(.25,function() st.loadQueued=false; notify() end)
    end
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
function API.Invalidate() notify() end
function API.Listen(key,fn) st.listeners[key]=fn end
function API.Version() return st.version end
function API.Perf() return st.perf end
function API.BankOpen() return st.bankOpen end
function API.GuildOpen() return st.guildOpen==true end
function API.GuildKey() local me=API.Me(); return me and me.guild end
function API.Store() return st.store end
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
    events:SetScript("OnEvent",function(_,event,a,b)
        safe(function()
            if event=="PLAYER_ENTERING_WORLD" then local me=API.Me(); st.me=me and me.guid; mark("bags"); mark("equip"); return end
            if event=="PLAYER_REGEN_DISABLED" then st.combat=true; return end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false; if st.waitingCombat then st.waitingCombat=false; mark("bags") end; return end
            if event=="BAG_UPDATE_DELAYED" then mark("bags"); if st.bankOpen then mark("bank") end; return end
            if event=="PLAYER_EQUIPMENT_CHANGED" then mark("equip"); return end
            if event=="BANKFRAME_OPENED" then st.bankOpen=true; mark("bank"); return end
            if event=="BANKFRAME_CLOSED" then st.bankOpen=false; API.Invalidate(); return end
            if event=="PLAYERBANKSLOTS_CHANGED" or event=="PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" or event=="BANK_TABS_CHANGED" then
                if st.bankOpen then mark("bank") end; return end
            if event=="GUILDBANKFRAME_OPENED" then st.guildEvent=event; guildOpened(); return end
            if event=="GUILDBANKFRAME_CLOSED" then guildClosed(); return end
            if event=="PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and readable(a)==guildBanker then st.guildEvent="interaction_show"; guildOpened(); return end
            if event=="PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and readable(a)==guildBanker then guildClosed(); return end
            if event=="GUILDBANK_UPDATE_TABS" then guildTabsArrived(); return end
            if event=="GUILDBANKBAGSLOTS_CHANGED" then guildSlotsChanged(); return end
            if event=="ITEM_DATA_LOAD_RESULT" then dataLoaded(readable(a)); return end
            if event:find("^TRANSMOG_COLLECTION_") then appearanceChanged(); return end
            if event=="PLAYER_LEVEL_UP" or event=="PLAYER_GUILD_UPDATE" then mark("equip") end
        end,"inventory_event")()
    end)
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
