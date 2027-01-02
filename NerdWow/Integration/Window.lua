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
-- 0.54.0: Place, Stops e Color lembram o último pedido e não refazem âncoras nem degradês iguais (redesenhar a mesma
-- página, como ao rolar uma lista, repetia milhares de SetPoint e SetGradient idênticos).
local function samePlace(o,x,y,w,h,r,a,b,c)
    local m=o.memo
    if m and m[1]==x and m[2]==y and m[3]==w and m[4]==h and m[5]==r and m[6]==a and m[7]==b and m[8]==c then return true end
    if m then m[1],m[2],m[3],m[4],m[5],m[6],m[7],m[8]=x,y,w,h,r,a,b,c else o.memo={x,y,w,h,r,a,b,c} end
    o.paintKey=nil
    return false
end
local function stopsKey(stops)
    local parts={}
    for i,stop in ipairs(stops) do parts[i]=stop[1]..":"..tostring(stop[2])..":"..tostring(stop[3]) end
    return table.concat(parts,"|")
end
function Kit.roundRect(parent,layer,sub,slices)
    local o={c={},s={}}
    slices=slices or 1
    for i=1,4 do o.c[i]=Kit.texture(parent,layer,sub,"disk") end
    for i=1,slices+2 do o.s[i]=Kit.texture(parent,layer,sub) end
    -- cuts: frações (0..1) da altura onde a faixa do meio se divide (paradas do degradê).
    function o.Place(x,y,w,h,r,corners,relative,cuts)
        relative=relative or parent
        local cornerKey=corners and ((corners[1] and "1" or "0")..(corners[2] and "1" or "0")..(corners[3] and "1" or "0")..(corners[4] and "1" or "0")) or ""
        local cutKey=cuts and table.concat(cuts,",") or ""
        if samePlace(o,x,y,w,h,r,relative,cornerKey,cutKey) then return end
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
        local key=stopsKey(stops)
        if o.paintKey==key then return end
        o.paintKey=key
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
        if samePlace(o,x,y,w,h,r,width,relative,nil) then return end
        r=math.max(0,math.min(r,w/2,h/2))
        local spots={{x,y},{x+w-r,y},{x,y+h-r},{x+w-r,y+h-r}}
        for i=1,4 do
            local c=o.c[i]
            if r>0 then c:Show(); Kit.anchor(c,relative,spots[i][1],spots[i][2],r,r); c:SetTexCoord(unpack(QUAD[i])) else c:Hide() end
        end
        Kit.anchor(o.s[1],relative,x+r,y,w-2*r,width); Kit.anchor(o.s[2],relative,x+r,y+h-width,w-2*r,width)
        Kit.anchor(o.s[3],relative,x,y+r,width,h-2*r); Kit.anchor(o.s[4],relative,x+w-width,y+r,width,h-2*r)
    end
    function o.Color(hex,alpha)
        local key=tostring(hex)..":"..tostring(alpha)
        if o.colorKey==key then return end
        o.colorKey=key
        for _,t in ipairs(o.c) do Kit.tint(t,hex,alpha) end; for _,t in ipairs(o.s) do Kit.tint(t,hex,alpha) end
    end
    function o.SetShown(value) for _,t in ipairs(o.c) do t:SetShown(value) end; for _,t in ipairs(o.s) do t:SetShown(value) end end
    function o.SetBlendMode(mode) for _,t in ipairs(o.c) do t:SetBlendMode(mode) end; for _,t in ipairs(o.s) do t:SetBlendMode(mode) end end
    return o
end
-- Texto pelos papéis tipográficos: sizes() devolve a tabela de Typography.Build (FontAPI.Scale).
function Kit.Typesetter(sizes,frame)
    local ts={}
    function ts.font(object,role,hex,alpha)
        local size=sizes()[role]
        if frame and object.GetEffectiveScale then
            size=size*frame:GetEffectiveScale()/object:GetEffectiveScale()
        end
        local _,ready=addon.FontAPI.Apply(object,role,size)
        if not ready then error("font_pending",0) end
        if hex then Kit.ink(object,hex,alpha) end
        object:SetShadowOffset(0,0)
    end
    -- Texto com largura dada; devolve altura e largura natural. A altura da região ganha folga (o texto fica no topo):
    -- nunca fica menor que o texto medido, o que truncaria a última linha.
    function ts.text(object,value,role,width,lineHeight)
        object.fitStamp=nil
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
        object.fitStamp=nil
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
-- Componentes da Identidade, com as mesmas máscaras, cores e tipografia da moldura.
local emblems={qlog="icon_i_ck_scroll",mounts="icon_i_ck_horse",economy="icon_i_ck_cash",
    accountItems="icon_i_ck_bag",bankOrganizer="icon_i_mm_guild",professionOverview="icon_i_mm_prof"}
function Kit.symbol(texture,key,color)
    local art=ART[key]
    if art then
        texture:SetTexture(art.path)
        texture:SetTexCoord(0,art.u,0,art.v)
    else
        texture:SetTexture(key)
        texture:SetTexCoord(.06,.94,.06,.94)
    end
    Kit.tint(texture,color or "ffffff",1)
    texture:Show()
end
function Kit.meter(parent,x,y,width,h,fraction,color)
    if not parent.track then
        parent.track=Kit.texture(parent,"ARTWORK",1)
        parent.fill=Kit.texture(parent,"ARTWORK",2)
    end
    Kit.anchor(parent.track,parent,x,y,width,h)
    Kit.anchor(parent.fill,parent,x,y,width*math.max(0,math.min(1,fraction)),h)
    Kit.tint(parent.track,"ffffff",.16); Kit.tint(parent.fill,color,.95)
    parent.track:Show(); parent.fill:SetShown(fraction>0)
end
function Kit.row(b,width,h,tracked,t)
    b.row=true
    if not b.star then b.star=Kit.texture(b,"OVERLAY",1,"icon_i_nd_star") end
    Kit.anchor(b.star,b,width-h*.78,h*.19,h*.6,h*.6)
    Kit.tint(b.star,tracked and "ffd100" or t.inkSoft,tracked and 1 or .55)
    b.star:Show()
    b.label:SetWidth(math.max(1,width-2*h))
end
function Kit.card(panel,t)
    panel.Color("ffffff",.065,t.cover1,.22)
end
function Kit.chip(bg,t,active,hover)
    bg.Color(active and (t.fx2 or t.glow) or "ffffff",active and .32 or hover and .14 or .065)
end
-- 0.55.1: texto de exemplo (placeholder) de um campo do kit. Fica no próprio campo (acima das texturas dele, nunca no
-- corpo da janela, onde o EditBox o cobria), no papel do corpo ("winSearch") e na tinta Themes.HintInk, opaca, com
-- contraste mínimo de 4,5:1 sobre o fundo do campo. Aparece com o campo vazio e sem foco. hint.nerdHint marca o texto
-- para a verificação text_contrast do autoteste. fit(fs,value,role,width,color) é o corte com "…" do kit da janela
-- (AccountControls): o texto que não cabe na largura é cortado, nunca encolhido (regra "Usabilidade e texto").
function Kit.hint(edit,fit,value,t,x,width)
    local hint=edit.nerdHintText
    if not hint then hint=Kit.label(edit,"OVERLAY"); hint.nerdHint=true; edit.nerdHintText=hint end
    if not value or value=="" or (edit:GetText() or "")~="" or edit:HasFocus() then hint:Hide(); return hint end
    hint:SetWordWrap(false)
    fit(hint,value,"winSearch",math.max(1,width),addon.DialogueThemes.HintInk(t))
    hint:SetJustifyH("LEFT"); hint:SetJustifyV("MIDDLE")
    hint:ClearAllPoints(); hint:SetPoint("LEFT",edit,"LEFT",x or 0,0)
    hint:Show()
    return hint
end
function Kit.search(edit,g,x,y,w,h,t)
    if not edit.find then
        edit.find=Kit.texture(edit,"ARTWORK",0,"icon_n_search")
        edit.box=Kit.roundRect(edit,"BACKGROUND",0,1)
        -- O fundo do campo é o do kit: as texturas do InputBoxTemplate (moldura cinza e faixa escura) cobriam o texto
        -- de exemplo e riscavam o campo.
        for _,key in ipairs({"Left","Middle","Right"}) do if edit[key] then edit[key]:SetAlpha(0) end end
    end
    Kit.anchor(edit,g.body,x+h,y,w-h,h)
    edit.box.Place(-h,0,w,h,h*.32); edit.box.Color("000000",.38)
    Kit.anchor(edit.find,edit,-h*.82,h*.2,h*.6,h*.6)
    Kit.tint(edit.find,t.inkSoft,.95)
end
-- Pílula da aba ativa. Só anima numa troca real de aba com a janela visível; redesenho (tamanho do texto, reabertura,
-- dados novos) posiciona direto. Esconder termina a animação no alvo: nenhum OnUpdate fica ligado em repouso.
-- 0.59.1: esconder também esquece a aba anterior. Na 0.59.0, reabrir a janela já em outra aba (Itens → fechar → abrir
-- em Profissões) animava a pílula como troca de aba, e o OnUpdate ainda estava ligado na medição de repouso
-- (idle_budget em profissoes_lista, 85%, o primeiro tamanho, o único que reabre trocando de aba).
function Kit.tab(win,x,y,w,h,t,motion,index)
    if not win.ink then win.ink=CreateFrame("Frame",nil,win.body)
        win.ink.paint=Kit.roundRect(win.ink,"BACKGROUND",0,1)
        win.ink:SetScript("OnHide",function(self)
            self:SetScript("OnUpdate",nil); self.index=nil
            if self.target then self.pos=self.target[1]; Kit.anchor(self,win.body,self.target[1],self.target[2],self.target[3],self.target[4]) end
        end)
    end
    local a=win.ink
    a.paint.Place(0,0,w,h,h*.31); a.paint.Color(t.fx2 or t.glow,.32,t.fx1 or t.glow,.2)
    local changed=index~=nil and a.index~=nil and a.index~=index
    a.index=index; a.target={x,y,w,h}
    local from=a.pos or x
    if not (motion and changed and from~=x and a:IsVisible()) then
        a:SetScript("OnUpdate",nil); a.pos=x; Kit.anchor(a,win.body,x,y,w,h); return
    end
    local elapsed=0
    a:SetScript("OnUpdate",addon.Performance.Wrap("Window.OnUpdate",function(_,dt)
        elapsed=elapsed+dt
        local p=math.min(1,elapsed/.18)
        a.pos=from+(x-from)*(1-(1-p)^3)
        Kit.anchor(a,win.body,a.pos,y,w,h)
        if p>=1 then a:SetScript("OnUpdate",nil) end
    end,a))
    Kit.anchor(a,win.body,from,y,w,h)
end

-- Miolo comum das janelas da conta. As peças usam o mesmo pool de controles, foco e tipos do quadro.
-- REGRA OBRIGATÓRIA de 19/12/2026 (Decisões-confirmadas.md, "Usabilidade e texto"): o texto vem da escala única
-- (Typography.lua, pixels físicos + Tamanho do texto) e a janela se adapta a ele, nunca o contrário. A 0.47.1/0.47.2
-- derivava fonte e geometria da altura da janela para imitar o mockup; isso saiu.
-- Unidade da composição: k = corpo/12,6, em unidades do quadro por px do mockup (no mockup, o corpo das janelas da conta
-- tem 12,6 px). Equivale à unidade corpo/18 da 0.9.0 vezes 18/12,6: linhas, filtros, abas, campos, botões, casas, ícones e
-- estrelas crescem com o corpo. Medidas do mockup em px: Kit.ACCOUNT_DESIGN.
Kit.ACCOUNT_BODY=12.6
Kit.ACCOUNT_DESIGN={height=902.69}
-- Tamanhos do quadro (sizes) e unidade k. A escala da peça (encaixe ou "Escala" do jogador) abaixo de 1 é compensada: o
-- texto nunca fica menor que a escala física; acima de 1 o jogador pediu texto maior. frame: o quadro da janela.
function Kit.Readable(sizes,frame)
    local parent=UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local own=frame and frame.GetEffectiveScale and frame:GetEffectiveScale() or parent
    local scale=parent>0 and own/parent or 1
    local factor=scale>0 and scale<1 and 1/scale or 1
    local result={}
    for role,value in pairs(sizes) do
        if type(value)=="number" and role~="percent" and role~="physicalHeight" and role~="pixelsPerUIUnit"
            and role~="physicalBody" then result[role]=value*factor else result[role]=value end
    end
    result.readableFactor=factor
    return result
end
function Kit.AccountScale(frame,percent,sizes)
    local result=Kit.Readable(sizes,frame)
    return result,result.winRow/Kit.ACCOUNT_BODY
end
-- Unidade k de uma tabela da escala, sem quadro (limites das peças, em unidades do UIParent).
function Kit.AccountUnit(sizes) return sizes.winRow/Kit.ACCOUNT_BODY end
-- 0.56.2: vão mínimo entre o ícone de uma linha do kit e o texto, em fração da altura da linha (C.row: ícone a h*.12,
-- até .78h, texto em h). C.person com ícone de item usa o mesmo vão.
Kit.ROW_ICON_GAP=.10
-- Tamanho inicial de uma janela da conta (Pieces.Register bounds): o desenho do mockup (width × height em px) vezes k,
-- limitado ao que cabe (maxWidth, maxHeight em unidades do UIParent) e nunca menor que o mínimo (minWidth, minHeight, em
-- px do mockup) que a composição pede. Devolve largura e altura.
function Kit.AccountSize(sizes,design,maxWidth,maxHeight)
    local k=Kit.AccountUnit(sizes)
    local w=math.min(maxWidth,math.max(design.width*k,(design.minWidth or 0)*k))
    local h=math.min(maxHeight,math.max(design.height*k,(design.minHeight or 0)*k))
    return w,h,k
end
function Kit.AccountGeometry(width,height,k)
    local row=29.12*k
    local pad=11.9*k
    return {pad=pad,row=row,w=width-2*pad,height=height,capacity=math.max(1,math.floor(height/row)-4),
        scale=k,tab=31.48*k,search=28.44*k,chip=19.67*k,personChip=18.73*k,action=21.83*k,
        searchY=52*k,chipY=86.31*k,questChipY=110.92*k,resultY=110.5*k,questResultY=135.1*k,
        listY=133.16*k,questListY=157.77*k,rowHeight=42*k,progressRowHeight=47*k,rowGap=3.92*k,
        group=15.5*k,objective=29.05*k,person=29.19*k}
end
function Kit.accountPaint(b,t,focused)
    local style=b.accountStyle
    local accent=t.fx2 or t.glow
    if style=="chip" and b.accountClass then
        b.bg.Color((b.selected or focused) and "383028" or "211c17",1)
    elseif style=="chip" or style=="tag" then
        Kit.chip(b.bg,t,b.selected,focused)
    elseif style=="tab" then
        b.bg.Color(accent,b.selected and .13 or focused and .24 or .035)
    elseif style=="row" then
        b.bg.Color(b.selected and accent or "ffffff",focused and .24 or b.selected and .18 or .035,"ffffff",.035)
    elseif style=="person" or style=="objective" then
        b.bg.Color(b.selected and accent or "000000",focused and .28 or b.selected and .18 or .24)
    elseif style=="action" then
        b.bg.Color(accent,b.selected and .30 or focused and .22 or .09)
    elseif style=="primary" then
        b.bg.Color(accent,b.accountDisabled and .20 or focused and .9 or .64,t.fx1 or t.glow,b.accountDisabled and .12 or .36)
    elseif style=="star" then
        b.bg.Color("ffffff",focused and .12 or 0)
    else
        b.bg.Color("ffffff",focused and .10 or .025)
    end
    if b.accountBorder then b.accountBorder.Color((b.selected or focused or style=="primary") and accent or t.metal,
        (b.selected or focused) and .65 or style=="primary" and .50 or .23) end
end

function Kit.classColor(class)
    local colors=rawget(_G,"RAID_CLASS_COLORS")
    local color=colors and colors[class]
    return color and color.colorStr and color.colorStr:sub(-6) or nil
end
function Kit.classIcon(class)
    return class and "Interface\\Icons\\ClassIcon_"..class:lower() or "icon_n_user"
end

local function luminance(r,g,b)
    local function linear(c) return c<=.04045 and c/12.92 or ((c+.055)/1.055)^2.4 end
    return .2126*linear(r)+.7152*linear(g)+.0722*linear(b)
end
function Kit.classContrast(color)
    local r,g,b=Kit.rgb(color)
    return (luminance(r,g,b)+.05)/(luminance(56/255,48/255,40/255)+.05)
end
function Kit.readableClass(color)
    local r,g,b=Kit.rgb(color)
    for step=0,20 do
        local amount=step/20
        local lighter=("%02x%02x%02x"):format(math.floor((r+(1-r)*amount)*255+.5),
            math.floor((g+(1-g)*amount)*255+.5),math.floor((b+(1-b)*amount)*255+.5))
        if Kit.classContrast(lighter)>=4.5 then return lighter end
    end
end

function Kit.copyLink(link)
    if not link or not StaticPopup_Show or not StaticPopupDialogs then return end
    if not StaticPopupDialogs.NERDWOW_ACCOUNT_LINK then
        StaticPopupDialogs.NERDWOW_ACCOUNT_LINK={text="Copiar link (Ctrl+C)",button1=OKAY or "Fechar",hasEditBox=true,
            timeout=0,whileDead=true,hideOnEscape=true,OnShow=function(self,data)
                local edit=self.EditBox or self.editBox
                edit:SetText(data or self.data or ""); edit:HighlightText(); edit:SetFocus()
            end}
    end
    StaticPopup_Show("NERDWOW_ACCOUNT_LINK",nil,nil,link)
end

function Kit.counterWidth(textWidth,height)
    return textWidth+height*.34
end

function Kit.placeCounter(button,label,x,width,height,theme)
    local badge=button.counterBadge
    if not badge then badge=Kit.roundRect(button,"ARTWORK",0,1); button.counterBadge=badge end
    local h=height*.64
    badge.Place(x,(height-h)/2,width,h,h/2)
    badge.Color(theme.badgeBg,1); badge.SetShown(true)
    Kit.ink(label,theme.inkBadge); label.nerdContrastBg=theme.badgeBg
    label:SetJustifyH("CENTER"); label:SetJustifyV("MIDDLE")
    Kit.anchor(label,button,x,0,width,height)
    label:Show()
    button.counterLabel=label
end

-- Distribui a largura da barra, reservando primeiro espaço para contadores e margens.
function Kit.tabWidths(total,minimum,preferred)
    local widths={}
    local equal=total/#minimum
    local fits=true
    for i,value in ipairs(preferred) do widths[i]=equal; if value>equal then fits=false end end
    if fits then return widths end
    local remaining=total
    for i,value in ipairs(minimum) do widths[i]=value; remaining=remaining-value end
    local need=0
    for i,value in ipairs(preferred) do need=need+math.max(0,value-widths[i]) end
    if need>0 then
        local fraction=math.max(0,math.min(1,remaining/need))
        for i,value in ipairs(preferred) do widths[i]=widths[i]+math.max(0,value-widths[i])*fraction end
        remaining=remaining-need*fraction
    end
    for i=1,#widths do widths[i]=widths[i]+math.max(0,remaining)/#widths end
    return widths
end

function Kit.AccountComponents(st,ui,button,fit,label,panel)
    local C={}
    -- 0.54.0: largura natural de um texto num papel, medida num rótulo escondido do próprio papel e guardada enquanto o
    -- tipógrafo for o mesmo. Medir no rótulo do botão trocava a fonte dele duas vezes por desenho (papel da medida e
    -- papel final), e cada troca é um SetFont com conferência.
    local meters,widths,heights,owner={},{},{},nil
    local function measure(value,role)
        local ts=st.typeset
        if owner~=ts then widths,heights,owner={},{},ts end
        local key=role.."\0"..value
        local width=widths[key]
        if width then return width,heights[role] end
        local fs=meters[role]
        if not fs then fs=Kit.label(ui.win.body,"OVERLAY"); meters[role]=fs end
        local height
        width,height=ts.line(fs,value,role)
        fs:SetText(""); fs:Hide()
        widths[key],heights[role]=width,height
        return width,height
    end
    C.measure=measure
    -- Altura de uma linha do papel (tamanho × entrelinha normal do tipógrafo).
    local function lineHeight(role) local _,height=measure("Ág",role); return height end
    local function mark(region,object)
        local regions=ui.win.accountRegions
        local list=regions[region] or {}; regions[region]=list; list[#list+1]=object
    end
    function C.begin()
        -- Borda direita das linhas de filtros: um filtro que não cabe inteiro nela não é posto.
        C.right=st.geometry and st.geometry.pad and st.geometry.w and st.geometry.pad+st.geometry.w or nil
        ui.win.accountRegions={}
        ui.win.accountEmpty=false
        ui.win.accountCards={}
        ui.win.accountFlow={}
    end
    function C.empty(value,x,y,w,region,center)
        local fs=label(value,x,y,w,"winRowNote",st.theme.inkSoft)
        if center then Kit.anchor(fs,ui.win.body,x+(w-fs:GetWidth())/2,y) end
        mark(region,fs)
        ui.win.accountEmpty=true
    end
    local function pill(b,x,y,w,h,color)
        if not b.accountPill then b.accountPill=Kit.roundRect(b,"ARTWORK",0,1) end
        b.accountPill.Place(x,y,w,h,h*.5); b.accountPill.Color(color or "ffffff",.12); b.accountPill.SetShown(true)
    end
    local function iconFrame(b,x,y,size,color)
        if not b.accountIconBg then b.accountIconBg=Kit.roundRect(b,"BACKGROUND",1,1) end
        b.accountIconBg.Place(x-1,y-1,size+2,size+2,size*.12)
        b.accountIconBg.Color(color or st.theme.metal,.8); b.accountIconBg.SetShown(true)
        Kit.anchor(b.icon,b,x,y,size,size)
    end
    local function text(b,key,value,x,y,w,h,role,color,align)
        b.accountExtras=b.accountExtras or {}
        local f=b.accountExtras[key]
        if not f then f=Kit.label(b,"OVERLAY"); b.accountExtras[key]=f end
        fit(f,value,role,w,color or st.theme.ink)
        f.nerdContrastBg=nil
        f:SetJustifyH(align or "LEFT"); f:SetJustifyV("MIDDLE")
        Kit.anchor(f,b,x,y,math.max(1,w),h)
        f:Show()
        return f
    end
    local function style(b,kind,w,h,radius)
        b.accountStyle=kind
        local rounded=radius or h*.18
        b.bg.Place(0,0,w,h,rounded)
        if kind=="tab" or kind=="row" or kind=="action" or kind=="primary" or kind=="person" or kind=="objective" then
            if not b.accountBorder then b.accountBorder=Kit.ringRect(b,"BORDER",0,"ring9_1") end
            b.accountBorder.Place(0,0,w,h,rounded,math.max(.7,st.geometry.scale))
            b.accountBorder.SetShown(true)
        end
        Kit.accountPaint(b,st.theme,false)
        return b
    end
    local function disable(b)
        b.accountDisabled=true
        if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
        if b.SetEnabled then b:SetEnabled(false) end
    end
    local function main(b,value,x,y,w,h,role,color)
        fit(b.label,value,role,w,color or st.theme.ink)
        b.label:SetJustifyH("LEFT")
        Kit.anchor(b.label,b,x,y,math.max(1,w),h)
    end
    function C.chip(value,count,x,y,maxWidth,h,action,active,color,icon)
        local full=value..(count~=nil and " "..count or "")
        local b=button(full,x,y,maxWidth,h,action,active,full,icon)
        b.accountClass=color and Kit.readableClass(color)
        local ink=b.accountClass or st.theme.inkSoft
        local inset=h*.40
        local start=inset+(icon and h*.65 or 0)
        local measured=measure(value,"winSegment")
        local number=count~=nil and tostring(count)
        local countWidth=number and measure(number,"winSegment")+1 or 0
        local gap=number and h*.13 or 0
        local least=start+inset+countWidth+gap+1
        -- 0.54.0: o filtro que não cabe até a borda direita sai inteiro (nunca passa da janela nem encolhe o texto).
        if C.right and x+least+math.min(measured,h*2)>C.right+.01 then
            b:Hide(); b.action=nil
            if st.controls[b.index]==b then table.remove(st.controls,b.index) end
            return 0,b
        end
        if C.right then maxWidth=math.min(maxWidth,C.right-x) end
        local width=math.max(least,math.min(maxWidth,measured+least))
        Kit.anchor(b,ui.win.body,x,y,width,h)
        addon.FontAPI.HitArea(b,width,h,st.settings and st.settings.Read("textSize") or 100)
        style(b,"chip",width,h,h*.5); b.chip=count~=nil
        if icon then Kit.anchor(b.icon,b,inset*.5,h*.21,h*.58,h*.58) end
        main(b,value,start,0,width-start-inset-countWidth-gap,h,"winSegment",ink)
        if number then
            text(b,"count",number,width-inset-countWidth,0,countWidth,h,"winSegment",ink,"RIGHT")
            b.accountCount=number
        end
        mark("chips",b)
        return width+h*.17,b
    end
    function C.tabs(tabs,x,y,w,h,active,motion)
        local gap,pad=h*.20,h*.20
        local buttons,natural,counts,minimum,preferred={},{},{},{},{}
        for i,tab in ipairs(tabs) do
            local b=button(tab.title,x,y,w/#tabs-2,h,tab.action,i==active,tab.title..(tab.count and " · "..tab.count or ""))
            buttons[i]=b
            natural[i]=measure(tab.title,"winNav")
            minimum[i]=2*pad+1
            if tab.count then
                local counter=text(b,"count",tostring(tab.count),0,0,w,h,"winCount",st.theme.inkSoft,"CENTER")
                counts[i]=Kit.counterWidth(counter:GetUnboundedStringWidth(),h)
                minimum[i]=minimum[i]+counts[i]+gap
            end
            preferred[i]=minimum[i]+natural[i]
        end
        local widths=Kit.tabWidths(w-2*#tabs,minimum,preferred)
        for i,tab in ipairs(tabs) do
            local b,width=buttons[i],widths[i]
            Kit.anchor(b,ui.win.body,x,y,width,h)
            style(b,"tab",width,h,h*.28)
            if i==active then Kit.tab(ui.win,x,y,width,h,st.theme,motion,i) end
            local reserve=counts[i] and counts[i]+gap or 0
            local titleW=math.max(1,math.min(natural[i],width-2*pad-reserve))
            local start=(width-titleW-reserve)/2
            main(b,tab.title,start,0,titleW,h,"winNav",tab.action and st.theme.ink or st.theme.inkSoft)
            if counts[i] then
                Kit.placeCounter(b,b.accountExtras.count,start+titleW+gap,counts[i],h,st.theme)
            end
            if not tab.action then b.action=function() end; b.description=tab.title.." · Em breve"; disable(b) end
            mark("tabs",b)
            x=x+width+2
        end
    end
    function C.search(x,y,w,h,hint,order,change,help)
        st.typeset.font(ui.search,"winSearch",st.theme.ink)
        local searchWidth=w*(order and .66 or .935)
        Kit.search(ui.search,ui.win,x,y,searchWidth,h,st.theme); ui.search:Show()
        Kit.hint(ui.search,fit,st.query=="" and hint or nil,st.theme,0,searchWidth-h*1.2)
        if order then
            local b=button(order.."  ›",x+w*.675,y,w*.26,h,change)
            style(b,"action",w*.26,h); main(b,order.."  ›",h*.25,0,w*.26-h*.5,h,"winButton")
            mark("search",b)
        end
        local helpButton=style(button("?",x+w*.945,y,w*.055,h,help,st.help,"Ajuda da busca"),"action",w*.055,h)
        mark("search",ui.search); mark("search",helpButton)
    end
    function C.group(title,count,icon,x,y,w,h)
        local b=button(title.."  "..count,x,y,w,h,function() end,false,title.." · "..count,icon)
        style(b,"flat",w,h)
        main(b,title:upper().."  "..count,h*(icon and .83 or .2),0,w-h,h,"winGroup",st.theme.inkSoft)
        disable(b)
        return b
    end
    -- spec.star==false (0.59.0, Histórias): linha sem o controle de rastreio; o valor vai até a borda.
    function C.row(spec,x,y,w,h)
        local star=spec.star==false and h*.12 or h*.8
        local b=button(spec.title,x,y,w,h,spec.select,spec.selected,spec.title.." · "..(spec.subtitle or "").." · "..(spec.value or ""),spec.icon)
        style(b,"row",w,h); b.row=true
        b.onHover=spec.hover
        local iconSize=math.min(h*.78,28.7*st.geometry.scale)
        iconFrame(b,h*.12,(h-iconSize)/2,iconSize,spec.color)
        if spec.dim then Kit.tint(b.icon,"aaaaaa",.85) end
        -- O texto em h: no mínimo Kit.ROW_ICON_GAP × h depois do ícone (h*.12 + .78h + .10h).
        local left,right=h,spec.value and math.min(w*.23,h*1.45) or 0
        if spec.value then
            right=math.max(right,measure(spec.value,"winCount")+h*.18)
        end
        local room=math.max(1,w-star-left-right-h*.12)
        local subLeft=left
        -- 0.54.0: título e subtítulo empilhados pela altura medida de cada linha (escala única), centrados acima da
        -- barra de progresso; frações fixas da linha deixavam as duas tintas se tocarem com texto grande.
        local titleH=lineHeight("winNav")
        local subH=lineHeight("winCardNote")
        -- Folga: a tinta de uma linha pode passar da entrelinha normal (até 1,4 × o tamanho, critério do teste de
        -- geometria); o vão cobre esse excesso da linha de cima.
        local gap=h*.03+titleH*(1.4/NORMAL-1)
        local top,subTop=(h*.86-titleH-gap-subH)/2,nil
        if top>=0 then subTop=top+titleH+gap
        else top,titleH,subTop,subH=h*.04,h*.49,h*.58,h*.27 end
        if spec.project then
            local width=measure("Projeto · ","winCardNote")+1
            text(b,"project","Projeto · ",left,subTop,width,subH,"winCardNote","9ff5b8")
            subLeft=left+width
        end
        main(b,spec.title,left,top,room,titleH,"winNav",spec.color)
        text(b,"sub",spec.subtitle or "",subLeft,subTop,room-(subLeft-left),subH,"winCardNote",st.theme.inkSoft)
        if spec.value then
            pill(b,w-star-right,h*.25,right-h*.10,h*.48,spec.valueColor or st.theme.metal)
            text(b,"value",spec.value,w-star-right,h*.15,right-h*.13,h*.65,"winCount",spec.valueColor or st.theme.inkSoft,"CENTER")
        end
        Kit.meter(b,left,h*.88,room,math.max(2,h*.055),spec.fraction or 0,spec.color or st.theme.glow)
        if spec.star==false then mark("rows",b); return b end
        local toggle=button("",x+w-star,y,star,h,spec.track,spec.tracked,spec.tracked and "Parar rastreio" or "Rastrear","icon_i_nd_star")
        style(toggle,"star",star,h); Kit.tint(toggle.icon,spec.tracked and "ffd100" or st.theme.inkSoft,spec.tracked and 1 or .55)
        -- A estrela pertence ao controle de rastreio, que recebe clique e teclado próprios.
        b.accountStar=toggle.icon
        mark("rows",b); mark("rows",toggle)
        return b,toggle
    end
    -- Bloco do item escolhido: ícone, título, subtítulo e estado. 0.54.0: h é o mínimo; o bloco cresce até caber as três
    -- linhas pela altura de linha de cada papel (escala única) e devolve a altura usada em b.detailHeight.
    function C.detail(title,subtitle,status,icon,color,x,y,w,h,action)
        local h1,h2,h3=lineHeight("winCardTitle"),lineHeight("winRowNote"),lineHeight("winSegment")
        -- Folga: a tinta de uma linha pode passar da entrelinha normal (até 1,4 × o tamanho, critério do teste de
        -- geometria); cada vão cobre o excesso da linha de cima.
        local excess=1.4/NORMAL-1
        local pad=h*.02
        local gap1,gap2=pad+h1*excess,pad+h2*excess
        h=math.max(h,h1+h2+h3+gap1+gap2+2*pad+h3*excess)
        local b=button(title,x,y,w,h,action or function() end,false,title.." · "..subtitle.." · "..status,icon)
        style(b,"flat",w,h); b.detail=true
        local iconSize=math.min(h*.88,w*.25)
        iconFrame(b,h*.05,(h-iconSize)/2,iconSize,color)
        local left=iconSize+h*.12
        local y1=(h-h1-h2-h3-gap1-gap2)/2
        local y2=y1+h1+gap1
        local y3=y2+h2+gap2
        main(b,title,left,y1,w-left-h*.08,h1,"winCardTitle",color)
        text(b,"sub",subtitle,left,y2,w-left-h*.08,h2,"winRowNote",st.theme.inkSoft)
        text(b,"state",status,left,y3,w-left-h*.08,h3,"winSegment",st.theme.ink)
        b.detailHeight=h
        mark("details",b)
        return b
    end
    function C.tag(value,x,y,w,h,action,color)
        local b=button(value,x,y,w,h,action or function() end,false,value)
        style(b,"tag",w,h,h*.30); main(b,value,h*.22,0,w-h*.44,h,"winSegment",color)
        if not action then disable(b) end
        return b
    end
    function C.pair(name,value,x,y,w,h,action)
        label(name,x,y,w*.25,"winGroup",st.theme.inkSoft)
        return C.tag(value,x+w*.25,y,w*.75,h,action)
    end
    function C.source(category,value,x,y,w,h,action)
        label("Fonte",x,y,w*.25,"winGroup",st.theme.inkSoft)
        local tag=label(category,x+w*.25,y,w*.3,"winSegment",st.theme.ink)
        local width=math.min(w*.3,tag:GetWidth()+h*.44)
        tag:Hide()
        C.tag(category,x+w*.25,y,width,h,action)
        if value~="" then label(value,x+w*.25+width+h*.22,y+h*.12,w*.75-width-h*.22,"winRowNote",st.theme.ink) end
    end
    function C.flow(top,height)
        local flow=ui.win.accountFlow
        flow[#flow+1]={top=top,bottom=top+height}
        return top+height
    end
    function C.panel(x,y,w,h,kind)
        local bg=panel(x,y,w,h)
        if not bg.accountBorder then
            bg.accountBorder=Kit.ringRect(ui.win.body,"BACKGROUND",2,"ring9_1")
            local visibility=bg.SetShown
            bg.SetShown=function(visible) visibility(visible); bg.accountBorder.SetShown(visible) end
        end
        local radius=st.geometry.scale*8
        bg.Place(x,y,w,h,radius)
        if kind=="quote" then bg.Color("ffffff",.045,st.theme.metal,.045) end
        bg.accountBorder.Place(x,y,w,h,radius,math.max(.7,st.geometry.scale))
        bg.accountBorder.Color(st.theme.metal,kind=="quote" and .32 or .38)
        bg.SetShown(true)
        ui.win.accountCards=ui.win.accountCards or {}
        ui.win.accountCards[kind or "detail"]=bg.accountBorder
        return bg
    end
    function C.quote(value,x,y,w,maxHeight,role,color)
        local pad=st.geometry.scale*6.4
        local width=w-2*pad
        local fs=label("",x+pad,y+pad,width,role or "winRowNote",color or st.theme.ink)
        local height=st.typeset.text(fs,value,role or "winRowNote",width)
        if height+2*pad>maxHeight then
            local words={}
            for word in value:gmatch("%S+") do words[#words+1]=word end
            local low,high=0,#words
            while low<high do
                local mid=math.floor((low+high+1)/2)
                if st.typeset.text(fs,table.concat(words," ",1,mid).."…",role or "winRowNote",width)+2*pad<=maxHeight then low=mid else high=mid-1 end
            end
            height=st.typeset.text(fs,table.concat(words," ",1,low).."…",role or "winRowNote",width)
        end
        C.panel(x,y,w,height+2*pad,"quote")
        Kit.anchor(fs,ui.win.body,x+pad,y+pad,width,height+2)
        return height+2*pad
    end
    function C.action(value,x,y,w,h,action,active,icon,primary)
        local b=button(value,x,y,w,h,action or function() end,active,action and value or value.." · Em breve",icon)
        style(b,primary and "primary" or "action",w,h)
        local inset=icon and h*.8 or h*.2
        main(b,value,inset,0,w-inset-h*.1,h,"winButton",action and st.theme.ink or st.theme.inkSoft)
        if not action then disable(b) end
        return b
    end
    -- itemIcon (0.56.2, Profissões): o ícone de item é um quadrado cheio e, no lugar padrão (pad*.25, .66h), encostava no
    -- texto. Com itemIcon, o ícone segue a regra das linhas do kit (C.row): moldura a h*.12 da borda, no máximo
    -- 28,7 × k, e o texto começa Kit.ROW_ICON_GAP × h depois dele. Sem itemIcon, nada muda.
    -- 0.59.1: cabeçalho de coluna de personagem da aba Conta, na composição do mockup (.cq-mx thead th): ícone redondo
    -- no alto, nome e "N/35" centrados embaixo. Regra de legibilidade: a coluna nunca é mais estreita que o nome inteiro
    -- no papel winSegment (C.columnWidth); a 0.59.0 usava C.person, com o ícone ao lado e o nome limitado a 61% da
    -- coluna, e cortava "Lunaris" em "Lun…".
    function C.columnHeight()
        local h1,h2=lineHeight("winSegment"),lineHeight("winRowNote")
        local icon=math.min(28.7*st.geometry.scale,h1*1.5)
        return icon+h1+h2+h1*(1.4/NORMAL-1)+h1*.45,icon
    end
    function C.columnWidth(name,subtitle)
        return math.max(measure(name,"winSegment"),measure(subtitle or "","winRowNote"))+lineHeight("winSegment")*.6+2
    end
    function C.columnHead(name,subtitle,color,icon,x,y,w,h,description)
        local b=button(name,x,y,w,h,nil,false,description or name,icon or "icon_n_user")
        style(b,"person",w,h); disable(b)
        local _,size=C.columnHeight()
        local h1,h2=lineHeight("winSegment"),lineHeight("winRowNote")
        local top=math.max(h*.03,(h-size-h1-h2-h1*(1.4/NORMAL-1))/2)
        iconFrame(b,(w-size)/2,top,size,color)
        Kit.tint(b.icon,icon and "ffffff" or color or st.theme.inkSoft,1)
        local room=math.max(1,w-lineHeight("winSegment")*.3)
        main(b,name,(w-room)/2,top+size+h1*.15,room,h1,"winSegment",color)
        b.label:SetJustifyH("CENTER")
        text(b,"sub",subtitle or "",(w-room)/2,top+size+h1*.15+h1*(1.4/NORMAL),room,h2,"winRowNote",st.theme.inkSoft,"CENTER")
        b.personHeader,b.fullName=true,name
        return b
    end
    function C.person(name,subtitle,status,color,x,y,w,h,action,active,icon,fraction,statusIcon,itemIcon)
        local b=button(name,x,y,w,h,action,active,name.." · "..subtitle.." · "..status,icon or "icon_n_user")
        style(b,"person",w,h); Kit.tint(b.icon,icon and "ffffff" or color or st.theme.inkSoft,1)
        local textLeft=h*.75
        if itemIcon and icon then
            local iconSize=math.min(h*.66,28.7*st.geometry.scale)
            iconFrame(b,h*.12,(h-iconSize)/2,iconSize,color)
            textLeft=h*.12+iconSize+h*Kit.ROW_ICON_GAP
        end
        b.accountItemIcon=itemIcon==true and icon~=nil
        local room=w-textLeft-h*.03
        main(b,name,textLeft,0,math.max(1,w*.61-textLeft),h*.5,"winSegment",color)
        text(b,"sub",subtitle,textLeft,h*.50,room,h*.5,"winRowNote",st.theme.inkSoft)
        if status~="" then
            local ink=status=="Livre" and "9ff5b8" or st.theme.inkSoft
            local statusIconWidth=statusIcon and h*.4 or 0
            local badge=math.max(h*.45,measure(status,"winCount")+h*.22+statusIconWidth)
            local start=w-badge-h*.12
            main(b,name,textLeft,0,math.max(1,start-textLeft-h*.13),h*.5,"winSegment",color)
            if fraction then
                local valueWidth=math.max(badge,w*.24)
                local valueX=w-valueWidth-h*.12
                text(b,"sub",subtitle,textLeft,h*.50,math.max(1,valueX-textLeft-h*.13),h*.5,"winRowNote",st.theme.inkSoft)
                Kit.meter(b,valueX,h*.77,valueWidth,math.max(1.5,h*.065),fraction,color or st.theme.glow)
            end
            pill(b,start,h*.06,badge,h*.38,status=="Livre" and "2bd94f" or st.theme.metal)
            text(b,"state",status,start+statusIconWidth,0,badge-statusIconWidth,h*.5,"winCount",statusIcon and st.theme.inkBadge or ink,"CENTER")
            if statusIcon then
                b.accountPill.Color(st.theme.badgeBg,1)
                b.accountExtras.state.nerdContrastBg=st.theme.badgeBg
                local mark=b.accountExtras.stateIcon
                if not mark then mark=Kit.texture(b,"OVERLAY",1,statusIcon); b.accountExtras.stateIcon=mark end
                Kit.anchor(mark,b,start+h*.12,h*.10,h*.27,h*.27); Kit.tint(mark,st.theme.inkBadge,1); mark:Show()
            else b.accountExtras.state.nerdContrastBg=nil end
        end
        if not action then disable(b) end
        return b
    end
    function C.objective(value,count,done,fraction,x,y,w,h,action,textWidth)
        local b=button(value,x,y,w,h,action,done,value.." · "..count,done and "icon_n_check" or "ring9_1")
        style(b,"objective",w,h); b.objective=true
        Kit.tint(b.icon,done and "2bd94f" or st.theme.inkSoft,done and 1 or .6)
        local countWidth=measure(count,"winCount")+1
        local right=(textWidth or w)-h*.12
        main(b,value,h*.85,0,right-countWidth-h*1.05,h*.80,"winRowNote")
        text(b,"value",count,right-countWidth,0,countWidth,h*.80,"winCount",done and "9ff5b8" or st.theme.ink,"RIGHT")
        b.accountCount=count
        Kit.meter(b,h*.85,h*.84,w-h*1.0,math.max(2,h*.065),fraction,done and "2bd94f" or "ffd100")
        return b
    end
    -- 0.59.0 (Histórias): um capítulo da linha do tempo. Marcador (concluído, em andamento ou não iniciado), nome do
    -- capítulo, linha de estado (missão entre aspas e quem concluiu ou tem no registro), barra de progresso e, à direita,
    -- o botão (Abrir no Registro ou Capítulos da conquista). h acomoda as duas linhas pela altura de cada papel.
    function C.chapterHeight(h)
        local h1,h2=lineHeight("winSegment"),lineHeight("winRowNote")
        return math.max(h,(h1+h2+h1*(1.4/NORMAL-1))/.82)
    end
    function C.chapter(title,sub,state,fraction,x,y,w,h,action,actionLabel)
        local done,open=state=="done",state=="log"
        local h1,h2=lineHeight("winSegment"),lineHeight("winRowNote")
        local excess=1.4/NORMAL-1
        h=C.chapterHeight(h)
        local b=button(title,x,y,w,h,nil,false,title.." · "..sub,done and "icon_n_check" or "ring9_1")
        style(b,"objective",w,h); disable(b)
        local marker=math.min(h*.42,h1*1.2)
        Kit.anchor(b.icon,b,h*.16,(h-marker)/2,marker,marker)
        Kit.tint(b.icon,done and "2bd94f" or open and "ffd100" or st.theme.inkSoft,done and 1 or open and .9 or .55)
        local left=h*.16+marker+h*Kit.ROW_ICON_GAP*1.6
        local buttonW=action and math.max(h*1.4,measure(actionLabel,"winButton")+h*.5) or 0
        local room=math.max(1,w-left-buttonW-h*.30)
        local y1=math.max(h*.03,(h*.88-h1-h2-h1*excess)/2)
        main(b,title,left,y1,room,h1,"winSegment",st.theme.ink)
        text(b,"sub",sub,left,y1+h1+h1*excess,room,h2,"winRowNote",st.theme.inkSoft)
        Kit.meter(b,left,h*.90,room,math.max(2,h*.055),fraction or 0,done and "2bd94f" or "ffd100")
        local opener
        if action then
            local bh=math.min(h*.62,lineHeight("winButton")*1.7)
            opener=C.action(actionLabel,x+w-buttonW-h*.14,y+(h-bh)/2,buttonW,bh,action)
        end
        b.chapterState=state
        return b,h,opener
    end
    function C.achievement(chapter,title,count,fraction,x,y,w,h,action)
        local b=button(chapter,x,y,w,h,nil,false,chapter.." · "..title.." · "..count)
        style(b,"objective",w,h); disable(b)
        local inset=h*.22
        local countWidth=measure(count,"winCount")+1
        local right=w-inset-countWidth
        -- O capítulo para antes da contagem (um "Sem leitura" largo encostava nele em telas estreitas).
        main(b,chapter,inset,0,math.max(1,math.min(w*.45-inset,right-2*inset)),h*.60,"winRowNote")
        C.tag(title,x+w*.46,y+h*.02,w*.52,h*.54,action)
        Kit.meter(b,inset,h*.80,right-2*inset,math.max(2,h*.065),fraction,"ffd100")
        text(b,"value",count,right,h*.62,countWidth,h*.36,"winCount",st.theme.ink,"RIGHT")
    end
    return C
end

function Window.AccountFlowAudit(w)
    local flow=w.accountFlow or {}
    local counts,contrast,sequence,detail=true,true,true,false
    for _,b in ipairs(w.controls or {}) do
        local f=b.accountExtras and (b.objective and b.accountExtras.value or b.chip and b.accountExtras.count)
        if f then
            counts=counts and f:GetText()==b.accountCount and f:GetUnboundedStringWidth()<=f:GetWidth()+.01
        end
        detail=detail or b.detail
        if b.accountStyle=="chip" and b.accountClass then contrast=contrast and Kit.classContrast(b.accountClass)>=4.5 end
    end
    for i=2,#flow do
        local gap=flow[i].top-flow[i-1].bottom
        sequence=sequence and gap>=-.01 and gap<=(w.accountFlowMargin or 0)+.01
    end
    return sequence and (not detail or #flow>=2),counts,contrast
end
local windows={}
local function shown(o)
    return o and (o.IsVisible and o:IsVisible() or not o.IsVisible and o.IsShown and o:IsShown())
end
local function painted(tex)
    return shown(tex) and (not tex.GetTexture or tex:GetTexture()~=nil) and tex:GetWidth()>0
end
function Window.CounterAudit(w)
    local count=0
    for _,b in pairs(w and (w.organizerButtons or w.accountTabs or w.controls) or {}) do
        local label=b.counterLabel
        if shown(b) and shown(label) then
            count=count+1
            local badge=b.counterBadge
            local first,last=badge.c[1],badge.c[4]
            local _,_,_,left,top=first:GetPoint()
            local _,_,_,right,bottom=last:GetPoint()
            local _,_,_,textX,textY=label:GetPoint()
            right=right+last:GetWidth()
            bottom=bottom-last:GetHeight()
            if not painted(first) or not painted(last) or left<=0 or right>=b:GetWidth()
                or top>=0 or bottom<=-b:GetHeight() or math.abs(top+bottom+b:GetHeight())>.1
                or textX~=left or math.abs(textY-label:GetHeight()/2+b:GetHeight()/2)>.1
                or math.abs(label:GetWidth()-(right-left))>.1 or label:GetUnboundedStringWidth()>=label:GetWidth() then
                return false,count
            end
        end
    end
    return true,count
end
function Window.Audit(w)
    if not w or not painted(w.emblem) then return false,"Emblema ausente" end
    -- 0.53.0: Bolsas e profissões. Toda casa ocupada visível tem ícone (casa segura ou de consulta).
    if w.id=="accountItems" and w.bagCells then
        for _,cell in ipairs(w.bagCells) do
            if shown(cell.frame) and cell.filled and not painted(cell.icon) then return false,"Espaço de bolsa sem ícone" end
            -- 0.55.1: a interrogação vermelha (134400) é a falta de ícone desenhada pelo cliente: também reprova.
            local id=shown(cell.frame) and cell.filled and cell.icon.GetTextureFileID and cell.icon:GetTextureFileID()
            if id==134400 then return false,"Espaço de bolsa com ícone de interrogação" end
        end
    end
    if w.id=="bankOrganizer" and w.bankCards then
        for _,card in pairs(w.bankCards) do
            if shown(card) and (not painted(card.badge) or not card.meter or not painted(card.meter.bg)) then
                return false,"Aba do banco sem ícone ou barra"
            end
        end
    end
    -- 0.59.1: peças exigidas por cena, como no mockup. Estrela e rastreio só existem no Registro de Missões e em
    -- Coleções; Histórias exige nós de capítulo e selo de pontos; Conta exige cabeçalho de personagens, casas da tabela
    -- e legenda. Na 0.59.0 a regra do Registro valia para as três abas de Missões e reprovava Histórias e Conta.
    local panel=w.id=="qlog" and (w.qlogPanel or "log") or nil
    local tracked=w.id=="mounts" or panel=="log"
    local rows,details,chips,bars,objectives,chapters,seals,heads,cells=0,0,0,0,0,0,0,0,0
    for _,b in ipairs(w.controls or {}) do
        local text=b.label:GetText() or ""
        if text:find("%[[xX ]%]") then return false,"Marca de texto no lugar do ícone" end
        if b.row and tracked and not painted(b.accountStar or b.star) then return false,"Estrela ausente" end
        if b.row or b.detail or b.objective then
            if not painted(b.icon) then return false,"Ícone ausente" end
            if b.row then rows=rows+1 end
            if b.detail then details=details+1 end
            if b.objective then objectives=objectives+1 end
            if (w.id=="qlog" or w.id=="mounts") and not b.detail then
                if not painted(b.track) then return false,"Trilha de progresso ausente" end
                if painted(b.fill) then bars=bars+1 end
            end
        end
        if b.chapterState then chapters=chapters+1 end
        local value=b.row and b.accountExtras and b.accountExtras.value
        -- O selo é o rótulo do valor sobre a pílula (roundRect, sem textura própria para painted).
        if value and shown(value) and (value:GetText() or ""):find("%d") and b.accountPill then seals=seals+1 end
        if b.personHeader then heads=heads+1 end
        if b.cellState then
            if b.cellState~="log" and b.cellState~="unknown" and not painted(b.icon) then return false,"Casa da tabela sem ícone" end
            cells=cells+1
        end
        if b.chip then
            if not b.description:find("%d") then return false,"Filtro sem contagem" end
            chips=chips+1
        end
    end
    if tracked and w.id=="qlog" and not w.accountEmpty and not painted(w.questStar) then return false,"Rastreio ausente" end
    if tracked then
        if chips<3 or not w.accountEmpty and (rows<1 or details<1) then return false,"Linhas, detalhes ou filtros incompletos" end
        if w.id=="qlog" and not w.accountEmpty and (bars==0 or objectives==0) then return false,"Objetivos ou barras ausentes" end
    elseif panel=="stories" then
        if chips<3 or not w.accountEmpty and (rows<1 or details<1) then return false,"Linhas, detalhes ou filtros incompletos" end
        if not w.accountEmpty and chapters<1 then return false,"Nó de capítulo ausente" end
        if not w.accountEmpty and seals<1 then return false,"Selo de pontos ausente" end
    elseif panel=="account" then
        if chips<3 then return false,"Filtros incompletos" end
        if not w.accountEmpty and (heads<1 or cells<1) then return false,"Cabeçalho de personagens ou casas da tabela ausentes" end
        if (w.accountLegend or 0)<4 then return false,"Legenda incompleta" end
    end
    return true
end
function Window.AccountRegions(w)
    local results={}
    for _,name in ipairs({"header","tabs","search","chips","rows","details"}) do
        local regions=w.accountRegions and w.accountRegions[name]
        local ok=regions and #regions>0 or false
        for _,part in ipairs(regions or {}) do if not shown(part) or part:GetWidth()<=0 then ok=false end end
        results[#results+1]={name=name,visible=ok}
    end
    return results
end
-- Tamanho físico de um texto visível contra o papel da escala (pixels físicos, com o Tamanho do texto da janela).
function Window.AccountFontAtLeast(w,part,role)
    if not w.accountTextSize or not shown(part) then return false end
    local physical=addon.FontAPI.Physical(part)
    local ok,scale=pcall(addon.FontAPI.Scale,w.accountTextSize)
    if not physical or not ok or not scale[role] then return false end
    return physical>=scale[role]*scale.pixelsPerUIUnit-.01
end
function Window.AccountAudit(w)
    local function fontAtLeast(part,role) return Window.AccountFontAtLeast(w,part,role) end
    local header=w.accountRegions and w.accountRegions.header or {}
    local fonts=fontAtLeast(header[1],"winTitle") and fontAtLeast(header[2],"winSubtitle")
    local cards=w.accountCards and w.accountCards.detail and painted(w.accountCards.detail.c[1]) or false
    local quoteRequired=false
    for _,b in ipairs(w.controls or {}) do
        if b.row then
            fonts=fonts and fontAtLeast(b.label,"winNav") and fontAtLeast(b.accountExtras and b.accountExtras.sub,"winRowNote")
            cards=cards and b.accountBorder and painted(b.accountBorder.c[1]) or false
        elseif b.detail then quoteRequired=quoteRequired or b.description:find("\n",1,true)~=nil end
    end
    if quoteRequired then cards=cards and w.accountCards.quote and painted(w.accountCards.quote.c[1]) or false end
    return fonts==true,cards==true
end
-- Isolamento dos prints do autoteste. Só as raízes próprias das janelas registradas e da bolsa entram: nunca o
-- UIParent, a interface fixa (cantos, olho, minimapa, notificações, bloco central), a janela testada nem uma raiz
-- que a contenha. As outras ficam transparentes durante o print (SetAlpha, sem Hide: o estado de cada módulo não
-- muda) e voltam ao alfa anterior em Window.Release.
local function contains(root,frame)
    while frame do
        if frame==root then return true end
        frame=frame.GetParent and frame:GetParent() or nil
    end
    return false
end
local function opaque(frame)
    local alpha=1
    while frame and alpha>0 do
        alpha=alpha*(frame.GetAlpha and frame:GetAlpha() or 1)
        frame=frame.GetParent and frame:GetParent() or nil
    end
    return alpha>0
end
-- part: janelas que fazem parte da cena (0.59.3: a aba Bolsas fictícia ao lado da loja na cena vendedor).
local function others(target,part)
    local roots,seen={},{}
    local function add(root)
        if not root or seen[root] or root==UIParent or contains(root,target) then return end
        for _,companion in ipairs(part or {}) do if companion==root or contains(root,companion) then return end end
        seen[root]=true
        if shown(root) and opaque(root) then roots[#roots+1]=root end
    end
    for _,w in ipairs(windows) do if shown(w.frame) then add(w.parent) end end
    return roots
end
function Window.Alone(target,part)
    return #others(target,part)==0
end
-- Devolve a janela testada (ou nil) e a sessão do isolamento, para Window.Release.
function Window.Isolate(target)
    local current
    for _,w in ipairs(windows) do
        if w.frame==target or w.parent==target then current=w end
    end
    local session={}
    for _,root in ipairs(others(target)) do
        session[#session+1]={root=root,alpha=root:GetAlpha()}
        root:SetAlpha(0)
    end
    return current,session
end
function Window.Release(session)
    for _,entry in ipairs(session or {}) do pcall(entry.root.SetAlpha,entry.root,entry.alpha) end
end
local ids={"qlog","economy","mounts","accountItems","bankOrganizer","bookWindow","aboutWindow","chatWindow"}
function Window.Restore(id)
    if not Window.profiles or inCombat() then return false end
    local layout=Window.profiles.Pieces()
    for _,key in ipairs(ids) do
        if (not id or id==key) and layout[key] then layout[key].x,layout[key].y=nil,nil end
    end
    local ok=Window.profiles.SetPieces(layout)
    if addon.ConfigurationUI and addon.ConfigurationUI.IsOpen() then addon.ConfigurationUI.Refresh() end
    return ok
end
-- 0.55.0: "Restaurar tamanho" (menu do cabeçalho e Configurações → Geral): as janelas voltam ao tamanho padrão; a
-- posição fica.
function Window.RestoreSize(id)
    if not Window.profiles or inCombat() then return false end
    local layout=Window.profiles.Pieces()
    for _,key in ipairs(ids) do
        if (not id or id==key) and layout[key] then layout[key].w,layout[key].h=nil,nil end
    end
    local ok=Window.profiles.SetPieces(layout)
    if addon.ConfigurationUI and addon.ConfigurationUI.IsOpen() then addon.ConfigurationUI.Refresh() end
    return ok
end
-- 0.56.2: o autoteste mede as janelas no tamanho e na posição padrão. Cópia da camada sem x, y, w e h das janelas do
-- kit (escala, opacidade e visibilidade ficam; as outras peças ficam como estão). A camada do jogador é guardada pelo
-- autoteste e volta no fim.
function Window.DefaultLayout(layout)
    local result={}
    for id,entry in pairs(type(layout)=="table" and layout or {}) do
        local copy,filled={},false
        for key,value in pairs(type(entry)=="table" and entry or {}) do copy[key]=value end
        for _,key in ipairs(ids) do if key==id then copy.x,copy.y,copy.w,copy.h=nil,nil,nil,nil end end
        for _ in pairs(copy) do filled=true; break end
        if filled then result[id]=copy end
    end
    return result
end
-- 0.58.0: camada do autoteste (Processos/Autoteste.md, "Janelas no padrão"). Defeito da 0.57.1: o print organizador_aba
-- pegou a janela do Organizador no lugar arrastado pelo jogador (x e y gravados no perfil), e o recorte fixo do comparador
-- pegou o mundo do jogo. Limpar a camada uma vez no início (DefaultLayout) não bastava: o que for gravado depois, ou uma
-- gravação recusada, devolvia o lugar do jogador. Agora, enquanto o autoteste roda, a camada efetiva (Window.Effective, que
-- todas as janelas e peças leem) ignora os valores que ainda são os do jogador: lugar e tamanho das janelas e o lugar do
-- minimapa, dos cantos e das notificações (que formam o espaço de referência das janelas da conta). O que o autoteste
-- grava (redimensionar ao mínimo, a cena de edição) continua valendo, porque difere do que o jogador tinha. Arrastar ou
-- redimensionar com o mouse fica parado até o fim. Só memória: um /reload no meio deixa o perfil do jogador intacto.
Window.TEST_HUD={"minimap","cornerLeft","cornerRight","notifications"}
local testSnapshot
-- layout: a camada do jogador no começo do autoteste; nil desliga.
function Window.UseTestLayer(layout)
    if layout==nil then testSnapshot=nil; return end
    testSnapshot={}
    local function keep(id)
        local e=type(layout)=="table" and layout[id]
        testSnapshot[id]=type(e)=="table" and {x=e.x,y=e.y,w=e.w,h=e.h} or {}
    end
    for _,id in ipairs(ids) do keep(id) end
    for _,id in ipairs(Window.TEST_HUD) do keep(id) end
end
function Window.TestLayerOn() return testSnapshot~=nil end
local function testView(layout)
    if not testSnapshot then return layout end
    local result={}
    for id,entry in pairs(type(layout)=="table" and layout or {}) do result[id]=entry end
    local function strip(id,size)
        local e,u=result[id],testSnapshot[id]
        if type(e)~="table" or not u or e.x~=u.x or e.y~=u.y or e.w~=u.w or e.h~=u.h then return end
        local copy={}
        for k,v in pairs(e) do copy[k]=v end
        copy.x,copy.y=nil,nil
        if size then copy.w,copy.h=nil,nil end
        result[id]=copy
    end
    for _,id in ipairs(ids) do strip(id,true) end
    -- O histórico das notificações guarda o tamanho do jogador (Window.Save ao fechar): volta ao padrão também.
    for _,id in ipairs(Window.TEST_HUD) do strip(id,id=="notifications") end
    return result
end
Window.TestView=testView

-- Prévia do arraste de redimensionar: a entrada da peça ainda não gravada no perfil. Quem lê a camada para posicionar
-- (Bootstrap, provedor Pieces das janelas) passa por WithPreview; só a janela arrastada muda, sem avisar as outras.
Window.preview={}
function Window.WithPreview(layout)
    layout=testView(layout)
    local any=false
    for _ in pairs(Window.preview) do any=true; break end
    if not any then return layout end
    local result={}
    for id,entry in pairs(layout or {}) do result[id]=entry end
    for id,entry in pairs(Window.preview) do result[id]=entry end
    return result
end

-- Camada que as peças leem: a do perfil, com a camada do autoteste e a prévia do redimensionar.
function Window.Effective(layout) return Window.WithPreview(layout) end

-- Estado lembrado (0.55.0, Roadmap 3.12) -------------------------------------------------------------------------------
-- Cada janela registra o que lembrar: save() devolve { chave = valor simples } e load(mapa) aplica o que ainda vale
-- (aba, filtro ou item que não existem mais são ignorados pela própria janela). O estado vai para o campo winState do
-- perfil em uso (WindowLayout.EncodeState): ao fechar a janela e ao sair do jogo com ela aberta. Reabrir na mesma
-- sessão já encontra o estado em memória; Recall só carrega na primeira abertura e depois de trocar de perfil.
local kept={}
local function stateMap(settings)
    return addon.WindowLayout.DecodeState(settings.Read("winState") or "") or {}
end
function Window.Keep(id,spec) kept[id]=spec end
-- Sair do jogo, /reload ou tela de carregamento (PLAYER_LEAVING_WORLD, no Bootstrap) com a janela aberta também guarda.
function Window.SaveOpen()
    for key,entry in pairs(kept) do
        local ok,shown=addon.DiagnosticAPI.Try(entry.shown or function() return false end)
        if not ok then addon.DiagnosticAPI.Record("interface","window_state_failed",shown,{stage="shown",window=key})
        elseif shown then Window.Save(key) end
    end
end
function Window.Save(id)
    local spec=kept[id]
    if not spec or not spec.settings then return false end
    local ok,value=addon.DiagnosticAPI.Try(spec.save)
    if not ok then addon.DiagnosticAPI.Record("interface","window_state_failed",value,{stage="save",window=id}); return false end
    local all=stateMap(spec.settings)
    local filled=false
    if type(value)=="table" then for _ in pairs(value) do filled=true; break end end
    all[id]=filled and value or nil
    local text=addon.WindowLayout.EncodeState(all)
    if text==(spec.settings.Read("winState") or "") then return true end
    return spec.settings.Set("winState",text)==true
end
function Window.Recall(id)
    local spec=kept[id]
    if not spec or not spec.settings then return false end
    local profile=Window.profiles and Window.profiles.Active() or "?"
    if spec.recalled==profile then return false end
    spec.recalled=profile
    local map=stateMap(spec.settings)[id]
    if not map then return false end
    local ok,fault=addon.DiagnosticAPI.Try(spec.load,map)
    if not ok then addon.DiagnosticAPI.Record("interface","window_state_failed",fault,{stage="load",window=id}); return false end
    return true
end
-- Testes e autoteste: esquece o que foi carregado (a próxima abertura relê o perfil, como depois de um /reload).
function Window.ForgetRecall(id) for key,spec in pairs(kept) do if not id or key==id then spec.recalled=nil end end end

-- Roladores com estado próprio. O autoteste usa o contrato do dono para manter desenho e posição em sincronia.
local scrollControls={}
function Window.TrackScroll(frame, name, read, write, remember)
    local controls=scrollControls[frame] or {}
    scrollControls[frame]=controls
    controls[#controls+1]={name=name,read=read,write=write,remember=remember}
end
function Window.ScrollControls(frame) return scrollControls[frame] end
function Window.RememberScroll()
    local restore={}
    for _,controls in pairs(scrollControls) do
        for _,control in ipairs(controls) do
            if control.remember then restore[#restore+1]=control.remember()
            else
                local position=control.read()
                restore[#restore+1]=function() control.write(position) end
            end
        end
    end
    return restore
end

function Window.Position(x,y,w,h,vw,vh)
    return math.max(0,math.min(x,vw-w)),math.max(0,math.min(y,vh-h))
end
-- Ordem de frente (ADR-020): a janela aberta ou clicada por último fica na frente, na mesma camada (HIGH) e na mesma
-- pilha para todas. Os menus (DIALOG) e as notificações temporárias (TOOLTIP) ficam acima. Em combate, a janela com
-- botões seguros não pode mudar de nível: fica onde está, as outras passam por cima dela e a pilha se acerta no fim da
-- luta.
-- 0.86.0: o chat é a exceção. Parado, fica numa vaga abaixo de todas (STACK.low); em uso, entra na mesma pilha. As
-- outras começam uma vaga acima, também sem o chat aberto, para ele caber embaixo de uma janela com botões seguros, que
-- não muda de nível na luta.
Window.STACK={low=10,base=90,step=80}
local stack,resting={},{}
local function arrange(parent)
    local locked=inCombat()
    local level=Window.STACK.base
    for _,p in ipairs(stack) do
        if resting[p] and resting[p].down then
            if p:GetFrameStrata()~="HIGH" then p:SetFrameStrata("HIGH") end
            if p:GetFrameLevel()~=Window.STACK.low then p:SetFrameLevel(Window.STACK.low) end
        elseif p==parent or p:IsShown() then
            if locked and p.IsProtected and p:IsProtected() then level=math.max(level,p:GetFrameLevel())
            else
                if p:GetFrameStrata()~="HIGH" then p:SetFrameStrata("HIGH") end
                if p:GetFrameLevel()~=level then p:SetFrameLevel(level) end
            end
            level=level+Window.STACK.step
        end
    end
end
local function raise(parent)
    for i,p in ipairs(stack) do if p==parent then table.remove(stack,i); break end end
    stack[#stack+1]=parent
end
local function front(parent)
    raise(parent)
    if resting[parent] then resting[parent].down,resting[parent].away=false,false
    else
        -- Outra janela veio para a frente: o chat desce. Com o cursor num campo dele, continua na frente até soltar.
        for p,state in pairs(resting) do
            if not state.down and p:IsShown() then
                state.away=true
                if state.busy() then raise(p) else state.down=true end
            end
        end
    end
    arrange(parent)
end
Window.Front=front
-- Janela que descansa embaixo (o chat). busy() diz se há cursor num campo dela. Rest a põe embaixo, a não ser que
-- esteja em digitação; aí ela desce quando o campo perder o foco (Window.Settle), se o último uso foi fora dela.
function Window.Resting(parent,busy)
    resting[parent]={busy=busy,down=true,away=false}
    raise(parent)
end
function Window.Rest(parent)
    local state=resting[parent]
    if not state or state.down then return end
    state.away=true
    if state.busy() then return end
    state.down=true
    arrange()
end
function Window.Settle(parent)
    local state=resting[parent]
    if state and state.away then Window.Rest(parent) end
end
function Window.IsResting(parent) return resting[parent]~=nil and resting[parent].down end
-- Clicar em qualquer parte da janela a traz para a frente, inclusive em botões e campos de dentro dela.
function Window.RaiseOnClick(frame,parent)
    frame:SetScript("OnMouseDown",function() front(parent) end)
    if not frame.RegisterEvent or not GetMouseFoci then return end
    frame:RegisterEvent("GLOBAL_MOUSE_DOWN")
    frame:SetScript("OnEvent",addon.Performance.Wrap("Window.OnEvent",function()
        if not frame:IsVisible() then return end
        local f=GetMouseFoci()[1]
        while f and not (f.IsForbidden and f:IsForbidden()) do
            if f==parent then front(parent); return end
            f=f.GetParent and f:GetParent()
        end
        Window.Rest(parent)
    end))
end
-- Teclado das janelas em combate (ADR-020). SetPropagateKeyboardInput é bloqueada para addons durante a luta, em
-- qualquer quadro. Uma janela só escuta o teclado fora de combate: o começo da luta o desliga, a janela continua aberta
-- e no mouse, e o fim da luta o religa se ela ainda estiver à vista. EnableKeyboard não é bloqueada em quadro comum.
local keyboards,guard={}
local function listen(root)
    root:SetPropagateKeyboardInput(true)
    root:EnableKeyboard(true)
end
function Window.Keyboard(root,on)
    keyboards[root]=on and true or nil
    if on and not guard then
        guard=CreateFrame("Frame")
        guard:RegisterEvent("PLAYER_REGEN_DISABLED")
        guard:RegisterEvent("PLAYER_REGEN_ENABLED")
        guard:SetScript("OnEvent",addon.Performance.Wrap("Window.OnCombat",function(_,event)
            for each in pairs(keyboards) do
                if event=="PLAYER_REGEN_DISABLED" then each:EnableKeyboard(false)
                elseif each:IsVisible() then listen(each) end
            end
            if event=="PLAYER_REGEN_ENABLED" then arrange() end
        end))
    end
    if not inCombat() then
        if on then listen(root) else root:EnableKeyboard(false) end
    elseif not (root.IsProtected and root:IsProtected()) then root:EnableKeyboard(false) end
end
-- Devolve a tecla ao jogo (true) ou fica com ela (false).
function Window.PassKey(root,value)
    if not inCombat() then root:SetPropagateKeyboardInput(value) end
end
function Window.Handle(w,head,parent,id)
    if not id or not head.EnableMouse then return end
    head:EnableMouse(true)
    -- parent é a referência da âncora; a camada própria da janela é w.parent.
    local drag
    local function place(x,y)
        w.frame:ClearAllPoints()
        w.frame:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    end
    local function move()
        local d=drag
        if not d or inCombat() then return end
        local x,y=GetCursorPosition()
        d.x,d.y=Window.Position(d.left+(x-d.cx)/d.scale,d.top-(y-d.cy)/d.scale,d.w,d.h,d.vw,d.vh)
        place(d.x,d.y)
    end
    head:SetScript("OnMouseDown",function(_,key)
        front(w.parent)
        if inCombat() or not Window.profiles or Window.TestLayerOn() then return end
        if key=="RightButton" then
            if MenuUtil and MenuUtil.CreateContextMenu then
                MenuUtil.CreateContextMenu(head,function(_,menu)
                    menu:CreateButton("Restaurar posição",function() Window.Restore(id) end)
                    if w.resizable then menu:CreateButton("Restaurar tamanho",function() Window.RestoreSize(id) end) end
                end)
            end
            return
        end
        if key~="LeftButton" then return end
        local root=UIParent:GetEffectiveScale()
        local scale=w.frame:GetEffectiveScale()
        local cx,cy=GetCursorPosition()
        local vw,vh=UIParent:GetWidth()*root/scale,UIParent:GetHeight()*root/scale
        drag={cx=cx,cy=cy,root=root,left=w.frame:GetLeft(),top=vh-w.frame:GetTop(),scale=scale,
            w=w.frame:GetWidth(),h=w.frame:GetHeight(),vw=vw,vh=vh,profile=Window.profiles.Active()}
        head:SetScript("OnUpdate",addon.Performance.Wrap("Window.OnUpdate2",move,head))
    end)
    head:SetScript("OnMouseUp",function()
        if not drag then return end
        local d=drag
        move(); drag=nil; head:SetScript("OnUpdate",nil)
        if inCombat() or not d.x or d.profile~=Window.profiles.Active() then return end
        local layout=Window.profiles.Pieces()
        local dx,dy=d.x-d.left,d.top-d.y
        if math.abs(dx)+math.abs(dy)<1 then return end
        if w.settings and addon.Pieces.Get(id) then
            local view=addon.DiagnosticAPI.Dimensions(UIParent)
            local k=d.scale/d.root
            local moved=addon.Pieces.MoveTo(id,view.viewportWidth,view.viewportHeight,addon.FontAPI.Scale(w.settings.Read("textSize")),
                layout,{scale=w.settings.Read("interfaceScale"),alpha=w.settings.Read("pieceAlpha")},d.x*k,d.y*k)
            if moved then Window.profiles.SetPieces(moved) end
            return
        end
        local e=layout[id] or {}
        e.x,e.y=(e.x or 0)+100*dx/d.vh,(e.y or 0)+100*dy/d.vh
        layout[id]=e
        Window.profiles.SetPieces(layout)
    end)
end
-- Redimensionar pelas bordas e cantos (0.55.0, Roadmap 3.12) -------------------------------------------------------
-- Oito alças finas por dentro do aro (quatro bordas e quatro cantos), acima do conteúdo: ao passar o mouse a alça
-- acende e o cursor muda; apertar e arrastar muda o retângulo. A prévia vai para Window.preview (sem gravar no perfil
-- nem avisar as outras janelas) e só a janela arrastada se refaz (options.Relayout(true)), no máximo uma vez por
-- quadro e só quando o retângulo mudou; parado, o OnUpdate da alça só compara. Soltar grava w, h, x e y no perfil
-- (SetPieces). Em combate nada muda: as janelas com casas seguras (bolsa) não podem refazer âncoras, e todas seguem a
-- mesma regra; apertar a alça mostra um aviso discreto. A conta: Pieces.Resize (mínimo usável, máximo na tela).
-- Tamanhos das alças em px físicos.
Window.GRIP={edge=6,corner=18}
local GRIPS={{"L"},{"R"},{"T"},{"B"},{"T","L"},{"T","R"},{"B","L"},{"B","R"}}
function Window.Grips(w,frame,options)
    local settings=options.Settings
    local function read(key) return settings and settings.Read(key) end
    local drag
    w.grips={}
    w.combatNotices=0
    local function general() return {scale=read("interfaceScale"),alpha=read("pieceAlpha")} end
    local function placement(layout)
        local d=addon.DiagnosticAPI.Dimensions(UIParent)
        local sizes=addon.FontAPI.Scale(read("textSize"))
        return d,sizes,addon.Pieces.Place(w.id,d.viewportWidth,d.viewportHeight,sizes,layout,general())
    end
    function w.ResizeBegin(edges)
        if inCombat() or not Window.profiles or drag then return false end
        local layout=Window.WithPreview(Window.profiles.Pieces())
        local _,_,placed=placement(layout)
        if not placed or not placed.limits then return false end
        local k=placed.scale
        drag={edges=edges,profile=Window.profiles.Active(),k=k,
            start={left=placed.left,top=placed.top,width=placed.width,height=placed.height},
            minW=placed.limits.minWidth*k,minH=placed.limits.minHeight*k,maxW=placed.limits.maxWidth*k,maxH=placed.limits.maxHeight*k}
        return true
    end
    -- dx para a direita e dy para baixo, em unidades do UIParent, desde o começo do arraste. Devolve o retângulo efetivo.
    function w.ResizeMove(dx,dy)
        local d=drag
        if not d or inCombat() then return nil end
        local r=d.start
        local left,top,width,height=r.left,r.top,r.width,r.height
        local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
        if d.edges.L then width=clamp(r.width-dx,d.minW,d.maxW); left=r.left+r.width-width
        elseif d.edges.R then width=clamp(r.width+dx,d.minW,d.maxW) end
        if d.edges.T then height=clamp(r.height-dy,d.minH,d.maxH); top=r.top+r.height-height
        elseif d.edges.B then height=clamp(r.height+dy,d.minH,d.maxH) end
        local key=string.format("%.1f:%.1f:%.1f:%.1f",left,top,width,height)
        if key==d.last then return d.placed end
        d.last=key
        local view,sizes=addon.DiagnosticAPI.Dimensions(UIParent),addon.FontAPI.Scale(read("textSize"))
        local layer,placed=addon.Pieces.Resize(w.id,view.viewportWidth,view.viewportHeight,sizes,Window.profiles.Pieces(),general(),
            {left=left,top=top,width=width,height=height})
        if not layer then return d.placed end
        Window.preview[w.id]=layer[w.id] or {}
        d.placed=placed
        w.relayouts=(w.relayouts or 0)+1
        options.Relayout(true)
        return placed
    end
    function w.ResizeEnd(cancel)
        local d=drag
        drag=nil
        if not d then return false end
        local entry=Window.preview[w.id]
        Window.preview[w.id]=nil
        if cancel or inCombat() or not entry or d.profile~=Window.profiles.Active() then
            if not inCombat() then options.Relayout(false) end
            return false
        end
        local layout=Window.profiles.Pieces()
        layout[w.id]=entry
        return Window.profiles.SetPieces(layout)
    end
    function w.Resizing() return drag~=nil end
    local function notice(grip)
        w.combatNotices=w.combatNotices+1
        local tip=GameTooltip
        if tip and tip.SetOwner then
            tip:SetOwner(grip,"ANCHOR_CURSOR")
            tip:SetText("Em combate: redimensione a janela depois do combate.",1,1,1)
            tip:Show()
        end
    end
    for _,list in ipairs(GRIPS) do
        local g=CreateFrame("Frame",nil,frame)
        g:EnableMouse(true)
        g.edges={}
        for _,edge in ipairs(list) do g.edges[edge]=true end
        g.hl=g:CreateTexture(nil,"OVERLAY")
        g.hl:SetAllPoints(g); g.hl:SetColorTexture(1,1,1,.22); g.hl:Hide()
        g:SetScript("OnEnter",function(self)
            self.over=true
            if inCombat() then return end
            self.hl:Show()
            if SetCursor then SetCursor("UI_RESIZE_CURSOR") end
        end)
        g:SetScript("OnLeave",function(self)
            self.over=false
            if not drag then self.hl:Hide() end
            if ResetCursor then ResetCursor() end
            local tip=GameTooltip
            if tip and tip.IsOwned and tip:IsOwned(self) then tip:Hide() end
        end)
        g:SetScript("OnMouseDown",function(self,button)
            if button~="LeftButton" or Window.TestLayerOn() then return end
            if inCombat() then notice(self); return end
            if not w.ResizeBegin(self.edges) then return end
            local scale=UIParent:GetEffectiveScale()
            local cx,cy=GetCursorPosition()
            self:SetScript("OnUpdate",addon.Performance.Wrap("Window.OnUpdate3",function()
                if inCombat() then self:SetScript("OnUpdate",nil); self.hl:Hide(); w.ResizeEnd(true); return end
                local x,y=GetCursorPosition()
                w.ResizeMove((x-cx)/scale,-(y-cy)/scale)
            end,self))
        end)
        g:SetScript("OnMouseUp",function(self)
            self:SetScript("OnUpdate",nil)
            if not self.over then self.hl:Hide() end
            w.ResizeEnd(false)
        end)
        g:SetScript("OnHide",function(self)
            if self:GetScript("OnUpdate") then self:SetScript("OnUpdate",nil); w.ResizeEnd(true) end
            self.hl:Hide()
        end)
        w.grips[#w.grips+1]=g
    end
    -- Lugar das alças (unidades do quadro): bordas de Window.GRIP.edge e cantos de Window.GRIP.corner px físicos.
    function w.PlaceGrips(width,height)
        local ppu=addon.FontAPI.PixelsPerUnit(frame) or 1
        local e,c=Window.GRIP.edge/ppu,Window.GRIP.corner/ppu
        local level=frame:GetFrameLevel()+70
        local spots={L={0,c,e,height-2*c},R={width-e,c,e,height-2*c},T={c,0,width-2*c,e},B={c,height-e,width-2*c,e},
            TL={0,0,c,c},TR={width-c,0,c,c},BL={0,height-c,c,c},BR={width-c,height-c,c,c}}
        for _,g in ipairs(w.grips) do
            local key=(g.edges.T and "T" or g.edges.B and "B" or "")..(g.edges.L and "L" or g.edges.R and "R" or "")
            local spot=spots[key]
            Kit.anchor(g,frame,spot[1],spot[2],spot[3],spot[4])
            if g:GetFrameLevel()~=level then g:SetFrameLevel(level) end
            g:Show()
        end
    end
end
function Window.New(parent,options)
    options=options or {}
    local w={parent=parent,id=options.Piece,settings=options.Settings}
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
    Window.Handle(w,head,parent,w.id)
    -- 0.55.0: alças de redimensionar só em peça redimensionável e com Relayout (a janela se refaz durante o arraste).
    local pieceSpec=w.id and addon.Pieces.Get(w.id)
    w.resizable=pieceSpec~=nil and pieceSpec.resizable==true and type(options.Relayout)=="function"
    if w.resizable then Window.Grips(w,frame,options) end
    if w.id then Window.RaiseOnClick(frame,parent) end
    local function safe(fn,stage)
        return function(...)
            local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
            if not ok then if options.Error then options.Error(a,stage or "window_callback") end; return end
            return a,b
        end
    end
    close:SetScript("OnClick",safe(function() if options.Close then options.Close() end end,"window_close"))
    local function paintClose(self)
        local theme=st.theme
        if theme then Kit.ink(self.label,self.hovered and theme.inkCloseHover or theme.inkClose) end
        self.label:SetAlpha(1)
    end
    close:SetScript("OnEnter",function(self) self.hovered=true; paintClose(self) end)
    close:SetScript("OnLeave",function(self) self.hovered=false; paintClose(self) end)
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
        if animated() and frame:IsShown() and st.layout then frame:SetScript("OnUpdate",addon.Performance.Wrap("Window.OnUpdate4",safe(update,"window_effects"),frame))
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
    -- title, subtitle, slotWidth, slotHeight, footHeight, headless, closeRole, minBodyHeight, minBody }. Devolve a
    -- geometria do conteúdo (bodyHeight é a altura da tela do corpo; viewHeight, a parte visível).
    -- headless (0.23.1): sem barra de título (a Sobre do mockup abre direto com a marca); fica só o "×" no canto de
    -- cima, por cima do corpo, no papel closeRole (padrão winClose). O corpo começa no alto do couro.
    function w.Render(spec)
        local L,theme,ts=spec.layout,spec.theme,spec.type
        if (w.id=="bookWindow" or w.id=="aboutWindow") and Window.profiles then
            local pos=Window.Effective(Window.profiles.Pieces())[w.id]
            if pos then
                local view=addon.DiagnosticAPI.Dimensions(UIParent)
                local copy={}
                for k,v in pairs(L) do copy[k]=v end
                L=copy
                local unit=view.viewportHeight/100
                L.x,L.top=Window.Position(L.x+(pos.x or 0)*unit,L.top-(pos.y or 0)*unit,L.width,L.height,view.viewportWidth,view.viewportHeight)
            end
        end
        st.layout,st.theme=L,theme
        local sizes=spec.sizes
        local width,height=L.width,L.height
        local glass=theme.glass==true
        local px=L.px
        frame:ClearAllPoints(); frame:SetPoint("TOPLEFT",parent,"TOPLEFT",L.x,-L.top); frame:SetSize(width,height)
        if w.PlaceGrips then w.PlaceGrips(width,height) end
        local accountScale
        if spec.accountTextSize then
            sizes,accountScale=Kit.AccountScale(frame,spec.accountTextSize,sizes)
            ts=Kit.Typesetter(function() return sizes end,frame)
            w.accountTextSize=spec.accountTextSize
        end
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
        if accountScale then crestWidth,crestHeight,crestFlow=35*accountScale,35*accountScale,35*accountScale end
        local titleText=spec.title or ""
        local tw,th=ts.line(ui.title,glass and Kit.IridescentText(theme,titleText) or titleText,"winTitle",theme.ink)
        local subtitleHeight=0
        local textLeft=leftPad+crestWidth+L.headGap+(theme.crestWide and -.3*L.uo or 0)
        if accountScale then textLeft=leftPad+crestWidth+10.5*accountScale end
        local closeRole=spec.closeRole or "winClose"
        local closeWidth=ts.line(close.label,"×",closeRole,theme.inkClose)
        close.label.nerdContrastBg=spec.headless and addon.DialogueThemes.Surface(theme) or addon.DialogueThemes.HeaderBackground(theme)
        ui.subtitle.nerdContrastBg=addon.DialogueThemes.HeaderBackground(theme)
        local closeBox=math.max(closeWidth+.3*L.u,.9*L.u)
        local accountHeading=w.id=="mounts" or w.id=="qlog" or w.id=="economy" or w.id=="accountItems" or w.id=="professionOverview"
        local headingCaption=spec.accountCaption or "Rastreando"
        local slotWidth=spec.slotWidth or (emblems[w.id] and iw*.2 or 0)
        local headingScale=sizes.winStatNote/9.52
        if accountHeading and not spec.slotWidth then
            if not ui.totalCaption then ui.totalCaption=Kit.label(slot) end
            ui.totalCaption.nerdContrastBg=ui.subtitle.nerdContrastBg
            local captionWidth=ts.line(ui.totalCaption,headingCaption,"winStatNote",theme.inkHeader)
            slotWidth=math.min(iw*.22,math.max(captionWidth, spec.accountCaption and sizes.winStat*5.5 or 0)+21*headingScale)
        end
        if emblems[w.id] and not spec.slotWidth then
            spec.slotHeight=math.max(sizes.winRow*1.65,crestFlow)
            if accountHeading then spec.slotHeight=(sizes.winStat+sizes.winStatNote)*NORMAL+9.1*headingScale end
        end
        local right=iw-L.headRight-closeBox-(slotWidth>0 and L.headGap or 0)-slotWidth
        local textRoom=math.max(1,right-L.headGap-textLeft)
        if spec.subtitle and spec.subtitle~="" then
            subtitleHeight=ts.text(ui.subtitle,spec.subtitle,"winSubtitle",textRoom); Kit.ink(ui.subtitle,theme.inkHeader)
        else ui.subtitle:Hide() end
        tw=math.min(tw,textRoom); ui.title:SetWidth(tw)
        -- Linha do título: a altura medida do texto (o line-height 1,15 do mockup encostaria a tinta do título no
        -- subtítulo, que o jogo desenha com a altura natural da Noto Sans), com uma folga de 5%.
        local titleLine=th*1.05
        if accountScale then
            titleLine=math.max(titleLine,ui.title:GetHeight(),ui.title:GetStringHeight())+1.12*accountScale
        end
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
        if emblems[w.id] then
            if not ui.emblem then
                ui.emblem=Kit.texture(head,"OVERLAY",1,emblems[w.id])
                ui.badge=Kit.roundRect(head,"BACKGROUND",1,1)
            end
            local size=accountScale and crestHeight or crestHeight*.9
            local x0=leftPad+(crestWidth-size)/2
            ui.crest:Hide(); ui.crestShadow:Hide()
            ui.badge.Place(x0,centerY-size/2,size,size,size*.28)
            ui.badge.Color(theme.fx1 or theme.glow,.32,theme.cover1,.36)
            local iconRatio=accountScale and .62 or .68
            Kit.anchor(ui.emblem,head,x0+size*(1-iconRatio)/2,centerY-size*iconRatio/2,size*iconRatio,size*iconRatio)
            Kit.tint(ui.emblem,theme.fx2 or theme.glow,1)
            w.emblem=ui.emblem
            if not spec.slotWidth then
                if not ui.total then
                    ui.total=Kit.label(slot)
                    ui.totalBg=Kit.roundRect(slot,"BACKGROUND",0,1)
                end
                local h=spec.slotHeight
                ui.totalBg.Place(0,0,slotWidth,h,h*.24); ui.totalBg.Color("000000",.3)
                function w.Total(value)
                    local size=ts.line(ui.total,value,"winStatNote",theme.ink)
                    ui.total:SetWidth(math.min(slotWidth,size))
                    Kit.anchor(ui.total,slot,math.max(0,(slotWidth-size)/2),(h-sizes.winStatNote*1.4)/2)
                end
                w.Total(spec.total or "")
                if accountHeading then
                    if not ui.totalBorder then ui.totalBorder=Kit.ringRect(slot,"BORDER",0,"ring9_1") end
                    ui.totalBorder.Place(0,0,slotWidth,h,h*.24,math.max(.7,headingScale))
                    ui.totalBorder.Color(theme.metal,.40); ui.totalBorder.SetShown(true)
                    function w.AccountHeading(summary,count)
                        -- O cabeçalho foi medido com o subtítulo do desenho: um resumo maior que a altura reservada
                        -- termina em reticências (a janela mostra o resumo completo na dica do título).
                        local reserved=math.max(subtitleHeight,sizes.winSubtitle*NORMAL)
                        local height=ts.text(ui.subtitle,summary,"winSubtitle",textRoom)
                        if height>reserved+.5 then
                            local words={}
                            for word in summary:gmatch("%S+") do words[#words+1]=word end
                            local low,high=0,#words
                            while low<high do
                                local mid=math.floor((low+high+1)/2)
                                if ts.text(ui.subtitle,table.concat(words," ",1,mid).."…","winSubtitle",textRoom)<=reserved+.5 then low=mid else high=mid-1 end
                            end
                            ts.text(ui.subtitle,table.concat(words," ",1,low).."…","winSubtitle",textRoom)
                        end
                        w.headingSummary=summary
                        Kit.ink(ui.subtitle,theme.inkHeader)
                        Kit.anchor(ui.subtitle,head,textLeft,centerY-block/2+titleLine)
                        local captionWidth,captionHeight=ts.line(ui.totalCaption,headingCaption,"winStatNote",theme.inkHeader)
                        local numberWidth,numberHeight=ts.line(ui.total,tostring(count),"winStat",spec.accountValueColor or theme.ink)
                        local gap=sizes.winStatNote*.3
                        local top=math.max(0,(h-captionHeight-numberHeight-gap)/2)
                        local rightInset=10.5*headingScale
                        Kit.anchor(ui.totalCaption,slot,math.max(0,slotWidth-captionWidth-rightInset),top,captionWidth,captionHeight)
                        Kit.anchor(ui.total,slot,math.max(0,slotWidth-numberWidth-rightInset),top+captionHeight+gap,math.min(numberWidth,slotWidth-rightInset),numberHeight)
                        ui.totalCaption:Show()
                        w.accountRegions=w.accountRegions or {}
                        w.accountRegions.header={ui.title,ui.subtitle,ui.totalCaption,ui.total}
                    end
                end
            end
        end
        Kit.anchor(ui.title,head,textLeft,textTop)
        if subtitleHeight>0 then Kit.anchor(ui.subtitle,head,textLeft,textTop+titleLine) end
        Kit.anchor(close,head,iw-L.headRight-closeBox,centerY-sizes[closeRole]*NORMAL/2-.1*L.u,closeBox,sizes[closeRole]*NORMAL+.2*L.u)
        Kit.anchor(close.label,close,(closeBox-closeWidth)/2,.1*L.u)
        paintClose(close)
        Kit.anchor(slot,head,right,centerY-(spec.slotHeight or 0)/2,slotWidth,spec.slotHeight or 0)
        slot:SetShown(slotWidth>0)
        if spec.headless then
            if w.id and not ui.dragArea then
                ui.dragArea=CreateFrame("Frame",nil,content)
                Window.Handle(w,ui.dragArea,parent,w.id)
            end
            if ui.dragArea then Kit.anchor(ui.dragArea,content,0,0,iw-closeBox*2,crestHeight) end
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
        local viewHeight=bodyHeight
        -- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): a janela se adapta ao texto. Com minBodyHeight (o mínimo que a
        -- composição pede, em unidades do quadro), um corpo menor que isso vira tela rolável: o corpo fica com a altura
        -- pedida dentro de um ScrollFrame do tamanho visível e a roda do mouse fora da lista rola a página. Sem
        -- minBodyHeight, nada muda (o corpo continua filho do conteúdo, sem recorte).
        -- minBody: o mesmo mínimo em px do mockup, para as janelas da conta (vezes a unidade k do corpo).
        local minBody=spec.minBodyHeight or (spec.minBody and accountScale and spec.minBody*accountScale) or nil
        if minBody and not ui.bodyView then
            ui.bodyView=CreateFrame("ScrollFrame",nil,content)
            body:SetParent(ui.bodyView); ui.bodyView:SetScrollChild(body)
            st.canvasOffset=0
            Window.TrackScroll(ui.bodyView,"corpo",function() return ui.bodyView:GetVerticalScroll() end,function(value)
                st.canvasOffset=value
                ui.bodyView:SetVerticalScroll(value)
            end,function()
                local value=st.canvasOffset
                return function()
                    st.canvasOffset=value
                    ui.bodyView:SetVerticalScroll(value)
                end
            end)
        end
        if ui.bodyView then
            local canvas=math.max(bodyHeight,minBody or 0)
            Kit.anchor(ui.bodyView,content,0,bodyTop,iw,bodyHeight)
            body:ClearAllPoints(); body:SetPoint("TOPLEFT",ui.bodyView,"TOPLEFT",0,0); body:SetSize(iw,canvas)
            w.canvasOverflow=math.max(0,canvas-bodyHeight)
            st.canvasOffset=math.max(0,math.min(st.canvasOffset or 0,w.canvasOverflow))
            ui.bodyView:SetVerticalScroll(st.canvasOffset)
            bodyHeight=canvas
        else
            Kit.anchor(body,content,0,bodyTop,iw,bodyHeight)
        end
        -- Efeitos do vidro.
        if glass then placeStars(st.motion and (st.clock/4.5)%1 or 0) else hideStars(); hideDust() end
        if not glass or not st.dustOn or not st.motion then hideDust() end
        run()
        return {headHeight=headHeight,bodyTop=bodyTop,bodyHeight=bodyHeight,viewHeight=viewHeight,footTop=ih-footHeight,innerWidth=iw,innerHeight=ih,
            accountScale=accountScale,typesetter=ts,
            innerX=ix,innerY=iy,slotX=right}
    end
    -- Roda do mouse na tela rolável do corpo (só quando a composição não cabe). listRight: a borda direita da lista da
    -- janela (unidades do corpo); sobre ela, a roda continua rolando a lista. Devolve true quando rolou a página.
    function w.CanvasHeight(height)
        if not ui.bodyView then return end
        local visible=ui.bodyView:GetHeight()
        local canvas=math.max(visible,height)
        body:SetHeight(canvas)
        w.canvasOverflow=canvas-visible
        st.canvasOffset=math.min(st.canvasOffset or 0,w.canvasOverflow)
        ui.bodyView:SetVerticalScroll(st.canvasOffset)
    end
    function w.CanvasWheel(delta,listRight)
        if not ui.bodyView or (w.canvasOverflow or 0)<=0 then return false end
        if listRight and GetCursorPosition and body.GetLeft and body:GetLeft() then
            local x=GetCursorPosition()/body:GetEffectiveScale()-body:GetLeft()
            if x<listRight then return false end
        end
        local step=math.max(1,ui.bodyView:GetHeight()*.18)
        st.canvasOffset=math.max(0,math.min(w.canvasOverflow,(st.canvasOffset or 0)-delta*step))
        ui.bodyView:SetVerticalScroll(st.canvasOffset)
        return true
    end
    -- Traz uma região do corpo (top e bottom em unidades do corpo) para a parte visível: foco do teclado.
    function w.CanvasReveal(top,bottom)
        if not ui.bodyView or (w.canvasOverflow or 0)<=0 then return end
        local view=ui.bodyView:GetHeight()
        local offset=st.canvasOffset or 0
        if top<offset then offset=top elseif bottom>offset+view then offset=bottom-view end
        st.canvasOffset=math.max(0,math.min(w.canvasOverflow,offset))
        ui.bodyView:SetVerticalScroll(st.canvasOffset)
    end
    -- Abertura: deslocamento vertical e opacidade da janela inteira (sombra e efeitos juntos).
    function w.Offset(dy,alpha)
        local L=st.layout
        if not L then return end
        frame:ClearAllPoints(); frame:SetPoint("TOPLEFT",parent,"TOPLEFT",L.x,-L.top-(dy or 0))
        frame:SetAlpha(alpha or 1); under:SetAlpha(alpha or 1); fx:SetAlpha(alpha or 1)
    end
    function w.Show() if w.id then front(parent) end; frame:Show(); under:Show(); fx:Show(); onShow() end
    function w.Hide() frame:Hide(); under:Hide(); fx:Hide() end
    -- Inspeção (testes e autoteste).
    function w.Parts()
        return {frame=frame,content=content,head=head,body=body,bodyView=ui.bodyView,canvasOverflow=w.canvasOverflow or 0,foot=foot,slot=slot,close=close,title=ui.title,subtitle=ui.subtitle,
            crest=ui.crest,sheenMask=ui.sheenMask,corners=ui.corners,band=ui.band,stars=ui.stars,dust=st.dust,under=under,fx=fx,seam=seam,
            animated=frame:GetScript("OnUpdate")~=nil,glass=st.theme and st.theme.glass==true,frost=ui.frost,total=ui.total,totalCaption=ui.totalCaption,
            resizable=w.resizable,grips=w.grips,relayouts=w.relayouts or 0,combatNotices=w.combatNotices or 0,
            resize=w.resizable and {Begin=w.ResizeBegin,Move=w.ResizeMove,End=w.ResizeEnd} or nil}
    end
    windows[#windows+1]=w
    w.frame,w.content,w.head,w.body,w.foot,w.slot,w.close=frame,content,head,body,foot,slot,close
    return w
end
