local _,addon=...
-- Aba Profissões do kit de Bolsas e profissões. O modelo e os filtros só mudam em Refresh;
-- a roda reutiliza o mesmo conjunto de linhas e o pool de controles da janela.
local V={}
addon.ProfessionsView=V
local Kit,P,S=addon.Window.Kit,addon.Professions,addon.ItemSearch
local API=addon.ProfessionsAPI
local states={{"all","Todas"},{"craft","Criáveis agora"},{"appearance","Aparências novas"},{"tracked","Rastreadas"},{"learn","Não aprendidas"}}
V.states=states
local types={[1]="principal",[2]="coleta",[3]="secundária"}
function V.New() return {who="all",state="all",query="",offset=0,detailOffset=0} end
local function stateMatch(row,state)
    return state=="all" or state=="craft" and (row.craftable or 0)>0 or state=="appearance" and row.appearance
        or state=="tracked" and row.tracked or state=="learn" and not row.learned
end
local function matches(row,query)
    local group=row.group
    local text=S.Fold(row.title.." "..(row.output.name or "").." "..group.name.." "..(group.expansion or ""))
    for _,r in ipairs(row.reagents) do text=text.." "..S.Fold(r.name) end
    for term in S.Fold(query or ""):gmatch("%S+") do
        local exclude=term:sub(1,1)=="-"
        if exclude then term=term:sub(2) end
        local match
        if term:sub(1,1)=="@" then match=S.Fold(group.character):find(term:sub(2),1,true)~=nil
        elseif term:sub(1,5)=="prof:" then match=S.Fold(group.name):find(term:sub(6),1,true)~=nil
        elseif term=="criavel" then match=(row.craftable or 0)>0
        elseif term=="aparencia" then match=row.appearance
        else match=text:find(term,1,true)~=nil end
        if match==exclude then return false end
    end
    return true
end
function V.Refresh(view,model,query)
    if view.model~=model then view.detailsKey=nil end
    view.model=model
    view.rows,view.counts,view.total,view.stateCounts={}, {all=0},0,{}
    if not model then return end
    local rows,groups,ordered={}, {},{}
    if not view.base then rows[#rows+1]={kind="shop",key="shop"} end
    -- O cabeçalho é da profissão base; cada receita continua ligada à sua própria expansão.
    for _,g in ipairs(model.groups) do
        if not view.base or g.base==view.base then
            local key=g.guid..":"..g.base
            local parent=groups[key]
            if not parent then
                parent={guid=g.guid,base=g.base,id=g.id,name=g.name,character=g.character,class=g.class,kind=g.kind,icon=g.icon,
                    order=g.order,rank=g.rank,max=g.max,expansion=g.expansion,skills={},rows={},filtered={},registered=false}
                groups[key]=parent; ordered[#ordered+1]=parent
            end
            if g.id>=parent.id then
                parent.id,parent.rank,parent.max,parent.expansion=g.id,g.rank,g.max,g.expansion
            end
            parent.skills[#parent.skills+1]=g
            parent.registered=parent.registered or g.registered
            for _,row in ipairs(g.rows) do
                parent.rows[#parent.rows+1]=row
                if matches(row,query) then
                    view.counts.all=view.counts.all+1
                    view.counts[g.guid]=(view.counts[g.guid] or 0)+1
                    if view.who=="all" or view.who==g.guid then
                        for _,state in ipairs(states) do if stateMatch(row,state[1]) then view.stateCounts[state[1]]=(view.stateCounts[state[1]] or 0)+1 end end
                        if stateMatch(row,view.state) then parent.filtered[#parent.filtered+1]=row end
                    end
                end
            end
        end
    end
    table.sort(ordered,function(a,b)
        if a.order~=b.order then return a.order<b.order end
        if a.kind~=b.kind then return a.kind<b.kind end
        return a.name<b.name
    end)
    for _,g in ipairs(ordered) do
        local showEmpty=#g.rows==0 and view.state=="all" and query==""
        if (#g.filtered>0 or showEmpty) and (view.who=="all" or view.who==g.guid) then
            rows[#rows+1]={kind="group",key="g:"..g.guid..":"..g.base,group=g}
            table.sort(g.filtered,function(a,b)
                if a.learned~=b.learned then return a.learned end
                return a.title<b.title
            end)
            for _,row in ipairs(g.filtered) do rows[#rows+1]=row; view.total=view.total+1 end
        end
    end
    view.rows=rows
    local found=false
    for _,row in ipairs(rows) do if row.key==view.selected then found=true; view.entry=row; break end end
    if not found then
        view.entry=rows[1]
        for _,row in ipairs(rows) do if row.id then view.entry=row; break end end
        view.selected=view.entry and view.entry.key
    end
    view.offset=math.max(0,math.min(view.offset,math.max(0,#rows-(view.visible or 1))))
end
local function title(g)
    return g.name..(g.expansion and g.expansion~="" and " ("..g.expansion..")" or "")
end
local function canTrack(ctx,row)
    local me=ctx.me()
    return me and row.guid==me.guid and (ctx.st.fixture or rawget(_G,"C_TradeSkillUI") and C_TradeSkillUI.SetRecipeTracked) and not ctx.combat()
end
local function select(ctx,entry)
    local v=ctx.st.prof
    v.entry,v.selected,v.detailOffset=entry,entry.key,0
    ctx.render()
end
-- 0.58.0: detalhe por permanência (Interface/Dwell.lua, pela janela: ctx.dwell). Devolve a ação do clique e a do mouse.
local function chooser(ctx,entry)
    local apply=function() select(ctx,entry) end
    if ctx.dwell then return ctx.dwell("prof:"..tostring(entry.key),apply) end
    return apply,nil
end
local function track(ctx,row)
    if not canTrack(ctx,row) then return end
    if ctx.st.fixture then
        local data=ctx.st.fixture.professions
        for _,c in ipairs(data.characters) do if c.guid==row.guid then
            local ids=P.DecodeIDs(c.tracked); ids[row.id]=not row.tracked and true or nil
            c.tracked=P.EncodeIDs(ids)
        end end
        ctx.st.fixtureProfModel=nil
        ctx.refresh()
    else API.Track(row) end
end
local function detail(ctx,x,y,w,bottom)
    local st,parts,label=ctx.st,ctx.parts,ctx.label
    local v,g=st.prof,st.geometry
    local r,p=g.row,g.pad
    local inner,content=x+p,w-2*p
    parts.panel(x,y,w,bottom-y)
    local top=y+p*.6
    local entry=v.entry
    if not v.model or not entry then parts.empty(v.model and "Nada para mostrar com estes filtros." or "Calculando receitas…",inner,top,content,"details"); return end
    if entry.kind=="group" then
        local group=entry.group
        local box=parts.detail(group.name,group.character..(group.expansion and " · "..group.expansion or ""),
            group.rank.." / "..group.max.." · "..(types[group.kind] or ""),group.icon or 134400,Kit.classColor(group.class),inner,top,content,r*1.6)
        top=parts.flow(top,box.detailHeight)+g.rowGap
        label("PERÍCIA POR EXPANSÃO",inner,top,content,"winGroup",st.theme.inkSoft)
        top=parts.flow(top,r*.75)+g.rowGap
        for _,skill in ipairs(group.skills or {group}) do
            if top+g.person+r*2>=bottom then break end
            parts.person(title(skill),skill.registered and (#skill.rows.." receitas registradas") or "Abra a profissão para registrar as receitas",
                skill.rank.." / "..skill.max,Kit.classColor(group.class),inner,top,content,g.person,nil,false,group.icon,skill.max>0 and skill.rank/skill.max or 0,nil,true)
            top=parts.flow(top,g.person)+g.rowGap
        end
        local note=group.registered and (#group.rows.." receitas registradas.") or "Abra a profissão com este personagem para registrar as receitas."
        parts.quote(note,inner,top,content,math.max(r*2,bottom-top-r*2),"winRowNote",st.theme.inkSoft)
        return
    end
    if entry.kind=="shop" then
        local model=v.model
        local box=parts.detail("Lista de compras",model.tracked.." receitas rastreadas",
            model.missing.." reagentes em falta",134400,st.theme.ink,inner,top,content,r*1.6)
        top=parts.flow(top,box.detailHeight)+g.rowGap
        if model.unknownTracked>0 then
            label(model.unknownTracked.." receitas sem esquema completo.",inner,top,content,"winRowNote",st.theme.inkSoft)
            top=parts.flow(top,r)+g.rowGap
        end
        local rows={}
        for _,shop in pairs(model.shopping) do rows[#rows+1]=shop end
        table.sort(rows,function(a,b) if a.missing~=b.missing then return a.missing>b.missing end; return a.name<b.name end)
        if #rows==0 then parts.empty("Rastreie uma receita para montar a lista.",inner,top,content,"details"); return end
        local cap=math.max(1,math.floor((bottom-top-g.action-g.rowGap)/(g.person+g.rowGap)))
        v.detailOffset=math.min(v.detailOffset,math.max(0,#rows-cap))
        for i=v.detailOffset+1,math.min(#rows,v.detailOffset+cap) do
            local shop=rows[i]
            parts.person(shop.name,"Gerenciar em Itens",shop.missing>0 and ("Falta "..shop.missing) or "Completo",nil,inner,top,content,g.person,
                function() ctx.openItem(shop.ids[1]) end,false,nil,(shop.need-shop.missing)/shop.need)
            top=parts.flow(top,g.person)+g.rowGap
        end
        if #rows>cap then
            parts.action("Anterior",inner,bottom-g.action,content*.48,g.action,v.detailOffset>0 and function()
                v.detailOffset=math.max(0,v.detailOffset-cap); ctx.render()
            end or nil)
            parts.action("Mais reagentes",inner+content*.51,bottom-g.action,content*.48,g.action,v.detailOffset+cap<#rows and function()
                v.detailOffset=v.detailOffset+cap; ctx.render()
            end or nil)
        end
        return
    end
    local row=entry
    local group=row.group
    local status=not row.learned and "Receita não aprendida" or row.craftable==nil and "Quantidade indisponível" or
        ("Dá para criar "..row.craftable.." ("..row.own.." só com o que "..group.character.." tem)")
    local sub=title(group).." · "..group.character..(row.output.name and " · cria "..row.output.name or "")
    if ctx.pinned and ctx.pinned()=="prof:"..tostring(row.key) then status=status.." · "..ctx.pinnedNote end
    local box=parts.detail(row.title,sub,status,row.output.icon or row.icon or 132926,ctx.quality(row.quality),inner,top,content,r*1.6)
    top=parts.flow(top,box.detailHeight)+g.rowGap
    if row.appearance then
        label("Aparência nova",inner,top,content,"winRowNote",st.theme.inkSoft); top=parts.flow(top,r*.75)
    end
    label("REAGENTES · PERSONAGEM E CONTA",inner,top,content,"winGroup",st.theme.inkSoft)
    top=parts.flow(top,r*.75)+g.rowGap
    local actionY=bottom-g.action-p*.5
    local footerHeight=r*4.3
    local reagentH=g.person*1.12
    local cap=math.max(1,math.floor((actionY-top-footerHeight)/(reagentH+g.rowGap)))
    v.detailOffset=math.min(v.detailOffset,math.max(0,#row.reagents-cap))
    local used={}
    for i=v.detailOffset+1,math.min(#row.reagents,v.detailOffset+cap) do
        local reagent=row.reagents[i]
        local places={}
        for _,h in ipairs(reagent.places) do places[#places+1]=ctx.ownerName(h).." · "..ctx.holderPlace(h).." · "..h.count end
        local own,account=reagent.own,reagent.total-reagent.own
        local stat=(reagent.total>=reagent.slot.need and "Tem " or "")..own.." + "..account.." / "..reagent.slot.need
        parts.person(reagent.name,#places>0 and table.concat(places," · ") or "Ninguém da conta tem",stat,nil,inner,top,content,reagentH,
            function() ctx.openItem(reagent.slot.ids[1]) end,false,ctx.itemInfo(reagent.slot.ids[1]).icon,math.min(1,reagent.total/reagent.slot.need),
            reagent.total>=reagent.slot.need and "icon_n_check" or nil,true)
        top=parts.flow(top,reagentH)+g.rowGap
        used[#used+1]=reagent
    end
    if #row.reagents==0 then
        local text=row.descriptor and not row.descriptor.incomplete and "Sem reagentes de item informados." or "Esquema de reagentes indisponível."
        label(text,inner,top,content,"winRowNote",st.theme.inkSoft); top=parts.flow(top,r)
    end
    if #row.reagents>cap then
        parts.action("Anterior",inner,top,content*.48,g.action,v.detailOffset>0 and function()
            v.detailOffset=math.max(0,v.detailOffset-cap); ctx.render()
        end or nil)
        parts.action("Mais reagentes",inner+content*.51,top,content*.48,g.action,v.detailOffset+cap<#row.reagents and function()
            v.detailOffset=v.detailOffset+cap; ctx.render()
        end or nil)
        top=parts.flow(top,g.action)+g.rowGap
    end
    if top+r*1.8<actionY then
        local transfer,missing={},{}
        for _,reagent in ipairs(row.reagents) do
            local need=reagent.slot.need
            if reagent.own<need and reagent.total>reagent.own then transfer[#transfer+1]=reagent.name end
            if reagent.total<need then missing[#missing+1]=reagent.name end
        end
        local text=#transfer>0 and ("Pegar com seus personagens: "..table.concat(transfer,", ")..". Mande pelo correio ou pelo banco do Bando de Guerra.") or ""
        if #missing>0 then text=text.." Ainda falta obter: "..table.concat(missing,", ") end
        if text=="" then text="Reagentes registrados com este personagem." end
        if row.descriptor and not row.descriptor.incomplete then
            local h=parts.quote(text,inner,top,content,math.min(r*1.6,actionY-top-r*.5),"winRowNote",st.theme.inkSoft)
            top=parts.flow(top,h)+g.rowGap
        end
    end
    if #used>0 and top+g.chip<actionY-r then
        label("Gerenciar em Itens",inner,top,content,"winRowNote",st.theme.inkSoft)
        top=parts.flow(top,r*.7)
        local chipW=content/math.max(1,#used)
        for i,reagent in ipairs(used) do
            parts.tag(reagent.name,inner+(i-1)*chipW,top,chipW-g.rowGap,g.chip,function() ctx.openItem(reagent.slot.ids[1]) end)
        end
        top=parts.flow(top,g.chip)+g.rowGap
    end
    if top+r*.75<actionY then
        if v.detailsKey~=row.key then
            v.details=st.fixture and (st.fixture.professionDetails and st.fixture.professionDetails[row.id] or {}) or API.Details(row)
            v.detailsKey=row.key
        end
        local d=v.details or {}
        label("Ferramentas · "..(d.tools and d.tools~="" and d.tools or "Indisponível"),inner,top,content,"winRowNote",st.theme.inkSoft)
        top=parts.flow(top,r*.75)
        if top+r*.6<actionY then
            label("Receita · "..(d.source or (row.descriptor and row.descriptor.source and ("Fonte #"..row.descriptor.source)) or "Fonte indisponível"),inner,top,content,"winRowNote",st.theme.inkSoft)
            top=parts.flow(top,r*.75)+g.rowGap
        end
    end
    actionY=math.min(actionY,top)
    local third=(content-p*.6)/3
    parts.action(row.tracked and "Rastreando" or "Rastrear",inner,actionY,third,g.action,canTrack(ctx,row) and function() track(ctx,row) end or nil,row.tracked,"icon_i_nd_star")
    parts.action("Copiar link",inner+third+p*.3,actionY,third,g.action,function() Kit.copyLink("https://www.wowhead.com/pt/spell="..row.id) end,false,"icon_i_ch_copy")
    parts.action("QR code",inner+2*(third+p*.3),actionY,third,g.action,nil)
end
function V.Render(ctx)
    local st,ui,parts,label=ctx.st,ctx.ui,ctx.parts,ctx.label
    local v,g=st.prof,st.geometry
    local p,w,r=g.pad,g.w,g.row
    ui.gridScroll:Hide(); if addon.BagButtons.Ready() then addon.BagButtons.HideAll() end
    st.gridStamp=nil; ui.win.bagCells=nil
    parts.search(p,g.searchY,w,g.search,"Buscar receita, item ou reagente…  @  prof:  criavel  /",nil,nil,function() st.help=not st.help; ctx.render() end)
    local x=p
    local function who(key,name,color,icon)
        local size=parts.chip(name,v.counts[key] or 0,x,g.chipY,w*.18,g.chip,function() v.who=key; v.offset=0; ctx.refresh() end,v.who==key,color,icon)
        x=x+size
        return size
    end
    local limit=parts.right
    parts.right=p+w-w*.13
    who("all","Todos")
    local chars=ctx.characters()
    local first=math.min(v.whoStart or 1,math.max(1,#chars))
    local nextPage
    for i=first,#chars do
        local c=chars[i]
        if who(c.guid,c.name,Kit.classColor(c.class),Kit.classIcon(c.class))==0 then nextPage=i; break end
    end
    parts.right=limit
    if nextPage or first>1 then
        parts.action(nextPage and "Mais ›" or "Voltar",p+w*.875,g.chipY,w*.125,g.chip,function() v.whoStart=nextPage or 1; ctx.render() end)
    end
    local y=g.chipY+g.chip+g.rowGap*1.6
    local stateY=y
    x=p
    local openWidth=w*.31
    parts.right=p+w-openWidth-g.rowGap
    for _,s in ipairs(states) do
        local key=s[1]
        local function chip()
            return parts.chip(s[2],v.stateCounts[key] or 0,x,y,w*.22,g.chip,function() v.state=key; v.offset=0; ctx.refresh() end,v.state==key)
        end
        local used=chip()
        if used==0 then x=p; y=y+g.chip+g.rowGap; used=chip() end
        x=x+used
    end
    parts.right=limit
    local group=v.entry and v.entry.group
    if not group and v.model then
        local me=ctx.me()
        for _,g2 in ipairs(v.model.groups) do if me and g2.guid==me.guid then group=g2; break end end
    end
    local mine=ctx.me()
    local canOpen=st.fixture and group and mine and group.guid==mine.guid or not st.fixture and API.CanOpen(group)
    local open=parts.action("Abrir no livro de profissões  K",p+w-openWidth,stateY,openWidth,g.chip,canOpen and function()
        if not st.fixture and not API.Open(group) then st.profOpenNote="O cliente não abriu esta profissão."; ctx.render() end
    end or nil,false,"icon_i_mm_prof")
    local note=st.profOpenNote or (not canOpen and ("Em breve · "..API.OpenReason(group)) or "")
    if note~="" then open.description=open.description.." · "..note end
    y=y+g.chip+g.rowGap
    if addon.ProfessionWindow and not st.fixture then
        parts.action("Visão geral de profissões",p,y,openWidth,g.chip,not st.fixture and function()
            if addon.ProfessionWindow.Toggle(true) then addon.BagsWindowUI.Toggle(false) end
        end or nil,false,"icon_i_mm_prof")
        if v.base then
            parts.action("Limpar filtro de profissão",p+openWidth+g.rowGap,y,openWidth,g.chip,function()
                v.base=nil; v.offset=0; ctx.refresh()
            end)
        end
        y=y+g.chip+g.rowGap
    end
    label(v.model and (v.total.." receitas") or "Calculando receitas…",p,y,w,"winRowNote",st.theme.inkSoft)
    local top=y+r*.8
    local bottom=g.height-r*.55
    local left=w*.46
    local rowH=g.rowHeight
    st.listRight=p+left
    v.visible=math.max(1,math.floor((bottom-top+g.rowGap)/(rowH+g.rowGap)))
    v.offset=math.max(0,math.min(v.offset,math.max(0,#v.rows-v.visible)))
    if st.help then
        local hints={"@nome · personagem","prof:alquimia · profissão","criavel · reagentes na conta","aparencia · aparência nova","-palavra · excluir"}
        for i,hint in ipairs(hints) do label(hint,p,top+(i-1)*r,left,"winRowNote",st.theme.inkSoft) end
    elseif not v.model then parts.empty("Calculando receitas…",p,top+r,left,"rows")
    elseif #v.rows<=1 then
        parts.empty("Abra a profissão com este personagem para registrar as receitas.",p,top+r,left,"rows")
    else
        local used={}
        for i=1,v.visible do
            local entry=v.rows[v.offset+i]
            if entry then
                local rowY=top+(i-1)*(rowH+g.rowGap)
                local pick,hover=chooser(ctx,entry)
                if entry.kind=="shop" then
                    local b=parts.person("Lista de compras",v.model.tracked.." receitas rastreadas · "..v.model.missing.." reagentes em falta","",nil,p,rowY,left,rowH,
                        pick,v.selected==entry.key)
                    b.onHover=hover
                elseif entry.kind=="group" then
                    local gr=entry.group
                    local class=Kit.classColor(gr.class)
                    local b=parts.person(gr.name.." · "..gr.character,(gr.expansion or "").." · "..(types[gr.kind] or "").." · "..#gr.rows.." receitas",gr.rank.." / "..gr.max,class and Kit.readableClass(class),
                        p,rowY,left,rowH,pick,v.selected==entry.key,gr.icon,gr.max>0 and gr.rank/gr.max or 0,nil,true)
                    b.onHover=hover
                else
                    local value=not entry.learned and "Aprender" or (entry.craftable or 0)>0 and ("×"..entry.craftable) or "—"
                    local subtitle=(entry.appearance and "Aparência nova · " or "")..(entry.output.name or "").." · "..entry.group.name
                    local slot=(v.offset+i-1)%v.visible+1
                    used[slot]=true
                    st.nextButtons={ui.objectAt("rowButton",slot),ui.objectAt("rowStar",slot)}
                    local mine=canTrack(ctx,entry)
                    local _,star=parts.row({title=entry.title,subtitle=subtitle,icon=entry.output.icon or entry.icon or 132926,value=value,color=ctx.quality(entry.quality),
                        fraction=0,tracked=entry.tracked,selected=v.selected==entry.key,select=pick,hover=hover,
                        track=mine and function() track(ctx,entry) end or nil},p,rowY,left,rowH)
                    if not mine then star.accountDisabled=true; if star.SetEnabled then star:SetEnabled(false) end; star.description="Rastrear · abra com o personagem da receita" end
                    st.nextButtons=nil
                end
            end
        end
        for _,kind in ipairs({"rowButton","rowStar"}) do
            local list=ui.objects[kind] or {}
            for slot,object in ipairs(list) do if not used[slot] then object:Hide() end end
            ui.used[kind]=#list
        end
    end
    detail(ctx,p+left+p,top,w-left-p,bottom)
end

