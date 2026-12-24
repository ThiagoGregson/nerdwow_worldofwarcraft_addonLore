-- Notificações abaixo do minimapa (Dev/Notificações.md): modelo puro (Interface/Notifications.lua) e a integração
-- (Integration/Notifications.lua) no cliente simulado dos cantos, com botões seguros, combate, convite, sussurro,
-- desvio do rastreador de objetivos e das janelas, modo discreto e a prova de que nada pessoal é gravado.
local t=...
local test,equal=t.test,t.equal

test("modelo junta repetidos limita a pilha guarda o histórico e resume o combate",function()
    local N=t.core().Notifications
    local q=N.New()
    local on={now=0,max=3}
    equal(q.Push({type="quest",title="A"},on),"show")
    equal(q.Push({type="loot",title="Fio",key="l:1",count=2},on),"show")
    -- Mesmo item com o cartão na tela: soma ×N no cartão e no histórico.
    local result,card=q.Push({type="loot",title="Fio",key="l:1",count=3},{now=5,max=3})
    equal(result,"merge"); equal(card.count,5); equal(#q.history,2); equal(q.history[1].count,5)
    q.Push({type="done",title="B"},on); q.Push({type="explore",title="C"},on)
    -- Limite 3: o mais antigo sai da pilha e conta no "+N".
    equal(#q.cards,3); equal(q.over,1); equal(q.cards[1].title,"C"); equal(q.Badge(),1)
    q.Seen(); equal(q.Badge(),0)
    -- Importante que expira sem leitura conta no sino.
    local _,w=q.Push({type="whisper",title="W",who="X"},on); equal(w.important,true)
    q.Drop(w,"time"); equal(q.unseen,1)
    -- Desligado, tipo desligado e quieto: só o histórico (ou o sino).
    equal(q.Push({type="level",title="80"},{now=1,master=false}),"off")
    equal(q.Push({type="level",title="80"},{now=1,enabled=function(kind) return kind~="level" end}),"filtered")
    equal(q.Push({type="rep",title="R"},{now=1,quiet=true}),"quiet"); equal(q.unseen,2)
    equal(q.Push({type="loot",title="Cinza",quiet=true},{now=1}),"history")
    -- Combate com "só importantes": o resto espera e vira o resumo.
    equal(q.Push({type="quest",title="Q1"},{now=2,combat=true,combatMode=true}),"wait")
    equal(q.Push({type="quest",title="Q2"},{now=2,combat=true,combatMode=true}),"wait")
    equal(q.Push({type="invite",title="Conv"},{now=2,combat=true,combatMode=true,max=6}),"show")
    local summary=q.CombatEnded()
    equal(summary.title,"Durante o combate: 2 notificações"); equal(summary.desc,"Q1 · Q2"); equal(summary.actions[1].kind,"history")
    equal(q.CombatEnded(),nil)
    -- Histórico: até 50, mais novo primeiro, grupos de tempo e filtros.
    for index=1,60 do q.Push({type="system",title="S"..index},{now=600+index}) end
    equal(#q.history,50); equal(q.history[1].title,"S60")
    local view=q.View("all",700)
    equal(view[1].group,"Agora")
    local quests=q.View("quest",100000)
    for _,item in ipairs(quests) do if not item.group then assert(item.type=="quest" or item.type=="done") end end
    equal(N.Group(30),"Agora"); equal(N.Group(200),"Há poucos minutos"); equal(N.Group(17*60),"Há 15 min"); equal(N.Group(7300),"Há 2 h")
    equal(N.Ago(10),"agora"); equal(N.Ago(185),"há 3 min"); equal(N.Ago(3*3600),"há 3 h")
    q.Clear(); equal(#q.history,0)
end)

test("tempo na tela segue a opção dobra nas importantes e soma a fala letra a letra",function()
    local N=t.core().Notifications
    equal(N.Duration({type="quest"},6.5,false),6.5)
    equal(N.Duration({type="whisper",important=true},6.5,false),13)
    equal(N.Duration({type="quest"},1,false),3)
    local d=N.Duration({type="talk",say="abcdé"},6.5,true); assert(math.abs(d-(6.5+5*.026))<1e-9)
end)

test("textos vêm das GlobalStrings e os padrões leem as mensagens do jogo",function()
    local N=t.core().Notifications
    local strings={ERR_QUEST_ACCEPTED_S="Quest accepted: %s",LOOT_ITEM_SELF_MULTIPLE="You receive loot: %sx%d.",LOOT_ITEM_SELF="You receive loot: %s.",
        ERR_ZONE_EXPLORED="Discovered: %s",FACTION_STANDING_CHANGED="You are now %s with %s.",ACHIEVEMENT_BROADCAST_SELF="You have earned the achievement %s!"}
    local G=function(name) return strings[name] end
    -- 0.24.3: a linha de baixo da missão não repete o título: objetivo na aceita, recompensa na concluída.
    local q=N.Build.Quest(G,1,"Teste",true); equal(q.type,"quest"); equal(q.desc,nil); equal(q.actions[1].kind,"quest")
    equal(N.Build.Quest(G,1,"Teste",true,"|cffffffffLobos mortos: 0/8|r").desc,"Lobos mortos: 0/8")
    local done=N.Build.QuestReward(N.Build.Quest(G,1,"Teste",false),"5 ouro"); equal(done.type,"done"); equal(done.desc,"Recompensa: 5 ouro")
    assert(not (done.desc or ""):find("Teste",1,true))
    local link="|cff1eff00|Hitem:210796::::|h[Fio]|h|r"
    local found,count=N.Build.LootParts(G,"You receive loot: "..link.."x3."); equal(found,link); equal(count,3)
    found,count=N.Build.LootParts(G,"You receive loot: "..link.."."); equal(found,link); equal(count,1)
    -- Saque de outro jogador (LOOT_ITEM) não casa com os formatos do próprio personagem.
    equal(N.Build.LootParts(G,"Thalyra receives loot: "..link.."."),nil)
    local loot=N.Build.Loot(G,"msg",link,3,nil,2,nil); equal(loot.title,"Fio"); equal(loot.key,"l:210796"); equal(loot.quality,2)
    -- 0.24.3: linha de baixo sem colchetes, códigos de link nem a quantidade da mensagem (a marca ×N é que soma).
    equal(loot.desc,"You receive loot: Fio."); equal(loot.count,3)
    -- Qualidade pela cor do link quando a API ainda não respondeu (|cnIQ<n>:).
    equal(N.Build.Loot(G,"msg","|cnIQ4:|Hitem:9::::|h[Lâmina]|h|r",1,nil,nil,nil).quality,4)
    local q2=N.New(); q2.Push(loot,{now=1}); local _,merged=q2.Push(N.Build.Loot(G,"msg",link,2,nil,2,nil),{now=2})
    equal(merged.count,5); equal(merged.desc,"You receive loot: Fio.")
    -- Histórico: sussurro com remetente e trecho; os demais com o título.
    equal(N.HistoryLine(N.Build.Whisper(G,"Grumak","tá on?")),"Grumak: tá on?")
    equal(N.HistoryLine(N.Build.Whisper(G,nil,nil)),"Novo sussurro"); equal(N.HistoryLine(loot),"Fio")
    local e=N.Build.Explore(G,"Discovered: Campo Aberto"); equal(e.title,"Campo Aberto"); equal(e.actions[1].kind,"map")
    local r=N.Build.Standing(G,"You are now Honored with Dornogal."); equal(r.title,"Honored"); equal(r.key,"r:Dornogal")
    equal(N.Build.Achievement(G,1,"Herói",10).desc,"You have earned the achievement Herói! · 10 pontos")
    -- Sem a global: o texto do ptBR do jogo (fallback) e o padrão com caracteres mágicos escapados.
    equal(N.Build.Loot(nil,"m","|Hitem:1|h[X]|h",1).desc,"Você recebe o saque: X.")
    equal(N.Match("Ganho (%d%%): %s.","Ganho (5%): ouro."),"5")
    equal(N.Plain("|cffffffffA|r |Hitem:1|h[B]|h|T1:0|t"),"A [B]")
end)

test("valores secretos viram texto genérico sem erro e sem dado inventado",function()
    local N=t.core().Notifications
    local SECRET={}
    N.SetSecret(function(value) return value==SECRET end)
    equal(N.Readable(SECRET),nil); equal(N.Readable("ok"),"ok"); equal(N.Readable(""),nil); equal(N.Readable(0/0),nil)
    local w=N.Build.Whisper(nil,N.Readable(SECRET),N.Readable(SECRET))
    equal(w.title,"Novo sussurro"); equal(w.who,nil); equal(w.reply,false); equal(w.actions,nil); equal(w.key,nil)
    equal(w.desc,"Abra o chat para ler.")
    local inv=N.Build.Invite(nil,nil,"prompt"); equal(inv.title,"Convite para grupo"); equal(inv.actions,nil)
    assert(inv.desc:find("janela da Blizzard",1,true))
    N.SetSecret(nil)
end)

-- Cena integrada: cliente dos cantos (botões seguros) + minimapa, rastreador e prompt de convite simulados.
local function rectFrame(env,parent,left,bottom,right,top)
    return {GetLeft=function() return left end,GetRight=function() return right end,GetBottom=function() return bottom end,
        GetTop=function() return top end,GetEffectiveScale=function() return parent:GetEffectiveScale() end,
        IsShown=function() return true end,IsVisible=function() return true end}
end
local function scene(width,height,options)
    options=options or {}
    width,height=width or 1920,height or 1080
    local s=t.cornersScene(width,height,{chat=false})
    local env,parent=s.r.env,s.r.parent
    -- Minimapa no canto de cima à direita (as medidas do Retail em 1920×1080, em unidades do UIParent).
    local ph=parent:GetHeight(); local pw=parent:GetWidth()
    s.minimap={left=pw-210,right=pw-20,top=ph-30,bottom=ph-220}
    env.Minimap=rectFrame(env,parent,s.minimap.left,s.minimap.bottom,s.minimap.right,s.minimap.top)
    if options.tracker then
        s.tracker={left=pw-260,right=pw-10,top=ph-240,bottom=ph-560}
        env.ObjectiveTrackerFrame=rectFrame(env,parent,s.tracker.left,s.tracker.bottom,s.tracker.right,s.tracker.top)
    end
    s.sent={}; s.tells={}; s.alert={unregistered=0,registered=0}
    env.C_ChatInfo={SendChatMessage=function(text,kind,lang,target) s.sent[#s.sent+1]={text,kind,target} end,
        InChatMessagingLockdown=function() return s.lockdown==true end}
    env.ChatFrameUtil={SendTell=function(name) s.tells[#s.tells+1]=name end}
    env.AlertFrame={UnregisterEvent=function(_,event) equal(event,"ACHIEVEMENT_EARNED"); s.alert.unregistered=s.alert.unregistered+1 end,
        RegisterEvent=function(_,event) equal(event,"ACHIEVEMENT_EARNED"); s.alert.registered=s.alert.registered+1 end}
    -- Prompt PARTY_INVITE da Blizzard: dois botões comuns.
    s.popup={button1=env.CreateFrame("Button",nil,parent),button2=env.CreateFrame("Button",nil,parent)}
    function s.popup:GetButton1() return self.button1 end
    function s.popup:GetButton2() return self.button2 end
    env.StaticPopup_FindVisible=function(which) equal(which,"PARTY_INVITE"); return s.popupShown and s.popup or nil end
    env.GetCursorPosition=function() return (s.cursor or {0,0})[1],(s.cursor or {0,0})[2] end
    env.unpack=unpack
    t.loadModule("Integration/Notifications.lua",s.n,env)
    local ui=s.n.NotificationsUI
    ui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    s.nui=ui
    ui.SetNowForTest(1000)
    ui.Handle("PLAYER_ENTERING_WORLD")
    function s.cards() return ui.Surface().cards end
    function s.rect() return ui.Surface().rect end
    return s
end
t.notificationsScene=scene
t.configuration.notificationsScene=scene

test("pilha fica abaixo do minimapa alinhada à direita com o mais novo aberto e os anteriores recolhidos",function()
    local s=scene()
    for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
    local cards=s.cards(); equal(#cards,3)
    equal(cards[1].notice.type,"whisper"); equal(cards[1].open,true); equal(cards[2].open,false); equal(cards[3].open,false)
    local r=s.rect()
    local u=math.min(1920,1080*3440/1440)/100
    local mmBottom=1080-s.minimap.bottom
    assert(math.abs(r.top-(mmBottom+.35*u))<.01,"topo "..r.top)
    assert(math.abs(r.left+r.width-s.minimap.right)<.01,"borda direita "..(r.left+r.width))
    -- Recolhido: sem ações; o aberto mostra "Responder" e "Abrir conversa".
    equal(cards[1].actions[1]:IsShown(),true); equal(cards[1].actions[1].text.text,"Responder")
    equal(cards[2].actions[1]:IsShown(),false)
    -- Mouse num cartão recolhido: ele abre (e o tempo de todos pausa).
    s.nui.SetHoverForTest(cards[3]); s.nui.Layout()
    equal(cards[3].open,true); equal(s.nui.Surface().paused,true)
    local before=cards[1].notice.remaining
    s.nui.Tick(2); equal(cards[1].notice.remaining,before)
    s.nui.SetHoverForTest(nil); s.nui.Layout(); s.nui.Tick(2); assert(cards[1].notice.remaining<before)
end)

test("limite visível vira +N repetidos somam ×N e o tempo dispensa sozinho",function()
    local s=scene()
    assert(s.settings.Set("ntfMax",2))
    s.nui.Sample("quest"); s.nui.Sample("done"); s.nui.Sample("explore")
    local surface=s.nui.Surface()
    equal(#s.cards(),2); equal(surface.model.over,1); equal(surface.more:IsShown(),true)
    equal(surface.more.text.text,"+1 no histórico")
    s.nui.Sample("loot"); s.nui.Sample("loot")
    local loot=s.cards()[1]; equal(loot.notice.type,"loot"); equal(loot.notice.count,6); equal(loot.count.text,"×6")
    -- Saque na cor da qualidade (Incomum).
    local r,g,b=loot.title.textColor[1],loot.title.textColor[2],loot.title.textColor[3]
    assert(math.abs(r-0x1e/255)<1e-6 and math.abs(g-1)<1e-6 and math.abs(b)<1e-6,"cor da qualidade")
    s.nui.Tick(30); s.nui.Tick(1)
    equal(#s.cards(),0)
end)

test("ações seguras acionam o micro botão só fora de combate e soltam antes do bloqueio",function()
    local s=scene()
    s.nui.Sample("quest")
    local surface=s.nui.Surface()
    local over=surface.secure[1]
    assert(over,"botão seguro ausente")
    equal(over.template,"SecureActionButtonTemplate"); equal(over:GetAttribute("type1"),"click")
    equal(over:GetAttribute("clickbutton"),s.r.env.QuestLogMicroButton); equal(over.all,s.cards()[1].actions[1])
    equal(over.parent,s.r.parent)
    -- O cartão não é seguro (nada protegido dentro dele).
    for _,card in ipairs(s.cards()) do equal(card.template,nil) end
    -- Combate: PLAYER_REGEN_DISABLED solta tudo antes do bloqueio; um cartão novo não cria nada seguro.
    s.nui.Handle("PLAYER_REGEN_DISABLED"); s.combat=true
    equal(over:IsShown(),false); equal(over.all,nil)
    s.nui.Sample("ach")
    equal(#surface.secure,1)
    local ach=s.cards()[1]; equal(ach.actions[1].blocked,true); assert(ach.actions[1].tip:find("combate",1,true))
    s.combat=false; s.nui.Handle("PLAYER_REGEN_ENABLED")
    equal(over:IsShown(),true); equal(over:GetAttribute("clickbutton"),s.r.env.AchievementMicroButton)
    -- Clique seguro: PostClick dispensa o cartão.
    over.scripts.PostClick(over,"LeftButton")
    s.nui.Tick(1)
    equal(s.cards()[1].notice.type,"quest")
end)

test("convite aceita e rejeita pelos botões do prompt da Blizzard e some com o cancelamento",function()
    local s=scene()
    s.popupShown=true
    s.nui.Fire("PARTY_INVITE_REQUEST","Thalyra",false,false,false,true,false,"Player-1",false)
    local card=s.cards()[1]; equal(card.notice.type,"invite")
    equal(card.actions[1].text.text,"Aceitar"); equal(card.actions[2].text.text,"Rejeitar")
    local secure=s.nui.Surface().secure
    equal(secure[1]:GetAttribute("clickbutton"),s.popup.button1); equal(secure[2]:GetAttribute("clickbutton"),s.popup.button2)
    s.nui.Fire("PARTY_INVITE_CANCEL"); s.nui.Tick(1)
    equal(#s.cards(),0)
    -- Sessão de missão (ou LFG): sem prompt PARTY_INVITE, o cartão só aponta a janela da Blizzard.
    s.popupShown=false
    s.nui.Fire("PARTY_INVITE_REQUEST","Thalyra",false,false,false,true,false,"Player-1",true)
    card=s.cards()[1]; equal(card.notice.actions,nil); assert(card.notice.desc:find("janela da Blizzard",1,true))
end)

test("sussurro responde no cartão fora de combate e do bloqueio de mensagens",function()
    local s=scene()
    s.nui.Fire("CHAT_MSG_WHISPER","tá on?","Grumak-Reino")
    local card=s.cards()[1]
    equal(card.notice.title,"Grumak-Reino sussurra:"); equal(card.notice.say,"tá on?")
    card.actions[1].scripts.OnClick(card.actions[1])
    equal(card.replying,true); equal(card.input:IsShown(),true)
    card.input.text="  já vou  "; card.input.scripts.OnEnterPressed(card.input)
    equal(#s.sent,1); equal(s.sent[1][1],"já vou"); equal(s.sent[1][2],"WHISPER"); equal(s.sent[1][3],"Grumak-Reino")
    equal(card.sentText,"Enviado para Grumak-Reino: já vou")
    -- Bloqueio de mensagens (encontro) e combate: nada é enviado; o botão diz por quê.
    s.lockdown=true
    s.nui.Fire("CHAT_MSG_WHISPER","outra","Grumak-Reino")
    s.nui.Layout()
    card=s.cards()[1]; equal(card.actions[1].blocked,true); assert(card.actions[1].tip:find("bloqueou",1,true))
    card.actions[2].scripts.OnClick(card.actions[2]); equal(#s.tells,0)
    s.lockdown=false; s.nui.Layout()
    card.actions[2].scripts.OnClick(card.actions[2]); equal(s.tells[1],"Grumak-Reino")
end)

test("Esc dispensa o cartão sob o mouse arrastar para a direita dispensa e o histórico filtra",function()
    local s=scene()
    s.nui.Sample("quest"); s.nui.Sample("level")
    local root=s.nui.Surface().root
    local level=s.cards()[1]
    s.nui.SetHoverForTest(level); s.nui.Layout()
    root.scripts.OnKeyDown(root,"ESCAPE"); s.nui.Tick(1)
    equal(#s.cards(),1); equal(s.cards()[1].notice.type,"quest")
    -- Arrasto: mais de 35% da largura para a direita.
    local quest=s.cards()[1]
    s.cursor={0,0}; quest.iconHit.scripts.OnMouseDown(quest.iconHit,"LeftButton")
    s.cursor={s.nui.Surface().rect.width*.5*s.r.parent:GetEffectiveScale(),0}; s.nui.Tick(.01)
    quest.iconHit.scripts.OnMouseUp(quest.iconHit,"LeftButton"); s.nui.SetHoverForTest(nil); s.nui.Tick(1)
    equal(#s.cards(),0)
    -- Sino: histórico com grupos, filtro e Limpar tudo.
    s.nui.ToggleHistory(true)
    local surface=s.nui.Surface(); equal(surface.historyOpen,true); equal(surface.history:IsShown(),true)
    assert(s.region("AGORA"),"grupo Agora ausente")
    assert(s.region("Missão aceita"),"linha da missão ausente")
    s.nui.Surface().history.clear.scripts.OnClick(s.nui.Surface().history.clear)
    assert(s.region("Nada por aqui ainda."))
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(s.nui.Surface().historyOpen,false)
end)

test("notificações respeitam a âncora sobre o rastreador e janelas",function()
    local s=scene(1920,1080,{tracker=true})
    s.nui.Sample("quest")
    local r=s.rect()
    equal(r.right,s.minimap.right)
    equal(s.nui.Surface().quiet,false)
    s.profiles.SetPieces({notifications={x=-4,y=-2,scale=80}})
    s.nui.SetObstaclesForTest({{left=0,top=0,width=1600,height=1080,name="janela"}})
    s.nui.Layout()
    local placed=s.rect()
    assert(math.abs(placed.right-r.right+43.2)<.01 and math.abs(placed.top-r.top-21.6)<.01)
    equal(s.nui.Surface().quiet,false)
    local point,_,relative,x,y=s.nui.Surface().root:GetPoint()
    equal(point,"TOPRIGHT"); equal(relative,"TOPRIGHT")
    assert(math.abs(1920+x*placed.scale-placed.right)<.01 and math.abs(y*placed.scale+placed.top)<.01)
    s.nui.SetObstaclesForTest({{left=0,top=0,width=1920,height=1080}},true)
    s.nui.Layout()
    equal(s.nui.Surface().quiet,true); equal(s.cards()[1]:IsShown(),false); equal(s.nui.Surface().bell:IsShown(),true)
    local result=s.nui.Sample("level"); equal(result,"quiet"); equal(s.nui.Surface().model.Badge(),1)
    assert(s.region("1"),"contagem do sino ausente")
    -- Um excesso anterior fica contado no sino, sem uma segunda pílula no modo discreto.
    local model=s.nui.Surface().model
    model.over=3; s.nui.Layout()
    equal(s.nui.Surface().more:IsShown(),false); equal(model.Badge(),4)
    equal(#model.cards,1); equal(model.over,3)
end)

test("amostra de notificações ignora a barra vertical do personagem",function()
    for _,size in ipairs({85,100,130}) do
        local s=scene(3440,1440)
        s.settings.Apply({textSize=size,ntfMax=4})
        local parent=s.r.parent
        local top=parent:GetHeight()-s.rect().top-30
        s.r.env.MultiBarRight=rectFrame(s.r.env,parent,parent:GetWidth()-150,10,parent:GetWidth(),top)
        s.nui.UseFixtureForTest(true)
        s.nui.SetObstaclesForTest({},true)
        s.nui.Layout()
        for _,kind in ipairs({"level","rep","quest","loot","whisper"}) do s.nui.Sample(kind) end
        s.nui.Tick(1); s.nui.Layout()
        equal(#s.cards(),4)
        s.nui.ToggleHistory(true)
        assert(s.nui.Surface().historyFit.rows>0)
    end
end)

test("amostra de notificações usa obstáculo próprio e devolve a sessão real",function()
    local s=scene(1920,1080,{tracker=true})
    s.nui.Sample("quest")
    s.nui.ToggleHistory(true)
    local real=s.nui.Surface().model
    s.nui.UseFixtureForTest(true)
    s.nui.SetObstaclesForTest({},true)
    s.nui.Layout()
    equal(s.nui.Surface().historyOpen,false)
    equal(#s.nui.Surface().model.history,0)
    s.nui.Sample("whisper")
    assert(s.rect().right>s.tracker.left)
    s.nui.ToggleHistory(true)
    equal(s.nui.Surface().historyFit.rows,1)
    s.nui.SetObstaclesForTest(nil)
    s.nui.UseFixtureForTest(false)
    s.nui.Layout()
    equal(s.nui.Surface().model,real)
    equal(s.nui.Surface().historyOpen,true)
    equal(real.history[1].type,"quest")
    equal(s.rect().right,s.minimap.right)
end)

test("combate só com importantes resume ao sair e a opção esconde o alerta de conquista sem contaminar",function()
    local s=scene()
    assert(s.settings.Set("ntfCombat",true))
    s.nui.Handle("PLAYER_REGEN_DISABLED"); s.combat=true
    equal(s.nui.Sample("quest"),"wait"); equal(s.nui.Sample("loot"),"wait"); equal(s.nui.Sample("whisper"),"show")
    s.combat=false; s.nui.Handle("PLAYER_REGEN_ENABLED")
    local top=s.cards()[1]; equal(top.notice.type,"system"); equal(top.notice.title,"Durante o combate: 2 notificações")
    equal(top.actions[1].text.text,"Ver histórico")
    top.actions[1].scripts.OnClick(top.actions[1]); equal(s.nui.Surface().historyOpen,true)
    -- AlertFrame: UnregisterEvent ao ligar, RegisterEvent ao desligar (uma vez cada).
    equal(s.alert.unregistered,0)
    assert(s.settings.Set("ntfHideAchievementAlert",true)); equal(s.alert.unregistered,1); equal(s.nui.Surface().alertOff,true)
    assert(s.settings.Set("ntfHideAchievementAlert",false)); equal(s.alert.registered,1)
end)

-- 0.26.1: ao entrar no jogo, a 0.26.0 registrou notifications_failed com font_pending (Window.lua:153 pelo leiaute da
-- pilha): a recusa por fonte pendente era testada com tostring(fault), e o fault do diagnóstico é uma tabela.
test("pilha espera a fonte carregar sem desenhar e sem registrar erro no diagnóstico",function()
    local s=scene()
    local records={}
    s.n.DiagnosticAPI.Bind(function(entry) records[#records+1]=entry end)
    local F=s.n.FontAPI
    local prepare,watch,apply=F.Prepare,F.Watch,F.Apply
    local watched
    F.Watch=function(callback,key) if key=="notifications" then watched=callback end; return watch(callback,key) end
    -- Fonte carregada, ainda aplicando no texto do cartão: sem erro; tenta de novo depois.
    F.Apply=function() return nil,false end
    s.nui.Sample("quest"); s.nui.Layout()
    equal(#records,0,records[1] and tostring(records[1].code)..": "..tostring(records[1].message))
    F.Apply=apply
    s.nui.Layout(); assert(#s.cards()>=1,"cartão não montado depois da fonte")
    -- Fonte ainda carregando: nada é desenhado, nada vai ao diagnóstico, e o aviso de carga chama o leiaute de novo.
    F.Prepare=function() return false end
    local before=#s.cards()
    s.nui.Sample("loot"); s.nui.Layout()
    equal(#s.cards(),before); equal(s.nui.FontsReady(),false); assert(watched,"leiaute não espera o aviso da fonte")
    equal(#records,0)
    F.Prepare=prepare
    watched(); s.nui.Tick(0); s.nui.Layout()
    equal(#s.cards(),before+1); equal(#records,0)
    F.Watch=watch
end)

test("fontes reais montam os cartões e nome ou texto de chat nunca chegam ao que é salvo",function()
    local s=scene()
    local env=s.r.env
    env.C_QuestLog={GetTitleForQuestID=function(id) return id==7 and "Missão Sete" or nil end,
        GetQuestObjectives=function(id) return id==7 and {{text="Lobos mortos: 0/8",numRequired=8}} or {} end}
    env.GetCoinTextureString=function(money) return math.floor(money/10000).." ouro" end
    env.GetGameMessageInfo=function(kind) return kind==99 and "ERR_ZONE_EXPLORED" or "ERR_OTHER" end
    env.GetAchievementInfo=function(id) return id,"Feito",10,true,1,1,26,"desc",0,"icone" end
    env.C_Item={GetItemInfoInstant=function() return 1,"t","s","e","icone" end,GetItemQualityByID=function() return 0 end}
    s.nui.Fire("QUEST_ACCEPTED",7); equal(s.cards()[1].notice.title,"Missão Sete"); equal(s.cards()[1].notice.desc,"Lobos mortos: 0/8")
    s.nui.Fire("QUEST_TURNED_IN",7,0,0); equal(s.cards()[1].notice.type,"done"); equal(s.cards()[1].notice.title,"Missão Sete")
    equal(s.cards()[1].notice.desc,nil)
    s.nui.Fire("QUEST_ACCEPTED",8); s.nui.Fire("QUEST_TURNED_IN",8,0,50000); equal(s.cards()[1].notice.desc,"Recompensa: 5 ouro")
    -- Item comum ×3 + ×2: título limpo, ×5 na marca, linha de baixo sem colchetes nem códigos (o relato da 0.24.2).
    env.C_Item.GetItemQualityByID=function() return 1 end
    s.nui.Fire("CHAT_MSG_LOOT","Você recebe o saque: |cffffffff|Hitem:6::::|h[Fio de Tecido Tecelão]|h|rx3.")
    s.nui.Fire("CHAT_MSG_LOOT","Você recebe o saque: |cffffffff|Hitem:6::::|h[Fio de Tecido Tecelão]|h|rx2.")
    local lootCard=s.cards()[1].notice
    equal(lootCard.title,"Fio de Tecido Tecelão"); equal(lootCard.count,5); equal(lootCard.desc,"Você recebe o saque: Fio de Tecido Tecelão.")
    assert(not lootCard.desc:find("[%[%]|]"),lootCard.desc)
    env.C_Item.GetItemQualityByID=function() return 0 end
    s.nui.Fire("UI_INFO_MESSAGE",98,"outro aviso"); equal(s.cards()[1].notice.type,"loot")
    s.nui.Fire("UI_INFO_MESSAGE",99,"Descoberto: Campo Aberto"); equal(s.cards()[1].notice.title,"Campo Aberto")
    s.nui.Fire("ACHIEVEMENT_EARNED",5); equal(s.cards()[1].notice.title,"Feito")
    -- Item cinza (abaixo de Comum): só o histórico.
    s.nui.Fire("CHAT_MSG_LOOT","Você recebe o saque: |cff9d9d9d|Hitem:5::::|h[Osso]|h|r.")
    equal(s.cards()[1].notice.type,"ach"); equal(s.nui.Surface().model.history[1].title,"Osso")
    s.nui.Fire("PLAYER_LEVEL_UP",80); equal(s.cards()[1].notice.title,"Nível 80")
    s.nui.Fire("CHAT_MSG_WHISPER","segredo de Thalyra","Thalyra-Reino")
    s.nui.Fire("PARTY_INVITE_REQUEST","Morgrim-Reino",false,false,false,true,false,"Player-2",false)
    -- Nada disso vai para o que é salvo: configurações (perfis incluídos) e o sentinela (só tipo e resultado).
    local saved=t.serialize(s.root)
    for _,secret in ipairs({"Thalyra","Morgrim","segredo","Missão Sete","Campo Aberto"}) do
        assert(not saved:find(secret,1,true),"gravado: "..secret)
    end
    equal(s.nui.Surface().model.history[1].type,"invite")
    -- Histórico (memória da sessão): o sussurro mostra remetente e trecho.
    s.nui.ToggleHistory(true)
    local whisperRow
    for _,row in ipairs(s.nui.Surface().rows) do if row:IsShown() and tostring(row.title.text):find("^Thalyra%-Reino: segredo") then whisperRow=row end end
    assert(whisperRow,"sussurro sem remetente e trecho no histórico")
    saved=t.serialize(s.root)
    assert(not saved:find("Thalyra",1,true),"histórico gravado")
end)

-- 0.24.1: o sentinela nunca tira print. Pilha real e sentinela real no mesmo cliente: sussurro e convite de verdade
-- (simulados pelos eventos do jogo) são observados, a evidência é gravada e nenhum Screenshot é chamado.
local function withSentinel(s)
    local env=s.r.env
    s.shots=0
    env.Screenshot=function() s.shots=s.shots+1 end
    env.date=os.date
    env.GetServerTime=env.GetServerTime or function() return 1795000000 end
    env.IsInInstance=function() return false,"none" end
    env.debugprofilestop=env.debugprofilestop or function() return 0 end
    t.loadModule("Diagnostics/Sentinel.lua",s.n,env)
    t.loadModule("Integration/Sentinel.lua",s.n,env)
    s.selfTestRoot={schemaVersion=1,runs={}}
    s.store=assert(s.n.Sentinel.Open(s.selfTestRoot))
    s.n.SentinelAPI.Initialize({Store=function() return s.store end,Enabled=function() return true end,
        Version=function() return "0.24.1" end,Effects=function() return nil end,Dialog=function() return nil end})
    return s
end

test("sentinela não tira print com sussurro ou convite real na pilha e grava só tipo e resultado",function()
    local s=withSentinel(scene())
    s.popupShown=true
    s.nui.Handle("CHAT_MSG_WHISPER","segredo de Thalyra","Thalyra-Reino")
    s.nui.Handle("PARTY_INVITE_REQUEST","Morgrim-Reino",false,false,false,true,false,"Player-2",false)
    s.nui.Tick(.5)
    -- Os dois cartões estão na pilha, com nome e fala visíveis.
    local kinds={}
    for _,card in ipairs(s.cards()) do kinds[card.notice.type]=true end
    assert(kinds.whisper and kinds.invite,"sussurro e convite na pilha")
    -- Resposta e Aceitar também passam pelo sentinela (ntf_action).
    local whisper
    for _,card in ipairs(s.cards()) do if card.notice.type=="whisper" then whisper=card end end
    whisper.actions[1].scripts.OnClick(whisper.actions[1])
    whisper.input.text="já vou"; whisper.input.scripts.OnEnterPressed(whisper.input)
    -- Demais tipos reais e o combate também não tiram print.
    s.nui.Handle("PLAYER_LEVEL_UP",80)
    s.n.SentinelAPI.Handle("PLAYER_REGEN_DISABLED"); s.n.SentinelAPI.Handle("PLAYER_REGEN_ENABLED")
    s.n.SentinelAPI.CornerOpened("GuildMicroButton"); s.n.SentinelAPI.LfgAction("LeaveLFG")
    equal(s.shots,0)
    local cases=s.selfTestRoot.sentinel.cases
    equal(cases.ntf_whisper.last.status,"passed"); equal(cases.ntf_invite.last.status,"passed")
    equal(cases.ntf_action.last.evidence[1],"ação reply fora de combate")
    for id,case in pairs(cases) do equal(case.last.shot,nil,id) end
end)

-- 0.24.1: nada vindo dos eventos de chat ou de grupo chega aos três SavedVariables de dados.
-- 1) A composição completa (Bootstrap: diário, diagnóstico, autoteste e sentinela) não escuta esses eventos.
-- 2) O único consumidor, a pilha, roda com o sentinela real (NerdWow_SelfTest) e o diagnóstico real
--    (NerdWow_Diagnostics), inclusive com uma falha no meio, e nada do que eles gravam contém nome ou texto.
local CHAT_OR_GROUP={"^CHAT_MSG_","^PARTY_INVITE","^GROUP_","^TALKINGHEAD_","^BN_","^CLUB_","^GUILD_","^LFG_INVITE"}
test("nenhum nome ou texto dos eventos de chat ou de grupo chega a NerdWow_SelfTest, NerdWow_Diagnostics ou NerdWow_Journal",function()
    local c=t.client()
    c.start(); c.flush()
    for event in pairs(c.registered) do
        for _,pattern in ipairs(CHAT_OR_GROUP) do assert(not event:find(pattern),"a composição escuta "..event) end
    end
    local s=withSentinel(scene())
    local names={"Thalyra","Morgrim","Grumak","Vexa","Lunaris"}
    local texts={"segredo do cofre","senha 1234","encontro na ponte"}
    s.popupShown=true
    s.nui.Handle("CHAT_MSG_WHISPER",texts[1],names[1].."-Reino")
    s.nui.Handle("PARTY_INVITE_REQUEST",names[2].."-Reino",false,false,false,true,false,"Player-2",false)
    s.nui.Handle("CHAT_MSG_MONSTER_WHISPER",texts[2],names[3])
    s.nui.Handle("CHAT_MSG_SYSTEM",names[4].." "..texts[3])
    s.nui.Handle("PARTY_INVITE_CANCEL")
    -- Falha no meio do convite (prompt quebrado): o diagnóstico grava a etapa, nunca os argumentos do evento.
    s.r.env.StaticPopup_FindVisible=function() error("prompt quebrado") end
    s.nui.Handle("PARTY_INVITE_REQUEST",names[5].."-Reino",false,false,false,true,false,"Player-5",false)
    s.nui.Tick(.5)
    assert(#s.records>0,"a falha foi para o diagnóstico")
    local saved={selfTest=t.serialize(s.selfTestRoot),diagnostics=t.serialize(s.records),
        journal=t.serialize(c.saved() or {}),clientDiagnostics=t.serialize(c.diagnostics() or {}),
        clientSelfTest=t.serialize(rawget(c.env,"NerdWow_SelfTest") or {}),settings=t.serialize(s.root)}
    for where,text in pairs(saved) do
        for _,secret in ipairs(names) do assert(not text:find(secret,1,true),where..": gravou "..secret) end
        for _,secret in ipairs(texts) do assert(not text:find(secret,1,true),where..": gravou "..secret) end
    end
end)

-- 0.24.2: durante o autoteste, aviso real não entra na pilha nem no histórico (que aparecem nos prints com amostras
-- fictícias); fica guardado e entra quando o autoteste termina.
test("aviso real durante o autoteste fica guardado fora da pilha e do histórico e entra no fim",function()
    local s=scene()
    local running=true
    s.n.SelfTestAPI={Running=function() return running end}
    s.nui.Handle("CHAT_MSG_WHISPER","segredo","Thalyra-Reino")
    equal(#s.cards(),0); equal(#s.nui.Surface().model.history,0); equal(s.nui.Held(),1)
    running=false
    equal(s.nui.ReleaseHeld(),1)
    equal(s.cards()[1].notice.type,"whisper"); equal(s.nui.Held(),0)
end)

test("print do autoteste esconde a pilha e o leiaute não devolve o alfa até o fim do print",function()
    local s=scene()
    s.nui.Sample("level"); s.nui.Tick(.5)
    local root=s.nui.Surface().root
    s.nui.SetShotHidden(true)
    s.nui.Layout(); s.nui.Tick(.5)
    equal(root:GetAlpha(),0)
    s.nui.SetShotHidden(false)
    assert(root:GetAlpha()>0,"alfa não voltou")
end)
