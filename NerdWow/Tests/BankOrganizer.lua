-- Organização dos bancos (Inventory/BankOrganizer.lua): Lua puro. Dev/Organização-dos-bancos.md.
-- Ordem nas duas direções, conversão do espaço para a coluna em cada banco, pilhas juntadas, aba cheia, categorias
-- exclusivas (0.31.0), sem categoria, sem expansão, outro personagem e permissões da guilda; o plano simulado termina com
-- tudo no lugar.
local t=...
local test,equal=t.test,t.equal

-- Itens de exemplo (dados como Integration/AccountInventory.lua os entrega, com a pilha máxima).
local ITEMS={
    ["100"]={itemID=100,name="Micoflor",quality=1,classID=7,subclassID=9,subclassName="Erva",expansion=10,baseLevel=70,stack=200},
    ["101"]={itemID=101,name="Lótus Dourado",quality=2,classID=7,subclassID=9,subclassName="Erva",expansion=10,baseLevel=80,stack=200},
    ["102"]={itemID=102,name="Folha de Paz",quality=1,classID=7,subclassID=9,subclassName="Erva",expansion=0,baseLevel=5,stack=200},
    ["103"]={itemID=103,name="Erva sem Origem",quality=1,classID=7,subclassID=9,subclassName="Erva",expansion=nil,baseLevel=1,stack=200},
    ["104"]={itemID=104,name="Raiz de Terramar",quality=1,classID=7,subclassID=9,subclassName="Erva",expansion=4,baseLevel=40,stack=200},
    ["200"]={itemID=200,name="Tecido de Linho",quality=1,classID=7,subclassID=5,subclassName="Tecido",expansion=0,baseLevel=5,stack=200},
    ["201"]={itemID=201,name="Fio Ondulante",quality=2,classID=7,subclassID=5,subclassName="Tecido",expansion=10,baseLevel=70,stack=200},
    ["300"]={itemID=300,name="Poção de Cura",quality=1,classID=0,subclassID=1,subclassName="Poção",expansion=10,baseLevel=70,stack=20},
    ["400"]={itemID=400,name="Pedra Estranha",quality=0,classID=15,subclassID=0,subclassName="Lixo",expansion=nil,stack=1},
    ["500"]={itemID=500,name="Elmo Rúnico",quality=4,classID=4,subclassID=4,subclassName="Placa",expansion=10,ilvl=636,reqLevel=80,bindType=1,stack=1,appearance="tenho"},
    ["501"]={itemID=501,name="Elmo Antigo",quality=3,classID=4,subclassID=4,subclassName="Placa",expansion=10,ilvl=610,reqLevel=80,bindType=2,stack=1,appearance="tenho"},
    ["900"]={pending=true,itemID=900},
    -- 0.31.0: Metal e Pedra (o jogo junta minério e barra): o minério e a pedra estão na semente da tabela de coleta; as barras
    -- e o minério novo, não.
    ["2770"]={itemID=2770,name="Minério de Cobre",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=0,baseLevel=1,stack=200},
    ["2835"]={itemID=2835,name="Pedra Bruta",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=0,baseLevel=1,stack=200},
    ["3575"]={itemID=3575,name="Barra de Ferro",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=0,baseLevel=25,stack=200},
    ["3577"]={itemID=3577,name="Barra de Ouro",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=0,baseLevel=30,stack=1000},
    ["12359"]={itemID=12359,name="Barra de Tório",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=0,baseLevel=50,stack=200},
    ["250000"]={itemID=250000,name="Minério Novo",quality=1,classID=7,subclassID=7,subclassName="Metal e Pedra",expansion=11,baseLevel=80,stack=200},
    ["2589"]={itemID=2589,name="Tecido de Linho Grosso",quality=1,classID=7,subclassID=5,subclassName="Tecido",expansion=0,baseLevel=5,stack=200},
}
local function info(key) return ITEMS[key] or ITEMS[type(key)=="string" and key:match("^%d+")] or {pending=true} end
local function O() return t.core().BankOrganizer end
-- 0.31.0: catálogo de categorias (as prontas mais o modelo do jogador).
local function catalog(model) return O().Catalog(model,{chars={}}) end
-- Regra da aba: id ou lista de categorias, "misc" (Diversos) ou nil (sem regra).
local function ruleOf(accept,dir)
    if accept==nil then return {dir=dir} end
    if accept=="misc" then return {misc=true,dir=dir} end
    if type(accept)=="string" then accept={accept} end
    return {accept=accept,dir=dir}
end
local function tab(ci,slots,accept,dir,items,extra)
    local c={id=5+ci,key="bank:G-1:"..(5+ci),label="Aba "..ci,slots=slots,rule=ruleOf(accept,dir),items=items or {}}
    for k,v in pairs(extra or {}) do c[k]=v end
    return c
end
-- Executa os passos simulados e devolve o estado final.
local function run(scope,plan)
    local Org=O()
    local state=Org.CopyState(scope)
    for _,step in ipairs(plan.steps) do Org.Apply(state,step,scope) end
    return state
end
local function names(state,ci,slots)
    local out={}
    for s=1,slots do local e=state[ci][s]; out[#out+1]=e and (ITEMS[e.item].name.."×"..e.count) or "-" end
    return table.concat(out,", ")
end

test("organizar junções: Barra de Ouro, vínculo, variante e retiradas da guilda",function()
    local Org=O()
    for _,kind in ipairs({"bank","warband","guild"}) do
        local scope={kind=kind,info=info,catalog=catalog(),containers={
            tab(1,6,"fer","asc",{{item="3577",count=7},{item="3577",count=32},
                {item="3577",count=5,bound=true},{item="3577:9",count=11}},
                {bank=kind,guild=kind=="guild",perm=kind=="guild" and {deposit=true,withdraw=0} or nil})}}
        local plan=Org.Plan(scope)
        local result=run(scope,plan)
        equal(plan.merges,1); equal(#Org.Verify(plan,result),0); equal(Org.IncompletePairs(scope,result),0)
        local found
        for _,e in pairs(result[1]) do
            if e.item=="3577" and not e.bound then found=e.count end
        end
        equal(found,39)
        equal(next(plan.withdrawals or {}),nil)
    end
    local scope={kind="guild",info=info,catalog=catalog(),containers={
        tab(1,5,"fer","asc",{{item="3577",count=7}},{guild=true,perm={deposit=true,withdraw=0}}),
        tab(2,5,"her","asc",{{item="3577",count=32}},{guild=true,perm={deposit=true,withdraw=1}})}}
    local plan=Org.Plan(scope)
    equal(plan.steps[1].type,"merge"); equal(plan.withdrawals[2],1)
    equal(run(scope,plan)[1][1].count,39)
    scope.containers[2].perm.withdraw=0
    plan=Org.Plan(scope)
    equal(plan.merges,0); equal(run(scope,plan)[2][1].count,32)
end)

test("organizar junções: Guardar completa antes de abrir espaço e respeita o limite do item",function()
    local Org=O()
    for _,kind in ipairs({"bank","warband","guild"}) do
        local scope={kind=kind,mode="stow",guildMode=kind=="guild" and "depositar" or nil,info=info,catalog=catalog(),containers={
            tab(1,6,"fer","asc",{[3]={item="3577",count=975}},{bank=kind,guild=kind=="guild"}),
            {bag=true,id=0,slots=1,items={{item="3577",count=32}}}}}
        if kind=="guild" then
            local bagItem=scope.containers[2].items[1]
            bagItem.carry=true; bagItem.carryCount=17
        end
        local plan=Org.Plan(scope)
        local step=plan.steps[1]
        equal(step.type,"merge"); equal(step.count,25); equal(step.split,true); equal(step.to.slot,3)
        local state=run(scope,plan)
        equal(Org.IncompletePairs(scope,state),0); equal(state[2][1],nil)
        local full,rest
        for _,e in pairs(state[1]) do if e.count==1000 then full=e else rest=e end end
        assert(full and rest); equal(rest.count,7)
        if kind=="guild" then equal(state[1][3].count,1000); equal(plan.freeAfter,4) end
    end
end)

test("organizar: espaço vira coluna e linha como o código da Blizzard em cada banco",function()
    local Org=O()
    -- Banco do personagem e Bando de Guerra: 7 linhas por coluna (GenerateColumnMajorItemSlotsForSelectedTab).
    local c,r=Org.Position("bank",1); equal(c,1); equal(r,1)
    c,r=Org.Position("bank",7); equal(c,1); equal(r,7)
    c,r=Org.Position("bank",8); equal(c,2); equal(r,1)
    c,r=Org.Position("warband",98); equal(c,14); equal(r,7)
    -- Button8 inicia a segunda coluna de cada grupo.
    c,r=Org.Position("guild",14); equal(c,2); equal(r,7)
    c,r=Org.Position("guild",15); equal(c,3); equal(r,1)
    c,r=Org.Position("guild",98); equal(c,14); equal(r,7)
    -- Por linhas (ShouldUsePlayerBagsInBank: 8 por linha): a ordem por coluna é convertida.
    c,r=Org.Position("bank",9,8); equal(c,1); equal(r,2)
    equal(table.concat(Org.FillOrder("bank",20,8),","),"1,9,17,2,10,18,3,11,19,4,12,20,5,13,6,14,7,15,8,16")
    -- Por coluna a numeração já é a ordem de preenchimento.
    equal(table.concat(Org.FillOrder("guild",5),","),"1,2,3,4,5")
end)

test("organizar: ordem por expansão e nível nas duas direções, sem expansão sempre no fim",function()
    local Org=O()
    local list={}
    for _,k in ipairs({"100","101","102","103","104"}) do list[#list+1]={key=k,item=ITEMS[k],count=1} end
    local function order(dir)
        local copy={}; for i,v in ipairs(list) do copy[i]=v end
        table.sort(copy,function(a,b) return Org.Before(a,b,dir) end)
        local out={}; for _,v in ipairs(copy) do out[#out+1]=v.item.name end
        return table.concat(out," | ")
    end
    equal(order("asc"),"Folha de Paz | Raiz de Terramar | Micoflor | Lótus Dourado | Erva sem Origem")
    equal(order("desc"),"Lótus Dourado | Micoflor | Raiz de Terramar | Folha de Paz | Erva sem Origem")
    -- Mesmo item e nível: qualidade, nome, ID; equipamento usa o nível com bônus; sem nível usa o exigido.
    equal(Org.Level(ITEMS["500"]),636); equal(Org.Level({reqLevel=30}),30); equal(Org.Level({}),0)
    -- Pilha cheia antes da incompleta do mesmo item (resultado estável).
    equal(Org.Before({key="100",item=ITEMS["100"],count=200},{key="100",item=ITEMS["100"],count=12},"asc"),true)
end)

test("organizar: categorias, edições e regras das abas vão ao perfil em texto seguro, e as regras antigas migram",function()
    local Org=O()
    -- Modelo: só as diferenças do padrão (edições, personalizadas, "fica comigo" e a ordem dos bancos), em texto seguro.
    equal(Org.EncodeModel(Org.EmptyModel()),"v_091")
    local model={edits={min={plus={},minus={2835}},her={plus={2589},minus={}},fer={plus={},minus={}}},
        custom={{id="c1",name="Forjador",icon="INV_Hammer_09",color="FFB067",include={"min","xyz"},plus={2589},minus={},query=nil},
            {id="min",name="Sobrescreve pronta",include={}},{id="c2",name=string.rep("x",40),include={}}},
        keep={500,500,-3},order={min="bando",her="outra"}}
    local text=Org.EncodeModel(model)
    assert(not text:find("[^%w_]"),"texto fora de [A-Za-z0-9_]")
    equal(Org.ValidModel(text),true)
    local back=Org.DecodeModel(text)
    -- Edição vazia, id de pronta, nome longo, categoria desconhecida, repetido e negativo saem; nomes de categorias prontas não vão ao texto.
    equal(back.edits.fer,nil); equal(table.concat(back.edits.min.minus,","),"2835"); equal(table.concat(back.edits.her.plus,","),"2589")
    equal(#back.custom,1); equal(back.custom[1].name,"Forjador"); equal(table.concat(back.custom[1].include,","),"min"); equal(back.custom[1].color,"ffb067")
    equal(table.concat(back.keep,","),"500"); equal(back.order.min,"bando"); equal(back.order.her,nil)
    equal(Org.EncodeModel(back),text)
    assert(not Org.EncodeModel(back):find("Mineracao",1,true))
    equal(Org.ValidModel("abc-def"),false); equal(Org.ValidModel(""),true)
    equal(Org.NewCategoryID(back),"c2")
    -- Migração dos grupos da 0.28.0 a 0.30.0: os prontos viram as categorias prontas; os do jogador, categorias com a busca.
    local legacy=Org.EncodeGroups({{id="min",name="Mineração",query="prof:mineracao"},{id="g1",name="Níveis altos",query='nvl=600 "pedra"',icon="INV_Misc_Gem_01"}})
    equal(Org.ValidGroups(legacy),true)
    local m,migrated=Org.ModelFromSettings("",legacy)
    equal(migrated,true); equal(#m.custom,1); equal(m.custom[1].id,"g1"); equal(m.custom[1].query,'nvl=600 "pedra"')
    local m2=Org.ModelFromSettings(Org.EncodeModel(Org.EmptyModel()),legacy); equal(#m2.custom,0)
    -- Regras: chave estável por banco e aba, lista ordenada de categorias, Diversos e direção (padrão "asc").
    local rules=Org.SetTabRule({},"bank:Player-1-0ABC:7",{accept={"min","fer"},dir="desc"})
    rules=Org.SetTabRule(rules,"warband:16",{accept={"alf"}})
    rules=Org.SetTabRule(rules,"guild:Casa Nerd-Azralon:3",{misc=true})
    local encoded=Org.EncodeTabs(rules)
    equal(Org.ValidTabs(encoded),true)
    local decoded=Org.DecodeTabs(encoded)
    equal(#decoded,3); equal(table.concat(Org.TabRule(decoded,"bank:Player-1-0ABC:7").accept,","),"min,fer"); equal(Org.TabRule(decoded,"bank:Player-1-0ABC:7").dir,"desc")
    equal(Org.TabRule(decoded,"guild:Casa Nerd-Azralon:3").misc,true); equal(#Org.TabRule(decoded,"warband:17").accept,0)
    -- Diversos com categorias: Diversos vence (só sobras); sem nada e "asc", a regra sai.
    equal(#Org.TabRule(Org.SetTabRule(decoded,"warband:16",{misc=true}),"warband:16").accept,0)
    equal(#Org.DecodeTabs(Org.EncodeTabs(Org.SetTabRule(decoded,"warband:16",{accept={}}))),2)
    -- Regras gravadas pela 0.28.0 a 0.30.0 (chave, grupo, direção) continuam válidas e migram ao ler: grupo -> lista de uma
    -- categoria ("Poções e frascos" vira Alquimia); "diversos" -> Diversos.
    local function esc(v) return (v:gsub("[^%w]",function(c) return string.format("_%02X",c:byte()) end)) end
    local old=esc("bank:Player-1-0ABC:7\tmin\tdesc\nwarband:16\tdiversos\tasc\nguild:Casa Nerd-Azralon:3\tpocoes\tasc")
    equal(Org.ValidTabs(old),true)
    local migratedTabs=Org.DecodeTabs(old)
    equal(table.concat(Org.TabRule(migratedTabs,"bank:Player-1-0ABC:7").accept,","),"min"); equal(Org.TabRule(migratedTabs,"bank:Player-1-0ABC:7").dir,"desc")
    equal(Org.TabRule(migratedTabs,"warband:16").misc,true); equal(table.concat(Org.TabRule(migratedTabs,"guild:Casa Nerd-Azralon:3").accept,","),"alq")
    equal(Org.ValidTabs(Org.EncodeTabs(migratedTabs)),true)
    equal(Org.ValidTabs(esc("bank:x\tmin")),false)
    local kind,owner,n=Org.ParseTabKey("guild:Casa Nerd-Azralon:3"); equal(kind,"guild"); equal(owner,"Casa Nerd-Azralon"); equal(n,3)
    equal(Org.ParseTabKey("lixo"),nil)
end)

test("organizar: plano junta pilhas, ordena por coluna, tira o que a aba não aceita e termina conferido",function()
    local Org=O()
    -- Aba 1 (Herborismo, antiga → nova) bagunçada; aba 2 (Tecidos) com uma erva e um tecido; um item sem categoria na aba 1.
    local scope={kind="bank",mode="organize",info=info,catalog=catalog(),containers={
        tab(1,8,"her","asc",{[1]={item="100",count=50},[2]={item="400",count=1},[3]={item="102",count=30},[5]={item="100",count=170},[6]={item="200",count=20}}),
        tab(2,4,"alf","asc",{[1]={item="104",count=10},[3]={item="201",count=5},[4]={item="200",count=7}}),
    }}
    local plan=Org.Plan(scope)
    equal(plan.failure,nil)
    -- Micoflor 50 + 170 = 200 + 20: uma pilha juntada; o tecido 20 + 7 também.
    equal(plan.merges,2)
    -- 0.29.0: a pedra (sem categoria) não é aceita pela aba e precisa sair; sem Diversos nem bolsas no escopo, fica "fora do
    -- lugar, sem destino", com os motivos, e ocupa o espaço 2. O tecido sai para a aba de Tecidos; a erva, para a de Herborismo.
    equal(#plan.stranded,1); equal(plan.stranded[1].stack.item.name,"Pedra Estranha"); equal(plan.fixed[1][2],true)
    equal(table.concat(plan.stranded[1].reasons,", "),"sem categoria, sem aba de Diversos, sem espaço nas bolsas")
    local out={}; for _,ev in ipairs(plan.evicted) do out[#out+1]=ev.stack.item.name..">"..ev.to end
    equal(table.concat(out,","),"Tecido de Linho>tab,Raiz de Terramar>tab")
    -- As ervas da aba 1 ficam (já numa aba que aceita): 4 pilhas, mais o tecido da aba 2.
    equal(plan.counts.kept,5)
    local state=run(scope,plan)
    -- Aba 1 por coluna: Folha de Paz (clássico), Raiz (MoP), Micoflor 200 e 20 (TWW); o espaço 2 é da pedra.
    equal(names(state,1,8),"Folha de Paz×30, Pedra Estranha×1, Raiz de Terramar×10, Micoflor×200, Micoflor×20, -, -, -")
    equal(names(state,2,4),"Tecido de Linho×27, Fio Ondulante×5, -, -")
    equal(#Org.Verify(plan,state),0)
    -- Direção inversa: mais nova primeiro, sem expansão continua no fim.
    scope.containers[1].rule.dir="desc"
    scope.containers[1].items[8]={item="103",count=4}
    plan=Org.Plan(scope)
    state=run(scope,plan)
    equal(names(state,1,8),"Micoflor×200, Pedra Estranha×1, Micoflor×20, Raiz de Terramar×10, Folha de Paz×30, Erva sem Origem×4, -, -")
    equal(#Org.Verify(plan,state),0)
    -- Rodar de novo no resultado: nada a fazer.
    scope.containers[1].items=state[1]; scope.containers[2].items=state[2]
    equal(Org.Plan(scope).moves,0)
end)

test("organizar: a mesma categoria em duas abas: a segunda recebe só o que não coube na primeira; quem já está fica",function()
    local Org=O()
    -- Duas abas de Herborismo e uma aba sem regra com ervas. A Micoflor já está na segunda aba de Herborismo: fica, mesmo com
    -- espaço na primeira. As ervas de fora vão para a primeira até encher e o resto para a segunda.
    local scope={kind="warband",info=info,catalog=catalog(),containers={
        tab(1,2,"her","asc",{[1]={item="101",count=2}}),
        tab(2,4,"her","asc",{[1]={item="100",count=5}}),
        tab(3,4,nil,"asc",{[1]={item="102",count=9},[2]={item="104",count=1},[3]={item="103",count=4},[4]={item="400",count=1}}),
    }}
    local plan=Org.Plan(scope)
    local state=run(scope,plan)
    equal(names(state,1,2),"Folha de Paz×9, Lótus Dourado×2")
    equal(names(state,2,4),"Raiz de Terramar×1, Micoflor×5, Erva sem Origem×4, -")
    -- A aba sem regra não é organizada: a pedra (sem categoria) fica, com o motivo.
    equal(names(state,3,4),"-, -, -, Pedra Estranha×1")
    equal(#plan.stays,1); equal(plan.stays[1].reason,"sem categoria")
    equal(plan.counts.kept,2); equal(plan.counts.moved,3)
    equal(#Org.Verify(plan,state),0)
end)

test("organizar: Guardar traz das bolsas para a posição certa e respeita o que o banco não aceita",function()
    local Org=O()
    local bags={id=0,key="bags",label="Bolsas",slots=4,bag=true,items={[1]={item="102",count=20},[2]={item="100",count=30},[3]={item="400",count=1},[4]={item="500",count=1,bound=true}}}
    local scope={kind="warband",mode="stow",info=info,catalog=catalog(),containers={
        tab(1,4,"her","asc",{[1]={item="100",count=170},[2]={item="501",count=1}}),
        tab(2,2,"equip","asc",{}),
        bags,
    },allowed=function(item,holder) return not (holder.bound and item.bindType==1) end}
    local plan=Org.Plan(scope)
    -- Elmo vinculado ao personagem não vai ao Bando de Guerra: fica na bolsa, com o motivo.
    equal(#plan.stays,1); equal(plan.stays[1].stack.item.name,"Elmo Rúnico"); equal(plan.stays[1].reason,"o Bando de Guerra não aceita (vinculado ao personagem)")
    local state=run(scope,plan)
    -- Folha (clássico) antes da Micoflor (170 + 30 = 200, uma só pilha); o elmo antigo foi para a aba de Equipamentos.
    equal(names(state,1,4),"Folha de Paz×20, Micoflor×200, -, -")
    equal(names(state,2,2),"Elmo Antigo×1, -")
    equal(names(state,3,4),"-, -, Pedra Estranha×1, Elmo Rúnico×1")
    equal(#Org.Verify(plan,state),0)
    -- Nenhuma troca leva coisa do banco para a bolsa: o alvo ocupado é esvaziado antes (estacionar).
    for _,step in ipairs(plan.steps) do assert(not (step.type=="swap" and scope.containers[step.from.ci].bag),"troca com a bolsa") end
end)

test("organizar: guilda respeita depósito, retiradas e itens sem dados",function()
    local Org=O()
    local function gtab(ci,accept,items,perm)
        local c=tab(ci,6,accept,"asc",items,{key="guild:Casa-Azralon:"..ci,id=ci,perm=perm}); return c
    end
    local scope={kind="guild",info=info,catalog=catalog(),containers={
        gtab(1,"her",{[1]={item="200",count=10},[2]={item="100",count=5}},{view=true,deposit=true,withdraw=-1}),
        gtab(2,"alf",{[1]={item="101",count=3},[2]={item="900",count=1}},{view=true,deposit=false,withdraw=-1}),
        gtab(3,nil,{[1]={item="102",count=2},[2]={item="201",count=8}},{view=true,deposit=true,withdraw=0}),
        gtab(4,nil,{[1]={item="104",count=4}},{view=true,deposit=true,withdraw=1}),
    }}
    local plan=Org.Plan(scope)
    -- Aba 2 sem depósito não recebe: Tecidos fica sem aba (bloqueio listado); o tecido da aba 1 fica sem destino.
    local reasons={}
    for _,b in ipairs(plan.blocked) do reasons[#reasons+1]=b.reason end
    assert(table.concat(reasons,","):find("deposit",1,true),table.concat(reasons,","))
    -- Item sem dados não se move e é contado.
    equal(plan.pending,1)
    local state=run(scope,plan)
    -- Aba 3 sem retiradas: nada sai dela. Aba 4 com 1 retirada: a Raiz vai para Herborismo (cada passo entre abas gasta 1).
    equal(names(state,3,2),"Folha de Paz×2, Fio Ondulante×8")
    equal(plan.withdrawals[4],1)
    equal(names(state,1,3),"Tecido de Linho×10, Raiz de Terramar×4, Micoflor×5")
    -- Retiradas a mais que as restantes viram bloqueio do plano.
    scope.containers[4].items[2]={item="101",count=1}
    plan=Org.Plan(scope)
    local limit
    for _,b in ipairs(plan.blocked) do if b.reason=="withdraw" then limit=b end end
    assert(limit and limit.need==2 and limit.left==1,"limite de retiradas não apontado")
end)

test("organizar: tarefas para outros personagens só com o que pode ir ao Bando de Guerra ou à guilda",function()
    local Org=O()
    local cat=catalog()
    -- 0.31.0: Herborismo tem aba na guilda e no Bando de Guerra: a guilda vem primeiro (padrão), salvo a ordem da categoria.
    local rules=Org.CleanTabs({{key="warband:16",accept={"alf"}},{key="guild:Casa-Azralon:2",accept={"her"}},{key="guild:Outra-Azralon:1",accept={"equip"}},
        {key="bank:G-2:6",accept={"equip"}},{key="warband:17",accept={"her"}}})
    local holdings={
        {kind="char",owner="G-2",place="bags",tab=1,item="200",count=40},
        {kind="char",owner="G-2",place="bank",tab=1,item="200",count=20},
        {kind="char",owner="G-2",place="bags",tab=1,item="100",count=15},
        {kind="char",owner="G-3",place="bags",tab=1,item="500",count=1,bound=true},
        {kind="char",owner="G-3",place="equip",tab=1,item="501",count=1},
        {kind="char",owner="G-1",place="bags",tab=1,item="201",count=3},
        {kind="warband",owner="warband",place="warband",tab=1,item="200",count=9},
    }
    local tasks=Org.Tasks(holdings,cat,rules,info,"G-1","Casa-Azralon")
    -- Elu (G-2): 60 de linho para o Bando de Guerra (bolsas + banco somam) e 15 de Micoflor para a guilda dele.
    -- O elmo vinculado, o equipado, o personagem atual e a guilda de outra chave não entram.
    equal(#tasks,2)
    equal(tasks[1].owner,"G-2"); equal(tasks[1].name,"Micoflor"); equal(tasks[1].key,"guild:Casa-Azralon:2"); equal(tasks[1].count,15)
    equal(tasks[2].name,"Tecido de Linho"); equal(tasks[2].count,60); equal(tasks[2].kind,"warband")
    -- Ordem da categoria: Bando de Guerra antes da guilda; "fica comigo" não vira tarefa.
    tasks=Org.Tasks(holdings,catalog({order={her="bando"},keep={200}}),rules,info,"G-1","Casa-Azralon")
    equal(#tasks,1); equal(tasks[1].name,"Micoflor"); equal(tasks[1].key,"warband:17")
end)

test("organizar: tarefa é riscada quando a base vê o item sair do personagem e some depois de 7 dias",function()
    local Org=O()
    local fresh={{owner="G-2",item="200",count=60,key="warband:16"},{owner="G-2",item="100",count=15,key="guild:Casa-Azralon:2"}}
    local list=Org.UpdateTasks({},fresh,1000,{["warband:16"]="Alfaiataria"})
    equal(#list,2); equal(list[1].label,"Alfaiataria"); equal(list[1].done,nil)
    -- O linho saiu do personagem (a base viu): riscada; a Micoflor continua com a quantidade nova.
    local crossed
    list,crossed=Org.UpdateTasks(list,{{owner="G-2",item="100",count=10,key="guild:Casa-Azralon:2"}},2000)
    equal(crossed,1); equal(list[1].done,2000); equal(list[2].count,10)
    -- A base guarda e devolve a lista (campo aditivo, esquema 1).
    local A=t.core().AccountInventory
    local h,root=A.Open(nil)
    equal(h.SetTasks(list),true); equal(#h.Tasks(),2)
    local reopened=A.Open(root)
    equal(reopened.Tasks()[1].done,2000)
    equal(#A.CleanTasks({{owner="G-2"},{owner="G-2",item="1",count=1,key="warband:15",created=1}}),1)
    -- Riscada há mais de 7 dias sai.
    list=Org.UpdateTasks(list,{{owner="G-2",item="100",count=10,key="guild:Casa-Azralon:2"}},2000+Org.TASK_KEEP+1)
    equal(#list,1)
end)

test("organizar: estado que muda no meio (servidor lento, outro movimento) continua do lugar certo",function()
    local Org=O()
    local scope={kind="bank",info=info,catalog=catalog(),containers={
        tab(1,5,"her","asc",{[1]={item="100",count=10},[2]={item="101",count=1},[4]={item="102",count=3}}),
    }}
    local plan=Org.Plan(scope)
    local state=Org.CopyState(scope)
    -- Só o primeiro passo chega; depois alguém tira a Folha de Paz do banco. O próximo passo é recalculado do estado.
    Org.Apply(state,plan.steps[1],scope)
    state[1][1]=state[1][1] and state[1][1].item=="102" and nil or state[1][1]
    for slot,e in pairs(state[1]) do if e.item=="102" then state[1][slot]=nil end end
    local step,why=Org.NextStep(scope,plan,state)
    -- Sem a origem do alvo, a execução para com o motivo (a conferência final lista o que faltou).
    while step do Org.Apply(state,step,scope); step,why=Org.NextStep(scope,plan,state) end
    equal(why,"no_source")
    local wrong=Org.Verify(plan,state)
    assert(#wrong>=1 and wrong[1].want.item=="102","conferência não apontou a Folha de Paz")
end)

-- Execução no cliente simulado (Integration/BankOrganizer.lua) -----------------------------------------------------------
-- Banco simulado com travas: pegar trava a origem; pôr trava as duas pontas até o "servidor" responder (m.respond). Pôr numa
-- pilha do mesmo item junta até a pilha máxima; pôr em outro item troca (só pilha inteira). O cursor é o do jogo.
local LIVE={
    [100]={"Micoflor",1,7,9,10,70,200},[101]={"Lótus Dourado",2,7,9,10,80,200},[102]={"Folha de Paz",1,7,9,0,5,200},
    [104]={"Raiz de Terramar",1,7,9,4,40,200},[200]={"Tecido de Linho",1,7,5,0,5,200},[201]={"Fio Ondulante",2,7,5,10,70,200},
    [400]={"Pedra Estranha",0,15,0,nil,1,1},
}
local function liveLink(id) return "|cffffffff|Hitem:"..id.."|h["..LIVE[id][1].."]|h|r" end
local function orgScene(options)
    options=options or {}
    local s=t.configuration.accountScene(1920,1080,{enter=false})
    local env=s.r.env
    local m={bags={},cursor=nil,calls={},inFlight=0,maxInFlight=0,guild=options.guild}
    s.m=m
    env.debugprofilestop=function() return s.r.now*1000 end
    -- C_Timer como no jogo: assíncrono, no relógio simulado. coroutine como no jogo (o plano grande é preparado em fatias).
    env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    env.coroutine=coroutine
    env.InCombatLockdown=function() return s.combat==true end
    env.IsControlKeyDown=function() return s.ctrl==true end
    env.IsShiftKeyDown=function() return s.shift==true end
    local function bag(id) m.bags[id]=m.bags[id] or {n=0}; return m.bags[id] end
    function s.setBag(id,n,items) local b={n=n}; for slot,e in pairs(items or {}) do b[slot]={id=e[1],count=e[2]} end; m.bags[id]=b end
    local function lockedAny() for _,b in pairs(m.bags) do for slot=1,b.n do if b[slot] and b[slot].locked then return true end end end; return false end
    local function place(b2,slot)
        local c=m.cursor
        local src=m.bags[c.bag][c.slot]
        local dst=b2[slot]
        if not dst then
            b2[slot]={id=src.id,count=c.count,locked=true}
            src.count=src.count-c.count
        elseif dst.id==src.id then
            local add=math.min(c.count,LIVE[src.id][7]-dst.count)
            dst.count=dst.count+add; src.count=src.count-add; dst.locked=true
        else
            assert(c.count==src.count,"troca com pilha partida")
            m.bags[c.bag][c.slot],b2[slot]=dst,src
            dst.locked=true; src.locked=true
        end
        local left=m.bags[c.bag][c.slot]
        if left and left.count<=0 then m.bags[c.bag][c.slot]=nil end
        m.cursor=nil
        m.inFlight=m.inFlight+1; m.maxInFlight=math.max(m.maxInFlight,m.inFlight)
    end
    local function pick(b,id,slot,count)
        local e=b[slot]
        if m.block then local fn=m.block; m.block=nil; fn(); return end
        if not m.cursor then
            assert(not lockedAny(),"pegou com espaço travado (dois passos ao mesmo tempo)")
            if e and not e.locked then m.cursor={bag=id,slot=slot,count=count or e.count}; e.locked=true end
        else place(b,slot) end
    end
    env.C_Container={GetContainerNumSlots=function(id) return m.bags[id] and m.bags[id].n or 0 end,
        GetContainerNumFreeSlots=function(id)
            local b=m.bags[id]
            local free=0
            if b then for slot=1,b.n do if not b[slot] then free=free+1 end end end
            return free,id==5 and 1 or 0
        end,
        GetContainerItemInfo=function(id,slot) local e=m.bags[id] and m.bags[id][slot]; if not e then return nil end
            return {hyperlink=liveLink(e.id),stackCount=e.count,isLocked=e.locked==true,isBound=false} end,
        PickupContainerItem=function(id,slot) m.calls[#m.calls+1]="pick "..id..":"..slot; pick(bag(id),id,slot) end,
        SplitContainerItem=function(id,slot,n) m.calls[#m.calls+1]="split "..id..":"..slot.."x"..n; if not m.cursor then pick(bag(id),id,slot,n) end end}
    env.GetCursorInfo=function() return m.cursor and "item" or nil end
    env.ClearCursor=function() if m.cursor then local e=m.bags[m.cursor.bag][m.cursor.slot]; if e then e.locked=false end; m.cursor=nil end end
    env.C_Bank={FetchPurchasedBankTabIDs=function(kind) local l={}; for _,id in ipairs(kind==0 and {6,7,8} or {15,16}) do if m.bags[id] then l[#l+1]=id end end; return l end,
        FetchPurchasedBankTabData=function() return {} end,CanViewBank=function() return true end,ShouldUsePlayerBagsInBank=function() return false end}
    -- Guilda simulada como a 12.1.7 (0.29.0): o cliente guarda uma cópia de cada aba (m.gcache), atualizada só por
    -- QueryGuildBankTab e, para a aba ATIVA, quando o servidor confirma um movimento; as outras abas ficam com dado antigo.
    -- Pegar e pôr só valem na aba ativa (a Blizzard sempre usa GetCurrentGuildBankTab()). Retirada entre abas gasta uma.
    m.gtabs={}; m.gcache={}; m.gcur=1; m.gquery={}; m.guildCalls={}
    local function snapshot(tab)
        local real=m.bags["g"..tab] or {n=98}
        local copy={}
        for slot=1,98 do local e=real[slot]; if e then copy[slot]={id=e.id,count=e.count,locked=e.locked} end end
        m.gcache[tab]=copy
    end
    env.GetNumGuildBankTabs=function() return #m.gtabs end
    env.GetGuildBankTabInfo=function(tab) local g=m.gtabs[tab]; return "Aba "..tab,"i",true,g.deposit,g.withdraw,g.withdraw end
    env.GetCurrentGuildBankTab=function() return m.gcur end
    env.SetCurrentGuildBankTab=function(tab) m.guildCalls[#m.guildCalls+1]="set "..tab; m.gcur=tab end
    env.QueryGuildBankTab=function(tab) s.queries[#s.queries+1]=tab; snapshot(tab); m.gquery[tab]=true; m.inFlight=m.inFlight+1 end
    env.GetGuildBankItemLink=function(tab,slot) local e=m.gcache[tab] and m.gcache[tab][slot]; return e and liveLink(e.id) end
    env.GetGuildBankItemInfo=function(tab,slot) local e=m.gcache[tab] and m.gcache[tab][slot]; if e then return "tex",e.count,e.locked==true end end
    env.PickupGuildBankItem=function(tab,slot)
        assert(tab==m.gcur,"PickupGuildBankItem fora da aba ativa ("..tab.." com a aba "..m.gcur.." ativa)")
        local id="g"..tab
        m.calls[#m.calls+1]="pick "..id..":"..slot
        if m.cursor and type(m.cursor.bag)=="string" and m.cursor.bag~=id then
            local from=tonumber(m.cursor.bag:sub(2)); local g=m.gtabs[from]
            if g.withdraw==0 then m.cursor=nil; return end
            if g.withdraw>0 then g.withdraw=g.withdraw-1 end
        end
        local had=m.cursor~=nil
        pick(bag(id),id,slot)
        -- A aba ativa mostra a trava na hora; o resto chega com a resposta do servidor.
        if m.gcache[tab] and m.gcache[tab][slot] and not had then m.gcache[tab][slot].locked=true end
    end
    env.SplitGuildBankItem=function(tab,slot,n)
        assert(tab==m.gcur,"SplitGuildBankItem fora da aba ativa")
        local id="g"..tab
        m.calls[#m.calls+1]="split "..id..":"..slot.."x"..n
        if not m.cursor then pick(bag(id),id,slot,n) end
    end
    function s.guildTab(tab,items,perm)
        s.setBag("g"..tab,98,items); bag("g"..tab).n=98
        m.gtabs[tab]={deposit=perm.deposit,withdraw=perm.withdraw}
        snapshot(tab)
    end
    env.C_Item.GetItemInfo=function(value)
        local id=tonumber(tostring(value):match("item:(%d+)"))
        local d=LIVE[id]
        if not d then return nil end
        return d[1],value,d[2],d[6],0,"t","s",d[7],"",132889,0,d[3],d[4],0,d[5],nil,d[3]==7
    end
    -- Servidor: destrava tudo e avisa.
    function m.respond()
        for _,b in pairs(m.bags) do for slot=1,b.n do if b[slot] then b[slot].locked=false end end end
        m.inFlight=0
        s.orgEvent("ITEM_LOCK_CHANGED")
        -- Guilda: o servidor atualiza só a aba ativa (e as consultadas) e avisa.
        if #m.gtabs>0 then
            snapshot(m.gcur)
            for tab in pairs(m.gquery) do snapshot(tab) end
            m.gquery={}
            s.orgEvent("GUILDBANKBAGSLOTS_CHANGED")
        end
    end
    t.loadModule("Integration/BankOrganizer.lua",s.n,env)
    t.loadModule("Integration/BankProof.lua",s.n,env)
    if not s.n.Dwell then t.loadModule("Interface/Dwell.lua",s.n,env) end
    t.loadModule("Integration/BankOrganizerWindow.lua",s.n,env)
    s.org=s.n.BankOrganizerAPI
    for key,value in pairs(options.legacy or {}) do s.root[key]=value end
    s.org.Initialize({Settings=s.settings,OrganizerSettings=assert(s.n.OrganizerSettings.Open(s.root,s.settings))})
    s.win=s.n.BankOrganizerWindow
    s.win.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.ITEM_LOCK_CHANGED then s.orgFrame=f end end
    function s.orgEvent(event,...) s.orgFrame.scripts.OnEvent(s.orgFrame,event,...) end
    s.inventoryEvent("PLAYER_ENTERING_WORLD")
    -- Corre o relógio respondendo como o servidor até a execução acabar (ou max passos).
    function s.serve(max,respond)
        for _=1,max or 400 do
            local run=s.org.Current()
            -- 0.33.0: a conferência final roda em fatias depois do fim.
            if not run or (run.finished and not run.verifying) then return run end
            s.r.advance(.1)
            if respond~=false and m.inFlight>0 then m.respond() end
        end
        return s.org.Current()
    end
    function s.openBank()
        s.bankOpen=true; s.inventoryEvent("BANKFRAME_OPENED"); s.orgEvent("BANKFRAME_OPENED"); s.r.advance(.5)
    end
    return s
end

test("alcance do organizador: migra um perfil e deduplica dois perfis iguais",function()
    local n=t.core()
    local O=n.BankOrganizer
    local values={
        orgTabs=O.EncodeTabs({{key="warband:15",accept={"her"}},{key="bank:Player-1-A:6",accept={"alf"}}}),
        orgCats=O.EncodeModel({custom={{id="c1",name="Ervas",plus={102}}}}),
        orgOrder=O.EncodeOrder({c1={102,0,100}}),
    }
    for _,multiple in ipairs({false,true}) do
        local profiles={["Padrão"]={values=values}}
        if multiple then profiles.Raide={values=t.roundtrip(values)} end
        local settings,root=n.Settings.Open({profiles=profiles})
        local owner,_,conflicts=n.OrganizerSettings.Open(root,settings)
        assert(owner)
        equal(conflicts,0); equal(#owner.Model().custom,1)
        equal(table.concat(owner.Order().c1,","),"102,0,100")
        equal(#owner.Rules("Player-1-A"),2)
        equal(#owner.Rules("Player-1-B"),1)
        equal(root.profiles["Padrão"].values.orgTabs,values.orgTabs)
        local snapshot=t.roundtrip(root)
        local loaded=assert(n.OrganizerSettings.Open(snapshot,settings))
        equal(#loaded.Model().custom,1); equal(#loaded.Rules("Player-1-A"),2)
    end
end)

test("alcance do organizador: resolve conflitos e une categorias e desenhos com vazios",function()
    local n=t.core()
    local O=n.BankOrganizer
    local function profile(dir,mode,items,layout)
        return {
            orgTabs=O.EncodeTabs({{key="warband:15",accept={"c1"},dir=dir},{key="guild:Uma-Reino:1",accept={"c1"}}}),
            orgGuildModes=O.EncodeGuildModes({["Uma-Reino"]=mode}),
            orgCats=O.EncodeModel({custom=items}),
            orgOrder=O.EncodeOrder(layout),
        }
    end
    local first=profile("asc","depositar",{{id="c1",name="Coleção",plus={100}}},{c1={100,0,102}})
    local second=profile("desc","tudo",{{id="c1",name="Coleção",plus={104}},{id="c2",name="Tecido",expFrom=2,expTo=5}},
        {c1={102,104},c2={0,200}})
    for _,dated in ipairs({false,true}) do
        local profiles={
            ["Padrão"]={values=first,orgUses=4,updatedAt=dated and 200 or nil},
            Raide={values=second,orgUses=9,updatedAt=dated and 100 or nil},
        }
        local settings,root=n.Settings.Open({profiles=profiles})
        local owner,_,conflicts=n.OrganizerSettings.Open(root,settings)
        assert(owner)
        equal(conflicts,2)
        equal(O.TabRule(owner.Rules("Player-A","Uma-Reino"),"warband:15").dir,dated and "asc" or "desc")
        equal(owner.GuildMode("Player-A","Uma-Reino"),dated and "depositar" or "tudo")
        local model=owner.Model()
        equal(#model.custom,2); equal(#model.custom[1].plus,2); equal(model.custom[2].expFrom,2)
        equal(table.concat(owner.Order().c1,","),dated and "100,0,102,104" or "102,104,100")
        equal(table.concat(owner.Order().c2,","),"0,200")
    end
    -- Dois perfis podem criar c1 com significados diferentes. Cada regra acompanha a categoria original.
    local renamed=profile("desc","tudo",{{id="c1",name="Outra"}},{c1={200}})
    renamed.orgTabs=O.EncodeTabs({{key="warband:16",accept={"c1"}}})
    local settings,root=n.Settings.Open({profiles={["Padrão"]={values=first,orgUses=2},Novo={values=renamed}}})
    local owner=assert(n.OrganizerSettings.Open(root,settings))
    local mapped=O.TabRule(owner.Rules("Player-A"),"warband:16").accept[1]
    assert(mapped~="c1")
    equal(owner.Order()[mapped][1],200); equal(#owner.Model().custom,2)
end)

test("alcance do organizador: regras e modo da guilda por personagem e reino, fora dos perfis",function()
    local s=orgScene()
    local a,b,c="Player-1-AAA","Player-2-BBB","Player-3-CCC"
    local guild,other="Casa Nerd-Azralon","Casa Nerd-Outro"
    local O=s.n.BankOrganizer
    local owner=assert(s.n.OrganizerSettings.Open(s.root,s.settings))
    local function rule(guid,guildKey,key) return O.TabRule(owner.Rules(guid,guildKey),key) end
    local key="guild:"..guild..":1"
    assert(s.profiles.Bind(a,"A"))
    assert(s.org.SetRule(key,{accept={"her"}})); assert(s.org.SetGuildMode(nil,"tudo"))
    assert(s.org.SetRule("warband:15",{accept={"alf"}}))
    assert(s.org.SetRule("bank:"..a..":6",{accept={"her"}}))
    assert(s.org.SetModel({custom={{id="c1",name="Conta",plus={102}}}}))
    assert(owner.SetRule(c,other,"guild:"..other..":1",{accept={"min"}}))
    assert(owner.SetGuildMode(c,other,"depositar"))
    equal(rule(b,guild,key).accept[1],"her"); equal(owner.GuildMode(b,guild),"tudo")
    assert(s.org.SetGuildOwn(true)); assert(s.org.CanCopyGuild()); assert(s.org.CopyGuild())
    assert(s.org.SetRule(key,{accept={"alf"}})); assert(s.org.SetGuildMode(nil,"depositar"))
    equal(rule(a,guild,key).accept[1],"alf"); equal(owner.GuildMode(a,guild),"depositar")
    equal(rule(b,guild,key).accept[1],"her"); equal(owner.GuildMode(b,guild),"tudo")
    equal(rule(c,other,key).accept[1],nil); equal(owner.GuildMode(c,other),"depositar")
    equal(rule(b,guild,"warband:15").accept[1],"alf")
    equal(rule(b,guild,"bank:"..a..":6").accept[1],nil)
    assert(s.settings.Set("orgPace",.65))
    assert(s.profiles.Create("Raide")); equal(s.org.Setting("orgPace"),.35)
    equal(rule(a,guild,key).accept[1],"alf"); equal(s.org.Model().custom[1].name,"Conta")
    assert(s.profiles.Use("Padrão")); equal(s.org.Setting("orgPace"),.65)
    assert(s.org.SetGuildOwn(false)); equal(rule(a,guild,key).accept[1],"her")
    assert(s.org.SetGuildOwn(true)); equal(rule(a,guild,key).accept[1],"alf")
    assert(s.win.Open("mapa"))
    equal(s.win.Text("mapa.owner.bank"),"Regras deste personagem")
    equal(s.win.Text("mapa.owner.warband"),"Regras da conta, para todos os personagens")
    equal(s.win.Text("mapa.owner.guild"),"Regras próprias deste personagem")
    assert(s.org.SetGuildOwn(false))
    equal(s.win.Text("mapa.owner.guild"),"Regras da guilda Casa Nerd")
    assert(s.org.SetGuildOwn(true))
    s.win.SetSection("categorias")
    equal(s.win.Text("cat.owner"),"Valem para todos os personagens da conta")
    assert(s.win.StoreText():find("Conta › categorias e desenho",1,true))
    assert(s.win.StoreText():find("próprias deste personagem",1,true))
    assert(s.win.StoreText():find("da conta, para todos os personagens",1,true))
    assert(not s.win.StoreText():find(a,1,true))
end)

-- 0.31.0: regra de uma aba no perfil: id ou lista de categorias, ou "misc" (Diversos).
local function setRule(s,key,accept,dir)
    if accept=="misc" then return s.org.SetRule(key,{misc=true,dir=dir}) end
    return s.org.SetRule(key,{accept=type(accept)=="table" and accept or {accept},misc=false,dir=dir})
end
local function liveNames(s,id)
    local b=s.m.bags[id]; local out={}
    for slot=1,b.n do local e=b[slot]; out[#out+1]=e and (LIVE[e.id][1].."×"..e.count) or "-" end
    return table.concat(out,", ")
end

test("organizar no jogo: executa um passo por vez, espera as travas e confere o resultado",function()
    local s=orgScene()
    s.setBag(6,8,{[1]={100,50},[2]={400,1},[3]={102,30},[5]={100,170},[6]={200,20}})
    s.setBag(7,4,{[1]={104,10},[3]={201,5},[4]={200,7}})
    s.openBank()
    local me="Player-1-AAA"
    assert(setRule(s,"bank:"..me..":6","her","asc")); assert(setRule(s,"bank:"..me..":7","alf","asc"))
    assert(s.root.organizer.characters[me]:match("^[%w_]+$"))
    local plan,why=s.org.MakePlan("bank","organize")
    if not plan then
        local messages={}; for _,e in ipairs(s.records) do messages[#messages+1]=tostring(e.code)..": "..tostring(e.message or e.detail) end
        error(tostring(why).." / "..tostring(s.org.PlanError()).." / "..table.concat(messages," | "))
    end
    equal(plan.merges,2); equal(#plan.stranded,1)
    -- Nada se mexe antes do clique em Executar.
    equal(#s.m.calls,0)
    local run=assert(s.org.Run({mode="auto"}))
    run=s.serve()
    equal(run.stopped,nil); equal(run.done,plan.moves); equal(#run.wrong,0)
    equal(s.m.maxInFlight,1)
    equal(liveNames(s,6),"Folha de Paz×30, Pedra Estranha×1, Raiz de Terramar×10, Micoflor×200, Micoflor×20, -, -, -")
    equal(liveNames(s,7),"Tecido de Linho×27, Fio Ondulante×5, -, -")
    equal(s.m.cursor,nil)
    -- Um novo plano no resultado: nada a fazer.
    equal(s.org.MakePlan("bank","organize").moves,0)
end)

test("organizar no jogo: combate, banco fechado, cancelar e servidor lento param com segurança e nada fica no cursor",function()
    local function setup()
        local s=orgScene()
        s.setBag(6,6,{[1]={100,50},[2]={102,3},[3]={101,2},[4]={104,9},[6]={100,20}})
        s.openBank()
        setRule(s,"bank:Player-1-AAA:6","her","asc")
        assert(s.org.MakePlan("bank","organize"))
        assert(s.org.Run({mode="auto"}))
        return s
    end
    -- Combate no meio.
    local s=setup()
    s.r.advance(.1); s.m.respond()
    s.combat=true; s.orgEvent("PLAYER_REGEN_DISABLED")
    local run=s.org.Current()
    equal(run.stopped,"combat"); equal(s.m.cursor,nil)
    -- Plano e execução recusados em combate.
    local p,why=s.org.MakePlan("bank","organize"); equal(p,nil); equal(why,"combat")
    -- Banco fechado no meio.
    s=setup()
    s.r.advance(.1); s.m.respond()
    s.bankOpen=false; s.n.AccountInventoryAPI.SetBankOpenForTest(false); s.orgEvent("BANKFRAME_CLOSED")
    equal(s.org.Current().stopped,"closed"); equal(s.m.cursor,nil)
    -- Cancelar.
    s=setup()
    s.r.advance(.1); s.m.respond()
    assert(s.org.Cancel()); equal(s.org.Current().stopped,"cancel")
    local calls=#s.m.calls; s.r.advance(1); equal(#s.m.calls,calls)
    -- Servidor lento: as travas não saem; para depois de STEP_TIMEOUT s, sem segundo passo.
    s=setup()
    run=s.serve(200,false)
    equal(run.stopped,"slow")
    -- Cursor ocupado por outra coisa: não começa.
    s=orgScene(); s.setBag(6,3,{[1]={102,1},[3]={100,2}}); s.openBank(); setRule(s,"bank:Player-1-AAA:6","her","asc")
    assert(s.org.MakePlan("bank","organize"))
    s.m.cursor={bag=6,slot=1,count=1}
    local r,err=s.org.Run(); equal(r,nil); equal(err,"cursor")
end)

test("organizar no jogo: bloqueio do jogo vira um clique por passo, e o modo é escolhível",function()
    local s=orgScene()
    s.setBag(6,5,{[1]={100,10},[2]={101,1},[4]={102,3}})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    local plan=assert(s.org.MakePlan("bank","organize"))
    -- O jogo bloqueia a primeira chamada (ADDON_ACTION_BLOCKED do NerdWow).
    s.m.block=function() s.orgEvent("ADDON_ACTION_BLOCKED","NerdWow","PickupContainerItem()") end
    local run=assert(s.org.Run({mode="auto"}))
    equal(run.mode,"click"); equal(run.paused,true); equal(run.blocked,1)
    -- Cada clique faz no máximo um movimento (a confirmação e o respiro seguem sozinhos); sem clique pendente nada se move.
    local guard,clicks=0,0
    while not run.finished and guard<30 do
        guard=guard+1
        local before=#s.m.calls
        s.r.advance(1); if s.m.inFlight>0 then s.m.respond() end
        equal(#s.m.calls,before)
        clicks=clicks+1; s.org.Step()
        for _=1,40 do
            s.r.advance(.1); if s.m.inFlight>0 then s.m.respond() end
            if run.finished or (not run.stepping and run.b.phase=="ready") then break end
        end
    end
    assert(run.done<=clicks,"mais movimentos que cliques")
    equal(run.finished,true); equal(run.stopped,nil); equal(#run.wrong,0)
    equal(liveNames(s,6),"Folha de Paz×3, Micoflor×10, Lótus Dourado×1, -, -")
    -- Modo escolhido nas opções: um clique por passo desde o começo.
    assert(s.settings.Set("orgStepMode","click"))
    s.setBag(6,5,{[1]={101,1},[2]={100,10},[3]={102,3}})
    plan=assert(s.org.MakePlan("bank","organize"))
    run=assert(s.org.Run())
    equal(run.mode,"click"); equal(run.done,0); assert(run.nextText and run.nextText:find("espaço",1,true),run.nextText)
end)

-- 0.29.0: causa do "stuck" da primeira execução real (2 movimentos em 366 ms): a 0.28.0 movia em abas que não eram a ativa e
-- lia o dado antigo delas, recalculando o mesmo passo. Agora: aba de origem ativa antes de pegar, destino ativo com o item
-- no cursor, confirmação do servidor e nova tentativa com o plano refeito do estado real.
local function guildScene(perms)
    local s=orgScene()
    s.guildTab(1,{[1]={102,4}},{deposit=true,withdraw=-1})
    s.guildTab(2,{[1]={100,8},[2]={104,2}},perms or {deposit=true,withdraw=-1})
    s.guildTab(3,{[1]={101,1}},{deposit=false,withdraw=-1})
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    for _=1,6 do s.m.respond(); s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED"); s.r.advance(.5) end
    equal(s.n.AccountInventoryAPI.GuildOpen(),true)
    setRule(s,"guild:Casa Nerd-Azralon:1","her","asc")
    -- 0.34.0: guilda nova começa em "Não mexer"; estas cenas organizam a guilda.
    assert(s.org.SetGuildMode(nil,"tudo"))
    return s
end
-- 0.32.0: o plano da guilda vem depois da leitura guiada do inventário (uma aba por vez, com intervalo, e a aba do jogador
-- de volta): responde como o servidor até o plano ficar pronto.
local function guildPlan(s,mode)
    local plan=s.org.MakePlan("guild",mode or "organize")
    for _=1,600 do
        if plan then return plan end
        s.r.advance(.1)
        if s.m.inFlight>0 then s.m.respond(); s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED") end
        plan=s.org.Plan()
        if not plan and not s.org.Preparing() then error("plano da guilda: "..tostring(s.org.PlanError())) end
    end
    error("plano da guilda não ficou pronto")
end

local function prove(s,server,kind)
    local proof=s.n.BankProof
    local results={}
    local co=coroutine.create(function()
        return proof.Run(coroutine.yield,function(check,passed,detail) results[check]={passed,detail} end,kind)
    end)
    local reason
    local frameMax=0
    for _=1,800 do
        local started=s.r.env.debugprofilestop()
        local ok,value=coroutine.resume(co)
        frameMax=math.max(frameMax,s.r.env.debugprofilestop()-started)
        assert(ok,tostring(value))
        if coroutine.status(co)=="dead" then reason=value; break end
        if server and s.m.inFlight>0 then
            local events=server(s) or (s.m.gtabs[1] and {"GUILDBANKBAGSLOTS_CHANGED"} or
                {"BAG_UPDATE_DELAYED","PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED"})
            for _,frame in ipairs(s.r.frames) do
                if frame.events and frame.events.BAG_UPDATE_DELAYED and frame.scripts.OnEvent then
                    for _,event in ipairs(events) do
                        if frame.events[event] then frame.scripts.OnEvent(frame,event) end
                    end
                end
            end
        end
        s.r.advance(math.max(.05,value or 0))
    end
    equal(coroutine.status(co),"dead")
    return reason,proof.Stop(reason),results,frameMax
end

test("organizar guilda: leitura assistida diminui a lista e planeja após o último clique ou por opção parcial",function()
    for _,partial in ipairs({false,true}) do
        local s=guildScene()
        local inv=s.n.AccountInventoryAPI
        local query=s.r.env.QueryGuildBankTab
        local attempts={}
        s.r.env.QueryGuildBankTab=function(tab)
            attempts[#attempts+1]=tab
            if tab==2 then return end
            query(tab)
        end
        local function clickTab(tab)
            s.r.env.SetCurrentGuildBankTab(tab)
            query(tab)
            s.m.respond()
            s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
            s.r.advance(.5)
        end
        assert(s.win.Open("exec"))
        s.org.MakePlan("guild")
        for _=1,300 do
            s.r.advance(.1)
            if s.org.GuildAssist() then break end
        end
        assert(s.org.GuildAssist())
        equal(s.org.Plan(),nil)
        equal(s.m.gcur,1)
        equal(table.concat(s.org.GuildMissing(),","),"2,3")
        equal(table.concat(attempts,","),"2,2")
        assert(s.win.Text("exec.guildMissing1"):find("O servidor não respondeu à aba 2. Clique na aba 2",1,true))
        local trace=inv.LastGuildSweep().trace
        equal(trace[1].tab,2); equal(trace[1].attempt,1); equal(trace[1].answered,0)
        equal(trace[2].tab,2); equal(trace[2].attempt,2); equal(trace[2].answered,0)
        assert(trace[2].ms>trace[1].ms)
        clickTab(3)
        equal(table.concat(s.org.GuildMissing(),","),"2")
        equal(s.org.Plan(),nil)
        if partial then
            s.win.Click("exec.guildPartial")
        else
            clickTab(2)
        end
        for _=1,200 do if s.org.Plan() then break end; s.r.advance(.1) end
        local plan=assert(s.org.Plan(),tostring(s.org.PlanError()))
        equal(plan.guildTabs[1],true); equal(plan.guildTabs[3],true)
        equal(plan.guildTabs[2],not partial and true or nil)
        equal(#s.org.GuildMissing(),partial and 1 or 0)
        equal(table.concat(attempts,","),"2,2")
        equal(#s.m.calls,0)
        if partial then
            for _,c in ipairs(plan.scope.containers) do assert(not c.guild or c.tab~=2) end
            assert(s.win.Text("exec.unread"):find("2",1,true))
        end
    end
end)

test("organizar guilda: espera resposta nativa e mede resposta tardia sem consultar a origem",function()
    local s=guildScene()
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.inventoryEvent("GUILDBANKFRAME_OPENED")
    local record
    local inv=s.n.AccountInventoryAPI
    local query=s.r.env.QueryGuildBankTab
    s.r.env.QueryGuildBankTab=function(tab)
        query(tab)
        if tab==2 then
            s.r.after(.1,function()
                s.m.gcur=3
                s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANK_UPDATE_TABS")
                s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
                s.m.gcur=tab
            end)
        end
        s.r.after(.6,function()
            s.m.respond()
            s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
        end)
    end
    assert(inv.GuildSweep(function(ok,why,n) record={ok,n,why} end))
    s.r.advance(1.3); equal(#s.queries,0)
    s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
    for _=1,300 do if record then break end; s.r.advance(.1) end
    assert(record[1],tostring(record[3])); equal(record[2],3); equal(s.m.gcur,1)
    equal(table.concat(s.queries,","),"2,3,1")
    local trace=inv.LastGuildSweep().trace
    equal(trace[1].attempt,0); equal(trace[1].answered,1); equal(trace[1].ms,1300)
    assert(trace[2].ms>=600); equal(trace[2].answered,1)
    assert(trace[2].openedMs>=1300); equal(trace[2].previousMs,-1); equal(trace[2].queries,1)
    equal(trace[2].otherSlots,1); equal(trace[2].otherTabs,1)
    assert(trace[3].previousMs>=1000); equal(trace[3].queries,2)
end)

test("organizar transporte: Execução explica ausência de pilhas e modo Não mexer",function()
    local s=guildScene()
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.setBag(6,4,{[1]={200,3}})
    s.openBank()
    assert(s.org.MakePlan("bank"))
    assert(s.win.Open("exec"))
    equal(s.win.Text("exec.trwhy"),"Nada esperando a guilda neste banco")
    equal(s.win.Text("exec.trmarked"),"0 pilhas nas bolsas, a caminho da guilda.")
    s.org.SetGuildMode(nil,"nao")
    equal(s.win.Text("exec.trwhy"),"Modo da guilda: Não mexer.")
end)

test("prova dos bancos: banco e Bando fazem ida e volta sem alteração",function()
    local s=orgScene()
    s.setBag(0,2,{[2]={104,3}})
    s.setBag(6,3,{[2]={100,7}})
    s.setBag(15,3,{[3]={102,32}})
    s.openBank()
    local why,report,checks=prove(s,function(scene) scene.m.respond() end)
    equal(why,nil); equal(report.moves,4); equal(report.countsChanged,0); equal(report.slotsChanged,0)
    equal(checks.banco[1],true); equal(checks.bando[1],true)
    equal(s.m.bags[0][1],nil); equal(s.m.bags[0][2].count,3)
    equal(s.m.bags[6][2].count,7); equal(s.m.bags[15][3].count,32)
end)

test("prova dos bancos: o Bando espera a atualização da aba após a bolsa",function()
    local s=orgScene()
    s.setBag(0,2,{})
    s.setBag(15,2,{[1]={102,2}})
    s.openBank()
    local info=s.r.env.C_Container.GetContainerItemInfo
    local stale=info(15,1)
    local bankLate,first=false,true
    s.r.env.C_Container.GetContainerItemInfo=function(id,slot)
        if bankLate and id==15 and slot==1 then return stale end
        return info(id,slot)
    end
    local why,report=prove(s,function(scene)
        if first then
            first=false
            scene.m.respond()
            bankLate=true
            scene.m.inFlight=1
            scene.r.after(.25,function() bankLate=false end)
            return {"BAG_UPDATE_DELAYED"}
        end
        if bankLate then return {} end
        scene.m.respond()
    end,"bando")
    assert(not why,tostring(why))
    equal(report.moves,2)
    equal(report.slotsChanged,0)
    equal(report.countsChanged,0)
    equal(s.m.bags[15][1].count,2)
    equal(s.m.bags[0][1],nil)
end)

test("prova dos bancos: volta ao Bando confirma com um aviso só, ou por releitura",function()
    for _,notice in ipairs({{"BAG_UPDATE_DELAYED"},{}}) do
        local s=orgScene()
        s.setBag(0,2,{})
        s.setBag(15,2,{[1]={102,2}})
        s.openBank()
        local why,report=prove(s,function(scene)
            scene.m.respond()
            if #scene.m.calls==2 then return {"PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED","BAG_UPDATE_DELAYED"} end
            return notice
        end,"bando")
        assert(not why,tostring(why))
        equal(report.moves,2)
        equal(report.slotsChanged,0); equal(report.countsChanged,0)
        equal(s.m.bags[0][1],nil); equal(s.m.bags[15][1].count,2)
    end
end)

test("prova dos bancos: evento da aba antecipado e prazo sem mudança",function()
    for _,unchanged in ipairs({false,true}) do
        local s=orgScene()
        s.setBag(0,2,{})
        s.setBag(15,2,{[1]={102,2}})
        s.openBank()
        local info=s.r.env.C_Container.GetContainerItemInfo
        local bagLate,first=false,true
        s.r.env.C_Container.GetContainerItemInfo=function(id,slot)
            if bagLate and id==0 and slot==1 then return nil end
            return info(id,slot)
        end
        local started=s.r.now
        local why,report=prove(s,function(scene)
            if first then
                first=false
                scene.m.respond()
                if unchanged then
                    scene.m.bags[15][1],scene.m.bags[0][1]=scene.m.bags[0][1],nil
                    return {"BAG_UPDATE"}
                end
                bagLate=true
                scene.m.inFlight=1
                scene.r.after(.3,function() bagLate=false end)
                return {"PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED"}
            end
            if bagLate then return {} end
            scene.m.respond()
            return {"ITEM_LOCK_CHANGED"}
        end,"bando")
        if unchanged then
            equal(why,"nenhuma mudança até o prazo")
            equal(report.moves,0); equal(#s.m.calls,2)
            assert(s.r.now-started>=4)
        else
            equal(why,nil); equal(report.moves,2)
        end
        equal(s.m.bags[0][1],nil); equal(s.m.bags[15][1].count,2)
    end
end)

test("prova dos bancos: ler bolsas quase cheias fica no orçamento por quadro",function()
    local s=orgScene()
    local items={}
    for i=1,35 do items[i]={400,1} end
    for bag=0,5 do s.setBag(bag,36,items) end
    s.setBag(15,98,{[1]={102,2}})
    s.openBank()
    local info=s.r.env.C_Container.GetContainerItemInfo
    local spent=0
    s.r.env.debugprofilestop=function() return s.r.now*1000+spent end
    s.r.env.C_Container.GetContainerItemInfo=function(id,slot)
        spent=spent+.08
        return info(id,slot)
    end
    local why,report,_,frameMax=prove(s,function(scene) scene.m.respond() end,"bando")
    equal(why,nil)
    equal(report.moves,2)
    assert(frameMax<=8,"quadro da prova: "..frameMax.." ms")
end)

test("prova dos bancos: informa a vaga real e Devolver só restaura a pilha conferida",function()
    for _,changed in ipairs({false,true}) do
        local s=orgScene()
        s.setBag(0,2,{})
        s.setBag(1,2,{})
        s.setBag(15,2,{[1]={102,2}})
        s.openBank()
        local env=s.r.env
        local location={IsBagAndSlot=function() return true end,GetBagAndSlot=function(self) return self.id,self.slot end}
        env.ItemLocation={CreateFromBagAndSlot=function(_,id,slot) return setmetatable({id=id,slot=slot},{__index=location}) end}
        env.C_Item.GetItemGUID=function(loc)
            local e=s.m.bags[loc.id] and s.m.bags[loc.id][loc.slot]
            return e and e.id==102 and "Item-1" or nil
        end
        env.C_Item.GetItemLocation=function()
            for id,bag in pairs(s.m.bags) do
                for slot=1,bag.n do
                    local loc=env.ItemLocation:CreateFromBagAndSlot(id,slot)
                    if env.C_Item.GetItemGUID(loc) then return loc end
                end
            end
        end
        local chat,popup={}
        s.n.Wow={Print=function(line) chat[#chat+1]=line end}
        env.StaticPopupDialogs={}
        env.StaticPopup_Show=function(key,_,_,data)
            popup={dialog=env.StaticPopupDialogs[key],data=data}
            return popup
        end
        local why,proof=prove(s,function(scene)
            scene.m.bags[1][2],scene.m.bags[0][1]=scene.m.bags[0][1],nil
            scene.m.respond()
        end,"bando")
        assert(why); equal(proof.moves,0); equal(proof.countsChanged,0)
        assert(chat[1]:find(liveLink(102),1,true))
        assert(chat[1]:find("Bando de Guerra, aba 1, espaço 1",1,true))
        assert(chat[1]:find("bolsa 1, espaço 2",1,true))
        equal(popup.dialog.button1,"Devolver")
        if changed then s.m.bags[15][1]={id=100,count=5} end
        popup.dialog.OnAccept(nil,popup.data)
        if changed then
            equal(#s.m.calls,2)
            equal(s.m.bags[1][2].count,2)
            assert(chat[#chat]:find("a pilha à mão",1,true))
        else
            equal(#s.m.calls,4)
            equal(s.m.calls[3],"pick 1:2")
            equal(s.m.calls[4],"pick 15:1")
            s.m.respond()
            for _,frame in ipairs(s.r.frames) do
                if frame.scripts.OnEvent and frame.events.PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED then
                    frame.scripts.OnEvent(frame,"PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED",1)
                    frame.scripts.OnEvent(frame,"BAG_UPDATE_DELAYED")
                end
            end
            s.r.advance(.5)
            equal(s.m.bags[15][1].count,2)
            equal(s.m.bags[1][2],nil)
            assert(chat[#chat]:find("Espaços e contagens conferidos",1,true),chat[#chat])
        end
        popup.dialog.OnAccept(nil,popup.data)
        equal(#s.m.calls,changed and 2 or 4)
    end
end)

test("prova dos bancos: guilda usa só a aba aberta e reverte a junção sem consultas",function()
    local s=guildScene()
    s.setBag(0,2,{})
    s.guildTab(1,{[1]={100,7},[2]={100,32}},{deposit=true,withdraw=0})
    s.r.env.GuildBankFrame={mode="bank",IsVisible=function() return true end}
    s.r.env.QueryGuildBankTab=function() error("a prova tentou consultar o servidor") end
    local why,report,checks=prove(s,function(scene)
        scene.m.respond()
        scene.invEvents.scripts.OnEvent(scene.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
    end)
    equal(why,nil)
    equal(checks.leitura[1],true); equal(checks.juncao[1],true)
    equal(report.moves,4); equal(report.merges,1); equal(s.m.gcur,1)
    equal(s.m.bags.g1[1].count,7); equal(s.m.bags.g1[2].count,32); equal(s.m.gtabs[1].withdraw,0)
    equal(#s.queries,0); equal(#s.m.guildCalls,0)
    for _,call in ipairs(s.m.calls) do assert(call:find("g1:",1,true),call) end
end)

test("prova dos bancos: guilda orienta a abrir outra aba se faltar pilha ou vaga",function()
    for _,full in ipairs({false,true}) do
        local s=orgScene()
        local items={}
        if full then for slot=1,98 do items[slot]={100,1} end end
        s.guildTab(1,items,{deposit=true,withdraw=0})
        s.r.env.GuildBankFrame={mode="bank",IsVisible=function() return true end}
        s.inventoryEvent("GUILDBANKFRAME_OPENED")
        s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
        s.r.advance(.5)
        assert(s.org.SetGuildMode(nil,"tudo"))
        local why,report=prove(s)
        assert(why:find(full and "não tem espaço vazio" or "não tem uma pilha",1,true),why)
        assert(why:find("Abra outra aba da guilda",1,true))
        equal(report.attempted,0); equal(#s.queries,0); equal(#s.m.calls,0)
    end
end)

test("prova dos bancos: recusa combate, cursor, bolsas cheias e espaço travado",function()
    local s=orgScene()
    s.setBag(0,1,{[1]={104,3}})
    s.setBag(6,3,{[2]={100,7}})
    s.openBank()
    s.combat=true; equal(prove(s),"combate"); s.combat=false
    local foreign={bag=0,slot=1,count=3}
    s.m.cursor=foreign; equal(prove(s),"cursor ocupado"); equal(s.m.cursor,foreign)
    s.m.cursor=nil; equal(prove(s),"nenhum espaço livre numa bolsa que aceite os itens do banco")
    s.setBag(0,1,{})
    s.m.bags[6][2].locked=true; equal(prove(s),"espaço travado ou ilegível")
    equal(#s.m.calls,0)
end)

test("prova dos bancos: bolsas especiais aceitam só a pilha compatível e informam os espaços",function()
    for _,mode in ipairs({"reagente","profissão","sem combinação","dados pendentes","comum"}) do
        local s=orgScene()
        s.setBag(0,1,mode=="comum" and {} or {[1]={400,1}})
        s.setBag(6,3,{[1]={400,1},[2]={100,20},[3]={102,2}})
        if mode=="profissão" or mode=="sem combinação" or mode=="dados pendentes" then s.setBag(1,2,{})
        elseif mode=="reagente" then s.setBag(5,3,{}) end
        local free=s.r.env.C_Container.GetContainerNumFreeSlots
        s.r.env.C_Container.GetContainerNumFreeSlots=function(id)
            local slots,family=free(id)
            return slots,id==1 and 32 or family
        end
        s.r.env.bit={band=function(left,right) return left==right and left or 0 end}
        s.r.env.C_Item.GetItemFamily=function(link)
            if mode=="dados pendentes" and link=="item:102" then return nil end
            return mode~="sem combinação" and link=="item:102" and 32 or 0
        end
        s.openBank()
        local first
        local why,report=prove(s,function(scene)
            if not first then
                local bag=mode=="reagente" and 5 or mode=="profissão" and 1 or 0
                first=scene.m.bags[bag][1].id
            end
            scene.m.respond()
        end)
        if mode=="sem combinação" or mode=="dados pendentes" then
            equal(why,mode=="sem combinação" and "nenhum espaço livre numa bolsa que aceite os itens do banco"
                or "dados do item indisponíveis para conferir a bolsa")
            assert(report.freeLabel:find("2 de profissão",1,true))
            equal(#s.m.calls,0)
        else
            assert(not why,mode..": "..tostring(why)); equal(report.moves,2)
            equal(first,mode=="comum" and 400 or 102)
        end
    end
end)

test("prova dos bancos: falta de resposta e contagem alterada param antes da volta",function()
    for _,lost in ipairs({true,false}) do
        local s=orgScene()
        s.setBag(0,2,{})
        s.setBag(6,3,{[1]={100,7},[2]={104,4}})
        s.openBank()
        local respond
        if not lost then respond=function(scene) scene.m.respond(); scene.m.bags[6][1].count=8 end end
        local why,report=prove(s,respond)
        assert(why)
        equal(#s.m.calls,2); equal(s.m.cursor,nil)
        equal(s.m.bags[0][1].count,4)
        if lost then equal(why,"servidor sem resposta")
        else equal(report.countsChanged,1); equal(report.slotsChanged,1) end
    end
end)

test("prova dos bancos: recusa ao pôr devolve só o cursor que tomou",function()
    local s=orgScene()
    s.setBag(0,2,{})
    s.setBag(6,3,{[1]={100,7}})
    s.openBank()
    local original=s.r.env.C_Container.PickupContainerItem
    s.r.env.C_Container.PickupContainerItem=function(id,slot)
        if id~=0 then original(id,slot) end
    end
    local why,report=prove(s)
    equal(why,"jogo recusou pôr"); equal(report.moves,0); equal(s.m.cursor,nil)
    equal(s.m.bags[6][1].count,7); equal(s.m.bags[0][1],nil); equal(#s.m.calls,1)
end)
local function guildNames(s,tab,n)
    local out={}
    for slot=1,n do local e=s.m.bags["g"..tab][slot]; out[#out+1]=e and (LIVE[e.id][1].."×"..e.count) or "-" end
    return table.concat(out,", ")
end
test("organizar junções: trocar para Só depositar invalida um plano que faria retiradas",function()
    local s=guildScene()
    local plan=guildPlan(s)
    assert(plan.moves>0)
    assert(s.org.SetGuildMode(nil,"depositar"))
    local execution=assert(s.org.Run())
    equal(execution.stopped,"guild_mode")
    equal(#s.m.calls,0)
end)
test("organizar no jogo: guilda move só na aba ativa, espera a confirmação e confere o resultado",function()
    local s=guildScene()
    guildPlan(s)
    local run=assert(s.org.Run({mode="auto"}))
    run=s.serve(600)
    equal(run.stopped,nil); equal(#run.failed,0); equal(s.m.cursor,nil)
    -- Ordem antiga » nova: Folha (clássico), Raiz (MoP), Micoflor e Lótus (TWW); a aba 3 (sem depósito) só cede.
    equal(guildNames(s,1,4),"Folha de Paz×4, Raiz de Terramar×2, Micoflor×8, Lótus Dourado×1")
    equal(#run.wrong,0)
    -- Cada movimento esperou o servidor: nunca dois em andamento; a aba ativa foi trocada como a Blizzard faz.
    equal(s.m.maxInFlight<=2,true)
    assert(table.concat(s.m.guildCalls,","):find("set 2",1,true),"a aba de origem não ficou ativa")
    -- Um novo plano com o estado real: nada a fazer.
    equal(guildPlan(s).moves,0)
end)

test("organizar no jogo: guilda sem resposta tenta de novo uma vez com o plano refeito e para com os códigos",function()
    -- Retiradas: uma só na aba 2; a segunda saída para com withdraw, sem item no cursor.
    local s=guildScene({deposit=true,withdraw=1})
    local plan=guildPlan(s)
    local limit; for _,b in ipairs(plan.blocked) do if b.reason=="withdraw" then limit=b end end
    assert(limit and limit.need==2 and limit.left==1,"limite não avisado")
    local run=assert(s.org.Run({mode="auto"}))
    run=s.serve(600)
    equal(run.stopped,"withdraw"); equal(run.g.codes.withdraw,1); equal(s.m.cursor,nil)
    -- Servidor que não confirma: prazo da guilda, nova tentativa (relê as abas e refaz o plano), depois para.
    s=guildScene()
    guildPlan(s)
    run=assert(s.org.Run({mode="auto"}))
    -- A releitura inicial responde (0.32.0: uma aba por segundo, no mínimo); depois do primeiro movimento, mais nenhuma resposta.
    for _=1,200 do s.r.advance(.1); if #s.m.calls>0 then break end; if s.m.inFlight>0 then s.m.respond() end end
    run=s.serve(600,false)
    -- Primeiro o prazo vence (timeout); na nova tentativa, a releitura fica sem resposta (0.32.0: no_answer, nada é planejado
    -- em cima de abas sem dados): para.
    equal(run.stopped,"guild_failed"); equal(run.g.codes.timeout,1); equal(run.g.codes.no_answer,1); equal(s.m.cursor,nil)
    -- Cancelar com o item no cursor (levando para outra aba): o item volta ao lugar.
    s=guildScene()
    guildPlan(s)
    run=assert(s.org.Run({mode="auto"}))
    for _=1,200 do
        s.r.advance(.1)
        if s.m.cursor then break end
        if s.m.inFlight>0 then s.m.respond() end
    end
    assert(s.m.cursor,"nenhum item levado entre abas")
    assert(s.org.Cancel())
    equal(s.m.cursor,nil); equal(s.org.Current().stopped,"cancel")
end)

-- Tela: abas da janela Itens da conta e botão no banco aberto ---------------------------------------------------------------
local function texts(list) local out={}; for _,b in pairs(list) do if b.shown and b.label then out[#out+1]=b.label.text end end; table.sort(out); return table.concat(out," | ") end
local function pillText(s,key) local b=s.win.Surface().pill[key]; return b and s.win.Surface().used[b] and b.label.text or nil end
test("organizar na tela: janela do organizador com as cinco seções, teclado, lista da aba e execução",function()
    local s=orgScene()
    s.setBag(6,98,{[1]={100,50},[2]={400,1},[8]={102,30},[15]={100,170}})
    s.setBag(7,98,{[1]={200,7}})
    s.openBank()
    local I=s.items
    -- 0.53.0: a janela Itens da conta virou Bolsas e profissões (Integration/BagsWindow.lua); a grade da aba Bolsas antiga
    -- (BankOrganizerView) saiu. A fachada continua abrindo o organizador.
    -- "Organizar" abre a janela do organizador no Mapa.
    assert(I.SetTab("organize"))
    local W=s.win
    equal(W.Shown(),true); equal(W.Section(),"mapa")
    assert(W.Text("mapa.tname.bank:Player-1-AAA:6"):find("Aba 1",1,true))
    assert(W.Text("mapa.tcats.bank:Player-1-AAA:6"):find("sem regra",1,true))
    -- Teclado: Tab vai às seções; as setas trocam de seção com o foco nelas; o rótulo falado vai à dica.
    local root=W.Surface().root
    root.scripts.OnKeyDown(root,"TAB")
    equal(W.Surface().focus,1); assert(W.Surface().spoken:find("Seção Mapa dos bancos",1,true),W.Surface().spoken)
    root.scripts.OnKeyDown(root,"RIGHT")
    equal(W.Section(),"aba"); assert(W.Surface().spoken:find("Editar a aba",1,true),W.Surface().spoken)
    -- Editar a aba: acrescentar (escolha com < >), subir, tirar, Diversos e direção.
    for _=1,30 do if (pillText(s,"aba.add") or ""):find("Herborismo",1,true) then break end; W.Click("aba.pnext") end
    W.Click("aba.add")
    equal(table.concat(s.org.Rules()[1].accept,","),"her")
    for _=1,30 do if (pillText(s,"aba.add") or ""):find("Tecidos",1,true) then break end; W.Click("aba.pnext") end
    W.Click("aba.add")
    equal(table.concat(s.org.Rules()[1].accept,","),"her,alf")
    W.Click("aba.up.2"); equal(table.concat(s.org.Rules()[1].accept,","),"alf,her")
    W.Click("aba.rm.1"); equal(table.concat(s.org.Rules()[1].accept,","),"her")
    W.Click("aba.misc"); equal(s.org.Rules()[1].misc,true)
    W.Click("aba.misc"); equal(#s.org.Rules(),0)
    for _=1,30 do if (pillText(s,"aba.add") or ""):find("Herborismo",1,true) then break end; W.Click("aba.pnext") end
    W.Click("aba.add")
    W.Click("aba.desc"); equal(s.org.Rules()[1].dir,"desc"); W.Click("aba.asc"); equal(s.org.Rules()[1].dir,"asc")
    -- Nome recomendado aparece; sem a opção ligada, Aplicar no jogo fica desligado com o motivo.
    assert(W.Text("aba.newt"):find("Herborismo",1,true),W.Text("aba.newt"))
    equal(W.Surface().pill["aba.apply"].disabled,true)
    -- Rodapé: Ver o plano (o plano pequeno volta na hora) e a Execução.
    W.Click("foot.go")
    equal(W.Section(),"exec")
    local plan=assert(s.org.Plan())
    local lines={}; for _,l in ipairs(W.Surface().lines or {}) do lines[#lines+1]=l.text end
    local all=table.concat(lines,"\n")
    assert(all:find("1 pilhas se juntam",1,true) and all:find("3 ficam (já numa aba que aceita)",1,true),all)
    assert(W.Text("exec.homeh"),"sem a lista de sem destino")
    -- Antes e depois: resumo e as duas grades.
    W.SetSection("previa")
    -- A pedra fica (sem destino: não sai); nada entra; as Micoflores se juntam e mudam de lugar.
    equal(pillText(s,"previa.k.out"),"Saem 0"); equal(pillText(s,"previa.k.in"),"Entram 0")
    assert(W.Surface().objs.cell["previa.before:1"] and W.Surface().objs.cell["previa.afterg:1"],"grades de antes e depois ausentes")
    for _,prefix in ipairs({"previa.before:","previa.afterg:"}) do
        local hasStack=false
        for key,cell in pairs(W.Surface().objs.cell) do
            if key:sub(1,#prefix)==prefix and W.Surface().used[cell] and cell.count:IsShown() then hasStack=true end
        end
        assert(hasStack,"quantidade de estoque ausente em "..prefix)
    end
    equal(#s.m.calls,0)
    -- Executar na Execução e conferir; o progresso atualiza sem redesenhar.
    W.SetSection("exec")
    W.Click("exec.run")
    local run=s.serve()
    equal(run.stopped,nil); equal(#run.wrong,0)
    -- 0.34.0: "Pronto. X de X movimentos feitos" (com as pilhas que esperam a guilda, quando há).
    assert(W.Text("exec.status"):find("Pronto. 4 de 4 movimentos feitos",1,true),W.Text("exec.status"))
    -- Esc fecha a janela.
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(W.Shown(),false)
end)

test("organizar na tela: categorias (pôr, tirar, devolver, fica comigo, ordem, personalizada com confirmação) e o botão do banco",function()
    local s=orgScene()
    s.setBag(6,8,{[1]={100,5},[2]={102,3}})
    s.setBag(7,8,{[1]={200,7}})
    s.openBank()
    assert(s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}}))
    local W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    -- 0.34.0: grade de itens; o item escolhido mostra os detalhes e as ações.
    local function pick(id)
        for _,b in pairs(W.Surface().objs.gcell or {}) do if W.Surface().used[b] and b.itemID==id then b.scripts.OnClick(b,"LeftButton"); return b end end
        error("item fora da grade: "..tostring(id))
    end
    pick(102)
    assert(W.Text("cat.seln"):find("Folha de Paz",1,true),W.Text("cat.seln"))
    -- Tirar e devolver ("Tirados por você").
    W.Click("cat.selout")
    equal(table.concat(s.org.Model().edits.her.minus,","),"102")
    W.Click("cat.back1"); equal(s.org.Model().edits.her,nil)
    -- Fica comigo e a ordem dos bancos da categoria.
    pick(102); W.Click("cat.selkeep"); equal(table.concat(s.org.Model().keep,","),"102")
    W.Click("cat.ow"); equal(s.org.Model().order.her,"bando")
    W.Click("cat.og"); equal(s.org.Model().order.her,nil)
    -- Pôr item: busca nos itens da conta; o linho sai de Tecidos e entra em Herborismo.
    W.Surface().edit["cat.itq"].onText("Linho")
    assert(pillText(s,"cat.sug1"):find("hoje em Tecidos",1,true),pillText(s,"cat.sug1"))
    W.Click("cat.sug1")
    equal(table.concat(s.org.Model().edits.her.plus,","),"200"); equal(table.concat(s.org.Model().edits.alf.minus,","),"200")
    equal(s.n.BankOrganizer.CategoryOf(s.org.Catalog(),{itemID=200,classID=7,subclassID=5}),"her")
    -- Personalizada: criar, renomear, incluir, cor, ícone e apagar com confirmação.
    W.Click("cat.new")
    equal(#s.org.Model().custom,1); equal(W.Surface().cat,"c1")
    W.Surface().edit["cat.ename"].onEnter("Forjador")
    W.Click("cat.inc.min"); W.Click("cat.color2")
    local m=s.org.Model().custom[1]
    equal(m.name,"Forjador"); equal(table.concat(m.include,","),"min"); equal(m.color,"6fd08c")
    local icon=W.Surface().objs.icb["cat.ic1"]; icon.scripts.OnClick(icon)
    equal(s.org.Model().custom[1].icon,"Trade_Mining")
    W.Click("cat.del"); equal(#s.org.Model().custom,1)
    W.Click("cat.delyes"); equal(#s.org.Model().custom,0)
    -- O que o NerdWow guarda: só diferenças, por ID; nenhum nome de personagem.
    W.Click("cat.store")
    local store=W.Text("cat.storet")
    assert(store:find("her: mais {200}",1,true),store); equal(store:find("Thalyss",1,true),nil)
    -- Botão no banco da Blizzard: quadro próprio, ancorado, sem tocar no BankFrame; abre o organizador.
    W.Toggle(false)
    local bank=s.r.env.CreateFrame("Frame","BankFrame",s.r.env.UIParent); bank:SetSize(600,400); bank:Show()
    s.r.env.BankFrame=bank
    s.openBank(); s.r.advance(.2)
    local b=s.org.Button()
    assert(b and b.shown,"botão não apareceu")
    equal(b.points and b.points[1] and b.points[1][2],bank)
    equal(bank.scripts.OnShow,nil)
    b.scripts.OnClick(b,"LeftButton")
    equal(W.Shown(),true); equal(W.Section(),"mapa")
    s.orgEvent("BANKFRAME_CLOSED"); equal(b.shown,false)
    assert(s.settings.Set("orgButton",false)); s.openBank(); s.r.advance(.2); equal(b.shown,false)
end)

test("pôr item na categoria: nome literal, nome conhecido pelo cliente, vínculo e número sem inventário",function()
    local s=orgScene()
    local W,env=s.win,s.r.env
    local recipe={itemID=21219,name="Receita: Delícia de Sabichão",classID=9,subclassID=5}
    local outside={itemID=9901,name="Receita: de Teste",classID=9,subclassID=5}
    s.n.AccountInventoryAPI.Groups=function() return {{item=recipe}} end
    s.n.AccountInventoryAPI.Info=function(key) return key=="9901" and outside or {itemID=tonumber(key),pending=true} end
    env.C_Item.GetItemInfoInstant=function(value) if value==outside.name then return outside.itemID end end
    env.C_Item.DoesItemExistByID=function(id) return id~=99999999 end
    assert(W.Open("categorias"))
    W.SetCategoryForTest("cul")
    local function input(value,commit)
        local box=W.Surface().edit["cat.itq"]
        box:SetText(value); box.scripts.OnTextChanged(box,true)
        if commit then box.scripts.OnEnterPressed(box) end
        equal(env.GetCursorInfo(),nil)
    end
    input(recipe.name)
    assert(pillText(s,"cat.sug1"):find("já está em Culinária",1,true))
    W.Click("cat.sug1")
    assert(W.Text("cat.putstatus"):find("já está em Culinária",1,true))
    equal(s.org.Model().edits.cul,nil)
    W.SetCategoryForTest("min")
    input(outside.name,true)
    input("|cffffffff|Hitem:9902::::::::|h[Item além da conta]|h|r",true)
    input(" 9903 ",true)
    input("99999999",true)
    assert(W.Text("cat.putstatus"):find("Nenhum item encontrado",1,true))
    equal(table.concat(s.org.Model().edits.min.plus,","),"9901,9902,9903")
    equal(#s.m.calls,0)
end)

test("pôr item na categoria: nome parcial normalizado, candidatos múltiplos e cache frio",function()
    local s=orgScene()
    local W=s.win
    s.org.UseSampleForTest(s.n.SelfTestFixtures.OrganizeSample())
    W.Open("categorias")
    local checks=W.CheckSampleSearch(function() s.r.advance(.05) end)
    for _,key in ipairs({"accent","partial","multiple","cold","empty"}) do assert(checks[key],key) end
    local edit=W.Surface().edit["cat.itq"]
    edit.onText("nome inexistente")
    s.r.advance(.2)
    assert(W.Text("cat.nohit"):find("nos itens que o NerdWow já viu",1,true))
    equal(#s.m.calls,0)
end)

test("pôr item na categoria: Item carga assíncrona para orgGather sem tocar no inventário",function()
    local s=orgScene()
    local id,requested,loaded=919901,0,false
    local info=s.inv.Info
    s.inv.Info=function(key,noRequest)
        if key~=tostring(id) then return info(key,noRequest) end
        if not loaded then return {itemID=id,pending=true} end
        return {itemID=id,name="Barra de Elemêntio Encantada",icon=134580,classID=7,subclassID=7}
    end
    assert(s.settings.Set("orgGather",s.n.BankOrganizer.EncodeGather({min={id}})))
    s.r.env.C_Item.DoesItemExistByID=function(itemID) return itemID==id end
    s.r.env.Item={CreateFromItemID=function(_,itemID)
        equal(itemID,id); requested=requested+1
        return {ContinueOnItemLoad=function(_,callback) s.r.after(.1,function() loaded=true; callback() end) end}
    end}
    s.win.Open("categorias")
    s.win.Surface().edit["cat.itq"].onText("elementio encantada")
    equal(requested,1)
    assert(s.win.Text("cat.nohit"):find("Carregando",1,true))
    s.r.advance(.2)
    assert(pillText(s,"cat.sug1"):find("Barra de Elemêntio Encantada",1,true))
    assert(s.win.Surface().pill["cat.sug1"].tabIcon:IsShown())
    equal(#s.m.calls,0)
end)

test("pôr item na categoria: cursor devolvido ao receber das bolsas, bancos, guilda e vínculo",function()
    local s=orgScene()
    local W,env=s.win,s.r.env
    local cursor,clears
    local privateMessage
    s.n.Wow.Print=function(message) privateMessage=message end
    clears=0
    env.GetCursorInfo=function() if cursor then return cursor.kind,cursor.id,cursor.link end end
    env.ClearCursor=function()
        equal(cursor.kind,"item")
        cursor.origin.returned=true
        cursor=nil; clears=clears+1
    end
    assert(W.Open("categorias"))
    W.SetCategoryForTest("cul")
    local function drop(source,id,area,kind)
        local origin={source=source}
        cursor={kind=kind or "item",id=source~="vínculo" and id or nil,
            link="|Hitem:"..id.."::::::::|h[Item de teste]|h",origin=origin}
        local target=W.Surface().objs.categoryDrop[area]
        target.scripts.OnReceiveDrag(target)
        return origin
    end
    for i,source in ipairs({"bolsas","banco","bando","guilda","vínculo"}) do
        local origin=drop(source,9900+i,i%2==1 and "cat.dropHeader" or "cat.dropGrid")
        equal(cursor,nil); assert(origin.returned)
    end
    equal(table.concat(s.org.Model().edits.cul.plus,","),"9901,9902,9903,9904,9905")
    assert(drop("bolsas",9901,"cat.dropGrid").returned)
    assert(W.Text("cat.putstatus"):find("já está em Culinária",1,true))
    W.Click("cat.new")
    assert(drop("bolsas",9906,"cat.dropHeader").returned)
    equal(s.org.Model().custom[1].plus[1],9906)
    W.SetCategoryForTest("cul")
    assert(drop("banco",9906,"cat.dropHeader").returned)
    assert(W.Text("cat.putstatus"):find("para Culinária",1,true))
    equal(#s.org.Model().custom[1].plus,0)
    s.combat=true
    assert(drop("guilda",9907,"cat.dropHeader").returned)
    assert(privateMessage:find("Espere o combate acabar",1,true),privateMessage)
    equal(table.concat(s.org.Model().edits.cul.plus,","),"9901,9902,9903,9904,9905,9906")
    equal(cursor,nil)
    equal(clears,9)
    local returns=0
    for _,entry in ipairs(s.records) do
        if entry.code=="organizer_category_cursor_returned" then returns=returns+1 end
    end
    equal(returns,clears); equal(#s.m.calls,0)
end)

test("organizador parado: custo da janela e lote de eventos",function()
    local s=orgScene()
    s.org.UseSampleForTest(s.n.SelfTestFixtures.OrganizeSample())
    s.settings.Set("themeAuto",false); s.settings.Set("theme","nerdistorias")
    s.settings.Set("reduceMotion",false)
    s.win.Open("categorias"); s.win.SetCategoryForTest("min")
    s.r.advance(1)
    local root=s.win.Surface().root
    local function visible(f)
        while f do if f.IsShown and not f:IsShown() then return false end; f=f:GetParent() end
        return true
    end
    local function belongs(f)
        while f do if f==root then return true end; f=f:GetParent() end
    end
    local updates,ms,maxFrame=0,0,0
    local clock=function() return os.clock()*1000 end
    s.r.env.debugprofilestop=clock
    for _,f in ipairs(s.r.frames) do if not f.IsMouseOver then f.IsMouseOver=function() return false end end end
    for _=1,600 do
        local start=clock()
        for _,f in ipairs(s.r.frames) do
            local fn=f.scripts.OnUpdate
            if fn and belongs(f) and visible(f) then updates=updates+1; fn(f,1/60) end
        end
        local elapsed=clock()-start; ms=ms+elapsed; maxFrame=math.max(maxFrame,elapsed)
    end
    local layouts=0
    local layout=s.win.Layout
    s.win.Layout=function(...) layouts=layouts+1; return layout(...) end
    local start=clock()
    for _=1,10 do s.invEvents.scripts.OnEvent(s.invEvents,"BAG_UPDATE_DELAYED"); s.n.AccountInventoryAPI.Invalidate() end
    s.r.advance(1)
    t.orgIdleBench=string.format("Organizador parado: %d OnUpdate/600 quadros, %.3f ms/quadro (máximo %.3f), 20 avisos, %d layouts, %.3f ms/aviso.",updates,ms/600,maxFrame,layouts,(clock()-start)/20)
    assert(updates==0,"OnUpdate ativo com a janela parada")
    assert(ms/600<.2,"orçamento de .2 ms/quadro")
    assert(layouts<=2,t.orgIdleBench)
end)

test("organizador parado: eventos de bolsas e banco agrupados, foto igual não redesenha",function()
    local s=orgScene()
    s.setBag(6,98,{[1]={100,1}}); s.openBank()
    assert(s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}}))
    s.win.Open("categorias"); s.win.SetCategoryForTest("her"); s.r.advance(1)
    local layouts=0
    local old=s.win.Layout
    s.win.Layout=function(...) layouts=layouts+1; return old(...) end
    local function burst()
        for _=1,10 do
            s.orgEvent("BAG_UPDATE",6)
            s.orgEvent("BAG_UPDATE_DELAYED")
            s.invEvents.scripts.OnEvent(s.invEvents,"BAG_UPDATE_DELAYED")
            s.invEvents.scripts.OnEvent(s.invEvents,"PLAYERBANKSLOTS_CHANGED",1)
        end
        s.r.advance(1)
    end
    burst(); equal(layouts,0)
    s.setBag(6,98,{[1]={100,1},[2]={102,1}})
    local frames=#s.r.frames
    burst(); equal(layouts,1)
    equal(s.win.Surface().grid.items,2)
    -- O desenho usa as células já existentes; só objetos de conteúdo que aparecem pela primeira vez podem ser alocados.
    local warmed=#s.r.frames
    assert(warmed>=frames)
    burst(); equal(layouts,1); equal(#s.r.frames,warmed)
    s.setBag(6,98,{[1]={100,2},[2]={102,1}})
    burst(); equal(layouts,2); equal(#s.r.frames,warmed)
end)

test("organizar Barra de aço pelos três caminhos, sem criar abas ou categorias",function()
    local s=orgScene()
    s.org.UseSampleForTest(s.n.SelfTestFixtures.OrganizerSteel())
    local result=s.win.CheckSampleSteel()
    for _,method in ipairs({"cursor","shift","link","cheia"}) do assert(result[method],method) end
    equal(#s.m.calls,0)
end)

test("organizar páginas reais: Barra de ferro, migração, arraste, falta de espaço e atalho",function()
    local s=orgScene()
    s.org.UseSampleForTest(s.n.SelfTestFixtures.OrganizerPages(false))
    local checks=s.win.CheckSamplePages()
    for _,name in ipairs({"two","migration","iron","plan","drag","shortcut","single","full","empty"}) do assert(checks[name],name) end
    s.win.Open("categorias"); s.win.SetCategoryForTest("min")
    local sample=s.org.Sample()
    assert(s.win.ReceiveSampleCategoryLink("|Hitem:3575|h[Barra de ferro]|h"))
    s.r.env.IsAltKeyDown=function() return true end
    s.shift=true
    s.win.FocusGridForTest(2)
    s.win.Key(nil,"RIGHT")
    equal(s.org.PageTargets().min[3575],"warband:16")
    local index
    for _,b in pairs(s.win.Surface().objs.gcell) do if s.win.Surface().used[b] and b.itemID==3575 then index=b.index end end
    s.win.FocusGridForTest(index)
    s.win.Key(nil,"LEFT")
    equal(s.org.PageTargets().min[3575],"warband:15")
    equal(#s.m.calls,0)
end)

-- 0.57.0: categoria personalizada nova, sem aba ligada: lista, aviso, Editar a aba e os cinco caminhos de pôr itens.
-- 0.58.0: a grade 14 × 7 aparece com a página única de rascunho ("Ainda sem aba no banco"); a lista com a origem fica
-- abaixo dela, como apoio; ligar a primeira aba (pelo caminho da janela) deixa os itens nas mesmas casas, inclusive o que
-- foi arrumado à mão no rascunho. Nada é gravado no perfil nem movido.
test("categoria nova sem aba: rascunho na grade, lista com origem, cinco caminhos e mesmas casas ao ligar a aba",function()
    local s=orgScene()
    s.org.UseSampleForTest(s.n.SelfTestFixtures.OrganizerPages(false))
    local before=s.org.Model()
    local checks,link,restore=s.win.SampleNewCategory(function() s.r.advance(.1) end)
    for _,name in ipairs({"created","notice","cursor","shift","link","id","search","include","select","take","back","button","draft","arrange"}) do
        assert(checks[name],name)
    end
    -- Rascunho: casas do desenho (98, uma página), sem "sem lugar", o aviso e a lista de apoio abaixo da grade.
    local surface=s.win.Surface()
    local cells=0
    for _,b in pairs(surface.objs.gcell or {}) do if surface.used[b] then cells=cells+1 end end
    equal(cells,98)
    equal(surface.grid.draft,true); equal(surface.grid.pages,1)
    equal(s.win.Text("cat.overflow"),nil)
    assert(s.win.Text("cat.gcount"):find("rascunho",1,true),s.win.Text("cat.gcount"))
    assert(s.win.Text("cat.listh"),"lista de apoio ausente no rascunho")
    assert(surface.noTabY and surface.noTabY>0)
    -- Nenhuma página além do rascunho e nenhuma aba criada: o desenho não tem destino gravado para o rascunho.
    for _,targets in pairs(s.org.PageTargets()) do for _,key in pairs(targets) do assert(key~="draft","rascunho virou destino") end end
    assert(link(),"o rascunho não virou a página da aba com os itens nas mesmas casas")
    equal(s.win.Text("cat.listh"),nil)
    restore()
    -- A amostra anterior volta; o perfil não ganhou categoria.
    equal(s.org.Sample().containers[1].label,"Mineração antiga")
    equal(#s.m.calls,0)
    equal(#(before.custom or {}),#(s.org.Model().custom or {}))
end)

test("origem do item na categoria: posto, incluído, busca e regra do jogo",function()
    local O=t.core().BankOrganizer
    local model=O.ModelNew(O.EmptyModel())
    local id=model.custom[1].id
    model=O.ModelInclude(model,id,"min")
    model=O.ModelPut(model,id,3575,"fer")
    local cat=O.Catalog(model)
    equal(O.ItemOrigin(cat,id,{itemID=3575},id),"put")
    local code,from=O.ItemOrigin(cat,id,{itemID=2770},"min")
    equal(code,"include"); equal(from,"min")
    equal(O.ItemOrigin(cat,"min",{itemID=2770},"min"),"game")
    equal(O.ItemOrigin(cat,"nada",{itemID=1},"min"),nil)
    model=O.ModelSet(model,id,{query="minério"})
    cat=O.Catalog(model)
    equal(O.ItemOrigin(cat,id,{itemID=2771},"her"),"search")
    model=O.ModelPut(model,"min",4306,"alf")
    cat=O.Catalog(model)
    equal(O.ItemOrigin(cat,"min",{itemID=4306},"min"),"put")
end)

test("organizar páginas reais: desenho legado migra uma vez e destino sobrevive ao recarregar",function()
    local s=orgScene()
    s.setBag(6,98,{[1]={100,1},[2]={102,1}}); s.setBag(7,98,{})
    s.openBank()
    for _,tab in ipairs(s.org.Tabs("bank")) do assert(s.org.SetRule(tab.key,{accept={"her"}})) end
    local legacy={102}; for i=2,249 do legacy[i]=0 end; legacy[250]=100
    assert(s.org.SetOrder({her=legacy}))
    s.win.Open("categorias"); s.win.SetCategoryForTest("her")
    equal(s.root.organizer.pagesMigrated.her,1)
    equal(s.org.Order().her[99],100)
    local original=s.root.organizer.order
    s.win.SetCategoryForTest("her"); equal(s.root.organizer.order,original)
    assert(s.win.MoveToPage(102,2))
    local owner=assert(s.n.OrganizerSettings.Open(s.root,s.settings))
    equal(owner.PageTargets().her[102],s.org.Tabs("bank")[2].key)
    equal(owner.DrawingMigrated("her"),true)
    equal(#s.m.calls,0)
end)

test("pôr item na categoria: Shift mais clique mantém o chat e só altera a categoria selecionada",function()
    local s=orgScene()
    local W,env=s.win,s.r.env
    local inserted=0
    env.IsModifiedClick=function(key) return key=="CHATLINK" and s.shift end
    env.ChatFrameUtil={InsertLink=function() inserted=inserted+1; return true end}
    local mouseUp
    env.ItemRefTooltip={HookScript=function(_,event,callback) equal(event,"OnMouseUp"); mouseUp=callback end}
    env.TooltipUtil={GetDisplayedItem=function() return "Item da dica","|Hitem:9910|h[Item da dica]|h" end}
    env.hooksecurefunc=function(target,key,callback)
        local original=target[key]
        target[key]=function(link) local result=original(link); callback(link); return result end
    end
    assert(W.Open("categorias"))
    W.SetCategoryForTest("cul")
    local function click(id)
        assert(env.ChatFrameUtil.InsertLink("|Hitem:"..id.."|h[Item de teste]|h"))
        equal(env.GetCursorInfo(),nil)
    end
    click(9901)
    s.shift=true
    for id=9902,9906 do click(id) end
    s.org.Current=function() return {} end
    click(9911)
    s.org.Current=function() return {finished=true} end
    click(9907)
    s.org.Current=function() return nil end
    mouseUp(env.ItemRefTooltip,"LeftButton")
    equal(env.GetCursorInfo(),nil)
    W.SetSection("mapa")
    click(9908)
    W.Toggle(false)
    click(9909)
    equal(inserted,10)
    equal(table.concat(s.org.Model().edits.cul.plus,","),"9902,9903,9904,9905,9906,9907,9910")
    equal(#s.m.calls,0)
end)

-- 0.28.0: banco da guilda gravado sem nenhuma aba (Guardiões Celestiais). Na 12.1.7 a janela abre pelo gerenciador de
-- interação (PLAYER_INTERACTION_MANAGER_FRAME_SHOW, GuildBanker = 10): só GUILDBANKFRAME_OPENED não bastava. Abertura sem
-- aba gravada vira registro no diagnóstico com o motivo, e uma resposta vazia não apaga as abas já guardadas.
test("banco da guilda: abre pelo gerenciador de interação, espera as abas e registra o motivo quando nada é gravado",function()
    local function codes(s,code) local out={}; for _,r in ipairs(s.records or {}) do if r.code==code then out[#out+1]=r.context and r.context.stage end end; return table.concat(out,",") end
    -- Abas chegam depois da abertura (GUILDBANK_UPDATE_TABS): a leitura espera e segue. (Evento sem esgotar os timers.)
    local s=orgScene()
    local function raw(event,...) s.invEvents.scripts.OnEvent(s.invEvents,event,...) end
    raw("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    s.r.advance(1)
    equal(codes(s,"inventory_guild_empty"),"")
    s.guildTab(1,{[1]={102,4}},{deposit=true,withdraw=-1})
    raw("GUILDBANK_UPDATE_TABS")
    for _=1,3 do s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED"); s.r.advance(.5) end
    local root=s.store.Root()
    local guild=root.guilds["Casa Nerd-Azralon"]
    assert(guild and guild.place and guild.place.tabs[1],"aba 1 não gravada")
    -- Outra abertura em que o jogo não informa abas: espera, registra no_tabs e não apaga a aba guardada.
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE",10)
    s.m.gtabs={}
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    s.r.advance(s.n.AccountInventoryAPI.GUILD_TABS_WAIT+.5)
    equal(codes(s,"inventory_guild_empty"),"no_tabs")
    assert(guild.place.tabs[1],"resposta vazia apagou a aba guardada")
    -- Abrir pelos dois eventos (o documentado e o do Retail) não abre duas leituras; 0.32.0: a abertura não consulta nada.
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE",10)
    s.guildTab(1,{[1]={102,4}},{deposit=true,withdraw=-1})
    local before=#s.queries
    s.inventoryEvent("GUILDBANKFRAME_OPENED"); local g=s.n.AccountInventoryAPI.GuildState()
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    equal(s.n.AccountInventoryAPI.GuildState(),g); equal(#s.queries-before,0)
    -- Sem guilda informada: motivo no_guild (uma vez por sessão); outro tipo de interação não abre nada.
    local s2=orgScene(); s2.noGuild=true
    s2.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",8)
    equal(codes(s2,"inventory_guild_empty"),"")
    s2.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    equal(codes(s2,"inventory_guild_empty"),"no_guild")
    equal(s2.n.AccountInventoryAPI.LastGuildEmpty(),"no_guild")
end)

-- 0.29.0: regra do usuário: a aba só guarda o que aceita. Destinos, em ordem: a aba que aceita (0.31.0: compartilhados
-- primeiro), Diversos do banco, a do outro banco aberto, bolsas; sem destino, fica com o motivo.
test("organizar: itens fora do lugar seguem a cadeia de destinos, com vínculo e motivos",function()
    local Org=O()
    local function wtab(ci,slots,accept,items) return tab(ci,slots,accept,"asc",items,{key="warband:"..(14+ci),id=14+ci,bank="warband"}) end
    local function scopeWith(bagItems)
        return {kind="bank",info=info,catalog=catalog(),containers={
            tab(1,6,"her","asc",{[1]={item="100",count=50},[2]={item="200",count=20},[3]={item="400",count=1},[4]={item="500",count=1,bound=true},
                [5]={item="201",count=5},[6]={item="101",count=1}},{bank="bank"}),
            tab(2,2,"misc","asc",{[1]={item="300",count=3}},{bank="bank"}),
            wtab(3,4,"alf",{}),
            wtab(4,2,"equip",{}),
            {id=0,key="bags:0",label="Bolsa 1",slots=2,bag=true,items=bagItems},
        },allowed=function(item,holder,from,to) return not (to and to.bank=="warband" and holder.bound) end}
    end
    local scope=scopeWith({[1]={item="102",count=9}})
    local plan=Org.Plan(scope)
    equal(plan.failure,nil)
    -- O que sai: os tecidos vão à aba de Tecidos do Bando de Guerra; o elmo vinculado não entra no Bando de Guerra e vai à
    -- Diversos do banco; a pedra (sem categoria) não cabe na Diversos e vai às bolsas. A poção (nenhuma aba aceita) fica na
    -- Diversos: é sobra.
    local out={}
    for _,ev in ipairs(plan.evicted) do out[#out+1]=ev.stack.item.name..">"..ev.to.."|"..table.concat(ev.reasons,"+") end
    table.sort(out)
    equal(table.concat(out," ; "),"Elmo Rúnico>misc|o Bando de Guerra não aceita (vinculado ao personagem) ; Fio Ondulante>tab| ; "..
        "Pedra Estranha>bags|sem categoria+Diversos cheia ; Tecido de Linho>tab|")
    equal(plan.counts.leftovers,2)
    local state=run(scope,plan)
    equal(names(state,1,6),"Micoflor×50, Lótus Dourado×1, -, -, -, -")
    equal(names(state,2,2),"Poção de Cura×3, Elmo Rúnico×1")
    equal(names(state,3,4),"Tecido de Linho×20, Fio Ondulante×5, -, -")
    equal(names(state,4,2),"-, -")
    equal(names(state,5,2),"Folha de Paz×9, Pedra Estranha×1")
    equal(#Org.Verify(plan,state),0)
    -- Nenhuma troca nem caminho aberto entre bancos diferentes (o outro banco pode recusar o que seria empurrado).
    for _,step in ipairs(plan.steps) do
        if step.type=="swap" or step.type=="park" then
            assert((scope.containers[step.from.ci].bank)==(scope.containers[step.to.ci].bank),"troca entre bancos")
        end
    end
    -- Bolsas cheias: a pedra fica fora do lugar, sem destino, com a cadeia de motivos, e ocupa o espaço dela.
    scope=scopeWith({[1]={item="102",count=9},[2]={item="102",count=1}})
    plan=Org.Plan(scope)
    equal(#plan.stranded,1)
    equal(table.concat(plan.stranded[1].reasons,", "),"sem categoria, Diversos cheia, sem espaço nas bolsas")
    state=run(scope,plan)
    equal(names(state,1,6),"Micoflor×50, Lótus Dourado×1, Pedra Estranha×1, -, -, -")
    equal(#Org.Verify(plan,state),0)
end)

-- 0.29.0: aparência pela coleção real (decisão do usuário, 14/12/2026) ---------------------------------------------------------
test("motor de filtros: aparencia:faltando e aparencia:tenho, desconhecido enquanto o jogo não informa",function()
    local S=t.core().ItemSearch
    local helm={itemID=500,name="Elmo",classID=4,subclassID=4,appearance="faltando"}
    local known={itemID=501,name="Elmo Antigo",classID=4,subclassID=4,appearance="tenho"}
    local unknown={itemID=502,name="Elmo Novo",classID=4,subclassID=4}
    local herb={itemID=100,name="Micoflor",classID=7,subclassID=9}
    local tree=assert(S.Parse("aparencia:faltando",{}))
    equal(S.Match(tree,helm),true); equal(S.Match(tree,known),false); equal(S.Match(tree,unknown),nil)
    -- O que não vira aparência fica fora (nem faltando nem tenho).
    equal(S.Match(tree,herb),false); equal(S.Match(assert(S.Parse("aparencia:tenho",{})),herb),false)
    -- Apelidos e sugestões; valor desconhecido dá erro claro.
    equal(S.Match(assert(S.Parse("transmog:falta",{})),helm),true); equal(S.Match(assert(S.Parse("ap:coletada",{})),known),true)
    local _,err=S.Parse("aparencia:roxa",{}); equal(err.code,"unknown_value")
    local sug=S.Suggest("aparencia:",{}); equal(sug[1].token,"aparencia:faltando")
    -- Categoria Transmog pronta: aparência que a conta ainda não tem; desconhecido não cai em Equipamentos.
    local Org=t.core().BankOrganizer
    local cat=Org.Catalog(nil,{chars={}})
    equal(Org.CategoryOf(cat,helm),"transmog"); equal(Org.CategoryOf(cat,known),"equip")
    local g,why=Org.CategoryOf(cat,unknown); equal(g,nil); equal(why,"pending")
end)

test("itens da conta: aparência lida da coleção da conta, com cache, espera dos dados e atualização ao coletar",function()
    local s=orgScene()
    local env=s.r.env
    local collected={[9001]=false,[9002]=true}
    local calls=0
    env.C_Item.IsDressableItemByID=function(link) return tostring(link):find("item:400",1,true)==nil end
    env.C_TransmogCollection={
        GetItemInfo=function(link) calls=calls+1
            local id=tonumber(tostring(link):match("item:(%d+)"))
            if id==500 then return 7001,9001 elseif id==501 then return 7002,9003 elseif id==502 then return nil end end,
        AccountCanCollectSource=function(source) return true,true end,
        PlayerHasTransmogItemModifiedAppearance=function(source) return collected[source]==true end,
        GetAllAppearanceSources=function(appearance) if appearance==7002 then return {9003,9002} end; return {9001} end,
    }
    LIVE[500]={"Elmo Rúnico",4,4,4,10,636,1}; LIVE[501]={"Elmo Antigo",3,4,4,10,610,1}; LIVE[502]={"Elmo Novo",3,4,4,10,620,1}
    local I=s.n.AccountInventoryAPI
    equal(I.Info("500").appearance,"faltando")
    -- Outra fonte da mesma aparência já coletada: "tenho".
    equal(I.Info("501").appearance,"tenho")
    -- O jogo não informa (sem dados): desconhecido, e o item é pedido.
    equal(I.Info("502").appearance,nil)
    -- Não vira aparência: "nenhuma" sem perguntar à coleção.
    local before=calls; equal(I.Info("400").appearance,"nenhuma"); equal(calls,before)
    -- Cache: a segunda leitura não pergunta de novo; coletar a aparência limpa o cache.
    before=calls; equal(I.Info("500").appearance,"faltando"); equal(calls,before)
    collected[9001]=true; s.inventoryEvent("TRANSMOG_COLLECTION_SOURCE_ADDED",9001)
    equal(I.Info("500").appearance,"tenho")
    LIVE[500],LIVE[501],LIVE[502]=nil,nil,nil
end)

-- 0.29.0: items_panel do autoteste real (a janela tinha ficado noutra aba e a busca não chegava à lista). 0.53.0: o painel
-- de filtros saiu com a janela Itens da conta; o caso continua: deixada na aba Bolsas, a fachada volta à aba Itens e a busca
-- vale para a lista.
test("bolsas e profissões: deixada na aba Bolsas, a fachada volta à aba Itens e a busca chega à lista",function()
    local s=orgScene()
    local I=s.items
    assert(I.OpenTab("bags")); equal(I.Surface().tab,"bags")
    assert(I.OpenTab("items")); equal(I.Surface().tab,"items")
    I.SetQueryForTest("tecido")
    equal(I.Surface().query,"tecido"); equal(I.Surface().tab,"items")
end)

-- 0.29.0: nome e ícone do grupo nas abas da Blizzard (decisão do usuário: só com prova no jogo de que não há taint). 0.31.0:
-- a primeira categoria da lista da aba (o recomendado e o personalizado são da entrega seguinte). --------------------------
test("organizar: nome e ícone do grupo nas abas só por clique, preservam o que a aba aceita e somem se o jogo bloquear",function()
    local s=orgScene()
    s.setBag(6,4,{}); s.setBag(15,4,{})
    local env=s.r.env
    local updates={}
    env.C_Bank.FetchPurchasedBankTabData=function(kind)
        if kind==0 then return {{ID=6,bankType=0,name="Aba 1",icon=1,depositFlags=37}} end
        return {{ID=15,bankType=2,name="Aba 1",icon=1,depositFlags=8}}
    end
    env.C_Bank.UpdateBankTabSettings=function(...) updates[#updates+1]={...} end
    env.GetFileIDFromPath=function(path) return path:find("Trade_Alchemy",1,true) and 136240 or nil end
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6",{"alq","her"},"asc"); setRule(s,"warband:15","misc","asc")
    -- Desligada por padrão: nada acontece.
    local n,why=s.org.ApplyTabLook("bank"); equal(n,nil); equal(why,"off"); equal(#updates,0)
    assert(s.settings.Set("orgTabLook",true))
    n=s.org.ApplyTabLook("bank")
    equal(n,2); equal(#updates,2)
    -- Banco do personagem: nome da primeira categoria, ícone pelo fileID e os depositFlags da aba como estavam.
    -- 0.33.0: nome recomendado ("Alquimia e Herborismo" passa de 16 letras: os nomes curtos) e o ícone da primeira categoria.
    equal(updates[1][1],0); equal(updates[1][2],6); equal(updates[1][3],"Poções e Ervas"); equal(updates[1][4],136240); equal(updates[1][5],37)
    equal(updates[2][2],15); equal(updates[2][3],"Diversos"); equal(updates[2][5],8)
    -- Em combate, não.
    s.combat=true; n,why=s.org.ApplyTabLook("bank"); equal(why,"combat"); s.combat=false
    -- O jogo bloqueia logo depois de aplicar: a opção some (de vez, para a conta) e o motivo vai ao diagnóstico.
    s.org.ApplyTabLook("bank")
    s.orgEvent("ADDON_ACTION_BLOCKED","NerdWow","UpdateBankTabSettings()")
    equal(s.org.TabLookAvailable(),false); equal(s.settings.Read("orgTabLook"),false)
    assert(s.org.TabLookReason():find("UpdateBankTabSettings",1,true))
    n,why=s.org.ApplyTabLook("bank"); equal(why,"off")
    local found=false; for _,r in ipairs(s.records or {}) do if r.code=="organize_tablook_blocked" then found=true end end
    assert(found,"bloqueio sem registro no diagnóstico")
    -- Guilda: só com a função e com o posto que pode editar as abas.
    local s2=orgScene()
    s2.guildTab(1,{},{deposit=true,withdraw=-1})
    s2.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    for _=1,3 do s2.m.respond(); s2.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED"); s2.r.advance(.5) end
    assert(s2.settings.Set("orgTabLook",true))
    setRule(s2,"guild:Casa Nerd-Azralon:1","alq","asc")
    -- 0.34.0: com "Não mexer" (guilda nova) nada é renomeado na guilda.
    local _,off=s2.org.ApplyTabLook("guild"); equal(off,"guild_off")
    assert(s2.org.SetGuildMode(nil,"tudo"))
    local guildCalls={}
    s2.r.env.SetGuildBankTabInfo=function(...) guildCalls[#guildCalls+1]={...} end
    s2.r.env.CanEditGuildBankTabInfo=function() return false end
    n,why=s2.org.ApplyTabLook("guild"); equal(why,"guild_rank"); equal(#guildCalls,0)
    s2.r.env.CanEditGuildBankTabInfo=function() return true end
    n=s2.org.ApplyTabLook("guild"); equal(n,1); equal(guildCalls[1][1],1); equal(guildCalls[1][2],"Alquimia")
end)

-- Medida de desempenho da execução (0.30.0) -----------------------------------------------------------------------------------
-- Banco cheio no cliente simulado: as 9 abas do banco do personagem e as 5 do Bando de Guerra (98 espaços cada), 85% ocupados
-- com 240 materiais diferentes e pilhas incompletas, categorias em quase todas as abas e a janela aberta na aba Organizar. O
-- servidor responde depois de um quadro com ITEM_LOCK_CHANGED, BAG_UPDATE e BAG_UPDATE_DELAYED (também para o inventário,
-- como no jogo). Mede por fora, com os.clock (CPU real, LuaJIT): leitura (API.Scope), plano e próximo passo (O.Plan e
-- O.NextStep), movimento (C_Container), janela (UI.Layout e a atualização leve da aba) e eventos; e cada quadro (cada
-- callback de C_Timer e cada evento entregue). Os números são do LuaJIT fora do jogo: servem para comparar antes e depois.
local function fullBankScene()
    local s=orgScene()
    local seed=12345
    local function rnd(n) seed=(seed*1103515245+12345)%2147483648; return seed%n+1 end
    local subs={5,6,7,8,9,12}
    for i=1,240 do
        local id=20000+i
        LIVE[id]={"Material "..i,rnd(3),7,subs[rnd(#subs)],rnd(12)-1,rnd(80),200}
    end
    local bankIds={6,7,8,9,10,11,12,13,14}
    local warIds={15,16,17,18,19}
    for _,id in ipairs(bankIds) do local items={}; for slot=1,98 do if rnd(100)<=85 then items[slot]={20000+rnd(240),rnd(200)} end end; s.setBag(id,98,items) end
    for _,id in ipairs(warIds) do local items={}; for slot=1,98 do if rnd(100)<=85 then items[slot]={20000+rnd(240),rnd(200)} end end; s.setBag(id,98,items) end
    s.r.env.C_Bank.FetchPurchasedBankTabIDs=function(kind) return kind==0 and bankIds or warIds end
    -- O servidor responde como no jogo: travas, BAG_UPDATE e BAG_UPDATE_DELAYED para todos os quadros.
    local respond=s.m.respond
    function s.m.respond()
        respond()
        s.orgEvent("BAG_UPDATE",6); s.orgEvent("BAG_UPDATE_DELAYED")
        s.invEvents.scripts.OnEvent(s.invEvents,"BAG_UPDATE_DELAYED")
    end
    s.openBank()
    local me="Player-1-AAA"
    -- 0.31.0: as mesmas abas com as categorias exclusivas (tecido, couro, metal, carne e peixe, erva, encantamento; Diversos).
    -- Tecidos e Herborismo também têm aba no Bando de Guerra: o banco do personagem esvazia para lá (compartilhados primeiro).
    local rules={[6]="alf",[7]="esf",[8]="fer",[9]="comida",[10]="her",[11]="enc",[12]="misc"}
    for id,g in pairs(rules) do setRule(s,"bank:"..me..":"..id,g,"asc") end
    setRule(s,"warband:15","alf","desc"); setRule(s,"warband:16","her","asc"); setRule(s,"warband:17","misc","asc")
    return s
end
t.fullBankScene=fullBankScene
test("organizar: orçamento no preparo de 194 movimentos em 14 abas",function()
    local function measure(legacy)
        local s=fullBankScene()
        local inv=s.n.AccountInventoryAPI
        local store=inv.Store()
        for id=6,19 do s.setBag(id,98,{}) end
        for i=1,194 do LIVE[20000+i]={"Material "..i,1,7,9,0,i,200} end
        for id=6,7 do
            local items={}
            for slot=1,97 do items[slot]={20000+slot+(id-6)*97,200} end
            s.setBag(id,98,items)
        end
        setRule(s,"warband:19","her","asc")
        for char=1,3 do
            local guid="Player-2-"..char
            store.SetCharacter(guid,{name="Exemplo "..char,level=80},1)
            for tab=1,6 do
                local entries={}
                for slot=1,98 do entries[slot]={item=tostring(20000+slot),count=slot} end
                store.SetTab(guid,"bank",tab,entries,1)
            end
        end
        local ms=0
        local each=store.Each
        store.Each=function(callback,yield)
            each(function(h) ms=ms+.02; callback(h) end,not legacy and yield or nil)
        end
        s.r.env.debugprofilestop=function() return ms+os.clock()*1000 end
        s.org.MakePlan("bank","organize")
        for _=1,2000 do if s.org.Plan() then break end; s.r.advance(.01) end
        local plan=assert(s.org.Plan(),tostring(s.org.PlanError()))
        equal(plan.moves,194); equal(#plan.scope.containers,20)
        return plan.maxSliceMs
    end
    local before,after=measure(true),measure(false)
    for _=2,4 do if after<=8 then break end; after=math.min(after,measure(false)) end
    t.orgPrepBench=string.format("Preparo em 14 abas, 194 movimentos: %.1f ms sem pausa ao ler o inventário da conta, %.1f ms com pausa (simulação com custo de leitura controlado).",before,after)
    assert(before>8 and after<=8,t.orgPrepBench)
end)
local function measureRun(s,maxMoves)
    local clock=os.clock
    local parts={read=0,plan=0,move=0,ui=0,events=0}
    local maxes={}
    local function wrapField(tbl,key,part)
        local fn=tbl[key]
        if type(fn)~="function" then return end
        tbl[key]=function(...)
            local t0=clock(); local r={fn(...)}; local d=clock()-t0
            parts[part]=parts[part]+d
            if d>(maxes[key] or 0) then maxes[key]=d end
            return unpack(r)
        end
    end
    wrapField(s.n.BankOrganizerAPI,"Scope","read")
    wrapField(s.n.BankOrganizer,"NextStep","plan")
    wrapField(s.r.env.C_Container,"PickupContainerItem","move"); wrapField(s.r.env.C_Container,"SplitContainerItem","move")
    wrapField(s.items,"Layout","ui")
    -- 0.33.0: a janela do organizador (Tela 9) com a seção Execução aberta.
    wrapField(s.win,"Layout","ui")
    wrapField(s.win,"Progress","ui")
    local frames={max=0,total=0,n=0}
    local function frame(fn,...)
        local t0=clock(); fn(...); local d=clock()-t0
        frames.n=frames.n+1; frames.total=frames.total+d; if d>frames.max then frames.max=d end
    end
    local after=s.r.after
    s.r.after=function(delay,callback) after(delay,function() frame(callback) end) end
    s.r.env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    local onEvent=s.orgFrame.scripts.OnEvent
    s.orgFrame.scripts.OnEvent=function(...) local t0=clock(); frame(onEvent,...); parts.events=parts.events+(clock()-t0) end
    local invEvent=s.invEvents.scripts.OnEvent
    s.invEvents.scripts.OnEvent=function(...) local t0=clock(); frame(invEvent,...); parts.events=parts.events+(clock()-t0) end
    assert(s.win.Open("exec",{kind="bank"}))
    -- Preparo do plano com o relógio real (como no jogo): mede o total e o quadro mais caro do preparo.
    local simClock=s.r.env.debugprofilestop
    s.r.env.debugprofilestop=function() return clock()*1000 end
    frames.max,frames.total,frames.n=0,0,0
    local t0=clock()
    local first0=clock()
    local plan,why=s.org.MakePlan("bank","organize")
    local firstSlice=(clock()-first0)*1000
    local planFrames=1
    for _=1,20000 do if plan then break end; s.r.advance(.01); planFrames=planFrames+1; plan=s.org.Plan() end
    assert(plan,"plano não ficou pronto: "..tostring(why))
    local planMs=(clock()-t0)*1000
    planFrames=plan.slices or planFrames
    planFrameMax=plan.maxSliceMs or planFrameMax
    local sliceList=plan.sliceList
    local planFrameMax=math.max(firstSlice,frames.max*1000)
    s.r.env.debugprofilestop=simClock
    for k in pairs(parts) do parts[k]=0 end
    frames.max,frames.total,frames.n=0,0,0
    local run=assert(s.org.Run({mode="auto"}))
    local simStart=s.r.now
    for _=1,20000 do
        if run.finished or run.done>=maxMoves then break end
        s.r.advance(.05)
        if s.m.inFlight>0 then s.m.respond() end
    end
    local moves=run.done
    if not run.finished then s.org.Cancel() end
    local per=function(v) return moves>0 and v*1000/moves or 0 end
    return {sliceList=sliceList,maxes=maxes,planFrames=planFrames,planFrameMax=planFrameMax,moves=moves,planned=plan.moves,planMs=planMs,read=per(parts.read),plan=per(parts.plan),move=per(parts.move),ui=per(parts.ui),
        events=per(parts.events),frameMax=frames.max*1000,frameAvg=frames.n>0 and frames.total*1000/frames.n or 0,
        stepSeconds=moves>0 and (s.r.now-simStart)/moves or 0,stopped=run.stopped,finished=run.finished}
end
t.measureRun=measureRun
test("organizar: medida de desempenho com o banco cheio (banco do personagem e Bando de Guerra)",function()
    local s=fullBankScene()
    local r=measureRun(s,40)
    assert(r.moves>0,"nenhum movimento")
    t.orgBench=string.format("Organizar com o banco cheio (14 abas, %d movimentos no plano, %d medidos): plano inicial %.0f ms em %d quadros (a fatia mais cara %.1f ms); por passo: leitura %.2f ms, "..
        "plano/passo %.2f ms, movimento %.2f ms, janela %.2f ms, eventos %.2f ms; quadro mais caro %.2f ms (médio %.2f ms); %.2f s simulados por passo (LuaJIT, cliente simulado).",
        r.planned,r.moves,r.planMs,r.planFrames,r.planFrameMax,r.read,r.plan,r.move,r.ui,r.events,r.frameMax,r.frameAvg,r.stepSeconds)
    t.orgBenchMax=r.maxes; t.orgBenchMax.slices=table.concat(r.sliceList or {},",")
end)

-- 0.30.0: ritmo, leitura por passo e plano velho -----------------------------------------------------------------------------
-- "no_source" real (banco do personagem 15 movimentos, Bando de Guerra 10): a execução andava à frente do servidor e parava
-- quando o plano envelhecia. Servidor lento (responde só depois de 0,8 s) e itens que mudam de lugar no meio: termina.
test("organizar no jogo: servidor lento e itens mudando de lugar no meio não param a organização",function()
    local s=orgScene()
    s.setBag(6,12,{[1]={100,50},[3]={102,30},[5]={100,170},[7]={101,2},[9]={104,6},[11]={102,4}})
    s.setBag(7,6,{[1]={200,20},[2]={201,5}})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc"); setRule(s,"bank:Player-1-AAA:7","alf","asc")
    local plan=assert(s.org.MakePlan("bank","organize"))
    local run=assert(s.org.Run({mode="auto"}))
    local pending=0
    local moved=false
    for i=1,4000 do
        if run.finished then break end
        s.r.advance(.1)
        if s.m.inFlight>0 then pending=pending+1; if pending>=8 then pending=0; s.m.respond() end end
        -- No meio: o jogador tira a Raiz de onde o plano a espera e a põe noutro espaço vazio (o plano envelhece).
        if not moved and run.done>=2 then
            local b=s.m.bags[6]
            for slot=1,b.n do local e=b[slot]; if e and e.id==104 and not e.locked then
                for free=1,b.n do if not b[free] then b[free]=e; b[slot]=nil; moved=true; break end end
                break end end
        end
    end
    assert(moved,"o item não foi mexido no meio")
    equal(run.finished,true); equal(run.stopped,nil)
    assert(run.replans>=1,"o plano não foi refeito")
    equal(#run.wrong,0)
    equal(liveNames(s,6),"Folha de Paz×34, Raiz de Terramar×6, Micoflor×200, Micoflor×20, Lótus Dourado×2, -, -, -, -, -, -, -")
end)

-- Nenhum passo lê o banco inteiro: só os espaços do passo (e, numa divergência, só as abas do passo).
test("organizar no jogo: nenhum passo faz leitura completa do banco",function()
    local s=t.fullBankScene()
    assert(s.win.Open("exec",{kind="bank"}))
    local plan=s.org.MakePlan("bank","organize")
    for _=1,2000 do if plan then break end; s.r.advance(.05); plan=s.org.Plan() end
    assert(plan)
    local scopes,reads=0,0
    local scope=s.n.BankOrganizerAPI.Scope
    s.n.BankOrganizerAPI.Scope=function(...) scopes=scopes+1; return scope(...) end
    local info=s.r.env.C_Container.GetContainerItemInfo
    s.r.env.C_Container.GetContainerItemInfo=function(...) reads=reads+1; return info(...) end
    local run=assert(s.org.Run({mode="auto"}))
    for _=1,3000 do
        if run.done>=30 then break end
        s.r.advance(.05); if s.m.inFlight>0 then s.m.respond() end
    end
    local done=run.done
    local stepReads=reads
    equal(scopes,0)
    s.org.Cancel()
    equal(scopes,1) -- só a conferência no fim (Cancel)
    reads=stepReads
    assert(done>=30,"poucos passos: "..done)
    -- Por passo: conferir os dois espaços antes, depois na confirmação (algumas vezes) — nunca as 14 abas (1.372 espaços).
    assert(reads/done<=16,string.format("%.1f leituras por passo",reads/done))
end)

test("organizar no jogo: respiro entre itens, que cresce com o servidor lento e volta depois",function()
    local s=orgScene()
    local items={}
    for slot=1,16 do items[slot]={slot%2==0 and 100 or 102,slot} end
    s.setBag(6,20,items)
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    assert(s.settings.Set("orgPace",.5))
    assert(s.org.MakePlan("bank","organize"))
    local run=assert(s.org.Run({mode="auto"}))
    equal(run.interval,.5)
    -- Movimentos: horário de cada pegar.
    local times={}
    local pickup=s.r.env.C_Container.PickupContainerItem
    s.r.env.C_Container.PickupContainerItem=function(...) if not s.m.cursor then times[#times+1]=s.r.now end; return pickup(...) end
    local split=s.r.env.C_Container.SplitContainerItem
    s.r.env.C_Container.SplitContainerItem=function(...) times[#times+1]=s.r.now; return split(...) end
    -- Servidor lento nos 3 primeiros (2 s): o respiro cresce; depois rápido: volta ao escolhido.
    local slowFor=3
    local waited=0
    local maxInterval=0
    for _=1,4000 do
        if run.finished then break end
        s.r.advance(.1)
        maxInterval=math.max(maxInterval,run.interval)
        if s.m.inFlight>0 then
            waited=waited+1
            if run.done>=slowFor or waited>=20 then waited=0; s.m.respond() end
        end
    end
    equal(run.finished,true); equal(run.stopped,nil)
    assert(maxInterval>.5,"o respiro não cresceu com o servidor lento")
    -- Depois de passos tranquilos o respiro volta a diminuir (sem ficar abaixo do escolhido).
    assert(run.interval<maxInterval and run.interval>=.5,string.format("respiro %.2f (pico %.2f)",run.interval,maxInterval))
    -- Entre um movimento e o seguinte: a confirmação e pelo menos o respiro escolhido.
    for i=2,#times do assert(times[i]-times[i-1]>=.5-1e-6,string.format("movimentos a %.2f s",times[i]-times[i-1])) end
    -- Faixa segura nas opções.
    assert(not s.settings.Set("orgPace",.1)); assert(not s.settings.Set("orgPace",3)); equal(s.settings.Read("orgPace"),.5)
end)

test("organizar: plano grande preparado em vários quadros, com Preparando o plano na janela",function()
    local s=t.fullBankScene()
    assert(s.win.Open("exec",{kind="bank"}))
    local API=s.n.BankOrganizerAPI
    local budget=API.PLAN_BUDGET_MS
    API.PLAN_BUDGET_MS=1
    local simulatedCost=0
    s.r.env.debugprofilestop=function()
        simulatedCost=simulatedCost+.02
        return s.r.now*1000+simulatedCost
    end
    -- 0.33.0: com a pausa por espaço há dezenas de milhares de fatias; cada uma espera 1 ms simulado (senão as de atraso 0 se
    -- encadeiam dentro de um só avanço do relógio).
    s.r.env.C_Timer={After=function(delay,callback) s.r.after(math.max(delay,.001),callback) end}
    local plan,why=s.org.MakePlan("bank","organize")
    equal(plan,nil); equal(why,"preparing"); equal(s.org.Preparing(),true)
    local text={}; for _,l in ipairs(s.win.Surface().lines or {}) do text[#text+1]=l.text end
    assert(table.concat(text,"\n"):find("Preparando o plano",1,true),table.concat(text,"\n"))
    local r,err=s.org.Run(); equal(r,nil); equal(err,"no_plan")
    local frames=0
    for _=1,100000 do if s.org.Plan() then break end; s.r.advance(.01); frames=frames+1 end
    API.PLAN_BUDGET_MS=budget
    plan=assert(s.org.Plan())
    assert(plan.slices>50,"poucas fatias: "..tostring(plan.slices))
    equal(s.org.Preparing(),false)
end)

test("organizar: a janela recebe o progresso no máximo 4 vezes por segundo e o redesenho completo no máximo 2",function()
    local s=t.fullBankScene()
    assert(s.win.Open("exec",{kind="bank"}))
    local plan=s.org.MakePlan("bank","organize")
    for _=1,2000 do if plan then break end; s.r.advance(.05); plan=s.org.Plan() end
    assert(s.settings.Set("orgPace",.2))
    local full,progress=0,0
    local layout=s.win.Layout
    s.win.Layout=function(...) full=full+1; return layout(...) end
    local prog=s.win.Progress
    s.win.Progress=function(...) progress=progress+1; return prog(...) end
    local run=assert(s.org.Run({mode="auto"}))
    local start=s.r.now
    for _=1,600 do s.r.advance(.05); if s.m.inFlight>0 then s.m.respond() end end
    local seconds=s.r.now-start
    s.org.Cancel()
    assert(run.done>=20,"poucos passos: "..run.done)
    assert(progress<=seconds*4+2,string.format("%d progressos em %.1f s",progress,seconds))
    assert(full<=seconds*2+3,string.format("%d redesenhos completos em %.1f s",full,seconds))
end)

-- 0.31.0: categorias exclusivas, lista ordenada por aba e bancos compartilhados primeiro (Roadmap 3.25; os casos do usuário) --
test("organizar: a categoria base é exclusiva, por regra fixa e não pela ordem das abas; a tabela de coleta separa minério de barra",function()
    local Org=O()
    local cat=catalog()
    -- Metal e Pedra: o minério e a pedra (tabela de coleta) são Mineração; as barras, Ferraria; nada é das duas.
    equal(Org.CategoryOf(cat,ITEMS["2770"]),"min"); equal(Org.CategoryOf(cat,ITEMS["2835"]),"min")
    equal(Org.CategoryOf(cat,ITEMS["3575"]),"fer"); equal(Org.CategoryOf(cat,ITEMS["250000"]),"fer")
    -- Erva é Herborismo (e não Alquimia nem Escrivania, que o jogo também liga às ervas); tecido, Tecidos; poção, Alquimia.
    equal(Org.CategoryOf(cat,ITEMS["100"]),"her"); equal(Org.CategoryOf(cat,ITEMS["200"]),"alf"); equal(Org.CategoryOf(cat,ITEMS["300"]),"alq")
    -- Sem categoria e sem dados.
    equal(Org.CategoryOf(cat,ITEMS["400"]),nil); local base,why=Org.CategoryOf(cat,ITEMS["900"]); equal(base,nil); equal(why,"pending")
    -- Cada item numa só categoria: nenhum item de exemplo é membro de duas prontas.
    for key,item in pairs(ITEMS) do
        local b=Org.CategoryOf(cat,item)
        local n=0; for _ in pairs(Org.Members(cat,b,item)) do n=n+1 end
        assert(n<=1,"membro de mais de uma categoria: "..key)
    end
    -- A tabela de coleta aprende do saque (só Metal e Pedra, Erva e Couro; só o itemID) e muda a categoria.
    local learned=Org.CleanGather({})
    local kind,new=Org.LearnGather(learned,250000,7,7); equal(kind,"min"); equal(new,true)
    kind,new=Org.LearnGather(learned,250000,7,7); equal(new,false)
    kind,new=Org.LearnGather(learned,2770,7,7); equal(kind,"min"); equal(new,false)
    equal(Org.LearnGather(learned,999,0,1),nil); equal(Org.LearnGather(learned,999,7,5),nil)
    local text=Org.EncodeGather(learned)
    equal(Org.ValidGather(text),true); equal(Org.ValidGather("x-y"),false); assert(not text:find("[^%w_]"))
    equal(Org.DecodeGather(text).min[1],250000)
    equal(Org.CategoryOf(Org.Catalog(nil,{chars={}},Org.DecodeGather(text)),ITEMS["250000"]),"min")
end)

test("organizar: Mineração organizada e depois Ferraria não tiram uma da outra, em qualquer ordem de abas",function()
    local Org=O()
    local function scopeOf(first,second)
        local items={min={[1]={item="3575",count=20},[2]={item="2770",count=40},[3]={item="2835",count=20},[4]={item="12359",count=10}},
            fer={[1]={item="2770",count=10},[2]={item="3575",count=5}}}
        return {kind="warband",info=info,catalog=catalog(),containers={
            tab(1,6,first,"asc",items[first]),tab(2,6,second,"asc",items[second])}}
    end
    for _,order in ipairs({{"min","fer"},{"fer","min"}}) do
        local scope=scopeOf(order[1],order[2])
        local plan=Org.Plan(scope)
        local state=run(scope,plan)
        local ciMin=order[1]=="min" and 1 or 2
        equal(names(state,ciMin,6),"Minério de Cobre×50, Pedra Bruta×20, -, -, -, -")
        equal(names(state,3-ciMin,6),"Barra de Ferro×25, Barra de Tório×10, -, -, -, -")
        equal(#Org.Verify(plan,state),0)
        -- Organizar de novo (a Ferraria depois da Mineração): nada a fazer; nenhuma aba tira da outra.
        scope.containers[1].items=state[1]; scope.containers[2].items=state[2]
        equal(Org.Plan(scope).moves,0)
    end
end)

test("organizar: Diversos por último recebe só sobras e nunca tira de abas organizadas",function()
    local Org=O()
    local scope={kind="warband",info=info,catalog=catalog(),containers={
        tab(1,4,"her","asc",{[1]={item="102",count=9},[2]={item="100",count=5}}),
        tab(2,4,"alf","asc",{[1]={item="200",count=20}}),
        tab(3,4,"misc","asc",{[1]={item="400",count=1},[2]={item="300",count=3},[3]={item="101",count=2}}),
    }}
    local plan=Org.Plan(scope)
    -- O Lótus sai da Diversos para Herborismo (há aba que aceita e espaço); a pedra e a poção (nenhuma aba aceita) ficam.
    for _,step in ipairs(plan.steps) do
        assert(not ((step.from.ci==1 or step.from.ci==2) and step.to.ci==3),"Diversos tirou de uma aba organizada")
    end
    equal(plan.counts.kept,3); equal(plan.counts.leftovers,2)
    local state=run(scope,plan)
    equal(names(state,1,4),"Folha de Paz×9, Micoflor×5, Lótus Dourado×2, -")
    equal(names(state,2,4),"Tecido de Linho×20, -, -, -")
    -- Na Diversos, a ordem do catálogo (Alquimia antes de "sem categoria").
    equal(names(state,3,4),"Poção de Cura×3, Pedra Estranha×1, -, -")
    -- A aba que aceita está cheia: o que está na Diversos fica nela (sobra), sem trocar com ninguém.
    scope.containers[1].slots=2
    plan=Org.Plan(scope)
    state=run(scope,plan)
    equal(names(state,1,2),"Folha de Paz×9, Micoflor×5")
    equal(plan.counts.leftovers,3)
end)

test("organizar: o jogador põe e tira itens das categorias e cria as próprias (Forjador = Mineração + Tecido de Linho)",function()
    local Org=O()
    -- "mais": o item sai da categoria base dele; "menos": fica sem categoria (vai para Diversos).
    local model={edits={fer={plus={2770},minus={}},min={plus={},minus={2835}}},custom={}}
    local cat=catalog(model)
    equal(Org.CategoryOf(cat,ITEMS["2770"]),"fer"); equal(Org.CategoryOf(cat,ITEMS["2835"]),nil); equal(Org.CategoryOf(cat,ITEMS["3575"]),"fer")
    local scope={kind="warband",info=info,catalog=cat,containers={
        tab(1,4,"min","asc",{[1]={item="2770",count=10},[2]={item="2835",count=20}}),
        tab(2,4,"fer","asc",{}),
        tab(3,4,"misc","asc",{}),
    }}
    local state=run(scope,Org.Plan(scope))
    equal(names(state,2,4),"Minério de Cobre×10, -, -, -"); equal(names(state,3,4),"Pedra Bruta×20, -, -, -")
    -- Personalizada: Forjador inclui Mineração e o Tecido de Linho posto nela (que sai de Tecidos); o Linho Grosso tirado dela fica em Tecidos.
    model={custom={{id="c1",name="Forjador",icon="INV_Hammer_09",include={"min"},plus={200},minus={2589}}}}
    cat=catalog(model)
    equal(Org.CategoryOf(cat,ITEMS["200"]),"c1"); equal(Org.CategoryOf(cat,ITEMS["2770"]),"min")
    assert(Org.Members(cat,"min",ITEMS["2770"]).c1,"Forjador sem a Mineração")
    equal(Org.Members(cat,"alf",ITEMS["2589"]).c1,nil)
    scope={kind="warband",info=info,catalog=cat,containers={
        tab(1,6,"c1","asc",{}),
        tab(2,6,"alf","asc",{[1]={item="200",count=20},[2]={item="2770",count=10},[3]={item="2589",count=4}}),
    }}
    state=run(scope,Org.Plan(scope))
    equal(names(state,1,6),"Minério de Cobre×10, Tecido de Linho×20, -, -, -, -")
    equal(names(state,2,6),"Tecido de Linho Grosso×4, -, -, -, -, -")
    -- Categoria com busca (os grupos próprios da 0.28.0 a 0.30.0): membros pela busca, sem mudar a base de ninguém.
    cat=catalog({custom={{id="g1",name="Raros",include={},plus={},minus={},query="q:raro"}}})
    assert(Org.Members(cat,"her",ITEMS["101"]).g1==nil and Org.Members(cat,"her",ITEMS["101"]).her)
    assert(Org.Members(cat,"equip",ITEMS["501"]).g1,"busca da categoria personalizada não combinou")
end)

test("organizar: bancos compartilhados primeiro; o banco do personagem fica com o vinculado, o que não coube e o \"fica comigo\"",function()
    local Org=O()
    local function wtab(ci,slots,accept,items) return tab(ci,slots,accept,"asc",items,{key="warband:"..(14+ci),id=14+ci,bank="warband"}) end
    local function scopeWith(model,warItems,guildCats)
        return {kind="bank",info=info,catalog=catalog(model),guildCats=guildCats,containers={
            tab(1,6,{"her","equip"},"asc",{[1]={item="100",count=50},[2]={item="500",count=1,bound=true},[3]={item="102",count=9}},{bank="bank"}),
            wtab(2,2,{"her","equip"},warItems or {}),
        },allowed=function(item,holder,from,to) return not (to and to.bank=="warband" and holder.bound) end}
    end
    -- A Micoflor e a Folha vão para o Bando de Guerra; o elmo vinculado fica (o jogo não deixa).
    local scope=scopeWith()
    local plan=Org.Plan(scope)
    local state=run(scope,plan)
    equal(names(state,2,2),"Folha de Paz×9, Micoflor×50")
    equal(names(state,1,6),"Elmo Rúnico×1, -, -, -, -, -")
    equal(#plan.stays,1); equal(plan.stays[1].reason,"vinculado ao personagem")
    -- "Fica comigo": a Folha de Paz fica no banco do personagem, com o motivo.
    plan=Org.Plan(scopeWith({keep={102}}))
    local reasons={}; for _,sy in ipairs(plan.stays) do reasons[#reasons+1]=sy.stack.item.name..": "..sy.reason end
    table.sort(reasons)
    equal(table.concat(reasons," ; "),"Elmo Rúnico: vinculado ao personagem ; Folha de Paz: fica comigo")
    -- Bando de Guerra cheio: o que não coube fica no banco do personagem, com o motivo (nunca vai para Diversos).
    plan=Org.Plan(scopeWith(nil,{[1]={item="101",count=2},[2]={item="104",count=3}}))
    reasons={}; for _,sy in ipairs(plan.stays) do reasons[#reasons+1]=sy.stack.item.name..": "..sy.reason end
    table.sort(reasons)
    equal(table.concat(reasons," ; "),"Elmo Rúnico: vinculado ao personagem ; Folha de Paz: não coube no Bando de Guerra ; Micoflor: não coube no Bando de Guerra")
    -- A guilda tem aba de Herborismo (padrão: guilda antes do Bando de Guerra): as ervas ficam onde estão, "espera a guilda (longo prazo)".
    plan=Org.Plan(scopeWith(nil,nil,{her=true}))
    equal(plan.counts.guild,2)
    -- Ficam na aba (só reordenam dentro dela): nenhum passo vai ao Bando de Guerra.
    for _,step in ipairs(plan.steps) do equal(step.from.ci,1); equal(step.to.ci,1) end
    reasons={}; for _,sy in ipairs(plan.toGuild) do reasons[#reasons+1]=sy.item.name end
    table.sort(reasons); equal(table.concat(reasons,","),"Folha de Paz,Micoflor")
    -- Ordem da categoria: Bando de Guerra antes da guilda.
    plan=Org.Plan(scopeWith({order={her="bando"}},nil,{her=true}))
    equal(plan.counts.guild,0); state=run(scopeWith({order={her="bando"}},nil,{her=true}),plan)
    equal(names(state,2,2),"Folha de Paz×9, Micoflor×50")
end)

test("organizar no jogo: regras e grupos gravados pela 0.30.0 continuam valendo, e o saque de coleta completa a tabela",function()
    local function esc(v) return (v:gsub("[^%w]",function(c) return string.format("_%02X",c:byte()) end)) end
    local tabs=esc("bank:Player-1-AAA:6\talf\tasc\nbank:Player-1-AAA:7\ther\tdesc")
    local groups=t.core().BankOrganizer.EncodeGroups({{id="g1",name="Ervas raras",query="prof:herborismo q:incomum"}})
    local s=orgScene({legacy={orgTabs=tabs,orgGroups=groups}})
    s.setBag(6,6,{[1]={200,20},[2]={100,50},[3]={102,30}})
    s.setBag(7,6,{[1]={100,10}})
    s.openBank()
    -- Perfil da 0.30.0: aba 6 com o grupo "alf", aba 7 com "her"; um grupo próprio por busca.
    equal(table.concat(s.org.Rules()[2].accept,","),"her"); equal(s.org.Rules()[2].dir,"desc")
    equal(s.org.Model().custom[1].name,"Ervas raras")
    local plan=assert(s.org.MakePlan("bank","organize"))
    equal(plan.failure,nil)
    assert(s.org.Run({mode="auto"}))
    local run=s.serve()
    equal(run.stopped,nil); equal(#run.wrong,0)
    equal(liveNames(s,6),"Tecido de Linho×20, -, -, -, -, -")
    equal(liveNames(s,7),"Micoflor×60, Folha de Paz×30, -, -, -, -")
    -- Mudar a lista grava no formato novo (o perfil antigo vira o novo, sem perder a direção).
    setRule(s,"bank:Player-1-AAA:7",{"her","alf"},"desc")
    equal(s.n.BankOrganizer.ValidTabs(s.root.organizer.characters["Player-1-AAA"]),true); equal(#s.org.Rules(),2)
    equal(s.settings.Read("orgTabs"),tabs)
    -- Tabela de coleta: saque de um veio logo depois da magia do jogador grava só o itemID.
    local env=s.r.env
    local loot={{link="|cffffffff|Hitem:250000|h[Minério Novo]|h|r",source="GameObject-0-1-2-3-4-5-6"},{link="|cffffffff|Hitem:3575|h[Barra]|h|r",source="GameObject-0-1-2-3-4-5-6"}}
    env.GetNumLootItems=function() return #loot end
    env.GetLootSlotType=function() return 1 end
    env.GetLootSlotLink=function(slot) return loot[slot].link end
    env.GetLootSourceInfo=function(slot) return loot[slot].source,1 end
    env.IsFishingLoot=function() return false end
    env.C_Item.GetItemInfoInstant=function(link) local id=tonumber(tostring(link):match("item:(%d+)")); return id,"Material","Metal e Pedra","",1,7,id==250000 and 7 or 7 end
    -- 0.33.0: só magia de coleta, pelo nome (C_Spell.GetSpellName) e pelas profissões do personagem (GetProfessionInfo).
    local SPELLS={[2575]="Mineração",[8613]="Esfolamento",[3365]="Abrir",[123]="Bola de Fogo",[400]="Mineração de Khaz Algar"}
    env.C_Spell=env.C_Spell or {}; env.C_Spell.GetSpellName=function(id) return SPELLS[id] end
    env.GetProfessions=function() return 1,2 end
    env.GetProfessionInfo=function(i) if i==1 then return "Mineração","i",100,100,1,0,186 end; return "Alquimia","i",1,100,1,0,171 end
    -- Sem a magia antes: nada (saquear um corpo ou um baú não é coleta).
    s.orgEvent("LOOT_OPENED",false,false); equal(s.settings.Read("orgGather"),"")
    -- Baú: "Abrir" é magia do jogador sobre um objeto do mundo, mas não é coleta (a barra do baú não entra como Mineração).
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-0",3365)
    s.orgEvent("LOOT_OPENED",false,false); equal(s.settings.Read("orgGather"),"")
    -- Outra magia qualquer, também não.
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-0",123)
    s.orgEvent("LOOT_OPENED",false,false); equal(s.settings.Read("orgGather"),"")
    local O_=s.n.BankOrganizer
    equal(O_.IsGatherCast("Mineração de Khaz Algar",{}),true); equal(O_.IsGatherCast("Coleta de Ervas",{}),true)
    equal(O_.IsGatherCast("Abrir",{"Mineração"}),false); equal(O_.IsGatherCast("Abrindo",{}),false); equal(O_.IsGatherCast(nil,{}),false)
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-1",2575)
    s.orgEvent("LOOT_OPENED",false,true); equal(s.settings.Read("orgGather"),"")
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-1",2575)
    s.n.SentinelAPI=s.n.SentinelAPI or {}
    local proof; s.n.SentinelAPI.GatherLearned=function(id,name,n) proof={id=id,name=name,n=n} end
    s.orgEvent("LOOT_OPENED",false,false)
    local learned=s.n.BankOrganizer.DecodeGather(s.settings.Read("orgGather"))
    equal(table.concat(learned.min,","),"250000,3575")
    equal(proof.id,2575); equal(proof.name,"Mineração"); equal(proof.n,2)
    -- Da criatura (esfolamento) só entra couro.
    loot={{link="|cffffffff|Hitem:260000|h[Pele]|h|r",source="Creature-0-1-2-3-4-5-6"},{link="|cffffffff|Hitem:260001|h[Barra]|h|r",source="Creature-0-1-2-3-4-5-6"}}
    env.C_Item.GetItemInfoInstant=function(link) local id=tonumber(tostring(link):match("item:(%d+)")); return id,"Material","x","",1,7,id==260000 and 6 or 7 end
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-2",8613)
    s.orgEvent("LOOT_OPENED",false,false)
    learned=s.n.BankOrganizer.DecodeGather(s.settings.Read("orgGather"))
    equal(table.concat(learned.esf,","),"260000"); equal(#learned.min,2)
    -- Sem GetLootSourceInfo no cliente: nada é aprendido e o autoteste anota.
    env.GetLootSourceInfo=nil
    s.orgEvent("UNIT_SPELLCAST_SUCCEEDED","player","Cast-3",2575)
    local n,why=s.org.LearnFromLoot(false); equal(n,0); equal(why,"no_api")
end)

test("autoteste: a amostra do Bando de Guerra dá as contas que a cena organize_counts confere",function()
    local s=orgScene()
    local Fixtures=assert(s.n.SelfTestFixtures,"fixtures do autoteste ausentes")
    s.org.UseSampleForTest(Fixtures.OrganizeSample())
    local plan=assert(s.org.MakePlan("warband","organize"))
    equal(plan.counts.kept,11); equal(plan.counts.leftovers,1); equal(plan.counts.guild,1)
    -- O minério na aba de Esfolamento espera a guilda; a pedra sem categoria sai para a Diversos; o plano termina conferido.
    local guild={}; for _,sy in ipairs(plan.stays) do if sy.reason=="espera a guilda (longo prazo)" then guild[#guild+1]=sy.stack.item.name end end
    equal(table.concat(guild,","),"Minério de Cobre")
    local state=s.n.BankOrganizer.CopyState(plan.scope)
    for _,step in ipairs(plan.steps) do s.n.BankOrganizer.Apply(state,step,plan.scope) end
    equal(#s.n.BankOrganizer.Verify(plan,state),0)
    s.org.UseSampleForTest(nil)
end)

-- 0.32.0: a janela do banco da guilda ficava vazia com o NerdWow ativo. O organizador lê as abas trocando a aba atual; no fim,
-- no cancelamento e na falha, a aba que o jogador via volta, com a consulta dela, e as consultas respeitam o intervalo seguro.
test("organizar no jogo: o organizador da guilda devolve a aba que o jogador via (fim, cancelar e falha)",function()
    local function lastQuery(s) return s.queries[#s.queries] end
    -- Fim: o jogador via a aba 2.
    local s=guildScene()
    s.m.gcur=2
    guildPlan(s)
    equal(s.m.gcur,2); equal(lastQuery(s),2)
    local times={}
    local query=s.r.env.QueryGuildBankTab
    s.r.env.QueryGuildBankTab=function(tab) times[#times+1]={tab=tab,at=s.r.now}; query(tab) end
    local run=assert(s.org.Run({mode="auto"}))
    run=s.serve(800)
    equal(run.stopped,nil); equal(run.g.origin,2)
    for _=1,30 do s.r.advance(.1); if s.m.inFlight>0 then s.m.respond() end end
    equal(run.restored,2); equal(s.m.gcur,2); equal(lastQuery(s),2)
    -- A cópia do cliente da aba devolvida (o que a janela desenha) bate com o servidor, em todas as abas consultadas.
    for tab=1,2 do
        local shown,real=0,0
        for slot=1,98 do
            if s.r.env.GetGuildBankItemInfo(tab,slot) then shown=shown+1 end
            if s.m.bags["g"..tab][slot] then real=real+1 end
        end
        equal(shown,real)
    end
    -- Consultas de releitura e de troca de origem: nunca menos de 1 s entre elas (a de levar o item no cursor é a da Blizzard).
    local carry=0
    for i=2,#times do if times[i].at-times[i-1].at<1-.001 then carry=carry+1 end end
    assert(carry<=run.done,"consultas do NerdWow sem o intervalo seguro")
    -- Cancelar com o item no cursor.
    s=guildScene(); s.m.gcur=3
    guildPlan(s)
    run=assert(s.org.Run({mode="auto"}))
    for _=1,300 do
        s.r.advance(.1)
        if s.m.cursor then break end
        if s.m.inFlight>0 then s.m.respond() end
    end
    assert(s.m.cursor,"nenhum item no cursor"); assert(s.org.Cancel())
    s.r.advance(1.5); for _=1,10 do if s.m.inFlight>0 then s.m.respond() end; s.r.advance(.1) end
    equal(s.m.cursor,nil); equal(s.m.gcur,3); equal(lastQuery(s),3)
    -- Falha: o servidor para de responder; a organização para e a aba do jogador volta mesmo assim.
    s=guildScene(); s.m.gcur=2
    guildPlan(s)
    run=assert(s.org.Run({mode="auto"}))
    run=s.serve(800,false)
    assert(run.finished and run.stopped~=nil,"não parou")
    s.r.advance(1.5)
    equal(s.m.gcur,2); equal(lastQuery(s),2)
    -- Leitura da guilda sem resposta: nenhum plano em cima de abas vazias, e nada foi movido.
    s=guildScene()
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.inventoryEvent("GUILDBANKFRAME_OPENED")
    s.r.env.QueryGuildBankTab=function(tab) s.queries[#s.queries+1]=tab end
    local plan,why=s.org.MakePlan("guild","organize")
    equal(plan,nil); equal(why,"preparing")
    s.r.advance(2)
    equal(#s.queries,0)
    for _=1,400 do s.r.advance(.1); if not s.org.Preparing() then break end end
    equal(s.org.Plan(),nil); equal(#s.m.calls,0)
    local assisting,canPartial=s.org.GuildAssist()
    equal(assisting,true); equal(canPartial,false)
    equal(table.concat(s.org.GuildMissing(),","),"1,2,3")
    s.org.PlanReadGuildTabs()
    equal(s.org.Plan(),nil); equal(s.org.GuildAssist(),true)
    equal(table.concat(s.queries,","),"1")
    equal(s.m.gcur,1)
end)

-- 0.33.0: congelamento real na guilda (sentinela org_guild da 0.32.0: "quadro mais caro 1612.4 ms"). Guilda cheia no cliente
-- simulado: 7 abas de 98 espaços, 85% ocupados com 240 materiais, uma categoria por aba e Diversos. Cada quadro (callback de
-- C_Timer e evento entregue) é medido por fora com os.clock (relógio real, LuaJIT); a etapa mais cara vem do sentinela
-- (run.maxFrameStage). O cliente simulado media o quadro com o relógio simulado: por isso via 1,0 ms.
local function guildFullScene()
    local s=orgScene()
    local seed=777
    local function rnd(n) seed=(seed*1103515245+12345)%2147483648; return seed%n+1 end
    -- Materiais por subclasse (tecido, couro, metal, carne e peixe, erva, encantamento): 40 de cada.
    local subs={5,6,7,8,9,12}
    for k,sub in ipairs(subs) do for i=1,40 do LIVE[30000+(k-1)*40+i]={"Material da guilda "..sub.."-"..i,rnd(3),7,sub,rnd(12)-1,rnd(80),200} end end
    -- Cada aba 85% ocupada: 80% da própria categoria e 20% de outras (a bagunça de uso normal); a 7 (Diversos) com de tudo.
    for tab=1,7 do
        local items={}
        for slot=1,98 do
            if rnd(100)<=85 then
                local k=(tab<=6 and rnd(100)<=80) and tab or rnd(6)
                items[slot]={30000+(k-1)*40+rnd(40),rnd(200)}
            end
        end
        s.guildTab(tab,items,{deposit=true,withdraw=-1})
    end
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    for _=1,4 do s.m.respond(); s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED"); s.r.advance(.5) end
    local rules={"alf","esf","fer","comida","her","enc","misc"}
    for tab,g in ipairs(rules) do setRule(s,"guild:Casa Nerd-Azralon:"..tab,g,"asc") end
    assert(s.org.SetGuildMode(nil,"tudo"))
    return s
end
local function measureGuild(s,maxMoves)
    local clock=os.clock
    local frames={max=0,n=0,list={}}
    local function frame(fn,...)
        local t0=clock(); fn(...); local d=(clock()-t0)*1000
        frames.n=frames.n+1; frames.list[#frames.list+1]=d; if d>frames.max then frames.max=d end
        if d>8 then frames.over[#frames.over+1]=frames.n end
    end
    frames.over={}
    local after=s.r.after
    s.r.after=function(delay,callback) after(delay,function() frame(callback) end) end
    s.r.env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    local onEvent=s.orgFrame.scripts.OnEvent
    s.orgFrame.scripts.OnEvent=function(...) frame(onEvent,...) end
    -- Relógio do NerdWow híbrido: o tempo simulado (intervalos e prazos andam com s.r.advance) mais o real (o custo de cada
    -- quadro). O plano (com a leitura guiada) antes; a medida é da execução.
    local simClock=s.r.env.debugprofilestop
    s.r.env.debugprofilestop=function() return s.r.now*1000+clock()*1000 end
    local plan=guildPlan(s)
    frames.max,frames.n,frames.list,frames.over=0,0,{},{}
    local run=assert(s.org.Run({mode="auto"}))
    for _=1,20000 do
        if run.finished or run.done>=maxMoves then break end
        s.r.advance(.05)
        if s.m.inFlight>0 then s.m.respond() end
    end
    if not run.finished then s.org.Cancel() end
    -- Conferência final e aba devolvida.
    for _=1,200 do s.r.advance(.05); if s.m.inFlight>0 then s.m.respond() end; if run.restored then break end end
    for _=1,40 do s.r.advance(.05) end
    s.r.env.debugprofilestop=simClock
    table.sort(frames.list,function(a,b) return a>b end)
    return {run=run,planned=plan.moves,max=frames.max,n=frames.n,top=frames.list,stage=run.maxFrameStage,runMax=run.maxFrame,over=frames.over}
end
t.measureGuild=measureGuild
test("organizar: orçamento de quadro na guilda cheia (nenhum quadro do NerdWow acima de 8 ms na execução)",function()
    -- Até cinco rodadas: um trecho caro do código aparece em todas (a cena é determinística); o relógio real do Windows conta
    -- também as pausas do sistema, que caem em quadros diferentes a cada rodada. Aprova com uma rodada inteira até 8 ms.
    local best,worst
    for _=1,5 do
        -- A suíte inteira deixa o processo com muita memória: o coletor de lixo entra no meio das fatias. Limpa antes.
        collectgarbage("collect")
        local r=measureGuild(guildFullScene(),25)
        assert(r.run.done>0,"nenhum movimento: "..tostring(r.run.stopped))
        if not best or r.max<best.max then best=r end
        if not worst or r.max>worst.max then worst=r end
        if r.max<=8 then break end
    end
    t.orgGuildBench=string.format("Organizar a guilda cheia (7 abas, %d movimentos no plano, %d feitos): quadro mais caro %.1f ms na melhor rodada e %.1f ms na pior (etapa: %s; acima de 8 ms nos quadros %s) em %d quadros (LuaJIT, cliente simulado, relógio real).",
        best.planned,best.run.done,best.max,worst.max,tostring(worst.stage),#worst.over>0 and table.concat(worst.over,",") or "nenhum",best.n)
    assert(best.max<=8,t.orgGuildBench)
end)

-- 0.33.0: nome e ícone da aba no jogo, recomendado ou personalizado (Tela 9) --------------------------------------------------
test("organizar: nome recomendado das categorias, personalizado com limite, original guardado e o motivo quando não dá",function()
    local Org=O()
    local cat=catalog()
    local function rec(accept,misc) return Org.RecommendedLook({accept=accept,misc=misc},cat,{name="Aba 1",icon=1}) end
    equal(rec({"min"}).name,"Mineração"); equal(rec({"min"}).icon,"Trade_Mining")
    equal(rec({"her","alf"}).name,"Ervas e Tecidos"); equal(rec({"min","fer"}).name,"Minérios +1")
    equal(rec({"min","fer","alf"}).name,"Minérios +2")
    equal(rec({}).name,"Aba 1"); equal(rec(nil,true).name,"Diversos")
    for _,list in ipairs({{"min"},{"min","fer"},{"comida","alq","enc","joa"},{"equip","transmog"}}) do assert(Org.Letters(rec(list).name)<=16,rec(list).name) end
    -- Personalizado: até 16 letras (UTF-8, não bytes), sem aspas; o modo e o original vão ao perfil em texto seguro.
    local rules=Org.SetTabRule({},"warband:15",{accept={"min"},name="pers",pName='Forja "da Casa" de Ferro e Pedra',pIcon="INV_Hammer_09",origName="Aba 1",origIcon="133784"})
    local r=Org.TabRule(rules,"warband:15")
    equal(r.pName,"Forja da Casa de"); equal(Org.Letters(r.pName),16); equal(r.origIcon,"133784")
    local text=Org.EncodeTabs(rules)
    equal(Org.ValidTabs(text),true)
    r=Org.TabRule(Org.DecodeTabs(text),"warband:15")
    equal(r.name,"pers"); equal(r.pIcon,"INV_Hammer_09"); equal(r.origName,"Aba 1")
    equal(Org.WantedLook(r,cat,{name="Aba 1"}).name,"Forja da Casa de")
    -- No jogo: aplicar uma aba guarda o original; Voltar ao original devolve e deixa o do jogo.
    local s=orgScene()
    s.setBag(6,4,{}); s.setBag(15,4,{})
    local env=s.r.env
    local data={[0]={{ID=6,bankType=0,name="Aba 1",icon=111,depositFlags=37}},[2]={{ID=15,bankType=2,name="Aba 1",icon=222,depositFlags=8}}}
    local updates={}
    env.C_Bank.FetchPurchasedBankTabData=function(kind) return data[kind] end
    env.C_Bank.UpdateBankTabSettings=function(kind,id,name,icon,flags)
        updates[#updates+1]={kind,id,name,icon,flags}
        for _,d in ipairs(data[kind]) do if d.ID==id then d.name,d.icon=name,icon end end
    end
    env.GetFileIDFromPath=function(path) return path:find("Trade_Mining",1,true) and 136248 or 999 end
    s.openBank()
    setRule(s,"warband:15","min","asc")
    -- Desligado nas Configurações: o motivo vem e nada muda.
    local n,why=s.org.ApplyTabLook("bank","warband:15"); equal(n,nil); equal(why,"off")
    assert(s.settings.Set("orgTabLook",true))
    local look=s.org.TabLook("warband:15")
    equal(look.wanted.name,"Mineração"); equal(look.pending,true)
    n=s.org.ApplyTabLook("bank","warband:15")
    equal(n,1); equal(updates[1][3],"Mineração"); equal(updates[1][4],136248); equal(updates[1][5],8)
    look=s.org.TabLook("warband:15")
    equal(look.pending,false); equal(look.orig.name,"Aba 1"); equal(look.orig.icon,"222")
    -- Personalizado e Renomear N (só as pendentes do banco aberto).
    s.org.SetTabName("warband:15","pers","Minério Bom","INV_Pick_02")
    equal(#s.org.PendingTabLooks("bank"),1)
    n=s.org.ApplyTabLook("bank"); equal(n,1); equal(updates[2][3],"Minério Bom")
    -- O original continua o primeiro (não é sobrescrito na segunda troca).
    equal(s.org.TabLook("warband:15").orig.name,"Aba 1")
    assert(s.org.RestoreTabLook("warband:15"))
    equal(updates[3][3],"Aba 1"); equal(updates[3][4],222)
    equal(s.org.TabLook("warband:15").rule.name,"game"); equal(s.org.TabLook("warband:15").orig,nil); equal(s.org.TabLook("warband:15").pending,false)
    -- Banco fechado e em combate: motivo.
    s.combat=true; n,why=s.org.ApplyTabLook("bank"); equal(why,"combat"); s.combat=false
end)

-- 0.34.0: orçamento de quadro da janela durante a execução (sentinela org_bank da 0.33.0: 45,5 ms na etapa "janela") -------
-- Cena do usuário: banco cheio, janela aberta na Execução, guilda com abas para a maior parte das categorias (muitas pilhas
-- esperam a guilda) e poucos movimentos. Cada quadro (tique, evento, aviso à janela, clique) é medido com o relógio real.
local function measureWindow(maxMoves)
    local clock=os.clock
    local s=fullBankScene()
    for tab,g in ipairs({"fer","her","esf","comida","enc"}) do setRule(s,"guild:Casa Nerd-Azralon:"..tab,g,"asc") end
    if s.org.SetGuildMode then s.org.SetGuildMode("Casa Nerd-Azralon","tudo") end
    local frames={max=0,n=0,over={},window=0}
    local inFrame=false
    local function frame(fn,...)
        if inFrame then return fn(...) end
        inFrame=true
        local t0=clock(); local r={fn(...)}; local d=(clock()-t0)*1000
        inFrame=false
        frames.n=frames.n+1; if d>frames.max then frames.max=d end
        if d>8 then frames.over[#frames.over+1]=frames.n end
        return unpack(r)
    end
    local after=s.r.after
    s.r.after=function(delay,callback) after(delay,function() frame(callback) end) end
    s.r.env.C_Timer={After=function(delay,callback) s.r.after(delay,callback) end}
    local onEvent=s.orgFrame.scripts.OnEvent
    s.orgFrame.scripts.OnEvent=function(...) frame(onEvent,...) end
    local invEvent=s.invEvents.scripts.OnEvent
    s.invEvents.scripts.OnEvent=function(...) frame(invEvent,...) end
    -- Custo da janela em cada chamada (redesenho completo ou só o progresso).
    for _,name in ipairs({"Layout","Progress"}) do
        local fn=s.win[name]
        s.win[name]=function(...) local t0=clock(); local r={fn(...)}; local d=(clock()-t0)*1000; if d>frames.window then frames.window=d end; return unpack(r) end
    end
    assert(s.win.Open("exec",{kind="bank"}))
    local plan=s.org.MakePlan("bank","organize")
    for _=1,4000 do if plan then break end; s.r.advance(.05); plan=s.org.Plan() end
    assert(plan,"plano não ficou pronto")
    local simClock=s.r.env.debugprofilestop
    s.r.env.debugprofilestop=function() return s.r.now*1000+clock()*1000 end
    frames.max,frames.n,frames.over,frames.window=0,0,{},0
    local run=frame(function() return assert(s.org.Run({mode="auto"})) end)
    for _=1,20000 do
        if run.finished or run.done>=maxMoves then break end
        s.r.advance(.05)
        if s.m.inFlight>0 then s.m.respond() end
    end
    -- O clique em Cancelar (quando não terminou sozinho) também é um quadro; depois a conferência final em fatias.
    if not run.finished then frame(function() s.org.Cancel() end) end
    for _=1,400 do s.r.advance(.05); if not run.verifying then break end end
    for _=1,20 do s.r.advance(.05) end
    s.r.env.debugprofilestop=simClock
    return {run=run,max=frames.max,n=frames.n,over=frames.over,window=frames.window,planned=plan.moves,waits=plan.counts and plan.counts.guild or 0,stage=run.maxFrameStage,runMax=run.maxFrame}
end
t.measureWindow=measureWindow
test("organizar: orçamento de quadro da janela na execução (nenhum quadro acima de 8 ms, com a janela aberta)",function()
    local best,worst
    for _=1,5 do
        collectgarbage("collect")
        local r=measureWindow(12)
        assert(r.run.done>0,"nenhum movimento: "..tostring(r.run.stopped))
        if not best or r.max<best.max then best=r end
        if not worst or r.max>worst.max then worst=r end
        if r.max<=8 then break end
    end
    t.orgWindowBench=string.format("Janela do organizador na execução (banco cheio, %d movimentos no plano, %d esperam a guilda, %d feitos): quadro mais caro %.1f ms na melhor rodada e %.1f ms na pior (a janela sozinha: %.1f ms; etapa no sentinela: %s, %.1f ms) em %d quadros (LuaJIT, cliente simulado, relógio real).",
        best.planned,best.waits,best.run.done,best.max,worst.max,best.window,tostring(best.stage),best.runMax or 0,best.n)
    assert(best.max<=8,t.orgWindowBench)
end)

-- 0.34.0 (decisões do usuário de 15/12/2026: guilda = longo prazo, Bando de Guerra = passagem) ---------------------------
local function bankPlan(s,mode)
    local p=s.org.MakePlan("bank",mode or "organize")
    for _=1,400 do if p then return p end; s.r.advance(.05); p=s.org.Plan() end
    error("plano do banco não ficou pronto: "..tostring(s.org.PlanError()))
end
local function stepsTouching(plan,ci,slot)
    local n=0
    for _,st in ipairs(plan.steps) do if (st.from.ci==ci and st.from.slot==slot) or (st.to.ci==ci and st.to.slot==slot) then n=n+1 end end
    return n
end

test("organizar: modos do organizador da guilda no perfil (texto seguro, padrão Não mexer e migração das regras)",function()
    local Org=O()
    equal(Org.GuildMode({},"Casa-Reino"),"nao"); equal(Org.GuildMode(nil,nil),"nao")
    local text=Org.EncodeGuildModes({["Casa-Reino"]="tudo",["Outra-Reino"]="nao",["Terceira-Reino"]="depositar"})
    assert(Org.ValidGuildModes(text),text); equal(text:find("[^%w_]"),nil)
    local map,marked=Org.DecodeGuildModes(text)
    equal(marked,true); equal(map["Casa-Reino"],"tudo"); equal(map["Outra-Reino"],nil); equal(map["Terceira-Reino"],"depositar")
    -- Vazio = perfil de antes da 0.34.0 (ainda não migrado); a marca "v 1" fica mesmo sem nenhuma guilda ligada.
    local _,old=Org.DecodeGuildModes(""); equal(old,false)
    local _,empty=Org.DecodeGuildModes(Org.EncodeGuildModes({})); equal(empty,true)
    equal(Org.ValidGuildModes("lixo!"),false); equal(Org.ValidGuildModes(""),true)
    -- Migração: a guilda com regra de aba gravada fica em "Organizar tudo"; o Bando de Guerra não conta.
    local rules=Org.CleanTabs({{key="guild:Casa-Reino:1",accept={"her"}},{key="guild:Casa-Reino:2",misc=true},{key="warband:15",accept={"alf"}}})
    local mig=Org.MigrateGuildModes(rules,{})
    equal(mig["Casa-Reino"],"tudo"); local n=0; for _ in pairs(mig) do n=n+1 end; equal(n,1)
    -- O que o jogador já escolheu não muda na migração.
    equal(Org.MigrateGuildModes(rules,{["Casa-Reino"]="depositar"})["Casa-Reino"],"depositar")
    equal(Org.SetGuildMode(mig,"Casa-Reino","nao")["Casa-Reino"],nil)
    equal(Org.GuildModeName("depositar"),"Só depositar")
end)

test("organizar no jogo: guilda nova fica em Não mexer (o que iria para a guilda vai ao Bando de Guerra); perfil com regras migra para Organizar tudo",function()
    -- Perfil da 0.33.0 com regra na aba da guilda: migra para "Organizar tudo" na primeira leitura, sem perder nada.
    local tabs=t.core().BankOrganizer.EncodeTabs({{key="guild:Casa Nerd-Azralon:1",accept={"her"}}})
    local s=orgScene({legacy={orgTabs=tabs}})
    equal(s.root.organizer.guilds["Casa Nerd-Azralon"].mode,"tudo")
    equal(s.org.GuildMode(),"tudo")
    equal(#s.org.Rules(),1)
    -- Guilda nova (perfil sem regra de guilda): "Não mexer".
    s=orgScene()
    s.setBag(6,4,{[1]={100,5}})
    s.setBag(15,4,{})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc"); setRule(s,"warband:15","her","asc")
    equal(s.org.GuildMode(),"nao")
    -- Regra nova na guilda depois da migração: continua "Não mexer" até o jogador escolher.
    setRule(s,"guild:Casa Nerd-Azralon:1","her","asc")
    equal(s.org.GuildMode(),"nao")
    local plan=bankPlan(s)
    equal(plan.counts.guild,0)
    local toWarband=false
    for _,st in ipairs(plan.steps) do if plan.scope.containers[st.to.ci].bank=="warband" then toWarband=true end end
    equal(toWarband,true)
    -- Tarefas: sem destino na guilda com "Não mexer".
    for _,task in ipairs(plan.tasks or {}) do assert(not task.key:find("^guild:"),"tarefa para a guilda com Não mexer") end
    -- "Organizar tudo": a erva espera a guilda no mesmo espaço.
    assert(s.org.SetGuildMode(nil,"tudo"))
    plan=bankPlan(s)
    equal(plan.counts.guild,1)
    equal(stepsTouching(plan,1,1),0)
end)

test("organizar no jogo: Não mexer na guilda não lê as abas, não planeja e não renomeia",function()
    local s=guildScene()
    assert(s.org.SetGuildMode(nil,"nao"))
    local queries=#s.queries
    local plan,why=s.org.MakePlan("guild","organize")
    equal(plan,nil); equal(why,"guild_off")
    s.r.advance(2)
    equal(#s.queries,queries)
    equal(#s.org.PendingTabLooks("guild"),0)
    assert(s.settings.Set("orgTabLook",true))
    local ok,reason=s.org.CanApplyTabLook("guild"); equal(ok,false); equal(reason,"guild_off")
    -- A janela diz o que fazer, sem erro.
    assert(s.win.Open("exec"))
    local lines={}; for _,l in ipairs(s.win.Surface().lines or {}) do lines[#lines+1]=l.text end
    assert(table.concat(lines,"\n"):find("O organizador não mexe neste banco da guilda",1,true),table.concat(lines,"\n"))
    -- Mapa: o seletor da guilda troca o modo.
    s.win.SetSection("mapa")
    s.win.Click("mapa.gmode.depositar"); equal(s.org.GuildMode(),"depositar")
    s.win.Click("mapa.gmode.tudo"); equal(s.org.GuildMode(),"tudo")
end)

test("organizar: Só depositar mantém as posições da guilda e recebe apenas pilhas marcadas",function()
    local Org=O()
    local function scope(mode,slots)
        return {kind="guild",guildMode=mode,info=info,catalog=catalog(),containers={
            {id=1,tab=1,key="guild:G-R:1",label="Aba 1",slots=slots or 6,bank="guild",guild=true,rule={accept={"her"}},perm={view=true,deposit=true,withdraw=-1},
                items={[2]={item="100",count=10},[4]={item="104",count=3}}},
            {id=0,key="bags:0",label="Bolsa 1",slots=4,bag=true,items={[1]={item="102",count=5,carry=true},[2]={item="101",count=2},[3]={item="200",count=4,carry=true}}},
        }}
    end
    local sc=scope("depositar")
    local plan=Org.Plan(sc)
    equal(plan.counts.held,2); equal(plan.counts.carry,1); equal(plan.counts.carryStay,1)
    for _,st in ipairs(plan.steps) do equal(st.from.ci,2); equal(st.from.slot,1); equal(sc.containers[st.to.ci].guild,true) end
    equal(#plan.steps,1)
    local state=run(sc,plan)
    -- A Folha vai para o primeiro espaço vazio; a Micoflor e a Raiz não mudam; o Lótus (sem marca) fica nas bolsas.
    equal(names(state,1,6),"Folha de Paz×5, Micoflor×10, -, Raiz de Terramar×3, -, -")
    equal(state[2][2].item,"101")
    local reasons={}; for _,sy in ipairs(plan.stays) do reasons[#reasons+1]=sy.stack.item.name..": "..sy.reason end
    equal(table.concat(reasons,";"),"Tecido de Linho: sem espaço na guilda: fica nas bolsas")
    equal(next(plan.withdrawals or {}),nil)
    -- "Organizar tudo": a pilha levada entra no plano já em ordem (antiga » nova).
    sc=scope("tudo")
    plan=Org.Plan(sc)
    state=run(sc,plan)
    equal(names(state,1,6),"Folha de Paz×5, Raiz de Terramar×3, Micoflor×10, -, -, -")
    equal(state[2][2].item,"101")
    -- Sem espaço na guilda: a pilha levada fica nas bolsas, com o motivo.
    sc=scope("depositar",4)
    sc.containers[1].items[1]={item="101",count=1}; sc.containers[1].items[3]={item="101",count=1}
    plan=Org.Plan(sc)
    equal(#plan.steps,0); equal(plan.counts.carryStay,2)
end)

test("organizar: o que espera a guilda fica no mesmo espaço (não é reordenado nem vai ao Bando de Guerra) e o transporte vai às bolsas",function()
    local Org=O()
    local function scope()
        return {kind="bank",info=info,catalog=catalog(),guildCats={her=1},containers={
            tab(1,6,"her","asc",{[1]={item="100",count=50},[3]={item="102",count=9}},{bank="bank"}),
            tab(2,4,"her","asc",{},{bank="warband",key="warband:15"}),
            tab(3,4,"misc","asc",{[2]={item="104",count=3}},{bank="bank"}),
            {id=0,key="bags:0",label="Bolsa 1",slots=3,bag=true,items={[2]={item="200",count=1}}},
        }}
    end
    local sc=scope()
    local plan=Org.Plan(sc)
    equal(plan.counts.guild,3); equal(#plan.steps,0)
    for _,sy in ipairs(plan.stays) do equal(sy.reason,"espera a guilda (longo prazo)") end
    equal(plan.fixed[1][1],true); equal(plan.fixed[1][3],true); equal(plan.fixed[3][2],true)
    -- Separar nas bolsas: cabem 2 de 3 (a bolsa tem 2 espaços livres); o resto fica para a próxima viagem.
    local carry=Org.CarryPlan(sc,plan)
    equal(#carry.carry,2); equal(#carry.rest,1); equal(carry.moves,2)
    for _,st in ipairs(carry.steps) do equal(sc.containers[st.to.ci].bag,true); equal(st.carry,true); equal(st.split,false) end
    local state=run(sc,carry)
    equal(state[4][1].item,"100"); equal(state[4][3].item,"102"); equal(state[4][2].item,"200")
    equal(carry.carry[1].guildTab,1)
    equal(#Org.Verify(carry,state),0)
    -- "Só listar": o que levar e para qual aba, sem tocar nas bolsas.
    local list=Org.CarryList(plan)
    equal(#list,3); equal(list[1].guildTab,1)
end)

test("organizar transporte: bolsas cheias, reagentes e recusa registrada",function()
    local s=guildScene()
    s.setBag(6,4,{[1]={100,5}})
    s.setBag(0,1,{[1]={104,7}})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    local evidence
    s.n.SentinelAPI={CarryRun=function(...) evidence={...} end}
    local p=bankPlan(s)
    equal(s.org.CarryFit(p),0)
    assert(s.win.Open("exec"))
    assert(s.win.Text("exec.trfree"):find("1 pilha fica",1,true))
    assert(not pcall(s.win.Click,"exec.trgo"))
    s.org.Separate(); s.r.advance(1)
    equal(evidence[4],1); equal(evidence[7],"bolsas cheias")
    s.setBag(5,1,{})
    p=bankPlan(s)
    equal(s.org.CarryFit(p),1)
    s.org.Separate(); s.r.advance(1)
    local result=s.serve(400)
    equal(result.done,1); equal(s.org.CarryMarks()[1].bag,5)
    equal(evidence[2],1); equal(evidence[7],"concluído")
    s.org.SetGuildMode(nil,"nao")
    local notice
    s.n.NotificationsUI={Notify=function(n) notice=n end}
    s.orgEvent("GUILDBANKFRAME_OPENED"); s.r.advance(.2)
    equal(notice,nil)
    local _,why=s.org.Deposit()
    equal(why,"guild_off"); equal(evidence[7],"organizador desligado para a guilda")
end)

test("organizar desenho: migração, vazios, coluna e colisão em Só depositar",function()
    local Org=O()
    local old="her_09102_2C100"
    equal(Org.EncodeOrder(Org.DecodeOrder(old)),old)
    local drawing=Org.Reorder(Org.DecodeOrder(old),"her",{102,100},102,9)
    equal(drawing.her[1],0); equal(drawing.her[9],102)
    local cat=Org.Catalog(nil,{chars={}},nil,Org.DecodeOrder(Org.EncodeOrder(drawing)))
    local sc={kind="bank",info=info,catalog=cat,containers={
        tab(1,98,{"min","her"},"asc",{[2]={item="2770",count=1},[3]={item="102",count=1},[4]={item="100",count=1},[5]={item="104",count=1}})}}
    local p=Org.Plan(sc)
    equal(p.targets[1][1].item,"2770")
    equal(p.targets[1][8],nil); equal(p.targets[1][9].item,"100")
    equal(p.targets[1][16].item,"102"); equal(p.targets[1][17].item,"104")
    sc.kind="guild"; sc.mode="deposit"; sc.guildMode="depositar"
    sc.containers={{id=1,slots=98,bank="guild",guild=true,rule={accept={"her"}},items={[9]={item="104",count=3}}},
        {id=0,bag=true,slots=2,items={{item="102",count=4,carry=true},{item="102",count=4}}}}
    p=Org.Plan(sc)
    equal(#p.steps,1); equal(p.steps[1].from.slot,1); equal(p.steps[1].to.slot,10)
    equal(p.fixed[1][9],true)
end)

local function depositScene(destination)
    local s=guildScene()
    s.inventoryEvent("GUILDBANKFRAME_CLOSED")
    s.setBag(0,4,{[1]={100,5},[2]={104,7}})
    setRule(s,"guild:Casa Nerd-Azralon:1",destination==1 and "her" or "min","asc")
    if destination~=1 then setRule(s,"guild:Casa Nerd-Azralon:2","her","asc") end
    s.org.SetGuildMode(nil,"depositar")
    local inventory=s.n.AccountInventoryAPI
    inventory.Store().SetCarry(inventory.Me().guid,{{bag=0,slot=1,item="100",count=5,key="guild:Casa Nerd-Azralon:"..destination}})
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    return s,inventory
end

test("organizar transporte: Guardar ao abrir aguarda a resposta nativa e só consulta o destino",function()
    local s=depositScene(2)
    s.m.gcache[2]=nil
    local nativePending=true
    local query=s.r.env.QueryGuildBankTab
    s.r.env.QueryGuildBankTab=function(tab)
        assert(not nativePending,"consulta do NerdWow concorrente com a da janela")
        query(tab)
    end
    assert(s.win.Open("exec"))
    s.win.Click("exec.deposit")
    equal(s.org.PreparingDeposit(),true)
    equal(pillText(s,"exec.deposit"),"Preparando…")
    s.r.advance(1)
    equal(#s.queries,0); equal(#s.m.calls,0); equal(s.m.gcur,1)
    nativePending=false
    s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
    for _=1,20 do
        s.r.advance(.1)
        if #s.queries>0 then break end
    end
    equal(table.concat(s.queries,","),"2"); equal(#s.m.calls,0)
    s.m.respond(); s.invEvents.scripts.OnEvent(s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
    for _=1,20 do
        if s.org.Current() then break end
        s.r.advance(.1)
    end
    local result=assert(s.serve(400),tostring(s.org.PlanError()))
    equal(result.done,1); equal(result.stopped,nil)
    equal(s.m.bags.g2[1].id,100); equal(s.m.bags.g2[1].count,13); equal(result.merges,1)
    equal(s.m.bags.g2[2].id,104); equal(s.m.bags[0][2].count,7)
    equal(#s.org.CarryMarks(),0)
    s.r.advance(2)
    equal(s.m.gcur,1)
    for _,tab in ipairs(s.queries) do assert(tab==1 or tab==2) end
end)

test("organizar transporte: sem resposta nativa e na repetição, mantém aba e diagnóstico",function()
    local s,inventory=depositScene(2)
    local reported
    s.n.SentinelAPI={CarryRun=function(...) reported={...} end}
    local saved=inventory.Store().Root().guilds["Casa Nerd-Azralon"].place.tabs[1]
    local _,why=s.org.Deposit()
    equal(why,"preparing")
    s.r.advance(3.9)
    equal(#s.queries,0); equal(s.m.gcur,1)
    s.r.advance(1)
    equal(#s.queries,1); equal(s.queries[1],1)
    s.r.advance(4.5)
    equal(s.org.Preparing(),false); equal(s.org.PlanError(),"guild_no_answer")
    equal(#s.queries,1); equal(#s.m.calls,0); equal(s.m.gcur,1)
    equal(inventory.Store().Root().guilds["Casa Nerd-Azralon"].place.tabs[1],saved)
    equal(reported[1],3); equal(reported[4],1)
    equal(reported[7],"servidor não respondeu à leitura da aba")
    equal(reported[8],false)
end)

test("organizar transporte: destino sem resposta tenta duas vezes e devolve a aba inicial",function()
    local s=depositScene(2)
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.r.advance(.3)
    s.org.Deposit()
    for _=1,100 do s.r.advance(.1) end
    equal(table.concat(s.queries,","),"2,2,1")
    equal(s.org.PlanError(),"guild_no_answer")
    equal(s.m.gcur,1); equal(#s.m.calls,0)
end)

test("organizar transporte: foto recente confirmada dispensa uma nova consulta",function()
    local s=depositScene(1)
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.r.advance(.5)
    s.org.Deposit(); s.r.advance(.1)
    local result=assert(s.serve(400))
    equal(result.done,1); equal(result.stopped,nil); equal(#s.queries,0)
    equal(s.m.bags.g1[1].id,102); equal(s.m.bags.g1[1].count,4)
    equal(s.m.bags.g1[2].id,100); equal(s.m.bags[0][2].count,7)
    assert(result.maxFrame<=8)
end)

test("organizar junções: transporte preserva a parte pessoal da pilha já nas bolsas",function()
    local s=guildScene()
    s.setBag(6,4,{[1]={100,32}})
    s.setBag(0,1,{[1]={100,7}})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    equal(bankPlan(s).counts.guild,1)
    local picked=assert(s.org.Separate({mode="auto"}))
    picked=s.serve(400)
    equal(picked.merges,1); equal(picked.tripDone,1)
    local mark=s.org.CarryMarks()[1]
    equal(mark.count,39); equal(mark.amount,32)
    s.bankOpen=false; s.inventoryEvent("BANKFRAME_CLOSED"); s.orgEvent("BANKFRAME_CLOSED")
    s.guildTab(1,{[3]={100,193}},{deposit=true,withdraw=0})
    s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
    s.org.Deposit({mode="auto"})
    s.r.advance(.2)
    local result=assert(s.serve(500))
    equal(result.tripDone,1); equal(result.merges,1); equal(result.done,2)
    equal(s.m.bags.g1[3].count,200); equal(s.m.bags.g1[1].count,25)
    equal(s.m.bags[0][1].count,7); equal(#s.org.CarryMarks(),0)
    assert(result.plan.steps[1].split)
    assert(s.org.Describe(result,result.plan.steps[1]):find("coluna 1, linha 3",1,true))
    local _,after=s.win.Compare(result.plan,1)
    equal(after[3].count,200)
end)

test("organizar junções: mede Guardar 45 pilhas antes e depois da cópia de dois espaços",function()
    local function measure(legacy)
        collectgarbage("collect")
        local s=guildScene()
        local inventory=s.n.AccountInventoryAPI
        local Org=s.n.BankOrganizer
        local marks={}
        for bag=0,1 do
            local items={}
            for slot=1,(bag==0 and 16 or 29) do
                items[slot]={100,1}
                marks[#marks+1]={bag=bag,slot=slot,item="100",count=1,key="guild:Casa Nerd-Azralon:1"}
            end
            s.setBag(bag,#items,items)
        end
        inventory.Store().SetCarry(inventory.Me().guid,marks)
        for tab=1,7 do
            local items={[1]={100,155}}
            for slot=2,98 do items[slot]={104,200} end
            s.guildTab(tab,items,{deposit=true,withdraw=0})
            setRule(s,"guild:Casa Nerd-Azralon:"..tab,"her","asc")
        end
        s.inventoryEvent("GUILDBANKFRAME_CLOSED")
        s.inventoryEvent("GUILDBANKFRAME_OPENED")
        s.inventoryEvent("GUILDBANKBAGSLOTS_CHANGED")
        assert(s.win.Open("exec"))
        local peak,peakStage=0,""
        local samples={}
        local function frame(fn,...)
            local before=os.clock()
            local a,b=fn(...)
            local elapsed=(os.clock()-before)*1000
            samples[#samples+1]=elapsed
            if elapsed>peak then
                peak=elapsed
                local source=debug.getinfo(fn,"S")
                for i=1,10 do
                    local name,callback=debug.getupvalue(fn,i)
                    if name=="fn" and type(callback)=="function" then source=debug.getinfo(callback,"S"); break end
                end
                peakStage=source.short_src..":"..source.linedefined
            end
            return a,b
        end
        local after=s.r.after
        s.r.after=function(delay,fn) after(delay,function() frame(fn) end) end
        local original=Org.Expected
        local copies=0
        if legacy then
            inventory.HoldGuildDepositPhotos=function() end
            Org.Expected=function(state,step)
                local containers={}
                for ci,items in ipairs(state) do
                    containers[ci]={items=items}
                    for _ in pairs(items) do copies=copies+1 end
                end
                local clone=Org.CopyState({containers=containers})
                Org.Apply(clone,step)
                return {from=clone[step.from.ci][step.from.slot],to=clone[step.to.ci][step.to.slot]}
            end
        else
            Org.Expected=function(state,step) copies=copies+2; return original(state,step) end
        end
        s.r.env.debugprofilestop=function() return s.r.now*1000+os.clock()*1000 end
        frame(s.org.Deposit,{mode="auto"})
        for _=1,3000 do
            s.r.advance(.1)
            if s.m.inFlight>0 then
                frame(s.m.respond)
                frame(s.invEvents.scripts.OnEvent,s.invEvents,"GUILDBANKBAGSLOTS_CHANGED")
            end
            local execution=s.org.Current()
            if execution and execution.finished and not execution.verifying then break end
        end
        local execution=assert(s.org.Current(),tostring(s.org.PlanError()))
        equal(execution.tripDone,45); equal(execution.merges,45); equal(execution.stopped,nil)
        equal(#s.org.CarryMarks(),0)
        return peak,copies,peakStage,t.percentile(samples,.95)
    end
    -- 0.54.0 (Medição-de-desempenho.md, "Critério de pico"): um pico isolado depende da carga da máquina. Vale o
    -- percentil 95 dos quadros de cada rodada e, entre três rodadas, a mediana; o pico fica no relatório.
    local before,oldCopies,beforeStage=measure(true)
    local runs,after,newCopies,afterStage={},0,0,""
    for _=1,3 do
        local ms,n,stage,p95=measure(false)
        runs[#runs+1]=p95
        if ms>after then after,afterStage=ms,stage end
        newCopies=n
    end
    table.sort(runs)
    local median=runs[2]
    t.orgDepositBench=string.format("Guardar 45 pilhas na guilda: cópia geral %.1f ms (%s) e %d posições copiadas; previsão local p95 %.2f ms (mediana de 3 rodadas; pico %.1f ms em %s) e %d posições copiadas (LuaJIT, simulação).",
        before,beforeStage,oldCopies,median,after,afterStage,newCopies)
    assert(oldCopies>30000); equal(newCopies,90)
    assert(median<=8,t.orgDepositBench)
end)

test("organizar desenho: arrastar, trocar, clicar e cancelar sem pegar item do jogo",function()
    local s=orgScene()
    s.setBag(6,4,{[1]={100,5},[2]={102,3}})
    s.openBank()
    assert(s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}}))
    local W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    W.Scroll(W.Surface().gridY-W.Surface().scroll)
    local function cell(index)
        local surface=W.Surface()
        for _,b in pairs(surface.objs.gcell) do
            if surface.used[b] and b.index==index then return b end
        end
        error("célula ausente: "..index)
    end
    local hover
    W.Surface().view.IsMouseOver=function() return hover~=nil end
    for _,b in pairs(W.Surface().objs.gcell) do b.IsMouseOver=function(self) return self.index==hover end end
    local function release(from,to)
        local b=cell(from)
        b.scripts.OnDragStart(b)
        equal(s.r.env.GetCursorInfo(),nil)
        hover=to
        equal(W.CellUnderMouse(),to and cell(to) or nil)
        b.scripts.OnDragStop(b)
    end
    local function click(index,button)
        local b=cell(index)
        b.scripts.OnMouseDown(b,button or "LeftButton")
        b.scripts.OnClick(b,button or "LeftButton")
    end
    local first,second=cell(1).itemID,cell(2).itemID
    release(1,10)
    equal(cell(1).itemID,nil); equal(cell(10).itemID,first)
    release(10,2)
    equal(cell(2).itemID,first); equal(cell(10).itemID,second)
    release(10,nil)
    equal(cell(10).itemID,second)
    click(10); click(11)
    equal(cell(10).itemID,nil); equal(cell(11).itemID,second)
    click(11); W.Key(nil,"ESCAPE")
    equal(W.Shown(),true)
    click(12)
    equal(cell(11).itemID,second); equal(cell(12).itemID,nil)
    click(11); click(12,"RightButton")
    click(12)
    equal(cell(11).itemID,second); equal(cell(12).itemID,nil)
    equal(s.r.env.GetCursorInfo(),nil)
    equal(#s.m.calls,0)
end)

test("organizar transporte: Pegar inicia a execução sem um segundo clique",function()
    local s=guildScene()
    s.setBag(6,4,{[1]={100,5}})
    s.setBag(0,4,{})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    equal(bankPlan(s).counts.guild,1)
    assert(s.win.Open("exec"))
    s.win.Click("exec.trlist")
    equal(s.org.Current(),nil)
    s.win.Click("exec.trbag")
    s.win.Click("exec.trgo")
    s.r.advance(1)
    local run=s.serve(400)
    equal(run.done,1)
    equal(#s.org.CarryMarks(),1)
    equal(s.m.bags[6][1],nil)
    assert(s.win.Text("exec.trbags"):find("Próximo passo",1,true))
    s.bankOpen=false; s.inventoryEvent("BANKFRAME_CLOSED"); s.orgEvent("BANKFRAME_CLOSED")
    local notice
    s.n.NotificationsUI={Notify=function(n) notice=n end}
    s.orgEvent("GUILDBANKFRAME_OPENED"); s.r.advance(.2)
    equal(notice.title,"Você trouxe 1 item para a guilda")
    equal(notice.actions[1].label,"Guardar")
    local other=guildNames(s,2,4)
    s.win.Click("exec.deposit")
    s.r.advance(1)
    run=s.serve(800)
    equal(run.done,1); equal(run.stopped,nil)
    equal(guildNames(s,2,4),other)
    equal(guildNames(s,1,2),"Folha de Paz×4, Micoflor×5")
    equal(#s.org.CarryMarks(),0)
end)

test("organizar no jogo: Separar nas bolsas marca a caminho da guilda e, na guilda, a pilha levada entra na aba; marca some se a pilha sai das bolsas",function()
    local s=guildScene()
    s.setBag(6,4,{[1]={100,5},[2]={102,3}})
    s.setBag(0,4,{})
    s.openBank()
    setRule(s,"bank:Player-1-AAA:6","her","asc")
    equal(s.org.GuildMode(),"tudo")
    local plan=bankPlan(s)
    equal(plan.counts.guild,2)
    local run=s.org.Separate({mode="auto"})
    for _=1,100 do if run then break end; s.r.advance(.05); run=s.org.Current() end
    assert(run,"Separar não começou: "..tostring(s.org.PlanError()))
    run=s.serve(400)
    equal(run.stopped,nil); equal(run.done,2); equal(#run.wrong,0)
    assert(s.win.ProgressText(run):find("Próximo passo: vá até o banco da guilda com 2 itens nas bolsas.",1,true),s.win.ProgressText(run))
    local marks=s.org.CarryMarks()
    equal(#marks,2)
    for _,m in ipairs(marks) do equal(m.bag,0); equal(m.key,"guild:Casa Nerd-Azralon:1") end
    equal(s.m.bags[6][1],nil); equal(s.m.bags[6][2],nil)
    -- A pilha que sai das bolsas por outro caminho (vendida, usada) perde a marca, sem erro.
    local slot2=nil
    for slot=1,4 do if s.m.bags[0][slot] and s.m.bags[0][slot].id==102 then slot2=slot end end
    s.m.bags[0][slot2]=nil
    s.orgEvent("BAG_UPDATE_DELAYED")
    equal(#s.org.CarryMarks(),1)
    -- Item comum nas bolsas (sem marca) nunca é usado na guilda.
    s.m.bags[0][4]={id=104,count=2}
    -- Visita à guilda: o banco fecha, o plano da guilda leva a Micoflor das bolsas para a aba que aceita.
    s.bankOpen=false; s.inventoryEvent("BANKFRAME_CLOSED"); s.orgEvent("BANKFRAME_CLOSED")
    local gplan=guildPlan(s)
    equal(gplan.counts.carry,1)
    local gr=assert(s.org.Run({mode="auto"}))
    gr=s.serve(800)
    equal(gr.stopped,nil); equal(#gr.wrong,0)
    local inBags={}
    for slot=1,4 do local e=s.m.bags[0][slot]; if e then inBags[#inBags+1]=LIVE[e.id][1] end end
    equal(table.concat(inBags,","),"Raiz de Terramar")
    assert(guildNames(s,1,4):find("Micoflor×13",1,true),guildNames(s,1,4))
    equal(#s.org.CarryMarks(),0)
end)

test("organizar: perícia ordena os materiais de profissão (Cobre 1, Estanho 65…); sem perícia depois, nas duas direções",function()
    local Org=O()
    local function it(id,name) return {item={itemID=id,name=name,expansion=0,baseLevel=10,quality=1},key=tostring(id),count=1} end
    local copper,tin,steel,gold,other=it(2770,"Minério de Cobre"),it(2771,"Minério de Estanho"),it(3859,"Barra de Aço"),it(3577,"Barra de Ouro"),it(99999,"Abacate")
    equal(Org.Skill(copper.item),1); equal(Org.Skill(steel.item),165); equal(Org.Skill(other.item),nil)
    equal(Org.Before(copper,tin,"asc"),true); equal(Org.Before(tin,copper,"desc"),true)
    -- O defeito da 0.33.0: nível empatado e o nome punha a Barra de Aço antes da de Ouro.
    equal(Org.Before(gold,steel,"asc"),true)
    equal(Org.Before(steel,other,"asc"),true); equal(Org.Before(steel,other,"desc"),true)
    -- Perícia vinda dos dados do item vale sobre a semente.
    equal(Org.Skill({itemID=2770,skill=300}),300)
    -- Minérios do Clássico na ordem da semente.
    local list={}
    for _,id in ipairs({10620,2776,7911,2771,2772,3858,2775,2770}) do list[#list+1]=it(id,"m"..id) end
    table.sort(list,function(a,b) return Org.Before(a,b,"asc") end)
    local ids={}; for i,x in ipairs(list) do ids[i]=x.item.itemID end
    equal(table.concat(ids,","),"2770,2771,2775,2772,2776,3858,7911,10620")
end)

test("organizar: ordem manual da categoria (gravar, plano e personalizada usando a da base)",function()
    local Org=O()
    local order,changed=Org.Reorder({},"her",{102,104,100},100,1)
    equal(changed,true); equal(table.concat(order.her,","),"100,104,102")
    local text=Org.EncodeOrder(order)
    assert(Org.ValidOrder(text)); equal(table.concat(Org.DecodeOrder(text).her,","),"100,104,102")
    equal(Org.ResetOrder(order,"her").her,nil)
    local _,same=Org.Reorder(order,"her",{100,102,104},100,1); equal(same,false)
    -- O plano segue a ordem manual na aba que usa a categoria (antes da ordem automática).
    local function scope(cat)
        return {kind="bank",info=info,catalog=cat,containers={tab(1,4,"her","asc",{[1]={item="102",count=1},[2]={item="100",count=2},[3]={item="104",count=3}})}}
    end
    local sc=scope(Org.Catalog(nil,{chars={}},nil,{her={100}}))
    local state=run(sc,Org.Plan(sc))
    equal(names(state,1,4),"Micoflor×2, Folha de Paz×1, Raiz de Terramar×3, -")
    -- Personalizada sem ordem própria usa a da base; com a própria, a dela.
    local model={custom={{id="c1",name="Ervas",include={"her"},plus={},minus={}}}}
    local cat=Org.Catalog(model,{chars={}},nil,{her={104}})
    sc={kind="bank",info=info,catalog=cat,containers={tab(1,4,"c1","asc",{[1]={item="102",count=1},[2]={item="100",count=2},[3]={item="104",count=3}})}}
    state=run(sc,Org.Plan(sc))
    equal(names(state,1,4),"Raiz de Terramar×3, Folha de Paz×1, Micoflor×2, -")
    cat=Org.Catalog(model,{chars={}},nil,{her={104},c1={100}})
    sc.catalog=cat
    state=run(sc,Org.Plan(sc))
    equal(names(state,1,4),"Micoflor×2, Folha de Paz×1, Raiz de Terramar×3, -")
end)

test("organizar na tela: grade da categoria (arrastar, setas, Alt + setas, ordem manual e voltar à automática)",function()
    local s=orgScene()
    s.setBag(6,8,{[1]={100,5},[2]={102,3},[3]={104,2}})
    s.openBank()
    s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}})
    s.r.env.IsAltKeyDown=function() return s.alt==true end
    local W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    local function gridIDs()
        local list={}
        for _,b in pairs(W.Surface().objs.gcell or {}) do if W.Surface().used[b] then list[b.index]=b.itemID end end
        return table.concat(list,",")
    end
    -- Ordem automática: expansão (Folha, Clássico; Raiz, Pandária; Micoflor, The War Within).
    equal(gridIDs(),"102,104,100")
    equal(W.Text("cat.manual"),nil)
    -- Arrastar a Micoflor sobre a Folha: a Micoflor fica na primeira posição; só a categoria reordenada é gravada.
    W.DragForTest(3,1)
    equal(gridIDs(),"100,104,102")
    equal(table.concat(s.org.Order().her,","),"100,104,102")
    equal(W.Text("cat.manual"),"desenho seu")
    assert(s.root.organizer.order~="")
    -- Teclado: setas andam pela grade; Alt + setas levam o item escolhido.
    W.FocusGridForTest(1)
    W.Key(nil,"DOWN")
    local f=W.Surface().focusables[W.Surface().focus]; equal(f.grid.index,2)
    s.alt=true; W.Key(nil,"UP"); s.alt=false
    equal(gridIDs(),"104,100,102")
    f=W.Surface().focusables[W.Surface().focus]; equal(f.grid.id,104)
    -- O item escolhido mostra expansão, nível e posição.
    assert(W.Text("cat.seld"):find("posição 1 de 3",1,true),W.Text("cat.seld"))
    -- Voltar à ordem automática.
    W.Click("cat.auto")
    equal(s.org.Order().her,nil); equal(gridIDs(),"102,104,100")
end)

test("organizar: faixa de expansões nas personalizadas (De ... até), gravada só quando difere de todas",function()
    local Org=O()
    local model=Org.CleanModel({custom={{id="c1",name="Ervas antigas",include={"her"},plus={101},minus={},expFrom=0,expTo=4}}})
    equal(model.custom[1].expFrom,0); equal(model.custom[1].expTo,4)
    local cat=catalog(model)
    local function member(key) local item=ITEMS[key]; local base=Org.CategoryOf(cat,item,{}); return Org.Members(cat,base,item,{}).c1==true end
    equal(member("102"),true); equal(member("104"),true); equal(member("100"),false); equal(member("103"),false)
    -- Item posto por você entra sempre.
    equal(member("101"),true)
    local back=Org.DecodeModel(Org.EncodeModel(model))
    equal(back.custom[1].expFrom,0); equal(back.custom[1].expTo,4)
    assert(Org.ValidModel(Org.EncodeModel(model)))
    -- "Todas" não é gravada: o registro continua o de 9 campos.
    local all=Org.CleanModel({custom={{id="c1",name="Ervas",include={"her"},plus={},minus={},expFrom=0,expTo=11}}})
    equal(all.custom[1].expFrom,nil)
    local plain=Org.EncodeModel(Org.CleanModel({custom={{id="c1",name="Ervas",include={"her"},plus={},minus={}}}}))
    equal(Org.EncodeModel(all),plain)
    -- ModelSet: De e até; false volta a todas.
    local m2=Org.ModelSet(all,"c1",{expFrom=4,expTo=11})
    equal(m2.custom[1].expFrom,4); equal(m2.custom[1].expTo,11)
    equal(Org.ModelSet(m2,"c1",{expFrom=false,expTo=false}).custom[1].expFrom,nil)
end)

-- 0.34.1: janela do organizador com o banco de exemplo do autoteste (como a geometria), num tamanho de tela e de texto.
local function sampleWindow(width,height,percent)
    local s=t.configuration.accountFixtureScene(width,height)
    local env=s.r.env
    t.loadModule("Integration/BankOrganizer.lua",s.n,env)
    if not s.n.Dwell then t.loadModule("Interface/Dwell.lua",s.n,env) end
    t.loadModule("Integration/BankOrganizerWindow.lua",s.n,env)
    local Org,W=s.n.BankOrganizerAPI,s.n.BankOrganizerWindow
    Org.Initialize({Settings=s.settings})
    W.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    Org.UseSampleForTest(s.n.SelfTestFixtures.OrganizeSample())
    assert(s.settings.Set("textSize",percent or 100))
    env.IsShiftKeyDown=function() return s.shift==true end
    env.IsAltKeyDown=function() return s.alt==true end
    s.ui.Apply()
    assert(Org.MakePlan("warband","organize"))
    return s,Org,W
end

-- 0.34.1: autoteste no jogo falhou em organize_tasks com texto em 130%: as tarefas ficavam no fim da página (abaixo dos 60
-- passos em coluna única) e rolar além do fim apagava as últimas linhas virtualizadas. Agora vêm logo depois do transporte,
-- sempre desenhadas, e a rolagem não passa do fim.
test("organizar na tela: tarefas de outros personagens na Execução com texto em 100% e 130% (dados e texto à vista)",function()
    for _,case in ipairs({{1280,720,100},{1280,720,130},{2560,1440,100},{2560,1440,130}}) do
        local s,Org,W=sampleWindow(case[1],case[2],case[3])
        local label=case[1].."x"..case[2].." "..case[3].."%"
        assert(W.Open("exec"))
        local su=W.Surface()
        -- Dados da lista.
        assert(#(su.tasks or {})>0,"sem tarefas nos dados: "..label)
        local inData=false
        for _,task in ipairs(su.tasks) do if task.owner=="Lunaris" and task.text:find("Lunaris: levar",1,true) then inData=true end end
        assert(inData,"sem a tarefa de Lunaris nos dados: "..label)
        -- Sempre desenhadas (mesmo fora da área visível), antes da lista dos passos em coluna única.
        assert((W.Text("exec.task1") or ""):find("levar",1,true),"tarefa não desenhada: "..label)
        -- As tarefas vêm antes de "Ficam · motivo" (até 20 linhas).
        assert(su.fs["exec.tasksh"].ly<su.fs["exec.stayh"].ly,"tarefas depois de Ficam: "..label)
        -- Rolar até as tarefas: a linha aparece.
        W.Scroll((su.tasksY or 0)-(su.scroll or 0))
        local fs=W.Surface().fs["exec.task1"]
        assert(fs.shown,"tarefa fora da vista depois de rolar até ela: "..label)
        -- Rolar além do fim (roda do mouse várias vezes) não apaga as linhas virtualizadas do fim.
        W.Scroll(1e6); W.Scroll(1e6)
        su=W.Surface()
        equal(su.scroll,su.maxScroll)
        if su.maxScroll>0 then
            local any=false
            for i=1,20 do local x=su.fs["exec.stay"..i]; if x and su.used[x] then any=true end end
            for i=1,60 do local x=su.fs["exec.s"..i]; if x and su.used[x] then any=true end end
            assert(any or W.Text("exec.task1"),"nada virtualizado desenhado no fim: "..label)
        end
        W.Scroll(-1e6)
        equal(W.Surface().scroll,0)
    end
end)

-- 0.34.1: a grade da categoria é uma aba do banco: 14 colunas de 7 (98 espaços), por colunas, com os espaços vazios.
local function herbs(first,count)
    for i=0,count-1 do LIVE[first+i]={string.format("Erva %03d",i+1),1,7,9,0,1,200} end
end
local function gridState(W)
    local items,empty,used={}, {}, 0
    local su=W.Surface()
    for _,b in pairs(su.objs.gcell or {}) do if su.used[b] then used=used+1; if b.empty then empty[#empty+1]=b.index else items[b.index]=b.itemID end end end
    return items,empty,used,su.grid
end
test("organizar na tela: grade da categoria com 98 espaços (vazia, 8 itens, mais de 98), soltar no vazio e setas pelos espaços",function()
    -- Vazia: uma aba real ligada, com 98 espaços desenhados.
    local s=orgScene()
    s.setBag(6,8,{})
    s.openBank()
    s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}})
    local W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    local items,empty,used,g=gridState(W)
    equal(g.items,0); equal(g.total,98); equal(g.slots,98); equal(g.cols,14); equal(g.rows,7); equal(g.pages,1); equal(g.empty,98)
    equal(g.fitCols,14); equal(used,98); equal(#empty,98)
    assert(W.Text("cat.gcount"):find("0 de 98 espaços",1,true),W.Text("cat.gcount"))
    -- 8 itens: 8 ocupados e 90 vazios, por colunas de 7 (o 8º abre a segunda coluna).
    herbs(1000,8)
    s=orgScene()
    local bag={}; for i=1,8 do bag[i]={1000+i-1,1} end
    s.setBag(6,16,bag)
    s.openBank()
    s.org.SetRule(s.org.Tabs("bank")[1].key,{accept={"her"}})
    s.r.env.IsAltKeyDown=function() return s.alt==true end
    W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    items,empty,used,g=gridState(W)
    equal(g.items,8); equal(g.empty,90); equal(used,98)
    equal(items[1],1000); equal(items[8],1007); equal(items[9],nil)
    assert(W.Text("cat.gcount"):find("8 de 98 espaços",1,true),W.Text("cat.gcount"))
    local cells=W.Surface().objs.gcell
    equal(cells["cat.g8"].ly,cells["cat.g1"].ly)   -- o 8º no alto da segunda coluna
    equal(cells["cat.g8"].num,nil); equal(cells["cat.g8"].count,nil)
    equal(cells["cat.g8"].categoryStripe:IsShown(),true)
    equal(cells["cat.g9"].categoryStripe,nil)
    local empty=cells["cat.g9"]
    equal(empty.bg,nil); equal(empty.edge,nil)
    assert(empty.emptyFill:IsShown())
    equal(#empty.emptyEdges,4)
    for _,border in ipairs(empty.emptyEdges) do assert(border:IsShown()) end
    cells["cat.g8"].scripts.OnClick(cells["cat.g8"])
    assert(W.Text("cat.seld"):find("coluna 2, linha 1",1,true),W.Text("cat.seld"))
    -- Leitor de tela: posição com coluna e linha, também nos vazios.
    W.FocusGridForTest(8)
    local f=W.Surface().focusables[W.Surface().focus]
    assert(f.label:find("posição 8 de 8, coluna 2, linha 1",1,true),f.label)
    W.Key(nil,"DOWN")
    f=W.Surface().focusables[W.Surface().focus]; equal(f.grid.index,9)
    assert(f.label:find("Espaço vazio, coluna 2, linha 2",1,true),f.label)
    -- Alt + setas num espaço vazio não faz nada.
    s.alt=true; W.Key(nil,"UP"); s.alt=false
    equal(s.org.Order().her,nil)
    -- Soltar o primeiro item num espaço vazio: fica ali.
    W.DragForTest(1,50)
    items=gridState(W)
    equal(items[50],1000); equal(items[1],nil)
    equal(s.org.Order().her[50],1000); equal(s.org.Order().her[1],0)
    W.FocusGridForTest(50); s.alt=true; W.Key(nil,"RIGHT"); s.alt=false
    equal(s.org.Order().her[57],1000); equal(s.org.Order().her[50],0)
    -- Arrastar sobre outro item continua como antes.
    W.DragForTest(57,1)
    items=gridState(W)
    equal(items[1],1000)
    -- Mais de 98: outra aba de 98, com a contagem.
    herbs(2000,105)
    s=orgScene()
    local b6,b7={}, {}
    for i=1,98 do b6[i]={2000+i-1,1} end
    for i=99,105 do b7[i-98]={2000+i-1,1} end
    s.setBag(6,98,b6); s.setBag(7,98,b7)
    s.openBank()
    for _,tab in ipairs(s.org.Tabs("bank")) do s.org.SetRule(tab.key,{accept={"her"}}) end
    W=s.win
    assert(W.Open("categorias"))
    W.SetCategoryForTest("her")
    items,empty,used,g=gridState(W)
    equal(g.items,105); equal(g.pages,2); equal(g.total,196); equal(g.page,1); equal(g.empty,0); equal(used,98); equal(#empty,0)
    assert(W.Text("cat.gcount"):find("105 de 196 espaços do desenho (2 abas reais)",1,true),W.Text("cat.gcount"))
    W.Click("cat.gp2")
    items,empty,used,g=gridState(W)
    equal(g.page,2); equal(g.empty,91); equal(items[99],2098); equal(items[105],2104); equal(#empty,91); equal(empty[1]>=106,true)
    -- Seta para a esquerda na primeira coluna da aba 2: o foco volta para a aba 1.
    W.FocusGridForTest(99)
    W.Key(nil,"LEFT")
    f=W.Surface().focusables[W.Surface().focus]
    equal(f.grid.index,92); equal(W.Surface().grid.page,1)
    -- Soltar num vazio da aba 2: o item vai para a posição 150.
    W.Click("cat.gp2")
    W.DragForTest(99,150)
    equal(s.org.Order().her[150],2098)
    for i=1000,1007 do LIVE[i]=nil end
    for i=2000,2104 do LIVE[i]=nil end
end)

-- 0.34.1: em 1280 × 720 com texto grande as 14 colunas podem não caber: a grade anda para os lados por colunas inteiras e o
-- foco do teclado leva junto.
test("organizar na tela: grade de 98 espaços em 1280 × 720 com texto em 130% e em 2560 × 1440",function()
    -- O último caso força a célula mínima maior que a largura (como numa janela mais estreita) para exercitar a rolagem.
    for _,case in ipairs({{1280,720,130},{1280,720,100},{2560,1440,100},{2560,1440,130},{1280,720,130,4}}) do
        local s,Org,W=sampleWindow(case[1],case[2],case[3])
        local label=case[1].."x"..case[2].." "..case[3].."%"
        local minCell=W.GRID.minCell
        if case[4] then W.GRID.minCell=case[4] end
        assert(W.Open("categorias"))
        W.SetCategoryForTest("min")
        local su=W.Surface()
        local g=su.grid
        equal(g.total,98)
        local view=su.view
        -- Só colunas inteiras e dentro da largura visível.
        local _,_,used=gridState(W)
        equal(used,7*g.fitCols)
        for _,b in pairs(su.objs.gcell) do
            if su.used[b] then
                local col=math.floor(((b.index-1)%98)/7)
                assert(col>=g.firstCol and col<g.firstCol+g.fitCols,label)
            end
        end
        if g.fitCols<14 then
            assert(W.Text("cat.gcols"),"sem a indicação das colunas: "..label)
            W.Click("cat.gright")
            equal(W.Surface().grid.firstCol,1)
            -- Shift + roda do mouse.
            s.shift=true; view:GetScript("OnMouseWheel")(view,1); s.shift=false
            equal(W.Surface().grid.firstCol,0)
            -- O foco do teclado anda até a última coluna e a grade acompanha.
            W.FocusGridForTest(1)
            for _=1,13 do W.Key(nil,"RIGHT") end
            local f=W.Surface().focusables[W.Surface().focus]
            equal(f.grid.index,92)
            equal(W.Surface().grid.firstCol,14-W.Surface().grid.fitCols)
        end
        if case[4] then assert(g.fitCols<14,"a rolagem lateral não foi exercitada") end
        W.GRID.minCell=minCell
    end
end)
