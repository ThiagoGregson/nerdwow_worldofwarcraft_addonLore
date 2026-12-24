local _,addon=...
-- Organizar os bancos no jogo (Roadmap 3.8, etapa 2; Dev/Organização-dos-bancos.md). Lê o banco aberto, monta o plano com
-- Inventory/BankOrganizer.lua e executa um passo por vez, esperando as travas e as respostas do servidor.
--
-- API pública da 12.1.7.71423 (ContainerDocumentation, BankDocumentation, GuildBankDocumentation, Blizzard_GuildBankUI):
--   * Banco do personagem e Bando de Guerra: C_Bank.FetchPurchasedBankTabIDs/FetchPurchasedBankTabData(Enum.BankType),
--     C_Bank.ShouldUsePlayerBagsInBank, C_Container.GetContainerNumSlots/GetContainerItemInfo (isLocked),
--     C_Container.PickupContainerItem (pega; com algo no cursor, põe ou troca) e C_Container.SplitContainerItem.
--     C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, ItemLocation) diz o que o Bando de Guerra aceita das bolsas.
--   * Guilda: GetGuildBankTabInfo (isViewable, canDeposit, numWithdrawals, remainingWithdrawals), GetGuildBankItemInfo
--     (locked), GetGuildBankItemLink, PickupGuildBankItem e SplitGuildBankItem. O registro de transações continua sem ser
--     pedido nem lido.
--   * Travas: ITEM_LOCK_CHANGED, BAG_UPDATE_DELAYED, GUILDBANK_ITEM_LOCK_CHANGED e GUILDBANKBAGSLOTS_CHANGED.
-- Nenhuma dessas funções tem restrição de evento de hardware na documentação gerada da 12.1.7 (só SecretArguments
-- AllowedWhenUntainted), e addons publicados para a 12.1.7 organizam bancos sem um clique por passo. Mesmo assim: um
-- ADDON_ACTION_BLOCKED ou ADDON_ACTION_FORBIDDEN do NerdWow para tudo e passa a execução para "um clique por passo".
-- Regras: só começa por um clique do jogador, com o banco aberto e fora de combate; combate, banco fechado, cursor ocupado
-- por outra coisa ou servidor sem resposta param com segurança, e nada fica no cursor (ClearCursor devolve ao lugar).
local API={}
addon.BankOrganizerAPI=API
local O=addon.BankOrganizer
local Acc=addon.AccountInventory
API.TICK=.1          -- tique de conferência (travas e confirmação do servidor)
API.STEP_TIMEOUT=6   -- servidor sem resposta num passo: relê as abas do passo e refaz o plano
-- 0.30.0: ritmo. Entre um movimento e o seguinte: confirmação do servidor (trava liberada e espaço atualizado) e depois um
-- respiro (opções orgPace e orgPaceGuild, de API.PACE_MIN a API.PACE_MAX s). O respiro cresce sozinho (×API.PACE_GROW) quando a
-- confirmação demora mais de API.SLOW_CONFIRM_MS ou um quadro do NerdWow passa de API.FRAME_BUDGET_MS, e volta a diminuir
-- (×API.PACE_CALM) depois de API.CALM_STEPS passos tranquilos, sem ficar abaixo do escolhido.
API.PACE_MIN,API.PACE_MAX=.2,2
API.PACE_DEFAULT,API.PACE_GUILD_DEFAULT=.35,.8
API.PACE_GROW,API.PACE_CALM,API.CALM_STEPS=1.5,.8,4
API.SLOW_CONFIRM_MS=1500
API.FRAME_BUDGET_MS=8
API.PLAN_BUDGET_MS=2       -- margem para o coletor e o trabalho do cliente no mesmo quadro
API.RUN_BUDGET_MS=2        -- margem para o evento do jogo, a janela e o coletor entre fatias da execução
API.UI_PROGRESS_MS=250     -- a barra e as linhas do progresso: no máximo 4 vezes por segundo
API.UI_FULL_MS=500         -- redesenho completo durante a execução: no máximo 2 vezes por segundo
API.GUILD_SLOTS=98
local st={settings=nil,listeners={},run=nil,plan=nil,scope=nil,lastResult=nil,events=nil,button=nil,me=nil}

local function G(name) return rawget(_G,name) end
local function plain(value) local f=G("issecretvalue"); if f and f(value) then return nil end; return value end
local function call(fn,...)
    if type(fn)~="function" then return nil end
    local r={pcall(fn,...)}
    if not r[1] then return nil end
    for i=2,#r do r[i]=plain(r[i]) end
    return unpack(r,2,#r)
end
local function enum(group,name,fallback) local e=G("Enum"); local t=e and e[group]; return t and t[name] or fallback end
local function clock() local f=G("debugprofilestop"); return f and f() or 0 end
local function now() local f=G("GetServerTime"); return f and plain(f()) or 0 end
local function combat() local f=G("InCombatLockdown"); return (st.combat or (f and f()==true)) and true or false end
local function after(delay,fn) local t=G("C_Timer"); if t and t.After then t.After(delay,fn) end end
local function read(key) return st.settings and st.settings.Read(key) end
local function inv() return addon.AccountInventoryAPI end
-- Avisos à tela. Durante a execução: "progress" (só a barra e as linhas do progresso) no máximo a cada API.UI_PROGRESS_MS e
-- o redesenho completo no máximo a cada API.UI_FULL_MS, com um aviso final atrasado para não perder o último estado.
local function notifyNow(kind)
    st.uiMs=st.uiMs or 0
    -- 0.33.0: o redesenho dentro do quadro de um tique conta como a etapa "janela".
    local run=st.run
    local f=G("debugprofilestop"); local t0=f and f() or 0
    for _,fn in pairs(st.listeners) do
        local ok,fault=addon.DiagnosticAPI.Try(fn,kind)
        if not ok then addon.DiagnosticAPI.Record("interface","organizer_listener_failed",fault,{stage="organizer_notify"}) end
    end
    if run and run.parts and f then run.parts["janela"]=(run.parts["janela"] or 0)+(f()-t0) end
end
local function notify(kind)
    local running=st.run and not st.run.finished
    if not running then notifyNow(kind); return end
    local f=G("debugprofilestop"); local t=f and f() or 0
    local gap=kind=="progress" and API.UI_PROGRESS_MS or API.UI_FULL_MS
    local key=kind=="progress" and "progress" or "full"
    st.uiLast=st.uiLast or {}
    if t-(st.uiLast[key] or -1e9)>=gap then st.uiLast[key]=t; notifyNow(kind); return end
    st.uiPending=st.uiPending or {}
    if st.uiPending[key] then return end
    st.uiPending[key]=true
    local timer=G("C_Timer")
    if timer and timer.After then addon.Performance.Timer("BankOrganizer.AfterGap",timer.After,gap/1000,function()
        st.uiPending[key]=nil
        local f2=G("debugprofilestop"); st.uiLast[key]=f2 and f2() or 0
        notifyNow(kind)
    end) end
end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","organize_failed",fault,{stage=stage}) end
        return ok
    end
end

-- Categorias e regras (perfil) ---------------------------------------------------------------------------------------------
-- Regras e categorias vêm de OrganizerSettings. As preferências de uso seguem em Settings.
local function character()
    local a=inv()
    local me=a and a.Me()
    return me and me.guid
end
function API.Setting(key) return read(key) end
function API.Model()
    if st.sample then return st.sample.model or O.EmptyModel() end
    return st.options and st.options.Model() or O.EmptyModel()
end
function API.SetModel(model)
    if st.preparing or st.guildAssist or (st.run and not st.run.finished) then return false end
    st.catalog=nil
    if st.sample then st.sample.model=O.CleanModel(model)
    elseif not (st.options and st.options.SetModel(model)) then return false end
    st.plan,st.scope,st.planError=nil,nil,nil
    notify()
    return true
end
function API.Learned() return O.DecodeGather(read("orgGather") or "") end
-- 0.34.0: ordem manual por categoria (orgOrder; na amostra, sample.order).
function API.Order()
    if st.sample then return O.CleanOrder(st.sample.order) end
    return st.options and st.options.Order() or {}
end
function API.PageTargets()
    if st.sample then return st.sample.pageTargets or {} end
    return st.options and st.options.PageTargets() or {}
end
function API.DrawingMigrated(id)
    if st.sample then return st.sample.pagesMigrated and st.sample.pagesMigrated[id] end
    return st.options and st.options.DrawingMigrated(id)
end
function API.SaveDrawing(id,order,targets,migration)
    if st.preparing or st.guildAssist or (st.run and not st.run.finished) then return false end
    if st.sample then
        local all=API.Order(); all[id]=order
        st.sample.order=O.CleanOrder(all)
        st.sample.pageTargets=st.sample.pageTargets or {}; st.sample.pageTargets[id]=targets
        st.sample.pagesMigrated=st.sample.pagesMigrated or {}; st.sample.pagesMigrated[id]=true
    elseif not (st.options and st.options.SaveDrawing(id,order,targets,migration)) then return false end
    st.catalog=nil; st.plan,st.scope,st.planError=nil,nil,nil
    if not migration then notify() end
    return true
end
function API.SetOrder(order)
    st.catalog=nil
    if st.sample then st.sample.order=O.CleanOrder(order); notify(); return true end
    local ok=st.options and st.options.SetOrder(order)
    notify()
    return ok
end
-- Move o item para a posição to da lista que a tela mostra (list = itemIDs na ordem) e grava a categoria inteira.
function API.Reorder(catID,list,itemID,to)
    local order,changed=O.Reorder(API.Order(),catID,list,itemID,to)
    if not changed then return false end
    return API.SetOrder(order)
end
function API.ResetOrder(catID) return API.SaveDrawing(catID,nil,nil,false) end
function API.HasManualOrder(catID) return API.Order()[catID]~=nil end
-- Catálogo pronto para o plano e a tela; refeito quando o modelo, a tabela de coleta, a ordem manual ou a amostra mudam.
-- A chave inclui o texto bruto da conta (sem decodificar a cada redesenho); na amostra, quem muda o modelo ou a ordem
-- limpa o catálogo.
function API.Catalog()
    local categoryText,orderText
    if st.options then categoryText,orderText=st.options.CategoryKey() end
    local key=st.sample and "amostra" or table.concat({categoryText or "",orderText or "",read("orgGather") or ""},"|")
    if st.catalog and st.catalogKey==key then return st.catalog end
    local model=API.Model()
    local vocab=inv() and inv().Vocab() or {chars={}}
    st.catalog=O.Catalog(model,vocab,API.Learned(),API.Order())
    local targets=API.PageTargets()
    st.catalog.pageTargets=next(targets) and targets or nil
    st.catalogKey=key
    return st.catalog
end
function API.CategoryByID(id) return API.Catalog().byID[id] end
function API.Rules()
    if st.sample then return st.sample.rules end
    return st.options and st.options.Rules(character(),API.GuildKey()) or {}
end
-- rule = { accept, misc, dir } (campos ausentes mantêm o atual).
function API.SetRule(key,rule)
    local changesPlan=rule.accept~=nil or rule.misc~=nil or rule.dir~=nil
    if changesPlan and (st.preparing or st.guildAssist or (st.run and not st.run.finished)) then return false end
    if st.sample then st.sample.rules=O.SetTabRule(st.sample.rules,key,rule)
    elseif not (st.options and st.options.SetRule(character(),API.GuildKey(),key,rule)) then return false end
    if changesPlan then st.plan,st.scope,st.planError=nil,nil,nil end
    notify(); return true
end
-- Organizador da guilda por guilda (0.34.0) ---------------------------------------------------------------------------------
-- O mesmo escopo da regra da aba vale para o modo da guilda.
function API.GuildKey()
    if st.sample then return st.sample.guild end
    local a=inv(); local me=a and a.Me()
    return me and me.guild or nil
end
function API.GuildName()
    if st.sample then return st.sample.guild end
    local a=inv()
    local me=a and a.Me()
    return me and me.guildName
end
function API.GuildModes()
    if st.sample then return st.sample.guildModes or (st.sample.guild and {[st.sample.guild]="tudo"} or {}) end
    local guild=API.GuildKey()
    return guild and {[guild]=API.GuildMode(guild)} or {}
end
function API.GuildMode(guildKey)
    guildKey=guildKey or API.GuildKey()
    if not guildKey then return O.GUILD_MODE_DEFAULT end
    if st.sample then return O.GuildMode(API.GuildModes(),guildKey) end
    return st.options and st.options.GuildMode(character(),guildKey) or O.GUILD_MODE_DEFAULT
end
function API.GuildOn(guildKey) return API.GuildMode(guildKey)~="nao" end
function API.SetGuildMode(guildKey,mode)
    guildKey=guildKey or API.GuildKey()
    if not guildKey then return false end
    if st.sample then st.sample.guildModes=O.SetGuildMode(API.GuildModes(),guildKey,mode); notify(); return true end
    local ok=st.options and st.options.SetGuildMode(character(),guildKey,mode)
    if ok and st.guildAssist and guildKey==API.GuildKey() and API.GuildMode(guildKey)~=st.guildAssist.guildMode then
        st.guildAssist,st.guildScan=nil,nil
    end
    notify()
    return ok
end
function API.GuildOwn()
    return not st.sample and st.options and st.options.GuildOwn(character(),API.GuildKey()) or false
end
local function scopeEditable()
    return not st.sample and st.options and not st.preparing and not (st.run and (not st.run.finished or st.run.verifying))
        and not (addon.BankProof and addon.BankProof.Active())
end
function API.SetGuildOwn(active)
    if type(active)~="boolean" or not scopeEditable() then return false end
    if active==API.GuildOwn() then return true end
    local ok=st.options.SetGuildOwn(character(),API.GuildKey(),active)
    if ok then API.ClearPlan() end
    return ok
end
function API.CanCopyGuild()
    return scopeEditable() and st.options.CanCopyGuild(character(),API.GuildKey())
end
function API.CopyGuild()
    if not API.CanCopyGuild() then return false end
    local ok=st.options.CopyGuild(character(),API.GuildKey())
    if ok then API.ClearPlan() end
    return ok
end
-- Categorias com aba na guilda do personagem (nas visitas ao banco, o que é delas espera a guilda): id -> número da primeira
-- aba da guilda que aceita. 0.34.0: com o organizador da guilda em "Não mexer", nenhuma (o item vai para o Bando de Guerra).
function API.GuildCats(rules,guildKey)
    if not guildKey or not API.GuildOn(guildKey) then return nil end
    local set,any={},false
    for _,r in ipairs(rules or {}) do
        local kind,owner,tab=O.ParseTabKey(r.key)
        if kind=="guild" and owner==guildKey and not r.misc then
            for _,id in ipairs(r.accept) do if not set[id] or tab<set[id] then set[id]=tab end; any=true end
        end
    end
    return any and set or nil
end
-- Nome e ícone da aba de banco: os do jogo (C_Bank.FetchPurchasedBankTabData, GetGuildBankTabInfo) quando há, senão "Aba N".
local tabNames,tabIcons={},{}
function API.GuildTabLabel(tab) return tabNames["g"..tostring(tab)] or ("Aba "..tostring(tab)) end

-- Abas conhecidas de cada banco ------------------------------------------------------------------------------------------
-- { key, kind, tab (1..), id (BagIndex ou aba da guilda), label, live, seen }. Banco do personagem: só o atual.
function API.Tabs(kind,yield)
    if st.sample then
        local list={}
        for _,c in ipairs(st.sample.containers) do
            local bank=c.bank or (c.guild and "guild") or st.sample.kind
            if not c.bag and bank==kind then
                local n=0; for _ in pairs(c.items) do n=n+1 end
                list[#list+1]={key=c.key,kind=kind,tab=c.tab,id=c.id,label=c.label,live=API.IsOpen(kind),gameName=c.label,gameIcon=c.icon,count=n,slots=c.slots}
            end
        end
        return list
    end
    local a=inv()
    local me=a and a.Me()
    local list={}
    local store=a and a.Store()
    if kind=="bank" then
        if not me then return list end
        local char=store and store.Character(me.guid)
        local place=char and char.places and char.places.bank
        for tab=1,Acc.MAX_TABS do
            if place and place.tabs[tab] then
                local id=Acc.BagIndexOf("bank",tab)
                list[#list+1]={key=O.TabKey("bank",me.guid,id),kind=kind,tab=tab,id=id,label=tabNames[id] or ("Aba "..tab),seen=place.seen[tab]}
            end
        end
    elseif kind=="warband" then
        local root=store and store.Root()
        local place=root and root.warband
        for tab=1,Acc.MAX_TABS do
            if place and place.tabs[tab] then
                local id=Acc.BagIndexOf("warband",tab)
                list[#list+1]={key=O.TabKey("warband",nil,id),kind=kind,tab=tab,id=id,label=tabNames[id] or ("Aba "..tab),seen=place.seen[tab]}
            end
        end
    elseif kind=="guild" then
        local key=me and me.guild
        local root=store and store.Root()
        local guild=key and root and root.guilds and root.guilds[key]
        local place=guild and guild.place
        for tab=1,Acc.MAX_TABS do
            if place and place.tabs[tab] then
                list[#list+1]={key=O.TabKey("guild",key,tab),kind=kind,tab=tab,id=tab,label=tabNames["g"..tab] or ("Aba "..tab),seen=place.seen[tab]}
            end
        end
    end
    local live=API.IsOpen(kind)
    -- 0.33.0: com o banco aberto, o nome e o ícone atuais vêm do jogo.
    if live then
        if kind=="guild" then
            for tab=1,math.min(call(G("GetNumGuildBankTabs")) or 0,Acc.MAX_TABS) do
                local name,icon=call(G("GetGuildBankTabInfo"),tab)
                if type(name)=="string" and name~="" then tabNames["g"..tab]=name; tabIcons["g"..tab]=icon end
                if me and me.guild then
                    local found=false; for _,t in ipairs(list) do if t.tab==tab then found=true; break end end
                    if not found then list[#list+1]={key=O.TabKey(kind,me.guild,tab),kind=kind,tab=tab,id=tab,label=name or ("Aba "..tab)} end
                end
            end
        else
            local bank=G("C_Bank")
            local bankType=enum("BankType",kind=="bank" and "Character" or "Account",kind=="bank" and 0 or 2)
            for _,d in ipairs(bank and call(bank.FetchPurchasedBankTabData,bankType) or {}) do
                if type(d)=="table" and type(d.ID)=="number" and type(d.name)=="string" and d.name~="" then tabNames[d.ID]=d.name; tabIcons[d.ID]=plain(d.icon) end
            end
            local purchased=bank and call(bank.FetchPurchasedBankTabIDs,bankType)
            if type(purchased)=="table" and me then
                local known={}; for _,t in ipairs(list) do known[t.id]=t end
                list={}
                for _,id in ipairs(purchased) do
                    local tab=id-(kind=="bank" and Acc.BANK_FIRST or Acc.WARBAND_FIRST)+1
                    list[#list+1]=known[id] or {key=O.TabKey(kind,me.guid,id),kind=kind,tab=tab,id=id,label=tabNames[id] or ("Aba "..tab)}
                end
            end
        end
    end
    for _,t in ipairs(list) do
        if yield then yield() end
        t.live=live
        -- 0.33.0: nome e ícone do jogo (para "Agora" e o original) e quantas pilhas a foto guardou.
        local k=kind=="guild" and ("g"..t.tab) or t.id
        t.gameName,t.gameIcon=tabNames[k] or t.label,tabIcons[k]
        if store then
            local photo
            if kind=="bank" then local c=store.Character(me.guid); photo=c and c.places and c.places.bank
            elseif kind=="warband" then photo=store.Root().warband
            else local gg=store.Root().guilds and store.Root().guilds[me and me.guild]; photo=gg and gg.place end
            local text=photo and photo.tabs[t.tab]
            t.count=type(text)=="string" and #Acc.Decode(text,yield) or 0
        end
    end
    return list
end
function API.DrawingPages(catID)
    local tabs={}
    for _,kind in ipairs({"bank","warband","guild"}) do
        for _,tab in ipairs(API.Tabs(kind)) do tabs[#tabs+1]=tab end
    end
    return O.DrawingPages(tabs,API.Rules(),catID,API.Model().order[catID]==O.ORDER_WARBAND)
end
local function drawingTabs()
    local tabs={}
    local rules=API.Rules()
    for _,kind in ipairs({"bank","warband","guild"}) do
        for _,tab in ipairs(API.Tabs(kind)) do tab.rule=O.TabRule(rules,tab.key); tabs[tab.key]=tab end
    end
    return tabs
end
function API.IsOpen(kind)
    if st.sample then
        return kind==st.sample.kind or (kind=="bank" or kind=="warband") and (st.sample.kind=="bank" or st.sample.kind=="warband")
    end
    local a=inv()
    if not a then return false end
    if kind=="guild" then return a.GuildOpen() end
    return a.BankOpen()==true
end

-- Leitura ao vivo ---------------------------------------------------------------------------------------------------------
local function itemOf(link) return type(link)=="string" and Acc.ItemString(link) or nil end
local function untilEquip(bag,slot)
    local loc,item=G("ItemLocation"),G("C_Item")
    if not (loc and loc.CreateFromBagAndSlot and item and item.IsBoundToAccountUntilEquip) then return false end
    return call(item.IsBoundToAccountUntilEquip,loc:CreateFromBagAndSlot(bag,slot))==true
end
local function bagContainer(id,key,label,extra,yield)
    local C=G("C_Container")
    local slots=call(C and C.GetContainerNumSlots,id) or 0
    local items,locked={},false
    for slot=1,slots do
        -- 0.33.0: pausa por espaço dentro da corrotina (a leitura de um banco cheio passava do orçamento num quadro só).
        if yield then yield() end
        local i=call(C.GetContainerItemInfo,id,slot)
        if type(i)=="table" and type(i.hyperlink)=="string" then
            local item=itemOf(i.hyperlink)
            if item then items[slot]={item=item,count=i.stackCount or 1,bound=i.isBound==true,untilEquip=untilEquip(id,slot),locked=i.isLocked==true} end
            if i.isLocked then locked=true end
        end
    end
    local c={id=id,key=key,label=label,slots=slots,items=items,locked=locked}
    for k,v in pairs(extra or {}) do c[k]=v end
    return c
end
-- Monta o escopo do plano para um banco aberto. mode "stow" acrescenta as bolsas (0 a 5) como origem.
function API.Scope(kind,mode,yield,guildTabs)
    yield=yield or function() end
    if not API.IsOpen(kind) then return nil,"closed" end
    if st.sample then
        local containers={}
        local rules=API.Rules()
        for _,c in ipairs(st.sample.containers) do
            local bank=c.bank or (c.guild and "guild") or st.sample.kind
            if c.bag or (bank=="guild")== (kind=="guild") then
                local items={}
                for slot,e in pairs(c.items) do items[slot]={item=e.item,count=e.count,carry=e.carry} end
                containers[#containers+1]={id=c.id,tab=c.tab,key=c.key,label=c.label,slots=c.slots,items=items,rule=O.TabRule(rules,c.key),
                    bag=c.bag,reagent=c.reagent,bank=bank,guild=c.guild}
            end
        end
        local info=st.sample.info
        return {kind=kind,mode=mode or "organize",containers=containers,catalog=API.Catalog(),pageTabs=drawingTabs(),info=function(key) return info[key] or {pending=true} end,
            guildCats=kind~="guild" and API.GuildCats(rules,st.sample.guild) or nil,guildMode=kind=="guild" and API.GuildMode(st.sample.guild) or nil}
    end
    local a=inv()
    local me=a and a.Me()
    if not me then return nil,"no_character" end
    st.me=me
    local rules=API.Rules()
    local containers={}
    if kind=="bank" or kind=="warband" then
        -- 0.29.0: com o banco aberto, as abas do banco do personagem e do Bando de Guerra entram juntas (o jogo move entre
        -- elas com o mesmo C_Container); o banco escolhido vem primeiro. Destino 2 da regra dos itens fora do lugar.
        local bank=G("C_Bank")
        local rowMajor=bank and bank.ShouldUsePlayerBagsInBank and call(bank.ShouldUsePlayerBagsInBank)==true and O.ROW_MAJOR_COLUMNS or nil
        local function addBank(which)
            local bankType=enum("BankType",which=="bank" and "Character" or "Account",which=="bank" and 0 or 2)
            if bank and bank.CanViewBank and call(bank.CanViewBank,bankType)==false then return false end
            local ids=bank and call(bank.FetchPurchasedBankTabIDs,bankType) or {}
            for _,d in ipairs(bank and call(bank.FetchPurchasedBankTabData,bankType) or {}) do
                if type(d)=="table" and type(d.ID)=="number" and type(d.name)=="string" and d.name~="" then tabNames[d.ID]=d.name; tabIcons[d.ID]=plain(d.icon) end
            end
            for _,id in ipairs(type(ids)=="table" and ids or {}) do
                local first=which=="bank" and Acc.BANK_FIRST or Acc.WARBAND_FIRST
                local tab=id-first+1
                local key=O.TabKey(which,me.guid,id)
                local name=tabNames[id] or ("Aba "..tab)
                local label=which==kind and name or ((which=="bank" and "Banco" or "Bando de Guerra").." · "..name)
                containers[#containers+1]=bagContainer(id,key,label,{tab=tab,rowMajor=rowMajor,rule=O.TabRule(rules,key),bank=which},yield)
                yield()
            end
            return true
        end
        if not addBank(kind) then return nil,"no_view" end
        addBank(kind=="bank" and "warband" or "bank")
    elseif kind=="guild" then
        local g=a.GuildState and a.GuildState()
        if g and not g.done and guildTabs~=false then return nil,"guild_reading" end
        if not me.guild then return nil,"no_guild" end
        local n=call(G("GetNumGuildBankTabs")) or 0
        for tab=1,math.min(n,Acc.MAX_TABS) do
            local name,tabIcon,viewable,canDeposit,numWithdrawals,remaining=call(G("GetGuildBankTabInfo"),tab)
            if viewable and (not guildTabs or guildTabs[tab]) then
                if type(name)=="string" and name~="" then tabNames["g"..tab]=name; tabIcons["g"..tab]=tabIcon end
                local withdraw=type(remaining)=="number" and remaining or (type(numWithdrawals)=="number" and numWithdrawals or 0)
                if numWithdrawals==-1 then withdraw=-1 end
                local items,locked={},false
                for slot=1,guildTabs==false and 0 or API.GUILD_SLOTS do
                    yield()
                    local link=call(G("GetGuildBankItemLink"),tab,slot)
                    if type(link)=="string" then
                        local _,count,isLocked=call(G("GetGuildBankItemInfo"),tab,slot)
                        local item=itemOf(link)
                        if item then items[slot]={item=item,count=count or 1,locked=isLocked==true} end
                        if isLocked then locked=true end
                    end
                end
                local key=O.TabKey("guild",me.guild,tab)
                containers[#containers+1]={id=tab,tab=tab,guild=true,bank="guild",key=key,label=tabNames["g"..tab] or ("Aba "..tab),slots=API.GUILD_SLOTS,
                    items=items,locked=locked,rule=O.TabRule(rules,key),perm={view=true,deposit=canDeposit==true,withdraw=withdraw}}
            end
        end
    else return nil,"unknown_kind" end
    -- Bolsas: sempre no escopo, como último destino (regra dos itens fora do lugar); no "stow" também como origem.
    for bag=0,5 do
        containers[#containers+1]=bagContainer(bag,"bags:"..bag,bag==5 and "Bolsa de reagentes" or ("Bolsa "..(bag+1)),{bag=true,tab=bag==5 and 2 or 1,reagent=bag==5},yield)
    end
    -- 0.34.0: pilhas separadas "a caminho da guilda" (a marca vale só para o mesmo item no mesmo espaço).
    local marks={}
    local carried=API.CarryMarks(yield)
    for _,m in ipairs(carried) do marks[m.bag..":"..m.slot]=m end
    for _,c in ipairs(containers) do
        if c.bag then for slot,e in pairs(c.items) do
            yield()
            local m=marks[c.id..":"..slot]
            if m and m.item==e.item then e.carry=true; e.carryCount=m.amount or m.count end
        end end
    end
    -- O destino aceita o item? Bando de Guerra: o jogo diz (C_Bank.IsItemAllowedInBankType pela posição de origem); guilda: nada
    -- vinculado; bolsas e banco do personagem: tudo.
    local function allowed(item,holder,from,to)
        if not to or to.bag then return true end
        if to.bank=="guild" then return not holder.bound end
        if to.bank=="warband" and from and from.bank~="warband" then
            local bank,Loc=G("C_Bank"),G("ItemLocation")
            if bank and bank.IsItemAllowedInBankType and Loc and Loc.CreateFromBagAndSlot and holder.slot then
                local ok=call(bank.IsItemAllowedInBankType,enum("BankType","Account",2),Loc:CreateFromBagAndSlot(from.id,holder.slot))
                if ok~=nil then return ok end
            end
            return not (holder.bound and item.bindType~=7 and item.bindType~=8 and item.bindType~=9)
        end
        return true
    end
    local catalog=API.Catalog()
    return {kind=kind,mode=mode or "organize",containers=containers,markRoom=addon.AccountInventory.MAX_CARRY-#carried,catalog=catalog,pageTabs=(next(catalog.pageTargets or {}) or next(catalog.manual or {})) and drawingTabs() or nil,info=a.Info,allowed=allowed,
        guildCats=kind~="guild" and API.GuildCats(rules,me.guild) or nil,guildMode=kind=="guild" and API.GuildMode(me.guild) or nil}
end
local function stateOf(scope)
    local state={}
    for ci,c in ipairs(scope.containers) do state[ci]=c.items end
    return state
end

-- Plano --------------------------------------------------------------------------------------------------------------------
-- Devolve o plano (com scope) ou nil e o motivo: closed, combat, no_character, no_guild, guild_reading, running.
-- 0.30.0: o plano de vários bancos cheios pesava um quadro inteiro (353 ms no LuaJIT do cliente simulado). Agora roda numa
-- corrotina, em fatias de API.PLAN_BUDGET_MS por quadro; a primeira fatia roda na hora e, se o plano couber nela (bancos
-- pequenos), ele já volta. Senão, a tela mostra "Preparando o plano…" e o plano chega por Listen.
-- work(yield) roda dentro da corrotina e devolve o plano; scope = escopo pronto (atalho para só planejar).
local function planJob(work,onDone,onSlice,budget)
    if type(work)=="table" then local scope=work; work=function(yield) scope.yield=yield; local plan=O.Plan(scope); scope.yield=nil; return plan end end
    local co=G("coroutine")
    if not co or not co.create then onDone(work(function() end)); return end
    local sliceStart=0
    local limit=budget or API.PLAN_BUDGET_MS
    local yield=function() if clock()-sliceStart>=limit then co.yield() end end
    local thread=co.create(function() return work(yield) end)
    local slices,maxSlice=0,0
    local sliceList={}
    local function slice()
        slices=slices+1
        sliceStart=clock()
        local ok,result=co.resume(thread)
        local spent=clock()-sliceStart
        sliceList[slices]=spent
        if spent>maxSlice then maxSlice=spent end
        if onSlice then pcall(onSlice,spent) end
        if not ok then
            addon.DiagnosticAPI.Record("interface","organize_failed",{message=tostring(result)},{stage="organize_plan"})
            onDone(nil,"plan_failed")
            return
        end
        if co.status(thread)=="dead" then if type(result)=="table" then result.slices=slices; result.maxSliceMs=maxSlice; result.sliceList=sliceList end; onDone(result); return end
        addon.Performance.Timer("BankOrganizer.After",after,0,slice)
    end
    slice()
end
API.PlanJob=planJob
-- 0.32.0: na guilda, o plano lê antes todas as abas pela leitura guiada do inventário (uma aba por vez, com intervalo, e a
-- aba que a janela mostrava de volta no fim); aba sem resposta não vira plano ("guild_no_answer").
local function refused(stage,reason)
    if not st.sample then
        addon.DiagnosticAPI.Record("interface","organize_failed",{message=reason},{stage=stage})
    end
    return nil,reason
end
local startPlan
local function refreshGuildAssist(partial)
    local job=st.guildAssist
    if not job then return end
    local a=inv()
    local readTabs,missing,count=a.GuildConfirmedTabs(job.visit)
    if not readTabs or not a.GuildOpen() or API.GuildMode()~=job.guildMode then
        st.guildAssist,st.guildScan=nil,nil
        notifyNow()
        return
    end
    local previous=st.guildScan and st.guildScan.missing
    st.guildScan={read=readTabs,missing=missing,count=count,failed=job.failed}
    if (#missing==0 or partial and count>0) and not combat()
        and not (addon.BankProof and addon.BankProof.Active()) then
        st.guildAssist=nil
        return startPlan("guild",job.mode,readTabs)
    end
    if not previous or table.concat(previous,",")~=table.concat(missing,",") then notifyNow() end
end

function API.MakePlan(kind,mode)
    if addon.BankProof and addon.BankProof.Active() then return refused("organize_plan","running") end
    if st.run and not st.run.finished then return refused("organize_plan","running") end
    if st.preparing then return nil,"preparing" end
    if st.guildAssist then return nil,"guild_assist" end
    if combat() then return refused("organize_plan","combat") end
    if not API.IsOpen(kind) then return refused("organize_plan","closed") end
    -- 0.34.0: "Não mexer": nada de leitura guiada nem plano na guilda (a leitura passiva da 0.32.0 continua).
    if kind=="guild" and not API.GuildOn() then st.plan,st.scope=nil,nil; st.planError="guild_off"; notify(); return refused("organize_plan","guild_off") end
    local job={kind=kind,mode=mode}
    st.plan,st.scope=nil,nil
    st.planError=nil
    st.guildScan=nil
    if kind=="guild" then st.guildPlanMode=mode end
    local a=inv()
    if kind=="guild" and not st.sample and a and a.GuildSweep then
        st.preparing=job; job.sweeping=true
        local visit=a.GuildState()
        local modeAtStart=API.GuildMode()
        local started,reason=a.GuildSweep(function(ok,why,_,_,scan)
            if st.preparing~=job then return end
            job.sweeping=false
            if not ok and why~="no_answer" and why~="tab_changed" then
                st.preparing=nil
                st.planError=why
                refused("organize_plan",st.planError); notifyNow(); return
            end
            addon.Performance.Timer("BankOrganizer.After2",after,0,function()
                if st.preparing~=job then return end
                st.preparing=nil
                st.guildAssist={visit=visit,mode=mode,guildMode=modeAtStart,failed=scan.failed}
                refreshGuildAssist()
            end)
        end,{assist=true,progress=function(index,total) job.readIndex,job.readTotal=index,total; notify() end,
            stop=function() if not API.GuildOn() then return "guild_off" end end})
        if not started then
            st.preparing=nil; st.planError=reason; notifyNow()
            return nil,reason
        else notifyNow(); return nil,"preparing" end
    end
    return startPlan(kind,mode)
end
startPlan=function(kind,mode,guildTabs)
    local t0=clock()
    local job={kind=kind,mode=mode}
    st.preparing=job
    st.plan,st.scope=nil,nil
    local ready,failure
    -- Leitura, plano e tarefas dentro da corrotina, com pausas: nenhum quadro carrega o banco inteiro.
    planJob(function(yield)
        local scope,why=API.Scope(kind,mode,yield,guildTabs)
        if not scope then failure=why; return nil end
        -- O holder de cada espaço leva o número do espaço (para IsItemAllowedInBankType).
        for _,c in ipairs(scope.containers) do for slot,e in pairs(c.items) do e.slot=slot end end
        scope.yield=yield
        local plan=O.Plan(scope)
        plan.guildTabs=guildTabs
        if not st.sample and kind~="guild" and (plan.counts.guild or 0)>0 then
            local carry=O.CarryPlan(scope,plan)
            plan.carryFit=carry.fit
            plan.carryRest=#carry.rest
            plan.carryFreeAfter=carry.freeAfter
        end
        scope.yield=nil
        plan.scope=scope
        yield()
        plan.tasks=API.Tasks(yield)
        return plan
    end,function(plan,err)
        if st.preparing~=job then return end
        st.preparing=nil
        if not plan then st.planError=failure or err; if err~="plan_failed" then refused("organize_plan",st.planError) end; notifyNow(); return end
        plan.ms=clock()-t0
        local scope=plan.scope
        st.plan,st.scope=plan,scope
        st.lastResult=nil
        ready=plan
        -- Plano preparado em vários quadros: o redesenho fica para o quadro seguinte (não soma com a última fatia).
        if plan.slices and plan.slices>1 then addon.Performance.Timer("BankOrganizer.After3",after,0,function() notifyNow() end) else notifyNow() end
    end)
    if ready then return ready end
    if failure and not st.preparing then return nil,failure end
    notifyNow()
    return nil,"preparing"
end
function API.Preparing() return st.preparing~=nil end
function API.PreparingDeposit() return st.preparing~=nil and st.preparing.mode=="deposit" end
function API.ReadingGuild() return st.preparing~=nil and st.preparing.sweeping==true end
function API.GuildProgress() local j=st.preparing; return j and j.readIndex,j and j.readTotal end
function API.GuildMissing() return st.guildScan and st.guildScan.missing or {} end
function API.GuildAssist()
    local scan=st.guildScan
    return st.guildAssist~=nil, scan and scan.count>0, scan and scan.failed
end
function API.PlanReadGuildTabs() return refreshGuildAssist(true) end
function API.RetryGuildPlan() return API.MakePlan("guild",st.guildPlanMode or "organize") end
function API.PlanError() return st.planError end
function API.Plan() return st.plan end
function API.ClearPlan()
    if st.run and not st.run.finished then return false end
    st.plan,st.scope,st.guildAssist,st.guildScan=nil,nil,nil,nil
    notify()
    return true
end

-- Tarefas para outros personagens (base da conta) ----------------------------------------------------------------------------
-- Recalcula com o que a base sabe dos outros personagens, risca as que a base viu acontecer e guarda.
function API.Tasks(yield)
    yield=yield or function() end
    local a=inv()
    local store=a and a.Store()
    if not store then return {} end
    local me=a.Me()
    local holdings={}
    store.Each(function(h)
        if h.kind=="char" and (not me or h.owner~=me.guid) and (h.place=="bags" or h.place=="bank") then
            holdings[#holdings+1]=h
        end
    end,yield)
    local guildKey=me and me.guild
    if guildKey and not API.GuildOn(guildKey) then guildKey=nil end
    local characters=a.Characters()
    local guilds,names={},{}
    for _,c in ipairs(characters) do guilds[c.guid],names[c.guid]=c.guild,c.name end
    local guildForOwner
    if st.options and not st.sample then
        guildForOwner=function(owner)
            local guild=guilds[owner]
            if guild and st.options.GuildMode(owner,guild)=="nao" then guild=nil end
            return st.options.Rules(owner,guild),guild
        end
    end
    local fresh=O.Tasks(holdings,API.Catalog(),API.Rules(),a.Info,me and me.guid,guildKey,yield,guildForOwner)
    local labels={}
    for _,kind in ipairs({"warband","guild"}) do for _,t in ipairs(API.Tabs(kind,yield)) do labels[t.key]=t.label end end
    local list=O.UpdateTasks(store.Tasks and store.Tasks() or {},fresh,now(),labels,yield)
    if store.SetTasks and not store.ReadOnly() then store.SetTasks(list) end
    -- Para a tela: nome do personagem e do item.
    for _,task in ipairs(list) do
        yield()
        task.ownerName=names[task.owner] or "?"
        local item=a.Info(task.item)
        task.name=item and item.name or nil
        task.icon=item and item.icon or nil
        local kind=O.ParseTabKey(task.key)
        task.place=kind=="warband" and "Bando de Guerra" or "banco da guilda"
    end
    return list
end
function API.ClearDoneTasks()
    local a=inv()
    local store=a and a.Store()
    if not store or not store.SetTasks then return false end
    local keep={}
    for _,task in ipairs(store.Tasks()) do if not task.done then keep[#keep+1]=task end end
    store.SetTasks(keep); notify()
    return true
end

-- Execução -----------------------------------------------------------------------------------------------------------------
-- run = { kind, plan, mode ("auto" | "click"), done, total, failed = { texto }, blocked, paused, finished, stopped, ms }
local function cursorBusy() local f=G("GetCursorInfo"); return f and call(f)~=nil end
local function clearCursor() local f=G("ClearCursor"); if f then pcall(f) end end
local STOP_TEXT={combat="Você entrou em combate: a organização parou com segurança.",closed="O banco foi fechado: a organização parou.",
    cursor="O cursor estava ocupado com outra coisa: a organização parou sem mexer nele.",slow="O servidor não respondeu a tempo: a organização parou.",
    stuck="Um movimento não aconteceu duas vezes seguidas: a organização parou.",cancel="Cancelado por você.",
    blocked="O jogo bloqueou um movimento automático: siga com um clique por passo.",no_source="Um item mudou de lugar durante a organização.",
    no_space="Faltou um espaço livre para abrir caminho.",guild_no_answer="O servidor não respondeu à leitura de uma aba da guilda. A organização parou.",preparing="O plano ainda está sendo preparado.",withdraw="Acabaram as retiradas de hoje nesta aba da guilda.",
    guild_failed="O banco da guilda não confirmou um movimento duas vezes seguidas: a organização parou (veja os códigos).",
    cursor_stuck="Um item ficou no cursor e voltou ao lugar: a organização parou.",
    guild_mode="O modo mudou para Só depositar. Faça um novo plano para continuar."}
API.STOP_TEXT=STOP_TEXT
-- 0.32.0: definidas na seção da guilda (usadas em finish, que vem antes).
local guildShow,queryWait,guildCurrent
local function containerOf(run,ci) return run.scope.containers[ci] end
local function describe(run,step)
    local a=inv()
    local item=not step.name and a and a.Info(step.item)
    local name=step.name or item and item.name or "item"
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
    if step.type=="merge" then
        if to.bag then return string.format("%s ×%d: completa a pilha no espaço %d (%s)",name,step.count,step.to.slot,to.label or "?") end
        local col,row=O.Position(to.bank or run.kind,step.to.slot,to.rowMajor)
        return string.format("%s ×%d: completa a pilha da coluna %d, linha %d (%s)",name,step.count,col,row,to.label or "?")
    end
    local verb=({merge="Juntar",move="Levar",swap="Trocar",park="Abrir caminho:"})[step.type] or "Mover"
    return string.format("%s %d %s de %s (espaço %d) para %s (espaço %d)",verb,step.count or 1,name,from.label or "?",step.from.slot,to.label or "?",step.to.slot)
end
API.Describe=describe
-- Uma chamada de pegar/pôr no contêiner certo.
local function pickup(c,slot)
    if c.guild then local f=G("PickupGuildBankItem"); if f then f(c.id,slot) end; return end
    local C=G("C_Container"); C.PickupContainerItem(c.id,slot)
end
local function split(c,slot,count)
    if c.guild then local f=G("SplitGuildBankItem"); if f then f(c.id,slot,count) end; return end
    local C=G("C_Container"); C.SplitContainerItem(c.id,slot,count)
end
local carryReasons={done="concluído",combat="entrou em combate",closed="banco fechado",cursor="cursor ocupado",
    running="já há uma execução",preparing="já há um plano em preparo",guild_off="organizador desligado para a guilda",
    guild_mode="modo mudou para Só depositar",
    bags_full="bolsas cheias",nothing_to_carry="nenhuma pilha para transportar",no_space="faltou espaço",no_source="pilha mudou de lugar",
    cancel="cancelado",slow="servidor demorou para confirmar o movimento",guild_failed="movimento na guilda falhou duas vezes",
    cursor_stuck="item devolvido do cursor",plan_failed="falha ao preparar o plano",readonly="base só para leitura",
    blocked="movimento bloqueado pelo jogo",wrong="conferência encontrou diferenças",guild_no_answer="servidor não respondeu à leitura da aba",
    withdraw="limite de retiradas atingido",no_character="personagem indisponível",no_guild="guilda indisponível",
    guild_reading="dados das abas ainda indisponíveis",no_view="sem permissão para ver o banco",unknown_kind="tipo de banco desconhecido",
    no_plan="plano indisponível",sample="dados de exemplo",stuck="movimento falhou duas vezes"}
local function carryReport(mode,reason,total,free,run,prepareMs)
    if st.sample then return end
    local deposit=mode=="deposit"
    local n=run and run.tripDone or 0
    local name=carryReasons[reason]
    if not name then
        refused("organize_carry_reason",tostring(reason))
        name="motivo desconhecido"
    end
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.CarryRun then
        sentinel.CarryRun(deposit and 3 or 1,deposit and 0 or n,deposit and n or 0,math.max(0,(total or 0)-n),
            free or 0,run and run.maxFrame or prepareMs or 0,name,reason=="done",run and run.merges or 0,run and run.maxFrameStage)
    end
end
local function finish(run,reason)
    if run.finished then return end
    run.finished=true
    run.stopped=reason~="done" and reason or nil
    if cursorBusy() and run.mine then clearCursor() end
    run.mine=false
    run.ms=clock()-run.started
    local a=inv()
    if a and a.Hold then a.Hold("bank",false); a.Hold("bags",false) end
    if run.depositTabs then a.HoldGuildDepositPhotos(false) end
    if a and a.Mark then a.Mark("bank") end
    -- 0.32.0: guilda: a aba que o jogador via volta a ser a atual, com a consulta dela (a janela da Blizzard redesenha quando a
    -- resposta chega), respeitando o intervalo seguro. Vale para o fim, o cancelamento e a falha; com o banco fechado, nada.
    if run.g and run.g.origin and API.IsOpen("guild") and API.GuildOn() and (run.plan.mode~="deposit" or guildCurrent()~=run.g.origin) then
        local origin=run.g.origin
        run.restore=origin
        a.SelectGuildTab(origin)
        addon.Performance.Timer("BankOrganizer.After4",after,queryWait(),function()
            if not API.IsOpen("guild") or not API.GuildOn() or guildCurrent()~=origin then return end
            if not a.GuildSweeping() then guildShow(origin) end
            run.restored=origin
            notify()
        end)
    end
    st.lastResult=run
    local function report()
        local sentinel=addon.SentinelAPI
        if run.trip then
            local why=run.stopped or (run.blocked>0 and "blocked") or (run.wrong and #run.wrong>0 and "wrong") or (run.tripDone<run.trip.total and run.trip.mode=="deposit" and "no_space") or "done"
            carryReport(run.trip.mode,why,run.trip.total,run.trip.free,run)
        elseif sentinel and sentinel.OrganizeRun then
            pcall(sentinel.OrganizeRun,run.kind,{moves=run.done,failed=#run.failed,blocked=run.blocked,ms=run.ms,stopped=run.stopped,codes=run.g and run.g.codes,
                replans=run.replans,interval=run.paceCount>0 and run.paceTotal/run.paceCount or nil,maxFrame=run.maxFrame,planSlice=run.planSlice,
                kept=run.counts and run.counts.kept,leftovers=run.counts and run.counts.leftovers,guild=run.counts and run.counts.guild,
                stage=run.maxFrameStage,merges=run.merges})
        end
    end
    -- Conferência: lê o banco de novo e compara com o plano. 0.33.0: em fatias (a leitura dos bancos cheios num quadro só
    -- passava do orçamento); o resultado chega por Listen e o sentinela recebe depois dela, com o quadro mais caro completo.
    if API.IsOpen(run.kind) then
        run.verifying=true
        local function verify()
        planJob(function(yield)
            local scope=API.Scope(run.kind,run.plan.mode,yield,run.guildTabs)
            if not scope then return {} end
            local state=stateOf(scope)
            -- Mesmos contêineres (pela chave) na mesma ordem do plano.
            local byKey={}
            for ci,c in ipairs(scope.containers) do byKey[c.key]=ci end
            local mapped={}
            for ci,c in ipairs(run.scope.containers) do mapped[ci]=state[byKey[c.key]] or {} end
            return {wrong=O.Verify(run.plan,mapped,yield)}
        end,function(result)
            run.verifying=false
            run.wrong=result and result.wrong or nil
            addon.Performance.Timer("BankOrganizer.After5",after,0,function() report(); notifyNow() end)
        end,function(ms) API.FrameNote(run,ms,"conferência final") end,API.RUN_BUDGET_MS)
        end
        if run.depositTabs then addon.Performance.Timer("BankOrganizer.After6",after,0,verify) else verify() end
    else run.wrong=nil; report() end
    notifyNow()
end
API.Finish=finish
local function stop(run,reason,detail)
    if run.finished then return end
    if detail then run.failed[#run.failed+1]=detail end
    finish(run,reason)
end
function API.ClearOwnedGridCursor()
    local run=st.run
    if run and not run.finished and run.mine and call(G("GetCursorInfo"))=="item" then
        stop(run,"cursor_stuck")
        addon.DiagnosticAPI.Record("interface","organizer_grid_cursor",{message="item do organizador devolvido do cursor"},{stage="organizer_grid"})
    end
end
-- Executa um passo agora. Devolve true se fez as chamadas.
local function execute(run,step)
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
    -- Guilda: retirada entre abas.
    if from.guild and step.from.ci~=step.to.ci then
        local left=from.perm and from.perm.withdraw
        if type(left)=="number" and left==0 then return false,"withdraw" end
    end
    run.mine=true
    if step.split then split(from,step.from.slot,step.count) else pickup(from,step.from.slot) end
    if not cursorBusy() then run.mine=false; return false,"pickup" end
    pickup(to,step.to.slot)
    if cursorBusy() then clearCursor(); run.mine=false; return false,"cursor_stuck" end
    run.mine=false
    return true
end
-- Guilda (0.29.0) ------------------------------------------------------------------------------------------------------
-- Causa do "stuck" da 0.28.0 (código da 12.1.7, Blizzard_GuildBankUI.lua): a Blizzard só move itens na aba ATIVA
-- (PickupGuildBankItem(GetCurrentGuildBankTab(), botão); para levar a outra aba, GuildBankTabMixin:OnClick chama
-- SetCurrentGuildBankTab com o item no cursor) e o cliente só mantém atualizados os espaços da aba consultada por último
-- (QueryGuildBankTab; GUILDBANKBAGSLOTS_CHANGED e GUILDBANK_ITEM_LOCK_CHANGED chegam para ela). A 0.28.0 lia todas as abas a
-- cada passo (dados antigos nas abas não ativas, sem trava visível), não esperava o servidor e movia em abas não ativas:
-- o mesmo passo era recalculado do dado antigo e repetido (2 movimentos em 366 ms) até parar como "stuck".
-- Agora: a aba de origem fica ativa antes de pegar; o destino em outra aba fica ativo com o item no cursor (como a
-- Blizzard); o passo só conta depois de o servidor confirmar na aba ativa (prazo API.GUILD_TIMEOUT); o estado vem do
-- modelo (o plano aplicado passo a passo), conferido nos espaços do passo. Falha: devolve o item, relê todas as abas,
-- refaz o plano do estado real e tenta uma vez mais; a segunda falha seguida para (guild_failed), com o código de cada
-- falha no sentinela.
API.GUILD_TIMEOUT=12
API.GUILD_QUERY_WAIT=4
API.GUILD_CODES={stale=true,pickup=true,place=true,timeout=true,deposit=true,withdraw=true,locked=true,no_source=true,no_space=true,switch=true,
    no_answer=true}
guildCurrent=function() return call(G("GetCurrentGuildBankTab")) end
-- 0.32.0: a consulta é a do inventário (aba atual trocada e consultada, contada para o intervalo seguro).
guildShow=function(tab)
    local a=inv()
    if a and a.GuildShow then return a.GuildShow(tab) end
    return false
end
queryWait=function() local a=inv(); return a and a.GuildQueryWait and a.GuildQueryWait() or 0 end
local function guildSlot(tab,slot)
    local link=call(G("GetGuildBankItemLink"),tab,slot)
    if type(link)~="string" then return nil end
    local _,count,locked=call(G("GetGuildBankItemInfo"),tab,slot)
    return {item=itemOf(link),count=count or 1,locked=locked==true}
end
local function bagSlot(bag,slot)
    local C=G("C_Container")
    local i=C and call(C.GetContainerItemInfo,bag,slot)
    if type(i)~="table" or type(i.hyperlink)~="string" then return nil end
    return {item=itemOf(i.hyperlink),count=i.stackCount or 1,locked=i.isLocked==true,bound=i.isBound==true,untilEquip=untilEquip(bag,slot)}
end
local function guildPerm(tab)
    local _,_,_,canDeposit,numWithdrawals,remaining=call(G("GetGuildBankTabInfo"),tab)
    local withdraw=type(remaining)=="number" and remaining or (type(numWithdrawals)=="number" and numWithdrawals or 0)
    if numWithdrawals==-1 then withdraw=-1 end
    return canDeposit==true,withdraw
end
local function realSlot(c,slot) if c.guild then return guildSlot(c.id,slot) end; return bagSlot(c.id,slot) end

-- Transporte para a guilda (0.34.0) -----------------------------------------------------------------------------------------
-- Marcas "a caminho da guilda" do personagem (base da conta). Cada leitura confere com as bolsas: marca cujo espaço não tem
-- mais o mesmo item e a mesma quantidade perde a marca.
function API.CarryMarks(yield)
    if st.sample then return st.sample.carry or {} end
    local a=inv(); local store=a and a.Store(); local me=a and a.Me()
    if not store or not store.Carry or not me or not me.guild then return {} end
    local list,out,changed=store.Carry(me.guid),{},false
    for _,m in ipairs(list) do
        if yield then yield() end
        local real=bagSlot(m.bag,m.slot)
        local _,owner=O.ParseTabKey(m.key or "")
        if real and real.item==m.item and real.count==m.count and owner==me.guild then
            out[#out+1]=m
        else changed=true end
    end
    if changed and not (store.ReadOnly and store.ReadOnly()) then store.SetCarry(me.guid,out) end
    return out,changed
end
local function confirmTransport(run,step,expect)
    if step.type=="merge" then run.merges=(run.merges or 0)+1 end
    if run.trip and step.tripComplete then run.tripDone=run.tripDone+1 end
    if (not step.carry and not step.marked) or st.sample then return end
    local a=inv(); local store=a and a.Store(); local me=a and a.Me()
    if not store or not store.SetCarry or not me or (store.ReadOnly and store.ReadOnly()) then return end
    local list=store.Carry(me.guid)
    local point=step.carry and step.to or step.from
    local bag=containerOf(run,point.ci).id
    local old
    for i,m in ipairs(list) do
        if m.bag==bag and m.slot==point.slot then old=table.remove(list,i); break end
    end
    local amount=old and (old.amount or old.count) or 0
    local actual=step.carry and expect.to or expect.from
    amount=step.carry and amount+step.count or amount-step.count
    if actual and amount>0 then
        local key=step.guildTab and O.TabKey("guild",me.guild,step.guildTab) or old and old.key
        list[#list+1]={bag=bag,slot=point.slot,item=step.item,count=actual.count,amount=amount,key=key,since=now()}
        actual.carryCount=amount
    end
    store.SetCarry(me.guid,list)
    if step.carry then run.carryBags=#list end
    if step.carry and not old then run.carried=(run.carried or 0)+1 end
end
API.CARRY_MODES={{key="bolsas",name="Pegar no banco"},{key="lista",name="Prefiro levar na mão (mostrar a lista)"}}
function API.CarryMode()
    local v=st.sample and st.sample.carryMode or read("orgCarry")
    return v=="lista" and "lista" or "bolsas"
end
function API.SetCarryMode(mode)
    if st.sample then st.sample.carryMode=mode; notify(); return true end
    if not st.settings then return false end
    local ok=st.settings.Set("orgCarry",mode=="lista" and "lista" or "bolsas"); notify(); return ok
end
-- O que levar e para qual aba ("Só listar"), do plano do banco: { name, icon, count, from, tab, tabLabel }.
function API.CarryList(plan)
    plan=plan or st.plan
    local a=inv()
    local out={}
    if not plan or plan.kind=="guild" then return out end
    local cs=plan.scope and plan.scope.containers or {}
    for _,e in ipairs(O.CarryList(plan)) do
        local s_=e.stack
        local item=s_.item or (a and a.Info(s_.key)) or {}
        local c=cs[s_.ci]
        out[#out+1]={name=item.name or "item",icon=item.icon,count=s_.count,from=c and c.label or "?",tab=e.guildTab,
            tabLabel=e.guildTab and API.GuildTabLabel(e.guildTab) or "guilda",itemID=item.itemID,quality=item.quality}
    end
    return out
end
-- Espaços livres nas bolsas (o que cabe no "Separar nas bolsas"): os do escopo do plano (a bolsa de reagentes conta à parte).
function API.FreeBagSlots(plan)
    plan=plan or st.plan
    if st.sample and st.sample.freeBags then return st.sample.freeBags,0 end
    local n,reagent=0,0
    for _,c in ipairs(plan and plan.scope and plan.scope.containers or {}) do
        if c.bag then
            for slot=1,c.slots or 0 do
                if not (c.items and c.items[slot]) then if c.reagent or c.id==5 then reagent=reagent+1 else n=n+1 end end
            end
        end
    end
    return n,reagent
end
local function matches(real,want)
    if not want then return real==nil end
    return real~=nil and real.item==want.item and real.count==want.count
        and (real.bound==nil or want.bound==nil or real.bound==want.bound)
        and (real.untilEquip==nil or want.untilEquip==nil or real.untilEquip==want.untilEquip)
end
local tick
-- 0.33.0: etapa do quadro mais caro. Cada quadro da execução anota quanto gastou em cada etapa (API.Part); o quadro mais caro
-- fica com a etapa que mais pesou nele (ou a fase do tique, se nenhuma etapa foi anotada). As fatias do plano refeito e da
-- conferência final entram com a própria etapa (API.FrameNote).
local PHASE_NAMES={ready="próximo passo",confirm="confirmação do servidor",rest="respiro",replan="plano refeito",refresh="releitura das abas",
    switch="troca de aba",deposit_tab="leitura da aba de destino",carry="levar o item a outra aba"}
function API.FrameNote(run,spent,stage)
    if type(stage)=="table" then
        local best,bestMs
        for name,ms in pairs(stage) do if not bestMs or ms>bestMs then best,bestMs=name,ms end end
        local phase=(run.g and run.g.phase) or (run.b and run.b.phase)
        stage=best or ((run.g and "guilda: " or "banco: ")..(PHASE_NAMES[phase] or tostring(phase)))
    end
    if spent>(run.maxFrame or 0) then run.maxFrame=spent; run.maxFrameStage=stage end
    if spent>API.FRAME_BUDGET_MS then run.frameOver=true end
end
-- Mede uma etapa dentro do quadro do tique.
function API.Part(run,name,fn,...)
    local t0=clock()
    local r={fn(...)}
    if run and run.parts then run.parts[name]=(run.parts[name] or 0)+(clock()-t0) end
    return unpack(r)
end
-- Um só tique pendente por vez: o mais novo vale (eventos em rajada não empilham tiques).
local function schedule(run,delay)
    local token=run.token
    local own={}
    run.tickToken=own
    addon.Performance.Timer("BankOrganizer.After7",after,delay or API.TICK,function()
        if st.run==run and run.token==token and run.tickToken==own then
            local t0=clock()
            run.parts={}
            safe(tick,"organize_tick")(run)
            local spent=clock()-t0
            API.FrameNote(run,spent,run.parts)
            run.parts=nil
        end
    end)
end
-- Ritmo adaptativo depois de cada movimento confirmado: devolve o respiro em segundos.
local function pace(run,confirmMs)
    local base=run.paceBase
    if (confirmMs or 0)>API.SLOW_CONFIRM_MS or run.frameOver then
        run.interval=math.min(API.PACE_MAX,run.interval*API.PACE_GROW); run.calm=0
    else
        run.calm=run.calm+1
        if run.calm>=API.CALM_STEPS then run.interval=math.max(base,run.interval*API.PACE_CALM); run.calm=0 end
    end
    run.frameOver=false
    run.paceTotal=run.paceTotal+run.interval; run.paceCount=run.paceCount+1
    return run.interval
end
local function guildFail(run,code)
    local g=run.g
    g.codes[code]=(g.codes[code] or 0)+1
    run.failed[#run.failed+1]=(run.nextText or "passo")..(" ["..code.."]")
    if cursorBusy() and run.mine then clearCursor() end
    run.mine=false
    if code=="withdraw" then return stop(run,"withdraw") end
    if g.retried then return stop(run,"guild_failed") end
    -- Uma nova tentativa: relê todas as abas e refaz o plano a partir do estado real.
    g.retried=true; g.phase="refresh"; g.queue=nil
    schedule(run,API.TICK)
end
local function guildPlace(run)
    local g=run.g
    local to=containerOf(run,g.step.to.ci)
    local real=API.Part(run,"leitura do destino",realSlot,to,g.step.to.slot)
    if not matches(real,run.model[g.step.to.ci][g.step.to.slot]) or (real and real.locked) then return guildFail(run,"stale") end
    API.Part(run,"depósito no jogo",pickup,to,g.step.to.slot)
    if cursorBusy() then return guildFail(run,"place") end
    run.mine=false
    g.phase="confirm"; g.since=clock(); g.signal=false
    schedule(run,API.TICK)
end
local function guildTick(run)
    local g=run.g
    if g.phase=="replan" then return end
    local waited=function(limit) return g.signal or clock()-(g.since or 0)>limit*1000 end
    if g.phase=="refresh" then
        if not g.queue then
            g.queue={}; g.qi=0; g.waiting=false
            for _,c in ipairs(run.scope.containers) do if c.guild then g.queue[#g.queue+1]=c.id end end
        end
        if g.waiting and not waited(API.GUILD_QUERY_WAIT) then return schedule(run) end
        if g.waiting and not g.signal and run.depositTabs and not g.tabRetried then
            g.tabRetried=true; guildShow(g.queue[g.qi]); g.since=clock()
            return schedule(run)
        end
        -- 0.32.0: aba sem resposta do servidor (o prazo venceu sem sinal) não vira plano.
        if g.waiting and not g.signal then g.unanswered=(g.unanswered or 0)+1 end
        g.waiting=false; g.tabRetried=nil
        -- Intervalo seguro entre as consultas do NerdWow.
        local wait=queryWait()
        if wait>0 and g.queue[g.qi+1] then return schedule(run,wait) end
        g.qi=g.qi+1
        local tab=g.queue[g.qi]
        if tab then guildShow(tab); g.waiting=true; g.signal=false; g.since=clock(); return schedule(run) end
        g.queue=nil
        if (g.unanswered or 0)>0 and not g.final then
            g.codes.no_answer=(g.codes.no_answer or 0)+1
            run.failed[#run.failed+1]=string.format("%d abas sem resposta do servidor [no_answer]",g.unanswered)
            return stop(run,g.retried and not run.depositTabs and "guild_failed" or "guild_no_answer")
        end
        g.unanswered=0
        if g.final then return finish(run,"done") end
        -- 0.33.0: causa do congelamento de 1,6 s (sentinela org_guild da 0.32.0): a leitura das abas e o plano inteiro (com a
        -- simulação de todos os passos) rodavam num quadro só. Agora em fatias de API.PLAN_BUDGET_MS, como o plano do banco.
        g.phase="replan"
        planJob(function(yield)
            local scope=API.Scope("guild",run.plan.mode,yield,run.guildTabs)
            if not scope then return {closed=true} end
            for _,c in ipairs(scope.containers) do for slot,e in pairs(c.items) do e.slot=slot end end
            -- Item ainda travado depois de reler todas as abas: um movimento anterior não foi confirmado pelo servidor; não se
            -- começa outro por cima.
            for _,c in ipairs(scope.containers) do if c.guild and c.locked then return {locked=true} end end
            scope.yield=yield
            local plan=O.Plan(scope)
            plan.executionState=O.CopyState(scope)
            plan.guildTabs=run.guildTabs
            scope.yield=nil
            plan.scope=scope
            return plan
        end,function(plan)
            if run.finished or st.run~=run then return end
            if not plan or plan.closed then return stop(run,"closed") end
            if plan.locked then g.phase="ready"; return guildFail(run,"locked") end
            plan.tasks=st.plan and st.plan.tasks
            run.plan,run.scope=plan,plan.scope
            run.model=plan.executionState
            plan.executionState=nil
            run.total=run.done+plan.moves
            run.replans=run.replans+1
            run.planSlice=math.max(run.planSlice or 0,plan.maxSliceMs or 0)
            st.plan,st.scope=plan,plan.scope
            g.si=1
            g.phase="ready"
            notify()
            schedule(run,.05)
        end,function(ms) API.FrameNote(run,ms,"plano refeito (fatia)") end,API.RUN_BUDGET_MS)
        return
    end
    if g.phase=="switch" then
        if not waited(API.GUILD_QUERY_WAIT) then return schedule(run) end
        g.phase="ready"
    end
    if g.phase=="deposit_tab" then
        if guildCurrent()~=g.depositTab then return stop(run,"guild_no_answer") end
        if not g.signal then
            if not waited(API.GUILD_QUERY_WAIT) then return schedule(run) end
            if g.tabRetried then return stop(run,"guild_no_answer") end
            g.tabRetried=true; guildShow(g.depositTab); g.since=clock()
            return schedule(run)
        end
        g.phase="ready"; g.tabRetried=nil
    end
    if g.phase=="carry" then
        if not waited(API.GUILD_QUERY_WAIT) then return schedule(run) end
        if guildCurrent()~=containerOf(run,g.step.to.ci).id then return guildFail(run,"switch") end
        return guildPlace(run)
    end
    if g.phase=="confirm" then
        local step=g.step
        local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
        local wantTo=g.expect.to
        local realTo=realSlot(to,step.to.slot)
        local ok=matches(realTo,wantTo) and not (realTo and realTo.locked)
        -- Origem: na aba ativa ou nas bolsas dá para conferir agora; noutra aba da guilda, confere na próxima vez que ela ficar ativa.
        if ok and (not from.guild or from.id==guildCurrent()) then
            local realFrom=realSlot(from,step.from.slot)
            ok=matches(realFrom,g.expect.from) and not (realFrom and realFrom.locked)
        end
        if ok then
            run.model[step.from.ci][step.from.slot]=g.expect.from
            run.model[step.to.ci][step.to.slot]=g.expect.to
            API.Part(run,"marcas de transporte",confirmTransport,run,step,g.expect)
            g.expect=nil
            run.done=run.done+1; g.retried=false; g.phase="ready"; g.si=(g.si or 1)+1
            notify("progress")
            return schedule(run,pace(run,clock()-g.since))
        end
        if clock()-g.since>API.GUILD_TIMEOUT*1000 then return guildFail(run,"timeout") end
        return schedule(run)
    end
    -- Pronto para o próximo passo.
    if cursorBusy() then return stop(run,"cursor") end
    -- 0.33.0: os passos que a simulação do plano já calculou (como no banco desde a 0.30.0), em vez de O.NextStep a cada tique
    -- (a busca da origem percorria as 7 abas num quadro só). O modelo é o estado do plano aplicado passo a passo; a origem
    -- confere com ele antes de pegar ("stale" se divergir).
    local step=run.plan.steps and run.plan.steps[g.si or 1]
    if not step then
        if run.plan.failure then return guildFail(run,run.plan.failure=="no_space" and "no_space" or "no_source") end
        if run.plan.mode=="deposit" then return finish(run,"done") end
        g.final=true; g.phase="refresh"; g.queue=nil; return schedule(run,.05)
    end
    run.next=step
    run.nextText=describe(run,step)
    if run.mode=="click" and not run.stepping then notify(); return end
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
    if from.guild and step.to.ci~=step.from.ci then
        local _,withdraw=guildPerm(from.id)
        if withdraw==0 then return guildFail(run,"withdraw") end
    end
    if to.guild and step.to.ci~=step.from.ci then
        local deposit=guildPerm(to.id)
        if not deposit then return guildFail(run,"deposit") end
    end
    if run.plan.mode=="deposit" and guildCurrent()~=to.id then
        local wait=queryWait()
        if wait>0 then return schedule(run,wait) end
        g.phase="deposit_tab"; g.depositTab=to.id; g.since=clock(); g.signal=false
        guildShow(to.id)
        return schedule(run)
    end
    -- A aba de origem fica ativa antes de pegar (como a Blizzard), com o intervalo seguro desde a última consulta.
    if from.guild and guildCurrent()~=from.id then
        local wait=queryWait()
        if wait>0 then return schedule(run,wait) end
        guildShow(from.id); g.phase="switch"; g.since=clock(); g.signal=false
        return schedule(run)
    end
    -- A origem confere com o modelo (dado da aba ativa, atual).
    local real=API.Part(run,"leitura da origem",realSlot,from,step.from.slot)
    if real and real.locked then
        g.lockSince=g.lockSince or clock()
        if clock()-g.lockSince>API.GUILD_TIMEOUT*1000 then return guildFail(run,"locked") end
        return schedule(run)
    end
    g.lockSince=nil
    if not matches(real,run.model[step.from.ci][step.from.slot]) then return guildFail(run,"stale") end
    g.expect=API.Part(run,"previsão dos dois espaços",O.Expected,run.model,step)
    g.step=step
    run.mine=true
    if step.split then API.Part(run,"divisão no jogo",split,from,step.from.slot,step.count)
    else API.Part(run,"retirada no jogo",pickup,from,step.from.slot) end
    if not cursorBusy() then return guildFail(run,"pickup") end
    run.stepping=false
    -- Destino em outra aba: fica ativa com o item no cursor (GuildBankTabMixin:OnClick faz o mesmo).
    if to.guild and guildCurrent()~=to.id then
        guildShow(to.id); g.phase="carry"; g.since=clock(); g.signal=false
        return schedule(run)
    end
    return guildPlace(run)
end

-- Bancos do personagem e do Bando de Guerra (0.30.0) -------------------------------------------------------------------------
-- A execução segue os passos que a simulação do plano já calculou, sobre um modelo (o estado do plano aplicado passo a passo).
-- Cada passo lê só os dois espaços envolvidos: confere com o modelo, move, espera o servidor confirmar (trava liberada e
-- espaço igual ao esperado) e respira (pace). Nada de reler os bancos inteiros nem de refazer o plano a cada passo.
-- Divergência (o "no_source" da 0.29.0: a execução andava à frente do servidor e parava quando o plano envelhecia): relê só
-- as abas do passo; se o item já está no destino, o passo conta como feito; senão o plano é refeito do estado real (em
-- fatias) e a execução segue. Só para de vez se o mesmo item divergir de novo depois de refazer o plano.
local function readTab(c)
    local fresh=bagContainer(c.id,c.key,c.label,{})
    return fresh.items
end
local function bankReplan(run,reason)
    local b=run.b
    b.phase="replan"
    local containers={}
    for ci,c in ipairs(run.scope.containers) do
        local copy={}
        for k,v in pairs(c) do copy[k]=v end
        local items={}
        for slot,e in pairs(run.model[ci] or {}) do
            items[slot]={item=e.item,count=e.count,bound=e.bound,untilEquip=e.untilEquip,
                carry=e.carryCount~=nil,carryCount=e.carryCount,slot=slot}
        end
        copy.items=items
        containers[ci]=copy
    end
    local scope={kind=run.scope.kind,mode=run.scope.mode,containers=containers,catalog=run.scope.catalog,info=run.scope.info,allowed=run.scope.allowed,
        guildCats=run.scope.guildCats,markRoom=run.scope.markRoom and math.max(0,run.scope.markRoom-(run.carried or 0))}
    notify()
    -- 0.34.0: no transporte para a guilda, o plano refeito é o do transporte (o que ainda espera, para as bolsas).
    local work=scope
    if run.plan.mode=="carry" then
        work=function(yield) scope.yield=yield; local p=O.CarryPlan(scope,O.Plan(scope)); scope.yield=nil; return p end
    end
    planJob(work,function(plan)
        if run.finished or st.run~=run then return end
        if not plan then return stop(run,"no_source") end
        plan.scope=scope; plan.tasks=run.plan.tasks
        run.plan,run.scope=plan,scope
        run.model=O.CopyState(scope)
        run.steps=plan.steps; b.si=1
        run.total=run.done+plan.moves
        run.replans=run.replans+1
        run.planSlice=math.max(run.planSlice or 0,plan.maxSliceMs or 0)
        st.plan,st.scope=plan,scope
        b.phase="ready"
        notify()
        schedule(run,API.TICK)
    end,function(ms) API.FrameNote(run,ms,"plano refeito (fatia)") end,API.RUN_BUDGET_MS)
end
local function bankDiverge(run,reason)
    local b=run.b
    local step=b.step or run.steps[b.si]
    if cursorBusy() and run.mine then clearCursor() end
    run.mine=false
    if not step then return bankReplan(run,reason) end
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
    -- Relê só as abas do passo e põe no modelo.
    run.model[step.from.ci]=readTab(from)
    if step.to.ci~=step.from.ci then run.model[step.to.ci]=readTab(to) end
    run.reads=run.reads+1
    -- O passo já aconteceu (o servidor confirmou depois do prazo): conta como feito.
    local mf,mt=run.model[step.from.ci][step.from.slot],run.model[step.to.ci][step.to.slot]
    if b.expect and matches(mf,b.expect.from) and matches(mt,b.expect.to) and not (mf and mf.locked) and not (mt and mt.locked) then
        confirmTransport(run,step,b.expect)
        b.expect=nil; b.step=nil
        run.done=run.done+1; b.si=b.si+1
        b.phase="rest"; b.restUntil=clock()+pace(run,API.SLOW_CONFIRM_MS+1)*1000
        notify("progress")
        return schedule(run,(b.restUntil-clock())/1000)
    end
    b.expect=nil; b.step=nil
    local key=O.StackKey(step.item,nil)
    b.failKey[key]=(b.failKey[key] or 0)+1
    if b.failKey[key]>=2 then
        run.failed[#run.failed+1]=(run.nextText or describe(run,step)).." ["..reason.."]"
        return stop(run,(reason=="timeout" or reason=="locked") and "slow" or "no_source")
    end
    run.divergences=run.divergences+1
    bankReplan(run,reason)
end
local function bankTick(run)
    local b=run.b
    if b.phase=="replan" then return end
    if b.phase=="rest" then
        if clock()<b.restUntil then return schedule(run,(b.restUntil-clock())/1000) end
        b.phase="ready"
    end
    if b.phase=="confirm" then
        local step=b.step
        local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
        local rf,rt=realSlot(from,step.from.slot),realSlot(to,step.to.slot)
        if matches(rf,b.expect.from) and matches(rt,b.expect.to) and not (rf and rf.locked) and not (rt and rt.locked) then
            run.model[step.from.ci][step.from.slot]=b.expect.from
            run.model[step.to.ci][step.to.slot]=b.expect.to
            confirmTransport(run,step,b.expect)
            local confirmMs=clock()-b.since
            b.expect=nil; b.step=nil
            run.done=run.done+1; b.si=b.si+1
            b.phase="rest"; b.restUntil=clock()+pace(run,confirmMs)*1000
            notify("progress")
            return schedule(run,(b.restUntil-clock())/1000)
        end
        if clock()-b.since>API.STEP_TIMEOUT*1000 then return bankDiverge(run,"timeout") end
        return schedule(run,API.TICK)
    end
    -- Pronto para o próximo passo.
    if cursorBusy() then return stop(run,"cursor") end
    local step=run.steps[b.si]
    if not step then return finish(run,"done") end
    run.next=step
    run.nextText=describe(run,step)
    if run.mode=="click" and not run.stepping then notify("progress"); return end
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
    local rf,rt=realSlot(from,step.from.slot),realSlot(to,step.to.slot)
    if (rf and rf.locked) or (rt and rt.locked) then
        b.lockSince=b.lockSince or clock()
        if clock()-b.lockSince>API.STEP_TIMEOUT*1000 then b.lockSince=nil; b.step=step; return bankDiverge(run,"locked") end
        return schedule(run,API.TICK)
    end
    b.lockSince=nil
    if not matches(rf,run.model[step.from.ci][step.from.slot]) or not matches(rt,run.model[step.to.ci][step.to.slot]) then
        b.step=step
        return bankDiverge(run,"no_source")
    end
    -- O que se espera nos dois espaços depois do passo.
    b.expect=O.Expected(run.model,step)
    b.step=step
    run.stepping=false
    local ok,err=execute(run,step)
    if not ok then
        if err=="cursor_stuck" then return stop(run,"cursor_stuck",run.nextText) end
        return bankDiverge(run,err)
    end
    b.phase="confirm"; b.since=clock()
    schedule(run,API.TICK)
end

tick=function(run)
    if run.finished or run.paused then return end
    if combat() then return stop(run,"combat") end
    if not API.IsOpen(run.kind) then return stop(run,"closed") end
    if run.g or run.trip then
        local mode=API.GuildMode()
        if mode=="nao" then return stop(run,"guild_off") end
        if run.g and mode=="depositar" and not (run.depositTabs or run.plan.guildMode=="depositar") then
            return stop(run,"guild_mode")
        end
    end
    if run.g then return guildTick(run) end
    return bankTick(run)
end
-- Começa a execução do plano atual. Só por um clique do jogador (a tela chama ao clicar em Executar).
function API.Run(options)
    if addon.BankProof and addon.BankProof.Active() then return refused("organize_run","running") end
    local plan=st.plan
    if not plan then return refused("organize_run","no_plan") end
    if st.sample then return refused("organize_run","sample") end
    if st.preparing then return refused("organize_run","preparing") end
    if st.run and not st.run.finished then return refused("organize_run","running") end
    if plan.kind=="guild" and not API.GuildOn() then return refused("organize_run","guild_off") end
    if combat() then return refused("organize_run","combat") end
    if not API.IsOpen(plan.kind) then return refused("organize_run","closed") end
    if cursorBusy() then return refused("organize_run","cursor") end
    local mode=(options and options.mode) or read("orgStepMode") or "auto"
    local guild=plan.kind=="guild"
    local base=tonumber(read(guild and "orgPaceGuild" or "orgPace")) or (guild and API.PACE_GUILD_DEFAULT or API.PACE_DEFAULT)
    base=math.max(API.PACE_MIN,math.min(API.PACE_MAX,base))
    local run={kind=plan.kind,plan=plan,scope=plan.scope,mode=mode=="click" and "click" or "auto",done=0,total=plan.moves,failed={},blocked=0,
        started=clock(),token={},finished=false,planSlice=plan.maxSliceMs,paceBase=base,interval=base,calm=0,paceTotal=0,paceCount=0,replans=0,divergences=0,reads=0,maxFrame=plan.trip and plan.maxSliceMs or 0,
        counts=plan.counts,trip=plan.trip,tripDone=0,merges=0,maxFrameStage=plan.trip and "preparo do plano" or nil}
    -- Guilda: começa relendo todas as abas (o dado das abas não ativas pode ser antigo) e refazendo o plano.
    run.guildTabs=plan.depositTabs or plan.guildTabs
    if guild and plan.mode=="deposit" and plan.depositTabs then
        run.depositTabs=plan.depositTabs
        run.model=plan.executionState or O.CopyState(plan.scope)
        plan.executionState=nil
        run.g={phase="ready",codes={},origin=plan.depositOrigin or guildCurrent()}
    elseif guild then run.g={phase="refresh",codes={},origin=guildCurrent()}
    else
        run.model=O.CopyState(plan.scope)
        run.steps=plan.steps
        run.b={phase="ready",si=1,failKey={}}
    end
    -- As fotos do inventário esperam o fim (uma só, em vez de uma por movimento).
    local a=inv()
    if a and a.Hold then a.Hold("bank",true); a.Hold("bags",true) end
    if run.depositTabs then a.HoldGuildDepositPhotos(true) end
    st.run=run
    st.lastResult=nil
    if run.depositTabs then
        addon.Performance.Timer("BankOrganizer.After8",after,0,function()
            if st.run~=run or run.finished then return end
            local started=clock()
            notifyNow()
            API.FrameNote(run,clock()-started,"janela inicial")
            schedule(run,.05)
        end)
    else
        notifyNow()
        safe(tick,"organize_tick")(run)
    end
    return run
end
-- A prévia usa a mesma prioridade de bolsas do plano. Reagentes ocupam primeiro os espaços exclusivos.
function API.CarryFit(plan)
    local normal,special=0,0
    local C=G("C_Container")
    if not st.sample and C and C.GetContainerNumFreeSlots then
        for bag=0,5 do
            local n=call(C.GetContainerNumFreeSlots,bag) or 0
            if bag==5 then special=n else normal=normal+n end
        end
    else normal,special=API.FreeBagSlots(plan) end
    local counts=plan and plan.counts or {}
    local count,reagents=counts.guild or 0,counts.reagents or 0
    local fit=math.min(count,normal+math.min(special,reagents),addon.AccountInventory.MAX_CARRY-#API.CarryMarks())
    if plan and plan.carryFit then fit=math.max(fit,plan.carryFit) end
    return fit,count,normal+special
end
local function transport(mode,options)
    if addon.BankProof and addon.BankProof.Active() then return refused("organize_run","running") end
    local deposit=mode=="deposit"
    local kind=deposit and "guild" or (st.plan and st.plan.kind~="guild" and st.plan.kind or "bank")
    local _,total,free=API.CarryFit(st.plan)
    if deposit then total=#API.CarryMarks() end
    local job={kind=kind,mode=mode,maxSlice=0}
    local function reject(why)
        carryReport(mode,why,total,free,nil,job.maxSlice)
        st.planError=why
        notifyNow()
        return nil,why
    end
    if st.sample then return nil,"sample" end
    if st.preparing or st.guildAssist then return reject("preparing") end
    if st.run and not st.run.finished then return reject("running") end
    if combat() then return reject("combat") end
    if not API.IsOpen(kind) then return reject("closed") end
    if not API.GuildOn() then return reject("guild_off") end
    if cursorBusy() then return reject("cursor") end
    local store=inv().Store()
    if not store or (store.ReadOnly and store.ReadOnly()) then return reject("readonly") end
    if deposit and total==0 then return reject("nothing_to_carry") end
    st.preparing=job; st.planError=nil
    local result,failure
    local function noteSlice(ms) job.maxSlice=math.max(job.maxSlice,ms) end
    local function valid()
        if combat() then return "combat" end
        if not API.IsOpen(kind) then return "closed" end
        if not API.GuildOn() then return "guild_off" end
        if cursorBusy() then return "cursor" end
    end
    local function prepared(plan,err)
        if st.preparing~=job then return end
        st.preparing=nil
        failure=not plan and (err or "plan_failed") or (plan and plan.fail) or valid()
        if not failure and not deposit then
            total,free=#plan.carry+#plan.rest,plan.free
            if plan.moves==0 then failure=total>0 and "bags_full" or "nothing_to_carry" end
        end
        if failure then
            if job.restore then job.restore() end
            return reject(failure)
        end
        plan.trip={mode=mode,total=total,free=free}
        plan.maxSliceMs=math.max(plan.maxSliceMs or 0,job.maxSlice)
        plan.tasks=st.plan and st.plan.tasks
        st.plan,st.scope=plan,plan.scope
        result,failure=API.Run(options)
        if not result then
            if job.restore then job.restore() end
            reject(failure)
        end
    end
    local function buildTransport(tabs,origin)
        planJob(function(yield)
            local scope,why=API.Scope(kind,mode,yield,tabs)
            if not scope then return {fail=why} end
            for _,c in ipairs(scope.containers) do for slot,e in pairs(c.items) do e.slot=slot end end
            scope.yield=yield
            local plan=deposit and O.Plan(scope) or O.CarryPlan(scope,O.Plan(scope))
            if deposit then plan.executionState=O.CopyState(scope) end
            scope.yield=nil
            plan.scope=scope
            plan.depositTabs,plan.depositOrigin=tabs,origin
            return plan
        end,prepared,noteSlice,API.RUN_BUDGET_MS)
    end
    local function guildPreparationFailed(why)
        prepared(nil,why=="no_answer" and "guild_no_answer" or why)
    end
    if deposit then
        inv().PrepareGuildDeposit(nil,valid,function(ready,reason,original)
            if st.preparing~=job then return end
            if not ready then return guildPreparationFailed(reason) end
            planJob(function(yield)
                local scope,why=API.Scope(kind,mode,yield,false)
                if not scope then return {fail=why} end
                return {tabs=O.DepositTabs(scope,yield)}
            end,function(selection,err)
                if st.preparing~=job then return end
                if not selection or selection.fail then return prepared(nil,err or selection.fail) end
                inv().PrepareGuildDeposit(selection.tabs,valid,function(ok,why,_,restore)
                    if st.preparing~=job then return end
                    if not ok then return guildPreparationFailed(why) end
                    job.restore=restore
                    addon.Performance.Timer("BankOrganizer.After9",after,0,function()
                        if st.preparing~=job then return end
                        local failed=valid()
                        if failed then return guildPreparationFailed(failed) end
                        buildTransport(selection.tabs,original)
                    end)
                end)
            end,noteSlice,API.RUN_BUDGET_MS)
        end)
    else
        buildTransport()
    end
    if result or failure then return result,failure end
    notifyNow()
    return nil,"preparing"
end
function API.Separate(options) return transport("carry",options) end
function API.Deposit(options) return transport("deposit",options) end
function API.ItemCount(n) return n..(n==1 and " item" or " itens") end
function API.Arrival(n) return "Você trouxe "..API.ItemCount(n).." para a guilda" end
function API.NextVisit(n) return "Próximo passo: vá até o banco da guilda com "..API.ItemCount(n).." nas bolsas." end
local function offerDeposit()
    if st.offered or st.sample or (addon.SelfTestAPI and addon.SelfTestAPI.Running and addon.SelfTestAPI.Running()) or combat() or not API.IsOpen("guild") or not API.GuildOn() then return end
    local n=#API.CarryMarks()
    if n>0 and addon.NotificationsUI then
        st.offered=true
        addon.NotificationsUI.Notify({type="system",real=true,title=API.Arrival(n),desc="Guardar na guilda somente os itens trazidos.",
            actions={{label="Guardar",kind="deposit",primary=true}}})
    end
end
-- Um passo (modo "um clique por passo"): também só pelo clique.
function API.Step()
    local run=st.run
    if not run or run.finished then return false end
    run.paused=false
    run.stepping=true
    safe(tick,"organize_tick")(run)
    return true
end
function API.Pause()
    local run=st.run
    if not run or run.finished then return false end
    run.paused=true; run.token={}; notify()
    return true
end
function API.Resume()
    local run=st.run
    if not run or run.finished or not run.paused then return false end
    if combat() then return false end
    run.paused=false; run.token={}
    notify()
    safe(tick,"organize_tick")(run)
    return true
end
function API.Cancel()
    local run=st.run
    if not run or run.finished then return false end
    run.token={}
    stop(run,"cancel")
    return true
end
function API.Current() return st.run end
function API.LastResult() return st.lastResult end
function API.Listen(key,fn) st.listeners[key]=fn end

-- Nome e ícone do grupo nas abas da Blizzard (0.29.0) ----------------------------------------------------------------------
-- Decisão do usuário (14/12/2026): permitido desde que provado no jogo que não há taint; só então é opção. Desligada por padrão
-- (orgTabLook). Caminho da Blizzard 12.1.7 (BankFrameTemplates.lua, BankPanelTabSettingsMenuMixin:UpdateBankTabSettings):
-- C_Bank.UpdateBankTabSettings(bankType, tabID, nome, ícone (fileID), depositFlags) com os depositFlags atuais da aba
-- (C_Bank.FetchPurchasedBankTabData), para não mudar o que a aba aceita. Guilda: SetGuildBankTabInfo(aba, nome, ícone), só
-- com CanEditGuildBankTabInfo() (GuildBankPopupFrameMixin:OkayButton_OnClick, aspas tiradas do nome).
-- Prova: só por um clique do jogador, fora de combate; por API.TABLOOK_WATCH s depois da aplicação, um ADDON_ACTION_BLOCKED
-- ou ADDON_ACTION_FORBIDDEN do NerdWow bloqueia a opção de vez (orgTabLookBlocked, da conta; o botão some e o livro mostra a
-- opção indisponível), com o motivo no diagnóstico e no sentinela (org_tablook). Sem bloqueio: o sentinela aprova.
API.TABLOOK_WATCH=3
API.TABLOOK_NAME=16
local function iconFileID(name)
    if type(name)=="number" then return name end
    if type(name)=="string" and name:match("^%d+$") then return tonumber(name) end
    if type(name)~="string" or name=="" then name="INV_Misc_QuestionMark" end
    local path=name:find("\\",1,true) and name or ("Interface\\Icons\\"..name)
    local f=G("GetFileIDFromPath")
    local id=f and call(f,path)
    return type(id)=="number" and id or path
end
function API.TabLookAvailable() return (read("orgTabLookBlocked") or "")=="" end
function API.TabLookReason() return read("orgTabLookBlocked") end
function API.CanApplyTabLook(kind)
    if not API.TabLookAvailable() or read("orgTabLook")~=true then return false,"off" end
    if st.sample then return false,"sample" end
    if combat() then return false,"combat" end
    if not API.IsOpen(kind) then return false,"closed" end
    if kind=="guild" then
        if not API.GuildOn() then return false,"guild_off" end
        local f=G("CanEditGuildBankTabInfo")
        if not G("SetGuildBankTabInfo") or not f or call(f)~=true then return false,"guild_rank" end
    elseif not (G("C_Bank") and G("C_Bank").UpdateBankTabSettings) then return false,"no_api" end
    return true
end
-- 0.33.0 (Tela 9): nome e ícone recomendado ou personalizado por aba. O que o NerdWow quer (O.WantedLook) aparece sempre nas
-- janelas dele; no jogo só muda por clique ("Aplicar no jogo" na aba, "Renomear N no jogo" no Mapa), com o banco aberto. Na
-- primeira troca guarda o nome e o ícone que a aba tinha (origName e origIcon da regra, no perfil), para "Voltar ao
-- original". Limite do nome: 16 letras (o campo IconSelectorEditBox da Blizzard, letters="16", SharedUIPanelTemplates.xml
-- da 12.1.7); ícone por fileID (GetFileIDFromPath), como o seletor de ícones da Blizzard entrega.
local function tabInfoOf(key)
    local kind,owner,n=O.ParseTabKey(key)
    if not kind then return nil end
    for _,t in ipairs(API.Tabs(kind)) do if t.key==key then return t end end
    return {key=key,kind=kind,tab=n,id=n,gameName="Aba "..tostring(n)}
end
API.TabInfo=tabInfoOf
local function sameIcon(a,b)
    if a==nil or b==nil then return a==b end
    if type(a)=="string" and not a:match("^%d+$") then a=iconFileID(a) end
    if type(b)=="string" and not b:match("^%d+$") then b=iconFileID(b) end
    return tostring(a)==tostring(b)
end
-- { game = {name, icon}, wanted = {name, icon}, pending, orig = {name, icon} ou nil, rule }.
function API.TabLook(key)
    local rule=O.TabRule(API.Rules(),key)
    local t=tabInfoOf(key) or {}
    local game={name=t.gameName or t.label,icon=t.gameIcon}
    local wanted=O.WantedLook(rule,API.Catalog(),game)
    local pending=wanted.name~=nil and (wanted.name~=game.name or not sameIcon(wanted.icon,game.icon))
    return {game=game,wanted=wanted,pending=pending==true,orig=rule.origName and {name=rule.origName,icon=rule.origIcon} or nil,rule=rule,kind=t.kind}
end
-- Escolha do nome: mode "rec" | "pers" | "game"; pName e pIcon no personalizado.
function API.SetTabName(key,mode,pName,pIcon)
    local r={name=mode}
    if mode=="pers" then r.pName=pName or false; r.pIcon=pIcon or false end
    return API.SetRule(key,r)
end
local function applyOne(kind,t,name,icon,me)
    name=O.CleanTabName(name) or ("Aba "..tostring(t.tab))
    if kind=="guild" then
        pcall(G("SetGuildBankTabInfo"),t.tab,name,iconFileID(icon))
        return true
    end
    local bankType=enum("BankType",kind=="bank" and "Character" or "Account",kind=="bank" and 0 or 2)
    -- Os filtros de depósito atuais da aba vão junto (BankPanelTabSettingsMenuMixin:UpdateBankTabSettings), para não mudar o
    -- que a aba aceita.
    local flags=0
    for _,d in ipairs(call(G("C_Bank").FetchPurchasedBankTabData,bankType) or {}) do
        if type(d)=="table" and d.ID==t.id then flags=d.depositFlags or 0 end
    end
    pcall(G("C_Bank").UpdateBankTabSettings,bankType,t.id,name,iconFileID(icon),flags)
    return true
end
-- Aplica o nome e o ícone escolhidos: na aba onlyKey ou em todas as abas pendentes do banco aberto (kind "bank" = banco do
-- personagem e Bando de Guerra; "guild"). Devolve quantas abas e a lista das chaves.
function API.ApplyTabLook(kind,onlyKey)
    local ok,why=API.CanApplyTabLook(kind)
    if not ok then return nil,why end
    local a=inv(); local me=a and a.Me()
    if not me then return nil,"no_character" end
    local changed={}
    st.tabLookWatch={until_=clock()+API.TABLOOK_WATCH*1000,kind=kind}
    local kinds=kind=="guild" and {"guild"} or {"bank","warband"}
    for _,k in ipairs(kinds) do
        for _,t in ipairs(API.Tabs(k)) do
            if not onlyKey or onlyKey==t.key then
                local look=API.TabLook(t.key)
                if look.pending then
                    -- Original guardado na primeira troca.
                    if not look.orig and look.game.name then
                        API.SetRule(t.key,{origName=look.game.name,origIcon=look.game.icon and tostring(look.game.icon) or false})
                    end
                    applyOne(k,t,look.wanted.name,look.wanted.icon,me)
                    if k=="guild" then tabNames["g"..t.tab]=O.CleanTabName(look.wanted.name); tabIcons["g"..t.tab]=iconFileID(look.wanted.icon)
                    else tabNames[t.id]=O.CleanTabName(look.wanted.name); tabIcons[t.id]=iconFileID(look.wanted.icon) end
                    changed[#changed+1]=t.key
                end
            end
        end
    end
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.TabLookApplied and #changed>0 then pcall(sentinel.TabLookApplied,kind,#changed) end
    notify()
    return #changed,changed
end
-- Volta a aba ao nome e ao ícone que ela tinha antes da primeira troca; depois o NerdWow deixa o do jogo ("game").
function API.RestoreTabLook(key)
    local look=API.TabLook(key)
    if not look.orig then return nil,"no_orig" end
    local kind=look.kind=="guild" and "guild" or "bank"
    local ok,why=API.CanApplyTabLook(kind)
    if not ok then return nil,why end
    local t=tabInfoOf(key)
    st.tabLookWatch={until_=clock()+API.TABLOOK_WATCH*1000,kind=kind}
    applyOne(look.kind,t,look.orig.name,tonumber(look.orig.icon) or look.orig.icon,inv() and inv().Me())
    if look.kind=="guild" then tabNames["g"..t.tab]=look.orig.name; tabIcons["g"..t.tab]=tonumber(look.orig.icon) or look.orig.icon
    else tabNames[t.id]=look.orig.name; tabIcons[t.id]=tonumber(look.orig.icon) or look.orig.icon end
    API.SetRule(key,{name="game",origName=false,origIcon=false})
    notify()
    return true
end
-- Abas do banco aberto com nome ou ícone diferente do escolhido (o "Renomear N no jogo" do Mapa).
function API.PendingTabLooks(kind)
    local list={}
    if kind=="guild" and not API.GuildOn() then return list end
    for _,k in ipairs(kind=="guild" and {"guild"} or {"bank","warband"}) do
        for _,t in ipairs(API.Tabs(k)) do if API.TabLook(t.key).pending then list[#list+1]=t.key end end
    end
    return list
end
-- Bloqueio observado na janela da aplicação: a opção some sozinha (de vez, para a conta) e o motivo vai ao diagnóstico.
function API.BlockTabLook(reason)
    if not st.settings then return end
    st.settings.Set("orgTabLookBlocked",tostring(reason or "blocked"):sub(1,96))
    st.settings.Set("orgTabLook",false)
    addon.DiagnosticAPI.Record("interface","organize_tablook_blocked",{message=tostring(reason)},{stage="tablook"})
    notify()
end

-- Tabela de coleta aprendida (0.31.0) ---------------------------------------------------------------------------------------
-- Sinais conferidos no código da 12.1.7.71423: LOOT_OPENED (autoLoot, isFromItem; LootDocumentation), IsFishingLoot,
-- GetNumLootItems, GetLootSlotType (Enum.LootSlotType.Item = 1) e GetLootSlotLink (LootFrame.lua e EventImplementation.lua),
-- UNIT_SPELLCAST_SUCCEEDED (UnitDocumentation; carga secreta só em contexto restrito) e C_Item.GetItemInfoInstant
-- (ItemDocumentation). GetLootSourceInfo (GUID de quem deu o saque) é global antiga, fora da documentação gerada e do código
-- da Blizzard: sem ela, nada é aprendido (o autoteste registra).
-- Saque de coleta = a janela de saque abre até API.GATHER_CAST_MS depois de uma MAGIA DE COLETA concluída pelo próprio
-- jogador (0.33.0: O.IsGatherCast pelo nome da magia, C_Spell.GetSpellName, e das profissões de coleta do personagem;
-- "Abrir" de baús nunca vale), sem vir de um item nem da pesca, e a origem é um objeto do mundo (GameObject: veio, planta)
-- ou, no esfolamento, uma criatura. Do objeto entram Metal e Pedra, Erva e Couro; da criatura, só Couro. Só o itemID é
-- gravado (orgGather, da conta).
API.GATHER_CAST_MS=3000
function API.LearnFromLoot(isFromItem)
    if isFromItem or not st.settings then return 0,"skip" end
    if not st.lastCast or clock()-st.lastCast>API.GATHER_CAST_MS then return 0,"no_cast" end
    local fishing=G("IsFishingLoot")
    if fishing and call(fishing)==true then return 0,"fishing" end
    local source=G("GetLootSourceInfo")
    if type(source)~="function" then st.gatherApi=false; return 0,"no_api" end
    st.gatherApi=true
    local Item=G("C_Item")
    if not (Item and Item.GetItemInfoInstant) then return 0,"no_api" end
    local learned=API.Learned()
    local added=0
    for slot=1,call(G("GetNumLootItems")) or 0 do
        local slotType=G("GetLootSlotType") and call(G("GetLootSlotType"),slot)
        local link=call(G("GetLootSlotLink"),slot)
        local guid=call(source,slot)
        if (slotType==nil or slotType==1) and type(link)=="string" and type(guid)=="string" then
            local object,creature=guid:find("^GameObject%-")~=nil,guid:find("^Creature%-")~=nil
            local itemID,_,_,_,_,classID,subclassID=call(Item.GetItemInfoInstant,link)
            if object or (creature and classID==7 and subclassID==6) then
                local _,new=O.LearnGather(learned,itemID,classID,subclassID)
                if new then added=added+1 end
            end
        end
    end
    local cast=st.lastCastSpell
    st.lastCast=nil
    if added>0 then
        st.settings.Set("orgGather",O.EncodeGather(learned)); st.catalog=nil
        -- Prova no jogo: a magia de coleta reconhecida (ID e nome da magia do jogo; nunca item nem jogador).
        local sentinel=addon.SentinelAPI
        if sentinel and sentinel.GatherLearned and cast then pcall(sentinel.GatherLearned,cast.id,cast.name,added) end
    end
    return added
end
function API.GatherApi() return st.gatherApi,type(G("GetLootSourceInfo"))=="function" end
-- Nomes das profissões de coleta do personagem (GetProfessions e GetProfessionInfo: nome e linha da profissão).
local function gatherProfessions()
    local names={}
    local profs={call(G("GetProfessions"))}
    for i=1,2 do
        local index=profs[i]
        if type(index)=="number" then
            local name,_,_,_,_,_,skillLine=call(G("GetProfessionInfo"),index)
            if type(name)=="string" and O.GATHER_SKILLLINES[skillLine] then names[#names+1]=name end
        end
    end
    return names
end
-- Magia concluída pelo jogador: só a de coleta abre a janela do aprendizado.
function API.SpellCast(spellID)
    if type(spellID)~="number" then return false end
    local S=G("C_Spell")
    local name=S and S.GetSpellName and call(S.GetSpellName,spellID)
    if not O.IsGatherCast(name,gatherProfessions()) then st.lastCast=nil; return false end
    st.lastCast=clock(); st.lastCastSpell={id=spellID,name=name}
    return true
end

-- Botão no banco aberto da Blizzard ---------------------------------------------------------------------------------------
-- Quadro próprio (Button comum, filho do UIParent), ancorado ao BankFrame ou ao GuildBankFrame: não é filho deles, não muda
-- nada neles e não toca em quadro seguro. Abre a aba Organizar da janela Itens da conta no banco aberto.
API.BUTTON_TEXT="Organizar com o NerdWow"
local function anchorFrame(kind) return kind=="guild" and G("GuildBankFrame") or G("BankFrame") end
function API.ShowButton(kind)
    if not st.button or read("orgButton")==false then return end
    local b=st.button
    local frame=anchorFrame(kind)
    if not frame or not (frame.IsShown and frame:IsShown()) then b:Hide(); return end
    b.kind=kind
    b:ClearAllPoints()
    b:SetPoint("BOTTOMRIGHT",frame,"TOPRIGHT",-8,4)
    b:Show()
    if b.Paint then b.Paint() end
end
function API.HideButton(kind) if st.button and (kind==nil or st.button.kind==kind) then st.button:Hide() end end
local function buildButton()
    if st.button or not G("CreateFrame") then return end
    local Kit=addon.Window and addon.Window.Kit
    local b=CreateFrame("Button","NerdWowOrganizeButton",UIParent)
    b:SetFrameStrata("HIGH"); b:Hide(); b:RegisterForClicks("LeftButtonUp")
    b:SetSize(190,24)
    if Kit then
        b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
        b.icon=Kit.texture(b,"ARTWORK",0,"icon_i_ck_bag"); b.label=Kit.label(b,"OVERLAY")
    end
    function b.Paint()
        if not Kit or not b.label then return end
        local sizes=addon.FontAPI and addon.FontAPI.Scale(read("textSize")) or {body=13}
        local theme
        pcall(function()
            theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))},
                addon.DialogueThemes.Fixed(st.settings.Get()))
        end)
        local ts=Kit.Typesetter(function() return sizes end)
        local e=sizes.winRow or sizes.body or 13
        local lw=ts.line(b.label,API.BUTTON_TEXT,"winSegment",theme and theme.ink or "f4ead8")
        local h=math.ceil(1.9*e); local w=math.ceil(lw+h*1.6+e)
        b:SetSize(w,h)
        b.bg.Place(0,0,w,h,h/2); b.bg.Color(theme and (theme.fx2 or theme.glow) or "6a4fb3",b.hover and .55 or .4,"120d1c",.92)
        b.edge.Place(0,0,w,h,h/2,1); b.edge.Color(theme and (theme.fx1 or theme.metal) or "c9a86a",b.hover and .95 or .7)
        Kit.anchor(b.icon,b,h*.3,h*.18,h*.64,h*.64)
        Kit.anchor(b.label,b,h*.3+h*.64+e*.35,(h-e*Kit.NORMAL)/2)
    end
    b:SetScript("OnEnter",function(self) self.hover=true; pcall(self.Paint)
        if GameTooltip and GameTooltip.SetOwner then GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:AddLine(API.BUTTON_TEXT,1,1,1)
            GameTooltip:AddLine("Abre a aba Organizar dos Itens da conta: categorias por aba, plano e execução.",.85,.85,.85,true); GameTooltip:Show() end end)
    b:SetScript("OnLeave",function(self) self.hover=false; pcall(self.Paint); if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    b:SetScript("OnClick",function(self) safe(function()
        local ui=addon.AccountItemsUI
        if ui and ui.OpenTab then ui.OpenTab("organize",{kind=self.kind}) end
    end,"organize_button")() end)
    st.button=b
end
API.Button=function() return st.button end

-- Contrato ----------------------------------------------------------------------------------------------------------------
-- options = { Settings }
function API.Initialize(options)
    st.settings,st.options=options.Settings,options.OrganizerSettings
    local a=inv()
    if a then a.Listen("guildAssist",function()
        local job=st.guildAssist
        if job and not job.refreshPending then
            job.refreshPending=true
            addon.Performance.Timer("BankOrganizer.After10",after,0,function()
                if st.guildAssist~=job then return end
                job.refreshPending=false
                refreshGuildAssist()
            end)
        end
    end) end
    if not G("CreateFrame") or not G("C_Container") then return end
    local events=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","BANKFRAME_OPENED","BANKFRAME_CLOSED","GUILDBANKFRAME_OPENED",
        "GUILDBANKFRAME_CLOSED","PLAYER_INTERACTION_MANAGER_FRAME_SHOW","PLAYER_INTERACTION_MANAGER_FRAME_HIDE","ITEM_LOCK_CHANGED",
        "BAG_UPDATE","BAG_UPDATE_DELAYED","GUILDBANKBAGSLOTS_CHANGED","GUILDBANK_ITEM_LOCK_CHANGED","ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN"}) do
        pcall(events.RegisterEvent,events,event)
    end
    -- 0.31.0: tabela de coleta pelo saque (só a magia do próprio jogador).
    pcall(events.RegisterEvent,events,"LOOT_OPENED")
    if not pcall(events.RegisterUnitEvent,events,"UNIT_SPELLCAST_SUCCEEDED","player") then pcall(events.RegisterEvent,events,"UNIT_SPELLCAST_SUCCEEDED") end
    local guildBanker=enum("PlayerInteractionType","GuildBanker",10)
    events:SetScript("OnEvent",addon.Performance.Wrap("BankOrganizer.OnEvent",function(_,event,a1,a2,a3)
        local active=st.run and not st.run.finished and not st.run.paused
        if (event=="BAG_UPDATE" or event=="ITEM_LOCK_CHANGED" or event=="GUILDBANK_ITEM_LOCK_CHANGED") and not active then return end
        safe(function()
            if event=="UNIT_SPELLCAST_SUCCEEDED" then if plain(a1)=="player" then API.SpellCast(plain(a3)) end; return end
            if event=="LOOT_OPENED" then API.LearnFromLoot(plain(a2)==true); return end
            local run=st.run
            if event=="PLAYER_REGEN_DISABLED" then
                st.combat=true
                if run and not run.finished then stop(run,"combat") end
                return
            end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false; refreshGuildAssist(); offerDeposit(); return end
            if event=="BANKFRAME_OPENED" then buildButton(); addon.Performance.Timer("BankOrganizer.After11",after,0,function() API.ShowButton("bank") end); notify(); return end
            if event=="GUILDBANKFRAME_OPENED" or (event=="PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and plain(a1)==guildBanker) then
                buildButton(); addon.Performance.Timer("BankOrganizer.After12",after,0,function() API.ShowButton("guild"); offerDeposit() end); notify(); return end
            if event=="BANKFRAME_CLOSED" then
                API.HideButton(); if run and not run.finished and run.kind~="guild" then stop(run,"closed") end; notify(); return end
            if event=="GUILDBANKFRAME_CLOSED" or (event=="PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and plain(a1)==guildBanker) then
                st.offered=nil; st.guildScan=nil; st.guildAssist=nil; API.HideButton("guild"); if run and not run.finished and run.kind=="guild" then stop(run,"closed") end; notify(); return end
            if event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
                local w=st.tabLookWatch
                if plain(a1)=="NerdWow" and w and clock()<=w.until_ then
                    st.tabLookWatch=nil
                    API.BlockTabLook(event..": "..tostring(plain(a2) or "?"))
                end
                if plain(a1)=="NerdWow" and run and not run.finished then
                    run.blocked=run.blocked+1
                    if cursorBusy() then clearCursor() end
                    run.mode="click"; run.paused=true; run.token={}; run.notice=STOP_TEXT.blocked
                    notify()
                end
                return
            end
            -- 0.34.0: marcas "a caminho da guilda" conferidas com as bolsas quando nada está em execução.
            if event=="BAG_UPDATE_DELAYED" and not (run and not run.finished) and not st.carryQueued then
                st.carryQueued=true
                addon.Performance.Timer("BankOrganizer.After13",after,.1,safe(function()
                    st.carryQueued=nil
                    if st.run and not st.run.finished then return end
                    local _,changed=API.CarryMarks()
                    if changed then notify() end
                end,"organize_carry_refresh"))
            end
            -- Travas e respostas do servidor: o próximo passo sai assim que tudo destravar. Na guilda, o sinal vale em qualquer
            -- modo (a troca de aba e a confirmação seguem sozinhas também no "um clique por passo").
            if run and not run.finished and not run.paused then
                local readDeposit=run.depositTabs and (run.g.phase=="deposit_tab" or run.g.phase=="refresh")
                if run.g and (event=="GUILDBANKBAGSLOTS_CHANGED" or (event=="GUILDBANK_ITEM_LOCK_CHANGED" and not readDeposit)) then run.g.signal=true; schedule(run,.05)
                elseif run.b and run.b.phase=="confirm" then schedule(run,.05) end
            end
        end,"organize_event")()
    end))
    st.events=events
end

-- Amostra fictícia (autoteste e geometria): o banco de SelfTestFixtures.OrganizeSample faz as vezes do banco aberto. Só o
-- plano e a tela; Executar recusa ("sample"). nil volta ao banco real.
function API.UseSampleForTest(sample)
    if sample then sample.rules=O.CleanTabs(sample.rules) end
    st.sample=sample; st.catalog=nil
    st.plan,st.scope,st.lastResult=nil,nil,nil
    st.preparing,st.guildAssist,st.guildScan,st.planError=nil,nil,nil,nil
    if st.run and not st.run.finished then st.run.token={}; finish(st.run,"cancel") end
    st.run=nil
    notify()
end
function API.Sample() return st.sample end

-- Testes ------------------------------------------------------------------------------------------------------------------
function API.SetPlanForTest(plan,scope) st.plan=plan; if plan then plan.scope=scope end; st.scope=scope end
function API.ResetForTest() st.run=nil; st.plan=nil; st.scope=nil; st.lastResult=nil; st.combat=false; st.catalog=nil; st.preparing=nil; st.planError=nil; st.guildAssist=nil; st.guildScan=nil end
