local _,addon=...
-- Abas Bolsas e Organizar da janela Itens da conta (Roadmap 3.8, etapa 2; Dev/Organização-dos-bancos.md). Referência: janela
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

-- Organizar ---------------------------------------------------------------------------------------------------------------------
-- 0.31.0 (Roadmap 3.25, interface mínima até a janela da Tela 9): a coluna da esquerda mostra as categorias (catálogo com o
-- que a conta tem de cada uma; as personalizadas por busca se criam, editam e apagam aqui) ou, com uma aba em edição, a lista
-- ordenada de categorias dela: subir, descer, tirar, acrescentar e Diversos (só sobras). A coluna da direita escolhe a aba.
local function catalog() return org().Catalog() end
local function copy(list) local out={}; for i,v in ipairs(list or {}) do out[i]=v end; return out end
local function setRule(tab,rule) org().SetRule(tab.key,rule); relayout() end
local function currentRule() return st.editTab and O.TabRule(org().Rules(),st.editTab.key) or nil end
local function editTab(tb)
    if tb and st.editTab and st.editTab.key==tb.key then tb=nil end
    st.editTab=tb and {key=tb.key,label=tb.label} or nil
    st.groupOffset=0; st.pick=1; st.editing,st.draft,st.draftError=nil,nil,nil
    relayout()
end
V.EditTabForTest=function(tb) editTab(tb) end
local function moveCat(index,step)
    local r=currentRule(); if not r then return end
    local list=copy(r.accept)
    local j=index+step
    if j<1 or j>#list then return end
    list[index],list[j]=list[j],list[index]
    setRule(st.editTab,{accept=list})
end
local function removeCat(index)
    local r=currentRule(); if not r then return end
    local list=copy(r.accept)
    table.remove(list,index)
    setRule(st.editTab,{accept=list})
end
-- Categorias que a aba ainda não aceita, na ordem do catálogo (a escolha do "Acrescentar").
local function available()
    local r=currentRule()
    local inList={}
    for _,id in ipairs(r and r.accept or {}) do inList[id]=true end
    local out={}
    for _,c in ipairs(catalog().list) do if not inList[c.id] then out[#out+1]=c end end
    return out
end
local function picked() local av=available(); return av[math.max(1,math.min(st.pick or 1,#av))],#av end
local function addCat()
    local r=currentRule(); local c=picked()
    if not r or not c or #r.accept>=O.MAX_ACCEPT then return end
    local list=copy(r.accept)
    list[#list+1]=c.id
    setRule(st.editTab,{accept=list,misc=false})
end
local function cyclePick(step) local _,n=picked(); if n==0 then return end; st.pick=(((st.pick or 1)-1+step)%n)+1; relayout() end
local function toggleMisc() local r=currentRule(); if r then setRule(st.editTab,{misc=not r.misc}) end end
local function toggleDir(tb,rule) setRule(tb,{dir=rule.dir=="desc" and "asc" or "desc"}) end
-- Categoria personalizada por busca (nome, ícone e busca do motor de filtros).
local function customOf(model,id) for i,c in ipairs(model.custom) do if c.id==id then return c,i end end end
local function startEdit(id)
    local model=org().Model()
    local c=id and customOf(model,id)
    st.editing=id or "new"
    st.draft=c and {id=c.id,name=c.name,icon=c.icon or "",query=c.query or ""} or {id=O.NewCategoryID(model),name="",icon="INV_Misc_Bag_10",query=""}
    st.draftError=nil
    relayout()
end
local function saveEdit()
    local d=st.draft
    if not d then return false end
    local function value(box,fallback) local v=box and box.session==d and box:GetText() or fallback; return (v or ""):match("^%s*(.-)%s*$") end
    local name,query,icon=value(ui.editName,d.name),value(ui.editQuery,d.query),value(ui.editIcon,d.icon)
    if name=="" then st.draftError="Dê um nome à categoria."; relayout(); return false end
    local tree,err=addon.ItemSearch.Parse(query,inv() and inv().Vocab() or {chars={}})
    if query=="" or not tree then st.draftError=err and ("Busca: "..err.message) or "Escreva a busca da categoria (ex.: prof:alquimia)."; relayout(); return false end
    local model=org().Model()
    local c=customOf(model,d.id)
    if c then c.name,c.query,c.icon=name,query,icon~="" and icon or nil
    elseif #model.custom>=O.MAX_CUSTOM then st.draftError="Limite de categorias personalizadas."; relayout(); return false
    else model.custom[#model.custom+1]={id=d.id,name=name,query=query,icon=icon~="" and icon or nil,include={},plus={},minus={}} end
    org().SetModel(model)
    st.editing,st.draft,st.draftError=nil,nil,nil
    st.groupCounts=nil
    relayout()
    return true
end
V.SaveEdit=saveEdit
local function cancelEdit() st.editing,st.draft,st.draftError=nil,nil,nil; relayout() end
local function deleteCustom(id)
    local model=org().Model()
    local _,i=customOf(model,id)
    if not i then return end
    table.remove(model.custom,i)
    model.order[id]=nil
    org().SetModel(model); st.groupCounts=nil; relayout()
end
local function editBox(key,parent)
    local b=ui[key]
    if b then return b end
    b=CreateFrame("EditBox",nil,parent); b:SetAutoFocus(false); b:SetMaxLetters(200)
    b.bg=Kit.roundRect(b,"BACKGROUND",0,1); b.edge=Kit.ringRect(b,"BORDER",0,"ring9_1")
    b:SetScript("OnEscapePressed",function() safe(cancelEdit,"organize_edit")() end)
    b:SetScript("OnEnterPressed",function() safe(saveEdit,"organize_edit")() end)
    b:SetScript("OnTabPressed",function(self) safe(function()
        local order={ui.editName,ui.editQuery,ui.editIcon}
        for i,box in ipairs(order) do if box==self then local n=order[i%#order+1]; self:ClearFocus(); n:SetFocus(); return end end end,"organize_edit")() end)
    -- O que se digita vai para o rascunho (um redesenho não apaga); a busca é conferida ao digitar.
    local field=({editName="name",editQuery="query",editIcon="icon"})[key]
    b:SetScript("OnTextChanged",function(self,user)
        if st.draft and b.session==st.draft then st.draft[field]=self:GetText() or "" end
        if not user or self~=ui.editQuery then return end
        local tree,err=addon.ItemSearch.Parse(self:GetText() or "",inv() and inv().Vocab() or {chars={}})
        st.draftError=(not tree and err) and ("Busca: "..err.message) or nil
        if ui.editHint then ui.editHint:SetText(st.draftError or "Ex.: prof:alquimia · cat:comida · tipo:equipamento -vinc:alma") end
    end)
    ui[key]=b
    return b
end
local function layoutBox(b,x,y,w,hgt,text)
    local c=V.ctx
    Kit.anchor(b,c.body,x,y,w,hgt); b:Show()
    b.bg.Place(0,0,w,hgt,hgt/2); b.bg.Color("000000",.42)
    b.edge.Place(0,0,w,hgt,hgt/2,c.L.px); b.edge.Color(b:HasFocus() and fx(c.theme,"fx1") or c.theme.metal,b:HasFocus() and .9 or .35)
    b:SetTextInsets(.6*c.e,.6*c.e,0,0); c.ts.font(b,"winSearch",c.theme.ink)
    -- Texto só ao abrir a edição (sessão nova); depois a caixa é a verdade.
    if b.session~=st.draft then b.session=nil; b:SetText(text or ""); b.session=st.draft end
end
-- Quantos itens da conta cada categoria tem (base e personalizadas).
local function categoryCounts(cat)
    local a=inv()
    local counts={}
    if not a then return counts end
    for _,g in ipairs(a.Groups()) do
        local base=O.CategoryOf(cat,g.item,g.holders[1])
        for id in pairs(O.Members(cat,base,g.item,g.holders[1])) do counts[id]=(counts[id] or 0)+1 end
    end
    return counts
end
-- Resumo da regra de uma aba: as categorias na ordem, Diversos ou nada.
function V.RuleText(rule)
    if rule.misc then return O.MISC_NAME.." · só sobras" end
    local names={}
    for i,id in ipairs(rule.accept or {}) do local c=catalog().byID[id]; if c then names[#names+1]=i..". "..(c.short or c.name) end end
    if #names==0 then return nil end
    return table.concat(names,"  ")
end
function V.LayoutOrganize(c)
    local t,e,x0,y0,w,h=c.theme,c.e,c.x,c.y,c.w,c.h
    local api=org()
    local leftW=math.floor(w*.44)
    local rightX=x0+leftW+.9*e
    local rightW=w-leftW-.9*e
    local cat=catalog()
    -- Aba em edição que sumiu (outro banco, regras de outro perfil): volta às categorias.
    if st.editTab then
        local found=false
        for _,tb in ipairs(api.Tabs(st.kind)) do if tb.key==st.editTab.key then found=true end end
        if not found then st.editTab=nil end
    end
    local rule=currentRule()
    -- Coluna da esquerda: categorias ou a lista da aba.
    local y=y0
    local head=rule and string.format("ABA %s · ACEITA, NA ORDEM (A PRIORIDADE)",(st.editTab.label or "?"):upper())
        or "CATEGORIAS · CADA ITEM EM UMA SÓ"
    label("groupsHead",head,"winNavGroup",t.inkSoft,x0,y,leftW)
    y=y+c.sizes.winNavGroup*LINE+.3*e
    if st.groupCountsFor~=cat then st.groupCounts=nil end
    local counts=st.groupCounts or categoryCounts(cat)
    st.groupCounts,st.groupCountsFor=counts,cat
    local entries={}
    if rule then for i,id in ipairs(rule.accept) do local cc=cat.byID[id]; if cc then entries[#entries+1]={c=cc,index=i} end end
    else for _,cc in ipairs(cat.list) do entries[#entries+1]={c=cc} end end
    -- Linha: nome em cima; embaixo a descrição e os botões (a altura acompanha o tamanho do texto).
    local pillH=math.ceil(1.75*e)
    local rowH=math.ceil(.3*e+c.sizes.winRow*LINE+pillH+.3*e)
    local footH=math.ceil(1.75*e)+.5*e
    local editH=st.editing and (3*(math.ceil(c.sizes.winSearch*Kit.NORMAL+.8*e)+.35*e)+c.sizes.winRowNote*LINE+footH) or 0
    local tabFoot=rule and (2*(pillH+.35*e)) or 0
    local moreH=c.sizes.winRowNote*LINE+.25*e
    local listH=h-(y-y0)-footH-editH-moreH-tabFoot
    local visible=math.max(1,math.floor(listH/rowH))
    st.groupOffset=math.max(0,math.min(st.groupOffset,math.max(0,#entries-visible)))
    if rule and #entries==0 then
        label("groupsEmpty",rule.misc and "Diversos: esta aba recebe só as sobras (o que nenhuma aba aceita) e nunca tira de outra aba."
            or "Nenhuma categoria: a aba não é organizada. Acrescente abaixo.","winRowNote",t.inkSoft,x0,y,leftW)
    end
    for i=1,visible do
        local en=entries[st.groupOffset+i]
        local r=pool(ui.groupRows,i,function()
            local f=CreateFrame("Frame",nil,c.body); f:EnableMouseWheel(true)
            f.sel=Kit.roundRect(f,"BACKGROUND",0,1); f.icon=Kit.texture(f,"ARTWORK",0)
            f.name=Kit.label(f,"OVERLAY"); f.note=Kit.label(f,"OVERLAY"); f.name:SetWordWrap(false); f.note:SetWordWrap(false)
            f:SetScript("OnMouseWheel",function(_,delta) st.groupOffset=st.groupOffset-delta; relayout() end)
            f.up=pill(f,"organize_cat_up",function(self) moveCat(self.index,-1) end)
            f.down=pill(f,"organize_cat_down",function(self) moveCat(self.index,1) end)
            f.edit=pill(f,"organize_cat_edit",function(self) startEdit(self.catID) end)
            f.del=pill(f,"organize_cat_del",function(self) if self.index then removeCat(self.index) else deleteCustom(self.catID) end end)
            return f
        end)
        if en then
            local g=en.c
            Kit.anchor(r,c.body,x0,y+(i-1)*rowH,leftW,rowH-2); r:Show()
            local sel=st.editing and st.editing==g.id
            r.sel.Place(0,0,leftW,rowH-2,.45*e); r.sel.Color(sel and fx(t,"fx1") or (g.color or "ffffff"),sel and .2 or .06)
            local is=math.min(rowH-.7*e,2.6*e)
            Kit.anchor(r.icon,r,.35*e,(rowH-2-is)/2,is,is); r.icon:SetTexture(iconPath(g.icon)); r.icon:SetTexCoord(.08,.92,.08,.92)
            local bx=leftW-.3*e
            local nameH=c.sizes.winRow*LINE
            local top=.3*e
            local specs
            if rule then
                -- Setas pela arte do addon (Art\\arrowUp e arrowDown): a Noto Sans embutida não tem as setas.
                specs={{r.del,"×","Tirar da aba","A categoria sai da lista desta aba."},{r.down,"   ","Descer na prioridade",nil,"arrowDown"},
                    {r.up,"   ","Subir na prioridade","A primeira da lista recebe antes e vem primeiro na aba.","arrowUp"}}
                r.edit:Hide()
            elseif g.custom then
                specs={{r.del,"×","Apagar a categoria","As abas que a aceitam deixam de aceitá-la."},{r.edit,"Editar","Editar a categoria","Nome, ícone e busca."}}
                r.up:Hide(); r.down:Hide()
            else specs={}; r.up:Hide(); r.down:Hide(); r.edit:Hide(); r.del:Hide() end
            for _,spec in ipairs(specs) do
                local b=spec[1]; b.index=en.index; b.catID=g.id
                local bw,bh=sized(b,spec[2],nil,nil,false,spec[2]=="Editar",{spec[3],spec[4]},(spec[5]=="arrowUp" and en.index==1) or (spec[5]=="arrowDown" and en.index==#entries))
                if spec[5] then
                    b.art=b.art or Kit.texture(b,"OVERLAY",1,spec[5])
                    local a=math.min(bh*.6,bw*.8)
                    Kit.anchor(b.art,b,(bw-a)/2,(bh-a)/2,a,a); Kit.tint(b.art,t.ink,b.disabled and .4 or .95); b.art:Show()
                elseif b.art then b.art:Hide() end
                bx=bx-bw
                Kit.anchor(b,r,bx,top+nameH); b:Show()
                bx=bx-.25*e
            end
            local index=en.index
            if rule then
                focusable(r.up,function() moveCat(index,-1) end,nil,"groups")
                focusable(r.down,function() moveCat(index,1) end,nil,"groups")
                focusable(r.del,function() removeCat(index) end,nil,"groups")
            elseif g.custom then
                focusable(r.edit,function() startEdit(g.id) end,nil,"groups")
                focusable(r.del,function() deleteCustom(g.id) end,nil,"groups")
            end
            local tx=.35*e+is+.5*e
            local n=counts[g.id] or 0
            D().fit(c.ts,r.name,(index and (index..". ") or "")..g.name..(g.custom and " · personalizada" or ""),"winRow",t.ink,leftW-tx-.4*e)
            local noteW=bx-tx-.3*e
            if noteW>=4*e then
                r.note:Show()
                local note=g.custom and (g.err and ("Busca com erro: "..g.err.message) or (g.query or "categorias e itens escolhidos")) or (g.desc or "")
                D().fit(c.ts,r.note,note..(n>0 and ("  ·  "..n.." na conta") or ""),"winRowNote",g.err and "ff9a8a" or t.inkSoft,noteW)
                Kit.anchor(r.note,r,tx,top+nameH+(pillH-c.sizes.winRowNote*LINE)/2)
            else r.note:Hide() end
            r.edit.tip={"Editar a categoria",g.query}
            Kit.anchor(r.name,r,tx,top)
        else r:Hide() end
    end
    for i=visible+1,#ui.groupRows do ui.groupRows[i]:Hide() end
    y=y+visible*rowH
    if #entries>visible then
        label("groupsMore",string.format("%d–%d de %d · role para ver mais",st.groupOffset+1,math.min(#entries,st.groupOffset+visible),#entries),
            "winRowNote",t.inkSoft,x0,y,leftW)
    end
    y=y+moreH
    local hideActs={}
    -- Aba em edição: acrescentar (escolha com as setas), Diversos e Pronto.
    if rule then
        local c1,n=picked()
        local add=pool(ui.actions,"catAdd",function() return pill(c.body,"organize_cat_add",function(_,button) if button=="RightButton" then cyclePick(1) else addCat() end end) end)
        add:RegisterForClicks("LeftButtonUp","RightButtonUp")
        local full=#rule.accept>=O.MAX_ACCEPT
        local aw=sized(add,c1 and ("+ "..c1.name) or "Todas aceitas",nil,leftW*.62,false,true,
            {"Acrescentar à aba","Setas ou botão direito: outra categoria. Enter ou clique: acrescenta no fim da lista."},not c1 or full)
        local prev=pool(ui.actions,"catPrev",function() return pill(c.body,"organize_cat_prev",function() cyclePick(-1) end) end)
        local nextB=pool(ui.actions,"catNext",function() return pill(c.body,"organize_cat_next",function() cyclePick(1) end) end)
        local pw=sized(prev,"<",nil,nil,false,false,{"Categoria anterior"},n<2)
        sized(nextB,">",nil,nil,false,false,{"Próxima categoria"},n<2)
        place(prev,x0,y); place(add,x0+pw+.3*e,y); place(nextB,x0+pw+.3*e+aw+.3*e,y)
        focusable(add,function() addCat() end,function(step) cyclePick(step) end)
        y=y+pillH+.35*e
        local misc=pool(ui.actions,"catMisc",function() return pill(c.body,"organize_cat_misc",function() toggleMisc() end) end)
        local done=pool(ui.actions,"catDone",function() return pill(c.body,"organize_cat_done",function() editTab(nil) end) end)
        local mw=sized(misc,rule.misc and "Diversos: sim" or "Diversos: não",nil,leftW*.5,rule.misc,false,
            {"Diversos (só sobras)","Recebe o que nenhuma aba aceita e o que não coube; nunca tira de outra aba. Liga sem categorias."})
        sized(done,"Pronto",nil,nil,false,false,{"Voltar às categorias","Esc também volta."})
        place(misc,x0,y); place(done,x0+mw+.4*e,y)
        focusable(misc,toggleMisc); focusable(done,function() editTab(nil) end)
        for _,k in ipairs({"add","reset","editSave","editCancel"}) do hideActs[#hideActs+1]=k end
        for _,key in ipairs({"editName","editQuery","editIcon"}) do if ui[key] then ui[key]:ClearFocus(); ui[key]:Hide() end end
    elseif st.editing then
        -- Editor da categoria personalizada.
        local bh=math.ceil(c.sizes.winSearch*Kit.NORMAL+.8*e)
        local lw=7*e
        local d=st.draft
        for _,spec in ipairs({{"editName","Nome",d.name},{"editQuery","Busca",d.query},{"editIcon","Ícone",d.icon}}) do
            local b=editBox(spec[1],c.body)
            label(spec[1].."Label",spec[2],"winRowNote",t.inkSoft,x0,y+(bh-c.sizes.winRowNote*Kit.NORMAL)/2,lw)
            layoutBox(b,x0+lw,y,leftW-lw,bh,spec[3])
            focusable(b,function() b:SetFocus() end)
            y=y+bh+.35*e
        end
        ui.editHint=label("editHint",st.draftError or "Ex.: prof:alquimia · cat:comida · tipo:equipamento -vinc:alma","winRowNote",
            st.draftError and "ff9a8a" or t.inkSoft,x0,y,leftW)
        y=y+c.sizes.winRowNote*LINE+.3*e
        -- Chaves próprias: "cancel" é o Cancelar da execução (o laço das ações esconderia este botão).
        local save=pool(ui.actions,"editSave",function() return pill(c.body,"organize_edit_save",function() saveEdit() end) end)
        local cancel=pool(ui.actions,"editCancel",function() return pill(c.body,"organize_edit_cancel",function() cancelEdit() end) end)
        local sw=sized(save,"Salvar categoria",nil,nil,false,true,{"Salvar","Enter também salva."})
        sized(cancel,"Cancelar",nil,nil,false,false,{"Cancelar","Esc também cancela."})
        place(save,x0,y); place(cancel,x0+sw+.4*e,y)
        focusable(save,saveEdit); focusable(cancel,cancelEdit)
        for _,k in ipairs({"add","catAdd","catPrev","catNext","catMisc","catDone"}) do hideActs[#hideActs+1]=k end
    else
        for _,key in ipairs({"editName","editQuery","editIcon"}) do if ui[key] then ui[key]:ClearFocus(); ui[key]:Hide() end end
        local add=pool(ui.actions,"add",function() return pill(c.body,"organize_cat_new",function() startEdit(nil) end) end)
        sized(add,"+ Nova categoria",nil,nil,false,true,{"Nova categoria","Um nome, um ícone e uma busca do motor de filtros."},#cat.custom>=O.MAX_CUSTOM)
        place(add,x0,y0+h-add.box.h)
        focusable(add,function() startEdit(nil) end)
        for _,k in ipairs({"editSave","editCancel","catAdd","catPrev","catNext","catMisc","catDone"}) do hideActs[#hideActs+1]=k end
    end
    for _,k in ipairs(hideActs) do if ui.actions[k] then ui.actions[k]:Hide() end end
    if ui.actions.reset then ui.actions.reset:Hide() end

    -- Coluna da direita: banco, regra de cada aba (clique para editar a lista), plano e execução.
    y=y0
    local list={}
    for i,k in ipairs(O.KINDS) do
        local b=pool(ui.kinds,i,function() return pill(c.body,"organize_kind",function() st.kind=O.KINDS[i].key; st.offset=0; st.editTab=nil; relayout() end) end)
        local open=api.IsOpen(k.key)
        sized(b,k.short..(open and " · aberto" or ""),nil,rightW*.4,st.kind==k.key,false,{k.name,open and "Aberto agora: dá para ver o plano e organizar." or "Fechado: dá para escolher as categorias; para organizar, abra o banco."})
        focusable(b,function() st.kind=k.key; st.offset=0; st.editTab=nil; relayout() end)
        list[#list+1]=b
    end
    y=y+row(list,rightX,y,rightW,.35*e)+.45*e
    local tabs=api.Tabs(st.kind)
    local rules=api.Rules()
    local tabRowH=math.ceil(1.75*e)+.35*e
    if #tabs==0 then
        label("tabsEmpty",st.kind=="guild" and "Abra o banco da guilda uma vez para a conta conhecer as abas." or "Abra o banco neste personagem para a conta conhecer as abas.",
            "winRowNote",t.inkSoft,rightX,y,rightW)
        y=y+c.sizes.winRowNote*LINE+.4*e
    end
    -- Abas: o que couber deixando lugar para as ações e ao menos três linhas do plano (o resto vira "+ N abas").
    local reserve=math.ceil(1.75*e)*2+.9*e+3*(c.sizes.winRowNote*LINE+.12*e)+c.sizes.winRow*LINE
    local maxTabs=math.max(1,math.floor((y0+h-y-reserve)/tabRowH))
    for i=1,math.min(#tabs,maxTabs) do
        local tb=tabs[i]
        local tr=O.TabRule(rules,tb.key)
        local text=V.RuleText(tr)
        local r=pool(ui.tabRows,i,function()
            local f={}
            f.group=pill(c.body,"organize_tab_rule",function(self) editTab(self.tabInfo) end)
            f.dir=pill(c.body,"organize_tab_dir",function(self) toggleDir(self.tabInfo,self.rule) end)
            return f
        end)
        local nameKey="tabName"..i
        label(nameKey,tb.label,"winRow",t.ink,rightX,y+(math.ceil(1.75*e)-c.sizes.winRow*Kit.NORMAL)/2,6.5*e)
        r.group.tabInfo,r.group.rule=tb,tr
        r.dir.tabInfo,r.dir.rule=tb,tr
        local editing=st.editTab and st.editTab.key==tb.key
        local gw=sized(r.group,text or "Sem regra",nil,rightW-7*e-9*e,editing,text~=nil,
            {"Categorias da aba",editing and "Em edição à esquerda. Clique de novo para voltar às categorias." or "Clique: editar a lista à esquerda (a ordem é a prioridade). Diversos: só sobras."})
        local dirName=tr.dir=="desc" and "Nova » antiga" or "Antiga » nova"
        sized(r.dir,dirName,nil,9*e,false,false,{"Direção da ordem",tr.dir=="desc" and O.DIRS[2].tip or O.DIRS[1].tip},text==nil)
        place(r.group,rightX+7*e,y); place(r.dir,rightX+7*e+gw+.4*e,y)
        focusable(r.group,function() editTab(tb) end)
        focusable(r.dir,function() if text then toggleDir(tb,tr) end end,function() if text then toggleDir(tb,tr) end end)
        y=y+tabRowH
    end
    for i=math.min(#tabs,maxTabs)+1,#ui.tabRows do ui.tabRows[i].group:Hide(); ui.tabRows[i].dir:Hide() end
    for i=math.min(#tabs,maxTabs)+1,16 do if ui.lines["tabName"..i] then ui.lines["tabName"..i]:Hide() end end
    if #tabs>maxTabs then label("tabsMore",string.format("+ %d abas (aumente a janela no modo de edição)",#tabs-maxTabs),"winRowNote",t.inkSoft,rightX,y,rightW); y=y+c.sizes.winRowNote*LINE end
    y=y+.3*e
    -- Ações.
    local run=api.Current()
    local running=run and not run.finished
    local plan=api.Plan()
    local open=api.IsOpen(st.kind)
    local acts={}
    local function action(key,text,tip,fn,disabled,primary)
        local b=pool(ui.actions,key,function() return pill(c.body,"organize_action_"..key,function(self) self.fn() end) end)
        b.fn=fn
        sized(b,text,nil,rightW*.5,false,primary,tip,disabled)
        focusable(b,function() if not b.disabled then fn() end end)
        acts[#acts+1]=b
    end
    local fight=combat()
    if running then
        if run.mode=="click" then action("step","Próximo passo",{"Próximo passo",run.nextText or "Faz o próximo movimento."},function() api.Step(); relayout() end,fight,true) end
        if run.paused then action("resume","Continuar",{"Continuar","Segue de onde parou."},function() api.Resume(); relayout() end,fight,true)
        elseif run.mode=="auto" then action("pause","Pausar",{"Pausar","Termina o movimento atual e espera."},function() api.Pause(); relayout() end) end
        action("cancel","Cancelar",{"Cancelar","Para agora; nada fica no cursor."},function() api.Cancel(); relayout() end)
    else
        local why=not open and ("Abra o "..(st.kind=="guild" and "banco da guilda" or "banco").." para ver o plano.") or (fight and "Em combate: espere o fim do combate.") or nil
        action("plan","Organizar",{"Ver o plano",why or "Mostra o que vai para onde em cada aba antes de mexer em qualquer item."},function()
            local p,err=api.MakePlan(st.kind,"organize"); st.offset=0; st.message=not p and V.Reason(err) or nil; relayout() end,why~=nil,true)
        action("stow","Guardar",{"Guardar das bolsas",why or "Os itens das bolsas que pertencem a algum grupo vão para a posição certa nas abas."},function()
            local p,err=api.MakePlan(st.kind,"stow"); st.offset=0; st.message=not p and V.Reason(err) or nil; relayout() end,why~=nil,false)
        if plan and plan.kind==st.kind and not plan.done then
            local sample=api.Sample and api.Sample()~=nil
            local tip=sample and V.REASONS.sample or fight and V.REASONS.combat or (plan.moves.." movimentos; Pausar e Cancelar a qualquer momento.")
            action("run","Executar",{"Executar o plano",tip},function()
                local r,err=api.Run(); st.message=not r and V.Reason(err) or nil; relayout() end,fight or not open or sample,true)
            action("discard","Descartar",{"Descartar o plano","Volta às regras sem mexer em nada."},function() api.ClearPlan(); relayout() end)
        end
        -- 0.29.0: nome e ícone do grupo nas abas da Blizzard (só com a opção ligada e sem bloqueio anterior).
        if api.TabLookAvailable() and api.Setting("orgTabLook")==true then
            local can,cwhy=api.CanApplyTabLook(st.kind)
            local tips={closed="Abra o banco para aplicar.",combat=V.REASONS.combat,guild_rank="Seu posto não pode editar as abas da guilda.",
                sample=V.REASONS.sample,no_api="O jogo não oferece a função nesta versão."}
            action("tablook","Aplicar nas abas",{"Nome e ícone do grupo nas abas",can and "Dá às abas deste banco o nome e o ícone do grupo de cada uma." or tips[cwhy] or ""},function()
                local n,err=api.ApplyTabLook(st.kind); st.message=not n and (tips[err] or tostring(err)) or string.format("Nome e ícone aplicados em %d abas.",n); relayout() end,not can,false)
        end
    end
    for _,key in ipairs({"step","resume","pause","cancel","plan","stow","run","discard","tablook"}) do
        local b=ui.actions[key]
        if b then local keep=false; for _,x in ipairs(acts) do if x==b then keep=true end end; if not keep then b:Hide() end end
    end
    y=y+row(acts,rightX,y,rightW,.4*e)+.45*e
    -- Progresso.
    if run and (running or api.LastResult()==run) then
        local barH=math.max(4,.45*e)
        local bar=ui.bar or {bg=Kit.texture(c.body,"BORDER",0),fill=Kit.texture(c.body,"ARTWORK",0)}
        ui.bar=bar
        local p=run.total>0 and math.min(1,run.done/run.total) or (run.finished and 1 or 0)
        Kit.anchor(bar.bg,c.body,rightX,y,rightW,barH); Kit.tint(bar.bg,"ffffff",.08); bar.bg:Show()
        Kit.anchor(bar.fill,c.body,rightX,y,math.max(1,rightW*p),barH); Kit.tint(bar.fill,fx(t,"fx1"),.85); bar.fill:Show()
        st.barGeom={x=rightX,y=y,w=rightW,h=barH}
        y=y+barH+.35*e
    elseif ui.bar then ui.bar.bg:Hide(); ui.bar.fill:Hide() end
    -- Linhas do plano, do resultado e das tarefas (rolagem própria).
    local lines=V.PlanLines(plan and plan.kind==st.kind and plan or nil,run,t)
    st.planLines=lines
    -- Cada linha com a altura do próprio papel (título, nota, cabeçalho de grupo).
    local function lineH(line) return c.sizes[line.role or "winRowNote"]*LINE+.12*e end
    local area=y0+h-y
    -- Quantas linhas cabem a partir do fim (para limitar a rolagem) e a partir do deslocamento atual.
    local tail,used0=0,0
    for i=#lines,1,-1 do used0=used0+lineH(lines[i]); if used0>area then break end; tail=tail+1 end
    st.offset=math.max(0,math.min(st.offset,math.max(0,#lines-math.max(1,tail))))
    local visibleLines,sum=0,0
    for i=st.offset+1,#lines do sum=sum+lineH(lines[i]); if sum>area then break end; visibleLines=visibleLines+1 end
    ui.planArea=ui.planArea or (function()
        local f=CreateFrame("Frame",nil,c.body); f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel",function(_,delta) st.offset=st.offset-delta*2; relayout() end)
        return f
    end)()
    Kit.anchor(ui.planArea,c.body,rightX,y,rightW,area); ui.planArea:Show()
    local used=0
    local ly=y
    for i=1,visibleLines do
        local line=lines[st.offset+i]
        if not line then break end
        used=used+1
        local lx=rightX+(line.indent and 1.1*e or 0)
        local role=line.role or "winRowNote"
        local fs=label("plan"..i,line.text,role,line.hex or t.ink,lx,ly,rightW-(lx-rightX))
        local strike=pool(ui.lines,"strike"..i,function() return Kit.texture(c.body,"OVERLAY",1) end)
        if line.done then
            -- Tarefa feita: riscada (a fonte não tem tachado).
            local tw=fs.GetStringWidth and fs:GetStringWidth() or (rightW*.6)
            Kit.anchor(strike,c.body,lx,ly+c.sizes[role]*Kit.NORMAL*.55,math.min(tw,rightW-(lx-rightX)),1); Kit.tint(strike,t.inkSoft,.9); strike:Show()
        else strike:Hide() end
        ly=ly+lineH(line)
    end
    for i=used+1,(st.lastPlanLines or 0) do
        if ui.lines["plan"..i] then ui.lines["plan"..i]:Hide() end
        if ui.lines["strike"..i] then ui.lines["strike"..i]:Hide() end
    end
    st.lastPlanLines=math.max(used,st.lastPlanLines or 0)
end
V.REASONS={closed="O banco está fechado: abra-o neste personagem.",combat="Em combate: espere o fim do combate.",
    no_character="O personagem ainda não carregou.",no_guild="O personagem não está numa guilda.",
    guild_reading="Ainda lendo as abas da guilda: espere um instante.",running="Uma organização está em andamento.",
    no_view="O jogo não deixa ver esse banco agora.",no_plan="Veja o plano antes.",cursor="Solte o item do cursor antes.",
    sample="Banco de exemplo do autoteste: só o plano, nada é movido.",
    guild_no_answer="O servidor não respondeu à leitura de uma aba da guilda: tente de novo em alguns segundos (nada foi mexido).",
    no_answer="O servidor não respondeu à leitura de uma aba da guilda: tente de novo em alguns segundos (nada foi mexido).",
    preparing="O plano ainda está sendo preparado."}
function V.Reason(code) return V.REASONS[code] or tostring(code) end
-- Texto do plano, do resultado e das tarefas: { text, hex, role, indent, done }.
function V.PlanLines(plan,run,t)
    local api,a=org(),inv()
    local lines={}
    local function add(text,hex,role,indent,done) lines[#lines+1]={text=text,hex=hex,role=role,indent=indent,done=done} end
    local function name(s) local it=s.item or (a and a.Info(s.key)); return it and it.name or "item" end
    if st.message then add(st.message,"ff9a8a") end
    if api.ReadingGuild and api.ReadingGuild() then add("Lendo as abas da guilda, uma por vez…",t.ink,"winRow")
    elseif api.Preparing and api.Preparing() then add("Preparando o plano…",t.ink,"winRow") end
    if not plan and not st.message and api.PlanError and api.PlanError() then add(V.Reason(api.PlanError()),"ff9a8a") end
    if run then
        if not run.finished then
            add(V.ProgressText(run),t.ink,"winRow")
            if run.b and run.b.phase=="replan" then add("Refazendo o plano a partir do estado real…",t.inkSoft,nil,true)
            elseif run.nextText then add("Próximo: "..run.nextText,t.inkSoft,nil,true) end
            if run.notice then add(run.notice,"ffcf6a") end
        else
            local seconds=(run.ms or 0)/1000
            if run.stopped then add(api.STOP_TEXT[run.stopped] or ("Parou: "..tostring(run.stopped)),"ff9a8a","winRow")
            else add(string.format("Concluído: %d movimentos em %.1f s",run.done,seconds),fx(t,"fx1"),"winRow") end
            if run.wrong then
                if #run.wrong==0 then add("Conferido: tudo no lugar do plano.",t.inkSoft,nil,true)
                else
                    add(string.format("Não deu certo: %d espaços diferentes do plano",#run.wrong),"ffcf6a",nil,true)
                    for i,w in ipairs(run.wrong) do
                        if i>8 then add(string.format("+ %d",#run.wrong-8),t.inkSoft,nil,true); break end
                        local item=a and a.Info(w.want.item)
                        local c=run.scope.containers[w.ci]
                        add(string.format("%s, espaço %d: falta %d %s",c and c.label or "?",w.slot,w.want.count,item and item.name or "item"),t.inkSoft,nil,true)
                    end
                end
            end
            for _,f in ipairs(run.failed) do add("Falhou: "..f,"ff9a8a",nil,true) end
        end
    end
    if plan then
        local n=plan.counts or {}
        if plan.done then add("Nada a fazer: tudo já está no lugar.",fx(t,"fx1"),"winRow")
        else add(string.format("%d movimentos · %d pilhas se juntam",plan.moves,plan.merges or 0),t.ink,"winRow") end
        -- 0.31.0: as contas do modelo novo (as mesmas do autoteste e do sentinela).
        add(string.format("%d ficam (já numa aba que aceita) · %d para as sobras · %d esperam a guilda",n.kept or 0,n.leftovers or 0,n.guild or 0),t.inkSoft)
        if plan.pending>0 then add(string.format("%d pilhas ainda carregando dados: ficam onde estão desta vez.",plan.pending),t.inkSoft) end
        -- 0.29.0: primeiro o que sai do lugar (a aba só guarda o que aceita), depois o que entra e se reordena.
        if #plan.evicted>0 then
            add("SAEM DO LUGAR",fx(t,"fx1"),"winNavGroup")
            local where={tab="aba que aceita",misc=O.MISC_NAME,bags="bolsas"}
            for _,ev in ipairs(plan.evicted) do
                local sk=ev.stack
                local from=plan.scope.containers[sk.ci]
                add(string.format("%s ×%d · %s » %s%s%s",name(sk),sk.count,from and from.label or "?",where[ev.to] or "?",
                    ev.label and (" ("..ev.label..")") or "",#ev.reasons>0 and (" · "..table.concat(ev.reasons,", ")) or ""),t.inkSoft,nil,true)
            end
        end
        if #plan.stranded>0 then
            add("FORA DO LUGAR, SEM DESTINO · FICAM ONDE ESTÃO","ffcf6a","winNavGroup")
            for _,sd in ipairs(plan.stranded) do
                local sk=sd.stack
                local from=plan.scope.containers[sk.ci]
                add(string.format("%s ×%d · %s, espaço %d · %s",name(sk),sk.count,from and from.label or "?",sk.slot,table.concat(sd.reasons,", ")),"ffcf6a",nil,true)
            end
        end
        if plan.failure then add("O plano para antes do fim: "..(api.STOP_TEXT[plan.failure] or plan.failure),"ffcf6a") end
        for _,b in ipairs(plan.blocked) do add("Bloqueado: "..b.text,"ffcf6a") end
        if #plan.tabs>0 then add("ENTRAM E SE REORDENAM",t.inkSoft,"winNavGroup") end
        for _,tb in ipairs(plan.tabs) do
            local names={}
            for i,c in ipairs(tb.accept or {}) do names[i]=c.short or c.name end
            add(string.format("%s · %s · %s: %d pilhas",tb.label or "Aba",tb.misc and (O.MISC_NAME.." (só sobras)") or table.concat(names,", "),
                tb.dir=="desc" and "nova » antiga" or "antiga » nova",tb.stacks),t.ink)
        end
        -- O motivo de cada item que fica fora do caminho normal (vai para a guilda, fica comigo, vinculado, não coube, sem regra).
        if #(plan.stays or {})>0 then
            add("FICAM ONDE ESTÃO · MOTIVO",t.inkSoft,"winNavGroup")
            for _,sy in ipairs(plan.stays) do
                local sk=sy.stack
                local from=plan.scope.containers[sk.ci]
                add(string.format("%s ×%d · %s · %s",name(sk),sk.count,from and from.label or "?",sy.reason),
                    sy.reason==O.REASON.guild and fx(t,"fx1") or t.inkSoft,nil,true)
            end
        end
    end
    -- Tarefas de outros personagens (base da conta): sempre que houver, com o banco aberto ou não.
    local tasks=plan and plan.tasks or st.tasks
    if tasks and #tasks>0 then
        add("OUTROS PERSONAGENS · FAÇA NELES",t.inkSoft,"winNavGroup")
        for _,task in ipairs(tasks) do
            add(string.format("%s: levar %d %s para o %s, %s",task.ownerName or "?",task.count,task.name or "item",task.place or "banco",task.label or "aba"),
                task.done and t.inkSoft or t.ink,nil,true,task.done~=nil)
        end
    end
    if #lines==0 then
        add("Clique nas categorias de uma aba para editar a lista dela à esquerda; depois, Organizar com o banco aberto.",t.inkSoft)
        add("Cada item tem uma só categoria; o que já está numa aba que o aceita não sai dela.",t.inkSoft)
    end
    return lines
end

-- Contrato com a janela ------------------------------------------------------------------------------------------------------
-- ctx = { tab, body, x, y, w, h, theme, ts, sizes, e, L, relayout }
function V.Layout(ctx)
    V.ctx=ctx
    st.tab=ctx.tab
    st.focusables={}
    st.usedLabels={}
    if ctx.tab=="bags" then V.HideOrganize(); V.LayoutBags(ctx)
    else V.HideBags(); if not st.tasks then st.tasks=org().Tasks() end; V.LayoutOrganize(ctx) end
    for key,fs in pairs(ui.lines) do if not st.usedLabels[key] and fs.Hide and not tostring(key):find("^strike") then fs:Hide() end end
    if st.focus>#st.focusables then st.focus=#st.focusables end
    paintFocus()
end
function V.HideBags()
    for _,list in ipairs({ui.cells,ui.places,ui.whoPills,ui.tabPills}) do for _,b in pairs(list) do b:Hide() end end
end
function V.HideOrganize()
    for _,r in pairs(ui.groupRows) do r:Hide() end
    for _,r in pairs(ui.tabRows) do r.group:Hide(); r.dir:Hide() end
    for _,b in pairs(ui.kinds) do b:Hide() end
    for _,b in pairs(ui.actions) do b:Hide() end
    for _,key in ipairs({"editName","editQuery","editIcon"}) do if ui[key] then ui[key]:ClearFocus(); ui[key]:Hide() end end
    if ui.bar then ui.bar.bg:Hide(); ui.bar.fill:Hide() end
    if ui.planArea then ui.planArea:Hide() end
end
function V.Hide()
    V.HideBags(); V.HideOrganize()
    for key,fs in pairs(ui.lines) do if fs.Hide then fs:Hide() end end
    st.focusables={}
end
function V.SetKind(kind) for _,k in ipairs(O.KINDS) do if k.key==kind then st.kind=kind end end end
function V.RefreshTasks() st.tasks=org().Tasks(); st.groupCounts=nil end
-- Teclado: devolve true quando a tecla é desta aba. shift = Shift apertado.
function V.Key(key,shift)
    if st.editing and key=="ESCAPE" then cancelEdit(); return true end
    if st.editTab and key=="ESCAPE" then editTab(nil); return true end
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
    if (key=="PAGEDOWN" or key=="PAGEUP") and st.tab=="organize" then st.offset=st.offset+(key=="PAGEDOWN" and 6 or -6); relayout(); return true end
    return false
end
function V.Focus() local f=st.focusables[st.focus]; return f and f.frame end
-- 0.30.0: progresso sem redesenhar a janela. Durante a execução, a organização avisa "progress" no máximo 4 vezes por
-- segundo; aqui só a barra e as duas primeiras linhas (situação e próximo passo) mudam. O redesenho completo fica para as
-- mudanças de fase (começo, plano refeito, fim), no máximo 2 vezes por segundo.
function V.ProgressText(run)
    local text=string.format("Organizando: %d de %d movimentos",run.done,run.total)
    if run.paused then text=text.." · pausado" end
    if run.interval then text=text..string.format(" · respiro %.1f s",run.interval) end
    return text
end
function V.Progress()
    local c=V.ctx
    if not c or st.tab~="organize" then return false end
    local run=org().Current()
    if not run or run.finished then return false end
    local bar,g=ui.bar,st.barGeom
    if bar and g and bar.fill.shown~=false then
        local p=run.total>0 and math.min(1,run.done/run.total) or 0
        Kit.anchor(bar.fill,c.body,g.x,g.y,math.max(1,g.w*p),g.h)
    end
    local first=st.planLines and st.planLines[1+(st.message and 1 or 0)]
    local line1,line2=ui.lines["plan1"],ui.lines["plan2"]
    if st.offset==0 and first and line1 and not st.message then
        local text=V.ProgressText(run)
        if line1.text~=text then D().fit(c.ts,line1,text,"winRow",c.theme.ink,g and g.w or 200) end
        local nextText=run.nextText and ("Próximo: "..run.nextText)
        if nextText and line2 and line2.text~=nextText then D().fit(c.ts,line2,nextText,"winRowNote",c.theme.inkSoft,(g and g.w or 200)-1.1*c.e) end
    end
    return true
end
function V.Surface()
    return {tab=st.tab,place=st.place,kind=st.kind,who=st.who,bagTab=st.bagTab,grid=st.bagsGrid,cells=ui.cells,groupRows=ui.groupRows,
        tabRows=ui.tabRows,actions=ui.actions,lines=st.planLines,focusables=st.focusables,focus=st.focus,editing=st.editing,draftError=st.draftError,editTab=st.editTab,
        places=ui.places,tabPills=ui.tabPills,kinds=ui.kinds,editName=ui.editName,editQuery=ui.editQuery,editIcon=ui.editIcon}
end
function V.SetPlaceForTest(placeKey,who,tab) st.place=placeKey; st.who=who; st.bagTab=tab end
function V.StartEditForTest(id) startEdit(id) end
