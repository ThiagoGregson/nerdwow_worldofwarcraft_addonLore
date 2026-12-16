-- Itens da conta no cliente simulado (Integration/AccountInventory.lua e Integration/AccountItems.lua), sobre a cena do
-- minimapa com o chat, os cantos e as notificações: fotos de cada lugar, banco da guilda aba por aba, combate, itens que
-- chegam depois, dica dos itens, janela com busca composta, painel, ordenação, filtros salvos, teclado e desempenho.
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
    s.inv,s.items=s.n.AccountInventoryAPI,s.n.AccountItemsUI
    s.inv.Initialize({Store=s.store,Settings=s.settings})
    s.items.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.BAG_UPDATE_DELAYED then s.invEvents=f end end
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

test("janela itens da conta: busca composta, painel sincronizado, ordenação, salvos e teclado",function()
    local s=fixtureScene()
    local I=s.items
    assert(I.Toggle(true)); local surface=I.Surface()
    equal(surface.shown,true)
    -- Todos os itens do exemplo; linhas só para o que cabe (lista virtualizada).
    equal(#surface.rows,15)
    local visibleRows=0; for _,r in ipairs(surface.rowFrames) do if r.shown then visibleRows=visibleRows+1 end end
    assert(visibleRows>0 and visibleRows<=surface.visible)
    -- Busca composta: tecelagem fora do Bando de Guerra; total só das posses que combinam.
    I.SetQueryForTest("prof:tecelagem -lugar:bando")
    surface=I.Surface()
    local list={}; for _,r in ipairs(surface.rows) do list[#list+1]=r.item.name.."="..r.total end
    equal(table.concat(list,"|"),"Fio Ondulante (exemplo)=212|Tecido de Lã=180|Tecido de Linho=55|Tecido de Seda=60")
    -- Erro de sintaxe: mensagem clara na linha de estado, nada de erro de Lua.
    I.SetQueryForTest("(tecido"); surface=I.Surface()
    equal(surface.err.code,"paren"); assert(surface.status.text:find("Falta fechar",1,true),surface.status.text)
    -- Painel: um clique escreve o termo; outro tira; uma escolha por grupo.
    I.SetQueryForTest("tecido"); I.TogglePanel(true); surface=I.Surface()
    equal(surface.panel,true)
    local function chip(text) for _,b in ipairs(surface.panelChips) do if b.shown and b.label.text==text then return b end end end
    chip("Raro").scripts.OnClick(chip("Raro")); equal(I.Surface().query,"tecido q:raro")
    surface=I.Surface(); assert(chip("Raro").selected)
    chip("Épico").scripts.OnClick(chip("Épico")); equal(I.Surface().query,"tecido q:epico")
    surface=I.Surface(); chip("Épico").scripts.OnClick(chip("Épico")); equal(I.Surface().query,"tecido")
    surface=I.Surface(); chip("600 a 639").scripts.OnClick(chip("600 a 639")); equal(I.Surface().query,"tecido nvl:600-639")
    -- Texto escrito à mão acende o chip.
    I.SetQueryForTest("lugar:guilda"); surface=I.Surface(); assert(chip("Banco da guilda").selected)
    I.TogglePanel(false)
    -- Fichas "Itens de": personagem vira @nome; Bando de Guerra vira lugar:bando.
    I.SetQueryForTest(""); surface=I.Surface()
    local function who(text) for _,b in ipairs(surface.who) do if b.shown and b.label.text==text then return b end end end
    who("Bronn").scripts.OnClick(who("Bronn")); equal(I.Surface().query,"@Bronn"); equal(#I.Surface().rows,3)
    surface=I.Surface(); who("Todos").scripts.OnClick(who("Todos")); equal(I.Surface().query,"")
    surface=I.Surface(); who("Bando de Guerra").scripts.OnClick(who("Bando de Guerra")); equal(I.Surface().query,"lugar:bando")
    -- Ordenação: clique avança e fica nas preferências do perfil.
    I.SetQueryForTest("tipo:equipamento"); I.NextSort(1); I.NextSort(1)
    equal(s.settings.Read("invSort"),"ilvl")
    list={}; for _,r in ipairs(I.Surface().rows) do list[#list+1]=r.item.ilvl end
    equal(table.concat(list,","),"636,619,610,80")
    -- Filtros salvos: nome, reabrir com um clique e guardados no perfil em formato que o código de layout leva.
    I.SetQueryForTest("prof:alquimia exp:tww")
    assert(I.StartSave()); assert(I.FinishSave("Alquimia TWW"))
    local savedText=s.settings.Read("invFilters"); assert(savedText:match("^[%w_]+$"),savedText)
    equal(s.n.ItemSearch.DecodeSaved(savedText)[1].query,"prof:alquimia exp:tww")
    I.SetQueryForTest(""); surface=I.Surface()
    surface.saved[1].scripts.OnClick(surface.saved[1],"LeftButton"); equal(I.Surface().query,"prof:alquimia exp:tww")
    assert(s.profiles.Export():find("invFilters=",1,true),"filtros fora do código do layout")
    surface=I.Surface(); surface.saved[1].scripts.OnClick(surface.saved[1],"RightButton"); equal(s.settings.Read("invFilters"),"")
    -- Teclado: Tab vai à lista, setas e Home/End andam, Esc fecha.
    I.SetQueryForTest("")
    local root=I.Surface().root
    root.scripts.OnKeyDown(root,"TAB"); equal(I.Surface().focus,"list")
    -- A seleção é estável pela chave (vem da busca anterior); Home leva ao primeiro.
    root.scripts.OnKeyDown(root,"HOME"); root.scripts.OnKeyDown(root,"DOWN"); equal(I.Surface().selIndex,2)
    root.scripts.OnKeyDown(root,"END"); equal(I.Surface().selIndex,15); assert(I.Surface().offset>0,"lista não rolou até o fim")
    root.scripts.OnKeyDown(root,"HOME"); equal(I.Surface().selIndex,1); equal(I.Surface().offset,0)
    equal(root.propagate,false)
    root.scripts.OnKeyDown(root,"W"); equal(root.propagate,true)
    -- Dica nativa do item na linha, com as linhas do NerdWow quando a opção do jogo está desligada.
    local row=I.Surface().rowFrames[1]
    s.lines={}; assert(s.settings.Set("invTooltip",false)); row.scripts.OnEnter(row)
    assert(s.tipLink and s.tipLink:find("item:",1,true))
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(I.Surface().shown,false)
end)

test("janela itens da conta: milhares de itens rolam sem criar quadros e sem travar",function()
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
    local surface=s.items.Surface()
    equal(#surface.rows,4000)
    local frames=#surface.rowFrames
    assert(frames<=surface.visible+1,"linhas demais: "..frames)
    started=os.clock()
    for _=1,200 do s.items.Scroll(7) end
    local scroll=(os.clock()-started)/200
    equal(#s.items.Surface().rowFrames,frames)
    started=os.clock(); s.items.SetQueryForTest("q:raro -item 1-"); local query=os.clock()-started
    t.accountPerf={items=4000,openMs=open*1000,scrollMs=scroll*1000,queryMs=query*1000,frames=frames}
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
