local _,addon=...
local UI={ROOT="NerdWowCollections"}
addon.CollectionsUI=UI
local M,API,Kit=addon.Mounts,addon.MountAPI,addon.Window.Kit
local J,A=addon.JournalLoot,addon.Achievements
local achSort={"Mais perto de concluir","Pontos","Nome"}
local TITLE,PIECE="Coleções","mounts"
local st={tab=1,selected=1,focus=1,query="",offset=0,mode=1,sort=1,page=0,rows={},chars={},generation=0}
local ui={}
local chips={"Todas","Faltando","Coletadas","Rastreadas"}
local sorts={"Nome","Fonte","Chance","Expansão"}
local function combat() return InCombatLockdown and InCombatLockdown() == true end
local function read(key) return st.settings.Read(key) end
local function speak(value) addon.Window.SpeakFocus(read("orgSpeak"), value) end
local function safe(fn, ...)
    local ok, fault = addon.DiagnosticAPI.Try(fn, ...)
    if not ok then addon.DiagnosticAPI.Record("interface", "mounts_window_failed", fault, { stage = "mounts" }) end
    return ok
end

function UI.Bounds(width, height)
    local unit = math.min(width, height * 3440 / 1440) / 100
    local cardUnit = math.max(unit, 17)
    local w = math.min(59 * cardUnit + 1.24 * unit, width * .9)
    local h = math.min(38 * cardUnit + 1.24 * unit, 42 * unit, height * .76)
    return { left = width - w - unit * 4, top = height - h - unit * 7, width = w, height = h }
end

addon.Pieces.Register({ id = PIECE, title = TITLE, chapter = "bag", anchor = "BOTTOMRIGHT",
    bounds = UI.Bounds, area = function(w,h)
        local area=addon.AccountItemsUI.Area(w,h)
        area.right=w*.975
        return area
    end })


local build,object,fit,label,panel,button,paintFocus=addon.Window.AccountControls(UI,st,ui,safe,speak,PIECE)

function UI.Geometry(w,h,font)
    local row=math.min(font*1.85,h/10)
    return {pad=row*.3,row=row,w=w-row*.6,capacity=math.max(1,math.floor(h/row)-4)}
end

function UI.ProgressText(p)
    if p.done then
        return p.failed>0 and ("Concluído com %d instâncias sem resposta"):format(p.failed) or "Diário de Aventuras concluído"
    end
    if p.paused then return "Leitura pausada · aguardando o fim do combate ou o fechamento do Diário" end
    local eta=p.eta and ("~"..p.eta.." s") or "estimando tempo"
    return ("%d%% · Lendo %s (%d de %d) · %s · Pode fechar, avisaremos ao terminar"):format(
        p.percent,p.name or "Diário",p.number,p.total,eta)
end

local function progress()
    if not ui.progress or not J or not J.progress or st.fixture or combat() then return end
    local p,g=J.progress,st.geometry
    local y=g.row*(3+g.capacity)
    local text=UI.ProgressText(p)
    if text~=ui.progressText then
        ui.progressText=text
        fit(ui.progress,text,"winStatNote",g.w,st.theme.ink)
    end
    local w=math.max(1,g.w*p.percent/100)
    Kit.anchor(ui.fill,ui.win.body,g.pad,y,w,2)
    local animate=not p.done and not p.paused and not read("reduceMotion")
    ui.spark:SetShown(animate)
    if animate then
        Kit.anchor(ui.spark,ui.win.body,g.pad+(GetTime()*.45%1)*(g.w-12),y-1,12,4)
    end
end

local function render()
    if not st.geometry or not ui.root:IsShown() or combat() then return end
    ui.used,st.controls={},{}
    local g=st.geometry
    local r,p,w=g.row,g.pad,g.w
    local left=w*.42
    local x,width=left+2*p,w-left-p
    local h=r*.9
    local tabs={0,.25,.61}
    Kit.tab(ui.win,p+w*tabs[st.tab],0,w*({.24,.35,.39})[st.tab],h,st.theme,read("reduceMotion")~=true)
    ui.win.Total(#st.rows.." resultados")
    button("Montarias",p,0,w*.24,h,function() UI.SetTab(1) end,st.tab==1)
    button("Transmog",p+w*.25,0,w*.35,h,function() UI.SetTab(2) end,st.tab==2)
    button("Conquistas",p+w*.61,0,w*.39,h,function() UI.SetTab(3) end,st.tab==3)
    st.typeset.font(ui.search,"winRow",st.theme.ink)
    Kit.search(ui.search,ui.win,p*2,r,w*.56,h,st.theme)
    ui.search:Show()
    if st.query=="" and not ui.search:HasFocus() then label(st.tab==1 and "Buscar montarias  /" or st.tab==2 and "Buscar aparências  /" or "Buscar conquistas  /",p*2+h,r*1.16,w*.54-h,"winStatNote") end
    button("?",w*.6+p,r,r,h,function() st.help=not st.help; render() end,st.help,"Ajuda da busca")
    local orders=st.tab==3 and achSort or sorts
    button("Ordem · "..orders[st.sort],w*.7+p,r,w*.3,h,function()
        st.sort=st.sort%#orders+1; UI.Refresh()
    end)
    for i,title in ipairs(chips) do
        if st.tab==3 and i==3 then title="Concluídas" end
        button(title.." "..(st.counts and st.counts[i] or ""),p+(i-1)*w/4,r*2,w/4-3,h,function()
            st.mode=i; UI.Refresh()
        end,i==st.mode).chip=true
    end
    local y=3*r
    panel(x,y,width,g.capacity*r)
    local stride=st.tab==3 and 1.65 or 1
    st.visible=math.floor(g.capacity/stride)
    for i=1,st.visible do
        local n=st.offset+i
        local m=st.rows[n]
        if m and m.achievement then
            local top=y+(i-1)*r*stride
            local desc=m.points.." pts · "..m.category.." · "..(m.owned and "Concluída" or math.floor(m.fraction*100).."%")
            local b=button(m.name,p,top,left,h,function()
                st.selected=n; st.help=false; st.page=0; render()
            end,n==st.selected,m.name.." · "..desc,m.icon or "icon_i_ck_horse")
            Kit.row(b,left,h,m.tracked,st.theme)
            fit(b.label,m.name,"winRow",math.max(1,left-2*h),m.owned and st.theme.ink or st.theme.inkSoft)
            b.label:SetWidth(math.max(1,left-2*h))
            Kit.meter(b,h,h*.95,left-2*h,math.max(1,h*.05),m.fraction or (m.owned and 1 or 0),st.theme.fx2 or st.theme.glow)
            label(desc,p,top+h,left,"winStatNote")

        elseif m then
            local b=button(m.name,p,y+(i-1)*r,left,h,function()
                st.selected=n; st.help=false; st.page=0; render()
            end,n==st.selected,m.name.." · "..m.source..(m.owned and " · Coletada" or " · Faltando"),m.icon or "icon_i_ck_horse")
            Kit.row(b,left,h,m.tracked,st.theme)
            fit(b.label,m.name,"winRow",math.max(1,left-2*h),m.owned and st.theme.ink or st.theme.inkSoft)
            b.label:SetWidth(math.max(1,left-2*h))
            Kit.meter(b,h,h*.95,left-2*h,math.max(1,h*.05),m.fraction or (m.owned and 1 or 0),st.theme.fx2 or st.theme.glow)
        end
    end
    local m=st.rows[st.selected]
    local function line(text,i)
        label(text,x+p,y+r*(i+.14),width-2*p,"winStatNote")
    end
    if st.help and st.tab==3 then
        for i,v in ipairs({"@nome · falta para o personagem","cat:montarias · categoria","-palavra · excluir","Tab · completar sugestão","Setas · navegar","Enter · ativar"}) do line(v,i-1) end
    elseif st.help then
        for i,v in ipairs({"@nome · livre nesta semana","fonte:chefe · vendedor · missão","exp:tbc · expansão conhecida",
            "chance<2 · só com fonte registrada","-palavra · excluir","tipo:arma · tipo:armadura"}) do line(v,i-1) end
    elseif ui.search:HasFocus() and #st.suggestions>0 then
        for i=1,math.min(g.capacity,#st.suggestions) do
            local token=st.suggestions[i]
            button(token,x,y+(i-1)*r,width,h,function() UI.Accept(token) end,i==st.suggestion)
        end
    elseif m and m.achievement then
        local shared=m.account and "Conta" or "Por personagem"
        local faction=m.faction=="Horde" and "Horda" or m.faction=="Alliance" and "Aliança" or "Facção não informada"
        local summary=m.name.." · "..shared.." · "..faction
        button(m.description~="" and m.description or m.name,x,y,width,h,function() speak(summary.." "..m.description) end,
            true,summary.."\n"..m.description,m.icon or "icon_i_mm_ach").detail=true
        line(shared.." · "..faction,1)
        button("Abrir no jogo",x,y+2*r,width*.4,h,function()
            if not st.fixture then A.Open(m.achievement); UI.Toggle(false) end
        end)
        local tab,id=A.Target(m)
        local reward=m.reward~="" and m.reward or m.rewardKind or "Sem recompensa"
        button(reward..(tab and " ›" or ""),x+width*.41,y+2*r,width*.59,h,function()
            if tab then UI.SetTab(tab,id) else speak(reward) end
        end,false,reward..(tab and (tab==1 and " · Montarias" or " · Transmog") or ""))
        local count=#st.chars
        local c=st.chars[1+(st.who or 0)%math.max(1,count)]
        local row=c and A.Progress(m,c)
        if c then
            button(c.name.." ›",x,y+r*3,width*.5,h,function()
                st.who=((st.who or 0)+1)%count; st.page=0; render()
            end,false,c.name.." · "..(c.realm or "").." · próximo personagem")
            button(A.Tracked(m,c) and "Parar rastreio" or "Rastrear",x+width*.51,y+3*r,width*.49,h,function()
                A.Track(m,c); UI.Refresh(true)
            end,A.Tracked(m,c))
        end
        local per=g.capacity-5
        local pages=math.max(1,math.ceil(#m.criteria/per))
        st.page=st.page%pages
        local state=not row and "Sem leitura" or row.done and "Concluída" or math.floor(A.Fraction(m.criteria,row)*100).."%"
        button("Critérios · "..state.." · "..(st.page+1).."/"..pages,x,y+r*4,width,h,function()
            st.page=(st.page+1)%pages; render()
        end,false,"Próxima página de critérios · "..state)
        for i=1,per do
            local index=st.page*per+i
            local criterion=m.criteria[index]
            if criterion then
                local v=row and row.values[index]
                local done=row and (row.done or v==1)
                local detail=
                    (not done and row and criterion.need>1 and ((v and v-1 or 0).."/"..criterion.need.." ") or "")..criterion.name
                button(detail,x,y+r*(4+i),width,h,function() speak(detail) end,done,detail,done and "icon_n_check" or "icon_i_mm_ach")
            end
        end
    elseif m then
        local d=m.drop
        local status=(m.owned and "Coletada" or "Faltando").." · "..(m.kind or (m.usable and "Utilizável" or "Indisponível"))
        if m.faction then status=status.." · "..(m.faction=="Horde" and "Horda" or "Aliança") end
        if m.class then
            local names=rawget(_G,"LOCALIZED_CLASS_NAMES_MALE") or {}
            status=status.." · "..(names[m.class] or m.class)
        end
        local itemButton=button(m.name,x,y,width,h,function() speak(m.name.." "..status.." "..m.sourceText) end,true,
            m.name.." · "..status.."\n"..m.sourceText.."\n"..M.Rate(d)..(m.origin and "\n"..m.origin or ""),m.icon or "icon_i_ck_horse")
        itemButton.detail=true; itemButton.itemLink=not st.fixture and m.link or nil
        line(M.Rate(d).." · "..status,1)
        line(m.kind and m.sourceText or d and (d.name.." · "..d.place) or (m.source.." · "..m.sourceText:gsub("[\n\r]"," ")),2)
        local top=4
        if m.kind and d.encounter then
            top=5
            button("Mostrar no Diário de Aventuras",x,y+3*r,width,h,function()
                if not st.fixture then J.Open(m); UI.Toggle(false) end
            end)
        end
        local per=g.capacity-top
        local pages=math.max(1,math.ceil(#st.chars/per))
        st.page=st.page%pages
        button((m.kind and "Rastrear   " or "Rastrear · Tentativas   ")..(st.page+1).."/"..pages,x,y+(top-1)*r,width,h,function()
            st.page=(st.page+1)%pages; render()
        end,false,"Próxima página de personagens")
        for i=1,per do
            local c=st.chars[st.page*per+i]
            if c then
                local t=c.mounts.tracks and c.mounts.tracks[m.id]
                local state,reset,route=M.Status(m,c,st.now)
                local value=c.name.." · "..(state or "Rastrear")
                if route and route.difficulty and not st.fixture then
                    local difficulty=GetDifficultyInfo and GetDifficultyInfo(route.difficulty)
                    if difficulty then value=value.." · "..difficulty end
                end
                if d and not m.kind then value=value.." · "..(t and t.attempts or 0) end
                button(value,x,y+(top-1+i)*r,width,h,function()
                    M.Track(c.mounts,m.id); UI.Refresh(true)
                end,t and t.active,value.." "..(c.realm or "")..(reset and date(" · %d/%m %H:%M",reset) or ""),"icon_i_nd_star")
            end
        end
    else line(st.busy and "Consultando diário…" or (st.tab==1 and "Nenhuma montaria" or st.tab==2 and "Nenhuma aparência" or "Nenhuma conquista"),0) end
    local reset=st.tab~=3 and st.week and date(" · Reinício semanal %d/%m %H:%M",st.week) or ""
    ui.progress=nil
    if st.tab~=3 and not st.fixture and J and J.progress and not st.error and (J.scanning or st.query=="") then
        ui.progress,ui.progressText=object("label"),nil
        Kit.anchor(ui.progress,ui.win.body,p,y+r*(g.capacity+.12))
        ui.fill,ui.spark=object("bar"),object("bar")
        for _,tex in ipairs({ui.fill,ui.spark}) do
            tex:SetColorTexture(1,1,1,1)
            tex:Show()
        end
        Kit.tint(ui.fill,st.theme.fx2 or st.theme.glow,.75)
        Kit.tint(ui.spark,st.theme.ink,.95)
        progress()
    else
        label(st.error or (st.busy and "Buscando…" or #st.rows.." resultados · Setas selecionar · / buscar"..reset),p,
            y+r*(g.capacity+.1),w,"winStatNote")
    end
    for kind,list in pairs(ui.objects) do
        for i=(ui.used[kind] or 0)+1,#list do
            if kind=="panel" then list[i].SetShown(false) else list[i]:Hide() end
        end
    end
    paintFocus(false)
end

local function sortKey(m)
    if m.achievement then return A.SortKey(m,st.sort) end
    if st.sort==2 then return m.source end
    if st.sort==3 then return -(M.Chance(m.drop) or -1) end
    if st.sort==4 then return m.exp or m.drop and m.drop.exp or "~" end
    return ""
end

-- Intercala blocos sem deslocar toda a lista para cada item inserido.
local function sortRows(rows)
    local size,out,n=1,{},#rows
    while size<n do
        for first=1,n,size*2 do
            local right,last=math.min(first+size,n+1),math.min(first+2*size-1,n)
            local i,j=first,right
            for dest=first,last do
                local takeLeft=j>last
                if not takeLeft and i<right then
                    local a,b=sortKey(rows[i]),sortKey(rows[j])
                    takeLeft=a<b or (a==b and rows[i].key<=rows[j].key)
                end
                if takeLeft then out[dest]=rows[i]; i=i+1 else out[dest]=rows[j]; j=j+1 end
                if dest%128==0 then coroutine.yield() end
            end
        end
        rows,out,size=out,rows,size*2
    end
    return rows
end

-- Busca e ordenação incremental canceláveis ao digitar ou fechar.
function UI.Refresh(keep)
    if not ui.root or not ui.root:IsShown() or combat() or not st.geometry then return end
    st.generation=st.generation+1
    local gen=st.generation
    local fixture=st.fixture
    if st.query~="" then st.target=nil end
    st.now=fixture and fixture.now or GetServerTime()
    local calendar=rawget(_G,"C_DateAndTime")
    local weekly=not fixture and calendar and calendar.GetSecondsUntilWeeklyReset and calendar.GetSecondsUntilWeeklyReset()
    st.week=not fixture and weekly and st.now+weekly or nil
    st.chars=fixture and fixture.chars or API.Characters()
    local search=st.tab==3 and A or M
    st.suggestions=search.Suggest(st.query,st.chars)
    st.suggestion=1
    local match,err=search.Filter(st.query,st.chars,st.now)
    st.error=err and err.message
    local ids,items,frags,fragments
    if st.tab==3 then ids=fixture and fixture.ach or A.rows
    elseif fixture then ids=st.tab==1 and fixture.rows or fixture.tmog
    elseif st.target then ids={st.target}
    elseif st.tab==1 then ids=C_MountJournal.GetMountIDs()
    else
        ids,items=J.List()
        fragments=coroutine.create(function()
            local n=0
            return J.Fragments(function()
                n=n+1
                if n%80==0 then coroutine.yield() end
            end)
        end)
    end
    local total=#ids+(items and #J.questKeys or 0)
    local rows,counts,index={},{0,0,0,0},1
    local sorted
    st.busy=true
    if not fixture then render() end
    local function step()
        if gen~=st.generation or not ui.root:IsShown() or combat() then return end
        local start=debugprofilestop and debugprofilestop()
        while fragments do
            local ok,result=coroutine.resume(fragments)
            if not ok then error(result) end
            if result then frags,fragments=result,nil
            elseif debugprofilestop()-start>=3 then C_Timer.After(0,function() safe(step) end); return end
        end
        while index<=total do
            local id=ids[index] or J.questKeys[index-#ids]
            local m
            if fixture or st.tab==3 then m=id
            elseif st.target and st.tab==2 then m=A.RewardRow(id)
            elseif items then
                m=st.cache[id]
                if not m or m.drop.quest then
                    m=J.Read(id,items[id],frags)
                    st.cache[id]=m
                end
            else
                m=st.cache[id] or M.Read(C_MountJournal,id)
                st.cache[id]=m
            end
            index=index+1
            if m and (not st.target or m.achievement==st.target or m.id==st.target or m.item==st.target) and match(m) then
                m.tracked=false
                for _,c in ipairs(st.chars) do
                    local t=c.mounts.tracks and c.mounts.tracks[m.id]
                    if m.achievement and A.Tracked(m,c) or t and t.active then m.tracked=true; break end
                end
                local flags={true,not m.owned,m.owned,m.tracked}
                for i=1,4 do if flags[i] then counts[i]=counts[i]+1 end end
                if flags[st.mode] then
                    rows[#rows+1]=m
                end
            end
            if (start and debugprofilestop()-start>=3) or (not start and not fixture and index%60==0) then C_Timer.After(0,function() safe(step) end); return end
        end
        if #rows>1 then
            sorted=sorted or coroutine.create(sortRows)
            while true do
                local ok,value=coroutine.resume(sorted,rows)
                if not ok then error(value) end
                if value then rows=value; break end
                if start and debugprofilestop()-start>=3 then C_Timer.After(0,function() safe(step) end); return end
            end
        end
        st.rows,st.counts,st.busy=rows,counts,false
        st.selected=keep and math.max(1,math.min(st.selected,#rows)) or 1
        st.offset=keep and math.min(st.offset,st.selected-1) or 0
        render()
    end
    if not fixture and C_Timer then C_Timer.After(0,function() safe(step) end) else step() end
end

function UI.Partial()
    if st.tab~=3 and not st.busy and not st.fixture and ui.root and ui.root:IsShown() then
        if st.tab==1 then st.cache={} end
        safe(UI.Refresh,true)
    end
end
function UI.Reload() if st.tab~=3 and not st.fixture then st.cache={}; UI.Refresh(true) end end
function UI.SetTab(tab,target)
    st.sort,st.who,st.target=1,0,target
    st.cache={}
    st.tab,st.mode,st.page,st.selected,st.offset=tab,tab==2 and not target and 2 or 1,0,1,0
    st.rows,st.counts={},nil
    UI.Query("",true)
end

function UI.Query(q,keepTarget)
    if not keepTarget then st.target=nil end
    st.query,st.help=q,false
    ui.search:SetText(q)
    UI.Refresh()
end
-- Navegação, escala e ciclo de vida das janelas de registro da conta.
function addon.Window.AccountNavigation(UI,st,ui,build,render,paintFocus,safe,read,speak,TITLE,PIECE,progress)
    function UI.Accept(token)
        UI.Query(addon.ItemSearch.Apply(st.query,token))
        ui.search:SetFocus()
    end
    function UI.Scroll(delta)
        if #st.rows==0 then return end
        st.selected=math.max(1,math.min(#st.rows,st.selected+delta))
        st.offset=math.max(st.selected-(st.visible or st.geometry.capacity),math.min(st.offset,st.selected-1))
        st.page=0
        render()
        speak(st.rows[st.selected].name)
    end
    function UI.Key(self,key)
        if combat() or ui.search:HasFocus() then return end
        st.keyboard=true
        local handled=true
        if UI.SetTab and (key=="LEFT" or key=="RIGHT") and st.focus<=3 then UI.SetTab((st.tab-1+(key=="LEFT" and -1 or 1))%3+1); st.focus=st.tab; paintFocus(true)
        elseif key=="ESCAPE" then UI.Toggle(false)
        elseif key=="SLASH" or key=="/" then ui.search:SetFocus()
        elseif key=="TAB" or key=="LEFT" or key=="RIGHT" then
            local back=key=="LEFT" or (key=="TAB" and IsShiftKeyDown and IsShiftKeyDown())
            st.focus=(st.focus-1+(back and -1 or 1))%#st.controls+1
            paintFocus(true)
        elseif key=="ENTER" or key=="SPACE" then st.controls[st.focus].action()
        elseif key=="UP" or key=="DOWN" then UI.Scroll(key=="UP" and -1 or 1)
        elseif key=="PAGEUP" or key=="PAGEDOWN" then UI.Scroll((key=="PAGEUP" and -1 or 1)*(st.visible or st.geometry.capacity))
        elseif key=="HOME" or key=="END" then UI.Scroll((key=="HOME" and -1 or 1)*#st.rows)
        else handled=false end
        self:SetPropagateKeyboardInput(not handled)
    end
    function UI.Layout()
        if combat() or not ui.root or not ui.root:IsShown() then return end
        local d = addon.DiagnosticAPI.Dimensions(UIParent)
        local size = read("textSize")
        local sizes = addon.FontAPI.Scale(size)
        local placed = addon.Pieces.Place(PIECE, d.viewportWidth, d.viewportHeight, sizes,
            st.pieces and st.pieces() or {}, { scale = read("interfaceScale"), alpha = read("pieceAlpha") })
        if not placed then return end
        local k = placed.scale
        ui.root:SetScale(k)
        ui.root:SetAlpha(placed.alpha or 1)
        local L = addon.WindowLayout.Window(d.viewportWidth / k, d.viewportHeight / k)
        L.x, L.top, L.width, L.height = placed.left / k, placed.top / k, placed.width / k, placed.height / k
        local faction = addon.DialogueAPI.Reader().String(UnitFactionGroup("player"))
        st.theme = addon.DialogueThemes.Resolve(addon.Wow.ReadLocation(), { faction = faction }, addon.DialogueThemes.Fixed(st.settings.Get()))
        st.typeset = Kit.Typesetter(function() return sizes end)
        local layout = ui.win.Render({ layout = L, theme = st.theme, sizes = sizes, ["type"] = st.typeset, title = TITLE,subtitle = PIECE=="qlog" and "Registro de todos os personagens" or "Montarias, aparências e conquistas" })
        ui.win.SetMotion(read("reduceMotion") ~= true, read("fairyDust") ~= false)
        st.geometry = UI.Geometry(layout.innerWidth, layout.bodyHeight, sizes.winRow)
        st.cache={}
        ui.search:SetScript("OnTextChanged",function(self,user)
            if user and not combat() then st.target=nil; st.query=self:GetText(); UI.Refresh() end
        end)
        ui.search:SetScript("OnEditFocusGained",function()
            st.help=false
            render()
            speak("Buscar em "..TITLE..". Use Tab para completar uma sugestão.")
        end)
        ui.search:SetScript("OnEditFocusLost",function() render() end)
        ui.search:SetScript("OnTabPressed",function()
            local token=st.suggestions[st.suggestion]
            if token then UI.Accept(token) else ui.search:ClearFocus() end
        end)
        ui.search:SetScript("OnArrowPressed",function(_,key)
            if key~="UP" and key~="DOWN" then return end
            local n=math.min(#st.suggestions,st.geometry.capacity)
            if n>0 then
                st.suggestion=(st.suggestion-1+(key=="UP" and -1 or 1))%n+1
                render()
                speak(st.suggestions[st.suggestion])
            end
        end)
        UI.Refresh(true)
    end
    function UI.Toggle(force)
        if not st.settings or not CreateFrame then return false end
        local open = force
        if open == nil then open = not (ui.root and ui.root:IsShown()) end
        if open then
            if combat() then return false end
            build()
            local tick=0
            ui.root:SetScript("OnUpdate",function(_,dt)
                tick=tick+dt
                if progress and tick>=.08 then tick=0; progress() end
            end)
            st.keyboard, st.focus = false, st.tab
            ui.root:Show()
            if not st.fixture and C_Timer and C_Timer.NewTicker then
                if st.timer then st.timer:Cancel() end
                st.timer=C_Timer.NewTicker(30,function(timer)
                    if not ui.root:IsShown() then timer:Cancel(); return end
                    if not st.fixture and not st.busy then safe(UI.Refresh,true) end
                end)
            end
            ui.win.Show()
            ui.root:EnableKeyboard(true)
            ui.root:SetPropagateKeyboardInput(true)
            if not safe(UI.Layout) then
                addon.FontAPI.Watch(function()
                    addon.FontAPI.Watch(nil, PIECE)
                    safe(UI.Layout)
                end, PIECE)
            end
        elseif ui.root then
            if st.timer then st.timer:Cancel(); st.timer=nil end
            st.generation=st.generation+1
            st.cache={}
            ui.root:Hide()
            ui.win.Hide()
        end
        return true
    end

    function UI.Initialize(settings, options)
        if UI.SetTab and A then A.changed=function() if st.tab==3 and not st.fixture then safe(UI.Refresh,true) end end end
        st.settings, st.pieces = settings, options.Pieces

        settings.Subscribe(function(keys)
            for _, key in ipairs(keys) do
                if key == "theme" or key == "themeAuto" or key == "textSize" or key == "interfaceScale" or key == "pieceAlpha"
                    or key == "pieces" or key == "profile" or key == "reduceMotion" or key == "fairyDust" then
                    safe(UI.Layout)
                    return
                end
            end
        end)
        if not rawget(_G, "CreateFrame") or not rawget(_G, UI.SetTab and "C_MountJournal" or "C_QuestLog") then return end
        if not UI.SetTab and not C_QuestLog.GetNumQuestLogEntries then return end
        local events = CreateFrame("Frame")
        for _, name in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
            events:RegisterEvent(name)
        end
        events:SetScript("OnEvent", function(_, name)
            if not ui.root or not ui.root:IsShown() then return end
            if name == "PLAYER_REGEN_DISABLED" then ui.root:EnableKeyboard(false)
            else
                if name == "PLAYER_REGEN_ENABLED" then
                    ui.root:EnableKeyboard(true)
                    ui.root:SetPropagateKeyboardInput(true)
                end
                safe(UI.Layout)
            end
        end)
    end


    function UI.UseFixture(data)
        st.cache={}
        st.tab,st.target,st.who=1,nil,0
        st.fixture=data
        st.selected,st.offset,st.mode,st.sort,st.page,st.query,st.help=1,0,1,1,0,"",false
        st.rows,st.chars={},{}
        if ui.search then ui.search:SetText("") end
    end
end
addon.Window.AccountNavigation(UI,st,ui,build,render,paintFocus,safe,read,speak,TITLE,PIECE,progress)
function UI.Surface()
    if not ui.root then return {} end
    local parts=ui.win.Parts()
    return {root=ui.root,window=parts,frame=parts.frame,theme=st.theme and st.theme.key,
        tab=st.tab,geometry=st.geometry,rows=st.rows,selected=st.selected,controls=st.controls}
end
BINDING_NAME_NERDWOW_COLLECTIONS=TITLE
function NerdWow_ToggleCollections() return UI.Toggle() end
