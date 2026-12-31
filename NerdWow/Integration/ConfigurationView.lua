local _,addon=...
local View={}
addon.ConfigurationView=View
-- Configurações na janela da Identidade: Tela 2 do mockup (Identidade/tela-2-configuracoes.html, section.cw, e as regras
-- .cw-* de nerdwow.css). A moldura (aro, cabeçalho com brasão, título, "×", corpo e rodapé) é o componente reutilizável de
-- Integration/Window.lua; esta vista desenha a busca no cabeçalho, o índice lateral em grupos com contadores, a página
-- (título, frase e grupos), os controles .cw-sw, .cw-range, .cw-seg, .cw-pick, .cw-btn, .cw-code, os cartões de tema
-- (.tgrid) e o rodapé (.cw-foot). Medidas de Interface/WindowLayout.lua; fontes pelos papéis win* de Typography.lua; cores
-- só de tokens (Temas.md). Os espaços em volta de um texto seguem a proporção do mockup sobre o tamanho desse texto (em),
-- para acompanhar o "Tamanho do texto"; trilhos, pinos e losangos seguem a unidade u da janela.
local Kit=addon.Window.Kit
local anchor,texture,label,tint,ink,mix=Kit.anchor,Kit.texture,Kit.label,Kit.tint,Kit.ink,Kit.mix
local NORMAL=Kit.NORMAL
local WHITE=Kit.WHITE
local UPPER={["á"]="Á",["à"]="À",["â"]="Â",["ã"]="Ã",["é"]="É",["ê"]="Ê",["í"]="Í",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ú"]="Ú",["ç"]="Ç"}
local function upper(text) return (text:upper():gsub("\195[\128-\191]",function(c) return UPPER[c] or c end)) end
-- Ícone de cada capítulo no índice: símbolos da própria Tela 2 (Art/icon_*, gerados por Build-NerdWowArt.py).
local ICONS={general="icon_n_cog",chat="icon_i_mm_chat",cards="icon_n_user",center="icon_n_bars",map="icon_i_mmap",party="icon_i_mm_lfg",
    notifications="icon_i_bell",tooltip="icon_i_tip",bag="icon_i_ck_bag",dialogue="icon_i_dialog",camera="icon_i_eye",
    character="icon_i_rg",journal="icon_i_ck_scroll",themes="icon_n_palette",profiles="icon_n_profile",advanced="icon_i_mm_cog",
    about="icon_i_mm_ej"}
local function display(value)
    if value==nil then return addon.Text.unavailable end
    return tostring(value)
end
function View.New(callbacks)
    local v={}
    -- Estado e frames em tabelas (limite de upvalues do Lua 5.1).
    local st={elapsed=1,turn=1,pulse=1,noteLeft=0,pending=false,rendering=false,focus=nil,focusables={},motion=true,dust=true}
    local ui={nav={},parts={},rows={},groups={},choices={},swatches={}}
    local root=CreateFrame("Frame",nil,UIParent); root:Hide(); root:SetAllPoints(UIParent)
    root:EnableMouse(false); root:EnableKeyboard(false)
    ui.root=root
    local ts=Kit.Typesetter(function() return st.t end)
    local function safe(fn,stage)
        return function(...)
            local ok,a,b=addon.DiagnosticAPI.Try(fn,...)
            if not ok then callbacks.Error(a,stage or "configuration_callback"); return end
            return a,b
        end
    end
    local win=addon.Window.New(root,{Piece="bookWindow",Settings=callbacks.Settings,Close=function() callbacks.Close() end,Error=function(fault,stage) callbacks.Error(fault,stage) end})
    ui.win=win
    local content,body,foot,slot=win.content,win.body,win.foot,win.slot
    -- Busca (.cw-search): campo escuro com lupa; busca sem acento em todos os capítulos.
    ui.searchGlow=texture(slot,"BACKGROUND",-2,"soft")
    ui.searchBox=Kit.roundRect(slot,"BACKGROUND",-1); ui.searchEdge=Kit.ringRect(slot,"BORDER",0,"ring9_1")
    ui.searchIcon=texture(slot,"ARTWORK",0,"icon_n_search")
    local search=CreateFrame("EditBox",nil,slot); search:SetAutoFocus(false); search:SetMultiLine(false); search:EnableMouse(true)
    ui.search=search; ui.searchHint=label(slot); ui.searchHint:SetWordWrap(false)
    -- Índice (.cw-nav) e páginas (.cw-pages), cada um com rolagem própria.
    ui.navFill=texture(body,"BACKGROUND",0); ui.navLine=texture(body,"BORDER",0); ui.navLine2=texture(body,"BORDER",0)
    local indexScroll=CreateFrame("ScrollFrame",nil,body); local indexChild=CreateFrame("Frame",nil,indexScroll)
    indexScroll:SetScrollChild(indexChild); indexScroll:EnableMouseWheel(true)
    indexChild:SetPoint("TOPLEFT",indexScroll,"TOPLEFT",0,0)
    ui.indexScroll,ui.indexChild=indexScroll,indexChild
    local optionScroll=CreateFrame("ScrollFrame",nil,body); local child=CreateFrame("Frame",nil,optionScroll)
    optionScroll:SetScrollChild(child); optionScroll:EnableMouseWheel(true); optionScroll:EnableMouse(true)
    child:SetPoint("TOPLEFT",optionScroll,"TOPLEFT",0,0)
    ui.optionScroll,ui.child=optionScroll,child
    ui.indexThumb=Kit.roundRect(body,"OVERLAY",0); ui.optionThumb=Kit.roundRect(body,"OVERLAY",0)
    -- Cabeçalho da página (.cw-page > header) e aviso de busca vazia (.cw-empty).
    ui.pageTitle,ui.pageLead,ui.pageBadge=label(child),label(child),label(child)
    ui.pageBadgeFill=Kit.roundRect(child,"BACKGROUND",0); ui.pageBadgeEdge=Kit.ringRect(child,"BORDER",0,"ring9_1")
    ui.empty=label(child)
    -- Rodapé (.cw-foot): salvo, perfil e ações.
    ui.savedGlow=texture(foot,"ARTWORK",-1,"soft"); ui.savedIcon=texture(foot,"ARTWORK",0,"icon_n_check"); ui.saved=label(foot)
    ui.profileIcon=texture(foot,"ARTWORK",0,"icon_n_profile"); ui.profileLabel=label(foot); ui.profileName=label(foot)
    -- Foco de teclado (:focus-visible): contorno de 2 px no brilho do tema, 2 px fora do controle.
    local focusFrame=CreateFrame("Frame",nil,content); focusFrame:SetAllPoints(content); focusFrame:EnableMouse(false)
    focusFrame:SetFrameLevel(content:GetFrameLevel()+40); ui.focusFrame=focusFrame
    ui.focusRing=Kit.ringRect(focusFrame,"OVERLAY",0,"ring5_2"); ui.focusRing.SetShown(false); ui.focusRings={}
    local waiting=CreateFrame("Frame",nil,root); waiting:SetAllPoints(root); waiting:EnableMouse(true)
    waiting:SetFrameLevel(root:GetFrameLevel()+70); waiting:Hide(); ui.waiting=waiting
    ui.loading=label(waiting); ui.loading:SetPoint("CENTER",root,"CENTER",0,0)
    ui.loading:SetSize(340,40); ui.loading:SetJustifyH("CENTER"); ui.loading:SetText(addon.Text.configLoading)
    -- Lista suspensa (.cw-pick aberto).
    local menu=CreateFrame("Frame",nil,content); menu:Hide(); menu:SetFrameLevel(content:GetFrameLevel()+30); menu:EnableMouse(true); menu:SetClampedToScreen(true); ui.menu=menu
    ui.menuFill=Kit.roundRect(menu,"BACKGROUND",0); ui.menuEdge=Kit.ringRect(menu,"BORDER",0,"ring9_1")
    -- Confirmação de ação de perfil (restaurar e apagar): painel no vidro da janela.
    local confirm=CreateFrame("Frame",nil,content); confirm:SetAllPoints(content); confirm:Hide(); confirm:EnableMouse(true)
    confirm:SetFrameLevel(content:GetFrameLevel()+35); ui.confirm=confirm
    ui.confirmShade=texture(confirm,"BACKGROUND",-8); tint(ui.confirmShade,"000000",.55); ui.confirmShade:SetAllPoints()
    local confirmPanel=CreateFrame("Frame",nil,confirm); ui.confirmPanel=confirmPanel
    ui.confirmBase=Kit.roundRect(confirmPanel,"BACKGROUND",0); ui.confirmEdge=Kit.ringRect(confirmPanel,"BORDER",0,"ring9_1")
    ui.confirmTitle,ui.confirmText=label(confirmPanel),label(confirmPanel)
    local function scrollbars()
        if not st.layout or not st.geometry then return end
        local g,L=st.geometry,st.layout
        local function bar(thumb,frame,x,y)
            local range=frame:GetVerticalScrollRange(); local h=frame:GetHeight()
            if range<=1 then thumb.SetShown(false); return end
            local size=math.max(.8*L.u,h*h/(h+range))
            thumb.SetShown(true)
            thumb.Place(x,y+(frame:GetVerticalScroll()/range)*(h-size),.14*L.u,size,.07*L.u)
            thumb.Color(st.theme.metal,.55)
        end
        bar(ui.indexThumb,indexScroll,g.navWidth-.3*L.u,g.navTop)
        bar(ui.optionThumb,optionScroll,g.innerWidth-.55*L.u,g.pageTop)
    end
    local function wheel(frame,delta)
        frame:SetVerticalScroll(math.max(0,math.min(frame:GetVerticalScrollRange(),frame:GetVerticalScroll()-delta*1.2*st.layout.u)))
        scrollbars()
    end
    for name,frame in pairs({indice=indexScroll,opcoes=optionScroll}) do
        addon.Window.TrackScroll(frame,name,function() return frame:GetVerticalScroll() end,function(value)
            frame:SetVerticalScroll(value); scrollbars()
        end)
    end
    indexScroll:SetScript("OnMouseWheel",safe(wheel)); optionScroll:SetScript("OnMouseWheel",safe(wheel))
    local function hover(frame,callback)
        local previousEnter,previousLeave=frame:GetScript("OnEnter"),frame:GetScript("OnLeave")
        frame:SetScript("OnEnter",safe(function(...) if previousEnter then previousEnter(...) end; frame.hovered=true; callback(frame) end,"configuration_hover"))
        frame:SetScript("OnLeave",safe(function(...) if previousLeave then previousLeave(...) end; frame.hovered=false; callback(frame) end,"configuration_hover"))
    end
    local function probe()
        local p=ui.probe or label(child); ui.probe=p
        p:ClearAllPoints(); p:SetPoint("TOPLEFT",child,"TOPLEFT",0,0); p:Show()
        return p
    end
    local function measure(value,role)
        local p=probe(); local width=ts.line(p,value,role); p:SetText(""); p:Hide(); return width
    end
    -- Aviso do rodapé: troca "Configurações salvas automaticamente" por alguns segundos e pulsa o visto (savedPulse).
    local function pulse(note,hold)
        st.pulse=st.motion and 0 or 1
        if note then st.note=note; st.noteLeft=hold or 2.2; if st.layout and st.t then safe(function() v.PaintSaved() end,"configuration_saved")() end end
        if st.motion or note then root:SetScript("OnUpdate",addon.Performance.Wrap("ConfigurationView.OnUpdate",safe(v.Update),root)) end
    end
    v.Stamp=function(text,hold) pulse(text,hold) end
    local function note(spec)
        local value=spec.stamp and addon.Text[spec.stamp]
        if value and spec.stampArg then value=string.format(value,spec.stampArg) end
        return value
    end
    local function written(ok,code,text)
        if ok then pulse(text,text and 2.2 or nil) end
        return ok,code
    end
    local function write(spec,value) return written(callbacks.Write(spec.id,value,spec.chapter)) end
    -- Botão (.cw-btn): degradê claro sobre escuro, contorno de metal; o principal no degradê do selo, com halo.
    local function button(parent)
        local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp")
        b.glow=texture(b,"BACKGROUND",-3,"soft")
        b.fill=Kit.roundRect(b,"BACKGROUND",-1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1"); b.shine=texture(b,"BORDER",1)
        b.icon=texture(b,"ARTWORK",0,"icon_n_move"); b.icon:Hide()
        b.label=label(b); b.label:SetWordWrap(false)
        hover(b,function(self) if self.paint then self.paint() end end)
        return b
    end
    local function formatButton(b,caption,primary,icon)
        local theme,size=st.theme,st.t.winButton
        local textWidth,textHeight=ts.line(b.label,caption,"winButton",primary and "ffffff" or theme.ink)
        local padX,padY=.85/.42*size,.36/.42*size
        local iconSize,gap=icon and .56/.42*size or 0,icon and .35/.42*size or 0
        local width=math.ceil(textWidth+2*padX+iconSize+gap); local height=math.ceil(math.max(textHeight,iconSize)+2*padY)
        local radius=math.min(.4/.42*size,height/2)
        b:SetSize(width,height)
        anchor(b.label,b,padX+iconSize+gap,(height-textHeight)/2)
        if icon then
            b.icon:Show(); b.icon:SetTexture(addon.BookArt[icon].path); anchor(b.icon,b,padX,(height-iconSize)/2,iconSize,iconSize)
            tint(b.icon,primary and "ffffff" or theme.ink)
        else b.icon:Hide() end
        b.fill.Place(0,0,width,height,radius)
        b.edge.Place(0,0,width,height,radius,st.layout.px); b.edge.Color(primary and theme.metalHi or theme.metal,primary and .6 or .55)
        anchor(b.shine,b,radius,st.layout.px,width-2*radius,st.layout.px); tint(b.shine,"ffffff",.1)
        local g=.6*st.layout.u
        anchor(b.glow,b,-g,-g,width+2*g,height+2*g); b.glow:SetShown(primary==true); tint(b.glow,theme.seal,.45)
        b.paint=function()
            -- :hover = brightness(1.22).
            local lift=b.hovered and b:IsEnabled() and .12 or 0
            if primary then
                b.fill.Stops({{0,mix(mix(theme.seal,.72,"ffffff"),1-lift,"ffffff"),1},{.55,mix(theme.seal,1-lift,"ffffff"),1},
                    {1,mix(mix(theme.seal,.7,"000000"),1-lift,"ffffff"),1}})
            else b.fill.Color("ffffff",.09+lift,"000000",.18-lift) end
        end
        b.paint(); b.primary=primary; b.radius=radius
        return width,height
    end
    local footerButtons={edit=button(foot),reset=button(foot),back=button(foot)}
    ui.footerButtons=footerButtons
    footerButtons.edit:SetScript("OnClick",safe(function() callbacks.EditMode() end))
    footerButtons.reset:SetScript("OnClick",safe(function() written(callbacks.Reset(),nil,addon.Text.configStampReset) end))
    footerButtons.back:SetScript("OnClick",safe(callbacks.Close))
    local accept,cancel=button(confirmPanel),button(confirmPanel)
    ui.accept,ui.cancel=accept,cancel
    accept:SetScript("OnClick",safe(function()
        local callback=st.confirmation; st.confirmation=nil; confirm:Hide()
        if callback then written(callback()) end
    end,"configuration_confirm"))
    cancel:SetScript("OnClick",safe(function() st.confirmation=nil; confirm:Hide() end))
    -- Busca: cada letra refaz a lista; Esc limpa e, com o campo vazio, devolve o foco ao livro.
    search:SetScript("OnEditFocusGained",function(self) menu:Hide(); self.focused=true; if self.paint then self.paint() end end)
    search:SetScript("OnEditFocusLost",function(self) self.focused=false; if self.paint then self.paint() end end)
    search:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    search:SetScript("OnEscapePressed",safe(function(self)
        if self:GetText()~="" then self:SetText(""); st.query=""; optionScroll:SetVerticalScroll(0); callbacks.Search("") else self:ClearFocus() end
    end))
    search:SetScript("OnTabPressed",safe(function(self) self:ClearFocus(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1) end))
    search:SetScript("OnTextChanged",safe(function(self,userInput)
        if st.rendering or not userInput then return end
        st.query=self:GetText() or ""
        if self.paint then self.paint() end
        optionScroll:SetVerticalScroll(0); st.focus=nil
        callbacks.Search(st.query)
    end))
    local function row(index)
        local r=ui.rows[index]; if r then return r end
        r=CreateFrame("Frame",nil,child); r.title=label(r); r.description=label(r)
        r.rule=texture(r,"ARTWORK"); r.value=label(r); r.badge=label(r)
        r.badgeFill=Kit.roundRect(r,"BACKGROUND",0); r.badgeEdge=Kit.ringRect(r,"BORDER",0,"ring9_1")
        r:EnableMouse(true)
        ui.rows[index]=r; return r
    end
    local controls={}
    -- Interruptor (.cw-sw): trilho de 2,3u × 1,2u; pino de .92u em degradê radial de metal que anda 1,1u; ligado no
    -- degradê do selo, com halo (wax).
    controls.switch=function(r)
        local b=CreateFrame("Button",nil,r); b:RegisterForClicks("LeftButtonUp")
        b.wax=texture(b,"BACKGROUND",-2,"soft")
        b.track=Kit.roundRect(b,"ARTWORK",-3); b.edge=Kit.ringRect(b,"ARTWORK",-2,"ring13_1")
        b.knobShadow=texture(b,"ARTWORK",0,"knobShadow"); b.knob=texture(b,"ARTWORK",1,"knobBase"); b.knobLight=texture(b,"ARTWORK",2,"knobLight")
        b:SetScript("OnClick",safe(function() if r.spec.enabled then menu:Hide(); write(r.spec,not r.spec.value) end end))
        return b
    end
    -- Controle deslizante (.cw-range): trilho de .2u com o destaque até o valor, losango de metal de .62u e valor à direita.
    controls.slider=function(r)
        local f=CreateFrame("Slider",nil,r); f:SetOrientation("HORIZONTAL"); f:EnableMouse(true)
        f.track=Kit.roundRect(f,"ARTWORK",-3); f.trackEdge=Kit.ringRect(f,"ARTWORK",-2,"ring9_1"); f.fill=Kit.roundRect(f,"ARTWORK",-1)
        f.knob=f:CreateTexture(nil,"OVERLAY",nil,-3); f.knob:SetTexture(WHITE); f.knob:SetAlpha(0); f:SetThumbTexture(f.knob)
        f.thumbShadow=texture(f,"OVERLAY",-2,"thumbShadow"); f.thumbFill=texture(f,"OVERLAY",-1,"thumbFill"); f.thumbEdge=texture(f,"OVERLAY",0,"thumbEdge")
        f.output=label(f); f.output:SetJustifyH("RIGHT")
        f:SetScript("OnValueChanged",safe(function(_,value)
            if st.rendering or not r.spec.enabled then return end
            local d=r.spec.definition; local step=d.step or 1
            value=math.max(d.min,math.min(d.max,d.min+math.floor((value-d.min)/step+.5)*step))
            if value~=r.spec.value then write(r.spec,value) end
        end))
        return f
    end
    -- Lista suspensa (.cw-pick aberto): escolhas que não cabem como seleção segmentada.
    local function openMenu(b,r)
        if InCombatLockdown() or not r.spec.enabled then return end
        local values=r.spec.definition.values
        local L,theme=st.layout,st.theme
        local heights={}
        local width=b:GetWidth()
        for i,choice in ipairs(values) do
            local item=ui.choices[i]
            if not item then item=button(menu); ui.choices[i]=item end
            item:Show()
            local w,h=formatButton(item,choice.text,choice.value==r.spec.value)
            item.edge.SetShown(false); item.shine:Hide(); item.glow:Hide(); width=math.max(width,w); heights[i]=h
            local value,spec=choice.value,r.spec
            item:SetScript("OnClick",safe(function() menu:Hide(); write(spec,value) end))
        end
        local pad=.12*L.u
        local y=pad
        for i=1,#values do
            local item=ui.choices[i]; item:SetWidth(width-2*pad); item.fill.Place(0,0,width-2*pad,heights[i],item.radius); item.paint()
            anchor(item,menu,pad,y); y=y+heights[i]
        end
        for i=#values+1,#ui.choices do ui.choices[i]:Hide() end
        menu:ClearAllPoints(); menu:SetPoint("TOPRIGHT",b,"BOTTOMRIGHT",0,-.1*L.u); menu:SetSize(width,y+pad); ui.opener=b; menu:Show()
        ui.menuFill.Place(0,0,width,y+pad,.4*L.u); ui.menuFill.Color(theme.cover1,1,theme.tray,1)
        ui.menuEdge.Place(0,0,width,y+pad,.4*L.u,L.px); ui.menuEdge.Color(theme.metal,.45)
    end
    controls.select=function(r)
        local b=button(r)
        b.chevron={texture(b,"OVERLAY",0),texture(b,"OVERLAY",0)}
        b:SetScript("OnClick",safe(function() openMenu(b,r) end))
        return b
    end
    -- Seleção segmentada (.cw-seg): fundo escuro, escolhido no degradê do selo.
    controls.segments=function(r)
        local f=CreateFrame("Frame",nil,r); f.items={}
        f.fill=Kit.roundRect(f,"BACKGROUND",0); f.edge=Kit.ringRect(f,"BORDER",0,"ring9_1")
        return f
    end
    -- Campo de texto: caixa escura como a busca; código do layout (.cw-code) em várias linhas.
    controls.text=function(r)
        local edit=CreateFrame("EditBox",nil,r)
        edit:SetAutoFocus(false); edit:SetMultiLine(false); edit:EnableMouse(true)
        edit.box=Kit.roundRect(edit,"BACKGROUND",0); edit.edge=Kit.ringRect(edit,"BORDER",0,"ring9_1")
        edit:SetScript("OnEditFocusGained",function(self)
            menu:Hide(); self:HighlightText(); self.focused=true; if self.paint then self.paint() end
        end)
        edit:SetScript("OnEditFocusLost",function(self) self.focused=false; if self.paint then self.paint() end end)
        edit:SetScript("OnEscapePressed",safe(callbacks.Close))
        edit:SetScript("OnEnterPressed",safe(function(self)
            -- Gravação ao confirmar (renomear perfil): só com Enter.
            if r.spec.commit and r.spec.enabled then write(r.spec,self:GetText()) end
            self:ClearFocus()
        end))
        edit:SetScript("OnTabPressed",safe(function(self) self:ClearFocus(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1) end))
        edit:SetScript("OnTextChanged",safe(function(self,userInput)
            if st.rendering or not userInput then return end
            if r.spec.readOnly and not r.spec.writeKey or r.spec.soon then self:SetText(tostring(r.spec.value or "")); self:HighlightText(); return end
            if r.spec.commit then return end
            local ok=callbacks.Write(r.spec.id,self:GetText(),r.spec.chapter)
            if not ok then pulse(addon.Text.configInvalid,2.2) end
        end))
        return edit
    end
    controls.action=function(r)
        local b=button(r)
        b:SetScript("OnClick",safe(function()
            if r.spec.enabled then written(callbacks.Action(r.spec.id,r.spec.chapter),nil,note(r.spec)) end
        end))
        return b
    end
    -- Cartão de perfil pronto (no estilo do .tcard): fundo escuro, contorno claro; ao passar o mouse, acende e sobe.
    controls.card=function(r)
        local b=CreateFrame("Button",nil,r); b:RegisterForClicks("LeftButtonUp")
        b.fill=Kit.roundRect(b,"BACKGROUND",0); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1"); b.bar=texture(b,"BORDER",1)
        b.heading,b.note=label(b),label(b)
        b:SetScript("OnClick",safe(function() if r.spec.enabled then written(callbacks.Action(r.spec.id,r.spec.chapter),nil,note(r.spec)) end end))
        hover(b,function(self) if self.paint then self.paint() end end)
        return b
    end
    -- Cartões de tema (.tgrid): um botão por tema, desenhado com as cores do próprio tema.
    controls.swatches=function(r)
        local f=CreateFrame("Frame",nil,r); f.items={}
        return f
    end
    local function widgetKind(spec)
        if spec.kind=="action" and spec.style=="card" then return "card" end
        if spec.kind=="select" and spec.swatches then return "swatches" end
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
    local function segmentWidth(spec)
        local size=st.t.winSegment
        local total=2*.1/.4*size
        for index,choice in ipairs(spec.definition.values or {}) do
            total=total+measure(choice.text,"winSegment")+2*.6/.4*size+(index>1 and .06/.4*size or 0)
        end
        return total
    end
    local function arrangeSegments(r,f)
        local spec,theme,L=r.spec,st.theme,st.layout
        local values=spec.definition.values or {}
        local size=st.t.winSegment
        local pad,gap,padX,padY=.1/.4*size,.06/.4*size,.6/.4*size,.22/.4*size
        local itemHeight=math.ceil(size*NORMAL+2*padY)
        local height=itemHeight+2*pad
        local x=pad
        for i,choice in ipairs(values) do
            local item=f.items[i]
            if not item then
                item=CreateFrame("Button",nil,f); item:RegisterForClicks("LeftButtonUp"); f.items[i]=item
                item.glow=texture(item,"BACKGROUND",-2,"soft"); item.fill=Kit.roundRect(item,"BACKGROUND",0)
                item.edge=Kit.ringRect(item,"BORDER",0,"ring9_1")
                item.label=label(item); item.label:SetWordWrap(false)
                local index=i
                item:SetScript("OnClick",safe(function()
                    local current=r.spec.definition.values[index]
                    if r.spec.enabled and current and current.value~=r.spec.value then write(r.spec,current.value) end
                end))
                hover(item,function(self) if self.paint then self.paint() end end)
            end
            item:Show()
            local chosen=choice.value==spec.value
            local w=ts.line(item.label,choice.text,"winSegment",chosen and "ffffff" or theme.inkSoft)
            local itemWidth=w-1+2*padX
            local radius=math.min(.36/.4*size,itemHeight/2)
            anchor(item,f,x,pad,itemWidth,itemHeight)
            anchor(item.label,item,padX,padY)
            item.fill.Place(0,0,itemWidth,itemHeight,radius); item.fill.SetShown(chosen)
            item.fill.Stops({{0,mix(theme.seal,.72,"ffffff"),1},{.55,theme.seal,1},{1,mix(theme.seal,.7,"000000"),1}})
            item.edge.Place(0,0,itemWidth,itemHeight,radius,L.px); item.edge.SetShown(chosen); item.edge.Color(theme.metalHi,.55)
            local g=.45*L.u
            anchor(item.glow,item,-g,-g,itemWidth+2*g,itemHeight+2*g); item.glow:SetShown(chosen); tint(item.glow,theme.seal,.55)
            item.paint=function() ink(item.label,chosen and "ffffff" or (item.hovered and spec.enabled) and theme.ink or theme.inkSoft) end
            item.paint()
            item:SetEnabled(spec.enabled); item.radius=radius
            x=x+itemWidth+(i<#values and gap or 0)
        end
        for i=#values+1,#f.items do f.items[i]:Hide() end
        local width=x+pad
        local radius=math.min(.46/.4*size,height/2)
        f:SetSize(width,height)
        f.fill.Place(0,0,width,height,radius); f.fill.Color("000000",.42)
        f.edge.Place(0,0,width,height,radius,L.px); f.edge.Color(theme.metal,.26)
        f:SetAlpha(1); f.radius=radius
        return width,height
    end
    local function sliderText(spec,value)
        value=value or spec.value or 0
        if spec.suffix=="%" then return tostring(math.floor(value+.5)).."%" end
        return (tostring(value):gsub("%.",","))..(spec.suffix or "")
    end
    -- Caixa do valor (.cw-range output): a largura do maior valor da faixa no tamanho de texto atual, alinhado à
    -- direita, para o número ficar colado à trilha (gap .5u) em todos os tamanhos e alinhado entre as linhas.
    local function sliderOutputWidth(spec)
        local d=spec.definition or {}
        local widest=measure(sliderText(spec),"winValue")
        for _,value in ipairs({d.min,d.max}) do
            if type(value)=="number" then widest=math.max(widest,measure(sliderText(spec,value),"winValue")) end
        end
        return math.ceil(widest)
    end
    -- Cartões de tema: grade auto-fill de no mínimo 4,6u por coluna, espaço .6u; cada cartão com amostra do couro, faixa
    -- do destaque, gema do selo, nome e frase.
    local function arrangeSwatches(r,f,width)
        local spec,L,theme=r.spec,st.layout,st.theme
        local u,px=L.u,L.px
        local values=spec.definition.values or {}
        local gap=.6*u
        local columns=math.max(1,math.min(#values,math.floor((width+gap)/(4.6*u+gap))))
        local cardWidth=(width-(columns-1)*gap)/columns
        local auto=false
        for _,option in ipairs(st.snapshot.options) do if option.field=="themeAuto" and option.value==true then auto=true end end
        local pad=.35*u
        local swatch=2.9*u
        local rowsHeight={}
        for i,choice in ipairs(values) do
            local item=f.items[i]
            if not item then
                item=CreateFrame("Button",nil,f); item:RegisterForClicks("LeftButtonUp"); f.items[i]=item
                item.halo=texture(item,"BACKGROUND",-6,"soft")
                item.fill=Kit.roundRect(item,"BACKGROUND",-5); item.edge=Kit.ringRect(item,"BORDER",-5,"ring9_1")
                item.rings={Kit.roundRect(item,"BORDER",-4),Kit.roundRect(item,"BORDER",-3),Kit.roundRect(item,"BORDER",-2)}
                item.leather=Kit.roundRect(item,"BORDER",-1)
                item.glowTop=texture(item,"ARTWORK",-4,"glowTop")
                item.bar=Kit.roundRect(item,"ARTWORK",-3); item.barEdge=Kit.ringRect(item,"ARTWORK",-2,"ring9_1"); item.cuts={}
                item.gemShadow=texture(item,"ARTWORK",0,"thumbShadow"); item.gem=texture(item,"ARTWORK",1,"thumbFill"); item.gemEdge=texture(item,"ARTWORK",2,"thumbEdge")
                item.name,item.note=label(item),label(item)
                local index=i
                item:SetScript("OnClick",safe(function()
                    local current=r.spec.definition.values[index]
                    if r.spec.enabled and current then write(r.spec,current.value) end
                end))
                hover(item,function(self) if self.paint then self.paint() end end)
            end
            item:Show()
            local T=addon.DialogueThemes.Exists(choice.value) and addon.DialogueThemes.Resolve(nil,nil,choice.value) or theme
            local column=(i-1)%columns; local line=math.floor((i-1)/columns)
            local nameHeight=ts.text(item.name,choice.text,"winCardTitle",cardWidth-2*pad); ink(item.name,theme.ink)
            -- Frase do tema para o jogador; o tema padrão das configurações leva "· padrão", como na Tela 2.
            local noteText=addon.DialogueThemes.NOTES[choice.value] or ""
            local default=addon.Settings.Describe("theme")
            if default and choice.value==default.default then noteText=noteText.." · "..addon.Text.configThemeDefault end
            local noteHeight=ts.text(item.note,noteText,"winCardNote",cardWidth-2*pad,1.3); ink(item.note,theme.inkSoft)
            local height=pad+swatch+.25*u+nameHeight+.12*u+noteHeight+pad
            rowsHeight[line]=math.max(rowsHeight[line] or 0,height)
            item.layout={column=column,line=line,T=T,nameHeight=nameHeight}
        end
        local y,tops=0,{}
        for line=0,math.floor((#values-1)/columns) do tops[line]=y; y=y+(rowsHeight[line] or 0)+gap end
        local total=y-gap
        for i,choice in ipairs(values) do
            local item=f.items[i]; local T,lay=item.layout.T,item.layout
            local height=rowsHeight[lay.line]
            anchor(item,f,lay.column*(cardWidth+gap),tops[lay.line],cardWidth,height)
            local radius=.5*u
            item.fill.Place(0,0,cardWidth,height,radius); item.edge.Place(0,0,cardWidth,height,radius,px)
            -- Amostra (.tcard-sw): couro 165°, brilho do alto e três aros (seam .06u, metal .16u, preto .2u).
            local sx,sy,sw,sh,sr=pad,pad,cardWidth-2*pad,swatch,.38*u
            item.rings[1].Place(sx-.2*u,sy-.2*u,sw+.4*u,sh+.4*u,sr+.2*u); item.rings[1].Color("000000",.7)
            item.rings[2].Place(sx-.16*u,sy-.16*u,sw+.32*u,sh+.32*u,sr+.16*u); item.rings[2].Stops({{0,T.metalHi,1},{.3,T.metal,1},{1,T.metalLo,1}})
            item.rings[3].Place(sx-.06*u,sy-.06*u,sw+.12*u,sh+.12*u,sr+.06*u); item.rings[3].Color(T.seam,1)
            item.leather.Place(sx,sy,sw,sh,sr); item.leather.Color(T.cover1,1,T.cover2,1)
            anchor(item.glowTop,item,sx,sy,sw,sh); tint(item.glowTop,T.glow,.14)
            -- Faixa do destaque (::before): 12% a 88%, a 30% do alto, .9u de altura, cortes escuros a cada .86u.
            local bx,by,bw,bh=sx+sw*.12,sy+sh*.3,sw*.76,.9*u
            item.bar.Place(bx,by,bw,bh,.16*u); item.bar.Color(mix(T.accent,.55,"111111"),1)
            item.barEdge.Place(bx-.1*u,by-.1*u,bw+.2*u,bh+.2*u,.26*u,math.max(px,.04*u)); item.barEdge.Color(T.metal,.45)
            local count=0
            local cx=.75*u
            while cx<bw-.05*u do
                count=count+1
                local cut=item.cuts[count]
                if not cut then cut=texture(item,"ARTWORK",-2); item.cuts[count]=cut end
                cut:Show(); anchor(cut,item,bx+cx,by,math.min(.11*u,bw-cx),bh); tint(cut,"000000",.55)
                cx=cx+.86*u
            end
            for index=count+1,#item.cuts do item.cuts[index]:Hide() end
            -- Gema (::after): losango de .62u no meio da borda de baixo.
            local gem=.62*u; local art=addon.BookArt.thumbFill; local box=gem*art.css/26*1.25
            for _,t in ipairs({item.gemShadow,item.gem,item.gemEdge}) do anchor(t,item,sx+sw/2-box/2,sy+sh-.0*u-box/2+.0*u,box,box) end
            tint(item.gem,T.seal); tint(item.gemEdge,T.metal,.9)
            anchor(item.name,item,pad,pad+sh+.25*u); anchor(item.note,item,pad,pad+sh+.25*u+lay.nameHeight+.12*u)
            local chosen=choice.value==spec.value and not auto
            local applied=auto and choice.value==theme.key
            local g=.7*u
            anchor(item.halo,item,-g,-g,cardWidth+2*g,height+2*g)
            item.paint=function()
                local on=chosen or applied
                item.halo:SetShown(on); tint(item.halo,theme.glow,chosen and .4 or .2)
                if on then item.fill.Color(mix(T.seal,.22,"000000"),.55)
                else item.fill.Color(item.hovered and spec.enabled and "ffffff" or "000000",item.hovered and spec.enabled and .05 or .25) end
                item.edge.Place(0,0,cardWidth,height,radius,on and math.max(px,.06*u) or px)
                item.edge.Color(on and T.metalHi or "ffffff",on and (chosen and 1 or .6) or .06)
            end
            item.paint(); item.radius=radius; item.chosen=chosen; item:SetEnabled(spec.enabled)
        end
        for i=#values+1,#f.items do f.items[i]:Hide() end
        f:SetSize(width,total)
        return width,total
    end
    -- Desenha o controle e devolve a largura e a altura que ele ocupa na linha.
    -- fill: o controle ocupa a linha inteira (controle embaixo do texto; container query de 40em do mockup).
    local function arrangeControl(r,b,width,fill)
        local spec,L,theme,t=r.spec,st.layout,st.theme,st.t
        local u,px=L.u,L.px
        local enabled=spec.enabled or spec.kind=="text" and spec.readOnly and not spec.soon
        local kind=widgetKind(spec)
        if kind=="segments" then return arrangeSegments(r,b) end
        if kind=="swatches" then return arrangeSwatches(r,b,width) end
        if spec.kind=="text" or spec.kind=="slider" then
            if enabled then b:Enable() else b:Disable() end
        else b:SetEnabled(enabled) end
        b:SetAlpha(1)
        if kind=="card" then
            local pad=.35*u
            anchor(b.heading,b,pad,pad); local hh=ts.text(b.heading,spec.title,"winCardTitle",width-2*pad); ink(b.heading,theme.ink)
            anchor(b.note,b,pad,pad+hh+.12*u); local nh=ts.text(b.note,spec.description or "","winCardNote",width-2*pad,1.35); ink(b.note,theme.inkSoft)
            local height=pad*2+hh+(spec.description and nh+.12*u or 0)
            b:SetSize(width,height)
            b.fill.Place(0,0,width,height,.5*u); b.edge.Place(0,0,width,height,.5*u,px)
            anchor(b.bar,b,0,0,math.max(px,.08*u),height)
            b.paint=function()
                local on=b.hovered and spec.enabled
                b.fill.Color(on and "ffffff" or "000000",on and .05 or .25)
                b.edge.Color(on and theme.metalHi or "ffffff",on and .5 or .06); b.bar:SetShown(on); tint(b.bar,theme.seal)
            end
            b.paint(); b.radius=.5*u
            return width,height
        elseif spec.kind=="switch" then
            local w,h=2.3*u,1.2*u
            b:SetSize(w,h)
            b.track.Place(0,0,w,h,h/2)
            if spec.value then b.track.Stops({{0,mix(theme.seal,.75,"ffffff"),1},{1,theme.seal,1}}) else b.track.Color("000000",.5) end
            b.edge.Place(0,0,w,h,h/2,px); b.edge.Color(spec.value and theme.metalHi or theme.metal,spec.value and .5 or .3)
            local g=.5*u
            anchor(b.wax,b,-g,-g,w+2*g,h+2*g); tint(b.wax,theme.seal,spec.value and .55 or 0)
            local knob=.92*u; local art=addon.BookArt.knobBase
            local pad=art.pad*knob/art.css; local box=knob*(art.css+2*art.pad)/art.css
            local x=.14*u+(spec.value and 1.1*u or 0)
            for _,t in ipairs({b.knob,b.knobLight,b.knobShadow}) do anchor(t,b,x-pad,.14*u-pad,box,box) end
            tint(b.knob,theme.metalLo); tint(b.knobLight,theme.metalHi)
            b.radius=h/2
            return w,h
        elseif spec.kind=="slider" then
            local d=spec.definition
            local outputWidth=sliderOutputWidth(spec)
            -- Trilha da Tela 2: clamp(5u, 30% da página, 10u), sem depender do tamanho do texto. Embaixo do texto
            -- (fill), ocupa a linha (flex:1), nunca abaixo dos 5u do mockup.
            local trackWidth=math.max(5*u,math.min(.3*st.pageWidth,10*u))
            if fill then trackWidth=math.max(5*u,width-.5*u-outputWidth) end
            st.geometry.sliderMin=math.min(st.geometry.sliderMin or trackWidth,trackWidth)
            local height=.9*u
            b:SetSize(trackWidth,height)
            b:SetMinMaxValues(d.min,d.max); b:SetValueStep(d.step or 1); b:SetObeyStepOnDrag(true)
            b.knob:SetSize(.62*u,.62*u)
            b:SetValue(spec.value)
            local p=(d.max>d.min) and (spec.value-d.min)/(d.max-d.min) or 0
            local track=.2*u
            b.track.Place(0,(height-track)/2,trackWidth,track,track/2); b.track.Color("000000",.55)
            b.trackEdge.Place(0,(height-track)/2,trackWidth,track,track/2,px); b.trackEdge.Color(theme.metal,.22)
            local thumb=.62*u
            local cx=thumb/2+(trackWidth-thumb)*p
            b.fill.Place(0,(height-track)/2,math.max(track,cx),track,track/2); b.fill.Color(theme.accent,1)
            local art=addon.BookArt.thumbFill; local box=thumb*art.css/26*1.25
            for _,tex in ipairs({b.thumbShadow,b.thumbFill,b.thumbEdge}) do anchor(tex,b,cx-box/2,height/2-box/2,box,box) end
            tint(b.thumbFill,theme.metal); tint(b.thumbEdge,"000000",.65)
            local _,oh=ts.line(b.output,sliderText(spec),"winValue",theme.ink)
            b.output:SetJustifyH("RIGHT"); b.output:SetWidth(outputWidth)
            anchor(b.output,b,trackWidth+.5*u,height/2-oh/2)
            b.radius=track/2
            return trackWidth+.5*u+outputWidth,math.max(height,oh)
        elseif spec.kind=="select" then
            local size=t.winValue
            local caption=""
            for _,choice in ipairs(spec.definition.values or {}) do if choice.value==spec.value then caption=choice.text end end
            local cw,ch=ts.line(b.label,caption,"winValue",theme.ink)
            local padL,padR,padY=.6/.42*size,1.2/.42*size,.28/.42*size
            local w=math.min(width,math.max(5.6/.42*size,cw+padL+padR)); local h=math.ceil(ch+2*padY)
            local radius=math.min(.4/.42*size,h/2)
            b:SetSize(w,h); anchor(b.label,b,padL,padY)
            b.fill.Place(0,0,w,h,radius); b.edge.Place(0,0,w,h,radius,px); b.edge.Color(theme.metal,.3)
            b.shine:Hide(); b.glow:Hide(); b.icon:Hide()
            b.paint=function() b.fill.Color(b.hovered and enabled and "141018" or "000000",.42) end
            b.paint()
            -- Seta (::after): dois traços de metal a 45°.
            local arrow=.3/.42*size
            for index,tex in ipairs(b.chevron) do
                anchor(tex,b,w-.62/.42*size-arrow/2+(index==1 and -arrow*.32 or arrow*.32),h/2-arrow*.15,arrow*.72,math.max(px,.07/.42*size))
                tex:SetRotation(index==1 and -math.pi/4 or math.pi/4); tint(tex,theme.metal)
            end
            b.radius=radius
            return w,h
        elseif spec.kind=="text" then
            local multiline=spec.multiline==true
            ts.font(b,multiline and "winCode" or "body",multiline and theme.inkSoft or theme.ink)
            b:SetMaxLetters(multiline and 4096 or spec.definition.maxLength or 512)
            b:SetMultiLine(multiline)
            if not b:HasFocus() then b:SetText(tostring(spec.value or spec.placeholder or "")); b:SetCursorPosition(0) end
            if (spec.soon or multiline) and (spec.value==nil or spec.value=="") and not b:HasFocus() then b:SetText(spec.placeholder or "") end
            local height,radius,size
            if multiline then
                -- .cw-code: três linhas de 1,45, padding .4u .55u, raio .4u, fundo preto a .45.
                size=t.winCode
                height=math.ceil(math.max(3*size*1.45+.8*u,2.6*u))
                b:SetSize(width,height); b:SetTextInsets(.55*u,.55*u,.4*u,.4*u)
                radius=.4*u
            else
                size=t.body
                local padX,padY=.6/.44*size,.36/.44*size
                height=math.ceil(size*NORMAL+2*padY)
                b:SetSize(width,height); b:SetTextInsets(padX,padX,padY,padY)
                radius=math.min(.45/.44*size,height/2)
            end
            b.box.Place(0,0,width,height,radius); b.box.Color("000000",multiline and .45 or .42)
            b.edge.Place(0,0,width,height,radius,px)
            b.paint=function() b.edge.Color(b.focused and theme.metalHi or theme.metal,b.focused and 1 or (multiline and .26 or .3)) end
            b.paint(); b.radius=radius
            return width,height
        elseif spec.kind=="action" then
            return formatButton(b,spec.button or spec.title,spec.primary,spec.icon)
        end
        return 0,0
    end
    -- Selo pequeno em caixa alta (.live), aqui para "em breve": contorno e texto apagados.
    local function badge(fs,fill,edge,parent,x,y)
        local theme,size=st.theme,st.t.winBadge
        local bw,bh=ts.line(fs,upper(addon.Text.configSoon),"winBadge",theme.inkBadge)
        fs.nerdContrastBg=theme.badgeBg
        local padX=.26/.28*size
        local w,h=bw-1+2*padX,bh
        anchor(fs,parent,x+padX,y)
        fill.Place(x,y,w,h,h/2,nil,parent); fill.Color(theme.badgeBg,1)
        edge.Place(x,y,w,h,h/2,st.layout.px,parent); edge.Color(theme.metal,.45)
        fill.SetShown(true); edge.SetShown(true)
        return w,h
    end
    -- Linha de opção (.cw-row): título .48u seminegrito, descrição .38u, controle à direita (ou embaixo quando não cabe),
    -- padding .5u e fio de cima rgba(255,255,255,.06).
    local function renderRow(r,spec,x,y,width,first)
        local L,t,theme=st.layout,st.t,st.theme
        local u,px=L.u,L.px
        r.spec=spec; r:Show(); anchor(r,child,x,y)
        r.value:Hide(); r.badge:Hide(); r.badgeFill.SetShown(false); r.badgeEdge.SetShown(false)
        spec.segmented=nil
        if spec.kind=="select" and not spec.swatches and spec.definition and spec.definition.values and #spec.definition.values<=6 then
            -- Até três escolhas ficam segmentadas mesmo sem caber ao lado do texto (vão para baixo dele).
            local need=segmentWidth(spec)
            if need<=width*.62 or #spec.definition.values<=3 and need<=width then spec.segmented=true end
        end
        local b=control(r)
        local swatch=spec.swatches==true
        local full=spec.fullWidth or spec.kind=="info" and (not spec.description or #display(spec.value)>40)
        local controlWidth,controlHeight=0,0
        if b then
            local requested=spec.kind=="text" and (spec.multiline and width or math.min(width*.5,12*u))
                or spec.kind=="select" and not spec.segmented and not swatch and math.min(width*.5,10*u) or width
            controlWidth,controlHeight=arrangeControl(r,b,requested)
        end
        -- Sem espaço para texto e controle lado a lado (container query de 40em do mockup): controle embaixo.
        local below=full or swatch or spec.kind=="text" and spec.multiline or (b and controlWidth>width*.55)
        if below and b and spec.kind=="slider" then controlWidth,controlHeight=arrangeControl(r,b,width,true) end
        anchor(r.title,r,0,0); anchor(r.description,r,0,0); anchor(r.value,r,0,0)
        local gap=.9*u
        local textWidth=below and width or width-controlWidth-gap
        if spec.kind=="info" and not below then textWidth=width-gap-math.min(width*.45,measure(display(spec.value),"winStatic")) end
        local padY=.5*u
        local titleHeight,titleNatural=0,0
        local iconWidth=spec.icon and 1.4*t.winRow or 0
        if spec.icon and not r.specIcon then r.specIcon=texture(r,"ARTWORK") end
        if r.specIcon then r.specIcon:SetShown(spec.icon~=nil) end
        if not swatch then
            titleHeight,titleNatural=ts.text(r.title,spec.title,"winRow",textWidth-iconWidth,1.3)
            ink(r.title,spec.soon and theme.inkSoft or theme.ink)
        else r.title:Hide() end
        local badgeHeight,badgeInline=0,false
        if spec.soon and not swatch then
            local bw=measure(upper(addon.Text.configSoon),"winBadge")+2*.26/.28*t.winBadge
            badgeInline=titleNatural+.3*u+bw<=textWidth and titleHeight<t.winRow*NORMAL*1.5
            badgeHeight=badgeInline and 0 or t.winBadge*NORMAL+.1*u
        end
        local descriptionHeight=0
        if spec.description and spec.description~="" and not swatch then
            descriptionHeight=ts.text(r.description,spec.description,"winRowNote",textWidth,1.4)+.06*u
            ink(r.description,theme.inkSoft)
        else r.description:Hide() end
        local textHeight=titleHeight+badgeHeight+descriptionHeight
        local height
        if spec.kind=="info" then
            local value=display(spec.value)
            if below then
                local vh=ts.text(r.value,value,"body",width,1.4); ink(r.value,theme.inkSoft)
                height=padY+textHeight+.25*u+vh+padY
                anchor(r.value,r,0,padY+textHeight+.25*u)
            else
                local vw,vh=ts.line(r.value,value,"winStatic",theme.ink)
                height=padY+math.max(textHeight,vh)+padY
                anchor(r.value,r,width-vw+1,(height-vh)/2)
            end
            r.value:Show()
        elseif swatch then
            height=.35*u+controlHeight+.7*u
            anchor(b,r,0,.35*u)
            if spec.description then
                local dh=ts.text(r.description,spec.description,"winRowNote",width,1.4); ink(r.description,theme.inkSoft)
                anchor(r.description,r,0,height-.4*u); height=height-.4*u+dh+.3*u
            end
        elseif below and b then
            height=padY+textHeight+.25*u+controlHeight+padY
            anchor(b,r,0,padY+textHeight+.25*u)
        else
            height=padY+math.max(textHeight,controlHeight)+padY
            if b then anchor(b,r,width-controlWidth,(height-controlHeight)/2) end
        end
        if not swatch then
            local textTop=below and padY or (height-textHeight)/2
            anchor(r.title,r,iconWidth,textTop)
            if spec.icon then
                r.specIcon:SetTexture(spec.icon)
                anchor(r.specIcon,r,0,textTop,t.winRow,t.winRow)
            end
            if spec.description then anchor(r.description,r,0,textTop+titleHeight+badgeHeight+.06*u) end
            if spec.soon then
                r.badge:Show()
                local bx=badgeInline and titleNatural+.3*u or 0
                local by=badgeInline and textTop+(t.winRow-t.winBadge)*Kit.ASCENT or textTop+titleHeight+.05*u
                badge(r.badge,r.badgeFill,r.badgeEdge,r,bx,by)
            end
        end
        anchor(r.rule,r,0,0,width,px); tint(r.rule,"ffffff",.06); r.rule:SetShown(not first)
        r:SetSize(width,height)
        if b and spec.kind~="info" and (spec.kind~="text" or spec.enabled) then
            local widget=b
            if swatch then for _,item in ipairs(b.items) do if item:IsShown() and item.chosen then widget=item end end; if widget==b then widget=b.items[1] or b end end
            st.focusables[#st.focusables+1]={widget=widget,row=r}
        end
        return height
    end
    -- Grupo (.cw-group): painel escuro arredondado com título em caixa alta e filete que se apaga.
    local function group(index)
        local g=ui.groups[index]
        if g then return g end
        g={fill=Kit.roundRect(child,"BACKGROUND",-6),edge=Kit.ringRect(child,"BACKGROUND",-5,"ring9_1"),shine=texture(child,"BACKGROUND",-4),
            under=texture(child,"BACKGROUND",-4),label=label(child),line=texture(child,"ARTWORK")}
        ui.groups[index]=g; return g
    end
    local function hideGroup(g) g.fill.SetShown(false); g.edge.SetShown(false); g.shine:Hide(); g.under:Hide(); g.label:Hide(); g.line:Hide() end
    -- Itens de um grupo: linhas, indicadores (três colunas) e perfis prontos (duas colunas).
    local function renderGroup(index,groupSpec,x,y,width,used)
        local L,theme=st.layout,st.theme
        local u,px=L.u,L.px
        local g=group(index)
        local padX=.9*u
        local inner=width-2*padX
        local top=y+.15*u
        local cursor=top
        if groupSpec.title then
            cursor=cursor+.5*u
            anchor(g.label,child,x+padX,cursor)
            local lw,lh=ts.line(g.label,upper(groupSpec.title),"winGroup",theme.inkGroup)
            g.label.nerdContrastBg=addon.DialogueThemes.Surface(theme)
            if lw>inner then
                g.label:SetWordWrap(true); lh=ts.text(g.label,upper(groupSpec.title),"winGroup",inner); ink(g.label,theme.inkGroup); lw=inner
            end
            local lineX=x+padX+lw-1+.4*u
            g.line:Show(); anchor(g.line,child,lineX,cursor+lh/2,math.max(px,x+width-padX-lineX),px)
            Kit.horizontal(g.line,theme.metal,.45,theme.metal,0)
            cursor=cursor+lh+.1*u
        else g.label:Hide(); g.line:Hide() end
        local items=groupSpec.items
        local i=1
        local first=true
        while i<=#items do
            local entry=items[i]; local spec=entry.spec
            if spec.kind=="indicator" or spec.style=="card" then
                local card=spec.style=="card"
                local limit=card and 2 or 3
                local count=1
                while count<limit and items[i+count] and (card and items[i+count].spec.style=="card" or not card and items[i+count].spec.kind=="indicator") do count=count+1 end
                local gap=.4*u
                local cardWidth=(inner-(limit-1)*gap)/limit
                cursor=cursor+(first and .2*u or .45*u)
                local maxHeight=0
                for column=1,count do
                    local item=items[i+column-1]
                    local r=row(item.index); r.spec=item.spec; r:Show(); used[item.index]=true
                    r.badge:Hide(); r.badgeFill.SetShown(false); r.badgeEdge.SetShown(false); r.description:Hide(); r.rule:Hide(); r.title:Hide(); r.value:Hide()
                    anchor(r,child,x+padX+(column-1)*(cardWidth+gap),cursor)
                    if card then
                        if r.stat then r.stat.fill.SetShown(false); r.stat.edge.SetShown(false) end
                        local b=control(r); anchor(b,r,0,0)
                        local _,height=arrangeControl(r,b,cardWidth)
                        r:SetSize(cardWidth,height); maxHeight=math.max(maxHeight,height)
                        st.focusables[#st.focusables+1]={widget=b,row=r}
                    else
                        if r.widgets then for _,w in pairs(r.widgets) do w:Hide() end end
                        r.stat=r.stat or {fill=Kit.roundRect(r,"BACKGROUND",0),edge=Kit.ringRect(r,"BORDER",0,"ring9_1")}
                        local pad=.35*u
                        anchor(r.value,r,pad,pad)
                        local vh=ts.text(r.value,display(r.spec.value),"winStat",cardWidth-2*pad); ink(r.value,theme.ink)
                        anchor(r.title,r,pad,pad+vh)
                        local hh=ts.text(r.title,r.spec.title,"winStatNote",cardWidth-2*pad); ink(r.title,theme.inkSoft)
                        local height=2*pad+vh+hh
                        maxHeight=math.max(maxHeight,height); r:SetSize(cardWidth,height)
                    end
                end
                for column=1,count do
                    local r=ui.rows[items[i+column-1].index]; r:SetHeight(maxHeight)
                    if card then
                        local b=r.widgets.card; b:SetHeight(maxHeight)
                        b.fill.Place(0,0,cardWidth,maxHeight,.5*u); b.edge.Place(0,0,cardWidth,maxHeight,.5*u,px)
                        b.bar:SetHeight(maxHeight); b.paint()
                    else
                        r.stat.fill.SetShown(true); r.stat.edge.SetShown(true)
                        r.stat.fill.Place(0,0,cardWidth,maxHeight,.5*u); r.stat.fill.Color("000000",.25)
                        r.stat.edge.Place(0,0,cardWidth,maxHeight,.5*u,px); r.stat.edge.Color("ffffff",.06)
                    end
                end
                cursor=cursor+maxHeight+.45*u; i=i+count; first=false
            else
                local r=row(entry.index); used[entry.index]=true
                if r.stat then r.stat.fill.SetShown(false); r.stat.edge.SetShown(false) end
                cursor=cursor+renderRow(r,spec,x+padX,cursor,inner,first); i=i+1; first=false
            end
        end
        local height=cursor+.2*u-y
        g.fill.SetShown(true); g.fill.Place(x,y,width,height,.55*u)
        g.fill.Color(theme.glass and "1a1626" or "000000",theme.glass and .32 or .3,theme.glass and "141020" or "000000",theme.glass and .22 or .2)
        g.edge.SetShown(true); g.edge.Place(x,y,width,height,.55*u,px); g.edge.Color("000000",.5)
        g.shine:Show(); anchor(g.shine,child,x+.55*u,y+px,width-1.1*u,px); tint(g.shine,"ffffff",.05)
        g.under:Show(); anchor(g.under,child,x+.55*u,y+height,width-1.1*u,px); tint(g.under,theme.metal,.16)
        return height
    end
    -- Página: cabeçalho (título .8u e frase), grupos em uma ou duas colunas (duas só quando cada uma cabe 48em).
    local function renderPage()
        local L,t,theme=st.layout,st.t,st.theme
        local snapshot=st.snapshot
        local u,px=L.u,L.px
        local width=st.pageWidth
        local header=snapshot.header
        st.focusables={}
        local y=0
        ui.pageBadgeFill.SetShown(false); ui.pageBadgeEdge.SetShown(false); ui.pageBadge:Hide()
        if snapshot.searching then
            ui.pageTitle:Hide(); ui.pageLead:Hide()
        else
            anchor(ui.pageTitle,child,0,0)
            local titleWidth,titleHeight=ts.line(ui.pageTitle,header.title,"winPage",theme.ink)
            titleWidth=math.min(titleWidth,width)
            local badgeWidth=0
            if header.soon then badgeWidth=measure(upper(addon.Text.configSoon),"winBadge")+2*.26/.28*t.winBadge+.4*u end
            local leadLeft=titleWidth-1+badgeWidth+.8*u
            local leadRoom=width-leadLeft
            local leadNatural=measure(header.description or "","winLead")
            local beside=leadRoom>=math.min(leadNatural,16*t.winLead)
            local leadWidth=beside and leadRoom or width
            anchor(ui.pageLead,child,0,0)
            local leadHeight=ts.text(ui.pageLead,header.description,"winLead",leadWidth,1.35); ink(ui.pageLead,theme.inkSoft)
            local headerHeight
            if beside then
                headerHeight=math.max(titleHeight,leadHeight)
                anchor(ui.pageTitle,child,0,headerHeight-titleHeight)
                anchor(ui.pageLead,child,leadLeft,headerHeight-leadHeight-.06*u)
            else
                headerHeight=titleHeight+.2*u+leadHeight
                anchor(ui.pageTitle,child,0,0); anchor(ui.pageLead,child,0,titleHeight+.2*u)
            end
            if header.soon then
                ui.pageBadge:Show()
                local by=(beside and headerHeight-titleHeight or 0)+(titleHeight-t.winBadge*NORMAL)/2
                badge(ui.pageBadge,ui.pageBadgeFill,ui.pageBadgeEdge,child,titleWidth-1+.4*u,by)
            end
            y=headerHeight+.15*u+.75*u
        end
        -- Grupos na ordem das opções; opções sem grupo formam um grupo sem título.
        local groups={}
        for index,spec in ipairs(snapshot.options) do
            local last=groups[#groups]
            if not last or last.title~=spec.group then
                last={title=spec.group,items={},wide=false}; groups[#groups+1]=last
            end
            last.items[#last.items+1]={spec=spec,index=index}
            if spec.fullWidth or spec.swatches or spec.multiline or spec.style=="card" or spec.kind=="indicator" then last.wide=true end
        end
        local em=t.winRow*.46/.48
        local twoColumns=width>=96*em and not snapshot.searching
        local gap=.75*u
        local columnWidth=twoColumns and (width-gap)/2 or width
        local used={}
        local pendingHeight,column=0,0
        for index,groupSpec in ipairs(groups) do
            if not twoColumns or groupSpec.wide then
                if column==1 then y=y+pendingHeight+gap; column=0 end
                y=y+renderGroup(index,groupSpec,0,y,width,used)+gap
            elseif column==0 then
                pendingHeight=renderGroup(index,groupSpec,0,y,columnWidth,used); column=1
            else
                local h=renderGroup(index,groupSpec,columnWidth+gap,y,columnWidth,used)
                y=y+math.max(pendingHeight,h)+gap; column=0
            end
        end
        if column==1 then y=y+pendingHeight+gap end
        for i=#groups+1,#ui.groups do hideGroup(ui.groups[i]) end
        for i=1,#ui.rows do if not used[i] then ui.rows[i]:Hide() end end
        if snapshot.searching and #snapshot.options==0 then
            anchor(ui.empty,child,0,2*u)
            local h=ts.text(ui.empty,addon.Text.configEmpty,"winEmpty",width); ink(ui.empty,theme.inkSoft); ui.empty:SetJustifyH("CENTER")
            y=2*u+h+2*u
        else ui.empty:Hide() end
        child:SetWidth(width); child:SetHeight(math.max(px,y-gap+px))
    end
    -- Índice (.cw-nav): grupos em caixa alta e capítulos com ícone, nome e contador.
    -- Capítulo sem nenhuma opção com efeito: a pílula do contador diz "em breve" em vez de "0".
    local function countText(spec)
        local count=spec.count or 0
        return count>0 and tostring(count) or addon.Text.configSoon
    end
    local function navMetrics()
        local size=st.t.winNav
        return {padX=.55/.47*size,padY=.4/.47*size,icon=.68/.47*size,gap=.5/.47*size,radius=.42/.47*size,pill=.28/.32*st.t.winCount}
    end
    local function navNeeded()
        local m=navMetrics()
        local widest=0
        for _,spec in ipairs(st.snapshot.chapters) do
            local w=m.padX*2+m.icon+m.gap+measure(spec.title,"winNavCurrent")+m.gap+measure(countText(spec),"winCount")+2*m.pill
            widest=math.max(widest,w)
        end
        return widest+.75*st.layout.u+.6*st.layout.u
    end
    local function renderNav(navWidth,bodyHeight)
        local L,t,theme=st.layout,st.t,st.theme
        local snapshot=st.snapshot
        local u,px=L.u,L.px
        local m=navMetrics()
        anchor(ui.navFill,body,0,0,navWidth,bodyHeight); Kit.horizontal(ui.navFill,theme.glass and "1a1626" or "000000",theme.glass and .3 or .26,theme.glass and "1a1626" or "000000",theme.glass and .18 or .14)
        anchor(ui.navLine,body,navWidth,0,px,bodyHeight); tint(ui.navLine,"000000",.55)
        anchor(ui.navLine2,body,navWidth+px,0,px,bodyHeight); tint(ui.navLine2,theme.metal,.14)
        local listWidth=navWidth-.75*u-.6*u
        anchor(indexScroll,body,.75*u,.8*u,listWidth,bodyHeight-1.6*u); indexChild:SetWidth(listWidth)
        st.geometry.navTop,st.geometry.navWidth=.8*u,navWidth
        -- Como a Tela 2 em largura estreita (.cw-nav em{display:none}): se algum nome não cabe ao lado da pílula,
        -- o índice inteiro mostra só os nomes.
        local showCounts=true
        for _,spec in ipairs(snapshot.chapters) do
            if m.padX*2+m.icon+m.gap+measure(spec.title,"winNavCurrent")+m.gap+measure(countText(spec),"winCount")+2*m.pill>listWidth then
                showCounts=false
            end
        end
        st.geometry.navCounts=showCounts
        local y,partIndex=0,0
        for index,spec in ipairs(snapshot.chapters) do
            if spec.part then
                partIndex=partIndex+1
                local part=ui.parts[partIndex]
                if not part then part=label(indexChild); ui.parts[partIndex]=part end
                y=y+(partIndex>1 and .55*u or 0)
                anchor(part,indexChild,.5*u,y)
                local _,height=ts.line(part,upper(spec.part),"winNavGroup",theme.inkNavGroup)
                part.nerdContrastBg=addon.DialogueThemes.Surface(theme)
                y=y+height+.12*u
            end
            local b=ui.nav[index]
            if not b then
                b=CreateFrame("Button",nil,indexChild); b:RegisterForClicks("LeftButtonUp")
                b.glow=texture(b,"BACKGROUND",-2,"soft"); b.fill=Kit.roundRect(b,"BACKGROUND",0); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
                b.bar=texture(b,"BORDER",1)
                b.iconGlow=texture(b,"ARTWORK",-1,"soft"); b.icon=texture(b,"ARTWORK",0,"icon_n_cog")
                b.label=label(b); b.count=label(b); b.pill=Kit.ringRect(b,"ARTWORK",0,"ring9_1")
                ui.nav[index]=b
                hover(b,function(self) if self.paint then self.paint() end end)
            end
            b:Show(); anchor(b,indexChild,0,y)
            local current=spec.id==snapshot.chapter and not snapshot.searching
            local lineHeight=t.winNav*NORMAL
            local height=math.ceil(math.max(lineHeight,m.icon)+2*m.padY)
            b:SetSize(listWidth,height)
            local art=addon.BookArt[ICONS[spec.id] or "icon_n_cog"] or addon.BookArt.icon_n_cog
            b.icon:SetTexture(art.path); anchor(b.icon,b,m.padX,(height-m.icon)/2,m.icon,m.icon)
            local gi=m.icon*1.9
            anchor(b.iconGlow,b,m.padX+m.icon/2-gi/2,height/2-gi/2,gi,gi)
            local pillX=listWidth-m.padX+m.gap
            if showCounts then
                local cw,chh=ts.line(b.count,countText(spec),"winCount",theme.inkBadge)
                b.count.nerdContrastBg=theme.badgeBg
                local pillWidth=cw-1+2*m.pill
                pillX=listWidth-m.padX-pillWidth
                anchor(b.count,b,pillX+m.pill,(height-chh)/2)
                b.pill.Place(pillX,(height-chh)/2,pillWidth,chh,chh/2,px); b.pill.Color(theme.badgeBg,1)
            end
            b.count:SetShown(showCounts); b.pill.SetShown(showCounts)
            local labelLeft=m.padX+m.icon+m.gap
            anchor(b.label,b,labelLeft,(height-lineHeight)/2)
            local lw=ts.line(b.label,spec.title,current and "winNavCurrent" or "winNav",current and theme.ink or theme.inkSoft)
            local room=pillX-m.gap-labelLeft
            if lw>room then b.label:SetWidth(math.max(1,room)) end
            b.fill.Place(0,0,listWidth,height,m.radius); b.edge.Place(0,0,listWidth,height,m.radius,px); b.edge.Color(theme.metal,.26)
            anchor(b.bar,b,0,m.radius*.5,math.max(px,.12*u),height-m.radius); tint(b.bar,theme.metalHi)
            local g=.4*u
            anchor(b.glow,b,-g,-g,listWidth+2*g,height+2*g)
            b.paint=function()
                if current then b.fill.SetShown(true); Kit.horizontal(b.fill.s[2],theme.seal,.6,theme.seal,.14)
                    for _,tex in ipairs(b.fill.c) do tint(tex,theme.seal,.45) end
                    Kit.horizontal(b.fill.s[1],theme.seal,.55,theme.seal,.18); Kit.horizontal(b.fill.s[#b.fill.s],theme.seal,.55,theme.seal,.18)
                    -- Pintura à mão: a próxima Color/Stops não pode ser pulada pela memória do retângulo (Window.lua).
                    b.fill.paintKey=nil
                else b.fill.SetShown(b.hovered==true); b.fill.Color("ffffff",.05) end
                b.edge.SetShown(current); b.bar:SetShown(current); b.glow:Hide()
                b.iconGlow:SetShown(current); tint(b.iconGlow,theme.glow,.35)
                tint(b.icon,(current or b.hovered) and theme.ink or theme.inkSoft,(current or b.hovered) and 1 or .62)
                ink(b.label,(current or b.hovered) and theme.ink or theme.inkSoft)
            end
            b.paint(); b.current=current; b.radius=m.radius
            local id=spec.id; b:SetScript("OnClick",safe(function()
                menu:Hide(); optionScroll:SetVerticalScroll(0); st.focus=nil
                if st.query~="" then st.query=""; search:SetText(""); search:ClearFocus(); callbacks.Search("") end
                callbacks.Select(id)
            end))
            y=y+height+.08*u
        end
        for index=partIndex+1,#ui.parts do ui.parts[index]:Hide() end
        for index=#snapshot.chapters+1,#ui.nav do ui.nav[index]:Hide() end
        indexChild:SetHeight(math.max(px,y-.08*u)); indexScroll:UpdateScrollChildRect()
    end
    -- Rodapé: medidas antes da janela (a altura entra na moldura) e posições depois.
    local function footerLayout(innerWidth)
        local L,t,theme=st.layout,st.t,st.theme
        local u=L.u
        local f={}
        f.ew,f.bh=formatButton(footerButtons.edit,addon.Text.configEdit,false,"icon_n_move")
        f.rw=formatButton(footerButtons.reset,addon.Text.configReset,false,"icon_n_reset")
        f.cw=formatButton(footerButtons.back,addon.Text.configBack,true)
        f.actGap=.35*u
        f.actions=f.ew+f.rw+f.cw+2*f.actGap
        f.icon=.6/.4*t.winSaved; f.iconGap=.35/.4*t.winSaved
        f.savedWidth=f.icon+f.iconGap+measure(st.note or addon.Text.configSaved,"winSaved")
        f.profileName=st.snapshot.profile or ""
        if st.snapshot.pending then f.profileName=f.profileName.." · pendente" end
        f.profileIcon=.5/.38*t.winProfile; f.profileGap=.3/.38*t.winProfile
        f.profileWidth=f.profileName~="" and (.8*u+f.profileIcon+f.profileGap+measure(addon.Text.configProfile,"winProfile")+.25*t.winProfile+measure(f.profileName,"winProfileName")) or 0
        local inner=innerWidth-2*L.footX
        f.inner=inner
        f.stacked=f.savedWidth+f.profileWidth+u+f.actions>inner
        local infoHeight=math.max(t.winSaved*NORMAL,f.icon)
        f.infoHeight=infoHeight
        f.content=f.stacked and infoHeight+.4*u+f.bh or math.max(infoHeight,f.bh)
        -- Sem espaço nem para a linha de ações: os botões quebram em duas linhas.
        f.actionsWrap=f.actions>inner
        if f.actionsWrap then f.content=infoHeight+.4*u+f.bh*2+f.actGap end
        f.height=math.ceil(2*L.footY+f.content)
        return f
    end
    function v.PaintSaved()
        local f,L,theme,t=st.footer,st.layout,st.theme,st.t
        if not f then return end
        local text=st.note or addon.Text.configSaved
        local width=ts.line(ui.saved,text,"winSaved",theme.inkSoft)
        local x=f.savedX
        local y=f.infoY
        local p=st.pulse<1 and st.pulse or 1
        local scale=1+.35*(p<.4 and p/.4 or (1-p)/.6)
        if p>=1 then scale=1 end
        local size=f.icon*scale
        anchor(ui.savedIcon,foot,x+f.icon/2-size/2,y+f.infoHeight/2-size/2,size,size); tint(ui.savedIcon,theme.accent)
        local g=f.icon*2.2
        anchor(ui.savedGlow,foot,x+f.icon/2-g/2,y+f.infoHeight/2-g/2,g,g); tint(ui.savedGlow,theme.accent,.35)
        anchor(ui.saved,foot,x+f.icon+f.iconGap,y+(f.infoHeight-t.winSaved*NORMAL)/2)
        if f.stacked then
            -- Linha centrada: recentra o conjunto salvo + perfil quando o texto do aviso muda.
            local total=f.icon+f.iconGap+width+f.profileWidth
            local shift=(f.inner-total)/2+L.footX-x
            if math.abs(shift)>.5 then f.savedX=x+shift; return v.PaintSaved() end
        end
        f.savedEnd=x+f.icon+f.iconGap+width
    end
    local function renderFooter(f,innerWidth)
        local L,t,theme=st.layout,st.t,st.theme
        local u=L.u
        st.footer=f
        local y=L.footY
        f.infoY=f.stacked and y or y+(f.content-f.infoHeight)/2
        f.savedX=L.footX
        v.PaintSaved()
        -- Perfil (.cw-prof): ícone de metal, "Perfil:" e o nome em seminegrito.
        local showProfile=f.profileWidth>0
        ui.profileIcon:SetShown(showProfile); ui.profileLabel:SetShown(showProfile); ui.profileName:SetShown(showProfile)
        if showProfile then
            local px0=f.savedEnd+.8*u
            local cy=f.infoY+f.infoHeight/2
            anchor(ui.profileIcon,foot,px0,cy-f.profileIcon/2,f.profileIcon,f.profileIcon); tint(ui.profileIcon,theme.metal)
            local lx=px0+f.profileIcon+f.profileGap
            local lw=ts.line(ui.profileLabel,addon.Text.configProfile,"winProfile",theme.inkSoft)
            anchor(ui.profileLabel,foot,lx,cy-t.winProfile*NORMAL/2)
            ts.line(ui.profileName,f.profileName,"winProfileName",theme.ink)
            anchor(ui.profileName,foot,lx+lw-1+.25*t.winProfile,cy-t.winProfileName*NORMAL/2)
        end
        local buttons=footerButtons
        local by=f.stacked and y+f.infoHeight+.4*u or y+(f.content-f.bh)/2
        if f.actionsWrap then
            -- Duas linhas: Modo de edição e Restaurar em cima, Concluir embaixo, centrados.
            local first=f.ew+f.actGap+f.rw
            local bx=(innerWidth-first)/2
            anchor(buttons.edit,foot,bx,by); anchor(buttons.reset,foot,bx+f.ew+f.actGap,by)
            anchor(buttons.back,foot,(innerWidth-f.cw)/2,by+f.bh+f.actGap)
        else
            local bx=f.stacked and (innerWidth-f.actions)/2 or innerWidth-L.footX-f.actions
            anchor(buttons.edit,foot,bx,by); bx=bx+f.ew+f.actGap
            anchor(buttons.reset,foot,bx,by); bx=bx+f.rw+f.actGap
            anchor(buttons.back,foot,bx,by)
        end
    end
    local function renderSearch(width,height)
        local L,t,theme=st.layout,st.t,st.theme
        local u,px=L.u,L.px
        local size=t.winSearch
        local radius=math.min(.45/.44*size,height/2)
        ui.searchBox.Place(0,0,width,height,radius); ui.searchBox.Color("000000",.42)
        ui.searchEdge.Place(0,0,width,height,radius,px)
        local icon=.62/.44*size
        anchor(ui.searchIcon,slot,.5/.44*size,(height-icon)/2,icon,icon)
        local g=.5*u
        anchor(ui.searchGlow,slot,-g,-g,width+2*g,height+2*g)
        local left,right=1.45/.44*size,.6/.44*size
        anchor(search,slot,0,0,width,height); search:SetTextInsets(left,right,0,0)
        ts.font(search,"winSearch",theme.ink); search:SetMaxLetters(60)
        if not search:HasFocus() and search:GetText()~=st.query then search:SetText(st.query or "") end
        -- 0.55.1: texto de exemplo no papel do corpo e na tinta Themes.HintInk, opaca (contraste ≥ 4,5:1; antes, alfa .75).
        ui.searchHint.nerdHint=true
        local hintWidth=ts.line(ui.searchHint,addon.Text.configSearch,"winSearch",addon.DialogueThemes.HintInk(theme),1)
        anchor(ui.searchHint,slot,left,(height-size*NORMAL)/2)
        ui.searchHint:SetWidth(math.max(1,math.min(hintWidth,width-left-right)))
        search.paint=function()
            local focused=search.focused==true
            ui.searchEdge.Color(focused and theme.metalHi or theme.metal,focused and 1 or .3)
            ui.searchGlow:SetShown(focused); tint(ui.searchGlow,theme.glow,.35)
            tint(ui.searchIcon,focused and theme.ink or theme.inkSoft,focused and 1 or .85)
            ui.searchHint:SetShown((search:GetText() or "")=="" and not focused)
        end
        search.paint()
    end
    local function renderConfirm()
        local L,theme=st.layout,st.theme
        local u,px=L.u,L.px
        local kind=st.confirmKind
        confirm:Show(); confirm:SetAlpha(0) -- visível com alfa zero para as medidas nativas existirem.
        local width=math.min(18*u,st.geometry.innerWidth*.8)
        local pad=.9*u
        confirmPanel:SetSize(width,10*u); confirmPanel:ClearAllPoints(); confirmPanel:SetPoint("CENTER",confirm,"CENTER",0,0)
        anchor(ui.confirmTitle,confirmPanel,pad,pad)
        local title=kind and addon.Text.configConfirmTitles[kind] or ""
        local text=kind and addon.Text.configConfirmTexts[kind] or ""
        local th=ts.text(ui.confirmTitle,title,"winPage",width-2*pad); ink(ui.confirmTitle,theme.ink)
        anchor(ui.confirmText,confirmPanel,pad,pad+th+.3*u)
        local bh=ts.text(ui.confirmText,text,"winLead",width-2*pad,1.4); ink(ui.confirmText,theme.inkSoft)
        local aw=formatButton(accept,kind and addon.Text.configConfirmAccept[kind] or addon.Text.configAccept,true)
        local cw=formatButton(cancel,addon.Text.configCancel,false)
        local by=pad+th+.3*u+bh+.7*u
        anchor(cancel,confirmPanel,width-pad-cw,by); anchor(accept,confirmPanel,width-pad-cw-.35*u-aw,by)
        local height=by+accept:GetHeight()+pad
        confirmPanel:SetHeight(height)
        ui.confirmBase.Place(0,0,width,height,.72*L.uo); ui.confirmBase.Color(theme.cover1,theme.glass and .92 or 1,theme.tray,theme.glass and .96 or 1)
        ui.confirmEdge.Place(0,0,width,height,.72*L.uo,math.max(px,.08*u)); ui.confirmEdge.Color(theme.metal,.7)
        confirm:SetAlpha(1); if not st.confirmation then confirm:Hide() end
    end
    -- Foco de teclado: contorno de 2 px no brilho do tema, 2 px fora do controle, raio do controle + 2.
    local function paintFocus()
        if InCombatLockdown() then return end
        ui.focusRing.SetShown(false)
        for _,ring in pairs(ui.focusRings) do ring.SetShown(false) end
        local item=st.focus and st.focusables[st.focus]
        if not item or not st.layout or not item.widget:IsShown() then return end
        local L=st.layout
        local w=item.widget
        local offset,widthLine=2*L.px,2*L.px
        local radius=(w.radius or 0)+offset
        local name=radius>0 and Kit.Ring(widthLine,radius) or "ring5_2"
        local ring=ui.focusRings[name]
        if not ring then ring=Kit.ringRect(focusFrame,"OVERLAY",0,name); ui.focusRings[name]=ring end
        ring.SetShown(true)
        ring.Place(-offset,-offset,w:GetWidth()+2*offset,w:GetHeight()+2*offset,radius,widthLine,w)
        ring.Color(st.theme.glow,1)
    end
    v.PaintFocus=paintFocus
    local function render()
        local dimensions=addon.DiagnosticAPI.Dimensions(UIParent,root)
        st.layout=assert(addon.ConfigurationBook.Layout(dimensions.viewportWidth,dimensions.viewportHeight),"layout_unavailable")
        st.t=addon.FontAPI.Scale(st.snapshot.textSize)
        st.geometry={}
        -- Uma sondagem de prontidão por face da Noto Sans serve a todos os tamanhos.
        for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,st.t.body) end
        local L,t=st.layout,st.t
        local innerWidth=L.width-2*L.rim
        local footer=footerLayout(innerWidth)
        local searchHeight=math.ceil(t.winSearch*NORMAL+2*.36/.44*t.winSearch)
        local searchWidth=math.min(L.search,innerWidth*.34)
        local geometry=win.Render({layout=L,theme=st.theme,sizes=t,type=ts,title=addon.Text.configBrand,subtitle=addon.Text.configBrandNote,
            slotWidth=searchWidth,slotHeight=searchHeight,footHeight=footer.height})
        for key,value in pairs(geometry) do st.geometry[key]=value end
        win.SetMotion(st.motion,st.dust)
        renderSearch(searchWidth,searchHeight)
        renderFooter(footer,innerWidth)
        local navWidth=math.min(math.max(L.nav,navNeeded()),innerWidth*.42)
        renderNav(navWidth,geometry.bodyHeight)
        local pagesWidth=innerWidth-navWidth
        st.pageWidth=pagesWidth-2*L.pageSide
        st.geometry.pageTop=L.pageTop
        renderPage()
        local pageHeight=geometry.bodyHeight-L.pageTop-L.pageBottom
        anchor(optionScroll,body,navWidth+L.pageSide,L.pageTop,st.pageWidth,pageHeight)
        st.geometry.pageX=navWidth+L.pageSide
        optionScroll:UpdateScrollChildRect()
        optionScroll:SetVerticalScroll(math.min(optionScroll:GetVerticalScroll(),optionScroll:GetVerticalScrollRange()))
        local buttons=footerButtons
        st.focusables[#st.focusables+1]={widget=buttons.edit}; st.focusables[#st.focusables+1]={widget=buttons.reset}
        st.focusables[#st.focusables+1]={widget=buttons.back}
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
    -- Animações (Animações ligada): a janela sobe .6u e aparece (.45 s e .3 s); a página entra .5u à direita (cwTurn,
    -- .35 s); o visto do salvo pulsa (.6 s). O aviso do rodapé volta ao texto padrão depois do prazo.
    local function ease(p) return 1-(1-p)^3 end
    local function placeOpening()
        if not st.layout then return end
        local p=ease(math.min(1,st.elapsed/.45))
        win.Offset(-.6*st.layout.u*(1-p),math.min(1,st.elapsed/.3))
    end
    local function placeTurn()
        if not st.layout or not st.geometry.pageX then return end
        local shift=.5*st.layout.u*(1-ease(st.turn))
        optionScroll:ClearAllPoints(); optionScroll:SetPoint("TOPLEFT",body,"TOPLEFT",st.geometry.pageX+shift,-st.layout.pageTop)
    end
    function v.Update(_,delta)
        if InCombatLockdown() then return end
        delta=delta or 0
        if st.elapsed<.45 then st.elapsed=math.min(.45,st.elapsed+delta); placeOpening() end
        if st.turn<1 then st.turn=math.min(1,st.turn+delta/.35); placeTurn() end
        if st.pulse<1 then st.pulse=math.min(1,st.pulse+delta/.6); v.PaintSaved() end
        if st.noteLeft>0 then
            st.noteLeft=st.noteLeft-delta
            if st.noteLeft<=0 then st.noteLeft=0; st.note=nil; if st.layout then v.PaintSaved() end end
        end
        if st.elapsed>=.45 and st.turn>=1 and st.pulse>=1 and st.noteLeft<=0 then root:SetScript("OnUpdate",nil) end
    end
    local function animating() return st.elapsed<.45 or st.turn<1 or st.pulse<1 or st.noteLeft>0 end
    -- Foco por teclado (Tab): percorre os controles da página e o rodapé; setas mudam o controle em foco.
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
            if value~=spec.value then write(spec,value) end
        elseif spec.kind=="select" then
            local values=spec.definition.values or {}
            local position
            for i,choice in ipairs(values) do if choice.value==spec.value then position=i end end
            local target=values[math.max(1,math.min(#values,(position or 0)+delta))]
            if target and target.value~=spec.value then write(spec,target.value) end
        elseif spec.kind=="switch" then
            if (delta>0)~=(spec.value==true) then write(spec,delta>0) end
        end
        return true
    end
    local function activate()
        local item=focused(); if not item then return false end
        if not item.row then local handler=item.widget:GetScript("OnClick"); if handler then handler(item.widget) end; return true end
        local spec=item.row.spec
        if not spec.enabled then return true end
        if spec.kind=="switch" then write(spec,not spec.value)
        elseif spec.kind=="action" then local handler=item.widget:GetScript("OnClick"); if handler then handler(item.widget) end
        elseif spec.kind=="select" and not spec.segmented and not spec.swatches then openMenu(item.widget,item.row) end
        return true
    end
    function v.IsOpen() return root:IsShown() end
    function v.Pending(destination)
        if not st.snapshot or not st.snapshot.profile then return end
        ui.profileName:SetText(st.snapshot.profile..(destination and " · pendente" or ""))
    end
    function v.SuspendProtected()
        menu:Hide()
        for _,row in ipairs(ui.rows) do
            if row:IsShown() and row.spec and row.spec.protected then
                row.spec.enabled=false
                local widget=row.widgets and row.widgets[widgetKind(row.spec)]
                if widget then
                    if widget.items then for _,item in ipairs(widget.items) do item:SetEnabled(false) end
                    elseif row.spec.kind=="slider" then widget:Disable()
                    else widget:SetEnabled(false) end
                end
            end
        end
    end
    function v.Open()
        if not root:IsShown() then st.elapsed=st.motion and 0 or .45; st.focus=nil; st.turn=1 end
        root:Show(); win.Show(); addon.Window.Keyboard(root,true)
    end
    function v.Hide()
        for _,item in ipairs(ui.rows) do if item.widgets and item.widgets.text then item.widgets.text:ClearFocus() end end
        search:ClearFocus()
        st.pending=false; root:SetScript("OnUpdate",nil); addon.Window.Keyboard(root,false)
        root:Hide(); menu:Hide(); st.confirmation=nil; confirm:Hide(); st.note=nil; st.noteLeft=0
    end
    function v.Render(input,newTheme)
        local keep=st.snapshot and input and st.snapshot.chapter==input.chapter and (st.snapshot.searching==true)==(input.searching==true)
        local turned=st.snapshot and input and (st.snapshot.chapter~=input.chapter)
        st.snapshot,st.theme=input,newTheme; st.rendering=true
        st.motion=input.motion~=false; st.dust=input.dust~=false
        if input.query~=nil and not search:HasFocus() then st.query=input.query end
        if not st.motion then st.elapsed=.45; st.turn=1; st.pulse=1 end
        if not keep then st.focus=nil end
        content:SetAlpha(0); ui.waiting:Hide(); ui.loading:Hide()
        local ok,fault=addon.DiagnosticAPI.Try(render)
        st.rendering=false
        if not ok then
            if fault.message~="font_pending" then addon.DiagnosticAPI.Raise(fault,"configuration_error") end
            st.pending=true; ui.waiting:Show(); ui.loading:Show(); ink(ui.loading,newTheme and newTheme.ink or "f3e9d2")
            if not st.confirmation then confirm:Hide() end
        else
            st.pending=false; content:SetAlpha(1)
            if st.focus and st.focus>#st.focusables then st.focus=nil end
            paintFocus()
            if turned and st.motion then st.turn=0 end
            placeTurn()
        end
        if st.layout then
            placeOpening()
            if animating() then root:SetScript("OnUpdate",addon.Performance.Wrap("ConfigurationView.OnUpdate2",safe(v.Update),root)) end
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
    local pass=addon.Window.PassKey
    root:SetScript("OnKeyDown",safe(function(_,key)
        pass(root,true)
        local typing=GetCurrentKeyBoardFocus()
        if key=="ESCAPE" then
            if confirm:IsShown() then st.confirmation=nil; confirm:Hide()
            elseif menu:IsShown() then menu:Hide()
            elseif st.query~="" and not typing then st.query=""; search:SetText(""); callbacks.Search("")
            else callbacks.Close() end
            pass(root,false)
        elseif typing or confirm:IsShown() then return
        elseif key=="TAB" then
            menu:Hide(); v.MoveFocus(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1); pass(root,false)
        elseif (key=="LEFT" or key=="RIGHT") and focused() then
            adjust(key=="LEFT" and -1 or 1); pass(root,false)
        elseif (key=="ENTER" or key=="SPACE") and focused() then
            activate(); pass(root,false)
        elseif (key=="UP" or key=="DOWN") and focused() then
            v.MoveFocus(key=="UP" and -1 or 1); pass(root,false)
        elseif key=="UP" or key=="DOWN" then
            menu:Hide(); optionScroll:SetVerticalScroll(0); callbacks.Move(key=="UP" and -1 or 1); pass(root,false)
        end
    end))
    root:SetScript("OnKeyUp",function() pass(root,true) end)
    -- A janela não cobre mais a tela: a lista aberta fecha no clique em qualquer outro lugar.
    menu:SetScript("OnShow",function() menu:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnHide",function() menu:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnEvent",function()
        if not menu:IsMouseOver() and not (ui.opener and ui.opener:IsMouseOver()) then menu:Hide() end
    end)
    function v.Surface() return root end
    -- Inspeção (autoteste e geometria): janela, índice, página, rodapé, busca e o tema aplicado.
    function v.Parts()
        local parts=win.Parts()
        return {root=root,window=parts,frame=parts.frame,content=parts.content,head=parts.head,body=body,footer=foot,
            index=indexScroll,page=optionScroll,search=search,layout=st.layout,text=st.t,buttons=footerButtons,nav=ui.nav,
            rows=ui.rows,saved=ui.saved,theme=st.theme and st.theme.key}
    end
    root:SetScript("OnHide",function()
        root:SetScript("OnUpdate",nil); addon.Window.Keyboard(root,false)
        if addon.SelfTestAPI then addon.SelfTestAPI.InterfaceClosed() end
    end)
    root:SetScript("OnSizeChanged",safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end))
    addon.FontAPI.Watch(safe(function() if root:IsShown() and not st.rendering then callbacks.Ready() end end,"configuration_fonts"),"configuration")
    return v
end
