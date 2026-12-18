-- Camada offline da validação visual: executa o renderizador real sobre a superfície simulada,
-- resolve as âncoras gravadas em retângulos de UIParent e aplica Diagnostics/Layout.lua, as
-- mesmas regras do autoteste no cliente. Métricas de fonte da simulação são aproximadas
-- (largura média medida na Noto Sans: 0,53 em no negrito e seminegrito, 0,50 no regular, 0,47 no
-- itálico e 0,45 nas nativas; linha de 1,4 em):
-- a margem de LayoutCheck (0,5 unidade ou 1% da caixa) só absorve arredondamento. A confirmação
-- exata da largura e do truncamento fica com /nerdwow autoteste no cliente (camada 3).
local t=...
local test,core,equal=t.test,t.core,t.equal
local SCREENS={{1280,720},{1920,1080},{3440,1440}}
local PERCENTS={80,100,140}
-- Temas (0.22.0): toda combinação roda no Nerdistórias, único tema aprovado e padrão, e num dos seis que aguardam
-- revisão, em rodízio; nove combinações por cena cobrem os seis (Neutro, Quel'Thalas, Aliança, Horda, Druida e
-- Caçador), que ficam só na geometria até serem revistos.
local APPROVED,PENDING="nerdistorias",{"neutral","quelthalas","alliance","horde","druid","hunter"}
local CONTROLS={Button="botão",CheckButton="botão",EditBox="campo",Slider="controle",ItemButton="item"}
-- Defeitos já conhecidos e registrados em Ambiente-e-Validação.md ("Defeitos encontrados pela
-- camada offline"). Chave: cena|verificação|região. Só estes não reprovam a suíte; qualquer
-- falha nova reprova; uma chave que deixa de se reproduzir também. D1 a D4 saíram daqui com a
-- correção; D5 (HUD com a bolsa desligada) foi decidido e é coberto em Tests/Cinematic.lua.
local KNOWN={}

local function ratio(width,height) return core().SelfTest.Ratio(width,height) end

-- Retângulos em unidades do UIParent (origem embaixo à esquerda), seguindo âncoras, escala e rolagem.
local function resolver(r)
    local W,H=r.parent:GetWidth(),r.parent:GetHeight()
    local cache={}
    local function scaleOf(object)
        local k=1
        while object and object.kind~="UIParent" do k=k*(object.scale or 1); object=object.parent end
        return k
    end
    local function ax(point,b)
        if point:find("LEFT",1,true) then return b.left elseif point:find("RIGHT",1,true) then return b.left+b.width end
        return b.left+b.width/2
    end
    local function ay(point,b)
        if point:find("TOP",1,true) then return b.bottom+b.height elseif point:find("BOTTOM",1,true) then return b.bottom end
        return b.bottom+b.height/2
    end
    local rect
    local function size(object,k,axis)
        local explicit=axis=="w" and object.width or object.height
        if explicit then return explicit*k end
        if object.kind=="ItemButton" then return 37*k end
        if object.kind=="FontString" then
            if axis=="w" then return object:GetUnboundedStringWidth()*k end
            return (object.wrap==false and (object.size or 12)*1.4 or object:GetStringHeight())*k
        end
        return (axis=="w" and object:GetWidth() or object:GetHeight())*k
    end
    rect=function(object)
        if cache[object] then return cache[object] end
        local value
        if object.kind=="UIParent" then value={left=0,bottom=0,width=W,height=H}
        elseif object.all then local b=rect(object.all); value={left=b.left,bottom=b.bottom,width=b.width,height=b.height}
        elseif object.parent and object.parent.kind=="ScrollFrame" and object.parent.child==object then
            local b,k=rect(object.parent),scaleOf(object)
            local w,h=(object.width or object.parent:GetWidth())*k,(object.height or 0)*k
            local top=b.bottom+b.height+(object.parent.scroll or 0)*scaleOf(object.parent)
            value={left=b.left,bottom=top-h,width=w,height=h}
        else
            local k=scaleOf(object)
            local L,R,T,B,CX,CY
            for _,p in ipairs(object.points or {}) do
                local point,target,relative,x,y=p[1],object.parent,p[1],p[2],p[3]
                if type(p[2])=="table" then target,relative,x,y=p[2],type(p[3])=="string" and p[3] or p[1],p[4],p[5] end
                local b=rect(target)
                local px,py=ax(relative,b)+(tonumber(x) or 0)*k,ay(relative,b)+(tonumber(y) or 0)*k
                if point:find("LEFT",1,true) then L=px elseif point:find("RIGHT",1,true) then R=px else CX=px end
                if point:find("TOP",1,true) then T=py elseif point:find("BOTTOM",1,true) then B=py else CY=py end
            end
            local w=(L and R) and R-L or size(object,k,"w")
            local h=(T and B) and T-B or size(object,k,"h")
            local parent=rect(object.parent)
            local left=L or (R and R-w) or (CX and CX-w/2) or parent.left
            local bottom=B or (T and T-h) or (CY and CY-h/2) or parent.bottom+parent.height-h
            value={left=left,bottom=bottom,width=w,height=h,explicitHeight=(T and B) or object.height~=nil}
        end
        cache[object]=value
        return value
    end
    return rect,scaleOf
end

-- Registros no formato de LayoutCheck.Evaluate para tudo o que descende de root.
-- windowParts (0.23.1): { [frame] = "cabeçalho" | "corpo" | "rodapé" } da moldura da Identidade (LayoutCheck.WindowParts).
local function collect(r,root,paper,Layout,windowParts)
    local rect,scaleOf=resolver(r)
    local records={}
    local function chain(object)
        local alpha,clip,inPaper,inControl,inside=object.alpha or 1,nil,object==paper,false,object==root
        local part,scrolled
        local ancestor=object.parent
        if not object.shown then return nil end
        while ancestor and ancestor.kind~="UIParent" do
            if not ancestor.shown then return nil end
            alpha=alpha*(ancestor.alpha or 1)
            if windowParts and windowParts[ancestor] and not part then part=windowParts[ancestor] end
            if ancestor.kind=="ScrollFrame" and not part then scrolled=true end
            if ancestor.kind=="ScrollFrame" or ancestor.clips then
                local b=rect(ancestor)
                clip=clip and Layout.Intersect(clip,b) or (not clip and b) or nil
                -- Todo recortado: numa rolagem não aparece; na parte da janela é texto escondido pela borda (window_overflow).
                if not clip then
                    if scrolled or not part then return nil end
                    clip={left=0,bottom=0,width=0,height=0}
                end
            end
            if ancestor==paper then inPaper=true end
            if ancestor==root then inside=true end
            if CONTROLS[ancestor.kind] then inControl=true end
            ancestor=ancestor.parent
        end
        if not inside or alpha<=.01 then return nil end
        return {clip=clip,paper=inPaper,control=inControl,part=part,scrolled=scrolled}
    end
    local captions={}
    for _,region in ipairs(r.regions) do
        if region.kind=="FontString" and region.text and region.text~="" and not captions[region.parent] then captions[region.parent]=region.text end
    end
    for _,frame in ipairs(r.frames) do
        if CONTROLS[frame.kind] then
            local state=chain(frame)
            if state then
                records[#records+1]={name=Layout.Label(CONTROLS[frame.kind],captions[frame]),kind="control",rect=rect(frame),clip=state.clip,paper=state.paper}
            end
        end
    end
    for _,region in ipairs(r.regions) do
        local state=(region.kind=="FontString" or region.kind=="Texture") and chain(region)
        if state and region.kind=="FontString" and region.text and region.text~="" then
            local box,k=rect(region),scaleOf(region.parent)
            local natural=region:GetUnboundedStringWidth()*k
            local truncated=region.wrap~=false and box.explicitHeight and region:GetStringHeight()*k>box.height+Layout.Margin(box.height)
            local tall=(region.wrap==false and (region.size or 12)*1.4 or region:GetStringHeight())*k
            records[#records+1]={name=Layout.Label("texto",region.text),kind="text",rect=box,clip=state.clip,paper=state.paper,
                ink=Layout.Ink(box,natural,tall,region.justifyH,region.justifyV),
                natural=natural,wrap=region.wrap~=false,truncated=truncated or false,part=state.part,scrolled=state.scrolled}
        elseif state and region.kind=="Texture" and not state.control then
            records[#records+1]={name="textura",kind="decor",rect=rect(region),clip=state.clip,paper=state.paper}
        end
    end
    return records,rect
end

local function settle(root)
    for _=1,240 do
        local update=root and root.scripts.OnUpdate
        if not update then return end
        update(root,1/30)
    end
end

-- Cenas: abrem o renderizador real em uma tela e tamanho de texto e devolvem raiz e pergaminho.
local scenes={
    {id="conversa",open=function(width,height,percent,theme)
        local s=t.parchment.conversationScene(); s.r.parent:SetSize(width,height)
        local input=assert(s.n.Conversation.Build(s.source)); s.n.Conversation.Configure(input,{textSize=percent,themeAuto=false,theme=theme})
        assert(s.view.Show(input)); s.view.Complete()
        local surface=s.n.ConversationView.Surface(); settle(surface.root)
        return s,surface.root,nil
    end},
}
for _,moment in ipairs({"OFFER","PROGRESS","COMPLETE"}) do
    scenes[#scenes+1]={id="missao_"..({OFFER="oferta",PROGRESS="progresso",COMPLETE="conclusao"})[moment],open=function(width,height,percent,theme)
        local s=t.parchment.scene(moment); s.preferences={textSize=percent,themeAuto=false,theme=theme}; s.completable=moment=="PROGRESS"
        s.r.parent:SetSize(width,height)
        s.c.Refresh(); s.c.Complete()
        local surface=s.n.ConversationView.Surface(); settle(surface.root)
        assert(surface.paper,"pergaminho da missão")
        return s,surface.root,surface.paper
    end}
end
-- Bolsas da Blizzard abertas com a bolsa desligada, pela regra de ContainerFrame.lua 12.1.5: canto
-- inferior direito, x = largura das barras da direita + 10, y = 85; bolsa combinada de 10 colunas
-- (10·37 + 9·5 + 15 = 430 de largura) na escala 1. Variante: duas barras verticais (2·45) e bolsas
-- separadas em duas colunas de 178 com 11 entre elas.
local NATIVE_BAGS={
    vendedor=function(width) return {left=width-10-430,bottom=85,width=430,height=238} end,
    vendedor_barras=function(width) local right=width-10-90; return {left=right-178*2-11,bottom=85,width=178*2+11,height=420} end,
}
for _,spec in ipairs({{"vendedor",true},{"vendedor_barras",true},{"bolsa_vendedor",false}}) do
    scenes[#scenes+1]={id=spec[1],open=function(width,height,percent,theme)
        local s=t.merchant.shop(percent,nil,theme); s.nativeBags=spec[2]; s.r.parent:SetSize(width,height)
        s.nativeBounds=NATIVE_BAGS[spec[1]] and NATIVE_BAGS[spec[1]](width) or nil
        s.open()
        assert(s.reports==0,"vendedor sem falha de apresentação")
        local surface=s.n.ConversationView.Surface(); settle(surface.root)
        return s,surface.root,surface.paper
    end}
end
scenes[#scenes+1]={id="bolsa",open=function(width,height,percent,theme)
    -- A bolsa lê o tamanho salvo, que vai de 85 a 130 desde a 0.19.0: 80 e 140 viram os limites.
    local s=t.merchant.soloBag(math.max(85,math.min(130,percent)),theme); s.r.parent:SetSize(width,height)
    s.fire("PLAYER_ENTERING_WORLD")
    local input=s.r.env[s.bindings.B[1]]; input.scripts.OnClick(input,s.bindings.B[2]); s.r.drain()
    local surface=s.n.BagWindow.Surface()
    assert(surface and surface.shown,"bolsa sozinha aberta")
    return s,surface.root,surface.root
end}

-- Livro de Configurações na janela da Tela 2 (Geral, um capítulo "em breve", Temas e Perfis), a moldura sozinha
-- (componente de janela) e o modo de edição. O tamanho salvo vai de 85 a 130: 80 e 140 viram os limites, como na bolsa.
local function bookScene(chapter)
    return function(width,height,percent,theme)
        local s=t.configuration.scene(); s.r.parent:SetSize(width,height)
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        local root=s.open(); if chapter then s.select(chapter) end; settle(root)
        local parts=s.n.ConfigurationUI.View().Parts()
        return s,root,nil,parts.theme,parts.window
    end
end
scenes[#scenes+1]={id="livro_geral",open=bookScene(nil),sliders={"interfaceScale","textSize","pieceAlpha"}}
scenes[#scenes+1]={id="livro_em_breve",open=bookScene("Personagem e alvo")}
scenes[#scenes+1]={id="livro_temas",open=bookScene("Temas")}
scenes[#scenes+1]={id="livro_perfis",open=bookScene("Perfis")}
-- Componente de janela (Integration/Window.lua) sem conteúdo: cabeçalho com brasão, título, subtítulo, área da
-- busca e "×", corpo e rodapé, como outra tela que reutilize a moldura o receberia.
scenes[#scenes+1]={id="janela",open=function(width,height,percent,theme)
    local s=t.configuration.scene(); s.r.parent:SetSize(width,height)
    local n=s.n; local sizes=n.FontAPI.Scale(percent)
    for _,role in ipairs(n.FontAPI.Roles()) do n.FontAPI.Prepare(role,sizes.body) end
    local root=s.r.env.CreateFrame("Frame",nil,s.r.env.UIParent); root:SetAllPoints(s.r.env.UIParent); root:Show()
    local w=n.Window.New(root,{Close=function() end,Error=function(fault) error(fault) end})
    local resolved=n.DialogueThemes.Resolve(nil,nil,theme)
    local L=assert(n.WindowLayout.Window(width,height))
    local geometry=w.Render({layout=L,theme=resolved,sizes=sizes,type=n.Window.Kit.Typesetter(function() return sizes end),
        title="NerdWow",subtitle="Componente de janela da Identidade",slotWidth=L.search,slotHeight=2*sizes.winSearch,footHeight=3*L.u})
    assert(geometry.bodyHeight>0 and geometry.innerWidth>0,"janela sem corpo")
    w.Show(); w.SetMotion(true,true)
    local frame=w.Parts().frame; if frame.scripts.OnUpdate then for _=1,30 do frame.scripts.OnUpdate(frame,1/30) end end
    return s,root,nil,resolved.key,w.Parts()
end}
scenes[#scenes+1]={id="edicao",open=function(width,height,percent,theme)
    local s=t.configuration.scene(); s.r.parent:SetSize(width,height)
    assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
    assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
    assert(s.n.EditMode.Open(true)); local surface=s.n.EditMode.Surface()
    return s,surface.root,nil,surface.theme
end}
-- 0.23.0: cantos (com o olho do Localizador na fila), menu do jogo, menu de contexto e janela Sobre (Integration/Corners.lua).
local function cornersOpen(pick)
    return function(width,height,percent,theme)
        local s=t.configuration.cornersScene(width,height)
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        s.ui.Apply()
        local root,window=pick(s)
        return s,root,nil,s.ui.Surface().theme,window
    end
end
scenes[#scenes+1]={id="canto_esquerdo",open=cornersOpen(function(s) s.ui.SetLfgForTest("queue"); return s.ui.Surface().left end)}
scenes[#scenes+1]={id="canto_direito",open=cornersOpen(function(s) return s.ui.Surface().right end)}
scenes[#scenes+1]={id="menu_jogo",open=cornersOpen(function(s)
    s.n.EconomyUI={Toggle=function() return true end}
    s.ui.OpenMenu()
    -- 0.25.0: "Menu do Addon Nerdistórias" é a linha seguinte a "Menu do Jogo" (mesmo x, logo abaixo, sem folga nem
    -- sobreposição), no grupo Sistema, em todas as telas, tamanhos e temas.
    local rows=s.ui.Surface().menuRows
    assert(rows.economy:IsShown(),"entrada de economia ausente na geometria do menu")
    local game,book=rows.menu.points[1],rows.addon.points[1]
    assert(rows.addon:IsShown() and game[2]==book[2] and math.abs(game[4]-book[4])<.01,"Menu do Addon fora da coluna do Menu do Jogo")
    assert(math.abs((-game[5]+rows.menu:GetHeight())-(-book[5]))<.01,"Menu do Addon não está logo abaixo do Menu do Jogo")
    return s.ui.Surface().menu end)}
scenes[#scenes+1]={id="menu_contexto",open=cornersOpen(function(s)
    local bags=s.ui.Surface().buttons.bags; bags.scripts.OnClick(bags,"RightButton"); return s.ui.Surface().context end)}
scenes[#scenes+1]={id="sobre",open=cornersOpen(function(s)
    local about=s.ui.Surface().buttons.about; about.scripts.OnClick(about,"LeftButton")
    return s.ui.Surface().about,s.ui.Surface().aboutWindow.Parts() end)}
-- 0.24.0: pilha de notificações (Integration/Notifications.lua) com todos os tipos, o histórico do sino e o modo
-- discreto. Além das regiões, mede a pilha contra o minimapa, o rastreador de objetivos e os cantos (notifyCheck).
local function notifyOpen(pick)
    return function(width,height,percent,theme)
        local s=t.configuration.notificationsScene(width,height,{tracker=true})
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        s.ui.Apply()
        for _,kind in ipairs({"rep","level","order","invite","ach","explore","done","quest","talk","loot","loot","whisper"}) do s.nui.Sample(kind) end
        -- Animações assentadas (entrada, saída e posição), como o autoteste espera antes do print.
        for _=1,10 do s.nui.Tick(.1) end
        local root=pick(s)
        s.nui.Layout(); for _=1,10 do s.nui.Tick(.1) end
        return s,root,nil,s.nui.Surface().theme
    end
end
local function notifyCheck(s,width,height,rect)
    local problems={}
    local u=math.min(width,height*3440/1440)/100
    local r=s.nui.Surface().rect
    local stack={left=r.left,bottom=height-r.top-r.height,width=r.width,height=r.height}
    local mmBottom=height-s.minimap.bottom
    if r.top<mmBottom+.35*u-.5 then problems[#problems+1]=string.format("pilha acima da base do minimapa (%.1f < %.1f)",r.top,mmBottom+.35*u) end
    if r.left+r.width>s.minimap.right+.5 then problems[#problems+1]="pilha passa da borda direita do minimapa" end
    local function cross(a,b) return a.left<b.left+b.width-.5 and b.left<a.left+a.width-.5 and a.bottom<b.bottom+b.height-.5 and b.bottom<a.bottom+a.height-.5 end
    local tracker={left=s.tracker.left,bottom=s.tracker.bottom,width=s.tracker.right-s.tracker.left,height=s.tracker.top-s.tracker.bottom}
    if not s.nui.Surface().quiet and cross(stack,tracker) then problems[#problems+1]="pilha sobre o rastreador de objetivos" end
    for _,side in ipairs({"left","right"}) do
        local corner=s.ui.Surface()[side]
        if corner and corner.shown and cross(stack,rect(corner)) then problems[#problems+1]="pilha sobre o canto "..side end
    end
    if r.left<0 or r.top<0 or r.left+r.width>width+.5 or r.top+r.height>height+.5 then problems[#problems+1]="pilha fora da tela" end
    return problems
end
scenes[#scenes+1]={id="notificacoes",open=notifyOpen(function(s) return s.nui.Surface().root end),check=notifyCheck}
scenes[#scenes+1]={id="notificacoes_historico",open=notifyOpen(function(s) s.nui.ToggleHistory(true); return s.nui.Surface().root end),check=notifyCheck}
-- 0.26.0: minimapa redesenhado (Integration/MinimapFrame.lua) com correio, compartimento e um sinal, contra a faixa de
-- bônus e o rastreador da Blizzard (no padrão do Modo de edição), a pilha de notificações e os cantos.
local function minimapOpen(width,height,percent,theme)
    local s=t.configuration.minimapScene(width,height,{neighbors=true})
    assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
    assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
    s.ui.Apply(); s.mm.Apply(); s.mail=true; s.mm.SetNearbyForTest({"Raro da Fissura"})
    for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
    s.now=100; s.fire("MINIMAP_PING","party1",-.1,.2); s.events.scripts.OnUpdate(s.events,.3)
    s.mm.Refresh(); s.nui.Layout()
    return s,s.mm.Surface().root,nil,s.mm.Surface().theme
end
local function minimapCheck(s,width,height,rect)
    local problems={}
    local u=math.min(width,height*3440/1440)/100
    local mm=s.mm.Rect()
    local function cross(a,b) return a.left<b.right-.5 and b.left<a.right-.5 and a.bottom<b.top-.5 and b.bottom<a.top-.5 end
    local box={left=mm.left,right=mm.left+mm.width,top=height-mm.top,bottom=height-mm.top-mm.height}
    if box.left<-.5 or box.right>width+.5 or box.bottom<-.5 or box.top>height+.5 then problems[#problems+1]="minimapa fora da tela" end
    if box.bottom<s.cluster.bottom-.5 then problems[#problems+1]=string.format("minimapa passa da base do MinimapCluster (%.1f < %.1f)",box.bottom,s.cluster.bottom) end
    if cross(box,s.bonus) then problems[#problems+1]="minimapa sobre a faixa de bônus" end
    if cross(box,s.tracker) then problems[#problems+1]="minimapa sobre o rastreador de objetivos" end
    local r=s.nui.Surface().rect
    if r and r.top<mm.top+mm.height+.35*u-.5 then problems[#problems+1]=string.format("pilha acima da base do minimapa (%.1f < %.1f)",r.top,mm.top+mm.height+.35*u) end
    for _,side in ipairs({"left","right"}) do
        local corner=s.ui.Surface()[side]
        if corner and corner.shown then
            local c=rect(corner)
            if cross(box,{left=c.left,right=c.left+c.width,bottom=c.bottom,top=c.bottom+c.height}) then problems[#problems+1]="minimapa sobre o canto "..side end
        end
    end
    return problems
end
scenes[#scenes+1]={id="minimapa",open=minimapOpen,check=minimapCheck,checkName="minimap_place"}
-- 0.27.0: janela Itens da conta (Integration/AccountItems.lua) com o inventário de exemplo e a busca composta, contra os
-- cantos, o minimapa, a pilha de notificações e o chat; e a mesma janela com o painel de filtros aberto.
local function itemsOpen(panel)
    return function(width,height,percent,theme)
        local s=t.configuration.accountFixtureScene(width,height)
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        s.ui.Apply(); s.mm.Apply()
        for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
        assert(s.items.Toggle(true))
        s.items.SetQueryForTest("prof:alfaiataria -lugar:bando")
        if panel then s.items.TogglePanel(true) end
        s.nui.Layout(); s.items.Layout()
        local surface=s.items.Surface()
        return s,surface.root,nil,surface.theme,surface.window.Parts()
    end
end
local function itemsCheck(s,width,height,rect)
    local problems={}
    local function cross(a,b) return a.left<b.left+b.width-.5 and b.left<a.left+a.width-.5 and a.bottom<b.bottom+b.height-.5 and b.bottom<a.bottom+a.height-.5 end
    local box=rect(s.items.Surface().frame)
    if box.left<-.5 or box.bottom<-.5 or box.left+box.width>width+.5 or box.bottom+box.height>height+.5 then problems[#problems+1]="janela fora da tela" end
    for _,side in ipairs({"left","right"}) do
        local corner=s.ui.Surface()[side]
        if corner and corner.shown and cross(box,rect(corner)) then problems[#problems+1]="janela sobre o canto "..side end
    end
    local mm=s.mm.Rect()
    if mm and cross(box,{left=mm.left,bottom=height-mm.top-mm.height,width=mm.width,height=mm.height}) then problems[#problems+1]="janela sobre o minimapa" end
    local stack=s.nui.Surface()
    if stack.rect and not stack.quiet and not stack.history then
        local r=stack.rect
        if cross(box,{left=r.left,bottom=height-r.top-r.height,width=r.width,height=r.height}) then problems[#problems+1]="janela sobre a pilha de notificações" end
    end
    for _,name in ipairs({"ChatFrame1","ChatFrame1EditBox","GeneralDockManager"}) do
        local c=t.configuration.chatRect(name,width,height)
        if cross(box,{left=c.left,bottom=height-c.top-c.height,width=c.width,height=c.height}) then problems[#problems+1]="janela sobre o chat ("..name..")" end
    end
    return problems
end
scenes[#scenes+1]={id="itens_conta",open=itemsOpen(false),check=itemsCheck,checkName="items_place",region="itens"}
scenes[#scenes+1]={id="itens_conta_filtros",open=itemsOpen(true),check=itemsCheck,checkName="items_place",region="itens"}
for _,name in ipairs({"colecoes_montarias","colecoes_busca","colecoes_transmog","colecoes_conquistas"}) do
    scenes[#scenes+1]={id=name,screens={{1280,720},{2560,1440}},open=function(width,height,percent,theme)
        local s,UI=t.configuration.mountScene(width,height)
        s.settings.Apply({textSize=math.max(85,math.min(130,percent)),themeAuto=false,theme=theme})
        s.ui.Apply(); s.mm.Apply()
        assert(UI.Toggle(true))
        if name=="colecoes_conquistas" then UI.SetTab(3) end
        if name=="colecoes_transmog" then UI.SetTab(2) end
        if name=="colecoes_busca" then UI.Query("fonte:chefe") end
        local v=UI.Surface()
        return s,v.root,nil,v.theme,v.window
    end}
end
-- Primeira abertura sem rolar, no formato gravado (recompensa em dinheiro): todas as linhas já pintadas pelo kit.
for _,name in ipairs({"missoes_registro","missoes_busca"}) do
    scenes[#scenes+1]={id=name,screens={{1280,720},{2560,1440}},checkName="kit_paint",region="linhas",
        check=function(s) return t.configuration.questUnpainted(s.n.QuestWindow.Surface().controls) end,
        open=function(width,height,percent,theme)
        local s,UI=t.configuration.questScene(width,height)
        s.r.env.GetCoinTextureString=nil
        UI.UseFixture(t.configuration.questMoneyFixture(s.n.QuestRegister))
        s.settings.Apply({textSize=math.max(85,math.min(130,percent)),themeAuto=false,theme=theme})
        s.ui.Apply(); s.mm.Apply()
        assert(UI.Toggle(true))
        if name=="missoes_busca" then UI.Query("prontas") end
        local v=UI.Surface()
        return s,v.root,nil,v.theme,v.window
    end}
end
-- As capturas do cliente usam exatamente estes dados da Identidade, inclusive a busca vazia de Prontas.
for _,name in ipairs({"colecoes_montarias","colecoes_busca","colecoes_transmog","colecoes_conquistas","missoes_registro","missoes_busca"}) do
    scenes[#scenes+1]={id=name.."_identidade",screens={{1280,720},{3440,1440}},open=function(width,height,percent,theme)
        local s,UI
        if name:find("^missoes_") then
            s,UI=t.configuration.questScene(width,height)
            UI.UseFixture(s.n.SelfTestFixtures.AccountQuests())
        else
            s,UI=t.configuration.mountScene(width,height)
            UI.UseFixture(s.n.SelfTestFixtures.AccountCollections())
        end
        s.settings.Apply({textSize=math.max(85,math.min(130,percent)),themeAuto=false,theme=theme})
        s.ui.Apply(); s.mm.Apply(); assert(UI.Toggle(true))
        if name=="colecoes_conquistas" then UI.SetTab(3) end
        if name=="colecoes_transmog" then UI.SetTab(2) end
        if name=="colecoes_busca" then UI.Query("fonte:chefe") end
        if name=="missoes_busca" then UI.Query("prontas") end
        local v=UI.Surface()
        for _,region in ipairs(v.regions) do assert(region.visible,region.name) end
        if name=="missoes_registro" then
            local hasCount=false
            for _,control in ipairs(v.controls) do
                if control.objective and control.accountExtras.value:GetText()=="143 / 200" then hasCount=true end
                if control.accountStyle=="person" and not control.action then assert(control.accountDisabled,"cartão sem ação recebeu foco") end
            end
            assert(hasCount,"contagem 143 / 200 ausente")
        end
        return s,v.root,nil,v.theme,v.window
    end}
end
local function economyOpen(tab, mode)
    return function(width, height, percent, theme)
        local s, UI = t.configuration.economyScene(width, height)
        s.settings.Apply({ textSize = math.max(85, math.min(130, percent)), themeAuto = false, theme = theme })
        s.ui.Apply(); s.mm.Apply()
        assert(UI.Toggle(true))
        if tab==1 then UI.SetTab(2) end
        UI.SetTab(tab)
        if tab == 2 then UI.SetMode(mode) end
        for _,entry in ipairs(s.records) do assert(entry.code~="economy_window_failed",entry.message) end
        local result = UI.Surface()
        local regions,flow,graph,font,finish=UI.Audit()
        for _,region in ipairs(regions) do assert(region.visible,region.name) end
        assert(flow,"sequência da economia")
        assert(font,"escala física da economia")
        assert(finish.content,"cartão ou borda sem conteúdo")
        assert(finish.itemLevel,"nível de item com casas decimais")
        assert(finish.contrast,"contraste das cores de classe")
        if tab==1 then
            assert(graph,"pontos e segmentos do histórico de ouro")
            assert(finish.gold,"saldo menor que o título")
        end
        return s, result.root, nil, result.theme, result.window
    end
end
for i, name in ipairs({"economia_personagem", "economia_conta", "economia_moedas", "economia_reputacao"}) do
    scenes[#scenes + 1] = { id = name, open = economyOpen(i == 1 and 1 or 2, i - 1),
        screens = {{1280, 720}, {2560, 1440}, {3440, 1440}} }
end
test("busca vazia de missoes e colecoes volta aos resultados ao limpar",function()
    for _,open in ipairs({t.configuration.questScene,t.configuration.mountScene}) do
        local _,UI=open(3440,1440)
        assert(UI.Toggle(true))
        UI.Query("zzz-nenhum-resultado")
        local surface=UI.Surface()
        assert(#surface.rows==0)
        local clear
        for _,control in ipairs(surface.controls) do
            if control.description=="Limpar busca" then clear=control end
        end
        assert(clear and clear.action)
        clear.action()
        assert(#UI.Surface().rows>0)
        UI.Toggle(false)
    end
end)
-- 0.28.0: abas Bolsas (grade do Bando de Guerra de exemplo) e Organizar (grupos, regras e plano) com o banco de exemplo
-- (SelfTestFixtures.OrganizeSample), no mesmo lugar da janela.
local function organizeOpen(tab)
    return function(width,height,percent,theme)
        local s=t.configuration.accountFixtureScene(width,height)
        local env=s.r.env
        t.loadModule("Integration/BankOrganizer.lua",s.n,env)
        t.loadModule("Integration/BankOrganizerView.lua",s.n,env)
        t.loadModule("Integration/BankOrganizerWindow.lua",s.n,env)
        local Org,View=s.n.BankOrganizerAPI,s.n.BankOrganizerUI
        Org.Initialize({Settings=s.settings})
        s.n.BankOrganizerWindow.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
        Org.UseSampleForTest(s.n.SelfTestFixtures.OrganizeSample())
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        s.ui.Apply(); s.mm.Apply()
        for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
        assert(s.items.Toggle(true))
        View.SetKind("warband")
        s.items.SetTab("bags"); View.SetPlaceForTest("warband","warband",1)
        s.nui.Layout(); s.items.Layout()
        local surface=s.items.Surface()
        return s,surface.root,nil,surface.theme,surface.window.Parts()
    end
end
scenes[#scenes+1]={id="itens_conta_bolsas",open=organizeOpen("bags"),check=itemsCheck,checkName="items_place",region="itens"}
-- 0.33.0: janela do organizador (Tela 9), uma cena por seção, em 1280 × 720 e 2560 × 1440 com os três tamanhos de texto. A
-- seção Editar a aba com o nome personalizado (o seletor de ícones aberto) e Categorias com uma categoria personalizada
-- aberta: os desenhos mais cheios. Além das regras gerais: a janela cabe na tela; as pílulas do conteúdo ficam dentro da
-- largura visível; as abas da janela e o rodapé não se sobrepõem; conteúdo maior que a área visível tem rolagem.
-- 0.34.1: ervas a mais na conta de exemplo (grade da categoria com 8 itens e com mais de 98).
local function extraHerbs(s,count)
    local store=s.n.SelfTestFixtures.InventoryStore(1800000000)
    local data=s.n.SelfTestFixtures.Inventory()
    store.SetCharacter("Player-0000-GRADE",{name="Grade",realm="Exemplo",level=80},1)
    local list={}
    for i=1,count do
        local key=tostring(910000+i)
        data.info[key]={itemID=910000+i,name=string.format("Erva de exemplo %03d",i),quality=1,classID=7,subclassID=9,className="Material",subclassName="Erva",expansion=i%12,icon=132889}
        list[#list+1]={item=key,count=1}
    end
    store.SetTab("Player-0000-GRADE","bags",1,list,1)
    s.inv.UseStoreForTest(store,data.info)
end
local function organizerOpen(section)
    return function(width,height,percent,theme)
        local s=t.configuration.accountFixtureScene(width,height)
        if section=="grade8" then extraHerbs(s,6) elseif section=="grade99" then extraHerbs(s,110) end
        local env=s.r.env
        t.loadModule("Integration/BankOrganizer.lua",s.n,env)
        t.loadModule("Integration/BankOrganizerView.lua",s.n,env)
        t.loadModule("Integration/BankOrganizerWindow.lua",s.n,env)
        local Org,W=s.n.BankOrganizerAPI,s.n.BankOrganizerWindow
        Org.Initialize({Settings=s.settings})
        W.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
        Org.UseSampleForTest(section=="mapa" and s.n.SelfTestFixtures.OrganizeMapSample() or s.n.SelfTestFixtures.OrganizeSample())
        assert(s.settings.Set("textSize",math.max(85,math.min(130,percent))))
        assert(s.settings.Set("themeAuto",false)); assert(s.settings.Set("theme",theme))
        s.ui.Apply(); s.mm.Apply()
        for _,kind in ipairs({"quest","loot","whisper"}) do s.nui.Sample(kind) end
        assert(Org.MakePlan("warband","organize"))
        local first=Org.Tabs("warband")[1].key
        Org.SetTabName(first,"pers","Forja da Casa","INV_Hammer_09")
        local m,id=s.n.BankOrganizer.ModelNew(Org.Model())
        m=s.n.BankOrganizer.ModelInclude(m,id,"min")
        Org.SetModel(m)
        assert(Org.MakePlan("warband","organize"))
        -- 0.34.0: "ordem" = Categorias com a grade de uma categoria do jogo em ordem manual; "transporte" = Execução com a lista
        -- do que levar para a guilda.
        local trip=section=="pegar" or section=="ir" or section=="guardar"
        if section=="ir" or section=="guardar" then
            Org.Sample().carry={{},{}}
            Org.ClearPlan()
            if section=="guardar" then Org.Sample().kind="guild" end
        end
        local open=trip and "exec" or (section=="ordem" or section=="desenho" or section:find("^grade")) and "categorias" or section=="transporte" and "exec" or section
        if section=="transporte" then Org.SetCarryMode("lista") end
        assert(W.Open(open))
        W.SetTabForTest(first)
        if section=="categorias" then W.SetCategoryForTest(id) end
        -- 0.34.1: grade de 98 espaços vazia (categoria sua sem itens), com 8 itens e com mais de 98 (duas abas).
        if section=="grade0" then
            local m2,empty=s.n.BankOrganizer.ModelNew(Org.Model())
            Org.SetModel(m2)
            Org.SetRule(first,{accept={empty}})
            W.SetCategoryForTest(empty)
        elseif section=="grade8" or section=="grade99" then
            if section=="grade99" then Org.SetRule(Org.Tabs("warband")[2].key,{accept={"her"}}) end
            W.SetCategoryForTest("her")
        end
        if section:find("^grade") then
            local g=W.Surface().grid
            local want=section=="grade0" and {0,1} or section=="grade8" and {8,1} or {112,2}
            assert(g and g.items==want[1] and g.pages==want[2],string.format("%s: %s itens em %s abas",section,tostring(g and g.items),tostring(g and g.pages)))
        end
        if section=="ordem" or section=="desenho" then
            W.SetCategoryForTest("min")
            local ids={}
            for _,b in pairs(W.Surface().objs.gcell or {}) do if W.Surface().used[b] then ids[b.index]=b.itemID end end
            if #ids>=2 then Org.Reorder("min",ids,ids[#ids],1) end
            W.SetCategoryForTest("min")
            if section=="desenho" then W.DragForTest(1,17) end
            -- O primeiro item escolhido: o detalhe com expansão, perícia, nível e posição.
            for _,b in pairs(W.Surface().objs.gcell or {}) do if W.Surface().used[b] and b.index==1 then b:GetScript("OnClick")(b,"LeftButton") end end
            W.CancelGridDrag()
        end
        if trip then
            local surface=W.Surface()
            local button=surface.objs.pill[section=="pegar" and "exec.trgo" or "exec.deposit"]
            if section=="ir" then assert(W.Text("exec.trbags"))
            else assert(button and surface.used[button],section) end
            W.Scroll(surface.transportY-surface.scroll)
        elseif section=="desenho" then
            assert(Org.Order().min[1]==0 and Org.Order().min[17]>0)
            W.Scroll(W.Surface().gridY-W.Surface().scroll)
        end
        s.nui.Layout()
        local surface=W.Surface()
        if section=="mapa" then
            for _,sectionSpec in ipairs(W.SECTIONS) do
                local tab=surface.pill["sec."..sectionSpec.key]
                assert(tab and surface.used[tab] and tab:IsShown() and tab.count:IsShown(),"aba ou contador ausente")
            end
            local icons,count=W.IconAudit(); assert(icons and count>0,"ícone de aba ausente ou interrogação")
            local own=Org.Tabs("bank")
            assert(surface.objs.card[own[1].key].badge:GetTexture()=="Interface\\Icons\\INV_Pick_02","o cartão deve mostrar o ícone escolhido")
            assert(surface.objs.card[own[2].key].badge:GetTexture()=="Interface\\Icons\\INV_Chest_Plate06","o cartão deve usar a primeira categoria")
            assert(W.Text("mapa.renameNotice"),"divergência de ícone ausente no aviso")
            local chip,state=false,false
            for key,part in pairs(surface.fs) do
                if surface.used[part] and part:IsShown() then
                    chip=chip or key:find("^mapa%.chip%.")~=nil
                    state=state or key:find("^mapa%.state%.")~=nil
                end
            end
            if not (chip and state) then
                local first
                for key,part in pairs(surface.fs) do
                    if surface.used[part] and key:find("^mapa%.chip%.") and (not first or part.ly<first) then first=part.ly end
                end
                assert(first,"chip não foi criado")
                W.Scroll(math.max(0,first-80)-surface.scroll)
                local shown=W.Surface()
                assert(shown.scroll>surface.scroll,"chip ou etiqueta ausente na área visível")
                for key,part in pairs(shown.fs) do
                    if shown.used[part] and part:IsShown() then
                        chip=chip or key:find("^mapa%.chip%.")~=nil
                        state=state or key:find("^mapa%.state%.")~=nil
                    end
                end
                assert(chip and state,"chip ou etiqueta ausente após rolar")
                W.Scroll(-1e6)
                surface=W.Surface()
            end
            assert(surface.pill["foot.previa"]:IsShown() and surface.pill["foot.go"]:IsShown() and surface.fs["foot.sum"]:IsShown(),"rodapé ausente")
        end
        return s,surface.root,nil,surface.theme,surface.window.Parts()
    end
end
local function organizerCheck(s,width,height,rect)
    local problems={}
    local W=s.n.BankOrganizerWindow
    local surface=W.Surface()
    local box=rect(surface.frame)
    if box.left<-.5 or box.bottom<-.5 or box.left+box.width>width+.5 or box.bottom+box.height>height+.5 then problems[#problems+1]="janela fora da tela" end
    local view=rect(surface.view)
    for key,b in pairs(surface.pill) do
        if surface.used[b] and b.shown then
            local r=rect(b)
            if b:GetParent()==surface.content and (r.left<view.left-.5 or r.left+r.width>view.left+view.width+.5) then problems[#problems+1]="pílula "..key.." fora da largura visível" end
        end
    end
    local fixed={}
    for key,b in pairs(surface.pill) do if surface.used[b] and b.shown and b:GetParent()~=surface.content then fixed[#fixed+1]={key,rect(b)} end end
    for i=1,#fixed do for j=i+1,#fixed do
        local a,b=fixed[i][2],fixed[j][2]
        if a.left<b.left+b.width-.5 and b.left<a.left+a.width-.5 and a.bottom<b.bottom+b.height-.5 and b.bottom<a.bottom+a.height-.5 then
            problems[#problems+1]=fixed[i][1].." sobre "..fixed[j][1]
        end
    end end
    -- 0.34.0: as células da grade de itens da categoria ficam dentro da largura visível.
    for key,b in pairs(surface.objs.gcell or {}) do
        if surface.used[b] and b.shown then
            local r=rect(b)
            if r.left<view.left-.5 or r.left+r.width>view.left+view.width+.5 then problems[#problems+1]="célula "..key.." fora da largura visível" end
        end
    end
    if (surface.contentH or 0)>(surface.viewH or 0)+.5 and (surface.maxScroll or 0)<=0 then problems[#problems+1]="conteúdo maior que a área sem rolagem" end
    -- 0.34.1: a grade é uma aba de 98 espaços (colunas inteiras de 7 à vista).
    local g=surface.grid
    if surface.section=="categorias" and g then
        local used=0
        for _,b in pairs(surface.objs.gcell or {}) do if surface.used[b] then used=used+1 end end
        local expected=g.pages>0 and 7*g.fitCols or 0
        if g.total%98~=0 or used~=expected then problems[#problems+1]=string.format("grade com %d células à vista (%d colunas) e %d espaços",used,g.fitCols,g.total) end
    end
    return problems
end
local ORGANIZER_SCREENS={{1280,720},{2560,1440}}
for _,section in ipairs({"mapa","aba","categorias","previa","exec","ordem","transporte","pegar","ir","guardar","desenho","grade0","grade8","grade99"}) do
    scenes[#scenes+1]={id="organizador_"..section,open=organizerOpen(section),check=organizerCheck,checkName="organizer_place",region="organizador",screens=ORGANIZER_SCREENS}
end

local lines,failures,known,combinations,hit,themesSeen={},0,0,0,{},{}
-- 0.22.0: proporção dos controles deslizantes da Tela 2 em todos os tamanhos de texto. A trilha nunca fica abaixo
-- de clamp(5u, …) do mockup e o valor fica colado a ela (gap .5u). sliderMin guarda a menor trilha, em u.
local sliderMin
local function sliderCheck(s,ids,width,height,rect)
    local u=s.n.ConfigurationBook.Layout(width,height).u
    local problems={}
    for _,id in ipairs(ids) do
        local frame=s.control(id,"Slider")
        if not frame then problems[#problems+1]="controle "..id.." ausente"
        else
            local box,out=rect(frame),rect(frame.output)
            sliderMin=math.min(sliderMin or math.huge,box.width/u)
            if box.width<5*u-.5 then problems[#problems+1]=string.format("trilha de %s com %.2fu < 5u",id,box.width/u) end
            local gap=out.left-(box.left+box.width)
            if math.abs(gap-.5*u)>.5 then problems[#problems+1]=string.format("valor de %s a %.2fu da trilha",id,gap/u) end
            -- Caixa do valor do tamanho do maior valor da faixa: o número não fica solto no meio da linha.
            if out.width>frame.output:GetUnboundedStringWidth()+.6*u then problems[#problems+1]=string.format("valor de %s solto (caixa %.2fu)",id,out.width/u) end
        end
    end
    return problems
end
for _,scene in ipairs(scenes) do
    test("geometria offline de "..scene.id.." em três telas e três tamanhos de texto",function()
        local unexpected={}
        local turn=0
        for _,screen in ipairs(scene.screens or SCREENS) do
            for _,percent in ipairs(PERCENTS) do
              turn=turn+1
              for _,theme in ipairs({APPROVED,PENDING[(turn-1)%#PENDING+1]}) do
                local s,root,paper,applied,window=scene.open(screen[1],screen[2],percent,theme)
                if scene.id:match("^missoes_") or scene.id:match("^colecoes_") or scene.id:match("^economia_")
                    or scene.id:match("^itens_conta") or scene.id:match("^organizador_") then
                    local W=s.n.Window
                    local target=W.Isolate(window.frame)
                    assert(W.Alone(window.frame))
                    assert(W.Audit(target))
                    local pills,count=W.CounterAudit(target)
                    assert(pills,"pílula fora dos limites do botão")
                    assert(count>0,"pílulas ausentes")
                    if scene.id:match("^organizador_") then assert(s.n.BankOrganizerWindow.IconAudit(),"ícone de aba inválido") end
                    for _,frame in ipairs(s.r.frames) do
                        if frame.scripts.OnUpdate then
                            local parent=frame
                            while parent and parent:IsShown() and parent~=root do parent=parent:GetParent() end
                            if parent==root then
                                -- Uma transição curta de aba pode estar pendente no instante da abertura.
                                frame.scripts.OnUpdate(frame,.25)
                                assert(frame.scripts.OnUpdate==nil,"OnUpdate ativo em janela de conta parada")
                            end
                        end
                    end
                    if scene.id:match("^missoes_") or scene.id:match("^colecoes_") then
                        local fonts,cards=W.AccountAudit(target)
                        assert(fonts,"Tipografia abaixo da proporção do mockup")
                        assert(cards,"Cartão da lista ou detalhe ausente")
                        local sequence,counts,contrast=W.AccountFlowAudit(target)
                        assert(sequence,"sequência do detalhe")
                        assert(counts,"contadores truncados")
                        assert(contrast,"contraste dos chips")
                    end
                end
                if applied==nil then
                    local surface=scene.id=="bolsa" and s.n.BagWindow.Surface() or s.n.ConversationView.Surface()
                    applied=surface and surface.theme
                end
                assert(applied==theme,scene.id..": tema aplicado "..tostring(applied).." em vez de "..theme)
                themesSeen[theme]=true
                local Layout=s.n.LayoutCheck or core().LayoutCheck
                local windowParts=window and Layout.WindowParts(window) or nil
                local records,rect=collect(s.r,root,paper,Layout,windowParts)
                local windowArea
                if windowParts then windowArea={}; for frame,name in pairs(windowParts) do if frame.shown then windowArea[name]=rect(frame) end end end
                assert(#records>0,"cena sem regiões "..scene.id)
                -- Bolsas da Blizzard: controle fora do pergaminho; over_paper reprova se o tocarem.
                if s.nativeBounds then
                    records[#records+1]={name="bolsas da Blizzard",kind="control",rect=s.nativeBounds,paper=false}
                end
                local found=assert(Layout.Evaluate(records,{screen={left=0,bottom=0,width=screen[1],height=screen[2]},paper=paper and rect(paper),window=windowArea}))
                if window and window.frost then
                    local frost,frame=rect(window.frost),rect(window.frame)
                    local fits=frost.width>0 and frost.height>0 and frost.left>=frame.left and frost.bottom>=frame.bottom
                        and frost.left+frost.width<=frame.left+frame.width and frost.bottom+frost.height<=frame.bottom+frame.height
                    if (theme==APPROVED and (not window.frost:IsShown() or not fits))
                        or (theme~=APPROVED and window.frost:IsShown()) then
                        found[#found+1]={check="glass_frost",region="vidro",detail="fosco fora da moldura ou visibilidade incorreta"}
                    end
                end
                if scene.sliders then
                    for _,problem in ipairs(sliderCheck(s,scene.sliders,screen[1],screen[2],rect)) do
                        found[#found+1]={check="slider_proportion",region=problem:match("de (%S+)") or "controle",detail=problem}
                    end
                end
                if scene.check then
                    for _,problem in ipairs(scene.check(s,screen[1],screen[2],rect)) do
                        found[#found+1]={check=scene.checkName or "notify_place",region=scene.region or (scene.checkName and "minimapa" or "pilha"),detail=problem}
                    end
                end
                combinations=combinations+1
                for _,failure in ipairs(found) do
                    local key=scene.id.."|"..failure.check.."|"..failure.region
                    local line=string.format("%s · %dx%d (%s) · texto %d%% · tema %s · %s · %s · %s",scene.id,screen[1],screen[2],
                        ratio(screen[1],screen[2]),percent,theme,failure.check,failure.region,failure.detail)
                    if KNOWN[key] then known=known+1; hit[key]=true; lines[#lines+1]="  conhecido: "..line
                    else failures=failures+1; unexpected[#unexpected+1]=line; lines[#lines+1]="  REPROVADO: "..line end
                end
              end
            end
        end
        assert(#unexpected==0,"geometria reprovada:\n"..table.concat(unexpected,"\n"))
    end)
end
test("geometria offline percorre os sete temas (Nerdistórias e os seis que aguardam revisão)",function()
    equal(themesSeen[APPROVED],true)
    for _,key in ipairs(PENDING) do assert(themesSeen[key],"tema sem cobertura na geometria: "..key) end
end)
test("defeitos conhecidos da geometria continuam reproduzidos (chave obsoleta reprova)",function()
    for key in pairs(KNOWN) do assert(hit[key],"defeito conhecido não reproduzido; remova a chave: "..key) end
end)
return string.format("Geometria offline: %d combinações (%d cenas, 3 telas, 3 tamanhos de texto, 2 temas: Nerdistórias e um dos seis em rodízio, 7 temas cobertos); %d falhas novas, %d conhecidas; menor trilha de controle deslizante %.2fu (mínimo 5u).%s",
    combinations,#scenes,failures,known,sliderMin or 0,#lines>0 and "\n"..table.concat(lines,"\n") or "")
