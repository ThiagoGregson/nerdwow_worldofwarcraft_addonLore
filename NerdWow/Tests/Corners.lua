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
    equal(table.concat(ready,","),"menu,about,bags,quests,collections,achievements")
    equal(table.concat(waiting,","),"chat,bars,economy")
    equal(table.concat(C.Waiting(),","),"chat,bars,economy")
    -- Padrões: a ordem do mockup, só com os prontos; as escolhas são Vazio e os seis prontos.
    equal(table.concat(C.DEFAULTS.left,","),"menu,about"); equal(table.concat(C.DEFAULTS.right,","),"bags,quests,collections,achievements")
    local choices=C.Choices(); equal(#choices,7); equal(choices[1].value,"none"); equal(choices[1].text,"Vazio")
    for _,choice in ipairs(choices) do assert(choice.value=="none" or C.Ready(choice.value)) end
    equal(C.Field("left",1),"cornerLeft1"); equal(C.Field("right",5),"cornerRight5")
    equal(C.Default("left",3),"none"); equal(C.Default("right",4),"achievements")
end)

test("posições resolvem ordem, pulam vazio desconhecido e aguardando e não repetem botão",function()
    local C=t.core().Corners
    local saved={cornerLeft1="about",cornerLeft2="chat",cornerLeft3="menu",cornerLeft4="xyz",cornerLeft5="none",
        cornerRight1="menu",cornerRight2="achievements",cornerRight3="bags",cornerRight4="none",cornerRight5="quests"}
    local lists=C.Resolve(function(field) return saved[field] end)
    equal(table.concat(lists.left,","),"about,menu")
    equal(table.concat(lists.right,","),"achievements,bags,quests")
    assert(C.Same(lists,{left={"about","menu"},right={"achievements","bags","quests"}}))
    assert(not C.Same(lists,{left={"menu","about"},right={"achievements","bags","quests"}}))
    -- Geometria do canto: 2·.62u de moldura, 2,02u por botão e .16u entre eles.
    local w,h=C.Size(4); assert(math.abs(w-(1.24+4*2.02+3*.16))<1e-9); assert(math.abs(h-(1.24+2.02))<1e-9)
end)

test("menu do jogo agrupa como o mockup, busca sem acento e esconde o indisponível",function()
    local C=t.core().Corners
    local list=C.MenuList("",nil)
    local groups,items={},0
    for _,entry in ipairs(list) do if entry.kind=="group" then groups[#groups+1]=entry.title else items=items+1 end end
    equal(table.concat(groups,","),"Personagem,Social,Descobrir,Sistema"); equal(items,12)
    equal(C.HINT,"↑ ↓ escolher · Enter abrir · Esc fechar")
    -- Sem acento e sem caixa: "GUIA" acha "Guia de Aventura"; "missoes" acha "Registro de Missões".
    local found=C.MenuList("missoes",nil); equal(found[1].title,"Personagem"); equal(found[2].spec.id,"quests")
    found=C.MenuList("  GUIA ",nil); equal(found[2].spec.id,"journal")
    equal(C.Fold("Configurações ÁÉÍÓÚ ç"),"configuracoes aeiou c")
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
    equal(C.LfgState({[LFD]="lfgparty"},RF,false,"none"),"off")
    equal(C.LfgState({[LFD]="lfgparty",[RF]="queued"},RF,false,"none"),"queue")
    equal(C.Clock(125),"2:05"); equal(C.Clock(-1),"0:00"); equal(C.Clock(0/0),"0:00"); equal(C.Clock(3600),"60:00")
end)

-- Cliente simulado com a API de botões seguros: atributos, referências, trechos seguros e atalhos temporários.
local function scene(width,height)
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
    s.n.BagWindow={ClickBinding=function(command) s.clicks[#s.clicks+1]=command; return true end}
    t.loadModule("Integration/Corners.lua",s.n,env)
    local ui=s.n.CornersUI
    ui.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    for _,frame in ipairs(r.frames) do if frame.scripts.OnEvent and not frame.name then events=frame end end
    s.events=events
    function s.fire(event) events.scripts.OnEvent(events,event) end
    s.ui=ui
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
    equal(table.concat(surface.lists.left,","),"menu,about"); equal(table.concat(surface.lists.right,","),"bags,quests,collections,achievements")
    -- Missões, Coleções e Conquistas: SecureActionButtonTemplate, type1 click e clickbutton = micro botão.
    for id,target in pairs({quests="QuestLogMicroButton",collections="CollectionsMicroButton",achievements="AchievementMicroButton"}) do
        local b=surface.buttons[id]; equal(b.template,"SecureActionButtonTemplate")
        equal(b:GetAttribute("type1"),"click"); equal(b:GetAttribute("clickbutton"),s.r.env[target])
        equal(b:GetAttribute("type"),nil) -- o botão direito não aciona a janela: abre o menu de contexto
    end
    -- Menu: trecho seguro abre e fecha o menu do jogo também em combate.
    local menu=surface.buttons.menu; equal(menu.template,"SecureHandlerClickTemplate")
    assert(menu:GetAttribute("_onclick"):find("GetFrameRef(\"menu\")",1,true)); equal(menu:GetAttribute("frameref-menu"),surface.menu)
    -- Ordem: o canto direito cresce da direita para a esquerda (row-reverse), o esquerdo da esquerda para a direita.
    local function x(b) return b.points[1][4] end
    assert(x(surface.buttons.menu)<x(surface.buttons.about)); assert(x(surface.buttons.bags)>x(surface.buttons.quests))
end)

test("menu do jogo busca sem acento navega pelo teclado e devolve o foco ao botão",function()
    local s=scene()
    s.ui.OpenMenu()
    local surface=s.ui.Surface(); equal(surface.menu:IsShown(),true); equal(surface.list,"menu")
    -- Moradia (desabilitada) e Loja (escondida) não aparecem.
    local order=table.concat(surface.menu.order,",")
    assert(not order:find("housing",1,true) and not order:find("shop",1,true),order)
    equal(order,"character,professions,spells,achievements,quests,guild,lfg,collections,journal,menu")
    -- Busca "colecoes": só Coleções, já marcada; Enter vira atalho temporário para o botão seguro da linha.
    s.ui.Query("colecoes"); equal(table.concat(surface.menu.order,","),"collections")
    equal(s.bindings.ENTER,"NerdWowCornerRow9")
    -- Setas: desce e sobe pela lista; Esc fecha e o foco volta ao botão Menu.
    s.ui.Query(""); s.ui.Key("DOWN"); equal(s.ui.Surface().cursor,1); equal(s.bindings.ENTER,"NerdWowCornerRow1")
    s.ui.Key("DOWN"); equal(s.ui.Surface().cursor,2); s.ui.Key("END"); equal(s.ui.Surface().cursor,10)
    -- Menu do Jogo: só a tecla, sem atalho que não faça nada.
    equal(s.bindings.ENTER,nil)
    s.ui.Key("ESCAPE"); equal(surface.menu:IsShown(),false); equal(s.ui.Surface().focus,"menu")
    -- Cada linha segura fecha o menu depois do clique por um trecho seguro.
    local closes=0; for _,w in ipairs(s.wrapped) do if w.header==surface.menu then closes=closes+1; equal(w.post," owner:Hide() ") end end
    equal(closes,11)
end)

test("menus de contexto em clique direito e nada protegido muda em combate",function()
    local s=scene()
    local surface=s.ui.Surface()
    local bags=surface.buttons.bags
    bags.scripts.OnClick(bags,"LeftButton"); equal(s.clicks[1],"OPENALLBAGS")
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
    equal(s.ui.Surface().pending,true); equal(table.concat(s.ui.Surface().lists.left,","),"menu,about")
    bags.scripts.OnClick(bags,"RightButton"); equal(ctx:IsShown(),false)
    s.combat=false; s.fire("PLAYER_REGEN_ENABLED")
    equal(s.ui.Surface().pending,false); equal(table.concat(s.ui.Surface().lists.left,","),"menu")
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
    assert(table.concat(texts,"|"):find("Na fila há 2:05",1,true),table.concat(texts,"|"))
    local open
    for _,b in ipairs(ctx.secureRows) do if b:IsShown() then open=b end end
    equal(open:GetAttribute("clickbutton"),s.r.env.LFDMicroButton)
    s.ui.Key("ESCAPE"); s.ui.SetLfgForTest("off"); equal(s.ui.Surface().eye:IsShown(),false)
end)

test("janela Sobre lê a versão do TOC e deixa o endereço selecionado para Ctrl+C",function()
    local s=scene()
    local about=s.ui.Surface().buttons.about
    about.scripts.OnClick(about,"LeftButton")
    local surface=s.ui.Surface()
    local faults={}; for _,entry in ipairs(s.records) do faults[#faults+1]=tostring(entry.code)..": "..tostring(entry.message) end
    assert(surface.about:IsShown(),table.concat(faults," | "))
    assert(s.region("|cfff3eefaNerdWow|r  |cffb69bffv9.8.7|r") or s.region("NerdWow  v9.8.7"),"versão do TOC ausente")
    equal(surface.url.text,"gregson.com.br"); equal(surface.url.highlighted,true)
    assert(s.region("Projeto de fã, sem vínculo com a Blizzard Entertainment. World of Warcraft é marca registrada da Blizzard Entertainment, Inc."))
    about.scripts.OnClick(about,"LeftButton"); equal(surface.about:IsShown(),false)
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
