local _,addon=...
-- Janela do organizador dos bancos (0.33.0; Tela 9, Identidade/tela-9-organizador.html e .js; Roadmap 3.25;
-- Dev/Organização-dos-bancos.md). Substitui a aba Organizar mínima da 0.31.0 na janela Itens da conta.
-- Moldura reutilizável da Identidade (Integration/Window.lua) e peça própria ("bankOrganizer": escala e posição por perfil,
-- como as outras peças). Cinco seções, como no mockup (renderMapa, renderAba e nameBlock, renderCategorias e storeText,
-- renderPrevia, renderExec): Mapa dos bancos, Editar a aba, Categorias, Antes e depois, Execução.
-- Dados: Integration/BankOrganizer.lua (modelo, regras, plano, execução, nome e ícone) e Integration/AccountInventory.lua.
-- Regras: só frames comuns do NerdWow (nada seguro); teclado completo fora de combate (Tab, Shift+Tab, setas, Home, End,
-- Page Up, Page Down, Enter, Espaço, Esc, Ctrl+Tab); cada controle tem um rótulo falado (o WoW não lê quadros de addon:
-- o rótulo aparece na dica do foco e, com a opção "Ler o foco em voz alta", na voz do jogo, C_VoiceChat.SpeakText).
-- Durante a execução só a barra, a linha da situação e o passo atual mudam (W.Progress), sem redesenhar a janela.
local W={}
addon.BankOrganizerWindow=W
local Kit=addon.Window.Kit
local Q=addon.ItemQuality
local O=addon.BankOrganizer
local Acc=addon.AccountInventory
W.ROOT="NerdWowBankOrganizer"
local LINE=1.42
local st={settings=nil,pieces=nil,section="mapa",tab=nil,cat="min",scroll={},focus=0,focusables={},keyboard=false,icq="",itq="",itemsCache={},
    confirm=nil,showStore=false,baTab=nil,pick=1,editIcon=false}
local ui={objs={},used={}}
W.SECTIONS={{key="mapa",name="Mapa dos bancos"},{key="aba",name="Editar a aba"},{key="categorias",name="Categorias"},
    {key="previa",name="Antes e depois"},{key="exec",name="Execução"}}
W.BANKS={{kind="bank",name="Banco do personagem",icon="INV_Misc_Bag_10",visit="bank"},
    {kind="warband",name="Bando de Guerra",icon="UI_MajorFactions_Flame",visit="bank"},
    {kind="guild",name="Banco da guilda",icon="INV_Shirt_GuildTabard_01",visit="guild"}}
-- Cores de marcação (o mockup: sai, entra, muda de lugar, fica).
local MARK={out="ff8a8a",["in"]="7be0a1",move="f2c94c",stay="9aa3b5"}
local COLORS={"d9a35b","6fd08c","5aa2ff","b6a2ff","ff7a8f","f2c94c","56e0cf","ff9ad5"}
-- 0.57.0 (Dev/Organização-dos-bancos.md, "Categoria sem aba"): categoria que nenhuma aba aceita mostra o aviso, o botão
-- Editar a aba e a lista dos itens (no máximo LIST_MAX linhas; o desenho por aba mostra todos).
W.NO_TAB="Esta categoria ainda não está em nenhuma aba do banco. Arrume os itens neste rascunho: ao ligar uma aba, ele vira a página dela, com os itens nas mesmas casas."
W.LIST_MAX=60

local function G(name) return rawget(_G,name) end
local function org() return addon.BankOrganizerAPI end
local function inv() return addon.AccountInventoryAPI end
local function D() return addon.AccountItemsUI.Draw end
local function read(key) return st.settings and st.settings.Read(key) end
local function combat() local f=G("InCombatLockdown"); return f and f()==true or false end
local function fx(t,name) return t[name] or t.glow end
local ICON_DIR="Interface\\Icons\\"
local function iconPath(name)
    if type(name)=="number" then return name end
    if type(name)~="string" or name=="" then return ICON_DIR.."INV_Misc_QuestionMark" end
    if name:match("^%d+$") then return tonumber(name) end
    if name:find("\\",1,true) then return name end
    return ICON_DIR..name
end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then
            local pending=type(fault)=="table" and fault.message=="font_pending" or fault=="font_pending"
            if pending then st.fontRetry=true; return false end
            addon.DiagnosticAPI.Record("interface","organizer_window_failed",fault,{stage=stage})
        end
        return ok
    end
end
local function relayout(progress)
    st.soon=nil
    if ui.root and ui.root:IsShown() then safe(W.Layout,"organizer_layout")(progress) end
end
-- 0.58.0: detalhe por permanência na grade da categoria (Interface/Dwell.lua): parar o mouse sobre o item pelo tempo de
-- detailDwell o escolhe; Alt+clique fixa (o detalhe mantém o fixado). Temporizador só com o mouse sobre a casa.
local function dwellTimer(seconds,callback)
    local timer=G("C_Timer")
    if timer and timer.NewTimer then return addon.Performance.Timer("BankOrganizerWindow.NewTimer",timer.NewTimer,seconds,callback) end
    if timer and timer.After then addon.Performance.Timer("BankOrganizerWindow.After",timer.After,seconds,callback) end
    return {}
end
st.dwell=addon.Dwell.New({timer=dwellTimer,delay=function() return read("detailDwell") end,
    select=function(itemID,_,reason)
        if reason~="unpin" then st.selItem=itemID end
        relayout()
    end})
local function altDown() local f=G("IsAltKeyDown"); return f~=nil and f()==true end
-- Redesenho no quadro seguinte (um só, por mais avisos que cheguem antes).
function W.RelayoutSoon(dataOnly)
    if st.soon then if not dataOnly then st.soonData=false end; return end
    local timer=G("C_Timer")
    if not (timer and timer.After) then relayout(); return end
    local token={}
    st.soon=token
    st.soonData=dataOnly==true
    addon.Performance.Timer("BankOrganizerWindow.After2",timer.After,0,function()
        if st.soon~=token then return end
        local run=org().Current()
        local clock=G("debugprofilestop")
        local started=clock and clock()
        relayout(st.soonData and "data" or true)
        if run and run.depositTabs and started then org().FrameNote(run,clock()-started,"janela da execução") end
    end)
end
local function units(width,height) return math.min(width,height*3440/1440)/100 end
local function viewport() local d=addon.DiagnosticAPI.Dimensions(UIParent); return d.viewportWidth,d.viewportHeight end

-- Peça ------------------------------------------------------------------------------------------------------------
-- Lugar do mockup (.orgwin): 68u × 28,3u de conteúdo, a 20,6u da esquerda e 1,2u do alto; com moldura e abas, 68u × 31u.
-- Em tela pequena encolhe até caber (a escala da peça e a rolagem das seções fazem o resto).
W.SIZE={width=68,height=31,left=20.6,top=1.2}
local function bounds(width,height)
    local u=units(width,height)
    local w=math.min(W.SIZE.width*u,width-2*u)
    local h=math.min(W.SIZE.height*u,height-2*u)
    local left=math.min(W.SIZE.left*u,math.max(u,(width-w)/2))
    return {left=left,top=math.min(W.SIZE.top*u,height-h-u),width=w,height=h}
end
local function area(width,height) local u=units(width,height); return {left=u*.5,top=u*.5,right=width-u*.5,bottom=height-u*.5} end
-- 0.55.0: redimensionável; mínimo usável = 80% da largura e 60% da altura padrão (abaixo da composição, a página rola).
addon.Pieces.Register({id="bankOrganizer",title="Organizar os bancos",chapter="bag",anchor="TOPLEFT",bounds=bounds,area=area,
    resizable=true,minSize=addon.Pieces.Least(bounds,.8,.6)})
W.Bounds,W.Area=bounds,area

-- Elementos reaproveitados (um por chave; o que não foi usado no desenho some) -----------------------------------------
local function obj(kind,key,make)
    local list=ui.objs[kind]
    if not list then list={}; ui.objs[kind]=list end
    local o=list[key]
    if not o then o=make(); list[key]=o end
    ui.used[o]=true
    return o
end
-- Posição vertical no conteúdo (para esconder o que não está inteiro na área visível; a rolagem traz de volta).
local function mark(o,parent,y,h) if parent==ui.content then o.ly,o.lh,o.inContent=y,h,true else o.inContent=false end end
local function hideUnused()
    for _,list in pairs(ui.objs) do
        for _,o in pairs(list) do if not ui.used[o] then if o.SetShown then o:SetShown(false) elseif o.Hide then o:Hide() end end end
    end
end
-- Rótulo falado: na dica do foco e, com a opção ligada, na voz do jogo.
local function speak(text)
    addon.Window.SpeakFocus(read("orgSpeak"),text)
end
W.Speak=speak
local function focusable(frame,spec)
    spec.frame=frame
    st.focusables[#st.focusables+1]=spec
    frame.focusIndex=#st.focusables
end
local function showTip(owner,tip)
    if not GameTooltip or not GameTooltip.SetOwner or not tip then return end
    GameTooltip:SetOwner(owner,"ANCHOR_TOP")
    GameTooltip:AddLine(tip[1],1,1,1)
    if tip[2] then GameTooltip:AddLine(tip[2],.85,.85,.85,true) end
    GameTooltip:Show()
end
local function hideTip(owner) if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end

-- Texto: uma linha ajustada à largura (…) ou com quebra (wrap). Devolve altura e largura.
local function text(key,value,role,hex,x,y,w,wrap,parent)
    parent=parent or ui.content
    local fs=obj("fs",key,function() local l=Kit.label(parent,"OVERLAY"); return l end)
    -- A confirmação de cada passo reposiciona linhas já medidas. Reutiliza só o texto intacto
    -- da mesma tipografia, largura e cor (W.Progress também pode ter alterado a linha).
    local cached=fs.execMeasure
    if cached and cached.ts==st.ts and cached.value==value and cached.role==role and cached.color==hex
        and cached.width==w and cached.wrap==wrap and fs:GetText()==cached.shown then
        Kit.anchor(fs,parent,x,y); fs:Show()
        mark(fs,parent,y,cached.h)
        return cached.h,cached.nat
    end
    local function remember(h,nat)
        if st.section=="exec" then
            fs.execMeasure={ts=st.ts,value=value,role=role,color=hex,width=w,wrap=wrap,shown=fs:GetText(),h=h,nat=nat}
        else fs.execMeasure=nil end
    end
    if wrap then
        local h,nat=st.ts.text(fs,value,role,w)
        remember(h,nat)
        Kit.ink(fs,hex); Kit.anchor(fs,parent,x,y); fs:Show()
        mark(fs,parent,y,h)
        return h,nat
    end
    fs:SetWordWrap(false)
    local lw,h=D().fit(st.ts,fs,value,role,hex,w or 1e9)
    remember(h,lw)
    Kit.anchor(fs,parent,x,y); fs:Show()
    mark(fs,parent,y,h)
    return h,lw
end
local function tex(key,path,x,y,w,h,parent)
    parent=parent or ui.content
    local t=obj("tex",key,function() return Kit.texture(parent,"ARTWORK",1) end)
    t:SetTexture(iconPath(path)); t:SetTexCoord(.08,.92,.08,.92)
    Kit.anchor(t,parent,x,y,w,h); t:SetVertexColor(1,1,1,1); t:Show()
    mark(t,parent,y,h)
    return t
end
local function rect(key,x,y,w,h,hex,alpha,radius,parent)
    parent=parent or ui.content
    local r=obj("rect",key,function() local o=Kit.roundRect(parent,"BACKGROUND",1,1); local f={o=o}; function f.SetShown(_,v) o.SetShown(v) end; return f end)
    r.o.Place(x,y,w,h,radius or .35*st.e); r.o.Color(hex,alpha); r.o.SetShown(true)
    mark(r,parent,y,h)
    return r
end
local function bar(key,x,y,w,h,p,hex)
    local b=obj("bar",key,function()
        local f={bg=Kit.texture(ui.content,"BORDER",0),fill=Kit.texture(ui.content,"ARTWORK",0)}
        function f.SetShown(_,v) f.bg:SetShown(v); f.fill:SetShown(v) end
        return f end)
    Kit.anchor(b.bg,ui.content,x,y,w,h); Kit.tint(b.bg,"ffffff",.08); b.bg:Show()
    Kit.anchor(b.fill,ui.content,x,y,math.max(1,w*math.max(0,math.min(1,p))),h); Kit.tint(b.fill,hex or fx(st.theme,"fx1"),.85); b.fill:Show()
    b.geom={x=x,y=y,w=w,h=h}
    mark(b,ui.content,y,h)
    return b
end
-- Pílula (botão). o = { x, y, max, selected, primary, disabled, tip = {título, texto}, speak, onClick(botão), cycle(passo),
-- group, count, icon, art ("arrowUp" | "arrowDown"), parent }. Devolve largura e altura.
local function pillFrame(parent)
    local b=CreateFrame("Button",nil,parent); b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
    b.label=Kit.label(b,"OVERLAY"); b.label:SetWordWrap(false)
    b.count=Kit.label(b,"OVERLAY"); b.count:SetWordWrap(false)
    b:SetScript("OnEnter",function(self) self.hover=true; if self.paint then self.paint() end; showTip(self,self.tip) end)
    b:SetScript("OnLeave",function(self) self.hover=false; if self.paint then self.paint() end; hideTip(self) end)
    b:SetScript("OnClick",function(self,button) safe(function()
        if self.disabled then return end
        if button=="RightButton" and self.cycle then self.cycle(1) elseif self.onClick then self.onClick(button) end end,"organizer_click")() end)
    return b
end
local function paintPill(b,selected,primary)
    local t,p=st.theme,b.box
    if not (t and p) then return end
    b.bg.Place(0,0,p.w,p.h,p.h*.25)
    if primary then b.bg.Color(fx(t,"fx2"),.58,fx(t,"fx1"),.32)
    else Kit.chip(b.bg,t,selected,b.hover) end
    b.edge.Place(0,0,p.w,p.h,p.h*.25,p.px)
    if b.focused then b.edge.Color(t.ink,1) else b.edge.Color(selected and fx(t,"fx1") or t.metal,selected and .8 or (b.hover and .5 or .28)) end
    if b.disabled then b.bg.Color("ffffff",.03) end
    b:SetAlpha(1)
    if b.disabled then b.edge.Color(t.metal,.14) end
end
local function pill(key,label,o)
    local parent=o.parent or ui.content
    local b=obj("pill",key,function() return pillFrame(parent) end)
    ui.win.organizerButtons=ui.objs.pill
    local e=st.e
    local h=math.ceil(1.75*e)
    local padX,gap=.7*e,h*.20
    b:Show()
    local countSpace,iconSpace=0,o.icon and h*.77 or 0
    local badge
    if o.count then
        badge=Kit.counterWidth(st.ts.line(b.count,tostring(o.count),"winBadge",st.theme.inkSoft),h)
        countSpace=badge+gap
    else b.count:Hide() end
    local fixed=2*padX+countSpace+iconSpace
    local lw=D().fit(st.ts,b.label,label,o.role or "winSegment",st.theme.ink,math.max(1,(o.width or o.max or 1e9)-fixed))
    local w=math.max(fixed+1,o.width or math.ceil(lw+fixed))
    if o.art then w=math.max(w,math.ceil(2.2*e)) end
    b:SetSize(w,h)
    local start=(w-lw-countSpace-iconSpace)/2
    Kit.anchor(b.label,b,start+iconSpace,(h-e*Kit.NORMAL)/2)
    if badge then
        Kit.placeCounter(b,b.count,start+iconSpace+lw+gap,badge,h,st.theme)
    elseif b.counterBadge then b.counterBadge.SetShown(false); b.counterLabel=nil end
    if o.icon then
        if not b.tabIcon then b.tabIcon=Kit.texture(b,"ARTWORK",1) end
        b.tabIcon:SetTexture(iconPath(o.icon))
        Kit.anchor(b.tabIcon,b,start,h*.22,h*.56,h*.56); b.tabIcon:Show()
    elseif b.tabIcon then b.tabIcon:Hide() end
    if o.art then
        if not b.art then b.art=Kit.texture(b,"OVERLAY",1,o.art) end
        local a=h*.6
        Kit.anchor(b.art,b,(w-a)/2,(h-a)/2,a,a); Kit.tint(b.art,st.theme.ink,o.disabled and .4 or .95); b.art:Show()
    elseif b.art then b.art:Hide() end
    b.box={w=w,h=h,px=st.L.px}
    b.selected,b.disabled,b.onClick,b.cycle=o.selected,o.disabled,o.onClick,o.cycle
    b.tip=o.tip or {label}
    b.paint=function() paintPill(b,b.selected,o.primary) end
    if o.x then Kit.anchor(b,parent,o.x,o.y) end
    mark(b,parent,o.y,h)
    b.paint()
    local spoken=o.speak or ((o.tip and o.tip[1] or label)..(o.tip and o.tip[2] and (". "..o.tip[2]) or "")..(o.disabled and ". Indisponível" or "")..
        (o.selected and ". Selecionado" or ""))
    focusable(b,{activate=function() if not b.disabled and b.onClick then b.onClick("LeftButton") end end,cycle=o.cycle,group=o.group,
        label=spoken,y=o.y,h=h,content=parent==ui.content})
    return w,h
end
-- Fileira de pílulas com quebra. specs = { {key, label, o}, ... }. Devolve a altura.
local function pills(specs,x0,y0,width,gap)
    gap=gap or .35*st.e
    local x,y,lineH=x0,y0,0
    for _,s in ipairs(specs) do
        local o=s[3]; o.x,o.y=-10000,-10000
        local w,h=pill(s[1],s[2],o)
        if x>x0 and x+w>x0+width then x=x0; y=y+lineH+gap; lineH=0 end
        local b=ui.objs.pill[s[1]]
        Kit.anchor(b,o.parent or ui.content,x,y)
        mark(b,o.parent or ui.content,y,h)
        st.focusables[#st.focusables].y=y
        x=x+w+gap; lineH=math.max(lineH,h)
    end
    return #specs>0 and (y-y0+lineH) or 0
end
-- Campo de texto. o = { hint, max, onText(texto), onEnter, speak }.
local function edit(key,value,x,y,w,o)
    local e=st.e
    local h=math.ceil(st.sizes.winSearch*Kit.NORMAL+.8*e)
    local b=obj("edit",key,function()
        local f=CreateFrame("EditBox",nil,ui.content); f:SetAutoFocus(false)
        f.bg=Kit.roundRect(f,"BACKGROUND",0,1); f.edge=Kit.ringRect(f,"BORDER",0,"ring9_1"); f.hint=Kit.label(f,"OVERLAY")
        f:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        f:SetScript("OnEnterPressed",function(self) safe(function() if self.onEnter then self.onEnter(self:GetText() or "") end; self:ClearFocus() end,"organizer_edit")() end)
        f:SetScript("OnTabPressed",function(self) self:ClearFocus(); W.Key(nil,G("IsShiftKeyDown") and IsShiftKeyDown() and "SHIFT-TAB" or "TAB") end)
        f:SetScript("OnTextChanged",function(self,user)
            self.hint:SetShown((self:GetText() or "")=="")
            if user and self.onText then safe(function() self.onText(self:GetText() or "") end,"organizer_edit")() end end)
        f:SetScript("OnEditFocusGained",function(self) self.focusedNow=true; if self.paintEdge then self.paintEdge() end end)
        f:SetScript("OnEditFocusLost",function(self) self.focusedNow=false; if self.paintEdge then self.paintEdge() end end)
        return f end)
    b:SetMaxLetters(o.max or 200)
    Kit.anchor(b,ui.content,x,y,w,h); b:Show()
    mark(b,ui.content,y,h)
    b.bg.Place(0,0,w,h,h/2); b.bg.Color("000000",.42)
    b.paintEdge=function() b.edge.Place(0,0,w,h,h/2,st.L.px); b.edge.Color((b.focusedNow or b.focused) and fx(st.theme,"fx1") or st.theme.metal,(b.focusedNow or b.focused) and .9 or .35) end
    b.paintEdge()
    b:SetTextInsets(.6*e,.6*e,0,0); st.ts.font(b,"winSearch",st.theme.ink)
    if not b:HasFocus() and (b:GetText() or "")~=(value or "") then b:SetText(value or "") end
    -- 0.55.1: texto de exemplo na tinta Themes.HintInk, opaca (contraste ≥ 4,5:1 sobre o campo; antes, alfa .6).
    b.hint.nerdHint=true
    st.ts.line(b.hint,o.hint or "","winSearch",addon.DialogueThemes.HintInk(st.theme),1); Kit.anchor(b.hint,b,.6*e,(h-st.sizes.winSearch*Kit.NORMAL)/2)
    b.hint:SetShown((b:GetText() or "")=="")
    b.onText,b.onEnter=o.onText,o.onEnter
    b.paint=b.paintEdge
    focusable(b,{activate=function() b:SetFocus() end,label=o.speak or o.hint or "Campo de texto",y=y,h=h,content=true,edit=true})
    return h
end
-- Grade de uma aba (posição da tela da Blizzard: por coluna). cells[espaço] = { item, count, mark, tip }.
local function grid(key,kind,cells,slots,x,y,width,maxH)
    local rows=O.ROWS[kind] or 7
    local cols=math.ceil((slots or 98)/rows)
    local cell=math.floor(math.max(6,math.min(width/cols,(maxH or 1e9)/rows)))
    local a=inv()
    for slot=1,slots or 98 do
        local c,r=O.Position(kind,slot)
        local b=obj("cell",key..":"..slot,function()
            local f=CreateFrame("Button",nil,ui.content)
            f.bg=Kit.texture(f,"BACKGROUND",0); f.edge=Kit.texture(f,"BORDER",0); f.icon=Kit.texture(f,"ARTWORK",0); f.mark=Kit.texture(f,"OVERLAY",0)
            f.count=Kit.label(f,"OVERLAY"); f.count:SetWordWrap(false)
            f:SetScript("OnEnter",function(self)
                if not GameTooltip or not self.entry then return end
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                local link=Acc.Link(self.entry.item)
                if not (link and GameTooltip.SetHyperlink and pcall(GameTooltip.SetHyperlink,GameTooltip,link)) then GameTooltip:AddLine(self.entry.name or "Item",1,1,1) end
                if self.entry.tip then GameTooltip:AddLine(self.entry.tip,.85,.85,.85,true) end
                GameTooltip:Show() end)
            f:SetScript("OnLeave",function(self) hideTip(self) end)
            return f end)
        local s=cells[slot]
        Kit.anchor(b,ui.content,x+(c-1)*cell,y+(r-1)*cell,cell-1,cell-1); b:Show()
        mark(b,ui.content,y+(r-1)*cell,cell)
        Kit.anchor(b.bg,b,0,0,cell-1,cell-1); Kit.tint(b.bg,"000000",.38); b.bg:Show()
        b.entry=s or nil
        if s then
            local item=a and a.Info(s.item) or {}
            s.name=item.name
            Kit.anchor(b.edge,b,0,0,cell-1,cell-1); Kit.tint(b.edge,Q.Color(item.quality or 1),.85); b.edge:Show()
            Kit.anchor(b.icon,b,1,1,cell-3,cell-3); b.icon:SetTexture(item.icon or iconPath()); b.icon:SetTexCoord(.08,.92,.08,.92); b.icon:Show()
            if s.mark then Kit.anchor(b.mark,b,0,cell-1-math.max(2,cell*.16),cell-1,math.max(2,cell*.16)); Kit.tint(b.mark,MARK[s.mark] or "ffffff",.95); b.mark:Show() else b.mark:Hide() end
            local badge=st.sizes.winBadge*LINE
            if (s.count or 1)>1 and badge<=cell-3 then
                local cw=st.ts.line(b.count,tostring(s.count),"winBadge",st.theme.ink)
                if cw<=cell-3 then Kit.anchor(b.count,b,cell-1-cw-1,cell-1-badge); b.count:Show() else b.count:Hide() end
            else b.count:Hide() end
        else b.edge:Hide(); b.icon:Hide(); b.mark:Hide(); b.count:Hide() end
    end
    return rows*cell,cols*cell
end

-- Grade dos itens da categoria (0.34.1): uma aba do banco, 14 colunas de 7 = 98 espaços; célula mínima em u (abaixo disso a
-- grade anda para os lados).
local GRID={cols=14,rows=7,slots=98,minCell=1.5}
W.GRID=GRID
-- Itens da conta numa categoria (definida mais abaixo; usada também ao ligar a aba, keepDraft).
local accountItems

-- Dados ---------------------------------------------------------------------------------------------------------------
local function catalog() return org().Catalog() end
local function visitOf(kind) return kind=="guild" and "guild" or "bank" end
local function openVisit() if org().IsOpen("bank") or org().IsOpen("warband") then return "bank" elseif org().IsOpen("guild") then return "guild" end end
local function bankName(kind) for _,b in ipairs(W.BANKS) do if b.kind==kind then return b.name end end; return "?" end
local function allTabs()
    local list={}
    for _,b in ipairs(W.BANKS) do for _,t in ipairs(org().Tabs(b.kind)) do t.kind=b.kind; list[#list+1]=t end end
    return list
end
local function tabByKey(key) for _,t in ipairs(allTabs()) do if t.key==key then return t end end end
local function currentTab()
    local list=allTabs()
    for _,t in ipairs(list) do if t.key==st.tab then return t,list end end
    local visit=openVisit()
    for _,t in ipairs(list) do if visitOf(t.kind)==visit then st.tab=t.key; return t,list end end
    st.tab=list[1] and list[1].key
    return list[1],list
end
-- Plano da visita aberta (o do banco cobre o banco do personagem e o Bando de Guerra).
local function planFor(kind)
    local plan=org().Plan()
    if not plan or not plan.scope then return nil end
    if visitOf(plan.kind)~=visitOf(kind) then return nil end
    return plan
end
local function ciOf(plan,key) for ci,c in ipairs(plan.scope.containers) do if c.key==key then return ci end end end
-- Situação de uma aba no plano: fora do lugar (saem), reordenar (passos que tocam a aba), esperam a guilda.
-- 0.34.0: calculada uma vez por plano para todas as abas (antes, cada cartão do Mapa percorria todos os passos e pilhas).
local function tabStatus(plan,key)
    local ci=plan and ciOf(plan,key)
    if not ci then return nil end
    local all=plan.windowStatus
    if not all then
        all={}
        local function of(i) local x=all[i]; if not x then x={ci=i,wrong=0,moves=0,waits=0}; all[i]=x end; return x end
        for _,s in ipairs(plan.stackList or {}) do
            if (s.dest or s.toBag) and s.dest~=s.ci then of(s.ci).wrong=of(s.ci).wrong+1 end
            if s.toGuild then of(s.ci).waits=of(s.ci).waits+1 end
        end
        for _,step in ipairs(plan.steps or {}) do
            of(step.from.ci).moves=of(step.from.ci).moves+1
            if step.to.ci~=step.from.ci then of(step.to.ci).moves=of(step.to.ci).moves+1 end
        end
        plan.windowStatus=all
    end
    return all[ci] or {ci=ci,wrong=0,moves=0,waits=0}
end
-- Linha do conteúdo à vista? (0.34.0: listas longas só desenham o que aparece; o resto só soma a altura.)
-- 0.34.1: o deslocamento é limitado ao máximo do último desenho (rolar além do fim apagava as últimas linhas, onde ficam as
-- tarefas para outros personagens).
local function inView(y,h)
    local off=math.min(st.scroll[st.section] or 0,(st.maxScrollOf or {})[st.section] or 1e9)
    local viewH=st.viewH or 1e9
    return y+(h or 0)>=off-1 and y<=off+viewH+1
end
function W.RuleText(rule)
    if rule.misc then return O.MISC_NAME.." · só sobras" end
    local names={}
    for i,id in ipairs(rule.accept or {}) do local c=catalog().byID[id]; if c then names[#names+1]=i..". "..(c.short or c.name) end end
    if #names==0 then return nil end
    return table.concat(names,"  ")
end
local REASONS={off="Nome e ícone nas abas está desligado: ligue em Configurações › Bolsa › Organizar os bancos.",
    combat="Em combate: espere o fim do combate.",closed="Abra o banco para aplicar: o jogo só aceita a troca com ele aberto.",
    guild_rank="Seu posto na guilda não pode editar as abas: o nome vale só nas janelas do NerdWow.",sample="Banco de exemplo do autoteste: nada muda no jogo.",
    no_api="O jogo não oferece a função nesta versão.",blocked="O jogo bloqueou a primeira troca: o nome vale só nas janelas do NerdWow.",
    no_character="O personagem ainda não carregou."}
local function lookReason(kind)
    local ok,why=org().CanApplyTabLook(visitOf(kind))
    if ok then return nil end
    if why=="off" and not org().TabLookAvailable() then return REASONS.blocked end
    return REASONS[why] or tostring(why)
end
W.LookReason=lookReason

-- Seções ----------------------------------------------------------------------------------------------------------------
local S={}
-- Mapa dos bancos: três colunas (ou uma, em tela estreita); cada aba com as categorias em ordem, ocupação e situação.
local function ruleOwner(api,kind)
    if kind=="bank" then return "deste personagem" end
    if kind=="warband" then return "da conta, para todos os personagens" end
    local guild=api.GuildName()
    if api.GuildOwn() then return "próprias deste personagem" end
    return guild and ("da guilda "..guild) or "da guilda"
end
function S.mapa(w)
    local e,t=st.e,st.theme
    local categories=catalog()
    local y=0
    local visit=openVisit()
    local lead="Cada aba diz o que aceita, na ordem da prioridade. "..(visit=="bank" and "Visita atual: banco do personagem e Bando de Guerra (organizam juntos)."
        or visit=="guild" and "Visita atual: banco da guilda." or "Nenhum banco aberto: o mapa mostra a última foto de cada aba.")
    lead=lead.." As abas de outra visita aparecem apagadas."
    y=y+text("mapa.lead",lead,"winRowNote",t.inkSoft,0,y,w,true)+.4*e
    if visit then
        local pending=org().PendingTabLooks(visit)
        if #pending>0 then
            local why=lookReason(visit=="guild" and "guild" or "bank")
            local bw,h=pill("mapa.renameall",string.format("Renomear %d no jogo",#pending),{x=-10000,y=y,primary=true,disabled=why~=nil,
                tip={"Renomear no jogo",why or string.format("%d abas estão com nome ou ícone diferente do escolhido.",#pending)},
                onClick=function() local n,err=org().ApplyTabLook(visit); st.message=not n and (REASONS[err] or tostring(err)) or nil; relayout() end})
            local notice=string.format("%d %s com nome ou ícone diferente do escolhido.",#pending,#pending==1 and "aba está" or "abas estão")
            local th=text("mapa.renameNotice",notice,"winRowNote","ffcf6a",.5*e,y+.45*e,w-bw-1.5*e,true)
            local rowH=math.max(h,th+.9*e)
            rect("mapa.renameBg",0,y,w,rowH,"ffcf6a",.09)
            Kit.anchor(ui.objs.pill["mapa.renameall"],ui.content,w-bw-.2*e,y+(rowH-h)/2)
            y=y+rowH+.4*e
        end
    end
    local plan=org().Plan()
    -- 0.34.0: o que espera a guilda (de propósito) e o que já está nas bolsas, a caminho.
    local api=org()
    local waits=plan and plan.kind~="guild" and plan.mode~="carry" and plan.counts and plan.counts.guild or 0
    local marks=api.CarryMarks and #api.CarryMarks() or 0
    if api.GuildOn() and (waits>0 or marks>0) then
        local parts={}
        if waits>0 and openVisit()=="bank" then parts[#parts+1]="1. Pegar no banco · "..api.ItemCount(waits).." para levar à guilda" end
        if marks>0 then parts[#parts+1]=(openVisit()=="guild" and api.Arrival(marks) or api.NextVisit(marks)) end
        local lineText=table.concat(parts," · ")
        local pw,ph=pill("mapa.transp","Levar para a guilda",{x=-10000,y=-10000,tip={"Levar para a guilda","Pegar no banco, ir ao banco da guilda e guardar na guilda."},onClick=function() W.SetSection("exec") end})
        Kit.anchor(ui.objs.pill["mapa.transp"],ui.content,w-pw,y); mark(ui.objs.pill["mapa.transp"],ui.content,y,ph); st.focusables[#st.focusables].y=y
        local th=text("mapa.waits",lineText,"winRowNote",fx(t,"fx1"),0,y+(ph-st.sizes.winRowNote*LINE)/2,w-pw-.6*e,true)
        y=y+math.max(ph,th)+.4*e
    end
    local cols=w>=3*18*e and 3 or (w>=2*18*e and 2 or 1)
    local colW=(w-(cols-1)*.8*e)/cols
    local colY={}
    for i=1,cols do colY[i]=y end
    for bi,b in ipairs(W.BANKS) do
        local ci=((bi-1)%cols)+1
        local x=(ci-1)*(colW+.8*e)
        local cy=colY[ci]
        local bankTop=cy
        local live=visitOf(b.kind)==visit
        tex("mapa.bicon."..b.kind,b.icon,x,cy,1.6*e,1.6*e):SetAlpha(live and 1 or .55)
        text("mapa.bname."..b.kind,b.name,"winRow",live and t.ink or t.inkSoft,x+2*e,cy,colW-2*e)
        local tabs=org().Tabs(b.kind)
        local kindLabel=b.kind=="guild" and "Guilda" or b.kind=="warband" and "Conta" or "Personagem"
        local dimension=b.kind=="guild" and "7 colunas de 14" or "14 colunas de 7"
        text("mapa.bsub."..b.kind,kindLabel.." · "..dimension.." · "..(live and "visita atual" or "outra visita"),
            "winRowNote",t.inkSoft,x+2*e,cy+st.sizes.winRow*LINE,colW-2*e)
        cy=cy+st.sizes.winRow*LINE+st.sizes.winRowNote*LINE+.35*e
        cy=cy+text("mapa.owner."..b.kind,"Regras "..ruleOwner(api,b.kind),"winRowNote",t.inkSoft,x,cy,colW,true)+.3*e
        -- 0.34.0: o organizador neste banco da guilda (por guilda; o mesmo seletor de Configurações › Itens da conta).
        local guildOff=false
        if b.kind=="guild" then
            local gkey=api.GuildKey and api.GuildKey()
            if not gkey then
                cy=cy+text("mapa.gnone","Sem guilda: o organizador não mexe em banco da guilda.","winRowNote",t.inkSoft,x,cy,colW,true)+.3*e
            else
                local mode=api.GuildMode(gkey)
                guildOff=mode=="nao"
                cy=cy+text("mapa.gmodeh","O ORGANIZADOR NESTE BANCO","winNavGroup",t.inkSoft,x,cy,colW)+.2*e
                local specs={}
                for _,m in ipairs(O.GUILD_MODES) do
                    specs[#specs+1]={"mapa.gmode."..m.key,m.name,{selected=mode==m.key,group="mapa.gmode",tip={m.name,m.tip},
                        onClick=function() api.SetGuildMode(gkey,m.key); relayout() end}}
                end
                cy=cy+pills(specs,x,cy,colW,.25*e)+.25*e
                local desc
                for _,m in ipairs(O.GUILD_MODES) do if m.key==mode then desc=m.tip end end
                cy=cy+text("mapa.gmoded",desc or "","winRowNote",guildOff and "ffcf6a" or t.inkSoft,x,cy,colW,true)+.35*e
            end
        end
        if #tabs==0 then
            cy=cy+text("mapa.empty."..b.kind,b.kind=="guild" and "Abra o banco da guilda uma vez para a conta conhecer as abas." or "Abra o banco uma vez para a conta conhecer as abas.",
                "winRowNote",t.inkSoft,x,cy,colW,true)+.4*e
        end
        local bp=live and planFor(b.kind) or nil
        for _,tb in ipairs(tabs) do
            local rule=O.TabRule(org().Rules(),tb.key)
            local look=org().TabLook(tb.key)
            local status=bp and tabStatus(bp,tb.key)
            local key=tb.key
            local ix=.45*e
            local tx=x+2.72*e
            local bodyW=colW-(tx-x)-ix
            local state,ink
            if guildOff then state,ink="não mexe",t.inkSoft
            elseif not live then state,ink="outra visita",t.inkSoft
            elseif not status then state,ink="veja o plano",t.inkSoft
            elseif status.wrong>0 then state,ink=status.wrong.." fora do lugar",MARK.out
            elseif status.moves>0 then state,ink="reordenar "..status.moves,MARK.move
            else state,ink="organizada",MARK["in"] end
            local _,tagW=text("mapa.state."..key,state,"winBadge",ink,x,cy+.36*e,colW*.42)
            local tagX=x+colW-tagW-.76*e
            Kit.anchor(ui.objs.fs["mapa.state."..key],ui.content,tagX,cy+.36*e)
            rect("mapa.tag."..key,tagX-.23*e,cy+.23*e,tagW+.46*e,st.sizes.winBadge*LINE+.24*e,ink,.21,.35*e)
            local nameText=look.wanted.name or tb.gameName or tb.label
            text("mapa.tname."..key,nameText,"winRow",live and t.ink or t.inkSoft,tx,cy+.25*e,tagX-tx-.35*e)
            local py=cy+.29*e+st.sizes.winRow*LINE
            if look.pending then
                py=py+text("mapa.game."..key,"No jogo: "..tostring(look.game.name or tb.label),"winRowNote",t.inkSoft,tx,py,bodyW)+.15*e
            end
            if #rule.accept>0 and not rule.misc then
                local cx=tx
                local chipH=st.sizes.winRowNote*LINE+.23*e
                for i,id in ipairs(rule.accept) do
                    local cat=categories.byID[id]
                    if cat then
                        local stem="mapa.chip."..key.."."..i
                        local shade=live and cat.color or t.inkSoft
                        local _,lw=text(stem,tostring(i).."  "..cat.name,"winRowNote",shade,cx,py,bodyW-1.4*e)
                        local width=lw+1.45*e
                        if cx>tx and cx+width>tx+bodyW then cx=tx; py=py+chipH+.12*e end
                        Kit.anchor(ui.objs.fs[stem],ui.content,cx+1.14*e,py+.09*e)
                        mark(ui.objs.fs[stem],ui.content,py,chipH)
                        rect(stem,cx,py,width,chipH,shade,live and .13 or .08,.32*e)
                        local pic=tex(stem,cat.icon,cx+.16*e,py+.13*e,.8*e,.8*e)
                        pic:SetAlpha(live and 1 or .55)
                        cx=cx+width+.22*e
                    end
                end
                py=py+chipH+.16*e
            else
                local label=rule.misc and "Diversos · só sobras" or "sem regra: não é organizada"
                py=py+text("mapa.tcats."..key,label,"winRowNote",t.inkSoft,tx,py,bodyW)+.18*e
            end
            local used,slots=tb.count or 0,tb.slots or 98
            local bw=bodyW*.64
            local meter=bar("mapa.fill."..key,tx,py+st.sizes.winRowNote*.40,bw,math.max(2,.22*e),used/math.max(1,slots),live and fx(t,"fx1") or t.inkSoft)
            local countH=text("mapa.tstat."..key,used.." / "..slots,"winRowNote",t.inkSoft,tx+bw+.35*e,py,bodyW-bw-.35*e)
            local cardH=py-cy+countH+.3*e
            local card=obj("card",tb.key,function()
                local f=CreateFrame("Button",nil,ui.content); f:RegisterForClicks("LeftButtonUp","RightButtonUp"); f:EnableMouse(true)
                f.bg=Kit.roundRect(f,"BACKGROUND",0,1); f.edge=Kit.ringRect(f,"BORDER",0,"ring9_1")
                f:SetScript("OnClick",function(self) safe(function() st.tab=self.key; W.SetSection("aba") end,"organizer_card")() end)
                f:SetScript("OnEnter",function(self) self.hover=true; self.paint(); showTip(self,self.tip) end)
                f:SetScript("OnLeave",function(self) self.hover=false; self.paint(); hideTip(self) end)
                return f end)
            ui.win.bankCards=ui.objs.card
            card.key=tb.key
            Kit.anchor(card,ui.content,x,cy,colW,cardH); card:Show(); card:SetAlpha((live and not guildOff) and 1 or .55)
            mark(card,ui.content,cy,cardH)
            card.paint=function()
                card.bg.Place(0,0,colW,cardH,.45*e); Kit.chip(card.bg,t,st.tab==tb.key,card.hover)
                card.edge.Place(0,0,colW,cardH,.45*e,st.L.px); card.edge.Color(card.focused and t.ink or t.metal,card.focused and 1 or .25)
            end
            card.paint()
            card.badge=tex("mapa.ticon."..tb.key,O.TabDisplayIcon(rule,categories),x+ix,cy+.45*e,1.9*e,1.9*e)
            card.badge:SetAlpha(live and 1 or .55)
            card.meter=meter
            local stText=state..(status and status.waits>0 and (" · "..status.waits.." esperam a guilda") or "")
            card.tip={nameText,(W.RuleText(rule) or "Sem regra")..". "..stText..". Clique para editar a aba."}
            focusable(card,{activate=function() st.tab=tb.key; W.SetSection("aba") end,group="cards",
                label=bankName(b.kind)..", aba "..nameText..". "..(W.RuleText(rule) or "sem regra")..". "..used.." de "..slots.." espaços. "..stText,y=cy,h=cardH,content=true})
            cy=cy+cardH+.35*e
        end
        rect("mapa.bank."..b.kind,x,bankTop,colW,cy-bankTop,t.cover1,live and .17 or .07,.45*e)
        colY[ci]=cy+.4*e
    end
    local h=y
    for i=1,cols do h=math.max(h,colY[i]) end
    return h
end

-- Editar a aba: lista ordenada, Diversos, direção, regras, nome e ícone e a prévia da grade com legenda.
-- 0.58.0: ligar a primeira aba a uma categoria grava antes o rascunho dela (as casas que o jogador vê), para o rascunho
-- virar a página da aba com os itens nas mesmas casas. O rascunho sem arrumação manual não era gravado (ordem automática,
-- sem custo nos SavedVariables); a gravação acontece só nesta passagem.
local function keepDraft(catID)
    if #org().DrawingPages(catID)>0 then return true end
    local old=org().Order()[catID]
    local items=accountItems(catID)
    if not old and #items==0 then return true end
    local targets=org().PageTargets()[catID] or {}
    local drawing=O.DrawPages({O.DraftPage()},old,items,targets)
    if org().SaveDrawing(catID,drawing.saved,targets,true) then return true end
    addon.DiagnosticAPI.Record("interface","organizer_draft_keep",{message="Não foi possível guardar o rascunho de "..tostring(catID)},{stage="category_drawing"})
    return false
end
local function setRule(key,rule)
    if rule.accept then
        local current=O.TabRule(org().Rules(),key).accept
        local had={}; for _,id in ipairs(current or {}) do had[id]=true end
        for _,id in ipairs(rule.accept) do if not had[id] then keepDraft(id) end end
    end
    if not org().SetRule(key,rule) then st.message="Não foi possível alterar a regra da aba." end
    relayout()
end
W.SetTabRule=setRule
local function copy(list) local out={}; for i,v in ipairs(list or {}) do out[i]=v end; return out end
local ICONS={{"INV_Hammer_09","martelo forja"},{"INV_Pick_02","picareta mineração"},{"INV_Ore_Copper_01","minério cobre"},{"INV_Ingot_Thorium","barra lingote"},
    {"Trade_Mining","mineração"},{"Trade_BlackSmithing","ferraria bigorna"},{"INV_Misc_Herb_01","erva planta"},{"INV_Misc_Flower_02","flor planta"},
    {"Trade_Herbalism","herborismo"},{"INV_Misc_Pelt_Wolf_01","pele couro"},{"INV_Misc_LeatherScrap_03","couro retalho"},{"Trade_LeatherWorking","couraria"},
    {"INV_Fabric_Linen_01","linho tecido"},{"INV_Fabric_Wool_01","lã tecido"},{"Trade_Tailoring","alfaiataria tecido"},{"INV_Enchant_EssenceEternalLarge","essência encantamento"},
    {"INV_Misc_Dust_02","pó encantamento"},{"INV_Misc_Gem_Diamond_01","gema diamante joalheria"},{"INV_Misc_Gem_Pearl_03","pérola"},{"Trade_Alchemy","alquimia"},
    {"INV_Potion_63","poção"},{"INV_Flask_Red","frasco"},{"INV_Misc_Food_15","comida"},{"INV_Drink_07","bebida"},{"INV_Misc_Fish_13","peixe pesca"},
    {"Trade_Fishing","pesca"},{"Trade_Engineering","engenharia"},{"INV_Helmet_03","elmo equipamento"},{"INV_Sword_39","espada arma"},
    {"INV_Chest_Plate06","armadura"},{"INV_Misc_Bag_10","bolsa"},{"INV_Misc_Coin_01","moeda ouro"},{"INV_Misc_Book_09","livro"},
    {"INV_Scroll_03","pergaminho"},{"INV_Misc_Note_06","nota"},{"INV_Misc_QuestionMark","diversos interrogação"}}
W.ICONS=ICONS
-- Ícones para escolher: os das categorias dadas primeiro, depois a lista; filtrados pela busca (palavras e nomes de categoria).
function W.IconChoices(catIDs,query,limit)
    local fold=addon.ItemSearch.Fold
    local q=fold(query or "")
    local seen,list={},{}
    local cat=catalog()
    local function tags(icon)
        local out={}
        for _,i in ipairs(ICONS) do if i[1]:lower()==tostring(icon):lower() then out[#out+1]=i[2] end end
        for _,c in ipairs(cat.list) do if tostring(c.icon):lower()==tostring(icon):lower() then out[#out+1]=c.name end end
        out[#out+1]=tostring(icon)
        return fold(table.concat(out," "))
    end
    local function add(icon) if icon and not seen[tostring(icon):lower()] then seen[tostring(icon):lower()]=true; if q=="" or tags(icon):find(q,1,true) then list[#list+1]=icon end end end
    for _,id in ipairs(catIDs or {}) do local c=cat.byID[id]; if c then add(c.icon) end end
    for _,i in ipairs(ICONS) do add(i[1]) end
    for _,c in ipairs(cat.list) do add(c.icon) end
    local out={}
    for i=1,math.min(limit or 18,#list) do out[i]=list[i] end
    return out
end
local function iconPicker(prefix,catIDs,selected,x0,y,w,onPick)
    local e,t=st.e,st.theme
    y=y+edit(prefix..".icq",st.icq,x0,y,math.min(w,22*e),{hint="Buscar ícone: martelo, poção, peixe…",max=40,speak="Buscar ícone",
        onText=function(v) st.icq=v; relayout() end})+.3*e
    local list=W.IconChoices(catIDs,st.icq,18)
    if #list==0 then return y+text(prefix..".icnone","Nenhum ícone com essa palavra.","winRowNote",t.inkSoft,x0,y,w)+.3*e end
    local size=math.ceil(2.2*e)
    local x=x0
    for i,icon in ipairs(list) do
        if x+size>x0+w then x=x0; y=y+size+.25*e end
        local b=obj("icb",prefix..i,function()
            local f=CreateFrame("Button",nil,ui.content)
            f.bg=Kit.roundRect(f,"BACKGROUND",0,1); f.icon=Kit.texture(f,"ARTWORK",0)
            f:SetScript("OnClick",function(self) safe(function() self.pick(self.value) end,"organizer_icon")() end)
            f:SetScript("OnEnter",function(self) showTip(self,{tostring(self.value)}) end)
            f:SetScript("OnLeave",function(self) hideTip(self) end)
            return f end)
        b.value,b.pick=icon,onPick
        Kit.anchor(b,ui.content,x,y,size,size); b:Show()
        mark(b,ui.content,y,size)
        local on=tostring(selected or ""):lower()==tostring(icon):lower()
        b.paint=function() b.bg.Place(0,0,size,size,.3*e); b.bg.Color((on or b.focused) and fx(t,"fx1") or "ffffff",(on or b.focused) and .5 or .06) end
        b.paint()
        Kit.anchor(b.icon,b,3,3,size-6,size-6); b.icon:SetTexture(iconPath(icon)); b.icon:SetTexCoord(.08,.92,.08,.92); b.icon:Show()
        focusable(b,{activate=function() onPick(icon) end,group=prefix..".icons",label="Ícone "..tostring(icon)..(on and ", escolhido" or ""),y=y,h=size,content=true})
        x=x+size+.25*e
    end
    return y+size+.4*e
end
function S.aba(w)
    local e,t=st.e,st.theme
    local tb,list=currentTab()
    local y=0
    if not tb then
        return text("aba.none","Nenhuma aba conhecida: abra o banco (ou o banco da guilda) uma vez neste personagem.","winRowNote",t.inkSoft,0,0,w,true)
    end
    local function cycleTab(step)
        local i=1; for k,x in ipairs(list) do if x.key==tb.key then i=k end end
        st.tab=list[((i-1+step)%#list)+1].key; relayout()
    end
    local look=org().TabLook(tb.key)
    local rule=look.rule
    local live=visitOf(tb.kind)==openVisit()
    y=y+pills({{"aba.prev","<",{onClick=function() cycleTab(-1) end,tip={"Aba anterior"},disabled=#list<2}},
        {"aba.sel",bankName(tb.kind).." › "..(look.wanted.name or tb.gameName or tb.label),{selected=true,cycle=cycleTab,onClick=function() cycleTab(1) end,
            tip={"Aba em edição","Setas ou botão direito: outra aba."},max=w*.7}},
        {"aba.next",">",{onClick=function() cycleTab(1) end,tip={"Próxima aba"},disabled=#list<2}}},0,y,w)+.5*e
    -- Coluna das regras e coluna do nome e da prévia (uma embaixo da outra em tela estreita).
    local two=w>=36*e
    local lw=two and math.floor(w*.5) or w
    local rx=two and lw+e or 0
    local rw=two and w-lw-e or w
    local ly=y
    local misc=rule.misc
    ly=ly+pills({{"aba.misc",misc and "Aba de Diversos: sim" or "Aba de Diversos: não",{selected=misc,
        tip={"Aba de Diversos","Recebe só o que nenhuma aba aceita ou o que não coube; nunca tira de outra aba."},
        onClick=function() setRule(tb.key,{misc=not misc}) end}}},0,ly,lw)+.4*e
    local plan=live and planFor(tb.kind) or nil
    local status=plan and tabStatus(plan,tb.key)
    local counts={}
    if status then
        local cat=catalog()
        for slot,tg in pairs(plan.targets[status.ci] or {}) do
            local info=inv() and inv().Info(tg.item)
            local base=info and O.CategoryOf(cat,info,{})
            local idx=O.BestIndex((function() local m={} for i,id in ipairs(rule.accept) do m[id]=i end return m end)(),base and O.Members(cat,base,info,{}) or {})
            local key=misc and (base or "?") or (idx and rule.accept[idx] or "?")
            counts[key]=(counts[key] or 0)+1
        end
    end
    if misc then
        ly=ly+text("aba.miscnote","Itens que caem aqui ficam ordenados pela categoria (na ordem do catálogo) e pela hierarquia abaixo.","winRowNote",t.inkSoft,0,ly,lw,true)+.4*e
    else
        ly=ly+text("aba.acc","ACEITA, NESTA ORDEM DE PRIORIDADE","winNavGroup",t.inkSoft,0,ly,lw)+.3*e
        if #rule.accept==0 then ly=ly+text("aba.empty","Nenhuma categoria: a aba não é organizada.","winRowNote",t.inkSoft,0,ly,lw)+.3*e end
        local cat=catalog()
        for i,id in ipairs(rule.accept) do
            local c=cat.byID[id]
            if c then
                local rowH=math.ceil(2.2*e)
                rect("aba.row."..i,0,ly,lw,rowH,c.color or "ffffff",.08,.4*e)
                tex("aba.ricon."..i,c.icon,.3*e,ly+.3*e,rowH-.6*e,rowH-.6*e)
                local bx=lw
                local specs={{"aba.rm."..i,"×",{tip={"Tirar "..c.name.." da aba"},onClick=function() local l=copy(rule.accept); table.remove(l,i); setRule(tb.key,{accept=l}) end,group="aba.list"}},
                    {"aba.down."..i,"   ",{art="arrowDown",disabled=i==#rule.accept,tip={"Descer "..c.name},onClick=function() local l=copy(rule.accept); l[i],l[i+1]=l[i+1],l[i]; setRule(tb.key,{accept=l}) end,group="aba.list"}},
                    {"aba.up."..i,"   ",{art="arrowUp",disabled=i==1,tip={"Subir "..c.name,"A primeira da lista recebe antes e vem primeiro na aba."},onClick=function() local l=copy(rule.accept); l[i],l[i-1]=l[i-1],l[i]; setRule(tb.key,{accept=l}) end,group="aba.list"}}}
                for _,sp in ipairs(specs) do
                    local o=sp[3]; o.x,o.y=-10000,-10000
                    local pw,ph=pill(sp[1],sp[2],o)
                    bx=bx-pw-.2*e
                    Kit.anchor(ui.objs.pill[sp[1]],ui.content,bx,ly+(rowH-ph)/2); mark(ui.objs.pill[sp[1]],ui.content,ly,rowH); st.focusables[#st.focusables].y=ly
                end
                text("aba.rname."..i,i..". "..c.name..(counts[id] and ("  ·  "..counts[id]) or ""),"winRow",t.ink,rowH+.2*e,ly+(rowH-st.sizes.winRow*LINE)/2,bx-rowH-.6*e)
                ly=ly+rowH+.25*e
            end
        end
        -- Acrescentar (escolha com < >, setas ou botão direito).
        local avail={}
        local inList={}; for _,id in ipairs(rule.accept) do inList[id]=true end
        for _,c in ipairs(cat.list) do if not inList[c.id] then avail[#avail+1]=c end end
        st.pick=math.max(1,math.min(st.pick or 1,#avail))
        local chosen=avail[st.pick]
        local function cyclePick(step) if #avail>0 then st.pick=((st.pick-1+step)%#avail)+1; relayout() end end
        ly=ly+.2*e+pills({{"aba.pprev","<",{onClick=function() cyclePick(-1) end,tip={"Categoria anterior"},disabled=#avail<2}},
            {"aba.add",chosen and ("+ "..chosen.name..(chosen.custom and " (sua)" or "")) or "Todas aceitas",{primary=true,disabled=not chosen or #rule.accept>=O.MAX_ACCEPT,cycle=cyclePick,
                tip={"Acrescentar à aba","Setas ou botão direito: outra categoria. Enter ou clique: acrescenta no fim da lista."},
                onClick=function() local l=copy(rule.accept); l[#l+1]=chosen.id; setRule(tb.key,{accept=l,misc=false}) end}},
            {"aba.pnext",">",{onClick=function() cyclePick(1) end,tip={"Próxima categoria"},disabled=#avail<2}}},0,ly,lw)+.5*e
    end
    ly=ly+text("aba.dirh","DENTRO DE CADA CATEGORIA","winNavGroup",t.inkSoft,0,ly,lw)+.3*e
    ly=ly+pills({{"aba.asc","Antiga » nova",{selected=rule.dir~="desc",group="aba.dir",tip={"Antiga » nova",O.DIRS[1].tip},onClick=function() setRule(tb.key,{dir="asc"}) end}},
        {"aba.desc","Nova » antiga",{selected=rule.dir=="desc",group="aba.dir",tip={"Nova » antiga",O.DIRS[2].tip},onClick=function() setRule(tb.key,{dir="desc"}) end}}},0,ly,lw)+.3*e
    ly=ly+text("aba.dirnote","Expansão, depois nível, qualidade e nome. Da primeira coluna, de cima para baixo, até a última. \"Sem expansão\" fica no fim.","winRowNote",t.inkSoft,0,ly,lw,true)+.4*e
    for i,r in ipairs({"Item que já está numa aba que o aceita não sai dela.","A mesma categoria em duas abas: a segunda recebe só o que não coube na primeira.",
        "Diversos recebe só sobras.","Guilda e Bando de Guerra recebem antes do banco do personagem."}) do
        ly=ly+text("aba.rule"..i,"•  "..r,"winRowNote",t.ink,0,ly,lw,true)+.15*e
    end
    -- Nome e ícone no jogo.
    local ry=two and y or ly+.6*e
    ry=ry+text("aba.nameh","NOME E ÍCONE NO JOGO","winNavGroup",t.inkSoft,rx,ry,rw)+.3*e
    local s=1.9*e
    tex("aba.now",look.game.icon,rx,ry,s,s)
    text("aba.nowt","Agora: "..tostring(look.game.name or "?"),"winRow",t.ink,rx+s+.4*e,ry+(s-st.sizes.winRow*LINE)/2,rw-s-.4*e)
    ry=ry+s+.25*e
    if look.pending then
        tex("aba.new",look.wanted.icon,rx,ry,s,s)
        text("aba.newt","Vai ficar: "..tostring(look.wanted.name),"winRow",fx(t,"fx1"),rx+s+.4*e,ry+(s-st.sizes.winRow*LINE)/2,rw-s-.4*e)
        ry=ry+s+.3*e
    else ry=ry+text("aba.same","Igual ao escolhido.","winRowNote",t.inkSoft,rx,ry,rw)+.3*e end
    local mode=rule.name or "rec"
    ry=ry+pills({{"aba.rec","Recomendado",{selected=mode=="rec",group="aba.nmode",tip={"Nome recomendado","Das categorias, na ordem da aba, e o ícone da primeira."},onClick=function() org().SetTabName(tb.key,"rec"); relayout() end}},
        {"aba.pers","Personalizado",{selected=mode=="pers",group="aba.nmode",tip={"Nome personalizado","Nome e ícone escolhidos por você."},
            onClick=function() org().SetTabName(tb.key,"pers",rule.pName or look.game.name,rule.pIcon or (look.game.icon and tostring(look.game.icon))); relayout() end}},
        {"aba.game","Do jogo",{selected=mode=="game",group="aba.nmode",tip={"Manter o do jogo","O NerdWow não propõe troca nesta aba."},onClick=function() org().SetTabName(tb.key,"game"); relayout() end}}},rx,ry,rw)+.4*e
    if mode=="pers" then
        local name=rule.pName or ""
        local fw=math.min(rw,20*e)
        local eh=edit("aba.pname",name,rx,ry,fw,{hint=look.wanted.name or "Nome da aba",max=O.TAB_NAME_MAX,speak="Nome da aba, até "..O.TAB_NAME_MAX.." letras",
            onText=function(v) org().SetTabName(tb.key,"pers",O.CleanTabName(v) or false,rule.pIcon) end})
        text("aba.pcount",O.Letters(name).."/"..O.TAB_NAME_MAX,"winRowNote",t.inkSoft,rx+fw+.4*e,ry+(eh-st.sizes.winRowNote*LINE)/2,4*e)
        ry=ry+eh+.3*e
        ry=iconPicker("aba.ic",rule.accept,rule.pIcon,rx,ry,rw,function(icon) org().SetTabName(tb.key,"pers",rule.pName or look.game.name,tostring(icon)); relayout() end)
    else
        ry=ry+text("aba.recnote",rule.misc and "Aba de Diversos: \"Diversos\" com o ponto de interrogação." or
            ("Vem das categorias, na ordem da aba, e o ícone da primeira. Passou de "..O.TAB_NAME_MAX.." letras: nomes curtos, depois a primeira e \"+N\"."),
            "winRowNote",t.inkSoft,rx,ry,rw,true)+.4*e
    end
    local why=lookReason(tb.kind)
    local acts={{"aba.apply","Aplicar no jogo",{primary=true,disabled=not look.pending or why~=nil,tip={"Aplicar no jogo",why or (look.pending and "Troca o nome e o ícone desta aba no jogo." or "Nada a trocar.")},
        onClick=function() local n,err=org().ApplyTabLook(visitOf(tb.kind),tb.key); st.message=not n and (REASONS[err] or tostring(err)) or nil; relayout() end}}}
    if look.orig then
        acts[#acts+1]={"aba.restore","Voltar ao original ("..look.orig.name..")",{disabled=why~=nil,tip={"Voltar ao original",why or "Devolve o nome e o ícone que a aba tinha antes da primeira troca."},
            onClick=function() local ok,err=org().RestoreTabLook(tb.key); st.message=not ok and (REASONS[err] or tostring(err)) or nil; relayout() end}}
    end
    ry=ry+pills(acts,rx,ry,rw)+.3*e
    if why and look.pending then ry=ry+text("aba.why",why,"winRowNote","ffcf6a",rx,ry,rw,true)+.3*e end
    -- Prévia da grade depois de organizar, com a legenda.
    local py=math.max(ly,ry)+.6*e
    py=py+text("aba.prevh",(look.wanted.name or tb.label).." depois de organizar · "..bankName(tb.kind),"winRow",t.ink,0,py,w)+.3*e
    if status then
        local cells={}
        local before={}
        for _,sk in pairs(plan.scope.containers[status.ci].items or {}) do before[sk.item]=true end
        for slot,tg in pairs(plan.targets[status.ci] or {}) do cells[slot]={item=tg.item,count=tg.count,mark=not before[tg.item] and "in" or nil,tip=not before[tg.item] and "entra de outra aba" or nil} end
        for slot,sk in pairs(plan.scope.containers[status.ci].items or {}) do if plan.fixed[status.ci] and plan.fixed[status.ci][slot] then cells[slot]={item=sk.item,count=sk.count,tip="fica onde está"} end end
        local gh=grid("aba.grid",tb.kind=="guild" and "guild" or "bank",cells,plan.scope.containers[status.ci].slots or 98,0,py,math.min(w,40*e))
        py=py+gh+.4*e
        local leg={}
        local cat=catalog()
        for id,n in pairs(counts) do local c=cat.byID[id]; leg[#leg+1]={"aba.leg."..id,(c and c.name or "sem categoria").."  "..n,{tip={c and c.name or "Sem categoria",n.." pilhas nesta aba"}}} end
        table.sort(leg,function(a,b) return a[2]<b[2] end)
        leg[#leg+1]={"aba.leg.in","entra de outra aba",{tip={"Marca verde","Pilhas que entram nesta aba vindas de outra."}}}
        py=py+pills(leg,0,py,w)+.3*e
    else
        py=py+text("aba.off",live and "Clique em Ver o plano (rodapé) para ver a prévia desta aba." or
            ("Esta aba é de outra visita. Abra o "..(tb.kind=="guild" and "banco da guilda" or "banco").." para ver a prévia."),"winRowNote",t.inkSoft,0,py,w,true)+.3*e
    end
    return py
end

-- Categorias: do jogo e personalizadas, origem, incluídas, itens (tirar e pôr), tirados por você, usada nas abas, fica comigo,
-- ordem guilda e Bando de Guerra, criar, renomear, ícone, cor, apagar (com confirmação) e "O que o NerdWow guarda".
local function model() return org().Model() end
local function setModel(m)
    if not org().SetModel(m) then
        st.categoryMessage="Não foi possível guardar as categorias agora."
        if addon.Wow and addon.Wow.Print then addon.Wow.Print(st.categoryMessage) end
    end
    relayout()
end
-- Itens da conta de uma categoria (membros pela base e pelas personalizadas). Devolve { item(dados), key, count }.
-- 0.34.0: na ordem em que vão para o banco (ordem manual da categoria, depois a automática: expansão, perícia, nível,
-- qualidade e nome), guardada por catálogo (o catálogo muda quando o modelo ou a ordem mudam).
local itemInfoByID
function accountItems(catID)
    local a=inv()
    local cat=catalog()
    if st.itemsFor==cat and st.itemsCache[catID] then return st.itemsCache[catID] end
    if st.itemsFor~=cat then st.itemsFor,st.itemsCache=cat,{} end
    local list,seen={},{}
    local sample=org().Sample()
    local groups=a and a.Groups() or {}
    if sample and sample.drawingItems then
        groups={}
        for _,container in ipairs(sample.containers) do
            for _,entry in pairs(container.items) do
                groups[#groups+1]={item=sample.info[entry.item],key=entry.item,holders={{count=entry.count,tabKey=container.key}}}
            end
        end
    end
    for _,g in ipairs(groups) do
        local base=O.CategoryOf(cat,g.item,g.holders and g.holders[1])
        if base and O.Members(cat,base,g.item,g.holders and g.holders[1])[catID] then
            local n=0; for _,h in ipairs(g.holders or {}) do n=n+(h.count or 0) end
            local existing=seen[g.item.itemID]
            if existing then existing.count=existing.count+n
            else
                local holderTabs={}
                for _,h in ipairs(g.holders or {}) do
                    local kind=h.kind=="char" and h.place=="bank" and "bank" or h.kind
                    local id=kind=="guild" and h.tab or (kind=="bank" or kind=="warband") and Acc.BagIndexOf(kind,h.tab)
                    local key=h.tabKey or (id and O.TabKey(kind,h.owner,id))
                    if key then holderTabs[key]=true end
                end
                local entry={item=g.item,count=n,base=base,key=g.key,holderTabs=holderTabs}
                list[#list+1]=entry
                if g.item.itemID then seen[g.item.itemID]=entry end
            end
        end
    end
    local model_=cat.model
    local edit=model_.edits[catID]
    for _,custom in ipairs(model_.custom) do if custom.id==catID then edit=custom; break end end
    for _,id in ipairs(edit and edit.plus or {}) do
        if not seen[id] then
            local it=itemInfoByID(id)
            list[#list+1]={item=it,count=0,base=catID,key=tostring(id)}; seen[id]=true
        end
    end
    O.SortMembers(cat,catID,list)
    st.itemsCache[catID]=list
    return list
end
W.AccountItems=accountItems
itemInfoByID=function(id)
    local sample=org().Sample()
    if sample then return sample.info[tostring(id)] or {itemID=id,pending=true} end
    local a=inv()
    for _,g in ipairs(a and a.Groups() or {}) do if g.item.itemID==id then return g.item end end
    return a and a.Info(tostring(id)) or {itemID=id}
end

local function itemInput(value)
    if type(value)~="string" then return end
    local trimmed=value:match("^%s*(.-)%s*$")
    local payload=trimmed:match("|H(item:[^|]+)|h") or trimmed
    local id=tonumber(payload:match("^%d+$") or payload:match("^item:(%d+)$") or payload:match("^item:(%d+):"))
    if id and id>0 and id<=2147483647 then return id,trimmed:match("|h%[(.-)%]|h") end
end

local NO_ITEM="Não encontrei esse nome nos itens que o NerdWow já viu. Arraste o item da bolsa, use Shift+clique ou cole o link ou o ID."
local WAIT_ITEMS="Carregando nomes de itens conhecidos…"
local UNAVAILABLE_ITEMS="Alguns nomes não chegaram do cliente. "
local function missingItemMessage(invalid,unavailable)
    if invalid then return "Nenhum item encontrado para esse ID." end
    return (unavailable or 0)>0 and UNAVAILABLE_ITEMS..NO_ITEM or NO_ITEM
end
local function categorySearch(value)
    local query=value:match("^%s*(.-)%s*$")
    local id,label=itemInput(query)
    local C=G("C_Item")
    if id then
        if not org().Sample() and C and C.DoesItemExistByID and not C.DoesItemExistByID(id) then return {},false,true end
        return {{itemID=id,name=label or itemInfoByID(id).name}}
    end
    if query=="" then return {} end
    local fold=addon.ItemSearch.Fold
    local q=fold(query)
    local api,a=org(),inv()
    local sample,cat=api.Sample(),catalog()
    local version=not sample and a and a.Version()
    local previous=st.itemSearch
    if previous and previous.query==q and previous.cat==cat and previous.sample==sample
        and (previous.pending or previous.version==version) then return previous.hits,previous.pending,false,previous.unavailable end
    local job={query=q,cat=cat,sample=sample,version=version,hits={},pending=true,unavailable=0}
    st.itemSearch=job
    local ids,seen,known={},{},{}
    local function include(id,item)
        if not id then return end
        if not seen[id] then ids[#ids+1]=id; seen[id]=true end
        if item and item.name then known[id]=item end
    end
    local exact=not sample and C and C.GetItemInfoInstant and C.GetItemInfoInstant(query)
    if not sample and type(exact)=="number" and exact>0 then include(exact) end
    if not sample or not sample.searchOnly then
        for _,group in ipairs(a and a.Groups() or {}) do include(group.item.itemID,group.item) end
    end
    if sample then for _,item in pairs(sample.info) do include(item.itemID,item) end end
    local function addIDs(list) for _,id in ipairs(list or {}) do if id~=0 then include(id) end end end
    for _,edit in pairs(cat.model.edits) do addIDs(edit.plus); addIDs(edit.minus) end
    for _,edit in ipairs(cat.model.custom) do addIDs(edit.plus); addIDs(edit.minus) end
    addIDs(cat.model.keep)
    for _,drawing in pairs(api.Order()) do addIDs(drawing) end
    local learned=sample and (sample.learned or {}) or api.Learned()
    for _,items in pairs(learned) do addIDs(items) end
    local function match(item)
        if item and item.name and fold(item.name):find(q,1,true) and #job.hits<6 then job.hits[#job.hits+1]=item end
    end
    local timer=G("C_Timer")
    local index=1
    local function info(id)
        return known[id] or (sample and sample.info[tostring(id)]) or (not sample and a and a.Info(tostring(id),true))
    end
    local step
    local function current() return st.itemSearch==job and org().Sample()==sample end
    local function repaint() if current() and W.Shown() and st.section=="categorias" then W.RelayoutSoon(true) end end
    local function resume()
        addon.Performance.Timer("BankOrganizerWindow.After3",timer.After,0,safe(function() step(); repaint() end,"category_search"))
    end
    step=function()
        if not current() then return end
        local wave={waiting=0,open=true,cancels={}}
        local last=timer and math.min(#ids,index+31) or #ids
        while index<=last and #job.hits<6 do
            local id=ids[index]; index=index+1
            local item=info(id)
            if item and item.name then match(item)
            elseif timer and (sample and sample.loadSearchItem or not sample and G("Item") and Item.CreateFromItemID
                and (not C or not C.DoesItemExistByID or C.DoesItemExistByID(id))) then
                wave.waiting=wave.waiting+1
                local function loaded()
                    if not current() or not wave.open then return end
                    wave.waiting=wave.waiting-1
                    local received=info(id)
                    if received and received.name then match(received) else job.unavailable=job.unavailable+1 end
                    if wave.waiting==0 and wave.sent then wave.open=false; resume() end
                end
                if sample then sample.loadSearchItem(id,loaded)
                else
                    local request=Item:CreateFromItemID(id)
                    local callback=safe(loaded,"category_item_load")
                    if request.ContinueWithCancelOnItemLoad then
                        local cancel=request:ContinueWithCancelOnItemLoad(callback)
                        if type(cancel)=="function" then wave.cancels[#wave.cancels+1]=cancel end
                    else request:ContinueOnItemLoad(callback) end
                end
            elseif not item or not item.name then
                job.unavailable=job.unavailable+1
            end
        end
        wave.sent=true
        if wave.waiting>0 then
            addon.Performance.Timer("BankOrganizerWindow.After4",timer.After,3,safe(function()
                if not wave.open then return end
                wave.open=false
                for _,cancel in ipairs(wave.cancels) do cancel() end
                if current() then job.unavailable=job.unavailable+wave.waiting; step(); repaint() end
            end,"category_search"))
        elseif index<=#ids and #job.hits<6 then
            wave.open=false; resume()
        else
            job.pending=false; job.version=not sample and a and a.Version(); wave.open=false
        end
    end
    step()
    return job.hits,job.pending,false,job.unavailable
end

function W.CheckSampleSearch(wait)
    local api=org()
    local original,plan=api.Sample(),api.Plan()
    if not original then return {} end
    local sample={kind="warband",containers={},rules={},searchOnly=true,info={
        ["900001"]={itemID=900001,name="Barra de Elemêntio Encantada",icon=134580},
        ["900002"]={itemID=900002,name="Barra de Elemêntio",icon=134580}},
        learned={min={900003}}}
    sample.loadSearchItem=function(id,loaded)
        addon.Performance.Timer("BankOrganizerWindow.After5",C_Timer.After,0,function() sample.info[tostring(id)]={itemID=id,name="Minério de teste fora do cache"}; loaded() end)
    end
    api.UseSampleForTest(sample)
    local function query(value)
        local hits,pending=categorySearch(value)
        local waited=pending
        for _=1,12 do if not pending then break end; wait(0); hits,pending=categorySearch(value) end
        return pending and {} or hits,waited
    end
    local cold,waiting=query("fora do cache")
    local first=query("ELEMÊNTIO ENCANTADA")
    local folded=query("elementio encantada")
    local multiple=query("barra de elementio")
    local none=query("inexistente neste conjunto")
    st.itemSearch=nil
    api.UseSampleForTest(original)
    if plan then api.SetPlanForTest(plan,plan.scope) end
    return {accent=#first==1 and first[1].itemID==900001,partial=#folded==1 and folded[1].itemID==900001,
        multiple=#multiple==2,cold=waiting and #cold==1 and cold[1].itemID==900003,empty=#none==0}
end

local function categoryOpen()
    if not W.Shown() or st.section~="categorias" then return false end
    local run=org().Current()
    return (not run or run.finished) and not (addon.BankProof and addon.BankProof.Active())
end

local function plain(value)
    local secret=G("issecretvalue")
    if not (secret and secret(value)) then return value end
end

local function cursorItem()
    local cursor=G("GetCursorInfo")
    if not cursor then return end
    local kind,id,link=cursor()
    local secret=G("issecretvalue")
    if secret and secret(kind) then return "unknown" end
    return kind,plain(id),plain(link)
end

local function feedback(message)
    st.categoryMessage=message
    relayout()
    local printLocal=addon.Wow and addon.Wow.Print
    if printLocal then printLocal(message) end
end

local function returnCursor(read,clear,synthetic)
    local ok=clear and pcall(clear)
    local kind=read()
    local returned=ok and kind==nil
    if returned and not synthetic then
        addon.DiagnosticAPI.Record("interface","organizer_category_cursor_returned",
            {message="Item devolvido ao espaço de origem."},{stage="category_item"})
    elseif not returned then
        addon.DiagnosticAPI.Record("interface","organizer_category_cursor",{message="O jogo não confirmou a devolução do cursor."},
            {stage="category_item"})
    end
    return returned
end

local function addCategoryItem(id,label,synthetic)
    local function report(message)
        if synthetic then st.categoryMessage=message else feedback(message) end
    end
    if combat() then report("Espere o combate acabar para pôr itens na categoria."); return false end
    if not id then report("O jogo não informou o ID do item."); return false end
    local cat=catalog()
    local category=cat.byID[st.cat]
    if not category then return false end
    local it=itemInfoByID(id)
    local name=it.name or label or ("Item "..id)
    local base=cat.owner[id] or O.CategoryOf(cat,it,{})
    if O.Members(cat,base,it,{})[category.id] then
        report(name.." já está em "..category.name..".")
        return false
    end
    local previous=base and cat.byID[base]
    local current=model()
    local changed=O.ModelPut(current,category.id,id,base)
    local target=changed.edits[category.id]
    if category.custom then
        for _,custom in ipairs(changed.custom) do if custom.id==category.id then target=custom; break end end
    end
    local included=false
    for _,entry in ipairs(target and target.plus or {}) do if entry==id then included=true; break end end
    if not included then report("A categoria atingiu o limite de itens postos."); return false end
    local selectedPage=st.gridCat==category.id and st.gridInfo and st.gridInfo.page
    if not org().SetModel(changed) then report("Não foi possível guardar a categoria."); return false end
    if selectedPage and selectedPage>0 and st.gridPages and st.gridPages[selectedPage] then
        local currentPage
        for i,savedID in ipairs(st.gridIDs or {}) do if savedID==id then currentPage=math.ceil(i/GRID.slots); break end end
        if currentPage and currentPage~=selectedPage and st.gridDrawing.counts[selectedPage]<GRID.slots then
            W.MoveToPage(id,selectedPage)
        end
    end
    if not synthetic then
        st.itq=""
        local box=ui.objs.edit and ui.objs.edit["cat.itq"]
        if box then box:SetText("") end
    end
    report((previous and (name.." mudou de "..previous.name.." para "..category.name..".") or
        (name.." entrou em "..category.name..".")).." Use Ver o plano para recalcular.")
    return true
end

local function receiveCategoryItem(read,clear,synthetic)
    if not categoryOpen() then return false end
    local kind,id,link=read()
    if kind~="item" then return false end
    local linked,label=itemInput(link)
    if not returnCursor(read,clear,synthetic) then feedback("O jogo não devolveu o item. Cancele o cursor antes de continuar."); return true end
    if type(id)~="number" or id<1 or id>2147483647 or id%1~=0 then id=linked end
    addCategoryItem(id,label,synthetic)
    return true
end

function W.ReceiveCategoryItem()
    return receiveCategoryItem(cursorItem,G("ClearCursor"))
end

function W.ReceiveSampleCategoryItem(read,clear)
    if org().Sample() then return receiveCategoryItem(read,clear,true) end
end

local function receiveCategoryLink(link,modified,read,clear,synthetic)
    if not categoryOpen() then return end
    link=plain(link)
    local id,label=itemInput(link)
    if not id or not link:find("|Hitem:",1,true) then return end
    if not (modified and modified("CHATLINK")) then return end
    if read()=="item" and not returnCursor(read,clear,synthetic) then
        feedback("O jogo não devolveu o item. Cancele o cursor antes de continuar.")
        return
    end
    return addCategoryItem(id,label,synthetic)
end
local function categoryLink(link) return receiveCategoryLink(link,G("IsModifiedClick"),cursorItem,G("ClearCursor")) end

local function submitCategory(value,synthetic)
    local hits,pending,invalid,unavailable=categorySearch(value)
    if #hits==1 and not pending then return addCategoryItem(hits[1].itemID,hits[1].name,synthetic) end
    local message=pending and WAIT_ITEMS or #hits==0 and missingItemMessage(invalid,unavailable) or "Escolha um item nos resultados."
    feedback(message)
end
function W.ReceiveSampleCategoryLink(link,shift)
    if not org().Sample() or not categoryOpen() then return end
    if shift then return receiveCategoryLink(link,function() return true end,function() end,nil,true) end
    return submitCategory(link,true)
end

function W.CheckSampleSteel()
    local api=org()
    local original=api.Sample()
    local originalPlan=api.Plan()
    if not original then return {} end
    local checks={}
    local link="|Hitem:3859|h[Barra de aço]|h"
    for _,method in ipairs({"cursor","shift","link","cheia"}) do
        local sample=addon.SelfTestFixtures.OrganizerSteel()
        if method=="cheia" then sample.containers[2].items={{item="2770",count=20},{item="2771",count=20}} end
        api.UseSampleForTest(sample)
        W.Open("categorias"); W.SetCategoryForTest("min")
        local countBefore=#api.Catalog().list
        local oldScope=api.Scope("warband","organize")
        local oldPlan=O.Plan(oldScope)
        api.SetPlanForTest(oldPlan,oldScope)
        local ok
        if method=="cursor" then
            local held=true
            ok=W.ReceiveSampleCategoryItem(function() if held then return "item",3859,link end end,function() held=false end)
            ok=ok and not held
        else ok=W.ReceiveSampleCategoryLink(link,method=="shift") end
        local staleCleared=api.Plan()==nil
        local cat=api.Catalog()
        local scope=api.Scope("warband","organize")
        local plan=O.Plan(scope)
        local target=plan.targets[2][1]
        local source=plan.stackList[1]
        local expected
        if method=="cheia" then
            expected=source.dest==3 and #(source.reasons or {})>0 and
                table.concat(source.reasons," "):find("Mineração",1,true)~=nil
        else
            expected=source.dest==2 and target and target.item=="3859" and target.count==20 and not plan.targets[2][2]
        end
        checks[method]=ok==true and oldPlan.stackList[1].dest==1 and staleCleared and expected==true and
            not plan.failure and #cat.list==countBefore and #api.Tabs("warband")==3 and
            O.CategoryOf(cat,sample.info["3859"],{})=="min" and
            (st.categoryMessage or ""):find("mudou de Ferraria para Mineração",1,true)~=nil
    end
    api.UseSampleForTest(original)
    if originalPlan then api.SetPlanForTest(originalPlan,originalPlan.scope) end
    st.categoryMessage=nil
    return checks
end

function W.CheckSamplePages()
    local api=org()
    local original,originalPlan=api.Sample(),api.Plan()
    if not original then return {} end
    local checks={}
    local sample=addon.SelfTestFixtures.OrganizerPages(false)
    api.UseSampleForTest(sample)
    st.gridPage=st.gridPage or {}; st.gridPage.min=1
    W.Open("categorias"); W.SetCategoryForTest("min")
    local surface=W.Surface()
    local grid=surface.grid
    checks.two=grid.pages==2 and grid.pageTabs[1].label=="Mineração antiga" and grid.pageTabs[2].label=="Mineração nova"
        and surface.pill["cat.gp1"].tip[1]:find("Mineração antiga",1,true)~=nil
        and surface.pill["cat.gp2"].tip[1]:find("Mineração nova",1,true)~=nil
    local migrated=api.Order().min
    checks.migration=api.DrawingMigrated("min")==true and migrated and migrated[1]==919001 and migrated[99]==919002 and #migrated==99
    local link="|Hitem:3575|h[Barra de ferro]|h"
    checks.iron=W.ReceiveSampleCategoryLink(link)==true and st.gridIDs[2]==3575 and st.gridInfo.pages==2
    local function ironDestination()
        local scope=api.Scope("warband","organize")
        local plan=O.Plan(scope)
        for _,entry in ipairs(plan.stackList) do if entry.key=="3575" then return entry.dest,entry end end
    end
    checks.plan=ironDestination()==1
    local cell=ui.objs.gcell["cat.g2"]
    checks.drag=W.PickGridItem(cell) and W.DropOn({page=2}) and api.PageTargets().min[3575]=="warband:16" and ironDestination()==2
    checks.shortcut=W.MoveToPage(3575,1) and api.PageTargets().min[3575]=="warband:15" and ironDestination()==1
    sample=addon.SelfTestFixtures.OrganizerPages(false)
    sample.rules[2].accept={"her"}
    api.UseSampleForTest(sample); W.SetCategoryForTest("min")
    checks.single=W.ReceiveSampleCategoryLink(link)==true and st.gridInfo.pages==1
        and st.gridIDs[1]==919001 and st.gridIDs[2]==919002 and st.gridIDs[3]==3575
    sample=addon.SelfTestFixtures.OrganizerPages(true)
    api.UseSampleForTest(sample); W.SetCategoryForTest("min")
    local added=W.ReceiveSampleCategoryLink(link)
    local dest,entry=ironDestination()
    checks.full=added==true and st.gridInfo.pages==1 and st.gridInfo.overflow==1 and W.Text("cat.overflow")~=nil and dest==4
        and entry and table.concat(entry.reasons or {}," "):find("Mineração",1,true)~=nil and ui.used[ui.objs.pill["cat.linkTab"]]==true
    sample.rules[1].accept={"her"}; W.SetCategoryForTest("min")
    checks.empty=st.gridInfo.draft==true and st.gridInfo.pages==1 and W.Text("cat.nopage")~=nil and ui.used[ui.objs.pill["cat.linkTab"]]==true
    api.UseSampleForTest(original)
    if originalPlan then api.SetPlanForTest(originalPlan,originalPlan.scope) end
    st.categoryMessage=nil
    return checks
end

-- 0.57.0: categoria personalizada nova, sem aba ligada (Dev/Organização-dos-bancos.md, "Categoria sem aba"). Amostra
-- fictícia (o perfil não muda): "+ Criar categoria" mostra o aviso, Editar a aba e a lista; a lista recebe itens pelo
-- cursor, Shift+clique, link, ID e busca sem acento; incluir uma categoria, tirar e devolver aparecem com a origem.
-- Devolve as conferências, link() (liga uma aba vazia à categoria e confere que os itens entram no desenho, na
-- primeira casa livre) e restore() (volta à amostra anterior). Para o print, a janela fica na lista até link().
function W.SampleNewCategory(wait)
    local api=org()
    local original,originalPlan=api.Sample(),api.Plan()
    if not original then return nil end
    local checks={}
    local sample=addon.SelfTestFixtures.OrganizerNewCategory()
    api.UseSampleForTest(sample)
    W.Open("categorias"); W.Click("cat.new")
    local id=st.cat
    local created=catalog().byID[id]
    -- 0.58.0: a categoria nova mostra a grade, com a página única de rascunho.
    local draftPill=ui.objs.pill["cat.draft"]
    local draftTitle=draftPill and ui.used[draftPill] and draftPill.label:GetText() or ""
    checks.created=created~=nil and created.custom==true and st.gridInfo.draft==true and st.gridInfo.pages==1
        and draftTitle:find(O.DRAFT_TITLE,1,true)==1
    local button=ui.objs.pill["cat.linkTab"]
    checks.notice=W.Text("cat.nopage")==W.NO_TAB and button~=nil and ui.used[button]==true and button.label:GetText()=="Editar a aba"
    local function rowOf(itemID)
        for key,b in pairs(ui.objs.pill) do
            if ui.used[b] and b.listItem==itemID and key:find("^cat%.l[io]%d") then return key,b end
        end
    end
    local function listed(itemID,needle)
        local _,b=rowOf(itemID)
        return b~=nil and table.concat(b.tip," "):find(needle,1,true)~=nil
    end
    local PUT="Origem: posto por você"
    local held=true
    checks.cursor=W.ReceiveSampleCategoryItem(function() if held then return "item",3575,"|Hitem:3575|h[Barra de ferro]|h" end end,
        function() held=false end)==true and not held and listed(3575,PUT)
    checks.shift=W.ReceiveSampleCategoryLink("|Hitem:3859|h[Barra de aço]|h",true)==true and listed(3859,PUT)
    checks.link=W.ReceiveSampleCategoryLink("|Hitem:2771|h[Minério de Estanho]|h")==true and listed(2771,PUT)
    checks.id=W.ReceiveSampleCategoryLink("2838")==true and listed(2838,PUT)
    local searched
    for _=1,12 do
        searched=W.ReceiveSampleCategoryLink("pedra de afiacao grosseira")
        if searched then break end
        wait(0)
    end
    checks.search=searched==true and listed(2863,PUT)
    local base=O.CategoryOf(catalog(),sample.info["2770"],{})
    local baseName=base and catalog().byID[base] and catalog().byID[base].name
    if base then W.Click("cat.inc."..base) end
    checks.include=baseName~=nil and listed(2770,"Origem: incluído por "..baseName)
    local key=rowOf(2770)
    if key then W.Click(key) end
    checks.select=st.selItem==2770 and ui.used[ui.objs.pill["cat.selout"]]==true
    if checks.select then W.Click("cat.selout") end
    checks.take=listed(2770,"Tirado por você")
    key=rowOf(2770)
    if checks.take and key then W.Click(key) end
    checks.back=listed(2770,"Origem: incluído por")
    W.Click("cat.linkTab")
    checks.button=st.section=="aba"
    W.Open("categorias")
    checks.button=checks.button and st.cat==id and st.gridInfo.draft==true
    local members={}
    for _,entry in ipairs(accountItems(id)) do members[entry.item.itemID]=true end
    -- 0.58.0: os itens já estão nas casas do rascunho; arrumar no rascunho (o último vai para a casa 20) e ligar a aba pelo
    -- caminho da janela (Editar a aba) deixa cada item na mesma casa, agora na página da aba.
    local count=0
    for _ in pairs(members) do count=count+1 end
    local inDraft=0
    for i=1,count do if members[st.gridIDs[i] or 0] then inDraft=inDraft+1 end end
    checks.draft=inDraft==count and count==6
    local last=st.gridIDs[count]
    checks.arrange=last~=nil and W.MoveGridItem(last,20)==true and st.gridIDs[20]==last
    local before={}
    for i=1,GRID.slots do before[i]=st.gridIDs[i] or 0 end
    local function link()
        W.SetTabRule("warband:17",{accept={id}})
        W.SetCategoryForTest(id)
        local same=true
        for i=1,GRID.slots do if (st.gridIDs[i] or 0)~=before[i] then same=false end end
        checks.linked=st.gridInfo.pages==1 and not st.gridInfo.draft and st.gridInfo.overflow==0 and W.Text("cat.nopage")==nil
            and not ui.used[ui.objs.pill["cat.draft"]] and count==6 and same and st.gridIDs[20]==last
        return checks.linked
    end
    local function restore()
        api.UseSampleForTest(original)
        if originalPlan then api.SetPlanForTest(originalPlan,originalPlan.scope) end
        st.categoryMessage=nil; st.selItem=nil; st.cat="min"
        relayout()
    end
    return checks,link,restore
end

local function categoryDropArea(key,x,y,w,h)
    local f=obj("categoryDrop",key,function()
        local frame=CreateFrame("Frame",nil,ui.content)
        frame:EnableMouse(true)
        frame.glow=Kit.texture(frame,"OVERLAY",0)
        frame.glow:SetAllPoints(frame)
        frame.glow:Hide()
        local function receive() safe(W.ReceiveCategoryItem,"category_item")() end
        frame:SetScript("OnReceiveDrag",receive)
        frame:SetScript("OnMouseUp",function(_,button) if button=="LeftButton" then receive() end end)
        frame:SetScript("OnEnter",function(self) self.glow:SetShown(categoryOpen() and cursorItem()=="item") end)
        frame:SetScript("OnLeave",function(self) self.glow:Hide() end)
        frame:SetScript("OnHide",function(self) self.glow:Hide() end)
        return frame
    end)
    f:SetFrameLevel(ui.content:GetFrameLevel()+1)
    Kit.anchor(f,ui.content,x,y,w,h)
    Kit.tint(f.glow,fx(st.theme,"fx1"),.24)
    f:Show()
    mark(f,ui.content,y,h)
end
-- "O que o NerdWow guarda": valores efetivos e seu alcance, sem GUIDs de personagens.
function W.StoreText()
    local m=model()
    local cat=catalog()
    local L={}
    L[#L+1]="Conta › categorias e desenho (só o que difere do padrão)"
    for _,c in ipairs(O.CATEGORIES) do
        local e=m.edits[c.id]
        if e then L[#L+1]=string.format("  %s: mais {%s}, menos {%s}",c.id,table.concat(e.plus,", "),table.concat(e.minus,", ")) end
    end
    for _,c in ipairs(m.custom) do
        L[#L+1]=string.format("  %s = \"%s\", ícone %s, inclui {%s}, mais {%s}, menos {%s}%s",c.id,c.name,c.icon or "-",table.concat(c.include,", "),
            table.concat(c.plus,", "),table.concat(c.minus,", "),c.query and (", busca \""..c.query.."\"") or "")
    end
    if #m.keep>0 then L[#L+1]="  fica comigo: {"..table.concat(m.keep,", ").."}" end
    for id,v in pairs(m.order) do L[#L+1]="  "..id..": Bando de Guerra antes da guilda (padrão: guilda, longo prazo)" end
    for _,c in ipairs(m.custom) do if c.expFrom then L[#L+1]=string.format("  %s: expansões %d a %d",c.id,c.expFrom,c.expTo) end end
    local order=org().Order()
    local ids={}; for id in pairs(order) do ids[#ids+1]=id end; table.sort(ids)
    for _,id in ipairs(ids) do L[#L+1]=string.format("  ordem manual de %s: {%s}",id,table.concat(order[id],", ")) end
    for id,targets in pairs(org().PageTargets()) do
        for item,key in pairs(targets) do
            local kind,_,tab=O.ParseTabKey(key)
            if kind then L[#L+1]=string.format("  %s: item %d em %s, aba %d",id,item,bankName(kind),tab) end
        end
    end
    if #L==1 then L[#L+1]="  nada: tudo como o padrão" end
    local api=org()
    local rules=api.Rules()
    for _,bank in ipairs(W.BANKS) do
        L[#L+1]=bank.name.." › regras "..ruleOwner(api,bank.kind)
        for _,r in ipairs(rules) do
            local kind,_,tab=O.ParseTabKey(r.key)
            if kind==bank.kind then
                L[#L+1]=string.format("  Aba %d: %s, %s%s%s",tab,r.misc and "Diversos" or ("aceita {"..table.concat(r.accept,", ").."}"),
            r.dir=="desc" and "nova » antiga" or "antiga » nova",r.name=="pers" and (", nome \""..tostring(r.pName).."\"") or (r.name=="game" and ", nome do jogo" or ""),
            r.origName and (", original \""..r.origName.."\"") or "")
            end
        end
    end
    L[#L+1]="Modo da guilda: "..(api.GuildKey() and O.GuildModeName(api.GuildMode()) or "sem guilda")
    L[#L+1]="Perfil › levar para a guilda: "..(org().CarryMode()=="lista" and "Prefiro levar na mão (mostrar a lista)" or "Pegar no banco")
    L[#L+1]="Conta › tabela de coleta aprendida: "..#(org().Learned().min or {})+#(org().Learned().her or {})+#(org().Learned().esf or {}).." itens (só IDs)"
    L[#L+1]="O padrão de cada categoria vem do jogo e da tabela de coleta e não é gravado; o nome recomendado também não."
    L[#L+1]="Itens guardados por ID; nada de nomes de outros jogadores."
    return table.concat(L,"\n")
end
function S.categorias(w)
    local e,t=st.e,st.theme
    st.noTabY=nil
    local cat=catalog()
    local rules=org().Rules()
    local c=cat.byID[st.cat] or cat.list[1]
    st.cat=c.id
    local two=w>=34*e
    local lw=two and math.floor(w*.3) or w
    local dx=two and lw+e or 0
    local dw=two and w-lw-e or w
    -- Lista.
    local lead=text("cat.owner","Valem para todos os personagens da conta","winRowNote",t.inkSoft,0,0,w,true)+.35*e
    local ly=lead
    local counts=st.counts
    if not counts or st.countsFor~=cat then
        counts={}
        local a=inv()
        for _,g in ipairs(a and a.Groups() or {}) do
            local base=O.CategoryOf(cat,g.item,g.holders and g.holders[1])
            for id in pairs(O.Members(cat,base,g.item,g.holders and g.holders[1])) do counts[id]=(counts[id] or 0)+1 end
        end
        st.counts,st.countsFor=counts,cat
    end
    local function list(head,items,prefix)
        ly=ly+text(prefix..".h",head,"winNavGroup",t.inkSoft,0,ly,lw)+.25*e
        for _,x in ipairs(items) do
            local _,h=pill(prefix..x.id,x.name,{x=0,y=ly,max=lw,selected=x.id==c.id,count=counts[x.id] or 0,group="cat.list",
                tip={x.name,(x.desc or (x.custom and "Sua categoria" or ""))..". "..(counts[x.id] or 0).." itens na conta."},onClick=function() st.cat=x.id; st.confirm=nil; st.itq=""; st.categoryMessage=nil; st.dwell.Clear(); relayout() end})
            ly=ly+h+.2*e
        end
    end
    list("DO JOGO",cat.ready,"cat.r.")
    list("SUAS CATEGORIAS",cat.custom,"cat.c.")
    local _,nh=pill("cat.new","+ Criar categoria",{x=0,y=ly,primary=true,disabled=#cat.custom>=O.MAX_CUSTOM,tip={"Criar categoria","Nome, ícone, cor, categorias incluídas e itens."},
        onClick=function() local m,id=O.ModelNew(model()); if id then st.cat=id; st.categoryMessage=nil end; setModel(m) end})
    ly=ly+nh+.4*e
    -- Detalhe.
    local y=two and lead or ly+.6*e
    local s=2.4*e
    categoryDropArea("cat.dropHeader",dx,y,dw,s+.6*e)
    rect("cat.head",dx,y,dw,s+.6*e,c.color or "ffffff",.1,.45*e)
    tex("cat.icon",c.icon,dx+.3*e,y+.3*e,s,s)
    text("cat.name",c.name,"winRow",t.ink,dx+s+.7*e,y+.3*e,dw-s-8*e)
    text("cat.kind",c.custom and "personalizada" or "padrão do jogo","winRowNote",t.inkSoft,dx+dw-7*e,y+.3*e,6.6*e)
    text("cat.desc",c.desc or (c.custom and "Categoria criada por você" or ""),"winRowNote",t.inkSoft,dx+s+.7*e,y+.3*e+st.sizes.winRow*LINE,dw-s-1*e)
    y=y+s+1*e
    local origin
    if c.custom then origin="As categorias incluídas abaixo, mais os itens que você pôs, menos os que você tirou"..(c.query and (", mais o que a busca \""..c.query.."\" encontra") or "").."."
    elseif c.gather then origin="Tabela de coleta do NerdWow: minérios e pedras conhecidos e o que você coleta de veios (só depois de uma magia de coleta). Você pode tirar itens ou pôr itens de outra categoria."
    elseif c.query then origin="Coleção de aparências da conta (o que ainda falta coletar). Você pode tirar itens ou pôr itens de outra categoria."
    else origin="Classe e subclasse do item no jogo"..(c.prof and (", mais receitas e ferramentas de "..c.prof) or "")..". Você pode tirar itens ou pôr itens de outra categoria." end
    y=y+text("cat.origin","De onde vêm os itens: "..origin,"winRowNote",t.ink,dx,y,dw,true)+.4*e
    local m=model()
    -- Personalizada: nome, busca, cor, ícone, incluídas e apagar.
    local custom
    for _,x in ipairs(m.custom) do if x.id==c.id then custom=x end end
    if custom then
        local fw=math.min(dw,22*e)
        text("cat.nl","Nome","winRowNote",t.inkSoft,dx,y,fw)
        y=y+st.sizes.winRowNote*LINE
        y=y+edit("cat.ename",custom.name,dx,y,fw,{hint="Nome da categoria",max=O.MAX_NAME,speak="Nome da categoria",
            onEnter=function(v) v=v:match("^%s*(.-)%s*$"); if v~="" then setModel(O.ModelSet(model(),c.id,{name=v})) end end})+.3*e
        text("cat.ql","Busca (opcional, a mesma da aba Itens)","winRowNote",t.inkSoft,dx,y,dw)
        y=y+st.sizes.winRowNote*LINE
        y=y+edit("cat.equery",custom.query or "",dx,y,math.min(dw,30*e),{hint="Ex.: prof:herborismo q:incomum",max=O.MAX_QUERY,speak="Busca da categoria",
            onEnter=function(v)
                local tree,err=addon.ItemSearch.Parse(v,inv() and inv().Vocab() or {chars={}})
                if v~="" and not tree then st.message="Busca: "..tostring(err and err.message); relayout(); return end
                st.message=nil; setModel(O.ModelSet(model(),c.id,{query=v})) end})+.3*e
        local cs={}
        for i,hex in ipairs(COLORS) do cs[#cs+1]={"cat.color"..i,"  ",{selected=(custom.color or "")==hex,group="cat.color",tip={"Cor #"..hex},onClick=function() setModel(O.ModelSet(model(),c.id,{color=hex})) end}} end
        y=y+text("cat.cl","COR","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        y=y+pills(cs,dx,y,dw)+.3*e
        for i,hex in ipairs(COLORS) do local b=ui.objs.pill["cat.color"..i]; if b and ui.used[b] then b.bg.Color(hex,.85) end end
        y=y+text("cat.il","ÍCONE","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        y=iconPicker("cat.ic",custom.include,custom.icon,dx,y,dw,function(icon) setModel(O.ModelSet(model(),c.id,{icon=tostring(icon)})) end)
        y=y+text("cat.incl","INCLUI AS CATEGORIAS","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        local inc={}
        local set={}; for _,id in ipairs(custom.include) do set[id]=true end
        for _,r in ipairs(cat.ready) do inc[#inc+1]={"cat.inc."..r.id,r.name,{selected=set[r.id],group="cat.inc",tip={r.name,set[r.id] and "Incluída: clique para tirar." or "Clique para incluir."},
            onClick=function() setModel(O.ModelInclude(model(),c.id,r.id)) end}} end
        y=y+pills(inc,dx,y,dw)+.4*e
        -- 0.34.0: faixa de expansões (De ... até); "todas" não é gravada.
        local E=addon.ItemSearch.EXPANSIONS
        local from,to=custom.expFrom or 0,custom.expTo or O.EXP_LAST
        local function expName(i) local x=E[i+1]; return x and x.name or tostring(i) end
        local function setRange(a,b)
            a=math.max(0,math.min(O.EXP_LAST,a)); b=math.max(0,math.min(O.EXP_LAST,b))
            if a==0 and b==O.EXP_LAST then setModel(O.ModelSet(model(),c.id,{expFrom=false,expTo=false})) else setModel(O.ModelSet(model(),c.id,{expFrom=a,expTo=b})) end
        end
        y=y+text("cat.exph","EXPANSÕES","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        y=y+pills({{"cat.expde","De: "..expName(from),{cycle=function(step) local a=(from+step)%(O.EXP_LAST+1); setRange(a,math.max(a,to)) end,
                onClick=function() local a=(from+1)%(O.EXP_LAST+1); setRange(a,math.max(a,to)) end,group="cat.exp",
                tip={"De: "..expName(from),"Clique, botão direito ou setas: a primeira expansão da faixa."}}},
            {"cat.expate","até: "..expName(to),{cycle=function(step) local b=(to+step)%(O.EXP_LAST+1); setRange(math.min(from,b),b) end,
                onClick=function() local b=(to+1)%(O.EXP_LAST+1); setRange(math.min(from,b),b) end,group="cat.exp",
                tip={"até: "..expName(to),"Clique, botão direito ou setas: a última expansão da faixa."}}},
            {"cat.expall","Todas",{selected=custom.expFrom==nil,disabled=custom.expFrom==nil,group="cat.exp",tip={"Todas as expansões","Tira a faixa."},onClick=function() setRange(0,O.EXP_LAST) end}}},dx,y,dw)+.2*e
        y=y+text("cat.expnote","Ex.: Esfolamento antigo (Clássico até Cataclysm) e Esfolamento novo (Pandária até Midnight), cada um na sua aba. Item posto por você entra sempre.",
            "winRowNote",t.inkSoft,dx,y,dw,true)+.4*e
        if st.confirm==c.id then
            y=y+pills({{"cat.delyes","Apagar \""..c.name.."\"",{primary=true,tip={"Confirmar","A categoria some das abas que a aceitam."},onClick=function() st.confirm=nil; setModel(O.ModelDelete(model(),c.id)); st.cat="min" end}},
                {"cat.delno","Cancelar",{tip={"Cancelar"},onClick=function() st.confirm=nil; relayout() end}}},dx,y,dw)+.4*e
        else
            y=y+pills({{"cat.del","Apagar categoria",{tip={"Apagar categoria","Pede confirmação."},onClick=function() st.confirm=c.id; relayout() end}}},dx,y,dw)+.4*e
        end
    end
    -- Onde guardar a longo prazo (0.34.0: guilda = longo prazo, Bando de Guerra = passagem; padrão guilda).
    y=y+text("cat.orderh","ONDE GUARDAR A LONGO PRAZO","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
    local warbandFirst=m.order[c.id]==O.ORDER_WARBAND
    y=y+pills({{"cat.og","Guilda primeiro",{selected=not warbandFirst,group="cat.order",tip={"Guilda primeiro","Padrão. O item espera o transporte para a guilda em vez de ir para o Bando de Guerra."},onClick=function() setModel(O.ModelOrder(model(),c.id,false)) end}},
        {"cat.ow","Bando de Guerra primeiro",{selected=warbandFirst,group="cat.order",tip={"Bando de Guerra primeiro","O Bando de Guerra recebe antes da guilda."},onClick=function() setModel(O.ModelOrder(model(),c.id,true)) end}}},dx,y,dw)+.25*e
    y=y+text("cat.ordernote","A guilda guarda a longo prazo; o Bando de Guerra é passagem. Com \"Guilda primeiro\", o item espera o transporte em vez de ir para o Bando de Guerra.",
        "winRowNote",t.inkSoft,dx,y,dw,true)+.4*e
    -- Itens da conta nesta categoria, em grade de 7 linhas por coluna, na ordem em que vão para o banco (0.34.0, Tela 9:
    -- itemsGrid). Arrastar um item sobre outro, ou Alt + setas no item escolhido, muda a posição (ordem manual, gravada só
    -- para as categorias reordenadas); as setas sozinhas andam pela grade.
    local items=accountItems(c.id)
    local keep={}; for _,id in ipairs(m.keep) do keep[id]=true end
    local edits=custom or m.edits[c.id] or {plus={},minus={}}
    local manual=org().HasManualOrder(c.id)
    local headH=text("cat.itemsh","ITENS ("..#items.."), NA ORDEM EM QUE VÃO PARA O BANCO","winNavGroup",t.inkSoft,dx,y,dw*.6)
    if manual then
        local pw,ph=pill("cat.auto","Voltar à ordem automática",{x=-10000,y=-10000,tip={"Voltar à ordem automática","Esquece a ordem manual desta categoria."},
            onClick=function() org().ResetOrder(c.id); relayout() end})
        Kit.anchor(ui.objs.pill["cat.auto"],ui.content,dx+dw-pw,y); mark(ui.objs.pill["cat.auto"],ui.content,y,ph); st.focusables[#st.focusables].y=y
        text("cat.manual","desenho seu","winBadge",fx(t,"fx1"),dx+dw-pw-6*e,y+(ph-st.sizes.winBadge*LINE)/2,5.5*e)
        headH=math.max(headH,ph)
    end
    y=y+headH+.2*e
    y=y+text("cat.ordnote","Ordem automática: expansão, perícia (materiais), nível, qualidade e nome. Arraste um item ou use Alt + setas. Alt + Shift + esquerda/direita muda de aba real.",
        "winRowNote",t.inkSoft,dx,y,dw,true)+.3*e
    -- Cada página de 98 casas corresponde a uma aba existente que aceita a categoria. 0.58.0: sem nenhuma, a página única
    -- de rascunho (O.PagesOrDraft); a grade é a visualização padrão com ou sem aba ligada.
    -- A migração vale também para o rascunho: a ordem antiga de uma categoria hoje sem aba vira as casas do rascunho.
    local n=#items
    local pageTabs,draft=O.PagesOrDraft(org().DrawingPages(c.id))
    local old=org().Order()[c.id]
    local targets=org().PageTargets()[c.id] or {}
    local drawing=O.DrawPages(pageTabs,old,items,targets)
    if old and not org().DrawingMigrated(c.id) then
        if not org().SaveDrawing(c.id,drawing.saved,targets,true) then
            addon.DiagnosticAPI.Record("interface","organizer_drawing_migration",{message="Não foi possível migrar o desenho de "..c.id},{stage="category_drawing"})
        end
    end
    local ids,layout=drawing.ids,drawing.layout
    local extent=#ids
    local function originLabel(entry)
        local code,from=O.ItemOrigin(cat,c.id,entry.item,entry.base)
        if code=="put" then return "posto por você"
        elseif code=="include" then return "incluído por "..tostring(cat.byID[from] and cat.byID[from].name or from)
        elseif code=="search" then return "pela busca"
        elseif c.gather then return "pela tabela de coleta"
        elseif c.query then return "pela coleção de aparências" end
        return "pela classe do item no jogo"
    end
    if st.gridDrag and st.gridDrag.cat~=c.id then W.CancelGridDrag() end
    st.gridIDs,st.gridCat,st.gridPages,st.gridDrawing,st.gridTargets,st.gridDraft=ids,c.id,pageTabs,drawing,targets,draft
    local SL,RW,CL=GRID.slots,GRID.rows,GRID.cols
    local pages=#pageTabs
    st.gridPage=st.gridPage or {}; st.gridColOf=st.gridColOf or {}
    local page=math.min(pages,math.max(1,st.gridPage[c.id] or 1))
    local cell=math.floor(math.min(2.3*e,dw/CL))
    local minCell=math.ceil(GRID.minCell*e)
    local fitCols=CL
    if cell<minCell then cell=minCell; fitCols=math.max(1,math.floor(dw/cell)) end
    local firstCol=math.max(0,math.min(st.gridColOf[c.id] or 0,CL-fitCols))
    local want=st.gridWant
    if st.gridWantID then for i,id in ipairs(ids) do if id==st.gridWantID then want=i end end end
    st.gridWant,st.gridWantID=nil,nil
    if want and want>=1 and want<=pages*SL then
        page=math.ceil(want/SL)
        local col=math.floor(((want-1)%SL)/RW)
        if col<firstCol then firstCol=col elseif col>=firstCol+fitCols then firstCol=col-fitCols+1 end
    end
    st.gridPage[c.id],st.gridColOf[c.id]=page,firstCol
    local sel,selIndex,heldVisible
    -- 0.58.0: o item fixado (Alt+clique) fica no detalhe até outro ser fixado ou a fixação ser desfeita.
    local shownID=st.dwell.Pinned() or st.selItem
    for i,entry in pairs(layout) do
        if entry.item.itemID==shownID then sel,selIndex=entry,i end
        if st.gridDrag and entry.item.itemID==st.gridDrag.id then heldVisible=true end
    end
    if st.gridDrag and not heldVisible then W.CancelGridDrag() end
    st.selIndex=selIndex
    -- Rascunho: o item escolhido pode vir da lista de apoio (inclusive os que não couberam nas 98 casas).
    if draft and shownID and not sel then
        for _,entry in ipairs(items) do if entry.item.itemID==shownID then sel=entry end end
    end
    -- Cabeçalhos clicáveis (também recebem o arraste de um item do desenho).
    if not draft then
        local specs={}
        for pg=1,pages do
            local tb=pageTabs[pg]
            local name=tb.gameName or tb.label
            local ordinal="Aba "..tb.tab
            local title=(name==ordinal and name or ordinal.." · "..name).." · "..bankName(tb.kind).." · "..drawing.counts[pg].."/98"
            specs[#specs+1]={"cat.gp"..pg,title,{selected=pg==page,group="cat.gpage",max=dw,icon=O.TabDisplayIcon(O.TabRule(rules,tb.key),cat),tip={title,"Clique para mostrar a aba; solte um item do desenho para mudar de aba."},
                onClick=function() if st.gridDrag then W.DropOn({page=pg}) else st.gridPage[c.id]=pg; relayout() end end}}
        end
        y=y+pills(specs,dx,y,dw)+.25*e
        for pg=1,pages do ui.objs.pill["cat.gp"..pg].drawingPage=pg end
    else
        -- 0.58.0: sem aba ligada, a grade mostra a página única de rascunho (O.DraftPage): cabeçalho "Ainda sem aba no
        -- banco", o aviso e Editar a aba. Os itens se põem e arrumam pelos mesmos caminhos da grade (arraste, Shift+clique,
        -- link, ID e busca). A lista com a origem de cada item (0.57.0) fica como apoio, abaixo da grade.
        st.noTabY=y
        local title=O.DRAFT_TITLE.." · "..drawing.counts[1].."/98"
        y=y+pills({{"cat.draft",title,{selected=true,group="cat.gpage",max=dw,icon=c.icon,tip={O.DRAFT_TITLE,
            "Rascunho de "..c.name..". Ao ligar a primeira aba, ele vira a página dela, com os itens nas mesmas casas."},
            onClick=function() end}}},dx,y,dw)+.25*e
        y=y+text("cat.nopage",W.NO_TAB,"winRow",t.ink,dx,y,dw,true)+.3*e
        local _,lh=pill("cat.linkTab","Editar a aba",{x=dx,y=y,primary=true,tip={"Editar a aba","Escolha uma aba do banco e acrescente "..c.name.." às categorias que ela aceita."},
            onClick=function() W.SetSection("aba") end})
        y=y+lh+.5*e
    end
    -- Espaços da aba mostrada (por colunas de 7, como a aba do banco).
    st.gridY=y
    if pages>0 then categoryDropArea("cat.dropGrid",dx,y,fitCols*cell,RW*cell) end
    local empties=0
    for k=1,pages>0 and SL or 0 do
        local col=math.floor((k-1)/RW)
        local row=(k-1)%RW
        local index=(page-1)*SL+k
        local entry=layout[index]
        if not entry then empties=empties+1 end
        if col>=firstCol and col<firstCol+fitCols then
            local cx=dx+(col-firstCol)*cell
            local cy=y+row*cell
            local it=entry and entry.item
            local pin=it and O.ManualIndex(catalog(),c.id,it,entry.base)~=nil
            local b=obj("gcell","cat.g"..k,function()
                local f=CreateFrame("Button",nil,ui.content); f:RegisterForClicks("LeftButtonUp")
                if f.RegisterForDrag then f:RegisterForDrag("LeftButton") end
                f:SetScript("OnMouseDown",function(self,button) if button=="LeftButton" then self.dragged=nil end end)
                f:SetScript("OnReceiveDrag",function() safe(W.ReceiveCategoryItem,"category_item")() end)
                f:SetScript("OnClick",function(self,button) safe(function()
                    if not W.ReceiveCategoryItem() then W.GridClick(self,button) end
                end,"organizer_grid")() end)
                f:SetScript("OnEnter",function(self)
                    self.hover=true; if self.paint then self.paint() end
                    if not st.gridDrag then
                        showTip(self,self.tip)
                        if self.itemID and self.itemID~=st.selItem then st.dwell.Enter(self.itemID) end
                    end
                end)
                f:SetScript("OnLeave",function(self) st.dwell.Leave(self.itemID); self.hover=false; if self.paint then self.paint() end; hideTip(self) end)
                f:SetScript("OnDragStart",function(self) safe(function()
                    self.dragged=true
                    W.PickGridItem(self)
                end,"organizer_drag")() end)
                f:SetScript("OnDragStop",function() safe(function() W.DropOn(W.CellUnderMouse()) end,"organizer_drag")() end)
                return f end)
            b.itemID,b.index,b.empty=it and it.itemID or nil,index,it==nil
            b:SetFrameLevel(ui.content:GetFrameLevel()+2)
            b.itemIcon=it and (it.icon or iconPath())
            Kit.anchor(b,ui.content,cx,cy,cell-2,cell-2); b:Show()
            mark(b,ui.content,cy,cell)
            local isSel=it and st.selItem==it.itemID
            local where=string.format("coluna %d, linha %d%s",col+1,row+1,pages>1 and string.format(", página %d de %d",page,pages) or "")
            b.paint=function()
                local px=st.L.px
                local populated=it~=nil
                local resize=b.paintSize~=cell or b.paintRadius~=e or b.paintPx~=px or b.paintPopulated~=populated
                if resize then
                    if populated then
                        b.bg=b.bg or Kit.roundRect(b,"BACKGROUND",0,1)
                        b.edge=b.edge or Kit.ringRect(b,"BORDER",0,"ring9_1")
                        b.bg.Place(0,0,cell-2,cell-2,.25*e)
                        b.edge.Place(0,0,cell-2,cell-2,.25*e,px)
                        b.bg.SetShown(true); b.edge.SetShown(true)
                        if b.emptyFill then b.emptyFill:Hide(); for _,line in ipairs(b.emptyEdges) do line:Hide() end end
                    else
                        if b.bg then b.bg.SetShown(false); b.edge.SetShown(false) end
                        if not b.emptyFill then
                            b.emptyFill=Kit.texture(b,"BACKGROUND",0)
                            b.emptyEdges={}
                            for i=1,4 do b.emptyEdges[i]=Kit.texture(b,"BORDER",0) end
                        end
                        local size=cell-2
                        Kit.anchor(b.emptyFill,b,px,px,size-2*px,size-2*px); b.emptyFill:Show()
                        Kit.anchor(b.emptyEdges[1],b,0,0,size,px)
                        Kit.anchor(b.emptyEdges[2],b,0,size-px,size,px)
                        Kit.anchor(b.emptyEdges[3],b,0,px,px,size-2*px)
                        Kit.anchor(b.emptyEdges[4],b,size-px,px,px,size-2*px)
                        for _,line in ipairs(b.emptyEdges) do line:Show() end
                    end
                    b.paintSize,b.paintRadius,b.paintPx,b.paintPopulated=cell,e,px,populated
                end
                local fill=isSel and fx(t,"fx1") or "000000"
                local opacity=isSel and .45 or it and (b.hover and .5 or .38) or (b.hover and .32 or .22)
                if resize or fill~=b.paintFill or opacity~=b.paintOpacity then
                    if populated then b.bg.Color(fill,opacity) else Kit.tint(b.emptyFill,fill,opacity) end
                    b.paintFill,b.paintOpacity=fill,opacity
                end
                local edge=b.focused and t.ink or it and Q.Color(it.quality or 1) or t.metal
                local alpha=b.focused and 1 or it and (pin and .95 or .7) or (b.hover and .45 or .18)
                if resize or edge~=b.paintEdge or alpha~=b.paintAlpha then
                    if populated then b.edge.Color(edge,alpha)
                    else for _,line in ipairs(b.emptyEdges) do Kit.tint(line,edge,alpha) end end
                    b.paintEdge,b.paintAlpha=edge,alpha
                end
            end
            b.paint()
            if it then
                b.icon=b.icon or Kit.texture(b,"ARTWORK",0)
                b.categoryStripe=b.categoryStripe or Kit.texture(b,"ARTWORK",1)
                Kit.anchor(b.icon,b,2,2,cell-6,cell-6); b.icon:SetTexture(it.icon or iconPath()); b.icon:SetTexCoord(.08,.92,.08,.92); b.icon:Show()
                local stripeHeight=math.max(st.L.px,cell*.08)
                Kit.anchor(b.categoryStripe,b,2,cell-4-stripeHeight,cell-6,stripeHeight)
                Kit.tint(b.categoryStripe,c.color or fx(t,"fx1"),.85); b.categoryStripe:Show()
                local skill=O.Skill(it)
                local exp=it.expansion and addon.ItemSearch.EXPANSIONS[it.expansion+1]
                b.tip={tostring(it.name or it.itemID),(exp and exp.short or addon.ItemSearch.NO_EXPANSION)..(skill and (" · perícia "..skill) or "").." · nível "..O.Level(it)..
                    " · posição "..index.." de "..extent.." · "..where..(pin and " · ordem manual" or "")}
                focusable(b,{activate=function() st.selItem=it.itemID; relayout() end,group="cat.grid",grid={index=index,total=pages*SL,id=it.itemID},
                    label=tostring(it.name or it.itemID)..", posição "..index.." de "..extent..", "..where..(pin and ", ordem manual" or "")..". Alt e setas mudam a posição.",y=cy,h=cell,content=true})
            else
                if b.icon then b.icon:Hide(); b.categoryStripe:Hide() end
                b.tip={"Espaço vazio",where..". Soltar um item aqui o deixa neste espaço."}
                focusable(b,{activate=function() end,group="cat.grid",grid={index=index,total=pages*SL},
                    label="Espaço vazio, "..where..". Soltar um item aqui o deixa neste espaço.",y=cy,h=cell,content=true})
            end
        end
    end
    if pages>0 then y=y+RW*cell+.3*e end
    -- Rolagem para os lados (só quando as 14 colunas não cabem).
    if pages>0 and fitCols<CL then
        local h=pills({{"cat.gleft","Colunas anteriores",{disabled=firstCol==0,group="cat.gscroll",tip={"Colunas anteriores","Também com Shift + roda do mouse sobre a janela."},onClick=function() W.GridScroll(-1) end}},
            {"cat.gright","Próximas colunas",{disabled=firstCol+fitCols>=CL,group="cat.gscroll",tip={"Próximas colunas","Também com Shift + roda do mouse sobre a janela."},onClick=function() W.GridScroll(1) end}}},dx,y,dw)
        y=y+h+.2*e
        y=y+text("cat.gcols",string.format("Colunas %d a %d de %d.",firstCol+1,firstCol+fitCols,CL),"winRowNote",t.inkSoft,dx,y,dw)+.2*e
    end
    if pages>0 then
        y=y+text("cat.gcount",string.format("%d de %d espaços do %s%s. Arraste ou clique no item e depois no destino. Esc ou botão direito cancela.",n-#drawing.overflow,pages*SL,draft and "rascunho" or "desenho",pages>1 and (" ("..pages.." abas reais)") or ""),
            "winRowNote",t.inkSoft,dx,y,dw,true)+.3*e
    end
    if pages>0 and #drawing.overflow>0 then
        y=y+text("cat.overflow",(draft and "Sem espaço no rascunho: ligue uma aba a " or "Sem espaço: ligue outra aba a ")..c.name.." ("..#drawing.overflow.." sem lugar).","winRow",MARK.out,dx,y,dw,true)+.25*e
        local names={}; for _,entry in ipairs(drawing.overflow) do names[#names+1]=entry.item.name or tostring(entry.item.itemID) end
        y=y+text("cat.overflowNames","Sem lugar: "..table.concat(names,", "),"winRowNote",t.inkSoft,dx,y,dw,true)+.25*e
        -- No rascunho, Editar a aba já está no cabeçalho.
        if not draft then
            local _,h=pill("cat.linkTab","Ligar uma aba",{x=dx,y=y,primary=true,tip={"Editar a aba","Escolha uma aba existente e acrescente a categoria."},onClick=function() W.SetSection("aba") end})
            y=y+h+.3*e
        end
    end
    if #drawing.missing>0 then
        local names={}; for _,id in ipairs(drawing.missing) do names[#names+1]=itemInfoByID(id).name or tostring(id) end
        y=y+text("cat.savedWithoutPlace","Desenho salvo, sem lugar atualmente: "..table.concat(names,", "),"winRowNote",t.inkSoft,dx,y,dw,true)+.25*e
    end
    -- Rascunho: a lista com a origem de cada item (0.57.0) como apoio, abaixo da grade; também recebe itens pelo cursor.
    if draft then
        y=y+.2*e
        local listTop=y
        y=y+text("cat.listh","ITENS DA CATEGORIA ("..n..")","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        local level=ui.content:GetFrameLevel()+2
        local function row(key,label,o)
            o.x,o.y,o.max,o.group=dx,y,dw,"cat.items"
            local _,h=pill(key,label,o)
            local b=ui.objs.pill[key]
            b:SetFrameLevel(level)
            b.listItem=o.itemID
            if not b.receivesItems then
                b.receivesItems=true
                b:SetScript("OnReceiveDrag",function() safe(W.ReceiveCategoryItem,"category_item")() end)
            end
            y=y+h+.15*e
        end
        for i,entry in ipairs(items) do
            if i>W.LIST_MAX then break end
            local it=entry.item
            local name=tostring(it.name or ("Item "..tostring(it.itemID)))
            local origin=originLabel(entry)
            row("cat.li"..i,name.." · "..origin,{itemID=it.itemID,icon=it.icon or "INV_Misc_Bag_10",selected=st.selItem==it.itemID,
                tip={name,"Origem: "..origin..". Clique para ver os detalhes ou tirar da categoria."},
                onClick=function() if not W.ReceiveCategoryItem() then st.selItem=it.itemID; relayout() end end})
        end
        for i,id in ipairs(edits.minus or {}) do
            local it=itemInfoByID(id)
            local name=tostring(it.name or ("Item "..tostring(id)))
            row("cat.lo"..i,name.." · tirado por você",{itemID=id,icon=it.icon or "INV_Misc_Bag_10",speak="Devolver "..name,
                tip={"Devolver "..name,"Tirado por você. Clique para devolver a "..c.name.."."},
                onClick=function() if not W.ReceiveCategoryItem() then setModel(O.ModelBack(model(),c.id,id)) end end})
        end
        if n>W.LIST_MAX then
            y=y+text("cat.listmore",string.format("Mostrando %d de %d itens. O rascunho mostra até 98; ligue uma aba para ver todos no desenho.",W.LIST_MAX,n),"winRowNote",t.inkSoft,dx,y,dw,true)+.2*e
        end
        if n==0 and #(edits.minus or {})==0 then
            y=y+text("cat.noitems","Nenhum item ainda. Solte um item aqui, use Shift + clique ou digite o nome, o link ou o ID abaixo.","winRowNote",t.inkSoft,dx,y,dw,true)+.2*e
        end
        categoryDropArea("cat.dropList",dx,listTop,dw,y-listTop)
        y=y+.3*e
    end
    st.gridInfo={items=n,page=page,pages=pages,total=pages*SL,slots=SL,cols=CL,rows=RW,fitCols=fitCols,firstCol=firstCol,cell=cell,empty=empties,pageTabs=pageTabs,overflow=#drawing.overflow,draft=draft}
    if n==0 and not draft then y=y+text("cat.noitems","Nenhum item da conta nesta categoria ainda.","winRowNote",t.inkSoft,dx,y,dw)+.3*e end
    -- Item escolhido: expansão, perícia, nível e posição; tirar da categoria e "fica comigo".
    if sel then
        local it=sel.item
        local s_=2*e
        tex("cat.seli",it.icon,dx,y,s_,s_)
        local skill=O.Skill(it)
        local exp=it.expansion and addon.ItemSearch.EXPANSIONS[it.expansion+1]
        text("cat.seln",tostring(it.name or it.itemID).."  ×"..sel.count,"winRow",Q.Color(it.quality or 1),dx+s_+.4*e,y,dw-s_-.4*e)
        local position=""
        if selIndex then
            local localSlot=(selIndex-1)%SL
            local where=string.format("coluna %d, linha %d",math.floor(localSlot/RW)+1,localSlot%RW+1)
            if pages>1 then where=where..string.format(", página %d de %d",math.ceil(selIndex/SL),pages) end
            position=" · posição "..selIndex.." de "..extent.." · "..where
        end
        local details=(exp and exp.name or addon.ItemSearch.NO_EXPANSION)..(skill and (" · perícia "..skill) or "").." · nível "..O.Level(it)
            ..position.." · "..originLabel(sel)..(st.dwell.Pinned()==it.itemID and " · fixado · Alt+clique solta" or "")
        local detailHeight=text("cat.seld",details,"winRowNote",t.inkSoft,dx+s_+.4*e,y+st.sizes.winRow*LINE,dw-s_-.4*e,true)
        y=y+math.max(s_,st.sizes.winRow*LINE+detailHeight)+.3*e
        y=y+pills({{"cat.selout","Tirar de "..c.name,{tip={"Tirar de "..c.name,c.custom and ("Não entra mais em "..c.name..".") or "Fica sem categoria (vai para Diversos)."},
                onClick=function() st.selItem=nil; setModel(O.ModelTake(model(),c.id,it.itemID)) end}},
            {"cat.selkeep",keep[it.itemID] and "Fica comigo: sim" or "Fica comigo",{selected=keep[it.itemID],
                tip={"Fica comigo","O banco do personagem guarda este item mesmo com aba compartilhada que o aceite."},onClick=function() setModel(O.ModelKeep(model(),it.itemID,not keep[it.itemID])) end}}},dx,y,dw)+.4*e
    elseif n>0 then
        y=y+text("cat.selnone","Selecione um item para ver os detalhes ou tirá-lo da categoria.","winRowNote",t.inkSoft,dx,y,dw)+.3*e
    end
    -- Pôr item por nome literal, vínculo ou ID.
    y=y+.3*e+text("cat.puth","PÔR ITEM NESTA CATEGORIA","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
    y=y+text("cat.puthelp","Solte um item no cabeçalho ou na grade, ou use Shift + clique.", "winRowNote",t.inkSoft,dx,y,dw,true)+.25*e
    y=y+edit("cat.itq",st.itq,dx,y,math.min(dw,24*e),{hint="Nome, link ou ID do item",max=700,speak="Pôr item: nome, link ou ID",
        onText=function(v) st.itq=v; st.categoryMessage=nil; st.itemSearch=nil; relayout() end,
        onEnter=function(v) submitCategory(v) end})+.25*e
    if st.categoryMessage then y=y+text("cat.putstatus",st.categoryMessage,"winRowNote",t.ink,dx,y,dw,true)+.25*e end
    if (st.itq or "")~="" then
        local sug={}
        local hits,pending,invalid,unavailable=categorySearch(st.itq)
        for i,it in ipairs(hits) do
            local base=O.CategoryOf(cat,it,{})
            local current=cat.byID[base]
            local name=it.name or ("Item "..it.itemID)
            local already=O.Members(cat,base,it,{})[c.id]
            local details=already and (" · já está em "..c.name) or (current and (" · hoje em "..current.name) or " · sem categoria")
            sug[#sug+1]={"cat.sug"..i,name..details,{group="cat.sug",icon=it.icon or "INV_Misc_Bag_10",max=dw,tip={name,details},
                onClick=function() addCategoryItem(it.itemID,it.name) end}}
        end
        if #sug>0 then y=y+pills(sug,dx,y,dw)+.3*e end
        if pending or #sug==0 then
            local message=pending and WAIT_ITEMS or missingItemMessage(invalid,unavailable)
            y=y+text("cat.nohit",message,"winRowNote",t.inkSoft,dx,y,dw,true)+.3*e
        end
    end
    -- Tirados por você.
    if not draft and #(edits.minus or {})>0 then
        y=y+.2*e+text("cat.outh","TIRADOS POR VOCÊ","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
        local outs={}
        for i,id in ipairs(edits.minus) do
            local it=itemInfoByID(id)
            outs[#outs+1]={"cat.back"..i,"Devolver: "..tostring(it.name or id),{group="cat.back",tip={"Devolver "..tostring(it.name or id),c.custom and ("Não entra em "..c.name.." agora.") or "Agora sem categoria (vai para Diversos)."},
                onClick=function() setModel(O.ModelBack(model(),c.id,id)) end,speak="Devolver "..tostring(it.name or id)}}
        end
        y=y+pills(outs,dx,y,dw)+.3*e
    end
    -- Usada nas abas.
    local used={}
    for _,tb in ipairs(allTabs()) do
        local r=O.TabRule(rules,tb.key)
        for _,id in ipairs(r.accept) do if id==c.id then used[#used+1]={"cat.used."..tb.key,bankName(tb.kind).." › "..(org().TabLook(tb.key).wanted.name or tb.label),{group="cat.used",
            tip={"Editar a aba"},onClick=function() st.tab=tb.key; W.SetSection("aba") end}} end end
    end
    y=y+.2*e+text("cat.usedh",#used>0 and "USADA NAS ABAS" or "AINDA NÃO ESTÁ EM NENHUMA ABA","winNavGroup",t.inkSoft,dx,y,dw)+.2*e
    if #used>0 then y=y+pills(used,dx,y,dw)+.3*e end
    -- O que o NerdWow guarda.
    local _,sh=pill("cat.store",st.showStore and "Esconder o que o NerdWow guarda" or "O que o NerdWow guarda",{x=dx,y=y+.2*e,tip={"O que o NerdWow guarda","Só as diferenças do padrão, por ID."},
        onClick=function() st.showStore=not st.showStore; relayout() end})
    y=y+.2*e+sh+.3*e
    if st.showStore then y=y+text("cat.storet",W.StoreText(),"winRowNote",t.ink,dx,y,dw,true)+.4*e end
    return math.max(y,ly)
end

-- Ordem manual na grade (0.34.0): o item vai para a posição to (1 = primeira) da lista mostrada; grava a categoria inteira.
function W.MoveGridItem(itemID,to)
    local ids=st.gridIDs
    if not ids or not st.gridCat or not to or to<1 or to>#st.gridPages*GRID.slots then return false end
    local from
    for i,id in ipairs(ids) do if id==itemID then from=i; break end end
    if not from then return false end
    local fromPage,toPage=math.ceil(from/GRID.slots),math.ceil(to/GRID.slots)
    if fromPage~=toPage and ids[to] and ids[to]~=0 then return false end
    local order,changed=O.Reorder({},st.gridCat,ids,itemID,to)
    if not changed then return false end
    local saved=order[st.gridCat]
    for i=#ids+1,#st.gridDrawing.saved do saved[#saved+1]=st.gridDrawing.saved[i] end
    local targets={}; for id,key in pairs(st.gridTargets) do targets[id]=key end
    if fromPage~=toPage then targets[itemID]=st.gridPages[toPage].key end
    local ok=org().SaveDrawing(st.gridCat,saved,targets,false)
    if not ok then feedback("Não foi possível guardar o desenho."); return false end
    st.selItem=itemID
    st.gridWantID=itemID
    relayout()
    return ok
end
function W.MoveToPage(itemID,page)
    if not st.gridPages or not st.gridPages[page] then return false end
    for index,id in ipairs(st.gridIDs) do
        if id==itemID and math.ceil(index/GRID.slots)==page then return false end
    end
    for i=(page-1)*GRID.slots+1,page*GRID.slots do
        if not st.gridIDs[i] or st.gridIDs[i]==0 then return W.MoveGridItem(itemID,i) end
    end
    feedback("Sem espaço nesta aba.")
    return false
end
function W.CellUnderMouse()
    if ui.view.IsMouseOver and not ui.view:IsMouseOver() then return nil end
    for pg=1,#(st.gridPages or {}) do
        local b=ui.objs.pill["cat.gp"..pg]
        if b and ui.used[b] and b:IsShown() and b.IsMouseOver and b:IsMouseOver() then return {page=pg} end
    end
    for _,b in pairs(ui.objs.gcell or {}) do if ui.used[b] and b:IsShown() and b.IsMouseOver and b:IsMouseOver() then return b end end
end
local function moveGridIcon(x,y)
    if not x then
        local cursor=G("GetCursorPosition")
        if not cursor then return end
        local scale=UIParent:GetEffectiveScale()
        x,y=cursor()
        if not x or not y then return end
        x,y=x/scale,y/scale
    end
    local frame=ui.win.body
    local left,bottom,width,height=0,0,UIParent:GetWidth(),UIParent:GetHeight()
    if frame.GetRect then
        local x0,y0,w,h=frame:GetRect()
        if x0 and y0 and w and h then
            local scale=frame:GetEffectiveScale()/UIParent:GetEffectiveScale()
            left,bottom,width,height=x0*scale,y0*scale,w*scale,h*scale
        end
    end
    x=math.max(left+14,math.min(left+width-14,x+12))
    y=math.max(bottom+14,math.min(bottom+height-14,y-12))
    ui.gridGhost:ClearAllPoints()
    ui.gridGhost:SetPoint("CENTER",ui.root,"BOTTOMLEFT",x,y)
end
function W.CancelGridDrag()
    local held=st.gridDrag
    st.gridDrag=nil
    if ui.gridGhost then ui.gridGhost:SetScript("OnUpdate",nil); ui.gridGhost:Hide() end
    return held~=nil
end
function W.PickGridItem(cell)
    W.CancelGridDrag()
    if combat() or not cell.itemID then return false end
    org().ClearOwnedGridCursor()
    hideTip(cell)
    st.gridDrag={id=cell.itemID,cat=st.gridCat}
    st.selItem=cell.itemID
    ui.gridGhost.icon:SetTexture(cell.itemIcon)
    moveGridIcon()
    ui.gridGhost:SetScript("OnUpdate",addon.Performance.Wrap("BankOrganizerWindow.OnUpdate",function() moveGridIcon() end,ui.gridGhost))
    ui.gridGhost:Show()
    return true
end
function W.GridClick(cell,button)
    if button=="RightButton" then return W.CancelGridDrag() end
    if cell.dragged then cell.dragged=nil; return end
    -- Alt+clique fixa o item no detalhe (de novo no mesmo, desfaz); não pega o item para mover.
    if button=="LeftButton" and altDown() and cell.itemID and not st.gridDrag then st.dwell.Pin(cell.itemID); return true end
    if st.gridDrag then return W.DropOn(cell) end
    if W.PickGridItem(cell) then relayout() end
end
-- A célula de destino tem índice mesmo vazia.
function W.DropOn(target)
    local held=st.gridDrag
    W.CancelGridDrag()
    if combat() or not held or not target or held.cat~=st.gridCat or target.itemID==held.id then return false end
    if target.page then return W.MoveToPage(held.id,target.page) end
    return W.MoveGridItem(held.id,target.index)
end
-- Rolagem da grade para os lados, por colunas (só quando as 14 colunas não cabem).
function W.GridScroll(delta)
    local g=st.gridInfo
    if not g or g.fitCols>=g.cols or not st.gridCat then return false end
    local col=math.max(0,math.min(g.cols-g.fitCols,g.firstCol+delta))
    if col==g.firstCol then return false end
    st.gridColOf[st.gridCat]=col
    relayout()
    return true
end
function W.DragForTest(fromIndex,toIndex,whileDragging)
    local from,to
    for _,b in pairs(ui.objs.gcell or {}) do if ui.used[b] then if b.index==fromIndex then from=b elseif b.index==toIndex then to=b end end end
    if not from or (toIndex and not to) then error("célula ausente na grade") end
    from:GetScript("OnDragStart")(from)
    if whileDragging then whileDragging(ui.gridGhost:IsShown()) end
    if not to then from:GetScript("OnDragStop")(from); return false end
    return W.DropOn(to)
end

-- Antes e depois: a grade de agora e a de depois, com o que sai, entra, muda de lugar e fica, mais o resumo.
local function compare(plan,ci)
    local c=plan.scope.containers[ci]
    local before={}
    for slot,e in pairs(c.items or {}) do before[slot]={item=e.item,count=e.count} end
    local leaving,entering,moved,stay={},{},0,0
    local stackAt={}
    for _,s in ipairs(plan.stackList or {}) do
        if s.ci==ci then
            stackAt[s.slot]=s
            if (s.dest or s.toBag) and s.dest~=ci then leaving[#leaving+1]=s; if before[s.slot] then before[s.slot].mark="out" end end
        elseif s.dest==ci then entering[#entering+1]=s end
    end
    local after={}
    for slot,tg in pairs(plan.targets[ci] or {}) do after[slot]={item=tg.item,count=tg.count} end
    for slot,e in pairs(c.items or {}) do if not after[slot] and plan.fixed[ci] and plan.fixed[ci][slot] then after[slot]={item=e.item,count=e.count,mark="stay"} end end
    local incoming={}; for _,s in ipairs(entering) do incoming[s.key]=true end
    local had={}; for _,e in pairs(c.items or {}) do had[e.item]=true end
    for slot,a in pairs(after) do
        if not a.mark then
            local b=c.items and c.items[slot]
            if b and b.item==a.item and b.count==a.count then a.mark="stay" elseif incoming[a.item] and not had[a.item] then a.mark="in" else a.mark="move" end
        end
    end
    for slot,b in pairs(before) do
        if not b.mark then
            local a=after[slot]
            if a and a.item==b.item and a.count==b.count then b.mark="stay"; stay=stay+1 else b.mark="move"; moved=moved+1 end
        end
    end
    return before,after,leaving,entering,moved,stay
end
W.Compare=compare
function S.previa(w)
    local e,t=st.e,st.theme
    local plan=org().Plan()
    if not plan or not plan.scope then
        return text("previa.none","Clique em Ver o plano (rodapé) com o banco aberto: aqui aparece a grade de agora e a de depois de cada aba.","winRowNote",t.inkSoft,0,0,w,true)
    end
    local tabs=plan.tabs or {}
    if #tabs==0 then return text("previa.notabs","Nenhuma aba deste banco tem categorias ou Diversos.","winRowNote",t.inkSoft,0,0,w,true) end
    local idx=1
    for i,tb in ipairs(tabs) do if tb.key==(st.baTab or st.tab) then idx=i end end
    local tb=tabs[idx]
    st.baTab=tb.key
    local function cycle(step) st.baTab=tabs[((idx-1+step)%#tabs)+1].key; relayout() end
    local y=0
    y=y+pills({{"previa.prev","<",{onClick=function() cycle(-1) end,tip={"Aba anterior"},disabled=#tabs<2}},
        {"previa.sel",(tb.bank and bankName(tb.bank) or "").." › "..(org().TabLook(tb.key).wanted.name or tb.label or "Aba"),{selected=true,cycle=cycle,onClick=function() cycle(1) end,tip={"Aba","Setas ou botão direito: outra aba."},max=w*.7}},
        {"previa.next",">",{onClick=function() cycle(1) end,tip={"Próxima aba"},disabled=#tabs<2}}},0,y,w)+.4*e
    local before,after,leaving,entering,moved,stay=compare(plan,tb.ci)
    y=y+pills({{"previa.k.out","Saem "..#leaving,{tip={"Saem desta aba",#leaving.." pilhas"}}},{"previa.k.in","Entram "..#entering,{tip={"Entram",#entering.." pilhas"}}},
        {"previa.k.move","Mudam de lugar "..moved,{tip={"Mudam de lugar",moved.." pilhas"}}},{"previa.k.stay","Ficam "..stay,{tip={"Ficam no mesmo espaço",stay.." pilhas"}}}},0,y,w)+.3*e
    for k,hex in pairs({["previa.k.out"]=MARK.out,["previa.k.in"]=MARK["in"],["previa.k.move"]=MARK.move,["previa.k.stay"]=MARK.stay}) do
        local b=ui.objs.pill[k]; if b and ui.used[b] then b.edge.Color(hex,.9) end
    end
    local kind=tb.bank=="guild" and "guild" or "bank"
    local slots=plan.scope.containers[tb.ci].slots or 98
    local freeBefore,freeAfter=slots,slots
    for _ in pairs(before) do freeBefore=freeBefore-1 end
    for _ in pairs(after) do freeAfter=freeAfter-1 end
    local nowLabel,afterLabel="Agora · "..freeBefore.." livres","Depois · "..freeAfter.." livres"
    local side=w>=30*e
    local gw=side and (w-1.5*e)/2 or w
    text("previa.now",nowLabel,"winRow",t.ink,0,y,gw)
    if side then text("previa.after",afterLabel,"winRow",t.ink,gw+1.5*e,y,gw) end
    y=y+st.sizes.winRow*LINE+.2*e
    for _,cell in pairs(before) do cell.tip=({out="sai desta aba",move="muda de lugar",stay="fica"})[cell.mark] end
    for slot,cell in pairs(after) do
        local old=before[slot]
        if old and old.item==cell.item and old.count<cell.count then
            cell.tip=string.format("Pilha cresce de %d para %d",old.count,cell.count)
        else cell.tip=({["in"]="entra de outra aba",move="muda de lugar",stay="fica"})[cell.mark] end
    end
    local h1=grid("previa.before",kind,before,slots,0,y,gw)
    local h2
    if side then h2=grid("previa.afterg",kind,after,slots,gw+1.5*e,y,gw)
    else y=y+h1+.4*e; text("previa.after",afterLabel,"winRow",t.ink,0,y,gw); y=y+st.sizes.winRow*LINE+.2*e; h2=grid("previa.afterg",kind,after,slots,0,y,gw); h1=0 end
    y=y+math.max(h1,h2)+.5*e
    local a=inv()
    local function name(s) local it=s.item or (a and a.Info(s.key)); return it and it.name or "item" end
    y=y+text("previa.outh","SAEM DESTA ABA","winNavGroup",t.inkSoft,0,y,w)+.2*e
    if #leaving==0 then y=y+text("previa.out0","Nada sai.","winRowNote",t.inkSoft,0,y,w)+.2*e end
    for i,s in ipairs(leaving) do
        if i>40 then y=y+text("previa.outmore","+ "..(#leaving-40),"winRowNote",t.inkSoft,0,y,w)+.2*e; break end
        local dest=s.dest and plan.scope.containers[s.dest]
        y=y+text("previa.out"..i,name(s).." ×"..s.count.."  »  "..(dest and dest.label or "bolsas")..(#(s.reasons or {})>0 and ("  ·  "..table.concat(s.reasons,", ")) or ""),"winRowNote",MARK.out,0,y,w)+.1*e
    end
    y=y+.3*e+text("previa.inh","ENTRAM","winNavGroup",t.inkSoft,0,y,w)+.2*e
    if #entering==0 then y=y+text("previa.in0","Nada entra.","winRowNote",t.inkSoft,0,y,w)+.2*e end
    for i,s in ipairs(entering) do
        if i>40 then y=y+text("previa.inmore","+ "..(#entering-40),"winRowNote",t.inkSoft,0,y,w)+.2*e; break end
        local from=plan.scope.containers[s.ci]
        y=y+text("previa.in"..i,name(s).." ×"..s.count.."  «  "..(from and from.label or "?"),"winRowNote",MARK["in"],0,y,w)+.1*e
    end
    return y
end

-- Execução: progresso, ritmo, Organizar, Pausar, Continuar e Cancelar, passos, transporte para a guilda, tarefas de outros
-- personagens e itens sem destino.
-- 0.34.0: o que espera a guilda é de propósito (guilda = longo prazo); a tela diz isso no fim e na barra, para não parecer trava.
local function waitsOf(run,plan)
    local counts=(run and run.counts) or (plan and plan.counts) or {}
    return counts.guild or 0
end
function W.ProgressText(run)
    if not run then return "Nada em andamento." end
    local carry=run.plan and run.plan.mode=="carry"
    if run.finished then
        if run.stopped then return org().STOP_TEXT[run.stopped] or ("Parou: "..tostring(run.stopped)) end
        if carry then
            local rest=#(run.plan.rest or {})
            return org().NextVisit(run.carryBags or run.tripDone or run.done)..(rest>0 and string.format(" %d ficam para a próxima viagem.",rest) or "")
        end
        local waits=waitsOf(run)
        return string.format("Pronto. %d de %d movimentos feitos",run.done,run.total)..
            (waits>0 and string.format(" · %d pilhas esperam a guilda (de propósito, não é trava).",waits) or string.format(" em %.1f s.",(run.ms or 0)/1000))
    end
    local text_=string.format(run.plan and run.plan.mode=="deposit" and "Guardar na guilda: %d de %d pilhas" or carry and "Pegar no banco: %d de %d pilhas" or "Organizando: %d de %d movimentos",
        run.trip and run.tripDone or run.done,run.trip and run.trip.total or run.total)
    local waits=not carry and waitsOf(run) or 0
    if waits>0 then text_=text_..string.format(" · %d esperam a guilda",waits) end
    if run.paused then text_=text_.." · pausado" end
    if run.interval then text_=text_..string.format(" · respiro %.1f s",run.interval) end
    return text_
end
-- Assinatura do que muda a estrutura da Execução (botões): com ela igual, o aviso da organização só atualiza (W.Progress).
local function execShape(run)
    if not run then return "none" end
    return table.concat({tostring(run.finished),tostring(run.paused),tostring(run.mode),tostring(run.verifying),tostring(run.wrong~=nil),
        tostring(#(run.failed or {})),tostring(run.plan and run.plan.mode),tostring(run.notice)},"|")
end
-- Linha de passo (uma linha só, para a altura ser fixa e a lista poder pular o que não aparece).
local function stepLine(run,plan,step,i,at)
    local api=org()
    if not step.description then
        step.description=(run and run.scope and api.Describe(run,step)) or (plan and api.Describe({scope=plan.scope},step)) or "passo"
    end
    local textValue=step.description
    local hex=(run and i<at) and st.theme.inkSoft or ((run and i==at and not run.finished) and fx(st.theme,"fx1") or st.theme.ink)
    return (run and i<at and "feito · " or "")..textValue,hex
end
-- A ação ocupa a largura inteira para manter o texto legível também em 130%.
local function transport(plan,run,x,y,w)
    local e,t,api=st.e,st.theme,org()
    local marks=#api.CarryMarks()
    local visit=openVisit()
    local fit,waits,free=0,0,0
    if visit and visit~="guild" and plan and plan.kind~="guild" and plan.mode~="carry" then fit,waits,free=api.CarryFit(plan) end
    local step=marks==0 and 1 or visit=="guild" and 3 or 2
    local accent=fx(t,"fx1")
    local function note(key,label,color,role)
        y=y+text("exec."..key,label,role or "winRowNote",color or t.ink,x,y,w,true)+.2*e
    end
    local function action(key,label,fn,primary)
        local disabled=combat() or api.Preparing() or api.GuildAssist() or (primary and api.Sample()~=nil)
        local _,h=pill("exec."..key,label,{x=x,y=y,max=w,primary=primary,disabled=disabled,
            tip={label,disabled and "Aguarde o fim do preparo ou do combate. A amostra não move itens." or nil},
            onClick=function()
                st.message=nil
                fn()
            end})
        y=y+h+.25*e
    end
    if run and not run.finished then
        note("trh","Levar para a guilda",accent,"winRow")
        note("trwhy","Organização em andamento. O transporte fica disponível ao terminar.")
        return y
    end
    if not api.GuildOn() or waits==0 and (visit~="guild" or marks==0) then
        local onlyStatus=not api.GuildOn() or marks==0
        if onlyStatus then note("trh","Levar para a guilda",accent,"winRow") end
        local why=not api.GuildOn() and "Modo da guilda: Não mexer."
            or (not plan and visit~="guild" and "Veja o plano para conferir o que espera a guilda.")
            or "Nada esperando a guilda neste banco"
        note("trwhy",why)
        note("trmarked",string.format("%d pilhas nas bolsas, a caminho da guilda.",marks))
        if onlyStatus then return y end
    end
    note("trh",step==3 and api.Arrival(marks) or "Levar para a guilda",accent,"winRow")
    for i,label in ipairs({"Pegar no banco","Ir ao banco da guilda","Guardar na guilda"}) do
        note("stage"..i,i..". "..label,i==step and accent or t.inkSoft,i==step and "winRow" or "winRowNote")
    end
    if step==3 then
        action("deposit",api.PreparingDeposit() and "Preparando…" or marks==1 and "Guardar o item trazido" or "Guardar os "..marks.." itens trazidos",api.Deposit,true)
        note("trn","Os itens trazidos completam pilhas antes de ocupar espaços livres.")
        if plan and plan.mode=="deposit" and (plan.counts.carryStay or 0)>0 then
            note("trleft",plan.counts.carryStay.." sem destino livre na guilda. Continuam nas bolsas.")
        end
    elseif waits>0 then
        local manual=api.CarryMode()=="lista"
        if not manual then
            if fit>0 then
                action("trgo","Pegar "..api.ItemCount(fit).." para levar à guilda",api.Separate,true)
                note("trn","Vão para as suas bolsas. Nada é guardado na guilda ainda.")
            end
            local left=(plan.carryFit==fit and plan.carryRest) or waits-fit
            local slots=plan.carryFreeAfter and (plan.carryFreeAfter.." espaços livres após pegar. ") or (free.." espaços livres. ")
            note("trfree",(fit==0 and "Bolsas sem espaço disponível. " or slots)..
                (left>0 and left..(left==1 and " pilha fica" or " pilhas ficam").." para a próxima viagem." or ""))
            action("trlist","Prefiro levar na mão (mostrar a lista)",function() api.SetCarryMode("lista") end)
        else
            action("trbag","Usar o NerdWow para pegar os itens",function() api.SetCarryMode("bolsas") end)
            local list=api.CarryList(plan)
            local rowH=st.sizes.winRowNote*LINE
            for i,it in ipairs(list) do
                if i>40 then y=y+text("exec.trmore","+ "..(#list-40),"winRowNote",t.inkSoft,x,y,w)+.1*e; break end
                if inView(y,rowH) then
                    text("exec.tr"..i,string.format("%s ×%d · %s » guilda › %s",it.name,it.count,it.from,it.tabLabel),"winRowNote",Q.Color(it.quality or 1),x,y,w)
                end
                y=y+rowH+.08*e
            end
            y=y+.2*e
        end
    end
    if step==2 then note("trbags",api.NextVisit(marks),accent) end
    return y
end
W.Transport=transport
function S.exec(w)
    local e,t=st.e,st.theme
    local api=org()
    local run=api.Current()
    local plan=api.Plan()
    if run and run.finished and run.plan~=plan then run=nil end
    local running=run and not run.finished
    local y=0
    local total=run and run.total or (plan and plan.moves) or 0
    local done=run and run.done or 0
    local b=bar("exec.bar",0,y,w,math.max(6,.55*e),total>0 and done/total or (run and run.finished and 1 or 0))
    st.barGeom=b.geom
    y=y+math.max(6,.55*e)+.3*e
    text("exec.status",W.ProgressText(run),"winRow",run and run.stopped and "ff9a8a" or t.ink,0,y,w)
    y=y+st.sizes.winRow*LINE+.1*e
    local paceBank,paceGuild=tonumber(read("orgPace")) or .35,tonumber(read("orgPaceGuild")) or .8
    local visit=openVisit()
    text("exec.pace",running and string.format("Esperando o servidor confirmar cada item · respiro de %.1f s (cresce sozinho se o jogo demorar)",run.interval or paceBank)
        or string.format("Ritmo: um item por vez, esperando o servidor confirmar, com respiro de %.2f s no banco e %.2f s na guilda.",paceBank,paceGuild),"winRowNote",t.inkSoft,0,y,w)
    y=y+st.sizes.winRowNote*LINE+.4*e
    local fight=combat()
    local assisting,canPartial,failedTabs=api.GuildAssist()
    local acts={}
    -- 0.34.0: os botões só chamam a organização; o aviso dela (Listen) atualiza a tela, sem um segundo redesenho no clique.
    if running then
        if run.mode=="click" then acts[#acts+1]={"exec.step","Próximo passo",{primary=true,disabled=fight,tip={"Próximo passo",run.nextText or "Faz o próximo movimento."},onClick=function() api.Step() end}} end
        if run.paused then acts[#acts+1]={"exec.resume","Continuar",{primary=true,disabled=fight,tip={"Continuar","Segue de onde parou."},onClick=function() api.Resume() end}}
        elseif run.mode=="auto" then acts[#acts+1]={"exec.pause","Pausar",{tip={"Pausar","Termina o movimento atual e espera."},onClick=function() api.Pause() end}} end
        acts[#acts+1]={"exec.cancel","Cancelar",{tip={"Cancelar","Para agora; nada fica no cursor."},onClick=function() api.Cancel() end}}
    else
        local kind=visit=="guild" and "guild" or "bank"
        local guildOff=visit=="guild" and api.GuildOn and not api.GuildOn()
        local why=not visit and "Abra o banco (ou o banco da guilda) para organizar." or (fight and "Em combate: espere o fim do combate.")
            or (guildOff and "O organizador não mexe neste banco da guilda.") or
            (assisting and "Conclua ou cancele a leitura assistida.") or nil
        if plan and plan.mode~="carry" and plan.mode~="deposit" and visitOf(plan.kind)==visit and not plan.done then
            local sample=api.Sample and api.Sample()~=nil
            acts[#acts+1]={"exec.run","Organizar ("..plan.moves..")",{primary=true,disabled=fight or sample,tip={"Executar o plano",sample and "Banco de exemplo do autoteste: nada é movido." or (plan.moves.." movimentos; Pausar e Cancelar a qualquer momento.")},
                onClick=function() local r,err=api.Run(); st.message=not r and W.Reason(err) or nil; if st.message then relayout() end end}}
        end
        acts[#acts+1]={"exec.plan",plan and "Refazer o plano" or "Ver o plano",{primary=not plan,disabled=why~=nil,tip={"Ver o plano",why or "Lê o banco aberto e calcula o que vai para onde, sem mexer em nada."},
            onClick=function() local p,err=api.MakePlan(kind,"organize"); st.message=not p and err~="preparing" and W.Reason(err) or nil; relayout() end}}
        acts[#acts+1]={"exec.stow","Guardar das bolsas",{disabled=why~=nil,tip={"Guardar das bolsas",why or "Os itens das bolsas que alguma aba aceita vão para a posição certa."},
            onClick=function() local p,err=api.MakePlan(kind,"stow"); st.message=not p and err~="preparing" and W.Reason(err) or nil; relayout() end}}
        if plan and not running then acts[#acts+1]={"exec.discard","Descartar o plano",{tip={"Descartar","Volta às regras sem mexer em nada."},onClick=function() api.ClearPlan() end}} end
    end
    y=y+pills(acts,0,y,w)+.5*e
    -- Linhas: situação, resultado, passos, sem destino, ficam e tarefas.
    local lines={}
    local function add(textValue,hex,role) lines[#lines+1]={text=textValue,hex=hex,role=role} end
    if st.message then add(st.message,"ff9a8a") end
    if run and run.notice and not run.finished then add(run.notice,"ffcf6a") end
    if api.ReadingGuild and api.ReadingGuild() then
        local index,total=api.GuildProgress()
        add(index and string.format("Lendo a aba %d de %d…",index,total) or "Aguardando o banco da guilda…",t.ink,"winRow")
    elseif api.Preparing and api.Preparing() then add("Preparando o plano…",t.ink,"winRow") end
    if visit=="guild" and api.GuildOn and not api.GuildOn() then
        add("O organizador não mexe neste banco da guilda. Para usar, mude em Mapa dos bancos › O organizador neste banco (ou em Configurações › Itens da conta) para \"Só depositar\" ou \"Organizar tudo\".",t.ink,"winRow")
    elseif not st.message and api.PlanError and api.PlanError() then add(W.Reason(api.PlanError()),"ff9a8a") end
    if run and run.finished then
        if run.verifying then add("Conferindo o banco…",t.inkSoft)
        elseif run.wrong then
            if #run.wrong==0 then add("Conferido: tudo no lugar do plano.",t.inkSoft)
            else add(string.format("Não deu certo: %d espaços diferentes do plano",#run.wrong),"ffcf6a") end
        end
        for i,f in ipairs(run.failed) do if i>6 then add("+ "..(#run.failed-6).." falhas","ff9a8a"); break end; add("Falhou: "..f,"ff9a8a") end
    end
    if plan then
        local n=plan.counts or {}
        if plan.mode=="deposit" then
            add(string.format("Guardar na guilda · %d pilhas guardadas · %d junções",run and run.tripDone or 0,run and run.merges or plan.merges or 0),t.ink,"winRow")
            if plan.freeAfter then add(string.format("%d espaços livres nos destinos após guardar",plan.freeAfter),t.inkSoft) end
        elseif plan.mode=="carry" then
            add(string.format("%d pilhas para as bolsas, a caminho da guilda · %d ficam para a próxima viagem",#(plan.carry or {}),#(plan.rest or {})),t.ink,"winRow")
        else
            if plan.done and (n.guild or 0)==0 and (n.carryStay or 0)==0 then add("Nada a fazer: tudo já está no lugar.",fx(t,"fx1"),"winRow")
            else add(string.format("%d movimentos · %d pilhas se juntam",plan.moves,plan.merges or 0),t.ink,"winRow") end
            add(string.format("%d ficam (já numa aba que aceita) · %d para as sobras · %d esperam a guilda",n.kept or 0,n.leftovers or 0,n.guild or 0),t.inkSoft)
            if plan.kind=="guild" and plan.guildMode=="depositar" then add(string.format("Só depositar: %d pilhas da guilda ficam no lugar e podem receber itens.",n.held or 0),t.inkSoft) end
            if plan.kind=="guild" and plan.mode~="deposit" and ((n.carry or 0)+(n.carryStay or 0))>0 then
                add(string.format("%d pilhas a caminho, nas bolsas: entram no plano, cada uma vai para a aba da guilda que a aceita, já em ordem.",(n.carry or 0)+(n.carryStay or 0)),fx(t,"fx1"))
                if (n.carryStay or 0)>0 then add(string.format("%d ficam nas bolsas: sem espaço na guilda.",n.carryStay),"ffcf6a") end
            end
        end
        if plan.pending and plan.pending>0 then add(string.format("%d pilhas ainda carregando dados: ficam onde estão desta vez.",plan.pending),t.inkSoft) end
        if plan.failure then add("O plano para antes do fim: "..(api.STOP_TEXT[plan.failure] or plan.failure),"ffcf6a") end
        for _,bl in ipairs(plan.blocked or {}) do add("Bloqueado: "..bl.text,"ffcf6a") end
    end
    for i,l in ipairs(lines) do y=y+text("exec.l"..i,l.text,l.role or "winRowNote",l.hex or t.ink,0,y,w,true)+.15*e end
    st.execLines=lines
    if visit=="guild" and not running and not api.Preparing() then
        local missing=api.GuildMissing()
        local failed=api.PlanError()
        if assisting then
            for i,tab in ipairs(missing) do
                local line=failedTabs and failedTabs[tab]
                    and string.format("O servidor não respondeu à aba %d. Clique na aba %d do banco da guilda para ler.",tab,tab)
                    or string.format("Clique na aba %d do banco da guilda para ler.",tab)
                y=y+text("exec.guildMissing"..i,line,"winRowNote","ffcf6a",0,y,w,true)+.2*e
            end
            y=y+pills({
                {"exec.guildPartial","Planejar só com as abas lidas",{primary=true,disabled=fight or not canPartial,
                    tip={"Planejar só com as abas lidas","As abas pendentes ficam fora do plano."},onClick=api.PlanReadGuildTabs}},
                {"exec.guildCancel","Cancelar leitura",{onClick=api.ClearPlan}},
            },0,y,w)+.3*e
        elseif #missing>0 then
            y=y+text("exec.unread","Abas "..table.concat(missing,", ").." · não lidas. Nada será mexido nelas.",
                "winRowNote","ffcf6a",0,y,w,true)+.2*e
        end
        if not assisting and (failed=="guild_reading" or failed=="guild_no_answer") then
            local _,height=pill("exec.retryGuild","Tentar de novo",{x=0,y=y,max=w,primary=true,onClick=api.RetryGuildPlan})
            y=y+height+.3*e
        end
    end
    st.transportY=y
    y=transport(plan,run,0,y,w)
    local two=w>=34*e
    local sw=two and math.floor(w*.58) or w
    local ax=two and sw+e or 0
    local aw=two and w-sw-e or w
    local top=y+.3*e
    local rowH=st.sizes.winRowNote*LINE
    -- Lateral: tarefas de outros personagens, sem destino e ficam. 0.34.1: as tarefas vêm logo
    -- depois do transporte, sempre desenhadas (no máximo 30, com quebra de linha: a lateral estreita não corta o texto); em
    -- coluna única (tela pequena ou texto grande) a lateral vem antes da lista dos passos, que pode ter 60 linhas.
    local function side(ay)
        local tasks=(plan and plan.tasks) or st.tasks
        local list={}
        ay=ay+text("exec.tasksh","TAREFAS PARA OUTROS PERSONAGENS","winNavGroup",t.inkSoft,ax,ay,aw)+.2*e
        st.tasksY=ay
        ay=ay+text("exec.tasksn","Itens em bolsas e bancos de outros personagens não podem ser movidos daqui. A tarefa se risca sozinha quando o NerdWow vê o item no lugar.","winRowNote",t.inkSoft,ax,ay,aw,true)+.2*e
        if not tasks or #tasks==0 then ay=ay+text("exec.tasks0","Nenhuma tarefa.","winRowNote",t.inkSoft,ax,ay,aw)+.1*e end
        for i,task in ipairs(tasks or {}) do
            if i>30 then ay=ay+text("exec.taskmore","+ "..(#tasks-30).." tarefas","winRowNote",t.inkSoft,ax,ay,aw)+.1*e; break end
            local value=(task.done and "feita · " or "")..string.format("%s: levar %d %s para o %s, %s",task.ownerName or "?",task.count,task.name or "item",task.place or "banco",task.label or "aba")
            list[#list+1]={owner=task.ownerName,text=value,done=task.done==true}
            ay=ay+text("exec.task"..i,value,"winRowNote",task.done and t.inkSoft or t.ink,ax,ay,aw,true)+.1*e
        end
        st.execTasks=list
        ay=ay+.3*e
        if plan and #(plan.stranded or {})>0 then
            ay=ay+text("exec.homeh","SEM DESTINO · FICAM ONDE ESTÃO","winNavGroup","ffcf6a",ax,ay,aw)+.2*e
            local a=inv()
            for i,sd in ipairs(plan.stranded) do
                if i>20 then ay=ay+text("exec.homemore","+ "..(#plan.stranded-20),"winRowNote",t.inkSoft,ax,ay,aw)+.1*e; break end
                if inView(ay,rowH) then
                    local sk=sd.stack
                    local it=sk.item or (a and a.Info(sk.key)) or {}
                    text("exec.home"..i,(it.name or "item").." ×"..sk.count.." · "..table.concat(sd.reasons,", "),"winRowNote","ffcf6a",ax,ay,aw)
                end
                ay=ay+rowH+.1*e
            end
            ay=ay+.3*e
        end
        if plan and #(plan.stays or {})>0 then
            ay=ay+text("exec.stayh","FICAM · MOTIVO","winNavGroup",t.inkSoft,ax,ay,aw)+.2*e
            local a=inv()
            for i,sy_ in ipairs(plan.stays) do
                if i>20 then ay=ay+text("exec.staymore","+ "..(#plan.stays-20),"winRowNote",t.inkSoft,ax,ay,aw)+.1*e; break end
                if inView(ay,rowH) then
                    local sk=sy_.stack
                    local it=sk.item or (a and a.Info(sk.key)) or {}
                    text("exec.stay"..i,(it.name or "item").." ×"..sk.count.." · "..sy_.reason,"winRowNote",sy_.reason==O.REASON.guild and fx(t,"fx1") or t.inkSoft,ax,ay,aw)
                end
                ay=ay+rowH+.1*e
            end
            ay=ay+.3*e
        end
        return ay
    end
    local ay=top
    if not two then ay=side(top) end
    local sy=two and top or ay+.2*e
    -- Passos: só os que aparecem são desenhados (linha de altura fixa).
    local steps=(run and run.steps) or (plan and plan.steps) or {}
    if run and run.g then steps=run.plan and run.plan.steps or steps end
    local at=run and ((run.b and run.b.si) or (run.g and run.g.si)) or 0
    st.stepRows={}
    st.stepFirst=nil
    st.stepSingle=running and run.depositTabs~=nil
    if #steps>0 then
        sy=sy+text("exec.stepsh","PASSOS","winNavGroup",t.inkSoft,0,sy,sw)+.2*e
        local first=st.stepSingle and math.max(1,at) or math.max(1,(at or 1)-3)
        local last=st.stepSingle and first or math.min(#steps,first+59)
        st.stepFirst,st.stepLast,st.stepTop,st.stepW=first,last,sy,sw
        for i=first,last do
            if inView(sy,rowH) then
                local value,hex=stepLine(run,plan,steps[i],i,at)
                text("exec.s"..(i-first+1),value,"winRowNote",hex,0,sy,sw)
                st.stepRows[i]=ui.objs.fs["exec.s"..(i-first+1)]
            end
            sy=sy+rowH+.08*e
        end
        if not st.stepSingle and last<#steps then sy=sy+text("exec.smore","+ "..(#steps-last).." passos","winRowNote",t.inkSoft,0,sy,sw)+.1*e end
    end
    if two then ay=side(top) end
    st.execShape=execShape(run)
    st.execRun=run
    return math.max(sy,ay)
end
W.REASONS={closed="O banco está fechado: abra-o neste personagem.",combat="Em combate: espere o fim do combate.",
    no_character="O personagem ainda não carregou.",no_guild="O personagem não está numa guilda.",guild_reading="Ainda lendo as abas da guilda: espere um instante.",
    running="Uma organização está em andamento.",no_view="O jogo não deixa ver esse banco agora.",no_plan="Veja o plano antes.",cursor="Solte o item do cursor antes.",
    sample="Banco de exemplo do autoteste: só o plano, nada é movido.",preparing="O plano ainda está sendo preparado.",
    guild_no_answer="O servidor não respondeu à leitura de uma aba da guilda. Tente de novo em alguns segundos.",
    no_answer="O servidor não respondeu à leitura de uma aba da guilda: tente de novo em alguns segundos (nada foi mexido).",
    guild_off="O organizador não mexe neste banco da guilda. Para usar, mude em Mapa dos bancos › O organizador neste banco (ou em Configurações › Itens da conta) para \"Só depositar\" ou \"Organizar tudo\".",
    readonly="Não é possível gravar as marcas de transporte neste perfil.",bags_full="Libere espaço nas bolsas e tente pegar os itens novamente.",nothing_to_carry="Nada espera a guilda agora.",guild="Na guilda, as pilhas a caminho entram no plano."}
W.REASONS.tab_changed="A aba mudou durante a leitura. Tente de novo com a aba aberta."
function W.Reason(code) return W.REASONS[code] or tostring(code) end

-- Janela --------------------------------------------------------------------------------------------------------------
local function build()
    if ui.root then return ui.root end
    local root=CreateFrame("Frame",W.ROOT,UIParent); root:Hide(); root:SetFrameStrata("HIGH"); root:SetAllPoints(UIParent); root:EnableMouse(false)
    if type(G("UISpecialFrames"))=="table" then table.insert(UISpecialFrames,W.ROOT) end
    root:SetScript("OnKeyDown",function(self,key) safe(function() W.Key(self,key) end,"organizer_key")() end)
    ui.root=root
    ui.win=addon.Window.New(root,{Piece="bankOrganizer",Settings=st.settings,Relayout=function() W.Layout() end,Close=function() W.Toggle(false) end,Error=function(fault,stage) addon.DiagnosticAPI.Record("interface","organizer_window_failed",fault,{stage=stage}) end})
    ui.total=Kit.label(ui.win.slot,"OVERLAY"); ui.totalLabel=Kit.label(ui.win.slot,"OVERLAY")
    local view=CreateFrame("Frame",nil,ui.win.body); view:SetClipsChildren(true); view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel",function(_,delta) safe(function()
        -- 0.34.1: Shift + roda anda a grade da categoria para os lados quando ela não cabe.
        if st.section=="categorias" and G("IsShiftKeyDown") and IsShiftKeyDown() and W.GridScroll(delta>0 and -1 or 1) then return end
        W.Scroll(-delta*3*(st.e or 12)) end,"organizer_wheel")() end)
    ui.view=view
    ui.content=CreateFrame("Frame",nil,view)
    addon.Window.TrackScroll(view,"organizador",function() return st.scroll[st.section] or 0 end,function(value)
        W.Scroll(value-(st.scroll[st.section] or 0))
    end,function()
        local offsets={}
        for key,value in pairs(st.scroll) do offsets[key]=value end
        return function() st.scroll=offsets end
    end)
    addon.Window.TrackScroll(view,"grade",function()
        return st.section=="categorias" and st.gridInfo and st.gridInfo.firstCol or nil
    end,function(value) W.GridScroll(value-st.gridInfo.firstCol) end,function()
        local columns={}
        for key,value in pairs(st.gridColOf or {}) do columns[key]=value end
        return function() st.gridColOf=columns end
    end)
    local ghost=CreateFrame("Frame",nil,root)
    ghost:SetFrameStrata("HIGH"); ghost:SetFrameLevel(100)
    ghost:SetSize(28,28); ghost:EnableMouse(false)
    ghost.icon=Kit.texture(ghost,"OVERLAY",0); ghost.icon:SetAllPoints(ghost)
    ghost:Hide()
    ui.gridGhost=ghost
    root:SetScript("OnHide",W.CancelGridDrag)
    ui.tabs={}
    ui.foot={}
    return root
end
function W.Scroll(delta)
    st.scroll[st.section]=math.max(0,math.min((st.scroll[st.section] or 0)+delta,(st.maxScrollOf or {})[st.section] or 1e9))
    relayout()
end
function W.SetSection(key)
    W.CancelGridDrag()
    for _,s in ipairs(W.SECTIONS) do if s.key==key then st.section=key end end
    if st.section~="categorias" then st.itemSearch=nil end
    st.message=nil; st.confirm=nil
    relayout()
    return true
end
function W.Section() return st.section end
-- 0.34.0: só repinta o controle cujo foco mudou (os outros já foram pintados no desenho).
local function paintFocus()
    for i,f in ipairs(st.focusables) do
        local b=f.frame
        local want=i==st.focus and st.keyboard==true
        if b.focused~=want then b.focused=want; if b.paint then b.paint() end end
    end
end
-- Foco mudou pelo teclado: deixa o controle à vista (rolagem), mostra o rótulo na dica e, com a opção, fala.
local function announce()
    local f=st.focusables[st.focus]
    if not f then return end
    if f.content and f.y and st.viewH then
        local off=st.scroll[st.section] or 0
        if f.y<off then st.scroll[st.section]=math.max(0,f.y-.5*st.e); relayout(); f=st.focusables[st.focus]
        elseif f.y+(f.h or 0)>off+st.viewH then st.scroll[st.section]=f.y+(f.h or 0)-st.viewH+.5*st.e; relayout(); f=st.focusables[st.focus] end
    end
    if not f then return end
    if f.edit then f.frame:SetFocus() end
    showTip(f.frame,{f.label})
    speak(f.label)
    st.spoken=f.label
end
local function renderHeader(plan,visit)
    local execution=st.section=="exec"
    local width,height=viewport()
    local placed=addon.Pieces.Place("bankOrganizer",width,height,addon.FontAPI.Scale(read("textSize")),
        st.pieces and st.pieces() or {},{scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    if not placed then return end
    local k=placed.scale
    ui.root:SetScale(k)
    local base=addon.WindowLayout.Window(width/k,height/k)
    local L={}; for key,value in pairs(base) do L[key]=value end
    L.x,L.top,L.width,L.height=placed.left/k,placed.top/k,placed.width/k,placed.height/k
    st.L=L
    -- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): a peça encolhida (k < 1) não encolhe o texto: Kit.Readable devolve os
    -- tamanhos da escala divididos por k, e o tamanho físico fica o do papel (as seções rolam o que não couber).
    local sizes=Kit.Readable(addon.FontAPI.Scale(read("textSize")),ui.root)
    for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,sizes.body) end
    local ts=Kit.Typesetter(function() return sizes end)
    local theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))},
        addon.DialogueThemes.Fixed(st.settings.Get()))
    st.theme,st.ts,st.sizes=theme,ts,sizes
    local t=theme
    local e=sizes.winRow or sizes.body
    st.e=e
    ui.used={}
    st.focusables={}
    local wrong=0
    if plan then for _,s in ipairs(plan.stackList or {}) do if (s.dest or s.toBag) and s.dest~=s.ci and s.foreign then wrong=wrong+1 end end end
    local subtitle=(visit=="bank" and "Banco do personagem e Bando de Guerra abertos" or visit=="guild" and "Banco da guilda aberto" or "Nenhum banco aberto: o mapa mostra a última foto")..
        (not execution and plan and string.format(" · %d movimentos no plano · %d fora do lugar",plan.moves,wrong) or "")
    local tw,lw,slotW,slotH=0,0,0,0
    if execution then ui.total:Hide(); ui.totalLabel:Hide()
    else
        tw=ts.line(ui.total,tostring(plan and plan.moves or 0),"winStat",t.ink)
        lw=ts.line(ui.totalLabel,"NO PLANO","winStatNote",t.inkSoft)
        slotW,slotH=math.max(tw,lw)+.6*e,sizes.winStat*LINE+sizes.winStatNote*LINE
    end
    local g=ui.win.Render({layout=L,theme=t,sizes=sizes,type=ts,title="Organizar os bancos",subtitle=subtitle,slotWidth=slotW,slotHeight=slotH})
    Kit.anchor(ui.totalLabel,ui.win.slot,(slotW-lw)/2,0); Kit.anchor(ui.total,ui.win.slot,(slotW-tw)/2,sizes.winStatNote*LINE)
    ui.win.SetMotion(false,false)
    ui.win.body:SetAlpha(1)
    st.geometry=g
    local B=ui.win.body
    local pad=L.seamInset+.4*e
    local inner=g.innerWidth-2*pad
    local y=.3*e
    -- Abas da janela (setas trocam com o foco nelas; Ctrl+Tab de qualquer lugar).
    local tabsKnown=#allTabs()
    local badges={mapa=#W.BANKS,aba=tabsKnown,categorias=#catalog().list,previa=plan and wrong or 0,exec=plan and plan.moves or 0}
    local specs={}
    for _,s in ipairs(W.SECTIONS) do
        specs[#specs+1]={"sec."..s.key,s.name,{parent=B,selected=st.section==s.key,count=badges[s.key],role="winNav",group="secoes",
            tip={s.name,"Setas trocam de seção; Ctrl+Tab também."},speak="Seção "..s.name..(st.section==s.key and ", aberta" or ""),
            cycle=function(step) local i=1; for n,x in ipairs(W.SECTIONS) do if x.key==st.section then i=n end end; W.SetSection(W.SECTIONS[((i-1+step)%#W.SECTIONS)+1].key) end,
            onClick=function() W.SetSection(s.key) end}}
    end
    local x,lineH=pad,0
    local tabGap=.13*e
    local minimum,preferred={},{}
    local h=math.ceil(1.75*e)
    if not ui.tabMeasure then ui.tabMeasure=Kit.label(B); ui.tabMeasure:Hide() end
    for i,sp in ipairs(specs) do
        local value=sp[3].count
        minimum[i]=1.4*e+1+Kit.counterWidth(ts.line(ui.tabMeasure,tostring(value),"winBadge",t.inkSoft),h)+h*.20
        preferred[i]=minimum[i]+ts.line(ui.tabMeasure,sp[2],"winNav",t.ink)
    end
    ui.tabMeasure:Hide()
    local widths=Kit.tabWidths(inner-(#specs-1)*tabGap,minimum,preferred)
    for i,sp in ipairs(specs) do
        local o=sp[3]; o.x,o.y,o.width=-10000,-10000,widths[i]
        local w,h=pill(sp[1],sp[2],o)
        Kit.anchor(ui.objs.pill[sp[1]],B,x,y)
        ui.objs.pill[sp[1]].inContent=false
        st.focusables[#st.focusables].content=false
        x=x+w+tabGap; lineH=math.max(lineH,h)
    end
    y=y+lineH+.45*e
    -- Rodapé: resumo e as duas ações do mockup.
    local footH=math.ceil(1.75*e)+.4*e
    local viewTop=y
    local viewH=g.bodyHeight-viewTop-footH-.4*e
    st.viewH=viewH
    Kit.anchor(ui.view,B,pad,viewTop,inner,viewH); ui.view:Show()
    local tabs={}
    for i,f in ipairs(st.focusables) do tabs[i]=f end
    return {plan=plan,visit=visit,section=st.section,tabs=tabs,wrong=wrong,inner=inner,pad=pad,viewTop=viewTop,footH=footH,tabsKnown=tabsKnown,categories=badges.categorias}
end

local function layout(progress)
    if combat() or not ui.root or not ui.root:IsShown() or not st.settings then return end
    local api=org()
    local plan,visit=api.Plan(),openVisit()
    -- Um aviso de progresso pode trocar os controles da execução sem alterar a moldura e as abas.
    -- Mudanças de tamanho, configuração, plano ou seção continuam fazendo um desenho completo.
    local header=st.header
    local sameHeader=header and header.section==st.section and header.visit==visit
    local dataOnly=progress=="data" and sameHeader and header.plan==plan and header.tabsKnown==#allTabs() and header.categories==#catalog().list
    if dataOnly or (progress==true and sameHeader and st.section=="exec") then
        ui.used={}
        st.focusables={}
        for i,f in ipairs(header.tabs) do st.focusables[i]=f; ui.used[f.frame]=true end
        if header.plan~=plan then
            header.plan=plan
            header.wrong=#(plan and plan.evicted or {})
        end
    else
        header=renderHeader(plan,visit)
        st.header=header
        if not header then return end
    end
    local g,B,e,t,sizes=st.geometry,ui.win.body,st.e,st.theme,st.sizes
    local wrong,inner,pad,viewTop,footH,viewH=header.wrong,header.inner,header.pad,header.viewTop,header.footH,st.viewH
    local contentH=S[st.section](inner) or 0
    local maxScroll=math.max(0,contentH-viewH)
    local drawnAt=math.min(st.scroll[st.section] or 0,(st.maxScrollOf or {})[st.section] or 1e9)
    st.maxScrollOf=st.maxScrollOf or {}
    st.maxScrollOf[st.section]=maxScroll
    st.scroll[st.section]=math.max(0,math.min(st.scroll[st.section] or 0,maxScroll))
    -- 0.34.1: o conteúdo encolheu e a rolagem voltou: as linhas virtualizadas foram escolhidas para um deslocamento que não
    -- existe mais; desenha de novo, uma vez, com o deslocamento certo.
    if math.abs(drawnAt-st.scroll[st.section])>.5 and not st.redrawing then
        st.redrawing=true
        W.Layout()
        st.redrawing=false
        return
    end
    Kit.anchor(ui.content,ui.view,0,-(st.scroll[st.section] or 0),inner,math.max(contentH,viewH)); ui.content:Show()
    st.contentH,st.maxScroll=contentH,maxScroll
    -- Barra de rolagem.
    if maxScroll>0 then
        local track=obj("scroll","track",function() return Kit.texture(B,"ARTWORK",0) end)
        local thumb=obj("scroll","thumb",function() return Kit.texture(B,"ARTWORK",1) end)
        local bw=math.max(3,.25*e)
        Kit.anchor(track,B,pad+inner+.15*e,viewTop,bw,viewH); Kit.tint(track,"ffffff",.06); track:Show()
        local th=math.max(2*e,viewH*viewH/contentH)
        Kit.anchor(thumb,B,pad+inner+.15*e,viewTop+(viewH-th)*((st.scroll[st.section] or 0)/maxScroll),bw,th); Kit.tint(thumb,fx(t,"fx1"),.55); thumb:Show()
    end
    -- Rodapé.
    local fy=g.bodyHeight-footH
    rect("foot.bg",pad,fy-.14*e,inner,footH,t.cover1,.32,.35*e,B)
    local summary=plan and string.format("%s%d fora do lugar · %d movimentos",(#(plan.stranded or {})>0 and (#plan.stranded.." sem destino · ") or ""),wrong,plan.moves)
        or "Sem plano: abra o banco e clique em Ver o plano."
    local runNow=api.Current()
    local fspecs={{"foot.previa","Ver antes e depois",{parent=B,disabled=not plan,tip={"Antes e depois","A grade de agora e a de depois de cada aba."},onClick=function() W.SetSection("previa") end}},
        {"foot.go",plan and not plan.done and ("Organizar ("..plan.moves..")") or "Ver o plano",{parent=B,primary=true,
            disabled=(not plan and not visit) or (runNow and not runNow.finished),tip={"Organizar","Abre a Execução: Organizar, Pausar e Cancelar."},
            onClick=function()
                if not plan and visit then org().MakePlan(visit=="guild" and "guild" or "bank","organize") end
                W.SetSection("exec") end}}}
    local fx_=pad+inner
    for i=#fspecs,1,-1 do
        local sp=fspecs[i]; local o=sp[3]; o.x,o.y=-10000,-10000
        local w2,h2=pill(sp[1],sp[2],o)
        fx_=fx_-w2
        Kit.anchor(ui.objs.pill[sp[1]],B,fx_,fy)
        ui.objs.pill[sp[1]].inContent=false
        st.focusables[#st.focusables].content=false
        fx_=fx_-.4*e
    end
    text("foot.sum",summary,"winRowNote",plan and #(plan.stranded or {})>0 and "ff9a8a" or t.inkSoft,pad+.35*e,fy+(math.ceil(1.75*e)-sizes.winRowNote*LINE)/2,fx_-pad-.35*e,false,B)
    -- Ordem do foco: abas, conteúdo, rodapé (o rodapé foi desenhado por último).
    hideUnused()
    -- Só o que está inteiro na área visível aparece (como a lista virtualizada da janela Itens da conta).
    local off=st.scroll[st.section] or 0
    for o in pairs(ui.used) do
        if o.inContent and o.ly then
            if o.ly<off-1 or o.ly+(o.lh or 0)>off+viewH+1 then if o.SetShown then o:SetShown(false) elseif o.Hide then o:Hide() end end
        end
    end
    if st.focus>#st.focusables then st.focus=#st.focusables end
    paintFocus()
    if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
end
W.IDLE_BUDGET_MS=.2
function W.BeginIdleAudit()
    st.idleAudit={layouts=0,totalMs=0,maxMs=0}
end
function W.EndIdleAudit()
    local audit=st.idleAudit
    st.idleAudit=nil
    return audit
end
function W.Layout(progress)
    local audit=st.idleAudit
    if not audit then return layout(progress) end
    local clock=G("debugprofilestop")
    local start=clock()
    layout(progress)
    local elapsed=clock()-start
    audit.layouts=audit.layouts+1
    audit.totalMs=audit.totalMs+elapsed
    audit.maxMs=math.max(audit.maxMs,elapsed)
end
-- Progresso sem redesenhar: a barra, a situação, o ritmo e as linhas dos passos à vista (a organização avisa "progress" no
-- máximo 4 vezes por segundo). 0.34.0: também os outros avisos da execução (plano refeito, fim, conferência) quando a
-- estrutura da Execução não mudou (os mesmos botões): o quadro da janela durante a execução fica só com o que mudou.
-- Devolve true quando deu conta.
function W.Progress()
    if not ui.root or not ui.root:IsShown() or st.section~="exec" or not st.ts then return false end
    local run=org().Current()
    if not run or run~=st.execRun then return false end
    if execShape(run)~=st.execShape then return false end
    local b=ui.objs.bar and ui.objs.bar["exec.bar"]
    if b and b.geom then
        local g=b.geom
        local p=run.total>0 and math.min(1,run.done/run.total) or (run.finished and 1 or 0)
        Kit.anchor(b.fill,ui.content,g.x,g.y,math.max(1,g.w*p),g.h)
    end
    local fs=ui.objs.fs and ui.objs.fs["exec.status"]
    if fs then local value=W.ProgressText(run); if fs:GetText()~=value then D().fit(st.ts,fs,value,"winRow",run.stopped and "ff9a8a" or st.theme.ink,st.barGeom and st.barGeom.w or 1e9) end end
    local pace=ui.objs.fs and ui.objs.fs["exec.pace"]
    if pace and not run.finished and run.interval then
        local value=string.format("Esperando o servidor confirmar cada item · respiro de %.1f s (cresce sozinho se o jogo demorar)",run.interval)
        if pace:GetText()~=value then D().fit(st.ts,pace,value,"winRowNote",st.theme.inkSoft,st.barGeom and st.barGeom.w or 1e9) end
    end
    local at=(run.b and run.b.si) or (run.g and run.g.si) or 0
    -- Passos à vista: a janela anda com o passo atual (mesmos objetos, só o texto e a cor).
    local steps=(run.g and run.plan and run.plan.steps) or run.steps or (run.plan and run.plan.steps) or {}
    if st.stepFirst and (at<st.stepFirst or at>st.stepFirst+(st.stepSingle and 0 or 20) or steps~=st.stepList) then
        local first=st.stepSingle and math.max(1,at) or math.max(1,at-3)
        local rows={}
        for i,row in pairs(st.stepRows or {}) do rows[#rows+1]={i=i,row=row} end
        table.sort(rows,function(a,b) return a.i<b.i end)
        st.stepRows={}
        for k,r in ipairs(rows) do
            local i=first+k-1
            if steps[i] then
                local value,hex=stepLine(run,run.plan,steps[i],i,at)
                D().fit(st.ts,r.row,value,"winRowNote",hex,st.stepW or 1e9)
                st.stepRows[i]=r.row
            else r.row:SetText("") end
        end
        st.stepFirst=first
    end
    st.stepList=steps
    for i,row in pairs(st.stepRows or {}) do
        if row and row.SetTextColor then
            local hex=i<at and st.theme.inkSoft or ((i==at and not run.finished) and fx(st.theme,"fx1") or st.theme.ink)
            if row.nerdHex~=hex then Kit.ink(row,hex); row.nerdHex=hex end
        end
    end
    st.progressAt=at
    return true
end

-- Teclado ---------------------------------------------------------------------------------------------------------------
function W.Key(self,key)
    if combat() then return end
    local handled=true
    local ctrl=G("IsControlKeyDown") and IsControlKeyDown()
    local shift=G("IsShiftKeyDown") and IsShiftKeyDown()
    if key=="SHIFT-TAB" then key="TAB"; shift=true end
    local n=#st.focusables
    local f0=st.focusables[st.focus]
    local alt=G("IsAltKeyDown") and IsAltKeyDown()
    if st.section=="categorias" and alt and shift and (key=="LEFT" or key=="RIGHT") then
        local id=st.keyboard and f0 and f0.grid and f0.grid.id or st.selItem
        if id then
            for index,itemID in ipairs(st.gridIDs or {}) do
                if itemID==id then
                    W.CancelGridDrag()
                    W.MoveToPage(id,math.ceil(index/GRID.slots)+(key=="LEFT" and -1 or 1))
                    for i,f in ipairs(st.focusables) do if f.grid and f.grid.id==id then st.focus=i; break end end
                    st.keyboard=true; paintFocus(); announce()
                    break
                end
            end
        end
        if self then self:SetPropagateKeyboardInput(false) end
        return
    end
    local gridArrow=st.keyboard and f0 and f0.grid and (key=="UP" or key=="DOWN" or key=="LEFT" or key=="RIGHT")
    if gridArrow then
        -- Grade de itens da categoria (0.34.0): setas andam (cima e baixo na coluna de 7, esquerda e direita entre colunas);
        -- Alt + setas levam o item escolhido junto (ordem manual).
        -- 0.34.1: o foco anda também pelos espaços vazios e passa para a coluna escondida (a grade anda para os lados) ou para
        -- a outra aba da grade.
        local d=({UP=-1,DOWN=1,LEFT=-GRID.rows,RIGHT=GRID.rows})[key]
        local id=f0.grid.id
        if alt then
            if id then
                W.MoveGridItem(id,f0.grid.index+d)
                for i,x in ipairs(st.focusables) do if x.grid and x.grid.id==id then st.focus=i end end
            end
        else
            local target=f0.grid.index+d
            if target>=1 and target<=(f0.grid.total or 0) then
                local found
                for i,x in ipairs(st.focusables) do if x.grid and x.grid.index==target then st.focus=i; found=true end end
                if not found then
                    st.gridWant=target; relayout()
                    for i,x in ipairs(st.focusables) do if x.grid and x.grid.index==target then st.focus=i end end
                end
            end
        end
        paintFocus(); announce()
    elseif key=="TAB" and ctrl then
        local i=1; for k,x in ipairs(W.SECTIONS) do if x.key==st.section then i=k end end
        W.SetSection(W.SECTIONS[((i-1+(shift and -1 or 1))%#W.SECTIONS)+1].key)
    elseif key=="ESCAPE" then
        if not W.CancelGridDrag() then
            if st.confirm then st.confirm=nil; relayout() else W.Toggle(false) end
        end
    elseif key=="TAB" then
        if n>0 then st.keyboard=true; st.focus=((st.focus-1+(shift and -1 or 1))%n)+1; paintFocus(); announce() end
    elseif n>0 and (key=="ENTER" or key=="SPACE") then
        local f=st.focusables[st.focus]
        if f then st.keyboard=true; local before=f.label; f.activate(); if st.focus<=#st.focusables then paintFocus(); local g=st.focusables[st.focus]; if g and g.label~=before then announce() end end end
    elseif n>0 and (key=="LEFT" or key=="RIGHT") and st.focusables[st.focus] and st.focusables[st.focus].cycle then
        local f=st.focusables[st.focus]
        local group=f.group
        f.cycle(key=="LEFT" and -1 or 1)
        -- Nas abas da janela o foco fica na aba aberta.
        if group=="secoes" then for i,x in ipairs(st.focusables) do if x.group=="secoes" and x.frame.selected then st.focus=i end end end
        paintFocus(); announce()
    elseif n>0 and (key=="UP" or key=="DOWN" or key=="LEFT" or key=="RIGHT") then
        st.keyboard=true
        st.focus=math.max(1,math.min(n,(st.focus>0 and st.focus or 0)+((key=="DOWN" or key=="RIGHT") and 1 or -1)))
        paintFocus(); announce()
    elseif key=="HOME" and n>0 then st.keyboard=true; st.focus=1; paintFocus(); announce()
    elseif key=="END" and n>0 then st.keyboard=true; st.focus=n; paintFocus(); announce()
    elseif key=="PAGEDOWN" or key=="PAGEUP" then W.Scroll((key=="PAGEDOWN" and 1 or -1)*(st.viewH or 200)*.8)
    else handled=false end
    if self and self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not handled) end
    return handled
end

-- Abrir e fechar ----------------------------------------------------------------------------------------------------------
function W.Toggle(force)
    if not st.settings or not rawget(_G,"CreateFrame") then return false end
    if combat() and (force==true or not ui.root or not ui.root:IsShown()) then return false end
    build()
    local open=force
    if open==nil then open=not ui.root:IsShown() end
    if open then
        W.Listen(); W.Events()
        -- 0.55.0: guarda o estado ao fechar (também pelo Esc) e relê o do perfil na primeira abertura.
        if not st.keepHooked then st.keepHooked=true; ui.root:HookScript("OnHide",addon.Performance.Wrap("BankOrganizerWindow.OnHide",function() st.dwell.Clear(); addon.Window.Save("bankOrganizer") end)) end
        if not combat() then addon.Window.Recall("bankOrganizer") end
        ui.root:Show(); ui.win.Show()
        if not combat() then ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true) end
        st.tasks=org().Tasks and org().Tasks() or nil
        st.counts=nil
        local ok=safe(W.Layout,"organizer_layout")()
        if not ok and st.fontRetry then
            st.fontRetry=false
            addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,"bankOrganizer"); if ui.root:IsShown() then safe(W.Layout,"organizer_layout")() end end,"bankOrganizer")
        end
    else
        W.CancelGridDrag()
        st.idleAudit=nil
        st.itemSearch=nil
        for _,b in pairs(ui.objs.edit or {}) do b:ClearFocus() end
        ui.root:Hide(); ui.win.Hide(); st.keyboard=false
        if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
    end
    return true
end
-- Abre numa seção (o botão do banco abre no Mapa; kind só escolhe a aba em edição).
function W.Open(section,options)
    if not W.Toggle(true) then return false end
    if options and options.kind then
        for _,tb in ipairs(org().Tabs(options.kind)) do st.tab=tb.key; break end
    end
    return W.SetSection(section or st.section or "mapa")
end
function W.Shown() return ui.root~=nil and ui.root:IsShown() end
BINDING_NAME_NERDWOW_BANK_ORGANIZER="Abrir o organizador dos bancos"
function NerdWow_ToggleBankOrganizer() return W.Toggle() end
function W.Listen()
    local o=org()
    if not o or st.listening then return end
    st.listening=true
    o.Listen("bankOrganizerWindow",function(kind)
        if not (ui.root and ui.root:IsShown()) then return end
        -- 0.34.0: durante a execução e no fim dela, só o que mudou (W.Progress); o redesenho completo, quando a estrutura muda
        -- (outros botões), vai para o quadro seguinte, sem somar ao quadro do tique.
        local run=o.Current()
        local live=run and (not run.finished or run.verifying)
        local ending=run and run.finished and st.execRun==run and st.section=="exec" and st.execShape~=execShape(run)
        if kind=="progress" or ((live or ending) and st.section=="exec") then local ok,done=addon.DiagnosticAPI.Try(W.Progress); if ok and done then return end end
        if live or ending then W.RelayoutSoon(); return end
        relayout(st.section=="exec" and run and run.finished)
    end)
end
-- options = { Pieces = função da camada de posições do perfil }
function W.Initialize(settings,options)
    st.settings,st.pieces=settings,(options or {}).Pieces
    -- 0.55.0 (Roadmap 3.12): seção, aba e categoria abertas, por perfil. A Execução não volta sozinha (abre no Mapa);
    -- aba e categoria que não existem mais caem na primeira pelo próprio desenho.
    addon.Window.Keep("bankOrganizer",{settings=settings,shown=function() return W.Shown() end,
        save=function() return {section=st.section~="exec" and st.section or nil,tab=st.tab,cat=st.cat~="min" and st.cat or nil} end,
        load=function(map)
            for _,s in ipairs(W.SECTIONS) do if s.key==map.section and s.key~="exec" then st.section=s.key end end
            if type(map.tab)=="string" then st.tab=map.tab end
            if type(map.cat)=="string" then st.cat=map.cat end
        end})
    W.Listen()
    local a=inv()
    if a then a.Listen("bankOrganizerWindow",function(changed)
        if changed==false then return end
        st.counts=nil
        st.itemsCache={}
        if not ui.root or not ui.root:IsShown() then return end
        if org().PreparingDeposit() then return end
        local run=org().Current()
        if run and not run.finished then return end
        if st.section=="mapa" or st.section=="aba" or st.section=="categorias" or st.section=="exec" then W.RelayoutSoon(true) end
    end) end
    settings.Subscribe(function(keys)
        if not ui.root or not ui.root:IsShown() then return end
        for _,key in ipairs(keys) do
            if key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha" or key=="pieces" or key=="profile"
                or key=="reduceMotion" or key=="orgTabs" or key=="orgCats" or key=="orgGather" or key=="orgTabLook" or key=="orgPace" or key=="orgPaceGuild" or key=="orgGuildModes" or key=="orgOrder" or key=="orgCarry" then
                st.counts=nil; relayout(); return end
        end
    end)
end
-- Eventos da janela: criados na primeira abertura (combate e tamanho da tela só importam com ela aberta).
function W.Events()
    if ui.events or not rawget(_G,"CreateFrame") then return end
    local hook,chat=G("hooksecurefunc"),G("ChatFrameUtil")
    if hook and chat and chat.InsertLink then hook(chat,"InsertLink",addon.Performance.Wrap("BankOrganizerWindow.hook.InsertLink",safe(categoryLink,"category_link"))) end
    local tip,tooltip=G("ItemRefTooltip"),G("TooltipUtil")
    if tip and tip.HookScript and tooltip and tooltip.GetDisplayedItem then
        tip:HookScript("OnMouseUp",addon.Performance.Wrap("BankOrganizerWindow.OnMouseUp",safe(function(self,button)
            if button~="LeftButton" or not categoryOpen() then return end
            local _,link=tooltip.GetDisplayedItem(self)
            categoryLink(link)
        end,"category_tip")))
    end
    do
        local events=CreateFrame("Frame")
        for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED","GLOBAL_MOUSE_UP"}) do pcall(events.RegisterEvent,events,event) end
        events:SetScript("OnEvent",addon.Performance.Wrap("BankOrganizerWindow.OnEvent",function(_,event,button)
            if event=="GLOBAL_MOUSE_UP" then
                if st.gridDrag and (button=="RightButton" or (button=="LeftButton" and not W.CellUnderMouse())) then W.CancelGridDrag() end
                return
            end
            if event=="PLAYER_REGEN_DISABLED" then W.CancelGridDrag(); if ui.root then ui.root:EnableKeyboard(false) end; return end
            if event=="PLAYER_REGEN_ENABLED" then if ui.root and ui.root:IsShown() then ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true); relayout() end; return end
            relayout()
        end))
        ui.events=events
    end
end

-- Inspeção e testes --------------------------------------------------------------------------------------------------------
function W.Surface()
    return {root=ui.root,frame=ui.win and ui.win.Parts().frame,window=ui.win,shown=W.Shown(),section=st.section,tab=st.tab,cat=st.cat,
        focusables=st.focusables,focus=st.focus,objs=ui.objs,used=ui.used,pill=ui.objs.pill or {},fs=ui.objs.fs or {},edit=ui.objs.edit or {},
        scroll=st.scroll[st.section] or 0,maxScroll=st.maxScroll,contentH=st.contentH,viewH=st.viewH,view=ui.view,content=ui.content,
        message=st.message,spoken=st.spoken,lines=st.execLines,theme=st.theme and st.theme.key,progressAt=st.progressAt,
        transportY=st.transportY,tasks=st.execTasks,tasksY=st.tasksY,gridY=st.gridY,grid=st.gridInfo,noTabY=st.noTabY}
end
function W.IconAudit()
    local count=0
    local function valid(texture)
        local icon=texture and texture:GetTexture()
        if not icon or O.IsQuestionIcon(icon) then return false end
        count=count+1
        return true
    end
    if st.section=="mapa" then
        for _,card in pairs(ui.objs.card or {}) do
            if ui.used[card] and not valid(card.badge) then return false,count end
        end
    elseif st.section=="categorias" then
        for _,b in pairs(ui.objs.pill or {}) do
            if ui.used[b] and b.drawingPage and not valid(b.tabIcon) then return false,count end
        end
    end
    return true,count
end
function W.Text(key) local fs=ui.objs.fs and ui.objs.fs[key]; return fs and ui.used[fs] and fs:GetText() or nil end
function W.Click(key,button)
    local b=ui.objs.pill and ui.objs.pill[key]
    if not b or not ui.used[b] then error("pílula ausente: "..tostring(key)) end
    b:GetScript("OnClick")(b,button or "LeftButton")
end
function W.SetCategoryForTest(id) st.cat=id; st.dwell.Clear(); relayout() end
function W.SetTabForTest(key) st.tab=key; relayout() end
-- Foco do teclado numa célula da grade de itens da categoria (posição index).
function W.FocusGridForTest(index)
    for i,f in ipairs(st.focusables) do if f.grid and f.grid.index==index then st.focus=i; st.keyboard=true; paintFocus(); return true end end
    error("célula ausente na grade: "..tostring(index))
end
