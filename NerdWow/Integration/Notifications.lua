local _,addon=...
-- Notificações abaixo do minimapa (Roadmap 3.14, Dev/Notificações.md). Desenho: .ntf de Identidade/tela-1-jogo.html
-- (nerdwow.css 3426–3545, nerdwow.js ntfBuild/ntfShow/ntfPlace). Modelo e textos: Interface/Notifications.lua.
-- Regras de segurança:
--   * Cartões, rodapé, sino e histórico são frames comuns (não seguros), filhos de um quadro próprio.
--   * Ver missão, Ver no mapa, Ver conquista e Abrir pedidos acionam o micro botão da Blizzard por botões seguros
--     (SecureActionButtonTemplate, type1 "click"), filhos do UIParent e presos ao botão do cartão só fora de combate.
--     Aceitar e Rejeitar do convite acionam os botões do StaticPopup PARTY_INVITE pelo mesmo caminho.
--   * No PLAYER_REGEN_DISABLED (antes do bloqueio) os botões seguros somem e soltam a âncora; em combate nada seguro é
--     criado, mostrado, movido ou reconfigurado. Os botões dos cartões passam a indicar "fora de combate".
--   * Resposta rápida (C_ChatInfo.SendChatMessage) e "Abrir conversa" (ChatFrameUtil.SendTell) só num clique ou Enter
--     do jogador, fora de combate, fora do bloqueio de mensagens (C_ChatInfo.InChatMessagingLockdown) e com o nome legível.
-- Privacidade: nomes de outros jogadores e texto de chat ficam só na memória da sessão (Interface/Notifications.lua).
local UI={}
addon.NotificationsUI=UI
local N,Kit=addon.Notifications,addon.Window.Kit
local ART=addon.BookArt
local st={ready=false,combat=false,quiet=false,history=false,filter="all",hover=nil,scroll=0,orders=nil,titles={},alertOff=false,
    obstacles=nil,now=nil,pending=false}
local ui={cards={},free={},secure={},rows={},groups={},chips={}}
UI.SECURE_TARGETS={quest="QuestLogMicroButton",map="QuestLogMicroButton",achievement="AchievementMicroButton",orders="ProfessionMicroButton"}

local function G(name) return rawget(_G,name) end
local function combat() local f=G("InCombatLockdown"); return st.combat or (f and f()==true) or false end
local function now() if st.now then return st.now end; local f=G("GetTime"); return f and f() or 0 end
local function readable(value) return N.Readable(value) end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","notifications_failed",fault,{stage=stage}) end
        return ok
    end
end
local function units(width,height)
    local u=math.min(width,height*3440/1440)/100
    return u,math.min(width/1920,height/1080)
end
local function viewport()
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    return d.viewportWidth,d.viewportHeight
end
local function plain(value) return addon.DialogueAPI and addon.DialogueAPI.Reader().Plain(value) or value end
-- Retângulo de um frame em unidades do UIParent, origem no alto à esquerda.
local function frameRect(frame,height)
    if not frame or not frame.GetLeft then return nil end
    local left,top,right,bottom=plain(frame:GetLeft()),plain(frame:GetTop()),plain(frame:GetRight()),plain(frame:GetBottom())
    local scale,parent=plain(frame:GetEffectiveScale()),plain(UIParent:GetEffectiveScale())
    for _,v in ipairs({left,top,right,bottom,scale,parent}) do if type(v)~="number" or v~=v then return nil end end
    if parent<=0 or right<=left or top<=bottom then return nil end
    local k=scale/parent
    return {left=left*k,top=height-top*k,width=(right-left)*k,height=(top-bottom)*k}
end
local function visible(frame) return frame and frame.IsVisible and frame:IsVisible()==true end
local function theme()
    local preferences=st.settings.Get()
    local faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    return addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=faction},addon.DialogueThemes.Fixed(preferences))
end
local function fx(t,name) return t[name] or t.glow end
local UPPER={["á"]="Á",["à"]="À",["â"]="Â",["ã"]="Ã",["é"]="É",["ê"]="Ê",["í"]="Í",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ú"]="Ú",["ç"]="Ç"}
local function upper(text) return (text:gsub("[\195][\128-\191]",UPPER):upper()) end
local function letters(text)
    local list={}
    for letter in (text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do list[#list+1]=letter end
    return list
end
local function motion() return st.settings.Read("reduceMotion")~=true end
local function read(key) return st.settings.Read(key) end

-- Cor do tipo: o saque usa a cor da qualidade (--qc do mockup).
local function tint(n)
    if n.type=="loot" and n.quality then return addon.ItemQuality.Color(n.quality,N.TYPES.loot.color) end
    return N.TYPES[n.type].color
end

-- Medidas ------------------------------------------------------------------------------------------------------------
-- e = corpo da escala única (0.54.0); cada papel usa o tamanho dele em Typography.lua (piso de 13 px).
local ROLES={head="winBadge",time="winStatic",title="winPage",desc="winRowNote",say="winLead",button="winButton",count="winCount",
    close="winClose",foot="winSegment",badge="winProfileName",h4="winGroup",clear="winValue",chip="winNav",chipOn="winNavCurrent",
    group="winNavGroup",small="winCode",row="winCardTitle",ago="winProfile",empty="winEmpty",sent="winSubtitle",input="winSearch"}
local function metrics()
    local width,height=viewport()
    local u,p=units(width,height)
    local sizes=addon.FontAPI.Scale(read("textSize"))
    -- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): cada texto da pilha usa o tamanho do próprio papel da escala única
    -- (Typography.lua: nota, corpo, cabeçalho, título); antes, o corpo da pilha era 13/18 do corpo (abaixo do Menu).
    -- e (medidas) é o corpo da escala.
    local e=sizes.body
    local size={}
    for _,role in pairs(ROLES) do size[role]=sizes[role] end
    for _,role in pairs(ROLES) do addon.FontAPI.Prepare(role,size[role]) end
    local percent=(read("textSize") or 100)/100
    -- Largura 15,5u (mínimo 250 px) no tamanho de texto escolhido; nunca menor que 22,9em (a razão do mockup em 1080p).
    return {width=width,height=height,u=u,p=p,e=e,size=size,px=math.max(1,p),W=math.max(math.max(15.5*u,250*p)*percent,22.9*e),
        ts=Kit.Typesetter(function() return size end)}
end
UI.Metrics=metrics

-- Peça e lugar -------------------------------------------------------------------------------------------------------
-- Lugar padrão: abaixo do minimapa real (.35u), alinhado à borda direita dele. Sem minimapa visível, no alto à direita.
local function minimapRect(width,height)
    if st.replaceObstacles and addon.Window.TestLayerOn and addon.Window.TestLayerOn() then
        local reference=addon.MinimapFrameUI and addon.MinimapFrameUI.ReferenceRect and addon.MinimapFrameUI.ReferenceRect(width,height)
        if reference then return reference end
    end
    -- 0.26.0: com o minimapa do NerdWow, abaixo da peça inteira (faixa, disco e relógio), onde quer que ela esteja.
    local own=addon.MinimapFrameUI and addon.MinimapFrameUI.Rect and addon.MinimapFrameUI.Rect()
    if own then return own end
    local rect=visible(G("Minimap")) and frameRect(G("Minimap"),height)
    if rect then return rect end
    local u=units(width,height)
    return {left=width-1.4*u-14*u,top=0,width=14*u,height=14*u}
end
UI.MinimapRect=minimapRect
local function bounds(width,height)
    local u,p=units(width,height)
    local mm=minimapRect(width,height)
    local w=math.max(15.5*u,250*p)*((st.settings and read("textSize") or 100)/100)
    return {left=mm.left+mm.width-w,top=mm.top+mm.height+.35*u,width=w,height=8*u}
end
addon.Pieces.Register({id="notifications",title="Notificações",chapter="notifications",anchor="TOPRIGHT",bounds=bounds,hideable=true})

-- Áreas ocupadas: rastreador de objetivos (posição real), janelas abertas do NerdWow e, nos testes, as simuladas.
UI.TRACKER={"ObjectiveTrackerFrame"}
local function occupied(height)
    if st.replaceObstacles then return st.obstacles or {} end
    local list={}
    for _,name in ipairs(UI.TRACKER) do
        local frame=G(name)
        if visible(frame) then local r=frameRect(frame,height); if r then r.name=name; list[#list+1]=r end end
    end
    local windows={}
    local config=addon.ConfigurationUI and addon.ConfigurationUI.Surface and addon.ConfigurationUI.Surface()
    if config then windows[#windows+1]={"configuracoes",config} end
    local corners=addon.CornersUI and addon.CornersUI.Surface and addon.CornersUI.Surface()
    if corners and corners.aboutWindow and corners.about and visible(corners.about) then windows[#windows+1]={"sobre",corners.aboutWindow.Parts().frame} end
    -- 0.27.0: janela Itens da conta; 0.53.0: Bolsas e profissões (abas Bolsas e Itens), pelo quadro da janela (a raiz
    -- cobre a tela e tiraria todo o espaço da pilha).
    local items=addon.AccountItemsUI and addon.AccountItemsUI.Surface and addon.AccountItemsUI.Surface()
    if items and items.shown and items.frame then windows[#windows+1]={"itens_conta",items.frame} end
    for _,pair in ipairs(windows) do
        if visible(pair[2]) then local r=frameRect(pair[2],height); if r then r.name=pair[1]; r.window=true; list[#list+1]=r end end
    end
    for _,r in ipairs(st.obstacles or {}) do list[#list+1]=r end
    return list
end
UI.Occupied=occupied
-- HUD de baixo (barras da Blizzard e cantos do NerdWow): limite da altura livre da pilha.
local HUD={"NerdWowActionBars","MainActionBar","MainMenuBar","MultiBarBottomLeft","MultiBarBottomRight","MultiBarRight","MultiBarLeft",
    "MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer","NerdWowStatusBarRail",
    "MicroButtonAndBagsBar","NerdWowCornerLeft","NerdWowCornerRight"}
local function overlaps(a,b)
    return a.left<b.left+b.width and b.left<a.left+a.width and a.top<b.top+b.height and b.top<a.top+a.height
end
-- Lugar da pilha w×h a partir da âncora (right, top) do perfil: desvia para a esquerda de cada área no caminho; sem lugar
-- antes da borda esquerda, modo discreto (a pilha some; o sino fica e toca). Devolve right, quiet e o limite da altura.
function UI.Place(anchorRight,top,w,h,width,height)
    local u=units(width,height)
    local list=occupied(height)
    local right,quiet=anchorRight,false
    local guard=0
    while guard<20 do
        guard=guard+1
        local rect={left=right-w,top=top,width=w,height=h}
        local hit
        for _,r in ipairs(list) do if overlaps(rect,r) and (not hit or r.left<hit.left) then hit=r end end
        if not hit then break end
        right=hit.left-.6*u
        if right-w<.5*u then quiet=true; right=anchorRight; break end
    end
    local limit=height
    for _,name in ipairs(HUD) do
        local frame=G(name)
        local r=visible(frame) and frameRect(frame,height)
        if r and r.left<right and r.left+r.width>right-w and r.top>top then limit=math.min(limit,r.top) end
    end
    return right,quiet,math.max(60,limit-top-.7*u)
end

-- Quadros ------------------------------------------------------------------------------------------------------------
local function label(parent,layer) return Kit.label(parent,layer or "OVERLAY") end
local function pill(parent)
    local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp")
    b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1"); b.text=label(b)
    return b
end
local function newCard()
    local c=CreateFrame("Frame",nil,ui.list)
    c.bg=Kit.roundRect(c,"BACKGROUND",0,2); c.glow=Kit.roundRect(c,"BACKGROUND",1,2)
    c.rim=Kit.ringRect(c,"BORDER",0,"ring9_1"); c.accent=Kit.texture(c,"BORDER",1); c.sheen=Kit.texture(c,"BORDER",2)
    c.icon=c:CreateTexture(nil,"ARTWORK",nil,0); c.iconRim=Kit.ringRect(c,"ARTWORK",1,"ring9_1")
    c.glyph=Kit.texture(c,"ARTWORK",0,"ntf_system")
    c.head=label(c); c.time=label(c); c.title=label(c); c.desc=label(c); c.say=label(c)
    c.sayBg=Kit.roundRect(c,"BORDER",3,1)
    c.countBg=Kit.roundRect(c,"ARTWORK",2,1); c.count=label(c)
    c.barBg=Kit.texture(c,"ARTWORK",1); c.bar=Kit.texture(c,"ARTWORK",2)
    c.sent=label(c)
    c.actions={}
    for index=1,2 do
        local b=pill(c)
        b:SetScript("OnClick",function(self) safe(function() UI.Act(c,index,self) end,"notifications_action")() end)
        b:SetScript("OnEnter",function(self) self.hover=true; UI.PaintButton(c,self) ; UI.ButtonTip(c,self) end)
        b:SetScript("OnLeave",function(self) self.hover=false; UI.PaintButton(c,self); if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        c.actions[index]=b
    end
    local close=CreateFrame("Button",nil,c); close:RegisterForClicks("LeftButtonUp")
    close.bg=Kit.roundRect(close,"BACKGROUND",0,1); close.text=label(close)
    close:SetScript("OnClick",function() UI.Dismiss(c,"close") end)
    close:SetScript("OnEnter",function(self) self.hover=true; UI.PaintClose(self) end)
    close:SetScript("OnLeave",function(self) self.hover=false; UI.PaintClose(self) end)
    c.close=close
    -- Ícone: dica nativa do item (GameTooltip:SetHyperlink) ou da conquista.
    local hit=CreateFrame("Button",nil,c)
    hit:SetScript("OnEnter",function(self)
        local n=c.notice
        if not n then return end
        local link=n.link or (n.achievement and G("GetAchievementLink") and G("GetAchievementLink")(n.achievement))
        if type(link)=="string" and GameTooltip.SetHyperlink then
            GameTooltip:SetOwner(self,"ANCHOR_LEFT"); pcall(GameTooltip.SetHyperlink,GameTooltip,link); GameTooltip:Show()
        end
    end)
    hit:SetScript("OnLeave",function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    hit:EnableMouse(true)
    c.iconHit=hit
    -- Resposta rápida: caixa e Enviar dentro do cartão.
    local input=CreateFrame("EditBox",nil,c); input:SetAutoFocus(false); input:SetMaxLetters(255)
    input.bg=Kit.roundRect(input,"BACKGROUND",0,1); input.edge=Kit.ringRect(input,"BORDER",0,"ring9_1")
    input:SetScript("OnEnterPressed",function() safe(function() UI.SendReply(c) end,"notifications_reply")() end)
    input:SetScript("OnEscapePressed",function(self) self:ClearFocus(); c.replying=false; UI.Layout() end)
    c.input=input
    local send=pill(c)
    send:SetScript("OnClick",function() safe(function() UI.SendReply(c) end,"notifications_reply")() end)
    c.send=send
    -- Arrastar para a direita dispensa (35% da largura).
    hit:SetScript("OnMouseDown",function(_,button)
        if button~="LeftButton" then return end
        local x=G("GetCursorPosition") and G("GetCursorPosition")() or 0
        c.drag={x=x/UIParent:GetEffectiveScale(),dx=0}
    end)
    hit:SetScript("OnMouseUp",function() UI.EndDrag(c) end)
    c:EnableMouse(false)
    return c
end
local function card(n)
    local c=table.remove(ui.free) or newCard()
    c.notice=n; c.y=nil; c.x=0; c.alpha=1; c.leaving=nil; c.replying=false; c.sentText=nil; c.typed=0; c.drag=nil; c.depositPending=nil
    c.enter=motion() and 0 or nil
    c:Show()
    return c
end
local function release(c)
    c:Hide(); c.notice=nil; c.leaving=nil
    if c.input:HasFocus() then c.input:ClearFocus() end
    for index,other in ipairs(ui.cards) do if other==c then table.remove(ui.cards,index); break end end
    ui.free[#ui.free+1]=c
end

-- Pintura ------------------------------------------------------------------------------------------------------------
function UI.PaintButton(c,b)
    local t,M=st.theme,st.M
    if not t or not M or not b.w then return end
    local n=c.notice
    local tc=n and tint(n) or t.glow
    local r=.5*M.size.winButton
    b.bg.Place(0,0,b.w,b.h,r)
    if b.primary then
        b.bg.Color(Kit.mix(tc,b.hover and .6 or .48,"1a1030"),1,Kit.mix(tc,.22,"0b0714"),1); b.edge.Color(tc,.7)
    else
        b.bg.Color("ffffff",b.hover and .17 or .1,"000000",b.hover and .18 or .25); b.edge.Color(t.metal,.55)
    end
    b.edge.Place(0,0,b.w,b.h,r,M.px)
    Kit.ink(b.text,(b.hover or b.primary) and "ffffff" or t.ink,b.blocked and .55 or 1)
end
function UI.PaintClose(b)
    local t,M=st.theme,st.M
    if not t or not M or not b.w then return end
    b.bg.Place(0,0,b.w,b.w,.45*M.e); b.bg.Color("ffffff",b.hover and .08 or 0)
    Kit.ink(b.text,b.hover and "ffffff" or t.inkSoft,1)
end
-- Dica do botão do cartão: o caminho seguro fica fora de combate; o convite em LFG ou sessão vai pela janela da Blizzard.
function UI.ButtonTip(c,b)
    if not b.tip then return end
    GameTooltip:SetOwner(b,"ANCHOR_LEFT"); GameTooltip:SetText(b.text:GetText() or "",1,.82,0)
    GameTooltip:AddLine(b.tip,1,1,1,true); GameTooltip:Show()
end
local function paintCard(c,w,h,open)
    local t,M=st.theme,st.M
    local n=c.notice
    local tc=tint(n)
    local r=.8*M.e
    c.bg.Place(0,0,w,h,r,nil,nil,{.55})
    if t.glass then c.bg.Color("161028",.62,"161028",.62)
    else c.bg.Stops({{0,Kit.mix(t.metal,.16,"120c1e"),.93},{1,"08060e",.94}}) end
    -- radial-gradient do canto: a cor do tipo a 16–18% no alto, sumindo até 55% da altura.
    c.glow.Place(0,0,w,h,r,nil,nil,{.55}); c.glow.Stops({{0,tc,t.glass and .18 or .16},{.55,tc,0},{1,tc,0}})
    c.rim.Place(0,0,w,h,r,M.px)
    if t.glass then c.rim.Color("d6c8ff",.28) else c.rim.Color(t.metal,.5) end
    Kit.anchor(c.accent,c,0,r*.35,3*M.px,h-r*.7); Kit.tint(c.accent,tc,1)
    Kit.anchor(c.sheen,c,r,0,w-2*r,M.px); Kit.tint(c.sheen,"ffffff",t.glass and .16 or .08)
    -- Barra de tempo: 2 px na base, degradê da cor do tipo (o restante encolhe no OnUpdate).
    Kit.anchor(c.barBg,c,r*.4,h-2*M.px,w-r*.8,2*M.px); Kit.tint(c.barBg,"ffffff",.06)
    c.barWidth=w-r*.8
end

-- Texto em até `lines` linhas (o -webkit-line-clamp do mockup): o que não cabe vira reticências no próprio texto, então
-- a região nunca é maior que a caixa. Busca binária pelo maior começo que cabe com "…".
local function clamp(ts,object,text,role,width,lines,lineHeight)
    local list=letters(text)
    local function prefix(n) return (table.concat(list,"",1,n):gsub("%s+$",""))..(n<#list and "…" or "") end
    if lines==1 then
        -- Uma linha: decide pela largura natural (sem quebra).
        local w,h=ts.line(object,text,role)
        if w<=width+.5 then return h end
        local lo,hi=0,#list-1
        while lo<hi do
            local mid=math.floor((lo+hi+1)/2)
            if ts.line(object,prefix(mid),role)<=width+.5 then lo=mid else hi=mid-1 end
        end
        local _,fh=ts.line(object,prefix(lo),role)
        return fh
    end
    -- Várias linhas: o limite é a altura medida de 1 linha mais o passo de cada linha a mais (com o espaçamento).
    local h1=ts.text(object,"M",role,width,lineHeight)
    local h2=ts.text(object,"M\nM",role,width,lineHeight)
    local max=h1+(lines-1)*(h2-h1)+1
    local h=ts.text(object,text,role,width,lineHeight)
    if h<=max then return h end
    local lo,hi=0,#list-1
    while lo<hi do
        local mid=math.floor((lo+hi+1)/2)
        if ts.text(object,prefix(mid),role,width,lineHeight)<=max then lo=mid else hi=mid-1 end
    end
    return ts.text(object,prefix(lo),role,width,lineHeight)
end

-- Leiaute de um cartão: devolve a altura. open = o mais novo, o que está sob o mouse ou com a resposta aberta.
local function layoutCard(c,open)
    local t,M=st.theme,st.M
    local n,e,W,ts=c.notice,st.M.e,st.M.W,st.M.ts
    local s=M.size
    local tc=tint(n)
    local padT,padB=open and .55*e or .42*e,open and .7*e or .52*e
    local padL,padR=.6*e,2*e
    local ic=2.55*e
    local bx=padL+ic+.65*e
    local bw=W-bx-padR
    local y=padT
    -- Ícone (.ntf-ic): 2,55em, aro de 2 px na cor do tipo; rosto (conversa) com o mesmo aro.
    c.icon:SetTexture(n.icon or N.TYPES[n.type].icon); c.icon:SetTexCoord(.07,.93,.07,.93)
    Kit.anchor(c.icon,c,padL,padT,ic,ic)
    c.iconRim.Place(padL-M.px,padT-M.px,ic+2*M.px,ic+2*M.px,.55*e,2*M.px); c.iconRim.Color(tc,.55)
    Kit.anchor(c.iconHit,c,padL,padT,ic,ic)
    -- Cabeçalho (.ntf-hd): glifo, rótulo em versalete na cor do tipo e o tempo à direita.
    local g=1.15*s.winBadge
    local tw,hh=ts.line(c.time,N.Ago(now()-n.at),ROLES.time,t.inkSoft)
    clamp(ts,c.head,upper(N.TYPES[n.type].label),ROLES.head,bw-g-.5*s.winBadge-tw-.5*e,1,1.2); Kit.ink(c.head,tc,1)
    local lineH=math.max(hh,g)
    c.glyph:SetTexture(ART["ntf_"..n.type].path); local a=ART["ntf_"..n.type]; c.glyph:SetTexCoord(0,a.u,0,a.v)
    Kit.anchor(c.glyph,c,bx,y+(lineH-g)/2,g,g); Kit.tint(c.glyph,tc,1)
    Kit.anchor(c.head,c,bx+g+.5*s.winBadge,y+(lineH-hh)/2)
    Kit.anchor(c.time,c,bx+bw-tw,y+(lineH-hh)/2)
    y=y+lineH+.12*e
    -- Título (.ntf-t): até 2 linhas, branco (o saque na cor da qualidade), com "×N" na cor do tipo.
    local countW,countH=0,0
    if (n.count or 1)>1 then
        countW,countH=ts.line(c.count,"×"..n.count,ROLES.count,"120c1c"); countW=countW+.8*s.winCount; countH=countH+.1*s.winCount
    else c.count:Hide() end
    local titleW=bw-(countW>0 and countW+.35*e or 0)
    local th=clamp(ts,c.title,n.title or "",ROLES.title,titleW,2,1.25)
    local natural=math.min(titleW,c.title:GetUnboundedStringWidth())
    Kit.ink(c.title,n.type=="loot" and tc or "ffffff",1)
    Kit.anchor(c.title,c,bx,y)
    if countW>0 then
        local cx=bx+math.min(natural,titleW)+.35*e
        c.countBg.SetShown(true); c.countBg.Place(cx,y+.12*e,countW,countH,countH/2); c.countBg.Color(tc,1)
        Kit.anchor(c.count,c,cx+.4*s.winCount,y+.12*e+.05*s.winCount); c.count:Show()
    else c.countBg.SetShown(false) end
    y=y+th+.12*e
    -- Descrição (.ntf-d): até 3 linhas; recolhido, 1.
    if n.desc and n.desc~="" then
        local dh=clamp(ts,c.desc,n.desc,ROLES.desc,bw,open and 3 or 1,1.4)
        Kit.ink(c.desc,t.inkSoft,1); Kit.anchor(c.desc,c,bx,y); y=y+dh+.12*e
    else c.desc:Hide() end
    -- Fala (.ntf-say): balão; letra a letra; recolhido, uma linha.
    if n.say and n.say~="" then
        y=y+.1*e
        local list=letters(n.say)
        local shown=c.typed and c.typed<#list and table.concat(list,"",1,math.max(0,c.typed)) or n.say
        local pad,padX=.35*s.winLead,.55*s.winLead
        local sh
        if open then sh=ts.text(c.say,shown,ROLES.say,bw-2*padX,1.4)
        else sh=clamp(ts,c.say,shown,ROLES.say,bw-2*padX,1,1.4) end
        Kit.ink(c.say,t.ink,1)
        c.sayBg.SetShown(true); c.sayBg.Place(bx,y,bw,sh+2*pad,.7*s.winLead); c.sayBg.Color("ffffff",.07,"ffffff",.03)
        Kit.anchor(c.say,c,bx+padX,y+pad); y=y+sh+2*pad+.12*e
    else c.say:Hide(); c.sayBg.SetShown(false) end
    -- Ações (.ntf-act): só no cartão aberto.
    local list=open and not c.replying and n.actions or nil
    local ax=bx
    local rowH=0
    for index,b in ipairs(c.actions) do
        local spec=list and list[index]
        if spec then
            if index==1 then y=y+.35*e end
            local label=spec.kind=="deposit" and c.depositPending and "Preparando…" or spec.label
            local lw,lh=ts.line(b.text,label,ROLES.button,t.ink)
            local w,h=lw+1.4*s.winButton,lh+.44*s.winButton
            if ax>bx and ax+w>bx+bw then ax=bx; y=y+rowH+.35*e; rowH=0 end
            Kit.anchor(b,c,ax,y,w,h); b.w,b.h=w,h; b.primary=spec.primary==true; b.kind=spec.kind
            Kit.anchor(b.text,b,.7*s.winButton,.22*s.winButton)
            b.blocked,b.tip=UI.Blocked(n,spec.kind)
            b:Show(); UI.PaintButton(c,b)
            ax=ax+w+.35*e; rowH=math.max(rowH,h)
        else b:Hide(); b.kind=nil end
    end
    y=y+rowH
    -- Resposta (.ntf-rp).
    if open and c.replying then
        y=y+.4*e
        local lw,lh=ts.line(c.send.text,"Enviar",ROLES.button,t.ink)
        local bwid,bh=lw+1.4*s.winButton,lh+.44*s.winButton
        local ih=math.max(bh,s.winSearch*1.6)
        Kit.anchor(c.input,c,bx,y,bw-bwid-.35*e,ih)
        c.input.bg.Place(0,0,bw-bwid-.35*e,ih,.5*e); c.input.bg.Color("000000",.4)
        c.input.edge.Place(0,0,bw-bwid-.35*e,ih,.5*e,M.px); c.input.edge.Color(tc,.5)
        addon.FontAPI.Apply(c.input,ROLES.input,s.winSearch); c.input:SetTextColor(1,1,1,1)
        if c.input.SetTextInsets then c.input:SetTextInsets(.6*e,.6*e,0,0) end
        c.input:Show()
        Kit.anchor(c.send,c,bx+bw-bwid,y+(ih-bh)/2,bwid,bh); c.send.w,c.send.h=bwid,bh; c.send.primary=true
        Kit.anchor(c.send.text,c.send,.7*s.winButton,.22*s.winButton); c.send:Show(); UI.PaintButton(c,c.send)
        y=y+ih
    else c.input:Hide(); c.send:Hide() end
    if c.sentText then
        local hs=ts.text(c.sent,c.sentText,ROLES.sent,bw,1.3); Kit.ink(c.sent,tc,1)
        Kit.anchor(c.sent,c,bx,y+.25*e); y=y+.25*e+hs
    else c.sent:Hide() end
    local h=math.max(y,padT+ic)+padB
    -- Fechar (.ntf-close): 1,5em no canto.
    local cs=1.5*.9*e
    local xw,xh=ts.line(c.close.text,"×",ROLES.close,t.inkSoft)
    Kit.anchor(c.close,c,W-.4*e-cs,.4*e,cs,cs); c.close.w=cs
    Kit.anchor(c.close.text,c.close,(cs-xw)/2,(cs-xh)/2); UI.PaintClose(c.close)
    -- 0.55.0: o "×" fica do tamanho do desenho; a área de clique cresce em volta até o mínimo (Typography.CLICK × corpo).
    addon.FontAPI.HitArea(c.close,cs,cs,read("textSize") or 100)
    c:SetSize(W,h); c.h=h; c.open=open
    paintCard(c,W,h,open)
    return h
end

-- Rodapé (.ntf-foot): "+N no histórico" e o sino com a contagem.
local function layoutFoot(y)
    local t,M=st.theme,st.M
    local e,s,ts,W=M.e,M.size,M.ts,M.W
    local function paint(b,w,h)
        b.bg.Place(0,0,w,h,h/2); b.bg.Color(Kit.mix(t.metal,.18,"120c1e"),.9,"08060e",.9)
        b.edge.Place(0,0,w,h,h/2,M.px); b.edge.Color(t.metal,b.hover and .8 or .5)
    end
    local bell=ui.bell
    local lw,lh=ts.line(bell.text,"Histórico",ROLES.foot,t.ink)
    local g=1.1*s.winSegment
    local count=st.q.Badge()
    local cw,ch=0,0
    if count>0 then
        cw,ch=ts.line(bell.count,tostring(count),ROLES.badge,"120c1c"); cw=math.max(cw+.7*s.winProfileName,1.4*s.winProfileName)
        bell.count:Show()
    else bell.count:Hide() end
    local h=lh+.5*s.winSegment
    local w=1.2*s.winSegment+g+.35*s.winSegment+lw+(cw>0 and .35*s.winSegment+cw or 0)
    Kit.anchor(bell,ui.root,W-w,y,w,h); paint(bell,w,h)
    local ring=st.ring and (now()-st.ring) or 1
    local angle=ring<.9 and math.sin(ring/.9*math.pi*4)*(1-ring/.9)*.25 or 0
    Kit.anchor(bell.glyph,bell,.6*s.winSegment,(h-g)/2,g,g); Kit.tint(bell.glyph,t.ink,1)
    if bell.glyph.SetRotation then bell.glyph:SetRotation(angle) end
    Kit.anchor(bell.text,bell,.6*s.winSegment+g+.35*s.winSegment,(h-lh)/2)
    if cw>0 then
        local bx=.6*s.winSegment+g+.35*s.winSegment+lw+.35*s.winSegment
        bell.badge.SetShown(true); bell.badge.Place(bx,(h-ch)/2,cw,ch,ch/2); bell.badge.Color(fx(t,"fx1"),1)
        Kit.anchor(bell.count,bell,bx+(cw-ts.line(bell.count,tostring(count),ROLES.badge,"120c1c")+1)/2,(h-ch)/2)
    else bell.badge.SetShown(false) end
    bell.w=w
    local more=ui.more
    if st.q.over>0 and not st.history and not st.quiet then
        local mw,mh=ts.line(more.text,"+"..st.q.over.." no histórico",ROLES.foot,t.ink)
        local w2,h2=mw+1.2*s.winSegment,mh+.5*s.winSegment
        Kit.anchor(more,ui.root,W-w-.4*e-w2,y,w2,h2); paint(more,w2,h2)
        Kit.anchor(more.text,more,.6*s.winSegment,(h2-mh)/2); more:Show()
    else more:Hide() end
    return h
end

-- Histórico (.ntf-h): "Nesta sessão", Limpar tudo, filtros e a lista com os grupos de tempo, até 20u de altura.
local function historyRow(index)
    local b=ui.rows[index]
    if b then return b end
    b=CreateFrame("Button",nil,ui.histList); b:RegisterForClicks("LeftButtonUp")
    b.hl=Kit.roundRect(b,"BACKGROUND",0,1); b.icon=b:CreateTexture(nil,"ARTWORK"); b.rim=Kit.ringRect(b,"BORDER",0,"ring9_1")
    b.small=label(b); b.title=label(b); b.ago=label(b)
    b:SetScript("OnEnter",function(self)
        self.hover=true; UI.Layout()
        local n=self.notice
        local link=n and (n.link or (n.achievement and G("GetAchievementLink") and G("GetAchievementLink")(n.achievement)))
        if type(link)=="string" and GameTooltip.SetHyperlink then GameTooltip:SetOwner(self,"ANCHOR_LEFT"); pcall(GameTooltip.SetHyperlink,GameTooltip,link); GameTooltip:Show() end
    end)
    b:SetScript("OnLeave",function(self) self.hover=false; UI.Layout(); if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    b:SetScript("OnClick",function(self) safe(function() UI.HistoryAct(self.notice) end,"notifications_history")() end)
    ui.rows[index]=b
    return b
end
local function layoutHistory(y,avail)
    local t,M=st.theme,st.M
    local e,s,ts,W=M.e,M.size,M.ts,M.W
    local h=ui.hist
    Kit.anchor(h,ui.root,0,y,W,10); h:Show(); ui.histList:Show()
    local pad=.6*e
    local yy=.65*e
    local hw,hh=ts.line(h.title,upper("Nesta sessão"),ROLES.h4,t.inkSoft)
    Kit.anchor(h.title,h,pad,yy)
    local cw,chh=ts.line(h.clear.text,"Limpar tudo",ROLES.clear,h.clear.hover and "ffffff" or t.inkSoft)
    Kit.anchor(h.clear,h,W-pad-cw,yy+(hh-chh)/2,cw,chh); Kit.anchor(h.clear.text,h.clear,0,0)
    addon.FontAPI.HitArea(h.clear,cw,chh,read("textSize") or 100)
    yy=yy+math.max(hh,chh)+.45*e
    -- Filtros (.ntf-hf).
    local fx0,rowH=pad,0
    for index,f in ipairs(N.FILTERS) do
        local chip=ui.chips[index]
        local on=st.filter==f[1]
        local lw,lh=ts.line(chip.text,f[2],on and ROLES.chipOn or ROLES.chip,on and "ffffff" or t.inkSoft)
        local w,ch=lw+1.1*s.winNav,lh+.24*s.winNav
        if fx0>pad and fx0+w>W-pad then fx0=pad; yy=yy+rowH+.25*e; rowH=0 end
        Kit.anchor(chip,h,fx0,yy,w,ch)
        chip.bg.Place(0,0,w,ch,ch/2); chip.bg.Color(fx(t,"fx1"),on and .3 or 0)
        chip.edge.Place(0,0,w,ch,ch/2,M.px); if on then chip.edge.Color(fx(t,"fx1"),.6) else chip.edge.Color("ffffff",.12) end
        Kit.anchor(chip.text,chip,.55*s.winNav,.12*s.winNav)
        fx0=fx0+w+.25*e; rowH=math.max(rowH,ch)
    end
    yy=yy+rowH+.45*e
    -- Lista: até min(20u, espaço livre − 2,8em); a roda do mouse rola.
    local maxH=math.max(4*e,math.min(20*M.u,avail-2.8*e)-yy-.6*e)
    local view=st.q.View(st.filter,now())
    local listW=W-2*pad
    Kit.anchor(ui.histList,h,pad,yy,listW,maxH)
    local ry=0
    local rowIndex,groupIndex=0,0
    local ih=1.7*e
    local fit=st.beforeFixture and {height=maxH,listWidth=listW,rows=0} or nil
    for _,item in ipairs(view) do
        if item.group then
            groupIndex=groupIndex+1
            local gl=ui.groups[groupIndex] or label(ui.histList); ui.groups[groupIndex]=gl
            local _,gh=ts.line(gl,upper(item.group),ROLES.group,t.inkSoft)
            ry=ry+(groupIndex>1 and .35*e or 0)
            Kit.anchor(gl,ui.histList,0,ry-st.scroll); gl:SetShown(ry-st.scroll>=-.5 and ry-st.scroll+gl:GetHeight()<=maxH+.5); ry=ry+gl:GetHeight()+.05*e
        else
            rowIndex=rowIndex+1
            local b=historyRow(rowIndex)
            b:Show()
            local tc=tint(item)
            local aw=ts.line(b.ago,N.Ago(now()-item.at),ROLES.ago,t.inkSoft)
            local tx=.4*e+ih+.5*e
            local tw=math.max(e,listW-tx-aw-.9*e)
            ts.line(b.small,N.TYPES[item.type].label..((item.count or 1)>1 and (" ×"..item.count) or ""),ROLES.small,tc)
            clamp(ts,b.small,b.small:GetText(),ROLES.small,tw,1,1.2); Kit.ink(b.small,tc,1)
            clamp(ts,b.title,N.HistoryLine(item),ROLES.row,tw,1,1.2); Kit.ink(b.title,"ffffff",1)
            -- Caixas inteiras (com a folga da região) empilhadas: rótulo e título nunca se cobrem.
            local sh,th=b.small:GetHeight(),b.title:GetHeight()
            local rh=math.max(ih+.6*e,sh+th+.2*e)
            Kit.anchor(b,ui.histList,0,ry-st.scroll,listW,rh); b.notice=item
            b.hl.Place(0,0,listW,rh,.5*e); b.hl.Color("ffffff",b.hover and .06 or 0)
            b.icon:SetTexture(item.icon or N.TYPES[item.type].icon); b.icon:SetTexCoord(.07,.93,.07,.93)
            Kit.anchor(b.icon,b,.4*e,(rh-ih)/2,ih,ih)
            b.rim.Place(.4*e-M.px,(rh-ih)/2-M.px,ih+2*M.px,ih+2*M.px,.35*e,M.px); b.rim.Color(tc,.45)
            local ty=(rh-sh-th)/2
            Kit.anchor(b.small,b,tx,ty); Kit.anchor(b.title,b,tx,ty+sh)
            Kit.anchor(b.ago,b,listW-.4*e-aw,(rh-b.ago:GetHeight())/2)
            local inside=ry-st.scroll>=-.5 and ry-st.scroll+rh<=maxH+.5
            if fit then
                if rowIndex==1 then fit.textWidth,fit.pitch=tw,rh+.15*e end
                if rowIndex==7 then fit.seventhBottom=ry-st.scroll+rh end
                if inside then fit.rows=fit.rows+1 end
            end
            b:SetShown(inside); ry=ry+rh+.15*e
        end
    end
    for index=rowIndex+1,#ui.rows do ui.rows[index]:Hide() end
    for index=groupIndex+1,#ui.groups do ui.groups[index]:Hide() end
    st.scrollMax=math.max(0,ry-maxH)
    st.historyFit=fit
    if st.scroll>st.scrollMax then st.scroll=st.scrollMax end
    if rowIndex==0 then
        local ew=ts.line(h.empty,"Nada por aqui ainda.",ROLES.empty,t.inkSoft)
        Kit.anchor(h.empty,ui.histList,(listW-ew)/2,.3*e); h.empty:Show()
    else h.empty:Hide() end
    local total=yy+math.min(maxH,math.max(rowIndex==0 and 2*e or 0,ry))+.6*e
    h:SetSize(W,total)
    h.bg.Place(0,0,W,total,.9*e)
    if t.glass then h.bg.Color("161028",.78,"161028",.78) else h.bg.Stops({{0,Kit.mix(t.metal,.16,"120c1e"),.95},{1,"08060e",.96}}) end
    h.rim.Place(0,0,W,total,.9*e,M.px); if t.glass then h.rim.Color("d6c8ff",.28) else h.rim.Color(t.metal,.5) end
    h:Show()
    return total
end

-- Ações dos cartões --------------------------------------------------------------------------------------------------
local function popupButton(index)
    local find=G("StaticPopup_FindVisible")
    local dialog=find and find("PARTY_INVITE")
    if not dialog then return nil end
    local getter=dialog["GetButton"..index]
    local button=getter and getter(dialog) or dialog["button"..index]
    return button
end
local function lockdown()
    local chat=G("C_ChatInfo")
    return chat and chat.InChatMessagingLockdown and chat.InChatMessagingLockdown()==true or false
end
-- Bloqueado? (e a dica do porquê). Nada protegido é acionado em combate; o convite em combate fica com a Blizzard.
function UI.Blocked(n,kind)
    if kind=="deposit" then
        local api=addon.BankOrganizerAPI
        if api and api.PreparingDeposit and api.PreparingDeposit() then return true,"Preparando…" end
        if combat() or not api or not api.IsOpen("guild") or not api.GuildOn() or api.Preparing() or (api.Current() and not api.Current().finished) then
            return true,"Disponível no banco da guilda, fora de combate e sem outra execução."
        end
        return false,nil
    end
    if kind=="history" then return false,nil end
    if UI.SECURE_TARGETS[kind] then
        if combat() then return true,"Em combate: abra pela Blizzard ao sair do combate." end
        local target=G(UI.SECURE_TARGETS[kind])
        if not target or (target.IsShown and not target:IsShown()) or (target.IsEnabled and not target:IsEnabled()) then return true,"Indisponível agora." end
        return false,nil
    end
    if kind=="accept" or kind=="decline" then
        if combat() then return true,"Em combate: responda na janela de convite da Blizzard." end
        if not popupButton(kind=="accept" and 1 or 2) then return true,"Responda na janela de convite da Blizzard." end
        return false,nil
    end
    if kind=="reply" or kind=="chat" then
        if combat() then return true,"Em combate: responda pelo chat do jogo." end
        if lockdown() then return true,"O jogo bloqueou o envio de mensagens agora (encontro em andamento)." end
        if not n.who then return true,"Nome indisponível." end
        return false,nil
    end
    return true,nil
end
local function sentinelAction(kind)
    if addon.SentinelAPI and addon.SentinelAPI.NotifyAction then addon.SentinelAPI.NotifyAction(kind) end
end
function UI.Dismiss(c,why)
    if not c or not c.notice or c.leaving then return end
    st.q.Drop(c.notice,why)
    c.leaving={elapsed=0,why=why}
    if c.input:HasFocus() then c.input:ClearFocus() end
    st.dirty=true
    if not motion() then UI.Tick(1) end
end
function UI.Act(c,index)
    local n=c.notice
    local spec=n and n.actions and n.actions[index]
    if not spec then return end
    if UI.Blocked(n,spec.kind) then return end
    if spec.kind=="deposit" then
        addon.BankOrganizerWindow.Open("exec")
        local _,reason=addon.BankOrganizerAPI.Deposit()
        if reason=="preparing" then c.depositPending=true; st.dirty=true else UI.Dismiss(c,"act") end
        return
    end
    if spec.kind=="reply" then c.replying=true; st.dirty=true; UI.Layout(); c.input:SetText(""); c.input:SetFocus(); return end
    if spec.kind=="history" then UI.ToggleHistory(true); UI.Dismiss(c,"act"); return end
    if spec.kind=="chat" then
        local util=G("ChatFrameUtil")
        local tell=util and util.SendTell or G("ChatFrame_SendTell")
        if tell then tell(n.who); sentinelAction("chat") end
        UI.Dismiss(c,"act"); return
    end
end
function UI.SendReply(c)
    local n=c.notice
    if not n or UI.Blocked(n,"reply") then return end
    local text=(c.input:GetText() or ""):gsub("^%s+",""):gsub("%s+$","")
    if text=="" then return end
    local chat=G("C_ChatInfo")
    local send=chat and chat.SendChatMessage or G("SendChatMessage")
    if not send then return end
    send(text,"WHISPER",nil,n.who)
    sentinelAction("reply")
    c.sentText="Enviado para "..n.who..": "..text
    c.replying=false; c.input:SetText(""); c.input:ClearFocus()
    n.total=2.6; n.remaining=2.6
    st.dirty=true
end
-- Botões seguros sobre os botões dos cartões: só fora de combate; soltos antes do bloqueio (PLAYER_REGEN_DISABLED).
local function overlay(index)
    local b=ui.secure[index]
    if b then return b end
    if combat() then return nil end
    b=CreateFrame("Button","NerdWowNotifyAction"..index,UIParent,"SecureActionButtonTemplate")
    b:RegisterForClicks("LeftButtonUp"); b:SetFrameStrata("TOOLTIP"); b:SetFrameLevel(150); b:Hide()
    b:HookScript("PostClick",function(self,mouse)
        if mouse~="LeftButton" or not self.card then return end
        sentinelAction(self.kind)
        if addon.SentinelAPI and addon.SentinelAPI.CornerOpened and UI.SECURE_TARGETS[self.kind] then addon.SentinelAPI.CornerOpened(UI.SECURE_TARGETS[self.kind]) end
        local c=self.card
        UI.Dismiss(c,"act")
    end)
    b:HookScript("OnEnter",function(self) if self.owner then self.owner.hover=true; UI.PaintButton(self.card,self.owner) end end)
    b:HookScript("OnLeave",function(self) if self.owner then self.owner.hover=false; UI.PaintButton(self.card,self.owner) end end)
    ui.secure[index]=b
    return b
end
local function releaseSecure()
    for _,b in ipairs(ui.secure) do b:Hide(); b:ClearAllPoints(); b.card=nil; b.owner=nil; b.kind=nil end
end
local function syncSecure()
    if combat() then return end
    local used=0
    for _,c in ipairs(ui.order or {}) do
        if c:IsShown() and not c.leaving and not st.quiet and not st.history then
            for _,a in ipairs(c.actions) do
                if a:IsShown() and a.kind and not a.blocked then
                    local target
                    if UI.SECURE_TARGETS[a.kind] then target=G(UI.SECURE_TARGETS[a.kind])
                    elseif a.kind=="accept" then target=popupButton(1)
                    elseif a.kind=="decline" then target=popupButton(2) end
                    if target then
                        local b=overlay(used+1)
                        if b then
                            used=used+1
                            if b:GetAttribute("clickbutton")~=target then b:SetAttribute("type1","click"); b:SetAttribute("clickbutton",target) end
                            b:ClearAllPoints(); b:SetAllPoints(a); b.card=c; b.owner=a; b.kind=a.kind; b:Show()
                        end
                    end
                end
            end
        end
    end
    for index=used+1,#ui.secure do local b=ui.secure[index]; b:Hide(); b:ClearAllPoints(); b.card=nil; b.owner=nil; b.kind=nil end
end
UI.SyncSecure=syncSecure

-- Histórico -----------------------------------------------------------------------------------------------------------
function UI.ToggleHistory(open)
    if open==nil then open=not st.history end
    local was=st.history
    -- 0.55.0: o filtro do histórico vem do perfil (estado lembrado) na primeira abertura; a rolagem fica onde estava
    -- nesta sessão (o histórico é da sessão) e passa pelo limite do desenho.
    if open==true and not was then addon.Window.Recall("notifications") end
    st.history=open==true
    if st.history then st.q.Seen() end
    if was and not st.history then addon.Window.Save("notifications") end
    st.dirty=true; UI.Layout()
end
function UI.HistoryAct(n)
    if not n or not n.actions then return end
    -- No histórico só as ações comuns: as seguras (janelas da Blizzard) ficam nos cartões.
    for _,spec in ipairs(n.actions) do
        if spec.kind=="history" then return end
    end
end
function UI.ClearHistory() st.q.Clear(); st.scroll=0; st.dirty=true; UI.Layout() end

-- Pilha ---------------------------------------------------------------------------------------------------------------
local function hovered(frame)
    if st.hover~=nil then return st.hover==frame end
    return frame and frame.IsMouseOver and frame:IsVisible() and frame:IsMouseOver() or false
end
-- 0.26.1: a pilha só desenha com a Noto Sans pronta. Antes (até a 0.26.0) o leiaute errava no meio com font_pending e
-- a recusa caía no diagnóstico (notifications_failed). Fonte pendente: nada é desenhado; FontAPI.Watch avisa quando
-- ela carrega (ou cai na alternativa) e o leiaute roda de novo.
local function fontsReady()
    local F=addon.FontAPI
    for _,role in ipairs(F.Roles()) do
        local ok,ready=pcall(F.Prepare,role,12)
        if ok and ready==false then return false end
    end
    return true
end
local function waitFonts()
    st.fontWait=true
    addon.FontAPI.Watch(function() if st.fontWait then st.fontWait=nil; st.dirty=true end end,"notifications")
end
local function pendingFont(fault)
    return type(fault)=="table" and fault.message=="font_pending" or fault=="font_pending"
end
UI.FontsReady=fontsReady
function UI.Layout()
    if not ui.root or not st.settings or not st.ready then return end
    st.dirty=false
    if not fontsReady() then waitFonts(); return end
    st.fontWait=nil
    local ok,fault=addon.DiagnosticAPI.Try(function()
        st.theme=theme()
        st.M=metrics()
        local M,t=st.M,st.theme
        local e,W=M.e,M.W
        local layout=st.pieces and st.pieces() or nil
        local placed=addon.Pieces.Place("notifications",M.width,M.height,nil,layout,{scale=read("interfaceScale"),alpha=read("pieceAlpha")})
        st.shown=placed~=nil and placed.shown~=false
        st.moved=placed~=nil and ((placed.x or 0)~=0 or (placed.y or 0)~=0)
        if not st.shown then ui.root:Hide(); releaseSecure(); return end
        local k=placed.scale
        -- Medir exige as regiões visíveis: tudo aparece dentro deste mesmo quadro e o modo discreto esconde no fim.
        ui.root:Show(); ui.list:Show()
        -- Cartões na ordem do modelo (o mais novo no alto); os que saíram do modelo animam a saída.
        local live={}
        ui.order={}
        for _,n in ipairs(st.q.cards) do
            local c=ui.byId[n.id]
            if not c then c=card(n); ui.byId[n.id]=c end
            c.notice=n; live[c]=true; ui.order[#ui.order+1]=c
        end
        for id,c in pairs(ui.byId) do
            if not live[c] and not c.leaving then c.leaving={elapsed=0,why="over"} end
            if c.leaving then ui.order[#ui.order+1]=c end
        end
        st.paused=false
        for _,c in ipairs(ui.order) do if hovered(c) or c.replying or c.drag then st.paused=true end end
        if hovered(ui.bell) or hovered(ui.more) or (st.history and hovered(ui.hist)) then st.paused=true end
        local heights={}
        local function measure()
            local total=0
            for index,c in ipairs(ui.order) do
                if not c.leaving then
                    c:Show()
                    heights[c]=layoutCard(c,index==1 or hovered(c) or c.replying)
                    total=total+heights[c]+.42*e
                end
            end
            return total
        end
        local total=measure()
        local footH=2*e
        local right,quiet,avail=UI.Place(placed.left+placed.width,placed.top,W*k,math.max((total+footH)*k,8*M.u),M.width,M.height)
        -- Não coube até a HUD de baixo: o mais antigo vai para o histórico ("+N").
        while not quiet and #st.q.cards>1 and (total+footH+.42*e)*k>avail do
            st.q.Drop(st.q.cards[#st.q.cards],"over")
            local c=ui.order[#st.q.cards+1]
            if c and not c.leaving then c.leaving={elapsed=0,why="over"} end
            total=measure()
        end
        st.quiet=quiet; st.avail=avail/k
        -- Posições: alvo de cada cartão (o OnUpdate anima até ele).
        local y=0
        for index,c in ipairs(ui.order) do
            if not c.leaving then
                c.ty=y; if c.y==nil then c.y=y end
                local fade=1
                if not st.paused then fade=index==3 and .86 or index==4 and .72 or index>=5 and .6 or 1 end
                c.fade=fade
                c:SetShown(not quiet and not st.history)
                y=y+heights[c]+.42*e
            else c:SetShown(not quiet and not st.history) end
        end
        local listH=(quiet or st.history) and 0 or y
        Kit.anchor(ui.list,ui.root,0,0,W,math.max(1,listH))
        local fy=listH
        local fh=layoutFoot(fy)
        local height=fy+fh
        if st.history then height=height+.45*e+layoutHistory(fy+fh+.45*e,st.avail-fy-fh) else ui.hist:Hide() end
        st.alpha=placed.alpha or 1
        ui.root:SetScale(k); ui.root:SetAlpha(st.shotHidden and 0 or st.alpha)
        ui.root:SetSize(W,height)
        ui.root:ClearAllPoints(); ui.root:SetPoint("TOPLEFT",UIParent,"TOPLEFT",(right-W*k)/k,-placed.top/k)
        st.rect={left=right-W*k,top=placed.top,width=W*k,height=height*k,right=right,scale=k}
        ui.root:Show()
        UI.Tick(0)
        syncSecure()
    end)
    if not ok then
        -- Fonte carregada mas ainda aplicando neste texto: tenta de novo no quadro seguinte. Diagnostics.Capture devolve
        -- uma tabela; o código está em fault.message (o tostring dela não o mostra, e a recusa caía no diagnóstico).
        if pendingFont(fault) then st.dirty=true; return end
        addon.DiagnosticAPI.Record("interface","notifications_failed",fault,{stage="layout"})
    end
end

-- Quadro a quadro: tempo (pausa com o mouse ou o foco), letra a letra, entrada e saída, arrasto e o sino.
local EASE=function(p) return 1-(1-p)^3 end
function UI.Tick(dt)
    dt=math.max(0,dt or 0)
    if not st.M or not ui.order then return end
    local e,W=st.M.e,st.M.W
    local anim=motion()
    local changed=false
    for _,c in ipairs(ui.order) do
        if c.depositPending and not addon.BankOrganizerAPI.PreparingDeposit() then
            c.depositPending=nil
            UI.Dismiss(c,"act")
        end
        local n=c.notice
        if c.leaving then
            c.leaving.elapsed=c.leaving.elapsed+dt
            local span=c.leaving.why=="swipe" and .18 or .24
            local p=anim and math.min(1,c.leaving.elapsed/span) or 1
            if p>=1 then
                ui.byId[n and n.id or 0]=nil
                release(c); changed=true
            else
                c.alpha=(1-p)*(c.fade or 1)
                c.x=(c.leaving.why=="swipe" and math.max(c.x or 0,0)+(1.2*W-(c.x or 0))*p) or 1.4*e*p
            end
        elseif n then
            -- Tempo: corre só sem pausa e fora do modo discreto.
            if n.restart then n.restart=nil; n.remaining=n.total end
            if not c.depositPending and not st.paused and not st.quiet and not st.history and n.remaining then
                n.remaining=n.remaining-dt
                if n.remaining<=0 then UI.Dismiss(c,"time") end
            end
            if c.barWidth and n.total then
                local w=math.max(0,c.barWidth*(n.remaining or n.total)/n.total)
                local r=.8*e
                Kit.anchor(c.bar,c,r*.4,c.h-2*st.M.px,w,2*st.M.px)
                if w>0 then c.bar:Show(); Kit.horizontal(c.bar,tint(n),.6,tint(n),1) else c.bar:Hide() end
            end
            -- Letra a letra: 26 ms por letra (2 por vez nas falas longas).
            if n.say and c.typed and read("ntfTypewriter")~=false and anim then
                local total=#letters(n.say)
                if c.typed<total then
                    c.typeClock=(c.typeClock or 0)+dt
                    local step=N.TYPEWRITER
                    local before=c.typed
                    while c.typeClock>=step and c.typed<total do c.typeClock=c.typeClock-step; c.typed=math.min(total,c.typed+(total>90 and 2 or 1)) end
                    if c.typed~=before then changed=true end
                end
            else c.typed=nil end
            -- Entrada (.34 s) e posição (.36 s).
            if c.enter then c.enter=math.min(1,c.enter+dt/.34); if c.enter>=1 then c.enter=nil end end
            local enter=c.enter and EASE(c.enter) or 1
            if c.ty then
                if anim and c.y then c.y=c.y+(c.ty-c.y)*math.min(1,dt*9) ; if math.abs(c.ty-c.y)<.5 then c.y=c.ty end else c.y=c.ty end
            end
            local dx=0
            if c.drag then
                local x=G("GetCursorPosition") and G("GetCursorPosition")() or 0
                c.drag.dx=x/UIParent:GetEffectiveScale()/(st.rect and st.rect.scale or 1)-c.drag.x/(st.rect and st.rect.scale or 1)
                dx=c.drag.dx>0 and c.drag.dx or c.drag.dx*.25
            end
            c.x=dx+(1-enter)*1.6*e
            c.alpha=(c.fade or 1)*enter*(c.drag and math.max(.25,1-math.max(0,c.drag.dx)/(W*.9)) or 1)
        end
        if c.notice then Kit.anchor(c,ui.list,c.x or 0,c.y or 0); c:SetAlpha(c.alpha or 1) end
    end
    if changed then st.dirty=true end
end
function UI.EndDrag(c)
    local drag=c.drag
    if not drag then return end
    c.drag=nil
    if (drag.dx or 0)>st.M.W*.35 then UI.Dismiss(c,"swipe") end
    st.dirty=true
end

-- Entrada única: modelo, som, sentinela e leiaute.
local function sound(n)
    if read("ntfSound")~=true then return end
    local kit,play=G("SOUNDKIT"),G("PlaySound")
    if not kit or not play then return end
    local id=n.type=="whisper" and kit.TELL_MESSAGE or kit.UI_BNET_TOAST
    if id then pcall(play,id,"SFX") end
end
function UI.Notify(n)
    if not st.q or not n then return end
    local result,model=st.q.Push(n,{now=now(),master=read("ntfEnabled")~=false and st.shown~=false,
        enabled=function(kind) local option=N.TYPES[kind].option; return not option or read(option)~=false end,
        combat=combat(),combatMode=read("ntfCombat")==true,quiet=st.quiet or st.history,max=read("ntfMax")})
    if result=="show" or result=="merge" then
        model.total=N.Duration(model,read("ntfDuration"),read("ntfTypewriter")~=false and motion()); model.remaining=model.total
        if result=="merge" then local c=ui.byId[model.id]; if c then c.typed=0 end end
        sound(n)
    elseif result=="quiet" then st.ring=now(); sound(n) end
    if n.real and addon.SentinelAPI and addon.SentinelAPI.NotifyShown then addon.SentinelAPI.NotifyShown(n.type,result) end
    st.dirty=true
    if st.ready then UI.Layout() end
    return result,model
end

-- Fontes reais ------------------------------------------------------------------------------------------------------
-- 0.24.2: durante o autoteste, aviso real (sussurro, convite…) não entra na pilha nem no histórico, que aparecem nos
-- prints com amostras fictícias. Fica guardado na memória (até N.HISTORY) e entra quando o autoteste termina.
local held={}
local function real(n)
    if not n then return end
    n.real=true
    if addon.SelfTestAPI and addon.SelfTestAPI.Running and addon.SelfTestAPI.Running() then
        if #held<N.HISTORY then held[#held+1]=n end
        return
    end
    UI.Notify(n)
end
function UI.ReleaseHeld()
    local list=held
    held={}
    for _,n in ipairs(list) do UI.Notify(n) end
    return #list
end
function UI.Held() return #held end
-- 0.24.2: o print do autoteste esconde a pilha (Integration/ShotPrivacy.lua). O leiaute respeita o estado, para que a
-- animação não devolva o alfa no meio do print.
function UI.SetShotHidden(hidden)
    st.shotHidden=hidden==true
    if ui.root then ui.root:SetAlpha(st.shotHidden and 0 or (st.alpha or 1)) end
end
local function cinemaOpen()
    local platform=addon.ConversationPlatform
    return platform and platform.HasPending and platform.HasPending()==true
end
local function itemInfo(link)
    local item=G("C_Item")
    local icon,quality
    if item and item.GetItemInfoInstant then local ok,_,_,_,_,value=pcall(item.GetItemInfoInstant,link); if ok then icon=readable(value) end end
    if item and item.GetItemQualityByID then local ok,value=pcall(item.GetItemQualityByID,link); if ok then quality=readable(value) end end
    return icon,quality
end
local function readOrders()
    local orders=G("C_CraftingOrders")
    if not orders or not orders.GetPersonalOrdersInfo then return {} end
    local ok,list=pcall(orders.GetPersonalOrdersInfo)
    local result={}
    if ok and type(list)=="table" then
        for _,info in ipairs(list) do
            local name=readable(info.professionName)
            if name then result[name]=tonumber(readable(info.numPersonalOrders)) or 0 end
        end
    end
    return result
end
local H={}
H.QUEST_ACCEPTED=function(questID)
    local log=G("C_QuestLog")
    local title=log and log.GetTitleForQuestID and readable(log.GetTitleForQuestID(questID))
    if title then st.titles[questID]=title end
    local objective
    if log and log.GetQuestObjectives then
        local ok,list=pcall(log.GetQuestObjectives,questID)
        if ok and type(list)=="table" and type(list[1])=="table" then objective=readable(list[1].text) end
    end
    real(N.Build.Quest(G,questID,title,true,objective))
end
H.QUEST_TURNED_IN=function(questID,_,money)
    local log=G("C_QuestLog")
    local title=st.titles[questID] or (log and log.GetTitleForQuestID and readable(log.GetTitleForQuestID(questID)))
    local n=N.Build.Quest(G,questID,title,false)
    money=readable(money)
    local coins=G("C_CurrencyInfo") and G("C_CurrencyInfo").GetCoinTextureString or G("GetCoinTextureString")
    if type(money)=="number" and money>0 and coins then N.Build.QuestReward(n,readable(coins(money))) end
    st.titles[questID]=nil
    real(n)
end
H.UI_INFO_MESSAGE=function(kind,message)
    local info=G("GetGameMessageInfo")
    local id=info and readable((info(kind)))
    if type(id)~="string" or not id:find("^ERR_ZONE_EXPLORED") then return end
    real(N.Build.Explore(G,readable(message)))
end
H.CHAT_MSG_LOOT=function(message)
    message=readable(message)
    if not message then return end
    local link,count=N.Build.LootParts(G,message)
    if not link then return end
    local icon,quality=itemInfo(link)
    local n=N.Build.Loot(G,message,link,count,nil,quality,icon)
    -- Abaixo da qualidade mínima: só o histórico.
    if quality and quality<(tonumber(read("ntfLootQuality")) or 1) then n.quiet=true end
    real(n)
end
H.ACHIEVEMENT_EARNED=function(id)
    local info=G("GetAchievementInfo")
    local name,points,icon
    if info then local ok,_,a,b,_,_,_,_,_,_,c=pcall(info,id); if ok then name,points,icon=readable(a),readable(b),readable(c) end end
    real(N.Build.Achievement(G,id,name,points,icon))
end
H.PLAYER_LEVEL_UP=function(level) real(N.Build.Level(G,readable(level))) end
H.CHAT_MSG_SYSTEM=function(message)
    message=readable(message)
    if message and N.Match(N.String(G,"FACTION_STANDING_CHANGED"),message) then real(N.Build.Standing(G,message)) end
end
H.MAJOR_FACTION_RENOWN_LEVEL_CHANGED=function(factionID,level)
    local data=G("C_MajorFactions") and G("C_MajorFactions").GetMajorFactionData and G("C_MajorFactions").GetMajorFactionData(factionID)
    real(N.Build.Renown(G,data and readable(data.name),readable(level)))
end
H.CHAT_MSG_WHISPER=function(text,who)
    real(N.Build.Whisper(G,readable(who),readable(text)))
end
H.PARTY_INVITE_REQUEST=function(who,_,_,_,_,_,_,questSession)
    who=readable(who)
    -- O jogo mostra o prompt no mesmo evento: o cartão é montado no quadro seguinte, com o prompt já visível.
    local function build()
        local mode=(not combat() and not questSession and popupButton(1)) and "popup" or "prompt"
        real(N.Build.Invite(G,who,mode))
    end
    local timer=G("C_Timer")
    if timer then timer.After(0,safe(build,"notifications_invite")) else build() end
end
local function inviteGone()
    local c
    for _,card in ipairs(ui.order or {}) do if card.notice and card.notice.type=="invite" and not card.leaving then c=card end end
    if c then UI.Dismiss(c,"cancel") end
end
H.PARTY_INVITE_CANCEL=inviteGone
H.GROUP_ROSTER_UPDATE=function() if G("IsInGroup") and G("IsInGroup")() then inviteGone() end end
H.CRAFTINGORDERS_UPDATE_PERSONAL_ORDER_COUNTS=function()
    local counts=readOrders()
    if st.orders then
        for name,count in pairs(counts) do if count>(st.orders[name] or 0) then real(N.Build.Order(G,count,name)) end end
    end
    st.orders=counts
end
H.CRAFTINGORDERS_DISPLAY_CRAFTER_FULFILLED_MSG=function(_,item,_,_,quantity)
    real(N.Build.OrderDone(G,readable(item),tonumber(readable(quantity))))
end
H.TALKINGHEAD_REQUESTED=function()
    if cinemaOpen() then return end
    local head=G("C_TalkingHead")
    if not head or not head.GetCurrentLineInfo then return end
    local ok,_,_,_,_,_,_,name,text=pcall(head.GetCurrentLineInfo)
    if ok then local n=N.Build.Talk(G,readable(name),readable(text)); if n.say then real(n) end end
end
H.CHAT_MSG_MONSTER_WHISPER=function(text,name)
    if cinemaOpen() then return end
    local n=N.Build.Talk(G,readable(name),readable(text)); if n.say then real(n) end
end
UI.EVENTS={"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}
for event in pairs(H) do UI.EVENTS[#UI.EVENTS+1]=event end
table.sort(UI.EVENTS)

-- Alerta de conquista da Blizzard: AlertFrame:UnregisterEvent("ACHIEVEMENT_EARNED") não escreve valor nenhum em Lua
-- (a inscrição é do lado C) e o AlertFrame não é protegido: sem contaminação. Desligar a opção devolve a inscrição.
local function applyAlert()
    local frame=G("AlertFrame")
    if not frame or not frame.UnregisterEvent then return end
    if combat() then return end
    local want=read("ntfHideAchievementAlert")==true
    if want and not st.alertOff then
        st.alertRegistered=not frame.IsEventRegistered or frame:IsEventRegistered("ACHIEVEMENT_EARNED")
        frame:UnregisterEvent("ACHIEVEMENT_EARNED"); st.alertOff=true
    elseif not want and st.alertOff then
        if st.alertRegistered then frame:RegisterEvent("ACHIEVEMENT_EARNED") end
        st.alertOff=false; st.alertRegistered=nil
    end
end
UI.ApplyAlert=applyAlert

local function build()
    local root=CreateFrame("Frame","NerdWowNotifications",UIParent); root:Hide(); root:SetFrameStrata("TOOLTIP"); root:SetFrameLevel(100)
    ui.root=root
    ui.list=CreateFrame("Frame",nil,root)
    ui.byId={}
    local bell=pill(root)
    bell.glyph=Kit.texture(bell,"ARTWORK",0,"ntf_bell"); bell.badge=Kit.roundRect(bell,"ARTWORK",1,1); bell.count=label(bell,"OVERLAY")
    bell:SetScript("OnClick",function() UI.ToggleHistory() end)
    bell:SetScript("OnEnter",function(self) self.hover=true; st.dirty=true end); bell:SetScript("OnLeave",function(self) self.hover=false; st.dirty=true end)
    ui.bell=bell
    local more=pill(root)
    more:SetScript("OnClick",function() UI.ToggleHistory(true) end)
    ui.more=more
    local hist=CreateFrame("Frame",nil,root); hist:EnableMouse(true); hist:Hide()
    hist.bg=Kit.roundRect(hist,"BACKGROUND",0,1); hist.rim=Kit.ringRect(hist,"BORDER",0,"ring9_1")
    hist.title=label(hist); hist.empty=label(hist)
    local clear=CreateFrame("Button",nil,hist); clear:RegisterForClicks("LeftButtonUp"); clear.text=label(clear)
    clear:SetScript("OnClick",function() UI.ClearHistory() end)
    clear:SetScript("OnEnter",function(self) self.hover=true; st.dirty=true end); clear:SetScript("OnLeave",function(self) self.hover=false; st.dirty=true end)
    hist.clear=clear
    for index,f in ipairs(N.FILTERS) do
        local chip=pill(hist)
        chip:SetScript("OnClick",function() st.filter=f[1]; st.scroll=0; UI.Layout() end)
        ui.chips[index]=chip
    end
    local list=CreateFrame("Frame",nil,hist); list:SetClipsChildren(true); list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel",function(_,delta) st.scroll=math.max(0,math.min(st.scrollMax or 0,st.scroll-delta*2*(st.M and st.M.e or 10))); UI.Layout() end)
    ui.histList=list; ui.hist=hist
    addon.Window.TrackScroll(list,"histórico",function() return st.scroll end,function(value)
        st.scroll=value; UI.Layout()
    end)
    -- Esc fecha o histórico ou dispensa o cartão sob o mouse; as outras teclas seguem para o jogo. Só fora de combate.
    root:SetScript("OnKeyDown",function(self,key)
        if combat() then return end
        local handled=false
        if key=="ESCAPE" then
            if st.history then UI.ToggleHistory(false); handled=true
            else for _,c in ipairs(ui.order or {}) do if not handled and not c.leaving and hovered(c) then UI.Dismiss(c,"close"); handled=true end end end
        end
        self:SetPropagateKeyboardInput(not handled)
    end)
    local clock=0
    root:SetScript("OnUpdate",function(_,elapsed)
        safe(function()
            UI.Tick(elapsed)
            clock=clock+elapsed
            if clock>=30 then clock=0; st.dirty=true end
            -- Teclado só com o mouse na pilha e fora de combate.
            local want=st.paused and not combat()
            if want~=st.keys then st.keys=want; root:EnableKeyboard(want); if want then root:SetPropagateKeyboardInput(true) end end
            local paused=false
            for _,c in ipairs(ui.order or {}) do if not c.leaving and (hovered(c) or c.replying) then paused=true end end
            if hovered(ui.bell) or (st.history and hovered(ui.hist)) then paused=true end
            if paused~=st.paused then st.dirty=true end
            if st.dirty then UI.Layout() end
        end,"notifications_tick")()
    end)
end

-- options: { Pieces = função da camada de posições do perfil }
function UI.Initialize(settings,options)
    options=options or {}
    st.settings,st.pieces=settings,options.Pieces
    addon.Window.Keep("notifications",{settings=settings,shown=function() return st.history==true end,
        save=function() return {filter=st.filter~="all" and st.filter or nil} end,
        load=function(map)
            for _,f in ipairs(N.FILTERS) do if f[1]==map.filter then st.filter=f[1]; st.scroll=0 end end
        end})
    -- Sem a API de botões seguros (cliente simulado ou restrito), nada aparece: nada de cartão com ação que não age.
    if not rawget(_G,"CreateFrame") or not rawget(_G,"SecureHandlerWrapScript") then return end
    N.SetSecret(G("issecretvalue"))
    st.q=N.New()
    build()
    local events=CreateFrame("Frame")
    for _,event in ipairs(UI.EVENTS) do pcall(events.RegisterEvent,events,event) end
    events:SetScript("OnEvent",function(_,event,...)
        local args={...}
        safe(function()
            if event=="PLAYER_ENTERING_WORLD" then
                st.ready=true
                if not st.orders then st.orders=readOrders() end
                applyAlert(); st.dirty=true; UI.Layout(); return
            end
            if event=="PLAYER_REGEN_DISABLED" then
                -- Antes do bloqueio: solta os botões seguros e o teclado.
                st.combat=true; releaseSecure()
                if st.keys then st.keys=false; ui.root:EnableKeyboard(false) end
                st.dirty=true; return
            end
            if event=="PLAYER_REGEN_ENABLED" then
                st.combat=false
                applyAlert()
                local summary=st.q.CombatEnded()
                if summary then UI.Notify(summary) end
                st.dirty=true; UI.Layout(); return
            end
            if event=="DISPLAY_SIZE_CHANGED" or event=="UI_SCALE_CHANGED" then st.dirty=true; return end
            local handler=H[event]
            if handler then handler(unpack(args)) end
        end,"notifications_event")()
    end)
    ui.events=events
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key=="ntfHideAchievementAlert" then applyAlert() end
            if key:match("^ntf") or key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha"
                or key=="pieces" or key=="profile" or key=="reduceMotion" then st.dirty=true end
        end
    end)
end

-- O minimapa mudou de lugar, de escala ou de tamanho: refaz a pilha no próximo quadro (0.26.0).
function UI.Invalidate() st.dirty=true end

-- Inspeção e amostras (testes e autoteste) ---------------------------------------------------------------------------
function UI.Surface()
    local cards={}
    for _,c in ipairs(ui.order or {}) do if not c.leaving and c.notice then cards[#cards+1]=c end end
    return {root=ui.root,cards=cards,bell=ui.bell,more=ui.more,history=ui.hist,historyOpen=st.history,quiet=st.quiet,model=st.q,
        secure=ui.secure,rect=st.rect,avail=st.avail,paused=st.paused,alertOff=st.alertOff,rows=ui.rows,shown=st.shown,
        theme=st.theme and st.theme.key,moved=st.moved,historyFit=st.historyFit}
end
function UI.Fire(event,...) local handler=H[event]; if handler then handler(...) end end
-- Evento pelo mesmo receptor do jogo (testes).
function UI.Handle(event,...) if ui.events then ui.events:GetScript("OnEvent")(ui.events,event,...) end end
function UI.SetObstaclesForTest(list, replace) st.obstacles=list; st.replaceObstacles=replace==true; st.dirty=true end
function UI.SetNowForTest(value) st.now=value end
function UI.SetHoverForTest(frame) st.hover=frame; st.dirty=true end
function UI.Reset()
    for _,c in ipairs(ui.order or {}) do release(c) end
    ui.order={}; ui.byId={}; st.q=N.New(); st.history=false; st.filter="all"; st.scroll=0; releaseSecure()
    st.historyFit=nil
    st.dirty=true
end
-- Troca só a sessão exibida. Ao sair do autoteste, o histórico, o filtro e a rolagem reais voltam juntos.
function UI.UseFixtureForTest(on)
    if on and not st.beforeFixture then
        st.beforeFixture={q=st.q,history=st.history,filter=st.filter,scroll=st.scroll,ring=st.ring,hover=st.hover}
        UI.Reset()
        st.ring,st.hover=nil,nil
    elseif not on and st.beforeFixture then
        local saved=st.beforeFixture
        UI.Reset()
        st.q,st.history,st.filter,st.scroll,st.ring,st.hover=saved.q,saved.history,saved.filter,saved.scroll,saved.ring,saved.hover
        st.beforeFixture=nil
    end
end
-- Amostras de todos os tipos (autoteste e prints): nomes fictícios, nada é gravado.
UI.SAMPLES={
    talk=function() return N.Build.Talk(G,"Brann Barbabronze","Achei inscrições titânicas perto do Campo Aberto. Venha ver antes que a areia cubra tudo!") end,
    quest=function() return N.Build.Quest(G,12928,"Normal é a nova ordem",true,"Invólucro de Norgannon: 0/1") end,
    done=function()
        local n=N.Build.Quest(G,12824,"Demonstração de valor",false)
        local coins=G("C_CurrencyInfo") and G("C_CurrencyInfo").GetCoinTextureString or G("GetCoinTextureString")
        if coins then local ok,text=pcall(coins,320000); if ok then N.Build.QuestReward(n,readable(text)) end end
        return n
    end,
    explore=function() return N.Build.Explore(G,N.Format(G,"ERR_ZONE_EXPLORED","Campo Aberto")) end,
    loot=function() local n=N.Build.Loot(G,N.Format(G,"LOOT_ITEM_SELF_MULTIPLE","[Fio de Tecido Tecelão]",3),"|cff1eff00|Hitem:210796::::::::80:::::|h[Fio de Tecido Tecelão]|h|r",3,nil,2,nil); return n end,
    ach=function() return N.Build.Achievement(G,40435,"Herói de Khaz Algar",10,nil) end,
    invite=function() return N.Build.Invite(G,"Thalyra","prompt") end,
    order=function() return N.Build.Order(G,1,"Alfaiataria") end,
    whisper=function() return N.Build.Whisper(G,"Grumak","tá on? preciso de uma ajuda rápida") end,
    level=function() return N.Build.Level(G,80) end,
    rep=function() return N.Build.Renown(G,"Conselho de Dornogal",19) end,
}
function UI.Sample(kind) local make=UI.SAMPLES[kind]; return make and UI.Notify(make()) end
