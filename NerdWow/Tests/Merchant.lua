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
    for index=1,17 do assert(s.Expect(tx(index),{money=5000},30)) end
    equal(s.Pending(),16); equal(s.Expect(tx(1),{},nil),false)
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

-- Janela no renderer: pergaminho, filtros, quantidade, Esc e escala -------------------------------
local function shop(percent)
    local n=core(); local p=t.surfaces.platform(n); local r=t.surfaces.renderer(n)
    t.loadModule("Integration/MerchantView.lua",n,r.env)
    p.env.MerchantFrame=p.root
    local s={n=n,p=p,r=r,calls={},reports=0,shift=false,model=n.Merchant.Snapshot(raw()),alpha=p.root.alpha}
    p.env.CloseMerchant=function() s.calls[#s.calls+1]={"close"} end
    n.MerchantAPI={Buy=function(index,quantity) s.calls[#s.calls+1]={"buy",index,quantity} end,
        Buyback=function(index) s.calls[#s.calls+1]={"buyback",index} end,
        Repair=function(guild) s.calls[#s.calls+1]={"repair",guild} end,
        ShowTooltip=function(owner,index,buyback) s.tip={owner=owner,index=index,buyback=buyback} end,
        HideTooltip=function(owner) if s.tip and s.tip.owner==owner then s.tip=nil end end,
        ShiftDown=function() return s.shift end}
    s.c=n.ConversationController.New({GetModel=function() return s.model end,IsEnabled=function() return true end,
        GetPreferences=function() return {textSize=percent or 100} end,
        Prepare=function(value) return n.MerchantPresentation.Build(value) end,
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
    return s
end

test("janela de comércio fica abaixo das bolsas e compra por clique Shift Enter e Esc",function()
    local s=shop(); s.open(); equal(s.reports,0)
    local root
    for _,frame in ipairs(s.r.frames) do if frame.strata=="LOW" then root=frame end end
    assert(root,"raiz do comércio fora da camada LOW"); equal(s.p.root.alpha,0)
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
    local edit
    for _,frame in ipairs(s.r.frames) do if frame.kind=="EditBox" then edit=frame end end
    assert(edit); edit:SetText("PAO"); edit.scripts.OnTextChanged(edit,true)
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
            for _,frame in ipairs(s.r.frames) do
                if frame.kind=="ScrollFrame" and frame.clips and frame.shown and frame.child and frame.height and frame.parent.strata==nil
                    and frame.parent.parent and frame.parent.parent.strata=="LOW" then scroll=frame end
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
            assert(listTop+scroll.height<=paper.height-footer.height-band.height+.001,"lista invade a dica ou o rodapé")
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
