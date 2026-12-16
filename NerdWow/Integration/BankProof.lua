local _,addon=...
local Proof={}
addon.BankProof=Proof
local active
local function G(name) return rawget(_G,name) end
local function inventory() return addon.AccountInventoryAPI end
local function organizer() return addon.BankOrganizerAPI end
local function busyCursor() return GetCursorInfo()~=nil end
local function clock() return debugprofilestop() end
local function matches(a,b) return (not a and not b) or addon.BankOrganizer.SameStack(a,b) end

local function read(place,slot)
    if place.guild then
        local link=GetGuildBankItemLink(place.id,slot)
        local icon,count,locked=GetGuildBankItemInfo(place.id,slot)
        if not link then return nil,icon~=nil or locked==true end
        local key=addon.AccountInventory.ItemString(link)
        if not key or type(count)~="number" then return nil,true end
        return {item=key,count=count,bound=false},locked==true
    end
    local i=C_Container.GetContainerItemInfo(place.id,slot)
    if not i then return nil,false end
    local key=addon.AccountInventory.ItemString(i.hyperlink)
    if not key or type(i.stackCount)~="number" then return nil,true end
    return {item=key,count=i.stackCount,bound=i.isBound==true},i.isLocked==true
end

local function pickup(place,slot,amount)
    if place.guild then
        if amount then SplitGuildBankItem(place.id,slot,amount) else PickupGuildBankItem(place.id,slot) end
    else
        C_Container.PickupContainerItem(place.id,slot)
    end
end

local function add(total,e)
    if not e then return end
    local k=addon.BankOrganizer.StackKey(e.item,e.bound)
    total[k]=(total[k] or 0)+e.count
end

local function differences(a,b)
    local n=0
    for k,v in pairs(a) do if v~=b[k] then n=n+1 end end
    for k in pairs(b) do if a[k]==nil then n=n+1 end end
    return n
end

local function guard(s)
    if InCombatLockdown() then return "combate" end
    if s.stop then return s.stop end
    if s.guild and (not inventory().GuildOpen() or inventory().CurrentGuildTab()~=s.tab) then return "banco fechado ou aba alterada" end
    if s.guild then
        if type(s.tab)~="number" then return "aba da guilda indisponível" end
        local _,_,visible,deposit,_,remaining=GetGuildBankTabInfo(s.tab)
        if not visible or not deposit then return "sem permissão de depósito" end
        if s.withdraw~=nil and remaining~=s.withdraw then return "retiradas mudaram" end
    end
    if not s.guild and not inventory().BankOpen() then return "banco fechado" end
    if busyCursor() then return "cursor ocupado" end
end

local function snapshot(s,places,wait)
    local state,total={},{}
    local started=clock()
    for index,place in ipairs(places) do
        local count=place.guild and inventory().GUILD_SLOTS or C_Container.GetContainerNumSlots(place.id)
        if count~=place.slots then return nil,"número de espaços mudou" end
        local contents={}
        state[index]=contents
        for slot=1,place.slots do
            if clock()-started>=2 then
                wait(0)
                local why=guard(s)
                if why then return nil,why end
                started=clock()
            end
            local e,locked=read(place,slot)
            if locked then return nil,"espaço travado ou ilegível" end
            contents[slot]=e
            add(total,e)
        end
    end
    s.maxMs=math.max(s.maxMs,clock()-started)
    return state,total
end

local function verify(s,places,expected,counts,wait)
    local state,total=snapshot(s,places,wait)
    if not state then return total end
    for i,place in ipairs(places) do
        for slot=1,place.slots do
            if not matches(state[i][slot],expected[i][slot]) then s.slotsChanged=s.slotsChanged+1 end
        end
    end
    s.countsChanged=differences(total,counts)
    if s.slotsChanged>0 or s.countsChanged>0 then return "diferença de espaços ou contagem" end
end

local function move(s,places,a,b,expectedA,expectedB,outA,outB,amount,wait)
    local reason=guard(s)
    if reason then return reason end
    local from,to=places[a.place],places[b.place]
    local first,lockedA=read(from,a.slot)
    local second,lockedB=read(to,b.slot)
    if lockedA or lockedB then return "espaço travado ou ilegível" end
    if not matches(first,expectedA) or not matches(second,expectedB) then
        s.slotsChanged=s.slotsChanged+1
        return "diferença antes do movimento"
    end
    local signal=s.signal
    local started=clock()
    s.attempted=s.attempted+1
    s.ownsCursor=true
    local ok=pcall(pickup,from,a.slot,amount)
    if not ok or GetCursorInfo()~="item" then return "jogo recusou pegar" end
    if s.stop or InCombatLockdown() then return s.stop or "combate" end
    if s.guild and (inventory().CurrentGuildTab()~=s.tab or not inventory().GuildOpen()) then return "banco fechado ou aba alterada" end
    ok=pcall(pickup,to,b.slot)
    if not ok or busyCursor() then return "jogo recusou pôr" end
    s.ownsCursor=false
    s.maxMs=math.max(s.maxMs,clock()-started)
    local deadline=clock()+4000
    repeat
        wait(.1)
        reason=guard(s)
        if reason then return reason end
        if s.signal~=signal then
            first,lockedA=read(from,a.slot)
            second,lockedB=read(to,b.slot)
            if not lockedA and not lockedB then
                if not matches(first,outA) or not matches(second,outB) then
                    s.slotsChanged=s.slotsChanged+1
                    return "diferença após o movimento"
                end
                s.moves=s.moves+1
                return nil
            end
        end
    until clock()>=deadline
    if lockedA or lockedB then return "trava sem confirmação" end
    return "servidor sem resposta"
end

local function empty(contents,slots)
    for slot=1,slots do if not contents[slot] then return slot end end
end

local function check(s,source,bag,wait,report)
    local places=bag and {source,bag} or {source}
    local baseline,counts=snapshot(s,places,wait)
    if not baseline then return counts end
    local items=baseline[1]
    local destination=empty(bag and baseline[2] or items,(bag or source).slots)
    if not destination then return bag and "bolsas cheias" or "sem espaço vazio na aba" end
    local origin
    for slot=1,source.slots do
        local e=items[slot]
        if e and (not bag or not e.bound or source.kind=="bank") then origin=slot; break end
    end
    if not origin then report(source.kind,nil,"não havia caso"); return end
    local a,b={place=1,slot=origin},{place=bag and 2 or 1,slot=destination}
    local item=items[origin]
    local reason=move(s,places,a,b,item,nil,nil,item,nil,wait)
    if reason then return reason end
    items[origin]=nil; baseline[b.place][destination]=item
    reason=verify(s,places,baseline,counts,wait)
    if reason then return reason end
    reason=move(s,places,b,a,item,nil,nil,item,nil,wait)
    if reason then return reason end
    baseline[b.place][destination]=nil; items[origin]=item
    reason=verify(s,places,baseline,counts,wait)
    if reason then return reason end
    report(source.kind,true,"ida e volta: 2 movimentos")
    if bag then return end
    local inv=inventory()
    local first,second
    for slot=1,source.slots do
        local e=items[slot]
        if e then
            local limit=addon.BankOrganizer.StackLimit(inv.Info(e.item))
            if limit and e.count<limit then
                for other=slot+1,source.slots do
                    local d=items[other]
                    if d and d.item==e.item and e.count+d.count<=limit then first,second=slot,other; break end
                end
            end
        end
        if first then break end
        if slot%8==0 then wait(0); reason=guard(s); if reason then return reason end end
    end
    if not first then report("juncao",nil,"não havia caso reversível"); return end
    a.slot,b.slot=first,second
    local original,target=items[first],items[second]
    local merged={item=target.item,bound=target.bound,count=original.count+target.count}
    reason=move(s,places,a,b,original,target,nil,merged,nil,wait)
    if reason then return reason end
    items[first],items[second]=nil,merged
    reason=verify(s,places,baseline,counts,wait)
    if reason then return reason end
    reason=move(s,places,b,a,merged,nil,target,original,original.count,wait)
    if reason then return reason end
    items[first],items[second]=original,target
    reason=verify(s,places,baseline,counts,wait)
    if not reason then s.merges=1; report("juncao",true,"junções revertidas: 1") end
    return reason
end

function Proof.Active() return active~=nil end
function Proof.Stop(reason)
    local s=active
    if not s then return end
    active=nil
    if s.ownsCursor and busyCursor() then pcall(ClearCursor) end
    if s.guild then
        if s.sweeping then inventory().CancelGuildSweep(reason or "cancel") end
        inventory().HoldGuildDepositPhotos(false)
    end
    if s.events then
        s.events:SetScript("OnEvent",nil)
        if s.events.UnregisterAllEvents then s.events:UnregisterAllEvents() end
    end
    return s
end

function Proof.Run(wait,report)
    local inv,org=inventory(),organizer()
    local run=org.Current()
    if active or org.Preparing() or inv.GuildSweeping() or (run and (not run.finished or run.verifying)) then return "organização em andamento" end
    local guild=inv.GuildOpen()
    local s={guild=guild,tab=inv.CurrentGuildTab(),attempted=0,moves=0,merges=0,maxMs=0,signal=0,slotsChanged=0,countsChanged=0}
    active=s
    local reason=guard(s)
    if reason then return reason end
    local bag
    for id=0,4 do
        local slots=C_Container.GetContainerNumSlots(id) or 0
        local free,family=C_Container.GetContainerNumFreeSlots(id)
        if free and free>0 and (family==0 or id==0 and family==nil) then bag={id=id,slots=slots}; break end
    end
    if not bag then return "bolsas cheias" end
    local events=CreateFrame("Frame")
    s.events=events
    for _,event in ipairs({"BAG_UPDATE_DELAYED","PLAYERBANKSLOTS_CHANGED","BANK_TAB_SLOTS_CHANGED","GUILDBANKBAGSLOTS_CHANGED",
        "BANKFRAME_CLOSED","GUILDBANKFRAME_CLOSED","ADDON_ACTION_FORBIDDEN","ADDON_ACTION_BLOCKED"}) do pcall(events.RegisterEvent,events,event) end
    events:SetScript("OnEvent",function(_,event,owner)
        if event=="BANKFRAME_CLOSED" or event=="GUILDBANKFRAME_CLOSED" then s.stop="banco fechado"
        elseif event=="ADDON_ACTION_FORBIDDEN" or event=="ADDON_ACTION_BLOCKED" then
            if owner=="NerdWow" then s.stop="jogo bloqueou a ação" end
        elseif (event=="GUILDBANKBAGSLOTS_CHANGED")==guild then s.signal=s.signal+1 end
    end)
    if guild then
        if not org.GuildOn() then return "modo Não mexer" end
        local before=select(6,GetGuildBankTabInfo(s.tab))
        if type(before)~="number" then return "retiradas indisponíveis" end
        local response
        s.sweeping=true
        local started=inv.GuildSweep(function(ok,why,n,total) response={ok=ok,n=n,total=total} end,
            {stop=function() if active~=s then return "cancel" end; return s.stop end})
        if not started then return "leitura da guilda indisponível" end
        repeat wait(.1) until response or s.stop
        if response then s.sweeping=false end
        if s.stop then return s.stop end
        local shown,tab=inv.GuildWindowItems()
        report("leitura",response.ok and shown~=nil and shown>0 and tab==s.tab,
            string.format("abas lidas: %d de %d, itens visíveis: %d",response.n or 0,response.total or 0,shown or 0))
        if not response.ok or shown==nil or tab~=s.tab then return "leitura da guilda incompleta" end
        if shown==0 then report("guilda",nil,"não havia caso"); return end
        s.withdraw=before
        inv.HoldGuildDepositPhotos(true)
        reason=check(s,{guild=true,id=s.tab,slots=inv.GUILD_SLOTS,kind="guilda"},nil,wait,report)
        if reason then return reason end
        if before~=select(6,GetGuildBankTabInfo(s.tab)) then return "retiradas mudaram" end
        report("retiradas",true,"variação de retiradas: 0")
    else
        for _,bank in ipairs({{id=0,kind="banco"},{id=2,kind="bando"}}) do
            local chosen
            for _,id in ipairs(C_Bank.FetchPurchasedBankTabIDs(bank.id) or {}) do
                local place={id=id,slots=C_Container.GetContainerNumSlots(id),kind=bank.kind}
                for slot=1,place.slots do
                    local e=read(place,slot)
                    if e and (bank.kind=="banco" or not e.bound) then chosen=place; break end
                end
                if chosen then break end
            end
            if chosen then
                reason=check(s,chosen,bag,wait,report)
                if reason then return reason end
            else report(bank.kind,nil,"não havia caso") end
        end
    end
    if s.maxMs>8 then return "quadro acima de 8 ms" end
end
