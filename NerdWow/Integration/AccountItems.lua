local _,addon=...
-- Janela Itens da conta (Roadmap 3.8, Dev/Inventário-da-conta.md). Referência: aba Itens da janela Bolsas e profissões de
-- Identidade/tela-1-jogo.html (section.chars.bags, nerdwow.js bgRenderItems), na moldura da Identidade (Integration/
-- Window.lua). Busca de Inventory/ItemSearch.lua; dados de Integration/AccountInventory.lua.
-- Regras: só frames comuns do NerdWow; nenhum frame seguro; teclado só fora de combate (SetPropagateKeyboardInput é
-- #nocombat); a lista é virtualizada (só as linhas visíveis existem como frames).
local UI={}
addon.AccountItemsUI=UI
local Kit=addon.Window.Kit
local S=addon.ItemSearch
local Q=addon.ItemQuality
local ART=addon.BookArt
local st={settings=nil,pieces=nil,query="",sort=nil,offset=0,selected=nil,panel=false,focus=nil,suggest={},sugIndex=0,
    saving=false,rows={},pending=0,err=nil,version=-1,combat=false,shown=false,tab="items"}
local ui={}
UI.ROOT="NerdWowAccountItems"

local function G(name) return rawget(_G,name) end
local function combat() local f=G("InCombatLockdown"); return st.combat or (f and f()==true) or false end
local function read(key) return st.settings and st.settings.Read(key) end
local function fx(t,name) return t[name] or t.glow end
local function api() return addon.AccountInventoryAPI end
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then
            local pending=type(fault)=="table" and fault.message=="font_pending" or fault=="font_pending"
            if pending then st.fontRetry=true; return false end
            addon.DiagnosticAPI.Record("interface","account_items_failed",fault,{stage=stage})
        end
        return ok
    end
end
local function units(width,height) return math.min(width,height*3440/1440)/100 end
local function viewport()
    local d=addon.DiagnosticAPI.Dimensions(UIParent)
    return d.viewportWidth,d.viewportHeight
end

-- Peça ------------------------------------------------------------------------------------------------------------
-- Lugar do mockup (section.chars.bags em 1920×1080: 899×595 a 43 px da direita e 285 px da base): 46,8u × 31u, à
-- direita, acima do canto direito. Área: abaixo do minimapa, acima do canto direito e à direita do chat.
UI.SIZE={width=46.8,height=31,right=2.2,bottom=14.8}
local function bounds(width,height)
    local u=units(width,height)
    local w=math.min(UI.SIZE.width*u,width-4*u)
    local h=math.min(UI.SIZE.height*u,height*.72)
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
local function area(width,height)
    local u=units(width,height)
    local top,bottom,left=0,height,0
    local mm=addon.MinimapFrameUI and addon.MinimapFrameUI.Rect and addon.MinimapFrameUI.Rect()
    if mm then top=mm.top+mm.height+.4*u
    else local r=frameRect(G("MinimapCluster"),height); if r then top=r.bottom+.4*u end end
    local corners=addon.CornersUI and addon.CornersUI.Surface and addon.CornersUI.Surface()
    -- Canto direito: o lugar calculado pelos cantos (Pieces.Place, origem no alto); sem ele, o quadro medido.
    local placedRight=corners and corners.placed and corners.placed.right
    if placedRight then bottom=placedRight.top-.4*u
    elseif corners and corners.right then local r=frameRect(corners.right,height); if r then bottom=r.top-.4*u end end
    if addon.CornersUI and addon.CornersUI.ChatRects then
        for _,c in ipairs(addon.CornersUI.ChatRects(width,height) or {}) do
            local right=(c.left or 0)+(c.width or 0)
            if right<width*.6 then left=math.max(left,right+.6*u) end
        end
    end
    if bottom-top<10*u then top=math.max(0,bottom-10*u) end
    return {left=left,top=top,right=width,bottom=bottom}
end
addon.Pieces.Register({id="accountItems",title="Itens da conta",chapter="bag",anchor="BOTTOMRIGHT",bounds=bounds,area=area})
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

-- Dados -----------------------------------------------------------------------------------------------------------
local function vocab() local a=api(); return a and a.Vocab() or {chars={}} end
local function refreshData()
    local a=api()
    local groups=a and a.Groups() or {}
    local tree,err=S.Parse(st.query or "",vocab())
    st.err=err
    if not tree then st.rows,st.pending={},0; return end
    st.tree=tree
    local rows,pending=S.Run(tree,groups)
    st.rows,st.pending=S.Sort(rows,read("invSort") or "name"),pending
    st.groups=groups
    -- Seleção estável pela chave.
    local found=false
    for i,r in ipairs(st.rows) do if r.key==st.selected then found=true; st.selIndex=i end end
    if not found then st.selected=st.rows[1] and st.rows[1].key or nil; st.selIndex=st.rows[1] and 1 or nil end
    st.version=a and a.Version() or 0
end
local function savedList() return S.DecodeSaved(read("invFilters") or "") end
local function setSaved(list) if st.settings then st.settings.Set("invFilters",S.EncodeSaved(list)) end end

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
local function pool(list,index,make) local o=list[index]; if not o then o=make(); list[index]=o end; return o end
local function build()
    if ui.root then return ui.root end
    local root=CreateFrame("Frame",UI.ROOT,UIParent); root:Hide(); root:SetFrameStrata("HIGH"); root:SetAllPoints(UIParent)
    root:EnableMouse(false)
    if type(G("UISpecialFrames"))=="table" then table.insert(UISpecialFrames,UI.ROOT) end
    ui.root=root
    local win=addon.Window.New(root,{Piece="accountItems",Settings=st.settings,Close=function() UI.Toggle(false) end,Error=function(fault,stage)
        addon.DiagnosticAPI.Record("interface","account_items_failed",fault,{stage=stage}) end})
    ui.win=win
    local body=win.body
    ui.total=Kit.label(win.slot,"OVERLAY"); ui.totalLabel=Kit.label(win.slot,"OVERLAY")
    -- Busca.
    local search=CreateFrame("EditBox",nil,body); search:SetAutoFocus(false); search:SetMaxLetters(240)
    search.bg=Kit.roundRect(search,"BACKGROUND",0,1); search.edge=Kit.ringRect(search,"BORDER",0,"ring9_1")
    search.icon=Kit.texture(search,"ARTWORK",0,"icon_n_search"); search.hint=Kit.label(search,"OVERLAY")
    search:SetScript("OnTextChanged",function(self,user) if user then safe(function() UI.SetQuery(self:GetText(),true) end,"account_items_search")() end end)
    search:SetScript("OnEditFocusGained",function() st.focus="search"; UI.Suggest(); UI.Paint() end)
    search:SetScript("OnEditFocusLost",function() if st.focus=="search" then st.focus=nil end; st.suggest={}; UI.PaintSuggest(); UI.Paint() end)
    search:SetScript("OnEscapePressed",function(self) if #st.suggest>0 then st.suggest={}; UI.PaintSuggest() else self:ClearFocus() end end)
    search:SetScript("OnEnterPressed",function(self) safe(function()
        if #st.suggest>0 and st.sugIndex>0 then UI.ApplySuggestion(st.sugIndex) else self:ClearFocus(); UI.FocusList() end end,"account_items_enter")() end)
    search:SetScript("OnTabPressed",function(self) safe(function()
        if #st.suggest>0 then UI.ApplySuggestion(math.max(1,st.sugIndex)) else self:ClearFocus(); UI.FocusList() end end,"account_items_tab")() end)
    search:SetScript("OnArrowPressed",function(_,key) safe(function()
        if #st.suggest>0 then
            st.sugIndex=((st.sugIndex+(key=="DOWN" and 1 or key=="UP" and -1 or 0)-1)%#st.suggest)+1; UI.PaintSuggest()
        elseif key=="DOWN" then search:ClearFocus(); UI.FocusList() end end,"account_items_arrow")() end)
    ui.search=search
    ui.sort=pill(body); ui.sort:SetScript("OnClick",function(_,button) safe(function() UI.NextSort(button=="RightButton" and -1 or 1) end,"account_items_sort")() end)
    ui.filters=pill(body); ui.filters:SetScript("OnClick",function() safe(function() UI.TogglePanel() end,"account_items_panel")() end)
    ui.save=pill(body); ui.save:SetScript("OnClick",function() safe(function() UI.StartSave() end,"account_items_save")() end)
    ui.status=Kit.label(body,"OVERLAY"); ui.status:SetWordWrap(false)
    ui.who,ui.saved,ui.chips={},{},{}
    -- 0.28.0: abas do mockup (Itens, Bolsas, Organizar), como as da janela Bolsas e profissões.
    ui.tabs={}
    win.accountTabs=ui.tabs
    for i,spec in ipairs(UI.TABS) do
        local b=pill(body)
        b:SetScript("OnClick",function() safe(function() UI.SetTab(spec.key) end,"account_items_tab")() end)
        ui.tabs[i]=b
    end
    -- Nome do filtro salvo.
    local name=CreateFrame("EditBox",nil,body); name:SetAutoFocus(false); name:SetMaxLetters(S.SAVED_NAME); name:Hide()
    name.bg=Kit.roundRect(name,"BACKGROUND",0,1); name.edge=Kit.ringRect(name,"BORDER",0,"ring9_1"); name.hint=Kit.label(name,"OVERLAY")
    name:SetScript("OnEnterPressed",function(self) safe(function() UI.FinishSave(self:GetText()) end,"account_items_save")() end)
    name:SetScript("OnEscapePressed",function() st.saving=false; ui.name:ClearFocus(); UI.Layout() end)
    name:SetScript("OnTextChanged",function(self) self.hint:SetShown((self:GetText() or "")=="") end)
    ui.name=name
    -- Lista (virtualizada) e detalhe.
    local list=CreateFrame("Frame",nil,body); list:EnableMouseWheel(true); list:SetClipsChildren(true)
    list:SetScript("OnMouseWheel",function(_,delta) safe(function() UI.Scroll(-delta*3) end,"account_items_wheel")() end)
    ui.list=list; ui.rowFrames={}
    ui.track=Kit.texture(body,"BORDER",0); ui.thumb=Kit.texture(body,"ARTWORK",0)
    ui.groupHead=Kit.label(list,"OVERLAY")
    local detail=CreateFrame("Frame",nil,body); ui.detail=detail
    ui.win.list,ui.win.rowFrames,ui.win.detail=ui.list,ui.rowFrames,detail
    detail.bg=Kit.roundRect(detail,"BACKGROUND",0,1); detail.edge=Kit.ringRect(detail,"BORDER",0,"ring9_1")
    detail.icon=Kit.texture(detail,"ARTWORK",0); detail.name=Kit.label(detail,"OVERLAY"); detail.lines={}
    -- Painel de filtros (rolagem própria).
    local panel=CreateFrame("ScrollFrame",nil,body); panel:Hide(); panel:EnableMouseWheel(true)
    local panelBody=CreateFrame("Frame",nil,panel); panel:SetScrollChild(panelBody)
    panel:SetScript("OnMouseWheel",function(self,delta)
        local max=math.max(0,(panelBody:GetHeight() or 0)-(self:GetHeight() or 0))
        self:SetVerticalScroll(math.max(0,math.min(max,(self:GetVerticalScroll() or 0)-delta*30))) end)
    ui.panel,ui.panelBody,ui.panelLabels,ui.panelChips=panel,panelBody,{},{}
    -- Sugestões ao digitar (por cima da lista).
    local sug=CreateFrame("Frame",nil,body); sug:Hide(); sug:SetFrameLevel(body:GetFrameLevel()+30)
    sug.bg=Kit.roundRect(sug,"BACKGROUND",0,1); sug.edge=Kit.ringRect(sug,"BORDER",0,"ring9_1"); sug.rows={}
    ui.sug=sug
    -- Teclado (só fora de combate; propaga tudo o que não é da janela).
    root:SetScript("OnKeyDown",function(self,key) safe(function() UI.Key(self,key) end,"account_items_key")() end)
    UI.Listen()
    return root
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
        if counter then Kit.placeCounter(b,b.count,padX+lw+gap,cw,h,t.metal,.24)
        else Kit.anchor(b.count,b,padX+lw+gap,(h-e*Kit.NORMAL)/2) end
    end
    b.box={w=w,h=h,px=st.L.px}
    return w,h
end
-- Fichas em linhas: dispõe as pílulas da esquerda para a direita, quebrando linha. Devolve a altura usada.
local function flow(list,x0,y0,width,gap)
    local x,y,lineH=x0,y0,0
    for _,b in ipairs(list) do
        local w,h=b.box.w,b.box.h
        if x>x0 and x+w>x0+width then x=x0; y=y+lineH+gap; lineH=0 end
        Kit.anchor(b,b:GetParent()==ui.panelBody and ui.panelBody or ui.win.body,x,y)
        b:Show()
        x=x+w+gap; lineH=math.max(lineH,h)
    end
    return (#list>0 and (y-y0+lineH) or 0)
end

-- 0.28.0: os mesmos ajudantes de desenho para as abas Bolsas e Organizar (Integration/BankOrganizerView.lua).
UI.Draw={pill=pill,layoutPill=layoutPill,paintPill=paintPill,fit=fit,seenText=seenText}

-- Painel: grupos e valores (uma escolha por grupo; o texto da busca é a verdade).
UI.PANEL={
    {kind="who",title="Personagem",values=function()
        local l={}; for _,c in ipairs(vocab().chars) do l[#l+1]={token="@"..c.name,key=c.key,text=c.name} end; return l end},
    {kind="q",title="Qualidade",values=function() local l={}; for _,q in ipairs(S.QUALITIES) do if q.id<=5 then l[#l+1]={token="q:"..q.key,key=q.key,text=q.name,color=Q.Color(q.id)} end end; return l end},
    {kind="lugar",title="Lugar",values=function() local l={}; for _,p in ipairs(S.PLACES) do l[#l+1]={token="lugar:"..p.key,key=p.key,text=p.name} end; return l end},
    {kind="tipo",title="Categoria",values=function() local l={}; for _,x in ipairs(S.TYPES) do l[#l+1]={token="tipo:"..x.key,key=x.key,text=x.name} end; return l end},
    {kind="prof",title="Profissão",values=function() local l={}; for _,x in ipairs(S.PROFESSIONS) do l[#l+1]={token="prof:"..x.key,key=x.key,text=x.name} end; return l end},
    {kind="exp",title="Expansão",values=function() local l={}; for _,x in ipairs(S.EXPANSIONS) do l[#l+1]={token="exp:"..x.key,key=x.key,text=x.short} end
        l[#l+1]={token="exp:nenhuma",key="nenhuma",text=S.NO_EXPANSION}; return l end},
    {kind="nvl",title="Nível do item",values=function() return {{token="nvl>=640",key=">=640",text="640 ou mais"},{token="nvl:600-639",key="600-639",text="600 a 639"},
        {token="nvl:500-599",key="500-599",text="500 a 599"},{token="nvl<500",key="<500",text="abaixo de 500"}} end},
    {kind="vinc",title="Vínculo",values=function() local l={}; for _,x in ipairs(S.BINDS) do l[#l+1]={token="vinc:"..x.key,key=x.key,text=x.name} end; return l end},
}
-- nvl não é faceta de S.Facets (comparações): o painel reconhece o próprio texto.
local function panelActive(kind,value,facets)
    if kind=="nvl" then
        for word in (st.query or ""):gmatch("%S+") do if S.Fold(word)==S.Fold(value.token) then return true end end
        return false
    end
    return facets[kind]~=nil and facets[kind][value.key]==true
end
function UI.PanelPick(kind,token)
    local active=false
    for word in (st.query or ""):gmatch("%S+") do if S.Fold(word)==S.Fold(token) then active=true end end
    local query=S.Drop(st.query or "",kind)
    if not active then query=(query.." "..token):match("^%s*(.-)%s*$") end
    UI.SetQuery(query)
end

-- 0.28.0: abas. Itens é a janela de antes; Bolsas é de Integration/BankOrganizerView.lua. 0.33.0: a aba Organizar virou a
-- janela própria do organizador (Integration/BankOrganizerWindow.lua, Tela 9); "organize" abre aquela janela.
UI.TABS={{key="items",name="Itens",tip="Quem tem cada item, com busca e filtros."},
    {key="bags",name="Bolsas",tip="A grade de cada lugar, com a aba de banco e as categorias de cada uma."}}
local function hideItems()
    for _,f in ipairs({ui.search,ui.sort,ui.filters,ui.save,ui.status,ui.name,ui.list,ui.detail,ui.track,ui.thumb,ui.panel,ui.sug}) do if f then f:Hide() end end
    for _,list in ipairs({ui.who,ui.saved}) do for _,b in pairs(list or {}) do b:Hide() end end
    if ui.search then ui.search:ClearFocus() end
end
function UI.SetTab(key)
    if key=="organize" then local w=addon.BankOrganizerWindow; return w~=nil and w.Open("mapa") end
    local valid=false
    for _,spec in ipairs(UI.TABS) do if spec.key==key then valid=true end end
    if not valid then return false end
    st.tab=key
    if key~="items" then st.focus=nil; if ui.search then ui.search:ClearFocus() end end
    UI.Layout()
    return true
end
function UI.Tab() return st.tab end
-- Abre a janela numa aba (botão "Organizar com o NerdWow" do banco, Configurações). options.kind: banco da aba Organizar.
function UI.OpenTab(key,options)
    if key=="organize" then local w=addon.BankOrganizerWindow; return w~=nil and w.Open("mapa",options) end
    if not UI.Toggle(true) then return false end
    if options and options.kind and addon.BankOrganizerUI then addon.BankOrganizerUI.SetKind(options.kind) end
    return UI.SetTab(key)
end

function UI.Layout()
    if combat() or not ui.root or not ui.root:IsShown() or not st.settings then return end
    local width,height=viewport()
    local placed=addon.Pieces.Place("accountItems",width,height,addon.FontAPI.Scale(read("textSize")),
        st.pieces and st.pieces() or {},{scale=read("interfaceScale"),alpha=read("pieceAlpha")})
    if not placed then return end
    local k=placed.scale
    ui.root:SetScale(k)
    local base=addon.WindowLayout.Window(width/k,height/k)
    local L={}; for key,value in pairs(base) do L[key]=value end
    L.x,L.top,L.width,L.height=placed.left/k,placed.top/k,placed.width/k,placed.height/k
    st.L=L
    local sizes=addon.FontAPI.Scale(read("textSize"))
    for _,role in ipairs(addon.FontAPI.Roles()) do addon.FontAPI.Prepare(role,sizes.body) end
    local ts=Kit.Typesetter(function() return sizes end)
    local theme=addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(),{faction=addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))},
        addon.DialogueThemes.Fixed(st.settings.Get()))
    st.theme,st.ts,st.sizes=theme,ts,sizes
    local t=theme
    local e=sizes.winRow or sizes.body
    st.e=e
    if (api() and api().Version() or 0)~=st.version or st.dirtyData then st.dirtyData=false; refreshData() end
    -- Cabeçalho: total de itens diferentes, como a caixa "Rastreando" do mockup.
    local a=api()
    local chars=a and a.Characters() or {}
    local subtitle=string.format("%d %s · bolsas, bancos, Bando de Guerra e guilda",#chars,#chars==1 and "personagem" or "personagens")
    local tw=ts.line(ui.total,tostring(#(st.groups or {})),"winStat",t.ink)
    local lw=ts.line(ui.totalLabel,"ITENS","winStatNote",t.inkSoft)
    local slotW,slotH=math.max(tw,lw)+.6*e,sizes.winStat*LINE+sizes.winStatNote*LINE
    local g=ui.win.Render({layout=L,theme=t,sizes=sizes,type=ts,title="Itens da conta",subtitle=subtitle,slotWidth=slotW,slotHeight=slotH})
    Kit.anchor(ui.totalLabel,ui.win.slot,(slotW-lw)/2,0); Kit.anchor(ui.total,ui.win.slot,(slotW-tw)/2,sizes.winStatNote*LINE)
    ui.win.SetMotion(false,false)
    st.geometry=g
    ui.win.body:SetAlpha(1)
    local B=ui.win.body
    local W=g.innerWidth
    local pad=L.seamInset+.4*e
    local inner=W-2*pad
    local y=.3*e
    local gap=.5*e
    -- Abas (Itens · Bolsas · Organizar), à esquerda, numa linha.
    local tx=pad
    local tabH=0
    for i,spec in ipairs(UI.TABS) do
        local b=ui.tabs[i]
        local count
        if spec.key=="items" then count=#(st.groups or {}) end
        local tw,th=layoutPill(b,ts,t,spec.name,count,"winSegment",e,nil,true)
        b.selected=st.tab==spec.key
        b.paint=function() paintPill(b,t,b.selected,b.selected) end; b.paint()
        b.tip={spec.name,spec.tip.."\nCtrl+Tab troca de aba."}
        Kit.anchor(b,B,tx,y); b:Show()
        tx=tx+tw+.35*e; tabH=math.max(tabH,th)
    end
    y=y+tabH+gap
    if st.tab~="items" then
        hideItems()
        local view=addon.BankOrganizerUI
        if view then
            view.Layout({tab=st.tab,body=B,x=pad,y=y,w=inner,h=g.bodyHeight-y-.4*e,theme=t,ts=ts,sizes=sizes,e=e,L=L,
                relayout=function() if ui.root and ui.root:IsShown() then safe(UI.Layout,"account_items_tab")() end end})
        end
        if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
        return
    end
    if addon.BankOrganizerUI then addon.BankOrganizerUI.Hide() end
    -- Linha da busca: [busca......] [Ordem] [Filtros] [Salvar].
    local sorts={}; for _,s in ipairs(S.SORTS) do sorts[s.key]=s.name end
    local sortW,bh=layoutPill(ui.sort,ts,t,"Ordem: "..(sorts[read("invSort") or "name"] or "Nome"),nil,"winSegment",e)
    local filtW=layoutPill(ui.filters,ts,t,st.panel and "Fechar filtros" or "Filtros",nil,"winSegment",e)
    local saveW=layoutPill(ui.save,ts,t,"Salvar busca",nil,"winSegment",e)
    local searchH=math.max(bh,math.ceil(sizes.winSearch*Kit.NORMAL+.8*e))
    local searchW=inner-sortW-filtW-saveW-3*gap
    local search=ui.search
    Kit.anchor(search,B,pad,y,searchW,searchH)
    local radius=searchH/2
    search.bg.Place(0,0,searchW,searchH,radius); search.bg.Color("000000",.42)
    search.edge.Place(0,0,searchW,searchH,radius,L.px)
    local icon=searchH*.5
    Kit.anchor(search.icon,search,.45*searchH,(searchH-icon)/2,icon,icon)
    search:SetTextInsets(.45*searchH+icon+.35*e,.6*e,0,0)
    ts.font(search,"winSearch",t.ink)
    if not search:HasFocus() and search:GetText()~=st.query then search:SetText(st.query or "") end
    fit(ts,search.hint,"Buscar…  @  q:  tipo:  lugar:  exp:  prof:  nvl>600  ( / )","winSearchHint",t.inkSoft,searchW-(.45*searchH+icon+.35*e)-.6*e,.75)
    Kit.anchor(search.hint,search,.45*searchH+icon+.35*e,(searchH-sizes.winSearchHint*Kit.NORMAL)/2)
    local bx=pad+searchW+gap
    for _,pair in ipairs({{ui.sort,sortW},{ui.filters,filtW},{ui.save,saveW}}) do
        Kit.anchor(pair[1],B,bx,y+(searchH-bh)/2); bx=bx+pair[2]+gap
    end
    ui.sort.tip={"Ordem da lista","Clique: próxima ordem; botão direito: a anterior."}
    ui.filters.tip={"Painel de filtros","Monte a busca clicando; o texto acompanha."}
    ui.save.tip={"Salvar esta busca","Dá um nome à busca para reabrir com um clique. Fica no perfil."}
    y=y+searchH+gap
    -- "Itens de": Todos, cada personagem, Bando de Guerra e guildas (como bg-whos do mockup).
    local facets=st.tree and S.Facets(st.tree) or {}
    local whoList={}
    local function counted(test) local n=0; for _,r in ipairs(st.rows) do for _,h in ipairs(r.holders) do if test(h) then n=n+1; break end end end; return n end
    local function who(index,text,count,selected,click,tip)
        local b=pool(ui.who,index,function() return pill(B) end)
        layoutPill(b,ts,t,text,count,"winSegment",e,inner*.5)
        b.paint=function() paintPill(b,t,b.selected) end
        b.selected=selected; b.paint(); b:SetScript("OnClick",function() safe(click,"account_items_who")() end); b.tip=tip
        whoList[#whoList+1]=b
    end
    local anyWho=facets.who~=nil
    who(1,"Todos",#st.rows,not anyWho and not (facets.lugar and (facets.lugar.bando or facets.lugar.guilda)),function()
        local q=S.Drop(st.query,"who"); UI.SetQuery(q) end,{"Todos","Itens de todos os personagens e bancos."})
    for i,c in ipairs(chars) do
        local key=c.guid
        who(i+1,c.name or "?",counted(function(h) return h.owner==key end),anyWho and facets.who[key]==true,function()
            local q=S.Drop(st.query,"who")
            if not (facets.who and facets.who[key]) then q=(q.." @"..(c.name or "")):match("^%s*(.-)%s*$") end
            UI.SetQuery(q)
        end,{c.name or "?",(c.realm or "")..(c.level and (" · nível "..c.level) or "").." · "..seenText(c.updated)})
    end
    local n=#chars+1
    who(n+1,"Bando de Guerra",counted(function(h) return h.kind=="warband" end),facets.lugar and facets.lugar.bando==true,function()
        UI.PanelPick("lugar","lugar:bando") end,{"Bando de Guerra","O banco da conta, fotografado em qualquer personagem."})
    who(n+2,"Guilda",counted(function(h) return h.kind=="guild" end),facets.lugar and facets.lugar.guilda==true,function()
        UI.PanelPick("lugar","lugar:guilda") end,{"Banco da guilda","Só as abas que o personagem pode ver."})
    for i=#whoList+1,#ui.who do ui.who[i]:Hide() end
    -- Uma linha só: o que não cabe vira "+N", que abre o painel (grupo Personagem).
    local more=pool(ui.who,"more",function() return pill(B) end)
    local mw=layoutPill(more,ts,t,"+"..#whoList,nil,"winSegment",e)
    local x,keep,hidden=pad,{},0
    for i,b in ipairs(whoList) do
        local room=inner-(x-pad)-(i<#whoList and mw+.35*e or 0)
        if hidden==0 and b.box.w<=room then keep[#keep+1]=b; x=x+b.box.w+.35*e else b:Hide(); hidden=hidden+1 end
    end
    if hidden>0 then
        layoutPill(more,ts,t,"+"..hidden,nil,"winSegment",e)
        more.paint=function() paintPill(more,t,false) end; more.paint()
        more.tip={"Mais "..hidden,"Abre o painel de filtros, com todos os personagens."}
        more:SetScript("OnClick",function() safe(function() UI.TogglePanel(true) end,"account_items_more")() end)
        keep[#keep+1]=more
    else more:Hide() end
    y=y+flow(keep,pad,y,inner,.35*e)+gap
    -- Filtros salvos (+ o campo do nome quando salvando).
    local saved=savedList()
    local savedPills={}
    for i,f in ipairs(saved) do
        local b=pool(ui.saved,i,function() return pill(B) end)
        layoutPill(b,ts,t,f.name,nil,"winSegment",e,inner*.4)
        b.selected=S.Fold(f.query)==S.Fold(st.query or "")
        b.paint=function() paintPill(b,t,b.selected,true) end; b.paint()
        b.tip={f.name,f.query.."\nClique: abrir. Botão direito: apagar."}
        b:SetScript("OnClick",function(_,button) safe(function()
            if button=="RightButton" then local l=savedList(); table.remove(l,i); setSaved(l); UI.Layout() else UI.SetQuery(f.query) end end,"account_items_saved")() end)
        savedPills[#savedPills+1]=b
    end
    for i=#saved+1,#ui.saved do ui.saved[i]:Hide() end
    if #savedPills>0 then y=y+flow(savedPills,pad,y,inner,.35*e)+gap end
    if st.saving then
        local nh=searchH
        Kit.anchor(ui.name,B,pad,y,math.min(inner,18*e),nh)
        ui.name.bg.Place(0,0,math.min(inner,18*e),nh,nh/2); ui.name.bg.Color("000000",.42)
        ui.name.edge.Place(0,0,math.min(inner,18*e),nh,nh/2,L.px); ui.name.edge.Color(fx(t,"fx1"),.8)
        ui.name:SetTextInsets(.6*e,.6*e,0,0); ts.font(ui.name,"winSearch",t.ink)
        fit(ts,ui.name.hint,"Nome da busca e Enter","winSearchHint",t.inkSoft,math.min(inner,18*e)-1.2*e,.75)
        Kit.anchor(ui.name.hint,ui.name,.6*e,(nh-sizes.winSearchHint*Kit.NORMAL)/2)
        ui.name:Show(); y=y+nh+gap
    else ui.name:Hide() end
    -- Linha de estado: total, carregando, erro.
    local status,hex
    if st.err then status,hex="Busca: "..st.err.message,"ff9a8a"
    else
        local units=0; for _,r in ipairs(st.rows) do units=units+r.total end
        status=string.format("%d %s · %d %s",#st.rows,#st.rows==1 and "item" or "itens",units,units==1 and "unidade" or "unidades")
        if st.pending>0 then status=status..string.format(" · %d ainda carregando",st.pending) end
        hex=t.inkSoft
    end
    fit(ts,ui.status,status,"winRowNote",hex,inner)
    Kit.anchor(ui.status,B,pad,y)
    y=y+sizes.winRowNote*LINE+gap*.6
    -- Conteúdo: painel ou lista + detalhe.
    local areaTop=y
    local areaH=g.bodyHeight-areaTop-.4*e
    st.area={x=pad,y=areaTop,w=inner,h=areaH}
    if st.panel then
        ui.list:Hide(); ui.detail:Hide(); ui.track:Hide(); ui.thumb:Hide()
        UI.LayoutPanel(facets)
    else
        ui.panel:Hide()
        UI.LayoutList()
    end
    UI.PaintSuggest()
    UI.Paint()
    if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
end

function UI.LayoutPanel(facets)
    local t,ts,e,a=st.theme,st.ts,st.e,st.area
    local panel,P=ui.panel,ui.panelBody
    Kit.anchor(panel,ui.win.body,a.x,a.y,a.w,a.h); panel:Show()
    P:SetSize(a.w,1)
    local y,ci=0,0
    local labelW=0
    for i,groupSpec in ipairs(UI.PANEL) do
        local label=pool(ui.panelLabels,i,function() local l=Kit.label(P,"OVERLAY"); l:SetWordWrap(false); return l end)
        labelW=math.max(labelW,ts.line(label,string.upper(groupSpec.title),"winNavGroup",t.inkSoft))
    end
    labelW=math.min(labelW+.8*e,a.w*.3)
    for i,groupSpec in ipairs(UI.PANEL) do
        local label=ui.panelLabels[i]
        fit(ts,label,string.upper(groupSpec.title),"winNavGroup",t.inkSoft,labelW-.8*e)
        Kit.anchor(label,P,0,y+.45*e)
        local list={}
        for _,value in ipairs(groupSpec.values()) do
            ci=ci+1
            local b=pool(ui.panelChips,ci,function() return pill(P) end)
            layoutPill(b,ts,t,value.text,nil,"winSegment",e,a.w-labelW)
            if value.color then b.label:SetTextColor(Kit.rgb(value.color)) end
            b.selected=panelActive(groupSpec.kind,value,facets)
            b.paint=function() paintPill(b,t,b.selected) end; b.paint()
            b.tip={groupSpec.title..": "..value.text,"Escreve "..value.token.." na busca. Outro clique tira."}
            local kind,token=groupSpec.kind,value.token
            b:SetScript("OnClick",function() safe(function() UI.PanelPick(kind,token) end,"account_items_panel")() end)
            list[#list+1]=b
        end
        y=y+flow(list,labelW,y,a.w-labelW-.6*e,.35*e)+.7*e
    end
    for i=ci+1,#ui.panelChips do ui.panelChips[i]:Hide() end
    P:SetHeight(math.max(1,y))
end

-- Lista virtualizada: só as linhas que cabem existem; a rolagem troca o conteúdo delas.
function UI.LayoutList()
    local t,ts,e,a,L=st.theme,st.ts,st.e,st.area,st.L
    local listW=math.floor(a.w*.56)
    local detailX=a.x+listW+.7*e
    local detailW=a.w-listW-.7*e
    local barW=math.max(3,.3*e)
    Kit.anchor(ui.list,ui.win.body,a.x,a.y,listW-barW-.3*e,a.h); ui.list:Show()
    local rowH=math.ceil((st.sizes.winRow+st.sizes.winRowNote)*LINE+.7*e)
    st.rowH=rowH
    local visible=math.max(1,math.floor(a.h/rowH))
    st.visible=visible
    st.offset=math.max(0,math.min(st.offset,math.max(0,#st.rows-visible)))
    local rowW=listW-barW-.3*e
    for i=1,visible do
        local row=pool(ui.rowFrames,i,function()
            local r=CreateFrame("Button",nil,ui.list); r:RegisterForClicks("LeftButtonUp")
            r.sel=Kit.roundRect(r,"BACKGROUND",0,1); r.hl=Kit.texture(r,"HIGHLIGHT",0)
            r.iconEdge=Kit.texture(r,"BORDER",0); r.icon=Kit.texture(r,"ARTWORK",0)
            r.name=Kit.label(r,"OVERLAY"); r.note=Kit.label(r,"OVERLAY"); r.count=Kit.label(r,"OVERLAY")
            r.name:SetWordWrap(false); r.note:SetWordWrap(false); r.count:SetWordWrap(false)
            r:SetScript("OnClick",function(self) safe(function() UI.Select(self.index); UI.FocusList(true) end,"account_items_row")() end)
            r:SetScript("OnEnter",function(self) safe(function() UI.RowTip(self) end,"account_items_tip")() end)
            r:SetScript("OnLeave",function(self) UI.HideTip(self) end)
            return r
        end)
        local index=st.offset+i
        local data=st.rows[index]
        row.index=index
        if data then
            Kit.anchor(row,ui.list,0,(i-1)*rowH,rowW,rowH-2); row:Show()
            local item=data.item
            row.sel.Place(0,0,rowW,rowH-2,.5*e)
            local selected=data.key==st.selected
            row.sel.Color(selected and fx(t,"fx1") or "ffffff",selected and .18 or 0)
            row.sel.SetShown(selected)
            Kit.anchor(row.hl,row,0,0,rowW,rowH-2); Kit.tint(row.hl,"ffffff",.05)
            local is=rowH-.7*e
            Kit.anchor(row.iconEdge,row,.35*e-1,(rowH-2-is)/2-1,is+2,is+2); Kit.tint(row.iconEdge,Q.Color(item.quality or 1),.8)
            Kit.anchor(row.icon,row,.35*e,(rowH-2-is)/2,is,is)
            row.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark"); row.icon:SetTexCoord(.08,.92,.08,.92)
            local cw=ts.line(row.count,"×"..data.total,"winBadge",t.ink)
            local tx=.35*e+is+.55*e
            local textW=rowW-tx-cw-.9*e
            fit(ts,row.name,item.pending and "Carregando item…" or (item.name or "?"),"winRow",item.pending and t.inkSoft or Q.Color(item.quality or 1),textW)
            local parts={}
            if not item.pending then
                if item.subclassName and item.subclassName~="" then parts[#parts+1]=item.subclassName elseif item.className then parts[#parts+1]=item.className end
                local ex=S.Expansion(item.expansion); parts[#parts+1]=ex and ex.short or "sem expansão"
                if item.ilvl then parts[#parts+1]="nível "..item.ilvl end
            end
            local places={}
            local seenOwners={}
            for _,h in ipairs(data.holders) do
                local name=h.ownerName or "?"
                if not seenOwners[name] then seenOwners[name]=true; places[#places+1]=name end
            end
            parts[#parts+1]=#places>2 and (places[1]..", "..places[2].." +"..(#places-2)) or table.concat(places,", ")
            fit(ts,row.note,table.concat(parts," · "),"winRowNote",t.inkSoft,textW)
            local nameH=st.sizes.winRow*LINE
            local noteH=st.sizes.winRowNote*LINE
            local top=(rowH-2-nameH-noteH)/2
            Kit.anchor(row.name,row,tx,top); Kit.anchor(row.note,row,tx,top+nameH)
            Kit.anchor(row.count,row,rowW-cw-.5*e,(rowH-2-st.sizes.winBadge*Kit.NORMAL)/2)
        else row:Hide() end
    end
    for i=visible+1,#ui.rowFrames do ui.rowFrames[i]:Hide() end
    -- Barra de rolagem (só quando há mais linhas que cabem).
    local more=#st.rows>visible
    ui.track:SetShown(more); ui.thumb:SetShown(more)
    if more then
        local x=a.x+listW-barW
        Kit.anchor(ui.track,ui.win.body,x,a.y,barW,a.h); Kit.tint(ui.track,"ffffff",.06)
        local th=math.max(2*e,a.h*visible/#st.rows)
        local ty=a.y+(a.h-th)*(st.offset/math.max(1,#st.rows-visible))
        Kit.anchor(ui.thumb,ui.win.body,x,ty,barW,th); Kit.tint(ui.thumb,fx(t,"fx1"),.55)
    end
    UI.LayoutDetail(detailX,a.y,detailW,a.h)
end

function UI.LayoutDetail(x,y,w,h)
    local t,ts,e=st.theme,st.ts,st.e
    local d=ui.detail
    Kit.anchor(d,ui.win.body,x,y,w,h); d:Show()
    d.bg.Place(0,0,w,h,.7*e); Kit.card(d.bg,t)
    d.edge.Place(0,0,w,h,.7*e,st.L.px); d.edge.Color(t.metal,.25)
    local row=st.selIndex and st.rows[st.selIndex]
    local lines={}
    local pad=.8*e
    local iw=3*e
    local textX=pad+iw+.6*e
    local textW=w-textX-pad
    if not row then
        d.icon:Hide()
        fit(ts,d.name,st.err and "Corrija a busca" or "Nenhum item com estes filtros","winCardTitle",t.inkSoft,w-2*pad)
        Kit.anchor(d.name,d,pad,pad)
        lines[1]={text=st.err and st.err.message or "Mude a busca ou tire um filtro.",hex=t.inkSoft}
    else
        local item=row.item
        d.icon:Show(); Kit.anchor(d.icon,d,pad,pad,iw,iw)
        d.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark"); d.icon:SetTexCoord(.08,.92,.08,.92)
        fit(ts,d.name,item.pending and "Carregando item…" or (item.name or "?"),"winCardTitle",Q.Color(item.quality or 1),textW)
        Kit.anchor(d.name,d,textX,pad)
        local cat={}
        if item.className then cat[#cat+1]=item.className end
        if item.subclassName and item.subclassName~=item.className then cat[#cat+1]=item.subclassName end
        local ex=S.Expansion(item.expansion)
        local profs={}
        for key in pairs(S.Professions(item.classID,item.subclassID)) do
            for _,p in ipairs(S.PROFESSIONS) do if p.key==key then profs[#profs+1]=p.name end end
        end
        table.sort(profs)
        lines[#lines+1]={text=table.concat(cat," · ")~="" and table.concat(cat," · ") or "Sem categoria",hex=t.inkSoft,x=textX}
        local info={ex and ex.name or S.NO_EXPANSION}
        if item.ilvl then info[#info+1]="nível "..item.ilvl end
        if item.reqLevel and item.reqLevel>0 then info[#info+1]="requer "..item.reqLevel end
        lines[#lines+1]={text=table.concat(info," · "),hex=t.inkSoft,x=textX}
        if #profs>0 then lines[#lines+1]={text="Profissão: "..table.concat(profs,", "),hex=t.inkSoft,x=textX} end
        local all=0; for _,hh in ipairs(row.all) do all=all+(hh.count or 0) end
        lines[#lines+1]={text=string.format("Na conta: %d em %d %s",all,#row.all,#row.all==1 and "lugar" or "lugares"),hex=t.ink,gap=true}
        if all~=row.total then lines[#lines+1]={text=string.format("Nesta busca: %d em %d",row.total,#row.holders),hex=fx(t,"fx1")} end
        lines[#lines+1]={text="QUEM TEM",role="winNavGroup",hex=t.inkSoft,gap=true}
        local a=api()
        local holders={}
        for _,hh in ipairs(row.holders) do holders[#holders+1]=hh end
        table.sort(holders,function(p,q) return (p.count or 0)>(q.count or 0) end)
        for _,hh in ipairs(holders) do
            local where=a and a.Where(hh) or tostring(hh.owner)
            local live=a and a.Live(hh)
            lines[#lines+1]={text=where..": "..(hh.count or 0)..(live and "" or " · "..seenText(hh.seen)),hex=t.ink,holder=true}
        end
    end
    -- Linhas até o fim do cartão; as que não cabem viram "+ N lugares".
    local yy=pad+math.max(3*e,st.sizes.winCardTitle*LINE)+.3*e
    if not row then yy=pad+st.sizes.winCardTitle*LINE+.4*e end
    local used=0
    for i,line in ipairs(lines) do
        local role=line.role or "winCardNote"
        local lh=st.sizes[role]*LINE
        if line.gap then yy=yy+.4*e end
        if yy+lh>h-pad then break end
        local stop=false
        if line.holder then
            -- Se depois desta não cabe outra linha, esta vira o resumo dos lugares que sobram.
            local rest=0; for j=i+1,#lines do if lines[j].holder then rest=rest+1 end end
            if rest>0 and yy+2*lh+.15*e>h-pad then line={text=string.format("+ %d lugares",rest+1),hex=t.inkSoft}; stop=true end
        end
        used=used+1
        local fs=pool(d.lines,used,function() local l=Kit.label(d,"OVERLAY"); l:SetWordWrap(false); return l end)
        local lx=line.x or pad
        fit(ts,fs,line.text,role,line.hex,w-lx-pad)
        Kit.anchor(fs,d,lx,yy)
        yy=yy+lh+.15*e
        if stop then break end
    end
    for i=used+1,#d.lines do d.lines[i]:Hide() end
end

-- Sugestões ---------------------------------------------------------------------------------------------------------
function UI.Suggest()
    st.suggest=ui.search and ui.search:HasFocus() and S.Suggest(st.query or "",vocab()) or {}
    st.sugIndex=#st.suggest>0 and 1 or 0
    UI.PaintSuggest()
end
function UI.PaintSuggest()
    local sug=ui.sug
    if not sug then return end
    if #st.suggest==0 or not st.L or not ui.search:HasFocus() then sug:Hide(); return end
    local t,ts,e=st.theme,st.ts,st.e
    local x,y=0,0
    local w=math.max(14*e,ui.search:GetWidth()*.6)
    local rowH=math.ceil(1.9*e)
    local h=#st.suggest*rowH+.6*e
    sug:ClearAllPoints(); sug:SetPoint("TOPLEFT",ui.search,"BOTTOMLEFT",x,-.2*e+y); sug:SetSize(w,h)
    sug.bg.Place(0,0,w,h,.5*e); sug.bg.Color("0c0a14",.96)
    sug.edge.Place(0,0,w,h,.5*e,st.L.px); sug.edge.Color(fx(t,"fx1"),.5)
    for i,s in ipairs(st.suggest) do
        local r=pool(sug.rows,i,function()
            local b=CreateFrame("Button",nil,sug); b:RegisterForClicks("LeftButtonUp")
            b.sel=Kit.texture(b,"BACKGROUND",1); b.token=Kit.label(b,"OVERLAY"); b.desc=Kit.label(b,"OVERLAY")
            b.token:SetWordWrap(false); b.desc:SetWordWrap(false)
            b:SetScript("OnMouseDown",function(self) safe(function() UI.ApplySuggestion(self.index) end,"account_items_suggest")() end)
            return b
        end)
        r.index=i
        Kit.anchor(r,sug,.3*e,.3*e+(i-1)*rowH,w-.6*e,rowH)
        Kit.anchor(r.sel,r,0,0,w-.6*e,rowH); Kit.tint(r.sel,fx(t,"fx1"),.2); r.sel:SetShown(i==st.sugIndex)
        local tw=fit(ts,r.token,s.token,"winRow",t.ink,(w-.6*e)*.5)
        Kit.anchor(r.token,r,.4*e,(rowH-st.sizes.winRow*Kit.NORMAL)/2)
        fit(ts,r.desc,s.description or "","winRowNote",t.inkSoft,w-.6*e-tw-1.2*e)
        Kit.anchor(r.desc,r,.4*e+tw+.6*e,(rowH-st.sizes.winRowNote*Kit.NORMAL)/2)
        r:Show()
    end
    for i=#st.suggest+1,#sug.rows do sug.rows[i]:Hide() end
    sug:Show()
end
function UI.ApplySuggestion(index)
    local s=st.suggest[index]
    if not s then return end
    local value=S.Apply(st.query or "",s.token)
    ui.search:SetText(value); ui.search:SetCursorPosition(#value)
    UI.SetQuery(value,true)
end

-- Ações -------------------------------------------------------------------------------------------------------------
function UI.SetQuery(value,typing)
    st.query=value or ""
    st.offset=0
    refreshData()
    if not typing and ui.search then ui.search:SetText(st.query) end
    UI.Layout()
    if typing then UI.Suggest() end
end
function UI.NextSort(step)
    local list=S.SORTS
    local current=read("invSort") or "name"
    local index=1
    for i,s in ipairs(list) do if s.key==current then index=i end end
    if st.settings then st.settings.Set("invSort",list[((index-1+(step or 1))%#list)+1].key) end
    refreshData(); UI.Layout()
end
-- 0.29.0: o painel de filtros é da aba Itens. Com a janela deixada em outra aba (o botão do banco abre em Organizar), abrir o
-- painel volta à aba Itens; antes, o painel ficava sem desenho e a busca não acompanhava (items_panel do autoteste real).
function UI.TogglePanel(value)
    if value==nil then value=not st.panel end
    st.panel=value==true
    if st.panel and st.tab~="items" then st.tab="items" end
    UI.Layout()
end
function UI.StartSave()
    if (st.query or ""):match("^%s*$") then return false end
    st.saving=true; UI.Layout(); ui.name:SetText(""); ui.name:SetFocus()
    return true
end
function UI.FinishSave(name)
    name=(name or ""):match("^%s*(.-)%s*$")
    st.saving=false
    if ui.name then ui.name:ClearFocus() end
    if name=="" or (st.query or ""):match("^%s*$") then UI.Layout(); return false end
    local list=savedList()
    local replaced=false
    for _,f in ipairs(list) do if f.name==name then f.query=st.query; replaced=true end end
    if not replaced then if #list>=S.SAVED_MAX then table.remove(list,1) end; list[#list+1]={name=name,query=st.query} end
    setSaved(list)
    UI.Layout()
    return true
end
function UI.Select(index)
    local row=st.rows[index]
    if not row then return end
    st.selected,st.selIndex=row.key,index
    if index<=st.offset then st.offset=index-1 elseif index>st.offset+(st.visible or 1) then st.offset=index-(st.visible or 1) end
    UI.LayoutList()
end
function UI.Scroll(delta)
    st.offset=math.max(0,math.min(st.offset+delta,math.max(0,#st.rows-(st.visible or 1))))
    UI.LayoutList()
end
function UI.FocusList(keep)
    st.focus="list"
    if not keep and not st.selIndex and st.rows[1] then UI.Select(1) end
    UI.Paint()
end

-- Dicas -------------------------------------------------------------------------------------------------------------
function UI.ShowTip(owner,tip)
    if not GameTooltip or not GameTooltip.SetOwner then return end
    GameTooltip:SetOwner(owner,"ANCHOR_TOP")
    GameTooltip:AddLine(tip[1],1,1,1)
    if tip[2] then GameTooltip:AddLine(tip[2],.85,.85,.85,true) end
    GameTooltip:Show()
end
function UI.HideTip(owner) if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end end
-- Dica nativa do item; as linhas "Na conta" entram pelo pós-processador da dica (ou aqui, com a opção desligada).
function UI.RowTip(row)
    local data=st.rows[row.index]
    if not data or not GameTooltip then return end
    GameTooltip:SetOwner(row,"ANCHOR_RIGHT")
    local link=data.item.link
    local ok=link and GameTooltip.SetHyperlink and pcall(GameTooltip.SetHyperlink,GameTooltip,link)
    if not ok then GameTooltip:AddLine(data.item.name or "Item",1,1,1) end
    if read("invTooltip")==false or not ok then
        local a=api()
        local lines=a and data.item.itemID and a.TooltipLines(data.item.itemID)
        for _,line in ipairs(lines or {}) do GameTooltip:AddLine(line.text,line.head and 1 or .85,line.head and .82 or .85,line.head and 0 or .85) end
    end
    GameTooltip:Show()
    st.tipRow=row.index
end

-- Cores de estado (foco, botões) ----------------------------------------------------------------------------------
function UI.Paint()
    local t=st.theme
    if not t or not ui.search then return end
    local focused=ui.search:HasFocus()
    ui.search.edge.Color(focused and (t.metalHi or t.metal) or t.metal,focused and 1 or .3)
    Kit.tint(ui.search.icon,focused and t.ink or t.inkSoft,focused and 1 or .85)
    ui.search.hint:SetShown((ui.search:GetText() or "")=="" and not focused)
    ui.sort.paint=function() paintPill(ui.sort,t,false) end; ui.sort.paint()
    ui.filters.paint=function() paintPill(ui.filters,t,st.panel) end; ui.filters.paint()
    ui.save.paint=function() paintPill(ui.save,t,false,true) end; ui.save.paint()
    for _,row in ipairs(ui.rowFrames or {}) do
        if row:IsShown() and st.rows[row.index] and st.rows[row.index].key==st.selected and st.focus=="list" then row.sel.Color(fx(t,"fx1"),.3) end
    end
end

-- Teclado ---------------------------------------------------------------------------------------------------------
function UI.Key(self,key)
    if combat() then return end
    local handled=true
    local ctrl=G("IsControlKeyDown") and IsControlKeyDown()
    local shift=G("IsShiftKeyDown") and IsShiftKeyDown()
    if key=="TAB" and ctrl then
        -- Ctrl+Tab / Ctrl+Shift+Tab: próxima ou anterior aba da janela.
        local index=1
        for i,spec in ipairs(UI.TABS) do if spec.key==st.tab then index=i end end
        UI.SetTab(UI.TABS[((index-1+(shift and -1 or 1))%#UI.TABS)+1].key)
        self:SetPropagateKeyboardInput(false); return
    end
    if st.tab~="items" then
        local view=addon.BankOrganizerUI
        if view and view.Key(key,shift) then self:SetPropagateKeyboardInput(false); return end
        if key=="ESCAPE" then UI.Toggle(false) else handled=false end
        self:SetPropagateKeyboardInput(not handled)
        return
    end
    if key=="ESCAPE" then
        if st.saving then st.saving=false; UI.Layout()
        elseif st.panel then UI.TogglePanel(false)
        else UI.Toggle(false) end
    elseif key=="/" and not ui.search:HasFocus() and (function() local f=ui.win.Parts().frame; return f.IsMouseOver and f:IsMouseOver() end)() then ui.search:SetFocus()
    elseif key=="TAB" then
        if st.focus=="list" then st.focus=nil; ui.search:SetFocus() else UI.FocusList() end
    elseif st.focus=="list" and (key=="DOWN" or key=="UP") then UI.Select(math.max(1,math.min(#st.rows,(st.selIndex or 0)+(key=="DOWN" and 1 or -1))))
    elseif st.focus=="list" and key=="HOME" then UI.Select(1)
    elseif st.focus=="list" and key=="END" then UI.Select(#st.rows)
    elseif st.focus=="list" and key=="PAGEDOWN" then UI.Select(math.min(#st.rows,(st.selIndex or 1)+(st.visible or 1)))
    elseif st.focus=="list" and key=="PAGEUP" then UI.Select(math.max(1,(st.selIndex or 1)-(st.visible or 1)))
    elseif st.focus=="list" and key=="ENTER" then
        local row=ui.rowFrames and ui.rowFrames[(st.selIndex or 1)-st.offset]
        if row and row:IsShown() then UI.RowTip(row) end
    else handled=false end
    self:SetPropagateKeyboardInput(not handled)
end

-- Abrir e fechar -----------------------------------------------------------------------------------------------------
function UI.Toggle(force)
    if not st.settings or not rawget(_G,"CreateFrame") then return false end
    if combat() and (force==true or not ui.root or not ui.root:IsShown()) then return false end
    build()
    local open=force
    if open==nil then open=not ui.root:IsShown() end
    if open then
        UI.ListenOrganizer()
        ui.root:Show(); ui.win.Show()
        st.shown=true
        if not combat() then ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true) end
        st.dirtyData=true
        local ok=safe(UI.Layout,"account_items_layout")()
        if not ok and st.fontRetry then
            st.fontRetry=false
            addon.FontAPI.Watch(function() addon.FontAPI.Watch(nil,"accountItems"); if ui.root:IsShown() then safe(UI.Layout,"account_items_layout")() end end,"accountItems")
        end
    else
        if ui.search then ui.search:ClearFocus() end
        if ui.name then ui.name:ClearFocus() end
        ui.root:Hide(); ui.win.Hide(); st.shown=false; st.focus=nil
        if addon.NotificationsUI and addon.NotificationsUI.Invalidate then addon.NotificationsUI.Invalidate() end
    end
    return true
end
-- Atalho do jogo (Bindings.xml): NERDWOW_ACCOUNT_ITEMS, sem tecla padrão.
BINDING_NAME_NERDWOW_ACCOUNT_ITEMS="Abrir os itens da conta"
function NerdWow_ToggleAccountItems() return UI.Toggle() end

-- options = { Pieces = função da camada de posições do perfil }
function UI.Initialize(settings,options)
    st.settings,st.pieces=settings,(options or {}).Pieces
    local a=api()
    if a then a.Listen("accountItems",function(changed) if changed~=false and ui.root and ui.root:IsShown() then st.dirtyData=true; safe(UI.Layout,"account_items_data")() end end) end
    UI.ListenOrganizer()
    settings.Subscribe(function(keys)
        if not ui.root or not ui.root:IsShown() then return end
        for _,key in ipairs(keys) do
            if key=="theme" or key=="themeAuto" or key=="textSize" or key=="interfaceScale" or key=="pieceAlpha" or key=="pieces"
                or key=="profile" or key=="invFilters" or key=="invSort" or key=="reduceMotion" or key=="orgGroups" or key=="orgTabs" or key=="orgCats" or key=="orgGather" then
                if key=="invSort" or key=="profile" then st.dirtyData=true end
                safe(UI.Layout,"account_items_settings")(); return end
        end
    end)
end
-- 0.28.0: plano e execução da organização redesenham a aba aberta (inscrição também na abertura: independe da ordem de carga).
function UI.ListenOrganizer()
    local o=addon.BankOrganizerAPI
    if not o or st.orgListening then return end
    st.orgListening=true
    -- 0.30.0: "progress" atualiza só a barra e as linhas do progresso (sem redesenhar a janela).
    o.Listen("accountItems",function(kind)
        -- 0.33.0: o progresso é da janela do organizador; a aba Bolsas só redesenha nas mudanças de fase.
        if kind=="progress" or not (ui.root and ui.root:IsShown() and st.tab~="items") then return end
        safe(UI.Layout,"account_items_organize")()
    end)
end
-- Eventos da janela: criados na primeira abertura (combate e tamanho da tela só importam com ela aberta).
function UI.Listen()
    if ui.events or not rawget(_G,"CreateFrame") then return end
    do
        local events=CreateFrame("Frame")
        for _,event in ipairs({"PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do pcall(events.RegisterEvent,events,event) end
        events:SetScript("OnEvent",function(_,event)
            if event=="PLAYER_REGEN_DISABLED" then st.combat=true; if ui.root then ui.root:EnableKeyboard(false) end; return end
            if event=="PLAYER_REGEN_ENABLED" then st.combat=false
                if ui.root and ui.root:IsShown() then ui.root:EnableKeyboard(true); ui.root:SetPropagateKeyboardInput(true) end; return end
            if ui.root and ui.root:IsShown() then safe(UI.Layout,"account_items_resize")() end
        end)
        ui.events=events
    end
end

-- Inspeção e testes ---------------------------------------------------------------------------------------------------
function UI.Surface()
    return {root=ui.root,frame=ui.win and ui.win.Parts().frame,window=ui.win,shown=st.shown,query=st.query,rows=st.rows,pending=st.pending,
        err=st.err,offset=st.offset,visible=st.visible,selected=st.selected,selIndex=st.selIndex,panel=st.panel,suggest=st.suggest,
        rowFrames=ui.rowFrames,panelChips=ui.panelChips,who=ui.who,saved=ui.saved,detail=ui.detail,search=ui.search,status=ui.status,
        sort=read("invSort"),theme=st.theme and st.theme.key,focus=st.focus,nameBox=ui.name,tab=st.tab,tabs=ui.tabs}
end
function UI.SetQueryForTest(value) UI.SetQuery(value) end
