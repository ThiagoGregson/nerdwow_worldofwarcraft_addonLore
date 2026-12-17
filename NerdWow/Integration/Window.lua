local _,addon=...
-- Janela da Identidade (Componentes-visuais.md): o buildWin e a section.cw do mockup (Identidade/nerdwow.css, .cw e
-- .cw-in; tela-2-configuracoes.html). Contrato reutilizável: aro de metal, cabeçalho com brasão, título e subtítulo,
-- área livre à direita do cabeçalho (busca), "×" de fechar, corpo e rodapé. Medidas de Interface/WindowLayout.lua,
-- fontes pelos papéis win* de Typography.lua, cores só de tokens do tema (Temas.md).
-- No tema Nerdistórias (theme.glass): vidro com auroras, borda iridescente que gira, estrelas nos cantos, costura de
-- luz e pó de fada. Os efeitos andam num único OnUpdate, só com a janela visível, e param com "reduzir movimento"
-- (opção Animações desligada). Limite: o jogo não desfoca o que está atrás de um frame (backdrop-filter); o vidro é
-- aproximado por camadas translúcidas, grão e auroras sobre o jogo.
local Window={}
addon.Window=Window
local ART=addon.BookArt
local WHITE="Interface\\Buttons\\WHITE8X8"
local CIRCLE="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- Altura de linha "normal" da Noto Sans (ascendente 1,069 + descendente 0,293).
local NORMAL,ASCENT=1.362,1.069
-- Kit de formas e texto, compartilhado pelas vistas que usam a janela ------------------------------------------
local Kit={NORMAL=NORMAL,ASCENT=ASCENT,WHITE=WHITE,CIRCLE=CIRCLE}
Window.Kit=Kit
function Window.SpeakFocus(enabled,text)
    if enabled~=true or type(text)~="string" or text=="" then return end
    local voiceChat=rawget(_G,"C_VoiceChat")
    if not (voiceChat and voiceChat.SpeakText and voiceChat.GetTtsVoices) then return end
    local ok,voices=pcall(voiceChat.GetTtsVoices)
    local voice=ok and type(voices)=="table" and voices[1] and voices[1].voiceID
    if voice then pcall(voiceChat.SpeakText,voice,text,0,100,false) end
end
function Kit.rgb(hex) return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255 end
-- color-mix(in srgb, a p, b) do CSS.
function Kit.mix(a,p,b) return addon.DialogueThemes.Mix(b,a,p) end
function Kit.ink(object,hex,alpha) local r,g,b=Kit.rgb(hex); object:SetTextColor(r,g,b,alpha or 1) end
function Kit.tint(t,hex,alpha) local r,g,b=Kit.rgb(hex); t:SetVertexColor(r,g,b,alpha or 1) end
function Kit.color(hex,alpha) local r,g,b=Kit.rgb(hex); return CreateColor(r,g,b,alpha or 1) end
-- Degradê vertical (de cima para baixo) e horizontal (da esquerda para a direita).
function Kit.vertical(t,topHex,topAlpha,bottomHex,bottomAlpha)
    t:SetGradient("VERTICAL",Kit.color(bottomHex,bottomAlpha),Kit.color(topHex,topAlpha))
end
function Kit.horizontal(t,leftHex,leftAlpha,rightHex,rightAlpha)
    t:SetGradient("HORIZONTAL",Kit.color(leftHex,leftAlpha),Kit.color(rightHex,rightAlpha))
end
function Kit.anchor(object,parent,x,y,width,height)
    object:ClearAllPoints(); object:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    if width then object:SetSize(math.max(width,0),math.max(height,0)) end
end
-- Textura do catálogo (ou branca, para cor sólida), na camada e subnível pedidos.
function Kit.texture(parent,layer,sub,name,wrapH,wrapV,filter)
    local t=parent:CreateTexture(nil,layer or "ARTWORK",nil,sub or 0)
    if name then
        local a=ART[name]; t:SetTexture(a.path,wrapH or "CLAMP",wrapV or "CLAMP",filter or "LINEAR"); t:SetTexCoord(0,a.u,0,a.v); t.art=a
    else t:SetTexture(WHITE) end
    return t
end
function Kit.label(parent,layer)
    local l=parent:CreateFontString(nil,layer or "OVERLAY","GameFontNormal")
    l:SetJustifyH("LEFT"); l:SetJustifyV("TOP"); l:SetWordWrap(true); l:SetNonSpaceWrap(true); return l
end
-- Coordenadas de textura giradas: fn(x, y) devolve u, v nos quatro cantos do retângulo (x, y, w, h).
function Kit.angled(t,x,y,w,h,fn)
    local ulu,ulv=fn(x,y); local llu,llv=fn(x,y+h); local uru,urv=fn(x+w,y); local lru,lrv=fn(x+w,y+h)
    t:SetTexCoord(ulu,ulv,llu,llv,uru,urv,lru,lrv)
end
-- Aro de canto com a proporção espessura/raio mais próxima entre os gerados.
local RINGS={{"ring3_1",1/3},{"ring4_1",1/4},{"ring5_1",1/5},{"ring9_1",1/9},{"ring13_1",1/13},{"ring5_2",2/5},
    {"ring6_2",2/6},{"ring7_2",2/7},{"ring16_2",2/16}}
function Kit.Ring(width,radius)
    local best,distance="ring5_1",math.huge
    local ratio=radius>0 and width/radius or 1
    for _,pair in ipairs(RINGS) do local d=math.abs(pair[2]-ratio); if d<distance then best,distance=pair[1],d end end
    return best
end
-- Retângulo de cantos arredondados: quartos do disco nos cantos e faixas; corners escolhe quais cantos arredondam
-- ({tl,tr,bl,br}). Cor sólida, degradê vertical de duas cores (Color) ou de várias paradas (Stops).
local QUAD={{0,.5,0,.5},{.5,1,0,.5},{0,.5,.5,1},{.5,1,.5,1}}
Kit.QUAD=QUAD
function Kit.roundRect(parent,layer,sub,slices)
    local o={c={},s={}}
    slices=slices or 1
    for i=1,4 do o.c[i]=Kit.texture(parent,layer,sub,"disk") end
    for i=1,slices+2 do o.s[i]=Kit.texture(parent,layer,sub) end
    -- cuts: frações (0..1) da altura onde a faixa do meio se divide (paradas do degradê).
    function o.Place(x,y,w,h,r,corners,relative,cuts)
        relative=relative or parent
        r=math.max(0,math.min(r,w/2,h/2))
        local radius={}
        for i=1,4 do radius[i]=(not corners or corners[i]) and r or 0 end
        local spots={{x,y},{x+w-r,y},{x,y+h-r},{x+w-r,y+h-r}}
        for i=1,4 do
            local c=o.c[i]
            if radius[i]>0 then c:Show(); Kit.anchor(c,relative,spots[i][1],spots[i][2],r,r); c:SetTexCoord(unpack(QUAD[i])) else c:Hide() end
        end
        local top,bottom=o.s[1],o.s[#o.s]
        Kit.anchor(top,relative,x+radius[1],y,w-radius[1]-radius[2],r)
        Kit.anchor(bottom,relative,x+radius[3],y+h-r,w-radius[3]-radius[4],r)
        -- Faixa do meio: dividida nos cortes que caem entre r e h − r.
        local marks={r}
        for _,cut in ipairs(cuts or {}) do local at=cut*h; if at>marks[#marks]+.01 and at<h-r-.01 and #marks<slices then marks[#marks+1]=at end end
        marks[#marks+1]=h-r
        o.ranges={{0,r}}
        for i=2,#o.s-1 do
            local a,b=marks[i-1],marks[i]
            local t=o.s[i]
            if a and b then t:Show(); Kit.anchor(t,relative,x,y+a,w,b-a); o.ranges[i]={a,b} else t:Hide(); o.ranges[i]=nil end
        end
        o.ranges[#o.s]={h-r,h}
        o.y,o.h,o.r=y,h,r
    end
    -- stops: {{posição 0..1, hex, alfa}, ...} em ordem.
    function o.Stops(stops)
        local function at(p)
            local a,b=stops[1],stops[#stops]
            for i=1,#stops-1 do if p>=stops[i][1] and p<=stops[i+1][1] then a,b=stops[i],stops[i+1]; break end end
            if p<=stops[1][1] then a,b=stops[1],stops[1] elseif p>=stops[#stops][1] then a,b=stops[#stops],stops[#stops] end
            local span=b[1]-a[1]; local k=span>0 and (p-a[1])/span or 0
            local r1,g1,b1=Kit.rgb(a[2]); local r2,g2,b2=Kit.rgb(b[2])
            return r1+(r2-r1)*k,g1+(g2-g1)*k,b1+(b2-b1)*k,a[3]+(b[3]-a[3])*k
        end
        local function paint(t,a,b)
            local h=math.max(o.h,1e-6)
            local r1,g1,b1,a1=at(b/h); local r2,g2,b2,a2=at(a/h)
            t:SetGradient("VERTICAL",CreateColor(r1,g1,b1,a1),CreateColor(r2,g2,b2,a2))
        end
        paint(o.c[1],0,o.r); paint(o.c[2],0,o.r); paint(o.c[3],o.h-o.r,o.h); paint(o.c[4],o.h-o.r,o.h)
        for i=1,#o.s do if o.ranges[i] then paint(o.s[i],o.ranges[i][1],o.ranges[i][2]) end end
    end
    function o.Color(topHex,topAlpha,bottomHex,bottomAlpha)
        o.Stops({{0,topHex,topAlpha},{1,bottomHex or topHex,bottomAlpha or topAlpha}})
    end
    function o.SetShown(value)
        for _,t in ipairs(o.c) do t:SetShown(value) end
        for i,t in ipairs(o.s) do t:SetShown(value and (o.ranges==nil or o.ranges[i]~=nil)) end
    end
    function o.SetBlendMode(mode) for _,t in ipairs(o.c) do t:SetBlendMode(mode) end; for _,t in ipairs(o.s) do t:SetBlendMode(mode) end end
    return o
end
-- Contorno de cantos arredondados (borda, sombra interna ou foco): quartos de aro e quatro fios.
function Kit.ringRect(parent,layer,sub,ring)
    local o={c={},s={}}
    for i=1,4 do o.c[i]=Kit.texture(parent,layer,sub,ring) end
    for i=1,4 do o.s[i]=Kit.texture(parent,layer,sub) end
    function o.Place(x,y,w,h,r,width,relative)
        relative=relative or parent
        r=math.max(0,math.min(r,w/2,h/2))
        local spots={{x,y},{x+w-r,y},{x,y+h-r},{x+w-r,y+h-r}}
        for i=1,4 do
            local c=o.c[i]
            if r>0 then c:Show(); Kit.anchor(c,relative,spots[i][1],spots[i][2],r,r); c:SetTexCoord(unpack(QUAD[i])) else c:Hide() end
        end
        Kit.anchor(o.s[1],relative,x+r,y,w-2*r,width); Kit.anchor(o.s[2],relative,x+r,y+h-width,w-2*r,width)
        Kit.anchor(o.s[3],relative,x,y+r,width,h-2*r); Kit.anchor(o.s[4],relative,x+w-width,y+r,width,h-2*r)
    end
    function o.Color(hex,alpha) for _,t in ipairs(o.c) do Kit.tint(t,hex,alpha) end; for _,t in ipairs(o.s) do Kit.tint(t,hex,alpha) end end
    function o.SetShown(value) for _,t in ipairs(o.c) do t:SetShown(value) end; for _,t in ipairs(o.s) do t:SetShown(value) end end
    function o.SetBlendMode(mode) for _,t in ipairs(o.c) do t:SetBlendMode(mode) end; for _,t in ipairs(o.s) do t:SetBlendMode(mode) end end
    return o
end
-- Texto pelos papéis tipográficos: sizes() devolve a tabela de Typography.Build (FontAPI.Scale).
function Kit.Typesetter(sizes)
    local ts={}
    function ts.font(object,role,hex,alpha)
        local _,ready=addon.FontAPI.Apply(object,role,sizes()[role])
        if not ready then error("font_pending",0) end
        if hex then Kit.ink(object,hex,alpha) end
        object:SetShadowOffset(0,0)
    end
    -- Texto com largura dada; devolve altura e largura natural. A altura da região ganha folga (o texto fica no topo):
    -- nunca fica menor que o texto medido, o que truncaria a última linha.
    function ts.text(object,value,role,width,lineHeight)
        if value==nil or value=="" then object:SetText(""); object:Hide(); return 0,0 end
        local size=sizes()[role]
        ts.font(object,role)
        object:SetWordWrap(true)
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
    -- Rótulo de uma linha com a largura medida (+1 de folga): botões, contadores, valores.
    function ts.line(object,value,role,hex,alpha)
        local size=sizes()[role]
        ts.font(object,role,hex,alpha); object:SetWordWrap(false); object:SetSpacing(0)
        -- Sem âncora, o cliente pode medir 0: ancora provisoriamente; quem chama posiciona depois.
        if object:GetNumPoints()==0 then object:SetPoint("TOPLEFT",object:GetParent(),"TOPLEFT",0,0) end
        object:SetWidth(100000); object:SetHeight(size*2); object:Show(); object:SetText(value)
        local width=math.ceil(object:GetUnboundedStringWidth())+1
        local height=size*NORMAL
        object:SetWidth(width); object:SetHeight(math.ceil(height)+size*.35)
        return width,height
    end
    return ts
end
-- Cor do degradê iridescente (--iri: fx1, fx4 30%, fx2 62%, fx3) na fração p.
function Kit.Iridescent(theme,p)
    local stops={{0,theme.fx1},{.3,theme.fx4},{.62,theme.fx2},{1,theme.fx3}}
    for i=1,#stops-1 do
        if p<=stops[i+1][1] then
            local a,b=stops[i],stops[i+1]
            return addon.DialogueThemes.Mix(a[2],b[2],(p-a[1])/(b[1]-a[1]))
        end
    end
    return theme.fx3
end
-- Texto iridescente: cada letra recebe a cor do degradê na sua posição (o jogo não pinta texto com degradê).
function Kit.IridescentText(theme,value)
    local letters={}
    for letter in value:gmatch("[%z\1-\127\194-\244][\128-\191]*") do letters[#letters+1]=letter end
    local parts={}
    for index,letter in ipairs(letters) do
        local p=#letters>1 and (index-1)/(#letters-1) or 0
        parts[#parts+1]="|cff"..Kit.Iridescent(theme,p)..letter.."|r"
    end
    return table.concat(parts)
end
-- Cor do degradê cônico da borda (conic-gradient fx1, fx4, fx2, fx3, fx2, fx1) na fração p.
local function conic(theme,p)
    local stops={theme.fx1,theme.fx4,theme.fx2,theme.fx3,theme.fx2,theme.fx1}
    p=(p%1)*5
    local i=math.floor(p)
    return addon.DialogueThemes.Mix(stops[i+1],stops[math.min(i+2,6)],p-i)
end

-- Janela ----------------------------------------------------------------------------------------------------------
local FROST_ALPHA={off=0,light=.18,medium=.36,strong=.64}
local function inCombat() return InCombatLockdown and InCombatLockdown()==true end
-- options: { Settings = leitor e assinatura do perfil, Close = função do "×", Error = função(falha, etapa) }
function Window.New(parent,options)
    options=options or {}
    local w={}
    local st={angle=0,clock=0,dust={},motion=true,dustOn=true,accumulator=0,sheen=0}
    local ui={}
    local base=parent:GetFrameLevel()
    -- Atrás da janela: sombra, recortada na tela.
    local under=CreateFrame("Frame",nil,parent); under:SetAllPoints(parent); under:SetClipsChildren(true); under:EnableMouse(false)
    under:SetFrameLevel(base+1); ui.under=under
    ui.shadow=Kit.texture(under,"BACKGROUND",0,"coverShadow"); ui.glowShadow=Kit.texture(under,"BACKGROUND",1,"coverShadow")
    local frame=CreateFrame("Frame",nil,parent); frame:SetFrameLevel(base+2); frame:EnableMouse(true); ui.frame=frame
    -- Aro de metal (.cw): degradê de 180° metal-hi → metal 22% → metal-lo 70% → metal e fio preto de 1 px por fora.
    ui.edge=Kit.ringRect(frame,"BACKGROUND",-8,"ring9_1")
    ui.metal=Kit.roundRect(frame,"BACKGROUND",-7,3)
    -- Borda iridescente do Nerdistórias (.cw::before): segmentos do degradê cônico que gira.
    ui.band={}
    for i=1,32 do ui.band[i]=Kit.texture(frame,"BACKGROUND",-7) end
    ui.bandCorners={}
    -- Fio escuro em volta do couro (box-shadow 0 0 0 .08u var(--seam)).
    ui.seamRing=Kit.ringRect(frame,"BACKGROUND",-6,"ring9_1")
    -- Couro (.cw-in): base cover2, degradê de 165° com cover1 por cima, brilho do alto, grão e sombras internas.
    ui.leather=Kit.roundRect(frame,"BACKGROUND",-5)
    ui.ramp={}; for i=1,3 do ui.ramp[i]=Kit.texture(frame,"BACKGROUND",-4,"ramp") end
    ui.rampCorners={}; for i=1,4 do ui.rampCorners[i]=Kit.texture(frame,"BACKGROUND",-4,"disk") end
    -- Auroras do vidro, recortadas na área do couro.
    local aurora=CreateFrame("Frame",nil,frame); aurora:SetClipsChildren(true); aurora:EnableMouse(false); ui.aurora=aurora
    ui.frost=Kit.texture(aurora,"BACKGROUND",-4,"glassFrost"); ui.frost:Hide()
    ui.auroras={}; for i=1,3 do ui.auroras[i]=Kit.texture(aurora,"BACKGROUND",-3,"soft") end
    ui.glowTop=Kit.texture(aurora,"BACKGROUND",-2,"glowTop")
    ui.grain=Kit.texture(aurora,"BACKGROUND",-1,"grain","REPEAT","REPEAT")
    ui.inset={}; for i=1,4 do ui.inset[i]=Kit.texture(aurora,"BORDER",-8) end
    ui.highlight=Kit.texture(aurora,"BORDER",-7)
    -- Conteúdo (.cw-in): cabeçalho, corpo e rodapé.
    local content=CreateFrame("Frame",nil,frame); ui.content=content
    local head=CreateFrame("Frame",nil,content); ui.head=head
    ui.headFill=Kit.texture(head,"BACKGROUND",0); ui.headLine=Kit.texture(head,"BORDER",0); ui.headLine2=Kit.texture(head,"BORDER",0)
    ui.crestGlow=Kit.texture(head,"ARTWORK",-3,"soft")
    ui.crestShadow=head:CreateTexture(nil,"ARTWORK",nil,-2)
    ui.crest=head:CreateTexture(nil,"ARTWORK",nil,0)
    ui.crestMask=head:CreateMaskTexture(); ui.crestMask:SetTexture(CIRCLE); ui.crestMask:SetAllPoints(ui.crest)
    ui.shadowMask=head:CreateMaskTexture(); ui.shadowMask:SetTexture(CIRCLE); ui.shadowMask:SetAllPoints(ui.crestShadow)
    -- Brilho que atravessa o brasão alado (nfSheen), recortado pelo próprio desenho.
    ui.sheenMask=head:CreateMaskTexture(); ui.sheen={Kit.texture(head,"ARTWORK",1),Kit.texture(head,"ARTWORK",1)}
    for _,t in ipairs(ui.sheen) do t:SetBlendMode("ADD"); t:AddMaskTexture(ui.sheenMask); t:Hide() end
    ui.title,ui.subtitle=Kit.label(head),Kit.label(head)
    local slot=CreateFrame("Frame",nil,head); ui.slot=slot
    local close=CreateFrame("Button",nil,head); close:RegisterForClicks("LeftButtonUp"); ui.close=close
    close.label=Kit.label(close); close.label:SetWordWrap(false)
    local body=CreateFrame("Frame",nil,content); ui.body=body
    local foot=CreateFrame("Frame",nil,content); ui.foot=foot
    ui.footFill=Kit.texture(foot,"BACKGROUND",0); ui.footLine=Kit.texture(foot,"BORDER",0); ui.footLine2=Kit.texture(foot,"BORDER",0)
    -- Costura tracejada (.cw-in::before), acima do conteúdo.
    local seam=CreateFrame("Frame",nil,frame); seam:SetAllPoints(frame); seam:EnableMouse(false); ui.seam=seam
    ui.dashes={}; for i=1,4 do ui.dashes[i]=Kit.texture(seam,"OVERLAY",0,"dash","REPEAT","REPEAT","NEAREST") end
    ui.seamCorners=Kit.ringRect(seam,"OVERLAY",0,"ring9_1")
    -- Cantoneiras de metal (.cw-corner), por cima de tudo.
    ui.corners={}; for i=1,4 do ui.corners[i]=Kit.texture(seam,"OVERLAY",2,"cwCorner_neutral") end
    -- Acima da janela: estrelas dos cantos e pó de fada, recortados na tela.
    local fx=CreateFrame("Frame",nil,parent); fx:SetAllPoints(parent); fx:SetClipsChildren(true); fx:EnableMouse(false)
    fx:SetFrameLevel(base+60); ui.fx=fx
    ui.stars={}
    for i=1,4 do
        ui.stars[i]={Kit.texture(fx,"ARTWORK",0,"fxStar"),Kit.texture(fx,"ARTWORK",1,"fxStar"),Kit.texture(fx,"ARTWORK",2,"fxStar")}
        ui.stars[i][2]:SetBlendMode("ADD"); ui.stars[i][3]:SetBlendMode("ADD")
    end
    for i=1,24 do
        local t=Kit.texture(fx,"OVERLAY",0,i%3==0 and "soft" or "fxStar"); t:SetBlendMode("ADD"); t:Hide()
        st.dust[i]={texture=t,orb=i%3==0,age=0,life=0}
    end
    local function safe(fn,stage)
        return function(...)
            local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
            if not ok then if options.Error then options.Error(a,stage or "window_callback") end; return end
            return a,b
        end
    end
    close:SetScript("OnClick",safe(function() if options.Close then options.Close() end end,"window_close"))
    close:SetScript("OnEnter",function(self) self.hovered=true; self.label:SetAlpha(1) end)
    close:SetScript("OnLeave",function(self) self.hovered=false; self.label:SetAlpha(.75) end)
    -- Segmentos da borda iridescente: retângulos (x, y, w, h, horizontal?) ao longo do aro, sem os cantos.
    local function bandColors()
        local L,theme=st.layout,st.theme
        local width,height=L.width,L.height
        local cx,cy=width/2,height/2
        local function colorAt(x,y)
            local angle=math.deg(math.atan2(x-cx,-(y-cy)))%360
            return conic(theme,(angle-st.angle)/360)
        end
        for _,segment in ipairs(st.segments or {}) do
            local t,x,y,sw,sh=segment[1],segment[2],segment[3],segment[4],segment[5]
            if segment[6] then Kit.horizontal(t,colorAt(x,y+sh/2),1,colorAt(x+sw,y+sh/2),1)
            else Kit.vertical(t,colorAt(x+sw/2,y),1,colorAt(x+sw/2,y+sh),1) end
        end
        for index,corner in ipairs(st.bandCorners or {}) do Kit.tint(ui.bandCorners[index],colorAt(corner[1],corner[2])) end
    end
    local function placeBand()
        local L=st.layout
        local width,height,r,b=L.width,L.height,L.radius,L.band
        st.segments={}
        local count=0
        local function add(x,y,sw,sh,horizontal)
            count=count+1
            local t=ui.band[count]; t:Show(); Kit.anchor(t,frame,x,y,sw,sh)
            st.segments[#st.segments+1]={t,x,y,sw,sh,horizontal}
        end
        local across,down=10,6
        for i=0,across-1 do
            local x=r+(width-2*r)*i/across; local sw=(width-2*r)/across
            add(x,0,sw,b,true); add(x,height-b,sw,b,true)
        end
        for i=0,down-1 do
            local y=r+(height-2*r)*i/down; local sh=(height-2*r)/down
            add(0,y,b,sh,false); add(width-b,y,b,sh,false)
        end
        for i=count+1,#ui.band do ui.band[i]:Hide() end
        local ring=Kit.Ring(b,r)
        local spots={{0,0},{width-r,0},{0,height-r},{width-r,height-r}}
        st.bandCorners={}
        for i=1,4 do
            local t=ui.bandCorners[i]
            if not t or t.ring~=ring then
                if t then t:Hide() end
                t=Kit.texture(frame,"BACKGROUND",-7,ring); t.ring=ring; ui.bandCorners[i]=t
            end
            t:Show(); Kit.anchor(t,frame,spots[i][1],spots[i][2],r,r); t:SetTexCoord(unpack(QUAD[i]))
            st.bandCorners[i]={spots[i][1]+r/2,spots[i][2]+r/2}
        end
    end
    local function hideBand()
        for _,t in ipairs(ui.band) do t:Hide() end
        for _,t in pairs(ui.bandCorners) do t:Hide() end
        st.segments,st.bandCorners=nil,nil
    end
    -- Estrelas dos cantos (.cw::after): fxCorner, 4,5 s, metade do ciclo com opacidade .5 e escala .82.
    local function placeStars(phase)
        local L,theme=st.layout,st.theme
        local size,offset=L.star,L.starOffset
        local p=.5-.5*math.cos(2*math.pi*phase)
        local alpha,scale=1-.5*p,1-.18*p
        local x0,y0=L.x,L.top
        local centers={{x0-offset+size/2,y0-offset+size/2},{x0+L.width+offset-size/2,y0-offset+size/2},
            {x0-offset+size/2,y0+L.height+offset-size/2},{x0+L.width+offset-size/2,y0+L.height+offset-size/2}}
        for i,layers in ipairs(ui.stars) do
            local cx,cy=centers[i][1],centers[i][2]
            for index,t in ipairs(layers) do
                local s=size*scale*({1,.68,.38})[index]
                Kit.anchor(t,fx,cx-s/2,cy-s/2,s,s)
                Kit.tint(t,({theme.fx2,theme.fx4,"ffffff"})[index],alpha)
                t:Show()
            end
        end
    end
    local function hideStars() for _,layers in ipairs(ui.stars) do for _,t in ipairs(layers) do t:Hide() end end end
    -- Pó de fada: brilhos nascem no aro da janela e sobem devagar (modo "win" do mockup).
    local function spawn(particle)
        local L,theme=st.layout,st.theme
        local u=L.u
        local perimeter=2*(L.width+L.height)
        local d=math.random()*perimeter
        local x,y
        if d<L.width then x,y=d,0 elseif d<L.width+L.height then x,y=L.width,d-L.width
        elseif d<2*L.width+L.height then x,y=L.width-(d-L.width-L.height),L.height else x,y=0,L.height-(d-2*L.width-L.height) end
        particle.x,particle.y=L.x+x,L.top+y
        particle.vx=(math.random()*.7-.35)*u; particle.vy=-(.15+math.random()*.45)*u
        particle.age,particle.life=0,1.3+math.random()*1.7
        local colors={theme.fx1,theme.fx2,theme.fx3,theme.fx4,"ffffff"}
        particle.color=colors[math.random(#colors)]
        particle.size=u*(particle.orb and .6+math.random()*.7 or .45+math.random()*.7)*.5
        particle.peak=particle.orb and .5 or .8+math.random()*.2
        particle.twinkle=3+math.random()*6
        particle.texture:SetRotation(math.random()*6.28)
    end
    local function stepDust(delta)
        st.accumulator=st.accumulator+delta*10
        for _,particle in ipairs(st.dust) do
            if particle.life>0 then
                particle.age=particle.age+delta
                if particle.age>=particle.life then particle.life=0; particle.texture:Hide() end
            end
            if particle.life<=0 and st.accumulator>=1 then st.accumulator=st.accumulator-1; spawn(particle) end
            if particle.life>0 then
                particle.x=particle.x+particle.vx*delta; particle.y=particle.y+particle.vy*delta
                local k=particle.age/particle.life
                local alpha=particle.peak*math.sin(math.pi*k)*(.7+.3*math.sin(particle.age*particle.twinkle))
                local t=particle.texture
                Kit.anchor(t,fx,particle.x-particle.size/2,particle.y-particle.size/2,particle.size,particle.size)
                Kit.tint(t,particle.color,math.max(0,alpha)); t:Show()
            end
        end
        st.accumulator=math.min(st.accumulator,3)
    end
    local function hideDust() for _,particle in ipairs(st.dust) do particle.life=0; particle.texture:Hide() end end
    -- Brilho do brasão: nfSheen, 6,5 s; parado até 58% e depois atravessa da direita para a esquerda.
    local function placeSheen(phase)
        local box=st.sheenBox
        if not box then for _,t in ipairs(ui.sheen) do t:Hide() end; return end
        local k=phase<.58 and 0 or (phase-.58)/.42
        local band=box.w*.24
        local x=box.x+box.w*(1.1-1.4*k)
        Kit.anchor(ui.sheen[1],head,x-band/2,box.y,band/2,box.h); Kit.horizontal(ui.sheen[1],"ffffff",0,"ffffff",.75)
        Kit.anchor(ui.sheen[2],head,x,box.y,band/2,box.h); Kit.horizontal(ui.sheen[2],st.theme.fx1,.6,st.theme.fx1,0)
        for _,t in ipairs(ui.sheen) do t:SetShown(k>0 and k<1) end
    end
    local function animated() return st.theme and st.theme.glass==true and st.motion end
    local function update(_,delta)
        if inCombat() then return end
        if not animated() or not st.layout then frame:SetScript("OnUpdate",nil); return end
        delta=math.min(delta or 0,.1)
        st.clock=st.clock+delta
        -- Borda: uma volta em 14 s (fxSpin), redesenhada a cada 1/30 s.
        st.angle=(st.clock/14*360)%360
        st.since=(st.since or 0)+delta
        if st.since>=1/30 then st.since=0; bandColors() end
        placeStars((st.clock/4.5)%1)
        placeSheen((st.clock/6.5)%1)
        if st.dustOn then stepDust(delta) end
    end
    local function run()
        if animated() and frame:IsShown() and st.layout then frame:SetScript("OnUpdate",safe(update,"window_effects"))
        else frame:SetScript("OnUpdate",nil) end
    end
    local settings,unsubscribe=options.Settings,nil
    local function applyGlass()
        local theme=st.theme
        if not theme or not theme.glass then ui.frost:Hide(); return end
        local opacity=(settings and settings.Read("glassOpacity") or theme.glassOpacity or 88)/100
        local intensity=settings and settings.Read("glassFrost") or theme.glassFrost
        local matte=(FROST_ALPHA[intensity] or 0)*opacity
        ui.leather.Color(theme.cover1,opacity,theme.cover2,opacity)
        Kit.tint(ui.frost,theme.fx2,matte)
        ui.frost:SetShown(matte>0)
    end
    local function onShow()
        if settings and not unsubscribe then
            unsubscribe=settings.Subscribe(function(keys)
                for _,key in ipairs(keys) do
                    if key=="glassOpacity" or key=="glassFrost" then applyGlass(); return end
                end
            end)
        end
        applyGlass(); run()
    end
    frame:SetScript("OnShow",onShow)
    frame:SetScript("OnHide",function()
        if unsubscribe then unsubscribe(); unsubscribe=nil end
        frame:SetScript("OnUpdate",nil); hideDust()
    end)
    -- Liga ou desliga movimento (Animações) e o pó de fada; sem movimento, a borda e as estrelas ficam paradas.
    function w.SetMotion(motion,dust)
        st.motion=motion~=false; st.dustOn=dust~=false
        if not st.motion or not st.dustOn then hideDust() end
        if not inCombat() and st.layout and st.theme and st.theme.glass then
            if not st.motion then st.angle=0; bandColors(); placeStars(0); placeSheen(0) end
        end
        run()
    end
    -- Desenha a janela. spec = { layout (WindowLayout.Window), theme, sizes (Typography), type (Kit.Typesetter),
    -- title, subtitle, slotWidth, slotHeight, footHeight, headless, closeRole }. Devolve a geometria do conteúdo.
    -- headless (0.23.1): sem barra de título (a Sobre do mockup abre direto com a marca); fica só o "×" no canto de
    -- cima, por cima do corpo, no papel closeRole (padrão winClose). O corpo começa no alto do couro.
    function w.Render(spec)
        local L,theme,ts=spec.layout,spec.theme,spec.type
        st.layout,st.theme=L,theme
        local sizes=spec.sizes
        local width,height=L.width,L.height
        local glass=theme.glass==true
        local px=L.px
        frame:ClearAllPoints(); frame:SetPoint("TOPLEFT",parent,"TOPLEFT",L.x,-L.top); frame:SetSize(width,height)
        -- Sombra: 0 .7uo 2.2uo rgba(0,0,0,.7) (Nerdistórias: .5 e um halo lilás de 2,6uo a .2).
        local a=ART.coverShadow
        local f=L.uo/(19.2*px)*px
        local function shadow(t,alpha,hex,grow)
            Kit.anchor(t,under,L.x-a.padX*f*grow,L.top-a.padTop*f*grow,width+2*a.padX*f*grow,height+(a.padTop+a.padBottom)*f*grow)
            Kit.tint(t,hex,alpha)
        end
        shadow(ui.shadow,glass and .5/.6 or 1,"000000",1)
        ui.glowShadow:SetShown(glass); if glass then shadow(ui.glowShadow,.2/.6,theme.fx2,1.2); ui.glowShadow:SetBlendMode("ADD") end
        -- Aro.
        ui.edge.SetShown(not glass); ui.metal.SetShown(not glass)
        if not glass then
            ui.edge.Place(-px,-px,width+2*px,height+2*px,L.radius+px,px); ui.edge.Color("000000",.85)
            ui.metal.Place(0,0,width,height,L.radius,nil,nil,{.22,.7})
            ui.metal.Stops({{0,theme.metalHi,1},{.22,theme.metal,1},{.7,theme.metalLo,1},{1,theme.metal,1}})
            hideBand()
        else
            placeBand(); bandColors()
        end
        -- Couro.
        local inset=L.rim
        local ix,iy,iw,ih,ir=inset,inset,width-2*inset,height-2*inset,L.innerRadius
        local seamW=.08*L.u
        ui.seamRing.SetShown(not glass)
        if not glass then
            ui.seamRing.Place(ix-seamW,iy-seamW,iw+2*seamW,ih+2*seamW,ir+seamW,seamW); ui.seamRing.Color(theme.seam,theme.seamAlpha)
        end
        ui.leather.Place(ix,iy,iw,ih,ir)
        if glass then
            for _,t in ipairs(ui.ramp) do t:Hide() end; for _,t in ipairs(ui.rampCorners) do t:Hide() end
        else
            ui.leather.Color(theme.cover2,1)
            -- linear-gradient(165deg): direção (sen 165°, −cos 165°) com y para baixo; comprimento da linha do degradê =
            -- |w·sen| + |h·cos|. A rampa vai de 1 (cover1) a 0 (cover2 por baixo); o meio fica no mix de 50% a 55%.
            local angle=math.rad(165)
            local dx,dy=math.sin(angle),-math.cos(angle)
            local length=math.abs(iw*dx)+math.abs(ih*dy)
            local function level(x,y) return math.max(0,math.min(1,1-(((x-iw/2)*dx+(y-ih/2)*dy)/length+.5))) end
            local function ramp(x,y) return (level(x,y)*255+.5)/256,.5 end
            local pieces={{ir,0,iw-2*ir,ir},{0,ir,iw,ih-2*ir},{ir,ih-ir,iw-2*ir,ir}}
            for i,p in ipairs(pieces) do
                local t=ui.ramp[i]; t:Show()
                Kit.anchor(t,frame,ix+p[1],iy+p[2],p[3],p[4]); Kit.tint(t,theme.cover1); Kit.angled(t,p[1],p[2],p[3],p[4],function(x,y) return ramp(x,y) end)
            end
            local spots={{0,0},{iw-ir,0},{0,ih-ir},{iw-ir,ih-ir}}
            for i,t in ipairs(ui.rampCorners) do
                t:Show(); Kit.anchor(t,frame,ix+spots[i][1],iy+spots[i][2],ir,ir); t:SetTexCoord(unpack(QUAD[i]))
                Kit.tint(t,theme.cover1,level(spots[i][1]+ir/2,spots[i][2]+ir/2))
            end
        end
        Kit.anchor(aurora,frame,ix,iy,iw,ih)
        if glass then Kit.anchor(ui.frost,aurora,ir,0,iw-2*ir,ih) end
        applyGlass()
        -- Auroras (só no vidro): 70% 50% em 10% 0 (fx1 .13), 60% 55% em 95% 6% (fx2 .2), 80% 60% em 50% 115% (fx3 .1).
        local auroraSpec={{.7,.5,.1,0,theme.fx1,.13},{.6,.55,.95,.06,theme.fx2,.2},{.8,.6,.5,1.15,theme.fx3,.1}}
        for i,t in ipairs(ui.auroras) do
            t:SetShown(glass)
            if glass then
                local s=auroraSpec[i]
                local rx,ry=s[1]*iw,s[2]*ih
                Kit.anchor(t,aurora,s[3]*iw-rx,s[4]*ih-ry,2*rx,2*ry); Kit.tint(t,s[5],s[6])
            end
        end
        ui.glowTop:SetShown(not glass); ui.glowTop:SetAllPoints(aurora); Kit.tint(ui.glowTop,theme.glow,.11)
        ui.grain:SetAllPoints(aurora); ui.grain:SetTexCoord(0,iw/(220*px),0,ih/(220*px)); ui.grain:SetAlpha(1)
        -- Sombras internas: inset 0 0 1.4u rgba(0,0,0,.7) (vidro: rgb(13 10 20 / .45)).
        local depth=1.4*L.u*.5
        local shade,shadeAlpha=glass and "0d0a14" or "000000",glass and .45 or .7
        Kit.anchor(ui.inset[1],aurora,0,0,iw,depth); Kit.vertical(ui.inset[1],shade,shadeAlpha,shade,0)
        Kit.anchor(ui.inset[2],aurora,0,ih-depth,iw,depth); Kit.vertical(ui.inset[2],shade,0,shade,shadeAlpha)
        Kit.anchor(ui.inset[3],aurora,0,0,depth,ih); Kit.horizontal(ui.inset[3],shade,shadeAlpha,shade,0)
        Kit.anchor(ui.inset[4],aurora,iw-depth,0,depth,ih); Kit.horizontal(ui.inset[4],shade,0,shade,shadeAlpha)
        -- Luz de 1 px no alto: inset 0 1px 0 mix(metal-hi 35%) (vidro: branco a .2).
        Kit.anchor(ui.highlight,aurora,ir,0,iw-2*ir,px)
        if glass then Kit.tint(ui.highlight,"ffffff",.2) else Kit.tint(ui.highlight,theme.metalHi,.35) end
        -- Costura: tracejada a .32u em metal 30% (vidro: pontilhada em fx4 a .3).
        local sx,sy,sw,sh=ix+L.seamInset,iy+L.seamInset,iw-2*L.seamInset,ih-2*L.seamInset
        local sr,line=math.min(L.seamRadius,sw/2,sh/2),L.seamWidth
        local seamHex,seamAlpha=glass and theme.fx4 or theme.metal,.3
        local period=(glass and 2 or 6)*line
        local spans={{sx+sr,sy,sw-2*sr,line,true},{sx+sr,sy+sh-line,sw-2*sr,line,true},{sx,sy+sr,line,sh-2*sr,false},{sx+sw-line,sy+sr,line,sh-2*sr,false}}
        for i,s in ipairs(spans) do
            local t=ui.dashes[i]
            Kit.anchor(t,seam,s[1],s[2],s[3],s[4]); Kit.tint(t,seamHex,seamAlpha)
            if s[5] then t:SetTexCoord(0,s[3]/period,0,1)
            else Kit.angled(t,0,0,s[3],s[4],function(x,y) return y/period,x/math.max(s[3],1e-6) end) end
            if glass then t:SetBlendMode("ADD") else t:SetBlendMode("BLEND") end
        end
        ui.seamCorners.Place(sx,sy,sw,sh,sr,line); ui.seamCorners.Color(seamHex,seamAlpha*.5)
        -- Cantoneiras (fora do vidro): 2,6uo a −.35uo, espelhadas em cada canto.
        local cornerArt=ART["cwCorner_"..(theme.key or "neutral")] or ART.cwCorner_neutral
        local size=L.corner; local draw=size*(cornerArt.box+2*cornerArt.pad)/cornerArt.box; local pad=size*cornerArt.pad/cornerArt.box
        local flips={{0,1,0,1},{1,0,0,1},{0,1,1,0},{1,0,1,0}}
        local spots={{-L.cornerOffset,-L.cornerOffset},{width+L.cornerOffset-size,-L.cornerOffset},
            {-L.cornerOffset,height+L.cornerOffset-size},{width+L.cornerOffset-size,height+L.cornerOffset-size}}
        for i,t in ipairs(ui.corners) do
            t:SetShown(not glass)
            if not glass then
                t:SetTexture(cornerArt.path,"CLAMP","CLAMP","LINEAR")
                Kit.anchor(t,seam,spots[i][1]-pad,spots[i][2]-pad,draw,draw)
                local fl=flips[i]; t:SetTexCoord(fl[1]*cornerArt.u,fl[2]*cornerArt.u,fl[3]*cornerArt.v,fl[4]*cornerArt.v)
            end
        end
        -- Conteúdo.
        Kit.anchor(content,frame,ix,iy,iw,ih)
        -- Cabeçalho (.cw-head): brasão, título e subtítulo, área livre (busca) e "×".
        local crestWidth,crestHeight,crestFlow
        if theme.crestWide then crestWidth,crestHeight,crestFlow=L.crestWide,L.crest,L.crest-.6*L.uo
        else crestWidth,crestHeight,crestFlow=L.crest,L.crest,L.crest end
        local leftPad=L.headLeft+(theme.crestWide and -.5*L.uo or 0)
        local titleText=spec.title or ""
        local tw,th=ts.line(ui.title,glass and Kit.IridescentText(theme,titleText) or titleText,"winTitle",theme.ink)
        local subtitleHeight=0
        local textLeft=leftPad+crestWidth+L.headGap+(theme.crestWide and -.3*L.uo or 0)
        local closeRole=spec.closeRole or "winClose"
        local closeWidth=ts.line(close.label,"×",closeRole,theme.inkSoft)
        local closeBox=math.max(closeWidth+.3*L.u,.9*L.u)
        local slotWidth=spec.slotWidth or 0
        local right=iw-L.headRight-closeBox-(slotWidth>0 and L.headGap or 0)-slotWidth
        local textRoom=math.max(1,right-L.headGap-textLeft)
        if spec.subtitle and spec.subtitle~="" then
            subtitleHeight=ts.text(ui.subtitle,spec.subtitle,"winSubtitle",textRoom); Kit.ink(ui.subtitle,theme.inkSoft)
        else ui.subtitle:Hide() end
        tw=math.min(tw,textRoom); ui.title:SetWidth(tw)
        -- Linha do título: a altura medida do texto (o line-height 1,15 do mockup encostaria a tinta do título no
        -- subtítulo, que o jogo desenha com a altura natural da Noto Sans), com uma folga de 5%.
        local titleLine=th*1.05
        local block=titleLine+subtitleHeight
        local inner=math.max(crestFlow,block,spec.slotHeight or 0,sizes.winClose*NORMAL)
        local headHeight=L.headTop+inner+L.headBottom
        Kit.anchor(head,content,0,0,iw,headHeight)
        for _,t in ipairs({ui.headFill,ui.headLine,ui.headLine2,ui.crest,ui.crestShadow}) do t:Show() end
        head:SetFrameLevel(content:GetFrameLevel()+1)
        ui.headFill:SetAllPoints(head); Kit.vertical(ui.headFill,"ffffff",glass and .085 or .06,"000000",.12)
        Kit.anchor(ui.headLine,head,0,headHeight,iw,px); Kit.tint(ui.headLine,"000000",.6)
        Kit.anchor(ui.headLine2,head,0,headHeight+px,iw,px); Kit.tint(ui.headLine2,theme.metal,.2)
        local centerY=L.headTop+inner/2
        local cx,cy=leftPad,centerY-crestHeight/2
        local drawW,drawH=crestWidth,crestHeight
        if theme.crestWide and ART.crestNerdistorias then
            local ratio=ART.crestNerdistorias.ratio
            drawH=math.min(crestHeight,crestWidth/ratio); drawW=drawH*ratio
            cx=cx+(crestWidth-drawW)/2; cy=centerY-drawH/2
        end
        Kit.anchor(ui.crest,head,cx,cy,drawW,drawH)
        Kit.anchor(ui.crestShadow,head,cx,cy+.08*L.u,drawW,drawH)
        if addon.ThemeArt then addon.ThemeArt.Apply({ui.crest,ui.crestShadow},theme) end
        Kit.tint(ui.crestShadow,"000000",.75)
        local round=theme.roundCrest==true
        if round~=st.masked then
            if round then ui.crest:AddMaskTexture(ui.crestMask); ui.crestShadow:AddMaskTexture(ui.shadowMask)
            elseif st.masked~=nil then ui.crest:RemoveMaskTexture(ui.crestMask); ui.crestShadow:RemoveMaskTexture(ui.shadowMask) end
            st.masked=round
        end
        ui.crestGlow:SetShown(glass)
        if glass then
            local g=drawH*1.5
            Kit.anchor(ui.crestGlow,head,cx+drawW/2-g*.9,centerY-g/2,g*1.8,g); Kit.tint(ui.crestGlow,theme.fx2,.45)
            -- A máscara não aceita recorte: cobre a textura inteira, alinhada ao canto do desenho (crestCoords).
            local coords=theme.crestCoords or {0,1,0,1}
            local mu,mv=math.max(coords[2]-coords[1],1e-3),math.max(coords[4]-coords[3],1e-3)
            local mw,mh=drawW/mu,drawH/mv
            ui.sheenMask:SetTexture(theme.crest); ui.sheenMask:ClearAllPoints()
            ui.sheenMask:SetPoint("TOPLEFT",ui.crest,"TOPLEFT",-coords[1]*mw,coords[3]*mh); ui.sheenMask:SetSize(mw,mh)
            st.sheenBox={x=cx,y=cy,w=drawW,h=drawH}
        else st.sheenBox=nil end
        placeSheen(0)
        local textTop=centerY-block/2
        Kit.anchor(ui.title,head,textLeft,textTop)
        if subtitleHeight>0 then Kit.anchor(ui.subtitle,head,textLeft,textTop+titleLine) end
        Kit.anchor(close,head,iw-L.headRight-closeBox,centerY-sizes[closeRole]*NORMAL/2-.1*L.u,closeBox,sizes[closeRole]*NORMAL+.2*L.u)
        Kit.anchor(close.label,close,(closeBox-closeWidth)/2,.1*L.u)
        close.label:SetAlpha(close.hovered and 1 or .75)
        Kit.anchor(slot,head,right,centerY-(spec.slotHeight or 0)/2,slotWidth,spec.slotHeight or 0)
        slot:SetShown(slotWidth>0)
        if spec.headless then
            for _,t in ipairs({ui.headFill,ui.headLine,ui.headLine2,ui.crest,ui.crestShadow,ui.crestGlow,ui.title,ui.subtitle}) do t:Hide() end
            st.sheenBox=nil; placeSheen(0); slot:Hide()
            -- O cabeçalho vira só a caixa do "×", no canto de cima à direita e acima do corpo (recebe o clique).
            local closeHeight=sizes[closeRole]*NORMAL+.2*L.u
            headHeight=0
            Kit.anchor(head,content,iw-closeBox-.35*L.u,.3*L.u,closeBox,closeHeight)
            head:SetFrameLevel(content:GetFrameLevel()+20)
            Kit.anchor(close,head,0,0,closeBox,closeHeight)
        end
        -- Rodapé (.cw-foot): degradê de baixo para cima (preto .22 → .08) e fios de cima.
        local footHeight=spec.footHeight or 0
        Kit.anchor(foot,content,0,ih-footHeight,iw,footHeight); foot:SetShown(footHeight>0)
        ui.footFill:SetAllPoints(foot); Kit.vertical(ui.footFill,"000000",.08+(glass and -.03 or 0),"000000",.22)
        Kit.anchor(ui.footLine,foot,0,-px,iw,px); Kit.tint(ui.footLine,"000000",.6)
        Kit.anchor(ui.footLine2,foot,0,-2*px,iw,px); Kit.tint(ui.footLine2,theme.metal,.16)
        local bodyTop=spec.headless and 0 or headHeight+2*px
        local bodyHeight=ih-bodyTop-footHeight-2*px
        Kit.anchor(body,content,0,bodyTop,iw,bodyHeight)
        -- Efeitos do vidro.
        if glass then placeStars(st.motion and (st.clock/4.5)%1 or 0) else hideStars(); hideDust() end
        if not glass or not st.dustOn or not st.motion then hideDust() end
        run()
        return {headHeight=headHeight,bodyTop=bodyTop,bodyHeight=bodyHeight,footTop=ih-footHeight,innerWidth=iw,innerHeight=ih,
            innerX=ix,innerY=iy,slotX=right}
    end
    -- Abertura: deslocamento vertical e opacidade da janela inteira (sombra e efeitos juntos).
    function w.Offset(dy,alpha)
        local L=st.layout
        if not L then return end
        frame:ClearAllPoints(); frame:SetPoint("TOPLEFT",parent,"TOPLEFT",L.x,-L.top-(dy or 0))
        frame:SetAlpha(alpha or 1); under:SetAlpha(alpha or 1); fx:SetAlpha(alpha or 1)
    end
    function w.Show() frame:Show(); under:Show(); fx:Show(); onShow() end
    function w.Hide() frame:Hide(); under:Hide(); fx:Hide() end
    -- Inspeção (testes e autoteste).
    function w.Parts()
        return {frame=frame,content=content,head=head,body=body,foot=foot,slot=slot,close=close,title=ui.title,subtitle=ui.subtitle,
            crest=ui.crest,sheenMask=ui.sheenMask,corners=ui.corners,band=ui.band,stars=ui.stars,dust=st.dust,under=under,fx=fx,seam=seam,
            animated=frame:GetScript("OnUpdate")~=nil,glass=st.theme and st.theme.glass==true,frost=ui.frost}
    end
    w.frame,w.content,w.head,w.body,w.foot,w.slot,w.close=frame,content,head,body,foot,slot,close
    return w
end
