-- Inventário da conta (Inventory/Account.lua) e motor de filtros (Inventory/ItemSearch.lua): Lua puro.
-- Dev/Inventário-da-conta.md e Dev/Motor-de-filtros.md.
local t=...
local test,equal=t.test,t.equal

-- Itens de exemplo (dados como Integration/AccountInventory.lua os entrega).
local ITEMS={
    ["2589"]={itemID=2589,name="Tecido de Linho",quality=1,classID=7,subclassID=5,className="Material",subclassName="Tecido",expansion=0,bindType=0,reagent=true,reqLevel=0},
    ["4306"]={itemID=4306,name="Tecido de Seda",quality=1,classID=7,subclassID=5,className="Material",subclassName="Tecido",expansion=0,bindType=0,reagent=true,reqLevel=0},
    ["210796"]={itemID=210796,name="Micoflor",quality=1,classID=7,subclassID=9,className="Material",subclassName="Erva",expansion=10,bindType=0,reagent=true,reqLevel=0},
    ["222730"]={itemID=222730,name="Fio Ondulante",quality=2,classID=7,subclassID=5,className="Material",subclassName="Tecido",expansion=10,bindType=0,reagent=true,reqLevel=0},
    ["212345::::::::80"]={itemID=212345,name="Elmo do Abismo Rúnico",quality=4,classID=4,subclassID=4,className="Armadura",subclassName="Placa",expansion=10,bindType=2,ilvl=619,reqLevel=80},
    ["212345::::::::80:::::2:10354"]={itemID=212345,name="Elmo do Abismo Rúnico",quality=4,classID=4,subclassID=4,className="Armadura",subclassName="Placa",expansion=10,bindType=2,ilvl=636,reqLevel=80},
    ["19019"]={itemID=19019,name="Thunderfury, Lâmina Abençoada do Buscador de Ventos",quality=5,classID=2,subclassID=7,className="Arma",subclassName="Espadas de Uma Mão",expansion=0,bindType=1,ilvl=80,reqLevel=60},
    ["6948"]={itemID=6948,name="Pedra de Regresso",quality=1,classID=15,subclassID=0,className="Diversos",subclassName="Lixo",expansion=nil,bindType=1,reqLevel=0},
    ["777777"]={pending=true},
}
local function info(itemString) return ITEMS[itemString] end
local CHARS={["G-1"]="Thalyss",["G-2"]="Lunaris",["G-3"]="Bronn"}
local function owner(h) return CHARS[h.owner] or (h.kind=="warband" and "Bando de Guerra") or h.owner end
local VOCAB={chars={{key="G-1",name="Thalyss"},{key="G-2",name="Lunaris"},{key="G-3",name="Bronn"}}}

local function store()
    local A=t.core().AccountInventory
    local h,root=A.Open(nil)
    h.SetCharacter("G-1",{name="Thalyss",realm="Azralon",class="PRIEST",level=80,faction="Alliance",guild="Casa-Azralon"},100)
    h.SetCharacter("G-2",{name="Lunaris",realm="Azralon",class="DRUID",level=80,faction="Alliance"},100)
    h.SetCharacter("G-3",{name="Bronn",realm="Azralon",class="WARRIOR",level=70,faction="Alliance"},100)
    h.SetTab("G-1","bags",1,{{item="2589",count=20},{item="2589",count=15},{item="210796",count=5}},200)
    h.SetTab("G-1","bank",1,{{item="210796",count=40},{item="212345::::::::80",count=1}},150)
    h.SetTab("G-2","bags",1,{{item="222730",count=12},{item="19019",count=1,bound=true}},210)
    h.SetTab("G-2","equip",1,{{item="212345::::::::80:::::2:10354",count=1,bound=true}},210)
    h.SetTab("G-3","bank",2,{{item="4306",count=60},{item="777777",count=3}},90)
    h.SetTab("warband","warband",2,{{item="210796",count=120},{item="222730",count=30},{item="212345::::::::80",count=1}},180)
    h.SetGuild("Casa-Azralon",{name="Casa",realm="Azralon"})
    h.SetTab("Casa-Azralon","guild",3,{{item="222730",count=200},{item="6948",count=1}},170)
    return h,root,A
end
local function search(query)
    local S=t.core().ItemSearch
    local h=store()
    local holdings={}; h.Each(function(x) holdings[#holdings+1]=x end)
    local tree,err=S.Parse(query,VOCAB)
    assert(tree,query..": "..tostring(err and err.message))
    local rows,pending=S.Run(tree,S.Group(holdings,info,owner))
    local names={}
    for _,r in ipairs(S.Sort(rows,"name")) do names[#names+1]=(r.item.name or "?").."="..r.total end
    return table.concat(names,", "),rows,pending
end

test("inventário da conta: formato compacto, migração aditiva, esquecer e esquema mais novo só leitura",function()
    local A=t.core().AccountInventory
    equal(A.ItemString("|cnIQ4:|Hitem:212345::::::::80:253::13:2:10354:1540::::::|h[Elmo]|h|r"),"212345::::::::80:253::13:2:10354:1540")
    equal(A.ItemString("|cff0070dd|Hbattlepet:1387:25:3:1640:258:244:0000000000000000|h[Mascote]|h|r"),"battlepet:1387:25:3:1640:258:244:0000000000000000")
    equal(A.ItemString("item:2589::::"),"2589"); equal(A.Link("2589"),"item:2589"); equal(A.ItemID("212345::::::::80"),212345)
    equal(A.ItemString(nil),nil); equal(A.ItemString("lixo sem formato"),nil)
    -- Pilhas iguais somam; marcas de vínculo ficam; texto compacto ida e volta.
    local text=A.Encode({{item="2589",count=20},{item="2589",count=15},{item="19019",count=1,bound=true},{item="5",count=1,untilEquip=true}})
    equal(text,"2589*35;19019*1*b;5*1*u")
    local back=A.Decode(text); equal(#back,3); equal(back[1].count,35); equal(back[2].bound,true); equal(back[3].untilEquip,true)
    equal(A.Encode({{item="1;2",count=1},{item="3",count=-1},{item="4",count=0}}),"")
    -- Contrato das próximas entregas: lugar e aba para o BagIndex da 12.1.7.
    equal(A.BagIndexOf("bank",1),6); equal(A.BagIndexOf("warband",3),17); equal(A.BagIndexOf("bags",2),5)
    -- Migração: raiz inválida vira nova; lugar e personagem inválidos saem; campo desconhecido fica.
    local h,root,code=A.Open({schemaVersion=1,chars={["G-1"]={name="A",places={bags={t=10,tabs={[1]="2589*2",[99]="x"},seen={[1]=10}},mala={}}},[5]="x"},
        guilds={g={name="G",place={tabs={[1]="6948"}}}},extra={keep=true}})
    equal(code,nil); equal(root.extra.keep,true); equal(root.chars[5],nil); equal(root.chars["G-1"].places.mala,nil)
    equal(root.chars["G-1"].places.bags.tabs[99],nil); equal(root.chars["G-1"].places.bags.tabs[1],"2589*2")
    local _,_,repaired=A.Open("quebrado"); equal(repaired,"repaired")
    local newer,_,why=A.Open({schemaVersion=9,chars={}}); equal(why,"schema_newer"); equal(newer.SetTab("G-1","bags",1,{},1),false)
    -- Esquecer um personagem: só ele sai; o Bando de Guerra e a guilda ficam.
    local s=store()
    equal(#s.Characters(),3); equal(s.Characters()[1].name,"Bronn")
    assert(s.Forget("G-3")); equal(#s.Characters(),2); equal(s.Forget("G-3"),false)
    local kinds={}; s.Each(function(x) kinds[x.kind]=(kinds[x.kind] or 0)+1 end)
    assert(kinds.warband and kinds.guild)
    -- Visto em: por aba e o mais recente do lugar.
    equal(s.Seen("G-1","bank"),150); equal(s.Seen("Casa-Azralon","guild",3),170)
    -- Abas que sumiram saem da foto.
    s.SetTab("G-1","bank",2,{{item="2589",count=1}},300); s.KeepTabs("G-1","bank",{[2]=true})
    equal(s.Character("G-1").places.bank.tabs[1],nil)
    -- Nenhum nome além dos personagens da conta e da guilda.
    local saved=t.serialize(root)
    assert(not saved:find("Outro Jogador",1,true))
end)

test("inventário da conta: tamanho com 10 personagens, bancos cheios e guilda com 8 abas",function()
    local A=t.core().AccountInventory
    local h,root=A.Open(nil)
    -- Links realistas da 12.x: item com bônus (nível, qualidade de criação), reagentes de várias expansões.
    local function gear(i) return string.format("%d::::::::80:253::13:3:%d:1540:10255:1:28:2462",210000+i,10350+i%7) end
    local function reagent(i) return tostring(190000+i) end
    local n=0
    for c=1,10 do
        local guid="Player-3207-0"..string.format("%07d",c)
        h.SetCharacter(guid,{name="Personagem"..c,realm="Azralon",class="MAGE",level=80,faction="Horde"},1)
        local bags,bank,equip={},{},{}
        for i=1,148 do bags[#bags+1]={item=i%3==0 and gear(i) or reagent(i),count=i%3==0 and 1 or 200,bound=i%5==0} end
        for i=1,38 do bags[#bags+1]={item=reagent(500+i),count=1000} end
        for tab=1,6 do
            local list={}
            for i=1,98 do list[#list+1]={item=i%4==0 and gear(tab*100+i) or reagent(tab*100+i+c),count=i%4==0 and 1 or 200} end
            h.SetTab(guid,"bank",tab,list,1); n=n+98
        end
        for i=1,19 do equip[#equip+1]={item=gear(900+i),count=1,bound=true} end
        h.SetTab(guid,"bags",1,bags,1); h.SetTab(guid,"equip",1,equip,1); n=n+148+38+19
    end
    for tab=1,5 do local list={}; for i=1,98 do list[#list+1]={item=i%2==0 and gear(2000+tab*100+i) or reagent(3000+i),count=i%2==0 and 1 or 200} end; h.SetTab("warband","warband",tab,list,1); n=n+98 end
    h.SetGuild("Guilda-Azralon",{name="Guilda",realm="Azralon"})
    for tab=1,8 do local list={}; for i=1,98 do list[#list+1]={item=i%3==0 and gear(4000+tab*100+i) or reagent(5000+tab*100+i),count=i%3==0 and 1 or 200} end; h.SetTab("Guilda-Azralon","guild",tab,list,1); n=n+98 end
    local text=t.serialize(root)
    local started=os.clock()
    local holdings=0; h.Each(function() holdings=holdings+1 end)
    local elapsed=os.clock()-started
    t.inventorySize={slots=n,bytes=#text,holdings=holdings,decodeMs=elapsed*1000}
    -- Limite de conforto do SavedVariables: o inventário grande cabe com folga (< 1,5 MiB).
    assert(#text<1.5*1024*1024,"inventário grande demais: "..#text)
    assert(holdings>8000,holdings)
end)

test("filtros: palavras sem acento nem caixa, atalhos do mockup e os novos",function()
    -- Palavra solta: nome, categoria, subcategoria, expansão, profissão ou dono; sem acento.
    equal(search("tecido"),"Fio Ondulante=242, Tecido de Linho=35, Tecido de Seda=60")
    equal(search("ELMO runico"),"Elmo do Abismo Rúnico=2, Elmo do Abismo Rúnico=1")
    -- @personagem (prefixo, sem acento); q:; tipo:; lugar: e apelidos l:, t:, e:.
    equal(search("@thaly"),"Elmo do Abismo Rúnico=1, Micoflor=45, Tecido de Linho=35")
    equal(search("q:epico"),"Elmo do Abismo Rúnico=2, Elmo do Abismo Rúnico=1")
    equal(search("t:reagente l:bando"),"Fio Ondulante=30, Micoflor=120")
    equal(search("lugar:guilda"),"Fio Ondulante=200, Pedra de Regresso=1")
    equal(search("l:equipado"),"Elmo do Abismo Rúnico=1")
    equal(search("e:tww tipo:reagente"),"Fio Ondulante=242, Micoflor=165")
    equal(search("exp:classic"),"Tecido de Linho=35, Tecido de Seda=60, Thunderfury, Lâmina Abençoada do Buscador de Ventos=1")
    -- Sem expansão: o jogo não informou; nunca inventado.
    equal(search("exp:nenhuma"),"Pedra de Regresso=1")
    -- prof: pela classe e subclasse (tecido é Alfaiataria; "tecelagem" é apelido); erva é Alquimia.
    equal(search("prof:tecelagem"),"Fio Ondulante=242, Tecido de Linho=35, Tecido de Seda=60")
    equal(search("prof:alquimia e:tww"),"Micoflor=165")
    -- nvl: comparações e faixas; req:.
    equal(search("nvl>620"),"Elmo do Abismo Rúnico=1")
    equal(search("nvl:600-639"),"Elmo do Abismo Rúnico=2, Elmo do Abismo Rúnico=1")
    equal(search("nvl:639-600 nvl<=619"),"Elmo do Abismo Rúnico=2")
    equal(search("req<70 tipo:equipamento"),"Thunderfury, Lâmina Abençoada do Buscador de Ventos=1")
    -- cat: categoria ou subcategoria do jogo, e categoria/subcategoria.
    equal(search("cat:erva"),"Micoflor=165")
    equal(search("cat:armadura/placa"),"Elmo do Abismo Rúnico=2, Elmo do Abismo Rúnico=1")
    -- vinc: vinculado no momento ou pelo tipo do item.
    equal(search("vinc:alma"),"Elmo do Abismo Rúnico=1, Pedra de Regresso=1, Thunderfury, Lâmina Abençoada do Buscador de Ventos=1")
    equal(search("vinc:boe"),"Elmo do Abismo Rúnico=2")
end)

test("filtros: E, OU, NÃO, parênteses e as perguntas de organizar",function()
    -- Espaço é E; "ou" e | são OU; - é NÃO; parênteses agrupam.
    equal(search("q:raro ou q:epico"),"Elmo do Abismo Rúnico=2, Elmo do Abismo Rúnico=1")
    equal(search("tecido | erva"),"Fio Ondulante=242, Micoflor=165, Tecido de Linho=35, Tecido de Seda=60")
    equal(search("tecido -seda"),"Fio Ondulante=242, Tecido de Linho=35")
    equal(search("(tecido ou erva) e:tww -l:guilda"),"Fio Ondulante=42, Micoflor=165")
    equal(search("-(q:comum ou q:pobre) t:reagente"),"Fio Ondulante=242")
    -- "Onde estão os reagentes de Alquimia de The War Within?"
    local _,rows=search("prof:alquimia exp:tww tipo:reagente")
    equal(#rows,1); equal(#rows[1].holders,3)
    -- "Equipamentos acima de 600 parados no banco" (pessoal ou Bando de Guerra).
    equal(search("tipo:equipamento nvl>600 (lugar:banco ou lugar:bando)"),"Elmo do Abismo Rúnico=2")
    -- "O que de Tecelagem está fora do banco do Bando de Guerra": total só das posses fora dele.
    equal(search("prof:tecelagem -lugar:bando"),"Fio Ondulante=212, Tecido de Linho=35, Tecido de Seda=60")
    -- Frase entre aspas.
    equal(search("\"de linho\""),"Tecido de Linho=35")
end)

test("filtros: itens sem dados entram quando chegarem e erros de sintaxe dão mensagem clara",function()
    local S=t.core().ItemSearch
    -- Item fora do cache: termo de item é desconhecido (não entra nem some); termo de lugar e de dono vale.
    local _,_,pending=search("tecido"); equal(pending,1)
    local names=search("@bronn"); assert(names:find("?=3",1,true),names)
    local _,rows=search("l:banco -q:pobre"); local pendingRow=false
    for _,r in ipairs(rows) do if r.item.pending then pendingRow=true end end
    equal(pendingRow,false)
    -- Erros: mensagem em pt-BR e posição, nunca erro de Lua.
    local cases={{"(tecido",'paren'},{"tecido)",'paren_extra'},{"()",'empty_group'},{"tecido ou",'or'},{"ou tecido",'or'},
        {"tecido -",'not'},{"q:roxo",'unknown_value'},{"nvl>abc",'number'},{"nvl>",'value'},{"q:",'value'},{"@",'who'},
        {"@ninguem",'who'},{"\"aberta",'quote'},{"nvl>600-639",'range'},{"lugar>banco",'op'}}
    for _,case in ipairs(cases) do
        local tree,err=S.Parse(case[1],VOCAB)
        equal(tree,nil,case[1]); equal(err.code,case[2],case[1]); assert(type(err.message)=="string" and #err.message>10,case[1])
    end
    local _,err=S.Parse("q:roxo",VOCAB); assert(err.message:find("comum",1,true),err.message)
    -- Busca vazia: tudo.
    equal(S.Parse("   ",VOCAB).kind,"all")
end)

test("filtros: ordenação, sugestões ao digitar e o painel sincronizado com o texto",function()
    local S=t.core().ItemSearch
    local _,rows=search("tecido ou erva")
    local function order(by) local list={}; for _,r in ipairs(S.Sort(rows,by)) do list[#list+1]=r.item.name end; return table.concat(list,"|") end
    equal(order("total"),"Fio Ondulante|Micoflor|Tecido de Seda|Tecido de Linho")
    equal(order("exp"):sub(1,13),"Fio Ondulante")
    equal(order("place"):match("[^|]+$"),"Tecido de Seda")
    local _,gear=search("tipo:equipamento")
    local list={}; for _,r in ipairs(S.Sort(gear,"ilvl")) do list[#list+1]=r.item.ilvl end
    equal(table.concat(list,","),"636,619,80")
    -- Sugestões (como o mockup): chave, valores e personagens.
    local function tokens(text) local out={}; for _,s in ipairs(S.Suggest(text,VOCAB)) do out[#out+1]=s.token end; return table.concat(out,",") end
    equal(tokens("@lu"),"@Lunaris")
    equal(tokens("tecido q:e"),"q:epico")
    equal(tokens("l:b"),"l:bolsas,l:reagentes,l:banco,l:bando,l:guilda")
    equal(tokens("prof:tec"),"prof:alfaiataria")
    equal(tokens("-exp:tw"),"-exp:tww")
    equal(tokens("nv"),"nvl:")
    equal(S.Apply("tecido q:e","q:epico"),"tecido q:epico "); equal(S.Apply("l","lugar:"),"lugar:")
    -- Painel: termos simples do nível de cima, ida e volta pelo texto.
    local facets=S.Facets(S.Parse("tecido q:raro -l:bando (q:epico ou q:raro) prof:alquimia",VOCAB))
    equal(facets.q.raro,true); equal(facets.q.epico,true); equal(facets["-lugar"].bando,true); equal(facets.prof.alquimia,true)
    equal(S.Toggle("tecido q:raro","q:raro"),"tecido"); equal(S.Toggle("tecido","l:banco"),"tecido l:banco")
    equal(S.Drop("tecido q:raro -q:epico @thal nvl>600","q"),"tecido @thal nvl>600"); equal(S.Drop("a @thal","who"),"a")
    -- Profissão e tipo pelo item.
    equal(S.Professions(9,6).alquimia,true); equal(S.Professions(19,10).esfolamento,true); equal(next(S.Professions(4,1)),nil)
    equal(S.Type({quality=0,classID=7}),"lixo"); equal(S.Type({quality=2,classID=15,subclassID=5}),"montaria")
    equal(S.Bind({bindType=8},{bound=true}),"bando"); equal(S.Bind({bindType=2},{}),"equipar"); equal(S.Bind({},{}),nil)
end)

-- 0.56.4: itens novos já vistos (Inventory/NewItemsSeen.lua): texto compacto em ordem, limites e poda.
test("itens vistos: conjunto compacto, limites e poda",function()
    local N=t.core().NewItemsSeen
    local set,count=N.Decode("0-1-BBB;0-1-AAA;;0-1-AAA;com espaço;"..string.rep("x",N.MAX_KEY+1)..";Litem:2589@0:3")
    equal(count,3); equal(set["0-1-AAA"],true); equal(set["com espaço"],nil)
    local text,n=N.Encode(set)
    equal(text,"0-1-AAA;0-1-BBB;Litem:2589@0:3"); equal(n,3)
    -- A ordem não depende da ordem de inserção: a gravação só muda com mudança real.
    equal(N.Encode(N.Decode("Litem:2589@0:3;0-1-BBB;0-1-AAA")),text)
    equal(N.Prune(set,{["0-1-BBB"]=true,["0-1-ZZZ"]=true}),2)
    equal(N.Encode(set),"0-1-BBB"); equal(N.Count(set),1)
    -- Acima de MAX_KEYS, o resto sai na leitura.
    local many={}
    for i=1,N.MAX_KEYS+10 do many[#many+1]=string.format("k%04d",i) end
    local _,limited=N.Decode(table.concat(many,";"))
    equal(limited,N.MAX_KEYS)
    equal(N.Valid("a;b"),false); equal(N.Valid(""),false); equal(N.Valid(12),false)
    local _,none=N.Decode(nil); equal(none,0)
end)

test("itens vistos: campo newSeen do personagem, validado ao abrir e medido",function()
    local h,root,A=store()
    equal(h.NewSeen("G-1"),""); equal(h.NewSeenBytes(),0)
    equal(h.SetNewSeen("G-1","0-1-AAA;0-1-BBB"),true)
    equal(h.NewSeen("G-1"),"0-1-AAA;0-1-BBB"); equal(h.NewSeenBytes(),15)
    -- Personagem sem registro, texto grande demais ou de outro tipo: nada é gravado.
    equal(h.SetNewSeen("G-9","x"),false); equal(h.NewSeen("G-9"),"")
    equal(h.SetNewSeen("G-1",string.rep("x",A.MAX_NEW_SEEN+1)),false); equal(h.SetNewSeen("G-1",5),false)
    equal(h.NewSeen("G-1"),"0-1-AAA;0-1-BBB")
    -- "" apaga o campo.
    equal(h.SetNewSeen("G-1",""),true); equal(root.chars["G-1"].newSeen,nil)
    -- Ao abrir: texto válido fica; valor de outro tipo ou grande demais sai.
    root.chars["G-1"].newSeen="0-1-AAA"; root.chars["G-2"].newSeen={}; root.chars["G-3"].newSeen=string.rep("y",A.MAX_NEW_SEEN+1)
    local h2=A.Open(root)
    equal(h2.NewSeen("G-1"),"0-1-AAA"); equal(h2.NewSeen("G-2"),""); equal(h2.NewSeen("G-3"),"")
end)
