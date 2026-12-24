local t=...
local equal=t.equal
-- 0.59.0: abas Histórias e Conta da janela Missões (Integration/QuestStories.lua e Integration/QuestWindow.lua).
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
local function storyScene(w,h)
    local s,U,Q,e=t.configuration.questScene(w,h)
    local F=s.n.SelfTestFixtures
    U.UseFixture(F.AccountQuests())
    return s,U,s.n.QuestStories,e,F
end
local function find(controls,needle)
    for _,b in ipairs(controls or {}) do
        if b:IsShown() and b.description and b.description:find(needle,1,true) then return b end
    end
end

t.test("histórias: missões concluídas em texto compacto; texto inválido é recusado com o motivo",function()
    local s=t.configuration.questScene()
    local H=s.n.QuestStories
    local text=H.EncodeIDs({[12516]=true,[12517]=true,[13001]=true,[5]=false,[-1]=true,[1.5]=true})
    local set=assert(H.DecodeIDs(text))
    local n=0; for _ in pairs(set) do n=n+1 end
    equal(n,3); assert(set[12516] and set[12517] and set[13001])
    equal(H.EncodeIDs({}),"")
    equal(next(assert(H.DecodeIDs(""))),nil)
    for _,bad in ipairs({"!","z","0",12}) do
        local value,why=H.DecodeIDs(bad)
        equal(value,nil); assert(type(why)=="string" and why:find("^story_"),"sem motivo: "..tostring(bad))
    end
    -- Tamanho: 60 personagens, 3000 missões acompanhadas, 1000 concluídas por personagem (ID entre 10000 e 90000).
    local seed=7
    local function random(n) seed=(seed*1103515245+12345)%2147483648; return seed%n end
    local pool={}
    for i=1,3000 do pool[i]=10000+random(80000) end
    local root={chars={}}
    for c=1,60 do
        local done={}
        for _=1,1000 do done[pool[random(3000)+1]]=true end
        root.chars["g"..c]={storyDone=H.EncodeIDs(done)}
    end
    local bytes=H.Size(root)
    t.configuration.storyBytes=bytes
    assert(bytes<60*2400,"texto grande demais: "..bytes)
end)

t.test("histórias: conquistas de missão e metas entram; meta sem história sai; quem assina é avisado",function()
    local s=t.configuration.questScene()
    local e,A=s.r.env,s.n.Achievements
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Lua",faction="Alliance"},1)
    s.n.AccountInventoryAPI.Me=function() return {guid="a"} end
    e.bit=bit; e.ACHIEVEMENT_FLAGS_ACCOUNT=131072
    e.GetCategoryList=function() return {96} end
    e.GetCategoryInfo=function() return "Missões",-1 end
    e.GetCategoryNumAchievements=function() return 4 end
    -- 1: história com duas missões e um capítulo sem missão; 2: meta de 1; 3: meta de conquista comum; 4: comum.
    e.GetAchievementInfo=function(cat,i)
        local id=i or cat
        return id,"Conquista "..id,10,false,nil,nil,nil,"Texto",131072,123,"",false,false,"",false
    end
    local criteria={[1]={{"Capítulo A",27,true,1,1,12516},{"Capítulo B",27,false,0,1,12730},{"Facção",0,true,1,1,0}},
        [2]={{"Primeira",8,false,0,1,1},{"Outra",0,true,1,1,0}},[3]={{"Comum",8,false,0,1,4}},[4]={{"Vitórias",1,false,3,10,0}}}
    e.GetAchievementNumCriteria=function(id) return #criteria[id] end
    e.GetAchievementCriteriaInfo=function(id,i)
        local c=criteria[id][i]
        return c[1],c[2],c[3],c[4],c[5],nil,nil,c[6]
    end
    e.C_AchievementInfo={GetRewardItemID=function() end}
    e.InCombatLockdown=function() return false end
    local clock=0
    e.debugprofilestop=function() clock=clock+.1; return clock end
    local queue,handler={}
    e.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
    s.n.DiagnosticAPI.Record=function(_,_,info) error(info.message) end
    local heard=0
    A.Subscribe(function() heard=heard+1 end)
    assert(not pcall(A.Subscribe,"x"),"assinatura sem função aceita")
    A.Initialize(db); handler(nil,"PLAYER_ENTERING_WORLD")
    while #queue>0 do table.remove(queue,1)() end
    equal(heard,1)
    local ids={}
    for _,m in ipairs(A.stories) do ids[#ids+1]=m.achievement end
    equal(table.concat(ids,","),"1,2")
    local story=A.stories[1]
    equal(story.chapters[1].quest,12516); equal(story.chapters[3],nil)
    equal(A.questLinks[12730],1)
    assert(A.stories[2].storyMeta,"meta da história não marcada")
    -- Releitura do progresso (CRITERIA_UPDATE) mantém a meta e não traz a comum de volta.
    criteria[2][1][3]=true
    handler(nil,"CRITERIA_UPDATE")
    while #queue>0 do table.remove(queue,1)() end
    ids={}
    for _,m in ipairs(A.stories) do ids[#ids+1]=m.achievement end
    equal(table.concat(ids,","),"1,2"); equal(heard,2)
    equal(A.StoryProgress(A.stories[2]).values[1],1)
    -- Modelo pela conta: três capítulos (o da facção conta), dois concluídos na conta.
    local model=s.n.QuestStories.Model(s.n.QuestStories.FromAccount(A.stories,{},{},A.StoryProgress,function() end))
    local sum=s.n.QuestStories.Summary(model,model.byKey.a1)
    equal(sum.have,2); equal(sum.total,3)
    equal(s.n.QuestStories.Chapter(model,model.byKey.a1.chapters[3]).sub,"Capítulo sem missão ligada · concluído na conta")
end)

t.test("histórias: missões concluídas gravadas ao entrar e na entrega; quem não entrou fica sem registro",function()
    local s=t.configuration.questScene()
    local e,H,A=s.r.env,s.n.QuestStories,s.n.Achievements
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Lua",class="DRUID"},1)
    db.SetCharacter("b",{name="Sol",class="MAGE"},1)
    s.n.AccountInventoryAPI.Me=function() return {guid="a"} end
    A.questLinks={[100]=1,[200]=1,[300]=1}
    local listeners={}
    A.Subscribe=function(fn) listeners[#listeners+1]=fn end
    local completed={[100]=true,[999]=true}
    local asked={}
    e.C_QuestLog={IsQuestFlaggedCompleted=function(id) asked[#asked+1]=id; return completed[id]==true end,
        Decode=nil}
    local queue,handler={}
    e.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    e.InCombatLockdown=function() return false end
    local clock=0
    e.debugprofilestop=function() clock=clock+.5; return clock end
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
    local reloads=0
    s.n.QuestWindow.Reload=function() reloads=reloads+1 end
    H.Initialize(db)
    for _,fn in ipairs(listeners) do fn() end
    while #queue>0 do table.remove(queue,1)() end
    equal(#asked,3,"perguntou por missões fora das histórias")
    local char=db.Root().chars.a
    equal(char.storyDone,H.EncodeIDs({[100]=true}))
    equal(db.Root().chars.b.storyDone,nil)
    assert(reloads>=1)
    -- Nova varredura só quando a lista de missões das histórias muda.
    for _,fn in ipairs(listeners) do fn() end
    equal(#asked,3)
    -- Missão entregue na sessão: entra sem nova varredura; missão fora das histórias é ignorada.
    handler(nil,"QUEST_TURNED_IN",200)
    handler(nil,"QUEST_TURNED_IN",999)
    equal(char.storyDone,H.EncodeIDs({[100]=true,[200]=true}))
    -- Modelo: Lua registrada (200 concluída, 300 não iniciada); Sol sem registro.
    local input=H.Input()
    local byName={}
    for _,c in ipairs(input.chars) do byName[c.name]=c end
    equal(byName.Lua.registered,true); equal(byName.Sol.registered,false)
    equal(H.Cell(byName.Lua,200),"done"); equal(H.Cell(byName.Lua,300),"none"); equal(H.Cell(byName.Sol,300),"unknown")
    -- Texto inválido gravado: o personagem volta a sem registro e o motivo vai para o diagnóstico.
    local records={}
    s.n.DiagnosticAPI.Record=function(_,code,info) records[#records+1]=code..":"..tostring(info.message) end
    db.Root().chars.b.storyDone="!"
    equal(H.Done("b","!"),nil)
    equal(records[1],"story_decode_failed:story_digit")
    -- Base aberta de novo: tipo errado sai (fronteira do SavedVariables).
    local saved={schemaVersion=1,chars={x={name="X",storyDone=12},y={name="Y",storyDone=""}}}
    s.n.AccountInventory.Open(saved)
    equal(saved.chars.x.storyDone,nil); equal(saved.chars.y.storyDone,"")
end)

t.test("histórias: modelo do mockup, capítulos, filtros, busca e tabela da conta",function()
    local s,U,H,e,F=storyScene()
    local data=F.AccountQuests()
    local model=H.Model(data.stories)
    local rows,counts=H.StoryRows(model,"",1)
    equal(#rows,5); equal(rows[1].name,"O Império de Zul'Drak")
    equal(rows[1].summary.have,6); equal(rows[1].summary.total,8); equal(rows[1].summary.unit,"capítulos")
    equal(rows[5].summary.unit,"conquistas")
    equal(counts[1],5); equal(counts[2]+counts[3],5)
    local zul=model.byKey.a36
    equal(H.Chapter(model,zul.chapters[1]).sub,"“Colhendo bons frutos” · Concluída por Lunaris")
    local seventh=H.Chapter(model,zul.chapters[7])
    equal(seventh.state,"log"); equal(seventh.open.name,"Seraphine"); equal(seventh.open.quest,12919)
    equal(seventh.sub,"“Vingança do Rei da Tempestade” · No registro de Seraphine · 41%")
    -- Busca sem acento e exclusão; filtro de situação.
    -- A meta (Historiador de Nortúndria) tem o capítulo "O império de Zul'Drak".
    equal(#H.StoryRows(model,"zul drak",1),2)
    equal(#H.StoryRows(model,"vinganca",1),1)
    equal(#H.StoryRows(model,"-zul",1),3)
    local _,_,err=H.StoryRows(model,"(",1)
    assert(err==nil or err.message,"erro de busca sem mensagem")
    -- Conta: só histórias de missões (a meta fica fora), cabeçalho por história e a casa de cada personagem.
    local lines,acc,total=H.AccountRows(model,"",1)
    equal(lines[1].kind,"section"); equal(lines[1].have,6); equal(lines[1].total,8)
    equal(total,8+11-1+6+9-1)
    local pending=select(3,H.AccountRows(model,"",2))
    equal(pending,acc[2])
    local inLog=select(3,H.AccountRows(model,"",3))
    equal(inLog,acc[3]); assert(inLog>=6)
    equal(select(3,H.AccountRows(model,"zona:nortundria pa'troll",1)),1)
    equal(select(3,H.AccountRows(model,"zona:azsuna",1)),0)
    -- Sem registro x não iniciada: Brontus sem registro mostra "—" e entra no texto do capítulo.
    local unregistered=H.Model(F.AccountStories(data,{Brontus=true}))
    local brontus,mirabel
    for _,c in ipairs(unregistered.chars) do if c.name=="Brontus" then brontus=c elseif c.name=="Mirabel" then mirabel=c end end
    equal(H.Cell(brontus,12546),"unknown"); equal(H.Cell(mirabel,12546),"none")
    local aldur=H.Chapter(unregistered,unregistered.byKey.a40.chapters[2])
    assert(aldur.sub:find("sem registro: Brontus",1,true),aldur.sub)
end)

t.test("missões: abas Histórias e Conta com o mockup, permanência, Alt+clique, Abrir, Conquistas e estado lembrado",function()
    local s,U,H,e=storyScene(3440,1440)
    local timers,new=fakeTimers()
    local timer=e.C_Timer
    e.C_Timer={NewTimer=new,After=timer and timer.After}
    local alt=false
    e.IsAltKeyDown=function() return alt end
    assert(U.Toggle(true))
    U.SetTab(2)
    local v=U.Surface()
    equal(v.tab,2); equal(v.storyKey,"a36"); equal(#v.rows,5)
    for _,region in ipairs(v.regions) do assert(region.visible,"região invisível: "..region.name) end
    -- Linhas sem estrela; o painel mostra a linha do tempo de Zul'Drak.
    local first=find(v.controls,"O Império de Zul'Drak")
    assert(first and first.row and not first.accountStar,"linha da história com rastreio")
    assert(find(v.controls,"Concluída por Lunaris"),"capítulo concluído ausente")
    -- Os capítulos com missão no registro (7 e 8) podem estar na segunda página da linha do tempo.
    local function opener()
        local surface=U.Surface()
        local button=find(surface.controls,"Abrir")
        if not button and (surface.chapterPages or 1)>1 then
            local more=find(surface.controls,"Capítulos 1/")
            more.scripts.OnClick(more)
            button=find(U.Surface().controls,"Abrir")
        end
        return button
    end
    local open=opener()
    assert(open,"Abrir ausente")
    -- Permanência: passar sobre outra história não troca; parar troca.
    local picks=find(v.controls,"Bacia adentro")
    picks.scripts.OnEnter(picks)
    equal(U.Surface().storyKey,"a36","trocou antes do tempo")
    picks.scripts.OnLeave(picks); equal(timers[#timers].cancelled,true)
    picks=find(U.Surface().controls,"Bacia adentro")
    picks.scripts.OnEnter(picks); timers[#timers].callback()
    equal(U.Surface().storyKey,"a39")
    -- Alt+clique fixa; outra história com o mouse parado ou clicada não troca; Alt+clique de novo solta.
    alt=true; find(U.Surface().controls,"Bacia adentro").scripts.OnClick(find(U.Surface().controls,"Bacia adentro")); alt=false
    equal(U.Surface().pinned,"a39")
    local count=#timers
    local other=find(U.Surface().controls,"O Império de Zul'Drak")
    other.scripts.OnEnter(other); equal(#timers,count,"temporizador com história fixada"); other.scripts.OnLeave(other)
    other.scripts.OnClick(other); equal(U.Surface().storyKey,"a39","fixada trocou")
    alt=true; local pinned=find(U.Surface().controls,"Bacia adentro"); pinned.scripts.OnClick(pinned); alt=false
    equal(U.Surface().pinned,nil)
    other=find(U.Surface().controls,"O Império de Zul'Drak"); other.scripts.OnClick(other)
    equal(U.Surface().storyKey,"a36")
    -- Abrir: Registro com a missão de Seraphine escolhida.
    open=opener()
    open.scripts.OnClick(open)
    v=U.Surface()
    equal(v.tab,1)
    equal(v.rows[v.selected].id,12919)
    -- Meta: Capítulos leva à história.
    U.SetTab(2)
    local meta=find(U.Surface().controls,"Historiador de Nortúndria"); meta.scripts.OnClick(meta)
    equal(U.Surface().storyKey,"a41")
    local chapters
    for _,b in ipairs(U.Surface().controls) do if b:IsShown() and b.description=="Capítulos" then chapters=b; break end end
    assert(chapters,"Capítulos da meta ausente")
    chapters.scripts.OnClick(chapters)
    equal(U.Surface().storyKey,"a36")
    -- Ver em Conquistas (exemplo: só anuncia; nos dados reais abre Coleções › Conquistas na conquista).
    local opened
    s.n.QuestRegister.Open=function(link) opened=link; return true end
    assert(find(U.Surface().controls,"Ver em Conquistas"))
    -- Conta: tabela com cabeçalho fixo e lista virtual; a casa de porcentagem abre o Registro.
    U.SetTab(3)
    v=U.Surface()
    equal(v.tab,3); assert(#v.rows>v.visible,"a tabela coube inteira; a rolagem não é exercida")
    local header=find(v.controls,"Lunaris · Exemplo\nDruida · 5 de 35 missões no registro")
    assert(header,"cabeçalho do personagem ausente")
    local top=header.GetTop and header:GetTop() or nil
    U.Scroll(6)
    v=U.Surface()
    equal(v.offset,6)
    local again=find(v.controls,"Lunaris · Exemplo\nDruida · 5 de 35 missões no registro")
    assert(again,"cabeçalho sumiu ao rolar")
    if top then equal(again:GetTop(),top,"cabeçalho não ficou fixo") end
    U.Scroll(-100); equal(U.Surface().offset,0)
    U.Scroll(1000); v=U.Surface(); equal(v.offset,#v.rows-v.visible)
    U.Scroll(-1000)
    local cellLog=find(U.Surface().controls,"Seraphine: 41% · abrir no registro")
    assert(cellLog,"casa de porcentagem ausente")
    assert(find(U.Surface().controls,"Lunaris: concluída"))
    assert(find(U.Surface().controls,"Brontus: não iniciada"))
    cellLog.scripts.OnClick(cellLog)
    v=U.Surface(); equal(v.tab,1); equal(v.rows[v.selected].id,12919)
    -- Estado lembrado: aba, filtro e busca de cada aba e a história escolhida.
    U.SetTab(2)
    U.Query("bacia")
    U.SetTab(3)
    local chip=find(U.Surface().controls,"Em algum registro"); chip.scripts.OnClick(chip)
    assert(U.Toggle(false))
    local text=s.settings.Read("winState")
    assert(text:find("qlog:",1,true) and text:find("cSt=n3",1,true) and text:find("hQ=sbacia",1,true),text)
    s.n.Window.ForgetRecall("qlog")
    U.UseFixture(s.n.SelfTestFixtures.AccountQuests())
    assert(U.Toggle(true))
    v=U.Surface()
    equal(v.tab,3); equal(v.accountStatus,3)
    U.SetTab(2)
    v=U.Surface(); equal(v.query,"bacia"); equal(v.storyKey,"a39")
    U.Toggle(false)
end)

t.test("missões: Histórias e Conta na escala única, sem redesenho parado e sem pergaminho",function()
    for _,size in ipairs({85,130}) do
        local s,U=storyScene(1920,1080)
        assert(s.settings.Set("textSize",size))
        assert(U.Toggle(true))
        for _,tab in ipairs({2,3}) do
            U.SetTab(tab)
            local v=U.Surface()
            local before=v.renders
            for _=1,3 do s.r.drain() end
            equal(U.Surface().renders,before,"redesenho parado na aba "..tab)
            local win=s.n.Window.Isolate(v.frame)
            local fonts,cards=s.n.Window.AccountAudit(win)
            assert(fonts,"fonte fora da escala na aba "..tab.." com texto "..size)
            assert(cards,"cartões sem pintura na aba "..tab)
            local blank=t.configuration.questUnpainted(v.controls)
            equal(#blank,0,table.concat(blank,"; "))
            for _,b in ipairs(v.controls) do
                if b:IsShown() and b.description then assert(not b.description:find("[Pp]ergaminho"),"pergaminho: "..b.description) end
            end
        end
        U.Toggle(false)
    end
end)

-- 0.59.1 (regra de legibilidade; a 0.59.0 cortava "Lun…", "Thal…" na aba Conta): cada coluna mostra o nome inteiro nos
-- três tamanhos; quando não cabem todos, a paginação de colunas leva os outros para a próxima página; a dica tem nome,
-- reino e classe. A auditoria de estrutura exige as peças de cada aba (sem estrela e rastreio em Histórias e Conta).
t.test("missões: nomes inteiros nas colunas da Conta, páginas de personagens, dica e estrutura por aba",function()
    local paged,mockupOne=false,false
    for _,case in ipairs({{3440,1440,85},{3440,1440,100},{3440,1440,130},{1280,720,130}}) do
        local s,U=storyScene(case[1],case[2])
        assert(s.settings.Set("textSize",case[3]))
        assert(U.Toggle(true))
        U.SetTab(3)
        local v=U.Surface()
        local seen,pages={},v.colPages
        assert(pages and pages>=1,"páginas de personagens ausentes")
        if pages>1 then paged=true end
        -- Composição do mockup (3440×1440, texto 100%): os seis personagens numa página só.
        if case[1]==3440 and case[3]==100 then mockupOne=pages==1 end
        for page=1,pages do
            local heads=0
            for _,b in ipairs(U.Surface().controls) do
                if b:IsShown() and b.personHeader then
                    heads=heads+1
                    equal(b.label:GetText(),b.fullName,"nome cortado ("..case[1].."×"..case[2]..", "..case[3].."%)")
                    assert(b.label:GetUnboundedStringWidth()<=b.label:GetWidth()+.5,
                        string.format("%s não cabe: %.1f de %.1f (%d%%)",b.fullName,b.label:GetUnboundedStringWidth(),b.label:GetWidth(),case[3]))
                    assert(b.description:find("^"..b.fullName.." · Exemplo\n%S+.- · %d+ de 35 missões no registro"),"dica: "..b.description)
                    seen[b.fullName]=(seen[b.fullName] or 0)+1
                end
            end
            assert(heads>0,"página sem personagens")
            if page<pages then
                local more
                for _,b in ipairs(U.Surface().controls) do
                    if b:IsShown() and b.description and b.description:find("^Personagens %d+/%d+") then more=b end
                end
                assert(more,"botão Personagens › ausente com "..pages.." páginas"); more.scripts.OnClick(more)
            end
        end
        -- Todos os seis aparecem exatamente uma vez entre as páginas.
        local count=0
        for _,name in ipairs({"Lunaris","Thalyss","Seraphine","Kaelthar","Mirabel","Brontus"}) do
            equal(seen[name],1,"personagem "..name.." em "..tostring(seen[name]).." páginas"); count=count+1
        end
        equal(count,6)
        -- Estrutura por aba: Conta e Histórias passam sem estrela nem rastreio; o Registro continua exigindo.
        for _,tab in ipairs({3,2,1}) do
            U.SetTab(tab)
            local win=s.n.Window.Isolate(U.Surface().frame)
            local ok,why=s.n.Window.Audit(win)
            assert(ok,"estrutura da aba "..tab..": "..tostring(why))
        end
        U.Toggle(false)
    end
    assert(paged,"nenhum caso exerceu a paginação de personagens")
    assert(mockupOne,"na composição do mockup os seis personagens deveriam caber numa página")
end)
