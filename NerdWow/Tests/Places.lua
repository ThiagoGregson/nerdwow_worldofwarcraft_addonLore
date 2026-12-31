-- Lugar, ordem de frente e teclado das janelas (ADR-020, 31/12/2026). O chat do jogo e as barras não mudam o lugar de
-- menu nem de janela; a janela aberta ou clicada por último fica na frente; nenhuma janela chama função bloqueada em luta.
local t=...
local test,equal=t.test,t.equal
local SCREENS={{1280,720},{1920,1080},{3440,1440}}
-- Chat do jogo em frações da tela: esquerda, base, direita e topo.
local CHATS={
    {"estreito à esquerda",.016,.074,.16,.4},{"padrão",.016,.074,.346,.606},{"largo à esquerda",0,.03,.62,.7},
    {"à direita",.6,.05,.99,.6},{"no meio",.3,.2,.7,.8},{"tela inteira",0,0,1,1},
}
local BARS={"MainActionBar","MainMenuBar","MultiBarBottomLeft","MultiBarBottomRight","StatusTrackingBarManager"}
local function rectangle(s,left,bottom,right,top)
    local parent=s.r.parent
    local w,h=parent:GetWidth(),parent:GetHeight()
    local yes=function() return true end
    return {GetLeft=function() return left*w end,GetRight=function() return right*w end,GetBottom=function() return bottom*h end,
        GetTop=function() return top*h end,GetWidth=function() return (right-left)*w end,GetHeight=function() return (top-bottom)*h end,
        GetEffectiveScale=function() return parent:GetEffectiveScale() end,IsShown=yes,IsVisible=yes}
end
local function chat(s,c)
    local env=s.r.env
    env.ChatFrame1=c and rectangle(s,c[2],c[3],c[4],c[5]) or nil
    env.ChatFrame1EditBox=c and rectangle(s,c[2],math.max(0,c[3]-.03),c[4],c[3]) or nil
    env.GeneralDockManager=c and rectangle(s,c[2],c[5],c[4],math.min(1,c[5]+.02)) or nil
end
local function bars(s,top)
    for _,name in ipairs(BARS) do s.r.env[name]=top and rectangle(s,.2,0,.8,top) or nil end
end
local function where(frame,label)
    local p=assert(frame and frame.points and frame.points[1],label.." sem lugar")
    return string.format("%s,%s %.3f,%.3f %.3fx%.3f @%.4f",tostring(p[1]),tostring(p[3]),p[4] or 0,p[5] or 0,
        frame.width or 0,frame.height or 0,frame.scale or 1)
end
local function scene(width,height)
    local s,collections=t.configuration.mountScene(width,height)
    s.n.BagsWindowUI.UseFixture(s.n.SelfTestFixtures.Bags())
    s.n.EconomyUI.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    s.n.EconomyUI.UseFixture(s.n.SelfTestFixtures.Economy())
    local env,options=s.r.env,{Pieces=function() return s.profiles.Pieces() end}
    for _,path in ipairs({"QuestRegister","QuestStories","QuestWindow","ProfessionWindow","BankOrganizer","BankOrganizerWindow"}) do
        t.loadModule("Integration/"..path..".lua",s.n,env)
    end
    env.IsShiftKeyDown=function() return false end; env.IsAltKeyDown=env.IsShiftKeyDown
    s.n.QuestWindow.Initialize(s.settings,options); s.n.QuestWindow.UseFixture(s.n.QuestRegister.Fixture())
    s.n.ProfessionWindow.Initialize(s.settings,options)
    s.n.ProfessionWindow.UseFixture(s.n.SelfTestFixtures.ProfessionOverview("muitos"))
    s.n.BankOrganizerAPI.Initialize({Settings=s.settings})
    s.n.BankOrganizerWindow.Initialize(s.settings,options)
    s.n.BankOrganizerAPI.UseSampleForTest(s.n.SelfTestFixtures.OrganizeSample())
    assert(s.n.BankOrganizerAPI.MakePlan("warband","organize"))
    local function plain(name,ui)
        return {name=name,toggle=function(on) return ui.Toggle(on) end,surface=function() return ui.Surface() end}
    end
    s.list={
        {name="Bolsas e profissões",toggle=function(on) return s.items.Toggle(on) end,surface=function() return s.n.BagsWindowUI.Surface() end},
        {name="Coleções",toggle=function(on) return collections.Toggle(on) end,surface=function() return collections.Surface() end},
        {name="Economia",toggle=function(on) return s.n.EconomyUI.Toggle(on) end,surface=function() return s.n.EconomyUI.Surface() end},
        {name="Configurações",toggle=function(on)
            if on then return s.n.ConfigurationUI.Open() end
            s.n.ConfigurationUI.Close()
        end,surface=function()
            local view=s.n.ConfigurationUI.View()
            return view and {root=view.Surface(),frame=view.Parts().frame}
        end},
        plain("Missões",s.n.QuestWindow),plain("Visão de profissões",s.n.ProfessionWindow),plain("Organizador",s.n.BankOrganizerWindow),
    }
    return s
end
local function regen(s,on)
    if not on then s.combat=false end
    for _,f in ipairs(s.r.frames) do
        local name=on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED"
        if f.events and f.events[name] and f.scripts.OnEvent then f.scripts.OnEvent(f,name) end
    end
    if on then s.combat=true end
end

test("lugar previsto: menu, contexto, Sobre e janelas iguais com o chat e as barras em qualquer posição",function()
    for _,size in ipairs(SCREENS) do
        for _,side in ipairs({"left","right"}) do
            local s=scene(size[1],size[2])
            if side=="right" then
                assert(s.settings.Apply({cornerLeft1="bags",cornerLeft2="none",cornerLeft3="none",cornerRight1="menu",cornerRight2="about"}))
            end
            local function read()
                s.ui.Apply()
                local got={}
                got.canto=where(s.ui.Surface()[side],"canto")
                local corner=s.box(s.ui.Surface()[side])
                local function beside(frame,anchor,label)
                    local r=s.box(frame)
                    local edge=side=="left" and r.left-anchor.left or r.left+r.width-anchor.left-anchor.width
                    assert(math.abs(edge)<.01,string.format("%s deslocado %.1f em %d, %s",label,edge,size[1],side))
                    assert(r.top+r.height<=anchor.top+.01 and anchor.top-r.top-r.height<24,label.." longe do botão em "..size[1])
                    got[label]=where(frame,label)
                end
                s.ui.OpenMenu(); beside(s.ui.Surface().menu,corner,"menu do jogo"); s.ui.Key("ESCAPE")
                local buttons=s.ui.Surface().buttons
                local about=buttons.about
                equal(about.cornerSide,side)
                about.scripts.OnClick(about,"LeftButton"); beside(s.ui.Surface().aboutWindow.Parts().frame,corner,"Sobre")
                about.scripts.OnClick(about,"LeftButton")
                local bags=s.ui.Surface().buttons.bags
                bags.scripts.OnClick(bags,"RightButton"); got.contexto=where(s.ui.Surface().context,"contexto"); s.ui.Key("ESCAPE")
                for _,item in ipairs(s.list) do
                    assert(item.toggle(true)~=false,item.name.." não abriu")
                    got[item.name]=where(item.surface().frame,item.name)
                    item.toggle(false)
                end
                return got
            end
            local expected=read()
            for _,c in ipairs(CHATS) do
                for _,top in ipairs({false,.12,.35}) do
                    chat(s,c); bars(s,top)
                    for label,value in pairs(read()) do
                        equal(value,expected[label],string.format("%s mudou com o chat %s e as barras em %s, tela %d, canto %s",
                            label,c[1],tostring(top),size[1],side))
                    end
                end
            end
            equal(#s.r.blocked,0)
        end
    end
end)

test("lugar previsto: a posição que o jogador salvou vale na tela inteira, por cima do chat",function()
    for _,size in ipairs(SCREENS) do
        local s=scene(size[1],size[2])
        local P=s.n.Pieces
        local w,h=s.r.parent:GetWidth(),s.r.parent:GetHeight()
        local general={scale=s.settings.Read("interfaceScale"),alpha=s.settings.Read("pieceAlpha")}
        local type=s.n.FontAPI.Scale(100)
        for _,id in ipairs({"accountItems","mounts","economy","qlog","professionOverview","bankOrganizer"}) do
            for _,target in ipairs({{0,0},{w*.1,h*.2},{w,h}}) do
                local layer=assert(P.MoveTo(id,w,h,type,{},general,target[1],target[2]))
                chat(s,nil); local before=P.Place(id,w,h,type,layer,general)
                chat(s,CHATS[3]); local placed=P.Place(id,w,h,type,layer,general)
                equal(placed.left,before.left); equal(placed.top,before.top); equal(placed.width,before.width)
                local left,top=math.min(target[1],w-placed.width),math.min(target[2],h-placed.height)
                assert(math.abs(placed.left-left)<.6 and math.abs(placed.top-top)<.6,
                    string.format("%s em %d: solta em %.1f,%.1f e desenhada em %.1f,%.1f",id,size[1],left,top,placed.left,placed.top))
            end
        end
    end
end)

test("ordem de frente: a janela aberta ou clicada por último fica na frente, também durante a luta",function()
    local s
    local target
    local base=t.configuration.cornersScene
    t.configuration.cornersScene=function(...)
        local made=base(...); made.r.env.GetMouseFoci=function() return {target} end; return made
    end
    local ok,fault=pcall(function() s=scene(1920,1080) end)
    t.configuration.cornersScene=base
    assert(ok,fault)
    local function root(i) return s.list[i].surface().root end
    local function top(i,label)
        for k=1,#s.list do
            if k~=i and root(k):IsShown() then
                assert(root(i):GetFrameLevel()>root(k):GetFrameLevel(),label..": "..s.list[k].name.." cobre "..s.list[i].name)
            end
            equal(root(k):GetFrameStrata(),"HIGH",s.list[k].name)
        end
    end
    for i=1,#s.list do assert(s.list[i].toggle(true)~=false) end
    top(#s.list,"abrir"); equal(root(4).mouse,false,"Configurações não cobre as outras janelas")
    local function click(i)
        target=s.list[i].surface().frame
        for _,f in ipairs(s.r.frames) do
            if f.events and f.events.GLOBAL_MOUSE_DOWN and f.scripts.OnEvent then f.scripts.OnEvent(f,"GLOBAL_MOUSE_DOWN","LeftButton") end
        end
    end
    click(2); top(2,"clicar"); click(1); top(1,"clicar")
    -- Janela com botão seguro: na luta fica onde está, e as outras passam por cima. No fim da luta a ordem se acerta.
    root(1).protected=true
    local level=root(1):GetFrameLevel()
    local set=root(1).SetFrameLevel
    root(1).SetFrameLevel=function(self,value) assert(not s.combat,"nível mudado em combate"); set(self,value) end
    regen(s,true)
    click(3); top(3,"clicar na luta"); equal(root(1):GetFrameLevel(),level)
    click(1); equal(root(1):GetFrameLevel(),level)
    regen(s,false); top(1,"fim da luta")
    -- Notificações temporárias e menus continuam acima da pilha.
    equal(s.nui.Surface().root:GetFrameStrata(),"TOOLTIP")
    s.ui.OpenMenu(); equal(s.ui.Surface().menu:GetFrameStrata(),"DIALOG")
end)

test("combate: nenhuma janela chama função bloqueada ao abrir, fechar, usar teclas, entrar ou sair da luta",function()
    local s=scene(1920,1080)
    local records=#s.records
    local function keys(root)
        for _,key in ipairs({"DOWN","TAB","A","ESCAPE"}) do
            if root.scripts.OnKeyDown then root.scripts.OnKeyDown(root,key) end
            if root.scripts.OnKeyUp then root.scripts.OnKeyUp(root,key) end
        end
    end
    for _,item in ipairs(s.list) do
        assert(item.toggle(true)~=false,item.name)
        local root=item.surface().root
        equal(root.keyboard,true,item.name.." sem teclado fora da luta")
        regen(s,true)
        equal(root:IsShown(),true,item.name.." fechou no começo da luta")
        equal(root.keyboard,false,item.name.." com teclado na luta"); equal(root.propagate,true,item.name.." reteve a tecla")
        regen(s,false)
        equal(root.keyboard,true,item.name.." sem teclado depois da luta"); equal(root.propagate,true)
        regen(s,true); keys(root); item.toggle(false); item.toggle(true); item.toggle(false)
        regen(s,false)
        equal(#s.r.blocked,0,item.name.." chamou função bloqueada")
    end
    -- Configurações abre e fecha durante a luta, com o mouse; o teclado volta no fim se ela ainda estiver aberta.
    local C=s.n.ConfigurationUI
    regen(s,true)
    equal(C.Open(),true); equal(C.IsOpen(),true); equal(C.Surface().keyboard,false)
    C.Close(); equal(C.IsOpen(),false)
    equal(C.Open(),true)
    regen(s,false); equal(C.Surface().keyboard,true)
    C.Close(); equal(C.Surface().keyboard,false)
    regen(s,true); regen(s,false); equal(C.Surface().keyboard,false,"janela fechada com teclado")
    equal(#s.r.blocked,0); equal(#s.records,records,s.records[#s.records] and t.serialize and t.serialize(s.records[#s.records]))
end)

test("combate: só o ajudante comum e os quadros já protegidos chamam SetPropagateKeyboardInput",function()
    -- Uma janela nova que chame a função direto precisa passar por Window.Keyboard e Window.PassKey.
    local allowed={["Integration/Window.lua"]=true,["Integration/ConversationView.lua"]=true,["Integration/Corners.lua"]=true,
        ["Integration/EditMode.lua"]=true,["Integration/Notifications.lua"]=true,["Integration/SelfTest.lua"]=true}
    for path,source in pairs(t.sources) do
        if type(source)=="string" and path:match("%.lua$") and not path:match("^Tests/") and not allowed[path] then
            assert(not source:find("[:%.]SetPropagateKeyboardInput"),path.." chama SetPropagateKeyboardInput direto")
        end
    end
end)
