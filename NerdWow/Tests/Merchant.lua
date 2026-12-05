local t=...
local test,equal,core,client=t.test,t.equal,t.core,t.client
local A,TIME=t.A,t.TIME
local NPC={name="Brabo Trançamar",creatureID=1257,faction="Alliance",source="npc",guid="Creature-0-1-2-3-1257-000001"}
local PLACE={mapID=84,zone="Ventobravo",subZone="Os Canais"}
local function raw()
    return {npc=t.roundtrip(NPC),location=t.roundtrip(PLACE),money=1523780,
        items={
            {index=1,itemID=4540,name="Pão Rústico",icon=133964,price=25,stack=5,available=-1,usable=true,purchasable=true,maxStack=200,classID=0,quality=1},
            {index=2,itemID=2901,name="Picareta de Mineração",icon=134708,price=81,stack=1,available=3,usable=true,purchasable=true,maxStack=1,classID=7,quality=1},
            {index=3,itemID=12345,name="Elmo de Placas Ávido",icon=133071,price=2000000,stack=1,available=-1,usable=false,purchasable=true,maxStack=1,classID=4,quality=3},
            {index=4,itemID=6789,name="Selo do Mercador",icon=133784,price=0,stack=1,available=-1,usable=true,purchasable=true,maxStack=20,classID=15,
                extended=true,costs={{currencyID=2032,name="Selo Comercial",icon=4696085,amount=2,owned=3}}},
            {index=5,itemID=777,name="Lanterna Velha",icon=134514,price=100,stack=1,available=0,usable=true,purchasable=true,maxStack=1,classID=15},
            {index=6,name=nil,price=1},
        },
        buyback={{index=1,itemID=2589,name="Linho",icon=132889,price=48,quantity=4,usable=true}},
        canRepair=true,repairCost=31240,guildRepair=true,durability=.64}
end
local function model(n) return assert((n or core()).Merchant.Snapshot(raw())) end
-- Bolsas: mochila de 16, uma bolsa de 12 e a sacola de suprimentos de 8; lixo, equipamento, item novo e pilhas.
local function bagRaw(junkStacks)
    local backpack={}
    backpack[1]={itemID=4540,name="Pão Rústico",icon=133964,count=12,quality=1,sellPrice=1,classID=0}
    backpack[2]={itemID=12345,name="Elmo de Placas Ávido",icon=133071,count=1,quality=3,level=642,classID=4,sellPrice=4000,isNew=true}
    backpack[3]={itemID=3300,name="Pata de Coelho",icon=133707,count=3,quality=0,sellPrice=35,classID=15}
    backpack[5]={itemID=2589,name="Linho",icon=132889,count=20,quality=1,sellPrice=13,classID=7}
    backpack[6]={itemID=6948,name="Pedra de Regresso",icon=134414,count=1,quality=1,noValue=true,classID=15}
    for index=1,(junkStacks or 0) do backpack[6+index]={itemID=5000+index,name="Bugiganga Quebrada "..index,count=1,quality=0,sellPrice=7,classID=15} end
    local bag={}; bag[2]={itemID=3300,name="Pata de Coelho",icon=133707,count=2,quality=0,sellPrice=35,classID=15}
    return {owner="Gregson",money=1523780,junkEnabled=true,
        currencies={{name="Selo Comercial",icon=4696085,quantity=3}},
        bags={{id=0,size=math.max(16,6+(junkStacks or 0)),slots=backpack},{id=1,size=12,name="Bolsa de Selvatrama",slots=bag},
            {id=5,size=8,name="Sacola de Suprimentos",slots={[1]={itemID=2901,name="Minério",count=40,quality=1,sellPrice=5,classID=7}}}}}
end
local function textModule(n) if not n.Text then t.loadModule("Locales/ptBR.lua",n,{}) end; return n end

test("comércio normaliza leitura custo por lote limites e confirmação",function()
    local n=core(); local M=n.Merchant; local m=model(n)
    equal(#m.items,5); equal(m.kind,"merchant"); equal(m.moment,"MERCHANT"); equal(#m.buyback,1)
    equal(m.items[4].extended,true); equal(m.items[4].costs[1].currencyID,2032); equal(m.repair.durability,.64)
    local bread,pick,helm,seal,lantern=m.items[1],m.items[2],m.items[3],m.items[4],m.items[5]
    equal(M.Cost(bread,15).money,75); equal(M.Cost(bread).money,25)
    equal(M.Limit(bread,100),20); equal(M.Limit(bread,m.money),200); equal(M.Limit(pick,m.money),1)
    equal(M.Limit(seal,m.money),1); equal(M.Limit(lantern,m.money),0); equal(M.Limit(helm,m.money),0)
    equal(M.Affordable(helm,m.money),false); equal(M.Affordable(bread,4),false)
    equal(M.NeedsConfirmation(bread,5),false); equal(M.NeedsConfirmation(seal,1),true)
    helm.usable=true; equal(M.NeedsConfirmation(helm,1),true)
    equal(M.NeedsConfirmation(bread,M.HIGH_PRICE/5),true)
    equal(M.Clamp(bread,7,m.money),5); equal(M.Clamp(bread,999,m.money),200); equal(M.Clamp(lantern,1,m.money),0)
    equal(M.Find(m,2).name,"Picareta de Mineração"); equal(M.Find(m,1,true).name,"Linho"); equal(M.Find(m,99),nil)
    equal(M.Snapshot(nil),nil)
end)

test("tipos de comércio entram no esquema 1 sem deduplicação e com campos validados",function()
    local n=core(); local M=n.Merchant; local m=model(n)
    local purchase=M.Purchase(m.items[1],10,m.npc,m.location)
    purchase.extension="descartado"
    local snapshot=assert(n.Schema.ValidateInput("MERCHANT_PURCHASE",A,TIME,purchase))
    equal(snapshot.extension,nil); equal(snapshot.quantity,10); equal(snapshot.cost.money,50)
    equal(snapshot.item.itemID,4540); equal(snapshot.npc.creatureID,1257); equal(snapshot.location.zone,"Ventobravo")
    local currency=assert(n.Schema.ValidateInput("MERCHANT_PURCHASE",A,TIME,M.Purchase(m.items[4],1,m.npc,nil)))
    equal(currency.cost.money,nil); equal(currency.cost.currencies[1].currencyID,2032); equal(currency.cost.currencies[1].amount,2)
    assert(n.Schema.ValidateInput("MERCHANT_BUYBACK",A,TIME,M.Buyback(m.buyback[1],m.npc,m.location)))
    local repair=assert(n.Schema.ValidateInput("MERCHANT_REPAIR",A,TIME,M.Repair(31240,true,m.npc,m.location)))
    equal(repair.funds,"guild"); equal(repair.cost.money,31240)
    local function rejected(kind,payload,field)
        local value,code,path=n.Schema.ValidateInput(kind,A,TIME,payload)
        equal(value,nil); equal(code,"invalid_input"); equal(path,field)
    end
    rejected("MERCHANT_PURCHASE",{item={name="X",itemID=1,currencyID=2},quantity=1,cost={money=1}},"payload.item.itemID")
    rejected("MERCHANT_PURCHASE",{item={name="X",itemID=1},quantity=0,cost={money=1}},"payload.quantity")
    rejected("MERCHANT_PURCHASE",{item={name="X",itemID=1},quantity=1,cost={}},"payload.cost")
    rejected("MERCHANT_PURCHASE",{item={name="X",itemID=1},quantity=1,cost={currencies={{currencyID=1,amount=0}}}},"payload.cost.currencies[1].amount")
    rejected("MERCHANT_PURCHASE",{item={name="",itemID=1},quantity=1,cost={money=1}},"payload.item.name")
    rejected("MERCHANT_BUYBACK",{item={name="Linho"},quantity=1,cost={money=1}},"payload.item.itemID")
    rejected("MERCHANT_BUYBACK",{item={name="Linho",itemID=1},quantity=1,cost={money=0}},"payload.cost.money")
    rejected("MERCHANT_REPAIR",{cost={money=10},funds="banco"},"payload.funds")
    rejected("MERCHANT_REPAIR",{cost={money=0},funds="player"},"payload.cost.money")
    rejected("MERCHANT_PURCHASE",{item={name="X",itemID=1},quantity=1,cost={money=1},npc={source="mesa"}},"payload.npc.source")
    local journal,root=n.Journal.Open(nil)
    assert(journal.Append("MERCHANT_PURCHASE",A,TIME,purchase)); assert(journal.Append("MERCHANT_PURCHASE",A,TIME,purchase))
    equal(#root.events,2); assert(n.Schema.ValidateRoot(t.roundtrip(root)))
    root.events[2].payload.cost={}; equal(n.Schema.ValidateRoot(root),nil)
end)

test("livro de transações confirma só com evidência e descarta sem evidência no prazo",function()
    local n=core(); local s=n.MerchantSession.New()
    local function tx(money,id,delta,extra)
        local value={kind="MERCHANT_PURCHASE",payload={},money=money,watches=id and {{kind="item",id=id,delta=delta}} or nil}
        for key,field in pairs(extra or {}) do value[key]=field end
        return value
    end
    local wallet={money=1000,counts={["item:4540"]=3}}
    assert(s.Expect(tx(50,4540,5),wallet,0)); assert(s.Expect(tx(50,4540,5),wallet,0))
    equal(#s.Watched(),1)
    local confirmed=s.Observe({money=1000,counts={["item:4540"]=3}},1); equal(#confirmed,0)
    confirmed=s.Observe({money=950,counts={["item:4540"]=3}},1); equal(#confirmed,1); equal(s.Pending(),1)
    confirmed=s.Observe({money=950,counts={["item:4540"]=13}},2); equal(#confirmed,1); equal(s.Pending(),0)
    -- Venda simultânea mascara o dinheiro: o aumento do item ainda confirma.
    assert(s.Expect(tx(25,4540,5),{money=950,counts={["item:4540"]=13}},3))
    confirmed=s.Observe({money=990,counts={["item:4540"]=18}},4); equal(#confirmed,1)
    -- Moeda de custo cai; reparo pela guilda zera o custo; sem evidência, vence em 10 s.
    assert(s.Expect({kind="MERCHANT_PURCHASE",payload={},watches={{kind="currency",id=2032,delta=-2}}},{counts={["currency:2032"]=3}},5))
    equal(#s.Observe({counts={["currency:2032"]=1}},6),1)
    assert(s.Expect(tx(nil,nil,nil,{repairZero=true}),{money=990,repairCost=31240},7))
    equal(#s.Observe({money=990,repairCost=31240},8),0); equal(#s.Observe({money=990,repairCost=0},9),1)
    assert(s.Expect(tx(80,2901,1),{money=990,counts={["item:2901"]=0}},10))
    local _,expired=s.Observe({money=990,counts={["item:2901"]=0}},19); equal(#expired,0)
    confirmed,expired=s.Observe({money=990,counts={["item:2901"]=0}},20.5); equal(#confirmed,0); equal(#expired,1); equal(s.Pending(),0)
    local limit=n.MerchantSession.PENDING_LIMIT; equal(limit,128)
    for index=1,limit+1 do assert(s.Expect(tx(index),{money=5000},30)) end
    equal(s.Pending(),limit); equal(s.Expect(tx(1),{},nil),false)
    s=n.MerchantSession.New()
    -- Venda: exige a queda do item e a entrada do valor; o uso de um item (sem dinheiro) não confirma.
    local function sale(id,quantity,income,seconds)
        return {kind="MERCHANT_SALE",payload={},income=income,seconds=seconds,watches={{kind="item",id=id,delta=-quantity}}}
    end
    assert(s.Expect(sale(2589,4,52),{money=1000,counts={["item:2589"]=4}},0))
    equal(#s.Observe({money=1000,counts={["item:2589"]=0}},1),0,"item sumiu sem dinheiro: não é venda")
    equal(#s.Observe({money=1052,counts={["item:2589"]=4}},1),0,"dinheiro sem a queda do item")
    equal(#s.Observe({money=1052,counts={["item:2589"]=0}},2),1)
    -- Compra pendente depois de uma venda ainda é confirmada pelo dinheiro.
    assert(s.Expect(sale(3300,3,105,30),{money=1052,counts={["item:3300"]=3}},3))
    assert(s.Expect(tx(50),{money=1052},3))
    local done=s.Observe({money=1107,counts={["item:3300"]=0}},4); equal(#done,1); equal(done[1].kind,"MERCHANT_SALE")
    equal(#s.Observe({money=1107},5),1,"a compra usa a base corrigida pela venda"); equal(s.Pending(),0)
    -- Lixo vence em 30 s; venda comum em 10 s.
    assert(s.Expect(sale(3300,1,10,30),{money=0,counts={["item:3300"]=1}},40))
    local _,late=s.Observe({money=0,counts={["item:3300"]=1}},55); equal(#late,0)
    _,late=s.Observe({money=0,counts={["item:3300"]=1}},71); equal(#late,1)
    s.Open({kind="merchant"}); equal(s.GetCurrent().kind,"merchant"); s.Close(); equal(s.GetCurrent(),nil)
    s.Update({kind="merchant"}); equal(s.GetCurrent(),nil)
end)

test("projeção do comércio filtra por busca sem acento categoria e uso",function()
    local n=textModule(core()); local P=n.MerchantPresentation; local m=model(n)
    equal(P.Fold("Ávido PÃO Çá"),"avido pao ca"); equal(P.Fold("|cffff0000Pão|r"),"pao")
    local state=P.NewState()
    equal(#P.Rows(m,state),5)
    state.search="  PAO "; local rows=P.Rows(m,state); equal(#rows,1); equal(rows[1].name,"Pão Rústico")
    state.search="avido"; equal(P.Rows(m,state)[1].unusable,true)
    state.search=""; state.category="trade"; rows=P.Rows(m,state); equal(#rows,1); equal(rows[1].index,2)
    state.category="all"; state.usable=true; equal(#P.Rows(m,state),4)
    local counts=P.Counts(m,state); equal(counts.all,4); equal(counts.equipment,0); equal(counts.misc,2); equal(counts.buyback,1)
    state.tab="buyback"; state.category="consumable"; rows=P.Rows(m,state); equal(#rows,1); equal(rows[1].buyback,true); equal(rows[1].count,4)
    local bread=P.Row(m.items[1],m); equal(bread.multiple,true); equal(bread.notes[1],"Lote de 5")
    local lantern=P.Row(m.items[5],m); equal(lantern.soldOut,true); equal(lantern.notes[1],n.Text.merchantSoldOut)
    local helm=P.Row(m.items[3],m); equal(helm.affordable,false); equal(helm.notes[1],n.Text.merchantUnusable)
    equal(P.Row(m.items[2],m).notes[1],"Restam 3")
    local quantity=P.Quantity(m.items[1],m.money,12); equal(quantity.quantity,10); equal(quantity.cost.money,50); equal(quantity.limit,200)
    equal(P.Quantity(m.items[5],m.money,1).valid,false)
    equal(P.Category({classID=2}),"equipment"); equal(P.Category({classID=9}),"trade"); equal(P.Category({}),"misc")
    equal(P.Recorded("MERCHANT_PURCHASE",{item={name="Pão Rústico"},quantity=5}),"Compra registrada no diário: Pão Rústico ×5.")
    equal(P.Recorded("MERCHANT_REPAIR",{}),"Reparo registrado no diário."); equal(P.Recorded("OUTRO",{}),nil)
    equal(P.Coins(1523780),152); equal(select(2,P.Coins(1523780)),37); equal(P.Durability(.645),65)
    equal(P.Hint(false,false),n.Text.merchantHint); equal(P.Hint(true,false),n.Text.merchantHintQuantity)
    equal(P.Hint(false,true),n.Text.cinemaHintCombat)
    local view=assert(P.Build(m)); equal(view.kind,"merchant"); equal(view.text,n.Text.merchantGreeting); equal(#view.entries,0)
    equal(P.Build({kind="gossip"}),nil)
end)

-- Cliente completo: captura, ganchos, evidência e diário -------------------------------------
local function merchantClient()
    local c=client(); local env=c.env
    local m={money=1523780,counts={[4540]=3,[2589]=0,[6789]=0},currency={[2032]=3},repair=31240,guild=true,now=100,calls={}}
    local source=raw(); m.items=source.items; m.items[6]=nil; m.buyback=source.buyback
    c.merchant=m
    env.GetTime=function() return m.now end
    env.GetMoney=function() return m.money end
    env.GetMerchantNumItems=function() return #m.items end
    env.C_MerchantFrame={GetItemInfo=function(index)
            local item=m.items[index]
            return item and {name=item.name,texture=item.icon,price=item.price,stackCount=item.stack,numAvailable=item.available,
                isPurchasable=true,isUsable=item.usable,hasExtendedCost=item.extended==true,currencyID=nil}
        end,
        GetBuybackItemID=function(index) return m.buyback[index] and m.buyback[index].itemID end,
        IsMerchantItemRefundable=function() return false end}
    env.GetMerchantItemLink=function(index) return "|cffffffff|Hitem:"..m.items[index].itemID.."::|h["..m.items[index].name.."]|h|r" end
    env.GetMerchantItemID=function(index) return m.items[index].itemID end
    env.GetMerchantItemMaxStack=function(index) return m.items[index].maxStack end
    env.GetMerchantItemCostItem=function(index,slot)
        local cost=m.items[index].costs and m.items[index].costs[slot]
        if cost then return cost.icon,cost.amount,"|Hcurrency:"..cost.currencyID.."|h["..cost.name.."]|h",cost.name end
    end
    env.C_CurrencyInfo={GetCurrencyIDFromLink=function(link) return tonumber(link:match("currency:(%d+)")) end,
        GetCurrencyInfo=function(id) return {quantity=m.currency[id] or 0} end}
    local function id(value) return tonumber(type(value)=="string" and value:match("item:(%d+)") or value) end
    local classes={[4540]=0,[2901]=7,[12345]=4,[6789]=15,[777]=15,[2589]=7}
    env.C_Item={GetItemInfoInstant=function(value) local key=id(value); return key,"","","",134400,classes[key] or 15 end,
        GetItemQualityByID=function() return 1 end,GetItemCount=function(value) return m.counts[id(value)] or 0 end}
    env.BuyMerchantItem=function(index,quantity) m.calls[#m.calls+1]={"buy",index,quantity} end
    env.BuybackItem=function(index) m.calls[#m.calls+1]={"buyback",index} end
    env.RepairAllItems=function(guild) m.calls[#m.calls+1]={"repair",guild} end
    env.CloseMerchant=function() m.calls[#m.calls+1]={"close"} end
    env.GetNumBuybackItems=function() return #m.buyback end
    env.GetBuybackItemInfo=function(index) local item=m.buyback[index]; return item.name,item.icon,item.price,item.quantity,1,true,false end
    env.CanMerchantRepair=function() return true end
    env.GetRepairAllCost=function() return m.repair,m.repair>0 end
    env.CanGuildBankRepair=function() return m.guild end
    env.GetInventoryItemDurability=function(slot) if slot==1 then return 64,100 end end
    c.start()
    return c,m,env
end
local function events(c,kind)
    local result={}
    for _,event in ipairs(c.saved().events) do if event.type==kind then result[#result+1]=event end end
    return result
end

-- Vendas pelas bolsas (C_Container.UseContainerItem) e "Vender lixo" (C_MerchantFrame.SellAllJunkItems).
local function bagClient()
    local c,m,env=merchantClient()
    local link=function(itemID,name) return "|cff9d9d9d|Hitem:"..itemID.."::|h["..name.."]|h|r" end
    m.bags={[0]={[3]={itemID=3300,name="Pata de Coelho",count=3,quality=0,price=35},
        [5]={itemID=2589,name="Linho",count=20,quality=1,price=13},
        [6]={itemID=6948,name="Pedra de Regresso",count=1,quality=1,price=0,noValue=true}},
        [1]={[2]={itemID=3300,name="Pata de Coelho",count=2,quality=0,price=35}}}
    m.counts[3300]=5; m.counts[2589]=20; m.counts[6948]=1
    local prices={}
    for _,slots in pairs(m.bags) do for _,item in pairs(slots) do prices[item.itemID]=item.price end end
    env.C_Container={GetContainerNumSlots=function(bag) return bag==0 and 16 or bag==1 and 12 or 0 end,
        GetContainerNumFreeSlots=function() return 0 end,GetBagName=function() return nil end,
        GetContainerItemInfo=function(bag,slot)
            local item=m.bags[bag] and m.bags[bag][slot]
            return item and {itemID=item.itemID,itemName=item.name,iconFileID=1,stackCount=item.count,quality=item.quality,
                hyperlink=link(item.itemID,item.name),hasNoValue=item.noValue==true,isLocked=false}
        end,
        UseContainerItem=function(bag,slot) m.calls[#m.calls+1]={"use",bag,slot} end}
    env.C_Item.GetItemInfo=function(value)
        local key=tonumber(tostring(value):match("item:(%d+)")); return "n","l",0,1,1,"t","s",1,"",1,prices[key]
    end
    env.C_MerchantFrame.SellAllJunkItems=function() m.calls[#m.calls+1]={"junk"} end
    env.C_MerchantFrame.GetNumJunkItems=function() return 2 end
    env.C_MerchantFrame.IsSellAllJunkEnabled=function() return true end
    c.npc={name=NPC.name,guid=NPC.guid,faction="Alliance"}
    c.fire("MERCHANT_SHOW"); c.flush()
    return c,m,env
end

test("compra recompra e reparo confirmados pelo jogo entram no diário e sobrevivem ao reload",function()
    local c,m,env=merchantClient()
    c.npc={name=NPC.name,guid=NPC.guid,faction="Alliance"}
    c.fire("MERCHANT_SHOW"); c.flush(); c.fire("MERCHANT_SHOW"); c.flush()
    equal(c.hooks.BuyMerchantItem,1); equal(c.hooks.BuybackItem,1); equal(c.hooks.RepairAllItems,1)
    local before=#c.saved().events
    env.BuyMerchantItem(1)
    equal(#events(c,"MERCHANT_PURCHASE"),0)
    m.money=m.money-25; m.counts[4540]=8; c.fire("PLAYER_MONEY"); c.fire("BAG_UPDATE_DELAYED"); c.flush()
    local bought=events(c,"MERCHANT_PURCHASE"); equal(#bought,1)
    local payload=bought[1].payload
    equal(payload.item.itemID,4540); equal(payload.item.name,"Pão Rústico"); equal(payload.quantity,5); equal(payload.cost.money,25)
    equal(payload.npc.name,NPC.name); equal(payload.npc.creatureID,1257); equal(payload.location.zone,"Ventobravo")
    equal(#c.saved().events,before+1,"eventos do comerciante não geram mudança de local")
    -- Quantidade e moeda especial
    env.BuyMerchantItem(1,20); m.money=m.money-100; c.fire("PLAYER_MONEY"); c.flush()
    equal(events(c,"MERCHANT_PURCHASE")[2].payload.quantity,20); equal(events(c,"MERCHANT_PURCHASE")[2].payload.cost.money,100)
    env.BuyMerchantItem(4); m.currency[2032]=1; c.fire("CURRENCY_DISPLAY_UPDATE"); c.flush()
    local token=events(c,"MERCHANT_PURCHASE")[3].payload
    equal(token.cost.money,nil); equal(token.cost.currencies[1].currencyID,2032); equal(token.cost.currencies[1].amount,2)
    -- Recompra do que foi vendido pelas bolsas e reparo pelos fundos da guilda
    env.BuybackItem(1); m.money=m.money-48; m.counts[2589]=4; c.fire("PLAYER_MONEY"); c.flush()
    local back=events(c,"MERCHANT_BUYBACK"); equal(#back,1); equal(back[1].payload.item.itemID,2589); equal(back[1].payload.quantity,4)
    env.RepairAllItems(true); m.repair=0; c.fire("UPDATE_INVENTORY_DURABILITY"); c.flush()
    local repaired=events(c,"MERCHANT_REPAIR"); equal(#repaired,1); equal(repaired[1].payload.funds,"guild"); equal(repaired[1].payload.cost.money,31240)
    -- Sem evidência em 10 s: nada é gravado, apenas diagnóstico.
    env.BuyMerchantItem(2); c.flush(); m.now=m.now+11; c.flush()
    equal(#events(c,"MERCHANT_PURCHASE"),3)
    assert(t.serialize(c.diagnostics()):find("merchant_unconfirmed",1,true))
    c.fire("MERCHANT_CLOSED"); c.flush()
    local n=core(); local reopened=assert(n.Journal.Open(t.roundtrip(c.saved())))
    equal(reopened.GetStatus().lastType,"MERCHANT_REPAIR")
    c.command(); assert(c.messages[#c.messages-1]:find("reparo no vendedor",1,true))
end)

test("compra sem comerciante aberto ou com API ausente não gera erro nem registro",function()
    local c,_,env=merchantClient()
    env.BuyMerchantItem(1); c.flush(); equal(#events(c,"MERCHANT_PURCHASE"),0)
    env.C_MerchantFrame=nil
    c.fire("MERCHANT_SHOW"); c.flush(); equal(c.namespace.MerchantDialogs.GetCurrent(),nil)
    assert(t.serialize(c.diagnostics()):find("api_unavailable",1,true))
end)

test("venda pelas bolsas e Vender lixo confirmados pelo jogo entram no diário com o método",function()
    local c,m,env=bagClient()
    -- Botão direito com o vendedor aberto: o item sai da bolsa e o dinheiro entra.
    env.C_Container.UseContainerItem(0,5); equal(m.calls[#m.calls][1],"use")
    equal(#events(c,"MERCHANT_SALE"),0,"nada antes da evidência")
    m.bags[0][5]=nil; m.counts[2589]=0; m.money=m.money+260; c.fire("PLAYER_MONEY"); c.fire("BAG_UPDATE_DELAYED"); c.flush()
    local sold=events(c,"MERCHANT_SALE"); equal(#sold,1)
    local payload=sold[1].payload
    equal(payload.item.itemID,2589); equal(payload.item.name,"Linho"); equal(payload.quantity,20); equal(payload.value.money,260)
    equal(payload.method,"item"); equal(payload.npc.creatureID,1257); equal(payload.location.zone,"Ventobravo")
    -- Item sem valor de venda: nenhuma transação esperada.
    env.C_Container.UseContainerItem(0,6); m.now=m.now+11; c.flush()
    equal(#events(c,"MERCHANT_SALE"),1); equal(t.serialize(c.diagnostics()):find("MERCHANT_SALE",1,true),nil)
    -- Uso sem dinheiro (item usado, não vendido): expira sem registro.
    env.C_Container.UseContainerItem(0,3); m.now=m.now+11; c.flush()
    equal(#events(c,"MERCHANT_SALE"),1,"sem venda, sem registro")
    -- Vender lixo: uma venda por item, somando as pilhas das bolsas.
    env.C_MerchantFrame.SellAllJunkItems(); equal(m.calls[#m.calls][1],"junk")
    m.bags[0][3]=nil; m.bags[1][2]=nil; m.counts[3300]=0; m.money=m.money+175
    c.fire("PLAYER_MONEY"); c.fire("BAG_UPDATE_DELAYED"); c.flush()
    sold=events(c,"MERCHANT_SALE"); equal(#sold,2)
    equal(sold[2].payload.method,"junk"); equal(sold[2].payload.quantity,5); equal(sold[2].payload.value.money,175)
    -- Fora do vendedor o botão direito usa o item: nenhuma venda esperada.
    c.fire("MERCHANT_CLOSED"); c.flush()
    m.bags[0][5]={itemID=2589,name="Linho",count=4,quality=1,price=13}; m.counts[2589]=4
    env.C_Container.UseContainerItem(0,5); m.bags[0][5]=nil; m.counts[2589]=0; m.money=m.money+52
    c.fire("PLAYER_MONEY"); c.fire("BAG_UPDATE_DELAYED"); c.flush()
    equal(#events(c,"MERCHANT_SALE"),2)
    assert(t.roundtrip(c.saved())); assert(core().Schema.ValidateRoot(t.roundtrip(c.saved())))
end)

-- Janela no renderer: pergaminho, filtros, quantidade, Esc e escala -------------------------------
local function shop(percent,junkStacks,theme)
    local n=core(); local p=t.surfaces.platform(n); local r=t.surfaces.renderer(n)
    t.loadModule("Integration/BagView.lua",n,r.env)
    t.loadModule("Integration/MerchantView.lua",n,r.env)
    p.env.MerchantFrame=p.root
    local s={n=n,p=p,r=r,calls={},reports=0,shift=false,model=n.Merchant.Snapshot(raw()),alpha=p.root.alpha,
        bag=n.Bag.Snapshot(bagRaw(junkStacks)),created={},combat=false}
    -- Adaptador de bolsa simulado: o botão imita as regiões do ContainerFrameItemButtonTemplate.
    n.BagAPI={CreateItemButton=function(holder)
            if s.combat then return nil end
            local b=r.env.CreateFrame("ItemButton",nil,holder)
            b.icon=b:CreateTexture(nil,"BORDER"); b.Count=b:CreateFontString(nil,"OVERLAY","GameFontNormal")
            b.IconBorder=b:CreateTexture(nil,"OVERLAY"); b.JunkIcon=b:CreateTexture(nil,"OVERLAY")
            b.NewItemTexture=b:CreateTexture(nil,"OVERLAY"); b.searchOverlay=b:CreateTexture(nil,"OVERLAY")
            b.newitemglowAnim={playing=false,Play=function(self) self.playing=true end,Stop=function(self) self.playing=false end,
                IsPlaying=function(self) return self.playing end}
            s.created[#s.created+1]=b; return b
        end,
        InCombat=function() return s.combat end,Sort=function() s.calls[#s.calls+1]={"sort"} end,
        SellJunk=function() s.calls[#s.calls+1]={"junk"} end,
        ShowBagTooltip=function(_,caption) s.bagTip=caption end,HideTooltip=function() s.bagTip=nil end}
    -- Bolsas da Blizzard com a bolsa desligada: retângulo simulado (s.nativeBounds) e aviso de abrir/fechar.
    n.NativeBags={Bounds=function() return s.nativeBounds end,Watch=function(callback) s.bagsChanged=callback end}
    p.env.CloseMerchant=function() s.calls[#s.calls+1]={"close"} end
    n.MerchantAPI={Buy=function(index,quantity) s.calls[#s.calls+1]={"buy",index,quantity} end,
        Buyback=function(index) s.calls[#s.calls+1]={"buyback",index} end,
        Repair=function(guild) s.calls[#s.calls+1]={"repair",guild} end,
        ShowTooltip=function(owner,index,buyback) s.tip={owner=owner,index=index,buyback=buyback} end,
        HideTooltip=function(owner) if s.tip and s.tip.owner==owner then s.tip=nil end end,
        ShiftDown=function() return s.shift end}
    s.c=n.ConversationController.New({GetModel=function() return s.model end,IsEnabled=function() return true end,
        GetPreferences=function() return {textSize=percent or 100,themeAuto=not theme,theme=theme} end,
        Prepare=function(value)
            local view=n.MerchantPresentation.Build(value)
            if view then
                view.nativeBags = s.nativeBags
                view.bag = not s.nativeBags and s.bag or nil
                view.bagPreferences = s.preferences
            end
            return view
        end,
        View=n.ConversationView,Platform=p.api,Try=n.DiagnosticAPI.Try,
        Diagnose=function(fault,context) s.fault=fault; s.stage=context.stage end,
        Report=function() s.reports=s.reports+1 end})
    function s.region(predicate)
        for _,region in ipairs(r.regions) do
            local visible=region.shown
            local ancestor=region.parent
            while visible and ancestor do visible=ancestor.shown; ancestor=ancestor.parent end
            if visible and region.text and predicate(region.text) then return region end
        end
    end
    function s.button(prefix)
        local region=s.region(function(text) return text:sub(1,#prefix)==prefix end)
        return region and region.parent
    end
    function s.rows()
        local result={}
        for _,frame in ipairs(r.frames) do
            if frame.kind=="Button" and frame.shown and frame.name and frame.parent and frame.parent.parent
                and frame.parent.parent.kind=="ScrollFrame" then result[#result+1]=frame end
        end
        return result
    end
    function s.open() s.c.Handle("MERCHANT_SHOW"); r.drain() end
    function s.visible(frame)
        while frame do if not frame.shown then return false end; frame=frame.parent end
        return true
    end
    -- Loja (coluna da esquerda), bolsa (direita) e o pergaminho que as contém.
    function s.columns()
        local shopColumn=assert(s.region(function(text) return text:find(s.n.Text.merchantKicker,1,true)==1 end)).parent
        local bagColumn=assert(s.region(function(text) return text==s.n.Text.bagTitle end)).parent
        return shopColumn,bagColumn,shopColumn.parent
    end
    function s.slots()
        local result={}
        for _,b in ipairs(s.created) do if s.visible(b) then result[#result+1]=b end end
        return result
    end
    function s.edit(column)
        for _,frame in ipairs(s.r.frames) do if frame.kind=="EditBox" and frame.parent==column then return frame end end
    end
    return s
end

test("bolsa desligada: o pergaminho termina antes das bolsas da Blizzard e se refaz quando elas abrem ou fecham",function()
    local s=shop(); s.nativeBags=true; s.open(); equal(s.reports,0)
    -- Sem a coluna da bolsa: o pergaminho é o pai da coluna da loja.
    local dock=assert(s.region(function(text) return text:find(s.n.Text.merchantKicker,1,true)==1 end)).parent.parent
    local function edges() local p=dock.points[1]; return p[4],p[4]+dock.width end
    local left,right=edges()
    assert(s.bagsChanged,"comércio acompanha abrir e fechar das bolsas da Blizzard")
    -- Bolsas abertas a partir de x 760: o pergaminho anda para a esquerda e termina antes delas.
    s.nativeBounds={left=760,bottom=85,width=510,height=300}; s.bagsChanged(); s.r.drain()
    local movedLeft,movedRight=edges()
    assert(movedLeft<left and movedRight<=760,string.format("pergaminho %.1f–%.1f sobre as bolsas em 760",movedLeft,movedRight))
    equal(s.reports,0)
    -- Bolsas fechadas: o pergaminho volta à posição da coluna da loja.
    s.nativeBounds=nil; s.bagsChanged(); s.r.drain()
    local backLeft,backRight=edges(); equal(backLeft,left); equal(backRight,right)
end)

test("janela de comércio fica na camada das conversas e compra por clique Shift Enter e Esc",function()
    local s=shop(); s.open(); equal(s.reports,0)
    local _,_,dock=s.columns()
    equal(dock.parent.strata,"DIALOG","raiz do comércio na camada DIALOG, acima das bolsas da Blizzard"); equal(s.p.root.alpha,0)
    assert(s.region(function(text) return text=="Brabo Trançamar" end))
    local bread=assert(s.button("Pão Rústico")); bread.scripts.OnClick(bread)
    equal(s.calls[1][1],"buy"); equal(s.calls[1][2],1); equal(s.calls[1][3],nil)
    bread.scripts.OnEnter(bread); equal(s.tip.index,1); equal(s.tip.buyback,false); bread.scripts.OnLeave(bread); equal(s.tip,nil)
    s.shift=true; bread.scripts.OnClick(bread); equal(#s.calls,1)
    assert(s.region(function(text) return text==s.n.Text.merchantQuantityTitle end))
    local plus=assert(s.button("+")); plus.scripts.OnClick(plus); plus.scripts.OnClick(plus)
    assert(s.region(function(text) return text=="15" end))
    assert(s.region(function(text) return text:find("lote de 5 · máx. 200",1,true) end))
    equal(s.c.Key("ENTER"),true); equal(s.calls[2][3],15)
    equal(s.region(function(text) return text==s.n.Text.merchantQuantityTitle end),nil)
    -- Moeda especial: confirmação dentro da janela; Esc fecha o painel antes da janela.
    s.shift=false; local seal=assert(s.button("Selo do Mercador")); seal.scripts.OnClick(seal); equal(#s.calls,2)
    assert(s.region(function(text) return text==s.n.Text.merchantConfirmTitle end))
    equal(s.c.Key("ESCAPE"),true); equal(#s.calls,2)
    equal(s.region(function(text) return text==s.n.Text.merchantConfirmTitle end),nil)
    seal.scripts.OnClick(seal); local confirm=assert(s.region(function(text) return text==s.n.Text.merchantConfirm end)).parent; confirm.scripts.OnClick(confirm)
    equal(s.calls[3][2],4); equal(s.calls[3][3],nil)
    -- Sem dinheiro ou esgotado: nenhuma chamada.
    local helm=assert(s.button("Elmo de Placas")); helm.scripts.OnClick(helm)
    local lantern=assert(s.button("Lanterna Velha")); lantern.scripts.OnClick(lantern); equal(#s.calls,3)
    equal(s.c.Key("1"),false); equal(s.c.Key("SPACE"),false)
    equal(s.c.Key("ESCAPE"),true); equal(s.calls[4][1],"close"); equal(s.p.root.alpha,s.alpha)
end)

test("busca filtros recompra reparo e aviso do diário na janela de comércio",function()
    local s=shop(); s.open()
    local edit=assert(s.edit((s.columns())))
    edit:SetText("PAO"); edit.scripts.OnTextChanged(edit,true)
    assert(s.button("Pão Rústico")); equal(s.button("Picareta"),nil)
    edit:SetText(""); edit.scripts.OnTextChanged(edit,true)
    local trade=assert(s.button("Comércio")); trade.scripts.OnClick(trade)
    assert(s.button("Picareta")); equal(s.button("Pão Rústico"),nil)
    local all=assert(s.button("Tudo")); all.scripts.OnClick(all)
    local usable=assert(s.button(s.n.Text.merchantUsable)); usable.scripts.OnClick(usable)
    equal(s.button("Elmo de Placas"),nil); assert(s.button("Pão Rústico"))
    local tab=assert(s.button("Recompra")); tab.scripts.OnClick(tab)
    local linen=assert(s.button("Linho")); linen.scripts.OnClick(linen); equal(s.calls[1][1],"buyback"); equal(s.calls[1][2],1)
    assert(s.region(function(text) return text==s.n.Text.merchantNoteBuyback end))
    local repair=assert(s.button(s.n.Text.merchantRepairAll)); repair.scripts.OnClick(repair); equal(s.calls[2][2],false)
    local guild=assert(s.button(s.n.Text.merchantRepairGuild)); guild.scripts.OnClick(guild); equal(s.calls[3][2],true)
    assert(s.region(function(text) return text=="Durabilidade 64%" end))
    s.c.Recorded("MERCHANT_PURCHASE",{item={name="Pão Rústico"},quantity=5})
    assert(s.region(function(text) return text=="Compra registrada no diário: Pão Rústico ×5." end))
    s.model=t.roundtrip(s.model); s.model.money=10; s.c.Handle("NERDWOW_MERCHANT_REFRESH"); s.r.drain()
    equal(s.reports,0); assert(s.button("Linho"),"aba e filtros preservados na atualização no lugar")
    s.model=nil; s.c.Handle("MERCHANT_CLOSED"); equal(s.p.root.alpha,0)
    -- O encerramento de 0,1 s roda antes do prazo de preparação de 2 s.
    local deadlines=s.p.deadlines; s.p.deadlines={}; for index=#deadlines,1,-1 do deadlines[index]() end
    equal(s.p.root.alpha,s.alpha)
    assert(s.reports==0,tostring(s.stage).." "..tostring(type(s.fault)=="table" and s.fault.message or s.fault))
end)

test("janela de comércio respeita a escala de 80 a 140 sem cortar a última linha nem cobrir o rodapé",function()
    for _,percent in ipairs({80,100,120,140}) do
        for _,size in ipairs({{1280,720},{1920,1080},{3440,1440}}) do
            local s=shop(percent); s.r.parent:SetSize(size[1],size[2])
            local many=raw(); many.items[6]=nil
            for index=6,40 do many.items[index]={index=index,itemID=9000+index,name="Mercadoria de Ventobravo número "..index,
                icon=134400,price=index*37,stack=1,available=-1,usable=true,purchasable=true,maxStack=1,classID=15} end
            s.model=s.n.Merchant.Snapshot(many); s.open(); equal(s.reports,0)
            local scroll,band,footer
            local shopColumn=s.columns()
            for _,frame in ipairs(s.r.frames) do
                if frame.kind=="ScrollFrame" and frame.clips and frame.shown and frame.child and frame.height and frame.parent==shopColumn then scroll=frame end
            end
            assert(scroll,"lista do comércio")
            local paper=scroll.parent
            for _,frame in ipairs(s.r.frames) do
                if frame.parent==paper and frame.kind=="Frame" and frame.level and frame.shown and frame.points and frame.points[1] then
                    if frame.points[1][5]==0 and frame.points[1][1]=="BOTTOMLEFT" then footer=frame elseif frame.points[1][1]=="BOTTOMLEFT" then band=frame end
                end
            end
            assert(band and footer); equal(band.points[1][5],footer.height)
            local listTop=-scroll.points[1][5]
            assert(listTop+scroll.height<=paper.height-footer.height-band.height+.001,"lista invade a dica ou o rodapé "..percent.."% "..size[1])
            assert(scroll:GetVerticalScrollRange()>0)
            scroll.scripts.OnMouseWheel(scroll,-99999)
            local bottom=0
            for _,b in ipairs(s.rows()) do bottom=math.max(bottom,-b.points[1][5]+b.height) end
            assert(bottom>0 and bottom<=scroll.scroll+scroll.height+.001,"última linha cortada")
            for _,b in ipairs(s.rows()) do
                assert(b.name.height>=b.name:GetStringHeight()-.001,"nome truncado")
                assert(b.price.points[1][4]==0)
            end
            s.c.Close()
        end
    end
end)

test("comércio desligado ou em combate devolve o vendedor da Blizzard sem erro",function()
    local s=shop(); s.c=s.n.ConversationController.New({GetModel=function() return s.model end,IsEnabled=function() return true end,
        Prepare=function() return nil,"merchant_native_quiet" end,View=s.n.ConversationView,Platform=s.p.api,
        Try=s.n.DiagnosticAPI.Try,Diagnose=function() s.diagnosed=true end,Report=function() s.reports=s.reports+1 end})
    s.open(); equal(s.reports,0); equal(s.diagnosed,nil); equal(s.p.root.alpha,s.alpha)
    local combat=shop(); combat.p.combat=true; combat.open(); equal(combat.reports,0); equal(combat.p.root.alpha,combat.alpha)
end)

-- Bolsa integrada: duas colunas, template nativo, busca, realce, Organizar, Vender lixo e combate ----------
local function slotButton(s,bag,slot)
    for _,b in ipairs(s.created) do if b.parent.id==bag and b.id==slot and s.visible(b) then return b end end
end

test("pergaminho tem duas colunas iguais varetas e atalhos à esquerda em 16:9 e 21:9 de 80 a 140",function()
    for _,percent in ipairs({80,100,120,140}) do
        for _,size in ipairs({{1280,720},{1920,1080},{3440,1440}}) do
            local s=shop(percent); s.r.parent:SetSize(size[1],size[2]); s.open(); equal(s.reports,0)
            local where=percent.."% "..size[1].."x"..size[2]
            local shopColumn,bagColumn,dock=s.columns()
            equal(shopColumn.width,bagColumn.width,"colunas de mesma largura "..where)
            assert(bagColumn.points[1][4]>shopColumn.width,"divisória entre as colunas "..where)
            local right=dock.points[1][4]+dock.width
            assert(right<=size[1]+.001 and right>=size[1]*.95,"pergaminho encostado à direita "..where)
            assert(math.abs(dock.points[1][5]+size[2]*.115)<.01,"abaixo da faixa superior "..where)
            assert(dock.width<=size[1]*.64+.001,"pergaminho cabe ao lado da fala "..where)
            local rods=0
            for _,frame in ipairs(s.r.frames) do
                if frame.parent and frame.parent.parent==dock and frame.kind=="Frame" and frame.width and frame.width>dock.width and s.visible(frame) then rods=rods+1 end
            end
            equal(rods,2,"varetas em cima e embaixo "..where)
            local hint=assert(s.region(function(text) return text==s.n.Text.merchantHint end))
            equal(hint.points[1][1],"TOPLEFT","atalhos no canto superior esquerdo")
            -- Abas, categorias e preços inteiros.
            for _,caption in ipairs({s.n.Text.merchantBuy,s.n.Text.merchantBuyback}) do
                local tab=assert(s.region(function(text) return text:find(caption,1,true)==1 end))
                assert(tab.parent.width+.001>=tab:GetUnboundedStringWidth(),"aba cortada "..caption.." "..where)
                assert(tab.parent.points[1][4]+tab.parent.width<=shopColumn.width+.001,"aba fora da coluna "..where)
            end
            for _,key in ipairs(s.n.MerchantPresentation.CATEGORIES) do
                local chip=assert(s.region(function(text) return text:find(s.n.Text.merchantCategories[key],1,true)==1 end)).parent
                assert(chip.points[1][4]+chip.width<=shopColumn.width+.001,"categoria cortada "..key.." "..where)
            end
            for _,b in ipairs(s.rows()) do
                assert(b.price.height+.001>=b.price:GetStringHeight(),"preço cortado "..where)
                assert(b.price.text and b.price.text~="","linha sem preço "..where)
            end
            -- Bolsa: nenhuma linha de espaços passa da grade; rodapé da bolsa dentro da coluna.
            local slots=s.slots(); assert(#slots>0,"bolsa sem espaços "..where)
            local grid=slots[1].parent.parent
            for _,b in ipairs(slots) do
                local top=-b.points[1][5]*b.scale
                assert(top+37*b.scale<=grid.height+.001,"espaço cortado na base da grade "..where)
                assert(b.points[1][4]*b.scale+37*b.scale<=grid.width+.001,"espaço fora da coluna "..where)
            end
            local junk=assert(s.region(function(text) return text:find(s.n.Text.bagJunk,1,true)==1 end)).parent
            assert(junk.width+.001>=junk.label:GetUnboundedStringWidth(),"Vender lixo cortado "..where)
            s.c.Close()
        end
    end
end)

test("bolsa no vendedor usa o template nativo com SetID e mostra nível pilha lixo e item novo",function()
    local s=shop(); s.open(); equal(s.reports,0)
    local slots=s.slots(); equal(#slots,16+12+8,"todos os espaços cabem na grade em 1280x720")
    for _,b in ipairs(slots) do
        assert(b.parent.id==0 or b.parent.id==1 or b.parent.id==5,"suporte com SetID(bag)")
        assert(b.id>=1,"botão com SetID(slot)")
        equal(b.bagID,nil); equal(b.hasItem,nil); equal(b.count,nil)
        assert(b:GetFrameLevel()>b.parent:GetFrameLevel(),"botão acima do papel apesar do frameLevel fixo do template")
    end
    local bread,helm,paw,empty=slotButton(s,0,1),slotButton(s,0,2),slotButton(s,0,3),slotButton(s,0,4)
    equal(bread.Count.text,"12"); equal(bread.Count.shown,true); equal(bread.JunkIcon.shown,false)
    equal(helm.NewItemTexture.shown,true); equal(helm.newitemglowAnim.playing,true); equal(helm.IconBorder.shown,true)
    assert(s.region(function(text) return text=="642" end).parent==helm,"nível do item no equipamento")
    equal(paw.JunkIcon.shown,true); equal(empty.icon.shown,false); equal(empty.Count.shown,false)
    equal(slotButton(s,5,1).Count.text,"40")
    assert(s.region(function(text) return text==s.n.Text.bagReagent:upper() end),"sacola de suprimentos separada")
    assert(s.region(function(text) return text==string.format(s.n.Text.bagKicker,"Gregson") end))
    assert(s.region(function(text) return text==string.format(s.n.Text.bagFree,22,28) end),"espaços livres das bolsas comuns")
    assert(s.region(function(text) return text==s.n.Text.bagHintMerchant end))
end)

-- Bolsa sozinha: BagWindow real sobre a superfície simulada, com vínculos, eventos e bolsas da
-- Blizzard controláveis (s.bindings, s.callbacks, s.native). Reutilizada por Tests/Geometry.lua.
local function soloBag(percent, theme)
    local s = shop(percent, nil, theme)
    local n, env = s.n, s.r.env
    env._G, env.rawget = env, rawget
    s.bindings, s.callbacks, s.native = {}, {}, false
    local createFrame = env.CreateFrame
    env.CreateFrame = function(kind, name, parent, template)
        local frame = createFrame(kind, name, parent, template)
        if name then
            env[name] = frame
            function frame:Click(button) self.scripts.OnClick(self, button) end
        end
        if not parent then
            s.events = frame
            frame.RegisterEvent = function() end
        end
        return frame
    end
    env.EventRegistry = { RegisterCallback = function(_, name, callback) s.callbacks[name] = callback end }
    env.UISpecialFrames = {}
    env.C_Timer = { After = s.r.after }
    env.MerchantFrame = { IsShown = function() return false end }
    env.IsAnyBagOpen = function() return s.native end
    env.ContainerFrame_AllowedToOpenBags = function() return true end
    env.UnitFactionGroup = function() return "Horde" end
    s.keys = {
        OPENALLBAGS = { "B", "CTRL-B", "SHIFT-PADFORWARD" }, TOGGLEBACKPACK = { "SHIFT-B", "F12" },
        TOGGLEBAG1 = { "F8" }, TOGGLEBAG2 = { "F9" }, TOGGLEBAG3 = { "F10" }, TOGGLEBAG4 = { "F11" },
        TOGGLEREAGENTBAG1 = { "ALT-B" },
    }
    env.GetBindingKey = function(action) return unpack(s.keys[action] or {}) end
    env.GetBindingAction = function(key, overrides)
        assert(overrides)
        local binding = s.bindings[key]
        if binding then return "CLICK " .. binding[1] .. ":" .. binding[2] end
        for action, keys in pairs(s.keys) do
            for _, assigned in ipairs(keys) do if assigned == key then return action end end
        end
        return ""
    end
    env.ClearOverrideBindings = function()
        assert(not s.combat)
        s.bindings = {}
    end
    env.SetOverrideBindingClick = function(_, _, key, button, value)
        assert(not s.combat)
        s.bindings[key] = { button, value }
    end
    n.BagAPI.Available = function() return true end
    n.BagAPI.Read = function() return bagRaw() end
    n.Wow = { ReadLocation = function() return { mapID = 0 } end }
    t.loadModule("Integration/Dialogue.lua", n, env)
    t.loadModule("Integration/BagWindow.lua", n, env)
    s.settings = n.Settings.Open(nil)
    if percent then assert(s.settings.Set("textSize", percent)) end
    if theme then assert(s.settings.Set("themeAuto", false)); assert(s.settings.Set("theme", theme)) end
    n.BagWindow.Initialize(s.settings)
    function s.fire(event)
        s.events.scripts.OnEvent(s.events, event)
        s.r.drain()
    end
    return s
end

test("bolsa sozinha abre por vínculo, reutiliza espaços em combate e devolve os vínculos", function()
    local s = soloBag()
    local n, env, settings, fire = s.n, s.r.env, s.settings, s.fire
    fire("PLAYER_ENTERING_WORLD")
    equal(#s.created, 36)
    local root = env[env.UISpecialFrames[1]]
    equal(s.bindings.B[1], "NerdWowBagWindowOPENALLBAGS")
    equal(s.bindings["CTRL-B"][1], s.bindings.B[1])
    local checks = n.BagWindow.CheckBindings(true)
    equal(#checks, 10)
    for _, check in ipairs(checks) do
        equal(s.bindings[check.key][1], "NerdWowBagWindow" .. check.command)
        equal(check.passed, true)
    end
    s.combat = true
    assert(n.BagWindow.ClickBinding("OPENALLBAGS"))
    assert(root:IsShown())
    equal(#s.created, 36)
    assert(slotButton(s, 0, 1))
    equal(assert(s.region(function(value) return value == n.Text.bagSort end)).parent.enabled, false)
    assert(s.region(function(value) return value == n.Text.bagCombat end))
    assert(n.BagWindow.ClickBinding("OPENALLBAGS"))
    equal(root:IsShown(), false)
    s.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(settings.Set("bagMode", "tabs"))
    s.r.drain()
    local individual = env[s.bindings.F11[1]]
    individual:Click(s.bindings.F11[2])
    assert(slotButton(s, 1, 1))
    equal(slotButton(s, 0, 1), nil)
    s.native = true
    s.callbacks["ContainerFrame.OpenBag"]()
    s.r.drain()
    equal(root:IsShown(), false)
    equal(s.bindings.B, nil)
    s.native = false
    s.callbacks["ContainerFrame.CloseBag"]()
    s.r.drain()
    assert(s.bindings.B)
    s.keys.OPENALLBAGS[2] = "ALT-I"
    fire("UPDATE_BINDINGS")
    equal(s.bindings["CTRL-B"], nil)
    equal(s.bindings["ALT-I"][1], s.bindings.B[1])
    s.bindings["ALT-I"] = nil
    checks = n.BagWindow.CheckBindings(true)
    equal(checks[2].key, "ALT-I"); equal(checks[2].command, "OPENALLBAGS"); equal(checks[2].passed, false)
    assert(settings.Set("bagEnabled", false))
    s.r.drain()
    equal(next(s.bindings), nil)
    checks = n.BagWindow.CheckBindings(false)
    equal(#checks, 10)
    for _, check in ipairs(checks) do equal(check.passed, true) end
end)

test("marcas, contagem e comércio sem a bolsa integrada", function()
    local s = shop(140)
    local inventory = bagRaw()
    inventory.bags[1].slots[1].count = 1000
    s.bag = s.n.Bag.Snapshot(inventory)
    s.preferences = { bagItemLevel = false, bagNewItems = false, bagJunkMark = false }
    s.open()
    equal(s.reports, 0)
    local count = assert(slotButton(s, 0, 1)).Count
    equal(count.text, "1000")
    assert(count:GetUnboundedStringWidth() < 33)
    equal(slotButton(s, 0, 2).NewItemTexture.shown, false)
    equal(slotButton(s, 0, 3).JunkIcon.shown, false)
    equal(s.region(function(text) return text == "642" end), nil)
    assert(s.button(s.n.Text.bagJunk).enabled)
    s.nativeBags = true
    s.c.Handle("NERDWOW_MERCHANT_REFRESH"); s.r.drain()
    equal(s.reports, 0)
    equal(s.region(function(text) return text == s.n.Text.bagTitle end), nil)
    assert(s.button(s.n.Text.merchantBuy))
end)

test("busca realce das bolsas Organizar e Vender lixo com confirmação Enter e Esc",function()
    local s=shop(); s.open()
    local _,bagColumn=s.columns()
    local edit=assert(s.edit(bagColumn)); edit:SetText("PATA"); edit.scripts.OnTextChanged(edit,true)
    equal(slotButton(s,0,3).searchOverlay.shown,false); equal(slotButton(s,0,1).searchOverlay.shown,true)
    equal(slotButton(s,1,2).searchOverlay.shown,false)
    edit:SetText(""); edit.scripts.OnTextChanged(edit,true); equal(slotButton(s,0,1).searchOverlay.shown,false)
    -- Realce: passar o mouse na mochila escurece as outras bolsas.
    local bars={}
    for _,frame in ipairs(s.r.frames) do if frame.parent==bagColumn and frame.kind=="Button" and frame.scripts.OnEnter and frame.shown then bars[#bars+1]=frame end end
    equal(#bars,3); bars[1].scripts.OnEnter(bars[1])
    equal(slotButton(s,0,1).alpha,1); equal(slotButton(s,1,1).alpha,.3); equal(s.bagTip,"Mochila · 16 espaços")
    bars[1].scripts.OnLeave(bars[1]); equal(slotButton(s,1,1).alpha,1); equal(s.bagTip,nil)
    local sort=assert(s.button(s.n.Text.bagSort)); sort.scripts.OnClick(sort); equal(s.calls[1][1],"sort")
    -- Vender lixo: confirmação com quantidade e valor; Enter vende, Esc cancela sem fechar o vendedor.
    local junk=assert(s.button(s.n.Text.bagJunk)); assert(junk.label.text:find("2 itens",1,true))
    junk.scripts.OnClick(junk)
    assert(s.region(function(text) return text==s.n.Text.bagJunkTitle end))
    equal(s.region(function(text) return text:find("A recompra guarda",1,true) end),nil)
    assert(s.region(function(text) return text==s.n.Text.merchantHintJunk end),"atalhos do lixo")
    equal(s.c.Key("ESCAPE"),true); equal(#s.calls,1); equal(s.region(function(text) return text==s.n.Text.bagJunkTitle end),nil)
    junk.scripts.OnClick(junk); equal(s.c.Key("ENTER"),true); equal(s.calls[2][1],"junk")
    equal(s.region(function(text) return text==s.n.Text.bagJunkTitle end),nil)
    -- Mais itens que a recompra: aviso antes de vender.
    local many=shop(nil,12); many.open()
    local more=assert(many.button(many.n.Text.bagJunk)); assert(more.label.text:find("14 itens",1,true)); more.scripts.OnClick(more)
    assert(many.region(function(text) return text==string.format(many.n.Text.bagJunkOverflow,12) end))
    -- Sem lixo: botão desativado.
    local clean=shop(); clean.bag=clean.n.Bag.Snapshot((function() local value=bagRaw(); value.bags[1].slots[3]=nil; value.bags[2].slots={}; return value end)())
    clean.open(); local off=assert(clean.button(clean.n.Text.bagJunk)); equal(off.enabled,false)
    off.scripts.OnClick(off); equal(clean.region(function(text) return text==clean.n.Text.bagJunkTitle end),nil)
end)

test("venda confirmada abre a Recompra e combate não cria botões nem organiza",function()
    local s=shop(); s.open()
    s.c.Recorded("MERCHANT_SALE",{item={name="Linho"},quantity=20})
    assert(s.region(function(text) return text=="Venda registrada no diário: Linho ×20." end))
    assert(s.region(function(text) return text==s.n.Text.merchantNoteBuyback end),"aba Recompra aberta")
    local created=#s.created
    s.combat=true
    local bigger=bagRaw(); bigger.bags[4]={id=2,size=4,slots={}}; s.bag=s.n.Bag.Snapshot(bigger)
    s.c.Handle("NERDWOW_MERCHANT_REFRESH"); s.r.drain(); equal(s.reports,0)
    equal(#s.created,created,"nenhum botão criado em combate")
    local sort=assert(s.button(s.n.Text.bagSort)); equal(sort.enabled,false)
    s.combat=false; s.c.Handle("NERDWOW_MERCHANT_REFRESH"); s.r.drain()
    equal(#s.created,created+4,"a bolsa nova ganha botões depois do combate")
end)
return { shop = shop, soloBag = soloBag, bagRaw = bagRaw }
