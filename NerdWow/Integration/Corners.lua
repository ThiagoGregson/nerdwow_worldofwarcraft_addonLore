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

-- Retângulo de um frame em unidades do UIParent, origem no canto superior esquerdo (left, top, width, height).
local function frameRect(frame,height)
    if not frame or not frame.GetLeft then return nil end
    local left,top,right,bottom=plain(frame:GetLeft()),plain(frame:GetTop()),plain(frame:GetRight()),plain(frame:GetBottom())
    local scale,parent=plain(frame:GetEffectiveScale()),plain(UIParent:GetEffectiveScale())
    for _,v in ipairs({left,top,right,bottom,scale,parent}) do if type(v)~="number" or v~=v then return nil end end
    if parent<=0 or right<=left or top<=bottom then return nil end
    local k=scale/parent
    return {left=left*k,top=height-top*k,width=(right-left)*k,height=(top-bottom)*k}
end

-- Chat da Blizzard (0.23.1): mensagens, caixa de digitação e abas. O jogador move e redimensiona o chat no Modo de
-- Edição: a posição é lida a cada leiaute. A caixa de digitação conta mesmo escondida (aparece ao digitar).
UI.CHAT={"ChatFrame1","ChatFrame1EditBox","GeneralDockManager"}
function UI.ChatRects(width,height)
    local result={}
    for _,name in ipairs(UI.CHAT) do
        local frame=rawget(_G,name)
        local shown=frame and frame.IsShown and (frame:IsShown() or name=="ChatFrame1EditBox")
        local rect=shown and frameRect(frame,height)
        if rect then rect.name=name; result[#result+1]=rect end
    end
    return result
end
-- Barras da base (o mesmo HUD do livro) como retângulos: um canto deslocado não as cobre.
local HUD={"NerdWowActionBars","NerdWowPetBar","NerdWowPlayerFrame","NerdWowTargetFrame","MainActionBar","MainMenuBar","MultiBarBottomLeft","MultiBarBottomRight","StanceBar","PetActionBar","PossessActionBar",
    "MainStatusTrackingBarContainer","SecondaryStatusTrackingBarContainer","StatusTrackingBarManager"}
local function hudRects(height)
    local result={}
    for _,name in ipairs(HUD) do
        local frame=rawget(_G,name)
        if frame and frame.IsVisible and frame:IsVisible() then local rect=frameRect(frame,height); if rect then result[#result+1]=rect end end
    end
    return result
end
-- Obstáculos de um canto ou menu: chat e barras da base, mais `extra` (o próprio canto, para os menus).
local function obstacles(width,height,extra)
    local list=UI.ChatRects(width,height)
    for _,rect in ipairs(hudRects(height)) do list[#list+1]=rect end
    for _,rect in ipairs(extra or {}) do list[#list+1]=rect end
    return list
end

-- Lugar de um menu ou janela w×h aberto a partir de `opener` (botão ou canto, retângulo de UIParent): acima do canto,
-- como o mockup; se ali cobrir o chat ou as barras, para o lado livre (Corners.PopupCandidates e Corners.Pick).
local function popupRect(w,h,opener,side,corner)
    local width,height=viewport()
    local u=units(width,height)
    local chat=Corners.Union(UI.ChatRects(width,height))
    local extra=corner and {corner} or nil
    local candidates=Corners.PopupCandidates(w,h,opener,side,chat,.3*u)
    local blockers=obstacles(width,height,extra)
    local screen={width=width,height=height}
    local best,idx,cost=Corners.Pick(candidates,blockers,screen,.6*u)
    if cost==0 or not chat then return best,idx,cost end
    -- A bandeja alta ocupa a base ao lado do chat. Tentar também as bordas
    -- livres acima e ao lado de cada obstáculo, antes de aceitar sobreposição.
    Corners.AddPopupGaps(candidates,blockers,w,h,.3*u)
    return Corners.Pick(candidates,blockers,screen,.6*u,chat)
end
UI.PopupRect=popupRect

-- Peças -------------------------------------------------------------------------------------------------------------
-- Lugar padrão: .corner--left/right do mockup, 1,4u da borda e 31/34,4u da base. O canto direito sobe acima da barra de
-- micro menu e bolsas da Blizzard (MicroButtonAndBagsBar) quando ela está visível e no caminho. 0.23.1: se o chat da
-- Blizzard estiver no caminho, o canto vai para o lado do chat, na mesma linha, ou para cima dele (Corners.Pick).
local function blizzardBottomRight(height)
    local bar=rawget(_G,"MicroButtonAndBagsBar")
    if not bar or not bar.IsShown or not bar:IsShown() then return nil end
    local top=plain(bar:GetTop()); local scale=plain(bar:GetEffectiveScale()); local parent=plain(UIParent:GetEffectiveScale())
    if type(top)~="number" or type(scale)~="number" or type(parent)~="number" or parent<=0 then return nil end
    return height-top*scale/parent
end
-- 0.59.2: espaço de referência do autoteste também embaixo. Nas referências aprovadas (uiScale 0,64, 3440×1440) a base do
-- canto direito fica a 1322 px de 1440, ou seja, 3,43u acima da borda de baixo (a barra de micro menu e bolsas da
-- Blizzard daquele Modo de Edição). Na 0.59.1 a barra do jogador estava 5 px mais baixa: o canto desceu e as janelas da
-- conta, que vão até ele (AccountItems.Area), cresceram 4 px. Com a camada do autoteste ligada o canto usa esta base
-- fixa; no uso normal continua acima da barra real. O topo real da barra fica registrado no relatório (run.hudBar).
Corners.REFERENCE_RIGHT_BOTTOM=3.43
local function bounds(side)
    return function(width,height)
        local u=units(width,height)
        local w,h=Corners.Size(st.counts[side])
        w,h=w*u,h*u
        local bottom=height-31/34.4*u
        local dock=addon.StatusBarsUI and addon.StatusBarsUI.Dock()
        if dock then bottom=dock.top
        elseif side=="right" then
            if addon.Window and addon.Window.TestLayerOn and addon.Window.TestLayerOn() then
                bottom=height-Corners.REFERENCE_RIGHT_BOTTOM*u
            else
                local bar=blizzardBottomRight(height)
                if bar and bar<bottom then bottom=bar-.3*u end
            end
        end
        local left=side=="left" and 1.4*u or width-1.4*u-w
        local base={left=left,top=bottom-h,width=w,height=h}
        -- As janelas do jogador e do alvo crescem com o texto e podem chegar ao canto: ele sobe para o lado livre acima.
        for _,ui in ipairs(addon.UnitFrame and addon.UnitFrame.list or {}) do
            local own=ui.Bounds()
            if own and base.left<own.left+own.width and base.left+w>own.left
                and base.top<own.top+own.height and base.top+h>own.top then base.top=own.top-.3*u-h end
        end
        if dock or (addon.StatusBarsUI and addon.StatusBarsUI.ReferenceCorners()) then return base end
        local chat=Corners.Union(UI.ChatRects(width,height))
        if not chat then return base end
        local rect=Corners.Pick(Corners.CornerCandidates(base,side,chat,.6*u),obstacles(width,height),{width=width,height=height},.6*u)
        return {left=rect.left,top=rect.top,width=w,height=h}
    end
end
local function dockArea(width,height)
    local dock=addon.StatusBarsUI and addon.StatusBarsUI.Dock()
    return dock and {left=0,top=0,right=width,bottom=dock.top} or nil
end
addon.Pieces.Register({id="cornerLeft",title="Canto esquerdo",chapter="corners",anchor="BOTTOMLEFT",bounds=bounds("left"),
    area=dockArea,pair="cornerRight",mirror=true,hideable=true})
addon.Pieces.Register({id="cornerRight",title="Canto direito",chapter="corners",anchor="BOTTOMRIGHT",bounds=bounds("right"),
    area=dockArea,pair="cornerLeft",mirror=true,hideable=true})

-- Topo do HUD (Configurações acima dele): o mais alto entre as barras da Blizzard da base que cruzam a coluna central.
function UI.HudTop(width,height)
    local parent=plain(UIParent:GetEffectiveScale())
    if type(parent)~="number" or parent<=0 then return nil end
    local dock=addon.StatusBarsUI and addon.StatusBarsUI.Dock()
    local best=dock and dock.top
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
-- 0.55.0: o tamanho passa pelo piso físico (FontAPI.Floor) e devolve o tamanho aplicado (quem mede a caixa usa ele).
local SMALL=addon.Typography.STEPS.small
local function font(object,role,size,hex,alpha)
    size=addon.FontAPI.Floor(object,size)
    addon.FontAPI.Apply(object,role,size)
    object:SetShadowOffset(0,0)
    if hex then Kit.ink(object,hex,alpha) end
    return size
end
local function fx(t,name) return t[name] or t.glow end
-- Ícone dentro do texto (|T…|t), na altura da linha e tingido: as setas do rodapé no lugar de "↑ ↓", que a Noto Sans não tem.
local function inline(name,hex)
    local art=ART[name]
    if not art then return "" end
    local r,g,b=Kit.rgb(hex)
    return string.format("|T%s:0:0:0:0:%d:%d:0:%d:0:%d:%d:%d:%d|t",art.path,art.w,art.h,math.floor(art.w*art.u+.5),math.floor(art.h*art.v+.5),
        math.floor(r*255+.5),math.floor(g*255+.5),math.floor(b*255+.5))
end
local function hint()
    local t=st.theme
    if not t then return Corners.Hint() end
    return Corners.Hint(inline("arrowUp",t.ink).." "..inline("arrowDown",t.ink),function(key) return "|cff"..t.ink..key.."|r" end)
end
UI.Hint=hint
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
    -- Seta de menu (.slot.has-menu .menu-tip): triângulo de .2·btn no canto de cima, do lado de fora; vira com o menu aberto.
    button.tip=Kit.texture(button,"OVERLAY",2,"menuTip")
    button:SetScript("OnEnter",function(self) self.hover=true; UI.Paint(self); UI.Tip(self) end)
    button:SetScript("OnLeave",function(self) self.hover=false; UI.Paint(self); if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
end
function UI.ChatCount()
    for _,b in pairs(ui.buttons) do
        if b.unread then
            local total=addon.ChatUI.Unread()
            if b.lastUnread~=total then
                b.unread:SetText(total>0 and tostring(total) or "")
                b.lastUnread=total
            end
        end
    end
end
function UI.Paint(button)
    if button.unread then
        font(button.unread,"winBadge",button.size*.36,"ffdc83")
        button.unread:SetShadowOffset(1,-1)
        UI.ChatCount()
    end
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
    if button.tip then
        local tip,inset=.2*size,.07*size
        Kit.anchor(button.tip,button,button.cornerSide=="right" and inset or size-inset-tip,inset,tip,tip)
        Kit.tint(button.tip,t.metalHi or t.metal,.9); button.tip:SetRotation(button.open and math.pi or 0)
        button.tip:SetShown(button.hasMenu==true)
    end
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
    if button.spec=="collections" or button.spec=="quests" then
        button:SetAttribute("type2",frame and "click" or nil); button:SetAttribute("clickbutton2",frame)
        return frame~=nil
    end
    if frame then button:SetAttribute("type1","click"); button:SetAttribute("clickbutton",frame)
    else button:SetAttribute("type1",nil); button:SetAttribute("clickbutton",nil) end
    button.target=frame and target or nil
    -- Depois do clique seguro (gancho inseguro, sem tocar na ação): o sentinela observa a abertura.
    if not button.watched then
        button.watched=true
        button:HookScript("PostClick",addon.Performance.Wrap("Corners.PostClick",function(self,mouse)
            if mouse=="LeftButton" and self.target and addon.SentinelAPI and addon.SentinelAPI.CornerOpened then addon.SentinelAPI.CornerOpened(self.target) end
        end))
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
local function menuScroll(m,value)
    if combat() or not m.scrollMax then return end
    local offset=math.max(0,math.min(m.scrollMax,value))
    m.scroll:SetVerticalScroll(offset)
    if m.scrollMax>0 then
        local height=m.scroll:GetHeight()
        local thumb=height*height/(height+m.scrollMax)
        Kit.anchor(m.scrollThumb,m,m:GetWidth()-m.scrollPad*.65,m.scrollTop+(height-thumb)*offset/m.scrollMax,m.scrollPad*.3,thumb)
    end
end
-- Lista aberta: { frame, rows (na ordem visível), opener, foot (FontString), kind = "menu" | "context" }.
function UI.Mark(target,reveal)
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
        else list.foot:SetText(hint()) end
    end
    if reveal and target and list.kind=="menu" and (list.frame.scrollMax or 0)>0 then
        local m=list.frame
        local offset=m.scroll:GetVerticalScroll()
        if st.cursor==1 then menuScroll(m,0)
        elseif target.menuTop<offset then menuScroll(m,target.menuTop)
        elseif target.menuTop+target:GetHeight()>offset+m.scroll:GetHeight() then
            menuScroll(m,target.menuTop+target:GetHeight()-m.scroll:GetHeight())
        end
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
    UI.Mark(list.rows[index],true)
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
            elseif b and b.run and b.closeFirst then UI.HandOff(); safe(b.run,"corners_row")()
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
    frame.fade=Kit.texture(frame,"BORDER",2,"ramp")
    frame.fade:SetAllPoints(frame.top)
end
local function paintPanel(frame,w,h,r)
    local t=st.theme
    frame.bg.Place(0,0,w,h,r); frame.bg.Color(t.cover1,math.max(.86,t.cover1Alpha or 1),t.cover2,math.max(.92,t.cover2Alpha or 1))
    frame.rim.Place(0,0,w,h,r,math.max(1,r*.08)); frame.rim.Color(t.metal,.6)
    Kit.anchor(frame.top,frame,r,0,w-2*r,math.max(1,r*.06))
    -- A rampa branca do livro decresce da esquerda para a direita. Só passam escalares pela API nativa.
    local alpha=t.glass and .9 or .6
    Kit.tint(frame.top,t.glass and t.fx3 or t.metal,alpha)
    Kit.tint(frame.fade,t.glass and t.fx1 or t.metalHi or t.metal,alpha)
end

-- Continuação do aro sobre a faixa. A peça movida pelo perfil só ganha pé enquanto tocar o contorno.
local function paintFoot(frame,placed,w,h)
    local dock=addon.StatusBarsUI and addon.StatusBarsUI.Dock()
    local touching=dock and math.abs(placed.top+placed.height-dock.top)<1 and placed.left>=dock.left-1
        and placed.left+placed.width<=dock.right+1
    if not touching then
        for _,part in ipairs(frame.footStroke or {}) do part:Hide() end
        return
    end
    local depth=dock.foot/placed.scale
    local radius=math.min(depth*2,w*.13)
    local color=st.theme.metalHi or st.theme.metal
    local r,g,b=Kit.rgb(color)
    frame.footStroke=frame.footStroke or {}
    local function stroke(index,x1,y1,x2,y2)
        local object=frame.footStroke[index] or frame:CreateLine(nil,"OVERLAY")
        frame.footStroke[index]=object
        object:SetStartPoint("TOPLEFT",frame,x1,-y1)
        object:SetEndPoint("TOPLEFT",frame,x2,-y2)
        object:SetThickness(math.max(1,dock.seam/placed.scale))
        object:SetColorTexture(r,g,b,.88)
        object:Show()
    end
    local x,y=0,h-depth
    for i=1,6 do
        local angle=i*math.pi/12
        local nx,ny=radius*(1-math.cos(angle)),h-depth+2*depth*math.sin(angle)
        stroke(i,x,y,nx,ny); stroke(6+i,w-x,y,w-nx,ny)
        x,y=nx,ny
    end
    stroke(13,radius,h+depth,w-radius,h+depth)
end

-- Menu do jogo (.micro) -----------------------------------------------------------------------------------------------
local function available(spec)
    if spec.keyOnly then return true end
    if st.menuFixture and spec.target then return true end
    if spec.action=="book" then return addon.ConfigurationUI~=nil and addon.ConfigurationUI.Toggle~=nil end
    if spec.action=="qlog" then return not combat() and addon.QuestWindow~=nil end
    if spec.action=="mounts" then return not combat() and addon.CollectionsUI~=nil end
    if spec.action=="economy" then return not combat() and addon.EconomyUI~=nil end
    -- 0.58.0: janelas do NerdWow. A aba Bolsas abre também em combate (casas seguras feitas antes); as outras, fora dele.
    if spec.action=="bags" then return addon.BagsWindowUI~=nil end
    if spec.action=="items" or spec.action=="profs" then return not combat() and addon.BagsWindowUI~=nil end
    if spec.action=="organizer" then return not combat() and addon.BankOrganizerWindow~=nil end
    if spec.action=="history" then return addon.NotificationsUI~=nil and addon.NotificationsUI.ToggleHistory~=nil end
    if spec.action=="about" then return not combat() end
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
    m.scroll=CreateFrame("ScrollFrame",nil,m)
    m.content=CreateFrame("Frame",nil,m.scroll); m.scroll:SetScrollChild(m.content)
    m.scroll:EnableMouseWheel(true)
    m.scroll:SetScript("OnMouseWheel",function(_,delta) menuScroll(m,m.scroll:GetVerticalScroll()-delta*(m.scrollStep or 1)) end)
    m.scrollThumb=Kit.texture(m,"ARTWORK",0)
    m.groups={}
    m.empty=m.content:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.empty:SetText("Nada encontrado no menu.")
    m.foot=m:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.foot:SetJustifyH("LEFT"); m.foot:SetWordWrap(true)
    m.footBg=Kit.roundRect(m,"BACKGROUND",1,1)
    m:SetScript("OnShow",function() if not st.list or st.list.frame~=m then UI.AttachMenu() end end)
    m:SetScript("OnHide",function() if st.list and st.list.frame==m then UI.CloseList(false) end end)
    ui.menu=m
    -- Uma linha por item do catálogo (segura quando abre uma janela da Blizzard), criada uma vez, fora de combate.
    for index,spec in ipairs(Corners.MICRO) do
        local b=row(m.content,not spec.keyOnly and not spec.action,index)
        b.spec=spec
        if spec.action=="book" then
            -- 0.25.0: abre ou fecha o livro de Configurações (frame comum, a mesma regra de /nerdwow config, também em
            -- combate). Em combate o menu (protegido) não pode ser escondido pelo addon e continua aberto.
            -- 0.59.1: como Sobre e as outras janelas, fora de combate o menu fecha antes e o livro fica com o foco (o
            -- teclado dele); o contorno não volta ao botão Menu. Vale para o clique e para o Enter (closeFirst).
            b.closeFirst=true
            b.run=function() addon.ConfigurationUI.Toggle() end
            b:SetScript("OnClick",function(self)
                if not combat() then UI.HandOff() end
                safe(self.run,"corners_row")()
            end)
        elseif spec.action=="qlog" then
            b.run=function() if not combat() then addon.QuestWindow.Toggle() end end
        elseif spec.action=="mounts" then
            b.run=function() if not combat() then addon.CollectionsUI.Toggle() end end
        elseif spec.action=="bags" then
            b.run=function() addon.BagsWindowUI.Toggle(true,"bags") end
        elseif spec.action=="items" then
            b.run=function() if not combat() then addon.BagsWindowUI.Toggle(true,"items") end end
        elseif spec.action=="profs" then
            b.run=function() if not combat() then addon.BagsWindowUI.Toggle(true,"professions") end end
        elseif spec.action=="organizer" then
            b.run=function() if not combat() then addon.BankOrganizerWindow.Toggle(true) end end
        elseif spec.action=="history" then
            b.run=function() addon.NotificationsUI.ToggleHistory(true) end
        elseif spec.action=="about" then
            -- Como Personagens e economia: o menu fecha antes, e o Sobre fica com o foco.
            b.closeFirst=true
            b.run=function() if not combat() then UI.ToggleAbout(true,false) end end
            b:SetScript("OnClick",function(self)
                if combat() then return end
                UI.HandOff()
                safe(self.run,"corners_row")()
            end)
        elseif spec.action=="economy" then
            b.run=function() if not combat() then addon.EconomyUI.Toggle() end end
            b:SetScript("OnClick",function(self)
                if combat() then return end
                UI.HandOff()
                safe(self.run,"corners_row")()
            end)
        end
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
    local design=math.max(15*p,.52*u)
    -- 0.55.0: o corpo passa pelo piso físico e a largura acompanha o texto (Tamanho do texto acima de 100% ou piso numa
    -- tela pequena): a caixa cresce, o texto nunca encolhe.
    local f=addon.FontAPI.Floor(m,design*fontScale())
    local t=st.theme
    local w=19*cu*math.max(1,f/design)
    local pad=.62*u
    local y=pad
    -- Busca.
    local sh=f*2.1
    Kit.anchor(m.search,m,pad,y,w-2*pad,sh)
    m.search.bg.Place(0,0,w-2*pad,sh,f*.8); m.search.bg.Color("000000",.36)
    Kit.anchor(m.search.icon,m.search,f*.75,(sh-f)/2,f,f); Kit.tint(m.search.icon,t.inkSoft,1)
    m.search:SetTextInsets(f*2.3,f*.75,0,0); font(m.search,"winSearch",f,t.ink)
    m.search.hint.nerdHint=true; font(m.search.hint,"winSearch",f,addon.DialogueThemes.HintInk(t),1); m.search.hint:ClearAllPoints(); m.search.hint:SetPoint("LEFT",m.search,"LEFT",f*2.3,0)
    local rowsTop=y+sh+.3*cu
    y=0
    -- Linhas.
    local list=Corners.MenuList(st.query,available)
    local shown={}
    m.order={}
    local groupIndex=0
    for _,entry in ipairs(list) do
        if entry.kind=="group" then
            groupIndex=groupIndex+1
            local g=m.groups[groupIndex]
            if not g then g=m.content:CreateFontString(nil,"OVERLAY","GameFontNormal"); m.groups[groupIndex]=g end
            -- 0.55.0: grupo no degrau nota da escala (antes .72 do corpo: 12,2 px em 85%), nunca abaixo do piso.
            local gs=font(g,"winGroup",f*SMALL,t.inkSoft); g:SetWordWrap(false); g:SetText(upper(entry.title)); g:Show()
            local gh=math.ceil(gs*1.6)
            Kit.anchor(g,m.content,f*.8,y+f*.5,w-2*pad-f*.8,gh)
            y=y+f*.5+gh
        else
            local b=ui.menuRows[entry.spec.id]
            local rh=f*1.95
            Kit.anchor(b,m.content,0,y,w-2*pad,rh); b.menuTop=y; b:Show(); shown[b]=true
            b.hl.Place(0,0,w-2*pad,rh,f*.7); b.hl.SetShown(false)
            local art=ART[b.spec.icon]
            if art then b.icon:SetTexture(art.path); b.icon:SetTexCoord(0,art.u,0,art.v); b.icon:Show() else b.icon:Hide() end
            local ps=f*1.55
            b.plate.Place(f*.3,(rh-ps)/2,ps,ps,ps*.28); b.plate.Stops({{0,Kit.mix(t.metal,.22,"0e0a18"),1},{1,"05030a",1}})
            Kit.anchor(b.icon,b,f*.3+ps*.18,(rh-ps)/2+ps*.18,ps*.64,ps*.64); Kit.tint(b.icon,fx(t,"fx2"),1)
            local key=Corners.Key(b.spec.binding,GetBindingKey)
            local ks=font(b.key,"winBadge",f*SMALL,t.inkSoft); Kit.anchor(b.key,b,0,0,100000,ks*1.3); b.key:SetText(key or "")
            local kw=0
            if key then
                kw=b.key:GetUnboundedStringWidth() or 0
                -- Menu escondido (primeira abertura em combate): o cliente pode medir 0; estima pela contagem de letras.
                if kw<=0 then kw=(#key*.66+.4)*ks end
                kw=math.ceil(kw)+2
            end
            local kh=math.max(f*1.1,ks*1.3)
            Kit.anchor(b.key,b,w-2*pad-f*.75-kw,(rh-kh)/2,kw,math.ceil(kh))
            b.keyPlate.SetShown(key~=nil)
            if key then b.keyPlate.Place(w-2*pad-f*.95-kw,(rh-kh*1.14)/2,kw+f*.4,kh*1.14,f*.25); b.keyPlate.Color("ffffff",.1,"ffffff",.06) end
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
    if #m.order==0 then local es=font(m.empty,"winRowNote",f*SMALL,t.inkSoft); Kit.anchor(m.empty,m.content,f*.8,y+f*.4,w-2*pad,es*1.6); y=y+f*.8+es*1.6 end
    local contentHeight=y
    -- Rodapé.
    y=rowsTop+contentHeight+.3*cu
    -- Altura do rodapé: a da maior descrição (o texto muda ao marcar uma linha), nunca menos que a dica.
    local fs=font(m.foot,"winRowNote",f*SMALL,t.inkSoft)
    local fw=w-2*pad-f*1.5
    Kit.anchor(m.foot,m,pad+f*.75,y+f*.45,fw,100000)
    local tallest=0
    for _,spec in ipairs(Corners.MICRO) do
        m.foot:SetText(spec.title.." — "..spec.description); tallest=math.max(tallest,m.foot:GetStringHeight() or 0)
    end
    m.foot:SetText(hint()); tallest=math.max(tallest,m.foot:GetStringHeight() or 0)
    if tallest<=0 then tallest=3*fs*1.4 end
    local fh=math.ceil(tallest+fs*.5)+f*.9
    -- A fonte e as linhas conservam as medidas. Se a lista não couber na tela, o corpo rola entre a busca e o rodapé.
    local visibleHeight=math.min(contentHeight,math.max(f*1.95,height-1.2*u-rowsTop-.3*cu-fh-pad))
    m.scrollTop,m.scrollPad,m.scrollStep=rowsTop,pad,f*1.95*3
    m.scrollMax=math.max(0,contentHeight-visibleHeight)
    Kit.anchor(m.scroll,m,pad,rowsTop,w-2*pad,visibleHeight)
    m.content:SetSize(w-2*pad,contentHeight)
    m.scroll:UpdateScrollChildRect()
    y=rowsTop+visibleHeight+.3*cu
    m.footBg.Place(pad,y,w-2*pad,fh,f*.7,nil,m); m.footBg.Color("000000",.28)
    Kit.anchor(m.foot,m,pad+f*.75,y+f*.45,fw,fh-f*.9+fs*.35)
    y=y+fh+pad
    m:SetSize(w,y)
    m.scrollThumb:SetShown(m.scrollMax>0); Kit.tint(m.scrollThumb,t.metal,.8)
    menuScroll(m,0)
    paintPanel(m,w,y,.8*u)
    -- Lugar: calculado com a altura do menu inteiro (sem busca) e preso pela base; a busca encolhe o menu para baixo.
    if st.query=="" or not m.fullHeight then m.fullHeight=y end
    local opener=ui.buttons.menu
    local side=opener and opener:IsShown() and opener.cornerSide or "left"
    local corner=opener and opener:IsShown() and st.placed and st.placed[side] or nil
    local rect=popupRect(w,m.fullHeight,corner or {left=1.4*u,top=height-6*u,width=0,height=0},side,corner)
    m:ClearAllPoints(); m:SetPoint("BOTTOMLEFT",UIParent,"TOPLEFT",rect.left,-(rect.top+m.fullHeight))
    m.placed=rect.side
    if st.list and st.list.frame==m then
        st.list.rows={}
        for _,id in ipairs(m.order) do st.list.rows[#st.list.rows+1]=ui.menuRows[id] end
        local first=st.query~="" and st.list.rows[1] or nil
        st.cursor=0; UI.Mark(first)
    else m.foot:SetText(hint()) end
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
    local f=addon.FontAPI.Floor(c,math.max(14*p,.48*u)*fontScale())
    local t=st.theme
    local pad=.45*u
    local w=0
    for _,item in ipairs(items) do w=math.max(w,(#item.title*.55+5)*f) end
    -- Cabeçalho em versalete: largura pelo tamanho aplicado (piso incluído), mais as margens.
    local hsize=addon.FontAPI.Floor(c,f*SMALL)
    if items.head then w=math.max(w,#items.head*.62*hsize+2*pad+f*1.6) end
    w=math.max(14*f,math.min(26*f,w))
    local y=pad
    -- 0.55.0: cabeçalho no degrau nota (antes .72 do corpo: 11,4 px em 85%), nunca abaixo do piso.
    local hs=font(c.head,"winGroup",f*SMALL,t.inkSoft); c.head:SetWordWrap(false); c.head:SetText(upper(items.head or "")); c.head:SetShown(items.head~=nil)
    if items.head then local hh=math.ceil(hs*1.6); Kit.anchor(c.head,c,pad+f*.6,y+f*.3,w-2*pad-f*.6,hh); y=y+f*.3+hh+f*.2 end
    for _,b in ipairs(c.secureRows) do b:Hide() end
    for _,b in ipairs(c.plainRows) do b:Hide() end
    local rows,si,pi,live={},0,0,{}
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
        -- Linha informativa (tempos do olho): texto pleno, sem ícone nem clique; "live" a reescreve com o menu aberto.
        font(b.label,"winRow",f,t.ink,item.disabled and not item.info and .55 or (item.info and .85) or 1); b.label:SetText(item.title)
        if item.live then live[#live+1]={label=b.label,read=item.live} end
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
    -- Acima do botão, alinhado ao lado do canto; se cobrir o chat ou as barras, para o lado livre.
    local corner=st.placed and st.placed[opener.cornerSide] or nil
    local anchor=frameRect(opener,height) or corner or {left=0,top=height,width=0,height=0}
    local rect=popupRect(w,y,anchor,opener.cornerSide,corner)
    c:SetPoint("TOPLEFT",UIParent,"TOPLEFT",rect.left,-rect.top)
    c.placed=rect.side
    c:Show()
    opener.open=true; UI.Paint(opener)
    st.list={frame=c,rows=rows,opener=opener,kind="context",live=live[1] and live or nil,liveAt=GetTime()}
    st.cursor=0; UI.Mark(rows[1])
    openKeys()
end
local function configure()
    if addon.ConfigurationUI and addon.ConfigurationUI.Open and addon.ConfigurationUI.Open() then addon.ConfigurationUI.Select("corners") end
end
local CONTEXT={
    -- 0.53.0: janela Bolsas e profissões (Integration/BagsWindow.lua): aba Bolsas (a bolsa do jogo) e aba Itens (o que a
    -- janela Itens da conta era).
    bags={head="Bolsas e profissões",{title="Bolsas",icon="icon_i_ck_bag",description="As bolsas, o banco e o Bando de Guerra.",
            run=function() if addon.BagsWindowUI then addon.BagsWindowUI.Toggle(true,"bags") end end},
        {title="Itens",icon="icon_n_search",description="Onde está cada item, em todos os personagens.",
            run=function() if addon.BagsWindowUI then addon.BagsWindowUI.Toggle(true,"items") end end},
        {title="Profissões",icon="icon_i_mm_prof",target="ProfessionMicroButton",description="Livro de profissões e receitas."},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    quests={head="Missões",{title="Abrir o registro de missões",icon="icon_i_ck_scroll",target="QuestLogMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    collections={head="Coleções",{title="Abrir as Coleções",icon="icon_i_ck_horse",target="CollectionsMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
    achievements={head="Conquistas",{title="Abrir as Conquistas",icon="icon_i_mm_ach",target="AchievementMicroButton"},
        {title="Configurar os cantos",icon="icon_n_cog",run=configure}},
}
-- Clique esquerdo do botão de bolsas: abre e fecha a aba Bolsas (também em combate e com a troca da bolsa desligada).
function UI.Bags()
    if addon.BagWindow and addon.BagWindow.Toggle then addon.BagWindow.Toggle() end
end

-- Olho do Localizador de Grupos (.lfg-eye) ---------------------------------------------------------------------------
local function ask(name,...)
    local fn=rawget(_G,name)
    if type(fn)~="function" then return nil end
    local ok,a,b=pcall(fn,...)
    if not ok then return nil end
    return plain(a),plain(b)
end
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
    return Corners.LfgState(modes,rawget(_G,"LE_LFG_CATEGORY_RF"),plain(inside)==true,plain(kind),UI.OtherQueued()),modes
end
-- Filas com tempo (0.24.3), pelas mesmas leituras de QueueStatusFrameMixin:Update e das QueueStatusEntry_SetUp*
-- (Blizzard_QueueStatusFrame/Mainline/QueueStatusFrame.lua, 12.1.7.71423). Só leitura; valor secreto ou ausente vira
-- "sem dado" (sem estimativa, ou LESS_THAN_ONE_MINUTE no tempo na fila), nunca um número inventado.
local function pack(name,...)
    local fn=rawget(_G,name)
    if type(fn)~="function" then return {} end
    local values={pcall(fn,...)}
    if not values[1] then return {} end
    table.remove(values,1)
    for index=1,table.maxn(values) do values[index]=plain(values[index]) end
    return values
end
local function number(value) return type(value)=="number" and value==value and value or nil end
local function readQueues()
    if st.lfgQueuesOverride then return st.lfgQueuesOverride end
    local list={}
    local now=GetTime()
    -- Localizador (masmorra, raide, cenário…): só "queued" tem tempos (QueueStatusEntry_SetUpLFG).
    local worldPvp=rawget(_G,"LE_LFG_CATEGORY_WORLDPVP")
    for category=1,tonumber(rawget(_G,"NUM_LE_LFG_CATEGORYS")) or 0 do
        local mode=ask("GetLFGMode",category)
        if mode=="queued" and category~=worldPvp then
            local activeID=pack("GetLFGQueueStats",category)[18]
            local stats=activeID~=nil and pack("GetLFGQueueStats",category,activeID) or pack("GetLFGQueueStats",category)
            local title=ask("GetDisplayNameFromCategory",category)
            list[#list+1]={title=type(title)=="string" and title or nil,wait=number(stats[16]),since=number(stats[17])}
        end
    end
    -- Campos de batalha e arenas (QueueStatusEntry_SetUpBattlefield).
    for index=1,tonumber(ask("GetMaxBattlefieldID")) or 0 do
        local status=pack("GetBattlefieldStatus",index)
        if status[1]=="queued" and not status[5] then
            local waited=number(ask("GetBattlefieldTimeWaited",index))
            local estimate=number(ask("GetBattlefieldEstimatedWaitTime",index))
            list[#list+1]={title=type(status[2])=="string" and status[2] or nil,since=waited and now-waited/1000 or nil,wait=estimate and estimate/1000 or nil}
        end
    end
    -- JxJ mundial (QueueStatusEntry_SetUpWorldPvP).
    for index=1,tonumber(rawget(_G,"MAX_WORLD_PVP_QUEUES")) or 0 do
        local status=pack("GetWorldPVPQueueStatus",index)
        if status[1]=="queued" and not status[7] then
            local queued,average=number(status[6]),number(status[5])
            list[#list+1]={title=type(status[2])=="string" and status[2] or nil,since=queued and queued/1000 or nil,wait=average and average/1000 or nil}
        end
    end
    -- Batalha de mascotes JxJ (QueueStatusEntry_SetUpPetBattlePvP).
    local pets=rawget(_G,"C_PetBattles")
    if type(pets)=="table" and type(pets.GetPVPMatchmakingInfo)=="function" then
        local values={pcall(pets.GetPVPMatchmakingInfo)}
        if values[1] and plain(values[2])=="queued" then
            local title=rawget(_G,"PET_BATTLE_PVP_QUEUE")
            list[#list+1]={title=type(title)=="string" and title or nil,wait=number(plain(values[3])),since=number(plain(values[4]))}
        end
    end
    return list
end
-- Há fila fora do Localizador (campo de batalha, JxJ mundial, mascotes)? O olho da Blizzard aparece também para elas.
function UI.OtherQueued()
    if st.lfgOverride then return false end
    for index=1,tonumber(ask("GetMaxBattlefieldID")) or 0 do if ask("GetBattlefieldStatus",index)=="queued" then return true end end
    for index=1,tonumber(rawget(_G,"MAX_WORLD_PVP_QUEUES")) or 0 do if ask("GetWorldPVPQueueStatus",index)=="queued" then return true end end
    local pets=rawget(_G,"C_PetBattles")
    if type(pets)=="table" and type(pets.GetPVPMatchmakingInfo)=="function" then
        local ok,status=pcall(pets.GetPVPMatchmakingInfo)
        if ok and plain(status)=="queued" then return true end
    end
    return false
end
-- Textos do jogo (GlobalStrings) e o formato de tempo da Blizzard (SecondsToTime, Blizzard_SharedXML/TimeUtil.lua).
-- As reservas em pt-BR só valem fora do cliente (testes); no jogo vêm sempre do cliente.
local TIME_FALLBACK={average="Tempo médio de espera: %s",inQueue="Tempo na fila: %s",lessMinute="< 1 min"}
local function global(name,fallback) local value=rawget(_G,name); return type(value)=="string" and value or fallback end
local function duration(seconds,short)
    local fn=rawget(_G,"SecondsToTime")
    if type(fn)=="function" then
        local ok,text=pcall(fn,seconds,false,false,short and 1 or nil)
        if ok and type(text)=="string" and text~="" then return text end
    end
    seconds=math.floor(seconds)
    local h,m,sec=math.floor(seconds/3600),math.floor(seconds%3600/60),seconds%60
    if h>0 then return short and h.." h" or string.format("%d h %d min",h,m) end
    if m>0 then return short and m.." min" or string.format("%d min %d s",m,sec) end
    return sec.." s"
end
local function timeText()
    return {average=global("LFG_STATISTIC_AVERAGE_WAIT",TIME_FALLBACK.average),inQueue=global("TIME_IN_QUEUE",TIME_FALLBACK.inQueue),
        lessMinute=global("LESS_THAN_ONE_MINUTE",TIME_FALLBACK.lessMinute),duration=duration}
end
function UI.LfgTimes() return Corners.LfgTimes(readQueues(),GetTime(),timeText()) end
-- Dados para Corners.LfgActions. Valores secretos ou ausentes contam como "não".
local LFG_CATEGORIES={"LE_LFG_CATEGORY_LFD","LE_LFG_CATEGORY_RF","LE_LFG_CATEGORY_SCENARIO","LE_LFG_CATEGORY_LFR","LE_LFG_CATEGORY_FLEXRAID"}
local function lfgInfo()
    if st.lfgActionsOverride then return st.lfgActionsOverride end
    local rules=rawget(_G,"C_GameRules"); local enum=rawget(_G,"Enum")
    local exitSpell=false
    if rules and rules.IsGameRuleActive and enum and enum.GameRule and enum.GameRule.InstanceExitSpellEnabled then
        local ok,value=pcall(rules.IsGameRuleActive,enum.GameRule.InstanceExitSpellEnabled); exitSpell=ok and plain(value)==true
    end
    local info={exitSpell=exitSpell,partyLFG=ask("IsPartyLFG")==true,canTeleport=ask("IsAllowedToUserTeleport")==true,
        inBattlefield=ask("IsInLFDBattlefield")==true,inDungeon=ask("IsInLFGDungeon")==true,backfill=ask("IsServerControlledBackfill")==true,
        categories={}}
    for _,name in ipairs(LFG_CATEGORIES) do
        local category=rawget(_G,name)
        if type(category)=="number" then
            local mode,submode=ask("GetLFGMode",category)
            if type(mode)=="string" then
                info.categories[#info.categories+1]={category=category,mode=mode,submode=type(submode)=="string" and submode or nil,
                    active=ask("IsLFGModeActive",category)==true}
            end
        end
    end
    return info
end
local function lfgRun(name,arg)
    if combat() then return end
    local fn=name=="LeaveInstanceBySpell" and rawget(_G,"C_LFGInfo") and C_LFGInfo.LeaveInstanceBySpell or rawget(_G,name)
    if type(fn)~="function" then return end
    if arg~=nil then fn(arg) else fn() end
    if addon.SentinelAPI and addon.SentinelAPI.LfgAction then addon.SentinelAPI.LfgAction(name) end
end
function UI.OpenEye(eye)
    local state=Corners.LFG[st.lfg]
    if not state then return end
    local items={head=state.title}
    -- 0.24.3: cada fila com o nome (quando há mais de uma), o tempo médio de espera e o tempo na fila, como o olho da
    -- Blizzard. As linhas de tempo se atualizam com o menu aberto (UI.RefreshLive).
    local times=UI.LfgTimes()
    for index,entry in ipairs(times) do
        if #times>1 and entry.title then items[#items+1]={title=entry.title,disabled=true,info=true} end
        if entry.average then
            items[#items+1]={title=entry.average,disabled=true,info=true,live=function() local now=UI.LfgTimes()[index]; return now and now.average end}
        end
        items[#items+1]={title=entry.inQueue,disabled=true,info=true,live=function() local now=UI.LfgTimes()[index]; return now and now.inQueue end}
    end
    items[#items+1]={title=st.lfg=="raid" and "Abrir o Localizador de Raides" or "Abrir o Localizador de Grupos",icon="icon_i_mm_lfg",target="LFDMicroButton"}
    -- 0.23.1: teleportar e sair pelas mesmas funções do olho da Blizzard (não protegidas), num clique do jogador em
    -- linha não segura. O menu de contexto não abre em combate, então nada disso roda em combate.
    for _,action in ipairs(Corners.LfgActions(lfgInfo())) do
        local fn=action.action
        items[#items+1]={title=action.title,disabled=action.disabled,run=function() lfgRun(fn,action.arg) end}
    end
    UI.OpenContext(eye,items)
end

-- Janela Sobre (.about) -----------------------------------------------------------------------------------------------
-- 0.23.1: igual à .about de tela-1-jogo.html. Sem barra de título (a moldura da Identidade fica, sem cabeçalho: o
-- mockup abre direto com a marca); duas colunas (marca e cartão do addon | quem desenvolve, etiquetas, QR e links) e o
-- aviso de fã no rodapé. Tamanhos pelos papéis tipográficos, na proporção de .about-in (font max(15px,.5u) quando o
-- corpo tem 18): e = corpo × 15/18 é o "em" do mockup.
local ABOUT={site="gregson.com.br",game="Retail · Midnight",
    links={{"Portfólio","Projetos","https://gregson.com.br/portfolio"},{"Contato","Iniciar um projeto","https://gregson.com.br/contato"},
        {"GitHub","Downloads","https://github.com/ThiagoGregson/nerdwow_worldofwarcraft_addonLore"}},
    -- Recursos com o matiz do ponto de cada etiqueta (hsl(h 80% 66%) do mockup).
    feats={{"Diário",120},{"Diálogos e missões",45},{"Vendedor",30},{"Bolsa",200},{"Conversas",285},{"Cinemáticas",330}},
    skills={"Desenvolvimento personalizado","Integrações e APIs","Automação de processos","Addons e interfaces"}}
UI.ABOUT=ABOUT
local function version()
    local read=C_AddOns and C_AddOns.GetAddOnMetadata or rawget(_G,"GetAddOnMetadata")
    local value=read and read("NerdWow","Version")
    return type(value)=="string" and value~="" and value or addon.Wow.Version()
end
-- hsl(h, s, l) do CSS em hex.
local function hsl(h,s,l)
    local c=(1-math.abs(2*l-1))*s; local x=c*(1-math.abs((h/60)%2-1)); local m=l-c/2
    local r,g,b=0,0,0
    if h<60 then r,g=c,x elseif h<120 then r,g=x,c elseif h<180 then g,b=c,x elseif h<240 then g,b=x,c elseif h<300 then r,b=x,c else r,b=c,x end
    return string.format("%02x%02x%02x",math.floor((r+m)*255+.5),math.floor((g+m)*255+.5),math.floor((b+m)*255+.5))
end
local function card(parent) return {fill=Kit.roundRect(parent,"BACKGROUND",1,1),edge=Kit.ringRect(parent,"BORDER",0,"ring9_1")} end
-- 0.57.0 (Roadmap 3.3; Dev/Cantos.md, "Desempenho no Sobre"): latência do jogo e custo do NerdWow na parte de baixo do
-- cartão do addon (coluna esquerda, junto de "NerdWow"). Lidos só com a janela aberta: uma leitura ao abrir e outra a
-- cada interval segundos (C_Timer.NewTicker, cancelado no OnHide da janela). Nada roda com ela fechada; sem OnUpdate.
-- Sem dado, o valor é "—" e a dica diz por quê. reserve = texto mais largo previsto, para o valor mudar sem mover nada.
local ABOUT_STATS={interval=3,addon="NerdWow",
    items={{key="latency",label="Latência",reserve="casa 9999 ms · mundo 9999 ms",title="Latência do jogo",
            tip="Casa: conexão com o servidor do reino (chat, leilão, correio). Mundo: combate e movimento. Em milissegundos.",
            none="O jogo ainda não informou a latência (GetNetStats)."},
        {key="cpu",label="CPU do NerdWow",reserve="99,99 ms por quadro",title="CPU do NerdWow",
            tip="Tempo médio recente do NerdWow em cada quadro, medido pelo próprio jogo (C_AddOnProfiler).",
            none="O medidor de CPU dos addons do jogo está desligado ou indisponível neste cliente."},
        {key="memory",label="Memória",reserve="9999,9 MB",title="Memória do NerdWow",
            tip="Memória Lua usada pelo NerdWow (UpdateAddOnMemoryUsage), lida só com esta janela aberta.",
            none="O jogo não informou a memória do addon."}}}
UI.ABOUT_STATS=ABOUT_STATS
local function measured(value)
    local secret=rawget(_G,"issecretvalue")
    if secret and secret(value) then return nil end
    return type(value)=="number" and value==value and value>=0 and value<math.huge and value or nil
end
-- Leitura das APIs do jogo. Campos ausentes = dado indisponível. Erro da API sobe para quem chamou registrar.
local function readAboutStats()
    local out={}
    local net=rawget(_G,"GetNetStats")
    if type(net)=="function" then
        local _,_,home,world=net()
        out.home,out.world=measured(home),measured(world)
    end
    local profiler,enum=rawget(_G,"C_AddOnProfiler"),rawget(_G,"Enum")
    local metric=type(enum)=="table" and type(enum.AddOnProfilerMetric)=="table" and enum.AddOnProfilerMetric.RecentAverageTime
    if type(profiler)=="table" and type(profiler.GetAddOnMetric)=="function" and metric~=nil
        and (type(profiler.IsEnabled)~="function" or profiler.IsEnabled()) then
        out.cpu=measured(profiler.GetAddOnMetric(ABOUT_STATS.addon,metric))
    end
    local update,usage=rawget(_G,"UpdateAddOnMemoryUsage"),rawget(_G,"GetAddOnMemoryUsage")
    if type(update)=="function" and type(usage)=="function" then update(); out.memory=measured(usage(ABOUT_STATS.addon)) end
    return out
end
UI.ReadAboutStats=readAboutStats
local function decimal(value,places) return (string.format("%."..places.."f",value):gsub("%.",",")) end
-- Textos dos três valores (pt-BR, vírgula decimal); "—" sem dado.
function UI.AboutStatsText(stats)
    stats=stats or {}
    local out={latency="—",cpu="—",memory="—"}
    if stats.home and stats.world then
        out.latency=string.format("casa %d ms · mundo %d ms",math.floor(stats.home+.5),math.floor(stats.world+.5))
    end
    if stats.cpu then out.cpu=decimal(stats.cpu,2).." ms por quadro" end
    if stats.memory then
        out.memory=stats.memory>=1024 and decimal(stats.memory/1024,1).." MB" or string.format("%d KB",math.floor(stats.memory+.5))
    end
    return out
end
local function selectUrl(a,value)
    a.url.value=value; a.url:SetText(value); a.url:SetFocus(); a.url:HighlightText()
end
local function buildAbout()
    if ui.about then return ui.about end
    local root=CreateFrame("Frame","NerdWowAbout",UIParent); root:Hide(); root:SetFrameStrata("DIALOG"); root:SetAllPoints(UIParent)
    table.insert(UISpecialFrames,"NerdWowAbout")
    local win=addon.Window.New(root,{Piece="aboutWindow",Settings=st.settings,Close=function() UI.ToggleAbout(false,true) end,Error=function(fault,stage)
        addon.DiagnosticAPI.Record("interface","about_failed",fault,{stage=stage}) end})
    local a={root=root,win=win,texts={},chips={},skills={},links={}}
    local body=win.body
    local function text(key,parent) local l=Kit.label(parent or body,"OVERLAY"); a.texts[key]=l; return l end
    for _,key in ipairs({"kicker","brand","motto","addonName","addonNote","ver","addonText","m1k","m2k","m3k","m1v","m2v","m3v",
        "whoKicker","whoName","whoText","ctaTitle","ctaText"}) do text(key) end
    a.texts.foot=Kit.label(win.foot,"OVERLAY")
    a.statsRule=Kit.texture(body,"BORDER",1)
    a.statHits={}
    for _,item in ipairs(ABOUT_STATS.items) do
        text("stat_"..item.key.."_k"); text("stat_"..item.key.."_v")
        local hit=CreateFrame("Frame",nil,body); hit:EnableMouse(true)
        hit:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText(item.title,1,.82,0)
            GameTooltip:AddLine(a.texts["stat_"..item.key.."_v"]:GetText()=="—" and item.none or item.tip,1,1,1,true)
            GameTooltip:AddLine("Atualiza a cada "..ABOUT_STATS.interval.." s, só com esta janela aberta.",.7,.7,.7,true)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave",function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        a.statHits[item.key]=hit
    end
    root:HookScript("OnHide",addon.Performance.Wrap("Corners.OnHide",function() UI.StopAboutStats() end))
    a.crest=Kit.texture(body,"ARTWORK",0)
    a.avatar=Kit.texture(body,"ARTWORK",0,"avatarGregson")
    a.cards={addon=card(body),who=card(body),cta=card(body)}
    a.logo=Kit.roundRect(body,"BORDER",1,1); a.logoEdge=Kit.ringRect(body,"BORDER",2,"ring9_1"); a.star=Kit.texture(body,"ARTWORK",0,"icon_i_nd_star")
    a.pill=Kit.roundRect(body,"BORDER",1,1)
    a.rule=Kit.texture(body,"BORDER",1)
    for index=1,#ABOUT.feats do
        a.chips[index]={bg=Kit.roundRect(body,"BORDER",1,1),edge=Kit.ringRect(body,"BORDER",2,"ring9_1"),dot=Kit.texture(body,"ARTWORK",0,"disk"),
            label=Kit.label(body,"OVERLAY")}
    end
    for index=1,#ABOUT.skills do
        a.skills[index]={bg=Kit.roundRect(body,"BORDER",1,1),edge=Kit.ringRect(body,"BORDER",2,"ring9_1"),label=Kit.label(body,"OVERLAY")}
    end
    a.qrFrame=Kit.roundRect(body,"BORDER",1,1); a.qrBg=Kit.roundRect(body,"BORDER",2,1); a.qr=Kit.texture(body,"ARTWORK",0)
    local url=CreateFrame("EditBox",nil,body); url:SetAutoFocus(false)
    url.bg=Kit.roundRect(url,"BACKGROUND",0,1); url.edge=Kit.ringRect(url,"BORDER",0,"ring9_1")
    url:SetScript("OnEditFocusGained",function(self) self:HighlightText() end)
    url:SetScript("OnTextChanged",function(self,user) if user then self:SetText(self.value or ABOUT.site); self:HighlightText() end end)
    url:SetScript("OnEscapePressed",function(self) self:ClearFocus(); UI.ToggleAbout(false,true) end)
    a.url=url
    -- Botão de copiar (.ab-btn): o jogo não copia sozinho; seleciona o endereço para o Ctrl+C e confirma com o ícone.
    local copy=CreateFrame("Button",nil,body); copy:RegisterForClicks("LeftButtonUp")
    copy.bg=Kit.roundRect(copy,"BACKGROUND",0,1); copy.icon=Kit.texture(copy,"ARTWORK",0,"icon_i_ch_copy"); copy.ok=Kit.texture(copy,"ARTWORK",0,"icon_i_ab_ok")
    copy:SetScript("OnClick",function(self)
        selectUrl(a,ABOUT.site); self.done=true; self.icon:Hide(); self.ok:Show()
        addon.Performance.Timer("Corners.After",C_Timer.After,1.4,function() self.done=false; self.ok:Hide(); self.icon:Show() end)
    end)
    copy:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:SetText("Copiar o endereço",1,.82,0)
        GameTooltip:AddLine("Seleciona o endereço: Ctrl+C copia.",1,1,1,true); GameTooltip:Show() end)
    copy:SetScript("OnLeave",function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    a.copy=copy
    for index=1,#ABOUT.links do
        local b=CreateFrame("Button",nil,body); b:RegisterForClicks("LeftButtonUp")
        b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
        b.name=Kit.label(b,"OVERLAY"); b.note=Kit.label(b,"OVERLAY"); b.go=Kit.texture(b,"ARTWORK",0,"menuTip")
        b:SetScript("OnClick",function() selectUrl(a,ABOUT.links[index][3]) end)
        b:SetScript("OnEnter",function(self) self.hover=true; UI.PaintLink(self) end)
        b:SetScript("OnLeave",function(self) self.hover=false; UI.PaintLink(self) end)
        a.links[index]=b
    end
    ui.about=a
    return a
end
function UI.PaintLink(b)
    local t=st.theme
    if not t or not b.w then return end
    b.bg.Color(b.hover and fx(t,"fx1") or "ffffff",b.hover and .1 or .04)
    b.edge.Color(b.hover and fx(t,"fx1") or t.metal,b.hover and .45 or .24)
    Kit.tint(b.go,b.hover and fx(t,"fx1") or t.inkSoft,1)
end
-- Leiaute da Sobre (.about-in): colunas 1,04fr e 1fr com espaço .55cu × .7cu; colunas com espaço .5cu.
function UI.LayoutAbout()
    local a=ui.about
    if not a or combat() then return end
    local width,height=viewport()
    local t=st.theme
    local base=addon.WindowLayout.Window(width,height)
    local L={}
    for key,value in pairs(base) do L[key]=value end
    local sizes=addon.FontAPI.Scale(st.settings.Read("textSize"))
    for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,sizes.body) end
    local ts=Kit.Typesetter(function() return sizes end)
    local su,sp=units(width,height)
    local cu=math.max(su,17*sp)
    local px=L.px
    local e=sizes.body*15/18
    local tx,B=a.texts,a.win.body
    local white="ffffff"
    local function at(o,x,y) o:ClearAllPoints(); o:SetPoint("TOPLEFT",B,"TOPLEFT",x,-y) end
    local function wrap(l,value,role,w,hex,alpha) ts.font(l,role,hex,alpha); return ts.text(l,value,role,w,1.3) end
    local function line(l,value,role,hex,alpha) return ts.line(l,value,role,hex,alpha) end
    -- .about-in: min(44cu, 90u) de largura (861 px em 1920×1080 com a moldura), nunca além da tela.
    L.width=math.min(width-2.8*su,math.max(26*L.u,45*cu))
    local inner=L.width-2*L.rim
    local pad=L.seamInset+.55*e
    local gapX,gapY,gapCol=.7*cu,.55*cu,.5*cu
    local avail=inner-2*pad-gapX
    local c1=avail*1.04/2.04
    local c2=avail-c1
    local x1,x2=pad,pad+c1+gapX
    local v=version()
    -- Coluna 1: marca (.ab-brand) --------------------------------------------------------------------------------------
    local y=pad
    local bw,bh=line(tx.brand,t.glass and Kit.IridescentText(t,"Nerdistórias") or "|cff"..t.ink.."Nerdistórias|r","winTitle")
    -- Brasão de 7,4em (840/462), margens −.6 −.4 −.6 −.8em; encolhe se o nome não couber ao lado.
    local cw=math.max(3.6*e,math.min(7.4*e,c1-bw-.5*e))
    local ch=cw*462/840
    local textX=x1+cw-1.2*e+.9*e
    local textW=x1+c1-textX
    local hk=wrap(tx.kicker,upper("Um projeto"),"winNavGroup",textW,t.inkSoft)
    local hm=wrap(tx.motto,"Para quem joga pela história.","winSubtitle",textW,t.inkSoft)
    local block=hk+bh+.15*e+hm
    local rowH=math.max(ch-1.2*e,block)+.3*e
    local ty=y+.2*e+(rowH-.3*e-block)/2
    at(tx.kicker,textX,ty); at(tx.brand,textX,ty+hk); at(tx.motto,textX,ty+hk+bh+.15*e)
    if t.crest then
        a.crest:SetTexture(t.crest); local c=t.crestCoords or {0,1,0,1}; a.crest:SetTexCoord(c[1],c[2],c[3],c[4]); a.crest:Show()
        Kit.anchor(a.crest,B,x1-.8*e,y+.2*e+(rowH-.3*e-ch)/2,cw,ch)
    else a.crest:Hide() end
    y=y+rowH+gapCol
    -- Cartão do addon (.ab-card.ab-addon): padding .75em .85em.
    local cardX,cardY,cardW=x1,y,c1
    local ix,iw=cardX+.85*e,cardW-1.7*e
    y=cardY+.75*e
    local logo=2.3*e
    local vw,vh=line(tx.ver,"v"..v,"winBadge","14091c")
    local pw,ph=vw+.9*e,vh+.45*e
    local nameX=ix+logo+.65*e
    local nameW=math.max(e,ix+iw-pw-.65*e-nameX)
    local nw,nh=line(tx.addonName,"NerdWow","winCardTitle",white)
    local hn2=wrap(tx.addonNote,"Diário de eventos do personagem","winCardNote",nameW,t.inkSoft)
    local headH=math.max(logo,nh+.1*e+hn2)
    a.logo.Place(ix,y+(headH-logo)/2,logo,logo,.7*e,nil,B); a.logo.Stops({{0,Kit.mix(fx(t,"fx2"),.5,Kit.mix(t.metal,.3,"0c0a14")),1},{1,"08060e",1}})
    a.logoEdge.Place(ix,y+(headH-logo)/2,logo,logo,.7*e,px,B); a.logoEdge.Color(t.metal,.5)
    Kit.anchor(a.star,B,ix+(logo-1.45*e)/2,y+(headH-1.45*e)/2,1.45*e,1.45*e); Kit.tint(a.star,fx(t,"fx1"),1)
    at(tx.addonName,nameX,y+(headH-nh-.1*e-hn2)/2); at(tx.addonNote,nameX,y+(headH-nh-.1*e-hn2)/2+nh+.1*e)
    a.pill.Place(ix+iw-pw,y+(headH-ph)/2,pw,ph,ph/2,nil,B); a.pill.Stops({{0,fx(t,"fx1"),1},{1,fx(t,"fx2"),1}})
    at(tx.ver,ix+iw-pw+(pw-vw)/2,y+(headH-ph)/2+(ph-vh)/2)
    y=y+headH+.6*e
    local hp=wrap(tx.addonText,"Guarda os diálogos, as missões, as compras e as conversas da sua jornada e mostra tudo como um livro, no visual do seu tema.",
        "winLead",iw,t.ink)
    at(tx.addonText,ix,y); y=y+hp+.55*e
    -- Etiquetas dos recursos (.ab-chips): ponto colorido, padding .28em .66em (em da etiqueta = .8em), espaço .32em.
    local cx,rowTop,rowHeight=ix,y,0
    local chipEm=.8*e
    for index,chip in ipairs(a.chips) do
        local feat=ABOUT.feats[index]
        local lw,lh=line(chip.label,feat[1],"winGroup",t.ink)
        local w,h=lw+2*.66*chipEm+.84*chipEm,lh+2*.28*chipEm
        if cx>ix and cx+w>ix+iw+.5 then cx=ix; rowTop=rowTop+rowHeight+.32*e; rowHeight=0 end
        chip.bg.Place(cx,rowTop,w,h,h/2,nil,B); chip.bg.Color(white,.05)
        chip.edge.Place(cx,rowTop,w,h,h/2,px,B); chip.edge.Color(t.metal,.22)
        local dot=.42*chipEm
        Kit.anchor(chip.dot,B,cx+.66*chipEm,rowTop+(h-dot)/2,dot,dot); Kit.tint(chip.dot,hsl(feat[2],.8,.66),1)
        at(chip.label,cx+.66*chipEm+.84*chipEm,rowTop+(h-lh)/2)
        cx=cx+w+.32*e; rowHeight=math.max(rowHeight,h)
    end
    y=rowTop+rowHeight+.7*e
    -- Ficha (.ab-meta): fio de cima, padding .55em, itens com espaço 1,1em; quebra de linha se não couber.
    Kit.anchor(a.rule,B,ix,y,iw,px); Kit.tint(a.rule,t.metal,.18)
    y=y+.55*e
    local meta={{"m1k","m1v","Versão",v},{"m2k","m2v","Jogo",ABOUT.game},{"m3k","m3v","Idioma","Português (Brasil)"}}
    local mx,mTop,mHeight=ix,y,0
    for _,item in ipairs(meta) do
        local kw,kh=line(tx[item[1]],upper(item[3]),"winBadge",t.inkSoft)
        local dw,dh=line(tx[item[2]],item[4],"winGroup",t.ink)
        local w=math.max(kw,dw)
        if mx>ix and mx+w>ix+iw+.5 then mx=ix; mTop=mTop+mHeight+.4*e; mHeight=0 end
        at(tx[item[1]],mx,mTop); at(tx[item[2]],mx,mTop+kh+.1*e)
        mx=mx+w+1.1*e; mHeight=math.max(mHeight,kh+.1*e+dh)
    end
    -- 0.57.0: desempenho, com o mesmo desenho da ficha (fio, rótulo pequeno e valor), com a largura do valor mais largo.
    y=mTop+mHeight+.55*e
    Kit.anchor(a.statsRule,B,ix,y,iw,px); Kit.tint(a.statsRule,t.metal,.18)
    y=y+.55*e
    local values=UI.AboutStatsText(a.stats)
    local sx,sTop,sHeight=ix,y,0
    for _,item in ipairs(ABOUT_STATS.items) do
        local key,value=tx["stat_"..item.key.."_k"],tx["stat_"..item.key.."_v"]
        local kw,kh=line(key,upper(item.label),"winBadge",t.inkSoft)
        local rw,dh=line(value,item.reserve,"winGroup",t.ink)
        value:SetText(values[item.key])
        local w=math.max(kw,rw)
        if sx>ix and sx+w>ix+iw+.5 then sx=ix; sTop=sTop+sHeight+.4*e; sHeight=0 end
        at(key,sx,sTop); at(value,sx,sTop+kh+.1*e)
        Kit.anchor(a.statHits[item.key],B,sx,sTop,w,kh+.1*e+dh)
        sx=sx+w+1.1*e; sHeight=math.max(sHeight,kh+.1*e+dh)
    end
    y=sTop+sHeight+.75*e
    local col1=y
    -- Coluna 2: quem desenvolve (.ab-who): padding .75em .85em, 2,4em à direita (o "×"), logo de 4,1em. ---------------
    y=pad
    local whoX,whoY,whoW=x2,y,c2
    local av=4.1*e
    local wx=whoX+.85*e+av+.85*e
    local ww=whoX+whoW-2.4*e-wx
    local hw1=wrap(tx.whoKicker,upper("Desenvolvido por"),"winNavGroup",ww,t.inkSoft)
    local _,hw2=line(tx.whoName,"Gregson","winRow",white)
    local hw3=wrap(tx.whoText,"Sites, sistemas e integrações sob medida, do planejamento à produção.","winCardNote",ww,t.inkSoft)
    local whoText=hw1+hw2+.2*e+hw3
    local whoH=math.max(av,whoText)+1.5*e
    Kit.anchor(a.avatar,B,whoX+.85*e,whoY+(whoH-av)/2,av,av)
    local wy=whoY+(whoH-whoText)/2
    at(tx.whoKicker,wx,wy); at(tx.whoName,wx,wy+hw1); at(tx.whoText,wx,wy+hw1+hw2+.2*e)
    a.cards.who.fill.Place(whoX,whoY,whoW,whoH,.85*e,nil,B); a.cards.who.fill.Color(white,.055,"000000",.22)
    a.cards.who.edge.Place(whoX,whoY,whoW,whoH,.85*e,px,B); a.cards.who.edge.Color(t.metal,.26)
    y=whoY+whoH+gapCol
    -- Etiquetas do que ele faz (.ab-skills): padding .3em .7em (em = .8em), raio .5em, espaço .32em.
    local sx,sTop,sHeight=x2,y,0
    for index,tag in ipairs(a.skills) do
        local lw,lh=line(tag.label,ABOUT.skills[index],"winGroup",t.ink)
        local w,h=lw+2*.7*chipEm,lh+2*.3*chipEm
        if sx>x2 and sx+w>x2+c2+.5 then sx=x2; sTop=sTop+sHeight+.32*e; sHeight=0 end
        tag.bg.Place(sx,sTop,w,h,.5*chipEm,nil,B); tag.bg.Color(fx(t,"fx1"),.12)
        tag.edge.Place(sx,sTop,w,h,.5*chipEm,px,B); tag.edge.Color(fx(t,"fx1"),.35)
        at(tag.label,sx+.7*chipEm,sTop+(h-lh)/2)
        sx=sx+w+.32*e; sHeight=math.max(sHeight,h)
    end
    y=sTop+sHeight+gapCol
    -- Chamada (.ab-cta): QR de 8,2em com borda iridescente de .22em e o endereço com o botão de copiar.
    local ctaX,ctaY,ctaW=x2,y,c2
    local qs=8.2*e
    local gx=ctaX+.8*e+qs+.85*e
    local gw=ctaX+ctaW-.8*e-gx
    local hq1=wrap(tx.ctaTitle,"Conheça o portfólio","winCardTitle",gw,white)
    local hq2=wrap(tx.ctaText,"O jogo não abre links: aponte a câmera do celular para o código ou copie o endereço com Ctrl+C.","winCardNote",gw,t.inkSoft)
    local bs=2.3*.88*e
    local uh=bs+2*.28*e
    local goH=hq1+.3*e+hq2+.6*e+uh
    local ctaH=math.max(qs,goH)+1.6*e
    local qy=ctaY+(ctaH-qs)/2
    a.qrFrame.Place(ctaX+.8*e,qy,qs,qs,.8*e,nil,B); a.qrFrame.Stops({{0,fx(t,"fx1"),1},{.5,fx(t,"fx4"),1},{1,fx(t,"fx2"),1}})
    local qi=.22*e
    a.qrBg.Place(ctaX+.8*e+qi,qy+qi,qs-2*qi,qs-2*qi,.6*e,nil,B); a.qrBg.Color("f6f2ff",1)
    local qr=ART.qrPortfolio
    if qr then a.qr:SetTexture(qr.path,"CLAMP","CLAMP","NEAREST"); a.qr:SetTexCoord(0,qr.u,0,qr.v); a.qr:Show() else a.qr:Hide() end
    Kit.anchor(a.qr,B,ctaX+.8*e+qi+.15*e,qy+qi+.15*e,qs-2*qi-.3*e,qs-2*qi-.3*e)
    local gy=ctaY+(ctaH-goH)/2
    at(tx.ctaTitle,gx,gy); at(tx.ctaText,gx,gy+hq1+.3*e)
    local uy=gy+hq1+.3*e+hq2+.6*e
    Kit.anchor(a.url,B,gx,uy,gw-bs-.68*e,uh)
    a.url.bg.Place(0,0,gw,uh,.75*e,nil,a.url); a.url.bg.Color("000000",.42)
    a.url.edge.Place(0,0,gw,uh,.75*e,px,a.url); a.url.edge.Color(t.metal,.3)
    a.url:SetTextInsets(.75*e,.3*e,0,0); font(a.url,"winSegment",sizes.winSegment,white)
    a.url.value=a.url.value or ABOUT.site
    Kit.anchor(a.copy,B,gx+gw-.28*e-bs,uy+.28*e,bs,bs)
    a.copy.bg.Place(0,0,bs,bs,.6*.88*e,nil,a.copy); a.copy.bg.Stops({{0,fx(t,"fx1"),1},{1,fx(t,"fx2"),1}})
    local is=1.15*.88*e
    for _,icon in ipairs({a.copy.icon,a.copy.ok}) do Kit.anchor(icon,a.copy,(bs-is)/2,(bs-is)/2,is,is); Kit.tint(icon,"14091c",1) end
    a.copy.icon:SetShown(not a.copy.done); a.copy.ok:SetShown(a.copy.done==true)
    a.cards.cta.fill.Place(ctaX,ctaY,ctaW,ctaH,.95*e,nil,B)
    a.cards.cta.fill.Stops({{0,Kit.mix(fx(t,"fx1"),.14,"000000"),.42},{1,Kit.mix(fx(t,"fx2"),.16,"000000"),.42}})
    a.cards.cta.edge.Place(ctaX,ctaY,ctaW,ctaH,.95*e,px,B); a.cards.cta.edge.Color(fx(t,"fx2"),.4)
    y=ctaY+ctaH+gapCol
    -- Links (.ab-links): três colunas com espaço .4em; padding .55em .7em; seta no canto (copiar o endereço).
    local lw=(c2-2*.4*e)/3
    local tallest=0
    for index,b in ipairs(a.links) do
        local link=ABOUT.links[index]
        local _,h1=line(b.name,link[1],"winGroup",white)
        local h2=wrap(b.note,link[2],"winCardNote",lw-1.4*e,t.inkSoft)
        b.h1=h1; tallest=math.max(tallest,h1+.1*e+h2)
    end
    local lh=tallest+1.1*e
    -- 0.24.0: as duas colunas terminam alinhadas (como no mockup). Coluna 2 mais curta: os links descem até o fim do
    -- cartão do addon; mais longa: o cartão do addon estica até a base dos links.
    y=math.max(y,col1-lh)
    for index,b in ipairs(a.links) do
        local x=x2+(index-1)*(lw+.4*e)
        Kit.anchor(b,B,x,y,lw,lh); b.w=lw
        b.bg.Place(0,0,lw,lh,.7*e,nil,b); b.edge.Place(0,0,lw,lh,.7*e,px,b)
        Kit.anchor(b.name,b,.7*e,.55*e); Kit.anchor(b.note,b,.7*e,.55*e+b.h1+.1*e)
        local gs=.62*e
        Kit.anchor(b.go,b,lw-.55*e-gs,.6*e,gs,gs); b.go:SetRotation(math.pi/4)
        UI.PaintLink(b)
    end
    y=y+lh
    local col2=y
    local bottom=math.max(col1,col2)
    local addonCard=a.cards.addon
    addonCard.fill.Place(cardX,cardY,cardW,bottom-cardY,.85*e,nil,B); addonCard.fill.Color(white,.055,"000000",.22)
    addonCard.edge.Place(cardX,cardY,cardW,bottom-cardY,.85*e,px,B); addonCard.edge.Color(t.metal,.26)
    a.columns={bottom,col2}
    local bodyHeight=bottom+.55*e
    -- Rodapé (.ab-foot): aviso de fã centrado, .72em.
    local foot=tx.foot
    ts.font(foot,"winCardNote",t.inkSoft)
    local hf=ts.text(foot,"Projeto de fã, sem vínculo com a Blizzard Entertainment. World of Warcraft é marca registrada da Blizzard Entertainment, Inc.",
        "winCardNote",inner-2*pad,1.3)
    foot:SetJustifyH("CENTER")
    local footHeight=math.ceil(hf+sizes.winCardNote*.35)+2*.5*e
    -- 0.54.0: nunca maior que a tela; o que não couber rola dentro do corpo (Window.Render, minBodyHeight).
    L.height=math.min(math.ceil(bodyHeight+footHeight+2*px+2*L.rim),height-1.2*su)
    -- Lugar: acima do canto do botão Sobre, alinhada à borda do canto (como o mockup); se cobrir o chat ou as barras,
    -- para o lado livre. Sem o botão num canto visível, centrada acima do HUD.
    local opener=ui.buttons.about
    local corner=opener and opener:IsShown() and st.placed and st.placed[opener.cornerSide]
    if corner then
        local rect=popupRect(L.width,L.height,corner,opener.cornerSide,corner)
        L.x,L.top=rect.left,rect.top
        a.placed=rect.side
    else
        local hud=base.hudTop or height
        L.x=(width-L.width)/2
        L.top=math.max(.6*L.uo,1.6*L.uo+math.max(0,(hud-3.2*L.uo-L.height)/2))
        a.placed="center"
    end
    local geometry=a.win.Render({layout=L,theme=t,sizes=sizes,type=ts,headless=true,closeRole="winCardTitle",footHeight=footHeight,
        minBodyHeight=bodyHeight})
    a.win.body:SetClipsChildren(true)
    if not a.wheel then
        a.wheel=true
        a.win.body:EnableMouseWheel(true)
        a.win.body:SetScript("OnMouseWheel",function(_,delta) a.win.CanvasWheel(delta) end)
    end
    foot:ClearAllPoints(); foot:SetPoint("TOPLEFT",a.win.foot,"TOPLEFT",pad,-.5*e)
    a.geometry=geometry
    a.win.SetMotion(st.settings.Read("animations")~=false,true)
end
-- 0.24.0: pré-carga da arte da Sobre (e de quem pedir) ao entrar no mundo. As texturas do cliente carregam de forma
-- assíncrona; um quadro de 1 px quase transparente as pede cedo para a janela já abrir com o QR e o avatar prontos.
-- Some sozinho quando tudo carregou (IsObjectLoaded) ou depois de 15 s.
local PRELOAD={"qrPortfolio","avatarGregson"}
UI.PRELOAD=PRELOAD
function UI.Preload(extra)
    if not rawget(_G,"CreateFrame") then return end
    local f=ui.preload
    if not f then
        f=CreateFrame("Frame",nil,UIParent); f:SetSize(1,1); f:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",0,0)
        f:SetAlpha(.01); f:EnableMouse(false); f.textures={}; ui.preload=f
    end
    local names={}
    for _,name in ipairs(PRELOAD) do names[#names+1]=name end
    for _,name in ipairs(extra or {}) do names[#names+1]=name end
    for _,name in ipairs(names) do
        local art=ART[name]
        if art and not f.textures[name] then
            local tex=f:CreateTexture(nil,"ARTWORK"); tex:SetAllPoints(f); tex:SetTexture(art.path); f.textures[name]=tex
        end
    end
    f.started=GetTime(); f:Show()
    f:SetScript("OnUpdate",addon.Performance.Wrap("Corners.OnUpdate",function(self)
        local done=true
        for _,tex in pairs(self.textures) do if tex.IsObjectLoaded and not tex:IsObjectLoaded() then done=false end end
        if done or GetTime()-self.started>15 then self:SetScript("OnUpdate",nil); self:Hide() end
    end,f))
    return f
end
-- Leitura do desempenho com a janela aberta: só troca o texto dos três valores (a largura já está reservada).
local function refreshAboutStats()
    local a=ui.about
    if not a or not a.root:IsShown() then UI.StopAboutStats(); return end
    local source=st.aboutStatsSource or readAboutStats
    a.stats=source()
    a.statReads=(a.statReads or 0)+1
    local values=UI.AboutStatsText(a.stats)
    for _,item in ipairs(ABOUT_STATS.items) do
        local label=a.texts["stat_"..item.key.."_v"]
        if label then label:SetText(values[item.key]) end
    end
end
local function guardedStats()
    local ok,fault=addon.DiagnosticAPI.Try(refreshAboutStats)
    if not ok then UI.StopAboutStats(); addon.DiagnosticAPI.Record("interface","about_stats_failed",fault,{stage="about_stats"}) end
    return ok
end
function UI.StartAboutStats()
    local a=ui.about
    if not a or not a.root:IsShown() then return false end
    if not guardedStats() then return false end
    if not a.ticker then a.ticker=addon.Performance.Timer("Corners.NewTicker",C_Timer.NewTicker,ABOUT_STATS.interval,guardedStats) end
    return true
end
function UI.StopAboutStats()
    local a=ui.about
    if a and a.ticker then a.ticker:Cancel(); a.ticker=nil end
end
-- Fonte trocável (autoteste: valores fixos para o print; nil volta às APIs do jogo).
function UI.UseAboutStatsSource(source) st.aboutStatsSource=source end
function UI.AboutStatsState()
    local a=ui.about
    local texts={}
    for _,item in ipairs(ABOUT_STATS.items) do
        local label=a and a.texts["stat_"..item.key.."_v"]
        texts[item.key]=label and label:GetText() or nil
    end
    return {reads=a and a.statReads or 0,ticking=a~=nil and a.ticker~=nil,texts=texts}
end
function UI.ToggleAbout(force,returnFocus)
    if combat() and (force==true or not ui.about or not ui.about.root:IsShown()) then return false end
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
            -- Fonte Noto Sans ainda carregando: tenta de novo em seguida (até cinco vezes, a cada 0,2 s) e, se ainda não
            -- carregou, espera o aviso de carga da fonte (uma vez), sem erro. 0.26.2: o fault de DiagnosticAPI.Try é uma
            -- tabela; o código está em fault.message (tostring dela nunca achava "font_pending" e a espera não acontecia).
            if type(fault)=="table" and fault.message=="font_pending" or fault=="font_pending" then
                if (st.aboutRetry or 0)<5 then
                    st.aboutRetry=(st.aboutRetry or 0)+1
                    addon.Performance.Timer("Corners.After2",C_Timer.After,.2,function() UI.ToggleAbout(true,returnFocus) end)
                else
                    st.aboutRetry=0
                    addon.FontAPI.Watch(function()
                        addon.FontAPI.Watch(nil,"about")
                        UI.ToggleAbout(true,returnFocus)
                    end,"about")
                end
            else addon.DiagnosticAPI.Record("interface","corners_failed",fault,{stage="about_layout"}) end
            return
        end
        st.aboutRetry=0
        a.url.value=ABOUT.site; a.url:SetText(ABOUT.site); a.url:SetFocus(); a.url:HighlightText()
        UI.StartAboutStats()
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
    if spec.kind=="economy" or spec.kind=="chat" then template=nil end
    b=CreateFrame("Button",name,ui.corners[side],template)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b.spec=id; b.cornerSide=side
    -- Todos os botões prontos abrem algo com menu: o menu do jogo, a Sobre ou o menu de contexto do clique direito.
    b.hasMenu=spec.kind=="menu" or spec.kind=="about" or CONTEXT[id]~=nil
    decorate(b)
    if spec.kind=="click" then
        secure(b,spec.target)
        if id=="quests" then
            b:HookScript("OnClick",addon.Performance.Wrap("Corners.OnClick",function(_,button) if button=="LeftButton" and not combat() then addon.QuestWindow.Toggle() end end))
        elseif id=="collections" then
            b:HookScript("OnClick",addon.Performance.Wrap("Corners.OnClick2",function(_,button) if button=="LeftButton" and not combat() then addon.CollectionsUI.Toggle() end end))
        else
            b:HookScript("OnClick",addon.Performance.Wrap("Corners.OnClick3",function(self,button) if button=="RightButton" then UI.OpenContext(self,CONTEXT[id]) end end))
        end
    elseif spec.kind=="menu" then
        local m=buildMenu()
        b:SetFrameRef("menu",m)
        -- Clique esquerdo ou direito: abre e fecha o menu, também em combate (trecho seguro).
        b:SetAttribute("_onclick",[[ local m=self:GetFrameRef("menu"); if m:IsShown() then m:Hide() else m:Show() end ]])
    elseif spec.kind=="bags" then
        b:HookScript("OnClick",addon.Performance.Wrap("Corners.OnClick4",function(self,button)
            if button=="RightButton" then UI.OpenContext(self,CONTEXT.bags) else UI.Bags() end end))
    elseif spec.kind=="about" then
        b:HookScript("OnClick",addon.Performance.Wrap("Corners.OnClick5",function() UI.ToggleAbout(nil,false) end))
    elseif spec.kind=="chat" then
        b.unread=Kit.label(b,"OVERLAY")
        b.unread:SetPoint("TOPRIGHT",b,"TOPRIGHT",2,2)
        b:SetScript("OnClick",function(_,button)
            if button=="LeftButton" then addon.ChatUI.Toggle() end
        end)
    elseif spec.kind=="economy" then
        b:SetScript("OnClick",function(_,button)
            if button=="LeftButton" and not combat() then addon.EconomyUI.Toggle() end
        end)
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
    b:SetScript("OnUpdate",addon.Performance.Wrap("Corners.OnUpdate2",function(self,elapsed)
        self.clock=(self.clock or 0)+elapsed
        if st.lfg=="queue" and st.settings.Read("animations")~=false then
            local k=.5+.5*math.sin(self.clock*2.4); self.halo:SetAlpha(.35+.4*k)
            local dx=math.sin(self.clock*1.3)*self.size*.07
            Kit.anchor(self.pupil,self,self.size*.39+dx,self.size*.39,self.size*.22,self.size*.22)
        else self.halo:SetAlpha(.45) end
    end,b))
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
-- 0.59.2: a entrada fecha o Menu e passa o foco à janela que abre (livro, Sobre, economia). O contorno de foco de um
-- canto que sobrou de um Esc anterior (dura 3 s) sai junto: senão o Menu ainda parecia ter o foco com o livro aberto.
function UI.HandOff()
    UI.CloseList(false)
    local f=st.focus
    st.focus=nil; st.focusAt=nil
    if f and f.size then if f.eye then paintEye(f,f.size) else UI.Paint(f) end end
end

-- Lugar de um canto com as preferências de agora (Pieces.Place); atualiza a contagem de botões que dá o tamanho dele.
local function placeSide(side,lists,width,height)
    local extra=side=="left" and st.lfg~="off" and 1 or 0
    st.counts[side]=#lists[side]+extra
    local preferences=st.settings.Get()
    return addon.Pieces.Place(side=="left" and "cornerLeft" or "cornerRight",width,height,
        addon.FontAPI.Scale(preferences.textSize),st.pieces and st.pieces() or {},
        {scale=preferences.interfaceScale,alpha=preferences.pieceAlpha})
end
-- 0.56.3: lugar de um canto com as preferências de agora (mesmo formato de Surface().placed), sem esperar o UI.Apply do
-- quadro seguinte. A área livre das janelas da conta usa este (ver MinimapFrameUI.PlannedRect). false: canto desligado,
-- vazio ou escondido; nil: os cantos ainda não começaram (vale o quadro medido).
function UI.PlannedRect(side)
    if not st.ready then return nil end
    local lists=Corners.Resolve(st.settings.Read)
    local width,height=viewport()
    local placed=placeSide(side,lists,width,height)
    local count=st.counts[side] or 0
    if st.settings.Read("cornersEnabled")==false or count==0 or not placed or not placed.shown then return false end
    return placed
end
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
    for _,side in ipairs({"left","right"}) do
        local corner=ui.corners[side]
        local reference=addon.StatusBarsUI and addon.StatusBarsUI.ReferenceCorners() or false
        if (corner.statusReference or false)~=reference then
            corner:SetFrameStrata(reference and "DIALOG" or "MEDIUM")
            corner.statusReference=reference
        end
        local ids=lists[side]
        local extra=side=="left" and st.lfg~="off" and 1 or 0
        for key,b in pairs(ui.buttons) do if type(key)=="string" and key:sub(1,#side+1)==side..":" then b:Hide() end end
        local placed=placeSide(side,lists,width,height)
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
            paintFoot(corner,placed,w,h)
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
    if ui.menu then UI.LayoutMenu() end
end
local function schedule()
    if st.queued then return end
    st.queued=true
    addon.Performance.Timer("Corners.After3",C_Timer.After,0,safe(function()
        st.queued=false

        UI.Apply()
    end,"corners_apply"))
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
    -- Filas fora do Localizador (0.24.3): o olho também aparece para elas. pcall: evento ausente no cliente não quebra.
    for _,event in ipairs({"UPDATE_BATTLEFIELD_STATUS","PET_BATTLE_QUEUE_STATUS"}) do pcall(events.RegisterEvent,events,event) end
    events:SetScript("OnEvent",addon.Performance.Wrap("Corners.OnEvent",function(_,event)
        if event=="PLAYER_ENTERING_WORLD" then st.ready=true; if not st.preloaded then st.preloaded=true; UI.Preload() end end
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
        if event=="LFG_UPDATE" or event=="LFG_QUEUE_STATUS_UPDATE" or event=="LFG_PROPOSAL_SUCCEEDED" or event=="GROUP_ROSTER_UPDATE"
            or event=="UPDATE_BATTLEFIELD_STATUS" or event=="PET_BATTLE_QUEUE_STATUS" then
            local state=readLfg()
            if state=="queue" and st.lfg~="queue" then st.lfgSince=GetTime() end
            if state==st.lfg and event~="GROUP_ROSTER_UPDATE" then return end
        end
        schedule()
    end))
    -- Foco visível que volta ao botão: some sozinho depois de 3 s ou ao passar o mouse em outro lugar.
    events:SetScript("OnUpdate",addon.Performance.Wrap("Corners.OnUpdate3",function()
        UI.RefreshLive()
        if st.focus and st.focusAt and GetTime()-st.focusAt>3 then local f=st.focus; st.focus=nil; if f.size then if f.eye then paintEye(f,f.size) else UI.Paint(f) end end end
    end,events))
    settings.Subscribe(function(keys)
        for _,key in ipairs(keys) do
            if key:match("^corner") or key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha"
                or key=="pieces" or key=="profile" or key=="bagEnabled" then schedule(); return end
        end
    end)
end
-- Tempos do olho ao vivo: com o menu de contexto aberto, reescreve as linhas "live" a cada 0,5 s (a Blizzard usa 0,1 s
-- no QueueStatusEntry_OnUpdate; o texto só muda de minuto em minuto). Só FontString de quadro comum.
function UI.RefreshLive(force)
    local list=st.list
    if not list or list.kind~="context" or not list.live or not list.frame:IsShown() then return end
    local now=GetTime()
    if not force and now-(list.liveAt or 0)<.5 then return end
    list.liveAt=now
    for _,row in ipairs(list.live) do
        local ok,text=pcall(row.read)
        if ok and type(text)=="string" then row.label:SetText(text) end
    end
end
-- Inspeção (autoteste e testes).
function UI.Surface()
    local result={left=ui.corners.left,right=ui.corners.right,lists=st.lists,lfg=st.lfg,pending=st.pending,menu=ui.menu,context=ui.ctx,
        about=ui.about and ui.about.root,aboutWindow=ui.about and ui.about.win,url=ui.about and ui.about.url,eye=ui.eye,
        list=st.list and st.list.kind,cursor=st.cursor,focus=st.focus and (st.focus.spec or (st.focus.eye and "lfg")) or nil,
        theme=st.theme and st.theme.key,placed=st.placed,buttons={},
        aboutArt=ui.about and {qr=ui.about.qr,avatar=ui.about.avatar},aboutColumns=ui.about and ui.about.columns,menuRows=ui.menuRows}
    for key,b in pairs(ui.buttons) do if type(key)=="string" and key:find(":",1,true) and b:IsShown() then result.buttons[b.spec]=b end end
    return result
end
function UI.Key(key) if ui.keys and ui.keys:GetScript("OnKeyDown") then ui.keys:GetScript("OnKeyDown")(ui.keys,key) end end
function UI.Query(text) if ui.menu then ui.menu.search:SetText(text); st.query=text; UI.LayoutMenu() end end
-- A captura usa a lista completa; a disponibilidade nativa volta antes de qualquer ação do autoteste.
function UI.SetMenuFixtureForTest(enabled) st.menuFixture=enabled; UI.LayoutMenu() end
function UI.OpenMenu() if ui.menu and not combat() then ui.menu:Show() end end
-- Menu de contexto de um botão visível (autoteste): o mesmo do clique direito, sem passar pelo OnClick seguro.
function UI.Context(id)
    for key,b in pairs(ui.buttons) do
        if type(key)=="string" and b.spec==id and b:IsShown() and CONTEXT[id] then UI.OpenContext(b,CONTEXT[id]); return true end
    end
    return false
end
-- Autoteste e testes: força um estado do olho (nil volta aos dados reais) e refaz os cantos.
-- Testes: dados fixos para as ações do olho (nil volta aos dados reais).
function UI.SetLfgActionsForTest(info) st.lfgActionsOverride=info end
function UI.SetLfgForTest(state)
    st.lfgOverride=state
    -- Fila fixa de 2 min 5 s, sem estimativa; UI.SetLfgQueuesForTest troca as filas (nil volta aos dados reais).
    if state=="queue" then st.lfgSince=GetTime()-125; st.lfgQueuesOverride={{since=GetTime()-125}} else st.lfgQueuesOverride=nil end
    UI.Apply()
end
function UI.SetLfgQueuesForTest(list) st.lfgQueuesOverride=list end
