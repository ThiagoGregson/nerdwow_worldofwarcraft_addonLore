local _,addon=...
-- Peça e ajudantes da janela Bolsas e profissões (0.53.0). A janela é Integration/BagsWindow.lua (abas Bolsas e Itens);
-- aqui ficam o lugar da peça "accountItems" (o mesmo da janela Itens da conta de antes: as posições salvas valem), os
-- ajudantes de desenho que o organizador ainda usa (Integration/BankOrganizerWindow.lua) e a
-- fachada AccountItemsUI, que os cantos, as Configurações, as notificações e o organizador chamam.
local UI={}
addon.AccountItemsUI=UI
local Kit=addon.Window.Kit
local st={}
UI.ROOT="NerdWowAccountItems"

local function G(name) return rawget(_G,name) end
local function fx(t,name) return t[name] or t.glow end
local function window() return addon.BagsWindowUI end

local function units(width,height) return math.min(width,height*3440/1440)/100 end
local function viewport()
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    return d.viewportWidth,d.viewportHeight
end

-- Peça ------------------------------------------------------------------------------------------------------------
-- Lugar do mockup (section.chars.bags em 1920×1080: 899×595 a 43 px da direita e 285 px da base): 46,8u × 31u, à
-- direita, acima do canto direito. Área: abaixo do minimapa, acima do canto direito e à direita do chat.
UI.SIZE={width=46.8,height=31,right=2.2,bottom=14.8}
-- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): o tamanho vem do texto. Desenho do mockup em px (a altura da janela da conta
-- é 902,69 px; a largura mantém a proporção 46,8 × 31) vezes a unidade k do corpo, limitado à área livre e à tela.
-- Sem a escala tipográfica (chamada antiga), vale o tamanho proporcional à tela de antes.
UI.DESIGN={width=902.69*46.8/31,height=902.69,minWidth=980,minHeight=430}
-- Limite de uma janela da conta ancorada à direita: largura e altura máximas dentro da área livre.
function UI.Room(width,height,area,margin)
    local u=units(width,height)
    local a=area(width,height)
    return math.min(width-4*u,a.right-a.left-(margin or 0)*u),math.min(height*.9,a.bottom-a.top)
end
local function bounds(width,height,t)
    local u=units(width,height)
    local w,h
    if t and t.winRow then w,h=Kit.AccountSize(t,UI.DESIGN,UI.Room(width,height,UI.Area,UI.SIZE.right))
    else w,h=math.min(UI.SIZE.width*u,width-4*u),math.min(UI.SIZE.height*u,height*.72) end
    return {left=width-UI.SIZE.right*u-w,top=height-UI.SIZE.bottom*u-h,width=w,height=h}
end
local function frameRect(frame,height)
    if not frame or not frame.GetLeft or not (frame.IsVisible and frame:IsVisible()) then return nil end
    local l,t,r,b=frame:GetLeft(),frame:GetTop(),frame:GetRight(),frame:GetBottom()
    local s,p=frame:GetEffectiveScale(),UIParent:GetEffectiveScale()
    for _,v in ipairs({l,t,r,b,s,p}) do if type(v)~="number" or v~=v then return nil end end
    local k=s/p
    return {left=l*k,top=height-t*k,right=r*k,bottom=height-b*k}
end
-- Espaço de referência do autoteste (0.56.3; Processos/Autoteste.md, "Espaço de referência"). As janelas da conta
-- ocupam a área livre à direita do chat, e a largura do chat é do jogador: com o chat mais largo, o tamanho padrão
-- encolhia e os prints deixavam de bater com as referências. Com a referência ligada, a borda esquerda da área é a das
-- referências aprovadas (828 px numa tela de 3440 × 1440, em que a unidade u vale 34,4 px: 24,07u), qualquer que seja o
-- chat. Só o autoteste liga; no uso normal a área segue o chat de verdade.
UI.REFERENCE_LEFT=828/34.4
function UI.UseReference(on) st.reference=on==true end
function UI.Reference() return st.reference==true end
local function chatLeft(width,height,u)
    if st.reference then return UI.REFERENCE_LEFT*u end
    local left=0
    if addon.CornersUI and addon.CornersUI.ChatRects then
        for _,c in ipairs(addon.CornersUI.ChatRects(width,height) or {}) do
            local right=(c.left or 0)+(c.width or 0)
            if right<width*.6 then left=math.max(left,right+.6*u) end
        end
    end
    return left
end
-- 0.56.3: o minimapa e o canto direito dão o lugar com as preferências de agora (PlannedRect). Antes, a área lia o lugar
-- do último UI.Apply deles, que roda um quadro depois da troca do Tamanho do texto: a janela ficava com o topo e a altura
-- do tamanho anterior (2 a 8 px). Peça desligada ou que ainda não começou: vale o quadro medido.
local function area(width,height)
    local u=units(width,height)
    local top,bottom=0,height
    local M=addon.MinimapFrameUI
    local mm
    if st.reference and M and M.ReferenceRect then mm=M.ReferenceRect(width,height) end
    if mm==nil then mm=M and M.PlannedRect and M.PlannedRect(width,height) end
    if mm==nil then mm=M and M.Rect and M.Rect() end
    if mm then top=mm.top+mm.height+.4*u
    else local r=frameRect(G("MinimapCluster"),height); if r then top=r.bottom+.4*u end end
    local C=addon.CornersUI
    local placedRight=C and C.PlannedRect and C.PlannedRect("right")
    if placedRight==nil then
        local corners=C and C.Surface and C.Surface()
        placedRight=corners and corners.placed and corners.placed.right
        -- Canto direito: o lugar calculado pelos cantos (Pieces.Place, origem no alto); sem ele, o quadro medido.
        if not placedRight and corners and corners.right then local r=frameRect(corners.right,height); if r then bottom=r.top-.4*u end end
    end
    if placedRight then bottom=placedRight.top-.4*u end
    local left=chatLeft(width,height,u)
    if bottom-top<10*u then top=math.max(0,bottom-10*u) end
    return {left=left,top=top,right=width,bottom=bottom}
end
-- 0.55.0: redimensionável; mínimo usável = 80% da largura e 60% da altura padrão (abaixo da composição, a página rola).
addon.Pieces.Register({id="accountItems",title="Bolsas e profissões",chapter="bag",anchor="BOTTOMRIGHT",bounds=bounds,area=area,
    resizable=true,minSize=addon.Pieces.Least(bounds,.8,.6)})
UI.Bounds,UI.Area=bounds,area

-- Texto -----------------------------------------------------------------------------------------------------------
local CHARS="[%z\1-\127\194-\244][\128-\191]*"
-- Altura desenhada de uma linha simples (a tinta que a geometria mede): 1,42 vez o corpo.
local LINE=1.42
-- Uma linha que cabe em max: encurta com "…" medindo (o jogo não pode cortar sozinho; a geometria reprova corte).
local function fit(ts,fs,value,role,hex,max,alpha)
    local w,h=ts.line(fs,value,role,hex,alpha)
    if w<=max then return w,h end
    local list={}; for c in value:gmatch(CHARS) do list[#list+1]=c end
    local lo,hi=0,#list
    while lo<hi do
        local mid=math.floor((lo+hi+1)/2)
        local test=table.concat(list,"",1,mid).."…"
        if ts.line(fs,test,role,hex,alpha)<=max then lo=mid else hi=mid-1 end
    end
    return ts.line(fs,lo>0 and table.concat(list,"",1,lo).."…" or "…",role,hex,alpha)
end
local function seenText(at)
    if type(at)~="number" or at<=0 then return "sem foto" end
    local f=G("GetServerTime"); local now=f and f() or at
    local d=math.max(0,now-at)
    if d<90 then return "visto agora" end
    if d<3600 then return string.format("visto há %d min",math.floor(d/60)) end
    if d<86400 then return string.format("visto há %d h",math.floor(d/3600)) end
    local date=G("date")
    return date and ("visto em "..date("%d/%m",at)) or "visto há dias"
end
UI.SeenText=seenText

-- Quadros ---------------------------------------------------------------------------------------------------------
local function pill(parent)
    local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
    b.label=Kit.label(b,"OVERLAY"); b.label:SetWordWrap(false)
    b.count=Kit.label(b,"OVERLAY"); b.count:SetWordWrap(false)
    b:SetScript("OnEnter",function(self) self.hover=true; if self.paint then self.paint() end; if self.tip then UI.ShowTip(self,self.tip) end end)
    b:SetScript("OnLeave",function(self) self.hover=false; if self.paint then self.paint() end; UI.HideTip(self) end)
    return b
end

-- Desenho ---------------------------------------------------------------------------------------------------------
local function paintPill(b,t,selected,primary)
    local p=t and b.box
    if not p then return end
    local hover=b.hover
    b.bg.Place(0,0,p.w,p.h,p.h/2)
    if primary then b.bg.Color(fx(t,"fx2"),.58,fx(t,"fx1"),.32)
    else Kit.chip(b.bg,t,selected,hover) end
    b.edge.Place(0,0,p.w,p.h,p.h/2,p.px); b.edge.Color(selected and fx(t,"fx1") or t.metal,selected and .8 or (hover and .5 or .28))
end
-- Pílula com rótulo (e contagem opcional), medida pelo texto.
local function layoutPill(b,ts,t,text,count,role,e,max,counter)
    b:Show() -- texto de quadro escondido mede 0 no cliente: mostra antes de medir (quem não couber esconde depois).
    local padX,gap=.7*e,.4*e
    local h=math.ceil(1.75*e)
    local cw=0
    if count then cw=ts.line(b.count,tostring(count),"winBadge",t.inkSoft); b.count:Show() else b.count:Hide() end
    if count and counter then cw=Kit.counterWidth(cw,h) end
    local lw=fit(ts,b.label,text,role or "winSegment",t.ink,(max or 1e9)-2*padX-(count and cw+gap or 0))
    local w=math.ceil(lw+2*padX+(count and cw+gap or 0))
    b:SetSize(w,h)
    Kit.anchor(b.label,b,padX,(h-e*Kit.NORMAL)/2)
    if count then
        if counter then Kit.placeCounter(b,b.count,padX+lw+gap,cw,h,t)
        else Kit.anchor(b.count,b,padX+lw+gap,(h-e*Kit.NORMAL)/2) end
    end
    b.box={w=w,h=h,px=st.L and st.L.px or 1}
    return w,h
end

-- 0.28.0: os mesmos ajudantes de desenho para o organizador (Integration/BankOrganizerWindow.lua; a BankOrganizerView, corpo da
-- aba Bolsas antiga, saiu na 0.53.0).
UI.Draw={pill=pill,layoutPill=layoutPill,paintPill=paintPill,fit=fit,seenText=seenText}
function UI.ShowTip(owner,tip)
    if not GameTooltip or not tip then return end
    GameTooltip:SetOwner(owner,"ANCHOR_TOP"); GameTooltip:SetText(tip,1,1,1,1,true); GameTooltip:Show()
end
function UI.HideTip(owner) if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

-- Fachada ---------------------------------------------------------------------------------------------------------
-- Toggle: a aba Itens (o que a janela Itens da conta era). OpenTab: "items", "bags" ou "organize" (janela do organizador).
function UI.Toggle(force) local w=window(); return w~=nil and w.Toggle(force,"items") end
function UI.OpenTab(key,options)
    if key=="organize" then local w=addon.BankOrganizerWindow; return w~=nil and w.Open("mapa",options) end
    local w=window()
    return w~=nil and w.Toggle(true,(key=="bags" or key=="professions") and key or "items")
end
function UI.SetTab(key) local w=window(); return w~=nil and w.SetTab(key) end
function UI.Tab() local w=window(); return w and w.Tab() end
function UI.Layout() local w=window(); if w then w.Layout() end end
function UI.Surface() local w=window(); return w and w.Surface() or {} end
function UI.SetQueryForTest(value) local w=window(); if w then w.Query(value) end end
function UI.Initialize(settings,options) local w=window(); if w then w.Initialize(settings,options) end end
