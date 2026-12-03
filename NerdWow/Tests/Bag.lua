local t=...
local test,equal,core=t.test,t.equal,t.core
-- Núcleo puro da bolsa: leitura normalizada, grade, busca, lixo e plano de venda de lixo.
local function textModule(n) if not n.Text then t.loadModule("Locales/ptBR.lua",n,{}) end; return n end
local function raw()
    return {owner="Gregson",money=250000,junkEnabled=true,
        currencies={{name="Selo",icon=1,quantity=3},{name="Ruim",quantity=-1},{name="B",quantity=1},{name="C",quantity=2},{name="D",quantity=4}},
        bags={
            {id=1,size=12,name="Bolsa de Selvatrama",slots={[2]={itemID=3300,name="Pata de Coelho",count=2,quality=0,sellPrice=35,classID=15}}},
            {id=0,size=16,slots={
                [1]={itemID=4540,name="Pão Rústico",count=12,quality=1,sellPrice=1,classID=0},
                [2]={itemID=12345,name="Elmo de Placas Ávido",count=1,quality=3,level=642,classID=4,sellPrice=4000,isNew=true},
                [3]={itemID=3300,name="Pata de Coelho",count=3,quality=0,sellPrice=35,classID=15},
                [4]={itemID=0,name="inválido"},
                [6]={itemID=6948,name="Pedra de Regresso",count=1,quality=0,noValue=true,classID=15}}},
            {id=3,size=8,excludeJunk=true,slots={[1]={itemID=9999,name="Lixo Guardado",count=1,quality=0,sellPrice=9,classID=15}}},
            {id=5,size=8,name="Sacola de Suprimentos",slots={[1]={itemID=2901,name="Minério",count=40,quality=1,sellPrice=5,classID=7}}},
            {id=0,size=4},{id=9,size=4},{id=2,size=0}}}
end

test("bolsa normaliza a leitura com bolsas comuns sacola de suprimentos lixo e equipamento",function()
    local n=textModule(core()); local Bag=n.Bag
    local m=assert(Bag.Snapshot(raw()))
    equal(#m.bags,4,"bolsa repetida, fora da faixa ou vazia é descartada")
    equal(m.bags[1].id,0); equal(m.bags[4].id,5); equal(m.bags[4].reagent,true)
    equal(m.main.total,36); equal(m.main.free,36-6); equal(m.reagent.total,8); equal(m.reagent.free,7); equal(m.reagent.present,true)
    equal(m.items[1].bag,0); equal(m.items[1].slot,1)
    local helm=Bag.Find(m,0,2); equal(helm.equipment,true); equal(helm.level,642); equal(helm.isNew,true); equal(helm.junk,false)
    equal(Bag.Find(m,0,3).junk,true); equal(Bag.Find(m,0,6).junk,false,"sem valor não é lixo vendável")
    equal(Bag.Find(m,3,1).junk,false,"bolsa marcada para não vender lixo"); equal(Bag.Find(m,0,4),nil)
    equal(Bag.Find(m,5,1).reagent,true); equal(#m.currencies,2,"até três moedas válidas")
    equal(m.owner,"Gregson"); equal(Bag.Snapshot(nil),nil)
end)

test("grade da bolsa em linhas com grupo da sacola de suprimentos e busca sem acento",function()
    local n=textModule(core()); local Bag=n.Bag; local m=Bag.Snapshot(raw())
    local lines=Bag.Lines(m,10)
    -- 16 + 12 + 8 espaços comuns = 36: quatro linhas (10, 10, 10, 6); grupo; 8 espaços da sacola.
    equal(#lines,6); equal(#lines[1].cells,10); equal(#lines[4].cells,6)
    equal(lines[5].kind,"group"); equal(lines[5].free,7); equal(#lines[6].cells,8); equal(lines[6].cells[1].item.name,"Minério")
    equal(lines[1].cells[1].bag,0); equal(lines[2].cells[7].bag,1); equal(lines[2].cells[7].slot,1)
    equal(#Bag.Lines(m,6),9)
    local q=Bag.Query("  ÁVIDO ")
    equal(q,"avido"); equal(Bag.Matches(Bag.Find(m,0,2),q),true); equal(Bag.Matches(Bag.Find(m,0,1),q),false)
    equal(Bag.Matches(nil,q),false); equal(Bag.Matches(nil,""),true)
end)

test("plano de venda de lixo soma valor agrupa por item e avisa acima da recompra",function()
    local n=textModule(core()); local Bag=n.Bag; local m=Bag.Snapshot(raw())
    local plan=Bag.JunkPlan(m)
    equal(plan.count,2); equal(plan.value,175); equal(plan.overflow,false); equal(plan.enabled,true)
    local sales=Bag.JunkSales(m); equal(#sales,1); equal(sales[1].itemID,3300); equal(sales[1].quantity,5); equal(sales[1].value,175)
    local many=raw(); many.junkCount=14
    for slot=7,16 do many.bags[2].slots[slot]={itemID=5000+slot,name="Bugiganga "..slot,count=1,quality=0,sellPrice=7} end
    plan=Bag.JunkPlan(Bag.Snapshot(many)); equal(plan.count,14,"contagem do jogo"); equal(plan.overflow,true); equal(plan.recoverable,12)
    equal(plan.value,175+70)
    local none=raw(); none.bags[1].slots={}; none.bags[2].slots[3]=nil
    plan=Bag.JunkPlan(Bag.Snapshot(none)); equal(plan.count,0); equal(plan.enabled,false)
    local off=raw(); off.junkEnabled=false; equal(Bag.JunkPlan(Bag.Snapshot(off)).enabled,false)
end)

test("venda entra no esquema 1 com método fechado e campos validados",function()
    local n=core(); local M=n.Merchant
    local item={itemID=2589,name="Linho",quality=1}
    local payload=M.Sale(item,4,52,"item",{name="Brabo Trançamar",creatureID=1257,source="npc"},{mapID=84,zone="Ventobravo"})
    payload.extension="descartado"
    local snapshot=assert(n.Schema.ValidateInput("MERCHANT_SALE",t.A,t.TIME,payload))
    equal(snapshot.extension,nil); equal(snapshot.quantity,4); equal(snapshot.value.money,52); equal(snapshot.method,"item")
    equal(snapshot.item.itemID,2589); equal(snapshot.npc.creatureID,1257); equal(snapshot.location.zone,"Ventobravo")
    assert(n.Schema.ValidateInput("MERCHANT_SALE",t.A,t.TIME,M.Sale(item,3,105,"junk")))
    local function rejected(value,field)
        local result,code,path=n.Schema.ValidateInput("MERCHANT_SALE",t.A,t.TIME,value)
        equal(result,nil); equal(code,"invalid_input"); equal(path,field)
    end
    rejected({item={name="Linho"},quantity=1,value={money=1},method="item"},"payload.item.itemID")
    rejected({item={name="Linho",itemID=1},quantity=0,value={money=1},method="item"},"payload.quantity")
    rejected({item={name="Linho",itemID=1},quantity=1,value={money=0},method="item"},"payload.value.money")
    rejected({item={name="Linho",itemID=1},quantity=1,value={money=1},method="leilão"},"payload.method")
    rejected({item={name="",itemID=1},quantity=1,value={money=1},method="item"},"payload.item.name")
    local journal,root=n.Journal.Open(nil)
    assert(journal.Append("MERCHANT_SALE",t.A,t.TIME,payload)); assert(journal.Append("MERCHANT_SALE",t.A,t.TIME,payload))
    equal(#root.events,2,"sem deduplicação"); assert(n.Schema.ValidateRoot(t.roundtrip(root)))
    root.events[2].payload.method="x"; equal(n.Schema.ValidateRoot(root),nil)
    local text=textModule(n)
    equal(text.Text.eventTypes.MERCHANT_SALE,"venda no vendedor")
    equal(text.MerchantPresentation.Recorded("MERCHANT_SALE",{item={name="Linho"},quantity=4}),"Venda registrada no diário: Linho ×4.")
end)
