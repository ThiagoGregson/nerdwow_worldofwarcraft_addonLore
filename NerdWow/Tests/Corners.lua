-- Cantos inferiores (Dev/Cantos.md): catálogo, escolha e ordem, busca sem acento, teclas, estado do Localizador de
-- Grupos (Interface/Corners.lua) e a integração (Integration/Corners.lua) no cliente simulado, com os botões seguros,
-- o menu do jogo, o teclado, os menus de contexto, a pendência em combate e a janela Sobre.
local t=...
local test,equal=t.test,t.equal

test("catálogo dos cantos só põe botões prontos e registra os que aguardam a peça",function()
    local C=t.core().Corners
    local ready,waiting={},{}
    for _,spec in ipairs(C.BUTTONS) do
        if spec.status=="ready" then ready[#ready+1]=spec.id else waiting[#waiting+1]=spec.id end
        assert(spec.status=="ready" or spec.status=="waiting")
        if spec.kind=="click" then assert(spec.target:find("MicroButton$"),"botão seguro sem micro botão: "..spec.id) end
    end
    equal(table.concat(ready,","),"menu,chat,about,bags,quests,collections,economy,achievements")
    equal(table.concat(waiting,","),"bars")
    equal(table.concat(C.Waiting(),","),"bars")
    -- Padrões: mantém as posições dos botões existentes e acrescenta Economia no quinto espaço.
    equal(table.concat(C.DEFAULTS.left,","),"menu,chat,about"); equal(table.concat(C.DEFAULTS.right,","),"bags,quests,collections,achievements,economy")
    local choices=C.Choices(); equal(#choices,9); equal(choices[1].value,"none"); equal(choices[1].text,"Vazio")
    for _,choice in ipairs(choices) do assert(choice.value=="none" or C.Ready(choice.value)) end
    equal(C.Field("left",1),"cornerLeft1"); equal(C.Field("right",5),"cornerRight5")
    equal(C.Default("left",3),"about"); equal(C.Default("right",4),"achievements")
end)

test("posições resolvem ordem, pulam vazio desconhecido e aguardando e não repetem botão",function()
    local C=t.core().Corners
    local saved={cornerLeft1="about",cornerLeft2="chat",cornerLeft3="menu",cornerLeft4="xyz",cornerLeft5="none",
        cornerRight1="menu",cornerRight2="achievements",cornerRight3="bags",cornerRight4="none",cornerRight5="quests"}
    local lists=C.Resolve(function(field) return saved[field] end)
    equal(table.concat(lists.left,","),"about,chat,menu")
    equal(table.concat(lists.right,","),"achievements,bags,quests")
    assert(C.Same(lists,{left={"about","chat","menu"},right={"achievements","bags","quests"}}))
    assert(not C.Same(lists,{left={"menu","about"},right={"achievements","bags","quests"}}))
    -- Geometria do canto: 2·.62u de moldura, 2,02u por botão e .16u entre eles.
    local w,h=C.Size(4); assert(math.abs(w-(1.24+4*2.02+3*.16))<1e-9); assert(math.abs(h-(1.24+2.02))<1e-9)
end)

test("menu do jogo agrupa como o mockup, busca sem acento e esconde o indisponível",function()
    local C=t.core().Corners
    local list=C.MenuList("",nil)
    local groups,items={},0
    for _,entry in ipairs(list) do if entry.kind=="group" then groups[#groups+1]=entry.title else items=items+1 end end
    -- 0.58.0: grupo NerdWow com todas as janelas do addon (Bolsas, Itens, Profissões, Missões, Coleções, Personagens e
    -- economia, Organizador, Notificações e Sobre); as Configurações seguem em Sistema, abaixo do Menu do Jogo.
    equal(table.concat(groups,","),"Personagem,NerdWow,Social,Descobrir,Sistema"); equal(items,22)
    local nerd={}
    for _,entry in ipairs(list) do if entry.group=="NerdWow" then nerd[#nerd+1]=entry.spec.id end end
    equal(table.concat(nerd,","),"nwbags,nwitems,nwprof,qlog,mounts,economy,organizer,history,about")
    for _,id in ipairs(nerd) do
        local spec=C.Micro(id)
        assert(spec.action and spec.icon and spec.icon~="" and type(spec.binding)=="table" and spec.target==nil,id)
    end
    equal(C.Micro("organizer").binding[1],"NERDWOW_BANK_ORGANIZER"); equal(C.Micro("nwitems").binding[1],"NERDWOW_ACCOUNT_ITEMS")
    for query,id in pairs({organizador="organizer",bancos="organizer",notificacoes="history",historico="history",sobre="about",
        profissoes="nwprof",bolsas="nwbags",itens="nwitems"}) do
        local hit=false
        for _,entry in ipairs(C.MenuList(query,nil)) do if entry.spec and entry.spec.id==id then hit=true end end
        assert(hit,"busca sem "..id..": "..query)
    end
    -- 0.25.0: "Menu do Addon Nerdistórias" logo abaixo de "Menu do Jogo", no grupo Sistema; achado sem acento.
    equal(list[#list-1].spec.id,"menu"); equal(list[#list].spec.id,"addon"); equal(list[#list].group,"Sistema")
    for _,query in ipairs({"nerd","nerdistorias","NERDISTÓRIAS","addon","configuracoes","Configurações"}) do
        local hit=false
        for _,entry in ipairs(C.MenuList(query,nil)) do if entry.spec and entry.spec.id=="addon" then hit=true end end
        assert(hit,"busca sem o item do addon: "..query)
    end
    local book=C.Micro("addon"); equal(book.action,"book"); equal(book.target,nil); equal(book.keyOnly,nil)
    equal(book.binding[1],"NERDWOW_ADDON_MENU"); equal(book.icon,"icon_i_nd_star")
    -- 0.23.1: sem "↑"/"↓" (a Noto Sans não tem esses glifos): as setas vêm da integração como ícones.
    equal(C.Hint(),"Setas escolher · Enter abrir · Esc fechar")
    equal(C.Hint("[^][v]",function(k) return "<"..k..">" end),"[^][v] escolher · <Enter> abrir · <Esc> fechar")
    -- Sem acento e sem caixa: "GUIA" acha "Guia de Aventura"; "missoes" acha "Registro de Missões".
    local found=C.MenuList("missoes",nil); equal(found[1].title,"Personagem"); equal(found[2].spec.id,"quests"); equal(found[3].title,"NerdWow"); equal(found[4].spec.id,"qlog")
    found=C.MenuList("  GUIA ",nil); equal(found[2].spec.id,"journal")
    equal(C.Fold("Configurações ÁÉÍÓÚ ç"),"configuracoes aeiou c")
    equal(C.Fold("õÕ AÇÕES missões ñÑ ß"),"oo acoes missoes nn ß")
    equal(#C.MenuList("nada disso existe",nil),0)
    -- Moradia e Loja somem quando o micro botão não está disponível; o grupo some se fica vazio.
    local hidden={housing=true,shop=true}
    list=C.MenuList("",function(spec) return not hidden[spec.id] end)
    for _,entry in ipairs(list) do if entry.spec then assert(not hidden[entry.spec.id]) end end
    -- O Menu do Jogo só mostra a tecla (o OnClick do MainMenuMicroButton exige o mouse sobre ele).
    local menu=C.Micro("menu"); equal(menu.keyOnly,true); equal(menu.target,nil)
end)

test("teclas vêm de GetBindingKey no formato do mockup",function()
    local C=t.core().Corners
    equal(C.KeyText("SHIFT-P"),"Shift+P"); equal(C.KeyText("ESCAPE"),"Esc"); equal(C.KeyText("CTRL-ALT-J"),"Ctrl+Alt+J")
    equal(C.KeyText(""),nil); equal(C.KeyText(nil),nil)
    local keys={TOGGLESPELLBOOK="P"}
    equal(C.Key({"TOGGLETALENTS","TOGGLESPELLBOOK"},function(command) return keys[command] end),"P")
    equal(C.Key({"TOGGLETALENTS"},function(command) return keys[command] end),nil)
    equal(C.Key({"X"},nil),nil)
end)

test("estado do olho do Localizador vem dos modos reais da fila e da instância",function()
    local C=t.core().Corners
    local LFD,RF=1,3
    equal(C.LfgState({},RF,false,"none"),"off")
    equal(C.LfgState({[LFD]="queued"},RF,false,"none"),"queue")
    equal(C.LfgState({[LFD]="proposal"},RF,false,"none"),"queue")
    equal(C.LfgState({[LFD]="lfgparty"},RF,true,"party"),"dungeon")
    equal(C.LfgState({[RF]="lfgparty"},RF,true,"raid"),"raid")
    -- 0.23.1: grupo do Localizador fora da instância mantém o olho (para teleportar de volta).
    equal(C.LfgState({[LFD]="lfgparty"},RF,false,"none"),"dungeon")
    equal(C.LfgState({[RF]="lfgparty"},RF,false,"none"),"raid")
    equal(C.LfgState({[LFD]="abandonedInDungeon",[RF]="queued"},RF,false,"none"),"dungeon")
    equal(C.LfgState({[RF]="queued"},RF,false,"none"),"queue")
    -- 0.24.3: fila de campo de batalha, JxJ mundial ou mascotes também acende o olho, como o da Blizzard.
    equal(C.LfgState({},RF,false,"none",true),"queue")
    equal(C.LfgState({[LFD]="lfgparty"},RF,true,"party",true),"dungeon")
    equal(C.Clock(125),"2:05"); equal(C.Clock(-1),"0:00"); equal(C.Clock(0/0),"0:00"); equal(C.Clock(3600),"60:00")
end)

-- 0.24.3: tempos como QueueStatusEntry_SetFullDisplay e AddQueuedTimeToEntry (QueueStatusFrame.lua, 12.1.7.71423).
test("tempos do olho seguem o QueueStatusFrame: média só com estimativa, menos de 1 min, uma entrada por fila",function()
    local C=t.core().Corners
    local text={average="Tempo médio de espera: %s",inQueue="Tempo na fila: %s",lessMinute="< 1 min",
        duration=function(seconds,short) return (short and "c" or "l")..math.floor(seconds) end}
    local list=C.LfgTimes({{title="Masmorra",since=1000,wait=600},{title="Campo",since=1170,wait=0},{since=nil,wait=nil}},1200,text)
    equal(#list,3)
    equal(list[1].title,"Masmorra"); equal(list[1].average,"Tempo médio de espera: c600"); equal(list[1].inQueue,"Tempo na fila: l200")
    -- Sem estimativa (0 ou ausente): a Blizzard esconde a linha da média.
    equal(list[2].average,nil); equal(list[2].inQueue,"Tempo na fila: < 1 min")
    equal(list[3].average,nil); equal(list[3].inQueue,"Tempo na fila: < 1 min")
    equal(#C.LfgTimes({},1200,text),0)
    -- Rótulo do cliente sem %s ou malformado não quebra.
    equal(C.LfgTimes({{since=0,wait=90}},1200,{average="%d",inQueue="x",lessMinute="<",duration=text.duration})[1].inQueue~=nil,true)
end)

-- 0.23.1: as mesmas condições do menu do olho da Blizzard (QueueStatusFrame.lua, 12.1.7.71423).
test("ações do olho seguem as condições do QueueStatusButton da Blizzard",function()
    local C=t.core().Corners
    local function names(list) local out={} for _,a in ipairs(list) do out[#out+1]=a.action..(a.arg~=nil and "("..tostring(a.arg)..")" or "")..(a.disabled and "-" or "") end return table.concat(out,",") end
    equal(names(C.LfgActions(nil)),"")
    equal(names(C.LfgActions({categories={{category=1,mode="queued",submode="empowered"}}})),"LeaveLFG(1)")
    -- Sem "empowered" (fila do líder), a linha aparece desabilitada, como na Blizzard.
    equal(names(C.LfgActions({categories={{category=1,mode="queued",submode="unempowered"}}})),"LeaveLFG(1)-")
    local party={partyLFG=true,canTeleport=true,inDungeon=true,categories={{category=1,mode="lfgparty",active=true}}}
    equal(names(C.LfgActions(party)),"LFGTeleport(true),ConfirmOrLeaveParty")
    party.inDungeon=false; equal(names(C.LfgActions(party)),"LFGTeleport(false),ConfirmOrLeaveParty")
    party.canTeleport=false; equal(names(C.LfgActions(party)),"ConfirmOrLeaveParty")
    party.inBattlefield=true; equal(names(C.LfgActions(party)),"")
    -- noteleport fica fora; regra do feitiço de saída substitui tudo; reforço controlado pelo servidor não sai da fila.
    equal(names(C.LfgActions({partyLFG=true,canTeleport=true,categories={{category=1,mode="lfgparty",submode="noteleport",active=true}}})),"")
    equal(names(C.LfgActions({exitSpell=true,categories={{category=1,mode="queued",submode="empowered"}}})),"LeaveInstanceBySpell")
    equal(names(C.LfgActions({backfill=true,partyLFG=true,categories={{category=1,mode="queued",submode="empowered",active=true}}})),"ConfirmOrLeaveParty")
    -- Duas categorias no mesmo grupo: teleportar e sair do grupo uma vez só.
    equal(names(C.LfgActions({partyLFG=true,canTeleport=true,categories={{category=1,mode="lfgparty",active=true},{category=3,mode="lfgparty",active=true},
        {category=4,mode="suspended",submode="empowered"}}})),"LFGTeleport(false),ConfirmOrLeaveParty,LeaveLFG(4)")
end)

-- Chat da Blizzard (0.23.1) na posição do autoteste real de 13/12 (1920×1080): mensagens de 1,6% a 34,6% da largura e
-- de 7,4% a 60,6% da altura, caixa de digitação logo abaixo e abas em cima. Frações da tela, origem embaixo à esquerda.
local CHAT={ChatFrame1={.016,.074,.346,.606},ChatFrame1EditBox={.014,.042,.348,.07},GeneralDockManager={.016,.606,.346,.625}}
local function chatFrames(env,width,height,parent)
    for name,f in pairs(CHAT) do
        env[name]={GetLeft=function() return f[1]*width end,GetRight=function() return f[3]*width end,
            GetBottom=function() return f[2]*height end,GetTop=function() return f[4]*height end,
            GetEffectiveScale=function() return parent:GetEffectiveScale() end,IsShown=function() return true end,
            IsVisible=function() return true end}
    end
end
-- Retângulo do chat simulado, origem no alto à esquerda (como Corners.Pick).
local function chatRect(name,width,height)
    local f=CHAT[name]
    return {left=f[1]*width,top=height-f[4]*height,width=(f[3]-f[1])*width,height=(f[4]-f[2])*height}
end
t.chatRect=chatRect
t.configuration.chatRect=chatRect
-- Cliente simulado com a API de botões seguros: atributos, referências, trechos seguros e atalhos temporários.
-- options.chat = false: sem o chat da Blizzard (o lugar padrão do mockup).
local function scene(width,height,options)
    local s=t.configuration.scene(); local r=s.r
    r.parent:SetSize(width or 1920,height or 1080)
    local env=r.env
    env.rawget=rawget; env._G=env
    s.bindings={}; s.wrapped={}; s.clicks={}
    local function augment(frame)
        frame.attributes=frame.attributes or {}
        frame.SetAttribute=frame.SetAttribute or function(self,key,value)
            assert(not s.combat,"atributo mudado em combate: "..key); self.attributes[key]=value end
        frame.GetAttribute=frame.GetAttribute or function(self,key) return self.attributes[key] end
        frame.SetFrameRef=frame.SetFrameRef or function(self,key,value) self.attributes["frameref-"..key]=value end
        frame.HookScript=frame.HookScript or function(self,name,callback)
            local before=self.scripts[name]
            self.scripts[name]=function(...) if before then before(...) end; callback(...) end
        end
        frame.SetClampedToScreen=frame.SetClampedToScreen or function() end
        frame.SetAltArrowKeyMode=frame.SetAltArrowKeyMode or function() end
        frame.Insert=frame.Insert or function(self,text) self.text=(self.text or "")..text
            if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self,true) end end
        frame.GetText=frame.GetText or function(self) return self.text or "" end
        frame.IsVisible=frame.IsVisible or function(self) return t.configuration.visible(self) end
        frame.SetTextInsets=frame.SetTextInsets or function() end
        frame.RegisterEvent=frame.RegisterEvent or function(self,event) self.events=self.events or {}; self.events[event]=true end
        frame.SetEnabled=frame.SetEnabled or function(self,value) self.enabled=value end
        return frame
    end
    local create=env.CreateFrame
    env.CreateFrame=function(kind,name,parent,template)
        local frame=augment(create(kind,name,parent,template)); frame.template=template; frame.name=name
        if name then env[name]=frame end
        -- Show/Hide de frame protegido (com botão seguro dentro) em combate, por código inseguro: bloqueado no jogo.
        if template and template:find("Secure",1,true) then frame.protected=true end
        return frame
    end
    env.SecureHandlerWrapScript=function(frame,script,header,pre,post) s.wrapped[#s.wrapped+1]={frame=frame,header=header,pre=pre,post=post} end
    env.SetOverrideBindingClick=function(owner,priority,key,name,button) assert(not s.combat); s.bindings[key]=name end
    env.ClearOverrideBindings=function() assert(not s.combat); s.bindings={} end
    env.GetBindingKey=function(command) return ({TOGGLECHARACTER0="C",TOGGLECOLLECTIONS="SHIFT-P",TOGGLEGAMEMENU="ESCAPE"})[command] end
    env.GameTooltip={IsOwned=function() return false end,Hide=function() end,SetOwner=function() end,SetText=function() end,AddLine=function() end,Show=function() end}
    env.UISpecialFrames={}
    env.GetTime=function() return s.now or 100 end
    env.IsInInstance=function() return false,"none" end
    env.C_Timer=env.C_Timer or {After=function(_,callback) callback() end}
    -- 0.57.0: repetidor do desempenho do Sobre; s.tick() dispara os ativos.
    s.tickers={}
    env.C_Timer.NewTicker=function(seconds,callback)
        local ticker={seconds=seconds,callback=callback}
        function ticker:Cancel() self.cancelled=true end
        s.tickers[#s.tickers+1]=ticker
        return ticker
    end
    function s.tick() for _,ticker in ipairs(s.tickers) do if not ticker.cancelled then ticker.callback(ticker) end end end
    env.C_AddOns.GetAddOnMetadata=function(name,key) equal(name,"NerdWow"); equal(key,"Version"); return "9.8.7" end
    local registered={}
    local events
    env.UnitFactionGroup=env.UnitFactionGroup or function() return "Alliance" end
    s.n.Wow.ReadLocation=function() return nil end
    -- Micro botões da Blizzard: frames comuns, como no jogo (não são criados pelo NerdWow).
    for _,name in ipairs({"CharacterMicroButton","ProfessionMicroButton","PlayerSpellsMicroButton","AchievementMicroButton","QuestLogMicroButton",
        "GuildMicroButton","LFDMicroButton","CollectionsMicroButton","EJMicroButton","HousingMicroButton","StoreMicroButton"}) do
        local b=create("Button",nil,r.parent); b:Show(); env[name]=b
    end
    env.HousingMicroButton:SetEnabled(false); env.StoreMicroButton:Hide()
    if not options or options.chat~=false then chatFrames(env,width or 1920,height or 1080,r.parent) end
    -- 0.53.0: o botão de bolsas alterna a aba Bolsas pela BagWindow (também com a troca da bolsa desligada).
    s.n.BagWindow={Toggle=function() s.clicks[#s.clicks+1]="toggle"; return true end}
    t.loadModule("Integration/Chat.lua",s.n,env)
    t.loadModule("Integration/Corners.lua",s.n,env)
    local ui=s.n.CornersUI
    ui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    for _,frame in ipairs(r.frames) do if frame.scripts.OnEvent and not frame.name then events=frame end end
    s.events=events
    function s.fire(event) events.scripts.OnEvent(events,event) end
    s.ui=ui
    -- Retângulo (origem no alto à esquerda) de um frame preso a UIParent por um ponto TOPLEFT ou BOTTOMLEFT.
    function s.box(frame)
        local p=assert(frame.points and frame.points[1],"frame sem ponto")
        local target,relative,x,y=p[2],p[3],p[4] or 0,p[5] or 0
        assert(target==r.parent or (type(target)=="table" and target.all==r.parent),"âncora fora do UIParent")
        assert(relative=="TOPLEFT","ponto relativo inesperado: "..tostring(relative))
        local k=frame.scale or 1
        local w,h=(frame.width or 0)*k,(frame.height or 0)*k
        local top=-y*k
        if p[1]=="BOTTOMLEFT" then top=top-h end
        return {left=x*k,top=top,width=w,height=h}
    end
    s.fire("PLAYER_ENTERING_WORLD")
    return s
end
t.cornersScene=scene
-- A geometria offline (Tests/Geometry.lua) usa a mesma cena.
t.configuration.cornersScene=scene

test("cantos montam os botões padrão com botões seguros para as janelas da Blizzard",function()
    local s=scene()
    local surface=s.ui.Surface()
    equal(surface.left:IsShown(),true); equal(surface.right:IsShown(),true)
    equal(table.concat(surface.lists.left,","),"menu,chat,about"); equal(table.concat(surface.lists.right,","),"bags,quests,collections,achievements,economy")
    -- Missões, Coleções e Conquistas: SecureActionButtonTemplate, type1 click e clickbutton = micro botão.
    for id,target in pairs({achievements="AchievementMicroButton"}) do
        local b=surface.buttons[id]; equal(b.template,"SecureActionButtonTemplate")
        equal(b:GetAttribute("type1"),"click"); equal(b:GetAttribute("clickbutton"),s.r.env[target])
        equal(b:GetAttribute("type"),nil) -- o botão direito não aciona a janela: abre o menu de contexto
    end
    local coll=surface.buttons.collections
    equal(coll:GetAttribute("type1"),nil)
    equal(coll:GetAttribute("type2"),"click")
    equal(coll:GetAttribute("clickbutton2"),s.r.env.CollectionsMicroButton)
    -- Menu: trecho seguro abre e fecha o menu do jogo também em combate.
    local menu=surface.buttons.menu; equal(menu.template,"SecureHandlerClickTemplate")
    assert(menu:GetAttribute("_onclick"):find("GetFrameRef(\"menu\")",1,true)); equal(menu:GetAttribute("frameref-menu"),surface.menu)
    -- Ordem: o canto direito cresce da direita para a esquerda (row-reverse), o esquerdo da esquerda para a direita.
    local function x(b) return b.points[1][4] end
    assert(x(surface.buttons.menu)<x(surface.buttons.about)); assert(x(surface.buttons.bags)>x(surface.buttons.quests))
end)

test("cantos: faixa limita os deslocamentos guardados e devolve a posicao ao desligar",function()
    local s=scene(1920,1080,{chat=false})
    local layout=s.profiles.Pieces()
    layout.cornerLeft={y=-10}; layout.cornerRight={y=-10}
    s.profiles.SetPieces(layout)
    s.ui.Apply()
    local placedBefore=s.ui.Surface().placed
    local before={left=placedBefore.left.top,right=placedBefore.right.top}
    local dock={left=0,right=1920,top=850,foot=5,seam=1}
    s.n.StatusBarsUI={Dock=function() return dock end,ReferenceCorners=function() return false end}
    s.ui.Apply()
    for _,side in ipairs({"left","right"}) do
        local placed=s.ui.Surface().placed[side]
        assert(placed.top+placed.height<=dock.top+.00001,"canto sobre a faixa")
    end
    dock=nil; s.ui.Apply()
    for _,side in ipairs({"left","right"}) do
        equal(s.ui.Surface().placed[side].top,before[side])
    end
end)

test("menu do jogo busca sem acento navega pelo teclado e devolve o foco ao botão",function()
    local s=scene()
    s.ui.OpenMenu()
    local surface=s.ui.Surface(); equal(surface.menu:IsShown(),true); equal(surface.list,"menu")
    -- Moradia (desabilitada) e Loja (escondida) não aparecem.
    local order=table.concat(surface.menu.order,",")
    assert(not order:find("housing",1,true) and not order:find("shop",1,true),order)
    -- 0.58.0: Sobre o NerdWow (grupo NerdWow) é a única janela do addon nesta cena; as outras não foram carregadas.
    equal(order,"character,professions,spells,achievements,quests,about,guild,lfg,collections,journal,menu,addon")
    s.ui.SetMenuFixtureForTest(true)
    local full=table.concat(surface.menu.order,",")
    assert(full:find("housing",1,true) and full:find("shop",1,true),full)
    s.ui.SetMenuFixtureForTest(nil)
    equal(table.concat(surface.menu.order,","),order)
    -- Busca "colecoes": só Coleções, já marcada; Enter vira atalho temporário para o botão seguro da linha.
    s.ui.Query("colecoes"); equal(table.concat(surface.menu.order,","),"collections")
    equal(s.bindings.ENTER,"NerdWowCornerRow9")
    -- Setas: desce e sobe pela lista; Esc fecha e o foco volta ao botão Menu.
    s.ui.Query(""); s.ui.Key("DOWN"); equal(s.ui.Surface().cursor,1); equal(s.bindings.ENTER,"NerdWowCornerRow1")
    s.ui.Key("DOWN"); equal(s.ui.Surface().cursor,2); s.ui.Key("END"); equal(s.ui.Surface().cursor,12)
    -- Menu do Addon (linha comum) e Menu do Jogo (só a tecla): sem atalho temporário de botão seguro.
    equal(s.bindings.ENTER,nil); s.ui.Key("UP"); equal(s.ui.Surface().cursor,11); equal(s.bindings.ENTER,nil)
    s.ui.Key("ESCAPE"); equal(surface.menu:IsShown(),false); equal(s.ui.Surface().focus,"menu")
    -- Cada linha segura fecha o menu depois do clique por um trecho seguro.
    local closes=0; for _,w in ipairs(s.wrapped) do if w.header==surface.menu then closes=closes+1; equal(w.post," owner:Hide() ") end end
    equal(closes,11)
end)

test("menu do jogo rola a lista completa quando ela excede a tela, sem reduzir as fontes",function()
    local s=scene(1024,576,{chat=false})
    s.n.QuestWindow={Toggle=function() return true end}
    s.n.CollectionsUI={Toggle=function() return true end}
    s.n.EconomyUI={Toggle=function() return true end}
    s.n.BagsWindowUI={Toggle=function() return true end}
    s.n.BankOrganizerWindow={Toggle=function() return true end}
    s.n.NotificationsUI={ToggleHistory=function() end,Invalidate=function() end}
    s.settings.Set("textSize",130)
    s.ui.SetMenuFixtureForTest(true); s.ui.OpenMenu()
    local surface=s.ui.Surface()
    local m=surface.menu
    equal(#m.order,#s.n.Corners.MICRO)
    assert(m.scrollMax>0,"lista deveria rolar")
    assert(m:GetHeight()<=576,"menu maior que a tela")
    local font=surface.menuRows.character.label.size
    m.scroll.scripts.OnMouseWheel(m.scroll,-2)
    assert(m.scroll:GetVerticalScroll()>0)
    s.ui.Key("END"); equal(s.ui.Surface().cursor,#m.order)
    equal(m.scroll:GetVerticalScroll(),m.scrollMax)
    equal(surface.menuRows.character.label.size,font)
    s.ui.Key("HOME"); assert(m.scroll:GetVerticalScroll()<m.scrollMax)
    s.ui.Query("colecoes"); equal(m.scroll:GetVerticalScroll(),0); equal(m.scrollMax,0)
    s.ui.CloseList(false); s.ui.SetMenuFixtureForTest(nil)
end)

-- 0.58.0: cada janela do NerdWow tem entrada no Menu, que abre a janela (e a aba) certa e fecha o menu; a tecla vem de
-- GetBindingKey quando existe.
test("menu: cada janela do NerdWow abre pela sua linha, com a tecla do atalho",function()
    local s=scene()
    local calls={}
    s.n.BagsWindowUI={Toggle=function(force,tab) calls[#calls+1]="bolsas:"..tostring(tab)..":"..tostring(force); return true end}
    s.n.BankOrganizerWindow={Toggle=function(force) calls[#calls+1]="organizador:"..tostring(force); return true end}
    s.n.NotificationsUI={ToggleHistory=function(open) calls[#calls+1]="historico:"..tostring(open) end,Invalidate=function() end}
    local before=s.r.env.GetBindingKey
    s.r.env.GetBindingKey=function(command)
        if command=="NERDWOW_BANK_ORGANIZER" then return "CTRL-O" end
        if command=="OPENALLBAGS" then return "B" end
        return before(command)
    end
    s.ui.OpenMenu()
    local order=table.concat(s.ui.Surface().menu.order,",")
    assert(order:find("nwbags,nwitems,nwprof,organizer,history,about",1,true),order)
    local function row(id) for _,f in ipairs(s.r.frames) do if f.spec and f.spec.id==id and f.label then return f end end end
    equal(row("organizer").key.text,"Ctrl+O"); equal(row("nwbags").key.text,"B"); equal(row("history").key.text,"")
    for _,id in ipairs({"nwbags","nwitems","nwprof","organizer","history"}) do
        if not s.ui.Surface().menu:IsShown() then s.ui.OpenMenu() end
        local b=assert(row(id),id)
        equal(b.secure,false)
        b.scripts.OnClick(b,"LeftButton")
        equal(s.ui.Surface().menu:IsShown(),false)
    end
    equal(table.concat(calls,"|"),"bolsas:bags:true|bolsas:items:true|bolsas:professions:true|organizador:true|historico:true")
    -- Em combate o menu protegido guarda o último leiaute: a linha da aba Itens não abre nada; a da aba Bolsas abre.
    s.combat=true
    calls={}
    row("nwitems").scripts.OnClick(row("nwitems"),"LeftButton")
    row("nwbags").scripts.OnClick(row("nwbags"),"LeftButton")
    equal(table.concat(calls,"|"),"bolsas:bags:true")
end)

-- 0.25.0: item "Menu do Addon Nerdistórias": abre e fecha o livro pelo mouse e pelo teclado, mostra a tecla real da
-- ação NERDWOW_ADDON_MENU (nada sem tecla) e, em combate, segue a regra do livro (abre) sem esconder o menu protegido.
test("menu do addon abre e fecha o livro pelo mouse e pelo teclado e mostra a tecla real do atalho",function()
    local s=scene()
    local config=s.n.ConfigurationUI
    local function row() for _,f in ipairs(s.r.frames) do if f.spec and f.spec.id=="addon" and f.label then return f end end end
    s.ui.OpenMenu()
    local b=assert(row(),"linha do addon ausente")
    equal(b.secure,false); equal(b.template,nil); equal(b.label.text,"Menu do Addon Nerdistórias")
    equal(b.key.text,""); equal(b.keyPlate.shown or false,false)
    -- Mouse: abre o livro e fecha o menu; o foco fica no livro (0.59.1: o contorno não volta ao botão Menu).
    b.scripts.OnClick(b,"LeftButton")
    equal(config.IsOpen(),true); equal(s.ui.Surface().menu:IsShown(),false); equal(s.ui.Surface().focus,nil)
    -- Teclado: a busca "configuracoes" deixa só o item, Enter alterna o livro (fecha, já que está aberto).
    s.ui.OpenMenu(); s.ui.Query("configuracoes"); equal(table.concat(s.ui.Surface().menu.order,","),"addon")
    s.ui.Key("DOWN"); s.ui.Key("ENTER")
    equal(config.IsOpen(),false); equal(s.ui.Surface().menu:IsShown(),false); equal(s.ui.Surface().focus,nil)
    -- 0.59.1 (falha menu_addon_open da 0.59.0): com dois resultados, a busca já marca o primeiro; o Enter na linha do
    -- addon (marcada pela posição a partir do cursor atual) abre o livro, e o Menu fecha.
    s.ui.OpenMenu(); s.ui.Query("nerdistorias")
    local order=s.ui.Surface().menu.order
    local at; for i,id in ipairs(order) do if id=="addon" then at=i end end
    assert(at and #order>=2,"busca sem a linha do addon: "..table.concat(order,","))
    equal(s.ui.Surface().cursor,1)
    for _=1,(at-s.ui.Surface().cursor)%#order do s.ui.Key("DOWN") end
    s.ui.Key("ENTER")
    equal(config.IsOpen(),true); equal(s.ui.Surface().menu:IsShown(),false); equal(s.ui.Surface().focus,nil)
    config.Close()
    -- 0.59.2 (falha menu_addon_open da 0.59.1): um Esc antes deixa o contorno no botão Menu por 3 s; a entrada do
    -- addon, pelo Enter e pelo clique, apaga esse foco antigo e o livro fica com o teclado.
    s.ui.OpenMenu(); s.ui.Key("ESCAPE"); equal(s.ui.Surface().focus,"menu")
    s.ui.OpenMenu(); s.ui.Query("configuracoes"); s.ui.Key("ENTER")
    equal(config.IsOpen(),true); equal(s.ui.Surface().menu:IsShown(),false); equal(s.ui.Surface().focus,nil)
    config.Close()
    s.ui.OpenMenu(); s.ui.Key("ESCAPE"); equal(s.ui.Surface().focus,"menu")
    s.ui.OpenMenu(); s.ui.Query(""); row().scripts.OnClick(row(),"LeftButton")
    equal(config.IsOpen(),true); equal(s.ui.Surface().focus,nil)
    config.Close()
    -- Tecla real lida de GetBindingKey; sem tecla, nada.
    local before=s.r.env.GetBindingKey
    s.r.env.GetBindingKey=function(command) if command=="NERDWOW_ADDON_MENU" then return "CTRL-SHIFT-N" end return before(command) end
    s.ui.OpenMenu(); s.ui.Query("")
    equal(row().key.text,"Ctrl+Shift+N")
    s.ui.Key("ESCAPE"); s.r.env.GetBindingKey=before
    -- Combate: o livro abre como por /nerdwow config; o menu protegido não é escondido por código inseguro.
    s.ui.OpenMenu(); s.fire("PLAYER_REGEN_DISABLED"); s.combat=true
    row().scripts.OnClick(row(),"LeftButton")
    equal(config.IsOpen(),true); equal(s.ui.Surface().menu:IsShown(),true)
    s.combat=false; s.fire("PLAYER_REGEN_ENABLED"); config.Close(); s.ui.Key("ESCAPE")
end)

test("economia: migra todos os perfis, avisa se lotado e respeita botão removido",function()
    local n=t.core()
    local db={profiles={
        ["Padrão"]={values={cornerRight5="none",cornerLeft2="none"}},
        Novo={values={}},
        Vaga={values={cornerRight2="none"}},
        Lotado={values={cornerRight1="bags",cornerRight2="quests",cornerRight3="collections",
            cornerRight4="achievements",cornerRight5="about"}},
    }}
    local settings,root=n.Settings.Open(db)
    local p=n.Profiles.Open(root,settings)
    assert(p.Bind("Player-1","Exemplo"))
    equal(settings.Read("cornerRight5"),"economy"); equal(settings.Read("cornerLeft2"),"chat")
    equal(root.profiles.Vaga.values.cornerRight2,"economy"); equal(root.profiles.Vaga.values.cornerRight5,"none")
    assert(p.Use("Novo")); equal(settings.Read("cornerRight5"),"economy")
    assert(p.Use("Lotado")); equal(settings.Read("cornerRight5"),"about")
    equal(root.profiles.Lotado.cornerSeen.economy,true)
    equal(root.profiles.Lotado.cornerPending.economy,true)
    local notices=0
    local function notify(title) equal(title,"Personagens e economia"); notices=notices+1; return true end
    p.AnnounceCorners(notify); p.AnnounceCorners(notify); equal(notices,1)
    assert(p.Use("Padrão")); assert(settings.Set("cornerRight5","none"))
    assert(p.Copy("Cópia"))
    p=n.Profiles.Open(root,settings)
    assert(p.Bind("Player-1","Exemplo"))
    for _,name in ipairs({"Padrão","Cópia"}) do
        assert(p.Use(name)); equal(settings.Read("cornerRight5"),"none"); p.AnnounceCorners(notify)
    end
    equal(notices,1)
end)

test("registro: canto e menu abrem Missões e preservam a Blizzard",function()
    local s=scene()
    local opened=0
    s.n.QuestWindow={Toggle=function() opened=opened+1 end}
    local b=s.ui.Surface().buttons.quests
    equal(b:GetAttribute("type1"),nil); equal(b:GetAttribute("type2"),"click")
    equal(b:GetAttribute("clickbutton2"),s.r.env.QuestLogMicroButton)
    b.scripts.OnClick(b,"LeftButton"); b.scripts.OnClick(b,"RightButton"); equal(opened,1)
    s.ui.OpenMenu(); s.ui.Query("missoes")
    local rows=s.ui.Surface().menuRows
    assert(rows.quests:IsShown() and rows.qlog:IsShown())
    rows.qlog.scripts.OnClick(rows.qlog,"LeftButton"); equal(opened,2)
    s.combat=true; b.scripts.OnClick(b,"LeftButton"); equal(opened,2)
end)

test("montarias: canto, menu e acesso seguro da Blizzard",function()
    local s=scene()
    local opened=0
    s.n.CollectionsUI={Toggle=function() opened=opened+1 end}
    local b=s.ui.Surface().buttons.collections
    b.scripts.OnClick(b,"LeftButton")
    b.scripts.OnClick(b,"RightButton")
    equal(opened,1)
    s.ui.OpenMenu(); s.ui.Query("colecoes")
    local rows=s.ui.Surface().menuRows
    assert(rows.collections:IsShown() and rows.mounts:IsShown())
    equal(table.concat(s.ui.Surface().menu.order,","),"mounts,collections")
    rows.mounts.scripts.OnClick(rows.mounts,"LeftButton")
    equal(opened,2)
end)

test("economia: botão do canto e entrada de menu abrem a janela fora de combate",function()
    local s=scene()
    local opened=0
    s.n.EconomyUI={Toggle=function() opened=opened+1; return true end}
    local b=assert(s.ui.Surface().buttons.economy)
    equal(b.template,nil)
    b.scripts.OnClick(b,"LeftButton")
    s.ui.OpenMenu(); s.ui.Query("economia")
    local menu=s.ui.Surface()
    equal(table.concat(menu.menu.order,","),"economy")
    local row=menu.menuRows.economy
    equal(row.spec.icon,"icon_i_ck_cash"); equal(row.secure,false)
    row.scripts.OnClick(row,"LeftButton")
    equal(opened,2); equal(menu.menu:IsShown(),false)
    s.ui.OpenMenu(); s.ui.Query("economia"); s.ui.Key("DOWN"); s.ui.Key("ENTER")
    equal(opened,3)
    s.combat=true
    b.scripts.OnClick(b,"LeftButton"); row.scripts.OnClick(row,"LeftButton")
    equal(opened,3)
    local option=s.n.ConfigurationCatalog.Option("corners","economyOpen")
    equal(option.icon,"icon_i_ck_cash")
    assert(s.n.ConfigurationCatalog.RunAction(option.action,{Inventory=function(operation)
        equal(operation,"economy")
        return true
    end}))
end)

test("menus de contexto em clique direito e nada protegido muda em combate",function()
    local s=scene()
    local surface=s.ui.Surface()
    local bags=surface.buttons.bags
    bags.scripts.OnClick(bags,"LeftButton"); equal(s.clicks[1],"toggle")
    bags.scripts.OnClick(bags,"RightButton")
    equal(s.ui.Surface().list,"context"); equal(surface.context or s.ui.Surface().context~=nil,true)
    local ctx=s.ui.Surface().context; equal(ctx:IsShown(),true)
    -- Profissões abre pelo micro botão, por botão seguro.
    local found
    for _,b in ipairs(ctx.secureRows) do if b:IsShown() and b:GetAttribute("clickbutton")==s.r.env.ProfessionMicroButton then found=b end end
    assert(found,"Profissões sem botão seguro")
    s.ui.Key("ESCAPE"); equal(ctx:IsShown(),false); equal(s.ui.Surface().focus,"bags")
    -- Combate: mudar os botões fica pendente e vale ao sair; o menu de contexto não abre.
    -- No jogo, PLAYER_REGEN_DISABLED chega antes do bloqueio: o NerdWow ainda pode tirar o teclado e os atalhos.
    s.fire("PLAYER_REGEN_DISABLED"); s.combat=true
    assert(s.settings.Set("cornerLeft2","none"))
    equal(s.ui.Surface().pending,true); equal(table.concat(s.ui.Surface().lists.left,","),"menu,chat,about")
    bags.scripts.OnClick(bags,"RightButton"); equal(ctx:IsShown(),false)
    s.combat=false; s.fire("PLAYER_REGEN_ENABLED")
    equal(s.ui.Surface().pending,false); equal(table.concat(s.ui.Surface().lists.left,","),"menu,about")
end)

test("olho do Localizador aparece no canto com o tempo na fila e só abre o Localizador por botão seguro",function()
    local s=scene()
    local before=s.ui.Surface().left.width
    s.ui.SetLfgForTest("queue")
    local surface=s.ui.Surface(); equal(surface.lfg,"queue"); equal(surface.eye:IsShown(),true)
    assert(surface.left.width>before,"canto não cresceu com o olho")
    surface.eye.scripts.OnClick(surface.eye,"LeftButton")
    local ctx=s.ui.Surface().context
    local texts={}
    for _,b in ipairs(ctx.plainRows) do if b:IsShown() then texts[#texts+1]=b.label.text end end
    -- 0.24.3: rótulos das GlobalStrings (reserva pt-BR fora do cliente); sem estimativa, sem a linha da média.
    assert(table.concat(texts,"|"):find("Tempo na fila: 2 min 5 s",1,true),table.concat(texts,"|"))
    assert(not table.concat(texts,"|"):find("Tempo médio",1,true),table.concat(texts,"|"))
    s.ui.Key("ESCAPE")
    -- Duas filas: cada uma com o nome e os seus tempos, vindos das GlobalStrings e de SecondsToTime do cliente.
    s.r.env.TIME_IN_QUEUE="Na fila: %s"; s.r.env.LFG_STATISTIC_AVERAGE_WAIT="Média: %s"; s.r.env.LESS_THAN_ONE_MINUTE="<1m"
    s.r.env.SecondsToTime=function(seconds,_,_,count) return (count==1 and "~" or "")..math.floor(seconds).."s" end
    s.now=1000
    s.ui.SetLfgQueuesForTest({{title="Masmorra Heroica",since=880,wait=300},{title="Vale Alterac",since=990}})
    surface.eye.scripts.OnClick(surface.eye,"LeftButton")
    local function shown() local out={} for _,b in ipairs(s.ui.Surface().context.plainRows) do if b:IsShown() then out[#out+1]=b.label.text end end return table.concat(out,"|") end
    equal(shown():match("^Masmorra Heroica|Média: ~300s|Na fila: 120s|Vale Alterac|Na fila: <1m") and true,true,shown())
    -- Ao vivo: com o menu aberto, o tempo na fila avança sem reabrir.
    s.now=1065; s.events.scripts.OnUpdate(s.events)
    assert(shown():find("Na fila: 185s",1,true) and shown():find("Vale Alterac|Na fila: 75s",1,true),shown())
    s.ui.Key("ESCAPE")
    s.r.env.TIME_IN_QUEUE=nil; s.r.env.LFG_STATISTIC_AVERAGE_WAIT=nil; s.r.env.LESS_THAN_ONE_MINUTE=nil; s.r.env.SecondsToTime=nil
    s.ui.SetLfgForTest("queue")
    local open
    for _,b in ipairs(ctx.secureRows) do if b:IsShown() then open=b end end
    equal(open:GetAttribute("clickbutton"),s.r.env.LFDMicroButton)
    s.ui.Key("ESCAPE")
    -- 0.23.1: "Sair da fila" chama LeaveLFG(categoria) num clique em linha não segura; fora de combate.
    local left
    s.r.env.LeaveLFG=function(category) left=category end
    s.ui.SetLfgActionsForTest({categories={{category=1,mode="queued",submode="empowered"}}})
    surface.eye.scripts.OnClick(surface.eye,"LeftButton")
    local leave
    for _,b in ipairs(s.ui.Surface().context.plainRows) do if b:IsShown() and b.label.text=="Sair da fila" then leave=b end end
    assert(leave,"linha Sair da fila ausente"); leave.scripts.OnClick(leave,"LeftButton"); equal(left,1)
    equal(s.ui.Surface().context:IsShown(),false)
    s.ui.SetLfgActionsForTest(nil); s.ui.SetLfgForTest("off"); equal(s.ui.Surface().eye:IsShown(),false)
end)

test("janela Sobre lê a versão do TOC e deixa o endereço selecionado para Ctrl+C",function()
    local s=scene()
    local about=s.ui.Surface().buttons.about
    about.scripts.OnClick(about,"LeftButton")
    local surface=s.ui.Surface()
    local faults={}; for _,entry in ipairs(s.records) do faults[#faults+1]=tostring(entry.code)..": "..tostring(entry.message) end
    assert(surface.about:IsShown(),table.concat(faults," | "))
    assert(s.region("NerdWow") and s.region("v9.8.7"),"versão do TOC ausente")
    -- 0.23.1: sem barra de título (como o mockup); assuntos do Gregson em etiquetas; copiar seleciona o endereço.
    equal(s.region("Sobre o NerdWow"),nil)
    for _,skill in ipairs(s.ui.ABOUT.skills) do assert(s.region(skill),"etiqueta ausente: "..skill) end
    equal(s.region("Desenvolvimento personalizado · Integrações e APIs · Automação de processos · Addons e interfaces"),nil)
    equal(surface.url.text,"gregson.com.br"); equal(surface.url.highlighted,true)
    assert(s.region("Projeto de fã, sem vínculo com a Blizzard Entertainment. World of Warcraft é marca registrada da Blizzard Entertainment, Inc."))
    about.scripts.OnClick(about,"LeftButton"); equal(surface.about:IsShown(),false)
end)

-- 0.57.0 (Roadmap 3.3): latência do jogo, CPU e memória do NerdWow no cartão do addon, lidas só com a janela aberta.
test("Sobre mostra latência e custo do NerdWow, atualiza só aberta e mostra travessão sem dado",function()
    local s=scene()
    local env=s.r.env
    local calls={net=0,update=0,cpu=0}
    env.GetNetStats=function() calls.net=calls.net+1; return 0,0,31.6,48.2 end
    env.Enum=env.Enum or {}
    env.Enum.AddOnProfilerMetric={RecentAverageTime=7}
    env.C_AddOnProfiler={IsEnabled=function() return true end,GetAddOnMetric=function(name,metric)
        equal(name,"NerdWow"); equal(metric,7); calls.cpu=calls.cpu+1; return .0834 end}
    env.UpdateAddOnMemoryUsage=function() calls.update=calls.update+1 end
    env.GetAddOnMemoryUsage=function(name) equal(name,"NerdWow"); return 3379.2 end
    local ui=s.ui
    -- Fechada: nenhuma leitura.
    equal(calls.net+calls.update+calls.cpu,0)
    local about=ui.Surface().buttons.about
    about.scripts.OnClick(about,"LeftButton")
    local state=ui.AboutStatsState()
    equal(state.reads,1); equal(state.ticking,true)
    equal(state.texts.latency,"casa 32 ms · mundo 48 ms"); equal(state.texts.cpu,"0,08 ms por quadro"); equal(state.texts.memory,"3,3 MB")
    assert(s.region("LATÊNCIA") and s.region("CPU DO NERDWOW") and s.region("MEMÓRIA"),"rótulos do desempenho ausentes")
    equal(#s.tickers,1); equal(s.tickers[1].seconds,ui.ABOUT_STATS.interval)
    s.tick(); equal(ui.AboutStatsState().reads,2); equal(calls.update,2)
    -- Fechar (o mesmo vale para Esc: OnHide) cancela o repetidor; nada é lido com a janela fechada.
    about.scripts.OnClick(about,"LeftButton")
    equal(ui.AboutStatsState().ticking,false)
    s.tick(); equal(ui.AboutStatsState().reads,2); equal(calls.net,2)
    -- Sem dado: travessão; a API que falha vai ao diagnóstico e o repetidor para.
    env.GetNetStats=nil; env.C_AddOnProfiler={IsEnabled=function() return false end,GetAddOnMetric=function() error("não devia ler") end}
    env.GetAddOnMemoryUsage=function() return nil end
    about.scripts.OnClick(about,"LeftButton")
    state=ui.AboutStatsState()
    equal(state.texts.latency,"—"); equal(state.texts.cpu,"—"); equal(state.texts.memory,"—")
    local records=#s.records
    env.UpdateAddOnMemoryUsage=function() error("falha simulada") end
    s.tick()
    equal(#s.records,records+1); equal(s.records[#s.records].code,"about_stats_failed")
    equal(ui.AboutStatsState().ticking,false)
    about.scripts.OnClick(about,"LeftButton")
    -- Formato: KB abaixo de 1 MB e fonte trocável.
    equal(ui.AboutStatsText({memory=812.4}).memory,"812 KB")
    equal(ui.AboutStatsText({home=1}).latency,"—")
end)

-- 0.26.2: a Sobre comparava o fault (uma tabela) como texto; a fonte pendente nunca era reconhecida e ia ao diagnóstico
-- como corners_failed. Agora tenta de novo e, se a fonte ainda não carregou, espera o aviso de carga, sem erro.
test("janela Sobre espera a fonte pendente sem registrar erro e abre quando ela carrega",function()
    local s=scene()
    local F=s.n.FontAPI
    local apply,watch=F.Apply,F.Watch
    local watched
    F.Watch=function(callback,key) if key=="about" then watched=callback end; return watch(callback,key) end
    F.Apply=function() return nil,false end
    local about=s.ui.Surface().buttons.about
    local records=#s.records
    about.scripts.OnClick(about,"LeftButton")
    local surface=s.ui.Surface()
    equal(#s.records,records,s.records[#s.records] and tostring(s.records[#s.records].code))
    equal(surface.about:IsShown(),false)
    assert(watched,"Sobre não espera o aviso de carga da fonte")
    F.Apply=apply
    watched()
    assert(s.ui.Surface().about:IsShown(),"Sobre não abriu depois da fonte")
    equal(#s.records,records)
    F.Watch=watch
end)

test("desvio de áreas escolhe o primeiro lugar livre e, sem nenhum, o que cobre menos",function()
    local C=t.core().Corners
    local screen={width=1000,height=600}
    equal(C.Overlap({left=0,top=0,width=10,height=10},{left=5,top=5,width=10,height=10}),25)
    equal(C.Overlap({left=0,top=0,width=10,height=10},{left=10,top=0,width=10,height=10}),0)
    local chat={left=0,top=300,width=400,height=280}
    -- Canto padrão sobre o chat: vai para o lado, na mesma linha.
    local base={left=20,top=540,width=100,height=50}
    local candidates=C.CornerCandidates(base,"left",chat,10)
    local rect,index,cost=C.Pick(candidates,{chat},screen,10)
    equal(index,2); equal(rect.left,410); equal(rect.top,540); equal(cost,0)
    -- Com o lado ocupado (barras), sobe para cima do chat.
    rect,index=C.Pick(candidates,{chat,{left=400,top=500,width=600,height=100}},screen,10)
    equal(index,3); equal(rect.top,240)
    -- Menu de 300×400 aberto do canto sobre o chat: acima e ao lado cobrem o chat; vai para o lado do chat.
    local opener={left=20,top=540,width=100,height=50}
    rect,index=C.Pick(C.PopupCandidates(300,400,opener,"left",chat,8),{chat,opener},screen,10)
    equal(rect.side,"chat"); equal(rect.left,408); equal(cost,0)
    -- Nenhum lugar livre: fica o que cobre menos, dentro da tela.
    rect=C.Pick({{left=0,top=0,width=500,height=500},{left=600,top=100,width=500,height=500}},{{left=0,top=0,width=1000,height=600}},screen,10)
    equal(rect.left+rect.width<=990,true)
    equal(C.Union({{left=0,top=10,width=10,height=10},{left=5,top=0,width=20,height=5}}).width,25)
    equal(C.Union({}),nil)
end)

test("bloco central: menu e Sobre sobem ao lado do chat quando a base está ocupada",function()
    local s=scene(1280,720,{chat=false})
    local chat={left=0,top=570,width=375,height=150}
    local block={left=406,top=486,width=540,height=234}
    s.ui.ChatRects=function() return {chat} end
    s.r.env.NerdWowActionBars={IsVisible=function() return true end,
        GetLeft=function() return block.left end,GetRight=function() return block.left+block.width end,
        GetTop=function() return 720-block.top end,GetBottom=function() return 0 end,
        GetEffectiveScale=function() return s.r.parent:GetEffectiveScale() end}
    local C=t.core().Corners
    local opener={left=14,top=653,width=86,height=46}
    for _,w in ipairs({360,520}) do
        local r=s.ui.PopupRect(w,430,opener,"left",opener)
        equal(C.Overlap(r,chat),0); equal(C.Overlap(r,block),0)
    end
end)

test("cantos, menu do jogo, menu de contexto e Sobre não cobrem o chat da Blizzard",function()
    for _,size in ipairs({{1920,1080},{1280,720},{3440,1440}}) do
        local s=scene(size[1],size[2])
        local W,H=size[1],size[2]
        local function hits(frame,label)
            local r=s.box(frame)
            for name in pairs(CHAT) do
                local c=chatRect(name,W,H)
                local o=t.core().Corners.Overlap(r,c)
                assert(o<=1,label.." cobre "..name.." em "..W.."x"..H.." ("..string.format("%.0f",o)..")")
            end
        end
        local surface=s.ui.Surface()
        hits(surface.left,"canto esquerdo"); hits(surface.right,"canto direito")
        s.ui.OpenMenu(); hits(s.ui.Surface().menu,"menu do jogo"); s.ui.Key("ESCAPE")
        local bags=surface.buttons.bags; bags.scripts.OnClick(bags,"RightButton"); hits(s.ui.Surface().context,"menu de contexto"); s.ui.Key("ESCAPE")
        local about=surface.buttons.about; about.scripts.OnClick(about,"LeftButton")
        hits(s.ui.Surface().aboutWindow.Parts().frame,"Sobre")
    end
    -- Sem o chat: o lugar do mockup (1,4u da borda esquerda).
    local s=scene(1920,1080,{chat=false})
    local u=math.min(1920,1080*3440/1440)/100
    local box=s.box(s.ui.Surface().left)
    assert(math.abs(box.left-1.4*u)<.01,"canto fora do lugar do mockup: "..box.left)
end)

test("livro de Configurações fica centrado acima do HUD e nunca mais alto que a Tela 2",function()
    local W=t.core().WindowLayout
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{1280,720},{1024,768}}) do
        local L=assert(W.Window(size[1],size[2]))
        local units=W.Units(size[1],size[2])
        -- Altura da .screen do mockup na mesma largura (3440/1440) − 15,4uo.
        local stage=math.min(size[2],units.uo*100*1440/3440)
        assert(L.height<=math.max(stage-15.4*units.uo,26.8*units.uo)+1e-6,"mais alta que a Tela 2 em "..size[1])
        assert(L.top>=1.6*units.uo-1e-6 and L.top+L.height<=L.hudTop-1.6*units.uo+1e-6,"encosta no HUD em "..size[1])
        -- Com o HUD medido no jogo: centrada no espaço entre 1,6uo do alto e 1,6uo acima dele.
        local hud=size[2]*.8
        local M=assert(W.Window(size[1],size[2],hud))
        assert(M.top+M.height<=hud-1.6*units.uo+1e-6)
        local free=hud-3.2*units.uo
        if M.height<free then assert(math.abs((M.top-1.6*units.uo)-(hud-1.6*units.uo-M.top-M.height))<1e-6,"não centrada") end
    end
end)
