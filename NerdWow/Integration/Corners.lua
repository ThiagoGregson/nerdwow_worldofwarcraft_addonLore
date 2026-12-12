local _,addon=...
-- Cantos inferiores, menu do jogo, menus de contexto, olho do Localizador de Grupos e janela Sobre (Dev/Cantos.md).
-- Desenho: Identidade/tela-1-jogo.html (.corner, .slot, .micro, .cmenu, .lfg-eye e .about de nerdwow.css).
-- Regras de segurança:
--   * As janelas da Blizzard abrem por botões seguros (SecureActionButtonTemplate, type1 "click" e clickbutton = o micro
--     botão da Blizzard): o clique do jogador chega ao micro botão pelo caminho seguro, sem contaminar (taint) as janelas.
--   * Nada protegido é criado, movido, mostrado por código inseguro ou reconfigurado em combate. Mudanças de botões,
--     posição, escala e o olho do LFG ficam pendentes e valem no PLAYER_REGEN_ENABLED.
--   * Em combate, o botão Menu abre e fecha o menu do jogo por um trecho seguro (SecureHandlerClickTemplate) e os itens
--     fecham o menu por SecureHandlerWrapScript; busca e teclado voltam ao sair do combate.
--   * O Menu do Jogo (GameMenuFrame) não abre por clique delegado: o OnClick do MainMenuMicroButton exige o mouse sobre
--     ele (Blizzard_MicroMenu 12.1.7). O item mostra a tecla Esc e não aciona nada (Problemas.md).
local UI={}
addon.CornersUI=UI
local Corners,Kit=addon.Corners,addon.Window.Kit
local ART=addon.BookArt
local st={pending=false,ready=false,lists={left={},right={}},counts={left=2,right=4},lfg="off",lfgSince=nil,focus=nil,
    query="",cursor=0,open=nil,combat=false}
local ui={corners={},buttons={},rows={},plain={},context={},menuRows={}}

local function combat() return InCombatLockdown and InCombatLockdown()~=false end
local function plain(value) return addon.DialogueAPI and addon.DialogueAPI.Reader().Plain(value) or value end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","corners_failed",fault,{stage=stage}) end
        return ok
    end
end
-- u da .screen do mockup (1% da largura da tela de proporção 3440/1440) e px CSS, em unidades do UIParent.
local function units(width,height)
    local u=math.min(width,height*3440/1440)/100
    return u,math.min(width/1920,height/1080)
end
local function viewport()
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    return d.viewportWidth,d.viewportHeight
end

-- Peças -------------------------------------------------------------------------------------------------------------
-- Lugar padrão: .corner--left/right do mockup, 1,4u da borda e 31/34,4u da base. O canto direito sobe acima da barra de
-- micro menu e bolsas da Blizzard (MicroButtonAndBagsBar) quando ela está visível e no caminho.
local function blizzardBottomRight(height)
    local bar=rawget(_G,"MicroButtonAndBagsBar")
    if not bar or not bar.IsShown or not bar:IsShown() then return nil end
    local top=plain(bar:GetTop()); local scale=plain(bar:GetEffectiveScale()); local parent=plain(UIParent:GetEffectiveScale())
    if type(top)~="number" or type(scale)~="number" or type(parent)~="number" or parent<=0 then return nil end
    return height-top*scale/parent
end
local function bounds(side)
    return function(width,height)
        local u=units(width,height)
        local w,h=Corners.Size(st.counts[side])
        w,h=w*u,h*u
        local bottom=height-31/34.4*u
        if side=="right" then
            local bar=blizzardBottomRight(height)
            if bar and bar<bottom then bottom=bar-.3*u end
        end
        local left=side=="left" and 1.4*u or width-1.4*u-w
        return {left=left,top=bottom-h,width=w,height=h}
    end
end
addon.Pieces.Register({id="cornerLeft",title="Canto esquerdo",chapter="corners",anchor="BOTTOMLEFT",bounds=bounds("left"),
    pair="cornerRight",mirror=true,hideable=true})
addon.Pieces.Register({id="cornerRight",title="Canto direito",chapter="corners",anchor="BOTTOMRIGHT",bounds=bounds("right"),
    pair="cornerLeft",mirror=true,hideable=true})

-- Topo do HUD (Configurações acima dele): o mais alto entre as barras da Blizzard da base que cruzam a coluna central.
local HUD={"MainActionBar","MainMenuBar","MultiBarBottomLeft","MultiBarBottomRight","StanceBar","PetActionBar","PossessActionBar",
    "MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer","StatusTrackingBarManager"}
function UI.HudTop(width,height)
    local parent=plain(UIParent:GetEffectiveScale())
    if type(parent)~="number" or parent<=0 then return nil end
    local best
    local x0,x1=width*.3,width*.7
    for _,name in ipairs(HUD) do
        local frame=rawget(_G,name)
        if frame and frame.IsVisible and frame:IsVisible() then
            local top,left,right=plain(frame:GetTop()),plain(frame:GetLeft()),plain(frame:GetRight())
            local scale=plain(frame:GetEffectiveScale())
            if type(top)=="number" and type(left)=="number" and type(right)=="number" and type(scale)=="number" then
                local k=scale/parent
                if right*k>x0 and left*k<x1 then
                    local y=height-top*k
                    if y>height*.5 and (not best or y<best) then best=y end
                end
            end
        end
    end
    return best
end

-- Tema e fontes -----------------------------------------------------------------------------------------------------
local function theme()
    local preferences=st.settings.Get()
    local faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
    return addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=faction},addon.DialogueThemes.Fixed(preferences))
end
local function fontScale() return (st.settings.Read("textSize") or 100)/100 end
local function font(object,role,size,hex,alpha)
    addon.FontAPI.Apply(object,role,size)
    object:SetShadowOffset(0,0)
    if hex then Kit.ink(object,hex,alpha) end
end
local function fx(t,name) return t[name] or t.glow end
-- Versalete (text-transform: uppercase): string.upper não converte as letras acentuadas do português.
local UPPER={["á"]="Á",["à"]="À",["â"]="Â",["ã"]="Ã",["é"]="É",["ê"]="Ê",["í"]="Í",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ú"]="Ú",["ç"]="Ç"}
local function upper(text) return (text:gsub("[\195][\128-\191]",UPPER):upper()) end
UI.Upper=upper

-- Botão de canto (.corner .slot): placa de 2,02u, raio .22·btn, metal 20% em cima, aro de metal 55% e ícone de 62%.
local function decorate(button)
    button.plate=Kit.roundRect(button,"BACKGROUND",0,1)
    button.edge=Kit.ringRect(button,"BORDER",0,"ring9_1")
    button.icon=Kit.texture(button,"ARTWORK",0)
    button.sheen=Kit.texture(button,"ARTWORK",1)
    button.dot=Kit.texture(button,"OVERLAY",0,"disk")
    button.focusRing=Kit.ringRect(button,"OVERLAY",1,"ring9_1")
    button:SetScript("OnEnter",function(self) self.hover=true; UI.Paint(self); UI.Tip(self) end)
    button:SetScript("OnLeave",function(self) self.hover=false; UI.Paint(self); if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
end
function UI.Paint(button)
    if button.eye then if UI.PaintEye and button.size then UI.PaintEye(button,button.size) end; return end
    local t,size=st.theme,button.size
    if not t or not size then return end
    local r=.22*size
    button.plate.Place(0,0,size,size,r)
    button.plate.Stops({{0,Kit.mix(t.metal,.2,"0e0a18"),1},{1,"05030a",1}})
    button.edge.Place(0,0,size,size,r,math.max(1,size*.025))
    button.edge.Color(t.metal,button.hover and .9 or .55)
    local spec=button.spec and Corners.Button(button.spec) or nil
    local art=spec and ART[spec.icon] or (button.art and ART[button.art])
    if art then button.icon:SetTexture(art.path); button.icon:SetTexCoord(0,art.u,0,art.v) end
    local lift=button.hover and -.03*size or 0
    Kit.anchor(button.icon,button,size*.19,size*.19+lift,size*.62,size*.62)
    Kit.tint(button.icon,button.open and fx(t,"fx1") or fx(t,"fx2"),1)
    Kit.anchor(button.sheen,button,1,1,size-2,size*.44)
    Kit.vertical(button.sheen,"ffffff",button.hover and .2 or .13,"ffffff",0)
    Kit.anchor(button.dot,button,size*.44,size*1.02,size*.12,size*.12)
    Kit.tint(button.dot,fx(t,"fx2"),1); button.dot:SetShown(button.open==true)
    button.focusRing.Place(-size*.06,-size*.06,size*1.12,size*1.12,r+size*.06,math.max(1,size*.05))
    button.focusRing.Color(t.glow,1); button.focusRing.SetShown(st.focus==button)
end
function UI.Tip(button)
    local title,description,note
    if button.spec then local spec=Corners.Button(button.spec); title,description=spec.title,spec.description
    elseif button.eye then
        local state=Corners.LFG[st.lfg]
        title,description,note="Localizador de Grupos",state and state.description,state and (state.title.." · clique para opções")
    end
    if not title then return end
    GameTooltip:SetOwner(button,button.side=="right" and "ANCHOR_TOPLEFT" or "ANCHOR_TOPRIGHT")
    GameTooltip:SetText(title,1,.82,0)
    if description then GameTooltip:AddLine(description,1,1,1,true) end
    if note then GameTooltip:AddLine(note,.7,.7,.7,true) end
    if button.spec and combat() and (button.spec=="about" or button.spec=="bags") then GameTooltip:AddLine("Menu de contexto: fora de combate.",.7,.7,.7,true) end
    GameTooltip:Show()
end

-- Botões seguros: type1 "click" e clickbutton = micro botão da Blizzard. Só fora de combate.
local function secure(button,target)
    local frame=target and rawget(_G,target)
    if frame then button:SetAttribute("type1","click"); button:SetAttribute("clickbutton",frame)
    else button:SetAttribute("type1",nil); button:SetAttribute("clickbutton",nil) end
    button.target=frame and target or nil
    -- Depois do clique seguro (gancho inseguro, sem tocar na ação): o sentinela observa a abertura.
    if not button.watched then
        button.watched=true
        button:HookScript("PostClick",function(self,mouse)
            if mouse=="LeftButton" and self.target and addon.SentinelAPI and addon.SentinelAPI.CornerOpened then addon.SentinelAPI.CornerOpened(self.target) end
        end)
    end
    return frame~=nil
end

-- Lista de opções (menu do jogo e menus de contexto) -----------------------------------------------------------------
-- Linha: ícone, título, tecla e realce. Linhas seguras acionam um micro botão; as comuns chamam run().
local function row(parent,isSecure,index)
    local name="NerdWowCornerRow"..index
    local b=CreateFrame("Button",isSecure and name or nil,parent,isSecure and "SecureActionButtonTemplate" or nil)
    b:RegisterForClicks("LeftButtonUp")
    b.hl=Kit.roundRect(b,"BACKGROUND",0,1)
    -- .mm-ic e kbd do mockup: placa escura do ícone e caixinha da tecla.
    b.plate=Kit.roundRect(b,"BORDER",0,1)
    b.keyPlate=Kit.roundRect(b,"BORDER",0,1)
    b.icon=Kit.texture(b,"ARTWORK",0)
    b.label=b:CreateFontString(nil,"OVERLAY","GameFontNormal"); b.label:SetJustifyH("LEFT"); b.label:SetWordWrap(false)
    b.key=b:CreateFontString(nil,"OVERLAY","GameFontNormal"); b.key:SetJustifyH("RIGHT"); b.key:SetWordWrap(false)
    b.secure=isSecure; b.name=name
    b:SetScript("OnEnter",function(self) UI.Mark(self) end)
    if not isSecure then b:SetScript("OnClick",function(self) if self.run then safe(self.run,"corners_row")() end; UI.CloseList(true) end) end
    return b
end
-- Lista aberta: { frame, rows (na ordem visível), opener, foot (FontString), kind = "menu" | "context" }.
function UI.Mark(target)
    local list=st.list
    if not list then return end
    for index,b in ipairs(list.rows) do
        local on=b==target
        if on then st.cursor=index end
        b.hl.SetShown(on)
        if on and st.theme then b.hl.Color(st.theme.glow,.22,st.theme.glow,.12) end
    end
    if list.foot then
        if target and target.spec then list.foot:SetText("|cff"..st.theme.ink..target.spec.title.."|r — "..(target.spec.description or ""))
        else list.foot:SetText(Corners.HINT) end
    end
    -- Enter aciona a linha marcada: uma tecla de verdade (atalho temporário) chega ao botão seguro sem contaminar.
    if ui.keys and not combat() then
        ClearOverrideBindings(ui.keys)
        if target and target.secure and target.enabledClick then SetOverrideBindingClick(ui.keys,true,"ENTER",target.name,"LeftButton") end
    end
end
local function move(step)
    local list=st.list
    if not list or #list.rows==0 then return end
    local index=st.cursor+step
    if step==math.huge then index=#list.rows elseif step==-math.huge then index=1 end
    if index<1 then
        if list.search then UI.Mark(nil); st.cursor=0; list.search:SetFocus(); return end
        index=#list.rows
    elseif index>#list.rows then index=1 end
    UI.Mark(list.rows[index])
end
-- Teclado (fora de combate): setas, Home/End e Esc no frame de teclas; Enter propaga ao atalho da linha segura.
local function keys()
    if ui.keys then return ui.keys end
    local k=CreateFrame("Frame",nil,UIParent); k:Hide(); k:SetFrameStrata("DIALOG"); ui.keys=k
    k:SetScript("OnKeyDown",function(self,key)
        if combat() then return end
        local list=st.list
        self:SetPropagateKeyboardInput(false)
        if key=="ESCAPE" then UI.CloseList(true)
        elseif key=="DOWN" then move(1) elseif key=="UP" then move(-1)
        elseif key=="HOME" then move(-math.huge) elseif key=="END" then move(math.huge)
        elseif key=="ENTER" then
            local b=list and list.rows[st.cursor]
            if b and b.secure and b.enabledClick then self:SetPropagateKeyboardInput(true)
            elseif b and b.run then safe(b.run,"corners_row")(); UI.CloseList(true)
            elseif b then UI.CloseList(true) end
        elseif list and list.search and #key==1 then list.search:SetFocus(); list.search:Insert(key:lower())
        else self:SetPropagateKeyboardInput(true) end
    end)
    return k
end
function UI.CloseList(returnFocus)
    local list=st.list
    if not list then return end
    st.list=nil
    if ui.keys and not combat() then ClearOverrideBindings(ui.keys); ui.keys:Hide(); ui.keys:EnableKeyboard(false) end
    if list.search then list.search:ClearFocus() end
    if not combat() then list.frame:Hide() end
    if list.opener then
        list.opener.open=false
        if returnFocus then st.focus=list.opener; st.focusAt=GetTime() end
        UI.Paint(list.opener)
    end
end
local function openKeys()
    if combat() then return end
    local k=keys(); k:Show(); k:EnableKeyboard(true); k:SetPropagateKeyboardInput(false)
end

-- Painel de vidro dos menus (.micro, .cmenu): fundo cover2/cover1 do tema, aro de metal e fio iridescente no topo.
local function panel(frame)
    frame.bg=Kit.roundRect(frame,"BACKGROUND",0,1)
    frame.rim=Kit.ringRect(frame,"BORDER",0,"ring9_1")
    frame.top=Kit.texture(frame,"BORDER",1)
end
local function paintPanel(frame,w,h,r)
    local t=st.theme
    frame.bg.Place(0,0,w,h,r); frame.bg.Color(t.cover1,math.max(.86,t.cover1Alpha or 1),t.cover2,math.max(.92,t.cover2Alpha or 1))
    frame.rim.Place(0,0,w,h,r,math.max(1,r*.08)); frame.rim.Color(t.metal,.6)
    Kit.anchor(frame.top,frame,r,0,w-2*r,math.max(1,r*.06))
    if t.glass then Kit.horizontal(frame.top,t.fx1,.9,t.fx3,.9) else Kit.horizontal(frame.top,t.metalHi or t.metal,.6,t.metal,.6) end
end

-- Menu do jogo (.micro) -----------------------------------------------------------------------------------------------
local function available(spec)
    if spec.keyOnly then return true end
    local frame=spec.target and rawget(_G,spec.target)
    if not frame then return false end
    if frame.IsShown and not frame:IsShown() then return false end
    if frame.IsEnabled and not frame:IsEnabled() then return false end
    return true
end
local function buildMenu()
    if ui.menu then return ui.menu end
    local m=CreateFrame("Frame","NerdWowGameMenu",UIParent,"SecureHandlerBaseTemplate")
    m:Hide(); m:SetFrameStrata("DIALOG"); m:EnableMouse(true); m:SetClampedToScreen(true)
    panel(m)
    local search=CreateFrame("EditBox",nil,m); search:SetAutoFocus(false); search:SetMaxLetters(40)
    search.bg=Kit.roundRect(search,"BACKGROUND",0,1)
    search.icon=Kit.texture(search,"ARTWORK",0,"icon_n_search")
    search.hint=search:CreateFontString(nil,"OVERLAY","GameFontNormal"); search.hint:SetText("Buscar no menu")
    search:SetScript("OnTextChanged",function(self,user) if user then st.query=self:GetText(); UI.LayoutMenu() end; self.hint:SetShown(self:GetText()=="") end)
    search:SetScript("OnEscapePressed",function(self)
        if self:GetText()~="" then self:SetText(""); st.query=""; UI.LayoutMenu() else self:ClearFocus(); UI.CloseList(true) end end)
    search:SetScript("OnEnterPressed",function(self) self:ClearFocus(); move(1) end)
    search:SetScript("OnArrowPressed",function(self,key) if key=="DOWN" then self:ClearFocus(); move(1) elseif key=="UP" then self:ClearFocus(); move(-math.huge) end end)
    search:SetAltArrowKeyMode(false)
    m.search=search
    m.groups={}
    m.empty=m:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.empty:SetText("Nada encontrado no menu.")
    m.foot=m:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.foot:SetJustifyH("LEFT"); m.foot:SetWordWrap(true)
    m.footBg=Kit.roundRect(m,"BACKGROUND",1,1)
    m:SetScript("OnShow",function() if not st.list or st.list.frame~=m then UI.AttachMenu() end end)
    m:SetScript("OnHide",function() if st.list and st.list.frame==m then UI.CloseList(false) end end)
    ui.menu=m
    -- Uma linha por item do catálogo (segura quando abre uma janela da Blizzard), criada uma vez, fora de combate.
    for index,spec in ipairs(Corners.MICRO) do
        local b=row(m,not spec.keyOnly,index)
        b.spec=spec
        if b.secure then
            b.enabledClick=secure(b,spec.target)
            -- Fecha o menu depois do clique, também em combate (trecho seguro).
            SecureHandlerWrapScript(b,"OnClick",m,[[ return nil, "close" ]],[[ owner:Hide() ]])
        end
        ui.menuRows[spec.id]=b
    end
    return m
end
function UI.AttachMenu()
    local m=ui.menu
    if st.list and st.list.frame~=m then UI.CloseList(false) end
    st.list={frame=m,rows={},opener=ui.buttons.menu,foot=m.foot,search=m.search,kind="menu"}
    for _,id in ipairs(m.order or {}) do st.list.rows[#st.list.rows+1]=ui.menuRows[id] end
    if ui.buttons.menu then ui.buttons.menu.open=true; UI.Paint(ui.buttons.menu) end
    st.cursor=0
    -- Visível, o texto mede de verdade: refaz o leiaute fora de combate (em combate fica o último).
    if not combat() then UI.LayoutMenu() end
    UI.Mark(nil)
    if not combat() then openKeys(); m.search:SetFocus() end
end
-- Leiaute do menu (.micro-in): largura 19cu, fonte max(15px, .52u), grupos em versalete, linhas com ícone e tecla,
-- rodapé com a dica. Só fora de combate (move e mostra linhas protegidas).
function UI.LayoutMenu()
    local m=ui.menu
    if not m or combat() then return end
    local width,height=viewport()
    local u,p=units(width,height)
    local cu=math.max(u,17*p)
    local f=math.max(15*p,.52*u)*fontScale()
    local t=st.theme
    local w=19*cu
    local pad=.62*u
    local y=pad
    -- Busca.
    local sh=f*2.1
    Kit.anchor(m.search,m,pad,y,w-2*pad,sh)
    m.search.bg.Place(0,0,w-2*pad,sh,f*.8); m.search.bg.Color("000000",.36)
    Kit.anchor(m.search.icon,m.search,f*.75,(sh-f)/2,f,f); Kit.tint(m.search.icon,t.inkSoft,1)
    m.search:SetTextInsets(f*2.3,f*.75,0,0); font(m.search,"winSearch",f,t.ink)
    font(m.search.hint,"winSearchHint",f,t.inkSoft,.8); m.search.hint:ClearAllPoints(); m.search.hint:SetPoint("LEFT",m.search,"LEFT",f*2.3,0)
    y=y+sh+.3*cu
    -- Linhas.
    local list=Corners.MenuList(st.query,available)
    local shown={}
    m.order={}
    local groupIndex=0
    for _,entry in ipairs(list) do
        if entry.kind=="group" then
            groupIndex=groupIndex+1
            local g=m.groups[groupIndex]
            if not g then g=m:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.groups[groupIndex]=g end
            font(g,"winGroup",f*.72,t.inkSoft); g:SetWordWrap(false); g:SetText(upper(entry.title)); g:Show()
            local gh=math.ceil(f*.72*1.6)
            Kit.anchor(g,m,pad+f*.8,y+f*.5,w-2*pad-f*.8,gh)
            y=y+f*.5+gh
        else
            local b=ui.menuRows[entry.spec.id]
            local rh=f*1.95
            Kit.anchor(b,m,pad,y,w-2*pad,rh); b:Show(); shown[b]=true
            b.hl.Place(0,0,w-2*pad,rh,f*.7); b.hl.SetShown(false)
            local art=ART[b.spec.icon]
            if art then b.icon:SetTexture(art.path); b.icon:SetTexCoord(0,art.u,0,art.v); b.icon:Show() else b.icon:Hide() end
            local ps=f*1.55
            b.plate.Place(f*.3,(rh-ps)/2,ps,ps,ps*.28); b.plate.Stops({{0,Kit.mix(t.metal,.22,"0e0a18"),1},{1,"05030a",1}})
            Kit.anchor(b.icon,b,f*.3+ps*.18,(rh-ps)/2+ps*.18,ps*.64,ps*.64); Kit.tint(b.icon,fx(t,"fx2"),1)
            local key=Corners.Key(b.spec.binding,GetBindingKey)
            font(b.key,"winBadge",f*.78,t.inkSoft); Kit.anchor(b.key,b,0,0,100000,f*1.1); b.key:SetText(key or "")
            local kw=0
            if key then
                kw=b.key:GetUnboundedStringWidth() or 0
                -- Menu escondido (primeira abertura em combate): o cliente pode medir 0; estima pela contagem de letras.
                if kw<=0 then kw=(#key*.66+.4)*f*.78 end
                kw=math.ceil(kw)+2
            end
            Kit.anchor(b.key,b,w-2*pad-f*.75-kw,(rh-f*1.1)/2,kw,math.ceil(f*1.1))
            b.keyPlate.SetShown(key~=nil)
            if key then b.keyPlate.Place(w-2*pad-f*.95-kw,(rh-f*1.25)/2,kw+f*.4,f*1.25,f*.25); b.keyPlate.Color("ffffff",.1,"ffffff",.06) end
            font(b.label,"winRow",f,t.ink); b.label:SetText(b.spec.title)
            local lh=math.ceil(f*1.5)
            Kit.anchor(b.label,b,f*2.3,(rh-lh)/2,math.max(f,w-2*pad-f*2.3-kw-f*1.5),lh)
            m.order[#m.order+1]=b.spec.id
            y=y+rh
        end
    end
    for index=groupIndex+1,#m.groups do m.groups[index]:Hide() end
    for _,b in pairs(ui.menuRows) do if not shown[b] then b:Hide() end end
    m.empty:SetShown(#m.order==0)
    if #m.order==0 then font(m.empty,"winRowNote",f*.9,t.inkSoft); Kit.anchor(m.empty,m,pad+f*.8,y+f*.4,w-2*pad,f*1.4); y=y+f*2.2 end
    -- Rodapé.
    y=y+.3*cu
    -- Altura do rodapé: a da maior descrição (o texto muda ao marcar uma linha), nunca menos que a dica.
    font(m.foot,"winRowNote",f*.84,t.inkSoft)
    local fw=w-2*pad-f*1.5
    Kit.anchor(m.foot,m,pad+f*.75,y+f*.45,fw,100000)
    local tallest=0
    for _,spec in ipairs(Corners.MICRO) do
        m.foot:SetText(spec.title.." — "..spec.description); tallest=math.max(tallest,m.foot:GetStringHeight() or 0)
    end
    m.foot:SetText(Corners.HINT); tallest=math.max(tallest,m.foot:GetStringHeight() or 0)
    if tallest<=0 then tallest=3*f*.84*1.4 end
    local fh=math.ceil(tallest+f*.84*.5)+f*.9
    m.footBg.Place(pad,y,w-2*pad,fh,f*.7,nil,m); m.footBg.Color("000000",.28)
    Kit.anchor(m.foot,m,pad+f*.75,y+f*.45,fw,fh-f*.9+f*.84*.35)
    y=y+fh+pad
    m:SetSize(w,y)
    paintPanel(m,w,y,.8*u)
    if st.list and st.list.frame==m then
        st.list.rows={}
        for _,id in ipairs(m.order) do st.list.rows[#st.list.rows+1]=ui.menuRows[id] end
        local first=st.query~="" and st.list.rows[1] or nil
        st.cursor=0; UI.Mark(first)
    else m.foot:SetText(Corners.HINT) end
end

-- Menus de contexto (.cmenu) ------------------------------------------------------------------------------------------
-- O mesmo frame serve a todos os botões; é refeito a cada abertura (fora de combate).
local function context()
    if ui.ctx then return ui.ctx end
    local c=CreateFrame("Frame","NerdWowCornerMenu",UIParent,"SecureHandlerBaseTemplate")
    c:Hide(); c:SetFrameStrata("DIALOG"); c:EnableMouse(true); c:SetClampedToScreen(true)
    panel(c)
    c.head=c:CreateFontString(nil,"OVERLAY","GameFontNormal"); c.head:SetJustifyH("LEFT")
    c.secureRows,c.plainRows={},{}
    c:SetScript("OnHide",function() if st.list and st.list.frame==c then UI.CloseList(false) end end)
    ui.ctx=c
    return c
end
local function contextRow(c,isSecure,index)
    local pool=isSecure and c.secureRows or c.plainRows
    local b=pool[index]
    if b then return b end
    b=row(c,isSecure,(isSecure and 100 or 200)+index)
    if isSecure then SecureHandlerWrapScript(b,"OnClick",c,[[ return nil, "close" ]],[[ owner:Hide() ]]) end
    pool[index]=b
    return b
end
-- items: { head = texto, { title, description, icon, target (micro botão) | run (função), disabled } … }
function UI.OpenContext(opener,items)
    if combat() then return end
    UI.CloseList(false)
    local c=context()
    local width,height=viewport()
    local u,p=units(width,height)
    local f=math.max(14*p,.48*u)*fontScale()
    local t=st.theme
    local pad=.45*u
    local w=0
    for _,item in ipairs(items) do w=math.max(w,(#item.title*.55+5)*f) end
    if items.head then w=math.max(w,(#items.head*.62*.72+3)*f) end
    w=math.max(14*f,math.min(26*f,w))
    local y=pad
    font(c.head,"winGroup",f*.72,t.inkSoft); c.head:SetWordWrap(false); c.head:SetText(upper(items.head or "")); c.head:SetShown(items.head~=nil)
    if items.head then local hh=math.ceil(f*.72*1.6); Kit.anchor(c.head,c,pad+f*.6,y+f*.3,w-2*pad-f*.6,hh); y=y+f*.3+hh+f*.2 end
    for _,b in ipairs(c.secureRows) do b:Hide() end
    for _,b in ipairs(c.plainRows) do b:Hide() end
    local rows,si,pi={},0,0
    for _,item in ipairs(items) do
        local isSecure=item.target~=nil and not item.disabled
        if isSecure then si=si+1 else pi=pi+1 end
        local b=contextRow(c,isSecure,isSecure and si or pi)
        b.spec={title=item.title,description=item.description}
        b.run=not isSecure and not item.disabled and item.run or nil
        if isSecure then b.enabledClick=secure(b,item.target) end
        local rh=f*1.9
        Kit.anchor(b,c,pad,y,w-2*pad,rh); b:Show()
        b.hl.Place(0,0,w-2*pad,rh,f*.6); b.hl.SetShown(false)
        local art=item.icon and ART[item.icon]
        if art then b.icon:SetTexture(art.path); b.icon:SetTexCoord(0,art.u,0,art.v); b.icon:Show() else b.icon:Hide() end
        Kit.anchor(b.icon,b,f*.45,(rh-f*1.1)/2,f*1.1,f*1.1); Kit.tint(b.icon,fx(t,"fx2"),1)
        font(b.label,"winRow",f,t.ink,item.disabled and .55 or 1); b.label:SetText(item.title)
        Kit.anchor(b.label,b,f*2.1,(rh-f*1.4)/2,w-2*pad-f*2.6,f*1.4)
        b.key:SetText(""); b.keyPlate.SetShown(false); b.plate.SetShown(false)
        b:SetEnabled(not item.disabled)
        if not item.disabled then rows[#rows+1]=b end
        y=y+rh
    end
    y=y+pad
    c:SetSize(w,y)
    paintPanel(c,w,y,.55*u)
    c:ClearAllPoints()
    local corner=opener.cornerSide=="right" and "BOTTOMRIGHT" or "BOTTOMLEFT"
    c:SetPoint(corner,opener,opener.cornerSide=="right" and "TOPRIGHT" or "TOPLEFT",0,.25*u)
    c:Show()
    opener.open=true; UI.Paint(opener)
    st.list={frame=c,rows=rows,opener=opener,kind="context"}
    st.cursor=0; UI.Mark(rows[1])
    openKeys()
end
local function configure()
    if addon.ConfigurationUI and addon.ConfigurationUI.Open and addon.ConfigurationUI.Open() then addon.ConfigurationUI.Select("corners") end
end
local CONTEXT={
    bags={head="Bolsas e profissões",{title="Abrir a bolsa",icon="icon_i_ck_bag",run=function() UI.Bags() end},
        {title="Profissões",icon="icon_i_mm_prof",target="ProfessionMicroButton",description="Livro de profissões e receitas."},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    quests={head="Missões",{title="Abrir o registro de missões",icon="icon_i_ck_scroll",target="QuestLogMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    collections={head="Coleções",{title="Abrir as Coleções",icon="icon_i_ck_horse",target="CollectionsMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    achievements={head="Conquistas",{title="Abrir as Conquistas",icon="icon_i_mm_ach",target="AchievementMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
}
function UI.Bags()
    if st.settings.Read("bagEnabled") and addon.BagWindow.ClickBinding then addon.BagWindow.ClickBinding("OPENALLBAGS") end
end

-- Olho do Localizador de Grupos (.lfg-eye) ---------------------------------------------------------------------------
local function readLfg()
    if st.lfgOverride then return st.lfgOverride,{} end
    local modes={}
    local categories={}
    for _,name in ipairs({"LE_LFG_CATEGORY_LFD","LE_LFG_CATEGORY_RF","LE_LFG_CATEGORY_SCENARIO","LE_LFG_CATEGORY_LFR","LE_LFG_CATEGORY_FLEXRAID"}) do
        local value=rawget(_G,name); if type(value)=="number" then categories[#categories+1]=value end
    end
    local getMode=rawget(_G,"GetLFGMode")
    if type(getMode)=="function" then
        for _,category in ipairs(categories) do local mode=getMode(category); if type(mode)=="string" then modes[category]=mode end end
    end
    local inside,kind=false,nil
    if IsInInstance then inside,kind=IsInInstance() end
    return Corners.LfgState(modes,rawget(_G,"LE_LFG_CATEGORY_RF"),plain(inside)==true,plain(kind)),modes
end
local function queuedFor()
    local stats=rawget(_G,"GetLFGQueueStats")
    if type(stats)~="function" then return nil end
    for _,name in ipairs({"LE_LFG_CATEGORY_LFD","LE_LFG_CATEGORY_RF","LE_LFG_CATEGORY_SCENARIO"}) do
        local category=rawget(_G,name)
        if type(category)=="number" then
            -- Retornos de GetLFGQueueStats: hasData, …, averageWait (17º), …, myWait (16º? varia), queuedTime (18º).
            local values={stats(category)}
            if values[1] then return values[17],values[18] end
        end
    end
end
function UI.OpenEye(eye)
    local state=Corners.LFG[st.lfg]
    if not state then return end
    local items={head=state.title}
    if st.lfg=="queue" then
        local average,since=queuedFor()
        local now=GetTime()
        local waited=type(since)=="number" and now-since or (st.lfgSince and now-st.lfgSince) or 0
        local text="Na fila há "..Corners.Clock(waited)
        if type(average)=="number" and average>0 then text=text.." · estimado "..Corners.Clock(average) end
        items[#items+1]={title=text,disabled=true}
    end
    items[#items+1]={title=st.lfg=="raid" and "Abrir o Localizador de Raides" or "Abrir o Localizador de Grupos",icon="icon_i_mm_lfg",target="LFDMicroButton"}
    items[#items+1]={title=st.lfg=="queue" and "Sair da fila: no olho da Blizzard" or "Teleportar e sair: no olho da Blizzard",disabled=true}
    UI.OpenContext(eye,items)
end

-- Janela Sobre (.about) -----------------------------------------------------------------------------------------------
local ABOUT={site="gregson.com.br",game="Retail · Midnight",
    links={{"Portfólio","Projetos","https://gregson.com.br/portfolio"},{"Contato","Iniciar um projeto","https://gregson.com.br/contato"},
        {"GitHub","Downloads","https://github.com/ThiagoGregson/nerdwow_worldofwarcraft_addonLore"}},
    feats={"Diário","Diálogos e missões","Vendedor","Bolsa","Conversas","Cinemáticas"}}
UI.ABOUT=ABOUT
local function version()
    local read=C_AddOns and C_AddOns.GetAddOnMetadata or rawget(_G,"GetAddOnMetadata")
    local value=read and read("NerdWow","Version")
    return type(value)=="string" and value~="" and value or addon.Wow.Version()
end
local function buildAbout()
    if ui.about then return ui.about end
    local root=CreateFrame("Frame","NerdWowAbout",UIParent); root:Hide(); root:SetFrameStrata("DIALOG"); root:SetAllPoints(UIParent)
    table.insert(UISpecialFrames,"NerdWowAbout")
    local win=addon.Window.New(root,{Close=function() UI.ToggleAbout(false,true) end,Error=function(fault,stage)
        addon.DiagnosticAPI.Record("interface","about_failed",fault,{stage=stage}) end})
    local a={root=root,win=win,texts={}}
    local body=win.body
    local function text(key) local l=Kit.label(body,"OVERLAY"); a.texts[key]=l; return l end
    for _,key in ipairs({"kicker","brand","motto","addonName","addonNote","addonText","chips","metaVersion","metaGame","metaLang",
        "whoKicker","whoName","whoText","skills","ctaTitle","ctaText","l1","l2","l3","l1n","l2n","l3n"}) do text(key) end
    a.texts.foot=Kit.label(win.foot,"OVERLAY")
    a.crest=Kit.texture(body,"ARTWORK",0)
    a.cards={Kit.roundRect(body,"BACKGROUND",1,1),Kit.roundRect(body,"BACKGROUND",1,1),Kit.roundRect(body,"BACKGROUND",1,1)}
    a.links={}
    for index=1,3 do
        local b=CreateFrame("Button",nil,body); b:RegisterForClicks("LeftButtonUp")
        b.bg=Kit.roundRect(b,"BACKGROUND",0,1)
        b:SetScript("OnClick",function() a.url:SetText(ABOUT.links[index][3]); a.url:SetFocus(); a.url:HighlightText() end)
        a.links[index]=b
    end
    a.qr=Kit.texture(body,"ARTWORK",0); a.qrBg=Kit.texture(body,"BACKGROUND",2)
    local url=CreateFrame("EditBox",nil,body); url:SetAutoFocus(false); url.bg=Kit.roundRect(url,"BACKGROUND",0,1)
    url:SetScript("OnEditFocusGained",function(self) self:HighlightText() end)
    url:SetScript("OnTextChanged",function(self,user) if user then self:SetText(self.value or ABOUT.site); self:HighlightText() end end)
    url:SetScript("OnEscapePressed",function(self) self:ClearFocus(); UI.ToggleAbout(false,true) end)
    a.url=url
    ui.about=a
    return a
end
-- Leiaute da Sobre: duas colunas como .about-in (marca e addon | quem desenvolve, QR e links) e o aviso de fã no rodapé.
function UI.LayoutAbout()
    local a=ui.about
    if not a then return end
    local width,height=viewport()
    local t=st.theme
    local base=addon.WindowLayout.Window(width,height)
    local L={}
    for key,value in pairs(base) do L[key]=value end
    local sizes=addon.FontAPI.Scale(st.settings.Read("textSize"))
    for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,sizes.body) end
    local ts=Kit.Typesetter(function() return sizes end)
    local u=L.u
    local su,sp=units(width,height)
    local cu=math.max(su,17*sp)
    -- .about-in: cerca de 45cu de largura (861 px em 1920×1080 no mockup), nunca além da tela.
    L.width=math.min(width-2.8*su,math.max(26*u,45*cu))
    L.x=(width-L.width)/2
    local inner=L.width-2*L.rim
    local pad=L.pageSide
    local gap=.7*u
    local col=(inner-2*pad-gap)/2
    -- Mede as colunas para a altura da janela.
    local function block(key,value,role,w,hex,alpha)
        local l=a.texts[key]; ts.font(l,role,hex,alpha); local h=ts.text(l,value,role,w,1.35); return h
    end
    local tx=a.texts
    local v=version()
    local y1=0
    local crestH=2.4*u
    if t.crest then
        a.crest:SetTexture(t.crest); local c=t.crestCoords or {0,1,0,1}; a.crest:SetTexCoord(c[1],c[2],c[3],c[4]); a.crest:Show()
    else a.crest:Hide() end
    local function at(l,x,y) l:ClearAllPoints(); l:SetPoint("TOPLEFT",a.win.body,"TOPLEFT",x,-y) end
    -- Coluna 1: marca e cartão do addon.
    local cx=pad+crestH*1.6+.5*u
    block("kicker","Um projeto","winGroup",col-crestH*1.6,t.inkSoft); at(tx.kicker,cx,y1)
    local hk=tx.kicker:GetStringHeight()
    tx.brand:SetText(""); ts.font(tx.brand,"winTitle"); local hb=ts.text(tx.brand,t.glass and Kit.IridescentText(t,"Nerdistórias") or "|cff"..t.ink.."Nerdistórias|r","winTitle",col-crestH*1.6)
    at(tx.brand,cx,y1+hk+.1*u)
    local hm=block("motto","Para quem joga pela história.","winRowNote",col-crestH*1.6,t.inkSoft); at(tx.motto,cx,y1+hk+hb+.1*u)
    Kit.anchor(a.crest,a.win.body,pad,y1,crestH*1.5,crestH*1.5)
    y1=y1+math.max(crestH*1.5,hk+hb+hm)+gap
    local cardTop=y1
    local ci=.55*u
    local hn=block("addonName","|cff"..t.ink.."NerdWow|r  |cff"..t.glow.."v"..v.."|r","winCardTitle",col-2*ci); at(tx.addonName,pad+ci,y1+ci)
    local hn2=block("addonNote","Diário de eventos do personagem","winCardNote",col-2*ci,t.inkSoft); at(tx.addonNote,pad+ci,y1+ci+hn)
    local ht=block("addonText","Guarda os diálogos, as missões, as compras e as conversas da sua jornada e mostra tudo como um livro, no visual do seu tema.",
        "winRow",col-2*ci,t.ink); at(tx.addonText,pad+ci,y1+ci+hn+hn2+.3*u)
    local hc=block("chips",table.concat(ABOUT.feats," · "),"winRowNote",col-2*ci,fx(t,"fx1")); at(tx.chips,pad+ci,y1+ci+hn+hn2+ht+.5*u)
    local my=y1+ci+hn+hn2+ht+hc+.8*u
    local mw=(col-2*ci)/3
    local h1=block("metaVersion","|cff"..t.inkSoft.."Versão|r\n"..v,"winRowNote",mw,t.ink); at(tx.metaVersion,pad+ci,my)
    block("metaGame","|cff"..t.inkSoft.."Jogo|r\n"..ABOUT.game,"winRowNote",mw,t.ink); at(tx.metaGame,pad+ci+mw,my)
    block("metaLang","|cff"..t.inkSoft.."Idioma|r\nPortuguês (Brasil)","winRowNote",mw,t.ink); at(tx.metaLang,pad+ci+2*mw,my)
    y1=my+h1+ci
    a.cards[1].Place(pad,cardTop,col,y1-cardTop,.5*u,nil,a.win.body); a.cards[1].Color(t.cover1,.5,t.cover2,.6)
    -- Coluna 2: quem desenvolve, QR e links.
    local x2=pad+col+gap
    local y2=0
    local hw1=block("whoKicker","Desenvolvido por","winGroup",col-2*ci,t.inkSoft); at(tx.whoKicker,x2+ci,y2+ci)
    local hw2=block("whoName","|cff"..t.ink.."Gregson|r","winCardTitle",col-2*ci); at(tx.whoName,x2+ci,y2+ci+hw1)
    local hw3=block("whoText","Sites, sistemas e integrações sob medida, do planejamento à produção.","winRowNote",col-2*ci,t.inkSoft)
    at(tx.whoText,x2+ci,y2+ci+hw1+hw2)
    local hs=block("skills","Desenvolvimento personalizado · Integrações e APIs · Automação de processos · Addons e interfaces","winRowNote",col-2*ci,fx(t,"fx4"))
    at(tx.skills,x2+ci,y2+ci+hw1+hw2+hw3+.3*u)
    local whoH=ci+hw1+hw2+hw3+.3*u+hs+ci
    a.cards[2].Place(x2,y2,col,whoH,.5*u,nil,a.win.body); a.cards[2].Color(t.cover1,.5,t.cover2,.6)
    y2=y2+whoH+gap
    local ctaTop=y2
    local qs=math.min(col*.36,6*u)
    local qr=ART.qrPortfolio
    if qr then a.qr:SetTexture(qr.path,"CLAMP","CLAMP","NEAREST"); a.qr:SetTexCoord(0,qr.u,0,qr.v); a.qr:Show(); a.qrBg:Show()
    else a.qr:Hide(); a.qrBg:Hide() end
    Kit.anchor(a.qrBg,a.win.body,x2+ci,y2+ci,qs,qs); a.qrBg:SetColorTexture(1,1,1,1)
    Kit.anchor(a.qr,a.win.body,x2+ci,y2+ci,qs,qs)
    local gx=x2+ci+qs+.6*u
    local gw=col-(gx-x2)-ci
    local hq1=block("ctaTitle","|cff"..t.ink.."Conheça o portfólio|r","winCardTitle",gw); at(tx.ctaTitle,gx,y2+ci)
    local hq2=block("ctaText","O jogo não abre links: aponte a câmera do celular para o código ou copie o endereço com Ctrl+C.","winRowNote",gw,t.inkSoft)
    at(tx.ctaText,gx,y2+ci+hq1)
    local uh=sizes.winSearch*2
    Kit.anchor(a.url,a.win.body,gx,y2+ci+hq1+hq2+.3*u,gw,uh)
    a.url.bg.Place(0,0,gw,uh,.3*u); a.url.bg.Color("000000",.4)
    a.url:SetTextInsets(.4*u,.4*u,0,0); font(a.url,"winCode",sizes.winSearch,t.ink)
    a.url.value=a.url.value or ABOUT.site
    local ctaH=math.max(qs,hq1+hq2+.3*u+uh)+2*ci
    a.cards[3].Place(x2,ctaTop,col,ctaH,.5*u,nil,a.win.body); a.cards[3].Color(t.cover1,.5,t.cover2,.6)
    y2=y2+ctaH+gap
    local lw=(col-2*.3*u)/3
    for index,b in ipairs(a.links) do
        local link=ABOUT.links[index]
        local name,note=tx["l"..index],tx["l"..index.."n"]
        local lh=sizes.winRow*3
        Kit.anchor(b,a.win.body,x2+(index-1)*(lw+.3*u),y2,lw,lh)
        b.bg.Place(0,0,lw,lh,.35*u); b.bg.Color(t.glow,.12,t.glow,.06)
        ts.font(name,"winButton",t.ink); ts.text(name,link[1],"winButton",lw-.6*u); at(name,x2+(index-1)*(lw+.3*u)+.3*u,y2+.25*u)
        ts.font(note,"winRowNote",t.inkSoft); ts.text(note,link[2],"winRowNote",lw-.6*u); at(note,x2+(index-1)*(lw+.3*u)+.3*u,y2+.25*u+sizes.winButton*1.4)
    end
    y2=y2+sizes.winRow*3
    local bodyHeight=math.max(y1,y2)+gap
    local hf=block("foot","Projeto de fã, sem vínculo com a Blizzard Entertainment. World of Warcraft é marca registrada da Blizzard Entertainment, Inc.",
        "winRowNote",inner-2*pad,t.inkSoft,.85)
    -- Altura da janela: cabeçalho + corpo + rodapé (o aviso), dentro do espaço acima do HUD.
    local head=L.headTop+L.headBottom+math.max(L.crest,sizes.winTitle*1.4+sizes.winSubtitle*1.4)
    L.height=math.min(base.height,head+L.pageTop+bodyHeight+hf+L.footY*2+2*L.rim)
    local hud=base.hudTop or height
    L.top=math.max(.6*L.uo,1.6*L.uo+math.max(0,(hud-3.2*L.uo-L.height)/2))
    -- Com o botão Sobre num canto visível: a janela abre acima dele, alinhada à borda do canto (como o mockup).
    local opener=ui.buttons.about
    local corner=opener and opener:IsShown() and st.placed and st.placed[opener.cornerSide]
    if corner then
        local bottom=corner.top-.5*su
        L.height=math.min(L.height,bottom-1.6*L.uo)
        L.top=bottom-L.height
        L.x=opener.cornerSide=="right" and corner.left+corner.width-L.width or corner.left
        L.x=math.max(.6*L.uo,math.min(width-L.width-.6*L.uo,L.x))
    end
    local geometry=a.win.Render({layout=L,theme=t,sizes=sizes,type=ts,title="Sobre o NerdWow",subtitle="O addon, a marca e quem desenvolve",
        slotWidth=1,slotHeight=1,footHeight=hf+2*L.footY})
    a.win.body:SetClipsChildren(true)
    tx.foot:ClearAllPoints(); tx.foot:SetPoint("TOPLEFT",a.win.foot,"TOPLEFT",pad,-L.footY)
    a.geometry=geometry
    a.win.SetMotion(st.settings.Read("animations")~=false,true)
end
function UI.ToggleAbout(force,returnFocus)
    local a=buildAbout()
    local open=force
    if open==nil then open=not a.root:IsShown() end
    if open then
        UI.CloseList(false)
        st.theme=theme()
        a.root:Show(); a.win.Show()
        addon.FontAPI.Retry()
        local ok,fault=addon.DiagnosticAPI.Try(UI.LayoutAbout)
        if not ok then
            a.root:Hide()
            -- Fonte Noto Sans ainda carregando: tenta de novo em seguida (até cinco vezes).
            if tostring(fault):find("font_pending",1,true) and (st.aboutRetry or 0)<5 then
                st.aboutRetry=(st.aboutRetry or 0)+1
                C_Timer.After(.2,function() UI.ToggleAbout(true,returnFocus) end)
            else addon.DiagnosticAPI.Record("interface","corners_failed",fault,{stage="about_layout"}) end
            return
        end
        st.aboutRetry=0
        a.url.value=ABOUT.site; a.url:SetText(ABOUT.site); a.url:SetFocus(); a.url:HighlightText()
        if ui.buttons.about then ui.buttons.about.open=true; UI.Paint(ui.buttons.about) end
    else
        a.url:ClearFocus(); a.root:Hide()
        if ui.buttons.about then
            ui.buttons.about.open=false
            if returnFocus then st.focus=ui.buttons.about; st.focusAt=GetTime() end
            UI.Paint(ui.buttons.about)
        end
    end
end

-- Cantos ---------------------------------------------------------------------------------------------------------------
local function cornerButton(side,id)
    local key=side..":"..id
    local b=ui.buttons[key]
    if b then return b end
    local spec=Corners.Button(id)
    local name="NerdWowCorner_"..id
    local template="SecureActionButtonTemplate"
    if spec.kind=="menu" then template="SecureHandlerClickTemplate" end
    b=CreateFrame("Button",name,ui.corners[side],template)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b.spec=id; b.cornerSide=side
    decorate(b)
    if spec.kind=="click" then
        secure(b,spec.target)
        b:HookScript("OnClick",function(self,button) if button=="RightButton" then UI.OpenContext(self,CONTEXT[id]) end end)
    elseif spec.kind=="menu" then
        local m=buildMenu()
        b:SetFrameRef("menu",m)
        -- Clique esquerdo ou direito: abre e fecha o menu, também em combate (trecho seguro).
        b:SetAttribute("_onclick",[[ local m=self:GetFrameRef("menu"); if m:IsShown() then m:Hide() else m:Show() end ]])
    elseif spec.kind=="bags" then
        b:HookScript("OnClick",function(self,button)
            if button=="RightButton" then UI.OpenContext(self,CONTEXT.bags) elseif st.settings.Read("bagEnabled") then UI.Bags() end end)
    elseif spec.kind=="about" then
        b:HookScript("OnClick",function() UI.ToggleAbout(nil,false) end)
    end
    ui.buttons[key]=b
    if spec.kind=="menu" then ui.buttons.menu=b elseif spec.kind=="about" then ui.buttons.about=b end
    return b
end
local function eye()
    if ui.eye then return ui.eye end
    local b=CreateFrame("Button",nil,ui.corners.left)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b.eye=true; b.cornerSide="left"
    b.halo=Kit.texture(b,"BACKGROUND",0,"soft")
    b.rim=Kit.texture(b,"BORDER",0,"disk")
    b.orb=Kit.texture(b,"ARTWORK",0,"disk")
    b.pupil=Kit.texture(b,"ARTWORK",1,"disk")
    b.shine=Kit.texture(b,"OVERLAY",0,"disk")
    b.focusRing=Kit.ringRect(b,"OVERLAY",1,"ring9_1")
    b:SetScript("OnEnter",function(self) self.hover=true; UI.Tip(self) end)
    b:SetScript("OnLeave",function(self) self.hover=false; if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    b:SetScript("OnClick",function(self) UI.OpenEye(self) end)
    b:SetScript("OnUpdate",function(self,elapsed)
        self.clock=(self.clock or 0)+elapsed
        if st.lfg=="queue" and st.settings.Read("animations")~=false then
            local k=.5+.5*math.sin(self.clock*2.4); self.halo:SetAlpha(.35+.4*k)
            local dx=math.sin(self.clock*1.3)*self.size*.07
            Kit.anchor(self.pupil,self,self.size*.39+dx,self.size*.39,self.size*.22,self.size*.22)
        else self.halo:SetAlpha(.45) end
    end)
    ui.eye=b
    return b
end
local function paintEye(b,size)
    b.size=size
    local t=st.theme
    Kit.anchor(b.halo,b,-size*.25,-size*.25,size*1.5,size*1.5); Kit.tint(b.halo,"7dffa0",1); b.halo:SetBlendMode("ADD")
    Kit.anchor(b.rim,b,size*.12,size*.12,size*.76,size*.76); Kit.tint(b.rim,t.metal,1)
    Kit.anchor(b.orb,b,size*.19,size*.19,size*.62,size*.62); Kit.tint(b.orb,st.lfg=="queue" and "10a854" or "0b7a3d",1)
    Kit.anchor(b.pupil,b,size*.39,size*.39,size*.22,size*.22); Kit.tint(b.pupil,"033d1c",1)
    Kit.anchor(b.shine,b,size*.3,size*.27,size*.16,size*.11); Kit.tint(b.shine,"f2ffe0",.85)
    b.focusRing.Place(size*.08,size*.08,size*.84,size*.84,size*.42,math.max(1,size*.04)); b.focusRing.Color(t.glow,1)
    b.focusRing.SetShown(st.focus==b)
end
UI.PaintEye=paintEye

-- Refaz botões, ordem, posição, escala, opacidade e o olho. Só fora de combate; em combate fica pendente.
function UI.Apply()
    if not st.ready then return end
    if combat() then st.pending=true; return end
    st.pending=false
    st.theme=theme()
    local enabled=st.settings.Read("cornersEnabled")~=false
    local lists=Corners.Resolve(st.settings.Read)
    st.lists=lists
    st.lfg=readLfg()
    local width,height=viewport()
    local u=units(width,height)
    local preferences=st.settings.Get()
    local layout=st.pieces and st.pieces() or {}
    local general={scale=preferences.interfaceScale,alpha=preferences.pieceAlpha}
    for _,side in ipairs({"left","right"}) do
        local corner=ui.corners[side]
        local ids=lists[side]
        local extra=side=="left" and st.lfg~="off" and 1 or 0
        st.counts[side]=#ids+extra
        for key,b in pairs(ui.buttons) do if type(key)=="string" and key:sub(1,#side+1)==side..":" then b:Hide() end end
        local placed=addon.Pieces.Place(side=="left" and "cornerLeft" or "cornerRight",width,height,
            addon.FontAPI.Scale(preferences.textSize),layout,general)
        st.placed=st.placed or {}
        st.placed[side]=enabled and #ids+extra>0 and placed and placed.shown and placed or nil
        if not enabled or #ids+extra==0 or not placed or not placed.shown then corner:Hide()
        else
            local k=placed.scale
            corner:SetScale(k); corner:ClearAllPoints()
            corner:SetPoint("TOPLEFT",UIParent,"TOPLEFT",placed.left/k,-placed.top/k)
            local w,h=placed.base.width,placed.base.height
            corner:SetSize(w,h); corner:SetAlpha(placed.alpha)
            local btn,gap,pad=Corners.BUTTON*u,Corners.GAP*u,Corners.PAD*u
            paintPanel(corner,w,h,.9*u)
            corner.bg.Color(st.theme.cover1,math.max(.55,st.theme.cover1Alpha or 1),st.theme.cover2,math.max(.7,st.theme.cover2Alpha or 1))
            for index,id in ipairs(ids) do
                local b=cornerButton(side,id)
                b.size=btn; b.cornerSide=side
                local x=side=="left" and pad+(index-1)*(btn+gap) or w-pad-index*btn-(index-1)*gap
                Kit.anchor(b,corner,x,pad,btn,btn); b:Show(); UI.Paint(b)
                if Corners.Button(id).kind=="click" then secure(b,Corners.Button(id).target) end
            end
            if side=="left" then
                local e=eye()
                if extra==1 then
                    Kit.anchor(e,corner,pad+#ids*(btn+gap),pad,btn,btn); e:Show(); paintEye(e,btn)
                else e:Hide() end
            end
            corner:Show()
        end
    end
    if ui.menu then
        ui.menu:ClearAllPoints()
        local opener=ui.buttons.menu
        if opener and opener:IsShown() then
            local side=opener.cornerSide
            ui.menu:SetPoint(side=="right" and "BOTTOMRIGHT" or "BOTTOMLEFT",ui.corners[side],side=="right" and "TOPRIGHT" or "TOPLEFT",0,.3*u)
        else ui.menu:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",1.4*u,6*u) end
        UI.LayoutMenu()
    end
end
local function schedule()
    if st.queued then return end
    st.queued=true
    C_Timer.After(0,safe(function() st.queued=false; UI.Apply() end,"corners_apply"))
end
UI.Schedule=schedule

-- options: { Settings, Pieces = função da camada de posições do perfil }
function UI.Initialize(settings,options)
    options=options or {}
    st.settings,st.pieces=settings,options.Pieces
    -- Sem a API de botões seguros (cliente simulado ou restrito), os cantos não aparecem: nada de botão sem ação.
    if not rawget(_G,"CreateFrame") or not rawget(_G,"SecureHandlerWrapScript") or not rawget(_G,"SetOverrideBindingClick") then return end
    addon.ConfigurationBook.Hud=UI.HudTop
    local events=CreateFrame("Frame")
    for _,side in ipairs({"left","right"}) do
        local c=CreateFrame("Frame",side=="left" and "NerdWowCornerLeft" or "NerdWowCornerRight",UIParent)
        c:SetFrameStrata("MEDIUM"); c:Hide(); panel(c)
        ui.corners[side]=c
    end
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","UPDATE_BINDINGS",
        "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","LFG_UPDATE","LFG_QUEUE_STATUS_UPDATE","LFG_PROPOSAL_SUCCEEDED","GROUP_ROSTER_UPDATE",
        "ZONE_CHANGED_NEW_AREA","STORE_STATUS_CHANGED"}) do events:RegisterEvent(event) end
    events:SetScript("OnEvent",function(_,event)
        if event=="PLAYER_ENTERING_WORLD" then st.ready=true end
        if event=="PLAYER_REGEN_DISABLED" then
            st.combat=true
            -- Antes do bloqueio de combate: tira o teclado e os atalhos temporários; fecha o menu de contexto.
            if ui.keys then ClearOverrideBindings(ui.keys); ui.keys:EnableKeyboard(false); ui.keys:Hide() end
            if ui.ctx and ui.ctx:IsShown() then ui.ctx:Hide() end
            if ui.menu and ui.menu.search then ui.menu.search:ClearFocus(); ui.menu.search:EnableMouse(false) end
            return
        end
        if event=="PLAYER_REGEN_ENABLED" then
            st.combat=false
            if ui.menu and ui.menu.search then ui.menu.search:EnableMouse(true) end
            if st.list and st.list.frame==ui.menu and ui.menu:IsShown() then openKeys() end
        end
        if event=="LFG_UPDATE" or event=="LFG_QUEUE_STATUS_UPDATE" or event=="LFG_PROPOSAL_SUCCEEDED" or event=="GROUP_ROSTER_UPDATE" then
            local state=readLfg()
            if state=="queue" and st.lfg~="queue" then st.lfgSince=GetTime() end
            if state==st.lfg and event~="GROUP_ROSTER_UPDATE" then return end
        end
        schedule()
    end)
    -- Foco visível que volta ao botão: some sozinho depois de 3 s ou ao passar o mouse em outro lugar.
    events:SetScript("OnUpdate",function()
        if st.focus and st.focusAt and GetTime()-st.focusAt>3 then local f=st.focus; st.focus=nil; if f.size then if f.eye then paintEye(f,f.size) else UI.Paint(f) end end end
    end)
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key:match("^corner") or key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha"
                or key=="pieces" or key=="profile" or key=="bagEnabled" then schedule(); return end
        end
    end)
end
-- Inspeção (autoteste e testes).
function UI.Surface()
    local result={left=ui.corners.left,right=ui.corners.right,lists=st.lists,lfg=st.lfg,pending=st.pending,menu=ui.menu,context=ui.ctx,
        about=ui.about and ui.about.root,aboutWindow=ui.about and ui.about.win,url=ui.about and ui.about.url,eye=ui.eye,
        list=st.list and st.list.kind,cursor=st.cursor,focus=st.focus and (st.focus.spec or (st.focus.eye and "lfg")) or nil,
        theme=st.theme and st.theme.key,buttons={}}
    for key,b in pairs(ui.buttons) do if type(key)=="string" and key:find(":",1,true) and b:IsShown() then result.buttons[b.spec]=b end end
    return result
end
function UI.Key(key) if ui.keys and ui.keys:GetScript("OnKeyDown") then ui.keys:GetScript("OnKeyDown")(ui.keys,key) end end
function UI.Query(text) if ui.menu then ui.menu.search:SetText(text); st.query=text; UI.LayoutMenu() end end
function UI.OpenMenu() if ui.menu and not combat() then ui.menu:Show() end end
-- Menu de contexto de um botão visível (autoteste): o mesmo do clique direito, sem passar pelo OnClick seguro.
function UI.Context(id)
    for key,b in pairs(ui.buttons) do
        if type(key)=="string" and b.spec==id and b:IsShown() and CONTEXT[id] then UI.OpenContext(b,CONTEXT[id]); return true end
    end
    return false
end
-- Autoteste e testes: força um estado do olho (nil volta aos dados reais) e refaz os cantos.
function UI.SetLfgForTest(state) st.lfgOverride=state; if state=="queue" then st.lfgSince=GetTime()-125 end; UI.Apply() end
