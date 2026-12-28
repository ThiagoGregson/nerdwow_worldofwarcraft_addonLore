-- Itens da conta no cliente simulado (Integration/AccountInventory.lua, Integration/AccountItems.lua e, desde a 0.53.0, a
-- janela Bolsas e profissões de Integration/BagsWindow.lua), sobre a cena do minimapa com o chat, os cantos e as
-- notificações: fotos de cada lugar, banco da guilda aba por aba, combate, itens que chegam depois, dica dos itens, abas
-- Bolsas e Itens com a busca composta, os quatro modos, lixo, combate simulado, "Em breve" e desempenho.
local t=...
local test,equal=t.test,t.equal

-- Itens do jogo simulado: dados como C_Item.GetItemInfo devolve (alguns só depois de ITEM_DATA_LOAD_RESULT).
local ITEMS={
    [2589]={"Tecido de Linho",1,7,5,0,0,"Tecido"},[210796]={"Micoflor",1,7,9,10,0,"Erva"},
    [222730]={"Fio Ondulante",2,7,5,10,0,"Tecido"},[212345]={"Elmo Rúnico",4,4,4,10,2,"Placa",636},
    [19019]={"Espada Antiga",5,2,7,0,1,"Espadas",80},[6948]={"Pedra de Regresso",1,15,0,254,1,"Lixo"},
}
local function link(id,extra) return "|cffffffff|Hitem:"..id..(extra or "").."|h["..(ITEMS[id] and ITEMS[id][1] or "?").."]|h|r" end

local function scene(width,height,options)
    options=options or {}
    local s=t.configuration.minimapScene(width,height,{neighbors=true,chat=true})
    local env=s.r.env
    s.bags={[0]={{link(2589),20},{link(2589),15},{link(210796),5}},[5]={{link(222730),12}}}
    s.bank={[6]={{link(210796),40}},[7]={{link(212345,"::::::::80"),1}}}
    s.warband={[15]={{link(210796),120},{link(222730),30}}}
    s.guildTabs={{viewable=true,items={{link(222730),200},{link(6948),1}}},{viewable=false,items={{link(2589),999}}},{viewable=true,items={{link(19019),1}}}}
    s.equip={[1]=link(212345,"::::::::80"),[16]=link(19019)}
    s.queries={}; s.logQueries=0; s.loads={}; s.pendingIDs=options.pending or {}
    env.Enum=env.Enum or {}; env.Enum.BankType={Character=0,Guild=1,Account=2}; env.Enum.TooltipDataType={Item=0}
    env.C_Container={GetContainerNumSlots=function(bag)
            local source=s.bags[bag] or (s.bankOpen and (s.bank[bag] or s.warband[bag]))
            return source and math.max(#source,bag==0 and 16 or 4) or 0 end,
        GetContainerItemInfo=function(bag,slot)
            local source=s.bags[bag] or s.bank[bag] or s.warband[bag]
            local e=source and source[slot]
            if not e then return nil end
            return {hyperlink=e[1],stackCount=e[2],isBound=bag==0 and slot==1}
        end}
    env.C_Bank={FetchPurchasedBankTabIDs=function(kind) if kind==0 then return {6,7} end; return {15} end,CanViewBank=function() return true end}
    env.ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end,CreateFromEquipmentSlot=function(_,slot) return {slot=slot} end}
    env.GetInventoryItemLink=function(_,slot) return s.equip[slot] end
    env.UnitGUID=function() return "Player-1-AAA" end; env.UnitName=function() return "Thalyss" end
    env.UnitClass=function() return "Sacerdote","PRIEST" end; env.UnitLevel=function() return 80 end
    env.GetNormalizedRealmName=function() return "Azralon" end
    env.GetGuildInfo=function() if s.noGuild then return nil end; return "Casa Nerd" end
    env.GetNumGuildBankTabs=function() return #s.guildTabs end
    env.GetGuildBankTabInfo=function(tab) local g=s.guildTabs[tab]; return "Aba "..tab,"icone",g.viewable end
    env.QueryGuildBankTab=function(tab) s.queries[#s.queries+1]=tab end
    -- 0.32.0: aba que a janela da Blizzard mostra (GetCurrentGuildBankTab) e a troca dela.
    s.guildCur=1
    env.GetCurrentGuildBankTab=function() return s.guildCur end
    env.SetCurrentGuildBankTab=function(tab) s.guildCur=tab end
    env.QueryGuildBankLog=function() s.logQueries=s.logQueries+1; error("registro de transações não pode ser pedido") end
    env.GetGuildBankItemLink=function(tab,slot) local e=s.guildTabs[tab].items[slot]; return e and e[1] end
    env.GetGuildBankItemInfo=function(tab,slot) local e=s.guildTabs[tab].items[slot]; if e then return "tex",e[2] end end
    env.GetServerTime=function() return s.server or 1800000000 end
    env.date=os.date; env.debugprofilestop=function() return os.clock()*1000 end
    env.C_Item=env.C_Item or {}
    local C=env.C_Item
    C.GetItemInfo=function(value)
        local id=tonumber(tostring(value):match("item:(%d+)"))
        local d=ITEMS[id]
        if not d or s.pendingIDs[id] then return nil end
        return d[1],value,d[2],d[8] or 1,d[8] and 70 or 0,"t","s",1,"",132889,0,d[3],d[4],d[6],d[5],nil,d[3]==7
    end
    C.GetDetailedItemLevelInfo=function(value) local id=tonumber(tostring(value):match("item:(%d+)")); return ITEMS[id] and ITEMS[id][8] end
    C.RequestLoadItemDataByID=function(id) s.loads[#s.loads+1]=id end
    C.GetItemClassInfo=function(classID) return ({[7]="Material",[4]="Armadura",[2]="Arma",[15]="Diversos"})[classID] end
    C.GetItemSubClassInfo=function(classID,sub) for _,d in pairs(ITEMS) do if d[3]==classID and d[4]==sub then return d[7] end end end
    C.GetItemIconByID=function() return 132889 end
    C.IsBoundToAccountUntilEquip=function() return false end
    C.IsBound=function() return true end
    s.postCalls={}
    env.TooltipDataProcessor={AddTooltipPostCall=function(kind,fn) s.postCalls[#s.postCalls+1]={kind=kind,fn=fn} end}
    env.GameTooltip.SetHyperlink=function(_,value) s.tipLink=value end
    env.UISpecialFrames=env.UISpecialFrames or {}
    -- Base da conta e módulos.
    local A=s.n.AccountInventory
    s.store=A.Open(nil)
    t.loadModule("Integration/AccountInventory.lua",s.n,env)
    t.loadModule("Integration/AccountItems.lua",s.n,env)
    -- 0.53.0: a janela é Bolsas e profissões (abas Bolsas e Itens); AccountItemsUI é a fachada dela.
    -- O kit das janelas da conta (Window.AccountControls) mora em EconomyWindow.lua, que vem antes no TOC.
    env.next=env.next or next
    t.loadModule("Integration/Economy.lua",s.n,env)
    t.loadModule("Integration/EconomyWindow.lua",s.n,env)
    t.loadModule("Integration/BagButtons.lua",s.n,env)
    t.loadModule("Integration/Professions.lua",s.n,env)
    t.loadModule("Integration/ProfessionsView.lua",s.n,env)
    if not s.n.Dwell then t.loadModule("Interface/Dwell.lua",s.n,env) end
    t.loadModule("Integration/BagsWindow.lua",s.n,env)
    s.inv,s.items=s.n.AccountInventoryAPI,s.n.AccountItemsUI
    s.inv.Initialize({Store=s.store,Settings=s.settings})
    s.n.ProfessionsAPI.Initialize(s.store)
    s.invFrames=#s.r.frames
    s.items.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    -- O quadro de eventos do inventário da conta: o último com BAG_UPDATE_DELAYED antes da janela de bolsas (que também escuta).
    for i=1,s.invFrames do local f=s.r.frames[i]; if f.scripts.OnEvent and f.events and f.events.BAG_UPDATE_DELAYED then s.invEvents=f end end
    function s.inventoryEvent(event,...)
        s.invEvents.scripts.OnEvent(s.invEvents,event,...)
        if s.r.drain then s.r.drain() end
    end
    if options.enter~=false then s.inventoryEvent("PLAYER_ENTERING_WORLD") end
    return s
end
t.configuration.accountScene=scene

local function holders(s,itemID)
    local out={}
    for _,h in ipairs(s.inv.Holders(itemID)) do out[#out+1]=s.inv.Where(h)..": "..h.count end
    table.sort(out)
    return table.concat(out," | ")
end

test("itens da conta: fotos das bolsas, equipado, banco, Bando de Guerra e guilda, só leitura",function()
    local s=scene()
    -- Bolsas (pilhas iguais somam; vinculado no momento da foto) e equipado ao entrar.
    local me=s.store.Character("Player-1-AAA")
    equal(me.name,"Thalyss"); equal(me.realm,"Azralon"); equal(me.guild,"Casa Nerd-Azralon")
    equal(holders(s,2589),"Thalyss, bolsas: 15 | Thalyss, bolsas: 20")
    equal(holders(s,222730),"Thalyss, bolsa de reagentes: 12")
    equal(holders(s,19019),"Thalyss, equipado: 1")
    -- Banco do personagem e do Bando de Guerra: só com o banco aberto.
    equal(holders(s,210796),"Thalyss, bolsas: 5")
    s.bankOpen=true; s.inventoryEvent("BANKFRAME_OPENED")
    equal(holders(s,210796),"Bando de Guerra, aba 1: 120 | Thalyss, banco, aba 1: 40 | Thalyss, bolsas: 5")
    -- Mudança com o banco aberto: nova foto; banco fechado: a foto fica, com "visto em".
    s.bank[6]={{link(210796),10}}; s.inventoryEvent("PLAYERBANKSLOTS_CHANGED",1)
    assert(holders(s,210796):find("banco, aba 1: 10",1,true))
    s.inventoryEvent("BANKFRAME_CLOSED"); s.bankOpen=false
    s.bank[6]={}; s.inventoryEvent("BAG_UPDATE_DELAYED")
    assert(holders(s,210796):find("banco, aba 1: 10",1,true),"foto do banco perdida com o banco fechado")
    local h=s.inv.Holders(210796)[1]; equal(s.inv.Live(h),h.place=="bags")
    -- Guilda (0.32.0): na abertura, nenhuma consulta do NerdWow; a leitura é passiva, da aba que a janela mostra, quando a
    -- resposta dela chega (a consulta é a da Blizzard). O registro de transações nunca é pedido.
    s.inventoryEvent("GUILDBANKFRAME_OPENED")
    equal(#s.queries,0)
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    assert(holders(s,222730):find("Casa Nerd (guilda), aba 1: 200",1,true),holders(s,222730))
    equal(holders(s,19019):find("aba 3",1,true),nil)
    -- O jogador clica na aba 3 (a Blizzard consulta) e ela entra; a aba que o posto não vê nunca entra.
    s.guildCur=3; s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    assert(holders(s,19019):find("aba 3: 1",1,true))
    equal(holders(s,2589):find("999",1,true),nil)
    equal(#s.queries,0); equal(s.logQueries,0)
    -- Visto em por lugar; custo das fotos medido.
    assert(s.store.Seen("warband","warband")); assert(s.inv.Perf().scans>=4)
    -- Nada de nome de outro jogador no que é salvo; só o personagem e a guilda do jogador.
    local saved=t.serialize(s.store.Root())
    assert(saved:find("Thalyss",1,true) and saved:find("Casa Nerd",1,true))
end)

test("itens da conta: combate espera, item sem dados entra quando chega e dica com Na conta",function()
    local s=scene(1920,1080,{pending={[2589]=true}})
    -- Em combate: a foto espera o fim dele.
    s.inventoryEvent("PLAYER_REGEN_DISABLED"); s.bags[0][1]={link(2589),99}; s.inventoryEvent("BAG_UPDATE_DELAYED")
    assert(not holders(s,2589):find("99",1,true),"foto em combate")
    s.inventoryEvent("PLAYER_REGEN_ENABLED")
    assert(holders(s,2589):find("99",1,true),"foto não feita ao sair do combate")
    -- Item fora do cache: pedido ao jogo e marcado pendente; a busca não trava e o item entra quando os dados chegam.
    local S=s.n.ItemSearch
    local rows,pending=S.Run(S.Parse("tecido",s.inv.Vocab()),s.inv.Groups())
    equal(pending,1); assert(#s.loads>=1)
    s.pendingIDs={}; s.inventoryEvent("ITEM_DATA_LOAD_RESULT",2589,true)
    rows,pending=S.Run(S.Parse("tecido",s.inv.Vocab()),s.inv.Groups())
    equal(pending,0); local names={}; for _,r in ipairs(rows) do names[#names+1]=r.item.name end; table.sort(names)
    equal(table.concat(names,","),"Fio Ondulante,Tecido de Linho")
    -- Dica: pós-chamada do processador (sem tocar em frame seguro); total e quem tem; opção desligada e dica proibida.
    equal(#s.postCalls,1); equal(s.postCalls[1].kind,0)
    local lines={}
    local tip={AddLine=function(_,text) lines[#lines+1]=text end,IsForbidden=function() return false end}
    s.postCalls[1].fn(tip,{id=2589})
    equal(lines[2],"Na conta: 114"); assert(lines[3]:find("Thalyss, bolsas",1,true))
    lines={}; assert(s.settings.Set("invTooltip",false)); s.postCalls[1].fn(tip,{id=2589}); equal(#lines,0)
    assert(s.settings.Set("invTooltip",true)); tip.IsForbidden=function() return true end; s.postCalls[1].fn(tip,{id=2589}); equal(#lines,0)
end)

local function fixtureScene(width,height)
    local s=scene(width,height)
    local store=s.n.SelfTestFixtures.InventoryStore(1800000000)
    local data=s.n.SelfTestFixtures.Inventory()
    s.inv.UseStoreForTest(store,data.info)
    return s,data
end
t.configuration.accountFixtureScene=fixtureScene

local function bagsFixture(s)
    local data=s.n.SelfTestFixtures.Bags()
    s.n.BagsWindowUI.UseFixture(data)
    return data
end
local function names(rows)
    local out={}; for _,r in ipairs(rows or {}) do out[#out+1]=(r.item.name or "?").."="..r.total end
    return table.concat(out,"|")
end

test("bolsas e profissões: aba Itens pela fachada, busca composta, erro claro e Em breve desligado",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    -- A fachada (atalho e cantos) abre a aba Itens da mesma janela.
    assert(s.items.Toggle(true)); local surface=W.Surface()
    equal(surface.shown,true); equal(surface.tab,"items"); equal(surface.layoutDone,true)
    assert(#surface.rows>10,"itens do exemplo: "..#surface.rows)
    -- Busca composta: alfaiataria fora do Bando de Guerra (o mesmo valor que o autoteste espera em items_query).
    W.Query("prof:alfaiataria -lugar:bando")
    t.bagsItemsQuery=names(W.Surface().rows)
    equal(t.bagsItemsQuery,"Fio Ondulante (exemplo)=212|Fragmento Volátil (exemplo)=12|Tecido de Lã=320|Tecido de Linho=90|Tecido de Seda=80")
    -- Erro de sintaxe: estado de erro, sem linhas e sem erro de Lua.
    W.Query("(tecido"); surface=W.Surface()
    assert(surface.error~=nil,"parêntese aberto sem erro"); equal(#surface.rows,0)
    -- Filtros que dependem de partes que ainda não existem: desligados com "Em breve".
    W.Query(""); local soon=0
    for _,b in ipairs(W.Surface().controls or {}) do
        if b.accountDisabled and type(b.description)=="string" and b.description:find("Em breve",1,true) then soon=soon+1 end
    end
    assert(soon>=1,soon.." filtros em breve")
    -- Esc fecha; nenhuma falha registrada.
    local root=W.Surface().root
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(W.Surface().shown,false)
    for _,entry in ipairs(s.records or {}) do assert(entry.code~="bags_window_failed",entry.message) end
    W.UseFixture(nil)
    equal(data.me.name,"Lunaris")
end)

test("profissões: receitas virtuais, Arcanita, filtros e estado lembrado",function()
    local s=scene(3440,1440)
    local W=s.n.BagsWindowUI
    local fixture=s.n.SelfTestFixtures.ProfessionBags()
    W.UseFixture(fixture)
    assert(W.Toggle(true,"professions"))
    local surface=W.Surface()
    equal(surface.tab,"professions"); equal(surface.professionModel.count,13)
    equal(surface.professions.entry.id,17187)
    equal(surface.professions.entry.craftable,4)
    equal(surface.professions.entry.own,0)
    assert(surface.professionModel.usage[12359])
    W.Query("prof:alquimia criavel"); equal(W.Surface().professions.total,1)
    W.Query(""); W.Scroll(1); local saved=W.SaveState()
    equal(saved.tab,"professions"); equal(saved.profRecipe,fixture.profSelected)
    W.SetTab("items")
    local demand=0
    for _,b in ipairs(W.Surface().controls) do if b.description and b.description:find("Em falta",1,true) and not b.accountDisabled then demand=demand+1 end end
    assert(demand>0,"filtro Em falta desligado")
    W.SetTab("professions"); equal(W.Surface().professions.selected,fixture.profSelected)
    W.SetTab("bags"); W.Render(); W.SetTab("professions")
    for _,entry in ipairs(s.records or {}) do assert(entry.code~="bags_window_failed",entry.message) end
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.59.1 (idle_budget em profissoes_lista, 85%, na 0.59.0): reabrir a janela já em outra aba posiciona a pílula da aba
-- direto, sem OnUpdate; só a troca de aba com a janela visível anima, e a animação termina sozinha.
test("profissões: reabrir em outra aba não anima a pílula; trocar de aba anima e termina",function()
    local s=scene(3440,1440)
    local W=s.n.BagsWindowUI
    W.UseFixture(s.n.SelfTestFixtures.ProfessionBags())
    assert(s.settings.Set("reduceMotion",false))
    assert(W.Toggle(true,"items"))
    local ink
    for _,f in ipairs(s.r.frames) do if f.paint and f.target and f.scripts and f.scripts.OnHide then ink=f end end
    assert(ink,"pílula da aba ausente")
    W.Toggle(false)
    -- O jogo chama o OnHide dos filhos quando a janela some; o simulador não propaga.
    if ink.scripts.OnHide then ink.scripts.OnHide(ink) end
    assert(W.Toggle(true,"professions"))
    equal(ink.scripts.OnUpdate,nil)
    W.SetTab("items")
    local step=assert(ink.scripts.OnUpdate,"a troca de aba visível deveria animar")
    for _=1,20 do if ink.scripts.OnUpdate then step(ink,.016) end end
    equal(ink.scripts.OnUpdate,nil)
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.56.2: ícones de item em Profissões (reagentes, cabeçalho de profissão na lista e perícias) seguem a regra das linhas
-- do kit: moldura a h*.12 da borda e o texto pelo menos Kit.ROW_ICON_GAP × h depois do ícone, nos três tamanhos.
test("profissões: ícones de reagente e de profissão com o vão das linhas do kit até o texto",function()
    local s=scene(3440,1440)
    local W=s.n.BagsWindowUI
    local gap=s.n.Window.Kit.ROW_ICON_GAP
    local fixture=s.n.SelfTestFixtures.ProfessionBags()
    W.UseFixture(fixture)
    for _,size in ipairs({85,100,130}) do
        assert(s.settings.Set("textSize",size))
        W.Toggle(false); assert(W.Toggle(true,"professions"))
        local checked=0
        for _,b in ipairs(W.Surface().controls or {}) do
            if b.accountItemIcon and b.shown~=false then
                local icon,label=b.icon.points[1],b.label.points[1]
                local h=b.height
                local iconRight=icon[4]+b.icon.width
                assert(label[4]-iconRight>=gap*h-1e-6,string.format("%d%%: %s encosta no ícone (vão %.2f, mínimo %.2f)",
                    size,tostring(b.description),label[4]-iconRight,gap*h))
                assert(icon[4]>=.12*h-1e-6,"ícone colado na borda")
                checked=checked+1
            end
        end
        assert(checked>=2,size.."%: só "..checked.." ícones de item conferidos")
    end
    W.Toggle(false); W.UseFixture(nil)
end)
test("profissões: coleta própria em lote, rejeita livro de terceiros e rastreio por clique",function()
    local s=scene(1920,1080)
    local n,env=s.n,s.r.env
    env.coroutine=coroutine
    local linked=true
    local rank=42
    local scans,tracks=0,0
    local tracked={}
    env.GetProfessions=function() return 1,nil,nil,nil,nil end
    env.GetProfessionInfo=function() return "Alquimia",132926,rank,100,0,0,171 end
    env.C_TradeSkillUI={
        IsTradeSkillLinked=function() return linked end,IsTradeSkillGuild=function() return false end,
        GetBaseProfessionInfo=function() return {professionID=171} end,
        GetAllRecipeIDs=function() scans=scans+1; return {17187,17188} end,
        GetRecipeInfo=function(id) return {learned=id==17187} end,
        GetProfessionInfoByRecipeID=function() return {professionID=171,skillLevel=42,maxSkillLevel=100} end,
        GetRecipeSchematic=function() return {outputItemID=12360,reagentSlotSchematics={{required=true,quantityRequired=1,reagents={{itemID=12359}}}}} end,
        GetRecipesTracked=function() return tracked end,
        SetRecipeTracked=function(id,on,recraft) equal(recraft,false); tracks=tracks+1; tracked=on and {id} or {} end,
    }
    n.ProfessionsAPI.Initialize(s.store)
    local events
    for _,f in ipairs(s.r.frames) do if f.events and f.events.TRADE_SKILL_SHOW then events=f end end
    local function fire(name)
        events.scripts.OnEvent(events,name)
        if s.r.drain then s.r.drain() end
    end
    fire("PLAYER_ENTERING_WORLD"); fire("TRADE_SKILL_SHOW"); equal(scans,0)
    linked=false; fire("TRADE_SKILL_LIST_UPDATE"); equal(scans,1)
    fire("TRADE_SKILL_LIST_UPDATE"); equal(scans,1)
    equal(n.ProfessionsAPI.Count(),2); equal(tracks,0)
    assert(n.ProfessionsAPI.Track({guid="Player-1-AAA",id=17187,tracked=false})); equal(tracks,1)
    assert(not n.ProfessionsAPI.Track({guid="Player-2-OTHER",id=17187,tracked=false})); equal(tracks,1)
    local snapshot=s.store.ProfessionData()
    equal(n.Professions.DecodeIDs(snapshot.characters[1].tracked)[17187],true)
    local W=n.BagsWindowUI
    assert(W.Toggle(true,"items"))
    if s.r.drain then s.r.drain() end
    assert(W.Surface().professionModel,t.serialize(s.records))
    local refreshes=W.Surface().refreshes
    rank=43; fire("SKILL_LINES_CHANGED")
    equal(W.Surface().refreshes,refreshes)
    assert(n.ProfessionsAPI.Track({guid="Player-1-AAA",id=17187,tracked=true}))
    if s.r.drain then s.r.drain() end
    assert(W.Surface().refreshes>refreshes,"a demanda alterada deve atualizar Itens")
    W.Toggle(false)
    fire("TRADE_SKILL_CLOSE")
end)
test("profissões: cache compacto, alternativas e demanda agregada sem contar duas vezes",function()
    local n=t.core(); local P=n.Professions
    local slots={{ids={1,2},need=2},{ids={2},need=2}}
    local encoded=P.EncodeDescriptor({output=3,slots=slots})
    local descriptor=P.DecodeDescriptor(encoded)
    equal(P.Craftable(descriptor,{[1]=2,[2]=2}),1)
    equal(P.Craftable(descriptor,{[2]=3}),0)
    equal(P.Craftable(P.DecodeDescriptor(P.EncodeDescriptor({incomplete=true,slots=slots})),{[1]=100,[2]=100}),nil)
    local store,root=n.AccountInventory.Open({})
    store.SetCharacter("Player-1-AAA",{name="Exemplo"},1)
    store.SetProfessionMetadata("Player-1-AAA",{[171]={base=171,rank=50,max=100,kind=1}})
    assert(store.RecordProfession("Player-1-AAA",171,{[171]={base=171,rank=50,max=100,kind=1,recipes=P.EncodeIDs({[42]=true,[43]=false})}},{[42]=encoded}))
    assert(store.SetProfessionTracked("Player-1-AAA",P.EncodeIDs({[42]=true})))
    local snapshot=store.ProfessionData()
    equal(P.DecodeIDs(snapshot.characters[1].groups[171].recipes)[43],false)
    local model=P.Build(snapshot,{{owner="Player-1-AAA",kind="char",place="bags",item="2",count=3}},function(id) return {name=tostring(id)} end,
        function(id) return {name=tostring(id)} end,function() return {name="Alquimia"} end)
    equal(model.count,2); equal(model.tracked,1); equal(model.missing,1)
    assert(#t.serialize(root)<2500)
end)
test("bolsas e profissões: quatro modos da aba Bolsas, lixo só com vendedor e combate sem reancorar",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    for _,mode in ipairs({"bag","one","cat","exp"}) do
        assert(s.settings.Set("bagView",mode))
        assert(W.Toggle(true,"bags")); W.SetPlace("bags",data.me.guid)
        local surface=W.Surface()
        equal(surface.tab,"bags")
        local layout=surface.layouts and surface.layouts[1] or {}
        local sections=#(layout.sections or {})
        if mode=="one" then equal(sections,1,"bolsa única") else assert(sections>1,mode..": "..sections.." seções") end
        local sum=surface.summary
        equal(sum.used,26); equal(sum.capacity,84); equal(sum.junk.stacks,2)
        -- Dados fictícios: só consulta, nunca casas seguras.
        equal(surface.secure,false)
    end
    -- Vender lixo: com o vendedor fechado, só a nota (quanto renderia e quantos espaços libera), sem botão.
    local function sellButton()
        for _,c in ipairs(W.Surface().controls or {}) do
            if type(c.description)=="string" and c.description:find("Vender lixo",1,true) and c:IsShown() then return c end
        end
    end
    equal(sellButton(),nil,"Vender lixo sem vendedor")
    assert(W.Surface().summary.junk.value>0,"valor do lixo")
    -- Com o vendedor aberto, o botão aparece; o clique na fixture não vende nada.
    data.merchant=true; assert(s.settings.Set("bagView","bag")); W.SetPlace("bags",data.me.guid)
    local sell=sellButton()
    if sell then sell.action() end
    data.merchant=false; W.SetPlace("bags",data.me.guid)
    -- Combate simulado: fechar e abrir só mostram e escondem; nada de layout novo até o fim dele.
    local before=s.n.BagButtons.Placements()
    W.SimulateCombatForTest(true)
    assert(W.Toggle(false)); equal(W.Surface().shown,false)
    assert(W.Toggle(true)); equal(W.Surface().shown,true)
    equal(W.SetTab("items"),false,"troca de aba em combate")
    equal(s.n.BagButtons.Placements(),before,"casas reancoradas em combate")
    W.SimulateCombatForTest(false)
    assert(W.SetTab("items"))
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.56.2: Por bolsa (e os outros modos) com a janela reduzida: o corpo vira tela rolável mais alta que o visível. A grade
-- termina dentro da parte visível e a rolagem máxima cobre todo o conteúdo, então o fim da rolagem mostra a última bolsa
-- inteira. Antes, a grade media a tela inteira do corpo e o fim dela ficava abaixo do visível.
test("bolsas: a grade termina na parte visível do corpo e o fim da rolagem mostra a última bolsa, nos três tamanhos",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    local overflowed=0
    for _,size in ipairs({85,100,130}) do
        assert(s.settings.Set("textSize",size))
        for _,sized in ipairs({false,true}) do
            local layout=s.profiles.Pieces()
            layout.accountItems=sized and {w=1,h=1} or nil
            s.profiles.SetPieces(layout)
            for _,mode in ipairs({"bag","one","cat","exp"}) do
                assert(s.settings.Set("bagView",mode))
                W.Toggle(false); assert(W.Toggle(true,"bags")); W.SetPlace("bags",data.me.guid)
                local surface=W.Surface()
                local view=surface.window.bodyView
                local grid=surface.grid
                local label=size.."% "..mode..(sized and " reduzida" or " padrão")
                assert(view and grid and grid.points and grid.points[1],label..": sem grade")
                local gridTop=-grid.points[1][5]
                local gridBottom=gridTop+grid.height
                local canvas=surface.window.body.height
                -- A grade cabe na tela do corpo; cabe na parte visível de uma vez, ou inteira com a página rolada até ela;
                -- e nunca é mais baixa que a bolsa mais alta (salvo quando nem a tela do corpo comporta).
                assert(gridBottom<=canvas+1e-6,string.format("%s: grade até %.1f, corpo até %.1f",label,gridBottom,canvas))
                assert(gridBottom<=view.height+1e-6 or grid.height<=view.height+1e-6,
                    string.format("%s: grade de %.1f (até %.1f) não cabe no visível de %.1f",label,grid.height,gridBottom,view.height))
                assert(grid.height>=math.min(surface.gridTallest,view.height-2,canvas-gridTop)-1e-6,
                    string.format("%s: grade de %.1f mais baixa que a bolsa mais alta (%.1f)",label,grid.height,surface.gridTallest))
                equal(surface.scrollMax,math.max(0,surface.contentHeight-grid.height),label..": rolagem máxima")
                if surface.window.canvasOverflow>0 then overflowed=overflowed+1 end
                W.Scroll(1e9); equal(W.Surface().scroll,surface.scrollMax,label..": fim da rolagem")
                W.Scroll(-1e9)
            end
        end
    end
    assert(overflowed>0,"nenhum caso com o corpo maior que a janela: o cenário não exercita o defeito")
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.56.3: bolsa mais alta que a parte visível (130% na janela mínima): enquanto as casas de uma seção ocupam o alto da
-- grade e o título dela já saiu por cima, o título fica no cabeçalho fixo; com o título à vista, o cabeçalho some.
test("bolsas: cabeçalho fixo mostra a seção do alto da grade enquanto ela rola, também em combate",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    assert(s.settings.Set("textSize",130)); assert(s.settings.Set("bagView","bag"))
    local layout=s.profiles.Pieces(); layout.accountItems={w=1,h=1}; s.profiles.SetPieces(layout)
    W.Toggle(false); assert(W.Toggle(true,"bags")); W.SetPlace("bags",data.me.guid)
    local surface=W.Surface()
    local stick=surface.stick
    assert(stick,"sem cabeçalho fixo")
    equal(stick:IsShown(),false,"cabeçalho fixo no início da rolagem")
    local sections=surface.sections
    assert(#sections>1,"Por bolsa sem seções")
    local tall
    for _,section in ipairs(sections) do
        if section.bottom-section.top>surface.grid.height then tall=section end
    end
    assert(tall,"nenhuma bolsa mais alta que a grade: o cenário não exercita o cabeçalho fixo")
    local stuckSeen,steps,tailSeen=0,0,0
    for _,combat in ipairs({false,true}) do
        W.SimulateCombatForTest(combat)
        W.Scroll(-1e9)
        repeat
            local now=W.Surface()
            local scroll=now.scroll
            local current
            for _,section in ipairs(sections) do if section.top<=scroll+.5 and section.bottom>scroll then current=section end end
            local hidden=current and current.top<scroll-.5
            local label=string.format("%s rolagem %.1f",combat and "combate" or "fora de combate",scroll)
            if stick:IsShown() then
                stuckSeen=stuckSeen+1
                assert(current and hidden,label..": cabeçalho fixo com o título da seção à vista")
                equal(stick.label:GetText(),current.label:GetText(),label..": título do cabeçalho fixo")
                -- 0.58.0: na última faixa da seção, mais baixa que o cabeçalho, o fixo sobe junto (o recorte corta o resto).
                local headH=stick.height
                local pushed=math.min(0,current.bottom-scroll-headH)
                if pushed<0 then tailSeen=tailSeen+1 end
                assert(math.abs(math.abs(stick.points[1][5])-math.abs(pushed))<1e-6,
                    string.format("%s: cabeçalho fixo em %.2f, esperado %.2f",label,stick.points[1][5],pushed))
            elseif hidden then
                -- 0.58.0: título escondido sem cabeçalho fixo só se a seção já saiu (bags_sticky_header em 475 de 475).
                assert(current.bottom<=scroll+.5,label..": título escondido sem cabeçalho fixo")
            end
            local before=scroll
            W.Scroll(1)
            steps=steps+1
        until W.Surface().scroll==before or steps>2000
    end
    W.SimulateCombatForTest(false)
    assert(stuckSeen>0,"o cabeçalho fixo nunca apareceu")
    assert(tailSeen>0,"nenhuma rolagem na última faixa de uma seção: o cenário não exercita o empurrão")
    W.Scroll(1e9)
    local finalSurface=W.Surface()
    -- Fim da rolagem: a seção do alto tem o título à vista (no lugar ou no fixo), também quando sobra só um pedaço dela.
    local scroll=finalSurface.scroll
    for _,section in ipairs(sections) do
        if section.top<scroll-.5 and section.bottom>scroll+.5 then
            equal(stick:IsShown(),true,string.format("fim da rolagem (%.1f) sem o título de %s",scroll,section.label:GetText()))
            equal(stick.label:GetText(),section.label:GetText())
        end
    end
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.59.2: espaço de referência embaixo. No uso normal o canto direito fica acima da barra de micro menu e bolsas da
-- Blizzard (e a base das janelas da conta vai até ele); com a camada do autoteste, base fixa a 3,43u da borda de baixo,
-- a das referências aprovadas, seja qual for a barra do jogador.
test("canto direito e janelas da conta: barra da Blizzard no uso normal, base fixa de referência no autoteste",function()
    local s=scene(3440,1440)
    local env=s.r.env
    local A,C,W=s.n.AccountItemsUI,s.n.CornersUI,s.n.Window
    local d=s.n.DiagnosticAPI.Dimensions(env.UIParent)
    local w,h=d.viewportWidth,d.viewportHeight
    local u=math.min(w,h*3440/1440)/100
    local scale=env.UIParent:GetEffectiveScale()
    -- Barra com o topo a 6u da base (mais alta que a referência): o canto sobe acima dela.
    local barTop=6*u
    env.MicroButtonAndBagsBar={IsShown=function() return true end,GetTop=function() return barTop end,
        GetEffectiveScale=function() return scale end}
    local corner=assert(C.PlannedRect("right"),"canto direito sem lugar")
    assert(math.abs(corner.top+corner.height-(h-barTop-.3*u))<1e-6,string.format("base do canto %.2f fora da barra",corner.top+corner.height))
    assert(math.abs(A.Area(w,h).bottom-(corner.top-.4*u))<1e-6,"janelas da conta fora do canto")
    -- Autoteste: a barra real não conta; base fixa de referência. Outra barra, mesmo lugar.
    W.UseTestLayer({})
    for _,top in ipairs({6*u,2.9*u}) do
        barTop=top
        corner=assert(C.PlannedRect("right"))
        assert(math.abs(corner.top+corner.height-(h-s.n.Corners.REFERENCE_RIGHT_BOTTOM*u))<1e-6,
            string.format("base de referência do canto %.2f (barra %.2f)",corner.top+corner.height,top))
        assert(math.abs(A.Area(w,h).bottom-(corner.top-.4*u))<1e-6,"janelas da conta fora do canto de referência")
    end
    -- Fim do autoteste: volta a seguir a barra real.
    W.UseTestLayer(nil); barTop=6*u
    corner=assert(C.PlannedRect("right"))
    assert(math.abs(corner.top+corner.height-(h-barTop-.3*u))<1e-6,"o canto não voltou à barra real")
    env.MicroButtonAndBagsBar=nil
end)

-- 0.56.3: o Tamanho do texto muda o minimapa e o canto direito, que se reposicionam no quadro seguinte (C_Timer.After 0).
-- A janela redesenha na mesma hora; a área livre dela já usa o lugar novo das duas peças (PlannedRect), e não o do último
-- desenho delas. Antes, o print saía com o topo e a altura do tamanho anterior (default_size reprovado por 2 a 8 px).
test("janelas da conta: área livre com o minimapa e o canto do Tamanho do texto atual, antes do redesenho deles",function()
    local s=scene(3440,1440)
    local env=s.r.env
    local A=s.n.AccountItemsUI
    local d=s.n.DiagnosticAPI.Dimensions(env.UIParent)
    local w,h=d.viewportWidth,d.viewportHeight
    assert(s.n.MinimapFrameUI.PlannedRect(w,h),"minimapa sem lugar planejado")
    assert(s.n.CornersUI.PlannedRect("right"),"canto direito sem lugar planejado")
    local u=math.min(w,h*3440/1440)/100
    -- O lugar planejado é o mesmo que o redesenho do quadro seguinte usa.
    local queue={}
    local after=env.C_Timer.After
    env.C_Timer.After=function(_,callback) queue[#queue+1]=callback end
    for _,size in ipairs({85,130,100}) do
        assert(s.settings.Set("textSize",size))
        local planned,corner=s.n.MinimapFrameUI.PlannedRect(w,h),s.n.CornersUI.PlannedRect("right")
        assert(#queue>0,size..": o minimapa e os cantos deveriam esperar o quadro seguinte")
        while #queue>0 do table.remove(queue,1)() end
        local drawn,placed=s.n.MinimapFrameUI.Rect(),s.n.CornersUI.Surface().placed.right
        for _,key in ipairs({"left","top","width","height"}) do
            assert(math.abs(planned[key]-drawn[key])<1e-6,size..": minimapa "..key)
            assert(math.abs(corner[key]-placed[key])<1e-6,size..": canto "..key)
        end
    end
    env.C_Timer.After=after
    -- Entre a troca e o redesenho, o último desenho está velho: a área segue o planejado.
    local M,C=s.n.MinimapFrameUI,s.n.CornersUI
    local plannedMinimap,plannedCorner=M.PlannedRect,C.PlannedRect
    M.PlannedRect=function() return {left=w-300,top=10,width=280,height=320} end
    C.PlannedRect=function() return {left=w-400,top=h-200,width=380,height=150} end
    local area=A.Area(w,h)
    assert(math.abs(area.top-(10+320+.4*u))<1e-6,string.format("topo %.2f: não veio do minimapa planejado",area.top))
    assert(math.abs(area.bottom-(h-200-.4*u))<1e-6,string.format("base %.2f: não veio do canto planejado",area.bottom))
    A.UseReference(true)
    local reference=M.ReferenceRect(w,h)
    local referenceArea=A.Area(w,h)
    assert(math.abs(referenceArea.top-(reference.top+reference.height+.4*u))<1e-6,"o rastreador real alterou a altura de referência")
    A.UseReference(false)
    -- Peça desligada (false): o minimapa da Blizzard e nenhum canto, como antes.
    M.PlannedRect=function() return false end
    C.PlannedRect=function() return false end
    area=A.Area(w,h)
    equal(area.bottom,h,"canto desligado")
    M.PlannedRect,C.PlannedRect=plannedMinimap,plannedCorner
end)

-- 0.56.3: espaço de referência do autoteste. Com ele, a borda esquerda da área livre é a das referências aprovadas, com o
-- chat estreito ou largo; sem ele (uso normal), a área começa depois do chat de verdade.
test("janelas da conta: espaço de referência independente do chat; no uso normal a área segue o chat",function()
    local s=scene(3440,1440)
    local env=s.r.env
    local A=s.n.AccountItemsUI
    local d=s.n.DiagnosticAPI.Dimensions(env.UIParent)
    local w,h=d.viewportWidth,d.viewportHeight
    local u=math.min(w,h*3440/1440)/100
    local chat=env.ChatFrame1
    local right=chat.GetRight
    local function widen(fraction)
        local scale=chat:GetEffectiveScale()/env.UIParent:GetEffectiveScale()
        chat.GetRight=function() return w*fraction/scale end
    end
    local lefts,normal={},{}
    for _,fraction in ipairs({.1,.5}) do
        widen(fraction)
        A.UseReference(true); lefts[#lefts+1]=A.Area(w,h).left
        local p=s.n.Pieces.Place("accountItems",w,h,s.n.FontAPI.Scale(100),{},{})
        lefts[#lefts+1]=p.left; lefts[#lefts+1]=p.width
        A.UseReference(false); normal[#normal+1]=A.Area(w,h).left
    end
    chat.GetRight=right
    equal(A.Reference(),false)
    assert(math.abs(lefts[1]-A.REFERENCE_LEFT*u)<1e-6,string.format("borda da referência %.2f, esperado %.2f",lefts[1],A.REFERENCE_LEFT*u))
    for i=1,3 do assert(math.abs(lefts[i]-lefts[i+3])<1e-6,string.format("referência mudou com o chat: %.2f / %.2f",lefts[i],lefts[i+3])) end
    assert(normal[2]>normal[1]+u,string.format("uso normal não seguiu o chat largo: %.2f / %.2f",normal[1],normal[2]))
    -- 828 px numa tela de 3440 px: a borda das cenas *_maximo aprovadas.
    local px=lefts[1]*3440/w
    assert(math.abs(px-828)<.5,string.format("borda da referência em %.2f px físicos",px))
end)

test("bolsas e profissões: milhares de itens na aba Itens rolam sem criar quadros e sem travar",function()
    local s=scene()
    local A=s.n.AccountInventory
    local store=A.Open(nil)
    local info={}
    for c=1,10 do
        local guid="G-"..c
        store.SetCharacter(guid,{name="Personagem"..c,realm="Exemplo",level=80},1)
        local list={}
        for i=1,400 do
            local key=tostring(100000+c*1000+i)
            info[key]={itemID=100000+c*1000+i,name="Item "..c.."-"..i,quality=i%5,classID=7,subclassID=5,className="Material",subclassName="Tecido",expansion=i%12,icon=132889}
            list[#list+1]={item=key,count=i}
        end
        store.SetTab(guid,"bags",1,list,1)
    end
    s.inv.UseStoreForTest(store,info)
    local started=os.clock()
    assert(s.items.Toggle(true))
    local open=os.clock()-started
    local W=s.n.BagsWindowUI
    local surface=W.Surface()
    equal(#surface.rows,4000)
    local frames=#s.r.frames
    -- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa"): o cliente roda Lua 5.1 interpretado; a medida desliga o JIT do
    -- LuaJIT para ficar perto dele. Sete rodadas de 40 passos da roda (7 linhas cada), com o coletor de lixo parado
    -- durante cada rodada (o custo dele depende da memória das outras cenas da suíte, não da bolsa); a memória alocada
    -- por passo fica medida à parte. Vale a mediana das rodadas (uma rodada lenta pela carga da máquina não reprova).
    -- Meta: menos de 2 ms por passo.
    -- 0.58.0: com a máquina carregada (outro programa ocupando a CPU durante a suíte), a mediana das sete rodadas chegou a
    -- 2,15–2,37 ms, e 1,5–1,8 ms com o teste sozinho. A medida passa a ter até três lotes de sete rodadas e vale a menor
    -- mediana entre eles (o mesmo limite de 2 ms): uma carga passageira precisa durar os três lotes para reprovar, e uma
    -- regressão real (todo lote acima do limite) continua reprovando.
    local jitOn=jit and jit.status and jit.status()
    if jit then jit.off() end
    local scroll,allocated,batches=nil,{},0
    for _=1,3 do
        batches=batches+1
        local rounds={}
        for _=1,7 do
            collectgarbage("collect"); collectgarbage("stop")
            local memory=collectgarbage("count")
            started=os.clock()
            for _=1,40 do W.Scroll(7) end
            rounds[#rounds+1]=(os.clock()-started)/40
            allocated[#allocated+1]=(collectgarbage("count")-memory)/40
            collectgarbage("restart")
            W.Scroll(-1e6)
        end
        local median=t.percentile(rounds,.5)
        scroll=scroll and math.min(scroll,median) or median
        if scroll*1000<2 then break end
    end
    if jit and jitOn then jit.on() end
    t.accountScrollBatches=batches
    t.accountAllocKB=t.percentile(allocated,.5)
    equal(#s.r.frames,frames,"quadros criados ao rolar")
    assert(scroll*1000<2,string.format("rolagem da aba Itens: %.2f ms por passo (meta: menos de 2 ms)",scroll*1000))
    -- A roda só rola: a seleção fica onde estava. As setas movem a seleção.
    local before=W.Surface().selected
    local controls=W.Surface().controls
    local count=#controls
    local detail=controls[count]
    local action=detail.action
    W.Scroll(7); equal(W.Surface().selected,before,"a roda mudou a seleção")
    local moved=W.Surface()
    equal(#moved.controls,count)
    equal(moved.controls[count],detail)
    equal(detail.action,action,"a roda refez os controles do painel de detalhes")
    for i,button in ipairs(moved.controls) do equal(button.index,i) end
    local visible=0
    for _,row in ipairs(moved.controls) do
        if row.row then
            visible=visible+1
            assert(row.description:find(moved.rows[moved.offset+visible].item.name,1,true))
        end
    end
    equal(visible,moved.visible)
    local root=W.Surface().root
    root.scripts.OnKeyDown(root,"DOWN"); equal(W.Surface().selected,before+1,"seta para baixo")
    started=os.clock(); W.Query("q:raro -item 1-"); local query=os.clock()-started
    t.accountPerf={items=4000,openMs=open*1000,scrollMs=scroll*1000,queryMs=query*1000,frames=surface.visible or 0}
end)

test("esquecer personagem pelas Configurações tira só ele, com confirmação",function()
    local s=fixtureScene()
    local store=s.inv.Store()
    local before=#store.Characters()
    s.inv.Forget("Player-0000-EXEMPLO3")
    equal(#store.Characters(),before-1)
    for _,h in ipairs(s.inv.Holders(4306)) do assert(h.owner~="Player-0000-EXEMPLO3") end
    -- A opção existe no capítulo Bolsa com confirmação.
    local option=s.n.ConfigurationCatalog.Option("bag","invForget")
    equal(option.confirm,"inventoryForget"); equal(option.action,"inventory.forget")
    equal(s.n.Text.configConfirmTitles.inventoryForget,"Esquecer este personagem?")
    -- Fotos reais durante o autoteste vão para a base da conta, nunca para a de exemplo.
    s.bags[0][1]={link(2589),7}; s.inventoryEvent("BAG_UPDATE_DELAYED")
    equal(store.Character("Player-1-AAA"),nil)
    assert(s.store.Character("Player-1-AAA"),"foto real fora da base da conta")
    s.inv.UseStoreForTest(nil); assert(holders(s,2589):find(": 7",1,true),holders(s,2589))
end)

-- 0.32.0: defeito real da 0.30.0: o servidor não respondeu às consultas do NerdWow e a foto da guilda foi gravada com as 7
-- abas vazias, e a janela da Blizzard ficou vazia. Cenário com o relógio simulado e uma janela da guilda visível.
local function guildScene()
    local s=scene()
    local env=s.r.env
    env.debugprofilestop=function() return s.r.now*1000 end
    env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    env.GuildBankFrame={mode="bank",IsVisible=function() return s.guildWindow~=false end}
    s.n.SentinelAPI=s.n.SentinelAPI or {}
    s.windows={}
    s.n.SentinelAPI.GuildWindow=function(summary) s.windows[#s.windows+1]=summary end
    s.inventoryEvent("GUILDBANKFRAME_OPENED")
    return s
end
test("banco da guilda: erro ao consultar não é falta de resposta",function()
    local s=guildScene()
    s.r.env.QueryGuildBankTab=function() error("falha local") end
    equal(s.inv.GuildShow(1),false)
    equal(s.inv.LastGuildEmpty(),"query")
end)
test("banco da guilda: clique com ícones e links completos sem novo evento de espaços",function()
    local s=guildScene()
    s.guildCur=3
    local tab={Button={}}
    s.r.env.GuildBankTab3=tab
    s.r.env.GetMouseFoci=function() return {tab.Button} end
    s.inventoryEvent("GLOBAL_MOUSE_UP","LeftButton")
    s.r.advance(1)
    assert(s.inv.GuildTabConfirmed(3))
    equal(#s.queries,0)
end)
test("banco da guilda: a aba visível já chegou e fechar cancela consultas",function()
    local s=guildScene()
    assert(s.inv.GuildSweep(function() end,{assist=true}))
    assert(s.inv.GuildTabConfirmed(1))
    equal(s.queries[1],3)
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.inv.GuildShow(1)
    s.r.advance(40)
    equal(#s.queries,1)
end)
test("banco da guilda: resposta vazia não apaga a foto; só a segunda leitura vazia confirmada grava a aba vazia",function()
    local s=guildScene()
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    assert(holders(s,222730):find("aba 1: 200",1,true))
    -- O servidor responde sem os itens (o que aconteceu às 13h20): a foto fica.
    local saved=s.guildTabs[1].items
    s.guildTabs[1].items={}
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    assert(holders(s,222730):find("aba 1: 200",1,true),"resposta vazia apagou a foto")
    -- Segunda leitura vazia, de outro evento, 2 s depois: o jogo confirmou que a aba está vazia.
    s.r.advance(s.inv.GUILD_CONFIRM_GAP+.1)
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    equal(holders(s,222730),"Thalyss, bolsa de reagentes: 12")
    -- Os itens voltam: a próxima resposta grava de novo.
    s.guildTabs[1].items=saved
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    assert(holders(s,222730):find("aba 1: 200",1,true))
    equal(#s.queries,0)
end)

test("banco da guilda: a abertura não consulta nada e a janela mostra os itens que o NerdWow leu na aba dela",function()
    local s=guildScene()
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    equal(#s.queries,0)
    equal(#s.windows,1)
    local w=s.windows[1]
    equal(w.source,"open"); equal(w.read,2); equal(w.shown,2); equal(w.queries,0)
    -- Leitura guiada (só por pedido, o Organizar): uma aba por vez, com a aba atual trocada como a Blizzard faz, intervalo
    -- mínimo entre as consultas, e a aba que a janela mostrava de volta no fim, com a consulta dela.
    s.guildCur=3
    local done
    local times={}
    local query=s.r.env.QueryGuildBankTab
    s.r.env.QueryGuildBankTab=function(tab) times[#times+1]=s.r.now; query(tab); s.r.after(.3,function() s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED") end) end
    assert(s.inv.GuildSweep(function(ok,why,answered,total) done={ok=ok,why=why,answered=answered,total=total} end))
    for _=1,200 do if done then break end; s.r.advance(.1) end
    assert(done,"leitura guiada não terminou")
    equal(done.ok,true); equal(done.answered,2)
    equal(table.concat(s.queries,","),"3")
    equal(s.guildCur,3)
    for i=2,#times do assert(times[i]-times[i-1]>=s.inv.GUILD_QUERY_GAP-.001,"consultas sem o intervalo seguro") end
    s.r.advance(1)
    local last=s.windows[#s.windows]
    equal(last.source,"sweep"); assert(last.shown>0 and last.read==last.shown,"janela vazia depois da leitura guiada")
    -- Servidor sem resposta: nada é gravado por cima e a aba do jogador volta mesmo assim.
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.inventoryEvent("GUILDBANKFRAME_OPENED")
    s.r.env.QueryGuildBankTab=function(tab) s.queries[#s.queries+1]=tab end
    s.guildTabs[1].items={}
    done=nil
    assert(s.inv.GuildSweep(function(ok,why) done={ok=ok,why=why} end))
    for _=1,400 do if done then break end; s.r.advance(.1) end
    equal(done.ok,false); equal(done.why,"no_answer"); equal(s.guildCur,3)
    assert(holders(s,222730):find("aba 1: 200",1,true),"aba sem resposta apagou a foto")
end)

-- 0.58.0: guild_window reprovou com "1 itens lidos… 0 desenhados" (prova gravada na 0.56.3). O item saiu da aba entre a
-- leitura e a conferência; a janela, certa, mostrava a aba vazia. E um ícone ainda sem dados pede um redesenho só.
test("banco da guilda: item tirado antes da conferência não reprova; ícone sem dados pede um redesenho e só então grava",function()
    local s=guildScene()
    local env=s.r.env
    -- O evento simulado roda os atrasos pendentes no fim (drain); aqui o relógio anda só por advance.
    local drain=s.r.drain
    s.r.drain=nil
    -- Item tirado: a leitura viu 2, a aba ficou vazia antes da conferência; nada gravado.
    local read,check=s.inv.GUILD_READ_DELAY+.05,s.inv.GUILD_CHECK_DELAY+.05
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.r.advance(read)
    assert(holders(s,222730):find("aba 1: 200",1,true),"leitura não aconteceu")
    local saved=s.guildTabs[1].items
    s.guildTabs[1].items={}
    s.r.advance(check)
    equal(#s.windows,0,"conferência gravou a aba que o jogador esvaziou")
    -- Ícone sem dados: a janela desenha menos que os links; o NerdWow pede os dados e redesenha uma vez.
    s.guildTabs[1].items={saved[1],saved[2],{link(2589),5}}
    local blank=true
    local info=env.GetGuildBankItemInfo
    env.GetGuildBankItemInfo=function(tab,slot) if blank and tab==1 and slot==1 then return nil end; return info(tab,slot) end
    local updates=0
    env.GuildBankFrame.Update=function() updates=updates+1; blank=false end
    s.loads={}
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.r.advance(read); s.r.advance(check)
    equal(updates,1); equal(#s.windows,0,"gravou antes do redesenho")
    assert(#s.loads>0,"dados dos itens não pedidos")
    s.r.advance(s.inv.GUILD_REDRAW_WAIT+.05)
    equal(#s.windows,1)
    local w=s.windows[1]
    equal(w.read,3); equal(w.shown,3); equal(w.redraws,1)
    -- Um redesenho só: se a janela continua sem o ícone, grava a diferença (a sentinela reprova) sem pedir de novo.
    blank=true; env.GuildBankFrame.Update=function() updates=updates+1 end
    s.guildTabs[1].items=saved
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.r.advance(read); s.r.advance(check); s.r.advance(s.inv.GUILD_REDRAW_WAIT+.05)
    equal(updates,2)
    equal(#s.windows,2)
    w=s.windows[2]
    equal(w.read,2); equal(w.shown,1)
    s.r.drain=drain
end)

-- 0.54.0 (Dev/Medição-de-desempenho.md, "Bolsa") ---------------------------------------------------------------------
test("bolsas e profissões: fonte pendente tenta de novo uma vez por aviso de carga, com limite e um registro só",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    bagsFixture(s)
    local F=s.n.FontAPI
    local apply,watch=F.Apply,F.Watch
    local callbacks={}
    F.Watch=function(callback,key) callbacks[key or "conversation"]=callback; return watch(callback,key) end
    F.Apply=function() return nil,false end
    local function count(code) local n=0; for _,r in ipairs(s.records or {}) do if r.code==code then n=n+1 end end; return n end
    assert(W.Toggle(true,"bags"))
    local wait,tries=W.FontWait()
    equal(wait,"font"); equal(tries,1)
    -- Esperando: abrir de novo, eventos e redesenhos pedidos não tentam nem gravam nada.
    for _=1,50 do W.Toggle(true,"bags") end
    wait,tries=W.FontWait(); equal(wait,"font"); equal(tries,1,"tentativas durante a espera")
    equal(count("bags_window_failed"),0,"font_pending gravado como falha")
    -- Cada aviso de carga da FontAPI vale uma tentativa; passado o limite, um registro e a bolsa para de tentar.
    for i=2,W.FONT_RETRIES+1 do
        assert(callbacks.bagsFont,"aviso de carga não armado na tentativa "..i)
        callbacks.bagsFont()
    end
    wait,tries=W.FontWait()
    equal(wait,"limit"); equal(tries,W.FONT_RETRIES+1)
    equal(count("bags_font_pending_limit"),1)
    equal(callbacks.bagsFont,nil,"aviso ainda armado depois do limite")
    -- Fonte pronta e janela reaberta pelo jogador: desenha e zera a espera.
    F.Apply=apply; F.Watch=watch
    W.Toggle(false); assert(W.Toggle(true,"bags"))
    wait,tries=W.FontWait(); equal(wait,nil); equal(tries,0)
    equal(W.Surface().layoutDone,true)
    equal(count("bags_font_pending_limit"),1)
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.58.0 (Dev/Decisões-confirmadas.md, "Detalhe de item ao passar o mouse", 21/12/2026) -------------------------------
local function fakeTimers()
    local list={}
    local function new(seconds,callback)
        local h={seconds=seconds,callback=callback}
        function h:Cancel() self.cancelled=true end
        list[#list+1]=h
        return h
    end
    return list,new
end
test("detalhe por permanência: espera, passagem, clique, Alt+clique fixa e solta, Clear e tempo limitado",function()
    local s=scene()
    local D=s.n.Dwell
    equal(D.Delay(nil),.6); equal(D.Delay(0),.2); equal(D.Delay(9),2); equal(D.Delay(0/0),.6); equal(D.Delay(1.1),1.1)
    local ok=pcall(D.New,{select=function() end}); equal(ok,false)
    local timers,new=fakeTimers()
    local picks={}
    local delay=.6
    local d=D.New({timer=new,delay=function() return delay end,select=function(key,payload,reason) picks[#picks+1]=key..":"..reason..":"..tostring(payload) end})
    -- Passar de passagem: entra, sai antes do tempo; o disparo vencido não troca.
    equal(d.Enter("a",1),true); equal(timers[1].seconds,.6); equal(d.Waiting(),"a")
    d.Leave("a"); equal(timers[1].cancelled,true); equal(d.Waiting(),nil)
    timers[1].callback(); equal(#picks,0)
    -- Sair de outra casa não cancela a espera desta; parar o mouse escolhe.
    d.Enter("b",2); d.Leave("a"); equal(d.Waiting(),"b")
    timers[2].callback(); equal(picks[1],"b:dwell:2")
    -- Entrar em outra cancela a anterior; o tempo vem das Configurações, dentro do intervalo.
    delay=5; d.Enter("c",3); d.Enter("a",1)
    equal(timers[3].cancelled,true); equal(timers[4].seconds,2)
    timers[3].callback(); equal(#picks,1)
    -- Clique comum escolhe na hora e cancela a espera.
    d.Click("c",3); equal(picks[2],"c:click:3"); equal(timers[4].cancelled,true)
    -- Alt+clique fixa; com item fixado, parar o mouse e clicar não trocam.
    equal(d.Pin("a",1),true); equal(picks[3],"a:pin:1"); equal(d.Pinned(),"a")
    equal(d.Enter("b",2),false); equal(d.Click("b",2),false); equal(#picks,3)
    -- Alt+clique em outro troca a fixação; no mesmo, desfaz.
    equal(d.Pin("b",2),true); equal(d.Pinned(),"b")
    equal(d.Pin("b",2),false); equal(picks[5],"b:unpin:2"); equal(d.Pinned(),nil)
    -- Clear (fechar, trocar de aba): nada fixado nem esperando.
    d.Pin("a",1); d.Enter("c",3); d.Clear(); equal(d.Pinned(),nil); equal(d.Waiting(),nil)
end)

test("bolsas: o detalhe troca só com o mouse parado; Alt+clique fixa e solta; a dica continua imediata",function()
    local s=fixtureScene()
    local env=s.r.env
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    local timers,new=fakeTimers()
    local timer=env.C_Timer
    env.C_Timer={NewTimer=new,After=timer and timer.After}
    local alt=false
    env.IsAltKeyDown=function() return alt end
    local tips=0
    local tip=env.GameTooltip
    if tip then local show=tip.Show; tip.Show=function(...) tips=tips+1; if show then return show(...) end end end
    assert(s.settings.Set("bagView","bag"))
    assert(W.Toggle(true,"bags")); W.SetPlace("bags",data.me.guid)
    local cells={}
    for _,c in ipairs(W.Surface().cells or {}) do if c.filled and not c.secure and c.frame.scripts then cells[#cells+1]=c end end
    assert(#cells>=2,"casas de consulta insuficientes no cenário")
    local a,b=cells[1],cells[2]
    local start=W.Surface().selectedEntry
    -- De passagem: entra e sai antes do tempo; nada muda, e o temporizador some com a saída.
    a.frame.scripts.OnEnter(a.frame)
    equal(#timers,1); equal(timers[1].seconds,.6)
    if tip then equal(tips,1,"dica não abriu na hora") end
    equal(W.Surface().selectedEntry,start,"trocou antes do tempo")
    a.frame.scripts.OnLeave(a.frame); equal(timers[1].cancelled,true)
    timers[1].callback(); equal(W.Surface().selectedEntry,start)
    -- Parado: troca depois do tempo.
    b.frame.scripts.OnEnter(b.frame); timers[#timers].callback()
    equal(W.Surface().selectedEntry,b.entry)
    -- Tempo das Configurações.
    assert(s.settings.Set("detailDwell",1.4))
    a.frame.scripts.OnEnter(a.frame); equal(timers[#timers].seconds,1.4); a.frame.scripts.OnLeave(a.frame)
    -- Alt+clique fixa a; passar e parar sobre b, ou clicar nele, não trocam.
    alt=true; a.frame.scripts.OnClick(a.frame); alt=false
    equal(W.Surface().selectedEntry,a.entry); assert(W.Surface().pinned~=nil,"não fixou")
    local count=#timers; b.frame.scripts.OnEnter(b.frame); equal(#timers,count,"temporizador com item fixado"); b.frame.scripts.OnLeave(b.frame)
    b.frame.scripts.OnClick(b.frame)
    equal(W.Surface().selectedEntry,a.entry,"fixado trocou")
    -- Alt+clique de novo em a solta; o clique comum volta a escolher.
    alt=true; a.frame.scripts.OnClick(a.frame); alt=false
    equal(W.Surface().pinned,nil)
    b.frame.scripts.OnClick(b.frame); equal(W.Surface().selectedEntry,b.entry)
    -- Fechar limpa a fixação.
    alt=true; b.frame.scripts.OnClick(b.frame); alt=false
    W.Toggle(false); assert(W.Toggle(true,"bags")); equal(W.Surface().pinned,nil)
    W.Toggle(false); W.UseFixture(nil)
    env.C_Timer=timer
end)

test("bolsas e profissões: passar o mouse e redesenhar a mesma grade só trocam a seleção",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local data=bagsFixture(s)
    assert(s.settings.Set("bagView","bag"))
    assert(W.Toggle(true,"bags")); W.SetPlace("bags",data.me.guid)
    local before=W.Surface().gridReused
    local frames=#s.r.frames
    for _=1,5 do W.Render() end
    equal(W.Surface().gridReused,before+5,"grade refeita sem mudança")
    equal(#s.r.frames,frames,"quadros criados ao redesenhar")
    -- Refresh (evento das bolsas) traz fotos novas: a grade é refeita.
    W.Refresh()
    equal(W.Surface().gridReused,before+5)
    W.Toggle(false); W.UseFixture(nil)
end)

-- 0.55.0 (Dev/Medição-de-desempenho.md, "Bolsa no autoteste"): no Retail da 0.54.0, a bolsa aberta e parada gastava
-- 7,2 ms por quadro (Bolsas) e 2,8 ms (Itens), com p95 de 72,8 e 36,6 ms: um Refresh completo a cada ~0,25 s. Causa: item
-- sem aparência registrada pedia RequestLoadItemDataByID, o ITEM_DATA_LOAD_RESULT avisava, a janela refazia tudo e pedia
-- de novo, sem fim. O cliente simulado responde a cada pedido como o jogo (resultado 0,05 s depois).
test("bolsas e profissões parada: item sem aparência ou que nunca carrega não redesenha sem fim; evento sem mudança não redesenha",function()
    local s=scene(1920,1080,{pending={[6948]=true}})
    local env=s.r.env
    env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    env.GetTime=function() return s.r.now end
    -- Elmo Rúnico (armadura): o jogo não informa aparência nem depois de carregar (item de missão ou antigo).
    env.C_TransmogCollection={GetItemInfo=function() return nil end}
    -- Pedra de Regresso (6948) nunca carrega: o jogo responde com falha.
    local requests={}
    env.C_Item.RequestLoadItemDataByID=function(id)
        requests[id]=(requests[id] or 0)+1
        s.r.after(.05,function() s.invEvents.scripts.OnEvent(s.invEvents,"ITEM_DATA_LOAD_RESULT",id,id~=6948) end)
    end
    s.bags[0][4]={link(212345,"::::::::80"),1}; s.bags[0][5]={link(6948),1}
    s.inventoryEvent("BAG_UPDATE_DELAYED"); s.r.advance(1)
    local W=s.n.BagsWindowUI
    W.UseFixture(nil)
    local bagEvents
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.GET_ITEM_INFO_RECEIVED then bagEvents=f end end
    assert(bagEvents,"quadro de eventos da bolsa")
    for _,tab in ipairs({"bags","items"}) do
        assert(W.Toggle(true,tab))
        -- Primeira abertura: os pedidos saem e as respostas chegam (um aviso, se algo esperava por elas).
        for _=1,20 do s.r.advance(.1) end
        local before,notices=W.Surface().refreshes,s.inv.Notices()
        -- Dez segundos parada, com os pedidos e as respostas do jogo correndo: nenhum redesenho, nenhum aviso.
        for _=1,100 do s.r.advance(.1) end
        assert(W.Surface().refreshes==before,"redesenhos com a bolsa parada na aba "..tab)
        assert(s.inv.Notices()==notices,"avisos do inventário sem mudança na aba "..tab)
        -- Dado de item que outra parte do jogo pediu: ignorado. Item que a janela espera e chegou: redesenha uma vez.
        bagEvents.scripts.OnEvent(bagEvents,"GET_ITEM_INFO_RECEIVED",19019,true); for _=1,10 do s.r.advance(.1) end
        assert(W.Surface().refreshes==before,"GET_ITEM_INFO_RECEIVED de outro item redesenhou")
        W.Toggle(false)
    end
    -- Eventos das casas sem mudança real (assinatura igual à do último Refresh): nada redesenha; mudança real: um Refresh.
    local sig="0#16;1=a x1"
    s.n.BagAPI={Available=function() return false end,BagIDs=function() return {0} end,Signature=function() return sig end}
    assert(W.Toggle(true,"bags")); for _=1,10 do s.r.advance(.1) end
    local before=W.Surface().refreshes
    for _,name in ipairs({"BAG_UPDATE_DELAYED","ITEM_LOCK_CHANGED","BAG_NEW_ITEMS_UPDATED","BAG_UPDATE_DELAYED"}) do
        bagEvents.scripts.OnEvent(bagEvents,name,0,1); for _=1,3 do s.r.advance(.1) end
    end
    equal(W.Surface().refreshes,before); assert(W.Surface().skipped>=1,"assinatura não conferida")
    sig="0#16;1=a x1L"
    bagEvents.scripts.OnEvent(bagEvents,"ITEM_LOCK_CHANGED",0,1); for _=1,3 do s.r.advance(.1) end
    equal(W.Surface().refreshes,before+1)
    W.Toggle(false); s.n.BagAPI=nil
    for id,n in pairs(requests) do assert(n<=1,"item "..id.." pedido "..n.." vezes") end
    equal(requests[6948],1); equal(requests[212345],1)
    -- Aparência que chega depois (TRANSMOG_COLLECTION_ITEM_UPDATE) avisa uma vez; sem pendência, nada.
    local notices=s.inv.Notices()
    s.inventoryEvent("TRANSMOG_COLLECTION_ITEM_UPDATE"); for _=1,10 do s.r.advance(.1) end
    assert(s.inv.Notices()==notices,"aviso de aparência sem pendência resolvida")
    -- Mudança real na coleção: um aviso só, por mais eventos que cheguem juntos.
    for _=1,5 do s.invEvents.scripts.OnEvent(s.invEvents,"TRANSMOG_COLLECTION_SOURCE_ADDED") end; for _=1,10 do s.r.advance(.1) end
    equal(s.inv.Notices(),notices+1)
    W.UseFixture(nil)
end)

-- 0.56.4: a janela real chama BagButtons nos caminhos de fechamento que não passam pelo OnHide: sair da aba Bolsas e
-- PLAYER_LOGOUT (saída do jogo, troca de personagem, /reload) com a bolsa aberta; fechar chama Closed.
test("bolsas: troca de aba e saída do jogo com a bolsa aberta marcam os itens novos como vistos",function()
    local s=scene(1920,1080)
    local W,BB=s.n.BagsWindowUI,s.n.BagButtons
    W.UseFixture(nil)
    local calls={commit=0,closed=0}
    local commit,closed=BB.Commit,BB.Closed
    BB.Commit=function() calls.commit=calls.commit+1; return commit() end
    BB.Closed=function() calls.closed=calls.closed+1; return closed() end
    local bagEvents
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.PLAYER_LOGOUT then bagEvents=f end end
    assert(bagEvents,"a janela não escuta PLAYER_LOGOUT")
    assert(W.Toggle(true,"bags"))
    assert(W.SetTab("items")); equal(calls.commit,1,"sair da aba Bolsas")
    -- Saída do jogo na aba Itens: nada a marcar.
    bagEvents.scripts.OnEvent(bagEvents,"PLAYER_LOGOUT"); equal(calls.commit,1)
    assert(W.SetTab("bags")); equal(calls.commit,1)
    bagEvents.scripts.OnEvent(bagEvents,"PLAYER_LOGOUT"); equal(calls.commit,2,"PLAYER_LOGOUT com a bolsa aberta")
    local closedBefore=calls.closed
    W.Toggle(false); equal(calls.closed,closedBefore+1,"fechar a janela")
    -- Janela fechada: PLAYER_LOGOUT não marca nada.
    local commits=calls.commit
    bagEvents.scripts.OnEvent(bagEvents,"PLAYER_LOGOUT"); equal(calls.commit,commits)
    BB.Commit,BB.Closed=commit,closed
end)

-- Botões seguros num ambiente mínimo com as animações do ContainerFrameItemButtonTemplate.
-- 0.55.0 (Roadmap 3.12): a bolsa lembra aba, lugar, personagem, filtros e busca por perfil; o que não existe mais fica
-- de fora (personagem que saiu, expansão, lugar e estado desconhecidos) e a aba pedida pelo jogo vale mais.
test("bolsas e profissões: reabrir lembra aba, filtros e busca; personagem, lugar e expansão que não existem são ignorados",function()
    local s=scene(1920,1080)
    local W,Win=s.n.BagsWindowUI,s.n.Window
    W.UseFixture(nil)
    assert(W.Toggle(true,"items"))
    W.Toggle(false)
    local text=s.settings.Read("winState")
    assert(text:find("accountItems:",1,true) and text:find("tab=sitems",1,true),"estado não gravado: "..text)
    -- Outra sessão com valores que não valem mais.
    assert(s.settings.Set("winState","accountItems:tab=sitems,owner=sPlayer-9-ZZZ,exp=n999,place=sguild,state=src,who=sPlayer-1-AAA,query=sbusca"))
    Win.ForgetRecall("accountItems")
    assert(W.Toggle(true))
    local v=W.Surface()
    equal(v.tab,"items"); equal(v.query,"busca"); equal(v.itemWho,"Player-1-AAA")
    assert(v.owner~="Player-9-ZZZ","personagem que não existe foi aceito")
    assert(v.place~="guild","lugar que a aba Bolsas não tem foi aceito")
    equal(v.itemState,"rc")
    W.Toggle(false)
    -- A aba pedida pela tecla da bolsa vale mais que a lembrada.
    Win.ForgetRecall("accountItems")
    assert(W.Toggle(true,"bags")); equal(W.Surface().tab,"bags")
    W.Toggle(false)
end)

-- Marca de item novo do jogo (C_NewItems) num conjunto "bolsa:casa"; removed conta as chamadas de RemoveNewItem.
local function newItemsApi(...)
    local api={marked={},removed=0}
    for _,key in ipairs({...}) do api.marked[key]=true end
    function api.IsNewItem(bag,slot) return api.marked[bag..":"..slot]==true end
    function api.RemoveNewItem(bag,slot) api.removed=api.removed+1; api.marked[bag..":"..slot]=nil end
    return api
end
-- 0.56.4: a BagAPI simulada lê a marca do C_NewItems simulado e dá a cada casa o GUID de env.guids ("bolsa:casa" ->
-- GUID sem "Item-"); trocar o GUID de uma casa simula outro item no lugar.
local function bagButtonsEnv(news)
    local n={BagAPI={BagIDs=function() return {0} end},ItemQuality={Color=function() return "ffffff" end},
        BagWindow={enabled=true}}
    function n.BagWindow.Enabled() return n.BagWindow.enabled end
    local combat=false
    local env={type=type,math=math,string=string,table=table,pairs=pairs,ipairs=ipairs,tostring=tostring,tonumber=tonumber,
        rawget=rawget,unpack=unpack,next=next,InCombatLockdown=function() return combat end,
        C_Container={GetContainerNumSlots=function() return 2 end},C_NewItems=news or newItemsApi("0:1","0:2"),
        guids={["0:1"]="0-1-AAA",["0:2"]="0-1-BBB"}}
    env._G=env
    function n.BagAPI.IsNewItem(bag,slot) return env.C_NewItems.IsNewItem(bag,slot) end
    function n.BagAPI.RemoveNewItem(bag,slot) env.C_NewItems.RemoveNewItem(bag,slot) end
    function n.BagAPI.ItemKey(bag,slot) local guid=env.guids[bag..":"..slot]; return guid,guid~=nil end
    -- 0.57.1: regiões com alfa; o botão nasce como o template (BattlepayItemTexture visível). NewItemTexture com alfa 1
    -- aqui (no template é 0) para a auditoria do que está visível também enxergar a marca.
    local function region(alpha)
        local r={shown=true,alpha=alpha or 1}
        for _,m in ipairs({"SetAllPoints","SetColorTexture","SetPoint","SetJustifyH","SetVertexColor","SetTexture","ClearAllPoints"}) do r[m]=function() end end
        function r:SetText(v) self.text=v end
        function r:SetShown(v) self.shown=v==true end
        function r:Show() self.shown=true end
        function r:Hide() self.shown=false end
        function r:IsShown() return self.shown end
        function r:SetAlpha(v) self.alpha=v end
        function r:GetAlpha() return self.alpha end
        return r
    end
    local function animation(playing)
        local a={plays=0,playing=playing==true}
        function a:Play() self.plays=self.plays+1 end
        function a:Stop() self.playing=false end
        function a:IsPlaying() return self.playing end
        return a
    end
    env.CreateFrame=function(kind)
        local f=region()
        f.kind=kind
        function f:SetID(v) self.id=v end
        function f:CreateTexture() return region() end
        function f:CreateFontString() return region() end
        function f:HookScript(name,fn) self.hooks=self.hooks or {}; self.hooks[name]=fn end
        function f:SetScale() end
        if kind=="ItemButton" then
            f.icon,f.Count,f.IconBorder,f.JunkIcon,f.NewItemTexture,f.searchOverlay=region(),region(),region(),region(),region(),region()
            f.flash,f.BattlepayItemTexture,f.BagIndicator,f.ExtendedSlot=region(0),region(),region(),region()
            f.BagIndicator.shown,f.ExtendedSlot.shown=false,false
            f.newitemglowAnim=animation(false)
            f.flashAnim=animation(false)
        end
        return f
    end
    -- Relógio do C_Timer simulado: env.timers guarda os pedidos; env.runTimers roda os que estão na fila.
    env.timers={}
    env.C_Timer={After=function(delay,fn) env.timers[#env.timers+1]={delay=delay,fn=fn} end}
    function env.runTimers() local list=env.timers; env.timers={}; for _,entry in ipairs(list) do entry.fn() end; return #list end
    t.loadModule("Integration/BagButtons.lua",n,env)
    assert(n.BagButtons.Prime(env.CreateFrame("Frame")))
    return n.BagButtons,env,n,function(v) combat=v end
end

-- 0.58.0: a casa segura entrega à janela o mouse e o clique só por ganchos posteriores (HookScript); o template continua
-- dono do clique (usar, equipar, vender, arrastar). O dublê não tem SetScript: trocar um script quebraria aqui.
test("bolsas: casa segura passa entrada, saída e clique à janela por HookScript, também em combate",function()
    local B,env,n,setCombat=bagButtonsEnv()
    local calls={}
    assert(n.BagButtons.Prime(env.CreateFrame("Frame"),{
        enter=function(bag,slot) calls[#calls+1]="enter "..bag..":"..slot end,
        leave=function(bag,slot) calls[#calls+1]="leave "..bag..":"..slot end,
        click=function(bag,slot,mouse) calls[#calls+1]="click "..bag..":"..slot.." "..tostring(mouse) end}))
    local one=B.Button(0,1)
    B.Opened(); B.Paint(0,1,{item={icon=1,quality=1},count=1},{})
    assert(one.hooks.OnClick,"sem gancho do clique")
    one.hooks.OnEnter(one); one.hooks.OnClick(one,"LeftButton"); one.hooks.OnLeave(one)
    setCombat(true); one.hooks.OnClick(one,"RightButton"); setCombat(false)
    equal(table.concat(calls,"|"),"enter 0:1|click 0:1 LeftButton|leave 0:1|click 0:1 RightButton")
end)

test("bolsas: item novo pisca uma vez por abertura e nenhuma animação fica repetindo",function()
    local B,env=bagButtonsEnv()
    local button=B.Button(0,1)
    -- O brilho repetido do template já tocando (UpdateNewItem de antes): a bolsa precisa pará-lo.
    button.newitemglowAnim.playing=true
    local entry={item={icon=1,quality=1,classID=2},count=1,isNew=true,level=600}
    B.Paint(0,1,entry,{})
    equal(button.newitemglowAnim:IsPlaying(),false,"brilho repetido do template")
    equal(button.newitemglowAnim.plays,0)
    equal(button.flashAnim.plays,1)
    for _=1,10 do B.Paint(0,1,entry,{}) end
    equal(button.flashAnim.plays,1,"piscou de novo na mesma abertura")
    B.Opened(); B.Paint(0,1,entry,{})
    equal(button.flashAnim.plays,2,"não piscou na nova abertura")
    equal(B.Animating(),0)
    -- Item que deixou de ser novo (o jogo não marca mais; a foto antiga não decide): nada toca.
    env.C_NewItems.marked["0:1"]=nil; B.Opened(); B.Paint(0,1,entry,{})
    equal(button.flashAnim.plays,2); equal(button.NewItemTexture.shown,false)
end)

test("bolsas: item novo deixa de ser novo ao passar o mouse e ao fechar, pela marca do jogo, também em combate",function()
    local B,env,_,setCombat=bagButtonsEnv()
    local api=env.C_NewItems
    local one,two=B.Button(0,1),B.Button(0,2)
    local entry={item={icon=1,quality=1},count=1,isNew=true}
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    equal(one.NewItemTexture.shown,true); equal(two.NewItemTexture.shown,true); equal(B.SeenCount(),2)
    -- Passar o mouse (o gancho posterior do OnEnter, depois do script do template), em combate.
    setCombat(true)
    one.flashAnim.playing=true
    one.hooks.OnEnter(one)
    equal(api.marked["0:1"],nil,"a casa sob o mouse continua nova no jogo")
    equal(one.NewItemTexture.shown,false); equal(one.flashAnim:IsPlaying(),false)
    equal(api.removed,1)
    -- Passar de novo: nada a tirar.
    one.hooks.OnEnter(one); equal(api.removed,1)
    -- Fechar: a casa vista e ainda nova deixa de ser nova.
    equal(B.Closed(),1); equal(api.marked["0:2"],nil); equal(api.removed,2); equal(two.NewItemTexture.shown,false)
    setCombat(false)
    -- Reabrir com a foto antiga (isNew ainda true): o jogo diz que não é novo, nada pisca nem aparece.
    local plays=two.flashAnim.plays
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    equal(one.NewItemTexture.shown,false); equal(two.NewItemTexture.shown,false)
    equal(two.flashAnim.plays,plays); equal(B.SeenCount(),0)
    equal(B.Closed(),0); equal(api.removed,2)
end)

test("bolsas: casa nova não vista, opção Itens novos desligada e bolsa padrão",function()
    -- Casa nova que não foi pintada nesta abertura (outra seção, filtro) continua nova ao fechar.
    local B,env,n=bagButtonsEnv()
    local api=env.C_NewItems
    B.Opened(); B.Paint(0,1,{item={icon=1},count=1,isNew=true},{})
    equal(B.Closed(),1); equal(api.marked["0:2"],true)
    -- Itens novos desligado nas opções: a marca não aparece, mas ver e fechar valem como na Blizzard.
    B.Opened(); B.Paint(0,2,{item={icon=1},count=1,isNew=true},{newItems=false})
    equal(B.Button(0,2).NewItemTexture.shown,false)
    equal(B.Closed(),1); equal(api.marked["0:2"],nil)
    -- Bolsa padrão da Blizzard (troca desligada): o NerdWow não mexe na marca do jogo.
    local B2,env2,n2=bagButtonsEnv()
    n2.BagWindow.enabled=false
    B2.Opened(); B2.Paint(0,1,{item={icon=1},count=1,isNew=true},{})
    B2.Button(0,1).hooks.OnEnter(B2.Button(0,1))
    equal(B2.Closed(),0); equal(env2.C_NewItems.removed,0); equal(env2.C_NewItems.marked["0:1"],true)
    -- Desenho prévio (entrada no mundo): pintar sem abertura não conta como visto.
    local B3,env3=bagButtonsEnv()
    B3.Paint(0,1,{item={icon=1},count=1,isNew=true},{})
    equal(B3.SeenCount(),0); equal(B3.Closed(),0); equal(env3.C_NewItems.removed,0)
end)

-- 0.56.4: memória dos itens vistos (o jogo marca de novo como novos, ao entrar no personagem, itens já vistos).
local function seenMemory(initial)
    local m={keys={},added=0}
    for _,key in ipairs(initial or {}) do m.keys[key]=true end
    function m.Has(key) return m.keys[key]==true end
    function m.Add(key) if m.keys[key] then return false end; m.keys[key]=true; m.added=m.added+1; return true end
    return m
end
test("bolsas: item visto não brilha depois do relog, e o mesmo lugar com GUID novo brilha",function()
    local B,env=bagButtonsEnv()
    local mem=seenMemory(); B.UseSeenMemory(mem)
    local entry={item={icon=1,quality=1},count=1}
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    B.Button(0,1).hooks.OnEnter(B.Button(0,1))
    equal(mem.keys["0-1-AAA"],true,"passar o mouse lembra o GUID")
    equal(B.Closed(),1); equal(mem.keys["0-1-BBB"],true,"fechar lembra o GUID")
    -- Relog: memória nova lida do SavedVariables (mesmas chaves) e o jogo marca de novo os dois como novos.
    local B2,env2=bagButtonsEnv()
    B2.UseSeenMemory(seenMemory({"0-1-AAA","0-1-BBB"}))
    B2.Opened(); B2.Paint(0,1,entry,{}); B2.Paint(0,2,entry,{})
    equal(B2.Button(0,1).NewItemTexture.shown,false); equal(B2.Button(0,2).NewItemTexture.shown,false)
    equal(B2.Button(0,1).flashAnim.plays,0); equal(B2.SeenCount(),2)
    -- Fechar tira a marca do jogo também dos já vistos, sem lembrar de novo.
    equal(B2.Closed(),2); equal(env2.C_NewItems.removed,2)
    -- O item da casa 1 saiu e outro entrou (GUID novo): brilha.
    env2.C_NewItems.marked["0:1"]=true; env2.C_NewItems.marked["0:2"]=true; env2.guids["0:1"]="0-1-CCC"
    B2.Opened(); B2.Paint(0,1,entry,{}); B2.Paint(0,2,entry,{})
    equal(B2.Button(0,1).NewItemTexture.shown,true); equal(B2.Button(0,2).NewItemTexture.shown,false)
    -- Casa sem chave nenhuma (BagAPI sem GUID nem link): decide só a marca do jogo, e brilha.
    env2.guids["0:2"]=nil; B2.Paint(0,2,entry,{})
    equal(B2.Button(0,2).NewItemTexture.shown,true)
    equal(env.C_NewItems.removed,2)
end)

test("bolsas: troca de aba, saída do jogo e troca desligada com a bolsa aberta marcam como vistos",function()
    local B,env,n=bagButtonsEnv()
    local mem=seenMemory(); B.UseSeenMemory(mem)
    local entry={item={icon=1,quality=1},count=1}
    -- Troca de aba (Commit): a abertura continua, os mostrados passam a vistos.
    B.Opened(); B.Paint(0,1,entry,{})
    equal(B.Commit(),1); equal(mem.keys["0-1-AAA"],true); equal(env.C_NewItems.marked["0:1"],nil); equal(B.SeenCount(),0)
    equal(B.Button(0,1).NewItemTexture.shown,false)
    -- Voltar à aba repinta: a casa 2, ainda nova, aparece; Commit de novo (saída do jogo com a bolsa aberta).
    B.Paint(0,2,entry,{})
    equal(B.Commit(),1); equal(mem.keys["0-1-BBB"],true); equal(env.C_NewItems.removed,2)
    B.Closed()
    -- A troca foi desligada com a bolsa aberta: a janela fecha e o que foi mostrado vale como visto.
    local B2,env2,n2=bagButtonsEnv()
    local mem2=seenMemory(); B2.UseSeenMemory(mem2)
    B2.Opened(); B2.Paint(0,1,entry,{}); B2.Paint(0,2,entry,{})
    n2.BagWindow.enabled=false
    equal(B2.Closed(),2); equal(mem2.added,2); equal(env2.C_NewItems.removed,2)
    -- Abertura com a troca desligada: nada é lembrado.
    local B3,env3,n3=bagButtonsEnv()
    n3.BagWindow.enabled=false
    local mem3=seenMemory(); B3.UseSeenMemory(mem3)
    B3.Opened(); B3.Paint(0,1,entry,{})
    equal(B3.Closed(),0); equal(mem3.added,0); equal(env3.C_NewItems.removed,0)
    -- Sem memória nenhuma (NONE): a marca do jogo ainda sai ao fechar.
    local B4,env4=bagButtonsEnv()
    B4.Opened(); B4.Paint(0,1,entry,{})
    equal(B4.SeenMemory().Has("0-1-AAA"),false)
    equal(B4.Closed(),1); equal(env4.C_NewItems.removed,1)
    -- Relatório do /nerdwow novos: por bolsa, marcados pelo jogo, já vistos e com brilho.
    local B5,env5=bagButtonsEnv()
    B5.UseSeenMemory(seenMemory({"0-1-AAA"}))
    B5.Opened(); B5.Paint(0,1,entry,{}); B5.Paint(0,2,entry,{})
    for slot=1,2 do local b=B5.Button(0,slot); b.IsVisible=function() return true end; b.NewItemTexture.IsShown=function(r) return r.shown end end
    local row=B5.NewItemsReport({0})[1]
    equal(row.bag,0); equal(row.game,2); equal(row.seen,1); equal(row.glow,1)
    equal(env5.C_NewItems.removed,0)
end)

-- 0.57.1 (Dev/Bolsa-e-Comércio.md, "Brilho preso ao entrar no mundo"): o template nasce com BattlepayItemTexture visível
-- (ContainerFrame.xml 12.1.7) e só o UpdateNewItem da bolsa da Blizzard o escondia. Nenhuma região de brilho fica
-- visível sem a regra autorizar, e a auditoria lê o que os botões mostram de fato.
local function placeBoth(B) for slot=1,2 do assert(B.Place(0,slot,(slot-1)*40,0,37)) end end
test("bolsas: o brilho azul do template (BattlepayItemTexture) nunca aparece, nem ao mostrar a casa",function()
    local B,env=bagButtonsEnv(newItemsApi())
    local one,two=B.Button(0,1),B.Button(0,2)
    equal(one.BattlepayItemTexture.shown,false,"o brilho azul do template ficou visível ao criar a casa")
    placeBoth(B)
    local entry={item={icon=1,quality=1},count=1}
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    local audit=B.GlowAudit()
    equal(audit.lit,0); equal(audit.unauthorized,0)
    -- O template acende sozinho (como nasce) e o brilho repetido toca: a auditoria vê, por região.
    one.BattlepayItemTexture:Show(); two.newitemglowAnim.playing=true
    audit=B.GlowAudit()
    equal(audit.lit,2); equal(audit.unauthorized,2)
    equal(audit.regions.BattlepayItemTexture,1); equal(audit.regions.newitemglowAnim,1)
    equal(audit.list[1],"0:1 BattlepayItemTexture"); equal(audit.list[2],"0:2 newitemglowAnim")
    local lit,bad=B.GlowAt(0,1); equal(lit.BattlepayItemTexture,true); equal(bad,true)
    -- Mostrar a casa (abrir a janela, OnShow) apaga e para o que o template acendeu, sem repintar.
    one.hooks.OnShow(one); two.hooks.OnShow(two)
    equal(one.BattlepayItemTexture.shown,false); equal(two.newitemglowAnim:IsPlaying(),false)
    equal(B.GlowAudit().lit,0)
    -- O relatório do /nerdwow novos conta pela regra e pelo que está visível.
    one.BattlepayItemTexture:Show()
    local row=B.NewItemsReport({0})[1]
    equal(row.game,0); equal(row.glow,0); equal(row.lit,1); equal(row.unauthorized,1); equal(row.regions.BattlepayItemTexture,1)
    -- Pintar também apaga.
    B.Paint(0,1,entry,{})
    equal(one.BattlepayItemTexture.shown,false); equal(B.GlowAudit().unauthorized,0)
end)

test("bolsas: relog com o jogo marcando novo por um instante não deixa brilho preso, e só as casas afetadas mudam",function()
    local B,env=bagButtonsEnv()
    placeBoth(B)
    local one,two=B.Button(0,1),B.Button(0,2)
    local entry={item={icon=1,quality=1},count=1}
    -- Desenho prévio da entrada no mundo (janela fechada): o jogo diz "novo" naquele instante, e a regra acende.
    B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    equal(one.NewItemTexture.shown,true); equal(two.NewItemTexture.shown,true); equal(one.flashAnim.plays,1)
    local audit=B.GlowAudit(); equal(audit.lit,2); equal(audit.unauthorized,0)
    -- A marca some de uma casa: a reconferência (evento de bolsa) apaga só ela.
    env.C_NewItems.marked["0:2"]=nil
    equal(B.Recheck(),1)
    equal(one.NewItemTexture.shown,true); equal(two.NewItemTexture.shown,false); equal(two.flash.alpha,0)
    -- A marca some de todas: nada fica aceso, e reconferir de novo não muda nada.
    env.C_NewItems.marked={}
    equal(B.Recheck(),1); equal(B.Recheck(),0)
    equal(one.NewItemTexture.shown,false); equal(B.GlowAudit().lit,0)
    -- Abrir depois: nada pisca nem aparece.
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    equal(one.flashAnim.plays,1); equal(B.GlowAudit().lit,0); equal(B.SeenCount(),0)
    -- O jogo volta a marcar com a janela aberta: só a casa marcada acende, sem novo layout, e conta como mostrada.
    env.C_NewItems.marked["0:1"]=true
    equal(B.Recheck(),1)
    equal(one.NewItemTexture.shown,true); equal(two.NewItemTexture.shown,false); equal(B.SeenCount(),1)
    equal(B.GlowAudit().unauthorized,0)
end)

test("bolsas: com o GUID atrasado nada acende antes; a chegada repinta só a casa afetada",function()
    local B,env,n=bagButtonsEnv()
    n.BagAPI.HasGuids=function() return true end
    -- Casa 3: sem GUID, mas a reserva bate com a memória (já vista): decide sem esperar.
    function n.BagAPI.ItemKey(bag,slot)
        local guid=env.guids[bag..":"..slot]
        if guid then return guid,true end
        return "L6948@"..bag..":"..slot,false
    end
    local mem=seenMemory({"0-1-AAA","L6948@0:2"}); B.UseSeenMemory(mem)
    placeBoth(B)
    local one,two=B.Button(0,1),B.Button(0,2)
    local entry={item={icon=1,quality=1},count=1}
    env.guids={}
    env.C_NewItems.marked["0:2"]=true
    B.Opened(); B.Paint(0,1,entry,{}); B.Paint(0,2,entry,{})
    equal(one.NewItemTexture.shown,false,"acendeu antes do GUID"); equal(one.flashAnim.plays,0)
    equal(two.NewItemTexture.shown,false,"a reserva vista acendeu")
    equal(B.Waiting(),1); equal(B.NewItemsReport({0})[1].wait,1)
    -- A espera reconfere a cada GUID_GAP s; sem o GUID, continua esperando.
    equal(#env.timers,1); equal(env.timers[1].delay,B.GUID_GAP)
    env.runTimers()
    equal(one.NewItemTexture.shown,false); equal(#env.timers,1)
    -- O GUID chega e é de um item já visto: continua apagada, e a espera termina.
    env.guids["0:1"]="0-1-AAA"
    env.runTimers()
    equal(one.NewItemTexture.shown,false); equal(B.Waiting(),0); equal(#env.timers,0)
    -- Outra entrada: o GUID chega e é de um item não visto: só essa casa acende.
    local B2,env2,n2=bagButtonsEnv()
    n2.BagAPI.HasGuids=function() return true end
    n2.BagAPI.ItemKey=function(bag,slot) local guid=env2.guids[bag..":"..slot]; if guid then return guid,true end; return "L1@"..bag..":"..slot,false end
    B2.UseSeenMemory(seenMemory({"0-1-BBB"}))
    placeBoth(B2)
    env2.guids={["0:2"]="0-1-BBB"}
    B2.Opened(); B2.Paint(0,1,entry,{}); B2.Paint(0,2,entry,{})
    equal(B2.Button(0,1).NewItemTexture.shown,false); equal(B2.Waiting(),1)
    env2.guids["0:1"]="0-1-NEW"
    equal(B2.Recheck(),1)
    equal(B2.Button(0,1).NewItemTexture.shown,true); equal(B2.Button(0,1).flashAnim.plays,1)
    equal(B2.Button(0,2).NewItemTexture.shown,false); equal(B2.GlowAudit().unauthorized,0)
    -- Limite da espera: sem GUID nunca, a espera para depois de GUID_TRIES tentativas (os eventos continuam valendo).
    local B3,env3,n3=bagButtonsEnv()
    n3.BagAPI.HasGuids=function() return true end
    n3.BagAPI.ItemKey=function() return nil end
    placeBoth(B3)
    B3.Paint(0,1,entry,{})
    local rounds=0
    while env3.runTimers()>0 do rounds=rounds+1; assert(rounds<=B3.GUID_TRIES,"a espera do GUID não para") end
    equal(rounds,B3.GUID_TRIES); equal(B3.Waiting(),1); equal(B3.Button(0,1).NewItemTexture.shown,false)
end)

test("bolsas: bolsas padrão escondidas não recebem eventos e voltam como estavam",function()
    local n={NativeBags={NAMES={"ContainerFrameCombinedBags","ContainerFrame1","NerdWowAccountItems"},REPLACEMENT="NerdWowAccountItems"}}
    local env={type=type,math=math,string=string,table=table,pairs=pairs,ipairs=ipairs,tostring=tostring,rawget=rawget,unpack=unpack,
        InCombatLockdown=function() return false end}
    env._G=env
    local root={}
    env.UIParent=root
    local function frame(events)
        local f={parent=root,events={}}
        for _,e in ipairs(events) do f.events[e]=true end
        function f:GetParent() return self.parent end
        function f:SetParent(p) self.parent=p end
        function f:IsEventRegistered(e) return self.events[e]==true end
        function f:UnregisterEvent(e) self.events[e]=nil end
        function f:RegisterEvent(e) self.events[e]=true end
        function f:Hide() end
        function f:IsVisible() return false end
        return f
    end
    env.CreateFrame=function() return frame({}) end
    env.ContainerFrameCombinedBags=frame({"BAG_OPEN","BAG_CLOSED","BAG_CONTAINER_UPDATE","QUEST_ACCEPTED","UNIT_QUEST_LOG_CHANGED"})
    env.ContainerFrame1=frame({"BAG_OPEN","BAG_CLOSED","QUEST_ACCEPTED","UNIT_QUEST_LOG_CHANGED"})
    t.loadModule("Integration/BagWindow.lua",n,env)
    local enabled=true
    n.BagWindow.Initialize({Read=function(key) if key=="bagEnabled" then return enabled end end,Subscribe=function() end})
    n.BagWindow.Apply()
    local bags,one=env.ContainerFrameCombinedBags,env.ContainerFrame1
    assert(bags.parent~=root and one.parent~=root,"bolsas padrão não foram escondidas")
    for _,f in ipairs({bags,one}) do
        equal(f.events.QUEST_ACCEPTED,nil); equal(f.events.UNIT_QUEST_LOG_CHANGED,nil)
        equal(f.events.BAG_OPEN,true,"BAG_OPEN é o caminho do jogo para abrir"); equal(f.events.BAG_CLOSED,true)
    end
    equal(bags.events.BAG_CONTAINER_UPDATE,nil)
    equal(#n.BagWindow.MutedEvents().ContainerFrame1,2)
    -- Desligar a troca: pais e eventos voltam exatamente como estavam.
    enabled=false; n.BagWindow.Apply()
    equal(bags.parent,root); equal(one.parent,root)
    equal(bags.events.BAG_CONTAINER_UPDATE,true); equal(bags.events.QUEST_ACCEPTED,true); equal(one.events.UNIT_QUEST_LOG_CHANGED,true)
    equal(next(n.BagWindow.MutedEvents()),nil)
end)

test("bolsas e profissões: filtros salvos da aba Itens abrem, salvam e apagam pelo perfil, só por clique",function()
    local s=fixtureScene()
    local W=s.n.BagsWindowUI
    local S=s.n.ItemSearch
    bagsFixture(s)
    assert(s.settings.Set("invFilters",S.EncodeSaved({{name="Tecidos",query="tecido"}})))
    assert(W.Toggle(true,"items"))
    local function control(description)
        for _,c in ipairs(W.Surface().controls or {}) do
            if c:IsShown() and c.description==description then return c end
        end
    end
    assert(control("Tecidos"),"filtro salvo fora da linha")
    equal(control("Apagar filtro"),nil,"Apagar sem filtro aberto")
    -- Abrir pelo clique: a busca vira a do filtro, e Apagar aparece para ele.
    local all=#W.Surface().rows
    control("Tecidos").action()
    equal(W.Surface().query,"tecido")
    local rows=#W.Surface().rows
    assert(rows>0 and rows<all,"busca do filtro não filtrou: "..rows.." de "..all)
    assert(control("Apagar filtro"),"Apagar com o filtro aberto")
    -- Salvar a busca atual com outro nome: entra no perfil (texto validado pelo esquema de invFilters).
    W.Query("q:raro")
    assert(W.FinishSave("Raros"))
    local list=S.DecodeSaved(s.settings.Read("invFilters"))
    equal(#list,2); equal(list[2].name,"Raros"); equal(list[2].query,"q:raro")
    equal(W.FinishSave("   "),false,"nome vazio")
    W.Query(""); equal(W.FinishSave("Vazio"),false,"busca vazia")
    -- Apagar: só o escolhido sai.
    assert(W.DeleteSaved(1))
    list=S.DecodeSaved(s.settings.Read("invFilters"))
    equal(#list,1); equal(list[1].name,"Raros")
    for _,entry in ipairs(s.records or {}) do assert(entry.code~="bags_window_failed",entry.message) end
    W.Toggle(false); W.UseFixture(nil)
end)

test("visão de profissões: legado, secundárias, expansões e receitas registradas",function()
    local n=t.core()
    local store,root=n.AccountInventory.Open(nil)
    local P=n.Professions
    local function overview()
        return P.Overview(store.ProfessionData(true),"Player-1-AAA",function(id)
            return {name=id==171 and "Alquimia" or nil,expansion=id==2871 and "Expansão de exemplo" or nil}
        end)
    end
    equal(#overview().characters,0)
    store.SetCharacter("Player-1-AAA",{name="Ágata"},1)
    store.SetCharacter("Player-1-BBB",{name="Jade"},1)
    assert(store.SetProfessionMetadata("Player-1-AAA",{[171]={base=171,rank=50,max=100,kind=1},
        [2871]={base=171,rank=12,max=100,kind=1},[185]={base=185,rank=8,max=100,kind=3}}))
    assert(store.SetProfessionMetadata("Player-1-BBB",{},true,123))
    local account=overview()
    local legacy,empty
    for _,c in ipairs(account.characters) do if c.guid==account.current then legacy=c else empty=c end end
    equal(legacy.read,false); equal(legacy.at,nil)
    equal(empty.read,true); equal(empty.at,123); equal(#empty.cards,3)
    local card=legacy.cards[1]
    equal(card.count,nil); equal(card.latest.id,2871); equal(#card.skills,2)
    equal(card.latest.expansion,"Expansão de exemplo")
    assert(store.RecordProfession(legacy.guid,171,{
        [171]={base=171,rank=50,max=100,kind=1,recipes="42,-43"},
        [2871]={base=171,rank=12,max=100,kind=1,recipes="42,44"},
    },{}))
    for _,c in ipairs(overview().characters) do if c.guid==legacy.guid then equal(c.cards[1].count,2) end end
    equal(root.chars[legacy.guid].professionAt,nil)
end)

test("visão de profissões: janela, busca, paginação, filtro e combate",function()
    local s=scene(1920,1080)
    local n,e=s.n,s.r.env
    t.loadModule("Integration/ProfessionWindow.lua",n,e)
    local ui=n.ProfessionWindow
    ui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    local queries=0
    e.GetProfessions=function() queries=queries+1; error("leitura indevida") end
    ui.UseFixture(n.SelfTestFixtures.ProfessionOverview("muitos"))
    s.combat=true
    assert(not ui.Toggle(true))
    s.combat=false
    assert(ui.Toggle(true))
    assert(ui.IsShown())
    local v=ui.Surface()
    assert(v.frame and v.character and v.card and v.maxOffset>0,t.serialize(s.records))
    equal(v.character.guid,"sample-1")
    ui.Scroll(4); equal(ui.Surface().offset,4)
    v.search:SetText("agata")
    v.search.scripts.OnTextChanged(v.search,true)
    equal(ui.Surface().matches,1)
    equal(ui.Surface().offset,0)
    s.r.advance(2)
    equal(queries,0)
    ui.Toggle(false); ui.UseFixture(nil)
    local bags=n.BagsWindowUI
    assert(bags.OpenProfession("Player-1-AAA",171))
    equal(bags.Tab(),"professions")
    equal(bags.Surface().professions.who,"Player-1-AAA")
    equal(bags.Surface().professions.base,171)
    local view=bags.Surface().professions
    local groups={
        {guid="Player-1-AAA",base=171,id=171,order=1,kind=1,name="Alquimia",rows={}},
        {guid="Player-1-AAA",base=185,id=185,order=1,kind=3,name="Culinária",rows={}},
        {guid="Player-1-BBB",base=171,id=171,order=2,kind=1,name="Alquimia",rows={}},
    }
    n.ProfessionsView.Refresh(view,{groups=groups},"")
    equal(#view.rows,1)
    equal(view.rows[1].group.base,171)
    equal(view.rows[1].group.guid,"Player-1-AAA")
    s.combat=true
    assert(not bags.OpenProfession("Player-1-BBB",185))
    equal(bags.Surface().professions.base,171)
end)
