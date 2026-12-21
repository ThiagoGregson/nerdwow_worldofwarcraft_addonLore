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

test("menu escreve a atribuição nativa e respeita combate e elegibilidade", function()
    local n = core()
    local menu, flags, labels, combat = {}, {}, { [1] = "Reagentes", [2] = "Lixo" }
    local env = {
        InCombatLockdown = function() return combat end,
        BAG_FILTER_LABELS = labels, BAG_FILTER_ASSIGN_TO = "Atribuir",
        ContainerFrame_CanContainerUseFilterMenu = function(id) return id == 2 or id == 3 end,
        ContainerFrameUtil_EnumerateBagGearFilters = function() return ipairs({ 1, 2 }) end,
        MenuResponse = { Close = 1 },
        C_Container = {
            GetBagSlotFlag = function(id, flag) return flags[id .. ":" .. flag] == true end,
            SetBagSlotFlag = function(id, flag, value) flags[id .. ":" .. flag] = value end,
        },
        MenuUtil = { CreateContextMenu = function(owner, generator)
            generator(owner, {
                CreateTitle = function(_, title) equal(title, "Atribuir") end,
                CreateCheckbox = function(_, text, getter, setter)
                    menu[text] = { getter, setter }
                    return { SetResponse = function() end }
                end,
            })
        end },
    }
    env._G, env.rawget, env.type = env, rawget, type
    n.DiagnosticAPI = { Try = pcall }
    t.loadModule("Integration/Dialogue.lua", n, env)
    t.loadModule("Integration/Bag.lua", n, env)
    n.BagAPI.ShowAssignments({}, 0)
    equal(next(menu), nil)
    n.BagAPI.ShowAssignments({}, 2)
    equal(menu.Reagentes[1](), false)
    menu.Reagentes[2]()
    equal(menu.Reagentes[1](), true)
    combat = true
    menu.Reagentes[2]()
    equal(menu.Reagentes[1](), true)
    combat = nil
    n.BagAPI.ShowAssignments({}, 3)
    menu.Lixo[2]()
    equal(flags["2:1"], true)
    equal(flags["3:2"], true)
end)

test("categorias, abas e seções preservam os endereços dos espaços", function()
    local Bag = core().Bag
    local model = Bag.Snapshot(raw())
    for _, mode in ipairs({ "grouped", "sections", "tabs" }) do
        local seen, count, groups = {}, 0, 0
        for _, line in ipairs(Bag.Lines(model, 6, "categories", mode, 1)) do
            if line.kind == "group" then groups = groups + 1 end
            for _, cell in ipairs(line.cells or {}) do
                local address = cell.bag .. ":" .. cell.slot
                assert(not seen[address])
                seen[address], count = true, count + 1
                equal(cell.item, Bag.Find(model, cell.bag, cell.slot))
                if mode == "tabs" then equal(cell.bag, 1) end
            end
        end
        equal(count, mode == "tabs" and 12 or 44)
        assert(groups > 0)
    end
    local sections = Bag.Lines(model, 10, "single", "sections")
    equal(sections[1].bag.id, 0)
    equal(sections[4].bag.name, "Bolsa de Selvatrama")
end)

test("grade limita colunas e espaços pela largura e altura", function()
    local Bag = core().Bag
    for _, width in ipairs({ 210, 320, 490 }) do
        for _, em in ipairs({ 13, 22, 35 }) do
            for _, percent in ipairs({ 80, 100, 120 }) do
                local count, size, gap = Bag.GridSize(width, 45, em, 12, percent)
                assert(count * size + (count - 1) * gap <= width)
                assert(size <= 45 and count <= 12)
            end
        end
    end
end)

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

-- 0.56.4: chave dos itens vistos pela BagAPI: GUID sem "Item-" (C_Item.GetItemGUID pelo ItemLocation da casa) ou a
-- reserva "L" .. itemString .. "@bolsa:casa"; a lista das bolsas só serve à poda quando completa.
local function keysEnv(guids)
    local n=core()
    local slots={[0]={[1]="|cffffffff|Hitem:2589::::::::80|h[Linho]|h|r",[3]="|cffffffff|Hitem:6948|h[Pedra]|h|r"}}
    local env={type=type,math=math,string=string,table=table,pairs=pairs,ipairs=ipairs,tostring=tostring,tonumber=tonumber,
        select=select,pcall=pcall,rawget=rawget,unpack=unpack,next=next,
        C_Container={GetContainerNumSlots=function(bag) return bag==0 and 4 or 0 end,
            GetContainerItemInfo=function(bag,slot) local l=slots[bag] and slots[bag][slot]; return l and {hyperlink=l,stackCount=1} or nil end},
        ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end},
        C_Item={DoesItemExist=function(loc) return slots[loc.bag] and slots[loc.bag][loc.slot]~=nil end,
            GetItemGUID=function(loc) return guids[loc.bag..":"..loc.slot] end},
        C_NewItems={IsNewItem=function(bag,slot) return bag==0 and slot==1 end,RemoveNewItem=function() end}}
    env._G=env
    n.DiagnosticAPI={Try=pcall}
    t.loadModule("Integration/Dialogue.lua",n,env)
    t.loadModule("Integration/Bag.lua",n,env)
    return n.BagAPI,env
end
test("itens vistos: chave pelo GUID, reserva sem GUID e leitura completa das bolsas",function()
    local guids={["0:1"]="Item-0-3-2589AB",["0:3"]="Item-0-3-6948CD"}
    local api=keysEnv(guids)
    equal(api.IsNewItem(0,1),true); equal(api.IsNewItem(0,3),false)
    local key,isGuid=api.ItemKey(0,1)
    equal(key,"0-3-2589AB"); equal(isGuid,true)
    equal(api.ItemKey(0,2),nil,"casa vazia")
    local keys,complete=api.ItemKeys()
    equal(complete,true); equal(keys["0-3-2589AB"],true); equal(keys["0-3-6948CD"],true)
    -- Item ainda sem GUID (carregando): a reserva vale para o brilho, mas a leitura não serve à poda.
    guids["0:3"]=nil
    key,isGuid=api.ItemKey(0,3)
    equal(key,"L6948@0:3"); equal(isGuid,false)
    keys,complete=api.ItemKeys()
    equal(complete,false); equal(keys["L6948@0:3"],true)
    assert(core().NewItemsSeen.Valid(key))
end)

-- 0.56.4: memória do personagem (Integration/NewItems.lua) sobre a base real do inventário da conta.
local function memoryEnv(options)
    options=options or {}
    local n=core()
    local A=n.AccountInventory
    local real=options.real or A.Open(nil)
    real.SetCharacter("G-1",{name="Thalyss",realm="Azralon",class="PRIEST",level=80,faction="Alliance"},100)
    local testStore=A.Open(nil)
    n.DiagnosticAPI={Try=pcall,records={}}
    function n.DiagnosticAPI.Record(category,code) n.DiagnosticAPI.records[#n.DiagnosticAPI.records+1]=category..":"..code end
    n.AccountInventoryAPI={Store=function() return testStore end,RealStore=function() return options.store or real end,
        Me=function() return {guid="G-1"} end}
    n.BagAPI={keys={},complete=true}
    function n.BagAPI.ItemKeys() return n.BagAPI.keys,n.BagAPI.complete end
    local env={type=type,pairs=pairs,ipairs=ipairs,rawget=rawget,string=string,table=table,math=math}
    for key,value in pairs(options.env or {}) do env[key]=value end
    env._G=env
    t.loadModule("Integration/NewItems.lua",n,env)
    return n.NewItemsAPI,n,real,testStore
end
test("itens vistos: lembrados por personagem na base real, poda só com leitura completa",function()
    local M,n,real,testStore=memoryEnv()
    equal(M.Has("0-1-AAA"),false)
    equal(M.Add("0-1-AAA"),true); equal(M.Add("0-1-AAA"),false); equal(M.Add("com espaço"),false)
    equal(M.Add("0-1-BBB"),true)
    equal(real.NewSeen("G-1"),"0-1-AAA;0-1-BBB"); equal(testStore.NewSeen("G-1"),"")
    equal(M.Count(),2); equal(M.Bytes(),15)
    -- Relog: outra sessão lê o mesmo SavedVariables.
    local M2=memoryEnv({real=real})
    equal(M2.Has("0-1-AAA"),true); equal(M2.Count(),2)
    -- Poda: leitura incompleta não mexe; completa deixa só o que está nas bolsas.
    n.BagAPI.keys={["0-1-BBB"]=true}; n.BagAPI.complete=false
    equal(M.Prune(),0); equal(M.Count(),2)
    n.BagAPI.complete=true
    equal(M.Prune(),1); equal(M.Has("0-1-AAA"),false); equal(M.Has("0-1-BBB"),true)
    equal(real.NewSeen("G-1"),"0-1-BBB")
    -- Item que saiu (podado) e voltou com GUID novo: não está lembrado, brilha de novo.
    equal(M.Has("0-1-CCC"),false)
    equal(#n.DiagnosticAPI.records,0)
end)
-- 0.57.1: linha do tempo da última entrada no mundo (Integration/NewItems.lua) e a gravação validada na raiz do
-- autoteste (Diagnostics/SelfTest.lua, campo aditivo newItemsTimeline).
test("itens novos: linha do tempo da entrada no mundo, um registro por momento, e reconferência nos eventos",function()
    local clock,timers=100,{}
    local M,n=memoryEnv({env={GetTime=function() return clock end,time=function() return 1766000000 end,
        C_Container={GetContainerNumSlots=function() return 2 end},C_Timer={After=function(_,fn) timers[#timers+1]=fn end}}})
    n.BagAPI.Available=function() return true end
    n.BagAPI.BagIDs=function() return {0} end
    local marked={["0:1"]=true,["0:2"]=true}
    n.BagAPI.IsNewItem=function(bag,slot) return marked[bag..":"..slot]==true end
    local guids={["0:1"]="0-1-AAA"}
    n.BagAPI.ItemKey=function(bag,slot) local g=guids[bag..":"..slot]; if g then return g,true end; return "L1@"..bag..":"..slot,false end
    local audit,rechecks,faked={lit=2,unauthorized=2},0,false
    n.BagButtons={GlowAudit=function() return audit end,Waiting=function() return 1 end,
        Recheck=function() rechecks=rechecks+1; return 0 end,Faked=function() return faked end}
    n.Wow={Version=function() return "0.57.1" end}
    local root={schemaVersion=1,runs={}}
    local store=assert(n.SelfTest.Open(root))
    M.UseTimelineStore(store.SetNewItemsTimeline)
    equal(M.Mark("entrada"),false,"sem entrada no mundo não há linha do tempo")
    M.OnEvent("PLAYER_ENTERING_WORLD",true,false)
    local line=store.NewItemsTimeline()
    equal(line.kind,"login"); equal(line.version,"0.57.1"); equal(line.at,1766000000); equal(#line.stages,1)
    local first=line.stages[1]
    equal(first.s,"entrada"); equal(first.t,0); equal(first.game,2); equal(first.items,2); equal(first.guid,1)
    equal(first.wait,1); equal(first.lit,2); equal(first.unauth,2)
    -- Primeiro BAG_UPDATE_DELAYED: registra e reconfere; o segundo só reconfere.
    clock=100.4
    M.OnEvent("BAG_UPDATE_DELAYED"); M.OnEvent("BAG_UPDATE_DELAYED"); M.OnEvent("BAG_NEW_ITEMS_UPDATED")
    equal(rechecks,3); equal(#store.NewItemsTimeline().stages,2); equal(store.NewItemsTimeline().stages[2].t,400)
    -- Durante o autoteste (fonte fictícia) nada é gravado.
    faked=true; equal(M.Mark("pintura"),false); faked=false
    clock=101; marked={}; guids["0:2"]="0-1-BBB"; audit={lit=0,unauthorized=0}
    equal(M.Mark("pintura"),true); equal(M.Mark("pintura"),false)
    -- 3 s depois: reconfere, registra e poda.
    clock=103; equal(#timers,1); timers[1]()
    equal(rechecks,4)
    line=store.NewItemsTimeline()
    equal(#line.stages,4); equal(line.stages[4].s,"3s"); equal(line.stages[4].game,0); equal(line.stages[4].guid,2)
    equal(line.stages[4].t,3000)
    -- Nova entrada (troca de zona) recomeça a linha do tempo.
    M.OnEvent("PLAYER_ENTERING_WORLD",false,false)
    line=store.NewItemsTimeline(); equal(line.kind,"zona"); equal(#line.stages,1)
    equal(#n.DiagnosticAPI.records,0)
end)
test("autoteste: linha do tempo dos itens novos só é gravada válida",function()
    local S=core().SelfTest
    local root={schemaVersion=1,runs={}}
    local store=assert(S.Open(root))
    local good={kind="reload",at=5,version="0.57.1",stages={{s="entrada",t=0,game=1,items=2,guid=2,wait=0,lit=0,unauth=0}}}
    equal(store.SetNewItemsTimeline(good),true); equal(root.newItemsTimeline.stages[1].game,1)
    equal(store.SetNewItemsTimeline({kind="outro",stages={}}),false)
    equal(store.SetNewItemsTimeline({kind="login",stages={{s="inventado",t=0,game=0,items=0,guid=0,wait=0,lit=0,unauth=0}}}),false)
    equal(store.SetNewItemsTimeline({kind="login",stages={{s="entrada",t=-1,game=0,items=0,guid=0,wait=0,lit=0,unauth=0}}}),false)
    equal(store.SetNewItemsTimeline({kind="login",stages={good.stages[1],good.stages[1]}}),false,"momento repetido")
    equal(root.newItemsTimeline.kind,"reload","valor inválido não sobrescreve")
    -- Campo gravado inválido não derruba a raiz: a leitura devolve nil.
    root.newItemsTimeline={kind=1}
    assert(S.Open(root)); equal(store.NewItemsTimeline(),nil)
end)
test("itens vistos: gravação recusada e conjunto cheio viram diagnóstico, uma vez",function()
    local A=core().AccountInventory
    local readOnly=A.Open({schemaVersion=999,chars={}})
    local M,n=memoryEnv({store=readOnly})
    equal(M.Add("0-1-AAA"),true,"vale na sessão")
    equal(M.Add("0-1-BBB"),true)
    equal(#n.DiagnosticAPI.records,1); equal(n.DiagnosticAPI.records[1],"interface:new_items_save_failed")
    local M2,n2=memoryEnv()
    local N=n2.NewItemsSeen
    for i=1,N.MAX_KEYS do assert(M2.Add(string.format("k%04d",i))) end
    -- Cheio: a poda roda primeiro (tudo ainda nas bolsas); continuando cheio, diagnóstico e nada gravado.
    for i=1,N.MAX_KEYS do n2.BagAPI.keys[string.format("k%04d",i)]=true end
    equal(M2.Add("extra"),false)
    equal(n2.DiagnosticAPI.records[1],"interface:new_items_full")
    equal(M2.Add("extra2"),false); equal(#n2.DiagnosticAPI.records,1)
    -- Com itens fora das bolsas, a poda abre espaço.
    n2.BagAPI.keys["k0001"]=nil
    equal(M2.Add("extra"),true); equal(M2.Has("k0001"),false)
end)
