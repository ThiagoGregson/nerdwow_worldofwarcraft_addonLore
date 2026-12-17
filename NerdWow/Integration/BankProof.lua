local _,addon=...
local Proof={}
addon.BankProof=Proof
local active
local offer
local reportStop
local function G(name) return rawget(_G,name) end
local function inventory() return addon.AccountInventoryAPI end
local function organizer() return addon.BankOrganizerAPI end
local function busyCursor() return GetCursorInfo()~=nil end
local function clock() return debugprofilestop() end
local function matches(a,b) return (not a and not b) or addon.BankOrganizer.SameStack(a,b) end
local function bankType(kind)
    local types=G("Enum") and Enum.BankType
    if kind=="bando" then return types and types.Account or 2 end
    return types and types.Character or 0
end
local function reagentBag() return (G("Enum") and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5 end

local function read(place,slot)
    if place.guild then
        local link=GetGuildBankItemLink(place.id,slot)
        local icon,count,locked=GetGuildBankItemInfo(place.id,slot)
        if not link then return nil,icon~=nil or locked==true end
        local key=addon.AccountInventory.ItemString(link)
        if not key or type(count)~="number" then return nil,true end
        return {item=key,count=count,bound=false,link=link},locked==true
    end
    local i=C_Container.GetContainerItemInfo(place.id,slot)
    if not i then return nil,false end
    local key=addon.AccountInventory.ItemString(i.hyperlink)
    if not key or type(i.stackCount)~="number" then return nil,true end
    return {item=key,count=i.stackCount,bound=i.isBound==true,link=i.hyperlink},i.isLocked==true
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
    if s.guild then
        if not inventory().GuildOpen() then return "banco fechado" end
        if inventory().CurrentGuildTab()~=s.tab then return "troca de aba da guilda" end
        if type(s.tab)~="number" then return "aba da guilda indisponível" end
        local frame=G("GuildBankFrame")
        if frame and frame.mode and frame.mode~="bank" then return "abra o modo de itens do banco da guilda" end
        local _,_,visible,deposit,_,remaining=GetGuildBankTabInfo(s.tab)
        if not visible or not deposit then return "sem permissão de depósito" end
        if s.withdraw~=nil and remaining~=s.withdraw then return "retiradas mudaram" end
    end
    if not s.guild and not inventory().BankOpen() then return "banco fechado" end
    if s.account and C_Bank.CanUseBank and not C_Bank.CanUseBank(bankType("bando")) then return "Bando de Guerra indisponível para movimentação" end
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
                s.maxMs=math.max(s.maxMs,clock()-started)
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

local function verify(s,places,expected,counts,wait,transit)
    local state,total=snapshot(s,places,wait)
    if not state then return total end
    local changed=0
    local related,ambiguous
    local started=clock()
    for i,place in ipairs(places) do
        for slot=1,place.slots do
            if slot%16==0 and clock()-started>=2 then
                s.maxMs=math.max(s.maxMs,clock()-started)
                wait(0)
                local why=guard(s)
                if why then return why end
                started=clock()
            end
            local want=expected[i][slot]
            local actual=state[i][slot]
            if transit then
                if actual and actual.item==transit.item.item and actual.bound==transit.item.bound
                    and actual.count-(want and want.item==actual.item and want.count or 0)==transit.item.count then
                    if related then ambiguous=true else related={place=i,slot=slot} end
                end
                if i==transit.a.place and slot==transit.a.slot then want=nil end
                if i==transit.b.place and slot==transit.b.slot then want=transit.item end
            end
            if not matches(actual,want) then changed=changed+1 end
        end
    end
    if transit then transit.observed=not ambiguous and related or nil end
    s.slotsChanged=changed
    s.countsChanged=differences(total,counts)
    s.maxMs=math.max(s.maxMs,clock()-started)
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
    local signal,pulse=s.signal,s.pulse
    local initialPulse=pulse
    local started=clock()
    s.attempted=s.attempted+1
    s.settled=false
    s.ownsCursor=true
    local ok=pcall(pickup,from,a.slot,amount)
    if not ok or GetCursorInfo()~="item" then return "jogo recusou pegar" end
    if s.stop or InCombatLockdown() then return s.stop or "combate" end
    if s.guild and (inventory().CurrentGuildTab()~=s.tab or not inventory().GuildOpen()) then return "banco fechado ou aba alterada" end
    ok=pcall(pickup,to,b.slot)
    if not ok or busyCursor() then return "jogo recusou pôr" end
    s.ownsCursor=false
    s.maxMs=math.max(s.maxMs,clock()-started)
    local nextRead=clock()+200
    local deadline=clock()+4000
    repeat
        wait(.1)
        reason=guard(s)
        if reason then return reason end
        local now=clock()
        local readAgain=s.account and (s.pulse~=pulse or now>=nextRead or now>=deadline) or not s.account and s.signal~=signal
        if readAgain then
            local began=clock()
            pulse,nextRead=s.pulse,now+200
            first,lockedA=read(from,a.slot)
            second,lockedB=read(to,b.slot)
            s.maxMs=math.max(s.maxMs,clock()-began)
            if not lockedA and not lockedB then
                local sourceDone,destinationDone=matches(first,outA),matches(second,outB)
                if sourceDone and destinationDone then
                    s.settled=true
                    s.moves=s.moves+1
                    return nil
                end
                -- Cada ponta do Bando pode atualizar num quadro diferente.
                if not s.account or not (sourceDone or matches(first,expectedA)) or not (destinationDone or matches(second,expectedB)) then
                    s.settled=true
                    s.slotsChanged=s.slotsChanged+1
                    return "diferença após o movimento"
                end
            end
        end
    until clock()>=deadline
    if lockedA or lockedB then return "trava sem confirmação" end
    if s.account and (not matches(first,expectedA) or not matches(second,expectedB)) then
        s.settled=s.pulse~=initialPulse
        return "mudança incompleta até o prazo"
    end
    if s.account then return "nenhuma mudança até o prazo" end
    return "servidor sem resposta"
end

local function empty(contents,slots)
    for slot=1,slots do if not contents[slot] then return slot end end
end

local NO_SPACE="nenhum espaço livre numa bolsa que aceite os itens do banco"
local function availableBags(s,wait)
    local reagent=reagentBag()
    local bags,types={}, {normal=0,reagent=0,special=0,unknown=0}
    local started=clock()
    for id=0,reagent do
        local slots=C_Container.GetContainerNumSlots(id) or 0
        local free,family=C_Container.GetContainerNumFreeSlots(id)
        if slots>0 and type(free)=="number" and free>0 then
            local kind=id==reagent and "reagent" or (family==0 or id==0 and family==nil) and "normal"
                or type(family)=="number" and family>0 and "special" or "unknown"
            types[kind]=types[kind]+free
            if kind~="unknown" then
                for slot=1,slots do
                    if clock()-started>=2 then
                        s.maxMs=math.max(s.maxMs,clock()-started)
                        wait(0)
                        local why=guard(s)
                        if why then return nil,why end
                        started=clock()
                    end
                    local item,locked=read({id=id},slot)
                    if not item and not locked then
                        bags[#bags+1]={id=id,slots=slots,slot=slot,kind=kind,family=family}
                        break
                    end
                end
            end
        end
    end
    s.freeLabel=string.format("espaços livres: %d comuns, %d de reagentes, %d de profissão, %d sem tipo",
        types.normal,types.reagent,types.special,types.unknown)
    s.maxMs=math.max(s.maxMs,clock()-started)
    return bags
end

local function compatible(bag,link,item)
    if bag.kind=="normal" then return true end
    if item.pending then return nil end
    if bag.kind=="reagent" then return select(17,C_Item.GetItemInfo(link))==true end
    local family=C_Item.GetItemFamily and C_Item.GetItemFamily(link)
    local bits=G("bit")
    if not bits or type(family)~="number" then return nil end
    return item.classID~=1 and item.classID~=11 and bits.band(family,bag.family)>0
end

local function choose(s,bank,bags,wait)
    local best,any,unresolved
    local started=clock()
    for tab,id in ipairs(C_Bank.FetchPurchasedBankTabIDs(bankType(bank)) or {}) do
        local place={id=id,tab=tab,kind=bank,slots=C_Container.GetContainerNumSlots(id)}
        for slot=1,place.slots do
            if clock()-started>=2 then
                s.maxMs=math.max(s.maxMs,clock()-started)
                wait(0)
                local why=guard(s)
                if why then return nil,why end
                started=clock()
            end
            local e,locked=read(place,slot)
            if locked then return nil,"espaço travado ou ilegível" end
            if e and (bank~="bando" or not e.bound) then
                any=true
                if #bags==0 then return nil,NO_SPACE end
                local link=addon.AccountInventory.Link(e.item)
                local item=inventory().Info(e.item) or {}
                for _,bag in ipairs(bags) do
                    local accepts=compatible(bag,link,item)
                    if accepts then
                        local score=(bag.kind=="normal" and 0 or 10000)+(item.quality or 10)*1000+e.count
                        if not best or score<best.score then best={place=place,slot=slot,item=e,bag=bag,score=score} end
                    elseif accepts==nil then
                        unresolved=true
                    end
                end
            end
        end
    end
    s.maxMs=math.max(s.maxMs,clock()-started)
    if not best and unresolved then return nil,"dados do item indisponíveis para conferir a bolsa" end
    if not best then return nil,any and NO_SPACE or nil end
    return best
end

local function itemLocation(place,slot)
    if not place.guild and G("ItemLocation") then return ItemLocation:CreateFromBagAndSlot(place.id,slot) end
end

local function guidAt(place,slot)
    local location=itemLocation(place,slot)
    if not location or not C_Item.GetItemGUID then return end
    local ok,guid=pcall(C_Item.GetItemGUID,location)
    if ok and type(guid)=="string" and not (G("issecretvalue") and issecretvalue(guid)) then return guid end
end

local function check(s,source,bag,wait,report,choice)
    local places=bag and {source,bag} or {source}
    if s.account then
        for id=0,reagentBag() do
            local slots=C_Container.GetContainerNumSlots(id)
            if id~=bag.id and slots>0 then places[#places+1]={id=id,slots=slots} end
        end
    end
    local baseline,counts=snapshot(s,places,wait)
    if not baseline then return counts end
    local items=baseline[1]
    local destination=bag and bag.slot or empty(items,source.slots)
    if not destination then return "sem espaço vazio na aba" end
    local origin=choice and choice.slot
    if choice then
        if not matches(items[origin],choice.item) or baseline[2][destination] then return "diferença antes do movimento" end
        local _,family=C_Container.GetContainerNumFreeSlots(bag.id)
        if family~=bag.family then return "tipo da bolsa mudou" end
    else
        for slot=1,source.slots do if items[slot] then origin=slot; break end end
    end
    if not origin then report(source.kind,nil,"não havia caso"); return end
    local a,b={place=1,slot=origin},{place=bag and 2 or 1,slot=destination}
    local item=items[origin]
    s.restore={places=places,baseline=baseline,counts=counts,a=a,b=b,item=item,guid=guidAt(source,origin)}
    local reason=move(s,places,a,b,item,nil,nil,item,nil,wait)
    if reason then
        if s.account and s.attempted>0 and not guard(s) then verify(s,places,baseline,counts,wait,s.restore) end
        return reason
    end
    s.restore.outbound=true
    reason=verify(s,places,baseline,counts,wait,s.restore)
    if reason then return reason end
    reason=move(s,places,b,a,item,nil,nil,item,nil,wait)
    if reason then return reason end
    reason=verify(s,places,baseline,counts,wait)
    if reason then return reason end
    s.restore=nil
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
    a,b={place=1,slot=first},{place=1,slot=second}
    local original,target=items[first],items[second]
    local merged={item=target.item,bound=target.bound,count=original.count+target.count}
    s.restore={places=places,a=a,b=b,item=original,merge=true,target=merged}
    reason=move(s,places,a,b,original,target,nil,merged,nil,wait)
    if reason then return reason end
    s.restore.outbound=true
    items[first],items[second]=nil,merged
    reason=verify(s,places,baseline,counts,wait)
    if reason then return reason end
    reason=move(s,places,b,a,merged,nil,target,original,original.count,wait)
    if reason then return reason end
    items[first],items[second]=original,target
    reason=verify(s,places,baseline,counts,wait)
    if not reason then s.restore=nil; s.merges=1; report("juncao",true,"junções revertidas: 1") end
    return reason
end

function Proof.Active() return active~=nil end
function Proof.Stop(reason)
    local s=active
    if not s then return end
    active=nil
    if s.ownsCursor and busyCursor() then pcall(ClearCursor) end
    if s.guild then
        if s.sweeping then inventory().CancelGuildSweep(reason=="bank_closed" and "closed" or reason or "cancel") end
        inventory().HoldGuildDepositPhotos(false)
    end
    if s.events then
        s.events:SetScript("OnEvent",nil)
        if s.events.UnregisterAllEvents then s.events:UnregisterAllEvents() end
    end
    if reason and s.restore and s.attempted>0 then reportStop(s) end
    return s
end

local function guildWindowShown()
    local frame=G("GuildBankFrame")
    return frame and frame.IsShown and frame:IsShown()
end

function Proof.Kinds()
    return (inventory().GuildOpen() or guildWindowShown()) and {"guilda"} or {"banco","bando"}
end

local function busy()
    local inv,org=inventory(),organizer()
    local run=org.Current()
    return active or org.Preparing() or inv.GuildSweeping() or (run and (not run.finished or run.verifying))
end

local function start(guild,tab,account)
    local s={guild=guild,tab=tab,account=account,attempted=0,moves=0,merges=0,maxMs=0,signal=0,pulse=0,
        accountSignal=0,slotsChanged=0,countsChanged=0}
    active=s
    local events=CreateFrame("Frame")
    s.events=events
    for _,event in ipairs({"BAG_UPDATE","BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED","PLAYERBANKSLOTS_CHANGED",
        "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED","GUILDBANKBAGSLOTS_CHANGED",
        "BANKFRAME_CLOSED","GUILDBANKFRAME_CLOSED","ADDON_ACTION_FORBIDDEN","ADDON_ACTION_BLOCKED"}) do pcall(events.RegisterEvent,events,event) end
    events:SetScript("OnEvent",function(_,event,owner)
        if (event=="BANKFRAME_CLOSED" and not guild) or (event=="GUILDBANKFRAME_CLOSED" and guild) then s.stop="banco fechado"
        elseif event=="ADDON_ACTION_FORBIDDEN" or event=="ADDON_ACTION_BLOCKED" then
            if owner=="NerdWow" then s.stop="jogo bloqueou a ação" end
        else
            s.pulse=s.pulse+1
            if event=="PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" then s.accountSignal=s.accountSignal+1
            elseif guild and event=="GUILDBANKBAGSLOTS_CHANGED" or not guild and
                (event=="BAG_UPDATE_DELAYED" or not s.account and event=="PLAYERBANKSLOTS_CHANGED") then
                s.signal=s.signal+1
            end
        end
    end)
    return s
end

local function where(place,slot)
    if place.guild then return string.format("guilda, aba %d, espaço %d",place.tab,slot) end
    if place.tab then
        local bank=place.kind=="bando" and "Bando de Guerra" or "banco do personagem"
        return string.format("%s, aba %d, espaço %d",bank,place.tab,slot)
    end
    return string.format("%s %d, espaço %d",place.id<=reagentBag() and "bolsa" or "contêiner",place.id,slot)
end

local function locate(r)
    local original=r.places[r.a.place]
    if r.guid and C_Item.GetItemLocation then
        local ok,location=pcall(C_Item.GetItemLocation,r.guid)
        if ok and location and location.IsBagAndSlot and location:IsBagAndSlot() then
            local id,slot=location:GetBagAndSlot()
            if type(id)=="number" and type(slot)=="number" then
                for i,place in ipairs(r.places) do
                    if place.id==id then return {place=i,slot=slot},place end
                end
                return nil,{id=id},slot
            end
        end
    end
    local item,locked=read(original,r.a.slot)
    if not locked and matches(item,r.item) and (not r.guid or guidAt(original,r.a.slot)==r.guid) then return r.a,original end
    local destination=r.places[r.b.place]
    if r.outbound then
        local item,locked=read(destination,r.b.slot)
        if not locked and matches(item,r.merge and r.target or r.item) then return r.b,destination end
    end
    local found=r.observed
    if found then
        local place=r.places[found.place]
        local item,locked=read(place,found.slot)
        local before=r.baseline[found.place][found.slot]
        if item and not locked and item.item==r.item.item and item.count==(before and before.count or 0)+r.item.count then
            return found,place,nil,true
        end
    end
end

local function printLocal(message)
    if addon.Wow and addon.Wow.Print then addon.Wow.Print(message) end
end

local function safeReturn(s,r,b)
    if not b or r.merge or b.slot<1 or b.slot>r.places[b.place].slots or r.baseline[b.place][b.slot] then return false end
    local from,to=r.places[b.place],r.places[r.a.place]
    local item,locked=read(from,b.slot)
    local origin,originLocked=read(to,r.a.slot)
    if locked or originLocked or origin or not matches(item,r.item) then return false end
    if s.guild then return r.outbound and organizer().GuildOn() end
    if not r.guid or guidAt(from,b.slot)~=r.guid then return false end
    local location=itemLocation(from,b.slot)
    if s.account and C_Item.CanBeRefunded and C_Item.CanBeRefunded(location) then return false end
    return true
end

local function recover(data)
    if offer~=data then return end
    offer=nil
    if busy() or (addon.SelfTestAPI and addon.SelfTestAPI.Running()) then
        return printLocal("Devolução recusada. Há uma organização ou prova em andamento. Devolva o item à mão.")
    end
    local previous,r,b=data.session,data.restore,data.destination
    local s=start(previous.guild,previous.tab,previous.account)
    s.withdraw=previous.withdraw
    local thread=coroutine.create(function()
        local wait=coroutine.yield
        local why=guard(s)
        if why then return why end
        if not safeReturn(s,r,b) then return "a pilha ou o espaço de origem mudou" end
        why=verify(s,r.places,r.baseline,r.counts,wait,{a=r.a,b=b,item=r.item})
        if why then return why end
        if not safeReturn(s,r,b) then return "a pilha ou o espaço de origem mudou" end
        why=move(s,r.places,b,r.a,r.item,nil,nil,r.item,nil,wait)
        if why then return why end
        return verify(s,r.places,r.baseline,r.counts,wait)
    end)
    local function resume()
        local ok,value=coroutine.resume(thread)
        if ok and coroutine.status(thread)~="dead" then C_Timer.After(value,resume); return end
        local why=not ok and "erro interno" or value
        Proof.Stop(why)
        if why then
            printLocal("Devolução interrompida ("..why..").")
            reportStop(previous,true)
        else printLocal(r.item.link.." voltou ao espaço de origem. Espaços e contagens conferidos.") end
    end
    resume()
end

reportStop=function(s,manual)
    local r=s.restore
    local origin=r.places[r.a.place]
    local b,place,slot,estimated=locate(r)
    local at=place and where(place,b and b.slot or slot)
    local original=b and b.place==r.a.place and b.slot==r.a.slot
    local offerable=s.settled and not manual and not estimated and not original and not guard(s) and safeReturn(s,r,b)
    local canShow=offerable and G("StaticPopupDialogs") and G("StaticPopup_Show") and G("C_Timer")
    local message=string.format("%s. Origem: %s. %s: %s.",r.item.link,where(origin,r.a.slot),
        estimated and "Local provável" or "Local atual",at or "não confirmado")
    if original then return printLocal(message.." A pilha está na origem.") end
    if canShow then
        StaticPopupDialogs.NERDWOW_BANK_RETURN=StaticPopupDialogs.NERDWOW_BANK_RETURN or {
            text="Devolver %s ao espaço de origem?",button1="Devolver",button2="Fechar",
            OnAccept=function(_,data) recover(data) end,timeout=0,hideOnEscape=true,
        }
        local data={session=s,restore=r,destination=b}
        offer=data
        if StaticPopup_Show("NERDWOW_BANK_RETURN",r.item.link,nil,data) then
            return printLocal(message.." Use Devolver ou devolva a pilha à mão.")
        end
        offer=nil
    end
    printLocal(message..(r.merge and " Confira as pilhas e desfaça a junção à mão se necessário."
        or at and not estimated and " Devolva a pilha à mão."
        or " Confira o local e devolva a pilha à mão se necessário."))
end

function Proof.Run(wait,report,kind)
    local inv,org=inventory(),organizer()
    if busy() then return "organização ou devolução em andamento" end
    if offer then
        offer=nil
        if G("StaticPopup_Hide") then StaticPopup_Hide("NERDWOW_BANK_RETURN") end
    end
    local guild=kind=="guilda" or not kind and Proof.Kinds()[1]=="guilda"
    if guild and not inv.GuildOpen() and guildWindowShown() then inv.ResumeVisibleGuildVisit() end
    local s=start(guild,inv.CurrentGuildTab(),kind=="bando")
    local reason=guard(s)
    if reason then return reason end
    if guild then
        if not org.GuildOn() then return "modo Não mexer" end
        local before=select(6,GetGuildBankTabInfo(s.tab))
        if type(before)~="number" then return "retiradas indisponíveis" end
        local response
        s.sweeping=true
        local started=inv.GuildSweep(function(ok,why,n,total) response={ok=ok,n=n,total=total} end,
            {stop=function()
                if active~=s then return "cancel" end
                return s.stop or busyCursor() and "cursor ocupado"
            end})
        if not started then return "leitura da guilda indisponível" end
        repeat wait(.1) until response or s.stop
        if response then s.sweeping=false end
        if s.stop then return s.stop end
        if response.why=="tab_changed" then return "troca de aba da guilda" end
        if response.why=="closed" then return "banco fechado" end
        if response.why=="combat" then return "combate" end
        if response.why=="cursor ocupado" then return response.why end
        local shown,tab=inv.GuildWindowItems()
        report("leitura",response.ok and shown~=nil and shown>0 and tab==s.tab,
            string.format("abas lidas: %d de %d, itens visíveis: %d",response.n or 0,response.total or 0,shown or 0))
        if not response.ok or shown==nil or tab~=s.tab then return "leitura da guilda incompleta" end
        if shown==0 then report("guilda",nil,"não havia caso"); return end
        s.withdraw=before
        inv.HoldGuildDepositPhotos(true)
        reason=check(s,{guild=true,id=s.tab,tab=s.tab,slots=inv.GUILD_SLOTS,kind="guilda"},nil,wait,report)
        if reason then return reason end
        if before~=select(6,GetGuildBankTabInfo(s.tab)) then return "retiradas mudaram" end
        report("retiradas",true,"variação de retiradas: 0")
    else
        for _,bank in ipairs(kind and {kind} or {"banco","bando"}) do
            s.account=bank=="bando"
            reason=guard(s)
            if reason then return reason end
            local bags,why=availableBags(s,wait)
            if not bags then return why end
            local chosen
            chosen,why=choose(s,bank,bags,wait)
            if why then return why end
            if chosen then
                reason=check(s,chosen.place,chosen.bag,wait,report,chosen)
                if reason then return reason end
            else report(bank,nil,"não havia caso") end
        end
    end
    if s.maxMs>8 then return "quadro acima de 8 ms" end
end
