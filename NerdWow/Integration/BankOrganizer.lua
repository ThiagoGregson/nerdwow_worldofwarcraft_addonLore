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
API.TICK=.1          -- intervalo entre passos (e da conferência das travas)
API.STEP_TIMEOUT=6   -- servidor sem resposta: para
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
local function notify() for _,fn in pairs(st.listeners) do pcall(fn) end end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","organize_failed",fault,{stage=stage}) end
        return ok
    end
end

-- Grupos e regras (perfil) ------------------------------------------------------------------------------------------------
function API.Groups() return O.GroupsFromText(read("orgGroups")) end
function API.SetGroups(list) if st.settings then return st.settings.Set("orgGroups",O.GroupsText(list)) end end
function API.Rules() if st.sample then return st.sample.rules end; return O.DecodeTabs(read("orgTabs") or "") end
function API.SetRule(key,group,dir)
    if st.sample then st.sample.rules=O.SetTabRule(st.sample.rules,key,group,dir); notify(); return true end
    if not st.settings then return false end
    return st.settings.Set("orgTabs",O.EncodeTabs(O.SetTabRule(API.Rules(),key,group,dir)))
end
function API.Compiled()
    local vocab=inv() and inv().Vocab() or {chars={}}
    return O.Compile(API.Groups(),vocab)
end
function API.GroupByID(id) for _,g in ipairs(API.Groups()) do if g.id==id then return g end end end
-- Nome da aba de banco: o do jogo (C_Bank.FetchPurchasedBankTabData) quando há, senão "Aba N".
local tabNames={}

-- Abas conhecidas de cada banco ------------------------------------------------------------------------------------------
-- { key, kind, tab (1..), id (BagIndex ou aba da guilda), label, live, seen }. Banco do personagem: só o atual.
function API.Tabs(kind)
    if st.sample then
        local list={}
        if kind==st.sample.kind then
            for _,c in ipairs(st.sample.containers) do list[#list+1]={key=c.key,kind=kind,tab=c.tab,id=c.id,label=c.label,live=true} end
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
    for _,t in ipairs(list) do t.live=live end
    return list
end
function API.IsOpen(kind)
    if st.sample then return kind==st.sample.kind end
    local a=inv()
    if not a then return false end
    if kind=="guild" then return a.GuildOpen() end
    return a.BankOpen()==true
end

-- Leitura ao vivo ---------------------------------------------------------------------------------------------------------
local function itemOf(link) return type(link)=="string" and Acc.ItemString(link) or nil end
local function bagContainer(id,key,label,extra)
    local C=G("C_Container")
    local slots=call(C and C.GetContainerNumSlots,id) or 0
    local items,locked={},false
    for slot=1,slots do
        local i=call(C.GetContainerItemInfo,id,slot)
        if type(i)=="table" and type(i.hyperlink)=="string" then
            local item=itemOf(i.hyperlink)
            if item then items[slot]={item=item,count=i.stackCount or 1,bound=i.isBound==true,locked=i.isLocked==true} end
            if i.isLocked then locked=true end
        end
    end
    local c={id=id,key=key,label=label,slots=slots,items=items,locked=locked}
    for k,v in pairs(extra or {}) do c[k]=v end
    return c
end
-- Monta o escopo do plano para um banco aberto. mode "stow" acrescenta as bolsas (0 a 5) como origem.
function API.Scope(kind,mode)
    if not API.IsOpen(kind) then return nil,"closed" end
    if st.sample then
        local containers={}
        local rules=API.Rules()
        for _,c in ipairs(st.sample.containers) do
            local items={}
            for slot,e in pairs(c.items) do items[slot]={item=e.item,count=e.count} end
            containers[#containers+1]={id=c.id,tab=c.tab,key=c.key,label=c.label,slots=c.slots,items=items,rule=O.TabRule(rules,c.key)}
        end
        local info=st.sample.info
        return {kind=kind,mode=mode or "organize",containers=containers,groups=API.Compiled(),info=function(key) return info[key] or {pending=true} end}
    end
    local a=inv()
    local me=a and a.Me()
    if not me then return nil,"no_character" end
    st.me=me
    local rules=API.Rules()
    local containers={}
    if kind=="bank" or kind=="warband" then
        local bank=G("C_Bank")
        local bankType=enum("BankType",kind=="bank" and "Character" or "Account",kind=="bank" and 0 or 2)
        if bank and bank.CanViewBank and call(bank.CanViewBank,bankType)==false then return nil,"no_view" end
        local ids=bank and call(bank.FetchPurchasedBankTabIDs,bankType) or {}
        for _,d in ipairs(bank and call(bank.FetchPurchasedBankTabData,bankType) or {}) do
            if type(d)=="table" and type(d.ID)=="number" and type(d.name)=="string" and d.name~="" then tabNames[d.ID]=d.name end
        end
        local rowMajor=bank and bank.ShouldUsePlayerBagsInBank and call(bank.ShouldUsePlayerBagsInBank)==true and O.ROW_MAJOR_COLUMNS or nil
        for _,id in ipairs(type(ids)=="table" and ids or {}) do
            local first=kind=="bank" and Acc.BANK_FIRST or Acc.WARBAND_FIRST
            local tab=id-first+1
            local key=O.TabKey(kind,me.guid,id)
            local c=bagContainer(id,key,tabNames[id] or ("Aba "..tab),{tab=tab,rowMajor=rowMajor,rule=O.TabRule(rules,key)})
            containers[#containers+1]=c
        end
    elseif kind=="guild" then
        local g=a.GuildState and a.GuildState()
        if g and not g.done then return nil,"guild_reading" end
        if not me.guild then return nil,"no_guild" end
        local n=call(G("GetNumGuildBankTabs")) or 0
        for tab=1,math.min(n,Acc.MAX_TABS) do
            local name,_,viewable,canDeposit,numWithdrawals,remaining=call(G("GetGuildBankTabInfo"),tab)
            if viewable then
                if type(name)=="string" and name~="" then tabNames["g"..tab]=name end
                local withdraw=type(remaining)=="number" and remaining or (type(numWithdrawals)=="number" and numWithdrawals or 0)
                if numWithdrawals==-1 then withdraw=-1 end
                local items,locked={},false
                for slot=1,API.GUILD_SLOTS do
                    local link=call(G("GetGuildBankItemLink"),tab,slot)
                    if type(link)=="string" then
                        local _,count,isLocked=call(G("GetGuildBankItemInfo"),tab,slot)
                        local item=itemOf(link)
                        if item then items[slot]={item=item,count=count or 1,locked=isLocked==true} end
                        if isLocked then locked=true end
                    end
                end
                local key=O.TabKey("guild",me.guild,tab)
                containers[#containers+1]={id=tab,tab=tab,guild=true,key=key,label=tabNames["g"..tab] or ("Aba "..tab),slots=API.GUILD_SLOTS,
                    items=items,locked=locked,rule=O.TabRule(rules,key),perm={view=true,deposit=canDeposit==true,withdraw=withdraw}}
            end
        end
    else return nil,"unknown_kind" end
    if mode=="stow" then
        for bag=0,5 do
            containers[#containers+1]=bagContainer(bag,"bags:"..bag,bag==5 and "Bolsa de reagentes" or ("Bolsa "..(bag+1)),{bag=true,tab=bag==5 and 2 or 1})
        end
    end
    local function allowed(item,holder,container)
        if kind=="guild" then return not holder.bound end
        if kind=="warband" and container.bag then
            local bank,Loc=G("C_Bank"),G("ItemLocation")
            if bank and bank.IsItemAllowedInBankType and Loc and Loc.CreateFromBagAndSlot and holder.slot then
                local ok=call(bank.IsItemAllowedInBankType,enum("BankType","Account",2),Loc:CreateFromBagAndSlot(container.id,holder.slot))
                if ok~=nil then return ok end
            end
            return not (holder.bound and item.bindType~=7 and item.bindType~=8 and item.bindType~=9)
        end
        return true
    end
    return {kind=kind,mode=mode or "organize",containers=containers,groups=API.Compiled(),info=a.Info,allowed=allowed}
end
local function stateOf(scope)
    local state={}
    for ci,c in ipairs(scope.containers) do state[ci]=c.items end
    return state
end

-- Plano --------------------------------------------------------------------------------------------------------------------
-- Devolve o plano (com scope) ou nil e o motivo: closed, combat, no_character, no_guild, guild_reading, running.
function API.MakePlan(kind,mode)
    if st.run and not st.run.finished then return nil,"running" end
    if combat() then return nil,"combat" end
    local scope,why=API.Scope(kind,mode)
    if not scope then return nil,why end
    -- O holder de cada espaço leva o número do espaço (para IsItemAllowedInBankType).
    local allowed=scope.allowed
    if allowed then scope.allowed=function(item,holder,container) return allowed(item,holder,container) end end
    for _,c in ipairs(scope.containers) do for slot,e in pairs(c.items) do e.slot=slot end end
    local t0=clock()
    local plan=O.Plan(scope)
    plan.ms=clock()-t0
    plan.scope=scope
    plan.tasks=API.Tasks()
    st.plan,st.scope=plan,scope
    st.lastResult=nil
    notify()
    return plan
end
function API.Plan() return st.plan end
function API.ClearPlan() if st.run and not st.run.finished then return false end; st.plan,st.scope=nil,nil; notify(); return true end

-- Tarefas para outros personagens (base da conta) ----------------------------------------------------------------------------
-- Recalcula com o que a base sabe dos outros personagens, risca as que a base viu acontecer e guarda.
function API.Tasks()
    local a=inv()
    local store=a and a.Store()
    if not store then return {} end
    local me=a.Me()
    local holdings={}
    store.Each(function(h) holdings[#holdings+1]=h end)
    local fresh=O.Tasks(holdings,API.Compiled(),API.Rules(),a.Info,me and me.guid,me and me.guild)
    local labels={}
    for _,kind in ipairs({"warband","guild"}) do for _,t in ipairs(API.Tabs(kind)) do labels[t.key]=t.label end end
    local list=O.UpdateTasks(store.Tasks and store.Tasks() or {},fresh,now(),labels)
    if store.SetTasks and not store.ReadOnly() then store.SetTasks(list) end
    -- Para a tela: nome do personagem e do item.
    local names={}
    for _,c in ipairs(a.Characters()) do names[c.guid]=c.name end
    for _,task in ipairs(list) do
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
    no_space="Faltou um espaço livre para abrir caminho.",withdraw="Acabaram as retiradas de hoje nesta aba da guilda.",
    cursor_stuck="Um item ficou no cursor e voltou ao lugar: a organização parou."}
API.STOP_TEXT=STOP_TEXT
local function containerOf(run,ci) return run.scope.containers[ci] end
local function describe(run,step)
    local a=inv()
    local item=a and a.Info(step.item)
    local name=item and item.name or "item"
    local from,to=containerOf(run,step.from.ci),containerOf(run,step.to.ci)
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
local function finish(run,reason)
    if run.finished then return end
    run.finished=true
    run.stopped=reason~="done" and reason or nil
    if cursorBusy() and run.mine then clearCursor() end
    run.ms=clock()-run.started
    -- Conferência: lê o banco de novo e compara com o plano.
    local scope=API.IsOpen(run.kind) and API.Scope(run.kind,run.plan.mode)
    if scope then
        local state=stateOf(scope)
        -- Mesmos contêineres (pela chave) na mesma ordem do plano.
        local byKey={}
        for ci,c in ipairs(scope.containers) do byKey[c.key]=ci end
        local mapped={}
        for ci,c in ipairs(run.scope.containers) do mapped[ci]=state[byKey[c.key]] or {} end
        run.wrong=O.Verify(run.plan,mapped)
    else run.wrong=nil end
    if inv() and inv().Mark then inv().Mark("bank") end
    st.lastResult=run
    local sentinel=addon.SentinelAPI
    if sentinel and sentinel.OrganizeRun and run.done>0 then
        pcall(sentinel.OrganizeRun,run.kind,{moves=run.done,failed=#run.failed,blocked=run.blocked,ms=run.ms,stopped=run.stopped})
    end
    notify()
end
API.Finish=finish
local function stop(run,reason,detail)
    if run.finished then return end
    if detail then run.failed[#run.failed+1]=detail end
    finish(run,reason)
end
-- Lê o estado ao vivo na ordem dos contêineres do plano. Devolve o estado e se algum espaço está travado.
local function liveState(run)
    local scope=API.Scope(run.kind,run.plan.mode)
    if not scope then return nil end
    local byKey={}
    for ci,c in ipairs(scope.containers) do byKey[c.key]=c end
    local state,locked={},false
    for ci,c in ipairs(run.scope.containers) do
        local live=byKey[c.key]
        state[ci]=live and live.items or {}
        if live then
            c.perm=live.perm or c.perm
            if live.locked then locked=true end
        end
    end
    return state,locked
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
local tick
local function schedule(run,delay)
    local token=run.token
    after(delay or API.TICK,function() if st.run==run and run.token==token then safe(tick,"organize_tick")(run) end end)
end
tick=function(run)
    if run.finished or run.paused then return end
    if combat() then return stop(run,"combat") end
    if not API.IsOpen(run.kind) then return stop(run,"closed") end
    if cursorBusy() then return stop(run,"cursor") end
    local state,locked=liveState(run)
    if not state then return stop(run,"closed") end
    if locked then
        run.waitSince=run.waitSince or clock()
        if clock()-run.waitSince>API.STEP_TIMEOUT*1000 then return stop(run,"slow") end
        if run.mode=="auto" or run.stepping then schedule(run) end
        return
    end
    run.waitSince=nil
    local step,why=O.NextStep(run.scope,run.plan,state)
    if not step then
        if why=="done" then return finish(run,"done") end
        return stop(run,why)
    end
    run.next=step
    run.nextText=describe(run,step)
    if run.mode=="click" and not run.stepping then notify(); return end
    run.stepping=false
    -- O mesmo passo duas vezes seguidas sem efeito: para.
    local sig=step.type..step.from.ci..":"..step.from.slot..">"..step.to.ci..":"..step.to.slot..":"..(step.count or 0)
    if run.lastSig==sig then
        run.repeats=(run.repeats or 0)+1
        if run.repeats>=2 then return stop(run,"stuck",run.nextText) end
    else run.repeats=0 end
    run.lastSig=sig
    local ok,err=execute(run,step)
    if not ok then
        if err=="withdraw" then return stop(run,"withdraw",run.nextText) end
        if err=="cursor_stuck" then return stop(run,"cursor_stuck",run.nextText) end
        run.failed[#run.failed+1]=run.nextText
        if #run.failed>=3 then return stop(run,"stuck") end
    else
        run.done=run.done+1
        local from=containerOf(run,step.from.ci)
        if from.guild and step.from.ci~=step.to.ci and from.perm and type(from.perm.withdraw)=="number" and from.perm.withdraw>0 then
            from.perm.withdraw=from.perm.withdraw-1
        end
    end
    run.waitSince=clock()
    notify()
    if run.mode=="auto" then schedule(run) end
end
-- Começa a execução do plano atual. Só por um clique do jogador (a tela chama ao clicar em Executar).
function API.Run(options)
    local plan=st.plan
    if not plan then return nil,"no_plan" end
    if st.sample then return nil,"sample" end
    if st.run and not st.run.finished then return nil,"running" end
    if combat() then return nil,"combat" end
    if not API.IsOpen(plan.kind) then return nil,"closed" end
    if cursorBusy() then return nil,"cursor" end
    local mode=(options and options.mode) or read("orgStepMode") or "auto"
    local run={kind=plan.kind,plan=plan,scope=plan.scope,mode=mode=="click" and "click" or "auto",done=0,total=plan.moves,failed={},blocked=0,
        started=clock(),token={},finished=false}
    st.run=run
    st.lastResult=nil
    notify()
    safe(tick,"organize_tick")(run)
    return run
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
            GameTooltip:AddLine("Abre a aba Organizar dos Itens da conta: grupos por aba, plano e execução.",.85,.85,.85,true); GameTooltip:Show() end end)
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
    st.settings=options.Settings
    if not G("CreateFrame") or not G("C_Container") then return end
    local events=CreateFrame("Frame")
    for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","BANKFRAME_OPENED","BANKFRAME_CLOSED","GUILDBANKFRAME_OPENED",
        "GUILDBANKFRAME_CLOSED","PLAYER_INTERACTION_MANAGER_FRAME_SHOW","PLAYER_INTERACTION_MANAGER_FRAME_HIDE","ITEM_LOCK_CHANGED",
        "BAG_UPDATE_DELAYED","GUILDBANKBAGSLOTS_CHANGED","GUILDBANK_ITEM_LOCK_CHANGED","ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN"}) do
        pcall(events.RegisterEvent,events,event)
    end
    local guildBanker=enum("PlayerInteractionType","GuildBanker",10)
    events:SetScript("OnEvent",function(_,event,a1)
        safe(function()
            local run=st.run
            if event=="PLAYER_REGEN_DISABLED" then
                st.combat=true
                if run and not run.finished then stop(run,"combat") end
                return
            end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false; return end
            if event=="BANKFRAME_OPENED" then buildButton(); after(0,function() API.ShowButton("bank") end); notify(); return end
            if event=="GUILDBANKFRAME_OPENED" or (event=="PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and plain(a1)==guildBanker) then
                buildButton(); after(0,function() API.ShowButton("guild") end); notify(); return end
            if event=="BANKFRAME_CLOSED" then
                API.HideButton(); if run and not run.finished and run.kind~="guild" then stop(run,"closed") end; notify(); return end
            if event=="GUILDBANKFRAME_CLOSED" or (event=="PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and plain(a1)==guildBanker) then
                API.HideButton("guild"); if run and not run.finished and run.kind=="guild" then stop(run,"closed") end; notify(); return end
            if event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then
                if plain(a1)=="NerdWow" and run and not run.finished then
                    run.blocked=run.blocked+1
                    if cursorBusy() then clearCursor() end
                    run.mode="click"; run.paused=true; run.token={}; run.notice=STOP_TEXT.blocked
                    notify()
                end
                return
            end
            -- Travas e respostas do servidor: o próximo passo sai assim que tudo destravar.
            if run and not run.finished and not run.paused and run.mode=="auto" then schedule(run,.05) end
        end,"organize_event")()
    end)
    st.events=events
end

-- Amostra fictícia (autoteste e geometria): o banco de SelfTestFixtures.OrganizeSample faz as vezes do banco aberto. Só o
-- plano e a tela; Executar recusa ("sample"). nil volta ao banco real.
function API.UseSampleForTest(sample)
    st.sample=sample
    st.plan,st.scope,st.lastResult=nil,nil,nil
    if st.run and not st.run.finished then st.run.token={}; finish(st.run,"cancel") end
    st.run=nil
    notify()
end
function API.Sample() return st.sample end

-- Testes ------------------------------------------------------------------------------------------------------------------
function API.SetPlanForTest(plan,scope) st.plan=plan; if plan then plan.scope=scope end; st.scope=scope end
function API.ResetForTest() st.run=nil; st.plan=nil; st.scope=nil; st.lastResult=nil; st.combat=false end
