-- Validação automatizada (0.15.0): regras de geometria compartilhadas, relatório do autoteste,
-- dados de exemplo e o comando /nerdwow autoteste no cliente simulado. O autoteste real só é
-- confirmado no Retail; aqui se prova o contrato: limites, interrupção, restauração e nenhuma
-- escrita no diário.
local t=...
local test,equal,core,client,serialize,roundtrip=t.test,t.equal,t.core,t.client,t.serialize,t.roundtrip

local function rect(left,bottom,width,height) return {left=left,bottom=bottom,width=width,height=height} end
local SCREEN=rect(0,0,1280,720)
test("desempenho: CPU isolada, temporizador, evento e dez segundos",function()
    local n=core()
    local cpu,now,frames,combat=0,0,0,false
    local env=setmetatable({},{__index=_G})
    env._G=env
    env.debugprofilestop=function() return cpu end
    env.GetTimePreciseSec=function() return now end
    env.InCombatLockdown=function() return combat end
    n.SelfTestAPI={Running=function() return false end}
    env.Enum={AddOnProfilerMetric={LastTime=3}}
    env.C_AddOnProfiler={GetAddOnMetric=function(name,metric)
        equal(name,"NerdWow"); equal(metric,3)
        frames=frames+1
        return .15
    end}
    local f={Show=function() end,Hide=function() end,IsVisible=function() return true end,
        GetScript=function(self) return self.update end,SetScript=function(self,_,cb) self.update=cb end}
    env.CreateFrame=function() return f end
    t.loadModule("Integration/Performance.lua",n,env)
    local P=n.Performance
    local cb=P.Wrap("A.OnEvent",function(_,event,v) cpu=cpu+v; return nil,event end)
    local pending
    P.Timer("B.After",function(_,fn) pending=fn end,.2,function() cpu=cpu+.5 end)
    local session=P.Begin()
    local a,b=cb(nil,"TEST",.125)
    equal(a,nil); equal(b,"TEST")
    cb(nil,"TEST",.375); pending()
    local rows,active=P.Stop(session)
    equal(#active,1); equal(#rows,2)
    equal(rows[1][1],"A.OnEvent.TEST"); equal(rows[1][2],2)
    equal(rows[1][3],250); equal(rows[1][4],375); equal(rows[1][5],500)
    local messages={}
    local function say(value) messages[#messages+1]=value end
    P.Command(say)
    f.update()
    for i=1,10 do
        assert(P.Busy())
        now=i; cb(nil,"TEST",.01); f.update()
    end
    assert(not P.Busy() and not f.update)
    equal(frames,10)
    assert(messages[2]:find("dentro do orçamento") and messages[3]:find("A.OnEvent.TEST",1,true))
    assert(messages[1]:find("ANÁLISE DE IMPACTO") and messages[2]:find("observado") and table.concat(messages,"\n"):find("Instrumentação"))
    env.C_AddOnProfiler.GetAddOnMetric=function() return .546 end
    messages={}
    P.Command(say); f.update(); now=now+10; f.update()
    assert(messages[2]:find("0.546",1,true) and messages[2]:find("REPROVADO") and not P.Busy())
    P.Command(say); combat=true; f.update()
    assert(not P.Busy() and messages[#messages]:find("combate"))
end)
test("autoteste: reserva o carimbo antes de confirmar o print",function()
    local h=assert(core().SelfTest.Open(nil))
    local w=h.Begin({})
    w.Shot({stamp="122326_225959",at=1,outcome="timeout"})
    equal(h.Latest().shots[1].outcome,"timeout")
    w.ConfirmShot("ok","122326_230000")
    equal(h.Latest().shots[1].confirmed,"122326_230000")
    equal(h.Latest().shots[1].outcome,"ok")
end)
test("autoteste: orçamento FPS/CPU e linha compacta de desempenho",function()
    local S=core().SelfTest
    local fps,cpu,motion=S.PerformanceBudget(85,100,.2,2,0)
    equal(fps,true); equal(cpu,true); equal(motion,true)
    fps,cpu,motion=S.PerformanceBudget(84,100,.1,2.1,1)
    equal(fps,false); equal(cpu,false); equal(motion,false)
    fps,cpu=S.PerformanceBudget(100,nil,nil,nil,0)
    equal(fps,true); equal(cpu,nil)
    local h=assert(S.Open(nil))
    local writer=assert(h.Begin({version="0.54.0"}))
    assert(writer.Performance("base",{8532.1,8000,-1,-1,0,0,0,0,0,0,210,0},{{"acoes",3,15,35}}))
    equal(h.Latest().modules.base[1][3],15)
    equal(writer.Performance("inválida",{0}),false)
    local row=h.Latest().perf[1]
    equal(#row,13); equal(row[1],"base"); equal(row[2],8532); equal(row[4],-1)
    for i=2,S.MAX_PERFORMANCE do
        assert(writer.Performance("medição_"..i,{8532,8000,-1,-1,0,0,0,0,0,0,210,0}))
    end
    equal(#h.Latest().perf,S.MAX_PERFORMANCE)
    local accepted,reason=writer.Performance("excedente",{8532,8000,-1,-1,0,0,0,0,0,0,210,0})
    equal(accepted,false); assert(reason:find("limite",1,true))
end)
local function checks(failures)
    local list={}
    for _,failure in ipairs(failures) do list[#list+1]=failure.check end
    table.sort(list); return table.concat(list,",")
end

test("LayoutCheck: largura de texto com margem de arredondamento",function()
    local L=core().LayoutCheck
    equal(L.Margin(100),1); equal(L.Margin(10),.5); equal(L.Margin(0/0),.5)
    local within={name="a",kind="text",rect=rect(10,10,100,20),natural=101,wrap=false}
    equal(#assert(L.Evaluate({within},{screen=SCREEN})),0)
    local over={name="b",kind="text",rect=rect(10,10,100,20),natural=101.5,wrap=false}
    local found=assert(L.Evaluate({over},{screen=SCREEN}))
    equal(checks(found),"text_overflow"); equal(found[1].region,"b"); equal(found[1].detail,"texto 101.5 > caixa 100.0")
    -- Texto com quebra não estoura largura; truncamento é informado pelo coletor.
    equal(#assert(L.Evaluate({{name="c",kind="text",rect=rect(10,10,100,20),natural=400,wrap=true}},{screen=SCREEN})),0)
    equal(checks(assert(L.Evaluate({{name="d",kind="text",rect=rect(10,10,100,20),wrap=true,truncated=true}},{screen=SCREEN}))),"text_truncated")
end)

test("LayoutCheck: tela, pergaminho, recorte e decoração",function()
    local L=core().LayoutCheck
    local paper=rect(100,100,300,400)
    local found=assert(L.Evaluate({
        {name="fora",kind="control",rect=rect(-3,10,50,20)},
        {name="borda",kind="text",rect=rect(1279.6,10,.4,10)},
        {name="papel",kind="text",rect=rect(95,150,50,20),paper=true},
        {name="vareta",kind="decor",rect=rect(90,90,320,420),paper=true},
        {name="rolado",kind="text",rect=rect(110,600,50,20),paper=true,clip=rect(100,100,300,400)},
        {name="meio",kind="text",rect=rect(110,480,50,40),paper=true,clip=rect(100,100,300,400)},
    },{screen=SCREEN,paper=paper}))
    equal(checks(found),"off_paper,off_screen")
    equal(found[1].region,"fora"); equal(found[1].detail,"esquerda +3.0")
    equal(found[2].region,"papel"); equal(found[2].detail,"esquerda +5.0")
    local _,code=L.Evaluate(nil,{screen=SCREEN}); equal(code,"invalid_layout_input")
    _,code=L.Evaluate({},{screen={left=0}}); equal(code,"invalid_layout_input")
    -- Registros malformados são ignorados, não derrubam a avaliação.
    equal(#assert(L.Evaluate({false,{kind="text",rect={left=0/0,bottom=0,width=1,height=1}}},{screen=SCREEN})),0)
end)

test("LayoutCheck: sobreposição compara a área desenhada, não a caixa",function()
    local L=core().LayoutCheck
    local box=rect(100,100,40,20)
    local ink=L.Ink(box,10,14)
    equal(ink.left,115); equal(ink.bottom,103); equal(ink.width,10); equal(ink.height,14)
    ink=L.Ink(box,10,14,"LEFT","TOP"); equal(ink.left,100); equal(ink.bottom,106)
    ink=L.Ink(box,10,14,"RIGHT","BOTTOM"); equal(ink.left,130); equal(ink.bottom,100)
    ink=L.Ink(box,999,999); equal(ink.width,40); equal(ink.height,20)
    equal(L.Ink({left=0/0},1,1),nil)
    -- Número da escolha (centro, acima) e quantidade (direita, embaixo) no mesmo ícone: caixas
    -- se cruzam, glifos não.
    local number,quantity=rect(100,116,19,21),rect(100,102,22,21)
    local records={
        {name="numero",kind="text",rect=number,ink=L.Ink(number,7.5,13,"CENTER","MIDDLE")},
        {name="quantidade",kind="text",rect=quantity,ink=L.Ink(quantity,6,13,"RIGHT","MIDDLE")},
    }
    equal(#assert(L.Evaluate(records,{screen=SCREEN})),0)
    records[1].ink,records[2].ink=nil,nil
    local found=assert(L.Evaluate(records,{screen=SCREEN}))
    equal(checks(found),"overlap"); equal(found[1].region,"numero"); equal(found[1].detail,'sobre quantidade (19.0×7.0)')
    -- Encostar na borda (até 1 unidade) não é sobreposição.
    equal(#assert(L.Evaluate({{name="x",kind="text",rect=rect(0,0,50,20)},{name="y",kind="text",rect=rect(49.5,0,50,20)}},{screen=SCREEN})),0)
end)

test("LayoutCheck: rótulo legível e limitado em UTF-8",function()
    local L=core().LayoutCheck
    equal(L.Label("texto","|cffff0000Vermelho|r"),'texto "Vermelho"')
    equal(L.Label("texto","3|TInterface\\MoneyFrame\\UI-GoldIcon:0|t"),'texto "3[ícone]"')
    equal(L.Label("botão",nil),"botão"); equal(L.Label(nil,"  "),"região")
    local label=L.Label("texto",string.rep("á",40))
    local inner=label:match('^texto "(.*)"$')
    assert(inner:sub(-3)=="…","corte com reticências")
    assert(#inner-3<=L.MAX_LABEL); equal((inner:sub(1,-4):gsub("á","")),"")
end)

test("relatório do autoteste: escala de referência, escala dos prints e guarda da escala do jogador",function()
    local S=core().SelfTest
    equal(S.REFERENCE_UI_SCALE,"0.64"); equal(S.REFERENCE_SCREEN.width,3440); equal(S.REFERENCE_INTERFACE_SCALE,80)
    equal(S.REFERENCE_SIZES["bolsas_por_bolsa/100"][1],1990); equal(S.REFERENCE_SIZES["organizador_aba/100"][2],853)
    equal(S.InterfaceScale(80.2),80); equal(S.InterfaceScale(200),nil)
    equal(S.Scale(.639999),.64); equal(S.Scale(0),nil); equal(S.Scale(5),nil); equal(S.Scale("x"),nil)
    equal(S.CleanUiScale({useUiScale="2",uiScale="0.7"}),nil); equal(S.CleanUiScale({useUiScale="1",uiScale="abc"}),nil)
    equal(S.CleanUiScale({useUiScale="0",uiScale="0.8",interfaceScale=200}),nil)
    equal(S.CleanUiScale({useUiScale="0",uiScale="0.8"}).interfaceScale,nil)
    local store,root=S.Open(nil)
    local w=store.Begin({}); w.ShotScale(.64,"applied",nil,80)
    w.Shot({scene="a",outcome="ok",uiScale=.64,interfaceScale=80}); w.Shot({scene="b",outcome="ok",uiScale=.7111,interfaceScale=100})
    local run=root.runs[1]
    equal(run.shotScale,.64); equal(run.scaleControl,"applied"); equal(run.shots[1].uiScale,nil); equal(run.shots[2].uiScale,.7111)
    equal(run.shotInterfaceScale,80); equal(run.shots[1].interfaceScale,nil); equal(run.shots[2].interfaceScale,100)
    w.ShotScale(.64,"applied",61.54); equal(run.hudBar,61.5); w.ShotScale(.64,"applied",0/0); equal(run.hudBar,nil)
    -- Guarda: o primeiro original fica; uma guarda ilegível é substituída; a devolução anota a execução.
    equal(store.HoldUiScale({useUiScale="0",uiScale="0.8",interfaceScale=115}),true)
    equal(store.HoldUiScale({useUiScale="1",uiScale="0.64",interfaceScale=100}),false)
    equal(store.HeldUiScale().uiScale,"0.8")
    store.ReleaseUiScale("restored"); equal(root.uiScaleRestore,nil); equal(run.uiScaleRestored,"restored")
    root.uiScaleRestore={useUiScale="x"}; equal(store.HeldUiScale(),nil)
    equal(store.HoldUiScale({useUiScale="1",uiScale="0.9"}),true); equal(store.HeldUiScale().uiScale,"0.9")
end)
test("relatório do autoteste: raiz própria, limites e estados",function()
    local S=core().SelfTest
    local store,root=S.Open(nil)
    equal(root.schemaVersion,1); equal(#root.runs,0)
    local w=store.Begin({version="0.15.0",clientVersion="12.1.7",clientBuild="99999",clientInterface=120107,tocInterface=120107,
        screenWidth=3440,screenHeight=1440,uiWidth=2048,uiHeight=857,uiScale=.71,startedAt=100,extra="ignorado"})
    local run=root.runs[1]
    equal(run.status,"running"); equal(run.ratio,"21:9"); equal(run.extra,nil); equal(run.tocInterface,120107)
    assert(w.Result({scene="conversa",textSize=100,check="layout",passed=true}))
    for index=1,S.MAX_FAILURES+5 do
        w.Result({scene="vendedor",textSize=140,check="overlap",region=string.rep("é",80),detail=string.rep("x",400),passed=false})
        equal(run.counts.failed,index)
    end
    w.Skip({scene="bolsa",check="bag_window",detail="desligada"})
    equal(#run.failures,S.MAX_FAILURES); equal(run.failuresDropped,5)
    equal(#run.failureGroups,1)
    equal(run.failureGroups[1].count,S.MAX_FAILURES+5)
    equal(run.failureGroups[1].check,"overlap")
    equal(run.skipGroups[1].piece,"bolsa")
    assert(#run.failures[1].region<=S.MAX_REGION); assert(#run.failures[1].detail<=S.MAX_TEXT)
    equal((run.failures[1].region:gsub("é","")),"")
    equal(run.counts.checks,S.MAX_FAILURES+6); equal(run.counts.passed,1); equal(run.counts.skipped,1)
    equal(w.Finish(nil,200),"failed"); equal(run.finishedAt,200)
    equal(w.Result({check="tarde",passed=false}),false); equal(w.Finish("combat"),"failed")
    local summary=w.Summary(); summary.counts.checks=0; equal(run.counts.checks,S.MAX_FAILURES+6)
    local clean=store.Begin({}); clean.Result({check="layout",passed=true}); equal(clean.Finish(nil),"passed")
    -- 0.24.3: nada some em silêncio. A execução real da 0.24.2 tirou 57 prints com limite 48 e perdeu 9 sem aviso.
    assert(S.MAX_SHOTS>=57*2,"limite de prints sem folga para a execução real (57)")
    local full=store.Begin({})
    for index=1,S.MAX_SHOTS+9 do equal(full.Shot({scene="conversa",outcome="ok",stamp="121326_2100"..index%10}),index<=S.MAX_SHOTS) end
    for _=1,S.MAX_NOTES+2 do full.Skip({check="nota"}) end
    for index=1,S.MAX_THEMES+1 do full.Theme("tema"..index) end
    local fullRun=root.runs[1]
    equal(#fullRun.shots,S.MAX_SHOTS); equal(fullRun.shotsDropped,9); equal(fullRun.notesDropped,2); equal(fullRun.themesDropped,1)
    equal(fullRun.counts.failed,0)
    equal(#fullRun.skipGroups,1)
    equal(fullRun.skipGroups[1].count,S.MAX_NOTES+2)
    -- Print perdido reprova shots_recorded no fim, com o número de perdidos e o limite.
    equal(full.Finish(nil,400),"failed"); equal(fullRun.counts.failed,1)
    equal(fullRun.failures[1].check,"shots_recorded")
    equal(fullRun.failureGroups[1].check,"shots_recorded")
    assert(fullRun.failures[1].detail:find("^9 print%(s%)") and fullRun.failures[1].detail:find(tostring(S.MAX_SHOTS),1,true),fullRun.failures[1].detail)
    -- Interrompida também reprova a verificação (o status continua interrupted).
    local cut=store.Begin({}); for _=1,S.MAX_SHOTS+1 do cut.Shot({outcome="ok"}) end
    equal(cut.Finish("combat",500),"interrupted"); equal(root.runs[1].failures[1].check,"shots_recorded")
    -- 0.55.1: a 0.55.0 tirou 169 prints com limite 160. ShotRoom é consultado antes de cada print: sem lugar, o print não
    -- é tirado (nenhum arquivo fica sem registro) e shots_recorded reprova com a recusa; com lugar, shots_recorded aprova.
    assert(S.MAX_SHOTS>=398,"capacidade insuficiente para as cenas do Retail e de escrita")
    assert(S.MAX_SHOTS>=407,"capacidade insuficiente para as cenas de especialização")
    assert(S.MAX_SHOTS>=413,"capacidade insuficiente para as cenas do chat")
    assert(S.MAX_SHOTS>=419,"capacidade insuficiente para as cenas da barra de mascote")
    assert(S.MAX_SHOTS>=428,"capacidade insuficiente para as cenas da barra de posturas")
    assert(S.MAX_SHOTS>=434,"capacidade insuficiente para as cenas da aba Sistema")
    assert(S.MAX_SHOTS>=169,"limite abaixo dos prints reais da 0.55.0 (169)")
    local roomy=store.Begin({}); equal(roomy.ShotRoom(),true)
    roomy.Shot({scene="conversa",outcome="ok",stamp="121926_193356",confirmed="121926_193357",at=1797719636,rect={left=1,top=2,width=3,height=4}})
    equal(roomy.Finish(nil,600),"passed"); equal(root.runs[1].counts.passed,1)
    local packed=store.Begin({})
    for _=1,S.MAX_SHOTS do equal(packed.ShotRoom(),true); packed.Shot({scene="conversa",outcome="ok"}) end
    equal(packed.ShotRoom(),false); equal(packed.ShotRoom(),false)
    equal(root.runs[1].shotsRefused,2); equal(root.runs[1].shotsDropped,0)
    equal(packed.Finish(nil,700),"failed")
    assert(root.runs[1].failures[1].detail:find("^2 print%(s%) não tirado"),root.runs[1].failures[1].detail)
    -- As execuções anteriores guardam só o que a limpeza do leitor usa (stamp, at, outcome); a mais recente fica inteira.
    local fresh=store.Begin({}); fresh.Shot({scene="bolsas_por_bolsa",outcome="ok",stamp="121926_193400",rect={left=1,top=1,width=9,height=9}})
    local older=root.runs[3].shots[1]
    equal(older.stamp,"121926_193356"); equal(older.confirmed,"121926_193357"); equal(older.at,1797719636); equal(older.outcome,"ok")
    equal(older.scene,nil); equal(older.rect,nil); equal(root.runs[2].shots[1].scene,nil)
    equal(root.runs[1].shots[1].scene,"bolsas_por_bolsa"); equal(root.runs[1].shots[1].rect.width,9)
    fresh.Finish(nil,800)
    clean=store.Begin({}); clean.Result({check="layout",passed=true}); equal(clean.Finish(nil),"passed")
    local empty=store.Begin({})
    empty.StartCaptures()
    equal(empty.Finish(nil,809),"failed")
    assert(empty.Summary().shotProblem:find("Nenhuma captura"))
    for _,outcome in ipairs({"failed","timeout","missing","ok"}) do
        local capture=store.Begin({})
        capture.ExpectShot()
        if outcome~="missing" then capture.Shot({scene="acoes_flyout",outcome=outcome}) end
        equal(capture.Finish(nil,810),outcome=="ok" and "passed" or "failed")
        if outcome~="ok" then assert(capture.Summary().shotProblem:find("previstos")) end
    end
    local stopped=store.Begin({}); equal(stopped.Finish("combat",300),"interrupted"); equal(root.runs[1].reason,"combat")
    store.Begin({screenWidth=1280,screenHeight=720})
    equal(#root.runs,S.MAX_RUNS); equal(root.runs[1].ratio,"16:9"); equal(root.runs[3].status,"passed")
    -- Reabrir após reload no meio: execução sem fim vira interrompida, sem perder as demais.
    local saved=roundtrip(root)
    local reopened=assert(S.Open(saved))
    equal(saved.runs[1].status,"interrupted"); equal(saved.runs[1].reason,"unfinished")
    equal(reopened.Latest().status,"interrupted")
    equal(reopened.Clear(),3); equal(#saved.runs,0); equal(reopened.Latest(),nil)
end)

local function savedRun(at,kind)
    return {status="passed",startedAt=at,bankKind=kind,
        counts={checks=1,passed=1,failed=0,skipped=0},failures={},notes={}}
end

test("relatório do autoteste: grupos além das linhas e recusas repetidas",function()
    local S=core().SelfTest
    local store,root=S.Open(nil)
    local writer=store.Begin({})
    for i=1,S.MAX_FAILURES do writer.Result({check="layout",scene="janela",passed=false}) end
    writer.Result({check="replaced_off",scene="alvo",region="TargetFrame",passed=false})
    for i=1,13210 do
        writer.Skip({check="native_unverifiable",scene="cena"..i,region="Auras",detail="UNIT_HEALTH recusado"})
    end
    equal(writer.Finish(nil),"failed")
    local run=root.runs[1]
    equal(run.failureGroups[2].piece,"TargetFrame")
    equal(run.failureGroups[2].count,1)
    equal(run.failuresDropped,1)
    equal(run.counts.skipped,13210)
    equal(#run.skipGroups,1)
    equal(run.skipGroups[1].count,13210)
    equal(#run.notes,S.MAX_NOTES)
    equal(run.notesDropped,13210-S.MAX_NOTES)
end)

test("relatório do autoteste: cinco execuções da 0.38.1 abrem sem perda",function()
    local S=core().SelfTest
    local root=roundtrip({schemaVersion=1,runs={
        savedRun(5,"bando"),savedRun(4,"banco"),savedRun(3),savedRun(2),savedRun(1),
    }})
    local before=serialize(root)
    local handle,returned,why,trimmed=S.Open(root)
    assert(handle,why)
    equal(returned,root)
    equal(trimmed,0)
    equal(serialize(root),before)
end)

test("relatório do autoteste: Begin e Open conservam os mesmos grupos",function()
    local S=core().SelfTest
    local store,root=S.Open(nil)
    for cycle=1,6 do
        for index,kind in ipairs({false,"banco","bando","guilda"}) do
            local startedAt=cycle*10+index
            store.Begin({bankKind=kind or nil,startedAt=startedAt})
            local saved=roundtrip(root)
            local reopened,_,why,trimmed=S.Open(saved)
            assert(reopened,why)
            equal(trimmed,0)
            equal(reopened.Latest().startedAt,startedAt)
            local normals,seen=0,{}
            for _,run in ipairs(saved.runs) do
                if run.bankKind then
                    assert(not seen[run.bankKind],run.bankKind)
                    seen[run.bankKind]=true
                else normals=normals+1 end
            end
            equal(normals,math.min(cycle,S.MAX_RUNS))
        end
    end
    equal(#root.runs,S.MAX_RUNS+3)
    local before=serialize(root)
    local writer,why=store.Begin({bankKind="guild"})
    equal(writer,nil); equal(why,"invalid_bank_kind"); equal(serialize(root),before)
end)

test("relatório do autoteste: aparo mantém as mais recentes de cada grupo",function()
    local S=core().SelfTest
    local sentinel={cases={sample={passed=1}}}
    local root={schemaVersion=1,sentinel=sentinel,taintLogRestore=1,runs={
        savedRun(9,"guilda"),savedRun(8),savedRun(7,"banco"),savedRun(6,"guilda"),
        savedRun(5,"bando"),savedRun(4),savedRun(3,"bando"),savedRun(2),savedRun(1),
    }}
    local handle,returned,why,trimmed=S.Open(root)
    assert(handle,why)
    equal(returned,root); equal(trimmed,3); equal(#root.runs,6)
    for index,at in ipairs({9,8,7,5,4,2}) do equal(root.runs[index].startedAt,at) end
    equal(root.sentinel,sentinel); equal(root.taintLogRestore,1)
    local _,_,_,again=S.Open(roundtrip(root))
    equal(again,0)
end)

test("relatório do autoteste: raiz inválida ou futura é preservada",function()
    local S=core().SelfTest
    for _,case in ipairs({{"x","invalid_root"},{{schemaVersion=2,runs={}},"unsupported_schema"},{{schemaVersion=1},"invalid_root"},
        {{schemaVersion=1,runs={{status="running"}}},"invalid_root"},{{schemaVersion=1,runs={[2]={}}},"invalid_root"},
        {{schemaVersion=1,runs={{},{},{},{}}},"invalid_root"},{{runs={}},"invalid_root"},
        {{schemaVersion=1,runs={savedRun(5),savedRun(4),savedRun(3),savedRun(2),savedRun(1,"guild")}},"invalid_bank_kind"},
        {{schemaVersion=1,runs={savedRun(1,false)}},"invalid_bank_kind"},
        {{schemaVersion=1,runs={savedRun(1),extra=savedRun(0)}},"invalid_root"}}) do
        local value=case[1]
        local before=serialize(value)
        local handle,returned,code=S.Open(value)
        equal(handle,nil); equal(returned,value); equal(code,case[2]); equal(serialize(value),before)
    end
end)

test("proporção, número de Interface e conferência da versão",function()
    local S=core().SelfTest
    equal(S.Ratio(1280,720),"16:9"); equal(S.Ratio(1920,1080),"16:9"); equal(S.Ratio(3440,1440),"21:9")
    equal(S.Ratio(1920,1200),"16:10"); equal(S.Ratio(1024,768),"4:3"); equal(S.Ratio(5120,1440),"32:9")
    equal(S.Ratio(1000,1000),"1.00:1"); equal(S.Ratio(1,0),nil); equal(S.Ratio(nil,1),nil)
    equal(S.InterfaceFor("12.1.7"),120107); equal(S.InterfaceFor("11.0.2"),110002); equal(S.InterfaceFor("12.1"),nil)
    equal(S.InterfaceFor("1.100.0"),nil); equal(S.InterfaceFor(120107),nil)
    local same=S.CompareBuild("12.1.7",120107,120107)
    equal(same.passed,true); equal(same.detail,"cliente 12.1.7 (Interface 120107), TOC 120107")
    local other=S.CompareBuild("12.1.8",120108,120107)
    equal(other.passed,false); equal(other.detail,"cliente 12.1.8 (Interface 120108), TOC 120107")
    equal(S.CompareBuild("12.1.7",120100,120100).detail,"cliente 12.1.7 (Interface 120100), TOC 120100; regra da versão indica 120107")
    equal(S.CompareBuild("12.1.7",nil,120107).passed,nil)
end)

test("dados de exemplo valem para os construtores reais e são novos a cada chamada",function()
    local n=client().namespace
    local F=n.SelfTestFixtures
    local gossip=assert(n.Conversation.Build(F.Gossip()))
    equal(#gossip.entries,4)
    assert(F.Gossip().npc.name:find("(exemplo)",1,true))
    for _,moment in ipairs({"OFFER","PROGRESS","COMPLETE"}) do
        local input=F.Quest(moment)
        local model,code=n.QuestPresentation.Build(input,F.QuestState(input),nil)
        assert(model,moment.." "..tostring(code)); equal(model.moment,moment)
        assert(input.quest.title:find("(exemplo)",1,true))
    end
    equal(F.Quest("GOSSIP"),nil)
    equal(F.QuestState(F.Quest("PROGRESS")).canComplete,true); equal(F.QuestState(F.Quest("OFFER")).canComplete,false)
    local merchant=assert(n.Merchant.Snapshot(F.Merchant()))
    equal(#merchant.items,5); equal(#merchant.buyback,1)
    equal(merchant.repair.available,true); equal(merchant.repair.guild,true); equal(merchant.repair.cost,31240)
    equal(merchant.items[4].costs[1].amount,2)
    assert(n.MerchantPresentation.Build(merchant))
    local a,b=F.Merchant(),F.Merchant(); a.items[1].name="alterado"; equal(b.items[1].name,"Pão Rústico")
    local q1,q2=F.Quest("OFFER"),F.Quest("OFFER"); q1.npc.name="x"; assert(q2.npc.name~="x")
end)

-- Cliente simulado com as leituras que o autoteste usa; o jogo fornece estas funções no Retail.
local fakeBags
local function selfTestClient(options)
    options=options or {}
    local c=client(nil,{schemaVersion=1,minimapHidden=false,minimapAngle=225,dialogEnabled=true,textSize=100})
    -- Este double não renderiza. Guarda detalhes de todas as reprovações sintéticas.
    c.namespace.SelfTest.MAX_FAILURES=120
    -- 0.57.0: o Lua 5.1 do cliente não cede através de pcall/xpcall ("attempt to yield across metamethod/C-call
    -- boundary"); o LuaJIT dos testes cede. O dublê imita o jogo: wait() dentro de pcall reprova aqui como lá.
    local depth,MAIN=setmetatable({},{__mode="k"}),{}
    local function running() return coroutine.running() or MAIN end
    local function pack(...) return {n=select("#",...),...} end
    local function counted(call)
        return function(...)
            local co=running()
            depth[co]=(depth[co] or 0)+1
            local r=pack(call(...))
            depth[co]=depth[co]-1
            return unpack(r,1,r.n)
        end
    end
    c.env.pcall,c.env.xpcall=counted(pcall),counted(xpcall)
    c.env.coroutine=setmetatable({yield=function(...)
        if (depth[running()] or 0)>0 then error("attempt to yield across metamethod/C-call boundary",2) end
        return coroutine.yield(...)
    end},{__index=coroutine})
    c.env.GetBuildInfo=function() return "12.1.7","99999","Dec 1 2026",options.clientInterface or 120107 end
    c.env.GetPhysicalScreenSize=function() return 1920,1080 end
    c.env.GetBindingKey=function(command)
        if command=="OPENALLBAGS" then return "B","CTRL-B" end
    end
    c.env.GetBindingAction=function(key,overrides)
        equal(overrides,true)
        if options.brokenBagBindings and (c.settings().bagEnabled and key=="B" or not c.settings().bagEnabled and key=="CTRL-B") then
            return "OTHER"
        end
        return c.settings().bagEnabled and "CLICK NerdWowBagWindowOPENALLBAGS:LeftButton" or "OPENALLBAGS"
    end
    local native = { visible = false }
    function native:IsVisible() return self.visible end
    function native:IsShown() return self.visible end
    function native:GetAlpha() return self.alpha or 1 end
    function native:GetRect() return 840,85,430,238 end
    function native:GetEffectiveScale() return 1 end
    c.env.ContainerFrameCombinedBags=native
    c.env.IsAnyBagOpen=function() return native.visible end
    c.opened, c.closed, c.reloads = 0, 0, 0
    c.env.OpenAllBags=function()
        assert(not c.inCombat)
        equal(c.root().runs[1].sessionContaminated,true)
        c.opened=c.opened+1; native.visible=true
    end
    c.env.CloseAllBags=function()
        assert(not c.inCombat)
        c.closed=c.closed+1; native.visible=false
    end
    c.env.C_UI={Reload=function() c.reloads=c.reloads+1 end}
    -- A proteção é um Frame comum sobre UIParent: completa o frame simples do cliente simulado.
    local create=c.env.CreateFrame
    c.env.CreateFrame=function(kind,name,parent,...)
        local args={...}
        if args[1]=="UIPanelButtonTemplate" and c.reloadWindow and parent==c.reloadWindow then
            local button={scripts={},SetSize=function() end,SetPoint=function() end,SetText=function() end}
            function button:SetScript(event,callback) self.scripts[event]=callback end
            c.reloadButtons=c.reloadButtons or {}; c.reloadButtons[#c.reloadButtons+1]=button
            c.reloadButton=button
            return button
        end
        local frame
        if name=="NerdWowBankProofNotice" then
            frame={scripts={},events={}}
            function frame:Hide() self.shown=false end
            function frame:RegisterEvent(event) self.events[event]=true end
            function frame:UnregisterAllEvents() self.events={} end
            function frame:SetSize() end
            function frame:SetPoint() end
            function frame:CreateFontString()
                return {SetPoint=function() end,SetText=function(f,value) f.value=value end}
            end
            c.bankNotice=frame
        else frame=create(kind,name,parent,...) end
        if args[1]=="BackdropTemplate" then
            c.reloadWindow=frame
            for _,method in ipairs({"SetPoint","SetSize","SetBackdrop","SetBackdropColor","SetBackdropBorderColor"}) do
                frame[method]=function() end
            end
            function frame:CreateFontString() return {SetPoint=function() end,SetText=function() end,SetWordWrap=function() end} end
        end
        if kind=="Frame" and parent==c.env.UIParent then
            frame.scripts=frame.scripts or {}
            function frame:Show() self.shown=true end
            function frame:SetAllPoints(target) self.all=target end
            function frame:EnableMouse(value) self.mouse=value end
            function frame:SetFrameStrata(value) self.strata=value end
            function frame:EnableMouseWheel(value) self.wheel=value end
            function frame:EnableKeyboard(value) self.keyboard=value end
            function frame:SetPropagateKeyboardInput(value)
                -- Restrita em combate desde o 10.1.5: a camada só pode chamá-la fora de combate.
                assert(not c.inCombat,"SetPropagateKeyboardInput em combate")
                self.propagate=value; self.propagateCalls=(self.propagateCalls or 0)+1
            end
            function frame:SetScript(event,callback) self.scripts[event]=callback end
            if options.brokenGuard then frame.SetFrameStrata=nil end
            c.testFrames=c.testFrames or {}
            c.testFrames[#c.testFrames+1]=frame
        end
        return frame
    end
    local pending={}
    c.tickers={}
    c.env.C_Timer={After=function(delay,callback)
        if delay==2 then return end
        if delay==0 or delay==.1 or delay==1 then c.timers[#c.timers+1]=callback; return end
        pending[#pending+1]=callback
    end,NewTicker=function(seconds,callback)
        local ticker={seconds=seconds,callback=callback}
        function ticker:Cancel() self.cancelled=true end
        c.tickers[#c.tickers+1]=ticker
        return ticker
    end}
    c.drainSelfTest=function(untilCondition)
        for _=1,5000 do
            if #pending==0 or untilCondition and untilCondition() then return end
            local callbacks=pending; pending={}
            for _,callback in ipairs(callbacks) do callback() end
        end
        error("autoteste não terminou")
    end
    c.pending=function() return #pending end
    if options.bags then fakeBags(c) end
    c.root=function() return c.env.NerdWow_SelfTest end
    c.last=function() return c.messages[#c.messages] end
    c.find=function(fragment)
        for _,message in ipairs(c.messages) do if message:find(fragment,1,true) then return message end end
    end
    return c
end

-- 0.53.0: este cliente não desenha nem tem C_Container; com bags=true a janela Bolsas e profissões vira um duplo mínimo
-- (aba, visível, resumo e seções da fixture), para a cena bolsas chegar aos atalhos, ao combate simulado e aos prints.
-- B (BagWindow.ClickBinding) abre a aba Bolsas e, de novo, fecha, como no jogo.
fakeBags=function(c)
    local n=c.namespace
    c.env.C_Container=c.env.C_Container or {}
    -- Com C_Container, a cena organizar também rodaria; este cliente não desenha a janela do organizador: fica pulada.
    c.env.next=next
    c.namespace.BankOrganizerWindow=nil
    local s={shown=false,tab="bags",combat=false,placements=0}
    c.bagsState=s
    -- Quadro da janela: visível só com a janela aberta, no lugar da peça (canto inferior direito).
    local frame={IsVisible=function() return s.shown end,IsShown=function() return s.shown end,GetRect=function() return 1000,240,880,580 end,
        GetEffectiveScale=function() return 1 end,GetAlpha=function() return 1 end,GetObjectType=function() return "Frame" end}
    local UI={}
    -- 0.56.4: como a janela real, abrir chama BagButtons.Opened, esconder (OnHide) chama Closed e sair da aba Bolsas
    -- chama Commit: os caminhos de fechamento do autoteste passam pelas casas seguras de verdade.
    function UI.Toggle(force,tab)
        if force==nil then force=not s.shown end
        local was=s.shown
        s.shown=force==true
        if s.shown and tab and not s.combat then
            if s.tab=="bags" and tab~="bags" then n.BagButtons.Commit() end
            s.tab=tab
        end
        if s.shown and not was then n.BagButtons.Opened(); if s.showCells then s.showCells() end end
        if was and not s.shown then n.BagButtons.Closed() end
        return true
    end
    function UI.IsShown() return s.shown end
    function UI.Tab() return s.tab end
    function UI.SetTab(key)
        if s.combat then return false end
        if s.tab=="bags" and key~="bags" then n.BagButtons.Commit() end
        s.tab=key; return true
    end
    function UI.Key(_,key) if key=="ESCAPE" then UI.Toggle(false) end end
    function UI.LoggingOut() if s.shown and s.tab=="bags" then return n.BagButtons.Commit() end end
    local close={scripts={}}
    function close:GetScript(name) return name=="OnClick" and function() UI.Toggle(false) end or nil end
    function UI.SetPlace() end
    function UI.Query(value) s.query=value end
    function UI.UseFixture(data) s.fixture=data end
    function UI.SimulateCombatForTest(on) s.combat=on==true end
    -- 0.56.2: fim da rolagem e redimensionar ao mínimo (o dublê não desenha: conta as conferências).
    function UI.Scroll() end
    function UI.ScrollEndAudit() s.scrollAudits=(s.scrollAudits or 0)+1; return s.scrollWhole~=false,"dublê" end
    function UI.StickyAudit() s.stickyAudits=(s.stickyAudits or 0)+1; return s.sticky~=false,"dublê" end
    local resize={Begin=function() s.resized=(s.resized or 0)+1; return true end,Move=function() end,End=function() return true end}
    function UI.Surface()
        local one=c.settings().bagView=="one"
        local rows={}
        for i=1,12 do rows[i]={item={name="Item "..i},total=i} end
        return {shown=s.shown,root=c.env.UIParent,frame=frame,tab=s.tab,theme=c.settings().theme,secure=s.fixture==nil,
            layouts={{sections=one and {1} or {1,2,3,4}}},summary={used=26,capacity=84,junk={stacks=2}},rows=rows,controls={},
            window={resize=resize,close=close}}
    end
    n.BagsWindowUI=UI
    local window=n.BagWindow
    window.ClickBinding=function(command)
        equal(command,"OPENALLBAGS")
        s.clicks=(s.clicks or 0)+1
        if s.shown and s.tab=="bags" then UI.Toggle(false) else UI.Toggle(true,"bags") end
        return true
    end
    window.NativeHidden=function() return true end
    local buttons=n.BagButtons
    -- 0.56.3: casas seguras de verdade (BagButtons sobre os quadros simulados), com as regiões do template que a marca de
    -- item novo usa, para a conferência bag_new_items rodar inteira.
    -- 0.57.1: alfa e as demais regiões de brilho como o template nasce (ContainerFrame.xml 12.1.7): flash e NewItemTexture
    -- com alfa 0, BattlepayItemTexture visível, BagIndicator e ExtendedSlot escondidos, newitemglowAnim parado.
    local function region(shown,alpha)
        local r={shown=shown==true,alpha=alpha or 1}
        function r:SetShown(v) self.shown=v==true end
        function r:Show() self.shown=true end
        function r:Hide() self.shown=false end
        function r:IsShown() return self.shown end
        function r:SetAlpha(v) self.alpha=v end
        function r:GetAlpha() return self.alpha end
        for _,m in ipairs({"SetTexture","SetVertexColor","SetText","SetAllPoints","SetColorTexture","SetPoint","SetJustifyH",
            "ClearAllPoints","SetScale","SetID"}) do r[m]=r[m] or function() end end
        return r
    end
    local function animation()
        return {playing=false,Play=function(a) a.playing=true end,Stop=function(a) a.playing=false end,IsPlaying=function(a) return a.playing end}
    end
    local create=c.env.CreateFrame
    c.env.CreateFrame=function(kind)
        local f=region()
        function f:CreateTexture() return region() end
        function f:CreateFontString() return region() end
        function f:HookScript(name,fn) self[name]=fn end
        if kind=="ItemButton" then
            f.icon,f.Count,f.IconBorder,f.JunkIcon=region(),region(),region(),region()
            f.NewItemTexture,f.flash=region(true,0),region(true,0)
            f.BattlepayItemTexture,f.BagIndicator,f.ExtendedSlot=region(true),region(),region()
            f.flashAnim,f.newitemglowAnim=animation(),animation()
        end
        return f
    end
    c.env.C_Container.GetContainerNumSlots=c.env.C_Container.GetContainerNumSlots or function() return 0 end
    assert(buttons.Prime(c.env.CreateFrame("Frame")),"casas seguras do dublê")
    c.env.CreateFrame=create
    -- Duas casas postas da mochila: abrir a janela mostra as casas, e o cliente dispara o OnShow delas.
    s.placed={}
    for slot=1,2 do assert(buttons.Place(0,slot,(slot-1)*40,0,37)); s.placed[slot]=buttons.Button(0,slot) end
    s.showCells=function() for _,button in ipairs(s.placed) do if button.OnShow then button.OnShow(button) end end end
    local seen=buttons.Seen
    buttons.Seen=function(...) s.newItemsSeen=(s.newItemsSeen or 0)+1; return seen(...) end
    buttons.Missing=function() return {} end
    buttons.Ready=function() return true end
    buttons.Count=function() return 84 end
    buttons.Placements=function() return s.placements end
    return s
end

local function drainBankTest(c)
    c.drainSelfTest()
    c.flush()
    c.drainSelfTest()
end

test("comando autoteste: ajuda, raiz própria e recusa em combate",function()
    local c=selfTestClient()
    c.start()
    local root=assert(c.root())
    equal(root.schemaVersion,1); equal(#root.runs,0)
    assert(c.env.NerdWow_SelfTest~=c.env.NerdWow_Journal and c.env.NerdWow_SelfTest~=c.env.NerdWow_Diagnostics)
    c.command("ajuda"); assert(c.find("/nerdwow autoteste"),"ajuda cita o autoteste")
    local journal,settings=serialize(c.saved()),serialize(c.settings())
    c.inCombat=true
    c.command("autoteste")
    assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_combat,1,true),c.last())
    equal(#root.runs,0); equal(c.pending(),0)
    equal(serialize(c.saved()),journal); equal(serialize(c.settings()),settings)
end)

-- Árvore mínima de frames para o coletor do cliente: GetRect no espaço do próprio frame,
-- escala efetiva, visibilidade, alfa, recorte e textos com métricas fixas.
local function collectorScene(secret)
    local n=core()
    local env={type=type,pairs=pairs,ipairs=ipairs,pcall=pcall,math=math,string=string,table=table,tonumber=tonumber,tostring=tostring}
    if secret then env.issecretvalue=function(value) return value==secret end end
    local function node(kind,parent,props)
        local o=props or {}; o.kind=kind; o.parent=parent; o.children=o.children or {}; o.regions=o.regions or {}
        if o.visible==nil then o.visible=true end
        if parent then if kind=="FontString" or kind=="Texture" then parent.regions[#parent.regions+1]=o else parent.children[#parent.children+1]=o end end
        o.GetObjectType=function(self) return self.kind end
        o.IsVisible=function(self) return self.visible end
        o.GetAlpha=function(self) return self.alpha or 1 end
        o.GetRect=function(self) return self.l,self.b,self.w,self.h end
        o.GetEffectiveScale=function(self) return self.scale or (self.parent and self.parent:GetEffectiveScale()) or 1 end
        o.GetChildren=function(self) return unpack(self.children) end
        o.GetRegions=function(self) return unpack(self.regions) end
        o.DoesClipChildren=function(self) return self.clips==true end
        o.GetParent=function(self) return self.parent end
        o.GetName=function(self) return self.name end
        o.GetFrameLevel=function(self) return self.level or 0 end
        o.GetFrameStrata=function(self) return self.strata or (self.parent and self.parent:GetFrameStrata()) or "MEDIUM" end
        o.IsMouseClickEnabled=function(self) return self.click == true end
        o.GetEffectiveAlpha=function(self) return self.alpha or 1 end
        o.GetText=function(self) return self.text end
        o.GetUnboundedStringWidth=function(self) return self.natural end
        o.GetStringHeight=function(self) return self.tall end
        o.CanWordWrap=function(self) return self.wrap end
        o.IsTruncated=function(self) return self.truncated end
        o.GetJustifyH=function(self) return self.justifyH end
        o.GetJustifyV=function(self) return self.justifyV end
        return o
    end
    env.UIParent=node("Frame",nil,{scale=.5,l=0,b=0,w=2560,h=1440})
    t.loadModule("Integration/NativeBags.lua",n,env)
    t.loadModule("Integration/SelfTest.lua",n,env)
    return n,node,env.UIParent
end

test("autoteste: estados das ações com texto secreto e divergência legível",function()
    local secret="texto protegido"
    local n=collectorScene(secret)
    local function label(text) return {GetText=function() return text end} end
    local shown={IsShown=function() return true end}
    local buttons={[3]={glow=shown},[6]={glow=shown},[7]={count=label(secret)},
        [8]={count=label("18")},[9]={seconds=label("7")},[12]={grid=shown}}
    equal(n.SelfTestAPI.ActionStates(buttons),nil)
    buttons[8].count=label("17")
    equal(n.SelfTestAPI.ActionStates(buttons),false)
    buttons[8].count=label("18")
    buttons[7].count=label("2")
    equal(n.SelfTestAPI.ActionStates(buttons),true)
    buttons[12].grid={IsShown=function() return false end}
    equal(n.SelfTestAPI.ActionStates(buttons),false)
end)

test("autoteste: alfa quantizado e linha sem texto do cliente",function()
    local n=collectorScene()
    local api=n.SelfTestAPI
    local function region(value)
        return {GetAlpha=function() return value end}
    end
    assert(api.FadeAlpha(region(63/255),.25))
    assert(api.FadeAlpha(region(64/255),.25))
    assert(not api.FadeAlpha(region(62/255),.25))
    assert(not api.FadeAlpha(region(254/255),1))
    assert(not api.FadeAlpha(region(nil),.25))
    -- 0.84.0: o suporte esmaece pelos quadros de arte. Quadro parado, região com alfa mudado e desenho fora reprovam.
    local first,second=region(.5),region(1)
    local function frame(value,...)
        local f,regions=region(value),{...}
        f.GetRegions=function() return regions[1],regions[2] end
        return f
    end
    local block={root=frame(1),art=frame(1,first,second),sign=frame(1),
        pet={tab=frame(1),art=frame(1,first),lid=frame(1),lidArt=frame(1,second)}}
    local art=assert(api.FadeArtwork(block))
    local function shade(value) return function() return value end end
    assert(api.CheckFadeArtwork(art,1))
    local parts={block.art,block.sign,block.pet.art,block.pet.lidArt}
    for _,late in ipairs(parts) do
        for _,part in ipairs(parts) do part.GetAlpha=shade(part==late and 1 or 64/255) end
        local ok,why=api.CheckFadeArtwork(art,.25)
        assert(not ok and why:find("observado 1",1,true),"quadro que não esmaeceu foi aprovado")
    end
    for _,part in ipairs(parts) do part.GetAlpha=shade(64/255) end
    assert(api.CheckFadeArtwork(art,.25))
    first.GetAlpha=shade(.125); assert(not api.CheckFadeArtwork(art,.25))
    first.GetAlpha=shade(.5)
    block.root=frame(1,first)
    local missing,why=api.FadeArtwork(block)
    equal(missing,nil); assert(why:find("fora do quadro",1,true))
    local rows={}
    for i=1,3 do
        local row={buttons={}}
        rows[i]=row
        for k=1,12 do
            row.buttons[k]={
                frame={GetWidth=function() return i*20 end,
                    GetLeft=function() return (k-1)*i*20 end,GetRight=function() return k*i*20 end},
                key={GetText=function() if i~=1 then return "S1" end end},
                icon={IsVisible=function() return true end},grid={IsShown=function() return i~=2 end},
            }
        end
    end
    assert(api.ActionRowsCheck(rows))
    rows[2].buttons[12].grid.IsShown=function() return true end
    assert(not api.ActionRowsCheck(rows))
    rows[2].buttons[12].grid.IsShown=function() return false end
    rows[1].buttons[1].key.GetText=function() return "1" end
    assert(not api.ActionRowsCheck(rows))
end)

test("autoteste: texto das barras mantém a cena quando o recorte é secreto ou recusado",function()
    local secret=setmetatable({},{__eq=function() error("comparação secreta") end})
    local n,node,ui=collectorScene(secret)
    local value,percent=node("FontString",ui),node("FontString",ui)
    function value:IsShown() return true end
    function percent:IsShown() return false end
    local bars={{health={value=value,percent=percent},power={value=value,percent=percent}}}
    local check=n.SelfTestAPI.BarTextCheck
    value.truncated=false
    local visible,fit=check(bars)
    assert(visible and fit)
    value.truncated=true
    visible,fit=check(bars)
    assert(visible and fit==false)
    value.IsTruncated=function() error("recusado") end
    visible,fit=check(bars)
    assert(visible and fit==nil)
    value.IsTruncated=function() return secret end
    visible,fit=check(bars)
    assert(visible and fit==nil)
    value.IsTruncated=function() return false end
    value.IsShown=function() return false end
    visible,fit=check(bars)
    assert(not visible and fit)
end)

test("coletor do cliente converte escala, segue recorte e ignora o que não aparece",function()
    local n,node,ui=collectorScene()
    -- Raiz com escala 1 sobre UIParent .5: uma unidade da raiz vale 2 do UIParent.
    local root=node("Frame",ui,{scale=1,l=10,b=10,w=300,h=200})
    local paper=node("Frame",root,{l=20,b=20,w=100,h=100})
    local text=node("FontString",paper,{text="|cffffffffOlá|r",l=30,b=30,w=50,h=10,natural=60,tall=10,wrap=false,justifyH="LEFT"})
    node("FontString",paper,{text="",l=0,b=0,w=1,h=1})
    node("Texture",paper,{l=0,b=0,w=400,h=1})
    local button=node("Button",root,{l=200,b=20,w=40,h=20})
    node("FontString",button,{text="Ok",l=205,b=25,w=30,h=10,natural=10,tall=10,wrap=false})
    node("Texture",button,{l=200,b=20,w=40,h=20})
    node("Frame",root,{visible=false,l=0,b=0,w=10,h=10,regions={}})
    node("FontString",root,{text="transparente",alpha=0,l=0,b=0,w=10,h=10})
    local scroll=node("ScrollFrame",root,{l=10,b=150,w=100,h=40})
    local child=node("Frame",scroll,{l=10,b=100,w=100,h=200})
    node("FontString",child,{text="rolado",l=10,b=160,w=100,h=10,natural=20,tall=10,wrap=true,truncated=false})
    local records,total=n.SelfTestAPI.Collect(root,paper)
    local byName={}
    for _,record in ipairs(records) do byName[record.name]=record end
    local label=byName['texto "Olá"']
    equal(label.rect.left,60); equal(label.rect.width,100); equal(label.natural,120); equal(label.paper,true)
    equal(label.ink.width,100); equal(label.ink.left,60); equal(label.wrap,false)
    equal(byName["textura"].kind,"decor"); equal(byName["textura"].paper,true)
    equal(byName['botão "Ok"'].kind,"control"); equal(byName['botão "Ok"'].paper,false)
    equal(byName['texto "Ok"'].kind,"text")
    equal(byName['texto "transparente"'],nil)
    local rolled=byName['texto "rolado"']
    equal(rolled.clip.left,20); equal(rolled.clip.height,80)
    local count=0; for _ in pairs(byName) do count=count+1 end
    equal(#records,count); equal(total,#records); equal(#records,5)
    -- O texto de 60 unidades estoura a caixa de 50 também depois da conversão de escala.
    local found=assert(n.LayoutCheck.Evaluate(records,{screen={left=0,bottom=0,width=5120,height=2880},paper={left=40,bottom=40,width=200,height=200}}))
    equal(found[1].check,"text_overflow"); equal(found[1].detail,"texto 120.0 > caixa 100.0")
    -- Limite de registros: conta o total, guarda só o máximo.
    n.SelfTestAPI.MAX_RECORDS=2
    records,total=n.SelfTestAPI.Collect(root,paper)
    equal(#records,2); equal(total,5)
    text.text="Fonte: Wowhead (mockup)"
    local _,_,forbidden=n.SelfTestAPI.Collect(root,paper)
    assert(forbidden,"Texto de origem fictícia escapou da verificação")
end)

-- 0.23.1: texto que passa do conteúdo útil da moldura da Identidade (corpo, rodapé, cabeçalho) reprova, mesmo recortado.
test("geometria reprova texto fora do corpo ou do rodapé da janela da moldura, também quando recortado",function()
    local n,node,ui=collectorScene()
    ui.scale=1
    local root=node("Frame",ui,{scale=1,l=0,b=0,w=400,h=300})
    local head=node("Frame",root,{l=0,b=260,w=400,h=40})
    local body=node("Frame",root,{l=0,b=60,w=400,h=200,clips=true})
    local foot=node("Frame",root,{l=0,b=20,w=400,h=40})
    node("FontString",body,{text="cabe",l=10,b=200,w=200,h=20,natural=50,tall=20,wrap=true,truncated=false,justifyH="LEFT",justifyV="TOP"})
    node("FontString",body,{text="cortado",l=10,b=40,w=200,h=40,natural=50,tall=40,wrap=true,truncated=false,justifyH="LEFT",justifyV="TOP"})
    node("FontString",body,{text="escondido",l=10,b=0,w=200,h=20,natural=50,tall=20,wrap=true,truncated=false,justifyH="LEFT",justifyV="TOP"})
    node("FontString",foot,{text="aviso de duas linhas",l=10,b=10,w=380,h=40,natural=380,tall=40,wrap=true,truncated=false,justifyH="LEFT",justifyV="TOP"})
    local scroll=node("ScrollFrame",body,{l=0,b=60,w=400,h=100})
    local page=node("Frame",scroll,{l=0,b=-200,w=400,h=360})
    node("FontString",page,{text="rolado",l=10,b=50,w=200,h=20,natural=50,tall=20,wrap=true,truncated=false,justifyH="LEFT",justifyV="TOP"})
    local parts=n.LayoutCheck.WindowParts({head=head,body=body,foot=foot})
    local records=n.SelfTestAPI.Collect(root,nil,parts)
    local byName={}
    for _,record in ipairs(records) do byName[record.name]=record end
    equal(byName['texto "cabe"'].part,"corpo"); equal(byName['texto "aviso de duas linhas"'].part,"rodapé")
    equal(byName['texto "escondido"'].part,"corpo")
    equal(byName['texto "rolado"'].scrolled,true)
    local window={["cabeçalho"]={left=0,bottom=260,width=400,height=40},corpo={left=0,bottom=60,width=400,height=200},
        ["rodapé"]={left=0,bottom=20,width=400,height=40}}
    local found=assert(n.LayoutCheck.Evaluate(records,{screen={left=0,bottom=0,width=2560,height=1440},window=window}))
    local over={}
    for _,failure in ipairs(found) do if failure.check=="window_overflow" then over[failure.region]=failure.detail end end
    equal(over['texto "cabe"'],nil); equal(over['texto "rolado"'],nil)
    equal(over['texto "cortado"'],"fora do corpo: base +20.0")
    equal(over['texto "escondido"'],"fora do corpo: base +60.0")
    equal(over['texto "aviso de duas linhas"'],"fora do rodapé: base +10.0")
    -- Sem area.window, a regra não se aplica (cenas fora da moldura).
    found=assert(n.LayoutCheck.Evaluate(records,{screen={left=0,bottom=0,width=2560,height=1440}}))
    for _,failure in ipairs(found) do assert(failure.check~="window_overflow") end
end)

test("geometria do comércio detecta bloqueadores e vãos maiores que a união das bolsas",function()
    local n,node,ui=collectorScene()
    local api=n.SelfTestAPI
    local bag=node("Frame",ui,{l=80,b=10,w=20,h=20})
    local items=node("Frame",bag,{l=80,b=10,w=20,h=20,click=true})
    local slot=node("ItemButton",items,{l=85,b=12,w=10,h=10,click=true,level=2})
    local paper=node("Frame",ui,{l=0,b=0,w=80,h=60,click=true,strata="DIALOG"})
    local part=node("Frame",ui,{l=0,b=0,w=80,h=100,click=true,strata="HIGH"})
    assert(api.CheckClicks({bag},{paper,part,bag}))
    part.w=90
    equal(api.CheckClicks({bag},{paper,part}),false)
    -- O detalhe diz qual peça cobre o botão, com tipo, camada e retângulo dos dois.
    local _,blocked=api.CheckClicks({bag},{paper,part},nil,{[part]="escudo 1"})
    assert(blocked:find("^escudo 1 %(Frame, HIGH"),blocked)
    assert(blocked:find("sobre botão de item",1,true),blocked)
    part.strata="LOW"
    assert(api.CheckClicks({bag},{part}))
    slot.click=false
    equal(api.CheckClicks({bag},{}),false)
    slot.click=true; slot.alpha=0
    equal(api.CheckClicks({bag},{}),false)

    part.w=80
    local top=node("Frame",ui,{l=80,b=30,w=20,h=70,click=true})
    local bottom=node("Frame",ui,{l=80,b=0,w=20,h=10,click=true})
    local screen=rect(0,0,100,100)
    assert(api.CheckShield(screen,{rect(80,10,20,20)},{part,top,bottom}))
    equal(api.CheckShield(screen,{rect(80,10,20,5),rect(80,20,20,10)},{part,top,bottom}),false)
    assert(api.CheckShield(screen,{}, {node("Frame",ui,{l=0,b=0,w=100,h=100,click=true})}))
    -- 0.59.3: na aba Bolsas fictícia as casas são Buttons desenhados (sem o mixin do jogo): só contam como botões de
    -- item quando a cena os entrega (itemSet); fora disso, "vistos 0".
    local window=node("Frame",ui,{l=200,b=10,w=60,h=60})
    local cell=node("Button",window,{l=210,b=20,w=10,h=10,click=true,level=3})
    local ok,detail=api.CheckClicks({window},{},{ui})
    equal(ok,false); assert(detail:find("vistos 0",1,true),detail)
    assert(api.CheckClicks({window},{},{ui},nil,nil,{[cell]=true}))
    local cover=node("Frame",ui,{l=200,b=10,w=30,h=30,click=true,strata="HIGH"})
    ok,detail=api.CheckClicks({window},{cover},nil,{[cover]="escudo 1"},nil,{[cell]=true})
    equal(ok,false); assert(detail:find("escudo 1",1,true),detail)
end)

-- 0.16.2: estrutura real das bolsas 12.1.5 (ContainerFrame.lua): o pool "ItemButton" do
-- ContainerFrameItemButtonTemplate cria os botões como filhos diretos de cada ContainerFrame, e o tipo
-- responde "Button"; o mixin expõe GetSlotAndBagID e GetBagID. A BagView usa o mesmo template.
test("botões de item do 12.x: tipo Button do template, bolsa combinada e separadas, recorte real e diagnóstico",function()
    local n,node,ui=collectorScene()
    local api=n.SelfTestAPI
    local function item(parent,props)
        local b=node("Button",parent,props)
        b.GetSlotAndBagID=function() return 1,0 end; b.GetBagID=function() return 0 end
        return b
    end
    -- Combinada: filha do UIParent, botões no próprio frame. Um Button comum (sem o mixin) não conta,
    -- nem o PortraitButton, que só tem GetBagID (0.19.0).
    local combined=node("Frame",ui,{l=840,b=85,w=430,h=238,click=true})
    node("Button",combined,{l=840,b=300,w=20,h=20,click=true,level=12})
    local portrait=node("Button",combined,{l=830,b=300,w=40,h=40,click=true,level=12}); portrait.GetBagID=function() return 0 end
    local ok,detail=api.CheckClicks({combined},{},{ui})
    equal(ok,false); assert(detail:find("vistos 0",1,true),detail)
    item(combined,{l=850,b=100,w=37,h=37,click=true,level=10})
    assert(api.CheckClicks({combined},{}))
    -- Controle da bolsa conferido: uma peça do escudo sobre o PortraitButton reprova e diz "controle".
    local cover=node("Frame",ui,{l=800,b=320,w=60,h=40,click=true,strata="HIGH"})
    ok,detail=api.CheckClicks({combined},{cover},nil,{[cover]="escudo 1"},{portrait})
    equal(ok,false); assert(detail:find("sobre controle",1,true),detail)
    cover.l=0; cover.b=0; cover.w=10; cover.h=10
    assert(api.CheckClicks({combined},{cover},nil,nil,{portrait}))
    -- Separadas e desalinhadas: ContainerFrameContainer → ContainerFrame1 e ContainerFrame2.
    local container=node("Frame",ui,{l=0,b=0,w=2560,h=1440})
    local bag1=node("Frame",container,{l=1000,b=85,w=200,h=200}); item(bag1,{l=1010,b=100,w=37,h=37,click=true,level=10})
    local bag2=node("Frame",container,{l=700,b=300,w=200,h=150}); item(bag2,{l=710,b=310,w=37,h=37,click=true,level=10})
    assert(api.CheckClicks({bag1,bag2},{}))
    -- Rolagem: botão parcialmente visível conta; só o que está inteiro fora da área visível é recorte.
    local scroll=node("ScrollFrame",ui,{l=0,b=0,w=100,h=100}); local child=node("Frame",scroll,{l=0,b=-200,w=100,h=300})
    local partial=item(child,{l=10,b=80,w=37,h=37,click=true,level=3})
    assert(api.CheckClicks({scroll},{}))
    partial.b=150
    ok,detail=api.CheckClicks({scroll},{},{ui})
    equal(ok,false); assert(detail:find("vistos 1",1,true) and detail:find("recorte 1",1,true),detail)
    -- Sem mouse e sem área entram no diagnóstico; botões fora das raízes informadas também.
    local box=node("Frame",ui,{l=0,b=0,w=50,h=50})
    item(box,{l=1,b=1,w=37,h=37,click=false,level=1}); item(box,{l=1,b=1,w=0,h=37,click=true,level=1})
    ok,detail=api.CheckClicks({box},{})
    equal(ok,false)
    assert(detail:find("vistos 2",1,true) and detail:find("sem mouse 1",1,true) and detail:find("sem área 1",1,true),detail)
    local empty=node("Frame",ui,{l=0,b=0,w=10,h=10})
    ok,detail=api.CheckClicks({empty},{},{ui})
    equal(ok,false); assert(detail:find("fora da raiz 6",1,true),detail)
    assert(#detail<=n.SelfTest.MAX_TEXT,"detalhe cabe no relatório")
end)

test("vão do escudo é a união exata das bolsas separadas, desalinhadas e sobrepostas",function()
    local n,node,ui=collectorScene()
    local screen=rect(0,0,1280,720)
    local function parts(pieces)
        local list={}
        for _,p in ipairs(pieces) do list[#list+1]=node("Frame",ui,{l=p.left,b=p.bottom,w=p.width,h=p.height,click=true}) end
        return list
    end
    local bags={rect(1000,85,270,200),rect(700,300,250,150),rect(1100,250,170,300)}
    assert(n.SelfTestAPI.CheckShield(screen,bags,parts(assert(n.NativeBags.Cover(1280,720,bags)))))
    -- O retângulo envolvente da 0.16.1 deixa um vão maior que a união e reprova.
    local box=rect(700,85,570,465)
    equal(n.SelfTestAPI.CheckShield(screen,bags,parts(n.NativeBags.Cover(1280,720,{box}))),false)
    -- Bolsa saindo da tela é recortada; sem bolsas, uma peça cobre tudo; tela sem medida não gera peças.
    local edge={rect(1200,-20,200,100)}
    assert(n.SelfTestAPI.CheckShield(screen,{rect(1200,0,80,80)},parts(n.NativeBags.Cover(1280,720,edge))))
    local whole=n.NativeBags.Cover(1280,720,{})
    equal(#whole,1); equal(whole[1].width,1280); equal(whole[1].height,720)
    equal(n.NativeBags.Cover(nil,720,bags),nil)
end)

-- O cliente simulado não desenha frames (sem UIParent): cada cena falha ao abrir e isso vira
-- resultado do relatório. O teste prova o ciclo de vida: todas as cenas tentadas, falhas
-- registradas, configurações restauradas, diário intacto e relatório limitado e serializável.
test("autoteste completo no cliente simulado: relatório, configurações restauradas e diário intacto",function()
    local c=selfTestClient()
    c.start(); c.flush()
    local journal,settings=serialize(c.saved()),serialize(c.settings())
    c.command("autoteste")
    equal(c.namespace.SelfTestAPI.Running(),true)
    assert(c.find(c.namespace.Text.selfTestStarted),"anúncio do início")
    -- Proteção ativa: tela coberta, mouse, rolagem e teclado capturados, teclas repassadas ao jogo.
    local shield=assert(c.namespace.SelfTestAPI.Guard())
    equal(shield.shown,true); equal(shield.strata,"FULLSCREEN_DIALOG"); equal(shield.mouse,true); equal(shield.wheel,true)
    -- Teclas consumidas pela camada: não chegam aos atalhos do jogo.
    equal(shield.keyboard,true); equal(shield.propagate,false); equal(shield.all,c.env.UIParent)
    equal(shield.propagateCalls,1)
    -- Um segundo pedido durante a execução é recusado; limpar também.
    c.command("autoteste"); assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_running,1,true))
    c.command("autoteste limpar"); assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_running,1,true))
    c.drainSelfTest()
    equal(c.namespace.SelfTestAPI.Running(),false)
    local run=c.root().runs[1]
    assert(run.status=="passed" or run.status=="failed",run.status)
    equal(run.clientVersion,"12.1.7"); equal(run.clientInterface,120107); equal(run.tocInterface,120107); equal(run.ratio,"16:9")
    equal(run.version,"0.86.1")
    local opened=0
    for _,failure in ipairs(run.failures) do if failure.check=="opened" then opened=opened+1 end end
    equal(opened,21) -- 7 cenas × 3 tamanhos (0.18.0: livro e modo de edição; 0.53.0: bolsa e bolsa_vendedor saíram)
    -- 0.22.0: toda abertura com print usa o Nerdistórias, único tema aprovado. Os seis aguardando revisão só medem
    -- a geometria do livro aberto; aqui o livro não abre, e a medida pulada fica registrada com o motivo.
    -- 0.23.0: sem a API de botões seguros, este cliente não monta os cantos; a cena "cantos" fica pulada com o motivo.
    -- 0.24.0: pelo mesmo motivo a cena "notificacoes" fica pulada com o motivo.
    equal(run.counts.skipped,10)
    local skippedStatus,external=false,false
    for _,note in ipairs(run.notes) do
        if note.scene=="barras_status" and note.check=="opened" then skippedStatus=true end
        if note.check=="taint_clean" and note.detail:find("taint.log",1,true) then external=true end
    end
    equal(skippedStatus,true); equal(external,true)
    for _,failure in ipairs(run.failures) do
        if failure.check=="opened" then equal(failure.theme,"nerdistorias") end
    end
    equal(table.concat(run.themes,","),"nerdistorias")
    assert(c.find("Temas exercitados (1)"),"resumo dos temas no chat")
    -- 0.59.2: o vendedor usa a aba Bolsas com a composição fictícia; nenhuma cena chama OpenAllBags, a sessão não fica
    -- contaminada (sem marca de taint). A janela de recarga continua: este cliente não tem bancos, e o relatório é
    -- gravado no próximo /reload.
    equal(run.sessionContaminated,false); equal(run.taintStartedAt,nil); equal(c.opened,0); equal(c.closed,0)
    equal(c.reloadWindow.shown,true); equal(c.reloads,0)
    local checked={}
    for _,failure in ipairs(run.failures) do checked[failure.check]=true end
    equal(checked.interface_version,nil); equal(checked.settings_restored,nil); equal(checked.journal_untouched,nil)
    equal(serialize(c.saved()),journal); equal(serialize(c.settings()),settings)
    equal(shield.shown,false)
    assert(c.find(c.namespace.Text.selfTestNext),"orientação para ler o relatório")
    assert(#run.failures<=c.namespace.SelfTest.MAX_FAILURES)
    roundtrip(c.root())
    c.command("autoteste limpar")
    equal(#c.root().runs,1)
    c.reloadButton.scripts.OnClick()
    equal(c.reloads,1)
    c.fire("PLAYER_LOGOUT")
    equal(run.taintEndedAt,nil)
end)

-- 0.20.0: o relatório é gravado no próximo /reload ou logout; Recarregar é atalho e Fechar dispensa a janela.
test("autoteste bancos: banco, Bando e guilda mantêm execuções e recusas separadas na sessão",function()
    local c=selfTestClient()
    c.start(); c.flush()
    local guildVisible=false
    c.namespace.AccountInventoryAPI.GuildOpen=function() return false end
    c.env.GuildBankFrame={IsShown=function() return guildVisible end}
    c.namespace.BankProof.Run=function(_,_,kind) return kind.." recusado na prova" end
    c.command("autoteste bancos"); drainBankTest(c)
    equal(#c.root().runs,2)
    equal(c.root().runs[1].bankKind,"bando")
    equal(c.root().runs[2].bankKind,"banco")
    guildVisible=true
    c.command("autoteste bancos"); drainBankTest(c)
    local runs=c.root().runs
    equal(#runs,3); equal(runs[1].bankKind,"guilda")
    equal(runs[1].bankEvidence[4],"motivo: guilda recusado na prova")
    equal(runs[2].bankEvidence[4],"motivo: bando recusado na prova")
    equal(runs[3].bankEvidence[4],"motivo: banco recusado na prova")
    assert(c.root().sentinel.cases.bank_proof_guild)
    assert(c.root().sentinel.cases.bank_proof_warband)
    assert(c.root().sentinel.cases.bank_proof_bank)
end)

test("autoteste bancos: aviso local precede a prova sem capturar câmera, roda ou teclas",function()
    local c=selfTestClient()
    c.start(); c.flush()
    local tab
    c.env.BankFrame={IsShown=function() return true end,BankPanel={GetSelectedTabID=function() return tab end}}
    local moves=0
    c.namespace.BankProof.Run=function() moves=moves+1; return "fim simulado" end
    c.command("autoteste bancos")
    local notice=assert(c.bankNotice)
    equal(moves,0)
    assert(notice.text.value:find("Prova do banco",1,true))
    assert(notice.text.value:find("8 segundos",1,true))
    tab=1
    notice.scripts.OnUpdate(notice,1.1)
    assert(notice.text.value:find("7 segundos",1,true))
    equal(notice.mouse,false); equal(notice.scripts.OnKeyDown,nil); equal(notice.scripts.OnMouseWheel,nil)
    for _,cover in ipairs(c.testFrames) do
        if cover.all==c.env.BankFrame then
            equal(cover.keyboard,nil); equal(cover.wheel,nil)
            assert(cover.scripts.OnMouseDown)
        end
    end
    notice.scripts.OnEvent(notice,"GLOBAL_REGION_MOUSE_DOWN",{},"RightButton")
    c.fire("QUEST_DETAIL")
    assert(c.namespace.SelfTestAPI.Running())
    equal(moves,0)
    drainBankTest(c)
    equal(moves,2); equal(notice.shown,false)
end)

test("autoteste bancos: só interações com banco ou itens interrompem e deixam motivo",function()
    local cases={
        {"bank_click_bank","clique na janela do banco"},
        {"bank_click_bags","clique na janela das bolsas ou dos itens"},
        {"bank_click_guild","clique na janela do banco da guilda",true},
        {"bank_guild_tab","troca de aba da guilda",true},
        {"bank_tab","troca de aba do banco"},
        {"bank_closed","banco fechado",true},
        {"bank_cursor","cursor com item"},
        {"combat","combate iniciado"},
    }
    for _,case in ipairs(cases) do
        local c=selfTestClient()
        c.start(); c.flush()
        local tab,cursor=1,nil
        local frame={IsShown=function() return true end}
        c.env.BankFrame=frame
        frame.BankPanel={GetSelectedTabID=function() return tab end}
        if case[3] then
            c.env.GuildBankFrame=frame
            c.env.BankFrame=nil
            c.namespace.AccountInventoryAPI.CurrentGuildTab=function() return tab end
        end
        local bag={IsShown=function() return true end}
        c.env.NerdWowBagWindow=bag
        c.env.GetCursorInfo=function() return cursor end
        local ran=false
        c.namespace.BankProof.Run=function() ran=true end
        c.command("autoteste bancos")
        local notice=assert(c.bankNotice)
        local code=case[1]
        if code=="combat" then c.fire("PLAYER_REGEN_DISABLED")
        elseif code=="bank_closed" then notice.scripts.OnEvent(notice,"GUILDBANKFRAME_CLOSED")
        elseif code=="bank_cursor" then cursor="item"; notice.scripts.OnUpdate(notice,.2)
        elseif code=="bank_tab" or code=="bank_guild_tab" then tab=2; notice.scripts.OnUpdate(notice,.2)
        elseif code=="bank_click_bank" then
            for _,cover in ipairs(c.testFrames) do
                if cover.all==frame then cover.scripts.OnMouseDown(cover,"LeftButton"); break end
            end
        else
            local parent=code=="bank_click_bags" and bag or frame
            notice.scripts.OnEvent(notice,"GLOBAL_REGION_MOUSE_DOWN",{GetParent=function() return parent end},"RightButton")
        end
        drainBankTest(c)
        equal(ran,false); equal(notice.shown,false)
        local applied
        for _,entry in ipairs(c.root().runs) do
            if entry.bankKind==(case[3] and "guilda" or "banco") then applied=entry end
        end
        equal(applied.reason,code)
        equal(applied.bankEvidence[4],"motivo: "..case[2])
        assert(applied.bankEvidence[1]:find("movimentos tentados: 0",1,true))
    end
end)

test("relatório do autoteste: carregamento registra o aparo e confere a abertura",function()
    local c=selfTestClient()
    c.env.NerdWow_SelfTest={schemaVersion=1,runs={
        savedRun(6,"bando"),savedRun(5,"banco"),savedRun(4),savedRun(3),savedRun(2),savedRun(1),
    }}
    c.start(); c.flush()
    equal(#c.root().runs,5)
    local diagnostic
    for _,entry in ipairs(c.env.NerdWow_Diagnostics.entries) do
        if entry.code=="self_test_runs_trimmed" then diagnostic=entry end
    end
    assert(diagnostic)
    equal(diagnostic.message,string.format(c.namespace.Text.selfTestRunsTrimmed,1))
    local summary
    c.namespace.BankProof.Run=function()
        summary=c.root().runs[1].counts.passed
        return "recusa simulada"
    end
    c.command("autoteste bancos"); drainBankTest(c)
    equal(summary,1)
    assert(c.root().sentinel.cases.bank_proof_warband)
end)

test("relatório do autoteste: recusa no chat identifica o relatório e preserva a raiz",function()
    local c=selfTestClient()
    local saved={schemaVersion=1,runs={savedRun(1,"outro")}}
    local before=serialize(saved)
    c.env.NerdWow_SelfTest=saved
    c.start(); c.flush()
    c.command("autoteste")
    assert(c.last():find("Relatório do autoteste indisponível",1,true))
    assert(c.last():find("tipo de prova de banco desconhecido",1,true))
    assert(not c.last():find("diário",1,true))
    equal(serialize(c.root()),before)
end)

test("autoteste: Recarregar é atalho; Fechar esconde a janela até o próximo pedido",function()
    local c=selfTestClient()
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    equal(c.reloadWindow.shown,true); equal(#c.reloadButtons,2)
    assert(c.find(c.namespace.Text.selfTestNext):find("/reload",1,true),"orientação sem passo manual obrigatório")
    c.reloadButtons[1].scripts.OnClick(); equal(c.reloadWindow.shown,false); equal(c.reloads,0)
    c.namespace.SelfTestAPI.InterfaceClosed(); c.flush(); equal(c.reloadWindow.shown,false)
    c.command("autoteste"); equal(c.reloadWindow.shown,true)
    assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_reload,1,true))
    c.reloadButton.scripts.OnClick(); equal(c.reloads,1)
end)

test("autoteste: relatório identifica tecla e comando; B abre e fecha a aba Bolsas; prints das quatro exibições",function()
    local c=selfTestClient({brokenBagBindings=true,bags=true})
    c.start(); c.flush()
    local gameSource=c.namespace.BagButtons.NewItemsSource()
    local realMemory=c.namespace.BagButtons.SeenMemory()
    c.command("autoteste"); c.drainSelfTest()
    -- 0.56.3: no fim, a bolsa volta à marca de item novo do jogo (durante o autoteste ela só lê, sem tirar).
    equal(c.namespace.BagButtons.NewItemsSource(),gameSource,"fonte de itens novos devolvida")
    -- 0.56.4: e à memória real dos itens vistos, sem nada gravado nela.
    equal(c.namespace.BagButtons.SeenMemory(),realMemory,"memória de itens vistos devolvida")
    for _,char in pairs((c.env.NerdWow_Inventory or {}).chars or {}) do equal(char.newSeen,nil,"autoteste gravou itens vistos") end
    local run=c.root().runs[1]
    local failures={}
    for _,failure in ipairs(run.failures) do
        if failure.check=="bag_binding" then failures[#failures+1]=failure end
        -- 0.53.0: sem variante no nome (as cenas bolsas_* só existem com a troca ligada).
        if failure.scene and (failure.scene:find("^bolsas") or failure.scene:find("^itens_lista")) then equal(failure.variant,nil) end
    end
    equal(#failures,1)
    equal(failures[1].detail,"OPENALLBAGS"); equal(failures[1].region,"B"); equal(failures[1].scene,"bolsas")
    for _,failure in ipairs(run.failures) do
        for _,check in ipairs({"bag_key_opens_bags","bag_key_closes","combat_toggle","toggle_unblocked","native_bags_hidden"}) do
            assert(failure.check~=check,check..": "..tostring(failure.detail))
        end
        assert(failure.scene~="bolsas" or failure.check~="internal_error",tostring(failure.detail))
    end
    assert(c.bagsState.clicks>=8,"cliques no atalho: "..tostring(c.bagsState.clicks))
    -- Um print por exibição e tamanho de texto, e a aba Itens nos três tamanhos, com a hora no nome do arquivo.
    local shots={}
    for _,entry in ipairs(run.shots or {}) do
        if entry.scene:find("^bolsas_") or entry.scene=="itens_lista" then
            shots[entry.scene]=(shots[entry.scene] or 0)+1; equal(entry.outcome,"ok"); assert(entry.stamp:match("^%d%d%d%d%d%d_%d%d%d%d%d%d$"))
        end
    end
    for _,id in ipairs({"bolsas_por_bolsa","bolsas_bolsa_unica","bolsas_por_categoria","bolsas_por_expansao","itens_lista"}) do
        equal(shots[id],3,id)
    end
    equal(c.bagsState.shown,false)
    equal(c.bagsState.fixture,nil,"fixture devolvida")
    -- 0.56.3: item novo (fonte fictícia) deixa de ser novo ao passar o mouse e ao fechar, e não volta ao reabrir.
    local newItems
    for _,failure in ipairs(run.failures) do if failure.check=="bag_new_items" then newItems=failure.detail or "reprovada" end end
    equal(newItems,nil,"bag_new_items")
    assert((c.bagsState.newItemsSeen or 0)>0,"a conferência bag_new_items não rodou")
    -- 0.57.1: brilho preso ao entrar no mundo: relog com a marca por um instante, GUID atrasado, nenhuma região acesa sem
    -- autorização nos botões e o template acendendo sozinho (BattlepayItemTexture, newitemglowAnim) apagado ao reabrir.
    for _,check in ipairs({"bag_glow_relog","bag_glow_authorized","bag_glow_template"}) do
        for _,list in ipairs({run.failures,run.notes}) do
            for _,entry in ipairs(list) do assert(entry.check~=check,check..": "..tostring(entry.detail)) end
        end
    end
    local battlepay=c.bagsState.placed[1].BattlepayItemTexture
    equal(battlepay.shown,false,"BattlepayItemTexture visível depois do autoteste")
    -- 0.56.4: cada caminho de fechamento lembra os itens vistos e tira a marca do jogo.
    for _,list in ipairs({run.failures,run.notes}) do
        for _,entry in ipairs(list) do
            assert(entry.check~="bag_new_items_close",tostring(entry.region)..": "..tostring(entry.detail))
        end
    end
end)

-- 0.55.1: o cliente devolve 134400 (interrogação vermelha) para itemID inexistente; a 0.54.0 trocava por ela o ícone dos
-- itens fictícios com ID inventado. Nenhuma casa nem linha de bolsas_*, itens_lista e janelas_bolsas recebe a interrogação.
test("autoteste: dados fictícios de bolsas e itens nunca recebem o ícone de interrogação",function()
    local c=selfTestClient({bags=true})
    c.start(); c.flush()
    c.env.C_Item=c.env.C_Item or {}
    local asked=0
    c.env.C_Item.GetItemIconByID=function(id) asked=asked+1; return id>100000 and 134400 or 1000000+id end
    local seen={}
    local use=c.namespace.BagsWindowUI.UseFixture
    c.namespace.BagsWindowUI.UseFixture=function(data) if data then seen[#seen+1]=data end; return use(data) end
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    assert(asked>0 and #seen>0,"a cena de bolsas não usou os dados fictícios")
    for _,data in ipairs(seen) do
        for key,item in pairs(data.info) do
            assert(item.icon~=nil and item.icon~=134400 and not tostring(item.icon):lower():find("questionmark",1,true),key..": "..tostring(item.icon))
            if item.itemID<=100000 then equal(item.icon,1000000+item.itemID) end
        end
    end
    for _,failure in ipairs(run.failures) do assert(failure.check~="fixture_icons",tostring(failure.detail)) end
end)

-- 0.22.0: livro com print só no Nerdistórias, nos três tamanhos e quatro cenas; os seis temas aguardando revisão
-- medem a geometria de um capítulo cada, sem print, com o livro ainda aberto.
test("autoteste: livro fotografado no Nerdistórias e temas aguardando revisão só na geometria",function()
    local c=selfTestClient()
    c.start(); c.flush()
    local UI=c.namespace.ConfigurationUI
    local state={shown=false,opens=0,chapter=nil,visits={}}
    -- Superfície mínima: um frame visível, sem regiões, dentro da tela.
    local surface={IsVisible=function() return state.shown end,GetRect=function() return 100,100,800,500 end,
        GetObjectType=function() return "Frame" end,GetAlpha=function() return 1 end}
    UI.Open=function() state.shown=true; state.opens=state.opens+1; return true end
    UI.Close=function() state.shown=false end
    UI.Surface=function() return state.shown and surface or nil end
    UI.Select=function(chapter)
        state.chapter=chapter
        state.visits[#state.visits+1]=c.settings().theme.."/"..chapter.."/"..c.settings().textSize
    end
    local frost={GetRect=function() return 120,120,760,460 end,IsShown=function() return c.settings().glassFrost~="off" end}
    UI.View=function() return {Parts=function() return {theme=c.settings().theme,
        window={frame=surface,frost=frost,glass=c.settings().theme=="nerdistorias"}} end} end
    local samples,activeSample=0,nil
    UI.SetSampleProfileForTest=function(value) activeSample=value; if value then samples=samples+1 end end
    c.settings().glassFrost="off"
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    local shots={}
    for _,entry in ipairs(run.shots or {}) do
        if entry.scene:find("^livro_") then
            equal(entry.theme,"nerdistorias")
            shots[entry.scene.."/"..entry.textSize]=true
        end
    end
    for _,scene in ipairs({"livro_general","livro_cards","livro_themes","livro_profiles","livro_profiles_on","livro_profiles_pending","livro_character","livro_center","livro_pet","livro_stance","livro_chat"}) do
        for _,size in ipairs({85,100,130}) do assert(shots[scene.."/"..size],"sem print: "..scene.." "..size) end
    end
    equal(shots["livro_fosco_leve/100"],true); equal(shots["livro_fosco_forte/100"],true)
    equal(samples,1); equal(activeSample,nil); equal(c.settings().glassFrost,"off")
    -- Geometria dos seis: um capítulo cada, em rodízio de capítulo e tamanho, numa abertura só.
    local pending={}
    for _,visit in ipairs(state.visits) do
        local theme=visit:match("^([^/]+)")
        if theme~="nerdistorias" then pending[#pending+1]=visit end
    end
    equal(table.concat(pending,","),"neutral/general/85,quelthalas/cards/100,alliance/themes/130,horde/profiles/85,"
        .."druid/character/100,hunter/center/130")
    equal(state.opens,4) -- uma por tamanho no Nerdistórias e uma só para os seis temas
    local themes={}
    for _,key in ipairs(run.themes) do themes[key]=true end
    for _,key in ipairs(c.namespace.DialogueThemes.ORDER) do assert(themes[key],"tema sem geometria: "..key) end
    for _,failure in ipairs(run.failures) do
        if failure.check=="theme" or failure.check=="glass_frost" then error(tostring(failure.detail)) end
    end
    equal(state.shown,false)
end)

-- 0.56.2: as cenas medem as janelas no tamanho e na posição padrão; a posição, o tamanho e o winState do jogador voltam
-- exatamente como estavam, no fim e numa interrupção (combate no meio das cenas).
test("autoteste: janelas no tamanho padrão durante as cenas e estado do jogador devolvido, inclusive interrompido",function()
    for _,interrupt in ipairs({false,true}) do
        local c=selfTestClient({bags=true})
        c.start(); c.flush()
        local P=c.namespace.Window.profiles
        local layout=P.Pieces()
        layout.qlog={x=-5,y=1,w=150,h=70}; layout.accountItems={w=190,h=78}; layout.quest={x=-41,y=1.5}
        assert(P.SetPieces(layout))
        local state="economy:mode=n1,tab=n2;qlog:mode=n1,sort=n1"
        local root=c.settings()
        root.winState=state
        for _,profile in pairs(root.profiles or {}) do if profile.values then profile.values.winState=state end end
        local before=serialize(c.settings())
        local seen
        c.command("autoteste")
        c.drainSelfTest(function()
            if c.namespace.SelfTestAPI.Running() and not seen and c.bagsState.shown then
                seen={pieces=P.Pieces(),state=c.settings().winState}
                return interrupt
            end
        end)
        if interrupt then c.fire("PLAYER_REGEN_DISABLED"); c.inCombat=true; c.inCombat=false end
        c.drainSelfTest()
        assert(seen,"as cenas não chegaram às bolsas")
        equal(seen.pieces.qlog,nil,"tamanho do jogador nas cenas"); equal(seen.pieces.accountItems,nil)
        equal(seen.pieces.quest.x,-41,"peça que não é janela fica"); equal(seen.state,"")
        local run=c.root().runs[1]
        if interrupt then equal(run.reason,"combat") else equal(run.reason,nil) end
        equal(serialize(c.settings()),before)
        equal(P.Pieces().qlog.w,150); equal(c.settings().winState,state)
        for _,r in ipairs(run.failures) do
            assert(r.check~="windows_restored",tostring(r.detail))
        end
    end
end)

test("autoteste: combate interrompe, registra e restaura; Interface divergente reprova",function()
    local c=selfTestClient({clientInterface=120108})
    c.start(); c.flush()
    local settings=serialize(c.settings())
    c.command("autoteste")
    equal(c.namespace.SelfTestAPI.Running(),true)
    c.fire("PLAYER_REGEN_DISABLED"); c.inCombat=true
    equal(c.namespace.SelfTestAPI.Running(),false); equal(c.namespace.SelfTestAPI.Guard().shown,false)
    local run=c.root().runs[1]
    equal(run.status,"interrupted"); equal(run.reason,"combat")
    equal(run.failures[1].check,"interface_version")
    equal(run.failures[1].detail,"cliente 12.1.7 (Interface 120108), TOC 120107; regra da versão indica 120107")
    equal(serialize(c.settings()),settings)
    assert(c.find(c.namespace.Text.selfTestReasons.combat),"motivo informado no chat")
    -- Retomadas pendentes de antes da interrupção não fazem nada.
    c.drainSelfTest()
    equal(c.root().runs[1].status,"interrupted"); equal(#c.root().runs,1)
    c.inCombat=false
    -- Clique, rolagem ou tecla do jogador interrompem antes de alcançar qualquer botão real.
    for _,input in ipairs({{"OnMouseDown","LeftButton"},{"OnMouseWheel",-1},{"OnKeyDown","1"}}) do
        c=selfTestClient(); c.start(); c.flush()
        c.command("autoteste"); equal(c.namespace.SelfTestAPI.Running(),true)
        local shield=c.namespace.SelfTestAPI.Guard(); equal(shield.shown,true)
        shield.scripts[input[1]](shield,input[2])
        equal(c.namespace.SelfTestAPI.Running(),false); equal(shield.shown,false)
        equal(c.root().runs[1].status,"interrupted"); equal(c.root().runs[1].reason,"player_input")
    end
    equal(#c.root().runs,1)
    -- Conversa real com NPC também interrompe.
    c=selfTestClient(); c.start(); c.flush()
    c.command("autoteste"); equal(c.namespace.SelfTestAPI.Running(),true)
    c.fire("GOSSIP_SHOW")
    equal(c.root().runs[1].reason,"interaction"); equal(c.namespace.SelfTestAPI.Guard().shown,false)
    -- Proteção órfã (sem execução) some ao primeiro toque, inclusive tecla.
    local shield=c.namespace.SelfTestAPI.Guard()
    for _,input in ipairs({{"OnMouseDown","LeftButton"},{"OnKeyDown","ESCAPE"}}) do
        shield.shown=true; shield.scripts[input[1]](shield,input[2]); equal(shield.shown,false)
    end
    c.drainSelfTest()
    -- A propagação foi ajustada uma única vez, na criação; nunca mais, nem em combate.
    equal(shield.propagateCalls,1); equal(shield.propagate,false)
end)

test("erro interno numa cena é registrado e as cenas seguintes rodam; camada some ao fim e por erro ao começar",function()
    local clean=selfTestClient(); clean.start(); clean.flush(); clean.command("autoteste"); clean.drainSelfTest()
    local total=clean.root().runs[1].counts.checks
    local c=selfTestClient()
    c.start(); c.flush()
    local settings=serialize(c.settings())
    -- Erro dentro da primeira cena: internal_error da cena, Diagnóstico, cena desfeita e as demais rodam.
    c.namespace.SelfTestFixtures.Gossip=function() error("fixture quebrada") end
    c.command("autoteste"); c.drainSelfTest()
    equal(c.namespace.SelfTestAPI.Running(),false); equal(c.namespace.SelfTestAPI.Guard().shown,false)
    local run=c.root().runs[1]
    equal(run.status,"failed"); equal(run.reason,nil)
    local internal
    for _,failure in ipairs(run.failures) do if failure.check=="internal_error" then internal=internal or failure end end
    assert(internal and internal.scene=="conversa" and internal.detail:find("fixture quebrada",1,true),
        "internal_error da cena conversa: "..checks(run.failures).." | "..tostring(internal and internal.scene).." | "..tostring(internal and internal.detail))
    assert(run.counts.checks>total*.8,string.format("%d de %d verificações",run.counts.checks,total))
    local recorded=false
    for _,entry in ipairs(c.diagnostics().entries) do if entry.code=="self_test_failed" then recorded=true end end
    assert(recorded,"self_test_failed no Diagnóstico")
    equal(serialize(c.settings()),settings)
    -- Erro antes de a execução existir: recusa, camada desfeita, nenhuma execução nova.
    c=selfTestClient(); c.start(); c.flush()
    local runs=#c.root().runs
    c.namespace.Wow.Version=function() error("versão indisponível") end
    c.command("autoteste")
    equal(c.namespace.SelfTestAPI.Running(),false); equal(c.namespace.SelfTestAPI.Guard().shown,false)
    assert(c.last():find(c.namespace.Text.selfTestReasons.internal_error,1,true),c.last())
    equal(#c.root().runs,runs)
end)

test("autoteste roda o comércio com a aba Bolsas fictícia, informa a variante e devolve a preferência",function()
    local c=selfTestClient()
    c.start(); c.flush()
    local original=c.settings().bagEnabled
    local settings=serialize(c.settings())
    -- taintLog já ligado: nada é escrito (a CVar simulada nem tem SetCVar).
    c.env.C_CVar={GetCVar=function(name) if name=="taintLog" then return "1" end end}
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(run.taintLog,1); equal(run.taintLogControl,"already_on"); equal(run.taintLogApplied,nil); equal(run.mode,nil); assert(run.reason~="internal_error",tostring(run.reason))
    local variants={}
    for _,entry in ipairs(run.failures) do
        if entry.scene=="vendedor" then variants[entry.scene]=entry.variant
        else equal(entry.variant,nil,"variante só no vendedor: "..tostring(entry.scene)) end
    end
    -- 0.59.2: o vendedor roda com a troca da bolsa ligada (a aba Bolsas com a composição fictícia ao lado da loja).
    equal(variants.vendedor,"ligada")
    -- A preferência do jogador volta ao valor original, chave por chave.
    equal(c.settings().bagEnabled,original); equal(serialize(c.settings()),settings)
    for _,entry in ipairs(run.failures) do assert(entry.check~="settings_restored","preferências restauradas") end
    -- Sem a CVar legível, o relatório deixa taintLog vazio.
    c=selfTestClient(); c.start(); c.flush()
    c.env.C_CVar=nil
    c.command("autoteste"); c.drainSelfTest()
    equal(c.root().runs[1].taintLog,nil)
end)

-- 0.59.2: nenhuma cena abre as bolsas da Blizzard (o vendedor usa a aba Bolsas fictícia): uma interrupção por combate
-- ou entrada do jogador termina a execução sem marcar a sessão; o relatório continua esperando o /reload.
test("autoteste interrompido por combate ou entrada não abre as bolsas da Blizzard nem marca a sessão",function()
    for _, reason in ipairs({"combat","player_input"}) do
        local c=selfTestClient()
        c.start(); c.flush()
        c.command("autoteste")
        -- Interrompe no meio: assim que a primeira cena registra algo.
        c.drainSelfTest(function() local r=c.root().runs[1]; return r and r.counts and (r.counts.checks or 0) > 0 end)
        if reason=="combat" then c.fire("PLAYER_REGEN_DISABLED"); c.inCombat=true end
        if reason=="player_input" then
            local guard=c.namespace.SelfTestAPI.Guard()
            guard.scripts.OnMouseDown(guard)
        end
        c.drainSelfTest()
        local run=c.root().runs[1]
        equal(run.reason,reason); equal(run.sessionContaminated,false); equal(c.opened,0); equal(c.closed,0)
        equal(c.reloadWindow.shown,true); equal(c.reloads,0)
        c.command("autoteste")
        assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_reload,1,true))
        equal(#c.root().runs,1)
    end
end)

test("autoteste registra as verificações da bolsa ao lado da loja quando ela não abre",function()
    local c=selfTestClient()
    c.start(); c.flush()
    c.env.OpenAllBags=nil
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(run.sessionContaminated,false); equal(run.counts.skipped,10)
    local checks={}
    for _,entry in ipairs(run.failures) do checks[entry.check]=(checks[entry.check] or 0)+1 end
    -- Só o vendedor (três tamanhos) põe uma bolsa ao lado da loja; sem a aba Bolsas neste cliente, as quatro
    -- verificações reprovam com o motivo (bags_hidden era da bolsa de pergaminho, que saiu na 0.53.0).
    equal(checks.bags_visible,3); equal(checks.bags_clear,3); equal(checks.bags_hidden,nil)
    equal(checks.bags_clickable,3); equal(checks.bags_shield,3)
end)

test("autoteste não começa sem a proteção contra cliques e não grava execução",function()
    local c=selfTestClient({brokenGuard=true})
    c.start(); c.flush()
    c.command("autoteste")
    equal(c.namespace.SelfTestAPI.Running(),false)
    assert(c.last():find(c.namespace.Text.selfTestReasons.self_test_guard,1,true),c.last())
    equal(#c.root().runs,0)
end)

-- taintLog (0.16.2): C_CVar.SetCVar fora de combate, nunca /console. Liga no início, guarda o original
-- na raiz do relatório, mantém até a recarga e restaura na sessão seguinte; a opção do livro mantém ligado.
local function cvarClient(value,options)
    options=options or {}
    local c=selfTestClient()
    c.cvar={taintLog=value}; c.sets={}
    c.env.C_CVar={GetCVar=function(name) return c.cvar[name] end,
        GetCVarInfo=function(name) return c.cvar[name],"0",false,false,options.readOnly==true,false,options.readOnly==true end,
        SetCVar=function(name,v)
            equal(name,"taintLog"); assert(not c.inCombat,"SetCVar em combate")
            c.sets[#c.sets+1]=v
            if options.refuse then return false end
            c.cvar[name]=v; return true
        end}
    return c
end
test("autoteste liga o taintLog, guarda o original e restaura depois da recarga; a opção do livro mantém ligado",function()
    local c=cvarClient("0"); c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(run.taintLog,0); equal(run.taintLogApplied,1); equal(run.taintLogControl,"applied")
    equal(c.cvar.taintLog,"1"); equal(c.root().taintLogRestore,0)
    -- Mesma sessão: nova entrada no mundo ou fim de combate não restauram antes da recarga.
    c.fire("PLAYER_ENTERING_WORLD",false,false); c.fire("PLAYER_REGEN_ENABLED")
    equal(c.cvar.taintLog,"1"); equal(run.taintLogRestored,nil)
    -- Sessão seguinte: o valor original volta e o relatório registra.
    local saved=roundtrip(c.root())
    local after=cvarClient("1"); after.env.NerdWow_SelfTest=saved
    after.start(); after.flush()
    equal(after.cvar.taintLog,"0"); equal(saved.taintLogRestore,nil); equal(saved.runs[1].taintLogRestored,"restored")
    -- Com a opção ligada, a CVar continua ligada e a restauração é dispensada.
    local kept=cvarClient("1"); kept.env.NerdWow_SelfTest=roundtrip(c.root()); kept.settings().taintLogAlways=true
    kept.start(); kept.flush()
    equal(kept.cvar.taintLog,"1"); equal(#kept.sets,0); equal(kept.root().runs[1].taintLogRestored,"kept")
    -- A opção liga o registro em toda entrada no mundo, fora de combate.
    local fresh=cvarClient("0"); fresh.settings().taintLogAlways=true
    fresh.inCombat=true; fresh.start(); equal(fresh.cvar.taintLog,"0")
    fresh.inCombat=false; fresh.fire("PLAYER_REGEN_ENABLED"); equal(fresh.cvar.taintLog,"1")
end)
test("recusa da API ao taintLog fica registrada e nada é guardado para restaurar",function()
    for _,case in ipairs({{{refuse=true},"refused:rejected",1},{{readOnly=true},"refused:read_only",0}}) do
        local c=cvarClient("0",case[1]); c.start(); c.flush()
        c.command("autoteste"); c.drainSelfTest()
        local run=c.root().runs[1]
        equal(run.taintLogApplied,nil); equal(run.taintLogControl,case[2]); equal(#c.sets,case[3])
        equal(c.root().taintLogRestore,nil); equal(c.cvar.taintLog,"0")
        assert(run.reason~="internal_error",tostring(run.reason))
    end
end)

-- 0.59.2: escala de referência. O autoteste guarda useUiScale, uiScale e a Escala da interface do jogador, aplica
-- uiScale 0,64 (com a Escala da interface em 100), grava a escala em cada print e devolve tudo no fim; numa queda ou
-- num fim em combate, a sessão seguinte (ou o fim do combate) devolve.
local function scaleClient(use,scale,options)
    options=options or {}
    local c=selfTestClient({bags=true})
    c.cvar={useUiScale=use,uiScale=scale}; c.sets={}
    c.env.C_CVar={GetCVar=function(name) return c.cvar[name] end,
        SetCVar=function(name,value)
            assert(not c.inCombat,"SetCVar em combate: "..name)
            c.sets[#c.sets+1]=name.."="..value
            if options.refuse==name then return false end
            c.cvar[name]=value; return true
        end}
    -- O UIParent segue as CVars como o cliente (sem useUiScale, a escala do monitor: 768/1440).
    -- O dublê do UIParent é um valor simples: este lê a escala. (Escala da interface: c.settings().interfaceScale.)
    local parent=c.env.UIParent
    if type(parent)~="table" then parent={}; c.env.UIParent=parent end
    -- A cena de chat exige o renderizador de mensagens, além do quadro de escala.
    local chat=t.chatScene()
    local real=c.namespace.ChatUI
    local fixture=chat.uiChat
    local sends=0
    chat.r.env.C_ChatInfo={
        InChatMessagingLockdown=function() return false end,
        SendChatMessage=function() sends=sends+1 end,
    }
    real.UseFixture=function(index)
        equal(sends,0)
        chat.settings.Set("textSize",c.settings().textSize)
        chat.settings.Set("interfaceScale",c.settings().interfaceScale)
        local frame,tab,notice,list=fixture.UseFixture(index)
        if list and list.scripts.OnUpdate then list.scripts.OnUpdate(list,.01) end
        if index then
            for _,widget in ipairs(chat.r.frames) do
                if widget.kind=="EditBox" and widget.maxLetters==255 then
                    widget.scripts.OnEnterPressed(widget)
                end
            end
            chat.button("Enviar").scripts.OnClick()
            equal(sends,0)
        end
        return frame,tab,notice,list
    end
    real.Fixture=fixture.Fixture
    real.Unread=fixture.Unread
    parent.GetEffectiveScale=function()
        if c.cvar.useUiScale=="1" then return tonumber(c.cvar.uiScale) end
        return 768/1440
    end
    return c
end
local function checked(run,check)
    for _,failure in ipairs(run.failures) do if failure.check==check then return failure end end
end
test("autoteste aplica a escala de referência 0,64 com Escala da interface 80, grava em cada print e devolve a do jogador",function()
    local c=scaleClient("0","0.8")
    c.start(); c.flush(); c.settings().interfaceScale=115
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(run.shotScale,.64); equal(run.scaleControl,"applied"); equal(run.shotInterfaceScale,80)
    assert(#run.shots>0,"nenhum print")
    local chatShots=0
    for _,entry in ipairs(run.shots) do
        if entry.scene:find("^chat_") then chatShots=chatShots+1 end
    end
    equal(chatShots,39); equal(checked(run,"chat_align"),nil,"alinhamento da aba Sistema")
    -- Com a escala igual à da execução, o print não repete os campos (relatório compacto).
    for _,entry in ipairs(run.shots) do equal(entry.uiScale,nil,entry.scene); equal(entry.interfaceScale,nil,entry.scene) end
    equal(checked(run,"ui_scale_reference"),nil); equal(checked(run,"ui_scale_restored"),nil)
    equal(c.cvar.useUiScale,"0"); equal(c.cvar.uiScale,"0.8"); equal(c.settings().interfaceScale,115)
    equal(c.root().uiScaleRestore,nil); equal(run.uiScaleRestored,"restored")
    -- Jogador já em 0,64 e 80%: nada a aplicar. Em 0,64 com 100%, a Escala da interface é aplicada e devolvida.
    local same=scaleClient("1","0.64"); same.start(); same.flush(); same.settings().interfaceScale=80
    same.command("autoteste"); same.drainSelfTest()
    equal(same.root().runs[1].scaleControl,"same"); equal(same.cvar.uiScale,"0.64"); equal(same.cvar.useUiScale,"1")
    local nerd=scaleClient("1","0.64"); nerd.start(); nerd.flush(); nerd.settings().interfaceScale=100
    nerd.command("autoteste"); nerd.drainSelfTest()
    equal(nerd.root().runs[1].scaleControl,"applied"); equal(nerd.root().runs[1].shotInterfaceScale,80); equal(nerd.settings().interfaceScale,100)
end)
test("escala de referência recusada avisa e marca a execução; queda e combate devolvem a do jogador depois",function()
    local c=scaleClient("0","0.8",{refuse="uiScale"})
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(run.scaleControl,"refused:cvar"); assert(checked(run,"ui_scale_reference"),"recusa sem reprovação")
    assert(table.concat(c.messages,"\n"):find("escala diferente",1,true),"sem aviso no chat")
    equal(c.cvar.useUiScale,"0"); equal(c.root().uiScaleRestore,nil)
    -- Queda: a guarda ficou no relatório com a escala de referência em vigor; a sessão seguinte devolve.
    local saved=roundtrip(c.root())
    saved.uiScaleRestore={useUiScale="0",uiScale="0.8",interfaceScale=115}
    local after=scaleClient("1","0.64"); after.env.NerdWow_SelfTest=saved
    after.inCombat=true; after.start(); after.flush()
    equal(after.cvar.uiScale,"0.64"); assert(after.root().uiScaleRestore,"guarda perdida em combate")
    after.inCombat=false; after.fire("PLAYER_REGEN_ENABLED")
    equal(after.cvar.useUiScale,"0"); equal(after.cvar.uiScale,"0.8"); equal(after.settings().interfaceScale,115)
    equal(after.root().uiScaleRestore,nil); equal(after.root().runs[1].uiScaleRestored,"restored")
end)

-- 0.24.2: privacidade dos prints (Integration/ShotPrivacy.lua). Em todo print o chat, os nomes e placas de outros
-- jogadores, o grupo e o alvo jogador estão escondidos; depois tudo volta exatamente como estava, também quando o
-- autoteste é interrompido (combate, Esc, erro) e no login seguinte a uma queda.
local PRIVATE_CVARS={UnitNameFriendlyPlayerName="1",UnitNameEnemyPlayerName="1",UnitNameFriendlyMinionName="0",
    UnitNameEnemyMinionName="1",UnitNamePlayerGuild="1",nameplateShowFriendlyPlayers="1",nameplateShowEnemies="1",
    chatBubbles="1",chatBubblesParty="0"}
local PRIVATE_FRAMES={"NerdWowChat","ChatFrame1","ChatFrame1Tab","ChatFrame1EditBox","ChatFrame2","ChatFrame2Tab","ChatFrame2EditBox",
    "ChatFrame11","ChatFrame11Tab","ChatFrame11EditBox","GeneralDockManager","ChatFrameMenuButton","ChatFrameChannelButton",
    "QuickJoinToastButton","ChatAlertFrame","RaidWarningFrame","RaidBossEmoteFrame","UIErrorsFrame","PartyFrame","TargetFrame","FriendsFrame"}
local function privacyClient(options)
    options=options or {}
    local c=selfTestClient({bags=true})
    c.cvar={taintLog="1"}
    for name,value in pairs(options.cvars or PRIVATE_CVARS) do c.cvar[name]=value end
    c.env.C_CVar={GetCVar=function(name) return c.cvar[name] end,
        SetCVar=function(name,value)
            assert(not c.inCombat,"SetCVar em combate: "..name)
            if options.refuse==name then return false end
            c.cvar[name]=value; return true
        end}
    c.frames={}
    local function frame(name,alpha,shown)
        local f={name=name,alpha=alpha,shown=shown~=false}
        function f:GetAlpha() return self.alpha end
        -- options.quantize: como o cliente, o alfa fica em passos de 1/255 (SetAlpha(.3) lê .298).
        function f:SetAlpha(value) self.alpha=options.quantize and math.floor(value*255)/255 or value end
        function f:IsShown() return self.shown end
        function f:IsVisible() return self.shown end
        function f:GetEffectiveAlpha() return self.alpha end
        c.frames[name]=f; c.env[name]=f
        return f
    end
    -- Abas do chat com o alfa do desvanecimento da Blizzard; uma janela temporária de sussurro (ChatFrame11).
    for _,name in ipairs(PRIVATE_FRAMES) do frame(name,name:find("Tab$") and .4 or 1) end
    frame("FocusFrame",1,false)
    c.env.CHAT_FRAMES={"ChatFrame1","ChatFrame2","ChatFrame11"}
    c.env.NUM_CHAT_WINDOWS=2
    -- Alvo: outro jogador.
    local exists=c.env.UnitExists
    c.env.UnitExists=function(unit) if unit=="npc" then return exists(unit) end; return unit=="target" end
    c.env.UnitIsPlayer=function(unit) return unit=="target" end
    c.env.UnitIsUnit=function() return false end
    -- Este cliente não desenha: a cena bolsas (duplo fakeBags) é a que chega ao print.
    c.originals={}
    for name,f in pairs(c.frames) do c.originals[name]=f.alpha end
    -- Em cada print: o que estava visível e não devia.
    c.shotsTaken=0; c.leaks={}
    local screenshot=c.env.Screenshot
    c.env.Screenshot=function()
        c.shotsTaken=c.shotsTaken+1
        for _,name in ipairs(PRIVATE_FRAMES) do
            if c.frames[name].alpha~=0 then c.leaks[#c.leaks+1]=name.."@"..c.shotsTaken end
        end
        for name in pairs(PRIVATE_CVARS) do
            if c.cvar[name]~="0" then c.leaks[#c.leaks+1]=name.."@"..c.shotsTaken end
        end
        if options.onShot then options.onShot(c) end
        screenshot()
    end
    function c.assertRestored()
        for name,f in pairs(c.frames) do equal(f.alpha,c.originals[name],"alfa de "..name) end
        for name,value in pairs(options.cvars or PRIVATE_CVARS) do equal(c.cvar[name],value,"CVar "..name) end
        equal(c.root().shotCVarsRestore,nil)
    end
    return c
end
local function failed(run,check)
    local list={}
    for _,failure in ipairs(run.failures) do if failure.check==check then list[#list+1]=failure end end
    return list
end

test("autoteste: confirmação aos 36 s não se mistura com o pedido seguinte",function()
    local c=privacyClient()
    local after,shot=c.env.C_Timer.After,c.env.Screenshot
    local elapsed,waiting=0,false
    c.env.C_Timer.After=function(delay,fn)
        after(delay,function()
            if waiting and delay==.25 then
                elapsed=elapsed+delay
                if elapsed>=36 then waiting=false; shot() end
            end
            fn()
        end)
    end
    c.env.Screenshot=function()
        assert(not waiting,"segundo pedido antes da confirmação")
        if elapsed==0 then waiting=true else shot() end
    end
    c.start(); c.flush(); c.command("autoteste"); c.drainSelfTest()
    equal(elapsed,36); equal(c.root().runs[1].shots[1].outcome,"ok")
    c.assertRestored()
end)

test("autoteste: em todo print o chat, os nomes, o grupo e o alvo jogador estão escondidos e tudo volta depois",function()
    local c=privacyClient()
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    assert(c.shotsTaken>0,"nenhum print")
    equal(#c.leaks,0,table.concat(c.leaks,", "))
    equal(#failed(run,"shot_private"),0); equal(#failed(run,"shot_restored"),0)
    c.assertRestored()
    -- O foco escondido (sem unidade) não foi tocado; a CVar já desligada não foi regravada.
    equal(c.frames.FocusFrame.alpha,1)
end)

test("economia: autoteste fotografa dados fictícios das duas abas sem vazar o chat",function()
    local c=privacyClient()
    c.start(); c.flush()
    c.env.C_CurrencyInfo={}
    c.env.C_MountJournal={}
    c.env.C_QuestLog.GetNumQuestLogEntries=function() return 0 end
    local shown,fixture,tab,mode
    local menuOpen,cornerClicks,menuClicks=false,0,0
    c.namespace.CornersUI.OpenMenu=function() menuOpen=true end
    c.namespace.CornersUI.CloseList=function() menuOpen=false end
    c.namespace.CornersUI.Query=function() end
    c.namespace.CornersUI.Surface=function() return {
        buttons={quests={IsVisible=function() return true end,Click=function() shown=true; cornerClicks=cornerClicks+1 end},collections={IsVisible=function() return true end,Click=function() shown=true; cornerClicks=cornerClicks+1 end},economy={IsVisible=function() return true end,Click=function() shown=true; cornerClicks=cornerClicks+1 end}},
        menuRows={qlog={IsVisible=function() return menuOpen end,Click=function() shown=true; menuClicks=menuClicks+1 end},mounts={IsVisible=function() return menuOpen end,Click=function() shown=true; menuClicks=menuClicks+1 end},economy={IsVisible=function() return menuOpen end,Click=function() shown=true; menuClicks=menuClicks+1 end}},
    } end
    local frame={IsVisible=function() return shown end,GetRect=function() return 300,150,600,350 end,
        GetObjectType=function() return "Frame" end,GetAlpha=function() return 1 end}
    c.namespace.EconomyUI={
        UseFixture=function(value)
            if value then
                equal(#value.characters,6)
                for _,char in ipairs(value.characters) do assert(char.guid:find("^example%-")) end
            end
            fixture=value
        end,
        Toggle=function(value) shown=value; return true end,
        SetTab=function(value) tab=value end,
        SetMode=function(value) equal(tab,2); mode=value end,
        Audit=function()
            return {{name="header",visible=true}},true,true,true,{content=true,itemLevel=true,contrast=true,gold=true}
        end,
        Surface=function()
            assert(fixture)
            return {frame=frame,root=frame,geometry={},tab=tab,theme="nerdistorias"}
        end,
    }
    local query
    local regions={}
    for _,name in ipairs({"header","tabs","search","chips","rows","details"}) do regions[#regions+1]={name=name,visible=true} end
    -- 0.59.0: abas Histórias (2) e Conta (3); a tabela rola por baixo do cabeçalho fixo dos personagens.
    local questTab,offset=1,0
    local function control(description) return {description=description,IsShown=function() return true end,GetTop=function() return 500 end} end
    c.namespace.QuestWindow={
        UseFixture=function(value) fixture=value; questTab,offset=1,0 end,
        Toggle=function(value) shown=value end,
        Query=function(q) query=q end,
        SetTab=function(i) questTab=i end,
        Scroll=function(delta) if questTab==3 then offset=math.max(0,offset+delta) end end,
        Surface=function()
            assert(fixture and fixture.defaultWho=="Lunaris")
            local rows={}
            if questTab==2 then
                for _,story in ipairs(fixture.stories.stories) do rows[#rows+1]={key=story.key,name=story.name} end
                return {frame=frame,root=frame,theme="nerdistorias",tab=2,rows=rows,selected=1,storyKey="a36",regions=regions,renders=4,controls={}}
            elseif questTab==3 then
                rows={{kind="section"},{kind="quest"}}
                -- 0.59.1: cabeçalho de coluna com o nome inteiro (rótulo largo o bastante) e a dica com reino e classe.
                local head=control("Lunaris · Exemplo\nDruida · 5 de 35 missões no registro")
                head.personHeader,head.fullName=true,"Lunaris"
                head.label={GetText=function() return "Lunaris" end,GetUnboundedStringWidth=function() return 80 end,GetWidth=function() return 120 end}
                return {frame=frame,root=frame,theme="nerdistorias",tab=3,rows=rows,selected=1,offset=offset,regions=regions,renders=4,
                    colPages=1,controls={head,control("Brontus: não iniciada")}}
            end
            if query~="prontas" then
                rows={{title="Reivindicação"},{},{},{},{}}
            end
            return {frame=frame,root=frame,theme="nerdistorias",tab=1,rows=rows,selected=1,regions=regions}
        end,
    }
    local collectionTab=1
    c.namespace.CollectionsUI={
        SetTab=function(i) collectionTab=i end,
        UseFixture=function(value) fixture=value end,
        Toggle=function(value) shown=value end,
        Query=function(q) query=q end,
        Surface=function()
            assert(fixture and fixture.chars[1].name=="Lunaris")
            local source=collectionTab==3 and fixture.ach or collectionTab==2 and fixture.tmog or fixture.rows
            local rows,selected={},1
            local title=collectionTab==3 and "Uma horda de cascos" or collectionTab==2 and "Glaive de Guerra de Azzinoth" or "Cabeça de Mimiron"
            for _,m in ipairs(source) do
                if query~="fonte:chefe" or m.source=="chefe" then
                    rows[#rows+1]=m; if m.name==title then selected=#rows end
                end
            end
            return {frame=frame,root=frame,theme="nerdistorias",tab=collectionTab,rows=rows,selected=selected,regions=regions}
        end,
    }
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    local counts={}
    for _,shot in ipairs(run.shots) do
        if shot.scene:find("^economia_") or shot.scene:find("^colecoes_") or shot.scene:find("^missoes_") then
            equal(shot.outcome,"ok")
            counts[shot.scene]=(counts[shot.scene] or 0)+1
        end
    end
    for _,scene in ipairs({"missoes_registro","missoes_busca","missoes_historias","missoes_conta","colecoes_montarias","colecoes_busca","colecoes_transmog","colecoes_conquistas","economia_personagem","economia_conta","economia_moedas","economia_reputacao"}) do
        equal(counts[scene],3,scene)
    end
    -- Verificações próprias das Histórias e da Conta (escolhida, ícones, redesenho parado, cabeçalho fixo, sem
    -- registro): nenhuma reprovada nos três tamanhos de texto.
    for _,failure in ipairs(run.failures) do
        assert(failure.scene~="missoes_historias" and failure.scene~="missoes_conta",
            tostring(failure.scene)..": "..tostring(failure.check).." "..tostring(failure.detail))
    end
    equal(mode,3); equal(shown,false); equal(fixture,nil); equal(#c.leaks,0)
    equal(cornerClicks,9); equal(menuClicks,9)
    c.assertRestored()
end)

-- 0.26.1: nos prints notificacoes_historico e notificacoes_discreto da 0.26.0, ChatFrame1Tab e ChatFrame2Tab ficaram
-- visíveis: o chat da Blizzard reacende a aba (FCFTab_UpdateAlpha, desvanecimento ao chegar mensagem) depois do Hide.
test("autoteste: aba do chat acesa por mensagem no meio do print continua escondida e volta ao alfa que o chat pediu",function()
    local c=privacyClient()
    local P=c.namespace.ShotPrivacy
    local hide=P.Hide
    local messages=0
    -- Mensagem chegando logo depois de esconder: o chat da Blizzard acende as abas pelo SetAlpha delas.
    P.Hide=function(...)
        local session,why=hide(...)
        if session then messages=messages+1; c.frames.ChatFrame1Tab:SetAlpha(1); c.frames.ChatFrame2Tab:SetAlpha(.7) end
        return session,why
    end
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    assert(messages>0 and c.shotsTaken>0,"nenhum print")
    equal(#c.leaks,0,table.concat(c.leaks,", "))
    equal(#failed(run,"shot_private"),0); equal(#failed(run,"shot_restored"),0)
    -- No fim, cada aba fica no último alfa que o chat pediu; o resto volta ao de antes.
    equal(c.frames.ChatFrame1Tab.alpha,1); equal(c.frames.ChatFrame2Tab.alpha,.7); equal(c.frames.ChatFrame1.alpha,1)
    -- Fora do print o gancho não faz nada.
    c.frames.ChatFrame1Tab:SetAlpha(.3); equal(c.frames.ChatFrame1Tab.alpha,.3)
end)

-- 0.58.0: o comparador reprovava 61 cenas porque o mundo do jogo aparecia atrás das janelas translúcidas e mudava
-- com o lugar do personagem. Em cada print um fundo fixo e opaco cobre o mundo; fora do print ele não aparece.
test("autoteste: fundo fixo e opaco atrás das janelas em todo print, escondido fora dele",function()
    local c=privacyClient()
    local created={}
    local create=c.env.CreateFrame
    c.env.CreateFrame=function(kind,name,parent,...)
        local f=create(kind,name,parent,...)
        if parent==c.env.UIParent then
            local strata=f.SetFrameStrata
            f.SetFrameStrata=function(self,value) self.testStrata=value; if strata then return strata(self,value) end end
            local texture=f.CreateTexture
            f.CreateTexture=function(self,...)
                local t=texture(self,...)
                local color=t.SetColorTexture
                t.SetColorTexture=function(tex,...) self.testColor={...}; if color then return color(tex,...) end end
                return t
            end
            created[#created+1]=f
        end
        return f
    end
    local function backdrop()
        for _,f in ipairs(created) do if f.testStrata=="BACKGROUND" and f.testColor then return f end end
    end
    local covered,shots=0,0
    local shot=c.env.Screenshot
    c.env.Screenshot=function(...)
        shots=shots+1
        local b=backdrop()
        if b and b:IsShown() and b.testColor[4]==1 then covered=covered+1 end
        return shot(...)
    end
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    assert(shots>0,"nenhum print")
    equal(covered,shots,"prints sem fundo opaco")
    local b=backdrop()
    assert(b,"fundo não criado")
    equal(b:IsShown(),false,"fundo ficou visível depois do autoteste")
    c.assertRestored()
end)

-- 0.55.1: o print conversa 85 da 0.55.0 reprovou shot_private com "visível: GameTooltip": a dica abriu depois de esconder
-- (mouse parado sobre um botão) e o cliente devolve o alfa ao mostrar uma dica, sem passar pelo SetAlpha em Lua.
test("autoteste: botao de margem do rastreador e sua textura ficam invisiveis e voltam",function()
    local c=privacyClient()
    local function frame(alpha)
        local f={alpha=alpha}
        function f:GetAlpha() return self.alpha end
        function f:SetAlpha(value) self.alpha=value end
        function f:IsVisible() return true end
        function f:GetEffectiveAlpha() return self.alpha end
        return f
    end
    local tracker,button,texture=frame(.8),frame(.6),frame(.5)
    function button:IsObjectType(kind) return kind=="Button" end
    function tracker:GetChildren() return button end
    function button:GetRegions() return texture end
    c.env.ObjectiveTrackerFrame=tracker
    local P=c.namespace.ShotPrivacy
    local session=assert(P.Hide(nil,{hideTracker=true}))
    equal(tracker.alpha,0); equal(button.alpha,0); equal(texture.alpha,0)
    assert(P.Check(session)); assert(P.Restore(session))
    equal(tracker.alpha,.8); equal(button.alpha,.6); equal(texture.alpha,.5)
end)

test("notificações: região externa sobre o fundo reprova só quando invade o recorte",function()
    local c=privacyClient()
    local function frame(level)
        return {GetFrameLevel=function() return level end,GetFrameStrata=function() return "TOOLTIP" end,
            GetEffectiveAlpha=function() return 1 end,IsVisible=function() return true end,
            GetChildren=function() end,GetRegions=function() end,GetRect=function() return 10,10,50,50 end}
    end
    local root,cover,foreign,region=frame(100),frame(90),frame(101),frame(0)
    cover.fill=frame(90)
    function cover.fill:GetAlpha() return 1 end
    c.env.UIParent=frame(0)
    function c.env.UIParent:GetChildren() return root,cover,foreign end
    function foreign:GetRegions() return region end
    local check=c.namespace.ShotPrivacy.CheckScene
    equal(check(root,cover),false)
    function region:GetRect() return 60,10,10,10 end
    assert(check(root,cover))
    function foreign:GetEffectiveScale() return .9 end
    equal(check(root,cover),false)
    function foreign:GetFrameLevel() return 89 end
    assert(check(root,cover))
    local detached=frame(105)
    function detached:GetRegions() return region end
    function region:GetRect() return 12,12,2,2 end
    function c.env.EnumerateFrames(previous) if not previous then return detached end end
    equal(check(root,cover),false)
    function detached:GetParent() return root end
    assert(check(root,cover))
    function cover.fill:GetRect() return 10,10,49,50 end
    equal(check(root,cover),false)
end)

test("autoteste: dica aberta pelo mouse depois de esconder fica fora do print e volta como estava",function()
    local tip,leaks
    local c=privacyClient({onShot=function() if tip.shown and tip.alpha~=0 then leaks=leaks+1 end end})
    leaks=0
    tip={name="GameTooltip",alpha=1,shown=false}
    function tip:GetAlpha() return self.alpha end
    function tip:SetAlpha(value) self.alpha=value end
    function tip:IsShown() return self.shown end
    function tip:IsVisible() return self.shown end
    function tip:GetEffectiveAlpha() return self.alpha end
    function tip:IsOwned() return false end
    c.env.GameTooltip=tip
    local P=c.namespace.ShotPrivacy
    local hide=P.Hide
    local opened=0
    P.Hide=function(...)
        local session,why=hide(...)
        if session then tip.shown=true; rawset(tip,"alpha",1); opened=opened+1 end
        return session,why
    end
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    assert(opened>0 and c.shotsTaken>0,"nenhum print")
    equal(leaks,0)
    local private=failed(run,"shot_private")
    equal(#private,0,private[1] and private[1].detail)
    equal(#failed(run,"shot_restored"),0)
    equal(tip.alpha,1)
    c.assertRestored()
end)

-- 0.28.0: o print conversa em 130% reprovou shot_restored com "não voltou: ChatFrame1Tab". A aba estava no meio de um
-- desvanecimento (UIFrameFadeIn ao chegar mensagem) e o alfa pedido não caía num passo de 1/255 do cliente.
test("autoteste: aba do chat no meio do desvanecimento volta e passa, com o alfa em passos de 1/255 como no cliente",function()
    local c=privacyClient({quantize=true})
    local P=c.namespace.ShotPrivacy
    local hide=P.Hide
    P.Hide=function(...)
        local session,why=hide(...)
        -- Valores intermediários do UIFrameFadeIn (startAlpha 0, endAlpha 1), fora dos passos do cliente.
        if session then c.frames.ChatFrame1Tab:SetAlpha(.2734); c.frames.ChatFrame2Tab:SetAlpha(.61803) end
        return session,why
    end
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    assert(c.shotsTaken>0,"nenhum print")
    equal(#c.leaks,0,table.concat(c.leaks,", "))
    local wrong=failed(run,"shot_restored")
    equal(#wrong,0,wrong[1] and wrong[1].detail)
    assert(math.abs(c.frames.ChatFrame1Tab.alpha-.2734)<=1/255,"ChatFrame1Tab "..c.frames.ChatFrame1Tab.alpha)
    -- Um alfa realmente errado continua reprovando.
    local session=assert(P.Hide(nil,{}))
    session.frames[1].frame.SetAlpha=function(self) self.alpha=.9 end
    session.frames[1].alpha=.2
    local ok,list=P.Restore(session)
    equal(ok,false); equal(list[1],session.frames[1].name)
end)

test("autoteste: interrupção no meio do print (combate, Esc, erro) devolve tudo e registra",function()
    local cases={
        {reason="combat",act=function(c) c.fire("PLAYER_REGEN_DISABLED"); c.inCombat=true end},
        {reason="player_input",act=function(c) local guard=c.namespace.SelfTestAPI.Guard(); guard.scripts.OnKeyDown(guard,"ESCAPE") end},
        {reason="internal_error",act=function() error("falha simulada no print") end},
    }
    for _,case in ipairs(cases) do
        local c
        c=privacyClient({onShot=function(client) if client.shotsTaken==2 then case.act(client) end end})
        c.start(); c.flush()
        c.command("autoteste"); c.drainSelfTest()
        local run=c.root().runs[1]
        -- Erro interno no print: a cena registra internal_error, devolve o print e a execução segue até o fim.
        if case.reason=="internal_error" then
            equal(run.reason,nil); assert(#failed(run,"internal_error")==1)
        else equal(run.reason,case.reason) end
        equal(#c.leaks,0,table.concat(c.leaks,", "))
        equal(#failed(run,"shot_restored"),0)
        c.inCombat=false
        c.assertRestored()
    end
end)

test("autoteste: CVars desligadas num print voltam no login seguinte se o jogo fechar no meio",function()
    local crashed
    local c=privacyClient({onShot=function(client)
        if client.shotsTaken==1 then
            local cvars={}; for name,value in pairs(client.cvar) do cvars[name]=value end
            crashed={saved=roundtrip(client.root()),cvars=cvars}
        end
    end})
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    -- O que o jogo gravaria na queda: as CVars desligadas e a guarda com os originais.
    equal(crashed.cvars.nameplateShowEnemies,"0")
    equal(crashed.saved.shotCVarsRestore.nameplateShowEnemies,"1"); equal(crashed.saved.shotCVarsRestore.UnitNameFriendlyMinionName,nil)
    -- Login em combate: nada muda até o fim do combate.
    local after=privacyClient({cvars=crashed.cvars}); after.env.NerdWow_SelfTest=crashed.saved
    after.inCombat=true; after.start(); after.flush()
    equal(after.cvar.nameplateShowEnemies,"0")
    after.inCombat=false; after.fire("PLAYER_REGEN_ENABLED")
    for name,value in pairs(PRIVATE_CVARS) do equal(after.cvar[name],value,"CVar "..name) end
    equal(crashed.saved.shotCVarsRestore,nil)
    -- Uma segunda queda antes da devolução mantém o primeiro original.
    local store=assert(core().SelfTest.Open({schemaVersion=1,runs={}}))
    store.HoldShotCVar("chatBubbles","1"); store.HoldShotCVar("chatBubbles","0")
    equal(store.HeldShotCVars().chatBubbles,"1")
    equal(store.HoldShotCVar("nome inválido","1"),false)
end)

test("autoteste: CVar recusada pelo jogo reprova shot_private e o print não é tirado",function()
    local c=privacyClient({refuse="nameplateShowEnemies"})
    c.start(); c.flush()
    c.command("autoteste"); c.drainSelfTest()
    local run=c.root().runs[1]
    equal(c.shotsTaken,0)
    local list=failed(run,"shot_private")
    assert(#list>0,"shot_private não reprovou")
    assert(list[1].detail:find("nameplateShowEnemies",1,true),list[1].detail)
    c.assertRestored()
end)
