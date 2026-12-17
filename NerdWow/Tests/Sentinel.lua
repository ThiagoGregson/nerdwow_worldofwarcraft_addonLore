-- Sentinela passivo (0.20.0): registro em NerdWow_SelfTest e observação com eventos simulados. O jogo real
-- confirma cada caso quando ele acontece; aqui se prova o contrato: gatilhos, evidência, aprovado e reprovado,
-- privacidade (nenhum nome gravado), nenhum print (0.24.1: a tela real pode mostrar outros jogadores), parada
-- durante o autoteste e opção desligada.
local t=...
local test,equal,core,client,roundtrip=t.test,t.equal,t.core,t.client,t.roundtrip

-- Ambiente mínimo: só o que o sentinela lê do jogo. Nenhuma API além destas é alcançável (rawget no ambiente).
local function scene(options)
    options=options or {}
    local s={timers={},combat=false,instance=nil,clock=100,server=1795000000,shots=0,enabled=true,running=false,
        dialog=nil,surface=false,bag=false,native={},restored=true,shieldVisible=false}
    local env={GetTime=function() return s.clock end,GetServerTime=function() return s.server end,
        InCombatLockdown=function() return s.combat end,
        IsInInstance=function() if s.instance then return true,s.instance end; return false,"none" end,
        C_Timer={After=function(delay,callback) s.timers[#s.timers+1]={delay=delay,callback=callback} end},
        Screenshot=function() s.shots=s.shots+1 end,date=os.date,debugstack=options.debugstack,
        debugprofilestop=function() s.clock=s.clock+.0001; return s.clock*1000 end}
    for _,name in ipairs({"GossipFrame","QuestFrame","MerchantFrame"}) do
        env[name]={IsVisible=function() return s.native[name]==true end}
    end
    env._G=env
    setmetatable(env,{__index=_G})
    local n={}
    n.SelfTestAPI={Running=function() return s.running end}
    n.ConversationView={Surface=function() return {shown=s.surface} end}
    n.BagWindow={Surface=function() return {shown=s.bag} end}
    t.loadModule("Diagnostics/Sentinel.lua",n,env)
    t.loadModule("Integration/Sentinel.lua",n,env)
    s.root={schemaVersion=1,runs={}}
    s.store=assert(n.Sentinel.Open(s.root))
    local part={IsVisible=function() return s.shieldVisible end}
    n.SentinelAPI.Initialize({Store=function() return s.store end,Enabled=function() return s.enabled end,
        Version=function() return options.version or "0.20.0" end,
        Effects=function() return {Restored=function() return s.restored end,ShieldParts=function() return {part} end} end,
        Dialog=function() return s.dialog end})
    s.n,s.api=n,n.SentinelAPI
    s.flush=function()
        local list=s.timers; s.timers={}
        for _,timer in ipairs(list) do timer.callback() end
    end
    s.case=function(id) local case=s.root.sentinel and s.root.sentinel.cases[id]; return case and case.last,case end
    return s
end

test("sentinela: registro aditivo, limites, reprovação persistente e raiz inválida preservada",function()
    local S=core().Sentinel
    local root={schemaVersion=1,runs={}}
    local h=assert(S.Open(root))
    equal(root.sentinel,nil) -- nada é criado antes da primeira observação
    equal(h.Record("desconhecido",{passed=true}),false); equal(h.Record("buyback",{passed="sim"}),false)
    assert(h.Record("buyback",{passed=false,version="0.20.0",at=10,scene="vendedor",evidence={"a","b","c","d","e","f","g"},shot="121126_101010"}))
    assert(h.Record("buyback",{passed=true,version="0.20.0",at=11,scene="vendedor",evidence={string.rep("é",200)}}))
    local case=root.sentinel.cases.buyback
    equal(case.passed,1); equal(case.failed,1); equal(case.last.status,"passed")
    equal(case.lastFailure.status,"failed"); equal(#case.lastFailure.evidence,S.MAX_EVIDENCE); equal(S.MAX_EVIDENCE,6)
    assert(#case.last.evidence[1]<=S.MAX_TEXT); assert(case.last.evidence[1]:sub(-2)=="é")
    assert(h.Perf("0.20.0",12,.5,.1)); equal(root.sentinel.perf.events,12); equal(h.Perf("x",-1,0,0),false)
    roundtrip(root)
    -- Campo gravado inválido: o sentinela não escreve; o relatório do autoteste continua aberto.
    local broken={schemaVersion=1,runs={},sentinel="quebrado"}
    local _,code=S.Open(broken); equal(code,"invalid_sentinel")
    local selfTest=assert(core().SelfTest.Open(broken)); equal(selfTest.Sentinel(),nil); equal(broken.sentinel,"quebrado")
    local fine=assert(core().SelfTest.Open({schemaVersion=1,runs={}})); assert(fine.Sentinel())
end)

test("sentinela: leitura da guilda guarda todas as tuplas de tempo e eventos",function()
    local s=scene()
    local trace={}
    for i=1,18 do
        trace[i]={tab=1+i%8,attempt=i%3,ms=6000,answered=i%2,openedMs=i*9000,
            previousMs=6000,queries=100+i,otherSlots=i%2,otherTabs=1}
    end
    s.api.GuildRead(trace,1,8,false)
    local entry=assert(s.case("guild_read"))
    equal(entry.evidence[1],"abas lidas: 1 de 8")
    equal(#entry.evidence,8)
    for i=3,8 do assert(entry.evidence[i]:match("^[%d/ %-]+$")) end
    assert(entry.evidence[8]:find("3/0/6000/0/162000/6000/118/0/1",1,true))
end)

test("sentinela: combate com diálogo aberto mede HUD, câmera, diálogo e bloqueios sem tirar print",function()
    local s=scene()
    s.dialog="missao"; s.surface=true
    s.api.Handle("PLAYER_REGEN_DISABLED"); equal(#s.timers,1); equal(s.timers[1].delay,1)
    s.flush()
    local last=s.case("combat_dialog")
    equal(last.status,"passed"); equal(last.scene,"missao"); equal(last.version,"0.20.0"); equal(last.at,1795000000)
    assert(last.evidence[1]:find("restaurados",1,true)); assert(last.evidence[2]:find("NerdWow visível",1,true))
    equal(s.shots,0); equal(last.shot,nil)
    s.api.Handle("PLAYER_REGEN_ENABLED")
    -- Segunda vez na mesma versão. Câmera não restaurada e ação bloqueada reprovam.
    s.restored=false
    s.api.Handle("PLAYER_REGEN_DISABLED")
    s.api.Handle("ADDON_ACTION_BLOCKED","NerdWow","UseContainerItem()")
    s.api.Handle("ADDON_ACTION_BLOCKED","OutroAddon","CastSpellByName()")
    s.flush()
    local failed,case=s.case("combat_dialog")
    equal(failed.status,"failed"); equal(case.failed,1); equal(s.shots,0)
    assert(failed.evidence[1]:find("NÃO restaurados",1,true))
    assert(failed.evidence[3]:find("UseContainerItem",1,true)); assert(not failed.evidence[3]:find("CastSpellByName",1,true))
    -- Diálogo aberto sem janela nenhuma visível também reprova.
    local other=scene(); other.dialog="conversa"
    other.api.Handle("PLAYER_REGEN_DISABLED"); other.flush()
    equal(other.case("combat_dialog").status,"failed")
    -- Janela nativa visível conta como diálogo utilizável.
    local native=scene(); native.dialog="vendedor"; native.native.MerchantFrame=true
    native.api.Handle("PLAYER_REGEN_DISABLED"); native.flush()
    equal(native.case("combat_dialog").status,"passed"); assert(native.case("combat_dialog").evidence[2]:find("MerchantFrame",1,true))
end)

test("sentinela: abertura em combate fica nativa; fora de combate e janela fechada não contam",function()
    local s=scene()
    s.api.Handle("GOSSIP_SHOW"); equal(#s.timers,0) -- fora de combate não é o caso
    s.combat=true; s.dialog="conversa"; s.native.GossipFrame=true
    s.api.Handle("GOSSIP_SHOW"); s.flush()
    local last=s.case("combat_native"); equal(last.status,"passed"); equal(last.scene,"conversa")
    s.surface=true; s.api.Handle("MERCHANT_SHOW"); s.flush()
    equal(s.case("combat_native").status,"failed")
    local closed=scene(); closed.combat=true
    closed.api.Handle("QUEST_DETAIL"); closed.flush(); equal(closed.case("combat_native"),nil)
end)

-- 0.23.0: janelas da Blizzard abertas pelos botões seguros dos cantos, fora e dentro de combate.
test("sentinela: janela da Blizzard pelos cantos fora e dentro de combate",function()
    local s=scene()
    s.api.CornerOpened("CollectionsMicroButton"); s.flush()
    local open=s.case("corner_window"); equal(open.status,"passed"); equal(open.scene,"cantos")
    assert(open.evidence[1]:find("CollectionsMicroButton acionado por botão seguro fora de combate",1,true))
    s.combat=true; s.api.CornerOpened("AchievementMicroButton"); s.flush()
    equal(s.case("corner_combat").status,"passed")
    -- Ação bloqueada do NerdWow na janela reprova; alvo desconhecido não é observação.
    s.api.CornerOpened("QuestLogMicroButton"); s.api.Handle("ADDON_ACTION_BLOCKED","NerdWow","Hide()"); s.flush()
    equal(s.case("corner_combat").status,"failed"); assert(s.case("corner_combat").evidence[3]:find("ADDON_ACTION_BLOCKED Hide()",1,true))
    local other=scene(); other.api.CornerOpened("MainMenuMicroButton"); other.flush(); equal(other.case("corner_window"),nil)
end)

-- 0.23.1: teleportar e sair pelo olho do Localizador.
test("sentinela: ação do olho do Localizador sem bloqueio e reprovada com ação bloqueada",function()
    local s=scene()
    s.api.LfgAction("LFGTeleport"); s.flush()
    local case=s.case("lfg_action"); equal(case.status,"passed"); equal(case.scene,"cantos")
    assert(case.evidence[1]:find("LFGTeleport chamado pelo menu do olho",1,true))
    s.api.LfgAction("LeaveLFG"); s.api.Handle("ADDON_ACTION_FORBIDDEN","NerdWow","LeaveLFG()"); s.flush()
    equal(s.case("lfg_action").status,"failed")
    local other=scene(); other.api.LfgAction("RunScript"); other.flush(); equal(other.case("lfg_action"),nil)
end)

-- 0.24.0: notificações. Primeiro aviso real de cada tipo por versão (só tipo e resultado) e ações dos cartões.
test("sentinela: notificação grava só tipo e resultado uma vez por versão e reprova ação proibida",function()
    local s=scene({version="0.24.0"})
    s.api.NotifyShown("whisper","show"); s.flush()
    local case=s.case("ntf_whisper"); equal(case.status,"passed"); equal(case.scene,"notificacoes")
    equal(table.concat(case.evidence," | "),"tipo whisper | cartão mostrado | nenhuma ação bloqueada | nenhum erro de Lua do NerdWow")
    -- Segunda vez na mesma versão: nada novo.
    s.api.NotifyShown("whisper","merge"); equal(#s.timers,0)
    s.api.NotifyShown("loot","quiet"); s.flush(); assert(s.case("ntf_loot").evidence[2]:find("modo discreto",1,true))
    s.api.NotifyAction("accept"); s.flush()
    equal(s.case("ntf_action").status,"passed"); equal(s.case("ntf_action").evidence[1],"ação accept fora de combate")
    s.api.NotifyAction("quest"); s.api.Handle("ADDON_ACTION_FORBIDDEN","NerdWow","Click()"); s.flush()
    equal(s.case("ntf_action").status,"failed")
    -- Tipo, resultado ou ação fora da lista não gravam (nunca um nome ou um texto).
    s.api.NotifyShown("Thalyra","show"); s.api.NotifyShown("quest","Thalyra"); s.api.NotifyAction("Thalyra"); equal(#s.timers,0)
end)

-- 0.28.0: organizar os bancos (primeira execução real por banco, por versão) e banco da guilda aberto sem aba gravada.
test("sentinela: organização dos bancos grava contagens e tempo, reprova falha ou bloqueio e o motivo da guilda vazia",function()
    local s=scene({version="0.28.0"})
    s.api.OrganizeRun("warband",{moves=34,failed=0,blocked=0,ms=4200}); s.flush()
    local case=s.case("org_warband"); equal(case.status,"passed"); equal(case.scene,"inventario")
    equal(case.evidence[1],"banco do Bando de Guerra: 34 movimentos feitos, 0 falhas, 0 bloqueios em 4200 ms")
    s.api.OrganizeRun("warband",{moves=0}); s.flush()
    assert(s.case("org_warband").evidence[1]:find("0 movimentos feitos",1,true))
    s.api.CarryRun(1,2,0,1,2,4,"concluído",true)
    case=s.case("org_carry")
    equal(case.status,"passed")
    equal(case.evidence[1],"etapa: 1 — Pegar no banco")
    equal(case.evidence[2],"pilhas pegas: 2; guardadas: 0; ficaram: 1")
    equal(case.evidence[3],"espaços livres nas bolsas: 2; quadro mais caro: 4.0 ms")
    equal(case.evidence[4],"motivo: concluído")
    s.api.CarryRun(3,0,0,2,0,1,"servidor não respondeu à leitura da aba",false,2,"janela inicial")
    equal(s.case("org_carry").status,"failed")
    equal(s.case("org_carry").evidence[1],"etapa: 3 — Guardar na guilda")
    equal(s.case("org_carry").evidence[4],"motivo: servidor não respondeu à leitura da aba")
    equal(s.case("org_carry").evidence[5],"junções confirmadas: 2")
    equal(s.case("org_carry").evidence[6],"etapa do quadro mais caro: janela inicial")
    -- Bloqueio ou parada viram reprovação, com o motivo.
    s.api.OrganizeRun("bank",{moves=3,failed=0,blocked=1,ms=900,stopped="blocked"}); s.flush()
    equal(s.case("org_bank").status,"failed"); assert(s.case("org_bank").evidence[1]:find("parou: blocked",1,true))
    s.api.OrganizeRun("guild",{moves=2,failed=1,blocked=0,ms=300}); s.flush(); equal(s.case("org_guild").status,"failed")
    -- 0.29.0: toda execução com falha é gravada, com os códigos (só os da lista; nunca nomes).
    s.api.OrganizeRun("guild",{moves=1,failed=2,blocked=0,ms=900,stopped="guild_failed",codes={timeout=1,locked=1,["Thalyss"]=3}}); s.flush()
    equal(s.case("org_guild").evidence[3],"falhas: locked×1, timeout×1")
    -- 0.30.0: parar antes do fim reprova (a 0.29.0 aprovava "parou: no_source"); ritmo gravado; cancelar não reprova.
    s.api.OrganizeRun("warband",{moves=10,failed=0,blocked=0,ms=7325,stopped="no_source",replans=2,interval=.42,maxFrame=1.5,planSlice=6.8}); s.flush()
    equal(s.case("org_warband").status,"failed")
    equal(s.case("org_warband").evidence[2],"plano refeito 2 vezes; respiro médio 0.42 s; quadro mais caro 1.5 ms; fatia mais cara do preparo 6.8 ms")
    -- 0.31.0: as contas das categorias exclusivas (só números): ficam, sobras e esperam a guilda.
    local fresh=scene()
    fresh.api.OrganizeRun("warband",{moves=4,failed=0,blocked=0,ms=2000,kept=11,leftovers=1,guild=1,maxFrame=6.5,stage="plano refeito (fatia)"}); fresh.flush()
    equal(fresh.case("org_warband").evidence[2],"plano refeito 0 vezes; respiro médio 0.00 s; quadro mais caro 6.5 ms; fatia mais cara do preparo 0.0 ms; etapa do quadro mais caro: plano refeito (fatia)")
    equal(fresh.case("org_warband").status,"passed")
    equal(fresh.case("org_warband").evidence[6],"pilhas que ficam por já estar numa aba que aceita: 11; para as sobras: 1; esperam a guilda: 1; junções confirmadas: 0")
    equal(fresh.case("org_warband").evidence[5],"nenhum erro de Lua do NerdWow")
    s.api.OrganizeRun("bank",{moves=3,failed=0,blocked=0,ms=900,stopped="cancel"}); s.flush()
    equal(s.case("org_bank").status,"passed")
    -- Prova da aplicação do nome e do ícone nas abas: aprova sem bloqueio, reprova com bloqueio.
    s.api.TabLookApplied("bank",3); s.flush()
    equal(s.case("org_tablook").status,"passed"); equal(s.case("org_tablook").evidence[1],"banco do personagem e Bando de Guerra: nome e ícone aplicados em 3 abas")
    equal(s.api.Case("org_tablook").status,"passed")
    s.api.TabLookApplied("guild",1); s.api.Handle("ADDON_ACTION_BLOCKED","NerdWow","SetGuildBankTabInfo()"); s.flush()
    equal(s.case("org_tablook").status,"failed")
    -- Guilda vazia: só o código do motivo; lugar ou motivo fora da lista não gravam.
    s.api.InventoryGuildEmpty("no_tabs")
    local g=s.case("inv_guild_empty"); equal(g.status,"failed"); equal(g.evidence[1],"motivo no_tabs: nenhuma aba informada pelo jogo")
    s.api.InventoryGuildEmpty("Guardiões Celestiais"); s.api.OrganizeRun("Thalyss",{moves=1}); equal(#s.timers,0)
    equal(s.case("inv_guild_empty").evidence[1],"motivo no_tabs: nenhuma aba informada pelo jogo")
end)

test("sentinela: bolsa em combate, Organizar e Sincronizar recusado",function()
    local s=scene()
    s.bag=true; s.api.Handle("PLAYER_REGEN_DISABLED")
    s.api.Handle("BAG_UPDATE_DELAYED"); s.api.Sorted("combat")
    s.clock=s.clock+12; s.api.Handle("PLAYER_REGEN_ENABLED")
    local bag=s.case("bag_combat"); equal(bag.status,"passed")
    assert(bag.evidence[2]:find("1 atualizações",1,true)); assert(bag.evidence[4]:find("recusado 1",1,true))
    -- Combate sem a bolsa aberta não é observação.
    local quiet=scene(); quiet.api.Handle("PLAYER_REGEN_DISABLED"); quiet.api.Handle("PLAYER_REGEN_ENABLED"); equal(quiet.case("bag_combat"),nil)
    -- Organizar fora de combate: janela de 2 s; erro do NerdWow no meio reprova.
    s.api.Sorted("start"); s.api.Handle("BAG_UPDATE_DELAYED"); s.flush()
    equal(s.case("sort_bags").status,"passed"); assert(s.case("sort_bags").evidence[2]:find("1 atualizações",1,true))
    s.api.Sorted("start"); s.api.Fault({category="interface",code="bag_sort"}); s.flush()
    equal(s.case("sort_bags").status,"failed"); assert(s.case("sort_bags").evidence[4]:find("bag_sort",1,true))
    -- Sincronizar: a recusa vale na hora; depois do combate, a sessão continua (nada recarregou).
    s.combat=true; s.api.Handle("PLAYER_REGEN_DISABLED"); s.api.SyncRefused(true)
    local sync=s.case("sync_combat"); equal(sync.status,"passed"); assert(sync.evidence[2]:find("confirmação aberta",1,true))
    s.api.Handle("PLAYER_REGEN_ENABLED"); s.flush()
    assert(s.case("sync_combat").evidence[2]:find("nada recarregou",1,true))
end)

test("sentinela: recompra, cartaz, objetivo repetido e instância, sem nome gravado",function()
    local s=scene()
    s.api.Appended("MERCHANT_SALE"); equal(s.case("buyback"),nil)
    s.api.Appended("MERCHANT_BUYBACK"); equal(s.case("buyback").status,"passed")
    s.api.Rejected("MERCHANT_BUYBACK","invalid_payload"); equal(s.case("buyback").status,"failed")
    -- Cartaz: o nome existe, mas só o tamanho vai para o relatório.
    local model={moment="OFFER",npc={source="object",name="Quadro de Recompensas de Dornogal"},
        quest={objectiveText="Fale com Lunaris."},objectives={{text="Fale com Lunaris."},{text="Colete 3 penas"}}}
    local view={paper={objectiveText=nil,objectives=model.objectives}}
    s.api.QuestShown(model,view,nil)
    equal(s.case("quest_board").status,"passed"); equal(s.case("quest_repeated").status,"passed")
    local function serialized(value) local out={}; local function walk(v) if type(v)=="table" then for k,x in pairs(v) do walk(k); walk(x) end else out[#out+1]=tostring(v) end end; walk(value); return table.concat(out," ") end
    assert(not serialized(s.root):find("Dornogal",1,true),"nome do cartaz gravado")
    assert(not serialized(s.root):find("Lunaris",1,true),"texto do objetivo gravado")
    -- Objetivo repetido mostrado duas vezes reprova; cartaz entregue à Blizzard não é observação.
    s.api.QuestShown(model,{paper={objectiveText="Fale com Lunaris.",objectives=model.objectives}},nil)
    equal(s.case("quest_repeated").status,"failed"); assert(s.case("quest_repeated").evidence[2]:find("2 vez",1,true))
    local quiet=scene(); quiet.api.QuestShown(model,nil,"quest_native_quiet"); equal(quiet.case("quest_board"),nil)
    -- Instância: gravação aprova, recusa por valor secreto aprova (sem dado inventado), erro de Lua da captura
    -- reprova. Erro de interface fora da captura (0.22.0: brasão ao entrar numa raide) só conta como erro de Lua.
    s.instance="party"
    s.api.Appended("QUEST_ACCEPTED"); equal(s.case("secret_capture").status,"passed")
    s.api.Rejected("GOSSIP_SHOWN","secret_value"); assert(s.case("secret_capture").evidence[1]:find("secret_value",1,true))
    s.api.Rejected("GOSSIP_SHOWN","invalid_payload"); equal(s.case("secret_capture").status,"passed")
    s.api.Rejected("QUEST_OFFER_UNIDENTIFIED","quest_id_unavailable"); equal(s.case("secret_capture").status,"passed")
    local shots=s.shots
    s.api.Fault({category="interface",code="theme_crest_missing"})
    local last,case=s.case("secret_capture"); equal(last.status,"passed"); equal(case.failed,0); equal(s.shots,shots)
    equal(s.api.State().faults,1)
    s.api.Fault({category="interface",code="conversation_failed"}); equal(s.case("secret_capture").status,"passed")
    s.api.Rejected("QUEST_ACCEPTED","capture_error"); last,case=s.case("secret_capture")
    equal(last.status,"failed"); equal(case.failed,1); assert(last.evidence[2]:find("capture_error",1,true))
    s.api.Fault({category="capture",code="secret_value"}); equal(s.api.State().faults,2)
    -- Fora de instância, a mesma falha de captura não é observação deste caso.
    local outside=scene(); outside.api.Rejected("QUEST_ACCEPTED","capture_error"); equal(outside.case("secret_capture"),nil)
end)

test("sentinela: desligado ou durante o autoteste não observa; custo medido e gravado no logout",function()
    local s=scene()
    s.enabled=false
    s.dialog="missao"; s.surface=true; s.api.Handle("PLAYER_REGEN_DISABLED"); s.flush(); s.api.Appended("MERCHANT_BUYBACK")
    equal(s.root.sentinel,nil); equal(#s.timers,0)
    s.enabled=true; s.running=true
    s.api.Handle("PLAYER_REGEN_DISABLED"); s.api.SyncRefused(false); equal(s.root.sentinel,nil)
    s.running=false
    for _=1,5 do s.api.Handle("BAG_UPDATE_DELAYED") end
    s.api.Handle("PLAYER_LOGOUT")
    local perf=s.root.sentinel.perf
    equal(perf.version,"0.20.0"); assert(perf.events>=5); assert(perf.maxMs>=0 and perf.totalMs>=perf.maxMs)
end)

-- 0.26.1: na 0.26.0 o RegisterEventCallback do MINIMAP_PING foi proibido ao entrar no jogo e nada foi gravado (o
-- bloqueio fora dos casos observados ficava só em memória). O caso genérico grava qualquer bloqueio do NerdWow.
test("sentinela: todo bloqueio do NerdWow é gravado com função, cena, pilha e versão, também desligado e no autoteste",function()
    local stack="[Interface/AddOns/NerdWow/Integration/Sentinel.lua]:200: in function 'Handle'\n"..
        "[Interface/AddOns/NerdWow/Bootstrap.lua]:499: in function <Interface/AddOns/NerdWow/Bootstrap.lua:381>\n"..
        "[C]: in function 'RegisterEventCallback'\n"..
        "[Interface/AddOns/NerdWow/Integration/MinimapFrame.lua]:712: in function 'Initialize'\n"..
        "[Interface/AddOns/NerdWow/Bootstrap.lua]:458: in function <Interface/AddOns/NerdWow/Bootstrap.lua:381>\n"
    local s=scene({version="0.26.1",debugstack=function() return stack end})
    -- Entrada no jogo (antes do PLAYER_ENTERING_WORLD), sentinela desligado: grava assim mesmo.
    s.enabled=false
    s.api.Handle("ADDON_ACTION_FORBIDDEN","NerdWow","")
    local last,case=s.case("addon_blocked")
    equal(last.status,"failed"); equal(last.version,"0.26.1"); equal(last.scene,"entrada no jogo"); equal(case.failed,1)
    equal(last.evidence[1],"ADDON_ACTION_FORBIDDEN: função não informada pelo jogo")
    assert(last.evidence[3]:find("Integration/MinimapFrame.lua:712",1,true),last.evidence[3])
    assert(not last.evidence[3]:find("Sentinel.lua",1,true),last.evidence[3])
    -- Durante o autoteste, em combate, com a bolsa aberta: a função e a cena.
    s.enabled=true; s.running=true; s.combat=true; s.bag=true
    s.api.Handle("PLAYER_ENTERING_WORLD")
    s.api.Handle("ADDON_ACTION_BLOCKED","NerdWow","UseContainerItem()")
    last,case=s.case("addon_blocked")
    equal(case.failed,2); equal(last.scene,"autoteste")
    equal(last.evidence[1],"ADDON_ACTION_BLOCKED: UseContainerItem()")
    assert(last.evidence[2]:find("bolsa",1,true) and last.evidence[2]:find("combate",1,true),last.evidence[2])
    equal(case.lastFailure.version,"0.26.1")
    -- Bloqueio de outro addon: nada.
    s.api.Handle("ADDON_ACTION_FORBIDDEN","OutroAddon","x()"); equal(select(2,s.case("addon_blocked")).failed,2)
    -- Sem pilha do NerdWow (aviso entregue depois da chamada): diz isso, sem inventar origem.
    local plain=scene({version="0.26.1"})
    plain.api.Handle("ADDON_ACTION_BLOCKED","NerdWow","CastSpellByName()")
    equal(plain.case("addon_blocked").evidence[3],"pilha do aviso sem linha do NerdWow")
    roundtrip(s.root)
end)

test("sentinela no cliente: Sincronizar recusado em combate, ações bloqueadas e opção do capítulo Avançado",function()
    local c=client()
    c.start()
    c.inCombat=true; c.command("sincronizar")
    local root=c.env.NerdWow_SelfTest
    equal(root.sentinel.cases.sync_combat.last.status,"passed"); equal(root.sentinel.cases.sync_combat.last.version,"0.40.0")
    c.fire("ADDON_ACTION_BLOCKED","NerdWow","UseContainerItem()")
    equal(c.namespace.SentinelAPI.State().blocked,1)
    -- O evento só do sentinela não vira captura de lugar no diário.
    local events=#c.saved().events
    c.fire("ADDON_ACTION_FORBIDDEN","OutroAddon","x()"); equal(#c.saved().events,events)
    equal(c.namespace.Settings.Describe("sentinelEnabled").default,true)
    c.settings().sentinelEnabled=false; c.inCombat=true; c.command("sincronizar")
    equal(root.sentinel.cases.sync_combat.passed,1)
    roundtrip(root)
end)

-- Custo fora do cliente (LuaJIT): 100 mil eventos na mistura que o sentinela recebe. No jogo, o custo real
-- por evento fica em NerdWow_SelfTest.sentinel.perf (debugprofilestop) e o leitor mostra média e máximo.
local bench=scene()
local mix={"BAG_UPDATE_DELAYED","PLAYER_REGEN_DISABLED","ADDON_ACTION_BLOCKED","PLAYER_REGEN_ENABLED","QUEST_DETAIL"}
local started=os.clock()
for index=1,100000 do bench.api.Handle(mix[index%5+1],"OutroAddon","f()") end
local elapsed=os.clock()-started
return string.format("Sentinela: 100000 eventos simulados em %.1f ms (%.2f µs por evento; LuaJIT, fora do cliente).",
    elapsed*1000,elapsed*1e6/100000)
