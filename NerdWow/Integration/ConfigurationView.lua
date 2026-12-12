local _,addon=...
local View={}
addon.ConfigurationView=View
-- Livro de Configurações igual ao livro aprovado na 0.19.0: HTML de #cfg (.nb-book), CSS das regras .cfg e .nb-*
-- e controles base .c-sw, .c-range e .c-seg. A Tela 2 nova (tela-2-configuracoes.html, section.cw) é outro
-- desenho; o alinhamento é a tarefa 0.19.1. Medidas pela regra k de Book.Layout (cada px do mockup vale k);
-- fontes pelos papéis book* de Typography.lua; cores só de tokens (Temas.md): couro cover1/cover2, selo
-- bookSeal, papel bookPaper/bookPaperShade, metal secondary (a2 do mockup), fios bookLine/bookLineDark.
-- Formas que o jogo não desenha (cantos arredondados, losangos, sombras, ruído) vêm de Art/*.tga, geradas
-- do próprio CSS por Tools/Art/Build-NerdWowArt.py; a origem de cada uma está em Art/SOURCES.txt.
local ART=addon.BookArt
local WHITE="Interface\\Buttons\\WHITE8X8"
local CIRCLE="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local SHARED=addon.DialogueThemes.Resolve()
local INK,SOFT,ON_SEAL=SHARED.paperInk,SHARED.paperInkSoft,SHARED.onSeal
local LINE,LINE_DARK=SHARED.bookLine,SHARED.bookLineDark
-- Altura de linha "normal" da Noto Sans (ascendente 1,069 + descendente 0,293).
local NORMAL,ASCENT=1.362,1.069
local UPPER={["á"]="Á",["à"]="À",["â"]="Â",["ã"]="Ã",["é"]="É",["ê"]="Ê",["í"]="Í",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ú"]="Ú",["ç"]="Ç"}
local function upper(text) return (text:upper():gsub("\195[\128-\191]",function(c) return UPPER[c] or c end)) end
local function rgb(hex) return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255 end
-- color-mix(in srgb, a p, b) do CSS.
local function cssMix(a,p,b) return addon.DialogueThemes.Mix(b,a,p) end
local function ink(object,hex,alpha) local r,g,b=rgb(hex); object:SetTextColor(r,g,b,alpha or 1) end
local function tint(t,hex,alpha) local r,g,b=rgb(hex); t:SetVertexColor(r,g,b,alpha or 1) end
local function vertical(t,topHex,topAlpha,bottomHex,bottomAlpha)
    local r1,g1,b1=rgb(bottomHex); local r2,g2,b2=rgb(topHex)
    t:SetGradient("VERTICAL",CreateColor(r1,g1,b1,bottomAlpha),CreateColor(r2,g2,b2,topAlpha))
end
local function anchor(object,parent,x,y,width,height)
    object:ClearAllPoints(); object:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    if width then object:SetSize(math.max(width,0),math.max(height,0)) end
end
-- Textura do catálogo (ou branca, para cor sólida), na camada e subnível pedidos.
local function texture(parent,layer,sub,name,wrapH,wrapV,filter)
    local t=parent:CreateTexture(nil,layer or "ARTWORK",nil,sub or 0)
    if name then
        local a=ART[name]; t:SetTexture(a.path,wrapH or "CLAMP",wrapV or "CLAMP",filter or "LINEAR"); t:SetTexCoord(0,a.u,0,a.v); t.art=a
    else t:SetTexture(WHITE) end
    return t
end
local function display(value)
    if value==nil then return addon.Text.unavailable end
    return tostring(value)
end
local function label(parent,layer)
    local l=parent:CreateFontString(nil,layer or "OVERLAY","GameFontNormal")
    l:SetJustifyH("LEFT"); l:SetJustifyV("TOP"); l:SetWordWrap(true); l:SetNonSpaceWrap(true); return l
end
-- Retângulo de cantos arredondados: quartos do disco nos cantos e três faixas; corners escolhe quais
-- cantos arredondam ({tl,tr,bl,br}). Cor sólida ou degradê vertical (Color).
local QUAD={{0,.5,0,.5},{.5,1,0,.5},{0,.5,.5,1},{.5,1,.5,1}}
local function roundRect(parent,layer,sub)
    local o={c={},s={}}
    for i=1,4 do o.c[i]=texture(parent,layer,sub,"disk") end
    for i=1,3 do o.s[i]=texture(parent,layer,sub) end
    function o.Place(x,y,w,h,r,corners,relative)
        relative=relative or parent
        r=math.max(0,math.min(r,w/2,h/2))
        local radius={}
        for i=1,4 do radius[i]=(not corners or corners[i]) and r or 0 end
        local spots={{x,y},{x+w-r,y},{x,y+h-r},{x+w-r,y+h-r}}
        for i=1,4 do
            local c=o.c[i]
            if radius[i]>0 then c:Show(); anchor(c,relative,spots[i][1],spots[i][2],r,r); c:SetTexCoord(unpack(QUAD[i])) else c:Hide() end
        end
        anchor(o.s[1],relative,x+radius[1],y,w-radius[1]-radius[2],r)
        anchor(o.s[2],relative,x,y+r,w,h-2*r)
        anchor(o.s[3],relative,x+radius[3],y+h-r,w-radius[3]-radius[4],r)
        o.y,o.h,o.r=y,h,r
        for _,t in ipairs(o.c) do t.top,t.bottom=nil,nil end
        o.ranges={{0,r},{r,h-r},{h-r,h}}
    end
    function o.Color(topHex,topAlpha,bottomHex,bottomAlpha)
        bottomHex=bottomHex or topHex; bottomAlpha=bottomAlpha or topAlpha
        local function at(p)
            local r1,g1,b1=rgb(topHex); local r2,g2,b2=rgb(bottomHex)
            return r1+(r2-r1)*p,g1+(g2-g1)*p,b1+(b2-b1)*p,topAlpha+(bottomAlpha-topAlpha)*p
        end
        local function paint(t,a,b)
            local h=math.max(o.h,1e-6)
            local r1,g1,b1,a1=at(b/h); local r2,g2,b2,a2=at(a/h)
            t:SetGradient("VERTICAL",CreateColor(r1,g1,b1,a1),CreateColor(r2,g2,b2,a2))
        end
        paint(o.c[1],0,o.r); paint(o.c[2],0,o.r); paint(o.c[3],o.h-o.r,o.h); paint(o.c[4],o.h-o.r,o.h)
        for i=1,3 do paint(o.s[i],o.ranges[i][1],o.ranges[i][2]) end
    end
    function o.SetShown(value) for _,t in ipairs(o.c) do t:SetShown(value) end; for _,t in ipairs(o.s) do t:SetShown(value) end end
    function o.SetBlendMode(mode) for _,t in ipairs(o.c) do t:SetBlendMode(mode) end; for _,t in ipairs(o.s) do t:SetBlendMode(mode) end end
    return o
end
-- Contorno de cantos arredondados (borda de 1 px, sombra interna ou foco): quartos de aro e quatro fios.
local function ringRect(parent,layer,sub,ring)
    local o={c={},s={}}
    for i=1,4 do o.c[i]=texture(parent,layer,sub,ring) end
    for i=1,4 do o.s[i]=texture(parent,layer,sub) end
    function o.Place(x,y,w,h,r,width,relative)
        relative=relative or parent
        r=math.max(0,math.min(r,w/2,h/2))
        local spots={{x,y},{x+w-r,y},{x,y+h-r},{x+w-r,y+h-r}}
        for i=1,4 do
            local c=o.c[i]
            if r>0 then c:Show(); anchor(c,relative,spots[i][1],spots[i][2],r,r); c:SetTexCoord(unpack(QUAD[i])) else c:Hide() end
        end
        anchor(o.s[1],relative,x+r,y,w-2*r,width); anchor(o.s[2],relative,x+r,y+h-width,w-2*r,width)
        anchor(o.s[3],relative,x,y+r,width,h-2*r); anchor(o.s[4],relative,x+w-width,y+r,width,h-2*r)
    end
    function o.Color(hex,alpha) for _,t in ipairs(o.c) do tint(t,hex,alpha) end; for _,t in ipairs(o.s) do tint(t,hex,alpha) end end
    function o.SetShown(value) for _,t in ipairs(o.c) do t:SetShown(value) end; for _,t in ipairs(o.s) do t:SetShown(value) end end
    return o
end
-- Coordenadas de textura giradas: fn(x, y) devolve u, v nos quatro cantos do retângulo (x, y, w, h).
local function angled(t,x,y,w,h,fn)
    local ulu,ulv=fn(x,y); local llu,llv=fn(x,y+h); local uru,urv=fn(x+w,y); local lru,lrv=fn(x+w,y+h)
    t:SetTexCoord(ulu,ulv,llu,llv,uru,urv,lru,lrv)
end
function View.New(callbacks)
    local v={}
    -- Estado e frames em tabelas (limite de upvalues do Lua 5.1).
    local st={elapsed=0,pending=false,rendering=false,focus=nil,focusables={},turn=1}
    local ui={nav={},parts={},rows={},groups={},choices={},flow={},rivets={},vines={}}
    local root=CreateFrame("Frame",nil,UIParent); root:Hide(); root:SetAllPoints(UIParent)
    root:SetFrameStrata("DIALOG"); root:EnableMouse(true); root:EnableKeyboard(false); root:SetPropagateKeyboardInput(true)
    ui.root=root
    -- Véu sobre o jogo (o livro abre sobre a cena).
    ui.shade=texture(root,"BACKGROUND",-8); tint(ui.shade,SHARED.night,.55); ui.shade:SetAllPoints()
    local cover=CreateFrame("Frame",nil,root); ui.cover=cover
    -- Capa (.cfg): sombra, couro em três faixas (os cantos ficam com a cantoneira recortada no raio 12),
    -- degradê de 160°, veios, brilho, cantoneiras e sombras internas.
    ui.coverShadow=texture(cover,"BACKGROUND",-8,"coverShadow")
    ui.leather,ui.ramp,ui.stripes,ui.coverGlow={},{},{},{}
    for i=1,3 do
        ui.leather[i]=texture(cover,"BACKGROUND",-7)
        ui.ramp[i]=texture(cover,"BACKGROUND",-6,"ramp")
        ui.stripes[i]=texture(cover,"BACKGROUND",-5,"stripe","REPEAT","REPEAT","NEAREST")
        ui.coverGlow[i]=texture(cover,"BACKGROUND",-4,"coverGlow")
    end
    ui.corners={}; for i=1,4 do ui.corners[i]=texture(cover,"BACKGROUND",-3,"corner") end
    ui.band={top=texture(cover,"BORDER",-4),bottom=texture(cover,"BORDER",-4),left=texture(cover,"BORDER",-4),right=texture(cover,"BORDER",-4),
        corners={}}
    for i=1,4 do ui.band.corners[i]=texture(cover,"BORDER",-4,i<=2 and "ring12_7" or "disk") end
    ui.rimWide=ringRect(cover,"BORDER",-3,"ring12_8")
    ui.rimDark=ringRect(cover,"BORDER",-2,"ring12_7")
    ui.rim=ringRect(cover,"BORDER",-1,"ring12_2")
    -- Páginas (.nb-page): papel em degradê, brilho, sombra interna da lombada e ruído em MOD.
    local book=CreateFrame("Frame",nil,cover); ui.book=book
    local left=CreateFrame("Frame",nil,book); local right=CreateFrame("Frame",nil,book)
    ui.left,ui.right=left,right
    for _,page in ipairs({left,right}) do
        page.paper=roundRect(page,"BACKGROUND",-8)
        page.glow=texture(page,"BACKGROUND",-7,page==left and "pageLeftGlow" or "pageRightGlow")
        page.shade=texture(page,"BACKGROUND",-6,page==left and "pageLeftShade" or "pageRightShade")
        page.noise=texture(page,"BACKGROUND",-5,"paperNoise","REPEAT","REPEAT")
        page.noise:SetBlendMode("MOD")
    end
    -- Conteúdo de cada página (z-index 1 do mockup: acima do papel e do ruído).
    local leftContent=CreateFrame("Frame",nil,left); leftContent:SetAllPoints(); ui.leftContent=leftContent
    local rightContent=CreateFrame("Frame",nil,right); rightContent:SetAllPoints(); ui.rightContent=rightContent
    -- Ornamentos (::before, z-index 3) e fita (z-index 4): acima das páginas.
    local ornaments=CreateFrame("Frame",nil,cover); ornaments:SetAllPoints(); ornaments:EnableMouse(false)
    ornaments:SetFrameLevel(cover:GetFrameLevel()+30); ui.ornaments=ornaments
    ui.allianceRing=ringRect(ornaments,"ARTWORK",-3,"ring9_1")
    ui.allianceDark=ringRect(ornaments,"ARTWORK",-4,"ring8_3")
    ui.allianceGlow=ringRect(ornaments,"ARTWORK",-5,"ring8_4")
    ui.vine=texture(ornaments,"ARTWORK",0,"vine","REPEAT","CLAMP")
    ui.spikes=texture(ornaments,"ARTWORK",0,"spikes","REPEAT","CLAMP")
    ui.ribbon=texture(ornaments,"OVERLAY",0,"ribbon")
    -- Índice (página esquerda).
    ui.crestShadow=leftContent:CreateTexture(nil,"ARTWORK",nil,-1)
    ui.emblem=leftContent:CreateTexture(nil,"ARTWORK",nil,0)
    ui.emblemMask=leftContent:CreateMaskTexture(); ui.emblemMask:SetTexture(CIRCLE); ui.emblemMask:SetAllPoints(ui.emblem)
    ui.shadowMask=leftContent:CreateMaskTexture(); ui.shadowMask:SetTexture(CIRCLE); ui.shadowMask:SetAllPoints(ui.crestShadow)
    ui.brand,ui.brandNote=label(leftContent),label(leftContent)
    ui.rules={texture(leftContent,"ARTWORK"),texture(leftContent,"ARTWORK"),texture(leftContent,"ARTWORK",0,"diamond")}
    local indexScroll=CreateFrame("ScrollFrame",nil,leftContent); local indexChild=CreateFrame("Frame",nil,indexScroll)
    indexScroll:SetScrollChild(indexChild); indexScroll:EnableMouseWheel(true)
    indexChild:SetPoint("TOPLEFT",indexScroll,"TOPLEFT",0,0)
    ui.indexScroll,ui.indexChild=indexScroll,indexChild
    ui.indexThumb=roundRect(leftContent,"OVERLAY",0)
    local foot=CreateFrame("Frame",nil,leftContent); ui.indexFoot=foot
    -- Página do capítulo (direita): cabeçalho, opções, rodapé e carimbo.
    local head=CreateFrame("Frame",nil,rightContent); ui.head=head
    ui.kicker,ui.title,ui.lead=label(head),label(head),label(head)
    local optionScroll=CreateFrame("ScrollFrame",nil,rightContent); local child=CreateFrame("Frame",nil,optionScroll)
    optionScroll:SetScrollChild(child); optionScroll:EnableMouseWheel(true); optionScroll:EnableMouse(true)
    child:SetPoint("TOPLEFT",optionScroll,"TOPLEFT",0,0)
    ui.optionScroll,ui.child=optionScroll,child
    ui.optionThumb=roundRect(rightContent,"OVERLAY",0)
    local footer=CreateFrame("Frame",nil,rightContent); ui.footer=footer
    ui.footerRule=texture(footer,"ARTWORK"); ui.saved=label(footer)
    local stamp=addon.BookStamp.New(rightContent,rightContent:GetFrameLevel()+12); ui.stamp=stamp
    -- Foco de teclado (:focus-visible): contorno de 2 no selo, 3 de afastamento, raio do controle + 3.
    local focusFrame=CreateFrame("Frame",nil,cover); focusFrame:SetAllPoints(); focusFrame:EnableMouse(false)
    focusFrame:SetFrameLevel(cover:GetFrameLevel()+25); ui.focusFrame=focusFrame
    ui.focusRings={}
    for _,ring in ipairs({"ring5_2","ring6_2","ring7_2","ring16_2"}) do ui.focusRings[ring]=ringRect(focusFrame,"OVERLAY",0,ring); ui.focusRings[ring].SetShown(false) end
    ui.focusSquare=ringRect(focusFrame,"OVERLAY",0,"ring5_2"); ui.focusSquare.SetShown(false)
    local waiting=CreateFrame("Frame",nil,cover); waiting:SetAllPoints(); waiting:EnableMouse(true)
    waiting:SetFrameLevel(cover:GetFrameLevel()+40); waiting:Hide(); ui.waiting=waiting
    ui.loading=label(waiting); ui.loading:SetPoint("CENTER",cover,"CENTER",0,0)
    ui.loading:SetSize(340,40); ui.loading:SetJustifyH("CENTER"); ui.loading:SetText(addon.Text.configLoading)
    local menu=CreateFrame("Frame",nil,rightContent); menu:Hide(); menu:SetFrameLevel(rightContent:GetFrameLevel()+20); ui.menu=menu
    ui.menuFill=roundRect(menu,"BACKGROUND",0); ui.menuEdge=ringRect(menu,"BORDER",0,"ring4_1")
    -- Confirmação de ação de perfil (restaurar e apagar): folha do mesmo papel sobre o livro.
    local confirm=CreateFrame("Frame",nil,cover); confirm:SetAllPoints(); confirm:Hide(); confirm:EnableMouse(true)
    confirm:SetFrameLevel(cover:GetFrameLevel()+35); ui.confirm=confirm
    ui.confirmShade=texture(confirm,"BACKGROUND",-8); tint(ui.confirmShade,SHARED.night,.65); ui.confirmShade:SetAllPoints()
    local confirmPaper=CreateFrame("Frame",nil,confirm); ui.confirmPaper=confirmPaper
    ui.confirmBase=roundRect(confirmPaper,"BACKGROUND",0)
    ui.confirmTitle,ui.confirmText=label(confirmPaper),label(confirmPaper)
    local function safe(fn,stage)
        return function(...)
            local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
            if not ok then callbacks.Error(a,stage or "configuration_callback"); return end
            return a,b
        end
    end
    local function font(object,role,hex,alpha)
        local _,ready=addon.FontAPI.Apply(object,role,st.t[role])
        if not ready then error("font_pending",0) end
        if hex then ink(object,hex,alpha) end
        object:SetShadowOffset(0,0)
    end
    -- Texto com largura dada; devolve altura e largura natural. A altura da região ganha folga
    -- (o texto fica no topo): nunca fica menor que o texto medido, o que truncaria a última linha.
    local function text(object,value,role,width,lineHeight)
        if value==nil or value=="" then object:SetText(""); object:Hide(); return 0,0 end
        local size=st.t[role]
        font(object,role)
        object:SetSpacing(lineHeight and math.max(0,size*(lineHeight-NORMAL)) or 0)
        if object:GetNumPoints()==0 then object:SetPoint("TOPLEFT",object:GetParent(),"TOPLEFT",0,0) end
        object:SetWidth(math.max(1,width)); object:SetHeight(100000); object:Show()
        object:SetText(value)
        local height=object:GetStringHeight()
        if issecretvalue and issecretvalue(height) or type(height)~="number" or height<=0 or height>=math.huge then error("layout_unavailable") end
        local natural=math.min(width,object:GetUnboundedStringWidth())
        object:SetHeight(math.ceil(height)+size*.35)
        return height,natural
    end
    -- Rótulo de uma linha com a largura medida (+1 de folga): botões, numerais, páginas, valores.
    local function line(object,value,role,hex,alpha)
        font(object,role,hex,alpha); object:SetWordWrap(false); object:SetSpacing(0)
        -- Sem âncora, o cliente pode medir 0: ancora provisoriamente; quem chama posiciona depois.
        if object:GetNumPoints()==0 then object:SetPoint("TOPLEFT",object:GetParent(),"TOPLEFT",0,0) end
        object:SetWidth(100000); object:SetHeight(st.t[role]*2); object:Show(); object:SetText(value)
        local width=math.ceil(object:GetUnboundedStringWidth())+1
        local height=st.t[role]*NORMAL
        object:SetWidth(width); object:SetHeight(math.ceil(height)+st.t[role]*.35)
        return width,height
    end
    local function thumbBar(thumb,frame,x,y,height)
        local k=st.layout.scale
        local range=frame:GetVerticalScrollRange(); local h=frame:GetHeight()
        if range<=1 then thumb.SetShown(false); return end
        local size=math.max(24*k,h*h/(h+range))
        thumb.SetShown(true)
        thumb.Place(x,y+(frame:GetVerticalScroll()/range)*(h-size),6*k,size,3*k)
        thumb.Color(st.theme.bookPaperShade,1)
    end
    local function scrollbars()
        if not st.layout or not st.geometry then return end
        local g=st.geometry
        thumbBar(ui.indexThumb,indexScroll,g.indexThumbX,g.indexTop,g.indexHeight)
        thumbBar(ui.optionThumb,optionScroll,g.optionThumbX,g.optionTop,g.optionHeight)
    end
    local function wheel(frame,delta)
        frame:SetVerticalScroll(math.max(0,math.min(frame:GetVerticalScrollRange(),frame:GetVerticalScroll()-delta*40*st.layout.scale)))
        scrollbars()
    end
    indexScroll:SetScript("OnMouseWheel",safe(wheel)); optionScroll:SetScript("OnMouseWheel",safe(wheel))
    -- Passagem do mouse do mockup: fundo rgba(80,50,20,.08) no índice e nos botões, cor de tinta na seleção.
    local function hover(frame,callback)
        local previousEnter,previousLeave=frame:GetScript("OnEnter"),frame:GetScript("OnLeave")
        frame:SetScript("OnEnter",safe(function(...) if previousEnter then previousEnter(...) end; frame.hovered=true; callback(frame) end,"configuration_hover"))
        frame:SetScript("OnLeave",safe(function(...) if previousLeave then previousLeave(...) end; frame.hovered=false; callback(frame) end,"configuration_hover"))
    end
    -- Botão do papel (.cfg .cfg-btn): borda de 1 em mix(selo 70%, preto), raio 3; o principal tem degradê
    -- mix(selo 82%, branco) → selo e sombra 0 1px 2px.
    local function button(parent)
        local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp")
        b.shadow=roundRect(b,"BACKGROUND",-2); b.fill=roundRect(b,"BACKGROUND",0); b.edge=ringRect(b,"BORDER",0,"ring3_1")
        b.label=label(b); b.label:SetJustifyH("LEFT"); b.label:SetJustifyV("TOP"); b.label:SetWordWrap(false)
        b.icon=texture(b,"ARTWORK",0,"arrows"); b.icon:Hide()
        hover(b,function(self) if self.paintFill then self.paintFill() end end)
        return b
    end
    local function formatButton(b,caption,primary,icon)
        local k,size=st.layout.scale,st.t.bookButton
        local theme=st.theme
        local textWidth,textHeight=line(b.label,caption,"bookButton",primary and ON_SEAL or INK)
        local padX,padY=1.15*size,.55*size
        local iconWidth=icon and (15*k+7*k) or 0
        local width=math.ceil(textWidth+2*padX+iconWidth+2*k); local height=math.ceil(textHeight+2*padY+2*k)
        b:SetSize(width,height)
        anchor(b.label,b,k+padX+iconWidth,k+padY)
        if icon then b.icon:Show(); anchor(b.icon,b,k+padX,(height-15*k)/2,15*k,15*k); tint(b.icon,primary and ON_SEAL or INK) else b.icon:Hide() end
        b.fill.Place(0,0,width,height,3*k); b.edge.Place(0,0,width,height,3*k,k); b.edge.Color(cssMix(theme.bookSeal,.7,"000000"),1)
        b.shadow.Place(0,k,width,height,3*k); b.shadow.SetShown(primary==true); b.shadow.Color("000000",.25)
        b.paintFill=function()
            if primary then b.fill.Color(cssMix(theme.bookSeal,.82,"ffffff"),1,theme.bookSeal,1)
            else b.fill.Color(LINE,b.hovered and .08 or 0) end
        end
        b.paintFill(); b.primary=primary; b.radius=3
        return width,height
    end
    local function showStamp(textValue,hold) stamp.Show(textValue,hold) end
    -- Aviso da opção (stamp: chave de addon.Text; stampArg: o que entra no %s).
    local function note(spec)
        local value=spec.stamp and addon.Text[spec.stamp]
        if value and spec.stampArg then value=string.format(value,spec.stampArg) end
        return value
    end
    v.Stamp=showStamp
    local function written(ok,code,note)
        if ok then showStamp(note or addon.Text.configStamp,note and 2.2 or 1.4) end
        return ok,code
    end
    local footerButtons={edit=button(footer),reset=button(footer),back=button(footer)}
    ui.footerButtons=footerButtons
    footerButtons.edit:SetScript("OnClick",safe(function() callbacks.EditMode() end))
    footerButtons.reset:SetScript("OnClick",safe(function() written(callbacks.Reset(),nil,addon.Text.configStampReset) end))
    footerButtons.back:SetScript("OnClick",safe(callbacks.Close))
    local accept,cancel=button(confirmPaper),button(confirmPaper)
    ui.accept,ui.cancel=accept,cancel
    accept:SetScript("OnClick",safe(function()
        local callback=st.confirmation; st.confirmation=nil; confirm:Hide()
        if callback then written(callback()) end
    end,"configuration_confirm"))
    cancel:SetScript("OnClick",safe(function() st.confirmation=nil; confirm:Hide() end))
    -- "×" de fechar, fora da capa (o livro abre sobre o jogo).
    local xClose=CreateFrame("Button",nil,root); xClose:RegisterForClicks("LeftButtonUp"); ui.xClose=xClose
    xClose.label=label(xClose); xClose.label:SetWordWrap(false)
    xClose:SetScript("OnClick",safe(callbacks.Close))
    hover(xClose,function(self) self.label:SetAlpha(self.hovered and 1 or .8) end)
    local function row(index)
        local r=ui.rows[index]; if r then return r end
        r=CreateFrame("Frame",nil,child); r.title=label(r); r.description=label(r)
        r.rule=texture(r,"ARTWORK"); r.value=label(r); r.badge=label(r); r.badgeEdge=ringRect(r,"ARTWORK",0,"ring9_1")
        r:EnableMouse(true)
        ui.rows[index]=r; return r
    end
    local controls={}
    -- Interruptor (.cfg .c-sw): trilho 54×26 em pílula, pino de 20 em degradê radial que anda 28.
    controls.switch=function(r)
        local b=CreateFrame("Button",nil,r); b:RegisterForClicks("LeftButtonUp")
        b.fill=texture(b,"ARTWORK",-2,"switchFill"); b.edge=texture(b,"ARTWORK",-1,"switchEdge")
        b.knobShadow=texture(b,"ARTWORK",0,"knobShadow"); b.knob=texture(b,"ARTWORK",1,"knobBase"); b.knobLight=texture(b,"ARTWORK",2,"knobLight")
        b:SetScript("OnClick",safe(function() if r.spec.enabled then menu:Hide(); written(callbacks.Write(r.spec.id,not r.spec.value)) end end))
        return b
    end
    -- Controle deslizante (.cfg .c-range): fio de 170×2 com o selo até o valor, losango a2 de 14 girado,
    -- valor em 14 seminegrito com largura mínima de 3,6em.
    controls.slider=function(r)
        local f=CreateFrame("Slider",nil,r); f:SetOrientation("HORIZONTAL"); f:EnableMouse(true)
        f.track=roundRect(f,"ARTWORK",-2); f.fill=roundRect(f,"ARTWORK",-1)
        f.knob=f:CreateTexture(nil,"OVERLAY",nil,-3); f.knob:SetTexture(WHITE); f.knob:SetAlpha(0); f:SetThumbTexture(f.knob)
        f.thumbShadow=texture(f,"OVERLAY",-2,"thumbShadow"); f.thumbFill=texture(f,"OVERLAY",-1,"thumbFill"); f.thumbEdge=texture(f,"OVERLAY",0,"thumbEdge")
        f.output=label(f); f.output:SetJustifyH("RIGHT")
        f:SetScript("OnValueChanged",safe(function(_,value)
            if st.rendering or not r.spec.enabled then return end
            local d=r.spec.definition; local step=d.step or 1
            value=math.max(d.min,math.min(d.max,d.min+math.floor((value-d.min)/step+.5)*step))
            written(callbacks.Write(r.spec.id,value))
        end))
        return f
    end
    -- Lista suspensa (escolhas que não cabem como seleção segmentada), no estilo do campo de texto.
    local function openMenu(b,r)
        if not r.spec.enabled then return end
        local values=r.spec.definition.values
        local k=st.layout.scale
        local items={}
        local width=b:GetWidth()
        for i,choice in ipairs(values) do
            local item=ui.choices[i]
            if not item then item=button(menu); ui.choices[i]=item end
            item:Show()
            local w,h=formatButton(item,choice.text,choice.value==r.spec.value)
            item.edge.SetShown(false); width=math.max(width,w); items[i]=h
            local value,id=choice.value,r.spec.id
            item:SetScript("OnClick",safe(function() menu:Hide(); written(callbacks.Write(id,value)) end))
        end
        local y=4*k
        for i=1,#values do local item=ui.choices[i]; item:SetWidth(width-8*k); item.fill.Place(0,0,width-8*k,items[i],3*k); item.paintFill(); anchor(item,menu,4*k,y); y=y+items[i] end
        for i=#values+1,#ui.choices do ui.choices[i]:Hide() end
        menu:ClearAllPoints(); menu:SetPoint("TOPRIGHT",b,"BOTTOMRIGHT",0,-2*k); menu:SetSize(width,y+4*k); menu:Show()
        ui.menuFill.Place(0,0,width,y+4*k,4*k); ui.menuFill.Color(st.theme.bookPaper,1)
        ui.menuEdge.Place(0,0,width,y+4*k,4*k,k); ui.menuEdge.Color(LINE_DARK,.35)
    end
    controls.select=function(r)
        local b=button(r)
        b.arrow=b:CreateTexture(nil,"OVERLAY"); b.arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        b:SetScript("OnClick",safe(function() openMenu(b,r) end))
        return b
    end
    -- Seleção segmentada (.cfg .c-seg): fundo rgba(80,50,20,.08), contorno interno de 1, raio 4, padding 2;
    -- botões 15 peso 500 com padding 4 11, o escolhido no degradê do selo.
    controls.segments=function(r)
        local f=CreateFrame("Frame",nil,r); f.items={}
        f.fill=roundRect(f,"BACKGROUND",0); f.edge=ringRect(f,"BORDER",0,"ring4_1")
        return f
    end
    -- Campo de texto (.c-text): sublinhado de 1 em rgba(60,35,15,.5), selo com foco; código (.c-code) em caixa.
    controls.text=function(r)
        local edit=CreateFrame("EditBox",nil,r)
        edit:SetAutoFocus(false); edit:SetMultiLine(false); edit:EnableMouse(true)
        edit.line=texture(edit,"ARTWORK"); edit.box=roundRect(edit,"BACKGROUND",0); edit.edge=ringRect(edit,"BORDER",0,"ring4_1")
        edit:SetScript("OnEditFocusGained",function(self)
            menu:Hide(); self:HighlightText(); self.focused=true; if self.paintLine then self.paintLine() end
        end)
        edit:SetScript("OnEditFocusLost",function(self) self.focused=false; if self.paintLine then self.paintLine() end end)
        edit:SetScript("OnEscapePressed",safe(callbacks.Close))
        edit:SetScript("OnEnterPressed",safe(function(self)
            -- Gravação ao confirmar (renomear perfil): só com Enter.
            if r.spec.commit and r.spec.enabled then written(callbacks.Write(r.spec.id,self:GetText())) end
            self:ClearFocus()
        end))
        edit:SetScript("OnTabPressed",safe(function(self) self:ClearFocus(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1) end))
        edit:SetScript("OnTextChanged",safe(function(self,userInput)
            if st.rendering or not userInput then return end
            if r.spec.readOnly and not r.spec.writeKey or r.spec.soon then self:SetText(tostring(r.spec.value or "")); self:HighlightText(); return end
            if r.spec.commit then return end
            local ok=callbacks.Write(r.spec.id,self:GetText())
            if not ok then ui.saved:SetText(addon.Text.configInvalid) end
        end))
        return edit
    end
    controls.action=function(r)
        local b=button(r)
        b:SetScript("OnClick",safe(function()
            if r.spec.enabled then written(callbacks.Action(r.spec.id),nil,note(r.spec)) end
        end))
        return b
    end
    -- Cartão de perfil pronto (.cfg .c-presets button): fundo rgba(80,50,20,.06), contorno interno de 1
    -- em rgba(80,50,20,.22), raio 4; ao passar o mouse, contorno e filete de 3 no selo.
    controls.card=function(r)
        local b=CreateFrame("Button",nil,r); b:RegisterForClicks("LeftButtonUp")
        b.fill=roundRect(b,"BACKGROUND",0); b.edge=ringRect(b,"BORDER",0,"ring4_1"); b.bar=texture(b,"BORDER",1)
        b.heading,b.note=label(b),label(b)
        b:SetScript("OnClick",safe(function()
            if r.spec.enabled then
                written(callbacks.Action(r.spec.id),nil,note(r.spec))
            end
        end))
        hover(b,function(self) if self.paintEdge then self.paintEdge() end end)
        return b
    end
    local function widgetKind(spec)
        if spec.kind=="action" and spec.style=="card" then return "card" end
        if spec.kind=="select" and spec.segmented then return "segments" end
        return spec.kind
    end
    local function control(r)
        r.widgets=r.widgets or {}
        local kind=widgetKind(r.spec)
        for key,widget in pairs(r.widgets) do if key~=kind then widget:Hide() end end
        if not controls[kind] then return end
        local w=r.widgets[kind]
        if not w then w=controls[kind](r); r.widgets[kind]=w end
        w:Show(); return w
    end
    local function probe()
        local p=ui.probe or label(rightContent); ui.probe=p
        p:ClearAllPoints(); p:SetPoint("TOPLEFT",rightContent,"TOPLEFT",0,0); p:Show()
        return p
    end
    local function measure(value,role)
        local p=probe(); local width=line(p,value,role); p:SetText(""); p:Hide(); return width
    end
    -- Largura natural da seleção segmentada.
    local function segmentWidth(spec)
        local k,size=st.layout.scale,st.t.bookSegment
        local total=4*k
        for _,choice in ipairs(spec.definition.values or {}) do total=total+measure(choice.text,"bookSegment")+22/15*size end
        return total
    end
    local function arrangeSegments(r,f)
        local spec,k=r.spec,st.layout.scale
        local theme=st.theme
        local values=spec.definition.values or {}
        local size=st.t.bookSegment
        local height=math.ceil(size*NORMAL+8/15*size+4*k)
        local x=2*k
        for i,choice in ipairs(values) do
            local item=f.items[i]
            if not item then
                item=CreateFrame("Button",nil,f); item:RegisterForClicks("LeftButtonUp"); f.items[i]=item
                item.shadow=roundRect(item,"BACKGROUND",-1); item.fill=roundRect(item,"BACKGROUND",0)
                item.label=label(item); item.label:SetWordWrap(false)
                local index=i
                item:SetScript("OnClick",safe(function()
                    local current=r.spec.definition.values[index]
                    if r.spec.enabled and current then written(callbacks.Write(r.spec.id,current.value)) end
                end))
                hover(item,function(self) if self.paintLabel then self.paintLabel() end end)
            end
            item:Show()
            local chosen=choice.value==spec.value
            local w=line(item.label,choice.text,"bookSegment",chosen and ON_SEAL or SOFT)
            local itemWidth=w-1+22/15*size
            anchor(item,f,x,2*k,itemWidth,height-4*k)
            anchor(item.label,item,11/15*size,4/15*size)
            item.fill.Place(0,0,itemWidth,height-4*k,3*k); item.fill.SetShown(chosen)
            item.fill.Color(cssMix(theme.bookSeal,.82,"ffffff"),1,theme.bookSeal,1)
            item.shadow.Place(0,k,itemWidth,height-4*k,3*k); item.shadow.SetShown(chosen); item.shadow.Color("000000",.3)
            item.paintLabel=function() ink(item.label,chosen and ON_SEAL or (item.hovered and spec.enabled) and INK or SOFT) end
            item.paintLabel()
            item:SetEnabled(spec.enabled); item.radius=3
            x=x+itemWidth
        end
        for i=#values+1,#f.items do f.items[i]:Hide() end
        f:SetSize(x+2*k,height)
        f.fill.Place(0,0,x+2*k,height,4*k); f.fill.Color(LINE,.08)
        f.edge.Place(0,0,x+2*k,height,4*k,k); f.edge.Color(LINE_DARK,.3)
        f:SetAlpha(spec.soon and .5 or 1); f.radius=4
        return x+2*k,height
    end
    local function sliderText(spec)
        local value=spec.value or 0
        local textValue=tostring(value):gsub("%.",",")
        if spec.suffix=="%" then return tostring(math.floor(value+.5)).."%" end
        return textValue..(spec.suffix or "")
    end
    -- Desenha o controle e devolve a largura e a altura que ele ocupa na linha.
    local function arrangeControl(r,b,width)
        local spec,k=r.spec,st.layout.scale
        local theme=st.theme
        local enabled=spec.enabled or spec.kind=="text" and spec.readOnly and not spec.soon
        local kind=widgetKind(spec)
        if kind=="segments" then return arrangeSegments(r,b) end
        if spec.kind=="text" or spec.kind=="slider" then
            if enabled then b:Enable() else b:Disable() end
        else b:SetEnabled(enabled) end
        b:SetAlpha(spec.soon and .5 or 1)
        if kind=="card" then
            local padX,padY=14*k,12*k
            anchor(b.heading,b,padX,padY); local hh=text(b.heading,spec.title,"bookPresetTitle",width-2*padX); ink(b.heading,INK)
            anchor(b.note,b,padX,padY+hh+3*k); local nh=text(b.note,spec.description or "","bookPresetNote",width-2*padX,1.35); ink(b.note,SOFT)
            local height=padY*2+hh+(spec.description and nh+3*k or 0)
            b:SetSize(width,height)
            b.fill.Place(0,0,width,height,4*k); b.fill.Color(LINE,.06)
            b.edge.Place(0,0,width,height,4*k,k)
            anchor(b.bar,b,0,0,3*k,height)
            b.paintEdge=function()
                local on=b.hovered and spec.enabled
                b.edge.Color(on and theme.bookSeal or LINE,on and 1 or .22); b.bar:SetShown(on); tint(b.bar,theme.bookSeal)
            end
            b.paintEdge(); b.radius=4
            return width,height
        elseif spec.kind=="switch" then
            b:SetSize(54*k,26*k)
            local fill,edge=b.fill,b.edge
            anchor(fill,b,0,0,54*k,26*k); anchor(edge,b,0,0,54*k,26*k)
            if spec.value then tint(fill,theme.bookSeal,.3) else tint(fill,LINE,.16) end
            tint(edge,LINE_DARK,.45)
            local x=(spec.value and 28 or 0)*k
            local pad=ART.knobBase.pad*k; local box=ART.knobBase.css*k
            anchor(b.knob,b,3*k+x-pad,3*k-pad,box,box); anchor(b.knobLight,b,3*k+x-pad,3*k-pad,box,box); anchor(b.knobShadow,b,3*k+x-pad,3*k-pad,box,box)
            -- Desligado: #f3e9d2 → #b7a27c; ligado: mix(selo 55%, branco) → selo.
            tint(b.knob,spec.value and theme.bookSeal or SHARED.knobDark)
            tint(b.knobLight,spec.value and cssMix(theme.bookSeal,.55,"ffffff") or SHARED.knobLight)
            b.wax=b.knob; b.radius=13
            return 54*k,26*k
        elseif spec.kind=="slider" then
            local d=spec.definition
            local outputWidth=math.max(3.6*st.t.bookValue,measure(sliderText(spec),"bookValue"))
            local trackWidth=170*k
            b:SetSize(trackWidth,14*k)
            b:SetMinMaxValues(d.min,d.max); b:SetValueStep(d.step or 1); b:SetObeyStepOnDrag(true)
            b.knob:SetSize(14*k,14*k)
            b:SetValue(spec.value)
            local p=(d.max>d.min) and (spec.value-d.min)/(d.max-d.min) or 0
            b.track.Place(0,6*k,trackWidth,2*k,2*k); b.track.Color(LINE,.3)
            b.fill.Place(0,6*k,math.max(2*k,trackWidth*p),2*k,2*k); b.fill.Color(theme.bookSeal,1)
            -- O polegar do navegador anda de 7 a 163 (metade dos 14 de cada lado).
            local cx=7*k+(trackWidth-14*k)*p; local box=ART.thumbFill.css*k
            for _,t in ipairs({b.thumbShadow,b.thumbFill,b.thumbEdge}) do anchor(t,b,cx-box/2,7*k-box/2,box,box) end
            tint(b.thumbFill,theme.secondary); tint(b.thumbEdge,LINE_DARK,.6)
            local _,oh=line(b.output,sliderText(spec),"bookValue",INK)
            b.output:SetJustifyH("RIGHT"); b.output:SetWidth(outputWidth)
            anchor(b.output,b,trackWidth+12*k,7*k-oh/2)
            b.radius=2
            return trackWidth+12*k+outputWidth,math.max(14*k,oh)
        elseif spec.kind=="select" then
            local caption=""
            for _,choice in ipairs(spec.definition.values or {}) do if choice.value==spec.value then caption=choice.text end end
            local _,lh=line(b.label,caption,"body",INK)
            local height=math.ceil(lh+8*k)
            b:SetSize(width,height); anchor(b.label,b,2*k,4*k)
            b.fill.Place(0,0,width,height,0); b.fill.Color(LINE,0); b.paintFill=function() b.fill.Color(LINE,b.hovered and .08 or 0) end
            b.edge.SetShown(false); b.shadow.SetShown(false)
            b.arrow:ClearAllPoints(); b.arrow:SetPoint("RIGHT",b,"RIGHT",0,0); b.arrow:SetSize(20*k,20*k); tint(b.arrow,SOFT)
            if not b.underline then b.underline=texture(b,"ARTWORK") end
            anchor(b.underline,b,0,height-k,width,k); tint(b.underline,LINE_DARK,.5); b.radius=0
            return width,height
        elseif spec.kind=="text" then
            local multiline=spec.multiline==true
            font(b,multiline and "bookCode" or "body",INK)
            b:SetMaxLetters(multiline and 4096 or spec.definition.maxLength or 512)
            b:SetMultiLine(multiline)
            if not b:HasFocus() then b:SetText(tostring(spec.value or spec.placeholder or "")); b:SetCursorPosition(0) end
            if (spec.soon or multiline) and (spec.value==nil or spec.value=="") and not b:HasFocus() then b:SetText(spec.placeholder or "") end
            local height
            if multiline then
                -- .c-code: três linhas de 12/1,45, padding 10 12, raio 4, fundo branco a 45%.
                height=math.ceil(3*st.t.bookCode*1.45+20*k+2*k)
                b:SetSize(width,height); b:SetTextInsets(12*k,12*k,10*k,10*k)
                b.box.SetShown(true); b.edge.SetShown(true); b.line:Hide()
                b.box.Place(0,0,width,height,4*k); b.box.Color("ffffff",.45)
                b.edge.Place(0,0,width,height,4*k,k); b.edge.Color(LINE_DARK,.35)
                b.radius=4
            else
                height=math.ceil(st.t.body*NORMAL+8*k+k)
                b:SetSize(width,height); b:SetTextInsets(2*k,2*k,4*k,4*k)
                b.box.SetShown(false); b.edge.SetShown(false); b.line:Show()
                b.paintLine=function() anchor(b.line,b,0,height-k,width,k); if b.focused then tint(b.line,theme.bookSeal) else tint(b.line,LINE_DARK,.5) end end
                b.paintLine(); b.radius=0
            end
            return width,height
        elseif spec.kind=="action" then
            local w,h=formatButton(b,spec.button or spec.title,spec.primary)
            return w,h
        end
        return 0,0
    end
    -- Couro, cantoneiras, aros, ornamento e páginas pelo tema (refeitos a cada render).
    local function dress()
        local theme,L=st.theme,st.layout
        local k,w,h=L.scale,L.width,L.height
        cover:SetSize(w,h)
        local shadow=ART.coverShadow
        anchor(ui.coverShadow,cover,-shadow.padX*k,-shadow.padTop*k,w+2*shadow.padX*k,h+shadow.padTop*k+shadow.padBottom*k)
        -- Couro em cruz (sem os quatro cantos de 12, que ficam com a cantoneira).
        local r=12*k
        local pieces={{r,0,w-2*r,r},{0,r,w,h-2*r},{r,h-r,w-2*r,r}}
        -- linear-gradient(160deg): direção (sen 160°, −cos 160°) com y para baixo; comprimento da linha
        -- do degradê = |w·sen| + |h·cos|. A rampa vai de 1 (cover1) a 0 (cover2 por baixo).
        local angle=math.rad(160)
        local dx,dy=math.sin(angle),-math.cos(angle)
        local length=math.abs(w*dx)+math.abs(h*dy)
        local function ramp(x,y)
            local t=((x-w/2)*dx+(y-h/2)*dy)/length+.5
            return (math.max(0,math.min(1,t))*255+.5)/256,.5
        end
        -- Veios: repeating-linear-gradient(115deg), período de 6 px.
        local sa=math.rad(115); local sx,sy=math.sin(sa),-math.cos(sa)
        local function stripe(x,y) return (x*sx+y*sy)/(6*k),(-x*sy+y*sx)/(6*k) end
        for i,p in ipairs(pieces) do
            anchor(ui.leather[i],cover,p[1],p[2],p[3],p[4]); tint(ui.leather[i],theme.cover2)
            anchor(ui.ramp[i],cover,p[1],p[2],p[3],p[4]); tint(ui.ramp[i],theme.cover1); angled(ui.ramp[i],p[1],p[2],p[3],p[4],ramp)
            anchor(ui.stripes[i],cover,p[1],p[2],p[3],p[4]); angled(ui.stripes[i],p[1],p[2],p[3],p[4],stripe)
            anchor(ui.coverGlow[i],cover,p[1],p[2],p[3],p[4])
            ui.coverGlow[i]:SetTexCoord(p[1]/w,(p[1]+p[3])/w,p[2]/h,(p[2]+p[4])/h)
        end
        -- Cantoneiras de 38: a2 e o fio mix(a2 40%, preto) já estão na textura (branco e cinza 0,4).
        local size=38*k
        local flips={{0,1,0,1},{1,0,0,1},{0,1,1,0},{1,0,1,0}}
        local spots={{0,0},{w-size,0},{0,h-size},{w-size,h-size}}
        for i,t in ipairs(ui.corners) do
            anchor(t,cover,spots[i][1],spots[i][2],size,size); t:SetTexCoord(unpack(flips[i])); tint(t,theme.secondary)
        end
        -- Sombras internas: 2 px na cor do aro, 7 px de preto e 8 px de a2 a 25% (Horda: faixa vermelha
        -- deslocada 6 para cima no lugar dos 8 px).
        local band=theme.coverBand
        ui.rimWide.SetShown(not band)
        if not band then ui.rimWide.Place(0,0,w,h,r,8*k); ui.rimWide.Color(theme.secondary,.25) end
        ui.rimDark.Place(0,0,w,h,r,7*k); ui.rimDark.Color("000000",theme.coverInset)
        ui.rim.Place(0,0,w,h,r,2*k); ui.rim.Color(theme.coverRim,theme.coverRimAlpha)
        for _,t in pairs({ui.band.top,ui.band.bottom,ui.band.left,ui.band.right}) do t:SetShown(band~=nil) end
        for _,t in ipairs(ui.band.corners) do t:SetShown(band~=nil) end
        if band then
            anchor(ui.band.top,cover,r,0,w-2*r,k); anchor(ui.band.bottom,cover,r,h-13*k,w-2*r,13*k)
            anchor(ui.band.left,cover,0,r,7*k,h-r-13*k); anchor(ui.band.right,cover,w-7*k,r,7*k,h-r-13*k)
            local cs={{0,0},{w-r,0},{0,h-13*k},{w-r,h-13*k}}
            for i,t in ipairs(ui.band.corners) do
                anchor(t,cover,cs[i][1],cs[i][2],r,i<=2 and r or 13*k)
                if i<=2 then t:SetTexCoord(unpack(QUAD[i])) else t:SetTexCoord(QUAD[i][1],QUAD[i][2],.5,1) end
            end
            for _,t in pairs({ui.band.top,ui.band.bottom,ui.band.left,ui.band.right}) do tint(t,band) end
            for _,t in ipairs(ui.band.corners) do tint(t,band) end
        end
        -- Ornamento de topo de cada tema (::before).
        local ornament=theme.ornament
        ui.allianceRing.SetShown(ornament=="frame"); ui.allianceDark.SetShown(ornament=="frame"); ui.allianceGlow.SetShown(ornament=="frame")
        if ornament=="frame" then
            -- inset 5, borda de 1 em a2 a 70%, raio 9; sombras internas de 3 (preto 25%) e 4 (a2 a 40%).
            ui.allianceRing.Place(5*k,5*k,w-10*k,h-10*k,9*k,k); ui.allianceRing.Color(theme.secondary,.7)
            ui.allianceDark.Place(6*k,6*k,w-12*k,h-12*k,8*k,3*k); ui.allianceDark.Color("000000",.25)
            ui.allianceGlow.Place(6*k,6*k,w-12*k,h-12*k,8*k,4*k); ui.allianceGlow.Color(theme.secondary,.4)
        end
        ui.vine:SetShown(ornament=="vine"); ui.spikes:SetShown(ornament=="spikes")
        if ornament=="vine" then
            local a=ART.vine; local span=w-120*k
            anchor(ui.vine,cover,60*k,(-4-a.padTop)*k,span,(16+a.padTop+a.padBottom)*k)
            ui.vine:SetTexCoord(0,span/(a.tile*k),0,a.v)
        elseif ornament=="spikes" then
            local a=ART.spikes; local span=w-100*k
            anchor(ui.spikes,cover,50*k,(-13-a.padTop)*k,span,(14+a.padTop+a.padBottom)*k)
            ui.spikes:SetTexCoord(0,span/(a.tile*k),0,a.v)
        end
        -- Rebites (Caçador e Neutro): círculo de 4 a cada 120, no alto e embaixo, dentro de inset 4.
        local count=0
        if ornament=="rivets" then
            local inner=w-8*k
            for row=1,2 do
                local x=60*k
                while x-4*k<inner do
                    for layerIndex=1,2 do
                        count=count+1
                        local t=ui.rivets[count]
                        if not t then t=texture(ornaments,"ARTWORK",layerIndex,layerIndex==1 and "rivetTint" or "rivetLight"); ui.rivets[count]=t end
                        if layerIndex==2 then t:SetBlendMode("ADD") else t:SetBlendMode("BLEND") end
                        t:Show(); anchor(t,cover,4*k+x-4*k,(row==1 and 8 or (h/k-8))*k-4*k,8*k,8*k)
                        if layerIndex==1 then tint(t,theme.secondary) else tint(t,"ffffff") end
                    end
                    x=x+120*k
                end
            end
        end
        for i=count+1,#ui.rivets do ui.rivets[i]:Hide() end
        -- Livro aberto.
        anchor(book,cover,L.border,L.border,L.bookWidth,L.bookHeight)
        anchor(left,book,0,0,L.left,L.bookHeight); anchor(right,book,L.left,0,L.right,L.bookHeight)
        local paperBottom=cssMix(theme.bookPaper,.84,theme.bookPaperShade)
        for _,page in ipairs({left,right}) do
            local pw=page==left and L.left or L.right
            page.paper.Place(0,0,pw,L.bookHeight,6*k,page==left and {true,false,true,false} or {false,true,false,true})
            page.paper.Color(theme.bookPaper,1,paperBottom,1)
            page.glow:SetAllPoints(); page.shade:SetAllPoints(); tint(page.shade,LINE)
            page.noise:SetAllPoints(); page.noise:SetTexCoord(0,pw/(220*k),0,L.bookHeight/(220*k))
        end
        -- Fita: 22×104 em calc(29% − 11px), −24 acima do livro, com a margem de 6 da textura.
        local a=ART.ribbon
        anchor(ui.ribbon,cover,L.border+L.ribbon-a.pad*k,L.border+(-24-a.pad)*k,(22+2*a.pad)*k,(104+2*a.pad)*k)
        tint(ui.ribbon,theme.bookSeal)
    end
    -- Rodapé do índice: texto corrido em itálico com trechos em seminegrito (.nb-index-foot b), montado
    -- palavra a palavra porque uma FontString tem uma face só.
    local function flow(parent,parts,width,lineHeight)
        local k=st.layout.scale
        local words={}
        for _,part in ipairs(parts) do
            for space,word in part[1]:gmatch("(%s*)(%S+)") do words[#words+1]={word=word,strong=part[2],space=space~=""} end
        end
        local x,y,count=0,0,0
        local spaceWidth=measure("a a","bookFoot")-measure("aa","bookFoot")
        for index,item in ipairs(words) do
            count=count+1
            local l=ui.flow[count]
            if not l then l=label(parent); ui.flow[count]=l end
            anchor(l,parent,0,0)
            local role=item.strong and "bookFootStrong" or "bookFoot"
            local w=line(l,item.word,role,item.strong and INK or SOFT)
            local gap=(index>1 and item.space) and spaceWidth or 0
            if x>0 and x+gap+w-1>width then x,y,gap=0,y+lineHeight,0 end
            x=x+gap; anchor(l,parent,x,y); x=x+w-1
        end
        for i=count+1,#ui.flow do ui.flow[i]:Hide() end
        return y+lineHeight
    end
    -- Índice (página esquerda): marca, filete, partes, capítulos com numeral, pontilhado e página.
    local function renderIndex()
        local t,k,L=st.t,st.layout.scale,st.layout
        local snapshot,theme=st.snapshot,st.theme
        local pw,ph=L.left,L.bookHeight
        local padL,padR,padT,padB=26*k,22*k,26*k,18*k
        local inner=pw-padL-padR
        -- Marca: brasão de 52 com sombra (2 abaixo, sem desfoque) e o título ao lado.
        anchor(ui.emblem,leftContent,padL,padT,52*k,52*k)
        local round=true
        if addon.ThemeArt then addon.ThemeArt.Apply({ui.emblem,ui.crestShadow},theme); round=theme.roundCrest==true end
        -- drop-shadow(0 2px 3px rgba(60,35,15,.45)): a silhueta do brasão 2 abaixo (sem desfoque, limitação do jogo).
        anchor(ui.crestShadow,leftContent,padL,padT+2*k,52*k,52*k); tint(ui.crestShadow,"000000"); ui.crestShadow:SetAlpha(.45)
        if round~=ui.masked then
            if round then ui.emblem:AddMaskTexture(ui.emblemMask); ui.crestShadow:AddMaskTexture(ui.shadowMask)
            elseif ui.masked~=nil then ui.emblem:RemoveMaskTexture(ui.emblemMask); ui.crestShadow:RemoveMaskTexture(ui.shadowMask) end
            ui.masked=round
        end
        local brandLeft=padL+52*k+12*k
        local bh=t.bookBrand*NORMAL; local nh=t.bookBrandNote*NORMAL
        local by=padT+(52*k-(bh+nh))/2
        anchor(ui.brand,leftContent,brandLeft,by)
        -- A nota desce pela altura medida da marca quando ela passa da linha normal: nunca se sobrepõem.
        local measured=text(ui.brand,addon.Text.configBrand,"bookBrand",pw-brandLeft-padR); ink(ui.brand,INK)
        anchor(ui.brandNote,leftContent,brandLeft,by+math.max(bh,measured))
        text(ui.brandNote,addon.Text.configBrandNote,"bookBrandNote",pw-brandLeft-padR); ink(ui.brandNote,SOFT)
        -- Filete (svg 400×10 esticado): fios de 1,2 até 185 e de 215 a 400; losango de 193 a 207 e 1 a 9.
        local ruleTop=padT+52*k+12*k
        local ruleColor=cssMix(theme.bookSeal,.55,INK)
        anchor(ui.rules[1],leftContent,padL,ruleTop+4.4*k,inner*185/400,1.2*k)
        anchor(ui.rules[2],leftContent,padL+inner*215/400,ruleTop+4.4*k,inner*185/400,1.2*k)
        anchor(ui.rules[3],leftContent,padL+inner*192.4/400,ruleTop+.4*k,inner*15.2/400,9.2*k)
        for _,rule in ipairs(ui.rules) do tint(rule,ruleColor) end
        -- Rodapé do índice, de baixo para cima.
        local footWidth=inner
        local lineHeight=t.bookFoot*1.4
        anchor(foot,leftContent,padL,0,footWidth,10)
        local footHeight=flow(foot,addon.Text.configIndexFoot,footWidth,lineHeight)
        local footTop=ph-padB-footHeight
        anchor(foot,leftContent,padL,footTop,footWidth,footHeight)
        -- Lista de capítulos (rolável), entre o filete (+6) e o rodapé (−12).
        local listTop=ruleTop+10*k+6*k
        local listHeight=footTop-12*k-listTop
        anchor(indexScroll,leftContent,padL,listTop,inner-4*k,listHeight); indexChild:SetWidth(inner-4*k)
        st.geometry.indexTop,st.geometry.indexHeight,st.geometry.indexThumbX=listTop,listHeight,padL+inner-3*k
        local listWidth=inner-4*k
        local y,partIndex=0,0
        local partColor=cssMix(theme.bookSeal,.7,INK)
        for index,spec in ipairs(snapshot.chapters) do
            if spec.part then
                partIndex=partIndex+1
                local part=ui.parts[partIndex]
                if not part then part=label(indexChild); ui.parts[partIndex]=part end
                y=y+(partIndex>1 and 10*k or 2*k)
                anchor(part,indexChild,8*k,y)
                local _,height=line(part,upper(spec.part),"bookPart",partColor)
                y=y+height+2*k
            end
            local b=ui.nav[index]
            if not b then
                b=CreateFrame("Button",nil,indexChild); b:RegisterForClicks("LeftButtonUp")
                b.fill=roundRect(b,"BACKGROUND",0); b.bar=roundRect(b,"BORDER",0)
                b.number,b.label,b.page=label(b),label(b),label(b)
                b.dots=texture(b,"ARTWORK",0,"dash","REPEAT","CLAMP","NEAREST")
                ui.nav[index]=b
                hover(b,function(self) if self.paintFill then self.paintFill() end end)
            end
            b:Show(); anchor(b,indexChild,0,y)
            local current=spec.id==snapshot.chapter
            local labelRole=current and "bookIndexCurrent" or "bookIndex"
            local lineH=t.bookIndex*NORMAL
            local height=math.ceil(lineH+10*k)
            b:SetSize(listWidth,height)
            -- Alinhamento pela linha de base: o texto menor desce a diferença dos ascendentes.
            local baseline=5*k+t.bookIndex*ASCENT
            local numWidth=2.2*t.bookNumeral
            anchor(b.number,b,8*k,baseline-t.bookNumeral*ASCENT)
            line(b.number,spec.roman,"bookNumeral",partColor)
            local labelLeft=8*k+numWidth+9*k
            local pageText=spec.soon and addon.Text.configSoon or tostring(spec.page)
            local pageRole=spec.soon and "bookSoon" or "bookPage"
            anchor(b.page,b,0,0)
            local pageWidth=line(b.page,pageText,pageRole,SOFT)
            anchor(b.page,b,listWidth-8*k-pageWidth+1,baseline-st.t[pageRole]*ASCENT)
            anchor(b.label,b,labelLeft,5*k)
            local labelWidth=line(b.label,spec.title,labelRole,INK)
            -- Pontilhado: flex 1 (mínimo 12) entre o rótulo e a página, 4 acima da linha de base.
            local dotsLeft=labelLeft+labelWidth-1+9*k
            local dotsWidth=math.max(12*k,listWidth-8*k-pageWidth-9*k-dotsLeft)
            anchor(b.dots,b,dotsLeft,baseline-4*k-k,dotsWidth,k); b.dots:SetTexCoord(0,dotsWidth/(2*k),0,1); tint(b.dots,INK,.35)
            b.fill.Place(0,0,listWidth,height,4*k)
            b.bar.SetShown(current)
            if current then
                -- inset 3px 0 0 do selo, recortado pelo raio 4: quartos do disco na largura de 3.
                b.bar.Place(0,0,4*k,height,4*k,{true,false,true,false}); b.bar.Color(theme.bookSeal,1)
                b.bar.c[1]:SetTexCoord(0,.375,0,.5); b.bar.c[3]:SetTexCoord(0,.375,.5,1)
                b.bar.c[1]:SetWidth(3*k); b.bar.c[3]:SetWidth(3*k)
                b.bar.s[2]:SetWidth(3*k)
            end
            b.paintFill=function()
                if current then b.fill.Color(theme.bookSeal,.15) else b.fill.Color(LINE,b.hovered and .08 or 0) end
            end
            b.paintFill(); b.current=current; b.radius=4
            local id=spec.id; b:SetScript("OnClick",safe(function()
                menu:Hide(); optionScroll:SetVerticalScroll(0); st.focus=nil; callbacks.Select(id)
            end))
            y=y+height+k
        end
        for index=partIndex+1,#ui.parts do ui.parts[index]:Hide() end
        for index=#snapshot.chapters+1,#ui.nav do ui.nav[index]:Hide() end
        indexChild:SetHeight(y); indexScroll:UpdateScrollChildRect()
    end
    -- Título de grupo (.nb-group h4): 14 seminegrito em mix(selo 70%, tinta) e filete que se apaga.
    local function groupHeading(index,caption,y,width)
        local k=st.layout.scale
        local g=ui.groups[index]
        if not g then g={label=label(child),line=texture(child,"ARTWORK")}; ui.groups[index]=g end
        anchor(g.label,child,0,y)
        local w,h=line(g.label,caption,"bookGroup",cssMix(st.theme.bookSeal,.7,INK))
        g.line:Show(); anchor(g.line,child,w-1+10*k,y+h/2,math.max(1,width-w-10*k),k)
        local r,gg,b=rgb(st.theme.bookSeal)
        g.line:SetGradient("HORIZONTAL",CreateColor(r,gg,b,.45),CreateColor(r,gg,b,0))
        return h
    end
    -- Linha de opção (.nb-row): título 17/1,3, descrição 14,5/1,4, controle à direita, padding 10 e filete.
    local function renderRow(r,spec,y,width,last)
        local k,t=st.layout.scale,st.t
        r.spec=spec; r:Show(); anchor(r,child,0,y)
        r.value:Hide(); r.badge:Hide(); r.badgeEdge.SetShown(false)
        -- Seleção segmentada quando as escolhas cabem; senão, lista suspensa.
        spec.segmented=nil
        if spec.kind=="select" and spec.definition and spec.definition.values and #spec.definition.values<=6 then
            if segmentWidth(spec)<=width*.62 then spec.segmented=true end
        end
        local b=control(r)
        local full=spec.fullWidth or spec.kind=="info" and (not spec.description or #display(spec.value)>40)
        local controlWidth,controlHeight=0,0
        if b then
            local requested=spec.kind=="text" and (spec.multiline and width or 220*k) or spec.kind=="select" and not spec.segmented and 220*k or width
            controlWidth,controlHeight=arrangeControl(r,b,requested)
        end
        -- As medidas nativas exigem a região ancorada: tudo parte do canto e é reposicionado depois.
        anchor(r.title,r,0,0); anchor(r.description,r,0,0); anchor(r.value,r,0,0); anchor(r.badge,r,0,0)
        local below=full or spec.kind=="text" and spec.multiline
        local textWidth=below and width or width-controlWidth-22*k
        if spec.kind=="info" and not below then textWidth=width-22*k-math.min(width*.45,measure(display(spec.value),"bookStatic")) end
        local titleHeight,titleNatural=text(r.title,spec.title,"body",textWidth,1.3)
        ink(r.title,INK,spec.soon and .55 or 1)
        local badgeHeight=0
        if spec.soon then
            -- .badge: pílula "em breve" de 12 itálico, padding 0 7, borda de 1 em rgba(80,50,20,.35).
            local bw,bh=line(r.badge,addon.Text.configSoon,"bookBadge",SOFT,.55)
            local inline=titleNatural+8*k+bw+14*k<=textWidth and titleHeight<t.body*NORMAL*1.5
            local bx=inline and titleNatural+8*k+7*k or 7*k
            local byOffset=inline and (t.body*ASCENT-t.bookBadge*ASCENT-2*k) or titleHeight+2*k
            r.badgeX,r.badgeY,r.badgeW,r.badgeH=bx-7*k,byOffset,bw-1+14*k,bh+2*k
            r.badgeInline=inline
            badgeHeight=inline and 0 or bh+4*k
        end
        local descriptionHeight=0
        if spec.description and spec.description~="" then
            descriptionHeight=text(r.description,spec.description,"bookRowNote",textWidth,1.4)+2*k
            ink(r.description,SOFT,spec.soon and .55 or 1)
        else r.description:Hide() end
        local textHeight=titleHeight+badgeHeight+descriptionHeight
        local height
        if spec.kind=="info" then
            local value=display(spec.value)
            if below then
                local vh=text(r.value,value,"body",width,1.3); ink(r.value,SOFT)
                height=10*k+textHeight+4*k+vh+10*k
                anchor(r.value,r,0,10*k+textHeight+4*k)
            else
                local vw,vh=line(r.value,value,"bookStatic",INK)
                height=10*k+math.max(textHeight,vh)+10*k
                anchor(r.value,r,width-vw+1,(height-vh)/2)
            end
            r.value:Show()
        elseif below and b then
            height=10*k+textHeight+(spec.multiline and 10*k or 4*k)+controlHeight+(spec.multiline and 8*k or 0)+10*k
            anchor(b,r,0,10*k+textHeight+(spec.multiline and 10*k or 4*k))
        else
            height=10*k+math.max(textHeight,controlHeight)+10*k
            if b then anchor(b,r,width-controlWidth,(height-controlHeight)/2) end
        end
        local textTop=below and 10*k or (height-textHeight)/2
        anchor(r.title,r,0,textTop)
        if spec.description then anchor(r.description,r,0,textTop+titleHeight+badgeHeight+2*k) end
        if spec.soon then
            r.badge:Show(); anchor(r.badge,r,r.badgeX+7*k,textTop+r.badgeY+k)
            r.badgeEdge.SetShown(true)
            r.badgeEdge.Place(r.badgeX,textTop+r.badgeY,r.badgeW,r.badgeH,r.badgeH/2,k); r.badgeEdge.Color(LINE,.35*.55)
        end
        anchor(r.rule,r,0,height-k,width,k); tint(r.rule,LINE,.16); r.rule:SetShown(not last)
        r:SetSize(width,height)
        if b and spec.kind~="info" and (spec.kind~="text" or spec.enabled) then st.focusables[#st.focusables+1]={widget=b,row=r} end
        return height
    end
    -- Página do capítulo: kicker, título, abertura, opções em grupos e cartões.
    local function renderPage()
        local t,k,L=st.t,st.layout.scale,st.layout
        local snapshot,theme=st.snapshot,st.theme
        local pw=L.right
        local padX=34*k
        local width=pw-2*padX
        local header=snapshot.header
        anchor(head,rightContent,0,0,pw,10)
        anchor(ui.kicker,head,padX,24*k)
        local kickerText=string.format(addon.Text.configChapter,header.roman or "")..(header.soon and " · "..addon.Text.configSoon or "")
        local kh=text(ui.kicker,kickerText,"bookKicker",width); ink(ui.kicker,cssMix(theme.bookSeal,.75,INK))
        anchor(ui.title,head,padX,24*k+kh+2*k)
        local th=text(ui.title,header.title,"bookTitle",width-100*k); ink(ui.title,INK)
        -- .lead: no máximo 62ch (62 vezes a largura do "0").
        local leadWidth=math.min(width,62*(measure("00","bookLead")-measure("0","bookLead")))
        anchor(ui.lead,head,padX,24*k+kh+2*k+th+4*k)
        local lh=text(ui.lead,header.description,"bookLead",leadWidth); ink(ui.lead,SOFT)
        local headHeight=24*k+kh+2*k+th+4*k+lh
        head:SetHeight(headHeight)
        -- Carimbo: 22 do topo e 30 da direita da página.
        stamp.Place(rightContent,pw-30*k-31*k,22*k+31*k,k,t.bookStamp,theme.bookSeal,ON_SEAL)
        local top=headHeight+6*k
        st.focusables={}
        local y,index,groupIndex,group=0,1,0,nil
        local options=snapshot.options
        local used={}
        while index<=#options do
            local spec=options[index]
            if spec.group and spec.group~=group then
                group=spec.group; groupIndex=groupIndex+1
                y=y+14*k
                y=y+groupHeading(groupIndex,spec.group,y,width)+2*k
            end
            if spec.kind=="indicator" or spec.style=="card" then
                -- Cartões: indicadores em três colunas (.nb-stat), perfis prontos em duas (.c-presets).
                local card=spec.style=="card"
                local limit=card and 2 or 3
                local count=1
                while count<limit and options[index+count] and options[index+count].group==spec.group
                    and (card and options[index+count].style=="card" or not card and options[index+count].kind=="indicator") do count=count+1 end
                local gap=10*k
                local cardWidth=(width-(limit-1)*gap)/limit
                if not card then y=y+14*k else y=y+8*k end
                local maxHeight=0
                for column=1,count do
                    local r=row(index+column-1); r.spec=options[index+column-1]; r:Show(); used[index+column-1]=true
                    r.badge:Hide(); r.badgeEdge.SetShown(false); r.description:Hide(); r.rule:Hide(); r.title:Hide(); r.value:Hide()
                    anchor(r,child,(column-1)*(cardWidth+gap),y)
                    if card then
                        if r.stat then r.stat.fill.SetShown(false); r.stat.edge.SetShown(false) end
                        local b=control(r)
                        anchor(b,r,0,0)
                        local _,height=arrangeControl(r,b,cardWidth)
                        r:SetSize(cardWidth,height); maxHeight=math.max(maxHeight,height)
                        st.focusables[#st.focusables+1]={widget=b,row=r}
                    else
                        if r.widgets then for _,w in pairs(r.widgets) do w:Hide() end end
                        -- .nb-stat div: padding 10 14, raio 4, borda rgba(80,50,20,.22), fundo .05.
                        r.stat=r.stat or {fill=roundRect(r,"BACKGROUND",0),edge=ringRect(r,"BORDER",0,"ring4_1")}
                        anchor(r.value,r,14*k,10*k)
                        local vh=text(r.value,display(r.spec.value),"bookStat",cardWidth-28*k); ink(r.value,INK)
                        anchor(r.title,r,14*k,10*k+vh)
                        local hh=text(r.title,r.spec.title,"bookStatNote",cardWidth-28*k); ink(r.title,SOFT)
                        local height=20*k+vh+hh
                        maxHeight=math.max(maxHeight,height); r:SetSize(cardWidth,height)
                    end
                end
                for column=1,count do
                    local item=ui.rows[index+column-1]; item:SetHeight(maxHeight)
                    if card then
                        local b=item.widgets.card; b:SetHeight(maxHeight)
                        b.fill.Place(0,0,cardWidth,maxHeight,4*k); b.fill.Color(LINE,.06)
                        b.edge.Place(0,0,cardWidth,maxHeight,4*k,k); b.bar:SetHeight(maxHeight); b.paintEdge()
                    else
                        item.stat.fill.SetShown(true); item.stat.edge.SetShown(true)
                        item.stat.fill.Place(0,0,cardWidth,maxHeight,4*k); item.stat.fill.Color(LINE,.05)
                        item.stat.edge.Place(0,0,cardWidth,maxHeight,4*k,k); item.stat.edge.Color(LINE,.22)
                    end
                end
                y=y+maxHeight+(card and 12*k or 0); index=index+count
            else
                local r=row(index); used[index]=true
                if r.stat then r.stat.fill.SetShown(false); r.stat.edge.SetShown(false) end
                local nextSpec=options[index+1]
                local last=not nextSpec or nextSpec.group~=spec.group
                y=y+renderRow(r,spec,y,width,last); index=index+1
            end
        end
        for i=1,#ui.rows do if not used[i] then ui.rows[i]:Hide() end end
        for i=groupIndex+1,#ui.groups do ui.groups[i].label:Hide(); ui.groups[i].line:Hide() end
        child:SetWidth(width); child:SetHeight(y+14*k)
        return top
    end
    -- Rodapé da página (.nb-foot): aviso de salvamento e os três botões; o principal é Voltar ao jogo.
    local function renderFooter(top)
        local k,L=st.layout.scale,st.layout
        local pw,ph=L.right,L.bookHeight
        local buttons=footerButtons
        local ew,bh=formatButton(buttons.edit,addon.Text.configEdit,false,true)
        local rw=formatButton(buttons.reset,addon.Text.configReset,false)
        local cw=formatButton(buttons.back,addon.Text.configBack,true)
        local actions=ew+rw+cw+16*k
        local inner=pw-68*k
        local noteRoom=inner-actions-16*k
        local noteWidth=measure(addon.Text.configSaved,"bookFooter")
        local stacked=noteWidth>noteRoom
        anchor(footer,rightContent,0,0,pw,10)
        anchor(ui.saved,footer,34*k,12*k)
        local nh=text(ui.saved,addon.Text.configSaved,"bookFooter",stacked and inner or noteRoom); ink(ui.saved,SOFT)
        local contentHeight=stacked and nh+10*k+bh or math.max(nh,bh)
        local footerHeight=12*k+contentHeight+18*k
        anchor(footer,rightContent,0,ph-footerHeight,pw,footerHeight)
        anchor(ui.footerRule,footer,0,0,pw,k); tint(ui.footerRule,LINE,.2)
        anchor(ui.saved,footer,34*k,stacked and 12*k or 12*k+(contentHeight-nh)/2)
        local by=stacked and 12*k+nh+10*k or 12*k+(contentHeight-bh)/2
        local bx=pw-34*k-actions
        anchor(buttons.edit,footer,bx,by); bx=bx+ew+8*k
        anchor(buttons.reset,footer,bx,by); bx=bx+rw+8*k
        anchor(buttons.back,footer,bx,by)
        -- Opções entre o cabeçalho e o rodapé (padding 6 34 14).
        local optionHeight=ph-footerHeight-top-14*k
        anchor(optionScroll,rightContent,34*k,top,pw-68*k,optionHeight)
        optionScroll:UpdateScrollChildRect()
        optionScroll:SetVerticalScroll(math.min(optionScroll:GetVerticalScroll(),optionScroll:GetVerticalScrollRange()))
        st.geometry.optionTop,st.geometry.optionHeight,st.geometry.optionThumbX=top,optionHeight,pw-34*k+10*k
        st.focusables[#st.focusables+1]={widget=buttons.edit}; st.focusables[#st.focusables+1]={widget=buttons.reset}
        st.focusables[#st.focusables+1]={widget=buttons.back}
        -- "×" fora da capa, no canto de cima à direita.
        local xw=line(xClose.label,"×","bookTitle",SHARED.subtitle)
        xClose:SetSize(xw+12*k,st.t.bookTitle*NORMAL+4*k); anchor(xClose.label,xClose,6*k,2*k)
        xClose:ClearAllPoints(); xClose:SetPoint("BOTTOMLEFT",cover,"TOPRIGHT",4*k,4*k)
        xClose.label:SetAlpha(xClose.hovered and 1 or .8)
    end
    local function renderConfirm()
        local k=st.layout.scale
        local kind=st.confirmKind
        confirm:Show(); confirm:SetAlpha(0) -- visível com alfa zero para as medidas nativas existirem.
        local width=480*k
        confirmPaper:SetSize(width,210*k); confirmPaper:ClearAllPoints(); confirmPaper:SetPoint("CENTER",cover,"CENTER",0,0)
        anchor(ui.confirmTitle,confirmPaper,26*k,22*k)
        local title=kind and addon.Text.configConfirmTitles[kind] or ""
        local body=kind and addon.Text.configConfirmTexts[kind] or ""
        local th=text(ui.confirmTitle,title,"bookTitle",width-52*k); ink(ui.confirmTitle,INK)
        anchor(ui.confirmText,confirmPaper,26*k,30*k+th)
        local bh=text(ui.confirmText,body,"body",width-52*k,1.4); ink(ui.confirmText,SOFT)
        local aw=formatButton(accept,kind and addon.Text.configConfirmAccept[kind] or addon.Text.configAccept,true)
        formatButton(cancel,addon.Text.configCancel,false)
        local by=44*k+th+bh
        anchor(accept,confirmPaper,26*k,by); anchor(cancel,confirmPaper,26*k+aw+8*k,by)
        local height=by+accept:GetHeight()+26*k
        confirmPaper:SetHeight(height)
        ui.confirmBase.Place(0,0,width,height,6*k); ui.confirmBase.Color(st.theme.bookPaper,1,cssMix(st.theme.bookPaper,.84,st.theme.bookPaperShade),1)
        confirm:SetAlpha(1); if not st.confirmation then confirm:Hide() end
    end
    -- Foco de teclado: contorno de 2 no selo, 3 fora do controle, raio do controle + 3.
    local function paintFocus()
        for _,ring in pairs(ui.focusRings) do ring.SetShown(false) end
        ui.focusSquare.SetShown(false)
        local item=st.focus and st.focusables[st.focus]
        if not item or not st.layout or not item.widget:IsShown() then return end
        local k=st.layout.scale
        local w=item.widget
        local radius=(w.radius or 0)
        local ring=radius>=13 and ui.focusRings.ring16_2 or radius>=4 and ui.focusRings.ring7_2 or radius>=3 and ui.focusRings.ring6_2
            or radius>=2 and ui.focusRings.ring5_2 or ui.focusSquare
        ring.SetShown(true)
        ring.Place(-3*k,-3*k,w:GetWidth()+6*k,w:GetHeight()+6*k,radius>0 and (radius+3)*k or 0,2*k,w)
        ring.Color(st.theme.bookSeal,1)
    end
    v.PaintFocus=paintFocus
    local function render()
        local dimensions=addon.DiagnosticAPI.Dimensions(UIParent,root)
        st.layout=assert(addon.ConfigurationBook.Layout(dimensions.viewportWidth,dimensions.viewportHeight),"layout_unavailable")
        st.t=addon.FontAPI.Scale(st.snapshot.textSize)
        st.geometry={}
        -- Uma sondagem de prontidão por face da Noto Sans serve a todos os tamanhos.
        for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,st.t.body) end
        dress()
        renderIndex()
        local top=renderPage()
        renderFooter(top)
        scrollbars()
        renderConfirm()
        paintFocus()
        -- Código recém-exportado: o campo recebe foco com o texto selecionado para Ctrl+C.
        if st.snapshot.selectCode then
            for _,item in ipairs(ui.rows) do
                if item:IsShown() and item.spec and item.spec.id=="code" and item.widgets and item.widgets.text then
                    item.widgets.text:SetFocus(); item.widgets.text:HighlightText()
                end
            end
        end
    end
    -- Abertura do livro: a capa sobe 14 e aparece em 0,7 s.
    local function animate(_,delta)
        st.elapsed=math.min(.7,st.elapsed+delta)
        local p=1-(1-st.elapsed/.7)^3
        cover:SetAlpha(p)
        cover:ClearAllPoints(); cover:SetPoint("CENTER",root,"CENTER",0,-14*st.layout.scale*(1-p))
        if st.elapsed>=.7 and st.turn>=1 then root:SetScript("OnUpdate",nil) end
    end
    -- Virar a página (.nb-content.turn): cabeçalho e opções entram 14 à direita e transparentes, em 0,4 s.
    local function turning(delta)
        st.turn=math.min(1,st.turn+delta/.4)
        local p=addon.BookStamp.Ease(st.turn)
        local k=st.layout.scale
        local shift=14*k*(1-p)
        head:SetAlpha(p); optionScroll:SetAlpha(p)
        head:ClearAllPoints(); head:SetPoint("TOPLEFT",rightContent,"TOPLEFT",shift,0)
        if st.geometry and st.geometry.optionTop then
            optionScroll:ClearAllPoints(); optionScroll:SetPoint("TOPLEFT",rightContent,"TOPLEFT",34*k+shift,-st.geometry.optionTop)
        end
    end
    local function update(_,delta)
        if st.elapsed<.7 then animate(nil,delta) end
        if st.turn<1 then turning(delta) end
        if st.elapsed>=.7 and st.turn>=1 then root:SetScript("OnUpdate",nil) end
    end
    -- Foco por teclado (Tab): percorre os controles da página; setas mudam o controle em foco.
    local function focused() return st.focus and st.focusables[st.focus] end
    local function setFocus(index)
        st.focus=index
        local item=focused()
        if item and item.widget:GetObjectType()=="EditBox" then item.widget:SetFocus() end
        paintFocus()
    end
    function v.MoveFocus(delta)
        local count=#st.focusables
        if count==0 then return end
        local index=st.focus and (st.focus-1+delta)%count+1 or (delta>0 and 1 or count)
        setFocus(index)
    end
    function v.Focused() local item=focused(); return item and item.widget end
    local function adjust(delta)
        local item=focused(); if not item or not item.row then return false end
        local spec=item.row.spec
        if not spec.enabled then return true end
        if spec.kind=="slider" then
            local d=spec.definition; local step=d.step or 1
            local value=math.max(d.min,math.min(d.max,spec.value+delta*step))
            if value~=spec.value then written(callbacks.Write(spec.id,value)) end
        elseif spec.kind=="select" then
            local values=spec.definition.values or {}
            for i,choice in ipairs(values) do
                if choice.value==spec.value then
                    local target=values[math.max(1,math.min(#values,i+delta))]
                    if target and target.value~=spec.value then written(callbacks.Write(spec.id,target.value)) end
                    break
                end
            end
        elseif spec.kind=="switch" then
            if (delta>0)~=(spec.value==true) then written(callbacks.Write(spec.id,delta>0)) end
        end
        return true
    end
    local function activate()
        local item=focused(); if not item then return false end
        if not item.row then local handler=item.widget:GetScript("OnClick"); if handler then handler(item.widget) end; return true end
        local spec=item.row.spec
        if not spec.enabled then return true end
        if spec.kind=="switch" then written(callbacks.Write(spec.id,not spec.value))
        elseif spec.kind=="action" then local handler=item.widget:GetScript("OnClick"); if handler then handler(item.widget) end
        elseif spec.kind=="select" and not spec.segmented then openMenu(item.widget,item.row) end
        return true
    end
    function v.IsOpen() return root:IsShown() end
    function v.Open()
        if not root:IsShown() then st.elapsed=0; st.focus=nil; st.turn=1 end
        root:Show(); root:EnableKeyboard(true); root:SetPropagateKeyboardInput(true)
    end
    function v.Hide()
        for _,item in ipairs(ui.rows) do if item.widgets and item.widgets.text then item.widgets.text:ClearFocus() end end
        st.pending=false; root:SetScript("OnUpdate",nil); root:EnableKeyboard(false); root:SetPropagateKeyboardInput(true)
        root:Hide(); menu:Hide(); st.confirmation=nil; confirm:Hide(); stamp.Hide()
    end
    function v.Render(input,newTheme)
        local keep=st.snapshot and input and st.snapshot.chapter==input.chapter
        local turned=st.snapshot and input and st.snapshot.chapter~=input.chapter
        st.snapshot,st.theme=input,newTheme; st.rendering=true
        if not keep then st.focus=nil end
        -- O livro usa o selo, o papel e o couro próprios (tokens book*).
        rightContent:SetAlpha(0); leftContent:SetAlpha(0); ui.waiting:Hide(); ui.loading:Hide()
        local ok,fault=addon.DiagnosticAPI.Try(render)
        st.rendering=false
        if not ok then
            if fault.message~="font_pending" then addon.DiagnosticAPI.Raise(fault,"configuration_error") end
            st.pending=true; ui.waiting:Show(); ui.loading:Show(); ink(ui.loading,SHARED.subtitle)
            if not st.confirmation then confirm:Hide() end
        else
            st.pending=false; rightContent:SetAlpha(1); leftContent:SetAlpha(1)
            if st.focus and st.focus>#st.focusables then st.focus=nil end
            paintFocus()
            if turned then st.turn=0; turning(0) end
        end
        if st.layout then
            if st.elapsed<.7 then animate(nil,0) else cover:ClearAllPoints(); cover:SetPoint("CENTER",root,"CENTER",0,0); cover:SetAlpha(1) end
            if st.elapsed<.7 or st.turn<1 then root:SetScript("OnUpdate",safe(update)) end
        end
        return not st.pending
    end
    -- Confirmação de ação de perfil (configConfirmTitles).
    function v.Confirm(callback,kind)
        for _,item in ipairs(ui.rows) do if item.widgets and item.widgets.text then item.widgets.text:ClearFocus() end end
        st.confirmation,st.confirmKind=callback,kind; menu:Hide()
        if st.layout and st.t then safe(renderConfirm,"configuration_confirm")() end
        confirm:Show()
    end
    root:SetScript("OnKeyDown",safe(function(_,key)
        root:SetPropagateKeyboardInput(true)
        local typing=GetCurrentKeyBoardFocus()
        if key=="ESCAPE" then
            if confirm:IsShown() then st.confirmation=nil; confirm:Hide()
            elseif menu:IsShown() then menu:Hide() else callbacks.Close() end
            root:SetPropagateKeyboardInput(false)
        elseif typing or confirm:IsShown() then return
        elseif key=="TAB" then
            menu:Hide(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif (key=="LEFT" or key=="RIGHT") and focused() then
            adjust(key=="LEFT" and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif (key=="ENTER" or key=="SPACE") and focused() then
            activate(); root:SetPropagateKeyboardInput(false)
        elseif (key=="UP" or key=="DOWN") and focused() then
            v.MoveFocus(key=="UP" and -1 or 1); root:SetPropagateKeyboardInput(false)
        elseif key=="UP" or key=="DOWN" then
            menu:Hide(); optionScroll:SetVerticalScroll(0); callbacks.Move(key=="UP" and -1 or 1); root:SetPropagateKeyboardInput(false)
        end
    end))
    root:SetScript("OnKeyUp",function() root:SetPropagateKeyboardInput(true) end)
    root:SetScript("OnMouseDown",function() menu:Hide() end)
    function v.Surface() return root end
    -- Inspeção (autoteste e geometria): capa, páginas, rodapé, carimbo, fita e as duas listas.
    function v.Parts()
        return {root=root,cover=cover,book=book,left=left,right=right,footer=footer,stamp=stamp.frame,stampLabel=stamp.label,
            ribbon=ui.ribbon,index=indexScroll,page=optionScroll,head=head,indexFoot=foot,layout=st.layout,text=st.t,
            buttons=footerButtons,nav=ui.nav,rows=ui.rows,theme=st.theme and st.theme.key}
    end
    root:SetScript("OnHide",function()
        root:SetScript("OnUpdate",nil); root:EnableKeyboard(false)
        if addon.SelfTestAPI then addon.SelfTestAPI.InterfaceClosed() end
    end)
    root:SetScript("OnSizeChanged",safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end))
    addon.FontAPI.Watch(safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end,"configuration_fonts"),"configuration")
    return v
end
