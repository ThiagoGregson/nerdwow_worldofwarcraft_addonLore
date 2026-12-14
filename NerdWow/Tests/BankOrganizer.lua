-- Organização dos bancos (Inventory/BankOrganizer.lua): Lua puro. Dev/Organização-dos-bancos.md.
-- Ordem nas duas direções, conversão do espaço para a coluna em cada banco, pilhas juntadas, aba cheia, item em vários
-- grupos, sem grupo, sem expansão, outro personagem e permissões da guilda; o plano simulado termina com tudo no lugar.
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
    ["500"]={itemID=500,name="Elmo Rúnico",quality=4,classID=4,subclassID=4,subclassName="Placa",expansion=10,ilvl=636,reqLevel=80,bindType=1,stack=1},
    ["501"]={itemID=501,name="Elmo Antigo",quality=3,classID=4,subclassID=4,subclassName="Placa",expansion=10,ilvl=610,reqLevel=80,bindType=2,stack=1},
    ["900"]={pending=true,itemID=900},
}
local function info(key) return ITEMS[key] or {pending=true} end
local function O() return t.core().BankOrganizer end
local function groups(list)
    local Org=O()
    return Org.Compile(Org.CleanGroups(list),{chars={}})
end
local G_ALQ={id="alq",name="Alquimia",query="prof:alquimia"}
local G_HER={id="her",name="Herborismo",query="prof:herborismo"}
local G_ALF={id="alf",name="Alfaiataria",query="prof:alfaiataria"}
local G_POC={id="poc",name="Poções",query="cat:pocao"}
local function tab(ci,slots,group,dir,items,extra)
    local c={id=5+ci,key="bank:G-1:"..(5+ci),label="Aba "..ci,slots=slots,rule={group=group,dir=dir},items=items or {}}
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

test("organizar: espaço vira coluna e linha como o código da Blizzard em cada banco",function()
    local Org=O()
    -- Banco do personagem e Bando de Guerra: 7 linhas por coluna (GenerateColumnMajorItemSlotsForSelectedTab).
    local c,r=Org.Position("bank",1); equal(c,1); equal(r,1)
    c,r=Org.Position("bank",7); equal(c,1); equal(r,7)
    c,r=Org.Position("bank",8); equal(c,2); equal(r,1)
    c,r=Org.Position("warband",98); equal(c,14); equal(r,7)
    -- Guilda: 14 por coluna, 7 colunas (GuildBankFrameMixin: column = ceil((i-.5)/14)).
    c,r=Org.Position("guild",14); equal(c,1); equal(r,14)
    c,r=Org.Position("guild",15); equal(c,2); equal(r,1)
    c,r=Org.Position("guild",98); equal(c,7); equal(r,14)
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

test("organizar: grupos e regras das abas vão ao perfil em texto seguro e voltam iguais",function()
    local Org=O()
    equal(Org.ValidGroups(Org.DEFAULT_GROUPS_TEXT),true)
    local back=Org.DecodeGroups(Org.DEFAULT_GROUPS_TEXT)
    equal(#back,#Org.DEFAULT_GROUPS); equal(back[2].query,"cat:pocao ou cat:elixir ou cat:frasco"); equal(back[1].name,"Comida e bebida")
    assert(not Org.DEFAULT_GROUPS_TEXT:find("[^%w_]"),"texto fora de [A-Za-z0-9_]")
    -- Busca com "=", acento e aspas sobrevive; id repetido e nome vazio saem.
    local text=Org.EncodeGroups({{id="g1",name="Níveis altos",query='nvl=600 "pedra"',icon="INV_Misc_Gem_01"},{id="g1",name="Outro",query="x"},{id="g2",name="",query="x"}})
    local list=Org.DecodeGroups(text)
    equal(#list,1); equal(list[1].query,'nvl=600 "pedra"'); equal(list[1].icon,"INV_Misc_Gem_01")
    equal(Org.ValidGroups("abc-def"),false); equal(Org.ValidGroups(""),true)
    equal(Org.NewGroupID(list),"g2")
    -- Perfil: vazio = prontos (o texto deles não vai a cada perfil); "none" = lista vazia; prontos sem mudança voltam a "".
    equal(#Org.GroupsFromText(""),#Org.DEFAULT_GROUPS); equal(#Org.GroupsFromText("none"),0)
    equal(Org.GroupsText({}),"none"); equal(Org.GroupsText(Org.DEFAULT_GROUPS),""); equal(Org.ValidGroups("none"),true)
    -- Regras: chave estável por banco e aba (não pela posição), direção padrão "asc"; aba sem grupo e "asc" sai.
    local rules=Org.SetTabRule({},"bank:Player-1-0ABC:7","alq","desc")
    rules=Org.SetTabRule(rules,"warband:16","alf")
    rules=Org.SetTabRule(rules,"guild:Casa Nerd-Azralon:3","poc")
    local encoded=Org.EncodeTabs(rules)
    equal(Org.ValidTabs(encoded),true)
    local decoded=Org.DecodeTabs(encoded)
    equal(#decoded,3); equal(Org.TabRule(decoded,"bank:Player-1-0ABC:7").dir,"desc"); equal(Org.TabRule(decoded,"warband:16").dir,"asc")
    equal(Org.TabRule(decoded,"guild:Casa Nerd-Azralon:3").group,"poc"); equal(Org.TabRule(decoded,"warband:17").group,nil)
    local kind,owner,n=Org.ParseTabKey("guild:Casa Nerd-Azralon:3"); equal(kind,"guild"); equal(owner,"Casa Nerd-Azralon"); equal(n,3)
    equal(#Org.DecodeTabs(Org.EncodeTabs(Org.SetTabRule(decoded,"warband:16",nil,"asc"))),2)
    equal(Org.ParseTabKey("lixo"),nil)
end)

test("organizar: plano junta pilhas, ordena por coluna, tira o que não é do grupo e termina conferido",function()
    local Org=O()
    -- Aba 1 (Alquimia, antiga → nova) bagunçada; aba 2 (Alfaiataria) com uma erva e um tecido; um item sem grupo na aba 1.
    local scope={kind="bank",mode="organize",info=info,groups=groups({G_ALQ,G_ALF}),containers={
        tab(1,8,"alq","asc",{[1]={item="100",count=50},[2]={item="400",count=1},[3]={item="102",count=30},[5]={item="100",count=170},[6]={item="200",count=20}}),
        tab(2,4,"alf","asc",{[1]={item="104",count=10},[3]={item="201",count=5},[4]={item="200",count=7}}),
    }}
    local plan=Org.Plan(scope)
    equal(plan.failure,nil)
    -- Micoflor 50 + 170 = 200 + 20: uma pilha juntada; o tecido 20 + 7 também.
    equal(plan.merges,2)
    -- 0.29.0: a pedra (sem grupo) não é do grupo da aba e precisa sair; sem Diversos nem bolsas no escopo, fica "fora do
    -- lugar, sem destino", com os motivos, e ocupa o espaço 2. O tecido (Alfaiataria) sai para a aba dele.
    equal(#plan.stranded,1); equal(plan.stranded[1].stack.item.name,"Pedra Estranha"); equal(plan.fixed[1][2],true)
    equal(table.concat(plan.stranded[1].reasons,", "),"sem grupo, sem aba de Diversos, sem espaço nas bolsas")
    equal(#plan.ungrouped,0)
    local out={}; for _,ev in ipairs(plan.evicted) do out[#out+1]=ev.stack.item.name..">"..ev.to end
    equal(table.concat(out,","),"Tecido de Linho>group,Raiz de Terramar>group")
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

test("organizar: item em vários grupos vai para o primeiro; aba cheia solta o fim da ordem; quem não é do grupo sai",function()
    local Org=O()
    -- Herborismo antes de Alquimia: a erva vai para Herborismo. Alquimia sem aba neste banco: a poção... é de Poções, sem aba.
    local scope={kind="warband",info=info,groups=groups({G_HER,G_ALQ,G_POC}),containers={
        tab(1,3,"alq","asc",{[1]={item="100",count=5}}),
        tab(2,2,"her","asc",{[1]={item="300",count=3}}),
        tab(3,4,nil,"asc",{[1]={item="102",count=9},[2]={item="104",count=1},[3]={item="101",count=2}}),
    }}
    local plan=Org.Plan(scope)
    -- A poção (Poções, sem aba) e a Micoflor que não coube em Herborismo estão em aba de outro grupo: precisam sair, mas sem
    -- Diversos nem bolsas ficam sem destino (e ocupam o espaço, o que deixa 1 lugar para as ervas).
    local stranded={}
    for _,sd in ipairs(plan.stranded) do stranded[#stranded+1]=sd.stack.item.name end
    table.sort(stranded)
    equal(table.concat(stranded,", "),"Micoflor, Poção de Cura")
    -- Aba cheia: só cabe 1 erva (2 espaços, 1 fixo). Soltam-se as últimas da ordem; as que não cabem ficam onde estão.
    local overflow={}
    for _,o in ipairs(plan.overflow) do overflow[#overflow+1]=o.item.name end
    table.sort(overflow)
    equal(table.concat(overflow,", "),"Lótus Dourado, Micoflor, Raiz de Terramar")
    local state=run(scope,plan)
    equal(names(state,2,2),"Poção de Cura×3, Folha de Paz×9")
    equal(#Org.Verify(plan,state),0)
    -- A aba de Alquimia não recebe nada: tudo o que é de alquimia aqui é antes de Herborismo.
    equal(names(state,1,3),"Micoflor×5, -, -")
end)

test("organizar: Guardar traz das bolsas para a posição certa e respeita o que o banco não aceita",function()
    local Org=O()
    local bags={id=0,key="bags",label="Bolsas",slots=4,bag=true,items={[1]={item="102",count=20},[2]={item="100",count=30},[3]={item="400",count=1},[4]={item="500",count=1,bound=true}}}
    local scope={kind="warband",mode="stow",info=info,groups=groups({G_ALQ,{id="eq",name="Equipamentos",query="tipo:equipamento"}}),containers={
        tab(1,4,"alq","asc",{[1]={item="100",count=170},[2]={item="501",count=1}}),
        tab(2,2,"eq","asc",{}),
        bags,
    },allowed=function(item,holder) return not (holder.bound and item.bindType==1) end}
    local plan=Org.Plan(scope)
    -- Elmo vinculado ao personagem não vai ao Bando de Guerra: fica na bolsa e aparece em "recusados".
    equal(#plan.refused,1); equal(plan.refused[1].item.name,"Elmo Rúnico")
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
    local function gtab(ci,group,items,perm)
        local c=tab(ci,6,group,"asc",items,{key="guild:Casa-Azralon:"..ci,id=ci,perm=perm}); return c
    end
    local scope={kind="guild",info=info,groups=groups({G_ALQ,G_ALF}),containers={
        gtab(1,"alq",{[1]={item="200",count=10},[2]={item="100",count=5}},{view=true,deposit=true,withdraw=-1}),
        gtab(2,"alf",{[1]={item="101",count=3},[2]={item="900",count=1}},{view=true,deposit=false,withdraw=-1}),
        gtab(3,nil,{[1]={item="102",count=2},[2]={item="201",count=8}},{view=true,deposit=true,withdraw=0}),
        gtab(4,nil,{[1]={item="104",count=4}},{view=true,deposit=true,withdraw=1}),
    }}
    local plan=Org.Plan(scope)
    -- Aba 2 sem depósito não recebe: Alfaiataria fica sem aba (bloqueio listado); o tecido da aba 1 fica.
    local reasons={}
    for _,b in ipairs(plan.blocked) do reasons[#reasons+1]=b.reason end
    assert(table.concat(reasons,","):find("deposit",1,true),table.concat(reasons,","))
    -- Item sem dados não se move e é contado.
    equal(plan.pending,1)
    local state=run(scope,plan)
    -- Aba 3 sem retiradas: nada sai dela. Aba 4 com 1 retirada: a Raiz vai para Alquimia (cada passo entre abas gasta 1).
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
    local compiled=groups({G_ALQ,G_ALF,{id="eq",name="Equipamentos",query="tipo:equipamento"}})
    local rules={{key="warband:16",group="alf"},{key="guild:Casa-Azralon:2",group="alq"},{key="guild:Outra-Azralon:1",group="eq"},
        {key="bank:G-2:6",group="eq"}}
    local holdings={
        {kind="char",owner="G-2",place="bags",tab=1,item="200",count=40},
        {kind="char",owner="G-2",place="bank",tab=1,item="200",count=20},
        {kind="char",owner="G-2",place="bags",tab=1,item="100",count=15},
        {kind="char",owner="G-3",place="bags",tab=1,item="500",count=1,bound=true},
        {kind="char",owner="G-3",place="equip",tab=1,item="501",count=1},
        {kind="char",owner="G-1",place="bags",tab=1,item="201",count=3},
        {kind="warband",owner="warband",place="warband",tab=1,item="200",count=9},
    }
    local tasks=Org.Tasks(holdings,compiled,rules,info,"G-1","Casa-Azralon")
    -- Elu (G-2): 60 de linho para o Bando de Guerra (bolsas + banco somam) e 15 de Micoflor para a guilda dele.
    -- O elmo vinculado, o equipado, o personagem atual e a guilda de outra chave não entram.
    equal(#tasks,2)
    equal(tasks[1].owner,"G-2"); equal(tasks[1].name,"Micoflor"); equal(tasks[1].key,"guild:Casa-Azralon:2"); equal(tasks[1].count,15)
    equal(tasks[2].name,"Tecido de Linho"); equal(tasks[2].count,60); equal(tasks[2].kind,"warband")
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
    local scope={kind="bank",info=info,groups=groups({G_ALQ}),containers={
        tab(1,5,"alq","asc",{[1]={item="100",count=10},[2]={item="101",count=1},[4]={item="102",count=3}}),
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
    t.loadModule("Integration/BankOrganizerView.lua",s.n,env)
    s.org=s.n.BankOrganizerAPI
    s.org.Initialize({Settings=s.settings})
    for _,f in ipairs(s.r.frames) do if f.scripts.OnEvent and f.events and f.events.ITEM_LOCK_CHANGED then s.orgFrame=f end end
    function s.orgEvent(event,...) s.orgFrame.scripts.OnEvent(s.orgFrame,event,...) end
    s.inventoryEvent("PLAYER_ENTERING_WORLD")
    -- Corre o relógio respondendo como o servidor até a execução acabar (ou max passos).
    function s.serve(max,respond)
        for _=1,max or 400 do
            local run=s.org.Current()
            if not run or run.finished then return run end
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
    assert(s.org.SetRule("bank:"..me..":6","alq","asc")); assert(s.org.SetRule("bank:"..me..":7","alf","asc"))
    -- As regras ficam no perfil em texto seguro.
    assert(s.settings.Read("orgTabs"):match("^[%w_]+$"))
    local plan=assert(s.org.MakePlan("bank","organize"))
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
        s.org.SetRule("bank:Player-1-AAA:6","alq","asc")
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
    s=orgScene(); s.setBag(6,3,{[1]={102,1},[3]={100,2}}); s.openBank(); s.org.SetRule("bank:Player-1-AAA:6","alq","asc")
    assert(s.org.MakePlan("bank","organize"))
    s.m.cursor={bag=6,slot=1,count=1}
    local r,err=s.org.Run(); equal(r,nil); equal(err,"cursor")
end)

test("organizar no jogo: bloqueio do jogo vira um clique por passo, e o modo é escolhível",function()
    local s=orgScene()
    s.setBag(6,5,{[1]={100,10},[2]={101,1},[4]={102,3}})
    s.openBank()
    s.org.SetRule("bank:Player-1-AAA:6","alq","asc")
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
    s.org.SetRule("guild:Casa Nerd-Azralon:1","alq","asc")
    return s
end
local function guildNames(s,tab,n)
    local out={}
    for slot=1,n do local e=s.m.bags["g"..tab][slot]; out[#out+1]=e and (LIVE[e.id][1].."×"..e.count) or "-" end
    return table.concat(out,", ")
end
test("organizar no jogo: guilda move só na aba ativa, espera a confirmação e confere o resultado",function()
    local s=guildScene()
    assert(s.org.MakePlan("guild","organize"))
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
    equal(s.org.MakePlan("guild","organize").moves,0)
end)

test("organizar no jogo: guilda sem resposta tenta de novo uma vez com o plano refeito e para com os códigos",function()
    -- Retiradas: uma só na aba 2; a segunda saída para com withdraw, sem item no cursor.
    local s=guildScene({deposit=true,withdraw=1})
    local plan=assert(s.org.MakePlan("guild","organize"))
    local limit; for _,b in ipairs(plan.blocked) do if b.reason=="withdraw" then limit=b end end
    assert(limit and limit.need==2 and limit.left==1,"limite não avisado")
    local run=assert(s.org.Run({mode="auto"}))
    run=s.serve(600)
    equal(run.stopped,"withdraw"); equal(run.g.codes.withdraw,1); equal(s.m.cursor,nil)
    -- Servidor que não confirma: prazo da guilda, nova tentativa (relê as abas e refaz o plano), depois para.
    s=guildScene()
    assert(s.org.MakePlan("guild","organize"))
    run=assert(s.org.Run({mode="auto"}))
    -- A releitura inicial responde; depois, mais nenhuma resposta.
    for _=1,40 do s.r.advance(.1); if s.m.inFlight>0 and #s.m.calls==0 then s.m.respond() end end
    run=s.serve(600,false)
    -- Primeiro o prazo vence (timeout); na nova tentativa, a releitura ainda mostra o item travado (locked): para.
    equal(run.stopped,"guild_failed"); equal(run.g.codes.timeout,1); equal(run.g.codes.locked,1); equal(s.m.cursor,nil)
    -- Cancelar com o item no cursor (levando para outra aba): o item volta ao lugar.
    s=guildScene()
    assert(s.org.MakePlan("guild","organize"))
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
test("organizar na tela: abas Itens, Bolsas e Organizar, grade por coluna e regras por aba com teclado",function()
    local s=orgScene()
    s.setBag(6,98,{[1]={100,50},[2]={400,1},[8]={102,30},[15]={100,170}})
    s.setBag(7,98,{[1]={200,7}})
    s.openBank()
    local I=s.items
    assert(I.Toggle(true))
    local surface=I.Surface()
    equal(surface.tab,"items")
    -- Abas no alto; Ctrl+Tab troca.
    local names={}; for _,b in ipairs(surface.tabs) do if b.shown then names[#names+1]=b.label.text end end
    equal(table.concat(names,","),"Itens,Bolsas,Organizar")
    s.ctrl=true; surface.root.scripts.OnKeyDown(surface.root,"TAB"); s.ctrl=false
    equal(I.Surface().tab,"bags"); equal(surface.search.shown,false)
    -- Bolsas: banco do personagem ao vivo, 98 espaços em 14 colunas de 7 (a posição da tela da Blizzard).
    local V=s.n.BankOrganizerUI
    V.SetPlaceForTest("bank","Player-1-AAA",1); I.Layout()
    local view=V.Surface()
    equal(view.grid.live,true); equal(view.grid.total,98); equal(view.grid.columns,14); equal(view.grid.rows,7)
    -- Espaço 8 (Folha de Paz) fica no alto da segunda coluna; espaço 7 no pé da primeira.
    local function at(cell) local p=cell.points[#cell.points]; return p[4],-p[5] end
    local x1,y1=at(view.cells[1]); local x8,y8=at(view.cells[8]); local x7,y7=at(view.cells[7])
    assert(x8>x1 and math.abs(y8-y1)<.5,"espaço 8 fora do alto da coluna 2")
    assert(y7>y1 and math.abs(x7-x1)<.5,"espaço 7 fora da coluna 1")
    equal(view.cells[8].entry.item,"102")
    -- Organizar: grupos prontos na ordem da prioridade; a aba recebe grupo pelo clique e pelas setas.
    assert(I.SetTab("organize"))
    view=V.Surface()
    local first=view.groupRows[1]; assert(first.shown and first.name.text:find("Comida e bebida",1,true),first.name.text)
    local row=view.tabRows[1]
    equal(row.group.label.text,"Sem grupo")
    -- 0.29.0: logo depois de "Sem grupo" vem Diversos (a aba do banco para itens sem grupo ou sem espaço).
    row.group.scripts.OnClick(row.group,"LeftButton")
    equal(s.org.Rules()[1].group,"diversos")
    row.group.scripts.OnClick(row.group,"RightButton")
    equal(#s.org.Rules(),0)
    -- Teclado: Tab anda entre os controles, setas trocam o grupo do seletor focado, Enter aciona.
    local root=I.Surface().root
    local target
    for i,f in ipairs(V.Surface().focusables) do if f.frame==V.Surface().tabRows[1].group then target=i end end
    for _=1,target do root.scripts.OnKeyDown(root,"TAB") end
    equal(V.Surface().focus,target)
    for _=1,4 do root.scripts.OnKeyDown(root,"RIGHT") end
    equal(s.org.Rules()[1].group,"alq")
    assert(V.Surface().tabRows[1].group.label.text:find("Alquimia",1,true))
    -- Direção: clique alterna e vai ao perfil.
    row=V.Surface().tabRows[1]
    row.dir.scripts.OnClick(row.dir,"LeftButton"); equal(s.org.Rules()[1].dir,"desc")
    row=V.Surface().tabRows[1]; row.dir.scripts.OnClick(row.dir,"LeftButton"); equal(s.org.Rules()[1].dir,"asc")
    -- Plano na tela: Organizar mostra movimentos, pilhas que se juntam e "sem grupo"; nada se move antes de Executar.
    local plan=V.Surface().actions.plan
    plan.scripts.OnClick(plan,"LeftButton")
    local lines={}; for _,l in ipairs(V.Surface().lines) do lines[#lines+1]=l.text end
    local all=table.concat(lines,"\n")
    assert(all:find("movimentos",1,true) and all:find("1 pilhas se juntam",1,true),all)
    -- A pedra não é do grupo da aba: sai; sem Diversos e com as bolsas vazias de espaço, fica fora do lugar, com o motivo.
    assert(all:find("FORA DO LUGAR",1,true) and all:find("Pedra Estranha",1,true),all)
    equal(#s.m.calls,0)
    -- Executar e conferir.
    local runButton=V.Surface().actions.run
    runButton.scripts.OnClick(runButton,"LeftButton")
    local run=s.serve()
    equal(run.stopped,nil); equal(#run.wrong,0)
    all=table.concat((function() local l={}; for _,x in ipairs(V.Surface().lines) do l[#l+1]=x.text end; return l end)(),"\n")
    assert(all:find("Concluído",1,true) and all:find("Conferido",1,true),all)
    -- Esc fecha a janela.
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(I.Surface().shown,false)
end)

test("organizar na tela: criar, validar e reordenar grupos; o banco aberto ganha o botão próprio",function()
    local s=orgScene()
    s.setBag(6,8,{[1]={100,5}})
    local I=s.items
    assert(I.OpenTab("organize",{kind="bank"}))
    local V=s.n.BankOrganizerUI
    -- Novo grupo com busca inválida: erro claro, nada salvo.
    V.StartEditForTest(nil)
    local view=V.Surface()
    view.editName:SetText("Ervas raras"); view.editQuery:SetText("prof:alquimia q:")
    assert(not V.SaveEdit()); assert(V.Surface().draftError:find("Busca",1,true),V.Surface().draftError)
    -- Um redesenho não apaga o que foi digitado.
    I.Layout(); equal(V.Surface().editName:GetText(),"Ervas raras")
    view.editQuery:SetText("prof:herborismo q:incomum"); view.editIcon:SetText("INV_Misc_Herb_07")
    assert(V.SaveEdit())
    local groups=s.org.Groups()
    equal(groups[#groups].name,"Ervas raras"); equal(groups[#groups].icon,"INV_Misc_Herb_07")
    assert(s.settings.Read("orgGroups"):match("^[%w_]+$"))
    -- Subir na prioridade.
    local before=#groups
    -- A lista rola com a roda (o grupo novo é o último).
    local wheel=V.Surface().groupRows[1]; wheel.scripts.OnMouseWheel(wheel,-50)
    for _=1,3 do
        view=V.Surface()
        local rowWith
        for _,r in ipairs(view.groupRows) do if r.shown and r.name.text:find("Ervas raras",1,true) then rowWith=r end end
        if rowWith then rowWith.up.scripts.OnClick(rowWith.up,"LeftButton") else I.Layout() end
    end
    groups=s.org.Groups(); equal(#groups,before)
    local pos; for i,g in ipairs(groups) do if g.name=="Ervas raras" then pos=i end end
    assert(pos<before,"não subiu")
    -- Grupos e regras vão no código do layout (perfil).
    assert(s.profiles.Export():find("orgGroups=",1,true),"grupos fora do código do layout")
    -- Botão no banco da Blizzard: quadro próprio, ancorado, sem tocar no BankFrame; abre a aba Organizar.
    local bank=s.r.env.CreateFrame("Frame","BankFrame",s.r.env.UIParent); bank:SetSize(600,400); bank:Show()
    s.r.env.BankFrame=bank
    I.Toggle(false)
    s.openBank(); s.r.advance(.2)
    local b=s.org.Button()
    assert(b and b.shown,"botão não apareceu")
    equal(b.points and b.points[1] and b.points[1][2],bank)
    equal(bank.scripts.OnShow,nil)
    I.SetTab("items")
    b.scripts.OnClick(b,"LeftButton")
    equal(I.Surface().shown,true); equal(I.Surface().tab,"organize")
    -- Banco fechado: o botão some.
    s.orgEvent("BANKFRAME_CLOSED"); equal(b.shown,false)
    -- Opção desligada: não aparece.
    assert(s.settings.Set("orgButton",false)); s.openBank(); s.r.advance(.2); equal(b.shown,false)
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
    -- Abrir pelos dois eventos (o documentado e o do Retail) não lê duas vezes.
    s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE",10)
    s.guildTab(1,{[1]={102,4}},{deposit=true,withdraw=-1})
    local before=#s.queries
    s.inventoryEvent("GUILDBANKFRAME_OPENED"); s.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    equal(#s.queries-before,1)
    -- Sem guilda informada: motivo no_guild (uma vez por sessão); outro tipo de interação não abre nada.
    local s2=orgScene(); s2.noGuild=true
    s2.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",8)
    equal(codes(s2,"inventory_guild_empty"),"")
    s2.inventoryEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW",10)
    equal(codes(s2,"inventory_guild_empty"),"no_guild")
    equal(s2.n.AccountInventoryAPI.LastGuildEmpty(),"no_guild")
end)

-- 0.29.0: regra do usuário: aba com grupo só guarda o grupo dela. Destinos, em ordem: aba do grupo no mesmo banco, aba do
-- grupo no outro banco aberto, Diversos do banco, bolsas; sem destino, fica com o motivo.
test("organizar: itens fora do lugar seguem a cadeia de destinos, com vínculo e motivos",function()
    local Org=O()
    local function wtab(ci,slots,group,items) return tab(ci,slots,group,"asc",items,{key="warband:"..(14+ci),id=14+ci,bank="warband"}) end
    local function scopeWith(bagItems)
        return {kind="bank",info=info,groups=groups({G_ALQ,G_ALF,{id="eq",name="Equipamentos",query="tipo:equipamento"}}),containers={
            tab(1,6,"alq","asc",{[1]={item="100",count=50},[2]={item="200",count=20},[3]={item="400",count=1},[4]={item="500",count=1,bound=true},
                [5]={item="201",count=5},[6]={item="101",count=1}},{bank="bank"}),
            tab(2,2,Org.MISC,"asc",{[1]={item="300",count=3}},{bank="bank"}),
            wtab(3,4,"alf",{}),
            wtab(4,2,"eq",{}),
            {id=0,key="bags:0",label="Bolsa 1",slots=2,bag=true,items=bagItems},
        },allowed=function(item,holder,from,to) return not (to and to.bank=="warband" and holder.bound) end}
    end
    local scope=scopeWith({[1]={item="102",count=9}})
    local plan=Org.Plan(scope)
    equal(plan.failure,nil)
    -- O que sai: os tecidos vão à aba de Alfaiataria do Bando de Guerra; o elmo vinculado não entra no Bando de Guerra e vai à
    -- Diversos do banco; a pedra (sem grupo) não cabe na Diversos e vai às bolsas.
    local out={}
    for _,ev in ipairs(plan.evicted) do out[#out+1]=ev.stack.item.name..">"..ev.to.."|"..table.concat(ev.reasons,"+") end
    table.sort(out)
    equal(table.concat(out," ; "),"Elmo Rúnico>misc|o Bando de Guerra não aceita (vinculado ao personagem) ; Fio Ondulante>group| ; "..
        "Pedra Estranha>bags|sem grupo+Diversos cheia ; Tecido de Linho>group|")
    equal(#plan.refused,1); equal(plan.refused[1].item.name,"Elmo Rúnico")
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
    equal(table.concat(plan.stranded[1].reasons,", "),"sem grupo, Diversos cheia, sem espaço nas bolsas")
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
    -- Grupo Transmog pronto: aparência que a conta ainda não tem; desconhecido não cai em Equipamentos.
    local Org=t.core().BankOrganizer
    local compiled=Org.Compile(Org.DEFAULT_GROUPS,{chars={}})
    equal(Org.Classify(compiled,helm).id,"transmog"); equal(Org.Classify(compiled,known).id,"equip")
    local g,why=Org.Classify(compiled,unknown); equal(g,nil); equal(why,"pending")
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

-- 0.29.0: items_panel do autoteste real ("painel e busca fora de sincronia: tecido"). Causa: a janela tinha ficado na aba
-- Organizar (o botão do banco abre nela; a organização da guilda rodou 1 min antes do autoteste, na mesma sessão). Na aba
-- Organizar o painel de filtros não é desenhado: o chip "Raro" não existia e a busca ficava só "tecido".
test("janela itens da conta: painel de filtros acompanha a busca mesmo com a janela deixada na aba Organizar",function()
    local s=orgScene()
    local I=s.items
    assert(I.OpenTab("organize"))
    I.SetQueryForTest("tecido"); I.TogglePanel(true)
    local surface=I.Surface()
    equal(surface.tab,"items")
    local raro
    for _,b in ipairs(surface.panelChips) do if b.shown and b.label.text=="Raro" then raro=b end end
    assert(raro,"chip Raro não desenhado")
    raro.scripts.OnClick(raro); equal(I.Surface().query,"tecido q:raro")
    surface=I.Surface()
    for _,b in ipairs(surface.panelChips) do if b.shown and b.label.text=="Raro" then raro=b end end
    raro.scripts.OnClick(raro); equal(I.Surface().query,"tecido")
end)

-- 0.29.0: nome e ícone do grupo nas abas da Blizzard (decisão do usuário: só com prova no jogo de que não há taint) ----------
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
    s.org.SetRule("bank:Player-1-AAA:6","alq","asc"); s.org.SetRule("warband:15",s.org.Groups()[1] and "diversos" or "diversos","asc")
    -- Desligada por padrão: nada acontece.
    local n,why=s.org.ApplyTabLook("bank"); equal(n,nil); equal(why,"off"); equal(#updates,0)
    assert(s.settings.Set("orgTabLook",true))
    n=s.org.ApplyTabLook("bank")
    equal(n,2); equal(#updates,2)
    -- Banco do personagem: nome do grupo, ícone pelo fileID e os depositFlags da aba como estavam.
    equal(updates[1][1],0); equal(updates[1][2],6); equal(updates[1][3],"Alquimia"); equal(updates[1][4],136240); equal(updates[1][5],37)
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
    s2.org.SetRule("guild:Casa Nerd-Azralon:1","alq","asc")
    local guildCalls={}
    s2.r.env.SetGuildBankTabInfo=function(...) guildCalls[#guildCalls+1]={...} end
    s2.r.env.CanEditGuildBankTabInfo=function() return false end
    n,why=s2.org.ApplyTabLook("guild"); equal(why,"guild_rank"); equal(#guildCalls,0)
    s2.r.env.CanEditGuildBankTabInfo=function() return true end
    n=s2.org.ApplyTabLook("guild"); equal(n,1); equal(guildCalls[1][1],1); equal(guildCalls[1][2],"Alquimia")
end)

-- Medida de desempenho da execução (0.30.0) -----------------------------------------------------------------------------------
-- Banco cheio no cliente simulado: as 9 abas do banco do personagem e as 5 do Bando de Guerra (98 espaços cada), 85% ocupados
-- com 240 materiais diferentes e pilhas incompletas, grupos em quase todas as abas e a janela aberta na aba Organizar. O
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
    local rules={[6]="alf",[7]="cou",[8]="fer",[9]="cul",[10]="alq",[11]="enc",[12]="diversos"}
    for id,g in pairs(rules) do s.org.SetRule("bank:"..me..":"..id,g,"asc") end
    s.org.SetRule("warband:15","alf","desc"); s.org.SetRule("warband:16","alq","asc"); s.org.SetRule("warband:17","diversos","asc")
    return s
end
t.fullBankScene=fullBankScene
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
    if s.n.BankOrganizerUI.Progress then wrapField(s.n.BankOrganizerUI,"Progress","ui") end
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
    assert(s.items.OpenTab("organize",{kind="bank"}))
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
    s.org.SetRule("bank:Player-1-AAA:6","alq","asc"); s.org.SetRule("bank:Player-1-AAA:7","alf","asc")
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
    assert(s.items.OpenTab("organize",{kind="bank"}))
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
    s.org.SetRule("bank:Player-1-AAA:6","alq","asc")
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
    assert(s.items.OpenTab("organize",{kind="bank"}))
    local API=s.n.BankOrganizerAPI
    local budget=API.PLAN_BUDGET_MS
    API.PLAN_BUDGET_MS=-1 -- toda pausa vira um quadro novo
    local plan,why=s.org.MakePlan("bank","organize")
    equal(plan,nil); equal(why,"preparing"); equal(s.org.Preparing(),true)
    local text={}; for _,l in ipairs(s.n.BankOrganizerUI.Surface().lines or {}) do text[#text+1]=l.text end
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
    assert(s.items.OpenTab("organize",{kind="bank"}))
    local plan=s.org.MakePlan("bank","organize")
    for _=1,2000 do if plan then break end; s.r.advance(.05); plan=s.org.Plan() end
    assert(s.settings.Set("orgPace",.2))
    local full,progress=0,0
    local layout=s.items.Layout
    s.items.Layout=function(...) full=full+1; return layout(...) end
    local prog=s.n.BankOrganizerUI.Progress
    s.n.BankOrganizerUI.Progress=function(...) progress=progress+1; return prog(...) end
    local run=assert(s.org.Run({mode="auto"}))
    local start=s.r.now
    for _=1,600 do s.r.advance(.05); if s.m.inFlight>0 then s.m.respond() end end
    local seconds=s.r.now-start
    s.org.Cancel()
    assert(run.done>=20,"poucos passos: "..run.done)
    assert(progress<=seconds*4+2,string.format("%d progressos em %.1f s",progress,seconds))
    assert(full<=seconds*2+3,string.format("%d redesenhos completos em %.1f s",full,seconds))
end)
