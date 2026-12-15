local _,addon=...
-- Aba Bolsas da janela Itens da conta (0.33.0: a aba Organizar virou Integration/BankOrganizerWindow.lua) (Roadmap 3.8, etapa 2; Dev/Organização-dos-bancos.md). Referência: janela
-- Bolsas e profissões da Identidade/tela-1-jogo.html (aba Bolsas: lugares, personagens, grade por coluna), na moldura e no
-- tema da janela (Integration/AccountItems.lua desenha o cabeçalho e as abas; aqui é o corpo).
-- Dados: Integration/BankOrganizer.lua (categorias, regras, plano, execução) e Integration/AccountInventory.lua (base da conta).
-- Regras: só frames comuns do NerdWow; nada seguro; teclado completo fora de combate (Tab, Shift+Tab, setas, Enter, Espaço,
-- Esc), com o foco visível.
local V={}
addon.BankOrganizerUI=V
local Kit=addon.Window.Kit
local Q=addon.ItemQuality
local O=addon.BankOrganizer
local Acc=addon.AccountInventory
local st={tab="bags",place="bank",kind="bank",who=nil,bagTab=nil,editing=nil,offset=0,groupOffset=0,focus=0,focusables={},
    draft=nil,draftError=nil,lines={},bagsLines={}}
local ui={cells={},groupRows={},tabRows={},lines={},chips={},kinds={},places={},whoPills={},tabPills={},actions={}}
V.FIRST_TAB="bags"

local function G(name) return rawget(_G,name) end
local function org() return addon.BankOrganizerAPI end
local function inv() return addon.AccountInventoryAPI end
local function D() return addon.AccountItemsUI.Draw end
local function combat() local f=G("InCombatLockdown"); return f and f()==true or false end
local function pool(list,index,make) local o=list[index]; if not o then o=make(); list[index]=o end; return o end
local function fx(t,name) return t[name] or t.glow end
local LINE=1.42
local function safe(fn,stage)
    return function(...)
        local ok,fault=addon.DiagnosticAPI.Try(fn,...)
        if not ok then addon.DiagnosticAPI.Record("interface","organize_view_failed",fault,{stage=stage}) end
        return ok
    end
end
local function relayout() if V.ctx and V.ctx.relayout then V.ctx.relayout() end end
local ICON_DIR="Interface\\Icons\\"
local function iconPath(name) if type(name)~="string" or name=="" then return ICON_DIR.."INV_Misc_QuestionMark" end; if name:find("\\",1,true) then return name end; return ICON_DIR..name end

-- Foco do teclado: os controles entram na ordem do desenho; Tab e Shift+Tab andam, Enter e Espaço acionam, setas trocam o
-- valor de um seletor (categoria a acrescentar, direção) ou andam em listas.
local function focusable(b,activate,cycle,list)
    st.focusables[#st.focusables+1]={frame=b,activate=activate,cycle=cycle,list=list}
    b.focusIndex=#st.focusables
end
local function paintFocus()
    local t=V.ctx and V.ctx.theme
    for i,f in ipairs(st.focusables) do
        local b=f.frame
        b.focused=i==st.focus and V.keyboard==true
        if b.paint then b.paint() end
        if b.edge and b.focused and b.box then b.edge.Color(t and t.ink or "ffffff",1) end
        if b.ring then b.ring:SetShown(b.focused) end
    end
end

-- Pílulas e textos (os mesmos da janela) -----------------------------------------------------------------------------------
local function pill(parent,stage,onClick)
    local b=D().pill(parent)
    b:SetScript("OnClick",function(self,button) safe(function() if self.disabled then return end; onClick(self,button) end,stage)() end)
    return b
end
local function sized(b,text,count,max,selected,primary,tip,disabled)
    local c=V.ctx
    D().layoutPill(b,c.ts,c.theme,text,count,"winSegment",c.e,max)
    b.selected,b.disabled=selected,disabled
    b.paint=function() D().paintPill(b,c.theme,b.selected,primary); if b.disabled then b.bg.Color("ffffff",.03) end; b:SetAlpha(b.disabled and .5 or 1) end
    b.paint()
    b.tip=tip
    return b.box.w,b.box.h
end
local function place(b,x,y) Kit.anchor(b,V.ctx.body,x,y); b:Show() end
local function label(key,text,role,hex,x,y,max,parent)
    local c=V.ctx
    local fs=pool(ui.lines,key,function() local l=Kit.label(parent or c.body,"OVERLAY"); l:SetWordWrap(false); return l end)
    D().fit(c.ts,fs,text,role,hex,max or 1e9)
    Kit.anchor(fs,parent or c.body,x,y); fs:Show()
    st.usedLabels[key]=true
    return fs
end
-- Fileira de pílulas com quebra de linha; devolve a altura.
local function row(list,x0,y0,width,gap)
    local x,y,h=x0,y0,0
    for _,b in ipairs(list) do
        local w=b.box.w
        if x>x0 and x+w>x0+width then x=x0; y=y+h+gap; h=0 end
        place(b,x,y); x=x+w+gap; h=math.max(h,b.box.h)
    end
    return #list>0 and (y-y0+h) or 0
end

-- Bolsas ---------------------------------------------------------------------------------------------------------------------
-- Lugares e grade. Com o banco aberto, a grade do personagem atual é a real (espaço por espaço, na posição da tela); sem ele,
-- mostra o que a base guardou daquela aba na ordem guardada.
V.PLACES={{key="bags",name="Bolsas"},{key="bank",name="Banco"},{key="warband",name="Bando de Guerra"},{key="guild",name="Guilda"}}
local function storedTabs(placeKey,owner)
    local a=inv(); local store=a and a.Store()
    if not store then return {} end
    local root=store.Root()
    local p
    if placeKey=="warband" then p=root.warband
    elseif placeKey=="guild" then local g=root.guilds and root.guilds[owner]; p=g and g.place
    else local c=root.chars and root.chars[owner]; p=c and c.places and c.places[placeKey] end
    local list={}
    for tab=1,Acc.MAX_TABS do
        if p and p.tabs[tab] then list[#list+1]={tab=tab,items=Acc.Decode(p.tabs[tab]),seen=p.seen[tab]} end
    end
    return list
end
local function ownersOf(placeKey)
    local a=inv()
    if placeKey=="warband" then return {{key="warband",name="Bando de Guerra"}} end
    if placeKey=="guild" then
        local list={}
        for _,g in ipairs(a and a.Store() and a.Store().Guilds() or {}) do list[#list+1]={key=g.key,name=g.name or g.key} end
        return list
    end
    local list={}
    for _,c in ipairs(a and a.Characters() or {}) do list[#list+1]={key=c.guid,name=c.name or "?"} end
    return list
end
local function ruleKey(placeKey,owner,tab)
    if placeKey=="bank" then return O.TabKey("bank",owner,Acc.BagIndexOf("bank",tab)) end
    if placeKey=="warband" then return O.TabKey("warband",nil,Acc.BagIndexOf("warband",tab)) end
    if placeKey=="guild" then return O.TabKey("guild",owner,tab) end
end
function V.LayoutBags(c)
    local t,e,x0,y0,w,h=c.theme,c.e,c.x,c.y,c.w,c.h
    local a=inv()
    local me=a and a.Me()
    local y=y0
    -- Lugar.
    local list={}
    for i,p in ipairs(V.PLACES) do
        local b=pool(ui.places,i,function() return pill(c.body,"organize_bags_place",function() st.place=V.PLACES[i].key; st.who=nil; st.bagTab=nil; relayout() end) end)
        sized(b,p.name,nil,w*.3,st.place==p.key,false,{p.name,"Mostra as abas desse lugar com as categorias de cada uma."})
        focusable(b,function() st.place=p.key; st.who=nil; st.bagTab=nil; relayout() end)
        list[#list+1]=b
    end
    y=y+row(list,x0,y,w,.35*e)+.45*e
    -- De quem (personagem ou guilda).
    local owners=ownersOf(st.place)
    if not st.who then
        st.who=(st.place=="guild" and me and me.guild) or (st.place~="guild" and st.place~="warband" and me and me.guid) or (owners[1] and owners[1].key)
    end
    list={}
    if st.place~="warband" then
        for i,o in ipairs(owners) do
            local b=pool(ui.whoPills,i,function() return pill(c.body,"organize_bags_who",function(self) st.who=self.key; st.bagTab=nil; relayout() end) end)
            b.key=o.key
            sized(b,o.name,nil,w*.3,st.who==o.key,false,{o.name,"Mostra as abas guardadas."})
            focusable(b,function() st.who=o.key; st.bagTab=nil; relayout() end)
            list[#list+1]=b
        end
    end
    for i=#list+1,#ui.whoPills do ui.whoPills[i]:Hide() end
    if #list>0 then y=y+row(list,x0,y,w,.35*e)+.45*e end
    -- Abas do lugar: ao vivo com o banco aberto (personagem atual, Bando de Guerra ou a guilda dele); senão, as guardadas.
    local owner=st.place=="warband" and "warband" or st.who
    local liveKind=st.place=="bank" and "bank" or st.place=="warband" and "warband" or st.place=="guild" and "guild" or nil
    local isMine=(st.place=="bank" and me and st.who==me.guid) or st.place=="warband" or (st.place=="guild" and me and st.who==me.guild)
    local liveScope=liveKind and isMine and org().IsOpen(liveKind) and org().Scope(liveKind,"organize") or nil
    local tabs
    if liveScope then
        tabs={}
        for _,cont in ipairs(liveScope.containers) do
            -- Só as abas deste banco (o escopo traz também o outro banco aberto e as bolsas).
            if not cont.bag and (cont.bank==nil or cont.bank==liveKind) then
            local items={}
            for slot=1,cont.slots do if cont.items[slot] then items[#items+1]=cont.items[slot] end end
            tabs[#tabs+1]={tab=cont.tab,items=items,cont=cont,label=cont.label}
            end
        end
    else tabs=storedTabs(st.place,owner) end
    local rules=org().Rules()
    if not st.bagTab or not (function() for _,tb in ipairs(tabs) do if tb.tab==st.bagTab then return true end end end)() then
        st.bagTab=tabs[1] and tabs[1].tab or nil
    end
    list={}
    for i,tb in ipairs(tabs) do
        local key=ruleKey(st.place,owner,tb.tab)
        local rule=key and O.TabRule(rules,key)
        local g=rule and V.RuleText(rule)
        local name=st.place=="bags" and (tb.tab==2 and "Reagentes" or "Bolsas") or tb.label or ("Aba "..tb.tab)
        local text=g and (name.." · "..g) or name
        local b=pool(ui.tabPills,i,function() return pill(c.body,"organize_bags_tab",function(self) st.bagTab=self.tab; relayout() end) end)
        b.tab=tb.tab
        sized(b,text,#tb.items,w*.45,st.bagTab==tb.tab,g~=nil,{text,g and (g.." · "..(rule.dir=="desc" and "nova » antiga" or "antiga » nova")) or "Sem regra: os itens ficam onde estão."})
        focusable(b,function() st.bagTab=tb.tab; relayout() end)
        list[#list+1]=b
    end
    for i=#list+1,#ui.tabPills do ui.tabPills[i]:Hide() end
    if #list>0 then y=y+row(list,x0,y,w,.35*e)+.45*e end
    -- Grade.
    local current
    for _,tb in ipairs(tabs) do if tb.tab==st.bagTab then current=tb end end
    local kind=st.place=="guild" and "guild" or "bank"
    local rows=O.ROWS[kind] or 7
    if current and current.cont and current.cont.rowMajor then rows=math.ceil(current.cont.slots/current.cont.rowMajor) end
    local slots,live={},false
    if current and current.cont then
        live=true
        for slot=1,current.cont.slots do slots[slot]=current.cont.items[slot] or false end
    end
    if not live and current then
        for i,entry in ipairs(current.items) do slots[i]={item=entry.item,count=entry.count} end
    end
    local count=#slots
    local total=live and count or math.max(rows*math.ceil(math.max(count,1)/rows),(st.place=="bags" and 0 or 98))
    if st.place=="bags" then total=math.max(rows,rows*math.ceil(math.max(count,1)/rows)) end
    local rowMajor=current and current.cont and current.cont.rowMajor
    local columns=rowMajor or math.max(1,math.ceil(total/rows))
    local noteH=c.sizes.winRowNote*LINE
    local gridH=h-(y-y0)-noteH-.6*e
    local cell=math.floor(math.max(8,math.min(w/columns,gridH/rows)))
    local gx=x0+(w-cell*columns)/2
    local used=0
    for slot=1,total do
        local col,r=O.Position(kind,slot,rowMajor)
        local b=pool(ui.cells,slot,function()
            local f=CreateFrame("Button",nil,c.body); f:RegisterForClicks("LeftButtonUp")
            f.bg=Kit.texture(f,"BACKGROUND",0); f.edge=Kit.texture(f,"BORDER",0); f.icon=Kit.texture(f,"ARTWORK",0)
            f.count=Kit.label(f,"OVERLAY"); f.count:SetWordWrap(false)
            f:SetScript("OnEnter",function(self) safe(function() V.CellTip(self) end,"organize_cell_tip")() end)
            f:SetScript("OnLeave",function(self) if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
            return f
        end)
        local s=slots[slot]
        Kit.anchor(b,c.body,gx+(col-1)*cell,y+(r-1)*cell,cell-2,cell-2); b:Show()
        Kit.anchor(b.bg,b,0,0,cell-2,cell-2); Kit.tint(b.bg,"000000",.38)
        b.entry=s or nil
        if s then
            used=used+1
            local item=a and a.Info(s.item) or {}
            Kit.anchor(b.edge,b,0,0,cell-2,cell-2); Kit.tint(b.edge,Q.Color(item.quality or 1),.85); b.edge:Show()
            Kit.anchor(b.icon,b,1,1,cell-4,cell-4); b.icon:SetTexture(item.icon or iconPath()); b.icon:SetTexCoord(.08,.92,.08,.92); b.icon:Show()
            -- Quantidade no canto da célula, só se couber nela (célula pequena em tela pequena: fica na dica do item).
            local badgeH=c.sizes.winBadge*LINE
            if (s.count or 1)>1 and badgeH<=cell-3 then
                b.count:Show()
                local cw=c.ts.line(b.count,tostring(s.count),"winBadge",t.ink)
                if cw<=cell-4 then Kit.anchor(b.count,b,cell-2-cw-1,cell-2-badgeH) else b.count:Hide() end
            else b.count:Hide() end
        else b.edge:Hide(); b.icon:Hide(); b.count:Hide() end
    end
    for i=total+1,#ui.cells do ui.cells[i]:Hide() end
    local note
    if not current then note="Nada guardado deste lugar ainda: abra o banco nesse personagem."
    else
        local key=ruleKey(st.place,owner,current.tab)
        local rule=key and O.TabRule(rules,key)
        local g=rule and V.RuleText(rule)
        note=string.format("%d de %d espaços",used,total)..(g and (" · "..g.." · "..(rule.dir=="desc" and "nova » antiga" or "antiga » nova")) or " · sem regra")
            ..(live and " · ao vivo" or (" · ordem guardada · "..D().seenText(current.seen)))
    end
    label("bagsNote",note,"winRowNote",t.inkSoft,x0,y+rows*cell+.3*e,w)
    st.bagsGrid={live=live,total=total,used=used,columns=columns,rows=rows,cell=cell,kind=kind}
end
function V.CellTip(cell)
    if not cell.entry or not GameTooltip then return end
    GameTooltip:SetOwner(cell,"ANCHOR_RIGHT")
    local link=Acc.Link(cell.entry.item)
    if not (link and GameTooltip.SetHyperlink and pcall(GameTooltip.SetHyperlink,GameTooltip,link)) then
        local item=inv() and inv().Info(cell.entry.item) or {}
        GameTooltip:AddLine(item.name or "Item",1,1,1)
    end
    GameTooltip:Show()
end

-- 0.33.0: a aba Organizar virou a janela própria do organizador (Integration/BankOrganizerWindow.lua, Tela 9). Aqui fica só o
-- resumo da regra de cada aba, que a aba Bolsas mostra.
local function catalog() return org().Catalog() end
function V.RuleText(rule)
    if rule.misc then return O.MISC_NAME.." · só sobras" end
    local names={}
    for i,id in ipairs(rule.accept or {}) do local c=catalog().byID[id]; if c then names[#names+1]=i..". "..(c.short or c.name) end end
    if #names==0 then return nil end
    return table.concat(names,"  ")
end
-- Contrato com a janela ------------------------------------------------------------------------------------------------------
-- ctx = { tab, body, x, y, w, h, theme, ts, sizes, e, L, relayout }
function V.Layout(ctx)
    V.ctx=ctx
    st.tab=ctx.tab
    st.focusables={}
    st.usedLabels={}
    V.LayoutBags(ctx)
    for key,fs in pairs(ui.lines) do if not st.usedLabels[key] and fs.Hide then fs:Hide() end end
    if st.focus>#st.focusables then st.focus=#st.focusables end
    paintFocus()
end
function V.HideBags()
    for _,list in ipairs({ui.cells,ui.places,ui.whoPills,ui.tabPills}) do for _,b in pairs(list) do b:Hide() end end
end
function V.Hide()
    V.HideBags()
    for _,fs in pairs(ui.lines) do if fs.Hide then fs:Hide() end end
    st.focusables={}
end
function V.SetKind(kind) for _,k in ipairs(O.KINDS) do if k.key==kind then st.kind=kind end end end
-- Teclado: devolve true quando a tecla é desta aba. shift = Shift apertado.
function V.Key(key,shift)
    local n=#st.focusables
    if key=="TAB" then
        if n==0 then return false end
        V.keyboard=true
        st.focus=((st.focus-1+(shift and -1 or 1))%n)+1
        paintFocus(); return true
    end
    local f=st.focusables[st.focus]
    if not f then
        if key=="DOWN" or key=="RIGHT" then V.keyboard=true; st.focus=1; paintFocus(); return true end
        return false
    end
    if key=="ENTER" or key=="SPACE" then V.keyboard=true; f.activate(); return true end
    if (key=="LEFT" or key=="RIGHT") and f.cycle then f.cycle(key=="LEFT" and -1 or 1); return true end
    if key=="DOWN" or key=="UP" or key=="LEFT" or key=="RIGHT" then
        V.keyboard=true
        st.focus=math.max(1,math.min(n,st.focus+((key=="DOWN" or key=="RIGHT") and 1 or -1)))
        paintFocus(); return true
    end
    if key=="HOME" then st.focus=1; paintFocus(); return true end
    if key=="END" then st.focus=n; paintFocus(); return true end
    return false
end
function V.Focus() local f=st.focusables[st.focus]; return f and f.frame end
function V.Surface()
    return {tab=st.tab,place=st.place,kind=st.kind,who=st.who,bagTab=st.bagTab,grid=st.bagsGrid,cells=ui.cells,focusables=st.focusables,focus=st.focus,
        places=ui.places,tabPills=ui.tabPills}
end
function V.SetPlaceForTest(placeKey,who,tab) st.place=placeKey; st.who=who; st.bagTab=tab end
