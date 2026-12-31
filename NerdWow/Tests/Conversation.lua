local t=...
local test,equal,core,client=t.test,t.equal,t.core,t.client
local function model(moment)
    return { moment=moment or "GOSSIP", text="Você sente o cheiro, não sente? Cinza velha.",
        npc={name="Arquivista Velann",title="Guardiã dos registros",faction="Horde",creatureID=777},
        location={mapID=2395,zone="Floresta do Canto Eterno",subZone="Corredor dos Arquivistas"},
        activeQuests={{index=1,questID=201,title="Um registro incompleto",isComplete=false},
            {index=2,questID=202,title="Os nomes recuperados",isComplete=true}},
        availableQuests={{index=1,questID=203,title="Os nomes nas margens"}},
        options={{index=1,optionID=7001,orderIndex=0,text="Conte-me sua história.",icon=134400,status=0}} }
end
local function controller(n)
    n=n or core()
    local state={enabled=true,canPresent=true,source=model(),queued={},selected={},reports=0,visible=false,native=false,reads=0}
    local view={}
    function view.Hide() state.visible=false; state.typing=false; state.keyboard=false end
    function view.Show(value)
        if state.failRender then error("render failure") end
        state.view=value; state.visible=true; state.typing=true; state.keyboard=true
    end
    function view.Complete() state.typing=false end
    function view.IsTyping() if state.failTyping then error("typing failure") end; return state.typing end
    local platform={}
    function platform.CanPresent() return state.canPresent end
    state.deadlines={}
    function platform.Defer(callback,delay)
        local queue=delay==2 and state.deadlines or state.queued
        queue[#queue+1]=callback; return not state.noDefer
    end
    function platform.RestoreNative() state.native=false; if state.failRestore then error("restore failure") end end
    function platform.TakeNative(moment)
        state.native=true; state.nativeMoment=moment
        if state.failTake then error("partial native failure") end
    end
    function platform.Close(moment) state.closed=moment end
    function platform.Select(entry,moment)
        if state.failAction then error("action failure") end
        state.nativeAtSelect=state.native
        state.selected[#state.selected+1]={entry=entry,moment=moment}
    end
    local opts={GetModel=function() state.reads=state.reads+1; return state.source end,
        IsEnabled=function() return state.enabled end, Platform=platform,
        View={New=function(callbacks) state.callbacks=callbacks; return view end},
        Report=function() state.reports=state.reports+1 end}
    state.options=opts; state.ctrl=n.ConversationController.New(opts)
    function state.flush() local q=state.queued; state.queued={}; for _, callback in ipairs(q) do callback() end end
    return state
end
local function nativeFrame(children)
    local f={alpha=.75,alphaHistory={.75},mouse=true,keyboard=false,children=children or {},scripts={}}
    local function writable()
        f.setterCalls=(f.setterCalls or 0)+1
        assert(not f.protected and not f.forbidden and not f.stateLocked,"setter nativo restrito")
    end
    function f:IsProtected() return self.protected or false end
    function f:IsForbidden() return self.forbidden or false end
    function f:CanChangeProtectedState() return not self.protected and not self.forbidden and not self.stateLocked end
    function f:GetAlpha() return self.alpha end
    function f:SetAlpha(value) writable(); self.alpha=value; self.alphaHistory[#self.alphaHistory+1]=value end
    function f:IsMouseEnabled() return self.mouse end
    function f:EnableMouse(value) writable(); if self.failDisable and not value then error("mouse failure") end; self.mouse=value end
    function f:IsKeyboardEnabled() return self.keyboard end
    function f:EnableKeyboard(value) writable(); self.keyboard=value end
    function f:GetChildren() return unpack(self.children) end
    function f:HookScript(name,callback) writable(); self.scripts[name]=callback end
    return f
end
local function platform(n)
    local state={combat=false,focus=false,ctrl=false,alt=false,shift=false,secret={}}
    local child=nativeFrame(); child.keyboard=true
    local sibling=nativeFrame(); sibling.mouse=false
    local root=nativeFrame({child,sibling})
    state.deadlines={}
    local env={type=type,ipairs=ipairs,pairs=pairs,pcall=pcall,error=error,
        UIParent={},GossipFrame=root,QuestFrame=nativeFrame(),C_Timer={After=function(delay,callback)
            if delay>0 then state.deadlines[#state.deadlines+1]=callback else callback() end
        end},
        issecretvalue=function(value) return value==state.secret end,
        InCombatLockdown=function() return state.combat end,
        GetCurrentKeyBoardFocus=function() return state.focus end,
        IsControlKeyDown=function() return state.ctrl end,IsAltKeyDown=function() return state.alt end,
        IsShiftKeyDown=function() return state.shift end,C_GossipInfo={}}
    for _, name in ipairs({"SelectOption","SelectOptionByIndex","SelectAvailableQuest","SelectActiveQuest","CloseGossip"}) do
        local key=name; env.C_GossipInfo[key]=function(value) state.action=key; state.value=value end
    end
    env.SelectAvailableQuest=function(value) state.action="greetingAvailable"; state.value=value end
    env.SelectActiveQuest=function(value) state.action="greetingActive"; state.value=value end
    env.CloseQuest=function() state.action="closeQuest" end
    t.loadModule("Integration/Conversation.lua",n,env)
    state.api=n.ConversationPlatform; state.root=root; state.child=child; state.sibling=sibling; state.env=env
    return state
end

test("conversa devolve roda e OnUpdate nativos depois da apresentação",function()
    local p=platform(core())
    local root=p.root
    local update=function() end
    root.wheel=true; root.scripts.OnUpdate=update
    function root:IsMouseWheelEnabled() return self.wheel end
    function root:EnableMouseWheel(enabled) self.wheel=enabled end
    function root:GetScript(key) return self.scripts[key] end
    function root:SetScript(key,callback) self.scripts[key]=callback end
    p.api.TakeNative("GOSSIP",function() end)
    equal(root.wheel,false); equal(root.scripts.OnUpdate,nil)
    p.api.RestoreNative()
    equal(root.wheel,true); equal(root.scripts.OnUpdate,update)
end)

test("temas priorizam UiMapID depois facção do NPC e Neutro sem ler APIs",function()
    local themes=core().DialogueThemes
    for _, mapID in ipairs({94,95,110,122,2393,2395,2424,2432,2443,2537,2565,2566,2594,2605}) do
        equal(themes.Resolve({mapID=mapID},{faction="Alliance"}).key,"quelthalas")
    end
    equal(themes.Resolve({mapID=84},{faction="Alliance"}).key,"alliance")
    equal(themes.Resolve(nil,{faction="Horde"}).key,"horde")
    equal(themes.Resolve(nil,nil).key,"neutral")
    equal(themes.Resolve({zone="Lua-prata"},{faction="Neutral"}).key,"neutral")
    equal(themes.Resolve({mapID=1267},{faction="Alliance"}).key,"alliance")
    local theme=themes.Resolve({mapID=2395}); equal(theme.accent,"e0a33f"); equal(theme.glow,"ffd38a")
    theme.accent="000000"; equal(themes.Resolve({mapID=2395}).accent,"e0a33f")
end)

test("apresentação distingue tipos e identifica ações sem alterar o modelo",function()
    local n=core(); local source=model(); local before=t.serialize(source)
    local view=assert(n.Conversation.Build(source))
    equal(view.entries[1].kind,"active"); equal(view.entries[2].kind,"complete")
    equal(view.entries[3].kind,"available"); equal(view.entries[4].kind,"conversation")
    equal(view.entries[1].value,201); equal(view.entries[4].value,7001); equal(view.entries[4].action,"OPTION_ID")
    equal(view.entries[4].number,4); equal(view.theme.key,"quelthalas")
    equal(t.serialize(source),before)
    view=assert(n.Conversation.Build(model("GREETING")))
    equal(view.entries[3].value,1); equal(view.entries[1].value,1); equal(view.entries[4].enabled,false)
end)

test("opções ordenam identificadores reais e desabilitam entradas ambíguas",function()
    local n=core(); local source=model()
    source.options={{index=1,orderIndex=7,text="Sétima"},{index=2,orderIndex=0,text="Primeira"},
        {index=3,optionID=9,text="Sem ordem"},{index=4,optionID=10,text="Bloqueada",status=2}}
    local view=n.Conversation.Build(source)
    equal(view.entries[4].text,"Primeira"); equal(view.entries[4].value,0); equal(view.entries[4].action,"OPTION_INDEX")
    equal(view.entries[5].value,7); equal(view.entries[7].enabled,false)
    source.options={{index=1,optionID=7,orderIndex=0,text="A"},{index=2,optionID=7,orderIndex=0,text="B"}}
    view=n.Conversation.Build(source); equal(view.entries[4].enabled,false); equal(view.entries[5].enabled,false)
    source.options={{index=1,optionID=7},{index=2,text="Sem ID"}}
    view=n.Conversation.Build(source); equal(view.entries[4].enabled,false); equal(view.entries[5].enabled,false)
end)

test("teclas reservadas mapeiam números espaço em fala e Escape",function()
    local map=core().Conversation.Key
    for index=1,9 do local action,value=map(tostring(index),false); equal(action,"choose"); equal(value,index) end
    equal(map("SPACE",true),"complete"); equal(map("SPACE",false),nil); equal(map("ESCAPE",false),"close")
    for _, key in ipairs({"0","A","ENTER","NUMPAD1","F1","SHIFT"}) do equal(map(key,true),nil) end
end)

test("fala avança UTF-8 com pausas sem bytes parciais e completa sem regressão",function()
    local speech=assert(core().Conversation.NewSpeech("Olá 世界"))
    equal(speech.GetText(),""); equal(speech.IsComplete(),false)
    equal(speech.Advance(.02),"O"); equal(speech.Advance(.02),"Ol"); equal(speech.Advance(.02),"Olá")
    local before=speech.GetText(); local _,changed=speech.Advance(0); equal(changed,false); equal(speech.GetText(),before)
    equal(speech.Complete(),"Olá 世界"); equal(speech.IsComplete(),true)
    equal(speech.Advance(.001),"Olá 世界")
    equal(core().Conversation.NewSpeech(5),nil)
    equal(core().Conversation.NewSpeech("").IsComplete(),true)
end)

test("fala preserva marcações WoW e evita revelar textura ou hyperlink pela metade",function()
    local text="|cffff0000Olá|r |T123:16|t |Hitem:123|h[Item]|h"
    local speech=core().Conversation.NewSpeech(text)
    for _=1,100 do
        local visible=speech.Advance(.02)
        if visible:find("|T",1,true) then assert(visible:find("|t",1,true)) end
        if visible:find("|H",1,true) then assert(visible:find("[Item]|h",1,true)) end
    end
    equal(speech.GetText(),text)
    local _,changed=speech.Advance(math.huge); equal(changed,false)
    _,changed=speech.Advance(-1); equal(changed,false)
end)

test("fala longa atualiza só quando há caracteres novos sem truncamento",function()
    local text=string.rep("Lore ",10000)
    local speech=core().Conversation.NewSpeech(text)
    local changes=0
    for _=1,1000 do local _,changed=speech.Advance(.001); if changed then changes=changes+1 end end
    assert(changes<=60); assert(#speech.GetText()<=60)
    equal(speech.Complete(),text)
end)

test("layout mantém proporções e texto legível em resoluções e escalas diferentes",function()
    local c=core().Conversation
    for _, dimensions in ipairs({{1280,720},{1920,1080},{2560,1440},{3440,1440},{1366/.8,768/.8}}) do
        local layout=assert(c.Layout(dimensions[1],dimensions[2]))
        assert(layout.speechSize>=13); assert(layout.contentWidth<dimensions[1])
        equal(layout.top,dimensions[2]*.09); assert(layout.maximumBottom<=dimensions[2]*.5)
    end
    equal(c.Layout(0,720),nil); equal(c.Layout(math.huge,720),nil)
end)

test("configuração de diálogo recupera apenas campo inválido e preserva escolha persistida",function()
    local n=core()
    for _, invalid in ipairs({"true",1,{}}) do
        local root={schemaVersion=1,minimapHidden=true,minimapAngle=40,dialogEnabled=invalid,extra="guardar"}
        local settings,returned,repaired=n.Settings.Open(root)
        equal(returned,root); equal(#repaired,1); equal(repaired[1],"dialogEnabled")
        equal(settings.Get().dialogEnabled,true); equal(root.extra,"guardar"); equal(root.minimapAngle,40)
    end
    local root={schemaVersion=1,minimapHidden=false,minimapAngle=20}
    local settings,_,repaired=n.Settings.Open(root); equal(#repaired,0)
    equal(settings.ToggleDialog(),false)
    local resumed=n.Settings.Open(t.roundtrip(root)); equal(resumed.Get().dialogEnabled,false)
    local copy=resumed.Get(); copy.dialogEnabled=true; equal(resumed.Get().dialogEnabled,false)
end)

test("controlador só lê modelo pronto e libera a apresentação sem fechar APIs ao desligar",function()
    local s=controller()
    s.ctrl.Handle("GOSSIP_SHOW"); equal(s.visible,false); equal(s.reads,0)
    s.flush(); equal(s.visible,true); equal(s.native,true); equal(s.reads,1)
    equal(s.view.text,s.source.text)
    s.enabled=false; s.ctrl.Toggle(); equal(s.visible,false); equal(s.native,false); equal(s.closed,nil)
    s.enabled=true; s.ctrl.Toggle(); s.flush(); equal(s.visible,true)
end)

test("modelo vazio deixa a Blizzard disponível e nova fotografia pode abrir cinema",function()
    local s=controller(); s.source={moment="GOSSIP",text=" \n",options={}}
    s.ctrl.Refresh(); equal(s.visible,false); equal(s.native,false); equal(s.reports,0)
    s.source={moment="GOSSIP",text="Uma história sem outros campos disponíveis."}
    s.ctrl.Refresh(); equal(s.visible,true); equal(s.view.npc,nil); equal(s.view.location,nil)
end)

test("clique e número escolhem a mesma entrada uma vez e missão devolve nativa antes da ação",function()
    local s=controller(); s.ctrl.Refresh()
    s.callbacks.Choose(4); s.callbacks.Choose(4)
    equal(#s.selected,1); equal(s.selected[1].entry.action,"OPTION_ID")
    s.ctrl.Refresh(); equal(s.ctrl.Key("4"),true); equal(#s.selected,2)
    s.ctrl.Refresh(); s.ctrl.Choose(3)
    equal(s.nativeAtSelect,false); equal(s.visible,false); equal(s.selected[3].entry.value,203)
    s.ctrl.Refresh(); s.ctrl.Key("SPACE"); equal(s.typing,false)
    equal(s.ctrl.Key("SPACE"),false); equal(s.ctrl.Key("F"),false)
    s.ctrl.Key("ESCAPE"); equal(s.closed,"GOSSIP"); equal(s.visible,false); equal(s.keyboard,false)
end)

test("mudança de modelo invalida cliques e callbacks adiados antigos",function()
    local s=controller(); s.ctrl.Refresh(); local old=s.callbacks
    s.ctrl.Handle("GOSSIP_SHOW"); s.source=model("GREETING")
    old.Choose(4); equal(#s.selected,0)
    s.ctrl.Handle("QUEST_DETAIL"); s.flush(); equal(s.visible,false)
    s.ctrl.Refresh(); equal(s.view.moment,"GREETING")
    old.Close(); equal(s.closed,nil)
end)

test("missões popups combate e saída encerram cinema sem encerrar conversa indevidamente",function()
    local s=controller()
    for _, event in ipairs({"QUEST_DETAIL","QUEST_PROGRESS","QUEST_COMPLETE","GOSSIP_CONFIRM","GOSSIP_ENTER_CODE",
        "GOSSIP_CLOSED","QUEST_FINISHED","PLAYER_LEAVING_WORLD","PLAYER_REGEN_DISABLED"}) do
        s.ctrl.Refresh(); s.ctrl.Handle(event); equal(s.visible,false); equal(s.native,false); equal(s.closed,nil)
    end
    s.canPresent=false; s.ctrl.Handle("GOSSIP_SHOW"); s.flush(); equal(s.visible,false); equal(s.reports,0)
end)

test("falha de renderização ou substituição parcial restaura nativa e avisa só uma vez",function()
    for _, field in ipairs({"failRender","failTake","noDefer"}) do
        local s=controller(); s[field]=true
        s.ctrl.Handle("GOSSIP_SHOW"); s.flush()
        equal(s.visible,false); equal(s.native,false); equal(s.reports,1)
        s[field]=false; s.ctrl.Handle("GOSSIP_SHOW"); s.flush(); equal(s.visible,false); equal(s.reports,1)
        s.ctrl.Toggle(); s.flush(); equal(s.visible,true)
        s.failRender=true; s.ctrl.Refresh(); equal(s.reports,1)
    end
end)

test("erros de ação e de progressão não escapam e devolvem a conversa à Blizzard",function()
    local s=controller(); s.ctrl.Refresh(); s.failAction=true; s.ctrl.Choose(4)
    equal(s.reports,1); equal(s.visible,false); equal(s.native,false)
    s=controller(); s.ctrl.Refresh(); s.failTyping=true
    equal(s.ctrl.Key("SPACE"),false); equal(s.visible,false); equal(s.reports,1)
    s=controller(); s.ctrl.Refresh(); s.failRestore=true; s.ctrl.Handle("GOSSIP_CLOSED")
    equal(s.visible,false); equal(s.reports,1)
end)

test("substituição nativa preserva estados de filhos sem esconder ou trocar scripts",function()
    local p=platform(core()); local shows=0
    p.api.TakeNative("GOSSIP",function() shows=shows+1 end)
    equal(p.root.alpha,0); equal(p.root.mouse,false); equal(p.child.mouse,false); equal(p.child.keyboard,false)
    p.root.scripts.OnShow(); equal(shows,1)
    p.api.RestoreNative(); equal(p.root.alpha,.75); equal(p.root.mouse,true)
    equal(p.child.mouse,true); equal(p.child.keyboard,true); equal(p.sibling.mouse,false)
    p.root.scripts.OnShow(); equal(shows,1)
end)

test("substituição recusa protegido proibido e combate antes de alterar qualquer filho",function()
    for _, field in ipairs({"protected","forbidden"}) do
        local p=platform(core()); p.child[field]=true
        equal(pcall(p.api.TakeNative,"GOSSIP"),false)
        equal(p.root.alpha,.75); equal(p.root.mouse,true); equal(p.child.mouse,true)
    end
    local p=platform(core()); p.combat=true
    equal(p.api.CanPresent(),false); equal(pcall(p.api.TakeNative,"GOSSIP"),false); equal(p.root.alpha,.75)
end)

test("falha parcial da API nativa mantém transação restaurável",function()
    local p=platform(core()); p.child.failDisable=true
    equal(pcall(p.api.TakeNative,"GOSSIP"),false); equal(p.root.mouse,false)
    p.api.RestoreNative(); equal(p.root.mouse,true); equal(p.child.mouse,true); equal(p.root.alpha,.75)
end)

test("adaptador usa APIs oficiais distintas de gossip e saudação e respeita foco do chat",function()
    local p=platform(core())
    for _, spec in ipairs({{"OPTION_ID","SelectOption"},{"OPTION_INDEX","SelectOptionByIndex"},
        {"AVAILABLE","SelectAvailableQuest"},{"ACTIVE","SelectActiveQuest"}}) do
        p.api.Select({action=spec[1],value=7},"GOSSIP"); equal(p.action,spec[2]); equal(p.value,7)
    end
    p.api.Select({action="AVAILABLE",value=2},"GREETING"); equal(p.action,"greetingAvailable")
    p.api.Select({action="ACTIVE",value=3},"GREETING"); equal(p.action,"greetingActive")
    p.api.Close("GREETING"); equal(p.action,"closeQuest"); p.api.Close("GOSSIP"); equal(p.action,"CloseGossip")
    equal(p.api.KeyAllowed(),true)
    for _, field in ipairs({"focus","ctrl","alt","shift","combat"}) do
        p[field]=true; equal(p.api.KeyAllowed(),false); p[field]=false
    end
    p.focus=p.secret; equal(pcall(p.api.KeyAllowed),false)
end)

local function wire(c)
    local s={visible=false}
    c.namespace.ConversationPlatform.CanPresent=function() return not c.inCombat end
    c.namespace.ConversationPlatform.TakeNative=function() s.native=true end
    c.namespace.ConversationPlatform.RestoreNative=function() s.native=false end
    c.namespace.ConversationView.New=function(callbacks)
        s.callbacks=callbacks
        return {Show=function(view) s.view=view; s.visible=true end,Hide=function() s.visible=false end,
            Complete=function() end,IsTyping=function() return true end}
    end
    return s
end
test("comando diálogo persiste preferência e atualiza interface sem inserir eventos",function()
    local c=client(); local ui=wire(c)
    c.command("dialogo"); assert(c.messages[#c.messages]:find("não inicializada",1,true))
    c.start(); c.fire("GOSSIP_SHOW"); c.flush(); equal(ui.visible,true)
    local count=#c.saved().events
    c.command("dialogo"); equal(c.settings().dialogEnabled,false); equal(ui.visible,false); equal(ui.native,false)
    c.command("dialogo"); c.flush(); equal(c.settings().dialogEnabled,true); equal(ui.visible,true)
    equal(#c.saved().events,count)
    c.command("ajuda"); assert(c.messages[#c.messages]:find("/nerdwow dialogo",1,true))
end)

test("composição consome modelo capturado e seleção permanece no observador existente",function()
    local c=client(); local ui=wire(c); c.start(); c.fire("GOSSIP_SHOW"); c.flush()
    equal(ui.view.text,c.namespace.GossipDialogs.GetCurrent().text)
    ui.callbacks.Choose(3)
    equal(c.saved().events[#c.saved().events].type,"GOSSIP_OPTION_SELECTED")
    c.fire("QUEST_DETAIL"); equal(ui.visible,false); equal(ui.native,true)
    equal(c.saved().events[#c.saved().events].type,"QUEST_OFFERED")
end)

test("diário suspenso não impede cinema e erro visual não impede captura posterior",function()
    local damaged={schemaVersion=99,events={}}
    local before=t.serialize(damaged); local c=client(damaged); local ui=wire(c)
    c.start(); c.fire("GOSSIP_SHOW"); c.flush(); equal(ui.visible,true); equal(t.serialize(damaged),before)
    c=client(); ui=wire(c)
    c.namespace.ConversationView.New=function() error("visual failure") end
    c.start(); c.fire("GOSSIP_SHOW"); c.flush()
    equal(c.saved().events[#c.saved().events].type,"GOSSIP_VIEWED")
    c.fire("QUEST_DETAIL"); equal(c.saved().events[#c.saved().events].type,"QUEST_OFFERED")
    local errors=0
    for _, message in ipairs(c.messages) do if message:find("devolveu",1,true) then errors=errors+1 end end
    equal(errors,1)
end)

-- Superfície estrita para executar o renderizador Lua real sem o cliente.
-- Métricas de texto aproximadas: verifica ciclo de vida/ações, não acabamento.
local function renderer(n,asynchronous)
    local state={blocked={},frames={},regions={},fontCalls={},badFont=false,now=0,timers={},loaded={},metricReads={}}
    function state.after(delay,callback) state.timers[#state.timers+1]={at=state.now+delay,callback=callback} end
    function state.advance(delta)
        state.now=state.now+delta
        local count=0
        while true do
            local found
            for index,timer in ipairs(state.timers) do if timer.at<=state.now then found=index; break end end
            if not found then break end
            local timer=table.remove(state.timers,found); timer.callback()
            count=count+1; assert(count<10000,"timer sem limite")
        end
    end
    function state.drain()
        for _=1,2000 do if #state.timers==0 then return end; state.advance(.1) end
        error("fontes não encerraram os timers")
    end
    local make
    make=function(kind,parent)
        local f={kind=kind,parent=parent,shown=true,scripts={},alpha=1}
        function f:GetObjectType() return self.kind end
        function f:GetEffectiveScale()
            if state.simulateEffectiveScale then
                return (self.parent and self.parent:GetEffectiveScale() or state.simulateEffectiveScale)*(self.scale or 1)
            end
            return (state.uiScale or 1)*768/(state.parent:GetHeight()*(state.uiScale or 1))
        end
        function f:SetSize(w,h) self.width,self.height=w,h end
        function f:SetWidth(w) self.width=w end
        function f:SetHeight(h) self.height=h end
        function f:GetWidth()
            if self.kind=="Frame" and self.parent and self.parent.kind=="UIParent" and not self.shown then return 0 end
            return self.width or (self.all and self.all:GetWidth()) or (self.parent and self.parent:GetWidth()) or 0
        end
        function f:GetHeight()
            if self.kind=="Frame" and self.parent and self.parent.kind=="UIParent" and not self.shown then return 0 end
            if self.kind=="FontString" and not self.height and not self.all then return 0 end
            return self.height or (self.all and self.all:GetHeight()) or (self.parent and self.parent:GetHeight()) or 0
        end
        function f:SetAllPoints(target) self.all=target or self.parent end
        function f:ClearAllPoints() self.points={}; self.all=nil end
        function f:GetNumPoints() return #(self.points or {}) end
        function f:GetPoint(index) return unpack((self.points or {})[index or 1] or {}) end
        function f:GetParent() return self.parent end
        -- 0.54.0: troca de pai (o corpo das janelas vira filho da tela rolável, Window.Render com minBodyHeight).
        function f:SetParent(value) self.parent=value end
        function f:SetPoint(...) self.points=self.points or {}; self.points[#self.points+1]={...} end
        -- Como no jogo (prova da 0.83.0): SetAlpha não vale em textura com degradê, e GetAlpha segue em 1.
        function f:SetAlpha(value) if not self.gradient then self.alpha=value end end
        function f:GetAlpha() return self.alpha or 1 end
        function f:SetScale(value) self.scale=value end
        function f:SetID(value) assert(type(value)=="number"); self.id=value end
        function f:GetID() return self.id or 0 end
        function f:IsShown() return self.shown end
        function f:SetFrameStrata(value) self.strata=value end
        function f:GetFrameStrata() return self.strata or (self.parent and self.parent.GetFrameStrata and self.parent:GetFrameStrata()) or "MEDIUM" end
        function f:IsProtected() return self.protected==true end
        function f:SetClampedToScreen(value) self.clamped=value end
        function f:IsMouseOver() return self.over==true end
        function f:GetFrameLevel() return self.level or (self.parent and self.parent:GetFrameLevel()+1) or 0 end
        function f:SetFrameLevel(value) self.level=value end
        function f:EnableMouse(value) self.mouse=value end
        local function keyboardFrame()
            assert(kind=="Frame" or kind=="Button" or kind=="ScrollFrame","teclado exige frame")
        end
        function f:EnableKeyboard(value) keyboardFrame(); assert(type(value)=="boolean"); self.keyboard=value end
        -- Bloqueada para addons durante a luta (12.1.7): a tentativa fica registrada mesmo se alguém a capturar.
        function f:SetPropagateKeyboardInput(value)
            keyboardFrame(); assert(type(value)=="boolean")
            local lockdown=rawget(state.env,"InCombatLockdown")
            if lockdown and lockdown() then
                state.blocked[#state.blocked+1]="SetPropagateKeyboardInput"
                error("SetPropagateKeyboardInput bloqueada em combate")
            end
            self.propagate=value
        end
        function f:EnableMouseWheel(value) self.wheel=value end
        -- 0.55.0: área de clique além do desenho (FontAPI.HitArea) e redimensionar pelas bordas (Window.Grips).
        function f:SetHitRectInsets(l,r,t,b) self.hitInsets={l,r,t,b} end
        function f:GetHitRectInsets() local h=self.hitInsets or {0,0,0,0}; return h[1],h[2],h[3],h[4] end
        function f:IsMouseEnabled() return self.mouse==true end
        function f:RegisterForClicks(value) self.clicks=value end
        function f:SetEnabled(value) self.enabled=value end
        function f:IsEnabled() return self.enabled~=false end
        function f:Enable() assert(kind=="Slider" or kind=="EditBox"); self.enabled=true end
        function f:Disable() assert(kind=="Slider" or kind=="EditBox"); self.enabled=false end
        function f:SetOrientation(value) assert(kind=="Slider"); self.orientation=value end
        function f:SetMinMaxValues(minimum,maximum) assert(kind=="Slider" or kind=="StatusBar"); self.minimum,self.maximum=minimum,maximum end
        function f:SetStatusBarTexture(path)
            assert(kind=="StatusBar")
            self.barTexture=self.barTexture or self:CreateTexture(nil,"ARTWORK")
            self.barTexture:SetTexture(path)
        end
        function f:GetStatusBarTexture() return self.barTexture end
        function f:EnableMouseMotion(value) self.mouseMotion=value end
        function f:SetMouseMotionEnabled(value) self.mouseMotion=value end
        function f:SetValueStep(step) assert(kind=="Slider"); self.step=step end
        function f:SetObeyStepOnDrag(value) assert(kind=="Slider"); self.obeyStep=value end
        function f:SetThumbTexture(value) assert(kind=="Slider" and value.kind=="Texture"); self.thumb=value end
        function f:SetValue(value)
            assert(kind=="Slider" or kind=="StatusBar"); local changed=self.value~=value; self.value=value
            if self.thumb then self.thumb:ClearAllPoints(); self.thumb:SetPoint("CENTER",self,"LEFT",(value-self.minimum)/(self.maximum-self.minimum)*self:GetWidth(),0) end
            if changed and self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value) end
        end
        function f:GetValue() return self.value end
        function f:SetAutoFocus(value) assert(kind=="EditBox"); self.autoFocus=value end
        function f:SetMultiLine(value) assert(kind=="EditBox"); self.multiline=value end
        function f:SetMaxLetters(value) assert(kind=="EditBox"); self.maxLetters=value end
        function f:SetCursorPosition(value) assert(kind=="EditBox"); self.cursor=value end
        function f:HighlightText() assert(kind=="EditBox"); self.highlighted=true end
        function f:HasFocus() assert(kind=="EditBox"); return state.focus==self end
        function f:SetFocus()
            assert(kind=="EditBox"); state.focus=self
            if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
        end
        function f:ClearFocus()
            if state.focus==self then
                state.focus=nil
                if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
            end
        end
        function f:SetScript(name,callback) self.scripts[name]=callback end
        function f:GetScript(name) return self.scripts[name] end
        function f:RegisterEvent(name)
            self.events=self.events or {}
            self.events[name]=true
        end
        function f:UnregisterEvent(name) if self.events then self.events[name]=nil end end
        function f:Show()
            local wasShown=self.shown; self.shown=true
            if not wasShown and self.scripts.OnShow then self.scripts.OnShow(self) end
        end
        function f:Hide()
            local shown=self.shown; self.shown=false
            local focus=state.focus
            while type(focus)=="table" do if focus==self then state.focus=nil; break end; focus=focus.parent end
            if shown and self.scripts.OnHide then self.scripts.OnHide(self) end
        end
        function f:CreateTexture(_,layer) local object=make("Texture",self); object.layer=layer; return object end
        function f:CreateLine(_,layer)
            local object=make("Line",self); object.layer=layer
            function object:SetStartPoint(...) self.startPoint={...} end
            function object:SetEndPoint(...) self.endPoint={...} end
            function object:SetThickness(value) self.thickness=value end
            return object
        end
        function f:CreateMaskTexture() return make("Mask",self) end
        function f:CreateFontString(_,_,template)
            local value=make("FontString",self)
            if template then
                assert(template=="GameFontNormal" or template=="GameFontNormalLarge" or template=="GameFontHighlight","modelo de fonte não simulado")
                value.font,value.size="Fonts\\FRIZQT__.TTF",12
            end
            return value
        end
        function f:SetTexture(value)
            assert(kind=="Texture" or kind=="Mask","SetTexture exige textura")
            assert(value==nil or type(value)=="string" or type(value)=="number","asset de textura inválido")
            -- Arquivo ausente no cliente: SetTexture devolve false e a região fica sem textura.
            if value~=nil and state.missingTextures and state.missingTextures[value] then self.texture=nil; return false end
            self.texture=value; return true
        end
        function f:GetTexture() return self.texture end
        function f:SetAtlas(value) self.atlas=value end
        function f:SetRotation(value) self.rotation=value end
        function f:SetShown(value) if value then self:Show() else self:Hide() end end
        function f:SetBlendMode(value)
            assert(kind=="Texture","SetBlendMode exige textura")
            assert(value=="BLEND" or value=="ADD" or value=="MOD" or value=="ALPHAKEY" or value=="DISABLE","modo de mistura inválido")
            self.blend=value
        end
        function f:SetTextInsets(...) assert(kind=="EditBox"); self.insets={...} end
        function f:SetTexCoord(...) self.texCoord={...} end
        function f:SetColorTexture(...) assert(kind=="Texture" or kind=="Line"); self.fill={...} end
        function f:SetGradient(orientation,from,to)
            assert(kind=="Texture" and (orientation=="HORIZONTAL" or orientation=="VERTICAL"))
            assert(from.kind=="Color" and to.kind=="Color","gradiente exige objetos de cor")
            self.gradient={orientation,from,to}
        end
        function f:SetVertexColor(...) self.tint={...} end
        function f:AddMaskTexture(value)
            assert(kind=="Texture" and value.kind=="Mask","máscara exige MaskTexture")
            assert(self.parent==value.parent,"superfície de teste exige o mesmo pai para máscara")
            self.mask=value
        end
        function f:RemoveMaskTexture(value)
            assert(kind=="Texture" and value.kind=="Mask","máscara exige MaskTexture")
            if self.mask==value then self.mask=nil end
        end
        function f:SetFont(path,size,flags)
            assert((kind=="FontString" or kind=="EditBox") and type(path)=="string" and path~="")
            assert(type(size)=="number" and size>0 and size<math.huge)
            assert(flags==nil or flags=="" or flags=="OUTLINE","flags não simuladas")
            if kind=="EditBox" and flags==nil then
                error("bad argument #3 to 'SetFont' (Usage: local success = self:SetFont(fontFile, height, flags))")
            end
            state.fontCalls[#state.fontCalls+1]={path=path,size=size,flags=flags,region=self}
            if state.badFont or (state.rejectFont and state.rejectFont(path,size,flags,self)) then return false end
            self.fontRequest=(self.fontRequest or 0)+1
            local token=self.fontRequest
            local response=state.fontBehavior and state.fontBehavior(path,size,flags,self)
            if response then
                if response.identityNow then self.font,self.size,self.flags=path,size,flags; self.metricFactor=response.factor or .3 end
                state.after(response.delay,function()
                    if token~=self.fontRequest then return end
                    self.font,self.size,self.flags=path,size,flags; self.metricFactor=1; state.loaded[path]=true
                end)
                return response.success==true
            end
            self.font,self.size,self.flags=path,size,flags; return true
        end
        function f:GetFont()
            if state.getFont then return state.getFont(self) end
            return self.font,self.size,self.flags or ""
        end
        function f:SetFontObject(object)
            assert(object==state.env.GameFontNormal,"objeto nativo esperado")
            if state.fontObjectError then error("native_font_object_error") end
            self.fontRequest=(self.fontRequest or 0)+1
            self.fontObject=object; self.font,self.size,self.flags="Fonts\\FRIZQT__.TTF",12,""; self.metricFactor=1
        end
        function f:SetText(value)
            if self.kind=="FontString" and not self.font then error("FontString:SetText(): Font not set") end
            self.text=value
        end
        function f:GetText() return self.text end
        function f:SetTextColor(...) self.textColor={...} end
        function f:GetTextColor() return unpack(self.textColor or {1,1,1,1}) end
        function f:SetShadowColor(...) self.shadow={...} end
        function f:SetShadowOffset(...) self.shadowOffset={...} end
        function f:SetJustifyH(value) self.justifyH=value end
        function f:SetJustifyV(value) self.justifyV=value end
        function f:SetWordWrap(value) self.wrap=value end
        function f:SetNonSpaceWrap(value) self.nonSpaceWrap=value end
        function f:SetSpacing(value) self.spacing=value end
        local function measurable(self)
            if state.zeroMetrics or (not self.all and not (self.points and self.points[1])) then return false end
            local ancestor=self
            while ancestor do if not ancestor.shown then return false end; ancestor=ancestor.parent end
            return true
        end
        local function naturalWidth(text)
            if state.glyphWidths and state.glyphWidths[text] and f.font and f.font:find("NotoSans-Bold",1,true) then
                return state.glyphWidths[text]*(f.size or 16)
            end
            -- Ícone embutido (|T...|t) ocupa um glifo da linha, como no cliente.
            -- Códigos de cor (|cAARRGGBB...|r) não ocupam espaço, como no cliente.
            local _,characters=(text or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t","M"):gsub("[^\128-\191]","")
            -- Largura média medida na Noto Sans (em): negrito e seminegrito .53, regular .50,
            -- itálico .47; fontes nativas .45.
            local font=f.font or ""
            local ratio=(font:find("NotoSans-Bold",1,true) or font:find("NotoSans-SemiBold",1,true)) and .53
                or font:find("NotoSans-Regular",1,true) and .50 or font:find("NotoSans-Italic",1,true) and .47 or .45
            return characters*(f.size or 16)*ratio*(f.metricFactor or 1)
        end
        function f:GetUnboundedStringWidth()
            state.metricReads[#state.metricReads+1]={path=self.font,size=self.size,text=self.text,at=state.now,factor=self.metricFactor}
            if not measurable(self) then return 0 end
            local width=0
            for part in ((self.text or "").."\n"):gmatch("([^\n]*)\n") do width=math.max(width,naturalWidth(part)) end
            return width
        end
        function f:GetStringWidth() return math.min(self:GetUnboundedStringWidth(),self:GetWidth()) end
        function f:GetStringHeight()
            if not measurable(self) then return 0 end
            if self.text==nil or self.text=="" then return 0 end
            local lines=0
            for part in ((self.text or "").."\n"):gmatch("([^\n]*)\n") do
                lines=lines+(self.wrap==false and 1 or math.max(1,math.ceil(naturalWidth(part)/math.max(1,self:GetWidth()))))
            end
            return (lines*(self.size or 16)*1.4+math.max(0,lines-1)*(self.spacing or 0))*(self.metricFactor or 1)
        end
        function f:SetScrollChild(value) self.child=value end
        function f:SetClipsChildren(value) assert(kind=="ScrollFrame" or kind=="Frame"); self.clips=value end
        function f:SetVerticalScroll(value) self.scroll=value end
        function f:GetVerticalScroll() return self.scroll or 0 end
        function f:UpdateScrollChildRect() self.scrollRange=math.max(0,self.child:GetHeight()-self:GetHeight()) end
        function f:GetVerticalScrollRange() return self.scrollRange or 0 end
        if kind=="FontString" or kind=="Texture" or kind=="EditBox" then state.regions[#state.regions+1]=f end
        return f
    end
    local parent=make("UIParent"); parent:SetSize(1280,720)
    state.parent=parent
    local env={type=type,pairs=pairs,ipairs=ipairs,next=next,math=math,string=string,tonumber=tonumber,tostring=tostring,
        pcall=pcall,error=error,assert=assert,UIParent=parent,GameFontNormal={},xpcall=xpcall,unpack=unpack,select=select,setmetatable=setmetatable,table=table,
        debugstack=function() return debug.traceback("stack",2) end,
        CreateColor=function(...) local color={...}; color.kind="Color"; return color end,
        GetPhysicalScreenSize=function() return parent:GetWidth()*(state.uiScale or 1),parent:GetHeight()*(state.uiScale or 1) end,
        CreateFrame=function(kind,_,frameParent)
            local frame=make(kind,frameParent); state.frames[#state.frames+1]=frame; return frame
        end}
    if asynchronous then env.C_Timer={After=state.after} end
    state.env=env
    t.loadModule("Locales/ptBR.lua",n,{})
    t.loadModule("Integration/Diagnostics.lua",n,env)
    t.loadModule("Integration/Fonts.lua",n,env)
    t.loadModule("Integration/ThemeArt.lua",n,env)
    t.loadModule("Integration/QuestView.lua",n,env)
    t.loadModule("Integration/Window.lua",n,env)
    t.loadModule("Integration/ConversationView.lua",n,env)
    return state
end

local function dialogRoot(r)
    for _,frame in ipairs(r.frames) do if frame.strata=="HIGH" then return frame end end
end
local function delayed(r,delay,identityNow,factor)
    r.fontBehavior=function(path)
        if path:find("NerdWow\\Fonts\\",1,true) and not r.loaded[path] then
            return {delay=delay,identityNow=identityNow,factor=factor}
        end
    end
end

test("false com GetFont embutido confirmado não é recusa nem dispara alternativa",function()
    local n=core(); local r=renderer(n,true); local records={}
    delayed(r,.5,true,1)
    n.DiagnosticAPI.Bind(function(value) records[#records+1]=value end)
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local path,ready=n.FontAPI.Apply(object,"title",21)
    equal(path,nil); equal(ready,false)
    r.advance(.1)
    path,ready=n.FontAPI.Apply(object,"title",21)
    equal(ready,true); equal(object:GetFont(),path); assert(path:find("NotoSans-Bold.ttf",1,true))
    r.drain(); equal(#records,0)
    for _,call in ipairs(r.fontCalls) do assert(call.path:find("NerdWow\\Fonts\\",1,true)) end
end)

test("pré carregamento invisível aplica cinco fontes antes da conversa e termina os timers",function()
    local n=core(); local r=renderer(n,true)
    delayed(r,.5,false)
    n.FontAPI.Preload(); n.FontAPI.Preload()
    equal(#r.fontCalls,5); equal(#r.frames,1); equal(r.frames[1].alpha,0); equal(r.frames[1].mouse,false)
    equal(r.frames[1].keyboard,nil); equal(r.frames[1].scripts.OnUpdate,nil)
    r.drain(); equal(#r.fontCalls,5); equal(#r.timers,0)
    for _,region in ipairs(r.regions) do assert(region.font:find("NerdWow\\Fonts\\",1,true)) end
    local view=n.ConversationView.New({Error=function() error("view failure") end})
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
end)

test("conversa espera aplicação tardia com barras e Blizzard oculta sem medir fonte anterior",function()
    local n=core(); local r=renderer(n,true); local p=platform(n); local reports=0
    delayed(r,.6,false); n.FontAPI.Preload()
    local source=model(); source.npc.name="Major Belmonte"; source.npc.title=""
    source.location={zone="Vila Norte",subZone="Vale de Vila Norte"}
    local c=n.ConversationController.New({GetModel=function() return source end,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(dialogRoot(r).shown,true); equal(p.root.alpha,0)
    equal(dialogRoot(r).keyboard,true)
    r.drain(); equal(reports,0); equal(dialogRoot(r).shown,true); equal(p.root.alpha,0)
    for _,read in ipairs(r.metricReads) do
        if read.text==source.npc.name or read.text==source.location.zone or read.text==source.location.subZone then
            assert(read.path:find("NerdWow\\Fonts\\",1,true),"texto medido com a fonte anterior")
        end
    end
    dialogRoot(r).scripts.OnUpdate(dialogRoot(r),1)
    local found={}
    for _,region in ipairs(r.regions) do if region.alpha~=0 and region.text then found[region.text]=region end end
    assert(found["Major Belmonte"] and found["Vila Norte"] and found["Vale de Vila Norte"])
    c.Close(); equal(dialogRoot(r).keyboard,false)
end)

test("métrica tardia refaz layout aberto sem reiniciar fala entrada alpha ou rolagem",function()
    local n=core(); local r=renderer(n,true); local p=platform(n)
    delayed(r,1.5,true,.45); n.FontAPI.Preload(); r.advance(.1)
    local source=model(); source.text=string.rep("Uma memória completa para contar. ",100)
    source.npc.name="Major Belmonte"; source.npc.title=""; source.location={zone="Vila Norte",subZone="Vale de Vila Norte"}
    local created=0; local original=n.Conversation.NewSpeech
    n.Conversation.NewSpeech=function(text) created=created+1; return original(text) end
    local reports=0
    local c=n.ConversationController.New({GetModel=function() return source end,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh()
    for _=1,12 do if dialogRoot(r).shown then break end; r.advance(.1) end
    local root=dialogRoot(r); equal(root.shown,true); assert(r.now<1.5)
    root.scripts.OnUpdate(root,.95)
    local speechScroll
    for _,frame in ipairs(r.frames) do if frame.kind=="ScrollFrame" then speechScroll=frame; break end end
    speechScroll.scripts.OnMouseWheel(speechScroll,-1)
    local beforeScroll=speechScroll:GetVerticalScroll(); assert(beforeScroll>0)
    local prefix,optionWidth,nameWidth
    for _,region in ipairs(r.regions) do
        if region.alpha~=0 and region.text and source.text:sub(1,#region.text)==region.text and #region.text>1 then prefix=region.text end
        if region.parent.kind=="Button" and region.text=="Conte-me sua história." then optionWidth=region.parent.width end
        if region.alpha~=0 and region.text=="Major Belmonte" then nameWidth=region.width end
    end
    assert(prefix and #prefix<#source.text)
    local beforeCreated,beforeAlpha,update=created,root.alpha,root.scripts.OnUpdate
    r.drain()
    equal(reports,0); equal(created,beforeCreated); equal(root.alpha,beforeAlpha); equal(root.scripts.OnUpdate,update)
    equal(speechScroll:GetVerticalScroll(),beforeScroll)
    local found=false
    for _,region in ipairs(r.regions) do
        if region.text==prefix then found=true end
        if region.alpha~=0 and region.text=="Major Belmonte" then assert(region.width>nameWidth); assert(region.width>=region:GetUnboundedStringWidth()) end
        if region.parent.kind=="Button" and region.text=="Conte-me sua história." then assert(region.parent.width>optionWidth) end
    end
    assert(found); c.Complete(); equal(root.shown,true)
    local all=false; for _,region in ipairs(r.regions) do if region.text==source.text then all=true end end
    assert(all); c.Close()
end)

test("GetFont correto com métricas zero aguarda a métrica final sem fallback nativo",function()
    local n=core(); local r=renderer(n,true); local p=platform(n); local reports=0
    delayed(r,.8,true,0)
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); r.advance(.4)
    equal(p.root.alpha,0); equal(dialogRoot(r).shown,true)
    r.drain(); equal(reports,0); equal(p.root.alpha,0)
    for _,call in ipairs(r.fontCalls) do assert(call.path:find("NerdWow\\Fonts\\",1,true)) end
    c.Close()
end)

test("não aplicação persistente usa alternativa só depois da janela de verificação",function()
    local n=core(); local r=renderer(n,true); local records={}
    r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
    n.DiagnosticAPI.Bind(function(value) records[#records+1]=value end)
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local path,ready=n.FontAPI.Apply(object,"body",21)
    equal(path,nil); equal(ready,false)
    for _=1,40 do r.advance(.1) end
    equal(#records,0); equal(#r.fontCalls,1)
    r.drain()
    path,ready=n.FontAPI.Apply(object,"body",21)
    equal(path,"Fonts\\ARIALN.TTF"); equal(ready,true); equal(object:GetFont(),path)
    equal(#records,1); equal(records[1].code,"font_fallback")
    assert(records[1].message:find("; applied=false",1,true))
    r.drain(); equal(#r.timers,0)
end)

test("recusa embutida e nativa após espera usa objeto nativo com diagnóstico explícito",function()
    local n=core(); local r=renderer(n,true); local records={}; r.badFont=true
    n.DiagnosticAPI.Bind(function(value) records[#records+1]=value end)
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(select(2,n.FontAPI.Apply(object,"title",21)),false)
    r.drain()
    local path,ready=n.FontAPI.Apply(object,"title",21)
    equal(ready,true); equal(path,object:GetFont()); equal(object.fontObject,r.env.GameFontNormal)
    equal(#records,1); equal(records[1].code,"font_fallback_failed")
    assert(records[1].message:find("recovered=true",1,true))
end)

test("fechar ou trocar conversa invalida notificação de fonte pendente",function()
    for _,action in ipairs({"close","replace"}) do
        local n=core(); local r=renderer(n,true); local p=platform(n); local reports=0
        delayed(r,.7,false)
        local source=model()
        local c=n.ConversationController.New({GetModel=function() return source end,IsEnabled=function() return true end,
            View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
        c.Refresh(); equal(dialogRoot(r).shown,true)
        if action=="replace" then source=nil; c.Refresh() else c.Handle("GOSSIP_CLOSED") end
        r.drain(); equal(dialogRoot(r).shown,false); equal(dialogRoot(r).keyboard,false)
        equal(p.root.alpha,.75); equal(reports,0)
    end
end)

test("número e círculo seguem proporção do mockup com centros comuns em escalas distintas",function()
    for _,size in ipairs({{1280,720},{3440,1440},{5120/.8,1440/.8}}) do
        local n=core(); local r=renderer(n); r.parent:SetSize(size[1],size[2])
        local view=n.ConversationView.New({Error=function() error("view failure") end})
        equal(view.Show(assert(n.Conversation.Build(model()))),true)
        local number,label
        for _,region in ipairs(r.regions) do
            if region.text=="4" then number=region end
            if region.text=="Conte-me sua história." then label=region end
        end
        assert(number and label); equal(number.size,n.FontAPI.Scale().note); equal(number.width,number.size*1.6)
        equal(number.height,number.width); equal(number.justifyH,"CENTER"); equal(number.justifyV,"MIDDLE")
        local anchor=number.points[1]; equal(anchor[1],"CENTER"); equal(anchor[3],"CENTER")
        equal(anchor[2].width,number.width); equal(anchor[2].height,number.height)
    end
end)

test("fallback adiado conclui o cinema sem ciclo de retry e nova conversa recupera embutidas",function()
    local n=core(); local r=renderer(n,true); local p=platform(n); local records={}; local reports=0
    r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
    n.DiagnosticAPI.Bind(function(value) records[#records+1]=value end)
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(p.root.alpha,0)
    for _=1,55 do r.advance(.1) end
    -- Um registro por face usada na conversa: regular, itálico e seminegrito (o negrito é dos títulos).
    equal(reports,0); equal(dialogRoot(r).shown,true); equal(p.root.alpha,0); equal(#records,3)
    for _,region in ipairs(r.regions) do
        if region.kind=="FontString" then assert(region.font=="Fonts\\FRIZQT__.TTF" or region.font=="Fonts\\ARIALN.TTF") end
    end
    r.drain(); equal(#r.timers,0)
    r.rejectFont=nil; c.Refresh(); r.drain()
    equal(reports,0); equal(dialogRoot(r).shown,true); equal(#records,3)
    for _,region in ipairs(r.regions) do
        if region.kind=="FontString" then assert(region.font:find("NerdWow\\Fonts\\",1,true)) end
    end
    c.Close()
end)

test("fonte tardia mantém Major zona e subzona completas nas quatro resoluções e escalas",function()
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{5120,1440}}) do
        for _,scale in ipairs({.64,.8,1,1.25}) do
            local n=core(); local r=renderer(n,true); r.parent:SetSize(size[1]/scale,size[2]/scale)
            delayed(r,.5,false); n.FontAPI.Preload(); r.drain()
            local source=model(); source.npc.name="Major Belmonte"; source.npc.title=""
            source.location={zone="Vila Norte",subZone="Vale de Vila Norte"}
            local view=n.ConversationView.New({Error=function() error("view failure") end})
            equal(view.Show(assert(n.Conversation.Build(source))),true)
            dialogRoot(r).scripts.OnUpdate(dialogRoot(r),1)
            for _,text in ipairs({source.npc.name,source.location.zone,source.location.subZone}) do
                local found=false
                for _,region in ipairs(r.regions) do
                    if region.alpha~=0 and region.text==text then
                        found=true; assert(region.width>=region:GetUnboundedStringWidth())
                        assert(region.height>=region:GetStringHeight()); assert(region.wrap==false)
                    end
                end
                assert(found,"texto cortado com espaço disponível: "..text)
            end
            view.Hide(); r.drain()
        end
    end
end)

test("GetFont restrito não é sucesso nem prova de recusa e conserva a causa",function()
    local n=core(); local r=renderer(n,true); local secret={}
    r.env.issecretvalue=function(value) return value==secret end
    r.getFont=function() return secret,21,"" end
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(select(2,n.FontAPI.Apply(object,"heading",21)),false)
    r.drain()
    local ok,fault=n.DiagnosticAPI.Try(n.FontAPI.Apply,object,"heading",21)
    equal(ok,false); assert(fault.message:find("restricted_font_result",1,true)); assert(fault.stack)
    local native=false
    for _,call in ipairs(r.fontCalls) do if call.path=="Fonts\\FRIZQT__.TTF" then native=true end end
    assert(native,"fallback também precisa ser verificado quando GetFont está restrito")
end)

test("identidade compara caminho normalizado tamanho e flags em vez de confiar em true",function()
    local n=core(); local r=renderer(n,true)
    r.getFont=function(object) return object.font:gsub("\\","/"):upper(),object.size,object.flags or "" end
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local path,ready=n.FontAPI.Apply(object,"heading",21)
    equal(ready,true); assert(path:find("NotoSans-SemiBold.ttf",1,true))
    r.drain()
    n=core(); r=renderer(n,true)
    r.getFont=function(object) return object.font,12,"OUTLINE" end
    object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    path,ready=n.FontAPI.Apply(object,"heading",21)
    equal(ready,false); equal(path,nil)
    r.drain(); path,ready=n.FontAPI.Apply(object,"heading",21)
    equal(ready,true); equal(path,"Fonts\\FRIZQT__.TTF") -- native object has a usable final font.
end)

test("renderizador real limita teclado animação e fala ao ciclo da conversa",function()
    local n=core(); local p=platform(n); local r=renderer(n); local reports=0
    local source=model()
    local c=n.ConversationController.New({GetModel=function() return source end,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(reports,0); equal(p.root.alpha,0)
    local frame=r.frames[1]; equal(frame.keyboard,true); equal(frame.mouse,false)
    assert(frame.scripts.OnUpdate)
    frame.scripts.OnKeyDown(frame,"A"); equal(frame.propagate,true)
    p.focus=true; frame.scripts.OnKeyDown(frame,"4"); equal(frame.propagate,true); equal(p.action,nil)
    p.focus=false; frame.scripts.OnKeyDown(frame,"SPACE"); equal(frame.propagate,false)
    frame.scripts.OnUpdate(frame,1); equal(frame.scripts.OnUpdate,nil)
    frame.scripts.OnKeyDown(frame,"4"); equal(p.action,"SelectOption"); equal(p.value,7001)
    local count=#r.frames
    c.Refresh(); equal(#r.frames,count) -- Reaproveita frames e botões ao renovar o modelo.
    frame.scripts.OnKeyDown(frame,"ESCAPE")
    equal(frame.shown,false); equal(frame.keyboard,false); equal(frame.scripts.OnUpdate,nil)
    equal(p.action,"CloseGossip"); equal(p.root.alpha,.75)
    equal(reports,0)
end)

test("frame oculto com retângulo zero apresenta usando viewport válido",function()
    local n=core(); local r=renderer(n); local errors=0
    local view=n.ConversationView.New({Error=function() errors=errors+1 end})
    local frame=r.frames[1]
    equal(frame.shown,false); equal(frame:GetWidth(),0); equal(frame:GetHeight(),0)
    local ready,code,dimensions=view.Show(assert(n.Conversation.Build(model())))
    equal(ready,true); equal(code,nil); equal(errors,0)
    equal(dimensions.viewportWidth,1280); equal(dimensions.viewportHeight,720)
    equal(frame.shown,true); equal(frame.keyboard,true)
    view.Hide(); equal(frame:GetWidth(),0); equal(frame.keyboard,false)
end)

test("viewport indisponível oculta nativa durante três tentativas e registra limite",function()
    local n=core(); local p=platform(n); local r=renderer(n); local queued,failures={},{}
    p.api.Defer=function(callback,delay) if delay~=2 then queued[#queued+1]=callback end; return true end
    r.parent:SetSize(0,0)
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Try=n.DiagnosticAPI.Try,
        Diagnose=function(fault,context,source) failures[#failures+1]={fault=fault,context=context,source=source} end,
        Report=function() end})
    c.Handle("GOSSIP_SHOW")
    local attempts=0
    while #queued>0 do
        local current=queued; queued={}
        for _, callback in ipairs(current) do callback(); attempts=attempts+1; assert(attempts<=4) end
        equal(p.root.alpha,#failures==0 and 0 or .75)
    end
    equal(attempts,4); equal(#failures,1)
    local failure=failures[1]
    assert(failure.fault.message:find("layout_unavailable",1,true)); assert(failure.fault.stack)
    equal(failure.context.viewportWidth,0); equal(failure.context.viewportHeight,0)
    equal(failure.context.gameEvent,"GOSSIP_SHOW"); equal(failure.source.npc.creatureID,777)
    local frame=r.frames[1]
    equal(frame.shown,false); equal(frame.keyboard,false); equal(frame.scripts.OnUpdate,nil)
    r.parent:SetSize(1920,1080); c.Toggle()
    for _, callback in ipairs(queued) do callback() end
    equal(p.root.alpha,0); equal(frame.keyboard,true)
    c.Close(); equal(p.root.alpha,.75)
end)

test("viewport resolvido na próxima tentativa retoma sem falha ou chat",function()
    local n=core(); local p=platform(n); local r=renderer(n); local queued={}; local reports=0
    p.api.Defer=function(callback,delay) if delay~=2 then queued[#queued+1]=callback end; return true end
    r.parent:SetSize(0,0)
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Try=n.DiagnosticAPI.Try,Report=function() reports=reports+1 end})
    c.Refresh(); equal(#queued,1); equal(p.root.alpha,0)
    r.parent:SetSize(1280,720); queued[1]()
    equal(reports,0); equal(p.root.alpha,0); equal(r.frames[1].keyboard,true)
end)

test("fallback síncrono dentro de Show impede retomada de teclado e supressão nativa",function()
    local s=controller(); local diagnosed=0; local took=0
    s.options.Platform.TakeNative=function() took=took+1 end
    s.options.Diagnose=function(fault,context)
        equal(fault,"onshow_original"); equal(context.stage,"OnShow"); diagnosed=diagnosed+1
    end
    s.options.View.New=function(callbacks)
        return {Hide=function() s.visible=false; s.keyboard=false end,
            Show=function()
                s.visible=true; s.keyboard=true
                callbacks.Error("onshow_original","OnShow")
                return true
            end}
    end
    s.ctrl.Refresh()
    equal(diagnosed,1); equal(took,1); equal(s.reports,1)
    equal(s.keyboard,false); equal(s.visible,false)
end)

test("erro real de callback guarda mensagem stack e dimensões sem propagar",function()
    local n=core(); local p=platform(n); local r=renderer(n); local captured
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Try=n.DiagnosticAPI.Try,
        Diagnose=function(fault,context) captured={fault=fault,context=context} end,Report=function() end})
    c.Handle("GOSSIP_SHOW")
    r.regions[1].SetHeight=function() error("render_callback_original") end
    local frame=r.frames[1]
    equal(pcall(frame.scripts.OnUpdate,frame,.1),true)
    assert(captured.fault.message:find("render_callback_original",1,true)); assert(captured.fault.stack)
    equal(captured.context.gameEvent,"GOSSIP_SHOW"); equal(captured.context.stage,"OnUpdate")
    equal(captured.context.viewportWidth,1280); equal(captured.context.frameHeight,720)
    equal(frame.keyboard,false); equal(frame.shown,false); equal(p.root.alpha,.75)
end)

test("falha de restauração conserva erro original e ainda restaura os demais estados",function()
    local n=core(); local p=platform(n); renderer(n)
    p.api.TakeNative("GOSSIP",function() end)
    local original=p.root.SetAlpha
    p.root.SetAlpha=function(self,value)
        if value==.75 then error("restore_alpha_original") end
        original(self,value)
    end
    local ok,fault=n.DiagnosticAPI.Try(p.api.RestoreNative)
    equal(ok,false); equal(n.DiagnosticAPI.Code(fault),"native_restore_failed")
    assert(fault.message:find("restore_alpha_original",1,true)); assert(fault.stack)
    equal(p.root.mouse,true); equal(p.child.mouse,true); equal(p.child.keyboard,true)
    p.root.SetAlpha=original
    p.api.RestoreNative(); equal(p.root.alpha,.75)
end)

test("regra do cliente rejeita texto sem fonte e aceita fonte base desde a criação",function()
    local r=renderer(core())
    local without=r.parent:CreateFontString(nil,"OVERLAY")
    local ok,err=pcall(without.SetText,without,"×")
    equal(ok,false); assert(err:find("FontString:SetText(): Font not set",1,true))
    local initialized=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(pcall(initialized.SetText,initialized,"×"),true)
end)

test("todos os rótulos inclusive fechar têm fonte antes do primeiro texto e mantêm fontes do tema",function()
    local n=core(); local r=renderer(n)
    local view=n.ConversationView.New({Error=function(fault) error(fault.message) end})
    local exitLabel
    for _, region in ipairs(r.regions) do
        if region.kind=="FontString" then
            assert(region.font,"FontString sem fonte na criação")
            if region.text=="×" then exitLabel=region end
        end
    end
    assert(exitLabel,"botão de fechar deve preservar o glifo aprovado")
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
    assert(exitLabel.font:find("NotoSans-SemiBold.ttf",1,true))
    for _, region in ipairs(r.regions) do
        if region.kind=="FontString" then assert(region.font:find("NerdWow\\Fonts\\",1,true)) end
    end
    view.Hide(); equal(view.Show(assert(n.Conversation.Build(model("GREETING")))),true)
end)

test("simulação rejeita máscara e teclado de tipos errados sem fingir renderização real",function()
    local r=renderer(core())
    local texture=r.parent:CreateTexture()
    equal(pcall(texture.AddMaskTexture,texture,r.parent:CreateTexture()),false)
    equal(pcall(texture.EnableKeyboard,texture,true),false)
    equal(pcall(texture.SetGradient,texture,"HORIZONTAL",{},{}),false)
    local mask=r.parent:CreateMaskTexture()
    equal(pcall(texture.AddMaskTexture,texture,mask),true)
    equal(pcall(texture.SetTexture,texture,{}),false)
end)

test("substituição recusa estado imutável mesmo fora de combate sem chamar setters",function()
    local p=platform(core()); p.child.stateLocked=true
    equal(pcall(p.api.TakeNative,"GOSSIP"),false)
    equal(p.root.setterCalls,nil); equal(p.child.setterCalls,nil); equal(p.root.alpha,.75)
    p.child.stateLocked=false; p.child.CanChangeProtectedState=function() return p.secret end
    equal(pcall(p.api.TakeNative,"GOSSIP"),false); equal(p.root.setterCalls,nil)
end)

test("proteção que muda após inspeção impede setter e permite rollback das alterações anteriores",function()
    local p=platform(core()); local original=p.root.EnableMouse
    p.root.EnableMouse=function(self,value) original(self,value); if not value then p.child.protected=true end end
    equal(pcall(p.api.TakeNative,"GOSSIP"),false)
    equal(p.child.setterCalls,nil); equal(p.root.mouse,false)
    p.api.RestoreNative(); equal(p.root.mouse,true); equal(p.root.alpha,.75)
    equal(p.child.mouse,true); equal(p.child.setterCalls,nil)
end)

test("restauração adia estado agora protegido sem chamar setter e tenta os demais",function()
    local p=platform(core()); p.api.TakeNative("GOSSIP",function() end)
    local calls=p.child.setterCalls
    p.child.protected=true
    equal(pcall(p.api.RestoreNative),false)
    equal(p.child.setterCalls,calls); equal(p.root.alpha,.75); equal(p.root.mouse,true)
    p.child.protected=false; p.api.RestoreNative()
    equal(p.child.mouse,true); equal(p.child.keyboard,true)
end)

test("estados nativos já desligados não recebem setters desnecessários nem hooks repetidos",function()
    local p=platform(core()); p.api.TakeNative("GOSSIP",function() end)
    equal(p.sibling.setterCalls,nil)
    p.api.RestoreNative(); equal(p.sibling.setterCalls,nil)
    local hook=p.root.scripts.OnShow
    p.api.TakeNative("GOSSIP",function() end); equal(p.root.scripts.OnShow,hook)
    p.api.RestoreNative()
end)

test("pós-hook nativo só agenda sem executar transação dentro do handler Blizzard",function()
    local s=controller(); s.ctrl.Refresh()
    local reads=s.reads; local callback=s.callbacks.NativeShown
    callback()
    equal(s.reads,reads); equal(s.native,true); equal(#s.queued,1)
    s.flush(); equal(s.reads,reads+1); equal(s.native,true)
    callback(); equal(#s.queued,0) -- geração antiga não reaplica a interface.
end)

test("layout aplica fontes sem contorno com flags vazias e não faz aquecimento automático",function()
    local n=core(); local r=renderer(n)
    equal(#r.fontCalls,0)
    local view=n.ConversationView.New({Error=function() error("view failure") end})
    equal(#r.fontCalls,0)
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
    local found=false
    for _,call in ipairs(r.fontCalls) do
        if call.path=="Interface\\AddOns\\NerdWow\\Fonts\\NotoSans-SemiBold.ttf" and call.size==21 then found=true end
    end
    assert(found)
    for _, call in ipairs(r.fontCalls) do equal(call.flags,""); assert(call.size>=8) end
end)

test("recusa só da Noto Sans SemiBold troca o nome pela fonte nativa e preserva as demais",function()
    local n=core(); local r=renderer(n); local records={}
    n.DiagnosticAPI.Bind(function(entry) records[#records+1]=entry end)
    r.rejectFont=function(path) return path:find("NotoSans-SemiBold.ttf",1,true)~=nil end
    local view=n.ConversationView.New({Error=function() error("view failure") end})
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
    local found=false
    for _, region in ipairs(r.regions) do
        if region.text=="Arquivista Velann" then equal(region.font,"Fonts\\FRIZQT__.TTF"); found=true end
        if region.text=="Guardiã dos registros" then assert(region.font:find("NotoSans-Italic.ttf",1,true)) end
    end
    assert(found); equal(#records,1); equal(records[1].code,"font_fallback")
    assert(records[1].message:find("success=false",1,true))
    assert(records[1].message:find("fallback=Fonts\\FRIZQT__.TTF; fallbackSuccess=true",1,true))
end)

test("recusa de todos os TTF embutidos mantém cinema teclado fala e seleção com fontes nativas",function()
    local n=core(); local p=platform(n); local r=renderer(n); local reports=0
    r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(reports,0); equal(p.root.alpha,0); equal(r.frames[1].shown,true)
    equal(r.frames[1].keyboard,true)
    local titleFound,bodyFound=false,false
    for _, region in ipairs(r.regions) do
        if region.kind=="FontString" then
            assert(region.font=="Fonts\\FRIZQT__.TTF" or region.font=="Fonts\\ARIALN.TTF")
            if region.text=="Arquivista Velann" then equal(region.font,"Fonts\\FRIZQT__.TTF"); titleFound=true end
            if region.text=="Conte-me sua história." then equal(region.font,"Fonts\\ARIALN.TTF"); bodyFound=true end
        end
    end
    assert(titleFound and bodyFound)
    r.frames[1].scripts.OnKeyDown(r.frames[1],"SPACE"); equal(r.frames[1].propagate,false)
    r.frames[1].scripts.OnKeyDown(r.frames[1],"4"); equal(p.action,"SelectOption"); equal(p.value,7001)
    c.Close(); equal(r.frames[1].keyboard,false); equal(p.root.alpha,.75); equal(reports,0)
end)

test("fallback é registrado uma vez por arquivo na sessão sem impedir nova tentativa da fonte",function()
    local n=core(); local r=renderer(n); local records={}
    n.DiagnosticAPI.Bind(function(entry) records[#records+1]=entry end)
    r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
    local view=n.ConversationView.New({Error=function() error("view failure") end})
    for _=1,3 do equal(view.Show(assert(n.Conversation.Build(model()))),true); view.Hide() end
    equal(#records,3)
    r.rejectFont=nil
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
    for _, region in ipairs(r.regions) do
        if region.kind=="FontString" then assert(region.font:find("NerdWow\\Fonts\\",1,true)) end
    end
    equal(#records,3)
end)

test("exceção na fonte embutida usa alternativa e conserva a causa e a pilha",function()
    local n=core(); local r=renderer(n); local records={}
    n.DiagnosticAPI.Bind(function(entry) records[#records+1]=entry end)
    r.rejectFont=function(path) if path:find("NotoSans-SemiBold.ttf",1,true) then error("font_asset_error") end end
    local view=n.ConversationView.New({Error=function() error("view failure") end})
    equal(view.Show(assert(n.Conversation.Build(model()))),true)
    equal(#records,1); equal(records[1].code,"font_fallback")
    assert(records[1].message:find("font_asset_error",1,true)); assert(records[1].stack)
end)

test("fallback mantém altura proporcional e mínimo de oito com flags vazias",function()
    local n=core(); local r=renderer(n)
    r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    for _, size in ipairs({4,21,31.5}) do
        n.FontAPI.Apply(object,"body",size)
        equal(object.font,"Fonts\\ARIALN.TTF"); equal(object.size,math.max(8,size))
        local native=r.fontCalls[#r.fontCalls]
        equal(native.size,math.max(8,size)); equal(native.flags,"")
    end
    equal(#r.fontCalls,4); equal(r.fontCalls[1].size,21)
end)

test("teste de fontes durante cinema não altera texto teclado animação nem diário",function()
    local clientState=client(); clientState.start()
    local n=clientState.namespace; local p=platform(n); local r=renderer(n)
    n.DiagnosticAPI.Bind(assert(n.Diagnostics.Open(clientState.diagnostics())).Append)
    local reports=0
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); local root=r.frames[1]; local update=root.scripts.OnUpdate
    local before=t.serialize(clientState.saved()); local originalFonts={}
    for index,region in ipairs(r.regions) do originalFonts[index]={font=region.font,text=region.text} end
    clientState.command("fontes")
    equal(root.shown,true); equal(root.keyboard,true); equal(root.scripts.OnUpdate,update); equal(p.root.alpha,0)
    local invisible=false
    for _,frame in ipairs(r.frames) do if frame.alpha==0 and frame.mouse==false then invisible=true end end
    assert(invisible)
    for index,original in ipairs(originalFonts) do
        equal(r.regions[index].font,original.font); equal(r.regions[index].text,original.text)
    end
    equal(t.serialize(clientState.saved()),before); equal(#clientState.diagnostics().entries,42)
    equal(reports,0); c.Close(); equal(p.root.alpha,.75)
end)

test("coluna medida tem setenta e dois caracteres e independe da proporção e escala UI",function()
    local c=core().Conversation
    local _,characters=c.LINE_SAMPLE:gsub("[^\128-\191]",""); equal(characters,72)
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{5120,1440}}) do
        for _,uiScale in ipairs({.64,.8,1,1.25}) do
            local width,height=size[1]/uiScale,size[2]/uiScale
            local base=assert(c.Layout(width,height))
            local measured=72*base.typography.body*.45
            local layout=assert(c.Layout(width,height,measured))
            equal(layout.textWidth,measured); equal(layout.textLeft+layout.textWidth/2,width/2)
            equal(layout.maximumBottom,height*.38)
            assert(layout.textLeft>=84*layout.scale)
        end
    end
end)

test("barra acompanha o conteúdo entre piso pequeno e trinta e oito por cento",function()
    local n=core(); local c=n.Conversation
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{5120,1440}}) do
        for _,percent in ipairs({80,100,140}) do
            local typography=assert(n.Typography.Build(size[2],1,percent))
            local layout=c.Layout(size[1],size[2],nil,typography); local s=layout.scale
            equal(layout.bottom,size[2]*.12); equal(layout.maximumBottom,size[2]*.38)
            local header,line=typography.heading*1.5,typography.speech*1.6
            -- Fala curta sem opções: a barra mede o conteúdo e não volta aos 27%.
            local short=c.Arrange(layout,header,line,0)
            assert(short.bottom>=layout.bottom and short.bottom<size[2]*.27,"fala curta ocupa barra fixa")
            assert(math.abs(short.speechHeight-line)<.001,"fala curta precisa caber sem rolagem")
            equal(short.speechTop+8*s+header,short.headerTop)
            local options=c.Arrange(layout,header,line,typography.body*3)
            assert(options.bottom>short.bottom and options.bottom<=layout.maximumBottom)
            assert(math.abs(options.speechHeight-line)<.001)
            equal(c.Arrange(layout,1,1,0).bottom,layout.bottom)
        end
        local layout=c.Layout(size[1],size[2]); local s=layout.scale
        local long=c.Arrange(layout,30*s,10000*s,28*s)
        equal(long.bottom,layout.maximumBottom)
        assert(long.speechHeight>44*s)
        equal(long.speechTop+8*s+30*s,long.headerTop)
        assert(long.speechBottom>long.optionBottom+long.optionHeight)
    end
end)

test("parágrafos preservam offsets texto original quebras simples e UTF-8",function()
    local c=core().Conversation
    local original="Primeira linha\nAinda aqui.\n\n  \nVocê chegou.\r\n\r\nÚltima fala."
    local parts=c.Paragraphs(original); equal(#parts,3)
    equal(parts[1].text,"Primeira linha\nAinda aqui.")
    equal(parts[2].text,"Você chegou."); equal(parts[3].text,"Última fala.")
    for _,part in ipairs(parts) do equal(original:sub(part.first,part.last),part.text) end
    equal(#c.Paragraphs(""),0)
end)

test("superfície não mede FontString oculto ou sem âncora e distingue largura sem limite",function()
    local r=renderer(core()); local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    object:SetText("Texto muito mais largo que a caixa"); object:SetSize(20,50)
    equal(object:GetStringWidth(),0); equal(object:GetStringHeight(),0)
    object:SetPoint("TOPLEFT",r.parent,"TOPLEFT",0,0)
    assert(object:GetUnboundedStringWidth()>object:GetStringWidth())
    object:Hide(); equal(object:GetStringWidth(),0); equal(object:GetStringHeight(),0)
    object:Show(); assert(object:GetUnboundedStringWidth()>20)
end)

test("nome longo não quebra e fala respeita cabeçalho nas quatro resoluções e escalas",function()
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{5120,1440}}) do
        for _,uiScale in ipairs({.64,.8,1,1.25}) do
            local n=core(); local r=renderer(n); r.parent:SetSize(size[1]/uiScale,size[2]/uiScale)
            local source=model(); source.npc.name=string.rep("Arquivista Áurea de Quel'Thalas ",12)
            source.npc.title="Guardiã dos registros"
            local original=source.npc.name
            local view=n.ConversationView.New({Error=function() error("layout failure") end})
            equal(view.Show(assert(n.Conversation.Build(source))),true); view.Complete()
            r.frames[1].scripts.OnUpdate(r.frames[1],1)
            local nameLabel,titleLabel
            for _,region in ipairs(r.regions) do
                if region.kind=="FontString" and region.alpha~=0 then
                    if region.text and region.text:find("...",1,true) then nameLabel=region end
                    if region.text==source.npc.title then titleLabel=region end
                end
            end
            local details={}
            for _,region in ipairs(r.regions) do
                if region.text and region.text:find("Guardi",1,true) then details[#details+1]=region.text..":"..tostring(region.size)..":"..tostring(region.width) end
            end
            assert(nameLabel and titleLabel,tostring(size[1]).."/"..uiScale.." "..table.concat(details," / "))
            equal(nameLabel.wrap,false); equal(nameLabel.nonSpaceWrap,false)
            assert(nameLabel.size>=n.FontAPI.Scale().minimum)
            local speechScroll=r.frames[2]
            local headerTop=nameLabel.points[1][5]
            assert(speechScroll.points[1][5]<=headerTop-nameLabel.height)
            assert(speechScroll.points[1][5]<=headerTop-titleLabel.height-3*(size[2]/uiScale/720))
            equal(source.npc.name,original)
        end
    end
end)

test("zona subzona e dica ocupam caixas centradas e faixas sem conflito inclusive com fonte nativa",function()
    for _,size in ipairs({{1920,1080},{2560,1440},{3440,1440},{5120,1440}}) do
        local n=core(); local r=renderer(n); r.parent:SetSize(size[1],size[2])
        r.rejectFont=function(path) return path:find("NerdWow\\Fonts\\",1,true)~=nil end
        local view=n.ConversationView.New({Error=function() error("layout failure") end})
        equal(view.Show(assert(n.Conversation.Build(model()))),true); view.Complete()
        r.frames[1].scripts.OnUpdate(r.frames[1],1)
        local zoneLabel,subLabel,hintLabel
        for _,region in ipairs(r.regions) do
            if region.kind=="FontString" and region.alpha~=0 then
                if region.text=="Floresta do Canto Eterno" then zoneLabel=region end
                if region.text=="Corredor dos Arquivistas" then subLabel=region end
                if region.text==n.Conversation.Hint(assert(n.Conversation.Build(model())),false) then hintLabel=region end
                if region.text and region.text~="" and region.shown then assert(region:GetWidth()>0 and region:GetHeight()>0) end
            end
        end
        assert(zoneLabel and subLabel and hintLabel)
        local s=size[2]/720
        local zoneLeft=zoneLabel.points[1][4]
        local total=zoneLabel.width+12*s+subLabel.width
        assert(math.abs(zoneLeft+total/2-size[1]/2)<.001)
        local hintTop=-hintLabel.points[1][5]
        assert(hintTop>6*s+zoneLabel.height)
        assert(hintTop>9*s+subLabel.height)
        assert(hintTop+hintLabel.height<=size[2]*.09)
    end
end)

test("medidor mostrado e fallback de métricas zero mantêm opções completas com caixas positivas",function()
    for _,zero in ipairs({false,true}) do
        local n=core(); local r=renderer(n); r.zeroMetrics=zero
        local source=model(); source.options[1].text=string.rep("História completa de Azeroth ",20)
        local view=n.ConversationView.New({Error=function() error("layout failure") end})
        equal(view.Show(assert(n.Conversation.Build(source))),true); view.Complete()
        r.frames[1].scripts.OnUpdate(r.frames[1],1)
        local optionLabel,numberLabel,measure
        for _,region in ipairs(r.regions) do
            if region.kind=="FontString" then
                if region.alpha==0 and region.width==100000 then measure=region end
                if region.alpha~=0 and region.text==source.options[1].text then optionLabel=region end
                if region.text=="4" then numberLabel=region end
            end
        end
        assert(measure and measure.shown and measure.points[1])
        assert(optionLabel and numberLabel)
        equal(optionLabel.text,source.options[1].text); assert(optionLabel.width>n.FontAPI.Scale().body*20)
        assert(optionLabel.height>optionLabel.size*1.4)
        assert(optionLabel.parent.height>=optionLabel.height+8)
        equal(numberLabel.width,n.FontAPI.Scale().note*1.6); equal(numberLabel.height,numberLabel.width)
        equal(optionLabel.parent.parent,r.frames[5])
    end
end)

test("fala extensa rola sem mover opções e mostra indicação discreta dentro do limite",function()
    local n=core(); local r=renderer(n)
    local source=model(); source.text=string.rep("Uma história extensa para contar. ",200)
    local view=n.ConversationView.New({Error=function() error("layout failure") end})
    equal(view.Show(assert(n.Conversation.Build(source))),true); view.Complete()
    local root,speechScroll,optionScroll=r.frames[1],r.frames[2],r.frames[4]
    root.scripts.OnUpdate(root,1)
    equal(r.regions[2].height,720*.38)
    local beforeX,beforeY=optionScroll.points[1][4],optionScroll.points[1][5]
    speechScroll.scripts.OnMouseWheel(speechScroll,-1)
    assert(speechScroll:GetVerticalScroll()>0); equal(optionScroll:GetVerticalScroll(),0)
    equal(optionScroll.points[1][4],beforeX); equal(optionScroll.points[1][5],beforeY)
    local indication=false
    for _,region in ipairs(r.regions) do if region.text==n.Text.cinemaMore then indication=true end end
    assert(indication)
    assert(optionScroll.points[1][5]+optionScroll.height<speechScroll.points[1][5]-speechScroll.height)
end)

test("muitas opções têm rolagem própria sem truncar texto nem alterar atalhos",function()
    local n=core(); local r=renderer(n); local source=model()
    source.availableQuests={}; source.activeQuests={}; source.options={}
    for index=1,30 do source.options[index]={index=index,optionID=7000+index,text="Conte toda a história "..index,status=0} end
    local view=n.ConversationView.New({Error=function() error("layout failure") end})
    equal(view.Show(assert(n.Conversation.Build(source))),true); view.Complete()
    r.frames[1].scripts.OnUpdate(r.frames[1],1)
    local speechScroll,optionScroll=r.frames[2],r.frames[4]
    assert(optionScroll:GetVerticalScrollRange()>0)
    optionScroll.scripts.OnMouseWheel(optionScroll,-1)
    assert(optionScroll:GetVerticalScroll()>0); equal(speechScroll:GetVerticalScroll(),0)
    local found=0
    for _,region in ipairs(r.regions) do
        if region.alpha~=0 and region.text and region.text:find("Conte toda a história ",1,true) then found=found+1 end
    end
    equal(found,30)
    local action,index=n.Conversation.Key("9",false); equal(action,"choose"); equal(index,9)
end)

test("parágrafos têm intervalo menor que linha vazia sem mudar modelo ou animação",function()
    local n=core(); local r=renderer(n); local source=model()
    source.text="Pela Luz, é você mesmo?\n\nMas vejam só!\n\nMuito bem!"
    local original=source.text
    local view=n.ConversationView.New({Error=function() error("layout failure") end})
    equal(view.Show(assert(n.Conversation.Build(source))),true); view.Complete()
    local a,b
    for _,region in ipairs(r.regions) do
        if region.alpha~=0 and region.text=="Pela Luz, é você mesmo?" then a=region end
        if region.alpha~=0 and region.text=="Mas vejam só!" then b=region end
    end
    assert(a and b)
    local gap=-b.points[1][5]-(-a.points[1][5]+a.height)
    assert(gap>0 and gap<a.size)
    equal(source.text,original); equal(view.IsTyping(),false)
end)

test("SetFont recusado em todas as fontes conserva cinema pelo objeto nativo",function()
    local n=core(); local p=platform(n); local r=renderer(n); r.badFont=true
    local reports=0; local records={}
    n.DiagnosticAPI.Bind(function(entry) records[#records+1]=entry end)
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(reports,0); equal(p.root.alpha,0)
    equal(r.frames[1].shown,true); equal(r.frames[1].keyboard,true)
    assert(r.frames[1].scripts.OnUpdate)
    equal(#records,3) -- uma por face usada na conversa
    for _,record in ipairs(records) do equal(record.code,"font_fallback_failed") end
    assert(records[1].message:find("fallbackSuccess=false",1,true))
    assert(records[1].message:find("recovered=true",1,true)); c.Close()
end)

test("erro de animação é contido e restaura interface sem deixar teclado ativo",function()
    local n=core(); local p=platform(n); local r=renderer(n); local reports=0
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(p.root.alpha,0)
    r.regions[1].SetHeight=function() error("animation failure") end
    local frame=r.frames[1]
    equal(pcall(frame.scripts.OnUpdate,frame,.1),true)
    equal(reports,1); equal(frame.shown,false); equal(frame.keyboard,false); equal(frame.scripts.OnUpdate,nil)
    equal(p.root.alpha,.75)
end)

test("redimensionar e ocultar o pai preservam modelo e retomam apenas animação necessária",function()
    local n=core(); local p=platform(n); local r=renderer(n); local reports=0
    local c=n.ConversationController.New({GetModel=model,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); local frame=r.frames[1]
    frame:Hide(); equal(frame.keyboard,false); equal(frame.scripts.OnUpdate,nil)
    r.parent:SetSize(1920,1080)
    frame:Show(); equal(frame.keyboard,true); assert(frame.scripts.OnUpdate)
    frame.scripts.OnUpdate(frame,1); equal(frame.scripts.OnUpdate,nil)
    frame.scripts.OnSizeChanged(frame,1920,1080)
    equal(r.regions[1].height,1080*.09); equal(reports,0)
    frame:Hide(); frame:Show(); equal(frame.scripts.OnUpdate,nil)
    c.Close(); equal(frame.keyboard,false)
end)
test("supressão idempotente agrega filhos tardios e restaura baselines das duas raízes",function()
    local p=platform(core()); local notifications=0
    p.api.TakeNative("GOSSIP",function() notifications=notifications+1 end)
    local late=nativeFrame(); late.keyboard=true; p.root.children[#p.root.children+1]=late
    p.root.mouse=true; p.sibling.mouse=true -- native refresh changed existing children.
    p.api.TakeNative("OFFER",function() notifications=notifications+1 end)
    p.api.TakeNative("GOSSIP",function() notifications=notifications+1 end)
    equal(late.mouse,false); equal(late.keyboard,false); equal(p.sibling.mouse,false)
    equal(p.root.alpha,0); equal(p.env.QuestFrame.alpha,0)
    p.root.scripts.OnShow(); p.env.QuestFrame.scripts.OnShow(); equal(notifications,2)
    for index=2,#p.root.alphaHistory do equal(p.root.alphaHistory[index],0) end
    p.api.RestoreNative(); equal(p.root.alpha,.75); equal(p.env.QuestFrame.alpha,.75)
    equal(p.root.mouse,true); equal(p.sibling.mouse,false); equal(late.mouse,true); equal(late.keyboard,true)
    p.root.scripts.OnShow(); equal(notifications,2)
end)
test("arquivo confirmado compartilha prontidão em todos os tamanhos sem sondas adicionais",function()
    local n=core(); local r=renderer(n,true)
    n.FontAPI.Preload(); r.advance(.2); equal(#r.fontCalls,5)
    for _,pair in ipairs({{"heading","NotoSans-SemiBold"},{"winNav","NotoSans-Medium"},{"title","NotoSans-Bold"},{"body","NotoSans-Regular"},{"caption","NotoSans-Italic"}}) do
        local role,file=pair[1],pair[2]
        for _,size in ipairs({8,13.5,26,63}) do
            local before=#r.fontCalls
            equal(n.FontAPI.Prepare(role,size),true); equal(#r.fontCalls,before)
            local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
            local path,ready=n.FontAPI.Apply(object,role,size)
            equal(ready,true); equal(object.size,size); assert(path:find(file,1,true))
        end
        -- Só as vinte regiões reais (e as cinco do pré-carregamento), nunca sondas extras por tamanho.
    end
    equal(#r.fontCalls,25); r.drain(); equal(#r.timers,0)
end)

test("região sem confirmação no tamanho novo usa fallback e retoma sem reload",function()
    local n=core(); local r=renderer(n,true); local records={}
    n.DiagnosticAPI.Bind(function(record) records[#records+1]=record end)
    n.FontAPI.Preload(); r.advance(.2)
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local blocked=true
    r.fontBehavior=function(path,size,_,region)
        if region==object and path:find("NerdWow\\Fonts\\",1,true) and blocked then return {delay=30} end
    end
    local path,ready=n.FontAPI.Apply(object,"body",16)
    equal(path,"Fonts\\ARIALN.TTF"); equal(ready,true); equal(#records,1)
    r.advance(5.1) -- the old region job was terminal here, poisoning every Render.
    path,ready=n.FontAPI.Apply(object,"body",16)
    equal(path,"Fonts\\ARIALN.TTF"); equal(ready,true)
    blocked=false; r.advance(2)
    path,ready=n.FontAPI.Apply(object,"body",16)
    assert(path:find("NotoSans-Regular.ttf",1,true)); equal(ready,true); equal(#records,1)
    r.drain(); equal(#r.timers,0)
end)

test("retry de região tem orçamento finito e nova interação reinicia tentativa",function()
    local n=core(); local r=renderer(n,true)
    n.FontAPI.Preload(); r.advance(.2)
    local blocked=true
    r.rejectFont=function(path,size) return blocked and size==26 and path:find("NerdWow\\Fonts\\",1,true)~=nil end
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(n.FontAPI.Apply(object,"title",26),"Fonts\\FRIZQT__.TTF")
    r.drain(); equal(#r.timers,0)
    local before=#r.fontCalls
    for _=1,8 do equal(n.FontAPI.Apply(object,"title",26),"Fonts\\FRIZQT__.TTF") end
    equal(#r.fontCalls,before)
    blocked=false; n.FontAPI.Retry()
    assert(n.FontAPI.Apply(object,"title",26):find("NotoSans-Bold.ttf",1,true))
    equal(n.FontAPI.Prepare("title",48),true)
end)

test("sonda sem confirmação retenta automaticamente mantendo fallback até confirmar arquivo",function()
    local n=core(); local r=renderer(n,true); local blocked=true; local changes=0
    r.rejectFont=function(path) return blocked and path:find("NerdWow\\Fonts\\",1,true)~=nil end
    n.FontAPI.Watch(function() changes=changes+1 end)
    local object=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(select(2,n.FontAPI.Apply(object,"heading",26)),false)
    for _=1,51 do r.advance(.1) end
    equal(n.FontAPI.Apply(object,"heading",26),"Fonts\\FRIZQT__.TTF")
    blocked=false; r.drain()
    assert(changes>0); assert(n.FontAPI.Apply(object,"heading",26):find("NotoSans-SemiBold.ttf",1,true))
    equal(n.FontAPI.Prepare("heading",48),true); equal(#r.timers,0)
end)
test("EditBox recusa nil mas FontAPI fornece flags vazias nos widgets reais simulados",function()
    local n=core(); local r=renderer(n,true)
    local edit=r.env.CreateFrame("EditBox",nil,r.parent)
    local ok,err=pcall(edit.SetFont,edit,"Fonts\\ARIALN.TTF",26.6666667,nil)
    equal(ok,false); assert(err:find("bad argument #3",1,true))
    local label=r.parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    equal(label:SetFont("Fonts\\ARIALN.TTF",16,nil),true)
    n.FontAPI.Preload(); r.advance(.2)
    for _,object in ipairs({edit,label}) do
        local path,ready=n.FontAPI.Apply(object,"body",26.6666667)
        equal(ready,true); equal(path,object:GetFont()); equal(object.flags,"")
        assert(path:find("NotoSans-Regular.ttf",1,true)); equal(object.size,26.6666667)
    end
    r.drain(); equal(#r.timers,0)
end)

test("objeto nativo de emergência não altera global e falha de API sem fonte continua explícita",function()
    local n=core(); local r=renderer(n,true); local records={}
    n.DiagnosticAPI.Bind(function(record) records[#records+1]=record end)
    n.FontAPI.Preload(); r.advance(.2)
    local edit=r.env.CreateFrame("EditBox",nil,r.parent)
    r.rejectFont=function(_,_,_,object) return object==edit end
    local path,ready=n.FontAPI.Apply(edit,"body",16)
    equal(ready,true); equal(path,"Fonts\\FRIZQT__.TTF"); equal(edit.fontObject,r.env.GameFontNormal)
    equal(next(r.env.GameFontNormal),nil); equal(#records,1)
    assert(records[1].message:find("fontObjectSuccess=true; recovered=true",1,true))
    -- A broken native object API and no current font are a different failure.
    r.fontObjectError=true
    edit=r.env.CreateFrame("EditBox",nil,r.parent)
    local ok,fault=n.DiagnosticAPI.Try(n.FontAPI.Apply,edit,"body",16)
    equal(ok,false); assert(fault.message:find("native_font_object_error",1,true)); assert(fault.stack)
    r.drain()
end)
return {renderer=renderer,platform=platform,wire=wire}
