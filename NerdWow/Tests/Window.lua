-- Componente de janela da Identidade (Componentes-visuais.md): medidas de Interface/WindowLayout.lua e a moldura
-- de Integration/Window.lua (aro, cabeçalho, corpo, rodapé e efeitos do vidro no tema Nerdistórias).
local t=...
local test,equal=t.test,t.equal
local function near(a,b,tolerance) assert(math.abs(a-b)<=(tolerance or 1e-6),"esperado "..tostring(b)..", obtido "..tostring(a)) end

test("rolagem do kit: devolve o deslocamento de cada lista mesmo que a aba tenha mudado",function()
    local W=t.configuration.scene().n.Window
    local frame,offsets,tab={},{9,14},1
    W.TrackScroll(frame,"lista",function() return offsets[tab] end,function(value) offsets[tab]=value end,function()
        local saved={offsets[1],offsets[2]}
        return function() offsets=saved end
    end)
    local saved=W.RememberScroll()
    local scroll=W.ScrollControls(frame)[1]
    scroll.write(0); equal(scroll.read(),0)
    tab=2; scroll.write(0); equal(scroll.read(),0)
    for _,restore in ipairs(saved) do restore() end
    equal(scroll.read(),14)
    tab=1; equal(scroll.read(),9)
end)

test("leiaute da janela converte px CSS em unidades de UI e cabe nas três resoluções",function()
    local W=t.core().WindowLayout
    -- 1920×1080 é a tela do mockup: p = 1, uo = 19,2 px, u = max(1,15·uo, 32) = 32.
    local units=W.Units(1920,1080); near(units.p,1); near(units.uo,19.2); near(units.u,32)
    -- 3440×1440: p = 1,333; a página é larga, uo = 1080·3440/1440/100 = 25,8 px CSS.
    units=W.Units(3440,1440); near(units.p,1440/1080); near(units.uoCss,25.8); near(units.uCss,math.max(1.15*25.8,32))
    for _,size in ipairs({{1280,720},{1920,1080},{3440,1440},{1024,768}}) do
        local L=assert(W.Window(size[1],size[2]))
        assert(L.x>=0 and L.x+L.width<=size[1]+1e-6,"janela passa da largura em "..size[1])
        assert(L.top>=0 and L.top+L.height<=size[2]+1e-6,"janela passa da altura em "..size[2])
        near(L.x,(size[1]-L.width)/2,1e-6)
        assert(L.rim>0 and L.radius>L.innerRadius and L.nav>0 and L.search>0)
    end
    for _,bad in ipairs({0,-1,0/0,math.huge,"1920"}) do equal(W.Units(bad,1080),nil); equal(W.Window(1920,bad),nil) end
end)

local function frameScene(theme,width,height)
    local s=t.configuration.scene(); s.r.parent:SetSize(width or 1920,height or 1080)
    local n=s.n; local sizes=n.FontAPI.Scale(100)
    for _,role in ipairs(n.FontAPI.Roles()) do n.FontAPI.Prepare(role,sizes.body) end
    local root=s.r.env.CreateFrame("Frame",nil,s.r.env.UIParent); root:SetAllPoints(s.r.env.UIParent); root:Show()
    local closed=0
    local w=n.Window.New(root,{Settings=s.settings,Close=function() closed=closed+1 end,Error=function(fault) error(fault) end})
    local L=n.WindowLayout.Window(width or 1920,height or 1080)
    local resolved=n.DialogueThemes.Resolve(nil,nil,theme)
    local geometry=w.Render({layout=L,theme=resolved,sizes=sizes,type=n.Window.Kit.Typesetter(function() return sizes end),
        title="NerdWow",subtitle="Configurações",slotWidth=L.search,slotHeight=40,footHeight=60})
    return s,w,geometry,function() return closed end,L
end

test("fosco acompanha o perfil ao vivo e mantém a geometria e o aro em todas as proporções",function()
    for _,size in ipairs({{1280,720},{1920,1080},{3440,1440}}) do
        local s,w,g,_,L=frameScene("nerdistorias",size[1],size[2])
        w.Show()
        local p=w.Parts()
        local frost=p.frost
        local width,height=frost:GetWidth(),frost:GetHeight()
        local point=frost.points[1]
        near(width,g.innerWidth-2*L.innerRadius); near(height,g.innerHeight)
        equal(frost.texture,s.n.BookArt.glassFrost.path)
        assert(s.settings.Set("glassFrost","light")); local light=frost.tint[4]
        assert(s.settings.Set("glassFrost","strong")); assert(frost.tint[4]>light and light>0)
        equal(p.band[1]:IsShown(),true)
        assert(s.settings.Set("glassOpacity",0)); equal(frost:IsShown(),false)
        assert(s.settings.Set("glassOpacity",100)); equal(frost:IsShown(),true)
        assert(s.settings.Set("glassFrost","off")); equal(frost:IsShown(),false)
        equal(frost.points[1],point); near(frost:GetWidth(),width); near(frost:GetHeight(),height)
        s.combat=true
        local clock=p.stars[1][1]:GetWidth()
        p.frame.scripts.OnUpdate(p.frame,.1)
        near(p.stars[1][1]:GetWidth(),clock)
    end
    for _,key in ipairs(t.core().DialogueThemes.ORDER) do
        if key~="nerdistorias" then
            local s,w=frameScene(key); w.Show()
            assert(s.settings.Set("glassFrost","strong")); equal(w.Parts().frost:IsShown(),false)
        end
    end
end)

test("moldura entrega cabeçalho corpo e rodapé encaixados e o × fecha",function()
    for _,theme in ipairs(t.core().DialogueThemes.ORDER) do
        local s,w,g,closed,L=frameScene(theme)
        near(g.footTop+60,g.innerHeight,1e-6); assert(g.bodyTop>=g.headHeight and g.bodyHeight>0 and g.bodyTop+g.bodyHeight<=g.footTop+1e-6)
        near(g.innerWidth,L.width-2*L.rim,1e-6)
        local parts=w.Parts(); equal(parts.glass,theme=="nerdistorias")
        -- Brasão largo só no Nerdistórias, com máscara de brilho cobrindo a textura inteira (recorte v).
        if theme=="nerdistorias" then
            local art=s.n.BookArt.crestNerdistorias
            local mask=parts.sheenMask; equal(mask.texture,art.path)
            near(mask.height*art.v,parts.crest.height,1e-6); near(mask.width*art.u,parts.crest.width,1e-6)
        end
        local close=parts.close
        local label=close.label
        local T=s.n.DialogueThemes
        local palette=T.Resolve(nil,nil,theme)
        local function checkClose(expected)
            local r,g,b,a=label:GetTextColor()
            local color=string.format("%02x%02x%02x",math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5))
            equal(color,expected)
            equal(a,1); equal(label:GetAlpha(),1)
            assert(T.Contrast(color,label.nerdContrastBg)>=T.CONTRAST_MIN,theme..": ×")
        end
        checkClose(palette.inkClose)
        close.scripts.OnEnter(close); checkClose(palette.inkCloseHover)
        close.scripts.OnLeave(close); checkClose(palette.inkClose)
        close.scripts.OnClick(close); equal(closed(),1)
    end
end)

test("efeitos do vidro andam só visíveis e param com reduzir movimento ou em outro tema",function()
    local s,w=frameScene("nerdistorias"); local parts=w.Parts()
    w.Show(); w.SetMotion(true,true); equal(w.Parts().animated,true)
    local frame=parts.frame; for _=1,90 do frame.scripts.OnUpdate(frame,1/30) end
    local flying=0; for _,dot in ipairs(parts.dust) do if dot.texture.shown then flying=flying+1 end end; assert(flying>0,"pó de fada parado")
    -- Fora da tela: OnHide desliga o OnUpdate e recolhe o pó.
    w.Hide(); equal(frame.scripts.OnUpdate,nil)
    for _,dot in ipairs(parts.dust) do equal(dot.texture.shown,false) end
    w.Show(); equal(w.Parts().animated,true)
    -- Reduzir movimento (Animações desligada): sem OnUpdate e sem pó.
    w.SetMotion(false,true); equal(w.Parts().animated,false)
    for _,dot in ipairs(parts.dust) do equal(dot.texture.shown,false) end
    -- Pó de fada desligado com movimento: a borda gira, o pó não aparece.
    w.SetMotion(true,false); equal(w.Parts().animated,true)
    for _=1,60 do frame.scripts.OnUpdate(frame,1/30) end
    for _,dot in ipairs(parts.dust) do equal(dot.texture.shown,false) end
    -- Temas opacos não animam.
    local _,opaque=frameScene("horde"); opaque.Show(); opaque.SetMotion(true,true); equal(opaque.Parts().animated,false)
    equal(#s.records,0)
end)

-- 0.46.1: o isolamento dos prints só deixa transparentes as raízes das outras janelas e devolve o alfa.
-- 0.53.0: a bolsa de pergaminho saiu; a aba Bolsas é a janela Bolsas e profissões (peça accountItems), uma janela da
-- conta como as outras, e nada registra o UIParent como camada.
test("isolamento dos prints preserva interface fixa, janela testada e devolve as outras janelas",function()
    local s=t.configuration.scene(); s.r.parent:SetSize(1920,1080)
    local n,env=s.n,s.r.env
    local W=n.Window
    local function root()
        local frame=env.CreateFrame("Frame",nil,env.UIParent); frame:SetAllPoints(env.UIParent); frame:Show(); return frame
    end
    local function window(piece)
        local r=root()
        return r,W.New(r,{Piece=piece,Settings=s.settings,Close=function() end,Error=function(fault) error(fault) end})
    end
    local qlogRoot,qlog=window("qlog"); qlog.Show()
    local ecoRoot,eco=window("economy"); eco.Show()
    local closedRoot,closed=window("mounts"); closedRoot:Hide()
    local bagRoot,bag=window("accountItems"); bag.Show()
    equal(W.bag,nil)
    -- Interface fixa: cantos, olho, minimapa, notificações e bloco central.
    local fixed={}
    for _,name in ipairs({"cantos","olho","minimapa","notificacoes","bloco"}) do fixed[name]=root() end
    eco.Parts().frame:SetAlpha(1)
    local target=eco.Parts().frame
    local current,session=W.Isolate(target)
    equal(current,eco)
    equal(env.UIParent.shown,true); equal(env.UIParent:GetAlpha(),1)
    for name,frame in pairs(fixed) do equal(frame.shown,true,name); equal(frame:GetAlpha(),1,name) end
    equal(ecoRoot:GetAlpha(),1); equal(ecoRoot.shown,true)
    equal(qlogRoot:GetAlpha(),0); equal(qlogRoot.shown,true)
    equal(bagRoot:GetAlpha(),0); equal(bagRoot.shown,true)
    equal(closedRoot:GetAlpha(),1); equal(closedRoot.shown,false)
    assert(W.Alone(target))
    W.Release(session)
    equal(qlogRoot:GetAlpha(),1); equal(bagRoot:GetAlpha(),1); equal(W.Alone(target),false)
    -- A janela Bolsas e profissões como peça testada fica intacta; as outras saem da frente.
    local _,again=W.Isolate(bag.Parts().frame)
    equal(bagRoot:GetAlpha(),1); equal(qlogRoot:GetAlpha(),0); equal(ecoRoot:GetAlpha(),0)
    W.Release(again); equal(ecoRoot:GetAlpha(),1)
end)

-- 0.56.2: o autoteste mede as janelas no tamanho e na posição padrão. A camada padrão tira só x, y, w e h das janelas do
-- kit; escala, opacidade e visibilidade, e as outras peças, ficam; a camada original não muda.
test("camada padrão das janelas tira posição e tamanho só das janelas do kit",function()
    local s=t.configuration.scene()
    local W=s.n.Window
    local layout={qlog={x=-5,y=2,w=120,h=70,scale=1.1},accountItems={w=190,h=78},quest={x=-41,y=1.5},bag={x=2,y=-2,alpha=.8}}
    local default=W.DefaultLayout(layout)
    equal(default.qlog.x,nil); equal(default.qlog.w,nil); equal(default.qlog.scale,1.1)
    equal(default.accountItems,nil,"entrada só com tamanho some")
    equal(default.quest.x,-41); equal(default.bag.alpha,.8)
    equal(layout.qlog.w,120,"a camada original fica intacta"); equal(layout.accountItems.h,78)
    local empty=W.DefaultLayout(nil)
    equal(next(empty),nil)
end)
